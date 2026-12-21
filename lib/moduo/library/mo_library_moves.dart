import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:sqflite/sqflite.dart';

/// 一次「改名、搬家」迁移的结果。
@immutable
class MoMoveResult {
  const MoMoveResult({this.files = 0, this.groups = 0, this.playablePaths = const []});

  /// 迁到新路径的文件数。
  final int files;

  /// 照搬了结论的作品组数。
  final int groups;

  /// 观看进度要从哪个播放路径挪到哪个（底座的 `watch_history.db` 按播放路径存）。
  final List<(String, String)> playablePaths;
}

/// 改名、搬家时把文件跟上。
///
/// 新出现的文件去找同一个来源里刚「找不到了」的文件：大小一样（大于 0），修改时间一样（差 2 秒以内；两边都
/// 没有修改时间时，比如 SMB，要文件名一模一样），而且文件名一样、或者解析出的作品名、季、类型和集数一样。
/// 新文件第一次出现的时间和旧文件找不到了的时间相差不超过 [window]。
///
/// **只迁一一对得上的**：一个新文件对得上两个旧文件、或者一个旧文件对得上两个新文件，都不迁，当新文件处理。
/// 不读文件内容、不算哈希。迁的东西：文件的识别结果、单个文件的人工指定、观看进度（由调用方改底座的库）；
/// 新的作品组里八成以上的文件来自同一个旧组、新组还没有结论时，旧组的结论照搬过去。迁完旧行删掉。
extension MoLibraryMoves on MoLibraryStore {
  static const Duration window = MoLibraryMissingRules.keepFor;
  static const int mtimeSlackMs = 2000;
  static const double groupShare = 0.8;

  static const List<String> _columns = [
    'source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'size', 'mtime', 'first_seen', 'missing_since',
    'title', 'season', 'episode', 'kind', 'subject_id', 'series_title', 'episode_id', 'episode_number', 'episode_sort',
    'episode_title', 'episode_wait',
  ];

