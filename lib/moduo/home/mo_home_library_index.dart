import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/media_source_utils.dart';
import 'package:path/path.dart' as p;
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_store.dart';

/// 读媒体库文件夹里的视频，按所在文件夹分组（首页「最近添加」「还没开始看」
/// 在番剧识别做好之前按文件夹算）。
///
/// 底座的扫描结果只把识别成功的文件写进数据库，摩多默认不连识别服务，
/// 所以这里直接读文件夹。只读本机路径；在后台 isolate 里做，单个来源最多
/// 读 [maxFilesPerRoot] 个视频，不跟随符号链接。
abstract final class MoHomeLibraryIndex {
  static const int maxFilesPerRoot = 20000;
  static const int maxDepth = 6;

  static Future<List<MoLibraryFolder>> scan(List<String> roots) async {
    final local = roots.where((r) => r.trim().isNotEmpty && !_isUri(r)).toList();
    if (local.isEmpty) return const <MoLibraryFolder>[];
    final raw = await Isolate.run(() => _scanSync(local));
    return [
      for (final f in raw)
        MoLibraryFolder(
          path: f.$1,
          name: f.$2,
          videos: f.$3,
          latestModified: DateTime.fromMillisecondsSinceEpoch(f.$4),
        ),
    ];
  }

  /// 摩多媒体库里勾选了扫描目录时，首页的文件夹从库里读：只读数据库，
  /// 不碰硬盘和网络，WebDAV / SMB 的扫描目录也算。一个扫描目录都没勾时返回 null，
  /// 首页照旧读底座的本机媒体库文件夹（[scan]）。
  static Future<List<MoLibraryFolder>?> fromLibrary() async {
    try {
      final store = await (libraryStoreForTest?.call() ?? MoLibraryStore.instance());
      if (!await store.hasRoots()) {
        // 用户在摩多里选过扫描范围（后来全取消了）：照它来，什么都不列，不退回去读底座的文件夹列表。
        return await MoLibraryScope.used() ? const <MoLibraryFolder>[] : null;
      }
      final rows = await store.folders();
      final subjects = {for (final r in rows) if (r.subjectId != null) r.subjectId!};
      final posters = subjects.isEmpty ? const <int, String>{} : await store.posterPaths();
      final totals = subjects.isEmpty ? const <int, int>{} : await store.subjectEpisodeTotals(subjects);
      return [
        for (final r in rows)
          if (r.videos.isNotEmpty)
            MoLibraryFolder(
              path: moParentOf(r.videos.first),
              name: r.name,
              videos: List<String>.of(r.videos)
                ..sort((a, b) => moNaturalCompare(moMediaFileName(a), moMediaFileName(b))),
              latestModified: r.latestModified,
              // 识别出番剧的文件夹换成海报卡。
              series: r.subjectId == null
                  ? null
                  : MoFolderSeries(
                      subjectId: r.subjectId!,
                      title: (r.seriesTitle ?? '').isNotEmpty ? r.seriesTitle! : r.name,
                      posterPath: posters[r.subjectId],
                      totalEpisodes: totals[r.subjectId],
                      episodeNumbers: r.episodeNumbers,
                    ),
            ),
      ];
    } catch (e) {
      debugPrint('[MoHome] 读取摩多媒体库失败，照旧读本机文件夹: $e');
      return null;
    }
  }

  /// 测试用：换掉媒体库。
  @visibleForTesting
  static Future<MoLibraryStore> Function()? libraryStoreForTest;

