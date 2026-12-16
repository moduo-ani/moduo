import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/constants/media_extensions.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/services/remote_subtitle_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:nipaplay/utils/webdav_http_auth.dart';
import 'package:path/path.dart' as p;

/// WebDAV 视频旁的字体包（`Fonts\`）。
///
/// 本机播放时 libmpv 自己会加载视频旁的 `fonts` 文件夹；WebDAV 视频走的是应用
/// 的本机代理地址，内核看不到那个文件夹，外挂 ASS 用到的字体就回退成了系统字体。
/// 这里把字体下载到
/// `<数据目录>/moduo_webdav_fonts/<文件夹的哈希>/`，原名保存，播放器的
/// `sub-fonts-dir` 指过去（SubtitleManager 预取远程字体那一段做）。
///
/// 只在自动加载了外挂 ASS / SSA 时才下载；同一个文件夹下载过、大小没变的不再下。
abstract final class MoWebDavFonts {
  /// 视频旁边算字体包的子文件夹名（大小写不敏感）。
  static const Set<String> folderNames = <String>{
    'fonts',
    'font',
    '字体',
    '字體',
    'attachments',
  };

  /// 一个文件夹的字体最多下这么多（超过就不下，回退系统字体）。
  static const int maxFolderBytes = 2 * 1024 * 1024 * 1024;

  /// 所有文件夹的字体缓存总共留这么多，超过时删最久没用的文件夹。
  static const int maxCacheBytes = 3 * 1024 * 1024 * 1024;

  /// 列出 [webDavPath]（`webdav://连接/…/视频`）旁边字体包里的字体。
  static Future<List<RemoteFontCandidate>> listForVideo(String webDavPath) async {
    try {
      await WebDAVService.instance.initialize();
      final resolved = WebDAVService.instance.resolveMediaPath(webDavPath);
      if (resolved == null) return const [];
      final directory = _parent(resolved.relativePath);
      final entries = await WebDAVService.instance
          .listDirectoryAll(resolved.connection, directory);
      final fontFolders = entries.where((e) =>
          e.isDirectory && folderNames.contains(e.name.trim().toLowerCase()));
      final cacheDir = await _cacheDirFor(resolved.connection, directory);
      final result = <RemoteFontCandidate>[];
      var total = 0;
      for (final folder in fontFolders) {
        final files = await WebDAVService.instance
            .listDirectoryAll(resolved.connection, folder.path);
        for (final file in files) {
          if (file.isDirectory) continue;
          final ext = p.extension(file.name).toLowerCase();
          if (!fontExtensions.contains(ext) && ext != '.otc') continue;
          total += file.size ?? 0;
          result.add(RemoteFontCandidate(
            shareId: '',
            fileName: file.name,
            fontUri: Uri.file(p.join(cacheDir.path, _safeName(file.name))),
            authorizationHeader: null,
            isLikelyMatch: true,
            name: file.name,
            extension: ext,
            moWebDavConnection: resolved.connection,
            moWebDavPath: file.path,
            moFileSize: file.size,
          ));
        }
      }
      if (total > maxFolderBytes) {
        debugPrint('[MoWebDavFonts] 字体包 ${total ~/ (1024 * 1024)} MB，超过上限，不下载');
        return const [];
      }
      if (result.isNotEmpty) {
        debugPrint('[MoWebDavFonts] 视频旁的字体包里有 ${result.length} 个字体');
        // 记一下用过的时间，清理缓存时按它排。
        await File(p.join(cacheDir.path, '.last_used'))
            .writeAsString(DateTime.now().toIso8601String());
        unawaited(_trimCache(keep: cacheDir.path));
      }
      return result;
    } catch (e) {
      debugPrint('[MoWebDavFonts] 列出字体失败: $e');
      return const [];
    }
  }

  /// 下载一个字体（已经下过、大小一样时直接用），返回本地路径。
  static Future<String> ensureCached(RemoteFontCandidate candidate) async {
    final connection = candidate.moWebDavConnection!;
    final target = File(candidate.fontUri.toFilePath());
    final expected = candidate.moFileSize;
    if (await target.exists()) {
      final size = await target.length();
      if (size > 0 && (expected == null || expected <= 0 || size == expected)) {
        return target.path;
      }
    }
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.downloading');
    final url = WebDAVService.instance
        .getFileUrl(connection, candidate.moWebDavPath!);
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 120),
    ));
    try {
      final response = await webDavAuthenticatedGet(
        dio,
        Uri.parse(url),
        WebDavChallengeAuth(
          username: connection.username,
          password: connection.password,
        ),
        headers: const {'user-agent': 'Moduo', 'accept': '*/*'},
      );
      final status = response.statusCode ?? 0;
      final data = response.data;
      if ((status != 200 && status != 206) || data == null || data.isEmpty) {
        throw Exception('WebDAV 字体下载失败 (HTTP $status)');
      }
      await tmp.writeAsBytes(data, flush: true);
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
      return target.path;
    } finally {
      dio.close();
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
    }
  }

  static String _parent(String relativePath) {
    final normalized = relativePath.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    if (index <= 0) return '/';
    return normalized.substring(0, index);
  }

  static Future<Directory> _cacheDirFor(
    WebDAVConnection connection,
    String directory,
  ) async {
    final base = await StorageService.getAppStorageDirectory();
    final key = sha1
        .convert(utf8.encode('${connection.id}|$directory'))
        .toString()
        .substring(0, 16);
    final dir = Directory(p.join(base.path, 'moduo_webdav_fonts', key));
    await dir.create(recursive: true);
    return dir;
  }

  /// 文件名里不能用的字符换掉（地址里的名字可能还带百分号编码）。
  static String _safeName(String name) {
    final decoded = moMediaFileName(name);
    final cleaned = decoded.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
    return cleaned.isEmpty ? 'font' : cleaned;
  }

  static Future<void> _trimCache({required String keep}) async {
    try {
      final base = await StorageService.getAppStorageDirectory();
      final root = Directory(p.join(base.path, 'moduo_webdav_fonts'));
      if (!await root.exists()) return;
      final folders = <(Directory, int, DateTime)>[];
      var total = 0;
      await for (final entity in root.list()) {
        if (entity is! Directory) continue;
        var size = 0;
        var newest = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final f in entity.list()) {
          if (f is! File) continue;
          final stat = await f.stat();
          size += stat.size;
          if (stat.modified.isAfter(newest)) newest = stat.modified;
        }
        total += size;
        folders.add((entity, size, newest));
      }
      if (total <= maxCacheBytes) return;
      folders.sort((a, b) => a.$3.compareTo(b.$3));
      for (final (dir, size, _) in folders) {
        if (total <= maxCacheBytes) break;
        if (p.equals(dir.path, keep)) continue;
        await dir.delete(recursive: true);
        total -= size;
      }
    } catch (e) {
      debugPrint('[MoWebDavFonts] 清理字体缓存失败: $e');
    }
  }
}