  Future<MoMoveResult> migrateMoved({DateTime? now}) async {
    final gone = await database.query('files', columns: _columns, where: 'missing_since IS NOT NULL AND $moOwnedHereSql');
    if (gone.isEmpty) return const MoMoveResult();
    final earliest = gone.map((r) => r['missing_since']! as int).reduce((a, b) => a < b ? a : b);
    final fresh = await database.query('files',
        columns: _columns, where: '$moPresentSql AND $moOwnedHereSql AND first_seen >= ?', whereArgs: [earliest - window.inMilliseconds]);
    if (fresh.isEmpty) return const MoMoveResult();

    // 按来源和大小分好（大小不一样的一定不是同一个文件）。
    String keyOf(Map<String, Object?> r) => '${r['source_kind']}|${r['source_id']}|${r['size']}';
    final goneBySource = <String, List<Map<String, Object?>>>{};
    for (final r in gone) {
      goneBySource.putIfAbsent(keyOf(r), () => []).add(r);
    }
    // 两边各自的候选。
    final toOld = <Map<String, Object?>, List<Map<String, Object?>>>{};
    final toNew = <Map<String, Object?>, List<Map<String, Object?>>>{};
    for (final n in fresh) {
      for (final o in goneBySource[keyOf(n)] ?? const <Map<String, Object?>>[]) {
        if (!_sameFile(n, o)) continue;
        toOld.putIfAbsent(n, () => []).add(o);
        toNew.putIfAbsent(o, () => []).add(n);
      }
    }
    final pairs = [
      for (final e in toOld.entries)
        if (e.value.length == 1 && toNew[e.value.single]!.length == 1) (e.key, e.value.single),
    ];
    if (pairs.isEmpty) return const MoMoveResult();

    final paths = <(String, String)>[];
    // 新组 → 迁进来的文件来自哪些旧组（各几个）、迁进来的文件。
    final fromGroups = <String, Map<String, int>>{};
    final movedInto = <String, List<String>>{};
    await database.transaction((txn) async {
      for (final (n, o) in pairs) {
        final kind = n['source_kind']! as String;
        final id = n['source_id']! as String;
        final newRel = n['rel_path']! as String;
        final oldRel = o['rel_path']! as String;
        if (n['subject_id'] == null && o['subject_id'] != null) {
          await txn.update(
            'files',
            {
              for (final c in const ['subject_id', 'series_title', 'episode_id', 'episode_number', 'episode_sort', 'episode_title', 'episode_wait'])
                c: o[c],
            },
            where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
            whereArgs: [kind, id, newRel],
          );
        }
        // 单个文件的人工指定跟着文件走（新路径上已经有的不动）。
        final taken = await txn.query('overrides',
            columns: ['rel_path'], where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, newRel]);
        if (taken.isEmpty) {
          await txn.update('overrides', {'rel_path': newRel},
              where: "source_kind = ? AND source_id = ? AND rel_path = ? AND scope = 'file'", whereArgs: [kind, id, oldRel]);
        }
        await txn.delete('files', where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, oldRel]);
        final sk = MoSourceKind.tryParse(kind);
        if (sk != null) {
          paths.add((
            MoLibrarySources.playablePath(sk, id, o['locator']! as String),
            MoLibrarySources.playablePath(sk, id, n['locator']! as String),
          ));
        }
        final newGroup = '$kind|$id|${moRecognitionGroupDir(n['dir_path']! as String)}';
        final oldGroup = moRecognitionGroupDir(o['dir_path']! as String);
        final counts = fromGroups.putIfAbsent(newGroup, () => {});
        counts[oldGroup] = (counts[oldGroup] ?? 0) + 1;
        movedInto.putIfAbsent(newGroup, () => []).add(newRel);
      }
    });

    // 作品组的结论：新组还没有结论、八成以上的文件来自同一个旧组，照搬。签名只算迁进来的文件：组里另外的新文件
    // 下次识别时按「多了文件」在本机对集。
    var groups = 0;
    for (final e in fromGroups.entries) {
      final parts = e.key.split('|');
      final kind = parts[0];
      final id = parts[1];
      final newDir = parts.sublist(2).join('|');
      final existing = await database.query('groups',
          where: 'source_kind = ? AND source_id = ? AND group_dir = ?', whereArgs: [kind, id, newDir]);
      if (existing.isNotEmpty) continue;
      final present = await _groupFileCount(kind, id, newDir);
      final best = e.value.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (present == 0 || best.value / present < groupShare) continue;
      final old = await database.query('groups',
          where: 'source_kind = ? AND source_id = ? AND group_dir = ?', whereArgs: [kind, id, best.key]);
      if (old.isEmpty) continue;
      final row = Map<String, Object?>.of(old.first)
        ..['group_dir'] = newDir
        ..['files_sig'] = moGroupFilesSignature(movedInto[e.key]!);
      await database.insert('groups', row, conflictAlgorithm: ConflictAlgorithm.ignore);
      groups++;
    }
    return MoMoveResult(files: pairs.length, groups: groups, playablePaths: paths);
  }

  /// 这个作品组里还在的视频数。
  Future<int> _groupFileCount(String kind, String id, String groupDir) async {
    final rows = await database.query('files',
        columns: ['dir_path'],
        where: "source_kind = ? AND source_id = ? AND $moPresentSql AND (dir_path = ? OR dir_path LIKE ? ESCAPE '!')",
        whereArgs: [kind, id, groupDir, '${groupDir.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}/%']);
    return rows.where((r) => moRecognitionGroupDir(r['dir_path']! as String) == groupDir).length;
  }

  static bool _sameFile(Map<String, Object?> n, Map<String, Object?> o) {
    final size = n['size'] as int?;
    if (size == null || size <= 0 || o['size'] != size) return false;
    final nm = n['mtime'] as int?;
    final om = o['mtime'] as int?;
    final sameName = n['name'] == o['name'];
    if (nm == null || om == null) {
      // 没有修改时间（SMB）：两边都没有，而且文件名一模一样才算。
      if (nm != null || om != null || !sameName) return false;
    } else if ((nm - om).abs() > mtimeSlackMs) {
      return false;
    }
    final firstSeen = n['first_seen']! as int;
    final since = o['missing_since']! as int;
    if ((firstSeen - since).abs() > window.inMilliseconds) return false;
    if (firstSeen < (o['first_seen']! as int)) return false;
    if (sameName) return true;
    String norm(Object? t) => (t as String? ?? '').trim().toLowerCase();
    return norm(n['title']).isNotEmpty &&
        norm(n['title']) == norm(o['title']) &&
        n['episode'] != null &&
        n['episode'] == o['episode'] &&
        n['season'] == o['season'] &&
        n['kind'] == o['kind'];
  }
}
