import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/library/mo_library_parse.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/meta/mo_meta_migration.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 一个扫描目录（用户勾选的）。
@immutable
class MoScanRoot {
  const MoScanRoot({
    required this.id,
    required this.source,
    required this.relPath,
    required this.locator,
    this.lastScanAt,
    this.lastError,
  });

  final int id;
  final MoSourceRef source;

  /// 来源里的相对路径（按名字用 `/` 拼，来源根是空串）。
  final String relPath;
  final String locator;
  final DateTime? lastScanAt;
  final String? lastError;

  /// [rel] 在这个扫描目录里（含它自己）。
  bool covers(String rel) => moRelWithin(rel, relPath);
}

/// [rel] 等于 [root] 或在它下面。
bool moRelWithin(String rel, String root) =>
    root.isEmpty || rel == root || rel.startsWith('$root/');

/// 解析文件名时的文件夹上下文（从上到下）：相对路径的各级；本机来源前面再加上
/// 媒体库文件夹自己的名字（用户可能直接把一部番的文件夹加成了媒体库）。
List<String> moFolderContext(MoSourceRef source, String dirRel) => [
      if (source.kind == MoSourceKind.local)
        ...source.id
            .split(RegExp(r'[\\/]'))
            .where((s) => s.isNotEmpty && !s.endsWith(':'))
            .toList()
            .reversed
            .take(1),
      ...dirRel.split('/').where((s) => s.isNotEmpty),
    ];

String moRelJoin(String parent, String name) => parent.isEmpty ? name : '$parent/$name';

String moRelParent(String rel) {
  final cut = rel.lastIndexOf('/');
  return cut < 0 ? '' : rel.substring(0, cut);
}

/// 存着的一个目录。
@immutable
class MoStoredDir {
  const MoStoredDir({
    required this.relPath,
    required this.locator,
    this.mtime,
    this.listedAt,
    this.missing = false,
  });

  final String relPath;
  final String locator;

  /// 上次列它的时候它的修改时间（毫秒）。
  final int? mtime;
  final int? listedAt;

  /// 上一级的列表里已经没有它了（「找不到了」，还没真删）。
  final bool missing;
}

/// 「找不到了」和整片消失保护的规则。数字可能
/// 还会改，都在这里。
abstract final class MoLibraryMissingRules {
  /// 找不到了以后至少留多久才真删。
  static const Duration keepFor = Duration(days: 7);

  /// 这期间来源至少要有几次列表成功、而且都没看到它。
  static const int onlineChecks = 2;

  /// 一次列表要让多少个以上的视频不见时先不当真（让一个原来有视频的文件夹变空的也不当真）。
  static const int massLossVideos = 20;

  /// 不当真的那一次之后，至少隔多久再列一次还一样，才照「找不到了」的规则走。
  static const Duration recheckAfter = Duration(minutes: 10);
}

/// 「还在」的文件、文件夹（界面上只显示这些）。找不到了的（`missing_since` 不为空）界面上不显示，识别结果、
/// 组、人工指定都留着，回来了就恢复。
const String moPresentSql = 'missing_since IS NULL';

/// 一次列目录写进库后的变化。
@immutable
class MoListingChange {
  const MoListingChange({this.added = 0, this.removed = 0, this.updated = 0, this.suspect = false});

  /// 新出现的视频（含找不到了又回来的）。
  final int added;

  /// 这次记成「找不到了」的视频（界面上不再显示）。
  final int removed;
  final int updated;

  /// 这次列表要去掉一大片，先没当真（[MoLibraryMissingRules]）：不见了的照旧显示，过一阵再列一次。
  final bool suspect;
}

/// 首页用：一个文件夹里的视频。
@immutable
class MoLibraryFolderRow {
  const MoLibraryFolderRow({
    required this.source,
    required this.dirPath,
    required this.name,
    required this.videos,
    required this.latestModified,
    this.subjectId,
    this.seriesTitle,
    this.episodeNumbers = const <String, double>{},
  });

  final MoSourceRef source;
  final String dirPath;
  final String name;

  /// 播放用的路径（本机绝对路径或 `webdav://` / `smb://`），没排序。
  final List<String> videos;
  final DateTime latestModified;

  /// 识别出的条目（文件夹里至少一半的视频对上的那个）；没识别时 null。
  final int? subjectId;
  final String? seriesTitle;

