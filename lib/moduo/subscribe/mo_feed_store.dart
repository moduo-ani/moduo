import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:sqflite/sqflite.dart';

/// 一个订阅源（`feeds` 表的一行）。**不含地址**：地址整串在凭据存储里，键是 [secretKey]。
class MoFeed {
  const MoFeed({
    required this.id,
    required this.host,
    required this.secretKey,
    this.label = '',
    this.origin = 'manual',
    this.intervalMinutes = 30,
    this.etag,
    this.lastModified,
    this.lastFetch,
    this.lastOk,
    this.lastError,
    this.failures = 0,
    this.itemCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
    this.siteKey,
    this.siteName = '',
  });

  /// UUID（将来同步、找番写同一张表都用它）。
  final String id;

  /// 只用来显示的主机名（`rss.example.com`）。
  final String host;
  final String secretKey;

  /// 订阅源自己的标题（RSS 的 channel/title），可能为空。
  final String label;

  /// `manual`（用户粘贴的）；从找番建的是 `site:<站点>`。
  final String origin;
  final int intervalMinutes;
  final String? etag;
  final String? lastModified;

  /// 上次拉取（不管成败）、上次成功的时间。
  final DateTime? lastFetch;
  final DateTime? lastOk;

  /// 上次失败的原因：`MoFeedErrorKind.name`，加上 http 状态码（`http:503`）。不含地址。
  final String? lastError;
  final int failures;
  final int itemCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// 删除标记（同步用；删了的行留着）。
  final bool deleted;

  /// 站点订阅源（从找番的番剧页建的）在站点上是哪一个：蜜柑是 `mikan:<番剧 id>:<字幕组 id>`。
  /// 粘贴的订阅源为 null。
  final String? siteKey;

  /// 站点订阅源给人看的名字（字幕组名）；列表里写「蜜柑计划 · 字幕组」，不写地址。
  final String siteName;

  /// 从找番建的站点订阅源（`origin` 是 `site:<站点>`）。
  bool get isSite => origin.startsWith('site:');

  Map<String, Object?> toRow() => {
        'id': id,
        'label': label,
        'host': host,
        'secret_key': secretKey,
        'origin': origin,
        'interval_min': intervalMinutes,
        'etag': etag,
        'last_modified': lastModified,
        'last_fetch': lastFetch?.millisecondsSinceEpoch,
        'last_ok': lastOk?.millisecondsSinceEpoch,
        'last_error': lastError,
        'failures': failures,
        'item_count': itemCount,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
        // 粘贴的订阅源不写这两列（用默认值）：旧版本的表里没有它们，升级测试直接往旧表里插。
        if (siteKey != null) 'site_key': siteKey,
        if (siteName.isNotEmpty) 'site_name': siteName,
      };

  static DateTime? _t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;

  static MoFeed fromRow(Map<String, Object?> r) => MoFeed(
        id: r['id']! as String,
        label: (r['label'] as String?) ?? '',
        host: r['host']! as String,
        secretKey: r['secret_key']! as String,
        origin: (r['origin'] as String?) ?? 'manual',
        intervalMinutes: (r['interval_min'] as int?) ?? 30,
        etag: r['etag'] as String?,
        lastModified: r['last_modified'] as String?,
        lastFetch: _t(r['last_fetch']),
        lastOk: _t(r['last_ok']),
        lastError: r['last_error'] as String?,
        failures: (r['failures'] as int?) ?? 0,
        itemCount: (r['item_count'] as int?) ?? 0,
        createdAt: _t(r['created_at'])!,
        updatedAt: _t(r['updated_at'])!,
        deleted: r['deleted'] == 1,
        siteKey: r['site_key'] as String?,
        siteName: (r['site_name'] as String?) ?? '',
      );

