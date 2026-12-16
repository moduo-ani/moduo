import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:nipaplay/moduo/platform/mo_registry.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_socks.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/net/mo_live_guard.dart';

/// 摩多自己联网走哪条路。
enum MoProxyMode {
  /// 跟随 Windows 系统代理（默认）。只认「手动设置代理」那一种；系统用自动配置脚本时算不了，直连。
  system,

  /// 用户手动填的 HTTP 或 SOCKS5 代理。
  manual,

  /// 不用代理。
  none,
}

enum MoProxyKind { http, socks5 }

/// 一条代理路线（[MoNet.routeFor] 的结果）。
class MoProxyRoute {
  const MoProxyRoute({required this.kind, required this.host, required this.port, this.username, this.password});
  final MoProxyKind kind;
  final String host;
  final int port;
  final String? username;
  final String? password;

  @override
  String toString() => '${kind.name} $host:$port';
}

/// Windows 系统代理（`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`）。
class MoSystemProxy {
  const MoSystemProxy({this.enabled = false, this.server, this.bypass = const [], this.autoConfigUrl});

  static const empty = MoSystemProxy();

  /// 「使用代理服务器」开着。
  final bool enabled;

  /// `host:port`，或者 `http=h:p;https=h:p;socks=h:p`。
  final String? server;

  /// 例外列表（`ProxyOverride`，分号隔开；`<local>` 表示不带点的主机名）。
  final List<String> bypass;

  /// 自动配置脚本（PAC）地址。摩多算不了 PAC，界面上请用户改用手动填写。
  final String? autoConfigUrl;

  bool get usesPac => autoConfigUrl != null && autoConfigUrl!.isNotEmpty;

  /// 解析 `reg query "HKCU\...\Internet Settings"` 的输出。
  static MoSystemProxy parseReg(String output) {
    String? value(String name) {
      final m = RegExp('^\\s*$name\\s+REG_\\w+\\s+(.*)\$', multiLine: true).firstMatch(output);
      final v = m?.group(1)?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final enable = value('ProxyEnable');
    final enabled = enable != null && (int.tryParse(enable.replaceFirst('0x', ''), radix: 16) ?? 0) != 0;
    return MoSystemProxy(
      enabled: enabled,
      server: value('ProxyServer'),
      bypass: [for (final s in (value('ProxyOverride') ?? '').split(';')) if (s.trim().isNotEmpty) s.trim()],
      autoConfigUrl: value('AutoConfigURL'),
    );
  }

  /// 这个地址该走哪个代理；直连时 null。
  MoProxyRoute? routeFor(Uri uri) {
    if (!enabled || server == null) return null;
    if (_bypassed(uri.host)) return null;
    final s = server!;
    if (!s.contains('=')) return _parse(s, MoProxyKind.http);
    final parts = {
      for (final p in s.split(';'))
        if (p.contains('=')) p.substring(0, p.indexOf('=')).trim().toLowerCase(): p.substring(p.indexOf('=') + 1).trim(),
    };
    final scheme = uri.scheme.toLowerCase();
    final direct = parts[scheme] ?? (scheme == 'https' ? parts['http'] : null);
    if (direct != null && direct.isNotEmpty) return _parse(direct, MoProxyKind.http);
    // 只给了 socks= 时走 SOCKS（WinINet 那一项本是 SOCKS4，本机常见的代理软件两种都认，这里按 SOCKS5 连）。
    final socks = parts['socks'];
    if (socks != null && socks.isNotEmpty) return _parse(socks, MoProxyKind.socks5);
    return null;
  }

  static MoProxyRoute? _parse(String hostPort, MoProxyKind kind) {
    var t = hostPort.trim();
    final scheme = RegExp(r'^(\w+)://').firstMatch(t);
    if (scheme != null) {
      if (scheme.group(1)!.toLowerCase().startsWith('socks')) kind = MoProxyKind.socks5;
      t = t.substring(scheme.end);
    }
    final i = t.lastIndexOf(':');
    if (i <= 0) return MoProxyRoute(kind: kind, host: t, port: kind == MoProxyKind.http ? 80 : 1080);
    final port = int.tryParse(t.substring(i + 1));
    if (port == null || port <= 0 || port > 65535) return null;
    return MoProxyRoute(kind: kind, host: t.substring(0, i), port: port);
  }

  bool _bypassed(String host) {
    final h = host.toLowerCase();
    for (final rule in bypass) {
      final r = rule.toLowerCase();
      if (r == '<local>') {
        if (!h.contains('.') && !h.contains(':')) return true;
        continue;
      }
      final pattern = '^${RegExp.escape(r).replaceAll(r'\*', '.*')}\$';
      if (RegExp(pattern).hasMatch(h)) return true;
    }
    return false;
  }
}

/// 番剧资料来源：Bangumi 官方、用户填的地址，或摩多服务（没有可用地址时
/// 设置里不出现，选了也按官方走）。
enum MoBgmSource { official, custom, moduo }

/// 没选过来源时用的：摩多服务（刮削走摩多服务，条目以它为准）。没有可用地址时按官方走。
const moDefaultBgmSource = MoBgmSource.moduo;

/// Bangumi 接口和图片的地址。默认官方；自定义只接受 https。发出去的内容仍然只有作品名
/// （拼请求和检查都在 `MoBangumiEgress`）。
class MoBgmEndpoint {
  const MoBgmEndpoint({required this.api, this.image, this.moduo = false, this.apiBases = const [], this.knownHosts = const {}, this.adult = false});

