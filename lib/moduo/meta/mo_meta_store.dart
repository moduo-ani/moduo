import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart' show MoChapterEnds;
import 'package:sqflite/sqflite.dart';

/// 番剧资料存本机：`moduo_meta.db`。
///
/// - 一部番一行（`subjects`），和资料从哪个来源取的无关；剧集一张表（`episodes`，每部番取过几次
///   记在 `episode_sets`）；海报按（条目、尺寸）一张表（`posters`）。
/// - **不按到期丢弃**：过了核对时间只是该去核对一下，核对不到照样用存着的。
/// - 不放进可以重建的媒体库，也不放进用户数据的 `subscriptions.db`。测试配置下跟着配置目录走
///   （`StorageService.getAppStorageDirectory`）。
class MoMetaStore {
  MoMetaStore._(this.db);

  final Database db;

  static const String fileName = 'moduo_meta.db';

  /// 表结构版本。改表时加一，并在 [applyMigrations] 里写升级步骤。
  static const int version = 1;

  static MoMetaStore? _instance;
  static Future<MoMetaStore>? _opening;

  /// 已经打开的那一个（还没打开时 null，不会去打开）。找番的海报这类「有就用、没有照旧」的地方用。
  static MoMetaStore? get current => _instance;

  /// 打开（或复用）数据目录里的库。
  static Future<MoMetaStore> instance() async {
    final existing = _instance;
    if (existing != null) return existing;
    final opening = _opening ??= () async {
      WatchHistoryDatabase.ensureInitialized();
      final dir = await StorageService.getAppStorageDirectory();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return openAt(p.join(dir.path, fileName));
    }();
    try {
      return _instance = await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  /// 打开指定路径的库（测试用 `inMemoryDatabasePath`）。
  static Future<MoMetaStore> openAt(String path, {DatabaseFactory? factory}) async {
    final db = await (factory ?? moDatabaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onCreate: (db, v) => applyMigrations(db, 0, v),
        onUpgrade: applyMigrations,
      ),
    );
    return MoMetaStore._(db);
  }

  @visibleForTesting
  static void debugSetInstance(MoMetaStore? value) {
    _instance = value;
    _opening = null;
  }

  Future<void> close() async {
    if (identical(_instance, this)) _instance = null;
    await db.close();
  }

  /// 升级步骤，每一步都要幂等。
  @visibleForTesting
  static Future<void> applyMigrations(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 1) {
      // json：`/v0` 形状的条目（只留用得上的字段，[moTrimSubjectJson]）。basic：有别名这些识别要的
      // 字段（取过完整条目）；detail：有简介、标签这些番剧页要的字段。都是 0 的是从列表里带来的残缺条目。
      // missing：来源说没有这个条目（404）。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS subjects(
          subject_id INTEGER PRIMARY KEY,
          name TEXT NOT NULL DEFAULT '',
          name_cn TEXT NOT NULL DEFAULT '',
          date TEXT,
          eps INTEGER NOT NULL DEFAULT 0,
          platform TEXT NOT NULL DEFAULT '',
          air_weekday INTEGER,
          nsfw INTEGER NOT NULL DEFAULT 0,
          json TEXT,
          basic INTEGER NOT NULL DEFAULT 0,
          detail INTEGER NOT NULL DEFAULT 0,
          missing INTEGER NOT NULL DEFAULT 0,
          source TEXT NOT NULL DEFAULT '',
          fetched_at INTEGER NOT NULL,
          checked_at INTEGER NOT NULL,
          change_version INTEGER
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS episode_sets(
          subject_id INTEGER PRIMARY KEY,
          source TEXT NOT NULL DEFAULT '',
          fetched_at INTEGER NOT NULL,
          checked_at INTEGER NOT NULL,
          change_version INTEGER
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS episodes(
          episode_id INTEGER PRIMARY KEY,
          subject_id INTEGER NOT NULL,
          type INTEGER NOT NULL DEFAULT 0,
          sort REAL NOT NULL DEFAULT 0,
          ep REAL,
          name TEXT NOT NULL DEFAULT '',
          name_cn TEXT NOT NULL DEFAULT '',
          airdate TEXT NOT NULL DEFAULT ''
        )''');
      await db.execute('CREATE INDEX IF NOT EXISTS episodes_subject ON episodes(subject_id, type, sort)');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS posters(
          subject_id INTEGER NOT NULL,
          size TEXT NOT NULL,
          url TEXT,
          path TEXT,
          fetched_at INTEGER,
          failed_at INTEGER,
          PRIMARY KEY(subject_id, size)
        )''');
      await db.execute('CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    }
  }

  // ------------------------------------------------------------------ kv

  Future<String?> getValue(String key) async {
    final r = await db.query('kv', columns: ['value'], where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value']! as String;
  }

  Future<void> setValue(String key, String value) =>
      db.insert('kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  // ------------------------------------------------------------------ 条目

  Future<MoMetaSubject?> subject(int id) async {
    final r = await db.query('subjects', where: 'subject_id = ?', whereArgs: [id]);
    return r.isEmpty ? null : MoMetaSubject._(r.first);
  }

  /// 一次读几部（没有的不在结果里）。
  Future<Map<int, MoMetaSubject>> subjects(Iterable<int> ids) async {
    final list = ids.toSet().toList();
    final out = <int, MoMetaSubject>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      final rows = await db.query('subjects', where: 'subject_id IN (${List.filled(chunk.length, '?').join(',')})', whereArgs: chunk);
      for (final r in rows) {
        final s = MoMetaSubject._(r);
        out[s.id] = s;
      }
    }
    return out;
  }

  /// 写一部取到的完整条目（[json] 是 `/v0` 形状；null 表示来源说没有这部）。整行换掉。
  Future<void> putSubject(
    int id,
    Map<String, Object?>? json, {
    required String source,
    required DateTime at,
    bool basic = true,
    bool detail = true,
    int? changeVersion,
  }) async {
    final ms = at.millisecondsSinceEpoch;
    await db.insert(
      'subjects',
      {
        ..._columns(id, json == null ? null : moTrimSubjectJson(json)),
        'basic': json == null ? 0 : (basic ? 1 : 0),
        'detail': json == null ? 0 : (detail ? 1 : 0),
        'missing': json == null ? 1 : 0,
        'source': source,
        'fetched_at': ms,
        'checked_at': ms,
        'change_version': changeVersion,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 列表接口（每日放送、季度、搜索）带回来的残缺条目：本机没有这部、或者本机的也是残缺的才写，
  /// 不盖掉完整条目。
  Future<void> putPartial(Iterable<MoBgmCatalogItem> items, {required String source, required DateTime at}) async {
    final list = items.toList();
    if (list.isEmpty) return;
    final ms = at.millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final item in list) {
        final old = await txn.query('subjects', columns: ['basic', 'detail', 'missing', 'fetched_at'], where: 'subject_id = ?', whereArgs: [item.id]);
        if (old.isNotEmpty) {
          final o = old.first;
          if (o['basic'] == 1 || o['detail'] == 1) continue;
          if ((o['fetched_at']! as int) > ms) continue;
        }
        await txn.insert(
          'subjects',
          {
            ..._columns(item.id, moTrimSubjectJson(item.toJson())),
            'basic': 0,
            'detail': 0,
            'missing': 0,
            'source': source,
            'fetched_at': ms,
            'checked_at': ms,
            'change_version': null,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  /// 核对过、没变：只更新核对时间（和摩多服务的版本号）。
  Future<void> touchSubject(int id, DateTime at, {int? changeVersion}) => db.update(
        'subjects',
        {'checked_at': at.millisecondsSinceEpoch, if (changeVersion != null) 'change_version': changeVersion},
        where: 'subject_id = ?',
        whereArgs: [id],
      );

  /// 迁移用：把旧缓存里的一份合进来。和已有的合并（新的字段盖旧的），basic / detail 取并集，
  /// 时间取新的。
  Future<void> mergeLegacy(
    int id,
    Map<String, Object?>? json, {
    required bool basic,
    required bool detail,
    required String source,
    required DateTime fetchedAt,
    DatabaseExecutor? txn,
  }) async {
    final ex = txn ?? db;
    final old = await ex.query('subjects', where: 'subject_id = ?', whereArgs: [id]);
    final ms = fetchedAt.millisecondsSinceEpoch;
    if (json == null) {
      // 旧缓存里记着「没有这部」：本机已经有这部的话不动。
      if (old.isNotEmpty) return;
      await ex.insert('subjects', {
        ..._columns(id, null),
        'missing': 1,
        'source': source,
        'fetched_at': ms,
        'checked_at': ms,
      });
      return;
    }
    if (old.isEmpty || old.first['missing'] == 1) {
      await ex.insert(
        'subjects',
        {
          ..._columns(id, moTrimSubjectJson(json)),
          'basic': basic ? 1 : 0,
          'detail': detail ? 1 : 0,
          'missing': 0,
          'source': source,
          'fetched_at': ms,
          'checked_at': ms,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return;
    }
    final o = old.first;
    final oldJson = o['json'] == null ? <String, Object?>{} : (jsonDecode(o['json']! as String) as Map).cast<String, Object?>();
    final oldAt = o['fetched_at']! as int;
    final newer = ms >= oldAt;
    final merged = newer ? {...oldJson, ...json} : {...json, ...oldJson};
    // 图片两份各有不同的尺寸（识别只存 common，番剧页有 large）：合起来。
    final images = <String, Object?>{
      if ((newer ? oldJson : json)['images'] is Map) ...((newer ? oldJson : json)['images'] as Map).cast<String, Object?>(),
      if ((newer ? json : oldJson)['images'] is Map) ...((newer ? json : oldJson)['images'] as Map).cast<String, Object?>(),
    };
    if (images.isNotEmpty) merged['images'] = images;
    // 别名只在 basic 的那份里有。
    if (merged['infobox'] == null && (oldJson['infobox'] ?? json['infobox']) != null) merged['infobox'] = oldJson['infobox'] ?? json['infobox'];
    await ex.update(
      'subjects',
      {
        ..._columns(id, moTrimSubjectJson(merged)),
        'basic': (o['basic'] == 1 || basic) ? 1 : 0,
        'detail': (o['detail'] == 1 || detail) ? 1 : 0,
        'missing': 0,
        'source': newer ? source : o['source'],
        'fetched_at': newer ? ms : oldAt,
        'checked_at': newer ? ms : o['checked_at'],
      },
      where: 'subject_id = ?',
      whereArgs: [id],
    );
  }

  static Map<String, Object?> _columns(int id, Map<String, Object?>? json) {
    if (json == null) {
      return {'subject_id': id, 'json': null, 'name': '', 'name_cn': '', 'date': null, 'eps': 0, 'platform': '', 'air_weekday': null, 'nsfw': 0};
    }
    final s = MoBgmSubject.fromJson({...json, 'id': id});
    final c = MoBgmCatalogItem.fromJson({...json, 'id': id});
    return {
      'subject_id': id,
      'json': jsonEncode(json),
      'name': s.name,
      'name_cn': s.nameCn,
      'date': s.date,
      'eps': s.eps,
      'platform': s.platform,
      'air_weekday': c.airWeekday,
      'nsfw': s.nsfw ? 1 : 0,
    };
  }

  // ------------------------------------------------------------------ 剧集

  Future<MoMetaEpisodes?> episodes(int subjectId) async {
    final set = await db.query('episode_sets', where: 'subject_id = ?', whereArgs: [subjectId]);
    if (set.isEmpty) return null;
    final rows = await db.query('episodes', where: 'subject_id = ?', whereArgs: [subjectId], orderBy: 'type, sort, episode_id');
    final s = set.first;
    return MoMetaEpisodes(
      subjectId: subjectId,
      episodes: [for (final r in rows) _episode(r)],
      source: (s['source'] as String?) ?? '',
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(s['fetched_at']! as int),
      checkedAt: DateTime.fromMillisecondsSinceEpoch(s['checked_at']! as int),
      changeVersion: s['change_version'] as int?,
    );
  }

  /// 每部番存着的本篇有几集、最后一集哪天放送（没写日期时是空串）；没存章节的不在里面。
  Future<Map<int, MoChapterEnds>> chapterEnds(Iterable<int> ids) async {
    final list = ids.toSet().toList();
    final out = <int, MoChapterEnds>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      final where = 'WHERE type = 0 AND subject_id IN (${List.filled(chunk.length, '?').join(',')}) GROUP BY subject_id';
      const day = "CASE WHEN airdate GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' THEN airdate END";
      final days = {
        for (final r in await db.rawQuery('SELECT subject_id, MAX($day) AS d FROM episodes $where', chunk))
          r['subject_id']! as int: DateTime.tryParse((r['d'] as String?) ?? ''),
      };
      // 只有一个 MAX 时，SQLite 的 airdate 取的是最大的那一行。
      for (final r in await db.rawQuery(
          'SELECT subject_id, COUNT(*) AS n, MAX(COALESCE(ep, sort)) AS last, airdate FROM episodes $where', chunk)) {
        final id = r['subject_id']! as int;
        out[id] = (
          count: (r['n']! as num).toInt(),
          lastDated: days[id],
          lastHasDate: DateTime.tryParse((r['airdate'] as String?) ?? '') != null,
        );
      }
    }
    return out;
  }

  static MoBgmEpisode _episode(Map<String, Object?> r) => MoBgmEpisode(
        id: r['episode_id']! as int,
        type: (r['type'] as int?) ?? 0,
        sort: (r['sort'] as num?)?.toDouble() ?? 0,
        ep: (r['ep'] as num?)?.toDouble(),
        name: (r['name'] as String?) ?? '',
        nameCn: (r['name_cn'] as String?) ?? '',
        airdate: (r['airdate'] as String?) ?? '',
      );

  /// 写一部番的全部章节（整份换掉）。
  Future<void> putEpisodes(
    int subjectId,
    List<MoBgmEpisode> list, {
    required String source,
    required DateTime at,
    int? changeVersion,
    DatabaseExecutor? txn,
  }) async {
    Future<void> body(DatabaseExecutor t) async {
      await t.delete('episodes', where: 'subject_id = ?', whereArgs: [subjectId]);
      for (final e in list) {
        await t.insert(
          'episodes',
          {
            'episode_id': e.id,
            'subject_id': subjectId,
            'type': e.type,
            'sort': e.sort,
            'ep': e.ep,
            'name': e.name,
            'name_cn': e.nameCn,
            'airdate': e.airdate,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      final ms = at.millisecondsSinceEpoch;
      await t.insert(
        'episode_sets',
        {'subject_id': subjectId, 'source': source, 'fetched_at': ms, 'checked_at': ms, 'change_version': changeVersion},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (txn != null) return body(txn);
    await db.transaction(body);
  }

  Future<void> touchEpisodes(int subjectId, DateTime at, {int? changeVersion}) => db.update(
        'episode_sets',
        {'checked_at': at.millisecondsSinceEpoch, if (changeVersion != null) 'change_version': changeVersion},
        where: 'subject_id = ?',
        whereArgs: [subjectId],
      );

  // ------------------------------------------------------------------ 海报

  Future<MoMetaPoster?> poster(int subjectId, String size) async {
    final r = await db.query('posters', where: 'subject_id = ? AND size = ?', whereArgs: [subjectId, size]);
    return r.isEmpty ? null : MoMetaPoster._(r.first);
  }

  Future<void> putPoster(int subjectId, String size, {String? url, String? path, DateTime? fetchedAt, DateTime? failedAt}) => db.insert(
        'posters',
        {
          'subject_id': subjectId,
          'size': size,
          'url': url,
          'path': path,
          'fetched_at': fetchedAt?.millisecondsSinceEpoch,
          'failed_at': failedAt?.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// 某个尺寸的海报文件（有的才在里面）。
  Future<Map<int, String>> posterPaths(String size) async {
    final rows = await db.query('posters', columns: ['subject_id', 'path'], where: 'size = ? AND path IS NOT NULL', whereArgs: [size]);
    return {for (final r in rows) r['subject_id']! as int: r['path']! as String};
  }

  Future<List<MoMetaPoster>> allPosters() async => [for (final r in await db.query('posters')) MoMetaPoster._(r)];

  Future<void> deletePoster(int subjectId, String size) =>
      db.delete('posters', where: 'subject_id = ? AND size = ?', whereArgs: [subjectId, size]);

  // ------------------------------------------------------------------ 计数（报告、迁移前后对照）

  Future<Map<String, int>> counts() async {
    Future<int> n(String sql) async => ((await db.rawQuery(sql)).first.values.first as int?) ?? 0;
    return {
      'subjects': await n('SELECT COUNT(*) FROM subjects'),
      'subjects_basic': await n('SELECT COUNT(*) FROM subjects WHERE basic = 1'),
      'subjects_detail': await n('SELECT COUNT(*) FROM subjects WHERE detail = 1'),
      'subjects_partial': await n('SELECT COUNT(*) FROM subjects WHERE basic = 0 AND detail = 0 AND missing = 0'),
      'subjects_missing': await n('SELECT COUNT(*) FROM subjects WHERE missing = 1'),
      'episode_sets': await n('SELECT COUNT(*) FROM episode_sets'),
      'episodes': await n('SELECT COUNT(*) FROM episodes'),
      'posters': await n('SELECT COUNT(*) FROM posters WHERE path IS NOT NULL'),
    };
  }
}

/// 存着的一部番。
class MoMetaSubject {
  MoMetaSubject._(Map<String, Object?> r)
      : id = r['subject_id']! as int,
        json = r['json'] == null ? null : (jsonDecode(r['json']! as String) as Map).cast<String, Object?>(),
        basic = r['basic'] == 1,
        detail = r['detail'] == 1,
        missing = r['missing'] == 1,
        source = (r['source'] as String?) ?? '',
        fetchedAt = DateTime.fromMillisecondsSinceEpoch(r['fetched_at']! as int),
        checkedAt = DateTime.fromMillisecondsSinceEpoch(r['checked_at']! as int),
        changeVersion = r['change_version'] as int?;

  final int id;
  final Map<String, Object?>? json;

  /// 有识别要的字段（别名）：取过完整条目。
  final bool basic;

  /// 有番剧页要的字段（简介、标签）。
  final bool detail;

  /// 来源说没有这部。
  final bool missing;
  final String source;
  final DateTime fetchedAt;
  final DateTime checkedAt;
  final int? changeVersion;

  MoBgmSubject? get subject => json == null ? null : MoBgmSubject.fromJson({...json!, 'id': id});
  MoBgmCatalogItem? get catalog => json == null ? null : MoBgmCatalogItem.fromJson({...json!, 'id': id});
}

class MoMetaEpisodes {
  const MoMetaEpisodes({
    required this.subjectId,
    required this.episodes,
    required this.source,
    required this.fetchedAt,
    required this.checkedAt,
    this.changeVersion,
  });
  final int subjectId;
  final List<MoBgmEpisode> episodes;
  final String source;
  final DateTime fetchedAt;
  final DateTime checkedAt;
  final int? changeVersion;
}

class MoMetaPoster {
  MoMetaPoster._(Map<String, Object?> r)
      : subjectId = r['subject_id']! as int,
        size = r['size']! as String,
        url = r['url'] as String?,
        path = r['path'] as String?,
        fetchedAt = r['fetched_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['fetched_at']! as int),
        failedAt = r['failed_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['failed_at']! as int);
  final int subjectId;
  final String size;
  final String? url;
  final String? path;
  final DateTime? fetchedAt;
  final DateTime? failedAt;
}

/// [moTrimSubjectJson] 留哪些字段的版本，写在存下的条目里（`mo_trim`）。2：番剧页资料。番剧页读到旧版本存的
/// 完整条目时重取一次（`MoBangumiRepository._metaCatalogSubject`），识别那条路不管。
const moTrimVersion = 2;

/// 条目 JSON 只留用得上的字段（识别、番剧页、找番、以后的本周放送）；infobox 只留别名、中文名和番剧页资料用的几项。
Map<String, Object?> moTrimSubjectJson(Map<String, Object?> j) {
  const keep = {
    'id', 'name', 'name_cn', 'date', 'air_date', 'platform', 'eps', 'total_episodes', 'eps_count', 'images', 'image',
    'rating', 'score', 'rank', 'air_weekday', 'tags', 'summary', 'sites', 'nsfw', 'type',
    // 摩多服务的条目带着的番剧页「关联」（`relations` 和整条线 `series`），跟着条目存、跟着条目更新。
    'mo_related',
    // 番剧页的资料（[MoSubjectFacts]）：摩多服务给的季度、原作类型、导演、制作公司，两种来源都有的收藏人数；
    // 官方来源推原作类型要 meta_tags。不留的话第二次打开（读这里）资料头就少了这些。
    'mo_season', 'mo_source_type', 'mo_directors', 'mo_studios', 'meta_tags', 'collection',
  };
  final out = <String, Object?>{
    for (final e in j.entries)
      if (keep.contains(e.key)) e.key: e.value,
  };
  final infobox = j['infobox'];
  if (infobox is List) {
    // 别名、中文名给识别用；导演、总导演、动画制作、原作给官方来源的番剧页资料用。
    const keys = {'别名', '中文名', '导演', '总导演', '动画制作', '原作'};
    final kept = [for (final i in infobox) if (i is Map && keys.contains(i['key'])) i];
    if (kept.isNotEmpty) out['infobox'] = kept;
  }
  final tags = out['tags'];
  if (tags is List && tags.length > 12) out['tags'] = tags.sublist(0, 12);
  out['mo_trim'] = moTrimVersion;
  return out;
}