  /// 播放路径 → 条目内的集数（对上了集的文件才有）。
  final Map<String, double> episodeNumbers;
}

/// `moduo_library.db` 的读写。
/// tvshow.nfo 的 sig：大小加修改时间（SMB 列目录不给修改时间，只有大小）。
String moNfoSig(int? size, DateTime? modified) => '${size ?? -1}:${modified?.millisecondsSinceEpoch ?? 0}';

enum MoFolderHintFrom { nfo, folderName, imported }

/// 片库里写着的这部番是什么（[MoLibraryStore.folderHint]）：Bangumi 条目号；只有 TMDB 号的 NFO 给标题拿去识别。
@immutable
class MoFolderHint {
  const MoFolderHint({this.bangumiId, this.tmdbId, this.titles = const <String>[], required this.from});

  final int? bangumiId;
  final int? tmdbId;
  final List<String> titles;
  final MoFolderHintFrom from;

  /// 写进识别结果的认法标签（`groups.matcher`），也是「识别依据」那一行看的。
  String get matcher => switch (from) {
        MoFolderHintFrom.nfo => 'nfo:1',
        MoFolderHintFrom.folderName => 'folder:1',
        MoFolderHintFrom.imported => 'import:1',
      };
}

class MoLibraryStore {
  MoLibraryStore(this._db);

  final MoLibraryDb _db;
  Database get _sql => _db.db;

  /// 识别相关的读写（`mo_library_recognition_store.dart`）用。
  Database get database => _db.db;

  /// 番剧资料存本机的库。有了它，条目、剧集和海报从那里读写；没有时（测试）照旧
  /// 读这个库里的 `bgm_cache` 和 `posters`。
  MoMetaStore? meta;

  static MoLibraryStore? _instance;

  static Future<MoLibraryStore> instance() async {
    final existing = _instance;
    if (existing != null) return existing;
    final db = await MoLibraryDb.instance();
    final store = MoLibraryStore(db);
    try {
      final meta = await MoMetaStore.instance();
      // 第一次用新库：把旧缓存搬过去（做过就跳过；中途断了下次接着做）。
      final dataDir = await StorageService.getAppStorageDirectory();
      await MoMetaMigration.ensure(db.db, meta,
          discoverPosterDir: Directory(p.join(dataDir.path, 'cache', 'discover_posters')), posterDir: Directory(p.join(dataDir.path, 'posters')));
      store.meta = meta;
    } catch (e) {
      debugPrint('[MoLibraryStore] 打开番剧资料库失败，先用旧缓存：$e');
    }
    return _instance ??= store;
  }

  @visibleForTesting
  static void debugSetInstance(MoLibraryStore? value) => _instance = value;

  // ------------------------------------------------------------------
  // 扫描目录
  // ------------------------------------------------------------------

  Future<List<MoScanRoot>> roots() async {
    final rows = await _sql.query('scan_roots', orderBy: 'id');
    final out = [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          MoScanRoot(
            id: r['id']! as int,
            source: MoSourceRef(kind, r['source_id']! as String),
            relPath: r['rel_path']! as String,
            locator: r['locator']! as String,
            lastScanAt: _time(r['last_scan_at']),
            lastError: r['last_error'] as String?,
          ),
    ];
    // SMB 连接没起名时要写勾的是哪个文件夹。
    MoSourceName.smbFolders.clear();
    for (final r in out) {
      if (r.source.kind == MoSourceKind.smb) (MoSourceName.smbFolders[r.source.id] ??= []).add(r.relPath);
    }
    return out;
  }

  /// 有用户选过的扫描目录（首页据此从库里读）。WebDAV 的连接根是自动记上的（整个连接就是范围），
  /// 没扫过之前不算，免得首页从空库里读、本机文件夹的番不见了。
  Future<bool> hasRoots() async {
    final r = await _sql.rawQuery(
        "SELECT COUNT(*) AS n FROM scan_roots WHERE NOT (source_kind = 'webdav' AND last_scan_at IS NULL)");
    return ((r.first['n'] as int?) ?? 0) > 0;
  }

