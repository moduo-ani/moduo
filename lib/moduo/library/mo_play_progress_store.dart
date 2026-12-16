import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/services/playback_position_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// 摩多自己存的播放进度。
///
/// 表 `play_progress`（片库的库，第 10 版）一行一个进度，两把键：
/// - **集** `ep:<集 id>`：认出是番剧某一集的文件写这一行，几个版本、几个来源共用；
/// - **文件**：所有视频都写。键是内容指纹 `fp:<大小>:<修改时间（UTC 秒）>`，本机和 WebDAV 上的同一份、改了名的都对得上；
///   大小为 0、拿不到修改时间、或者片库里另有一个名字不同但大小和修改时间都一样的文件（撞指纹）时，退回
///   `path:<来源>|<相对路径>`。不读文件内容。
///
/// 写：底座观看记录库每写一条（[WatchHistoryDatabase.onWritten]），按播放路径对上片库里的文件，镜像一份（同一个文件
/// 2 秒内只写最后一次）。第一次用时把底座现有的观看记录导一遍。底座的库照旧写、只读不改。
class MoPlayProgressStore {
  MoPlayProgressStore._(this._store);

  final MoLibraryStore _store;
  Database get _db => _store.database;

  static MoPlayProgressStore? _instance;
  static Future<MoPlayProgressStore>? _opening;

  static Future<MoPlayProgressStore> instance() {
    final existing = _instance;
    if (existing != null) return Future.value(existing);
    return _opening ??= () async {
      final s = MoPlayProgressStore._(await MoLibraryStore.instance());
      try {
        await s.importHistoryOnce(await WatchHistoryDatabase.instance.getAllWatchHistory());
      } catch (e) {
        debugPrint('[MoPlayProgress] 导入观看记录失败: ${e.runtimeType}');
      }
      return _instance = s;
    }();
  }

  /// 测试用：直接拿一个库（不导入）。
  @visibleForTesting
  static MoPlayProgressStore forStore(MoLibraryStore store) => MoPlayProgressStore._(store);

  @visibleForTesting
  static void debugReset() {
    _instance = null;
    _opening = null;
    _timers.forEach((_, t) => t.cancel());
    _timers.clear();
    _pending.clear();
  }

  /// flutter test 里不碰真的库（要测的用 [forStore]）。
  static bool get _inTest => Platform.environment['FLUTTER_TEST'] == 'true';

  // ------------------------------------------------------------------ 挂钩

  /// 启动时装上：底座每写一条观看记录就镜像一份。
  static void attach() {
    if (_inTest) return;
    WatchHistoryDatabase.onWritten = _onWritten;
    ModuoServices.resumePosition = resumeForOpening;
    unawaited(instance());
  }

  static final Map<String, WatchHistoryItem> _pending = {};
  static final Map<String, Timer> _timers = {};
  static final Map<String, DateTime> _lastWrite = {};

  /// 同一个播放路径 2 秒内只写最后一次（播放时底座每 10 秒、暂停和停下时各写一次）。
  static void _onWritten(WatchHistoryItem item) {
    final key = moNormalizePathKey(item.filePath);
    final last = _lastWrite[key];
    final now = DateTime.now();
    if (last == null || now.difference(last) >= const Duration(seconds: 2)) {
      _lastWrite[key] = now;
      unawaited(_mirror(item));
      return;
    }
    _pending[key] = item;
    _timers[key] ??= Timer(const Duration(seconds: 2) - now.difference(last), () {
      _timers.remove(key);
      final p = _pending.remove(key);
      if (p == null) return;
      _lastWrite[key] = DateTime.now();
      unawaited(_mirror(p));
    });
  }

  static Future<void> _mirror(WatchHistoryItem item) async {
    try {
      await (await instance()).record(item);
    } catch (e) {
      debugPrint('[MoPlayProgress] 记进度失败: ${e.runtimeType}');
    }
  }

  // ------------------------------------------------------------------ 键

