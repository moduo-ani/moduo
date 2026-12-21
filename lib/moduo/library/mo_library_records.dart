import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

/// 片库记录第二步「导出、导入」（放进底座「备份与恢复」，加一类「片库记录」）。
///
/// 导出摩多自己的记录：人工改正（overrides 整张）、认出来的结果（groups 里自动、手动认出的），连同来源对照
/// （类型、id、根路径或地址，不带账号密码）。观看进度不在这里（用「观看记录」那一类），每部番记住的字幕音轨在偏好里。
///
/// 导入：
/// - 来源先按类型和 id 对；对不上（换电脑后连接 id 变了）按类型和根路径对；都对不上的那几条跳过。
/// - 人工改正：本机这个文件夹已经改过的保留本机的，不覆盖；新的照原样写进来。
/// - 认出来的结果：本机这一组已经认出来的不动；没认出的记进 imported_groups，识别时当作片库里写着的号来用
///   （排在人工改正、NFO、文件夹名后面、自动识别前面），不用再联网去认；联网识别关着时只存着。
const String moLibraryRecordsFormat = 'moduo-library-records';
const int moLibraryRecordsVersion = 1;

/// 一个来源在导出文件里的样子。
@immutable
class MoRecordSource {
  const MoRecordSource({required this.kind, required this.id, this.label = '', this.root = ''});

  final String kind;
  final String id;
  final String label;

  /// 本机是文件夹路径；WebDAV 是地址；SMB 是主机。拿来在换了电脑以后对来源。
  final String root;

  Map<String, dynamic> toJson() => {'kind': kind, 'id': id, 'label': label, 'root': root};

  static MoRecordSource? fromJson(Object? j) {
    if (j is! Map || j['kind'] is! String || j['id'] is! String) return null;
    return MoRecordSource(
      kind: j['kind'] as String,
      id: j['id'] as String,
      label: (j['label'] as String?) ?? '',
      root: (j['root'] as String?) ?? '',
    );
  }
}

/// 导入的结果（备份与恢复的结果页、测试用）。
@immutable
class MoRecordsImport {
  const MoRecordsImport({
    this.overridesAdded = 0,
    this.overridesKept = 0,
    this.resultsAdded = 0,
    this.resultsKept = 0,
    this.existing = 0,
    this.skipped = 0,
  });

  final int overridesAdded;

  /// 本机已经改过、而且和备份里的不一样，保留本机的。
  final int overridesKept;
  final int resultsAdded;

  /// 本机已经认出来、而且和备份里的不一样，不动的。
  final int resultsKept;

  /// 本机已经有、和备份里一模一样的（同一个文件再导一次时就是这些）：跳过，不算新增（提示里的数字照实写）。
  final int existing;

  /// 来源对不上跳过的。
  final int skipped;

  int get added => overridesAdded + resultsAdded;

  /// 本机改过、认过所以保留本机的。
  int get keptLocal => overridesKept + resultsKept;

  /// 给用户看的一句（备份与恢复的结果提示）：新增几条、已有的跳过几条、本机改过所以保留的几条、来源对不上的几条；
  /// 是 0 的那项不写。都是 0 时「没有可导入的」。
  String get summary {
    final parts = <String>[
      if (added > 0) '新增 $added 条',
      if (existing > 0) '已有 $existing 条跳过',
      if (keptLocal > 0) '本机改过 $keptLocal 条保留',
      if (skipped > 0) '来源对不上 $skipped 条',
    ];
    return parts.isEmpty ? '没有可导入的' : parts.join('，');
  }
}

/// 把根路径写成能比较的样子：去掉首尾空白、末尾的斜杠，统一斜杠，不分大小写。
String moRecordRootKey(String root) {
  var v = root.trim().replaceAll('\\', '/');
  while (v.length > 1 && v.endsWith('/')) {
    v = v.substring(0, v.length - 1);
  }
  return v.toLowerCase();
}

/// 本机现在的来源（扫描目录里出现过的），带根路径或地址。
Future<List<MoRecordSource>> moLocalRecordSources(MoLibraryStore store) async {
  final seen = <String>{};
  final out = <MoRecordSource>[];
  for (final r in await store.roots()) {
    final s = r.source;
    if (!s.kind.ownedHere || !seen.add(s.key)) continue;
    out.add(MoRecordSource(kind: s.kind.name, id: s.id, label: s.label, root: _rootOf(s)));
  }
  return out;
}

String _rootOf(MoSourceRef s) {
  try {
    switch (s.kind) {
      case MoSourceKind.local:
        return s.id;
      case MoSourceKind.webdav:
        final c = WebDAVService.instance.connections.where((c) => c.id == s.id).firstOrNull;
        return c == null ? '' : (c.url.isNotEmpty ? c.url : c.wanUrl);
      case MoSourceKind.smb:
        final c = SMBService.instance.connections.where((c) => c.id == s.id).firstOrNull;
        return c == null ? '' : (c.host.isNotEmpty ? c.host : c.wanHost);
      case MoSourceKind.moduo:
        return '';
    }
  } catch (_) {
    return '';
  }
}

/// 导出：一个可以直接 jsonEncode 的 Map。
Future<Map<String, dynamic>> moExportLibraryRecords(MoLibraryStore store, {List<MoRecordSource>? sources}) async {
  final db = store.database;
  final overrides = await db.query('overrides');
  final groups = await db.query('groups',
      columns: ['source_kind', 'source_id', 'group_dir', 'state', 'subject_id', 'title', 'matcher', 'recognized_at'],
      where: "subject_id IS NOT NULL AND state IN ('auto', 'manual')");
  return <String, dynamic>{
    'format': moLibraryRecordsFormat,
    'version': moLibraryRecordsVersion,
    'sources': [for (final s in sources ?? await moLocalRecordSources(store)) s.toJson()],
    'overrides': [for (final o in overrides) Map<String, dynamic>.from(o)],
    'groups': [for (final g in groups) Map<String, dynamic>.from(g)],
  };
}

