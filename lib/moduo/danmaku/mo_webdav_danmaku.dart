import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/webdav_http_auth.dart';
import 'package:path/path.dart' as p;
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';

/// WebDAV、另一台摩多上的视频旁同名的弹幕文件。
///
/// 本机视频由底座在视频所在文件夹里找同名的 `.xml` / `.json`；WebDAV 视频走的是
/// 本机代理地址，底座那一段直接跳过。这里只在播放这个视频时取**同名的 `.xml` 这一个
/// 文件**：不列目录，不取别的文件；取不到（没有、连不上、太大）就当没有，不报错。
abstract final class MoWebDavDanmaku {
  /// 超过这个大小的不读（正常的一集弹幕 XML 是几百 KB 到几 MB）。
  static const int maxBytes = 32 * 1024 * 1024;

  /// 测试用：换掉下载（参数是 WebDAV 稳定路径，返回内容；null 表示没有）。
  @visibleForTesting
  static Future<Uint8List?> Function(String webDavPath)? debugFetch;

  /// 播放路径对应的 WebDAV 稳定路径（`webdav://连接/…/视频`）。本机代理地址
  /// （`…/api/media/local/manage/stream?path=webdav://…`）也认。另一台摩多的 `moduo://…` 原样返回。都不是时 null。
  static String? webDavPathOf(String videoPath) {
    if (videoPath.toLowerCase().startsWith('webdav://') || MoPeerPaths.isPeerPath(videoPath)) return videoPath;
    final uri = Uri.tryParse(videoPath);
    if (uri == null || !uri.hasScheme || !uri.scheme.startsWith('http')) return null;
    final lowerPath = uri.path.toLowerCase();
    if (!lowerPath.contains('/api/media/local/manage/stream') &&
        !lowerPath.contains('/api/media/local/share/stream')) {
      return null;
    }
    final inner = uri.queryParameters['path']?.trim() ?? '';
    return inner.toLowerCase().startsWith('webdav://') ? inner : null;
  }

  /// 同名弹幕文件的路径：把扩展名换成 `.xml`（WebDAV 路径一律用 `/`）。
  static String siblingXmlOf(String webDavPath) {
    final slash = webDavPath.lastIndexOf('/');
    final dir = slash < 0 ? '' : webDavPath.substring(0, slash + 1);
    final name = slash < 0 ? webDavPath : webDavPath.substring(slash + 1);
    return '$dir${p.basenameWithoutExtension(name)}.xml';
  }

  /// 取 [webDavPath] 旁边同名的 `.xml`。返回 (弹幕文件路径, 内容)；没有或出错时 null。
  static Future<(String, Uint8List)?> fetchSibling(String webDavPath) async {
    final sibling = siblingXmlOf(webDavPath);
    try {
      final fetch = debugFetch;
      final bytes = fetch != null
          ? await fetch(sibling)
          : MoPeerPaths.isPeerPath(webDavPath)
              ? await peerFetch?.call(webDavPath, sibling.substring(sibling.lastIndexOf('/') + 1))
              : await _download(sibling);
      if (bytes == null || bytes.isEmpty || bytes.length > maxBytes) return null;
      return (sibling, bytes);
    } catch (e) {
      debugPrint('[MoWebDavDanmaku] 同名弹幕文件取不到: ${e.runtimeType}');
      return null;
    }
  }

  /// 从另一台摩多取视频旁边的一个文件（由 [MoPeerSync] 设上）。
  static Future<Uint8List?> Function(String videoPath, String name)? peerFetch;

  static Future<Uint8List?> _download(String sibling) async {
    await WebDAVService.instance.initialize();
    final resolved = WebDAVService.instance.resolveMediaPath(sibling);
    if (resolved == null) return null;
    return downloadFrom(resolved.connection, resolved.relativePath);
  }

  /// 从 [connection] 取 [relativePath] 这一个文件；不是 200 时 null。片库记录读 `tvshow.nfo` 也用它。
  static Future<Uint8List?> downloadFrom(WebDAVConnection connection, String relativePath) async {
    final url = WebDAVService.instance.getFileUrl(connection, relativePath);
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      validateStatus: (_) => true,
    ));
    try {
      final response = await webDavAuthenticatedGet(
        dio,
        Uri.parse(url),
        WebDavChallengeAuth(username: connection.username, password: connection.password),
        headers: const {'user-agent': 'Moduo', 'accept': '*/*'},
      );
      final data = response.data;
      if (response.statusCode != 200 || data == null) return null;
      return Uint8List.fromList(data);
    } finally {
      dio.close();
    }
  }
}