  /// 摩多服务：[apiBases] 按先后试，第一个就是 [api]；[image] 是海报的根地址；[adult] 是「显示成人向条目」。
  factory MoBgmEndpoint.moduo({required List<Uri> apiBases, Uri? image, Set<String> knownHosts = const {}, bool adult = false}) =>
      MoBgmEndpoint(api: apiBases.first, image: image ?? apiBases.first, moduo: true, apiBases: apiBases, knownHosts: knownHosts, adult: adult);

  static final official = MoBgmEndpoint(api: Uri.parse('https://api.bgm.tv'));

  /// 接口的根地址（`https://api.bgm.tv`，自定义的可以带路径前缀）。
  final Uri api;

  /// 图片的根地址；null 表示用 Bangumi 条目里给的原图地址。
  final Uri? image;

  /// 是摩多服务（`/v1` 接口），不是 Bangumi 的 `/v0`。
  final bool moduo;

  /// 摩多服务：接口地址按要试的先后（连不上换下一个）。
  final List<Uri> apiBases;

  /// 摩多服务：认得的主机（缓存里的海报地址换主机用）。
  final Set<String> knownHosts;

  /// 摩多服务：列表请求带 `nsfw=1`。
  final bool adult;

  /// 换一个接口地址（回退用）。
  MoBgmEndpoint withApi(Uri base) =>
      MoBgmEndpoint(api: base, image: image, moduo: moduo, apiBases: apiBases, knownHosts: knownHosts, adult: adult);

  bool get isOfficial => !moduo && api.host == 'api.bgm.tv' && image == null;

  /// 用户填的地址能不能用：https、有主机名、不带查询和片段。能用返回规整后的地址，不能用 null。
  static Uri? parseCustom(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.scheme != 'https' || u.host.isEmpty || u.hasQuery || u.hasFragment || u.userInfo.isNotEmpty) {
      return null;
    }
    final path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return Uri(scheme: 'https', host: u.host, port: u.hasPort ? u.port : null, path: path);
  }
}

/// 摩多自己的联网出口：订阅源、取种子文件、Bangumi、海报都从这里拿 http 客户端。
/// qBittorrent、WebDAV 这些本机或局域网的连接不走这里。
///
/// 三种方式：跟随系统代理（默认）、手动填（HTTP / SOCKS5，可带用户名密码，密码在凭据存储）、
/// 不用代理。回环地址（127.0.0.1、localhost、::1）一律直连。
class MoNet extends ChangeNotifier {
  MoNet({
    MoSecretStore? secrets,
    Future<String> Function()? readSystemRegistry,
    this.context,
    DateTime Function()? clock,
    this.bypassLoopback = true,
    MoModuoService? moduo,
  })  : _secrets = secrets,
        _moduo = moduo,
        _readReg = readSystemRegistry ?? _realReadReg,
        _clock = clock ?? DateTime.now;

  static MoNet? _instance;
  static MoNet get instance => _instance ??= MoNet();
  @visibleForTesting
  static set debugInstance(MoNet? v) => _instance = v;