  MoFeed copyWith({
    String? label,
    String? etag,
    String? lastModified,
    DateTime? lastFetch,
    DateTime? lastOk,
    String? lastError,
    bool clearError = false,
    int? failures,
    int? itemCount,
    DateTime? updatedAt,
    bool? deleted,
  }) =>
      MoFeed(
        id: id,
        host: host,
        secretKey: secretKey,
        label: label ?? this.label,
        origin: origin,
        intervalMinutes: intervalMinutes,
        etag: etag ?? this.etag,
        lastModified: lastModified ?? this.lastModified,
        lastFetch: lastFetch ?? this.lastFetch,
        lastOk: lastOk ?? this.lastOk,
        lastError: clearError ? null : (lastError ?? this.lastError),
        failures: failures ?? this.failures,
        itemCount: itemCount ?? this.itemCount,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deleted: deleted ?? this.deleted,
        siteKey: siteKey,
        siteName: siteName,
      );
}

/// 订阅的数据库 `subscriptions.db`。和媒体库的库分开：
/// 媒体库可以重建，订阅不能跟着丢。最早只有 `feeds`；后来的 `follows`、`rules`、`items`
/// 是新加的表，加的时候不动 `feeds` 里已有的数据。
class MoFeedStore {
  MoFeedStore._(this.db);

  final Database db;

  static const fileName = 'subscriptions.db';

  /// v6：`follows` 扩成「我和这部番的关系」（追番状态、看到第几集、评分，每个字段带
  /// 更新时间和来源），加逐集观看状态 `episode_marks`、按同步对象分行的 `sync_state`、`kv`。
  static const version = 6;

  static MoFeedStore? _instance;
  static Future<MoFeedStore>? _opening;

