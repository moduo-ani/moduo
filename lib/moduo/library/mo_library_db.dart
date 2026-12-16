import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:sqflite/sqflite.dart';

/// 摩多自己的媒体库数据库 `moduo_library.db`。
/// 和观看记录库 `watch_history.db` 分开，放在同一个数据目录里（测试配置
/// `MODUO_PROFILE` 下跟着配置目录走，见 `StorageService.getAppStorageDirectory`）。
///
/// 键是「来源 + 相对路径」：来源是 `source_kind`（local / webdav / smb）加
/// `source_id`（本机是媒体库文件夹的绝对路径，WebDAV / SMB 是连接 id），相对路径
/// 按名字用 `/` 拼，来源根是空串。另存一列 `locator`：列目录和播放时用的原样路径
/// （本机绝对路径；WebDAV / SMB 是服务器列目录返回的路径）。
class MoLibraryDb {
  MoLibraryDb._(this.db);

  final Database db;

  static const String fileName = 'moduo_library.db';

  /// 表结构版本。改表时加一，并在 [applyMigrations] 里写升级步骤。
  static const int version = 10;

  static MoLibraryDb? _instance;
  static Future<MoLibraryDb>? _opening;

  /// 打开（或复用）数据目录里的库。
  static Future<MoLibraryDb> instance() async {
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

  /// 打开指定路径的库（测试用 `inMemoryDatabasePath`）。要升级表结构时先在旁边留一份备份
  /// （`moduo_library.db.v<旧版本>.bak`，已经有就不覆盖，留最早的那份，和订阅库一样）；升级失败时把备份
  /// 拷回去再把错误抛出去。
  static Future<MoLibraryDb> openAt(
    String path, {
    DatabaseFactory? factory,
  }) async {
    final f = factory ?? moDatabaseFactory;
    File? backup;
    if (path != inMemoryDatabasePath && File(path).existsSync()) {
      final old = await _versionOf(f, path);
      if (old > 0 && old < version) {
        backup = File('$path.v$old.bak');
        if (!backup.existsSync()) File(path).copySync(backup.path);
      }
    }
    final options = OpenDatabaseOptions(
      version: version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, v) => applyMigrations(db, 0, v),
      onUpgrade: applyMigrations,
    );
    try {
      final db = await f.openDatabase(path, options: options);
      return MoLibraryDb._(db);
    } catch (e) {
      if (backup != null && backup.existsSync()) {
        try {
          backup.copySync(path);
          debugPrint('[MoLibraryDb] 升级失败，已退回升级前的媒体库：${e.runtimeType}');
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

  /// 测试用：换成指定的库（null 时下次 [instance] 重新打开）。
  @visibleForTesting
  static void debugSetInstance(MoLibraryDb? value) {
    _instance = value;
    _opening = null;
  }

  Future<void> close() async {
    if (identical(_instance, this)) _instance = null;
    await db.close();
  }

  /// 升级步骤。每一步都要幂等（`IF NOT EXISTS`），免得半路失败后重开出错。
  @visibleForTesting
  static Future<void> applyMigrations(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 1) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS scan_roots(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          rel_path TEXT NOT NULL,
          locator TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          last_scan_at INTEGER,
          last_error TEXT,
          UNIQUE(source_kind, source_id, rel_path)
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS dirs(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          rel_path TEXT NOT NULL,
          parent_path TEXT,
          locator TEXT NOT NULL,
          mtime INTEGER,
          listed_at INTEGER,
          PRIMARY KEY(source_kind, source_id, rel_path)
        )''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_dirs_parent
          ON dirs(source_kind, source_id, parent_path)''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS files(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          rel_path TEXT NOT NULL,
          dir_path TEXT NOT NULL,
          name TEXT NOT NULL,
          locator TEXT NOT NULL,
          size INTEGER,
          mtime INTEGER,
          first_seen INTEGER NOT NULL,
          last_seen INTEGER NOT NULL,
          parser_version INTEGER NOT NULL,
          title TEXT,
          season INTEGER,
          episode REAL,
          episode_end REAL,
          kind TEXT,
          year INTEGER,
          work_title TEXT,
          parsed TEXT,
          PRIMARY KEY(source_kind, source_id, rel_path)
        )''');
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_files_dir
          ON files(source_kind, source_id, dir_path)''');
    }
    if (oldVersion < 2) {
      // 识别结果。每个文件对上的条目和集直接记在 files 上（删文件时
      // 跟着删）；作品组的识别状态在 groups；人工指定在 overrides（优先于自动，
      // 人工改正时写入）；Bangumi 数据的缓存在 bgm_cache；海报在 posters。
      final columns = (await db.rawQuery('PRAGMA table_info(files)'))
          .map((r) => r['name'] as String)
          .toSet();
      Future<void> addColumn(String name, String type) async {
        if (!columns.contains(name)) {
          await db.execute('ALTER TABLE files ADD COLUMN $name $type');
        }
      }

      await addColumn('subject_id', 'INTEGER');
      await addColumn('series_title', 'TEXT');
      await addColumn('episode_id', 'INTEGER');
      await addColumn('episode_number', 'REAL');
      await addColumn('episode_sort', 'REAL');
      await addColumn('episode_title', 'TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS groups(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          group_dir TEXT NOT NULL,
          state TEXT NOT NULL,
          subject_id INTEGER,
          title TEXT,
          score REAL,
          candidates TEXT,
          queries TEXT,
          files_sig TEXT,
          recognized_at INTEGER,
          error TEXT,
          PRIMARY KEY(source_kind, source_id, group_dir)
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS overrides(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          rel_path TEXT NOT NULL,
          scope TEXT NOT NULL,
          subject_id INTEGER,
          episode_id INTEGER,
          ignored INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          PRIMARY KEY(source_kind, source_id, rel_path)
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS bgm_cache(
          kind TEXT NOT NULL,
          key TEXT NOT NULL,
          json TEXT NOT NULL,
          fetched_at INTEGER NOT NULL,
          PRIMARY KEY(kind, key)
        )''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS posters(
          subject_id INTEGER PRIMARY KEY,
          url TEXT,
          path TEXT,
          fetched_at INTEGER,
          failed_at INTEGER
        )''');
    }
    if (oldVersion < 3) {
      // 人工指定的集数规则（整体偏移、按条目内 / 连续集数），指定时组里
      // 的文件名（文件夹改名或移动以后用来跟上），指定的番名（离线时显示）。
      final columns = (await db.rawQuery('PRAGMA table_info(overrides)'))
          .map((r) => r['name'] as String)
          .toSet();
      for (final (name, type) in const [
        ('episode_offset', 'INTEGER NOT NULL DEFAULT 0'),
        ('episode_mode', 'TEXT'),
        ('file_names', 'TEXT'),
        ('subject_title', 'TEXT'),
      ]) {
        if (!columns.contains(name)) {
          await db.execute('ALTER TABLE overrides ADD COLUMN $name $type');
        }
      }
    }
    if (oldVersion < 4) {
      // 服务端刮削：每组记下是哪种认法认的（来源和认番规则的版本，换来源、规则更新时决定重认哪些）和
      // 待确认、认不出的原因（摩多服务回的，比如「不是番剧」）。以前的行这两列是空的，算作用 Bangumi 认的。
      final columns = (await db.rawQuery('PRAGMA table_info(groups)')).map((r) => r['name'] as String).toSet();
      for (final name in const ['matcher', 'reason']) {
        if (!columns.contains(name)) await db.execute('ALTER TABLE groups ADD COLUMN $name TEXT');
      }
    }
    if (oldVersion < 5) {
      // 列表里不见了的文件、文件夹先记「找不到了」
      // （missing_since，之后每次来源在线、它还不在就给 missing_checks 加一），够了天数和次数才真删；一次列表
      // 要去掉一大片时先不当真，记下第一次看到的时间（suspect_since），过一阵再列一次还一样才照规则走。
      // 以前的行这几列都是空的（都在、没有疑点）。
      for (final table in const ['files', 'dirs']) {
        final columns = (await db.rawQuery('PRAGMA table_info($table)')).map((r) => r['name'] as String).toSet();
        for (final (name, type) in [
          ('missing_since', 'INTEGER'),
          ('missing_checks', 'INTEGER NOT NULL DEFAULT 0'),
          if (table == 'dirs') ('suspect_since', 'INTEGER'),
        ]) {
          if (!columns.contains(name)) await db.execute('ALTER TABLE $table ADD COLUMN $name $type');
        }
      }
    }
    if (oldVersion < 6) {
      // 已认出的番多了一集、本机存的章节里还没有这一集时，先只记番名，标成「等章节」，
      // 章节更新后再在本机对集。以前的行都是 0。
      final columns = (await db.rawQuery('PRAGMA table_info(files)')).map((r) => r['name'] as String).toSet();
      if (!columns.contains('episode_wait')) {
        await db.execute('ALTER TABLE files ADD COLUMN episode_wait INTEGER NOT NULL DEFAULT 0');
      }
    }
    if (oldVersion < 7) {
      // 本机扫描目录所在盘的卷序列号（换了一块盘就变：盘符被另一块盘占了时当连不上，不当空文件夹）。
      // 以前的行是空的，下次扫描时记上。
      final columns = (await db.rawQuery('PRAGMA table_info(scan_roots)')).map((r) => r['name'] as String).toSet();
      if (!columns.contains('volume_serial')) await db.execute('ALTER TABLE scan_roots ADD COLUMN volume_serial INTEGER');
    }
    if (oldVersion < 8) {
      // 片库记录第一步「读」：番剧文件夹里的 tvshow.nfo。扫描时记在不在、大小、修改时间（`sig`），新出现或变了时读一次
      // 内容，记下里面的 Bangumi 条目号、TMDB 号和标题（`read_sig` 是读的时候的 sig）。只读，不往片库里写。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS folder_nfo(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          dir_path TEXT NOT NULL,
          locator TEXT NOT NULL,
          sig TEXT NOT NULL,
          read_sig TEXT,
          read_at INTEGER,
          bangumi_id INTEGER,
          tmdb_id INTEGER,
          title TEXT,
          original_title TEXT,
          PRIMARY KEY (source_kind, source_id, dir_path)
        )
      ''');
    }
    if (oldVersion < 9) {
      // 片库记录第二步「导出、导入」：从备份导进来的识别结果（换电脑、重装后）。识别时当作片库里写着的号来用，排在
      // 人工改正、NFO、文件夹名后面、自动识别前面，不用重新联网去认；本机已经认出来的组不导。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS imported_groups(
          source_kind TEXT NOT NULL,
          source_id TEXT NOT NULL,
          group_dir TEXT NOT NULL,
          subject_id INTEGER NOT NULL,
          title TEXT,
          imported_at INTEGER NOT NULL,
          PRIMARY KEY (source_kind, source_id, group_dir)
        )
      ''');
    }
    if (oldVersion < 10) {
      // 摩多自己存的播放进度：键是「集」ep:<集 id>，或「文件」fp:<大小>:<修改时间秒> / path:<来源>|<路径>，
      // 见 MoPlayProgressStore。app_meta 记一次性的事（比如观看记录导过没有）。
      await db.execute('''
        CREATE TABLE IF NOT EXISTS play_progress(
          key TEXT PRIMARY KEY,
          position_ms INTEGER NOT NULL,
          duration_ms INTEGER NOT NULL,
          completed INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL,
          last_source TEXT,
          last_rel TEXT,
          subject_id INTEGER
        )
      ''');
      await db.execute('CREATE TABLE IF NOT EXISTS app_meta(key TEXT PRIMARY KEY, value TEXT)');
    }
  }
}
