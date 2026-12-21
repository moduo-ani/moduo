import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'web_api_service.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:nipaplay/services/nipaplay_lan_discovery.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/remote/mo_access_log.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_guard.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_token.dart';

class WebServerService {
  // 兼容旧版本：历史上使用 web_server_enabled 来表示“自动启动”
  static const String _legacyAutoStartKey = 'web_server_enabled';
  static const String _autoStartKey = 'web_server_auto_start';
  static const String _ipv6EnabledKey = 'web_server_ipv6_enabled';
  static const String _portKey = 'web_server_port';

  HttpServer? _server;
  int _port = 1280;
  bool _isRunning = false;
  bool _autoStart = false;
  bool _ipv6Enabled = false;
  bool _isIpv6Listening = false;
  bool _lanDiscoveryRunning = false;
  String? _lanDiscoveryError;
  String? _lastStartErrorMessage;
  final WebApiService _webApiService = WebApiService();
  final NipaPlayLanDiscoveryResponder _lanDiscoveryResponder =
      NipaPlayLanDiscoveryResponder();

  // 摩多：访问令牌鉴权。守卫对象跨请求保留，限速状态才有效。
  final MoRemoteAccessGuard _accessGuard = MoRemoteAccessGuard(
    currentToken: () => MoRemoteAccessToken.instance.current,
  );

  // 摩多：每个请求记一行，写进数据目录下的 logs/remote-access.log。
  final MoAccessLog _accessLog = MoAccessLog();

  @visibleForTesting
  MoAccessLog get accessLog => _accessLog;

  /// 正在监听的地址；没在运行时 null。
  @visibleForTesting
  InternetAddress? get boundAddress => _server?.address;

  /// 远程访问的访问令牌（没有就生成并存进凭据存储）。
  Future<String> accessToken() => MoRemoteAccessToken.instance.ensure();

  /// 换一个新的访问令牌，旧令牌立即失效（已经填了旧令牌的设备要重新填）。
  Future<String> regenerateAccessToken() =>
      MoRemoteAccessToken.instance.regenerate();

  bool get isRunning => _isRunning;
  int get port => _port;
  bool get autoStart => _autoStart;
  bool get ipv6Enabled => _ipv6Enabled;
  String? get lastStartErrorMessage => _lastStartErrorMessage;

  /// UDP 局域网发现应答器（端口 32223）是否正常。
  /// 为 false 时其他设备的"扫描局域网"无法发现本机，但 HTTP 服务仍可用。
  bool get lanDiscoveryRunning => _lanDiscoveryRunning;

  /// UDP 发现应答器启动失败的原因（端口占用/系统保留等）。
  String? get lanDiscoveryError => _lanDiscoveryError;

  String _buildHttpUrlForHost(String host, int port) {
    final normalizedHost = host.trim();
    final parsed = InternetAddress.tryParse(normalizedHost);
    if (parsed != null) {
      final addressText = parsed.address;
      return Uri(scheme: 'http', host: addressText, port: port).toString();
    }
    return Uri(scheme: 'http', host: normalizedHost, port: port).toString();
  }

  /// 浏览器打开的不是 `/api/` 下的地址：摩多没有网页界面（上游的旧网页没随包带，也不再伺服），
  /// 回一句纯文字。别的摩多、扫码连接、遥控走的都是 `/api/`，不受影响。
  static Response noWebPage() => Response.notFound(
        noWebPageText,
        headers: const {HttpHeaders.contentTypeHeader: 'text/plain; charset=utf-8'},
      );

