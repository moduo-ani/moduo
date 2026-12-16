import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';

/// 测试配置下不连真实站点（收尾任务，2026-11-15）：`MODUO_PROFILE` 非空时，摩多发出的 HTTP 请求只放行
///
/// - 回环地址（`localhost`、`127.x.x.x`、`::1`）；
/// - 保留的测试域名（`.test`、`.example`、`.invalid`、`.localhost`，`example.com` / `.net` / `.org` 和它们的子域名）；
/// - 本机自己网卡上的地址（局域网里本机起的假服务）。
///
/// 别的主机一律不发，按「连不上」处理（[SocketException]），日志写一行「测试配置已拦下 主机名」。经批准的真实
/// 冒烟用环境变量 `MODUO_ALLOW_LIVE=1` 显式放开。
///
/// 管得到的：所有经 `dart:io` 的 `HttpClient` 走的请求（摩多自己的 `MoNet`、`package:http`、dio、WebSocket），
/// 由 [install] 装一层全局 [HttpOverrides]，套在底座的证书规则外面。管不到的（libmpv 自己的网络播放、Rust 桥、
/// 直接开的 Socket / UDP）见收尾报告。
abstract final class MoLiveGuard {
  static const allowVariable = 'MODUO_ALLOW_LIVE';

  static bool? _debugActive;

  /// 测试用：强制开或关（null 恢复按环境判断）。
  @visibleForTesting
  static set debugActive(bool? v) => _debugActive = v;

  /// 现在拦不拦。
  static bool get active => _debugActive ?? (MoProfile.name != null && Platform.environment[allowVariable] != '1');

  static final Set<String> _local = {};
  static final Set<String> _logged = {};

  /// 拦下过的主机（测试和报告用）。
  static Set<String> get blocked => Set.unmodifiable(_logged);

  @visibleForTesting
  static void debugReset() {
    _local.clear();
    _logged.clear();
  }

  /// 记下本机网卡上的地址（摩多启动时调一次；拿不到就只认回环地址）。
  static Future<void> loadLocalAddresses() async {
    try {
      for (final i in await NetworkInterface.list(includeLoopback: true, includeLinkLocal: true)) {
        for (final a in i.addresses) {
          _local.add(a.address.toLowerCase());
        }
      }
    } catch (_) {}
  }

  @visibleForTesting
  static void debugAddLocal(String address) => _local.add(address.toLowerCase());

  static const _testSuffixes = ['.test', '.example', '.invalid', '.localhost'];
  static const _exampleDomains = ['example.com', 'example.net', 'example.org'];

  /// 这个主机在测试配置下能不能连。
  static bool allows(String host) {
    var h = host.trim().toLowerCase();
    if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
    if (h.endsWith('.')) h = h.substring(0, h.length - 1);
    if (h == 'localhost' || h == '::1' || h.startsWith('127.')) return true;
    for (final s in _testSuffixes) {
      if (h.endsWith(s) || h == s.substring(1)) return true;
    }
    for (final d in _exampleDomains) {
      if (h == d || h.endsWith('.$d')) return true;
    }
    return _local.contains(h);
  }

  /// 拦的话记一行日志并返回要抛的错误；放行返回 null。
  static SocketException? check(Uri uri) {
    if (!active || allows(uri.host)) return null;
    if (_logged.add(uri.host)) debugPrint('[MoLiveGuard] 测试配置已拦下 ${uri.host}');
    return SocketException('测试配置已拦下 ${uri.host}');
  }

  /// 装上全局的拦截（只在 [active] 时）。套在已有的 [HttpOverrides]（底座的证书规则）外面。
  static void install() {
    if (!active) return;
    final inner = HttpOverrides.current;
    if (inner is _MoLiveGuardOverrides) return;
    HttpOverrides.global = _MoLiveGuardOverrides(inner);
    debugPrint('[MoLiveGuard] 测试配置：只连本机和测试域名（$allowVariable=1 放开）');
  }
}

class _MoLiveGuardOverrides extends HttpOverrides {
  _MoLiveGuardOverrides(this.inner);
  final HttpOverrides? inner;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      MoGuardedHttpClient(inner?.createHttpClient(context) ?? super.createHttpClient(context));
}

/// 每个请求先过 [MoLiveGuard.check]，别的都交给里面那个 [HttpClient]。
@visibleForTesting
class MoGuardedHttpClient implements HttpClient {
  MoGuardedHttpClient(this._c);
  final HttpClient _c;

  Future<HttpClientRequest> _guard(Uri url, Future<HttpClientRequest> Function() open) {
    final e = MoLiveGuard.check(url);
    return e == null ? open() : Future.error(e);
  }

  Uri _u(String host, int port, String path) => Uri(scheme: 'http', host: host, port: port, path: path);

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _guard(_u(host, port, path), () => _c.open(method, host, port, path));
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _guard(url, () => _c.openUrl(method, url));
  @override
  Future<HttpClientRequest> get(String host, int port, String path) => open('get', host, port, path);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('get', url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) => open('post', host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('post', url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) => open('put', host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('put', url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => open('delete', host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('delete', url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => open('patch', host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('patch', url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) => open('head', host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('head', url);

  @override
  Duration get idleTimeout => _c.idleTimeout;
  @override
  set idleTimeout(Duration v) => _c.idleTimeout = v;
  @override
  Duration? get connectionTimeout => _c.connectionTimeout;
  @override
  set connectionTimeout(Duration? v) => _c.connectionTimeout = v;
  @override
  int? get maxConnectionsPerHost => _c.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? v) => _c.maxConnectionsPerHost = v;
  @override
  bool get autoUncompress => _c.autoUncompress;
  @override
  set autoUncompress(bool v) => _c.autoUncompress = v;
  @override
  String? get userAgent => _c.userAgent;
  @override
  set userAgent(String? v) => _c.userAgent = v;
  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) => _c.authenticate = f;
  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) => _c.addCredentials(url, realm, credentials);
  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f) =>
      _c.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _c.findProxy = f;
  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) => _c.authenticateProxy = f;
  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) =>
      _c.addProxyCredentials(host, port, realm, credentials);
  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) =>
      _c.badCertificateCallback = callback;
  @override
  set keyLog(Function(String line)? callback) => _c.keyLog = callback;
  @override
  void close({bool force = false}) => _c.close(force: force);
}