  final MoSecretStore? _secrets;
  final Future<String> Function() _readReg;
  final DateTime Function() _clock;

  /// 测试用：信任自签名证书。正式运行时 null（用系统的证书）。
  final SecurityContext? context;

  /// 测试用：本机的假代理要能代理回环地址。正式运行时 true。
  final bool bypassLoopback;

  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;

  /// 摩多服务的地址和「显示成人向条目」。
  MoModuoService get moduo => _moduo ?? MoModuoService.instance;
  final MoModuoService? _moduo;

  static const modeKey = 'moduo_net_proxy_mode';
  static const kindKey = 'moduo_net_proxy_kind';
  static const hostKey = 'moduo_net_proxy_host';
  static const portKey = 'moduo_net_proxy_port';
  static const userKey = 'moduo_net_proxy_user';
  static const passwordSecret = 'net.proxy.password';
  static const bgmSourceKey = 'moduo_bgm_source';
  static const bgmApiKey = 'moduo_bgm_api_base';
  static const bgmImageKey = 'moduo_bgm_image_base';

  MoProxyMode mode = MoProxyMode.system;
  MoProxyKind kind = MoProxyKind.http;
  String host = '';
  int? port;
  String username = '';
  String? _password;
  MoSystemProxy system = MoSystemProxy.empty;
  DateTime? _systemAt;
  bool _loaded = false;
  bool get loaded => _loaded;
  bool _listening = false;

  /// 用户改一次设置（代理或番剧资料来源）加一（Bangumi 客户端据此跳过失败后的冷却）。
  int revision = 0;

  MoBgmSource bgmSource = moDefaultBgmSource;
  String bgmApi = '';
  String bgmImage = '';

