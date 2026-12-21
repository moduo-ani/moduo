import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:sqflite/sqflite.dart';

/// Bangumi 缓存存在 `moduo_library.db` 的 `bgm_cache` 表里。
class MoDbBangumiCache implements MoBangumiCache {
  MoDbBangumiCache(this._db);
  final Database _db;

  @override
  Future<({String json, DateTime fetchedAt})?> read(String kind, String key) async {
    final rows = await _db.query('bgm_cache',
        columns: ['json', 'fetched_at'], where: 'kind = ? AND key = ?', whereArgs: [kind, key]);
    if (rows.isEmpty) return null;
    return (
      json: rows.first['json']! as String,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(rows.first['fetched_at']! as int),
    );
  }

  @override
  Future<void> write(String kind, String key, String json, DateTime fetchedAt) async {
    await _db.insert(
      'bgm_cache',
      {'kind': kind, 'key': key, 'json': json, 'fetched_at': fetchedAt.millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

/// 存着的一个作品组的识别状态。
class MoStoredGroup {
  const MoStoredGroup({
    required this.source,
    required this.groupDir,
    required this.state,
    this.subjectId,
    this.title,
    this.filesSig,
    this.matcher,
    this.reason,
  });

  final MoSourceRef source;
  final String groupDir;
  final MoRecState state;
  final int? subjectId;
  final String? title;
  final String? filesSig;

  /// 哪种认法认的（`bangumi:1.0.0`、`moduo:1.0.0+o.3f9a1c2b`、`moduo-local:1.0.0`）；以前的行是 null（算 Bangumi）。
  final String? matcher;

  /// 待确认、认不出的原因（`MoMatchReason`）。
  final String? reason;
}

/// 人工指定（第 ⑥ 步写入）：整组或单个文件，指定条目、指定集，或「不是番剧」。
class MoOverride {
  const MoOverride({
    required this.relPath,
    required this.scope,
    this.subjectId,
    this.episodeId,
    this.ignored = false,
    this.episodeOffset = 0,
    this.episodeMode = MoEpisodeMode.auto,
    this.subjectTitle,
    this.fileNames = const <String>[],
  });

  /// 作品组的文件夹（scope 为 group）或文件的相对路径（scope 为 file）。
  final String relPath;
  final String scope;
  final int? subjectId;
  final int? episodeId;
  final bool ignored;

  /// 文件里的集数整体加多少（文件 49～54、条目 1～12 时是 -48）。
  final int episodeOffset;
  final MoEpisodeMode episodeMode;

  /// 指定的番名（离线时也能显示）。
  final String? subjectTitle;

  /// 指定时组里的文件名（不带文件夹）：文件夹改名或移动以后用来跟上。
  final List<String> fileNames;
}

/// 识别数量（设置里「识别」那一组显示）。
class MoRecognitionCounts {
  const MoRecognitionCounts({this.recognized = 0, this.pending = 0, this.unmatched = 0, this.waiting = 0});

  /// 认出来的作品组（自动和人工）。
  final int recognized;

  /// 待确认。
  final int pending;

  /// 认不出。
  final int unmatched;

  /// 还没识别或上次没识别成（离线等）的。
  final int waiting;
}

/// 已经认出来的一个文件（显示名、选集面板、首页用）。
class MoRecognizedFileRow {
  const MoRecognizedFileRow({
    required this.playablePath,
    required this.subjectId,
    required this.seriesTitle,
    this.episodeTitle,
    this.episodeNumber,
    this.episodeId,
    this.episodeSort,
  });

  final String playablePath;
  final int subjectId;
  final String seriesTitle;
  final String? episodeTitle;
  final double? episodeNumber;

  /// 对上的 Bangumi 章节（追番的逐集观看状态按它记）。
  final int? episodeId;
  final double? episodeSort;
}

/// 认成某部番的一个文件（番剧详情页的剧集、文件卡片用）。
class MoSubjectFile {
  const MoSubjectFile({
    required this.source,
    required this.relPath,
    required this.dirPath,
    required this.name,
    required this.locator,
    required this.playablePath,
    this.size = 0,
    this.episodeId,
    this.episodeNumber,
    this.nameEpisode,
  });
  final MoSourceRef source;
  final String relPath;
  final String dirPath;
  final String name;
  final String locator;
  final String playablePath;
  final int size;
  final int? episodeId;

  /// 条目内的集数（对上了集的才有）。
  final double? episodeNumber;

  /// 文件名里的集号，正片才有。
  final double? nameEpisode;

  /// 没对上章节时是第几集：章节里还没有的新一集、条目没有章节的番用它。
  double? get looseNumber => episodeNumber ?? nameEpisode;
}

/// 作品组里文件的签名：文件集合没变就不重新识别（不重复查询）。
String moGroupFilesSignature(Iterable<String> relPaths) {
  final sorted = relPaths.toList()..sort();
  return sha1.convert(utf8.encode(sorted.join('\n'))).toString();
}

/// 库里一行（相对路径和解析结果的 JSON）→ 识别输入的一个文件。
MoRecFile moRecFileOf(String relPath, String? parsedJson) {
  Map<String, Object?> parsed = const {};
  try {
    parsed = (jsonDecode(parsedJson ?? '{}') as Map).cast<String, Object?>();
  } catch (_) {}
  return MoRecFile(
    relPath: relPath,
    title: parsed['title'] as String?,
    season: (parsed['season'] as num?)?.toInt(),
    episode: (parsed['episode'] as num?)?.toDouble(),
    kind: parsed['kind'] as String?,
    year: (parsed['year'] as num?)?.toInt(),
    searchTitles: [for (final t in (parsed['searchTitles'] as List?) ?? const []) t as String],
  );
}

extension MoLibraryRecognitionStore on MoLibraryStore {
  /// 全部作品组和组里的文件（识别输入），只读数据库。只算还在的文件；[includeMissing] 时连「找不到了」的
  /// 也算上（识别据此留着那些组的结论、算签名：文件暂时不见、又回来都不重认）。
  ///
  /// 一个文件夹里混着几部番时按作品名拆成几组（[moSplitMixedGroup]，识别-混放文件夹分组），键是 `文件夹//作品名`；
  /// 只有一部的照旧一组。整个文件夹人工指定过（含「不是番剧」）的不拆。拆的时候连找不到了的文件一起算，免得文件暂时
  /// 不见、又回来时组的键变来变去。
  Future<List<({MoSourceRef source, MoRecGroup group})>> recognitionGroups({bool includeMissing = false}) async {
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'parsed', 'missing_since'], where: moOwnedHereSql);
    final groups = <String, ({MoSourceRef source, String dir, List<MoRecFile> files})>{};
    final present = <String>{};
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final source = MoSourceRef(kind, r['source_id']! as String);
      final dir = moRecognitionGroupDir(r['dir_path']! as String);
      final key = '${source.key}|$dir';
      final file = moRecFileOf(r['rel_path']! as String, r['parsed'] as String?);
      if (r['missing_since'] == null) present.add('${source.key}|${file.relPath}');
      groups.putIfAbsent(key, () => (source: source, dir: dir, files: <MoRecFile>[])).files.add(file);
    }
    final pinned = {
      for (final r in await database.query('overrides',
          columns: ['source_kind', 'source_id', 'rel_path'], where: "scope = 'group'"))
        '${r['source_kind']}|${r['source_id']}|${r['rel_path']}',
    };
    final out = <({MoSourceRef source, MoRecGroup group})>[];
    for (final g in groups.values) {
      final split = pinned.contains('${g.source.key}|${g.dir}') ? {g.dir: g.files} : moSplitMixedGroup(g.dir, g.files);
      for (final e in split.entries) {
        final files = includeMissing ? e.value : [for (final f in e.value) if (present.contains('${g.source.key}|${f.relPath}')) f];
        if (files.isNotEmpty) out.add((source: g.source, group: MoRecGroup(groupDir: e.key, files: files)));
      }
    }
    return out;
  }

  /// 网络来源「在追的番」那一层要问的作品文件夹：认成 [subjects]（在看的）的、或者 [since] 以后进来过
  /// 新视频的（在播的番最近在出新集），所在的作品文件夹。只读库。
  ///
  /// 「新进来」看来源报的文件修改时间；来源不报时看第一次见到它的时间，但建库那一回（这个来源最早见到文件之后一天以内）
  /// 见到的不算（缺陷「扫描反复」：库是最近 30 天建的，所有文件都算新，这一层每轮问遍整个来源）。在看的在前，再按新集
  /// 进来的先后，最多 [limit] 个。
  Future<List<String>> watchedFolders(MoSourceRef source, Set<int> subjects, DateTime since, {int? limit}) async {
    const where = 'source_kind = ? AND source_id = ? AND $moPresentSql';
    final args = [source.kind.name, source.id];
    final first = (await database.rawQuery('SELECT MIN(first_seen) AS t FROM files WHERE $where', args)).first['t'] as int?;
    final importedUntil = (first ?? 0) + const Duration(days: 1).inMilliseconds;
    final cut = since.millisecondsSinceEpoch;
    final rows = await database.query('files',
        columns: ['dir_path', 'subject_id', 'first_seen', 'mtime'],
        where: '$where AND (subject_id IS NOT NULL OR mtime >= ? OR (mtime IS NULL AND first_seen >= ? AND first_seen > ?))',
        whereArgs: [...args, cut, cut, importedUntil]);
    final watched = <String>{};
    final latest = <String, int>{};
    for (final r in rows) {
      final dir = moRecognitionGroupDir(r['dir_path']! as String);
      final sid = r['subject_id'] as int?;
      if (sid != null && subjects.contains(sid)) watched.add(dir);
      final mtime = r['mtime'] as int?;
      final seen = (r['first_seen'] as int?) ?? 0;
      final at = mtime ?? seen;
      final recent = mtime != null ? mtime >= cut : (seen >= cut && seen > importedUntil);
      if (recent && at > (latest[dir] ?? -1)) latest[dir] = at;
    }
    final out = {...watched, ...latest.keys}.toList()
      ..sort((a, b) {
        final w = (watched.contains(a) ? 0 : 1) - (watched.contains(b) ? 0 : 1);
        if (w != 0) return w;
        final t = (latest[b] ?? 0).compareTo(latest[a] ?? 0);
        return t != 0 ? t : a.compareTo(b);
      });
    return limit == null || out.length <= limit ? out : out.sublist(0, limit);
  }

  /// 记下了位置、还没列过的文件夹（网络来源只问了顶层两级时新冒出来的番剧文件夹）。
  Future<List<String>> unlistedDirs(MoSourceRef source) async {
    final rows = await database.query('dirs',
        columns: ['rel_path'],
        where: 'source_kind = ? AND source_id = ? AND listed_at IS NULL AND $moPresentSql',
        whereArgs: [source.kind.name, source.id]);
    return [for (final r in rows) r['rel_path']! as String]..sort();
  }

  /// 一个文件在哪个作品组（拆开的组也认得）；不在库里时 null。
  Future<String?> groupKeyOfFile(MoSourceRef source, String relPath) async {
    for (final g in await recognitionGroups(includeMissing: true)) {
      if (g.source == source && g.group.files.any((f) => f.relPath == relPath)) return g.group.groupDir;
    }
    return null;
  }

  /// 认出了条目、没对上集的文件（单集条目补集号用）。
  Future<List<({MoSourceRef source, int subjectId, MoRecFile file})>> filesWithoutEpisode() async {
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'parsed', 'subject_id'],
        where: 'subject_id IS NOT NULL AND episode_id IS NULL AND $moOwnedHereSql');
    final out = <({MoSourceRef source, int subjectId, MoRecFile file})>[];
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      Map<String, Object?> parsed = const {};
      try {
        parsed = (jsonDecode((r['parsed'] as String?) ?? '{}') as Map).cast<String, Object?>();
      } catch (_) {}
      out.add((
        source: MoSourceRef(kind, r['source_id']! as String),
        subjectId: r['subject_id']! as int,
        file: MoRecFile(
          relPath: r['rel_path']! as String,
          episode: (parsed['episode'] as num?)?.toDouble(),
          kind: parsed['kind'] as String?,
        ),
      ));
    }
    return out;
  }

  /// 给一个已经认出条目的文件补上集（只在它还没有集、条目没变时写）。
  Future<void> setFileEpisode(MoSourceRef source, String relPath, MoRecFileMatch m) async {
    await database.update(
      'files',
      {
        'episode_id': m.episodeId,
        'episode_number': m.episodeNumber,
        'episode_sort': m.episodeSort,
        'episode_title': m.episodeTitle.isEmpty ? null : m.episodeTitle,
        'episode_wait': 0,
      },
      where: 'source_kind = ? AND source_id = ? AND rel_path = ? AND subject_id = ? AND episode_id IS NULL',
      whereArgs: [source.kind.name, source.id, relPath, m.subjectId],
    );
  }

  Future<Map<String, MoStoredGroup>> storedGroups() async {
    final rows = await database.query('groups');
    final out = <String, MoStoredGroup>{};
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final source = MoSourceRef(kind, r['source_id']! as String);
      final dir = r['group_dir']! as String;
      out['${source.key}|$dir'] = MoStoredGroup(
        source: source,
        groupDir: dir,
        state: MoRecState.values.firstWhere((s) => s.name == r['state'],
            orElse: () => MoRecState.error),
        subjectId: r['subject_id'] as int?,
        title: r['title'] as String?,
        filesSig: r['files_sig'] as String?,
        matcher: r['matcher'] as String?,
        reason: r['reason'] as String?,
      );
    }
    return out;
  }

  /// 写一个作品组的识别结果，并把组里每个文件对上的条目和集写进 files。
  Future<void> writeRecognition({
    required MoSourceRef source,
    required MoRecGroup group,
    required MoRecResult result,
    required String filesSig,
    MoRecState? state,
    DateTime? now,
    String? matcher,
  }) async {
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final finalState = state ?? result.state;
    await database.transaction((txn) async {
      await txn.insert(
        'groups',
        {
          'source_kind': source.kind.name,
          'source_id': source.id,
          'group_dir': group.groupDir,
          'state': finalState.name,
          'subject_id': result.subject?.id,
          'title': result.subject?.displayName,
          'score': result.score,
          'candidates': jsonEncode([for (final c in result.candidates) c.toJson()]),
          'queries': jsonEncode(result.queries),
          // 没识别成（离线）时不记签名，下次再试。
          'files_sig': finalState == MoRecState.error ? null : filesSig,
          'recognized_at': stamp,
          'error': result.error,
          'matcher': matcher,
          'reason': result.reason,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final recognized = finalState == MoRecState.auto || finalState == MoRecState.manual;
      for (final f in group.files) {
        final m = recognized ? result.files[f.relPath] : null;
        // 离线时别把已有的结果清掉。
        if (finalState == MoRecState.error) continue;
        await txn.update(
          'files',
          {
            'subject_id': m?.subjectId,
            'series_title': m?.subjectTitle,
            'episode_id': m?.episodeId,
            'episode_number': m?.episodeNumber,
            'episode_sort': m?.episodeSort,
            'episode_title': (m?.episodeTitle.isEmpty ?? true) ? null : m!.episodeTitle,
            'episode_wait': 0,
          },
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [source.kind.name, source.id, f.relPath],
        );
      }
    });
  }

  /// 组里文件现在对上的条目和集（只读库；用来判断哪些是新来的、旧的是怎么对的）。
  Future<Map<String, ({int? subjectId, int? episodeId, double? episodeNumber, double? episodeSort})>> fileMatches(
      MoSourceRef source, Iterable<String> relPaths) async {
    final out = <String, ({int? subjectId, int? episodeId, double? episodeNumber, double? episodeSort})>{};
    final rels = relPaths.toList();
    for (var i = 0; i < rels.length; i += 400) {
      final chunk = rels.sublist(i, i + 400 > rels.length ? rels.length : i + 400);
      final rows = await database.query('files',
          columns: ['rel_path', 'subject_id', 'episode_id', 'episode_number', 'episode_sort'],
          where: 'source_kind = ? AND source_id = ? AND rel_path IN (${List.filled(chunk.length, '?').join(',')})',
          whereArgs: [source.kind.name, source.id, ...chunk]);
      for (final r in rows) {
        out[r['rel_path']! as String] = (
          subjectId: r['subject_id'] as int?,
          episodeId: r['episode_id'] as int?,
          episodeNumber: (r['episode_number'] as num?)?.toDouble(),
          episodeSort: (r['episode_sort'] as num?)?.toDouble(),
        );
      }
    }
    return out;
  }

  /// 已认出的组多了文件、在本机对完集：只写这几个文件（[waiting] 里的标成「等章节」），组的结论
  /// 不动，只换签名。
  Future<void> writeAppended({
    required MoSourceRef source,
    required String groupDir,
    required String filesSig,
    required Map<String, MoRecFileMatch?> matches,
    Set<String> waiting = const {},
    DateTime? now,
  }) async {
    await database.transaction((txn) async {
      for (final e in matches.entries) {
        final m = e.value;
        await txn.update(
          'files',
          {
            'subject_id': m?.subjectId,
            'series_title': m?.subjectTitle,
            'episode_id': m?.episodeId,
            'episode_number': m?.episodeNumber,
            'episode_sort': m?.episodeSort,
            'episode_title': (m?.episodeTitle.isEmpty ?? true) ? null : m!.episodeTitle,
            'episode_wait': waiting.contains(e.key) ? 1 : 0,
          },
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [source.kind.name, source.id, e.key],
        );
      }
      await txn.update('groups', {'files_sig': filesSig, 'recognized_at': (now ?? DateTime.now()).millisecondsSinceEpoch},
          where: 'source_kind = ? AND source_id = ? AND group_dir = ?', whereArgs: [source.kind.name, source.id, groupDir]);
    });
  }

  /// 标着「等章节」的文件（还在的），按来源和作品组分好。
  Future<List<({MoSourceRef source, String groupDir, int subjectId, MoRecFile file})>> waitingFiles() async {
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'parsed', 'subject_id'],
        where: 'episode_wait = 1 AND subject_id IS NOT NULL AND $moPresentSql');
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          (
            source: MoSourceRef(kind, r['source_id']! as String),
            groupDir: moRecognitionGroupDir(r['dir_path']! as String),
            subjectId: r['subject_id']! as int,
            file: moRecFileOf(r['rel_path']! as String, r['parsed'] as String?),
          ),
    ];
  }

  /// 文件已经不在了的作品组去掉。
  Future<void> pruneGroups(Set<String> liveKeys) async {
    final rows = await database.query('groups', columns: ['source_kind', 'source_id', 'group_dir']);
    for (final r in rows) {
      final key = '${r['source_kind']}|${r['source_id']}|${r['group_dir']}';
      if (!liveKeys.contains(key)) {
        await database.delete('groups',
            where: 'source_kind = ? AND source_id = ? AND group_dir = ?',
            whereArgs: [r['source_kind'], r['source_id'], r['group_dir']]);
      }
    }
  }

  /// 一个来源的人工指定。
  Future<List<MoOverride>> overrides(MoSourceRef source) async {
    final rows = await database.query('overrides',
        where: 'source_kind = ? AND source_id = ?', whereArgs: [source.kind.name, source.id]);
    return [
      for (final r in rows)
        MoOverride(
          relPath: r['rel_path']! as String,
          scope: r['scope']! as String,
          subjectId: r['subject_id'] as int?,
          episodeId: r['episode_id'] as int?,
          ignored: (r['ignored'] as int? ?? 0) != 0,
          episodeOffset: (r['episode_offset'] as int?) ?? 0,
          episodeMode: MoEpisodeMode.parse(r['episode_mode'] as String?),
          subjectTitle: r['subject_title'] as String?,
          fileNames: _names(r['file_names'] as String?),
        ),
    ];
  }

  static List<String> _names(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      return [for (final n in jsonDecode(json) as List) n as String];
    } catch (_) {
      return const [];
    }
  }

  /// 写人工指定（优先于自动）。写完把这一组的识别状态清掉，下次处理时按它重来。
  Future<void> putOverride(MoSourceRef source, MoOverride o, {DateTime? now}) async {
    await database.transaction((txn) async {
      await txn.insert(
        'overrides',
        {
          'source_kind': source.kind.name,
          'source_id': source.id,
          'rel_path': o.relPath,
          'scope': o.scope,
          'subject_id': o.subjectId,
          'episode_id': o.episodeId,
          'ignored': o.ignored ? 1 : 0,
          'episode_offset': o.episodeOffset,
          'episode_mode': o.episodeMode.name,
          'subject_title': o.subjectTitle,
          'file_names': jsonEncode(o.fileNames),
          'created_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (o.scope == 'group') await _forgetGroup(txn, source, o.relPath);
    });
  }

  /// 撤销人工指定：删掉它，并清掉这一组的识别状态，下次按自动重来。
  Future<void> deleteOverride(MoSourceRef source, String relPath) async {
    await database.transaction((txn) async {
      await txn.delete('overrides',
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [source.kind.name, source.id, relPath]);
      await _forgetGroup(txn, source, relPath);
    });
  }

  /// 文件夹改名或移动以后，把人工指定挪到新的文件夹上。
  Future<void> moveOverride(MoSourceRef source, String from, String to) async {
    await database.update('overrides', {'rel_path': to},
        where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
        whereArgs: [source.kind.name, source.id, from]);
  }

  Future<void> _forgetGroup(DatabaseExecutor txn, MoSourceRef source, String groupDir) async {
    await txn.delete('groups',
        where: 'source_kind = ? AND source_id = ? AND group_dir = ?',
        whereArgs: [source.kind.name, source.id, groupDir]);
  }

  /// 一个作品组存着的状态和候选（「这是哪部」对话框用）。
  Future<({MoRecState state, int? subjectId, String? title, List<Map<String, Object?>> candidates, String? reason})?>
      groupDetail(MoSourceRef source, String groupDir) async {
    final rows = await database.query('groups',
        where: 'source_kind = ? AND source_id = ? AND group_dir = ?',
        whereArgs: [source.kind.name, source.id, groupDir]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    List<Map<String, Object?>> candidates = const [];
    try {
      candidates = [
        for (final c in jsonDecode((r['candidates'] as String?) ?? '[]') as List)
          (c as Map).cast<String, Object?>(),
      ];
    } catch (_) {}
    return (
      state: MoRecState.values.firstWhere((s) => s.name == r['state'], orElse: () => MoRecState.error),
      subjectId: r['subject_id'] as int?,
      title: r['title'] as String?,
      candidates: candidates,
      reason: r['reason'] as String?,
    );
  }

  /// 媒体库里已经认出来的文件中，解析出的作品名（和季）跟 [title] 一样的：返回出现
  /// 最多的条目、它们的集号偏移（条目里的集 − 文件里的集，取最多的那个）和中文名。
  /// 下载时按种子名认番用，不联网。
  Future<({int subjectId, double? offset, String workTitle})?> subjectForReleaseTitle(String title,
      {int? season}) async {
    final want = title.trim().toLowerCase();
    if (want.isEmpty) return null;
    final rows = await database.query('files',
        columns: ['parsed', 'subject_id', 'episode_number'],
        where: 'subject_id IS NOT NULL AND parsed LIKE ?',
        whereArgs: ['%"title":%']);
    final votes = <int, int>{};
    final offsets = <int, Map<double, int>>{};
    final names = <int, String>{};
    for (final r in rows) {
      Map<String, Object?> p;
      try {
        p = (jsonDecode(r['parsed']! as String) as Map).cast<String, Object?>();
      } catch (_) {
        continue;
      }
      if (((p['title'] as String?) ?? '').trim().toLowerCase() != want) continue;
      final s = (p['season'] as num?)?.toInt();
      if (season != null && s != null && s != season) continue;
      final id = r['subject_id']! as int;
      votes[id] = (votes[id] ?? 0) + 1;
      names[id] ??= (p['workTitle'] as String?) ?? '';
      final fileEp = (p['episode'] as num?)?.toDouble();
      final subjEp = (r['episode_number'] as num?)?.toDouble();
      if (fileEp != null && subjEp != null) {
        final o = offsets.putIfAbsent(id, () => {});
        o[subjEp - fileEp] = (o[subjEp - fileEp] ?? 0) + 1;
      }
    }
    if (votes.isEmpty) return null;
    final best = (votes.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
    final o = offsets[best];
    final offset = o == null || o.isEmpty ? null : (o.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
    return (subjectId: best, offset: offset, workTitle: names[best] ?? '');
  }

  /// 待确认的作品组。
  Future<List<({MoSourceRef source, String groupDir, String? firstCandidate, int? firstCandidateId})>>
      pendingGroups() => groupsInState(MoRecState.pending);

  /// 某个状态的作品组（待确认、没识别出来）。
  Future<List<({MoSourceRef source, String groupDir, String? firstCandidate, int? firstCandidateId})>>
      groupsInState(MoRecState state) async {
    final rows =
        await database.query('groups', where: 'state = ?', whereArgs: [state.name], orderBy: 'group_dir');
    final present = await _presentGroupKeys();
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          if (present.contains('${kind.name}|${r['source_id']}|${r['group_dir']}'))
          () {
            String? name;
            int? id;
            try {
              final list = jsonDecode((r['candidates'] as String?) ?? '[]') as List;
              if (list.isNotEmpty) {
                name = (list.first as Map)['name'] as String?;
                id = ((list.first as Map)['id'] as num?)?.toInt();
              }
            } catch (_) {}
            return (
              source: MoSourceRef(kind, r['source_id']! as String),
              groupDir: r['group_dir']! as String,
              firstCandidate: name,
              firstCandidateId: id,
            );
          }(),
    ];
  }

  /// 按播放路径找到它在库里的来源和作品组（首页卡片的右键菜单用）。
  Future<({MoSourceRef source, String groupDir})?> groupOfPlayablePath(String path) async {
    MoSourceKind kind;
    String? sourceId;
    String locator;
    final lower = path.toLowerCase();
    // 另一台摩多上的文件在那台上认、在那台上指定。
    if (MoPeerPaths.isPeerPath(path)) return null;
    if (lower.startsWith('webdav://') || lower.startsWith('smb://')) {
      kind = lower.startsWith('webdav://') ? MoSourceKind.webdav : MoSourceKind.smb;
      final rest = path.substring(path.indexOf('://') + 3);
      final cut = rest.indexOf('/');
      if (cut < 0) return null;
      sourceId = rest.substring(0, cut);
      locator = rest.substring(cut);
    } else {
      kind = MoSourceKind.local;
      locator = path;
    }
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'dir_path', 'rel_path'],
        where: sourceId == null
            ? 'source_kind = ? AND locator = ? COLLATE NOCASE'
            : 'source_kind = ? AND source_id = ? AND locator = ?',
        whereArgs: [kind.name, if (sourceId != null) sourceId, locator],
        limit: 1);
    if (rows.isEmpty) return null;
    final source = MoSourceRef(kind, rows.first['source_id']! as String);
    // 混着几部番的文件夹拆开了：找这个文件所在的那一组。
    final key = await groupKeyOfFile(source, rows.first['rel_path']! as String);
    return (source: source, groupDir: key ?? moRecognitionGroupDir(rows.first['dir_path']! as String));
  }

  /// 还有文件在的作品组（`kind|id|group_dir`）。组里的文件都「找不到了」时组的结论留着，但不算数、不列出来。
  Future<Set<String>> _presentGroupKeys() async {
    final groups = await recognitionGroups();
    return {for (final g in groups) '${g.source.key}|${g.group.groupDir}'};
  }

  Future<MoRecognitionCounts> recognitionCounts() async {
    final rows = await database.query('groups', columns: ['source_kind', 'source_id', 'group_dir', 'state', 'subject_id']);
    final present = await _presentGroupKeys();
    // 「已识别 N 部」数条目，不数文件夹（同一部番的几个文件夹算一部）。
    final subjects = <int>{};
    var recognizedGroups = 0, pending = 0, unmatched = 0;
    for (final r in rows) {
      if (!present.contains('${r['source_kind']}|${r['source_id']}|${r['group_dir']}')) continue;
      switch (r['state']) {
        case 'auto' || 'manual':
          recognizedGroups++;
          if (r['subject_id'] case final int id) subjects.add(id);
        case 'pending':
          pending++;
        case 'unmatched' || 'ignored':
          unmatched++;
      }
    }
    final recognized = subjects.length;
    final total = present.length;
    final known = recognizedGroups + pending + unmatched;
    return MoRecognitionCounts(
      recognized: recognized,
      pending: pending,
      unmatched: unmatched,
      waiting: (total - known).clamp(0, 1 << 30),
    );
  }

  /// 认出来的文件（显示名用）。
  Future<List<MoRecognizedFileRow>> recognizedFiles() async {
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'locator', 'subject_id', 'series_title', 'episode_title', 'episode_number', 'episode_id', 'episode_sort'],
        where: 'subject_id IS NOT NULL AND $moPresentSql');
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          MoRecognizedFileRow(
            playablePath: MoLibrarySources.playablePath(kind, r['source_id']! as String, r['locator']! as String),
            subjectId: r['subject_id']! as int,
            seriesTitle: (r['series_title'] as String?) ?? '',
            episodeTitle: r['episode_title'] as String?,
            episodeNumber: (r['episode_number'] as num?)?.toDouble(),
            episodeId: r['episode_id'] as int?,
            episodeSort: (r['episode_sort'] as num?)?.toDouble(),
          ),
    ];
  }

  /// 每部番最早入库的时间（「最近入库」按它排）：条目 → 这部番文件里最晚的 `first_seen`（毫秒）。
  Future<Map<int, int>> subjectFirstSeen() async {
    final rows = await database.rawQuery('SELECT subject_id, MAX(first_seen) AS t FROM files WHERE subject_id IS NOT NULL AND $moPresentSql GROUP BY subject_id');
    return {for (final r in rows) r['subject_id']! as int: (r['t'] as int?) ?? 0};
  }

  /// 一个作品组（文件夹）里还没认出来的文件（「未识别的文件」页用）。
  Future<List<MoSubjectFile>> unrecognizedFilesIn(MoSourceRef source, String groupDir) async {
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'size'],
        where: "source_kind = ? AND source_id = ? AND subject_id IS NULL AND $moPresentSql AND (dir_path = ? OR dir_path LIKE ? ESCAPE '!')",
        whereArgs: [source.kind.name, source.id, groupDir, '${groupDir.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}/%'],
        orderBy: 'rel_path');
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          MoSubjectFile(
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

  /// 认成这部番的全部文件（只读本地）。
  Future<List<MoSubjectFile>> filesOfSubject(int subjectId) async => (await filesOfSubjects({subjectId}))[subjectId] ?? const [];

  /// 同 [filesOfSubject]，几部番一次读出来（下载页按所有订阅的番一次取）。
  Future<Map<int, List<MoSubjectFile>>> filesOfSubjects(Set<int> subjectIds) async {
    final out = <int, List<MoSubjectFile>>{};
    final ids = subjectIds.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await database.query('files',
          columns: ['subject_id', 'source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'size', 'episode_id', 'episode_number', 'parsed'],
          where: 'subject_id IN (${List.filled(chunk.length, '?').join(',')}) AND $moPresentSql',
          whereArgs: chunk);
      for (final r in rows) {
        final kind = MoSourceKind.tryParse(r['source_kind']! as String);
        if (kind == null) continue;
        (out[r['subject_id']! as int] ??= []).add(
          MoSubjectFile(
            source: MoSourceRef(kind, r['source_id']! as String),
            relPath: r['rel_path']! as String,
            dirPath: (r['dir_path'] as String?) ?? '',
            name: (r['name'] as String?) ?? '',
            locator: r['locator']! as String,
            playablePath: MoLibrarySources.playablePath(kind, r['source_id']! as String, r['locator']! as String),
            size: (r['size'] as int?) ?? 0,
            episodeId: r['episode_id'] as int?,
            episodeNumber: (r['episode_number'] as num?)?.toDouble(),
            // 对上了章节的不用再看文件名（几千个文件时省掉解析）。
            nameEpisode: r['episode_id'] != null ? null : _nameEpisode(r['parsed'] as String?),
          ),
        );
      }
    }
    return out;
  }

  static double? _nameEpisode(String? parsedJson) {
    final f = moRecFileOf('', parsedJson);
    return f.kind == 'episode' ? f.episode : null;
  }

  // ------------------------------------------------------------------
  // 海报
  // ------------------------------------------------------------------

  /// 条目的海报（`common` 那一档）。有番剧资料库时读它的海报表（两套海报合成一套）。
  Future<({String? url, String? path, DateTime? failedAt})?> poster(int subjectId) async {
    final m = meta;
    if (m != null) {
      final r = await m.poster(subjectId, 'common');
      return r == null ? null : (url: r.url, path: r.path, failedAt: r.failedAt);
    }
    final rows = await database.query('posters', where: 'subject_id = ?', whereArgs: [subjectId]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return (
      url: r['url'] as String?,
      path: r['path'] as String?,
      failedAt: r['failed_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['failed_at']! as int),
    );
  }

  Future<void> writePoster(int subjectId, {String? url, String? path, DateTime? failedAt, DateTime? now}) async {
    final m = meta;
    if (m != null) {
      await m.putPoster(subjectId, 'common',
          url: url, path: path, fetchedAt: path == null ? null : (now ?? DateTime.now()), failedAt: failedAt);
      return;
    }
    await database.insert(
      'posters',
      {
        'subject_id': subjectId,
        'url': url,
        'path': path,
        'fetched_at': path == null ? null : (now ?? DateTime.now()).millisecondsSinceEpoch,
        'failed_at': failedAt?.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 条目的本篇集数（从 Bangumi 缓存里读：条目详情的 eps，没有时数缓存里的本篇章节）。
  Future<Map<int, int>> subjectEpisodeTotals(Iterable<int> subjectIds) async {
    final out = <int, int>{};
    final m = meta;
    if (m != null) {
      final rows = await m.subjects(subjectIds);
      for (final id in subjectIds.toSet()) {
        final eps = rows[id]?.subject?.eps ?? 0;
        if (eps > 0) {
          out[id] = eps;
          continue;
        }
        final list = (await m.episodes(id))?.episodes;
        final main = list?.where((e) => e.isMain).length ?? 0;
        if (main > 0) out[id] = main;
      }
      return out;
    }
    for (final id in subjectIds.toSet()) {
      final subject = await _legacyCache('subject', id);
      if (subject.isNotEmpty) {
        try {
          final j = jsonDecode(subject.first['json']! as String);
          final eps = j is Map ? (j['eps'] as num?)?.toInt() : null;
          if (eps != null && eps > 0) {
            out[id] = eps;
            continue;
          }
        } catch (_) {}
      }
      final episodes = await _legacyCache('episodes', id);
      if (episodes.isNotEmpty) {
        try {
          final list = jsonDecode(episodes.first['json']! as String) as List;
          final main = list.where((e) => e is Map && (e['type'] ?? 0) == 0).length;
          if (main > 0) out[id] = main;
        } catch (_) {}
      }
    }
    return out;
  }

  /// 媒体库里认成这个条目的文件，文件名里的集号（文件里的数），不联网。[peers]：看另一台摩多上的（订阅判断
  /// 「要不要下」用：那台有就能播，暂时连不上也算）；默认看这台电脑自己的来源。
  Future<Set<double>> fileEpisodesOfSubject(int subjectId, {bool peers = false}) async {
    final rows = await database.query('files',
        columns: ['parsed'], where: 'subject_id = ? AND $moPresentSql AND ${peers ? moOnPeerSql : moOwnedHereSql}', whereArgs: [subjectId]);
    final out = <double>{};
    for (final r in rows) {
      try {
        final p = jsonDecode(r['parsed']! as String);
        final ep = p is Map ? (p['episode'] as num?)?.toDouble() : null;
        if (ep != null) out.add(ep);
      } catch (_) {}
    }
    return out;
  }

  /// 媒体库里每个条目有几集（找番的「库里已有」角标和「库里已有 N 集」用）。只查本地。
  Future<Map<int, int>> episodeCountsBySubject() async {
    final rows = await database.rawQuery(
        'SELECT subject_id, COUNT(DISTINCT COALESCE(episode_id, episode_number, episode)) AS n '
        'FROM files WHERE subject_id IS NOT NULL AND $moPresentSql GROUP BY subject_id');
    return {for (final r in rows) (r['subject_id']! as num).toInt(): ((r['n'] as num?) ?? 0).toInt()};
  }

  /// 媒体库里认成这个条目的文件对上的 Bangumi 章节 id（识别时对集写的 `episode_id`）。判断「库里已有这一集」
  /// 比章节用，不联网。[peers] 同 [fileEpisodesOfSubject]。
  Future<Set<int>> fileEpisodeIdsOfSubject(int subjectId, {bool peers = false}) async {
    final rows = await database.query('files',
        columns: ['episode_id'],
        where: 'subject_id = ? AND episode_id IS NOT NULL AND $moPresentSql AND ${peers ? moOnPeerSql : moOwnedHereSql}',
        whereArgs: [subjectId]);
    return {for (final r in rows) r['episode_id']! as int};
  }

  /// Bangumi 缓存里这个条目的章节；没缓存时 null，**不联网**。
  Future<List<MoBgmEpisode>?> cachedEpisodes(int subjectId) async {
    final m = meta;
    if (m != null) return (await m.episodes(subjectId))?.episodes;
    final rows = await _legacyCache('episodes', subjectId);
    if (rows.isEmpty) return null;
    try {
      final list = jsonDecode(rows.first['json']! as String) as List;
      return [for (final e in list) MoBgmEpisode.fromJson((e as Map).cast<String, Object?>())];
    } catch (_) {
      return null;
    }
  }

  /// Bangumi 缓存里的条目详情；没缓存时 null，**不联网**（订阅预览的组名用）。
  Future<MoBgmSubject?> cachedSubject(int id) async {
    final m = meta;
    if (m != null) {
      final r = await m.subject(id);
      return r == null || r.missing ? null : r.subject;
    }
    final rows = await _legacyCache('subject', id);
    if (rows.isEmpty) return null;
    try {
      final j = jsonDecode(rows.first['json']! as String);
      return j is Map ? MoBgmSubject.fromJson(j.cast<String, Object?>()) : null;
    } catch (_) {
      return null;
    }
  }

  /// 每个条目的海报文件路径（有的才在里面）。先用 `common`；这部番只有别的尺寸时用那一张（番剧页下的是 `large`，
  /// 不然打开过的番回到概览还是灰底）。
  Future<Map<int, String>> posterPaths() async {
    final m = meta;
    if (m != null) {
      const rank = {'common': 0, 'large': 1, 'medium': 2, 'small': 3};
      final best = <int, (int, String)>{};
      for (final r in await m.allPosters()) {
        final path = r.path;
        final k = rank[r.size];
        if (path == null || k == null) continue;
        final b = best[r.subjectId];
        if (b == null || k < b.$1) best[r.subjectId] = (k, path);
      }
      return {for (final e in best.entries) e.key: e.value.$2};
    }
    final rows = await database.query('posters', columns: ['subject_id', 'path'], where: 'path IS NOT NULL');
    return {for (final r in rows) r['subject_id']! as int: r['path']! as String};
  }

  /// 没有番剧资料库时（测试）读旧缓存：三个命名空间都看，取最新的一份（以前只看不带前缀的，资料来源
  /// 是摩多服务时读不到）。
  Future<List<Map<String, Object?>>> _legacyCache(String kind, int id) => database.query('bgm_cache',
      columns: ['json'],
      where: 'kind IN (?, ?, ?) AND key = ?',
      whereArgs: [kind, 'moduo:$kind', 'moduo+adult:$kind', '$id'],
      orderBy: 'fetched_at DESC',
      limit: 1);
}
