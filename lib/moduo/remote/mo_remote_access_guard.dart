import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_cors_headers/shelf_cors_headers.dart';

import 'mo_remote_access_token.dart';

/// 摩多：内置 Web 服务的访问令牌鉴权。
///
/// 规则：
///
/// - `/api/` 下除了 [publicApiPaths] 以外的请求，**都要带当前的访问令牌**，
///   不论来自局域网还是本机回环（回环不豁免：用户浏览器里任何网页都能向
///   `127.0.0.1` 发请求）。
/// - 令牌可以放在：
///   1. `Authorization: Bearer <令牌>` —— 另一台摩多、脚本用这个；
///   2. Cookie `moduo_access` —— 以前的内置网页用（网页界面现在不伺服，见
///      `WebServerService.noWebPage`；照旧认，免得做手机端网页时再改鉴权）。
///   不收 URL 参数里的令牌：URL 会进日志、浏览器历史和观看记录。
/// - 受保护的接口**不发 CORS 头**（原来对所有接口放开 `*`），公开接口保留。
/// - 比较用定长时间比较；同一个来源 IP 在 [failureWindow] 内连续错
///   [maxFailures] 次，锁 [lockout]，期间一律 429。只认 TCP 连接的对端地址，
///   不认 `X-Forwarded-For`。
/// - `/api/` 以外的地址不要令牌：服务只回一句「没有网页界面」（404）。
class MoRemoteAccessGuard {
  MoRemoteAccessGuard({
    required String? Function() currentToken,
    DateTime Function()? clock,
    this.maxFailures = 10,
    this.failureWindow = const Duration(minutes: 1),
    this.lockout = const Duration(minutes: 1),
  })  : _currentToken = currentToken,
        _clock = clock ?? DateTime.now;

  static const String cookieName = 'moduo_access';

  /// 公开的接口（相对 `/api/`，不带前导斜杠）。理由：
  /// - `info`：握手。客户端靠它确认对方是摩多、知道要不要令牌；返回的主机名、
  ///   系统和端口，局域网发现（UDP）本来就会广播。
  static const Set<String> publicApiPaths = {'info'};

  /// 公开的接口前缀：
  /// - `remote/input/`：给手机浏览器输入文字的表单，地址里自带 18 字节随机
  ///   一次性密钥（能力 URL），手机浏览器带不了自定义请求头。
  static const List<String> publicApiPrefixes = ['remote/input/'];

  final String? Function() _currentToken;
  final DateTime Function() _clock;
  final int maxFailures;
  final Duration failureWindow;
  final Duration lockout;

  final Map<String, _FailureRecord> _failures = {};

  /// `request.url.path`（不带前导斜杠）是不是 API。
  static bool isApiPath(String path) => path == 'api' || path.startsWith('api/');

  /// API 路径是否公开（不要令牌）。
  static bool isPublicApiPath(String path) {
    if (!isApiPath(path)) return false;
    final rest = path == 'api' ? '' : path.substring(4);
    if (publicApiPaths.contains(rest)) return true;
    for (final prefix in publicApiPrefixes) {
      if (rest.startsWith(prefix) && rest.length > prefix.length) return true;
    }
    return false;
  }

  Middleware get middleware => (Handler inner) {
        // 公开接口：固定 `*`（不再像原来那样把请求方的 Origin 原样写回并允许带凭据）。
        final publicCors =
            corsHeaders(headers: const {'Access-Control-Allow-Origin': '*'});
        final publicHandler = publicCors(inner);
        return (Request request) async {
          final path = request.url.path;
          if (isApiPath(path)) {
            if (isPublicApiPath(path)) return publicHandler(request);
            return _guardApi(request, inner);
          }
          // 不是 API：没有网页界面，服务回 404。
          return inner(request);
        };
      };