  /// 一个视频所在文件夹里的全部视频（自然排序）。找「下一集」用。本机直接读；
  /// WebDAV、SMB 列目录（有缓存，见 [siblingsOfWebDav]、[siblingsOfSmb]）；另一台摩多查它给的清单，不联网；
  /// 其他远程来源不找。
  static Future<List<String>> siblingsOf(String filePath) async {
    if (MediaSourceUtils.isNewWebDavPath(filePath)) {
      return siblingsOfWebDav(filePath);
    }
    if (MediaSourceUtils.isNewSmbPath(filePath)) {
      return siblingsOfSmb(filePath);
    }
    if (MoPeerPaths.isPeerPath(filePath)) {
      try {
        return await (await (libraryStoreForTest ?? MoLibraryStore.instance)()).peerSiblings(filePath);
      } catch (_) {
        return const <String>[];
      }
    }
    if (_isUri(filePath)) return const <String>[];
    final parent = moParentOf(filePath);
    if (parent.isEmpty) return const <String>[];
    try {
      final dir = Directory(parent);
      if (!await dir.exists()) return const <String>[];
      final files = <String>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && moIsVideoPath(entity.path)) {
          files.add(entity.path);
        }
      }
      files.sort((a, b) => moNaturalCompare(moMediaFileName(a), moMediaFileName(b)));
      return files;
    } catch (_) {
      return const <String>[];
    }
  }

  /// WebDAV 列目录结果的缓存：每次回到首页都会重算，不能每次都去列。
  static const Duration remoteCacheTtl = Duration(minutes: 10);

  /// 列失败也记一下，这段时间里不再重试（失败时不出下一集卡，不报错）。
  static const Duration remoteFailureTtl = Duration(minutes: 2);

  static final Map<String, (DateTime, List<String>)> _remoteCache =
      <String, (DateTime, List<String>)>{};
  static final Map<String, Future<List<String>>> _remoteInflight =
      <String, Future<List<String>>>{};

  /// 测试用：换掉真正列目录的那一步。返回 null 表示失败。
  @visibleForTesting
  static Future<List<String>?> Function(String filePath)? webDavListerForTest;

  /// 测试用：换掉 SMB 列目录的那一步。返回 null 表示失败。
  @visibleForTesting
  static Future<List<String>?> Function(String filePath)? smbListerForTest;

  @visibleForTesting
  static void clearRemoteCache() {
    _remoteCache.clear();
    _remoteInflight.clear();
  }

  /// WebDAV 视频所在文件夹里的全部视频（`webdav://连接/…`，自然排序）。
  static Future<List<String>> siblingsOfWebDav(String filePath) =>
      _siblingsOfRemote(filePath, 'WebDAV', webDavListerForTest ?? _listWebDav);

  /// SMB 视频所在文件夹里的全部视频（`smb://连接/…`，自然排序）。之前只做了 WebDAV，SMB 来源没有下一集卡。
  static Future<List<String>> siblingsOfSmb(String filePath) =>
      _siblingsOfRemote(filePath, 'SMB', smbListerForTest ?? _listSmb);

  static Future<List<String>> _siblingsOfRemote(
      String filePath, String kind, Future<List<String>?> Function(String) lister) async {
    final parentKey = moNormalizePathKey(moParentOf(filePath));
    if (parentKey.isEmpty) return const <String>[];
    final cached = _remoteCache[parentKey];
    if (cached != null && DateTime.now().isBefore(cached.$1)) return cached.$2;
    final inflight = _remoteInflight[parentKey];
    if (inflight != null) return inflight;
    final future = () async {
      List<String>? listed;
      try {
        listed = await lister(filePath).timeout(const Duration(seconds: 10));
      } catch (e) {
        debugPrint('[MoHome] 读取 $kind 文件夹失败（不出下一集卡）: $e');
        listed = null;
      }
      final value = listed ?? const <String>[];
      _remoteCache[parentKey] = (
        DateTime.now().add(listed == null ? remoteFailureTtl : remoteCacheTtl),
        value,
      );
      return value;
    }();
    _remoteInflight[parentKey] = future;
    try {
      return await future;
    } finally {
      _remoteInflight.remove(parentKey);
    }
  }

  static Future<List<String>?> _listWebDav(String filePath) async {
    await WebDAVService.instance.initialize();
    final resolved = WebDAVService.instance.resolveMediaPath(filePath);
    if (resolved == null) return null;
    final relative = resolved.relativePath.replaceAll(r'\', '/');
    final cut = relative.lastIndexOf('/');
    final parent = cut <= 0 ? '/' : relative.substring(0, cut);
    final entries =
        await WebDAVService.instance.listDirectory(resolved.connection, parent);
    final files = <String>[
      for (final e in entries)
        if (!e.isDirectory && WebDAVService.instance.isVideoFile(e.name))
          MediaSourceUtils.buildWebDavPath(resolved.connection.id, e.path),
    ]..sort((a, b) => moNaturalCompare(moMediaFileName(a), moMediaFileName(b)));
    return files;
  }

  static Future<List<String>?> _listSmb(String filePath) async {
    final parsed = MediaSourceUtils.parseSmbPath(filePath);
    if (parsed == null) return null;
    await SMBService.instance.initialize();
    final connection = SMBService.instance.getConnectionByIdOrName(parsed.connectionName);
    if (connection == null) return null;
    final relative = parsed.relativePath.replaceAll(r'\', '/');
    final cut = relative.lastIndexOf('/');
    if (cut <= 0) return null;   // 共享的根上：不列（和播放器里找下一集一样）
    final entries = await SMBService.instance.listDirectory(connection, relative.substring(0, cut));
    // 连接写法照原路径（新数据是连接 id，旧数据可能是连接名），和观看记录里存的对得上
    return <String>[
      for (final e in entries)
        if (!e.isDirectory && SMBService.instance.isVideoFile(e.name))
          MediaSourceUtils.buildSmbPath(parsed.connectionName, e.path),
    ]..sort((a, b) => moNaturalCompare(moMediaFileName(a), moMediaFileName(b)));
  }

  static bool _isUri(String value) =>
      RegExp(r'^[A-Za-z][A-Za-z0-9+.-]+://').hasMatch(value.trim());
}

/// （文件夹路径，名字，视频，最新修改时间毫秒）
typedef _RawFolder = (String, String, List<String>, int);

List<_RawFolder> _scanSync(List<String> roots) {
  final groups = <String, (String, List<String>, int)>{};
  for (final root in roots) {
    // 媒体库里存的根目录可能是 `D:/a/b`，列出来的子路径就成了 `D:/a/b\c\d.mkv`，
    // 和观看记录里的路径对不上（续播位置查不到）。先换成系统的写法。
    final dir = Directory(p.normalize(root));
    if (!dir.existsSync()) continue;
    var count = 0;
    final rootDepth = _depth(dir.path);
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (count >= MoHomeLibraryIndex.maxFilesPerRoot) break;
        if (entity is! File) continue;
        if (!moIsVideoPath(entity.path)) continue;
        if (_depth(entity.path) - rootDepth > MoHomeLibraryIndex.maxDepth) continue;
        int modified;
        try {
          modified = entity.lastModifiedSync().millisecondsSinceEpoch;
        } catch (_) {
          continue;
        }
        count++;
        final parent = entity.parent.path;
        final key = parent.toLowerCase();
        final existing = groups[key];
        if (existing == null) {
          groups[key] = (parent, <String>[entity.path], modified);
        } else {
          existing.$2.add(entity.path);
          if (modified > existing.$3) {
            groups[key] = (existing.$1, existing.$2, modified);
          }
        }
      }
    } catch (_) {
      // 读不了的文件夹（权限、断开的网络盘）跳过，已经读到的照常用。
    }
  }
  return [
    for (final g in groups.values)
      (
        g.$1,
        moMediaFileName(g.$1),
        (g.$2..sort((a, b) => moNaturalCompare(moMediaFileName(a), moMediaFileName(b)))),
        g.$3,
      ),
  ];
}

int _depth(String path) =>
    path.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).length;