  static Future<MoFeedStore> instance() async {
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

  /// 打开。这个库不能丢：要升级表结构时先在旁边留一份备份（`subscriptions.db.v<旧版本>.bak`，
  /// 已经有就不覆盖，留最早的那份）；升级失败时把备份拷回去再把错误抛出去，原来的数据不受影响。
  static Future<MoFeedStore> openAt(String path, {DatabaseFactory? factory}) async {
    final f = factory ?? moDatabaseFactory;
    File? backup;
    if (path != inMemoryDatabasePath && File(path).existsSync()) {
      final old = await _versionOf(f, path);
      if (old > 0 && old < version) {
        backup = File('$path.v$old.bak');
        if (!backup.existsSync()) File(path).copySync(backup.path);
      }
    }
    try {
      final db = await f.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: version,
          onCreate: (db, v) => applyMigrations(db, 0, v),
          onUpgrade: applyMigrations,
        ),
      );
      return MoFeedStore._(db);
    } catch (e) {
      if (backup != null && backup.existsSync()) {
        try {
          backup.copySync(path);
          debugPrint('[MoFeedStore] 升级失败，已退回升级前的订阅数据：${e.runtimeType}');
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<int> _versionOf(DatabaseFactory f, String path) async {
    try {
      final probe = await f.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
      try {
        return await probe.getVersion();
      } finally {
        await probe.close();
      }
    } catch (_) {
      return 0;
    }
  }

  @visibleForTesting
  static void debugSetInstance(MoFeedStore? value) {
    _instance = value;
    _opening = null;
  }

  @visibleForTesting
  static Future<void> applyMigrations(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 1) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS feeds(
          id TEXT PRIMARY KEY,
          label TEXT NOT NULL DEFAULT '',
          host TEXT NOT NULL,
          secret_key TEXT NOT NULL,
          origin TEXT NOT NULL DEFAULT 'manual',
          interval_min INTEGER NOT NULL DEFAULT 30,
          etag TEXT,
          last_modified TEXT,
          last_fetch INTEGER,
          last_ok INTEGER,
          last_error TEXT,
          failures INTEGER NOT NULL DEFAULT 0,
          item_count INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0
        )''');
    }
    // 追番、下载规则、条目记录。只加新表，不动 feeds 里已有的数据。
    if (oldVersion < 2 && newVersion >= 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS follows(
          id TEXT PRIMARY KEY,
          subject_id INTEGER,
          title TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'watching',
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0
        )''');
      await db.execute('CREATE INDEX IF NOT EXISTS follows_subject ON follows(subject_id)');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS rules(
          id TEXT PRIMARY KEY,
          follow_id TEXT NOT NULL,
          feed_ids TEXT NOT NULL DEFAULT '[]',
          aliases TEXT NOT NULL DEFAULT '[]',
          groups TEXT NOT NULL DEFAULT '[]',
          resolutions TEXT NOT NULL DEFAULT '[]',
          subtitle_langs TEXT NOT NULL DEFAULT '[]',
          must_contain TEXT NOT NULL DEFAULT '[]',
          must_not TEXT NOT NULL DEFAULT '[]',
          save_path TEXT NOT NULL DEFAULT '',
          auto INTEGER NOT NULL DEFAULT 0,
          auto_since INTEGER,
          total_cap INTEGER NOT NULL DEFAULT 30,
          added_count INTEGER NOT NULL DEFAULT 0,
          paused_reason TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS items(
          feed_id TEXT NOT NULL,
          key_hash TEXT NOT NULL,
          title TEXT NOT NULL,
          published INTEGER,
          size INTEGER,
          info_hash TEXT,
          work TEXT,
          episode REAL,
          episode_end REAL,
          grp TEXT,
          resolution TEXT,
          version INTEGER,
          rule_id TEXT,
          state TEXT NOT NULL DEFAULT 'seen',
          reason TEXT,
          seen_at INTEGER NOT NULL,
          acted_at INTEGER,
          PRIMARY KEY(feed_id, key_hash)
        )''');
      await db.execute('CREATE INDEX IF NOT EXISTS items_rule ON items(rule_id, state)');
    }
    // 规则的版本偏好；记录里第一次在 qBittorrent 里看到这个任务的时间。只加列。
    if (oldVersion < 3 && newVersion >= 3) {
      Future<bool> has(String table, String column) async =>
          (await db.rawQuery('PRAGMA table_info($table)')).any((r) => r['name'] == column);
      if (!await has('rules', 'version_prefs')) {
        await db.execute("ALTER TABLE rules ADD COLUMN version_prefs TEXT NOT NULL DEFAULT ''");
      }
      if (!await has('items', 'confirmed_at')) {
        await db.execute('ALTER TABLE items ADD COLUMN confirmed_at INTEGER');
        // 升级前加的任务没核实过，一律当作确认过：宁可不报，也不劝人重下（用户可能早就下完删了任务）。
        await db.execute("UPDATE items SET confirmed_at = COALESCE(acted_at, seen_at) WHERE state = 'added'");
      }
    }
    // 「只要选中的版本，没有就不下」。只加列。
    if (oldVersion < 4 && newVersion >= 4) {
      final cols = await db.rawQuery('PRAGMA table_info(rules)');
      if (!cols.any((r) => r['name'] == 'strict_versions')) {
        await db.execute('ALTER TABLE rules ADD COLUMN strict_versions INTEGER NOT NULL DEFAULT 0');
      }
      // 累计上限从这一步起只算自动下载加的；之前没有自动下载，以前手动加的不算。
      await db.execute('UPDATE rules SET added_count = 0');
    }
    // 站点订阅源（从找番建的）是站点上的哪一个、给人看的名字；规则「按订阅源认」。只加列，旧数据不动：
    // 以前的订阅源都是粘贴的（site_key 空），以前的规则都按作品名和字幕组认（feed_scoped 0）。
    if (oldVersion < 5 && newVersion >= 5) {
      Future<bool> has(String table, String column) async =>
          (await db.rawQuery('PRAGMA table_info($table)')).any((r) => r['name'] == column);
      if (!await has('feeds', 'site_key')) await db.execute('ALTER TABLE feeds ADD COLUMN site_key TEXT');
      if (!await has('feeds', 'site_name')) {
        await db.execute("ALTER TABLE feeds ADD COLUMN site_name TEXT NOT NULL DEFAULT ''");
      }
      if (!await has('rules', 'feed_scoped')) {
        await db.execute('ALTER TABLE rules ADD COLUMN feed_scoped INTEGER NOT NULL DEFAULT 0');
      }
    }
    // 追番数据。只加列和新表，订阅的数据不动。
    if (oldVersion < 6 && newVersion >= 6) {
      Future<bool> has(String table, String column) async =>
          (await db.rawQuery('PRAGMA table_info($table)')).any((r) => r['name'] == column);
      // collection：0 未标记、1 想看、2 看过、3 在看、4 搁置、5 抛弃（照 Bangumi 的编号）。
      // ep_status：看到第几集（前 N 集都看过；不连着时是最后一个看过的集号）。rating：0–10，0 没评分。
      // *_at：本机这个字段最后一次改的时间；*_origin：现在的值从哪来（local / migrated / bangumi / moduo）。
      for (final (col, ddl) in [
        ('collection', 'INTEGER NOT NULL DEFAULT 0'),
        ('collection_at', 'INTEGER'),
        ('collection_origin', "TEXT NOT NULL DEFAULT ''"),
        ('ep_status', 'INTEGER NOT NULL DEFAULT 0'),
        ('ep_status_at', 'INTEGER'),
        ('ep_status_origin', "TEXT NOT NULL DEFAULT ''"),
        ('rating', 'INTEGER NOT NULL DEFAULT 0'),
        ('rating_at', 'INTEGER'),
        ('rating_origin', "TEXT NOT NULL DEFAULT ''"),
      ]) {
        if (!await has('follows', col)) await db.execute('ALTER TABLE follows ADD COLUMN $col $ddl');
      }
      // 逐集的观看状态：Bangumi 不能直接写「看到第 N 集」，只能逐集标，本机自己存。
      // state：0 未看、2 看过、3 抛弃（照 Bangumi 章节状态的编号）。ep：这一集在条目里的集号。main：本篇。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS episode_marks(
          subject_id INTEGER NOT NULL,
          episode_id INTEGER NOT NULL,
          ep REAL NOT NULL DEFAULT 0,
          main INTEGER NOT NULL DEFAULT 1,
          state INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL,
          origin TEXT NOT NULL DEFAULT 'local',
          PRIMARY KEY(subject_id, episode_id)
        )''');
      // 一部番对一个同步对象（bangumi / moduo）一行。dirty：待推的字段；pull_skip：本机改回了未标记，
      // 回拉时跳过这部；remote_snapshot：上次同步完时对方的值（三方比较用）。这一批只建表。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_state(
          follow_id TEXT NOT NULL,
          target TEXT NOT NULL,
          remote_snapshot TEXT,
          synced_at INTEGER,
          dirty TEXT NOT NULL DEFAULT '[]',
          pull_skip INTEGER NOT NULL DEFAULT 0,
          last_error TEXT,
          attempts INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(follow_id, target)
        )''');
      await db.execute('CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      // 同一个条目只留一条没删的追番（以前建订阅会复用，按理没有重复；有的话并到最早的那条）。
      final dups = await db.rawQuery(
          'SELECT subject_id FROM follows WHERE deleted = 0 AND subject_id IS NOT NULL GROUP BY subject_id HAVING COUNT(*) > 1');
      for (final d in dups) {
        final rows = await db.query('follows',
            where: 'deleted = 0 AND subject_id = ?', whereArgs: [d['subject_id']], orderBy: 'created_at ASC, id ASC');
        final keep = rows.first['id']! as String;
        for (final r in rows.skip(1)) {
          await db.update('rules', {'follow_id': keep}, where: 'follow_id = ?', whereArgs: [r['id']]);
          await db.update('follows', {'deleted': 1}, where: 'id = ?', whereArgs: [r['id']]);
        }
      }
      // 现有的订阅：算「在看」，来源记成迁移。
      await db.execute(
          "UPDATE follows SET collection = 3, collection_at = updated_at, collection_origin = 'migrated' WHERE deleted = 0 AND collection = 0");
    }
  }

  /// 写一条追番的基本字段（id、条目、名字、时间、删除标记）。已有的行只改这几列，不碰追番状态那些列
  /// （以前整行换掉，v6 之后会把状态冲掉）。
  static Future<void> putFollowRow(DatabaseExecutor db, Map<String, Object?> row) async {
    final id = row['id'];
    final base = {for (final e in row.entries) if (e.key != 'id') e.key: e.value};
    final n = await db.update('follows', base, where: 'id = ?', whereArgs: [id]);
    if (n == 0) await db.insert('follows', row);
  }

  Future<List<MoFeed>> feeds({bool includeDeleted = false}) async {
    final rows = await db.query('feeds',
        where: includeDeleted ? null : 'deleted = 0', orderBy: 'created_at ASC');
    return [for (final r in rows) MoFeed.fromRow(r)];
  }

  Future<void> put(MoFeed f) => db.insert('feeds', f.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
}
