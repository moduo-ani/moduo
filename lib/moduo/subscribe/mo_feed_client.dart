import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_socks.dart';

/// 拉订阅源出错的种类。异常里**不带地址**（地址可能有私人密钥）。
enum MoFeedErrorKind {
  /// 不是 http(s) 地址。
  badUrl,

  /// 找不到这台主机（DNS 查不到）。
  hostNotFound,

  /// 连不上（拒绝连接、TLS 出错、连接断了）。
  unreachable,

  /// 超时。
  timeout,

  /// 服务器回了 4xx / 5xx。
  http,

  /// 回的不是 RSS / Atom。
  notFeed,

  /// 太大（超过 [MoFeedClient.maxBytes]）。
  tooLarge,

  /// 代理出了问题（代理拒绝、用户名或密码不对、不是 SOCKS5 代理）。
  proxy,
}

class MoFeedException implements Exception {
  const MoFeedException(this.kind, {this.status, this.retryAfter});
  final MoFeedErrorKind kind;

  /// [MoFeedErrorKind.http] 时的状态码。
  final int? status;

  /// 对方要求等多久再来（`Retry-After`）；没说时 null。
  final Duration? retryAfter;

  @override
  String toString() => 'MoFeedException(${kind.name}${status == null ? '' : ' $status'})';
}

/// 一次拉取的结果。[notModified] 时 [body] 为空（服务器回了 304）。
class MoFeedFetch {
  const MoFeedFetch({required this.body, this.etag, this.lastModified, this.notModified = false});
  final String body;
  final String? etag;
  final String? lastModified;
  final bool notModified;
}

/// 拉订阅源：只发这个地址本身；带 `If-None-Match` / `If-Modified-Since`；
/// 有超时和大小上限；User-Agent 只写「Moduo」。
class MoFeedClient {
  MoFeedClient({http.Client? client, this.timeout = const Duration(seconds: 20), this.maxBytes = 8 * 1024 * 1024})
      : _client = client;

  final http.Client? _client;
  final Duration timeout;
  final int maxBytes;

  static const userAgent = 'Moduo';

  /// 地址能不能用：http(s)、有主机名。
  static Uri? parseUrl(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return null;
    return u;
  }

  Future<MoFeedFetch> fetch(Uri url, {String? etag, String? lastModified}) async {
    if (!(url.scheme == 'http' || url.scheme == 'https') || url.host.isEmpty) {
      throw const MoFeedException(MoFeedErrorKind.badUrl);
    }
    // 摩多自己的联网出口：跟随系统代理 / 手动代理 / 不用代理。
    final client = _client ?? MoNet.instance.client();
    try {
      final req = http.Request('GET', url)
        ..followRedirects = true
        ..maxRedirects = 5
        ..headers['User-Agent'] = userAgent
        ..headers['Accept'] = 'application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.5';
      if (etag != null) req.headers['If-None-Match'] = etag;
      if (lastModified != null) req.headers['If-Modified-Since'] = lastModified;
      final resp = await client.send(req).timeout(timeout);
      if (resp.statusCode == 304) {
        await resp.stream.drain<void>();
        return MoFeedFetch(body: '', etag: etag, lastModified: lastModified, notModified: true);
      }
      if (resp.statusCode == 407) {
        await resp.stream.drain<void>();
        throw const MoFeedException(MoFeedErrorKind.proxy, status: 407);
      }
      if (resp.statusCode >= 400) {
        await resp.stream.drain<void>();
        throw MoFeedException(MoFeedErrorKind.http, status: resp.statusCode, retryAfter: retryAfterOf(resp.headers['retry-after']));
      }
      final declared = resp.contentLength;
      if (declared != null && declared > maxBytes) throw const MoFeedException(MoFeedErrorKind.tooLarge);
      final bytes = <int>[];
      await for (final chunk in resp.stream.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) throw const MoFeedException(MoFeedErrorKind.tooLarge);
      }
      return MoFeedFetch(
        body: utf8.decode(bytes, allowMalformed: true),
        etag: resp.headers['etag'],
        lastModified: resp.headers['last-modified'],
      );
    } on TimeoutException {
      throw const MoFeedException(MoFeedErrorKind.timeout);
    } on MoFeedException {
      rethrow;
    } on MoSocksException catch (e) {
      throw MoFeedException(e.targetUnreachable ? MoFeedErrorKind.unreachable : MoFeedErrorKind.proxy);
    } on SocketException catch (e) {
      throw MoFeedException(_isLookup(e.message) ? MoFeedErrorKind.hostNotFound : MoFeedErrorKind.unreachable);
    } on HandshakeException {
      throw const MoFeedException(MoFeedErrorKind.unreachable);
    } on http.ClientException catch (e) {
      throw MoFeedException(_isLookup(e.message) ? MoFeedErrorKind.hostNotFound : MoFeedErrorKind.unreachable);
    } on HttpException {
      throw const MoFeedException(MoFeedErrorKind.unreachable);
    } finally {
      if (_client == null) client.close();
    }
  }

  /// `Retry-After`：秒数，或者一个时间。写得离谱的最多等一天。
  static Duration? retryAfterOf(String? header, {DateTime? now}) {
    final text = header?.trim() ?? '';
    final seconds = int.tryParse(text);
    Duration? wait;
    if (seconds != null) {
      wait = Duration(seconds: seconds.clamp(0, 86400));
    } else if (text.isNotEmpty) {
      try {
        wait = HttpDate.parse(text).difference(now ?? DateTime.now());
      } on HttpException {
        return null;
      }
    }
    if (wait == null || wait <= Duration.zero) return null;
    return wait > const Duration(days: 1) ? const Duration(days: 1) : wait;
  }

  static bool _isLookup(String message) => message.toLowerCase().contains('host lookup');

  /// 连着失败 [failures] 次之后，自动拉取要等多久：30 分 → 1 小时 → 2 小时 … 最长 6 小时。
  /// 手动拉取不受它限制；自动下载的定时拉取用。
  static Duration backoff(int failures) {
    if (failures <= 0) return Duration.zero;
    var m = 30;
    for (var i = 1; i < failures && m < 360; i++) {
      m *= 2;
    }
    return Duration(minutes: m > 360 ? 360 : m);
  }
}