/// 备份里这一类有多少条（导入前的预览用）：人工改正加认出来的结果。
int moLibraryRecordsCount(Object? data) {
  if (data is! Map) return 0;
  return ((data['overrides'] as List?)?.length ?? 0) + ((data['groups'] as List?)?.length ?? 0);
}

/// 导入。[local] 不给时读本机现在的来源。格式不对抛 [FormatException]。
Future<MoRecordsImport> moImportLibraryRecords(MoLibraryStore store, Map<String, dynamic> data,
    {List<MoRecordSource>? local, DateTime? now}) async {
  if (data['format'] != moLibraryRecordsFormat) throw const FormatException('不是摩多的片库记录');
  if ((data['version'] as int? ?? 0) > moLibraryRecordsVersion) throw const FormatException('片库记录的格式比这一版新');
  final mine = local ?? await moLocalRecordSources(store);
  final mapping = <String, String>{};   // '类型|导出时的 id' → 本机 id
  for (final s in [for (final j in (data['sources'] as List? ?? const [])) MoRecordSource.fromJson(j)].whereType<MoRecordSource>()) {
    final byId = mine.where((m) => m.kind == s.kind && m.id == s.id).firstOrNull;
    final byRoot = s.root.isEmpty
        ? null
        : mine.where((m) => m.kind == s.kind && m.root.isNotEmpty && moRecordRootKey(m.root) == moRecordRootKey(s.root)).firstOrNull;
    final hit = byId ?? byRoot;
    if (hit != null) mapping['${s.kind}|${s.id}'] = hit.id;
  }
  String? mapped(Map row) => mapping['${row['source_kind']}|${row['source_id']}'];

  final db = store.database;
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final overrideColumns = {for (final r in await db.rawQuery('PRAGMA table_info(overrides)')) r['name'] as String};
  var oAdded = 0, oKept = 0, rAdded = 0, rKept = 0, same = 0, skipped = 0;
  final reprocess = <(String, String, String)>{};
  await db.transaction((txn) async {
    for (final raw in (data['overrides'] as List? ?? const [])) {
      if (raw is! Map || raw['rel_path'] is! String || raw['scope'] is! String) continue;
      final id = mapped(raw);
      if (id == null) {
        skipped++;
        continue;
      }
      final kind = raw['source_kind'] as String;
      final exists = await txn.query('overrides',
          columns: ['subject_id', 'ignored', 'scope'],
          where: 'source_kind = ? AND source_id = ? AND rel_path = ?',
          whereArgs: [kind, id, raw['rel_path']]);
      if (exists.isNotEmpty) {
        final e = exists.first;
        final identical = e['subject_id'] == raw['subject_id'] && e['ignored'] == raw['ignored'] && e['scope'] == raw['scope'];
        identical ? same++ : oKept++;
        continue;
      }
      final row = <String, Object?>{
        for (final e in raw.entries)
          if (overrideColumns.contains(e.key)) e.key as String: e.value,
      }
        ..['source_kind'] = kind
        ..['source_id'] = id
        ..putIfAbsent('created_at', () => stamp);
      await txn.insert('overrides', row);
      oAdded++;
      if (raw['scope'] == 'group') reprocess.add((kind, id, raw['rel_path'] as String));
    }
    for (final raw in (data['groups'] as List? ?? const [])) {
      if (raw is! Map || raw['group_dir'] is! String || raw['subject_id'] is! int) continue;
      final id = mapped(raw);
      if (id == null) {
        skipped++;
        continue;
      }
      final kind = raw['source_kind'] as String;
      final dir = raw['group_dir'] as String;
      final local = await txn.query('groups',
          columns: ['subject_id'],
          where: "source_kind = ? AND source_id = ? AND group_dir = ? AND subject_id IS NOT NULL AND state IN ('auto', 'manual')",
          whereArgs: [kind, id, dir]);
      if (local.isNotEmpty) {
        local.first['subject_id'] == raw['subject_id'] ? same++ : rKept++;
        continue;
      }
      // 上次导进来的同一条（同一个文件再导一次）：不动，不算新增
      final before = await txn.query('imported_groups',
          columns: ['subject_id'], where: 'source_kind = ? AND source_id = ? AND group_dir = ?', whereArgs: [kind, id, dir]);
      if (before.isNotEmpty && before.first['subject_id'] == raw['subject_id']) {
        same++;
        continue;
      }
      await txn.insert(
        'imported_groups',
        {'source_kind': kind, 'source_id': id, 'group_dir': dir, 'subject_id': raw['subject_id'], 'title': raw['title'], 'imported_at': stamp},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      rAdded++;
      reprocess.add((kind, id, dir));
    }
    // 导进来的改正、结果要生效：这些组的上一次结论作废，下次识别重新处理（和人工改正时一样）
    for (final (kind, id, dir) in reprocess) {
      await txn.delete('groups', where: 'source_kind = ? AND source_id = ? AND group_dir = ?', whereArgs: [kind, id, dir]);
    }
  });
  return MoRecordsImport(
      overridesAdded: oAdded, overridesKept: oKept, resultsAdded: rAdded, resultsKept: rKept, existing: same, skipped: skipped);
}
