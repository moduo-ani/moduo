import 'package:shared_preferences/shared_preferences.dart';

/// 网络设置管理类
class NetworkSettings {
  static const String _bangumiServerKey = 'bangumi_server_url';

  // Bangumi 服务器常量
  static const String bangumiDefaultServer = 'https://api.bgm.tv';

  /// 弹弹play 的接口地址（按主机认，不按兼容的接口路径认）。
  static bool isDandanplayServiceUri(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 'dandanplay.net' || host.endsWith('.dandanplay.net');
  }

  /// 获取当前 Bangumi 服务器地址
  static Future<String> getBangumiServer() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_bangumiServerKey) ?? bangumiDefaultServer;
    return _normalizeServerUrl(stored);
  }

  /// 设置 Bangumi 服务器地址
  static Future<void> setBangumiServer(String serverUrl) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = await getBangumiServer();
    final normalized = _normalizeServerUrl(serverUrl);
    await prefs.setString(_bangumiServerKey, normalized);
    // 换 API 地址后清旧域名图片/详情缓存，否则旧缓存仍指向旧域名一直加载失败
    if (normalized != previous) {
      final stale = prefs.getKeys()
          .where((k) => k.startsWith('media_library_image_url_') ||
              k.startsWith('bangumi_detail_'))
          .toList();
      for (final key in stale) {
        await prefs.remove(key);
      }
    }
    print('[网络设置] Bangumi服务器已切换到: $normalized');
  }

  /// 检查当前 Bangumi 服务器是否为自定义服务器
  static bool isCustomBangumiServer(String serverUrl) {
    if (serverUrl.trim().isEmpty) {
      return false;
    }
    final normalized = _normalizeServerUrl(serverUrl);
    return normalized != bangumiDefaultServer;
  }

  /// 重置Bangumi为默认服务器
  static Future<void> resetBangumiServer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_bangumiServerKey);
    print('[网络设置] Bangumi服务器已重置为默认: $bangumiDefaultServer');
  }

  /// 粗略校验用户输入的服务器地址
  static bool isValidServerUrl(String serverUrl) {
    final normalized = _normalizeServerUrl(serverUrl);
    final uri = Uri.tryParse(normalized);
    return uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.isNotEmpty;
  }

  static String _normalizeServerUrl(String serverUrl) {
    var url = serverUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }
}