  static const String noWebPageText = '摩多远程访问没有网页界面，请在另一台设备的摩多里连接这个地址。';

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    // 摩多：MODUO_PROFILE 测试配置的默认端口和默认配置错开（见 MoProfile）。
    _port = prefs.getInt(_portKey) ?? MoProfile.defaultWebServerPort;
    _ipv6Enabled = prefs.getBool(_ipv6EnabledKey) ?? false;
    if (prefs.containsKey(_autoStartKey)) {
      _autoStart = prefs.getBool(_autoStartKey) ?? false;
    } else {
      final legacyValue = prefs.getBool(_legacyAutoStartKey) ?? false;
      _autoStart = legacyValue;
      // 迁移旧配置到新Key，避免后续版本再依赖旧字段语义
      if (prefs.containsKey(_legacyAutoStartKey)) {
        await prefs.setBool(_autoStartKey, legacyValue);
      }
    }
    if (_autoStart) {
      await startServer();
    }
  }

  Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_portKey, _port);
  }

  String _formatStartError(Object error) {
    if (error is SocketException) {
      final osError = error.osError;
      final errorCode = osError?.errorCode;
      final rawMessage = (osError?.message ?? error.message).trim();
      final lowerMessage = rawMessage.toLowerCase();
      if (errorCode == 48 ||
          errorCode == 98 ||
          errorCode == 10048 ||
          lowerMessage.contains('address already in use')) {
        return '端口 $_port 已被占用，请修改端口后重试。';
      }
      if (errorCode == 13 ||
          errorCode == 10013 ||
          lowerMessage.contains('permission denied') ||
          lowerMessage.contains('access is denied')) {
        return '没有权限绑定端口 $_port，请尝试 1024 以上端口或以更高权限运行。';
      }
      if (rawMessage.isNotEmpty) {
        return '无法监听端口 $_port：$rawMessage';
      }
    }
    return '远程访问服务启动失败：$error';
  }

  Future<bool> startServer({int? port}) async {
    if (_isRunning) {
      _lastStartErrorMessage = null;
      print('Remote access server is already running.');
      return true;
    }

    _port = port ?? _port;

    try {
      // 摩多：先备好访问令牌，否则受保护的接口会全部 401。
      await MoRemoteAccessToken.instance.ensure();
      // 挂载在 '/api'，剥离前缀后保留子路径的前导斜杠 (e.g. /api/info -> /info)
      final apiRouter = Router()..mount('/api', _webApiService.handler);

      final Handler rootHandler = (Request request) async {
        final path = request.url.path;
        //print('[WebServer] 收到请求: "$path", handlerPath: "${request.handlerPath}"');

        if (path == 'api' || path.startsWith('api/')) {
          //print('[WebServer] 匹配到API路径，尝试分发...');
          try {
            final response = await apiRouter.call(request);
            //print('[WebServer] API路由器响应状态码: ${response.statusCode}');
            if (response.statusCode == 404) {
              //print('[WebServer] 警告：API路由器返回404。请检查 web_api_service.dart 中的路由定义是否与请求路径匹配。');
            }
            return response;
          } catch (e) {
            //print('[WebServer] API处理异常: $e');
            return Response.internalServerError(body: 'API Error: $e');
          }
        }
        return noWebPage();
      };

      // 摩多：原来是 corsHeaders()（对所有接口放开任意来源），换成访问令牌
      // 守卫：受保护的接口要令牌、不发 CORS 头，公开接口仍带 CORS 头。
      // 请求日志挂在最外面，没带令牌、被限速的请求也记得到；不用 shelf 的
      // logRequests()：它会把带着本机路径的整个查询串打印出来。
      final handler = const Pipeline()
          .addMiddleware(_accessLog.middleware)
          .addMiddleware(_accessGuard.middleware)
          .addHandler(rootHandler);

      _isIpv6Listening = false;
      if (MoProfile.remoteAccessLoopbackOnly) {
        // 摩多：MODUO_PROFILE 测试配置只绑回环，别的设备连不进来。
        final server =
            await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
        shelf_io.serveRequests(server, handler);
        _server = server;
      } else if (_ipv6Enabled) {
        try {
          final v6Server = await HttpServer.bind(
            InternetAddress.anyIPv6,
            _port,
            v6Only: false,
          );
          shelf_io.serveRequests(v6Server, handler);
          _server = v6Server;
          _isIpv6Listening = true;
        } on SocketException {
          final v4Server =
              await HttpServer.bind(InternetAddress.anyIPv4, _port);
          shelf_io.serveRequests(v4Server, handler);
          _server = v4Server;
        }
      } else {
        final v4Server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
        shelf_io.serveRequests(v4Server, handler);
        _server = v4Server;
      }
      _isRunning = true;
      _lastStartErrorMessage = null;
      print('Remote access server started on port ${_server!.port}');
      _accessLog.note('服务启动\t${_server!.address.address}:${_server!.port}'
          '\tUTC${_utcOffset()}');
      // 摩多：MODUO_PROFILE 测试配置不启动局域网发现应答。
      final discoveryStarted = MoProfile.lanDiscoveryEnabled &&
          await _lanDiscoveryResponder.start(webPort: _server!.port);
      _lanDiscoveryRunning = discoveryStarted;
      _lanDiscoveryError = discoveryStarted
          ? null
          : (MoProfile.lanDiscoveryEnabled
              ? _lanDiscoveryResponder.lastStartError
              : '测试配置（${MoProfile.environmentVariable}=${MoProfile.name}）不启动局域网发现');
      await saveSettings();
      return true;
    } catch (e) {
      _isRunning = false;
      _server = null;
      _isIpv6Listening = false;
      _lanDiscoveryRunning = false;
      _lanDiscoveryError = null;
      _lastStartErrorMessage = _formatStartError(e);
      await _lanDiscoveryResponder.stop();
      return false;
    }
  }

  Future<void> stopServer() async {
    if (_server != null) {
      await _server!.close(force: true);
      _server = null;
      _isRunning = false;
      _isIpv6Listening = false;
      _lanDiscoveryRunning = false;
      _lanDiscoveryError = null;
      await _lanDiscoveryResponder.stop();
      print('Remote access server stopped.');
      _accessLog.note('服务停止');
      await saveSettings();
    }
  }

  /// 两台设备的时区可能不一样，对日志时要知道。
  static String _utcOffset() {
    final offset = DateTime.now().timeZoneOffset;
    final minutes = offset.inMinutes.abs();
    return '${offset.isNegative ? '-' : '+'}'
        '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
        '${(minutes % 60).toString().padLeft(2, '0')}';
  }

  int _accessUrlSortWeight(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
      return 2;
    }
    final address = InternetAddress.tryParse(host);
    if (address == null) {
      return 1;
    }
    if (address.isLoopback) return 2;

    if (address.type == InternetAddressType.IPv4) {
      final bytes = address.rawAddress;
      if (bytes.length == 4) {
        final first = bytes[0];
        final second = bytes[1];
        if (first == 10 ||
            (first == 172 && second >= 16 && second <= 31) ||
            (first == 192 && second == 168) ||
            (first == 169 && second == 254) ||
            (first == 100 && second >= 64 && second <= 127)) {
          return 0;
        }
      }
      return 1;
    }

    if (address.type == InternetAddressType.IPv6) {
      if (address.isLinkLocal || _isUniqueLocalIpv6(address)) {
        return 0;
      }
      return 1;
    }

    return 1;
  }

  bool _isUniqueLocalIpv6(InternetAddress address) {
    if (address.type != InternetAddressType.IPv6 ||
        address.rawAddress.isEmpty) {
      return false;
    }
    return (address.rawAddress[0] & 0xfe) == 0xfc;
  }

  Future<List<String>> getAccessUrls() async {
    if (!_isRunning || _server == null) return [];
    // 摩多：只绑回环时别的地址都连不上，不列出来。
    if (MoProfile.remoteAccessLoopbackOnly) {
      return [_buildHttpUrlForHost('127.0.0.1', _server!.port)];
    }

    final urls = <String>{};
    final includeIpv6 = _ipv6Enabled && _isIpv6Listening;

    void addUrl(String host) {
      if (host.trim().isEmpty) return;
      urls.add(_buildHttpUrlForHost(host, _server!.port));
    }

    try {
      for (var interface in await NetworkInterface.list(
        includeLoopback: true,
        includeLinkLocal: true,
        type: includeIpv6 ? InternetAddressType.any : InternetAddressType.IPv4,
      )) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4) {
            addUrl(addr.address);
            continue;
          }

          if (addr.type != InternetAddressType.IPv6) {
            continue;
          }

          if (!includeIpv6) {
            continue;
          }

          if (addr.isMulticast) {
            continue;
          }

          // 链路本地地址依赖网卡 scope，跨设备扫码连接成功率低，默认不展示。
          if (addr.isLinkLocal) {
            continue;
          }

          addUrl(addr.address);
        }
      }
    } catch (e) {
      print('Error getting network interfaces: $e');
    }
    addUrl('localhost');
    addUrl('127.0.0.1');
    if (includeIpv6) {
      addUrl('::1');
    }
    final urlList = urls.toList();
    urlList.sort((a, b) {
      final weightCompare =
          _accessUrlSortWeight(a).compareTo(_accessUrlSortWeight(b));
      if (weightCompare != 0) return weightCompare;
      return a.compareTo(b);
    });
    return urlList;
  }

  Future<void> setPort(int newPort) async {
    if (newPort > 0 && newPort < 65536) {
      _port = newPort;
      await saveSettings();
      if (_isRunning) {
        await stopServer();
        await startServer();
      }
    }
  }

  Future<void> setAutoStart(bool enabled) async {
    _autoStart = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoStartKey, enabled);
    // 写回旧Key，便于降级/旧版本读取
    await prefs.setBool(_legacyAutoStartKey, enabled);
  }

  Future<bool> setIpv6Enabled(bool enabled) async {
    if (_ipv6Enabled == enabled) return true;

    _ipv6Enabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_ipv6EnabledKey, enabled);

    if (_isRunning) {
      final currentPort = _port;
      await stopServer();
      return startServer(port: currentPort);
    }

    return true;
  }
}
