import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/remote/mo_path_guard.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

/// 这台电脑的编号：第一次用到时随机生成，记在设置里。别的摩多靠它认出是同一台（换了 IP、删了再加都不变）。
abstract final class MoDeviceId {
  static const String key = 'moduo_device_id';
  static final RegExp _valid = RegExp(r'^[0-9a-f]{32}$');
  static Future<String>? _loading;

  static bool isValid(String? value) => value != null && _valid.hasMatch(value);

  static Future<String> get() => _loading ??= () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final saved = prefs.getString(key);
          if (isValid(saved)) return saved!;
          final random = Random.secure();
          final id = [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
          await prefs.setString(key, id);
          return id;
        } catch (_) {
          _loading = null;
          rethrow;
        }
      }();

  @visibleForTesting
  static void debugReset() => _loading = null;
}

/// 给别的摩多用的媒体库接口（挂在 `/api/moduo/library/`，都要访问令牌）：
///
/// - `GET status`：设备编号、正在不在扫描、识别做完没有；
/// - `GET index`：本机文件夹里的全部视频和识别结果，带 ETag，没变时回 304；
/// - `GET browse?path=`：现列一层文件夹（子文件夹、视频、字幕这类和播放有关的文件），和这台电脑自己的来源目录一样；
/// - `POST rescan`：重新扫描本机文件夹，马上返回，进展看 `status`；
/// - `GET sidecar?path=&name=`：视频旁边的一个字幕或弹幕文件。
///
/// 只给本机文件夹里的：这台电脑自己连着的 WebDAV、SMB 不转给别人。
class MoLibraryApi {
  MoLibraryApi({
    Future<MoLibraryStore> Function()? store,
    MoLibraryScanner? scanner,
    MoLibraryRecognition? recognition,
    Future<String> Function()? deviceId,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _scannerOf = scanner,
        _recognitionOf = recognition,
        _deviceId = deviceId ?? MoDeviceId.get {
    router
      ..get('/status', _status)
      ..get('/index', _index)
      ..get('/browse', _browse)
      ..post('/rescan', _rescan)
      ..get('/sidecar', _sidecar);
  }

  /// 接口版本，写在 `/api/info` 的 `libraryApi` 里。以后改了格式、旧的一方读不了时才加一。
  static const int version = 1;

  /// 旁挂文件最大多少。
  static const int maxSidecarBytes = 32 * 1024 * 1024;

  /// 旁挂文件的扩展名：字幕和弹幕。
  static const Set<String> sidecarExtensions = {...moSubtitleExtensions, 'xml', 'json'};

  final Router router = Router();
  final Future<MoLibraryStore> Function() _storeOf;
  final MoLibraryScanner? _scannerOf;
  final MoLibraryRecognition? _recognitionOf;
  final Future<String> Function() _deviceId;
  static final MoPathGuard _guard = MoPathGuard();

  MoLibraryScanner get _scanner => _scannerOf ?? MoLibraryScanner.instance;
  MoLibraryRecognition get _recognition => _recognitionOf ?? MoLibraryRecognition.instance;

  static Future<String>? _appVersion;

  /// `/api/info` 里的应用版本；读不到时是空串。
  static Future<String> appVersion() => _appVersion ??= () async {
        try {
          return (await PackageInfo.fromPlatform()).version;
        } catch (_) {
          _appVersion = null;
          return '';
        }
      }();

  Future<List<MoScanRoot>> _localRoots(MoLibraryStore store) async =>
      [for (final r in await store.roots()) if (r.source.kind == MoSourceKind.local) r];

  Future<Response> _status(Request request) async {
    try {
      return _json({
        'success': true,
        'deviceId': await _deviceId(),
        'scanning': _scanner.isScanning,
        'recognizing': _recognition.isRunning || _recognition.isScheduled,
      });
    } catch (e) {
      return _failed('status', e);
    }
  }

  Future<Response> _index(Request request) async {
    try {
      final store = await _storeOf();
      final roots = await _localRoots(store);
      final body = utf8.encode(json.encode({
        'success': true,
        'libraryApi': version,
        'deviceId': await _deviceId(),
        'separator': p.separator,
        'roots': [
          for (final r in roots)
            {
              'id': r.id,
              'name': nameOf(r.locator),
              'locator': r.locator,
              if (r.lastScanAt != null) 'lastScanAt': r.lastScanAt!.millisecondsSinceEpoch,
              'videoCount': await store.videoCount(r),
            },
        ],
        'files': await _files(store, roots),
      }));
      final etag = '"${sha1.convert(body)}"';
      final headers = {'etag': etag, 'cache-control': 'no-cache'};
      final known = request.headers[HttpHeaders.ifNoneMatchHeader];
      if (known != null && known.split(',').map((e) => e.trim()).contains(etag)) {
        return Response.notModified(headers: headers);
      }
      final zip = (request.headers[HttpHeaders.acceptEncodingHeader] ?? '').toLowerCase().contains('gzip');
      return Response.ok(zip ? gzip.encode(body) : body, headers: {
        ...headers,
        'content-type': 'application/json; charset=utf-8',
        'vary': 'accept-encoding',
        if (zip) 'content-encoding': 'gzip',
      });
    } catch (e) {
      return _failed('index', e);
    }
  }

  /// 每个扫描目录下还在的视频，相对路径从扫描目录算起，用 `/` 隔开。
  Future<List<Map<String, Object?>>> _files(MoLibraryStore store, List<MoScanRoot> roots) async {
    final rows = await store.database.query('files',
        columns: [
          'source_id', 'rel_path', 'size', 'mtime', 'first_seen', 'subject_id', 'series_title', //
          'episode_id', 'episode_number', 'episode_sort', 'episode_title',
        ],
        where: 'source_kind = ? AND $moPresentSql',
        whereArgs: [MoSourceKind.local.name],
        orderBy: 'source_id, rel_path');
    final bySource = <String, List<MoScanRoot>>{};
    for (final r in roots) {
      (bySource[r.source.id] ??= []).add(r);
    }
    final out = <Map<String, Object?>>[];
    for (final row in rows) {
      final rel = row['rel_path']! as String;
      for (final root in bySource[row['source_id']] ?? const <MoScanRoot>[]) {
        if (!root.covers(rel)) continue;
        out.add({
          'root': root.id,
          'rel': root.relPath.isEmpty ? rel : rel.substring(root.relPath.length + 1),
          for (final (column, name) in _columns)
            if (row[column] != null) name: row[column],
        });
        break;
      }
    }
    return out;
  }

  static const List<(String, String)> _columns = [
    ('size', 'size'),
    ('mtime', 'mtime'),
    ('first_seen', 'firstSeen'),
    ('subject_id', 'subjectId'),
    ('series_title', 'seriesTitle'),
    ('episode_id', 'episodeId'),
    ('episode_number', 'episodeNumber'),
    ('episode_sort', 'episodeSort'),
    ('episode_title', 'episodeTitle'),
  ];

  /// 扫描目录的名字：最后一层文件夹；盘根写盘符。
  static String nameOf(String locator, {p.Context? context}) {
    final base = (context ?? p.context).basename(locator);
    return base.isEmpty ? locator : base;
  }

  Future<Response> _browse(Request request) async {
    final path = request.url.queryParameters['path']?.trim() ?? '';
    if (path.isEmpty) return _error(HttpStatus.badRequest, 'bad_request');
    try {
      final roots = [for (final r in await _localRoots(await _storeOf())) r.locator];
      if (!await _guard.allows(path, roots)) return _error(HttpStatus.forbidden, 'path_not_allowed');
      final dir = p.normalize(path);
      if (!await Directory(dir).exists()) return _error(HttpStatus.notFound, 'not_found');
      final entries = await MoLocalLister(MoSourceRef(MoSourceKind.local, dir)).listAll(dir);
      return _json({
        'success': true,
        'entries': [
          for (final e in entries)
            if (e.isDirectory || moIsLibraryVideoName(e.name) || moIsPlaybackSideFileName(e.name))
              {
                'name': e.name,
                'dir': e.isDirectory,
                if (!e.isDirectory && e.size != null) 'size': e.size,
                if (e.modified != null) 'mtime': e.modified!.millisecondsSinceEpoch,
              },
        ],
      });
    } catch (e) {
      return _failed('browse', e);
    }
  }

  Future<Response> _rescan(Request request) async {
    try {
      final sources = {for (final r in await _localRoots(await _storeOf())) r.source};
      for (final s in sources) {
        // 认识别的那一步由扫描完成的通知带起来，和在这台电脑上点「立即扫描」一样。
        unawaited(_scanner.scan(only: s).then<void>((_) {}, onError: (Object e) {
          debugPrint('[MoLibraryApi] 重新扫描出错：${e.runtimeType}');
        }));
      }
      return _json({'success': true, 'started': sources.isNotEmpty});
    } catch (e) {
      return _failed('rescan', e);
    }
  }

  Future<Response> _sidecar(Request request) async {
    final path = request.url.queryParameters['path']?.trim() ?? '';
    final name = request.url.queryParameters['name']?.trim() ?? '';
    if (path.isEmpty || !plainName(name)) return _error(HttpStatus.badRequest, 'bad_request');
    final ext = p.extension(name).toLowerCase();
    if (ext.isEmpty || !sidecarExtensions.contains(ext.substring(1))) return _error(HttpStatus.forbidden, 'type_not_allowed');
    try {
      final roots = [for (final r in await _localRoots(await _storeOf())) r.locator];
      // 先看视频在不在媒体库里（不在的一律拒绝，不透露它存不存在），再看要的那个文件的真实位置。
      if (!await _guard.allows(path, roots)) return _error(HttpStatus.forbidden, 'path_not_allowed');
      final file = File(p.join(p.dirname(p.normalize(path)), name));
      if (!await file.exists()) return _error(HttpStatus.notFound, 'not_found');
      if (!await _guard.allows(file.path, roots)) return _error(HttpStatus.forbidden, 'path_not_allowed');
      final size = await file.length();
      if (size > maxSidecarBytes) return _error(HttpStatus.requestEntityTooLarge, 'too_large');
      return Response.ok(file.openRead(), headers: {
        'content-type': 'application/octet-stream',
        'content-length': '$size',
        'cache-control': 'no-cache',
        'x-content-type-options': 'nosniff',
      });
    } catch (e) {
      return _failed('sidecar', e);
    }
  }

  /// 只是一个文件名：不带文件夹、盘符、数据流（`a.xml:b`），也不是 `.`、`..`。
  static bool plainName(String name) =>
      name.isNotEmpty && name != '.' && name != '..' && !RegExp(r'[/\\:\x00-\x1f]').hasMatch(name);

  static const Map<String, String> _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

  static Response _json(Object body) => Response.ok(json.encode(body), headers: _jsonHeaders);

  static Response _error(int status, String code) =>
      Response(status, body: json.encode({'success': false, 'error': code}), headers: _jsonHeaders);

  static Response _failed(String what, Object e) {
    debugPrint('[MoLibraryApi] $what 出错：${e.runtimeType}');
    return _error(HttpStatus.internalServerError, 'failed');
  }
}