  Future<Response> _guardApi(Request request, Handler inner) async {
    final ip = clientAddress(request);
    final locked = _lockedResponse(ip);
    if (locked != null) return locked;

    final provided = _tokenFromRequest(request);
    if (provided == null) {
      return unauthorizedResponse();
    }
    if (!_matches(provided)) {
      _recordFailure(ip);
      return unauthorizedResponse(wrongToken: true);
    }
    _failures.remove(ip);
    return inner(request);
  }

  bool _matches(String provided) {
    final expected = _currentToken();
    if (expected == null || expected.isEmpty) return false;
    return MoRemoteAccessToken.constantTimeEquals(provided, expected);
  }

  String? _tokenFromRequest(Request request) {
    final auth = request.headers[HttpHeaders.authorizationHeader];
    if (auth != null) {
      final match = RegExp(r'^\s*Bearer\s+(\S+)\s*$', caseSensitive: false)
          .firstMatch(auth);
      if (match != null) return match.group(1);
    }
    return _cookieToken(request);
  }

  static String? _cookieToken(Request request) {
    final raw = request.headers[HttpHeaders.cookieHeader];
    if (raw == null || raw.isEmpty) return null;
    for (final part in raw.split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      if (part.substring(0, index).trim() == cookieName) {
        final value = part.substring(index + 1).trim();
        return value.isEmpty ? null : value;
      }
    }
    return null;
  }

  /// TCP 连接的对端地址（不认 `X-Forwarded-For`，那个谁都能伪造）。
  static String clientAddress(Request request) {
    final info = request.context['shelf.io.connection_info'];
    if (info is HttpConnectionInfo) return info.remoteAddress.address;
    return 'unknown';
  }

  Response? _lockedResponse(String ip) {
    final record = _failures[ip];
    if (record == null) return null;
    final until = record.lockedUntil;
    if (until == null) return null;
    final now = _clock();
    if (now.isBefore(until)) {
      final seconds = until.difference(now).inSeconds + 1;
      return Response(
        429,
        body: jsonEncode({
          'success': false,
          'error': 'too_many_attempts',
          'message': '令牌错误次数过多，$seconds 秒后再试',
        }),
        headers: {
          HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
          HttpHeaders.retryAfterHeader: '$seconds',
        },
      );
    }
    _failures.remove(ip);
    return null;
  }

  void _recordFailure(String ip) {
    final now = _clock();
    if (_failures.length > 1024) {
      _failures.removeWhere((_, r) =>
          (r.lockedUntil == null || now.isAfter(r.lockedUntil!)) &&
          now.difference(r.windowStart) > failureWindow);
    }
    final record = _failures[ip];
    if (record == null || now.difference(record.windowStart) > failureWindow) {
      _failures[ip] = _FailureRecord(now)..count = 1;
    } else {
      record.count += 1;
    }
    final current = _failures[ip]!;
    if (current.count >= maxFailures) {
      current.lockedUntil = now.add(lockout);
      debugPrint('[MoRemoteAccessGuard] $ip 访问令牌连续错误 ${current.count} 次，'
          '锁定 ${lockout.inSeconds} 秒');
    }
  }

  @visibleForTesting
  bool debugIsLocked(String ip) {
    final until = _failures[ip]?.lockedUntil;
    return until != null && _clock().isBefore(until);
  }

  static Response unauthorizedResponse({bool wrongToken = false}) {
    return Response(
      401,
      body: jsonEncode({
        'success': false,
        'error': 'unauthorized',
        'message': wrongToken
            ? '访问令牌不对，请在这台摩多的「设置 → 远程访问」重新复制'
            : '需要访问令牌：在这台摩多的「设置 → 远程访问」复制，添加远程主机时填入。旧版摩多需先升级。',
      }),
      headers: {
        HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
        HttpHeaders.wwwAuthenticateHeader: 'Bearer realm="moduo"',
        HttpHeaders.cacheControlHeader: 'no-store',
      },
    );
  }
}

class _FailureRecord {
  _FailureRecord(this.windowStart);

  final DateTime windowStart;
  int count = 0;
  DateTime? lockedUntil;
}
