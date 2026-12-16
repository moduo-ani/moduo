import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';

/// 摩多：本机连接别的摩多（「共享媒体库」的远程主机）时用的访问令牌。
///
/// - 令牌按远程主机 id 存进凭据存储（键 `shared_remote.token.<主机id>`），
///   **不进 `shared_remote_hosts` 偏好、备份和同步**。
/// - 内存里按主机的 origin（`scheme://host:port`）建一张表，所有发往这台
///   主机的请求——共享媒体库的 HTTP 请求、图片、字幕下载、播放器取流、
///   进度同步、遥控——都调 [headersFor] 拿 `Authorization: Bearer` 头。
///   这样不用在每个调用点各自查主机。
/// - 凭据存储不可用的平台（目前是非 Windows）令牌只在内存里，重启后要重填。
class MoRemoteHostTokens {
  MoRemoteHostTokens({MoSecretStore? store}) : _storeOverride = store;

  static MoRemoteHostTokens? _instance;
  static MoRemoteHostTokens get instance =>
      _instance ??= MoRemoteHostTokens();

  @visibleForTesting
  static set debugInstance(MoRemoteHostTokens? value) => _instance = value;

  static String secretKeyFor(String hostId) => 'shared_remote.token.$hostId';

  final MoSecretStore? _storeOverride;
  final Map<String, String> _byOrigin = {};
  final Map<String, String> _memoryOnly = {};

  MoSecretStore get _store => _storeOverride ?? MoSecretStore.instance;

  /// `http://Host:1280/x` → `http://host:1280`；不是 http(s) 或没有主机时为 null。
  static String? originOf(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://${uri.host.toLowerCase()}:$port';
  }

  static String? originOfUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri == null ? null : originOf(uri);
  }

  /// 发往 [uri] 的请求该带的令牌（不认识这台主机时为 null）。
  String? tokenFor(Uri uri) {
    final origin = originOf(uri);
    return origin == null ? null : _byOrigin[origin];
  }

  /// 发往 [uri] 的请求要加的头；不认识这台主机时是空表。
  Map<String, String> headersFor(Uri uri) {
    final token = tokenFor(uri);
    if (token == null || token.isEmpty) return const {};
    return {'Authorization': 'Bearer $token'};
  }

  Map<String, String> headersForUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri == null ? const {} : headersFor(uri);
  }

  /// 让发往 [baseUrl] 的请求带 [token]（null 或空串表示不带）。只改内存。
  void bind(String baseUrl, String? token) {
    final origin = originOfUrl(baseUrl);
    if (origin == null) return;
    if (token == null || token.trim().isEmpty) {
      _byOrigin.remove(origin);
    } else {
      _byOrigin[origin] = token.trim();
    }
  }

  void unbind(String baseUrl) {
    final origin = originOfUrl(baseUrl);
    if (origin != null) _byOrigin.remove(origin);
  }

  /// 读出主机 [hostId] 存的令牌。
  Future<String?> load(String hostId) async {
    final store = _store;
    if (!store.isAvailable) return _memoryOnly[hostId];
    return store.read(secretKeyFor(hostId));
  }

  /// 保存（[token] 为 null 或空串时删除）主机 [hostId] 的令牌，并更新内存表。
  Future<void> save(String hostId, String baseUrl, String? token) async {
    final value = token?.trim();
    final store = _store;
    if (value == null || value.isEmpty) {
      _memoryOnly.remove(hostId);
      if (store.isAvailable) await store.delete(secretKeyFor(hostId));
      unbind(baseUrl);
      return;
    }
    if (store.isAvailable) {
      await store.write(secretKeyFor(hostId), value);
    } else {
      _memoryOnly[hostId] = value;
    }
    bind(baseUrl, value);
  }

  /// 删掉主机 [hostId] 的令牌（删主机时用）。
  Future<void> forget(String hostId, String baseUrl) => save(hostId, baseUrl, null);

  @visibleForTesting
  void debugClear() {
    _byOrigin.clear();
    _memoryOnly.clear();
  }
}

/// 远程主机回了 401（没带或带错访问令牌）或 429（错太多次被锁）。
/// [message] 优先用对方返回的说明，拿不到就用本地的说明。
class MoRemoteAuthException implements Exception {
  MoRemoteAuthException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  static bool isAuthStatus(int statusCode) =>
      statusCode == 401 || statusCode == 429;

  factory MoRemoteAuthException.fromResponse(int statusCode, List<int> body) {
    String? remote;
    try {
      final decoded = jsonDecode(utf8.decode(body));
      if (decoded is Map && decoded['message'] is String) {
        remote = decoded['message'] as String;
      }
    } catch (_) {}
    final fallback = statusCode == 429
        ? '令牌错误次数过多，已被暂时拒绝'
        : '对方需要访问令牌：在它的「设置 → 远程访问」复制，编辑远程主机时填入';
    return MoRemoteAuthException(statusCode, remote ?? fallback);
  }

  @override
  String toString() => message;
}
