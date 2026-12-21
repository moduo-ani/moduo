import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:sqflite/sqflite.dart';

/// 文件夹看法的一个**作品文件夹**：扫描时当成一部作品的那个文件夹（识别的作品组，
/// [moRecognitionGroupDir]）。「Season 2」「BD」这类子文件夹算在它里面。
@immutable
class MoFolderSummary {
  const MoFolderSummary({
    required this.source,
    required this.groupDir,
    required this.files,
    required this.recognized,
    required this.bytes,
    this.subjects = const {},
  });

  final MoSourceRef source;

  /// 来源里的相对路径；直接放在来源根下的文件是空串。
  final String groupDir;
  final int files;

  /// 认出了番的文件数。
  final int recognized;
  final int bytes;

  /// 里面认出来的番（条目 id → 番名、文件数）。
  final Map<int, ({String title, int files})> subjects;

  int get unrecognized => files - recognized;
  int get subjectCount => subjects.length;

  /// 里面只有一部番时是它。
  int? get subjectId => subjects.length == 1 ? subjects.keys.single : null;
  String? get subjectTitle => subjects.length == 1 ? subjects.values.single.title : null;

  /// 所在的目录（中栏按它分组）；放在来源根下的是空串。
  String get parentDir {
    final i = groupDir.lastIndexOf('/');
    return i < 0 ? '' : groupDir.substring(0, i);
  }

  /// 文件夹自己的名字；来源根下的文件是空串（界面写「根目录下的文件」）。
  String get folderName => groupDir.substring(groupDir.lastIndexOf('/') + 1);

  String get key => moFolderKey(source, groupDir);
}

/// 一个作品文件夹的键：`kind|id|groupDir`。
String moFolderKey(MoSourceRef source, String groupDir) => '${source.key}|$groupDir';

/// 拆开 [moFolderKey]。
({MoSourceKind kind, String id, String groupDir})? moParseFolderKey(String key) {
  final a = key.indexOf('|');
  if (a < 0) return null;
  final b = key.indexOf('|', a + 1);
  if (b < 0) return null;
  final kind = MoSourceKind.tryParse(key.substring(0, a));
  if (kind == null) return null;
  return (kind: kind, id: key.substring(a + 1, b), groupDir: key.substring(b + 1));
}

/// 索引里的一个视频文件（文件管理右栏的一行）。
@immutable
class MoFolderFile {
  const MoFolderFile({
    required this.source,
    required this.relPath,
    required this.dirPath,
    required this.name,
    required this.locator,
    required this.playablePath,
    this.size = 0,
    this.subjectId,
    this.seriesTitle,
    this.episodeId,
    this.episodeNumber,
    this.modified,
  });

  final MoSourceRef source;
  final String relPath;
  final String dirPath;
  final String name;
  final String locator;
  final String playablePath;
  final int size;
  final int? subjectId;
  final String? seriesTitle;
  final int? episodeId;
  final double? episodeNumber;

  /// 来源给的修改时间（详细信息的「修改日期」）；给不出时 null。
  final DateTime? modified;

  bool get recognized => subjectId != null;

}


/// 索引里的一个目录（`dirs` 表），和直接放在它里面的视频的统计（文件管理用）。
@immutable
class MoDirRow {
  const MoDirRow({required this.source, required this.rel, this.videos = 0, this.recognized = 0, this.bytes = 0, this.modified});
  final MoSourceRef source;
  final String rel;

  /// 目录自己的修改时间（列它时记下的；来源给不出时 null）。
  final DateTime? modified;

  /// 直接放在这个目录里的视频（不含子目录）。
  final int videos;
  final int recognized;
  final int bytes;
}

/// 库里记的毫秒时间（没有时 null）。
DateTime? _time(Object? ms) => ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