  /// 读设置、密码和系统代理。摩多启动时调一次。
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    mode = MoProxyMode.values.firstWhere((m) => m.name == p.getString(modeKey), orElse: () => MoProxyMode.system);
    kind = MoProxyKind.values.firstWhere((k) => k.name == p.getString(kindKey), orElse: () => MoProxyKind.http);
    host = p.getString(hostKey) ?? '';
    port = p.getInt(portKey);
    username = p.getString(userKey) ?? '';
    try {
      _password = await secrets.read(passwordSecret);
    } catch (_) {
      _password = null;
    }
    // 没选过来源的用摩多服务；选过的照旧（存的值认不出时按官方）。
    final savedSource = p.getString(bgmSourceKey);
    bgmSource = savedSource == null
        ? moDefaultBgmSource
        : MoBgmSource.values.firstWhere((s) => s.name == savedSource, orElse: () => MoBgmSource.official);
    bgmApi = p.getString(bgmApiKey) ?? '';
    bgmImage = p.getString(bgmImageKey) ?? '';
    try {
      await moduo.load();
    } catch (e) {
      debugPrint('[MoNet] 读摩多服务设置失败: ${e.runtimeType}');
    }
    if (!_listening) {
      _listening = true;
      // 摩多服务的地址或「显示成人向条目」变了：和改设置一样（客户端跳过冷却、缓存换命名空间）。
      var seen = moduo.settingsRevision;
      moduo.addListener(() {
        // 只有设置变了才算（客户端据此跳过冷却）；连上、全部连不上这类状态只通知界面。
        if (moduo.settingsRevision != seen) {
          seen = moduo.settingsRevision;
          revision++;
        }
        _checkAdultView();
        notifyListeners();
      });
    }
    _loaded = true;
    await refreshSystem();
    notifyListeners();
  }

  /// 重新读系统代理（设置页打开时、拿客户端时超过一分钟没读过）。
  Future<MoSystemProxy> refreshSystem() async {
    try {
      system = MoSystemProxy.parseReg(await _readReg());
    } catch (e) {
      debugPrint('[MoNet] 读系统代理失败: ${e.runtimeType}');
      system = MoSystemProxy.empty;
    }
    _systemAt = _clock();
    notifyListeners();
    return system;
  }

  static Future<String> _realReadReg() async {
    if (!Platform.isWindows) return '';
    // 直接读注册表，读不到时才起 reg（30 毫秒上下，在第一帧之前）。
    final direct = moInternetSettingsRegText();
    if (direct != null) return direct;
    final r = await Process.run(
        'reg', [r'query', r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings'],
        stdoutEncoding: systemEncoding);
    return r.exitCode == 0 ? '${r.stdout}' : '';
  }

  /// 保存手动代理和方式。[password] 为 null 时不动原来的密码，空串时删掉。
  Future<void> saveProxy({
    required MoProxyMode mode,
    MoProxyKind? kind,
    String? host,
    int? port,
    String? username,
    String? password,
  }) async {
    final p = await SharedPreferences.getInstance();
    this.mode = mode;
    await p.setString(modeKey, mode.name);
    if (kind != null) {
      this.kind = kind;
      await p.setString(kindKey, kind.name);
    }
    if (host != null) {
      this.host = host.trim();
      await p.setString(hostKey, this.host);
    }
    if (port != null) {
      this.port = port;
      await p.setInt(portKey, port);
    }
    if (username != null) {
      this.username = username.trim();
      await p.setString(userKey, this.username);
    }
    revision++;
    if (password != null) {
      if (password.isEmpty) {
        await secrets.delete(passwordSecret);
        _password = null;
      } else {
        await secrets.write(passwordSecret, password);
        _password = password;
      }
    }
    notifyListeners();
  }

  bool get hasPassword => _password != null && _password!.isNotEmpty;

  /// 手动代理填全了没有。
  bool get manualReady => host.isNotEmpty && port != null && port! > 0 && port! <= 65535;

  /// 选了「手动填写」却没填全：这时不发请求（不偷偷直连），回环地址除外。
  bool blocks(Uri uri) => mode == MoProxyMode.manual && !manualReady && !(bypassLoopback && _isLoopback(uri.host));

  /// 这个地址该怎么走；直连时 null。
  MoProxyRoute? routeFor(Uri uri) {
    if (bypassLoopback && _isLoopback(uri.host)) return null;
    switch (mode) {
      case MoProxyMode.none:
        return null;
      case MoProxyMode.manual:
        if (!manualReady) return null;
        return MoProxyRoute(
          kind: kind,
          host: host,
          port: port!,
          username: username.isEmpty ? null : username,
          password: username.isEmpty ? null : _password,
        );
      case MoProxyMode.system:
        final at = _systemAt;
        if (at == null || _clock().difference(at) > const Duration(minutes: 1)) unawaited(refreshSystem());
        return system.routeFor(uri);
    }
  }

  static bool _isLoopback(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h.endsWith('.localhost')) return true;
    final ip = InternetAddress.tryParse(h.startsWith('[') ? h.substring(1, h.length - 1) : h);
    return ip != null && ip.isLoopback;
  }

  /// 按现在的设置走的 `HttpClient`（每个请求都重新看设置，改了设置马上生效）。
  ///
  /// [strictTls]：证书一律严格校验。全局的 `HttpOverrides` 会按「允许自签名证书」装上放行的回调，经 HTTP
  /// 代理的 CONNECT 隧道走的就是它；带令牌的请求要盖掉（直连、SOCKS5 本来就严格）。
  HttpClient httpClient({Duration connectionTimeout = const Duration(seconds: 15), bool strictTls = false}) {
    final c = HttpClient(context: context)..connectionTimeout = connectionTimeout;
    if (strictTls) c.badCertificateCallback = (_, __, ___) => false;
    c.findProxy = (uri) {
      final r = routeFor(uri);
      if (r == null || r.kind == MoProxyKind.socks5) return 'DIRECT';
      final auth = r.username == null
          ? ''
          : '${Uri.encodeComponent(r.username!)}:${Uri.encodeComponent(r.password ?? '')}@';
      return 'PROXY $auth${r.host}:${r.port}';
    };
    c.connectionFactory = (uri, proxyHost, proxyPort) {
      // 测试配置下不连真实站点（MoLiveGuard；全局的拦截之外这里再查一次，单元测试也能测到）。
      final guarded = MoLiveGuard.check(uri);
      if (guarded != null) return Future.error(guarded);
      if (blocks(uri)) return Future.error(const MoProxyNotReady());
      final r = routeFor(uri);
      final secure = uri.scheme == 'https';
      final targetPort = uri.hasPort ? uri.port : (secure ? 443 : 80);
      if (r != null && r.kind == MoProxyKind.socks5) {
        return moSocksConnect(
          proxyHost: r.host,
          proxyPort: r.port,
          targetHost: uri.host,
          targetPort: targetPort,
          username: r.username,
          password: r.password,
          secure: secure,
          context: context,
        );
      }
      if (proxyHost != null && proxyPort != null) return Socket.startConnect(proxyHost, proxyPort);
      if (secure) return SecureSocket.startConnect(uri.host, targetPort, context: context);
      return Socket.startConnect(uri.host, targetPort);
    };
    return c;
  }

  /// 按现在的设置走的 `package:http` 客户端。
  http.Client client({bool strictTls = false}) => IOClient(httpClient(strictTls: strictTls));

  // ------------------------------------------------------------------ 番剧资料来源

  /// 现在用的 Bangumi 地址。自定义地址填得不对（不是 https 等）时退回官方。
  MoBgmEndpoint get bangumiEndpoint {
    if (bgmSource == MoBgmSource.moduo) {
      final m = moduo;
      final bases = m.apiBases();
      if (bases.isEmpty) return MoBgmEndpoint.official;
      return MoBgmEndpoint.moduo(apiBases: bases, image: m.imageBase(), knownHosts: m.knownHosts(), adult: m.showAdult);
    }
    if (bgmSource != MoBgmSource.custom) return MoBgmEndpoint.official;
    final api = MoBgmEndpoint.parseCustom(bgmApi);
    if (api == null) return MoBgmEndpoint.official;
    return MoBgmEndpoint(api: api, image: bgmImage.trim().isEmpty ? null : MoBgmEndpoint.parseCustom(bgmImage));
  }

  /// 番剧资料来源的名字（界面上「连接 X」「用 X 识别番剧」用）：Bangumi、摩多服务，
  /// 或者自定义地址的主机名。
  String get sourceName {
    final ep = bangumiEndpoint;
    if (ep.moduo) return '摩多服务';
    if (ep.isOfficial || ep.api.host == 'api.bgm.tv') return 'Bangumi';
    return ep.api.host;
  }

  bool get sourceIsModuo => bangumiEndpoint.moduo;

  /// 「显示成人向条目」现在起不起作用：开着且来源是摩多服务（别的来源时开关禁用、算关）。
  bool get showAdultNow => sourceIsModuo && moduo.showAdult;

  /// 这个条目的海报要不要藏起来：成人向，且开关关着。只管资料来源给的海报。
  bool hidePoster(int subjectId) => !showAdultNow && moduo.isAdult(subjectId);

  /// 成人向海报藏不藏有变化时加一（开关、来源、新见到的成人向条目）：放海报的页面听它重画。
  final ValueNotifier<int> adultView = ValueNotifier<int>(0);
  (bool, int)? _adultSeen;

  void _checkAdultView() {
    final now = (showAdultNow, moduo.adultIds.length);
    if (now == _adultSeen) return;
    _adultSeen = now;
    adultView.value++;
  }

  /// 设置里「摩多服务」这一项能不能选：有可用的地址（填了「服务地址」，或者有内置、签名下发的地址）。
  bool get moduoOffered => moduo.available;

  Future<void> saveBangumiSource({required MoBgmSource source, String? api, String? image}) async {
    final p = await SharedPreferences.getInstance();
    revision++;
    bgmSource = source;
    _checkAdultView();
    await p.setString(bgmSourceKey, source.name);
    if (api != null) {
      bgmApi = api.trim();
      await p.setString(bgmApiKey, bgmApi);
    }
    if (image != null) {
      bgmImage = image.trim();
      await p.setString(bgmImageKey, bgmImage);
    }
    notifyListeners();
  }
}

/// 这个错误是不是「连不上」（网络或者需要代理），而不是服务器回了错误、内容不对之类。
bool moIsConnectivityError(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is HandshakeException ||
    e is HttpException ||
    e is http.ClientException ||
    (e is MoSocksException);

/// 中文里夹一个名字：名字是拉丁字母开头或结尾时，和中文之间空一格（「连接 Bangumi」「连接摩多服务」）。
String moWithName(String before, String name, [String after = '']) {
  bool latin(int c) => c < 0x2E80;
  final b = before.isEmpty || !latin(name.codeUnitAt(0)) ? before : '$before ';
  final a = after.isEmpty || !latin(name.codeUnitAt(name.length - 1)) ? after : ' $after';
  return '$b$name$a';
}