  /// 把一个来源的扫描目录换成 [selected]（相对路径 → locator）。去掉的目录连同
  /// 它下面已经扫到的文件一起删（不读来源）。
  Future<void> setRoots(MoSourceRef source, Map<String, String> selected, {DateTime? now}) async {
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    // 父目录选了，子目录就不用单独记。
    final keep = <String, String>{};
    for (final entry in selected.entries) {
      final covered = selected.keys.any((other) => other != entry.key && moRelWithin(entry.key, other));
      if (!covered) keep[entry.key] = entry.value;
    }
    await _sql.transaction((txn) async {
      final existing = await txn.query('scan_roots',
          where: 'source_kind = ? AND source_id = ?', whereArgs: [source.kind.name, source.id]);
      for (final row in existing) {
        final rel = row['rel_path']! as String;
        if (!keep.containsKey(rel)) {
          await txn.delete('scan_roots', where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      for (final entry in keep.entries) {
        await txn.insert(
          'scan_roots',
          {
            'source_kind': source.kind.name,
            'source_id': source.id,
            'rel_path': entry.key,
            'locator': entry.value,
            'created_at': stamp,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await _pruneUncovered(txn, source, keep.keys.toList());
    });
  }

  /// 删掉一个来源（连接删了）的全部记录。
  Future<void> forgetSource(MoSourceRef source) async {
    await _sql.transaction((txn) async {
      for (final table in const ['scan_roots', 'dirs', 'files']) {
        await txn.delete(table,
            where: 'source_kind = ? AND source_id = ?', whereArgs: [source.kind.name, source.id]);
      }
    });
  }

  /// 本机扫描目录记下的卷序列号；没记过时 null。
  Future<int?> rootVolumeSerial(int id) async {
    final rows = await _sql.query('scan_roots', columns: ['volume_serial'], where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first['volume_serial'] as int?;
  }

  Future<void> setRootVolumeSerial(int id, int? serial) async =>
      _sql.update('scan_roots', {'volume_serial': serial}, where: 'id = ?', whereArgs: [id]);

  Future<void> markRootScanned(int id, {DateTime? at, String? error}) async {
    await _sql.update(
      'scan_roots',
      {
        if (error == null) 'last_scan_at': (at ?? DateTime.now()).millisecondsSinceEpoch,
        'last_error': error,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 不在任何扫描目录下的目录和文件删掉。
  Future<void> _pruneUncovered(DatabaseExecutor txn, MoSourceRef source, List<String> roots) async {
    const where = 'source_kind = ? AND source_id = ?';
    final args = [source.kind.name, source.id];
    if (roots.isEmpty) {
      await txn.delete('dirs', where: where, whereArgs: args);
      await txn.delete('files', where: where, whereArgs: args);
      return;
    }
    if (roots.contains('')) return;
    final dirRows = await txn.query('dirs', columns: ['rel_path'], where: where, whereArgs: args);
    for (final row in dirRows) {
      final rel = row['rel_path']! as String;
      if (!roots.any((r) => moRelWithin(rel, r))) {
        await txn.delete('dirs', where: '$where AND rel_path = ?', whereArgs: [...args, rel]);
      }
    }
    final fileRows = await txn.query('files', columns: ['rel_path'], where: where, whereArgs: args);
    for (final row in fileRows) {
      final rel = row['rel_path']! as String;
      if (!roots.any((r) => moRelWithin(rel, r))) {
        await txn.delete('files', where: '$where AND rel_path = ?', whereArgs: [...args, rel]);
      }
    }
  }

  // ------------------------------------------------------------------
  // 目录和文件
  // ------------------------------------------------------------------

  Future<MoStoredDir?> dir(MoSourceRef source, String rel) async {
    final rows = await _sql.query('dirs',
        where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
        whereArgs: [source.kind.name, source.id, rel]);
    if (rows.isEmpty) return null;
    return _dirFrom(rows.first);
  }

  /// 还在的子目录（找不到了的不算：扫描没重读上一级时不往里走）。
  Future<List<MoStoredDir>> childDirs(MoSourceRef source, String rel) async {
    final rows = await _sql.query('dirs',
        where: 'source_kind = ? AND source_id = ? AND parent_path = ? AND $moPresentSql',
        whereArgs: [source.kind.name, source.id, rel],
        orderBy: 'rel_path');
    return rows.map(_dirFrom).toList();
  }

  MoStoredDir _dirFrom(Map<String, Object?> r) => MoStoredDir(
        relPath: r['rel_path']! as String,
        locator: r['locator']! as String,
        mtime: r['mtime'] as int?,
        listedAt: r['listed_at'] as int?,
        missing: r['missing_since'] != null,
      );

  /// 把一次列目录的结果写进库：这一层的子目录和视频。新视频解析后写入；大小或修改时间变了的更新。
  ///
  /// 列表里不见了的**不马上删**：先记「找不到了」（子目录连同下面的东西），界面上不再显示，
  /// 识别结果和人工指定留着；以后每次这一层列表成功、它还不在，就记一次，够了 [MoLibraryMissingRules.keepFor]
  /// 和 [MoLibraryMissingRules.onlineChecks] 才真删。又出现了就恢复。
  ///
  /// 一次列表要去掉一大片时（原来有视频的文件夹变空了、或者要去掉超过 [MoLibraryMissingRules.massLossVideos]
  /// 个视频）先不当真：不见了的照旧显示，这个文件夹下次一定重列；隔了 [MoLibraryMissingRules.recheckAfter]
  /// 以后再列还是这样，才照上面的规则走。换了盘符、挂载点没挂上、服务器回了不是目录的东西时就是这样。
  // ---------------------------------------------------------------- 片库记录：tvshow.nfo

  /// 列完一层以后记下这一层的 `tvshow.nfo`：在就记（或更新）位置和 sig（大小、修改时间），不在了就删掉记录。
  /// 返回要读内容的那个文件的 locator 和 sig：新出现的、sig 变了的、上次没读成的；不用读时 null。
  Future<({String locator, String sig})?> noteFolderNfo(MoSourceRef source, String relPath, List<MoListedEntry> entries) async {
    final nfo = entries.where((e) => !e.isDirectory && moIsTvShowNfoName(e.name)).firstOrNull;
    const where = 'source_kind = ? AND source_id = ? AND dir_path = ?';
    final args = [source.kind.name, source.id, relPath];
    if (nfo == null) {
      await database.delete('folder_nfo', where: where, whereArgs: args);
      return null;
    }
    final sig = moNfoSig(nfo.size, nfo.modified);
    final rows = await database.query('folder_nfo', columns: ['read_sig'], where: where, whereArgs: args);
    if (rows.isEmpty) {
      await database.insert('folder_nfo', {
        'source_kind': source.kind.name,
        'source_id': source.id,
        'dir_path': relPath,
        'locator': nfo.locator,
        'sig': sig,
      });
    } else {
      await database.update('folder_nfo', {'locator': nfo.locator, 'sig': sig}, where: where, whereArgs: args);
      if (rows.first['read_sig'] == sig) return null;
    }
    return (locator: nfo.locator, sig: sig);
  }

  /// 读到的 `tvshow.nfo` 内容记下来（[info] 为 null：读不出或里面什么都没有，号和标题清空，下次 sig 变了再读）。
  Future<void> saveFolderNfo(MoSourceRef source, String relPath, String sig, MoNfoInfo? info, {DateTime? now}) =>
      database.update(
        'folder_nfo',
        {
          'read_sig': sig,
          'read_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
          'bangumi_id': info?.bangumiId,
          'tmdb_id': info?.tmdbId,
          'title': info?.title,
          'original_title': info?.originalTitle,
        },
        where: 'source_kind = ? AND source_id = ? AND dir_path = ?',
        whereArgs: [source.kind.name, source.id, relPath],
      );

  /// 作品组在片库里写着的条目号（片库记录第一步「读」）：先看这个文件夹的 `tvshow.nfo`，再看文件夹名里的
  /// `[bangumi-123]`，再看从备份导进来的识别结果（第二步）。一个文件夹混放几部番拆开的组（键里有 `//`）不认：那个号说的是哪一部不知道。都没有返回 null。
  Future<MoFolderHint?> folderHint(MoSourceRef source, String groupDir) async {
    if (groupDir.contains('//')) return null;
    final rows = await database.query('folder_nfo',
        columns: ['bangumi_id', 'tmdb_id', 'title', 'original_title'],
        where: 'source_kind = ? AND source_id = ? AND dir_path = ? AND read_sig IS NOT NULL',
        whereArgs: [source.kind.name, source.id, groupDir]);
    final r = rows.firstOrNull;
    final nfoId = r?['bangumi_id'] as int?;
    if (nfoId != null) return MoFolderHint(bangumiId: nfoId, from: MoFolderHintFrom.nfo);
    final folderId = groupDir.isEmpty ? null : moBangumiIdInFolderName(groupDir);
    if (folderId != null) return MoFolderHint(bangumiId: folderId, from: MoFolderHintFrom.folderName);
    // 从备份导进来的识别结果（片库记录第二步）
    final imported = await database.query('imported_groups',
        columns: ['subject_id'],
        where: 'source_kind = ? AND source_id = ? AND group_dir = ?',
        whereArgs: [source.kind.name, source.id, groupDir]);
    final importedId = imported.firstOrNull?['subject_id'] as int?;
    if (importedId != null) return MoFolderHint(bangumiId: importedId, from: MoFolderHintFrom.imported);
    if (r == null) return null;
    final titles = MoNfoInfo(title: r['title'] as String?, originalTitle: r['original_title'] as String?).searchTitles;
    if (titles.isEmpty) return null;
    return MoFolderHint(titles: titles, tmdbId: r['tmdb_id'] as int?, from: MoFolderHintFrom.nfo);
  }

  Future<MoListingChange> applyListing({
    required MoSourceRef source,
    required String relPath,
    required String locator,
    required int? mtime,
    required List<MoListedEntry> entries,
    DateTime? now,
  }) async {
    final folderContext = moFolderContext(source, relPath);
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final kind = source.kind.name;
    final id = source.id;
    var added = 0;
    var removed = 0;
    var updated = 0;
    var suspect = false;
    await _sql.transaction((txn) async {
      final selfRows = await txn.query('dirs',
          columns: ['suspect_since'],
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [kind, id, relPath]);
      final suspectSince = selfRows.isEmpty ? null : selfRows.first['suspect_since'] as int?;
      // 子目录、视频：这次列到的和库里的。
      final newDirs = <String, MoListedEntry>{
        for (final e in entries)
          if (e.isDirectory) moRelJoin(relPath, e.name): e,
      };
      final newFiles = <String, MoListedEntry>{
        for (final e in entries)
          if (!e.isDirectory && moIsListedFileName(e.name, all: false)) moRelJoin(relPath, e.name): e,
      };
      final oldDirs = await txn.query('dirs',
          columns: ['rel_path', 'missing_since', 'missing_checks'],
          where: 'source_kind = ? AND source_id = ? AND parent_path = ?',
          whereArgs: [kind, id, relPath]);
      final oldFiles = await txn.query('files',
          columns: ['rel_path', 'size', 'mtime', 'parser_version', 'missing_since', 'missing_checks'],
          where: 'source_kind = ? AND source_id = ? AND dir_path = ?',
          whereArgs: [kind, id, relPath]);
      final oldByRel = {for (final r in oldFiles) r['rel_path']! as String: r};
      // 这次要变成「找不到了」的（原来还在、这次没列到）。
      final vanishingDirs = [
        for (final r in oldDirs)
          if (r['missing_since'] == null && !newDirs.containsKey(r['rel_path'])) r['rel_path']! as String,
      ];
      final vanishingFiles = [
        for (final r in oldFiles)
          if (r['missing_since'] == null && !newFiles.containsKey(r['rel_path'])) r['rel_path']! as String,
      ];
      var lostVideos = vanishingFiles.length;
      for (final rel in vanishingDirs) {
        lostVideos += await _presentVideosUnder(txn, source, rel);
      }
      // 整片消失保护。
      var trust = true;
      if (lostVideos > 0 &&
          (newDirs.isEmpty && newFiles.isEmpty || lostVideos > MoLibraryMissingRules.massLossVideos)) {
        final confirmed = suspectSince != null &&
            stamp - suspectSince >= MoLibraryMissingRules.recheckAfter.inMilliseconds;
        trust = confirmed;
        suspect = !confirmed;
      }
      // 这个文件夹自己：列到了就是在的。不当真时修改时间记空，下次一定重列。
      final selfValues = <String, Object?>{
        'locator': locator,
        'mtime': trust ? mtime : null,
        'listed_at': stamp,
        'missing_since': null,
        'missing_checks': 0,
        'suspect_since': trust ? null : (suspectSince ?? stamp),
      };
      final selfInserted = await txn.insert(
        'dirs',
        {
          'source_kind': kind,
          'source_id': id,
          'rel_path': relPath,
          'parent_path': relPath.isEmpty ? null : moRelParent(relPath),
          ...selfValues,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (selfInserted == 0) {
        await txn.update('dirs', selfValues,
            where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, relPath]);
      }
      var pendingMissing = false;
      if (trust) {
        for (final rel in vanishingDirs) {
          removed += await _markSubtreeMissing(txn, source, rel, stamp);
          pendingMissing = true;
        }
        for (final rel in vanishingFiles) {
          await txn.update('files', {'missing_since': stamp, 'missing_checks': 0},
              where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, rel]);
          removed++;
          pendingMissing = true;
        }
        // 以前就找不到了、这次还不在的：记一次；够了就真删。
        bool due(Map<String, Object?> r, int checks) =>
            stamp - (r['missing_since']! as int) >= MoLibraryMissingRules.keepFor.inMilliseconds &&
            checks >= MoLibraryMissingRules.onlineChecks;
        for (final r in oldDirs) {
          final rel = r['rel_path']! as String;
          if (r['missing_since'] == null || newDirs.containsKey(rel)) continue;
          final checks = ((r['missing_checks'] as int?) ?? 0) + 1;
          if (due(r, checks)) {
            await _deleteSubtree(txn, source, rel);
          } else {
            await txn.update('dirs', {'missing_checks': checks},
                where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, rel]);
            pendingMissing = true;
          }
        }
        for (final r in oldFiles) {
          final rel = r['rel_path']! as String;
          if (r['missing_since'] == null || newFiles.containsKey(rel)) continue;
          final checks = ((r['missing_checks'] as int?) ?? 0) + 1;
          if (due(r, checks)) {
            await txn.delete('files',
                where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, rel]);
          } else {
            await txn.update('files', {'missing_checks': checks},
                where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, rel]);
            pendingMissing = true;
          }
        }
      }
      // （不当真时以前就找不到了的也不记这一次；修改时间上面已经记空。）
      // 还有找不到了的在这一层：修改时间记空，下次扫描一定重列（好记次数、到期真删）。
      if (pendingMissing) {
        await txn.update('dirs', {'mtime': null},
            where: 'source_kind = ? AND source_id = ? AND rel_path = ?', whereArgs: [kind, id, relPath]);
      }
      final oldDirByRel = {for (final r in oldDirs) r['rel_path']! as String: r};
      for (final entry in newDirs.entries) {
        // 只记位置；mtime 和 listed_at 等真正列它的时候再写，所以用 ignore。
        final inserted = await txn.insert(
          'dirs',
          {
            'source_kind': kind,
            'source_id': id,
            'rel_path': entry.key,
            'parent_path': relPath,
            'locator': entry.value.locator,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (inserted == 0) {
          await txn.update('dirs', {'locator': entry.value.locator},
              where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
              whereArgs: [kind, id, entry.key]);
          // 找不到了又回来：连同和它一起记成找不到了的下层恢复，修改时间记空（这次就重列它）。
          final since = oldDirByRel[entry.key]?['missing_since'] as int?;
          if (since != null) added += await _restoreSubtree(txn, source, entry.key, since);
        }
      }
      for (final entry in newFiles.entries) {
        final e = entry.value;
        final size = e.size;
        final modified = e.modified?.millisecondsSinceEpoch;
        final old = oldByRel[entry.key];
        if (old != null && old['missing_since'] != null) added++;
        if (old == null) {
          await txn.insert(
            'files',
            {
              'source_kind': kind,
              'source_id': id,
              'rel_path': entry.key,
              'dir_path': relPath,
              'name': e.name,
              'locator': e.locator,
              'size': size,
              'mtime': modified,
              'first_seen': stamp,
              'last_seen': stamp,
              ..._parsedColumns(e.name, folderContext),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          added++;
        } else {
          final changed = old['size'] != size || old['mtime'] != modified;
          final stale = old['parser_version'] != moLibraryParserVersion;
          await txn.update(
            'files',
            {
              'locator': e.locator,
              'size': size,
              'mtime': modified,
              'last_seen': stamp,
              'missing_since': null,
              'missing_checks': 0,
              if (stale) ..._parsedColumns(e.name, folderContext),
            },
            where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
            whereArgs: [kind, id, entry.key],
          );
          if (changed) updated++;
        }
      }
    });
    return MoListingChange(added: added, removed: removed, updated: updated, suspect: suspect);
  }

  static const String _subtreeWhere =
      'source_kind = ? AND source_id = ? AND (rel_path = ? OR substr(rel_path, 1, ?) = ?)';
  static const String _subtreeFileWhere =
      'source_kind = ? AND source_id = ? AND (dir_path = ? OR substr(dir_path, 1, ?) = ?)';
  static List<Object> _subtreeArgs(MoSourceRef source, String rel) =>
      [source.kind.name, source.id, rel, rel.length + 1, '$rel/'];

  /// 一个目录下面（含它自己）还在的视频数。
  Future<int> _presentVideosUnder(DatabaseExecutor txn, MoSourceRef source, String rel) async {
    final r = await txn.rawQuery(
        'SELECT COUNT(*) AS n FROM files WHERE $_subtreeFileWhere AND $moPresentSql', _subtreeArgs(source, rel));
    return (r.first['n'] as int?) ?? 0;
  }

  /// 一个目录连同下面的东西记成「找不到了」（已经记着的不动）；返回这次记上的视频数。
  Future<int> _markSubtreeMissing(DatabaseExecutor txn, MoSourceRef source, String rel, int stamp) async {
    final args = _subtreeArgs(source, rel);
    await txn.rawUpdate(
        'UPDATE dirs SET missing_since = ?, missing_checks = 0 WHERE $_subtreeWhere AND $moPresentSql', [stamp, ...args]);
    return txn.rawUpdate(
        'UPDATE files SET missing_since = ?, missing_checks = 0 WHERE $_subtreeFileWhere AND $moPresentSql',
        [stamp, ...args]);
  }

  /// 找不到了的目录回来了：它和同一次记成找不到了的下层恢复（修改时间记空，扫描时一定重列，真没了的会重新
  /// 记上）；返回恢复的视频数。
  Future<int> _restoreSubtree(DatabaseExecutor txn, MoSourceRef source, String rel, int since) async {
    final args = _subtreeArgs(source, rel);
    await txn.rawUpdate(
        'UPDATE dirs SET missing_since = NULL, missing_checks = 0, mtime = NULL WHERE $_subtreeWhere AND missing_since = ?',
        [...args, since]);
    return txn.rawUpdate(
        'UPDATE files SET missing_since = NULL, missing_checks = 0 WHERE $_subtreeFileWhere AND missing_since = ?',
        [...args, since]);
  }

  /// 有疑点（整片消失、还没确认）的目录（设置里那个来源显示「待复查」，扫描器过一阵再列它）。
  Future<List<({MoSourceRef source, String relPath, DateTime since})>> suspectDirs() async {
    final rows = await _sql.query('dirs',
        columns: ['source_kind', 'source_id', 'rel_path', 'suspect_since'], where: 'suspect_since IS NOT NULL');
    return [
      for (final r in rows)
        if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
          (
            source: MoSourceRef(kind, r['source_id']! as String),
            relPath: r['rel_path']! as String,
            since: DateTime.fromMillisecondsSinceEpoch(r['suspect_since']! as int),
          ),
    ];
  }

  /// 删掉一个目录和它下面的全部目录、文件；返回删掉的视频数。
  Future<int> _deleteSubtree(DatabaseExecutor txn, MoSourceRef source, String rel) async {
    final prefix = '$rel/';
    const where =
        'source_kind = ? AND source_id = ? AND (rel_path = ? OR substr(rel_path, 1, ?) = ?)';
    final args = [source.kind.name, source.id, rel, prefix.length, prefix];
    await txn.delete('dirs', where: where, whereArgs: args);
    const fileWhere =
        'source_kind = ? AND source_id = ? AND (dir_path = ? OR substr(dir_path, 1, ?) = ?)';
    return txn.delete('files', where: fileWhere, whereArgs: args);
  }

  /// 一个文件的文件名解析结果要写的列（不经过 [applyListing] 写文件的地方用）。
  Map<String, Object?> parsedColumns(MoSourceRef source, String relPath, String name) =>
      _parsedColumns(name, moFolderContext(source, moRelParent(relPath)));

  Map<String, Object?> _parsedColumns(String name, List<String> folderContext) {
    final parsed = moParseLibraryFile(name, folderContext);
    return {
      'parser_version': moLibraryParserVersion,
      'title': parsed.title,
      'season': parsed.season,
      'episode': parsed.episode,
      'episode_end': parsed.episodeEnd,
      'kind': parsed.kind,
      'year': parsed.year,
      'work_title': parsed.workTitle,
      'parsed': jsonEncode(parsed.toJson()),
    };
  }

  /// 解析器改了版本以后，按存着的名字重新解析（不读来源）。返回改了几条。
  Future<int> reparseStale() async {
    final rows = await _sql.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'name'],
        where: 'parser_version != ?',
        whereArgs: [moLibraryParserVersion]);
    if (rows.isEmpty) return 0;
    var batch = _sql.batch();
    for (final (i, r) in rows.indexed) {
      // 分批写：一条要零点几毫秒，上万条一口气做完界面会停住几秒。
      if (i > 0 && i % 50 == 0) {
        await batch.commit(noResult: true);
        batch = _sql.batch();
      }
      final rel = r['rel_path']! as String;
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final source = MoSourceRef(kind, r['source_id']! as String);
      batch.update('files', _parsedColumns(r['name']! as String, moFolderContext(source, moRelParent(rel))),
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [r['source_kind'], r['source_id'], rel]);
    }
    await batch.commit(noResult: true);
    return rows.length;
  }

  // ------------------------------------------------------------------
  // 查询
  // ------------------------------------------------------------------

  /// 一个扫描目录下有多少个视频。
  Future<int> videoCount(MoScanRoot root) async {
    final prefix = '${root.relPath}/';
    final r = root.relPath.isEmpty
        ? await _sql.rawQuery(
            'SELECT COUNT(*) AS n FROM files WHERE source_kind = ? AND source_id = ? AND $moPresentSql',
            [root.source.kind.name, root.source.id])
        : await _sql.rawQuery(
            'SELECT COUNT(*) AS n FROM files WHERE source_kind = ? AND source_id = ? AND $moPresentSql '
            'AND (dir_path = ? OR substr(dir_path, 1, ?) = ?)',
            [root.source.kind.name, root.source.id, root.relPath, prefix.length, prefix]);
    return (r.first['n'] as int?) ?? 0;
  }

  /// 首页的文件夹：已扫到的视频按所在文件夹分组。
  Future<List<MoLibraryFolderRow>> folders() async {
    final rows = await _sql.query('files', columns: [
      'source_kind', 'source_id', 'dir_path', 'locator', 'mtime', 'first_seen',
      'subject_id', 'series_title', 'episode_number',
    ], where: moPresentSql);
    final groups = <String, _FolderAcc>{};
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final sourceId = r['source_id']! as String;
      final dirPath = r['dir_path']! as String;
      final key = '${kind.name}|$sourceId|$dirPath';
      final when = (r['mtime'] as int?) ?? (r['first_seen']! as int);
      final path = MoLibrarySources.playablePath(kind, sourceId, r['locator']! as String);
      final g = groups.putIfAbsent(key, () => _FolderAcc(MoSourceRef(kind, sourceId), dirPath));
      g.videos.add(path);
      if (when > g.latest) g.latest = when;
      final subject = r['subject_id'] as int?;
      if (subject != null) {
        g.subjects[subject] = (g.subjects[subject] ?? 0) + 1;
        g.titles[subject] ??= r['series_title'] as String?;
        final ep = (r['episode_number'] as num?)?.toDouble();
        if (ep != null) g.episodes[path] = ep;
      }
    }
    return [
      for (final g in groups.values)
        MoLibraryFolderRow(
          source: g.source,
          dirPath: g.dir,
          name: g.dir.isEmpty ? g.source.id.split(RegExp(r'[\\/]')).last : g.dir.split('/').last,
          videos: g.videos,
          latestModified: DateTime.fromMillisecondsSinceEpoch(g.latest),
          subjectId: g.mainSubject,
          seriesTitle: g.mainSubject == null ? null : g.titles[g.mainSubject],
          episodeNumbers: g.episodes,
        ),
    ];
  }

  static DateTime? _time(Object? value) =>
      value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
}

class _FolderAcc {
  _FolderAcc(this.source, this.dir);
  final MoSourceRef source;
  final String dir;
  final List<String> videos = [];
  int latest = 0;
  final Map<int, int> subjects = {};
  final Map<int, String?> titles = {};
  final Map<String, double> episodes = {};

  /// 文件夹里至少一半的视频对上的条目。
  int? get mainSubject {
    if (subjects.isEmpty) return null;
    final best = subjects.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return best.value * 2 >= videos.length ? best.key : null;
  }
}