  static String episodeKey(int episodeId) => 'ep:$episodeId';
  static String pathKey(MoSourceRef source, String relPath) => 'path:${source.key}|$relPath';

  /// 内容指纹：大小加修改时间（UTC 秒；WebDAV 给的只到秒，本机的更细，抹到秒才对得上）。大小为 0、没有时间的没有指纹。
  static String? fingerprint(int? size, int? mtimeMs) {
    if (size == null || size <= 0 || mtimeMs == null) return null;
    return 'fp:$size:${(mtimeMs / 1000).floor()}';
  }

  /// 片库里的这些文件各自的「文件」键。撞指纹（另有一个在库里、名字不同、大小和修改时间到秒都一样的文件）的退回按路径。
  Future<Map<String, String>> fileKeys(List<MoLibraryFileRef> files) async {
    final out = <String, String>{};
    final sizes = {for (final f in files) if (fingerprint(f.size, f.mtimeMs) != null) f.size!};
    final namesByPrint = <String, Set<String>>{};
    final list = sizes.toList();
    for (var i = 0; i < list.length; i += 400) {
      final chunk = list.sublist(i, i + 400 > list.length ? list.length : i + 400);
      final rows = await _db.query('files',
          columns: ['size', 'mtime', 'name'],
          where: 'size IN (${List.filled(chunk.length, '?').join(',')}) AND mtime IS NOT NULL AND $moPresentSql',
          whereArgs: chunk);
      for (final r in rows) {
        final fp = fingerprint(r['size'] as int?, r['mtime'] as int?);
        if (fp != null) (namesByPrint[fp] ??= {}).add((r['name'] as String?) ?? '');
      }
    }
    for (final f in files) {
      final fp = fingerprint(f.size, f.mtimeMs);
      final names = fp == null ? null : namesByPrint[fp];
      final clash = names != null && names.any((n) => n != f.name);
      out[f.id] = fp == null || clash ? pathKey(f.source, f.relPath) : fp;
    }
    return out;
  }

  // ------------------------------------------------------------------ 对上片库

