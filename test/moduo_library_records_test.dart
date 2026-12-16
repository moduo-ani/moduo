import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_records.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/services/backup_category.dart';
import 'package:nipaplay/services/full_backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 片库记录第二步「导出、导入」：人工改正和认出来的结果导成一份纯文本，换电脑、重装后导回来。
void main() {
  sqfliteFfiInit();
  const nasOld = MoSourceRef(MoSourceKind.webdav, 'conn-old', label: 'NAS');
  const nasNew = MoSourceRef(MoSourceKind.webdav, 'conn-new', label: 'NAS');
  const show = '连载中/药屋';
  const other = '连载中/芙莉莲';
  const t = 1700000000000;

  late MoLibraryDb dbA, dbB;
  late MoLibraryStore a, b;
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('mo_records_');
    dbA = await MoLibraryDb.openAt('${tmp.path}/a.db', factory: databaseFactoryFfiNoIsolate);
    dbB = await MoLibraryDb.openAt('${tmp.path}/b.db', factory: databaseFactoryFfiNoIsolate);
    a = MoLibraryStore(dbA);
    b = MoLibraryStore(dbB);
    // 旧电脑：药屋自动认出、芙莉莲人工指定；一部认不出的不导
    await dbA.db.insert('groups', {'source_kind': 'webdav', 'source_id': 'conn-old', 'group_dir': show, 'state': 'auto', 'subject_id': 568244, 'title': '药屋少女的呢喃 第三季', 'matcher': 'moduo:3', 'recognized_at': t});
    await dbA.db.insert('groups', {'source_kind': 'webdav', 'source_id': 'conn-old', 'group_dir': other, 'state': 'manual', 'subject_id': 400602, 'title': '葬送的芙莉莲', 'recognized_at': t});
    await dbA.db.insert('groups', {'source_kind': 'webdav', 'source_id': 'conn-old', 'group_dir': '连载中/杂项', 'state': 'unmatched', 'recognized_at': t});
    await dbA.db.insert('overrides', {'source_kind': 'webdav', 'source_id': 'conn-old', 'rel_path': other, 'scope': 'group', 'subject_id': 400602, 'ignored': 0, 'created_at': t});
  });

  tearDown(() async {
    await dbA.close();
    await dbB.close();
    await tmp.delete(recursive: true);
  });

  List<MoRecordSource> src(MoSourceRef s, String root) => [MoRecordSource(kind: s.kind.name, id: s.id, label: s.label, root: root)];

  Future<Map<String, dynamic>> exportA() async =>
      jsonDecode(jsonEncode(await moExportLibraryRecords(a, sources: src(nasOld, 'http://192.168.1.2:5005/dav/'))))
          as Map<String, dynamic>;

  test('导出：纯文本（能 JSON 来回）；只带认出来的结果和人工改正，来源带地址不带账号', () async {
    final data = await exportA();
    expect(data['format'], moLibraryRecordsFormat);
    expect((data['groups'] as List).map((g) => g['group_dir']), unorderedEquals([show, other]));
    expect((data['overrides'] as List).single['rel_path'], other);
    expect((data['sources'] as List).single, {'kind': 'webdav', 'id': 'conn-old', 'label': 'NAS', 'root': 'http://192.168.1.2:5005/dav/'});
    expect(moLibraryRecordsCount(data), 3);
  });

  test('换了电脑（连接 id 变了）：按地址对上来源；改正照原样进来，结果记成导入的，识别时当号用', () async {
    final data = await exportA();
    final r = await moImportLibraryRecords(b, data, local: src(nasNew, 'http://192.168.1.2:5005/dav'));
    expect((r.overridesAdded, r.resultsAdded, r.skipped), (1, 2, 0));
    final o = (await dbB.db.query('overrides')).single;
    expect((o['source_id'], o['rel_path'], o['subject_id']), ('conn-new', other, 400602));
    final h = (await b.folderHint(nasNew, show))!;
    expect((h.bangumiId, h.from, h.matcher), (568244, MoFolderHintFrom.imported, 'import:1'));
  });

  test('本机已经改过、已经认出来的：保留本机的，不覆盖', () async {
    await dbB.db.insert('overrides', {'source_kind': 'webdav', 'source_id': 'conn-old', 'rel_path': other, 'scope': 'group', 'subject_id': 1, 'ignored': 0, 'created_at': t});
    await dbB.db.insert('groups', {'source_kind': 'webdav', 'source_id': 'conn-old', 'group_dir': show, 'state': 'auto', 'subject_id': 2, 'recognized_at': t});
    final r = await moImportLibraryRecords(b, await exportA(), local: src(nasOld, ''));
    expect((r.overridesKept, r.resultsKept), (1, 1));
    expect((await dbB.db.query('overrides')).single['subject_id'], 1);
    expect((await dbB.db.query('groups', where: 'group_dir = ?', whereArgs: [show])).single['subject_id'], 2);
    expect(await b.folderHint(nasOld, show), isNull, reason: '本机已认出的不导');
  });

  test('界面上的「恢复」（importBackup，读 .npb 文件）：片库记录导得进来', () async {
    const local = MoSourceRef(MoSourceKind.local, r'D:\番剧');
    await dbA.db.update('groups', {'source_kind': 'local', 'source_id': local.id});
    await dbA.db.update('overrides', {'source_kind': 'local', 'source_id': local.id});
    await dbB.db.insert('scan_roots', {'source_kind': 'local', 'source_id': local.id, 'rel_path': '', 'locator': local.id, 'created_at': t});
    final records = await moExportLibraryRecords(a, sources: src(local, local.id));
    final file = File('${tmp.path}/backup.npb')
      ..writeAsStringSync(jsonEncode({'version': 1, 'timestamp': '2026-11-24T00:00:00Z', 'appVersion': '0.1.0', 'libraryRecords': records}));
    MoLibraryStore.debugSetInstance(b);
    addTearDown(() => MoLibraryStore.debugSetInstance(null));
    final result = await FullBackupService().importBackup(filePath: file.path, categories: {BackupCategory.libraryRecords});
    expect(result.success, isTrue);
    expect(result.libraryRecordsResult?.restoredCount, 3);
    expect((await dbB.db.query('overrides')).single['subject_id'], 400602);
    expect(await b.folderHint(local, show), isNotNull);
  });

  test('同一个文件再导一次：已经有的跳过、不算新增；提示照实写', () async {
    final data = await exportA();
    final first = await moImportLibraryRecords(b, data, local: src(nasNew, 'http://192.168.1.2:5005/dav'));
    expect((first.added, first.existing), (3, 0));
    expect(first.summary, '新增 3 条');
    final again = await moImportLibraryRecords(b, data, local: src(nasNew, 'http://192.168.1.2:5005/dav'));
    expect((again.added, again.existing, again.keptLocal), (0, 3, 0));
    expect(again.summary, '已有 3 条跳过');
    // 本机自己改了一条，再导：那条保留本机的
    await dbB.db.update('overrides', {'subject_id': 1}, where: 'rel_path = ?', whereArgs: [other]);
    final third = await moImportLibraryRecords(b, data, local: src(nasNew, 'http://192.168.1.2:5005/dav'));
    expect(third.summary, '已有 2 条跳过，本机改过 1 条保留');
    expect((await dbB.db.query('overrides')).single['subject_id'], 1);
  });

  test('来源对不上（本机没有这个来源）：跳过，什么都不写', () async {
    const elsewhere = MoSourceRef(MoSourceKind.smb, 'nas2');
    final r = await moImportLibraryRecords(b, await exportA(), local: src(elsewhere, 'nas2'));
    expect((r.added, r.skipped), (0, 3));
    expect(await dbB.db.query('overrides'), isEmpty);
    expect(await dbB.db.query('imported_groups'), isEmpty);
  });

  test('导进来的改正、结果让这些组下次重新处理（上一次的结论作废）', () async {
    await dbB.db.insert('groups', {'source_kind': 'webdav', 'source_id': 'conn-old', 'group_dir': other, 'state': 'unmatched', 'recognized_at': t});
    await moImportLibraryRecords(b, await exportA(), local: src(nasOld, ''));
    expect(await dbB.db.query('groups', where: 'group_dir = ?', whereArgs: [other]), isEmpty);
  });

  // NFO / 文件夹名里有号时排在导进来的结果前面，这几档在 moduo_recognition_service_test.dart 的「优先级」几条里测
  test('NFO 里没有号（只有片名）时，照旧用导进来的结果', () async {
    await moImportLibraryRecords(b, await exportA(), local: src(nasOld, ''));
    final todo = await b.noteFolderNfo(nasOld, show, const [MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: '/x', size: 1)]);
    await b.saveFolderNfo(nasOld, show, todo!.sig, null);
    expect((await b.folderHint(nasOld, show))!.from, MoFolderHintFrom.imported, reason: 'NFO 里没号：照旧用导进来的');
  });

  test('不是片库记录、格式比这一版新：报格式错', () async {
    expect(() => moImportLibraryRecords(b, {'format': 'x'}, local: const []), throwsFormatException);
    expect(() => moImportLibraryRecords(b, {'format': moLibraryRecordsFormat, 'version': 99}, local: const []),
        throwsFormatException);
  });

  test('地址比较：末尾斜杠、反斜杠、大小写不算不同', () {
    expect(moRecordRootKey(r'D:\Anime\'), moRecordRootKey('d:/anime'));
    expect(moRecordRootKey('http://NAS:5005/dav/'), moRecordRootKey('http://nas:5005/dav'));
  });

  test('备份与恢复：片库记录是单独一类，不进自动同步', () {
    expect(BackupCategory.values, contains(BackupCategory.libraryRecords));
    expect(backupSyncCategories, isNot(contains(BackupCategory.libraryRecords)));
    expect(backupSyncCategories.length, BackupCategory.values.length - 1);
  });
}
