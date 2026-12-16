import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/utils/network_settings.dart';

/// 内置 Web 服务 `/api/web_proxy` 能替网页转发到哪些地址。
///
/// 原来对任意 http(s) 地址都转发，拿到访问令牌的一方能让这台电脑去连局域网里的
/// 任何机器（包括只绑本机的 WebDAV / SMB 代理）。现在只放行摩多自己会访问的域名：
/// Bangumi（含用户自己设的 Bangumi 服务器），以及打开了上游网关时的弹弹play。
/// 不在清单里的一律拒绝，所以也不会把账号令牌注入到清单外的目标。
class MoWebProxyPolicy {
  const MoWebProxyPolicy._();

  /// Bangumi 的接口和图片域名。
  static const Set<String> bangumiHosts = <String>{
    'api.bgm.tv',
    'bgm.tv',
    'bangumi.tv',
    'lain.bgm.tv',
    'next.bgm.tv',
  };

  /// 纯判断（测试用）：[extraOrigins] 是用户自己设的服务器（`scheme://host:port`），
  /// [gatewayEnabled] 为真时才放行弹弹play 网关。
  static bool allows(
    Uri target, {
    Set<String> extraOrigins = const <String>{},
    bool gatewayEnabled = false,
  }) {
    if (!target.isAbsolute) return false;
    final scheme = target.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (target.userInfo.isNotEmpty) return false;
    final host = target.host.toLowerCase();
    if (host.isEmpty) return false;
    if (scheme == 'https' &&
        (bangumiHosts.contains(host) || host.endsWith('.bgm.tv'))) {
      return true;
    }
    if (extraOrigins.contains(originOf(target))) return true;
    if (gatewayEnabled && ModuoServices.isUpstreamGatewayUri(target)) {
      return true;
    }
    return false;
  }

  /// `scheme://host:port`，主机名小写、补默认端口。
  static String originOf(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://${uri.host.toLowerCase()}:$port';
  }

  /// 按现在的设置判断：读用户设的 Bangumi 服务器；开了上游网关时再读自定义的
  /// 弹弹play 服务器。
  static Future<bool> allowsNow(Uri target) async {
    final gateway = ModuoServices.upstreamGatewayEnabled;
    final origins = <String>{};
    try {
      final bangumi = Uri.tryParse(await NetworkSettings.getBangumiServer());
      if (bangumi != null && bangumi.host.isNotEmpty) {
        origins.add(originOf(bangumi));
      }
      if (gateway) {
        final custom = Uri.tryParse(await NetworkSettings.getCustomServer());
        if (custom != null && custom.host.isNotEmpty) {
          origins.add(originOf(custom));
        }
      }
    } catch (_) {}
    return allows(target, extraOrigins: origins, gatewayEnabled: gateway);
  }

  /// 转发时不能带出去的请求头：访问令牌（`Authorization`、Cookie 里的
  /// `moduo_access`）是给这台摩多的，不能交给第三方。
  static const Set<String> strippedRequestHeaders = <String>{
    'authorization',
    'cookie',
  };

  /// 上游返回的这些头不转回网页（别的站点不能往这台摩多的源上种 Cookie）。
  static const Set<String> strippedResponseHeaders = <String>{
    'set-cookie',
    'set-cookie2',
  };
}