  /// 播放路径对上片库里的文件（在库里的那些）：先按文件名缩小，再比规范化后的播放路径。对不上返回 null。
  Future<MoLibraryFileRef?> fileOf(String playablePath) async {
    final norm = moNormalizePathKey(playablePath);
    final name = playablePath.split(RegExp(r'[\\/]')).last;
    if (name.isEmpty) return null;
    final rows = await _db.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'name', 'locator', 'size', 'mtime', 'subject_id', 'episode_id'],
        where: 'name = ? AND $moPresentSql',
        whereArgs: [name]);
    for (final r in rows) {
      final f = MoLibraryFileRef.fromRow(r);
      if (f != null && moNormalizePathKey(f.playablePath) == norm) return f;
    }
    return null;
  }

  // ------------------------------------------------------------------ 写

  /// 记一条（底座写观看记录时、导入时）。对不上片库的不记。同一把键以最近写的为准。
  Future<void> record(WatchHistoryItem item) async {
    final f = await fileOf(item.filePath);
    if (f == null) return;
    final keys = await fileKeys([f]);
    await _upsertAll([
      keys[f.id]!,
      if (f.episodeId != null && f.subjectId != null) episodeKey(f.episodeId!),
    ], item, f);
  }

  Future<void> _upsertAll(List<String> keys, WatchHistoryItem item, MoLibraryFileRef f) async {
    final batch = _db.batch();
    for (final key in keys) {
      batch.rawInsert('''
        INSERT INTO play_progress(key, position_ms, duration_ms, completed, updated_at, last_source, last_rel, subject_id)
        VALUES(?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET
          position_ms = excluded.position_ms, duration_ms = excluded.duration_ms, completed = excluded.completed,
          updated_at = excluded.updated_at, last_source = excluded.last_source, last_rel = excluded.last_rel,
          subject_id = excluded.subject_id
        WHERE excluded.updated_at >= play_progress.updated_at''', [
        key,
        item.lastPosition,
        item.duration,
        moHistoryCompleted(item) ? 1 : 0,
        item.lastWatchTime.millisecondsSinceEpoch,
        f.source.key,
        f.relPath,
        key.startsWith('ep:') ? f.subjectId : null,
      ]);
    }
    await batch.commit(noResult: true);
  }

  /// 第一次用时把底座的观看记录导一遍（对不上片库的跳过）。导过记一笔，不重复导。
  Future<int> importHistoryOnce(List<WatchHistoryItem> history) async {
    final done = await _db.query('app_meta', where: 'key = ?', whereArgs: ['play_progress_imported']);
    if (done.isNotEmpty) return 0;
    var n = 0;
    for (final h in history) {
      if (!moHistoryStarted(h) && !moHistoryCompleted(h)) continue;
      final f = await fileOf(h.filePath);
      if (f == null) continue;
      final keys = await fileKeys([f]);
      await _upsertAll([keys[f.id]!, if (f.episodeId != null && f.subjectId != null) episodeKey(f.episodeId!)], h, f);
      n++;
    }
    await _db.insert('app_meta', {'key': 'play_progress_imported', 'value': '${DateTime.now().millisecondsSinceEpoch}'},
        conflictAlgorithm: ConflictAlgorithm.replace);
    debugPrint('[MoPlayProgress] 从观看记录导入 $n 条');
    return n;
  }

  // ------------------------------------------------------------------ 读

  Future<Map<String, MoProgressRow>> rows(Iterable<String> keys) async {
    final list = keys.toSet().toList();
    final out = <String, MoProgressRow>{};
    for (var i = 0; i < list.length; i += 400) {
      final chunk = list.sublist(i, i + 400 > list.length ? list.length : i + 400);
      final rs = await _db.query('play_progress', where: 'key IN (${List.filled(chunk.length, '?').join(',')})', whereArgs: chunk);
      for (final r in rs) {
        final row = MoProgressRow.fromRow(r);
        out[row.key] = row;
      }
    }
    return out;
  }

  /// 这几部番各集的「集」那一行：番 → 集 id → 进度（概览「接着看」用）。
  Future<Map<int, Map<int, MoProgressRow>>> episodeRowsOf(Set<int> subjects) async {
    final out = <int, Map<int, MoProgressRow>>{};
    final list = subjects.toList();
    for (var i = 0; i < list.length; i += 400) {
      final chunk = list.sublist(i, i + 400 > list.length ? list.length : i + 400);
      final rs = await _db.query('play_progress',
          where: "key LIKE 'ep:%' AND subject_id IN (${List.filled(chunk.length, '?').join(',')})", whereArgs: chunk);
      for (final r in rs) {
        final row = MoProgressRow.fromRow(r);
        final ep = int.tryParse(row.key.substring(3));
        final sid = r['subject_id'] as int?;
        if (ep != null && sid != null) (out[sid] ??= {})[ep] = row;
      }
    }
    return out;
  }

  /// 一个文件打开时从哪接着放：认出的看这一集，没认出的看这个文件（指纹）。
  ///
  /// 续播规则（和「算看完」分开）：只看最近一次停在哪，离结尾不到 15 秒、或者已经播到结尾才从头放；
  /// 同一个文件再开、换一个版本或来源开，结果一样。最近一次就是在这个文件上看的，用播放器按路径记的位置（[ownPosition]：
  /// 每次暂停、停下都记，比观看记录新）；在别的文件上看的，用这一集（没认出的是这个文件）那一行的位置。对不上片库、
  /// 没有记录返回 null（播放器照它原来的找）。
  Future<int?> resumeFor(String playablePath, {Future<int?> Function(String path)? ownPosition}) async {
    final f = await fileOf(playablePath);
    if (f == null) return null;
    final key = f.episodeId != null && f.subjectId != null ? episodeKey(f.episodeId!) : (await fileKeys([f]))[f.id]!;
    final row = (await rows([key]))[key];
    if (row == null) return null;
    var position = row.positionMs;
    if (row.lastSource == f.source.key && row.lastRel == f.relPath && ownPosition != null) {
      position = await ownPosition(playablePath) ?? position;
    }
    return resumeFrom(position, row.durationMs);
  }

  /// 停在 [positionMs] 时从哪接着放：离结尾不到 15 秒（[moCompletionTailToleranceMs]）或已经到结尾，从头（0）。
  static int resumeFrom(int positionMs, int durationMs) {
    if (positionMs <= 0) return 0;
    if (durationMs > 0 && positionMs >= durationMs - moCompletionTailToleranceMs) return 0;
    return positionMs;
  }

  /// 播放器按路径记的位置（底座的 `video_positions`，[PlaybackPositionStore] 写的那份）；没记过返回 null。
  static Future<int?> playerPosition(String path) async {
    await PlaybackPositionStore.instance.flush();
    final raw = (await SharedPreferences.getInstance()).getString('video_positions');
    if (raw == null) return null;
    final v = (jsonDecode(raw) as Map)[path];
    return v is num ? v.toInt() : null;
  }

  /// [resumeFor] 给播放器取续播位置用的版本（[ModuoServices.resumePosition]）：出错、超时、测试里都返回 null，不挡打开。
  static Future<int?> resumeForOpening(String playablePath) async {
    if (_inTest) return null;
    try {
      final ms = await (await instance()).resumeFor(playablePath, ownPosition: playerPosition).timeout(const Duration(seconds: 2));
      if (ms != null) debugPrint('[MoPlayProgress] 续播位置（摩多的进度）: $ms ms');
      return ms;
    } catch (e) {
      debugPrint('[MoPlayProgress] 查续播位置失败: ${e.runtimeType}');
      return null;
    }
  }
}