extension MoLibraryFolders on MoLibraryStore {
  /// 全部目录和每个目录里直接放着的视频数（两条查询）。没进 `dirs` 表、但下面有视频的目录（不该有）也补上。
  Future<List<MoDirRow>> dirRows() async {
    final dirs = await database.query('dirs', columns: ['source_kind', 'source_id', 'rel_path', 'mtime'], where: moPresentSql);
    final stats = await database.rawQuery('''
      SELECT source_kind, source_id, dir_path, COUNT(*) AS n,
             SUM(CASE WHEN subject_id IS NULL THEN 0 ELSE 1 END) AS rec, SUM(COALESCE(size, 0)) AS bytes
      FROM files WHERE $moPresentSql GROUP BY source_kind, source_id, dir_path''');
    final out = <String, MoDirRow>{};
    for (final r in dirs) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final s = MoSourceRef(kind, r['source_id']! as String);
      final rel = (r['rel_path'] as String?) ?? '';
      out['${s.key}|$rel'] = MoDirRow(source: s, rel: rel, modified: _time(r['mtime']));
    }
    for (final r in stats) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final s = MoSourceRef(kind, r['source_id']! as String);
      final rel = (r['dir_path'] as String?) ?? '';
      out['${s.key}|$rel'] = MoDirRow(
          source: s,
          rel: rel,
          videos: (r['n'] as int?) ?? 0,
          recognized: (r['rec'] as int?) ?? 0,
          bytes: (r['bytes'] as int?) ?? 0,
          modified: out['${s.key}|$rel']?.modified);
    }
    return out.values.toList();
  }

  /// 直接放在一个目录里的视频（不含子目录）。
  Future<List<MoFolderFile>> dirFiles(MoSourceRef source, String rel) async {
    final rows = await database.query(
      'files',
      columns: ['rel_path', 'dir_path', 'name', 'locator', 'size', 'mtime', 'subject_id', 'series_title', 'episode_id', 'episode_number'],
      where: 'source_kind = ? AND source_id = ? AND dir_path = ? AND $moPresentSql',
      whereArgs: [source.kind.name, source.id, rel],
      orderBy: 'name',
    );
    return [
      for (final r in rows)
        MoFolderFile(
          source: source,
          relPath: r['rel_path']! as String,
          dirPath: (r['dir_path'] as String?) ?? '',
          name: (r['name'] as String?) ?? '',
          locator: r['locator']! as String,
          playablePath: MoLibrarySources.playablePath(source.kind, source.id, r['locator']! as String),
          size: (r['size'] as int?) ?? 0,
          subjectId: r['subject_id'] as int?,
          seriesTitle: r['series_title'] as String?,
          episodeId: r['episode_id'] as int?,
          episodeNumber: (r['episode_number'] as num?)?.toDouble(),
          modified: _time(r['mtime']),
        ),
    ];
  }

  /// 没对上番剧的视频（「未识别的文件」那一页），和 [unrecognizedVideoCount] 同一个算法；按来源、路径排，
  /// 最多 [limit] 个。
  Future<List<MoFolderFile>> unrecognizedVideos({int limit = 500}) async {
    final rows = await database.query(
      'files',
      columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'size'],
      where: 'subject_id IS NULL AND $moPresentSql AND $moOwnedHereSql',
      orderBy: 'source_kind, source_id, dir_path, name',
      limit: limit,
    );
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          MoFolderFile(
            source: MoSourceRef(kind, r['source_id']! as String),
            relPath: r['rel_path']! as String,
            dirPath: (r['dir_path'] as String?) ?? '',
            name: (r['name'] as String?) ?? '',
            locator: r['locator']! as String,
            playablePath: MoLibrarySources.playablePath(kind, r['source_id']! as String, r['locator']! as String),
            size: (r['size'] as int?) ?? 0,
          ),
    ];
  }

  /// 没对上番剧的视频有几个（未识别只有这一个算法）。只数本机能处理的，另一台摩多上的不算。
  Future<int> unrecognizedVideoCount() async {
    final r = await database.rawQuery('SELECT COUNT(*) AS n FROM files WHERE subject_id IS NULL AND $moPresentSql AND $moOwnedHereSql');
    return (r.first['n'] as int?) ?? 0;
  }

  /// 全部作品文件夹，一次汇总：按目录、条目分组数一遍 files，再在内存里把季、容器子文件夹并到
  /// 作品文件夹上。只读数据库。几千个目录时也是一条查询。
  Future<List<MoFolderSummary>> folderSummaries() async {
    final rows = await database.rawQuery('''
      SELECT source_kind, source_id, dir_path, subject_id, MAX(series_title) AS title,
             COUNT(*) AS n, SUM(COALESCE(size, 0)) AS bytes
      FROM files WHERE $moPresentSql
      GROUP BY source_kind, source_id, dir_path, subject_id''');
    final acc = <String, ({MoSourceRef source, String dir, List<int> counts, Map<int, ({String title, int files})> subjects})>{};
    final groupOf = <String, String>{};
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final source = MoSourceRef(kind, r['source_id']! as String);
      final dirPath = (r['dir_path'] as String?) ?? '';
      final dir = groupOf[dirPath] ??= moRecognitionGroupDir(dirPath);
      final key = moFolderKey(source, dir);
      final a = acc.putIfAbsent(key, () => (source: source, dir: dir, counts: [0, 0, 0], subjects: <int, ({String title, int files})>{}));
      final n = (r['n'] as int?) ?? 0;
      a.counts[0] += n;
      a.counts[2] += (r['bytes'] as int?) ?? 0;
      final sid = r['subject_id'] as int?;
      if (sid != null) {
        a.counts[1] += n;
        final prev = a.subjects[sid];
        final title = (r['title'] as String?) ?? prev?.title ?? '';
        a.subjects[sid] = (title: title.isEmpty ? (prev?.title ?? '') : title, files: (prev?.files ?? 0) + n);
      }
    }
    return [
      for (final a in acc.values)
        MoFolderSummary(source: a.source, groupDir: a.dir, files: a.counts[0], recognized: a.counts[1], bytes: a.counts[2], subjects: a.subjects),
    ];
  }

  /// 人工给一个文件指定的结果直接写在它身上（单个文件的「指定」，`scope = file` 的人工指定）。
  Future<void> writeFileMatch(
    MoSourceRef source,
    String relPath, {
    int? subjectId,
    String? subjectTitle,
    int? episodeId,
    double? episodeNumber,
    double? episodeSort,
    String? episodeTitle,
  }) async {
    await database.update(
      'files',
      {
        'subject_id': subjectId,
        'series_title': subjectTitle,
        'episode_id': episodeId,
        'episode_number': episodeNumber,
        'episode_sort': episodeSort,
        'episode_title': (episodeTitle?.isEmpty ?? true) ? null : episodeTitle,
        'episode_wait': 0,
      },
      where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
      whereArgs: [source.kind.name, source.id, relPath],
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