/// 片库里的一个文件，算键用。
@immutable
class MoLibraryFileRef {
  const MoLibraryFileRef({
    required this.source,
    required this.relPath,
    required this.name,
    required this.playablePath,
    this.size,
    this.mtimeMs,
    this.subjectId,
    this.episodeId,
  });

  final MoSourceRef source;
  final String relPath;
  final String name;
  final String playablePath;
  final int? size;
  final int? mtimeMs;
  final int? subjectId;
  final int? episodeId;

  String get id => '${source.key}|$relPath';

  static MoLibraryFileRef? fromRow(Map<String, Object?> r) {
    final kind = MoSourceKind.tryParse(r['source_kind']! as String);
    if (kind == null) return null;
    final id = r['source_id']! as String;
    return MoLibraryFileRef(
      source: MoSourceRef(kind, id),
      relPath: r['rel_path']! as String,
      name: (r['name'] as String?) ?? '',
      playablePath: MoLibrarySources.playablePath(kind, id, r['locator']! as String),
      size: r['size'] as int?,
      mtimeMs: r['mtime'] as int?,
      subjectId: r['subject_id'] as int?,
      episodeId: r['episode_id'] as int?,
    );
  }
}

/// `play_progress` 的一行。
@immutable
class MoProgressRow {
  const MoProgressRow({
    required this.key,
    required this.positionMs,
    required this.durationMs,
    required this.completed,
    required this.updatedAt,
    this.lastSource,
    this.lastRel,
  });

  final String key;
  final int positionMs;
  final int durationMs;
  final bool completed;
  final DateTime updatedAt;
  final String? lastSource;
  final String? lastRel;

  double get progress => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  static MoProgressRow fromRow(Map<String, Object?> r) => MoProgressRow(
        key: r['key']! as String,
        positionMs: (r['position_ms'] as int?) ?? 0,
        durationMs: (r['duration_ms'] as int?) ?? 0,
        completed: r['completed'] == 1,
        updatedAt: DateTime.fromMillisecondsSinceEpoch((r['updated_at'] as int?) ?? 0),
        lastSource: r['last_source'] as String?,
        lastRel: r['last_rel'] as String?,
      );
}
