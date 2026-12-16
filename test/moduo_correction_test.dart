import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 人工改正。数据库在内存里，Bangumi 用录下来的响应。
void main() {
  sqfliteFfiInit();
  final fixture = (jsonDecode(File('test/fixtures/moduo_bangumi_recorded.json').readAsStringSync()) as Map)
      .cast<String, Object?>();
  final searches = (fixture['search'] as Map).cast<String, Object?>();
  final episodes = (fixture['episodes'] as Map).cast<String, Object?>();

  const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');
  const show = '连载中/2026年10月TV/药屋少女的呢喃 第三季';
  const subject = MoBgmSubject(id: 568244, name: '薬屋のひとりごと 第3期', nameCn: '药屋少女的呢喃 第三季', eps: 12);

  late MoLibraryDb db;
  late MoLibraryStore store;
  late List<http.BaseRequest> requests;
  late MoRecognitionSettings settings;
  late MoLibraryRecognition recognition;
  late MoLibraryCorrection correction;

  http.Response json(Object? body, [int status = 200]) => http.Response(jsonEncode(body), status,
      headers: {'content-type': 'application/json; charset=utf-8'});

  List<MoListedEntry> files(String dir, Iterable<int> eps) => [
        for (final i in eps)
          MoListedEntry(
            name: '[Nekomoe kissaten&LoliHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv',
            isDirectory: false,
            locator: '/$dir/$i.mkv',
            size: 1,
          ),
      ];

  Future<Map<String, Object?>> group(String dir) async =>
      (await db.db.query('groups', where: 'group_dir = ?', whereArgs: [dir])).single;

  Future<Map<String, Object?>> file(int ep) async =>
      (await db.db.query('files', where: "rel_path LIKE ? AND missing_since IS NULL", whereArgs: ['%- $ep %'])).single;

  setUp(() async {
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    requests = [];
    settings = MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true);
    final client = MoBangumiClient(
      httpClient: MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v0/search/subjects') {
          final body = jsonDecode(r.body) as Map;
          var key = MoBangumiRepository.normalizeKeyword(body['keyword'] as String);
          final air = ((body['filter'] as Map)['air_date'] as List?)?.cast<String>();
          if (air != null) key = '$key|${air.first.substring(2, 6)}-${int.parse(air.last.substring(1, 5)) - 1}';
          return json({'data': searches[key] ?? []});
        }
        if (r.url.path == '/v0/episodes') {
          return json(episodes[r.url.queryParameters['subject_id']] ?? {'data': [], 'total': 0});
        }
        if (r.url.path == '/v0/subjects/568244') return json(subject.toJson());
        return json({}, 404);
      }),
      version: '0.1.0',
      enabled: () => settings.enabled,
      delay: (_) async {},
    );
    final dir = await Directory.systemTemp.createTemp('mo_posters');
    addTearDown(() => dir.delete(recursive: true));
    recognition = MoLibraryRecognition(
      store: () async => store,
      repository: (s) async => MoBangumiRepository(client, MoDbBangumiCache(s.database)),
      settings: settings,
      names: MoLibraryNames(),
      posterDir: () async => dir,
    );
    correction = MoLibraryCorrection(
        store: () async => store, recognition: recognition, sources: () async => const []);
    await store.setRoots(nas, {'连载中': '/连载中'});
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 1, entries: files(show, [49, 50, 51]));
  });

  tearDown(() async => db.close());

  test('数据库第 3 版：人工指定多了集数规则和文件名', () async {
    await MoLibraryDb.applyMigrations(db.db, 2, 3);
    final columns = (await db.db.rawQuery('PRAGMA table_info(overrides)')).map((r) => r['name']);
    expect(columns, containsAll(['episode_offset', 'episode_mode', 'file_names', 'subject_title']));
  });

  test('指定条目并整体偏移：文件 49～51 对到条目的第 1～3 集；重新识别、重新扫描都冲不掉', () async {
    final t = (await correction.target(nas, show))!;
    await correction.assign(t, subject, offset: -48, mode: MoEpisodeMode.ep);
    expect((await group(show))['state'], 'manual');
    expect((await file(49))['episode_number'], 1);
    expect((await file(49))['episode_title'], '蝗虫');
    expect((await file(51))['episode_number'], 3);

    await recognition.run();
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: files(show, [49, 50, 51]));
    await recognition.run();
    expect((await group(show))['state'], 'manual');
    expect((await file(49))['episode_number'], 1);
    final o = (await store.overrides(nas)).single;
    expect(o.episodeOffset, -48);
    expect(o.episodeMode, MoEpisodeMode.ep);
    expect(o.subjectTitle, '药屋少女的呢喃 第三季');
  });

  test('只指定一个文件（scope = file）：只改那一个文件，组里别的文件不动；重新识别冲不掉；撤销回到组的结果', () async {
    await correction.markNotAnime((await correction.target(nas, show))!);
    expect((await file(50))['subject_id'], isNull);
    final group = (await correction.target(nas, show))!;
    final one = group.forFile(group.files.firstWhere((f) => f.relPath.contains('- 50 ')).relPath);
    expect(one.files, hasLength(1));
    await correction.assign(one, subject, offset: -48, mode: MoEpisodeMode.ep);
    final overrides = await store.overrides(nas);
    expect(overrides.where((o) => o.scope == 'file'), hasLength(1));
    expect((await file(50))['subject_id'], 568244);
    expect((await file(50))['episode_number'], 2);
    expect((await file(49))['subject_id'], isNull, reason: '组里别的文件不动');
    expect((await file(51))['subject_id'], isNull);
    await recognition.reprocessGroup(nas, show);
    expect((await file(50))['subject_id'], 568244, reason: '重新识别冲不掉');
    await correction.revert(one);
    expect((await file(50))['subject_id'], isNull, reason: '撤销以后回到组的结果（不是番剧）');
  });

  test('来源目录多选：几个文件一起指定到同一部，各自按文件名里的集号对，和一个一个指定的结果一样；没选中的文件不动', () async {
    await correction.markNotAnime((await correction.target(nas, show))!);
    final group = (await correction.target(nas, show))!;
    String rel(int ep) => group.files.firstWhere((f) => f.relPath.contains('- $ep ')).relPath;
    final undo = await correction.assignMany([group.forFile(rel(49)), group.forFile(rel(51))], subject);
    final overrides = await store.overrides(nas);
    expect(overrides.where((o) => o.scope == 'file').map((o) => o.relPath).toSet(), {rel(49), rel(51)});
    expect(overrides.where((o) => o.scope == 'file').every((o) => o.episodeOffset == 0 && o.episodeMode == MoEpisodeMode.auto), isTrue);
    expect((await file(49))['subject_id'], 568244);
    expect((await file(51))['subject_id'], 568244);
    expect((await file(50))['subject_id'], isNull, reason: '没选中的不动');
    final batch = {for (final ep in [49, 51]) ep: (await file(ep))['episode_number']};
    // 撤销：两个文件的人工指定去掉，回到组的结果（不是番剧）；组的人工指定照旧。
    await undo();
    expect((await store.overrides(nas)).where((o) => o.scope == 'file'), isEmpty);
    expect((await store.overrides(nas)).where((o) => o.scope == 'group' && o.ignored), hasLength(1));
    expect((await file(49))['subject_id'], isNull);
    await correction.assignMany([group.forFile(rel(49)), group.forFile(rel(51))], subject);
    // 一个一个指定（单个文件指定的规矩）：结果一样。
    await correction.revert(group.forFile(rel(49)));
    await correction.revert(group.forFile(rel(51)));
    expect((await file(49))['subject_id'], isNull);
    for (final ep in [49, 51]) {
      await correction.assign(group.forFile(rel(ep)), subject);
    }
    expect({for (final ep in [49, 51]) ep: (await file(ep))['episode_number']}, batch);
    expect((await file(50))['subject_id'], isNull);
  });

  test('来源目录多选：文件夹和别的作品组里的文件一起指定，每组只重新处理一次', () async {
    const other = '连载中/别的番';
    await store.applyListing(source: nas, relPath: other, locator: '/$other/', mtime: 1, entries: files(other, [1, 2]));
    final processed = <String>[];
    final counting = MoLibraryCorrection(store: () async => store, recognition: _CountingRecognition(recognition, processed), sources: () async => const []);
    final a = (await counting.target(nas, show))!;
    final b = (await counting.target(nas, other))!;
    await counting.assignMany([a, b.forFile(b.files.first.relPath), b.forFile(b.files.last.relPath)], subject);
    expect(processed, unorderedEquals([show, other]), reason: "每组一次");
    final overrides = await store.overrides(nas);
    expect(overrides.where((o) => o.scope == 'group').map((o) => o.relPath), [show]);
    expect(overrides.where((o) => o.scope == 'file'), hasLength(2));
  });

  test('预览：前几个文件各对到哪一集', () async {
    final t = (await correction.target(nas, show))!;
    final p = await correction.preview(t, subject, offset: -48, mode: MoEpisodeMode.ep);
    expect(p.map((e) => e.fileEpisode), [49, 50, 51]);
    expect(p.first.match!.episodeTitle, '蝗虫');
    final wrong = await correction.preview(t, subject, offset: 100, mode: MoEpisodeMode.ep);
    expect(wrong.first.match, isNull, reason: '对不上的集照实显示');
  });

  test('联网识别关着：搜索不可用、不发请求；标成「不是番剧」照常', () async {
    settings.debugSet(enabled: false);
    final t = (await correction.target(nas, show))!;
    await expectLater(correction.search('药屋少女的呢喃'), throwsA(isA<MoBangumiDisabled>()));
    await correction.markNotAnime(t);
    expect(requests, isEmpty);
    expect((await group(show))['state'], 'ignored');
    expect((await db.db.query('files', where: 'subject_id IS NOT NULL')), isEmpty);
  });

  test('撤销人工指定回到自动；关着联网识别时用缓存里的结果', () async {
    await recognition.run();
    expect((await group(show))['state'], 'auto');
    final t = (await correction.target(nas, show))!;
    await correction.markNotAnime(t);
    expect((await group(show))['state'], 'ignored');

    settings.debugSet(enabled: false);
    final sent = requests.length;
    await correction.revert((await correction.target(nas, show))!);
    expect(requests.length, sent, reason: '关着时一个请求都不发');
    expect((await store.overrides(nas)), isEmpty);
    expect((await group(show))['state'], 'auto', reason: '缓存里有搜索结果和章节');
    expect((await file(49))['subject_id'], 568244);
  });

  test('媒体库索引：人工指定（整体偏移）的组多一集：照指定的偏移在本机对集，不联网', () async {
    await correction.assign((await correction.target(nas, show))!, subject, offset: -48, mode: MoEpisodeMode.ep);
    await recognition.run();
    final sent = requests.length;
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: files(show, [49, 50, 51, 52]));
    await recognition.run();
    expect(requests.length, sent, reason: '应为 0 个请求');
    expect((await file(52))['episode_number'], 4);
    expect((await group(show))['state'], 'manual');
  });

  test('媒体库索引：一集暂时找不到了、又回来：不重新识别、不联网；整组都找不到了，组的结论留着', () async {
    await recognition.run();
    expect((await group(show))['state'], 'auto');
    final sent = requests.length;
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: files(show, [49, 50]));
    await recognition.run();
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 3, entries: files(show, [49, 50, 51]));
    await recognition.run();
    expect(requests.length, sent, reason: '签名把找不到了的也算上：文件集合没变');
    expect((await file(51))['subject_id'], 568244, reason: '识别结果留着');

    // 整个文件夹不见了（上一级的列表里没有它）：组和结论都留着，但待确认、数量里不算。
    // （上一级还列到别的东西，不是整片消失。）
    await store.applyListing(source: nas, relPath: '连载中/2026年10月TV', locator: '/x/', mtime: 4, entries: const [
      MoListedEntry(name: '别的', isDirectory: true, locator: '/x/别的/'),
    ]);
    await recognition.run();
    expect((await group(show))['state'], 'auto');
    expect((await store.recognitionCounts()).recognized, 0);
  });

  test('文件夹改名：按文件名找回人工指定', () async {
    await correction.assign((await correction.target(nas, show))!, subject, offset: -48, mode: MoEpisodeMode.ep);
    const renamed = '连载中/2026年10月TV/药屋 S3';
    await store.applyListing(source: nas, relPath: '连载中/2026年10月TV', locator: '/x/', mtime: 3, entries: const [
      MoListedEntry(name: '药屋 S3', isDirectory: true, locator: '/$renamed/'),
    ]);
    await store.applyListing(source: nas, relPath: renamed, locator: '/$renamed/', mtime: 3, entries: files(renamed, [49, 50, 51]));
    await recognition.run();
    expect((await store.overrides(nas)).single.relPath, renamed);
    expect((await group(renamed))['state'], 'manual');
    expect((await file(49))['episode_number'], 1);
    // 原来的文件夹先记成「找不到了」，识别前按大小和文件名一一迁到新路径、旧行删掉。
    final old = await db.db.query('files', where: 'dir_path = ?', whereArgs: [show]);
    expect(old, isEmpty);
  });

  test('跟不全（只对得上一部分文件）：不跟，也不自动认定，放进待确认', () async {
    await correction.assign((await correction.target(nas, show))!, subject);
    const other = '连载中/2026年10月TV/别的文件夹';
    await store.applyListing(source: nas, relPath: '连载中/2026年10月TV', locator: '/x/', mtime: 3, entries: const [
      MoListedEntry(name: '别的文件夹', isDirectory: true, locator: '/$other/'),
    ]);
    await store.applyListing(source: nas, relPath: other, locator: '/$other/', mtime: 3, entries: files(other, [49, 52, 53, 54]));
    await recognition.run();
    expect((await store.overrides(nas)).single.relPath, isNot(other));
    expect((await group(other))['state'], 'pending');
    final candidates = jsonDecode((await group(other))['candidates'] as String) as List;
    expect((candidates.first as Map)['id'], 568244, reason: '原来人工指定的排第一');
  });

  test('待确认列表和首页卡片对应的作品组', () async {
    await db.db.insert('groups', {
      'source_kind': 'webdav',
      'source_id': 'conn-1',
      'group_dir': show,
      'state': 'pending',
      'candidates': jsonEncode([
        {'id': 568244, 'name': '药屋少女的呢喃 第三季', 'score': 0.7},
      ]),
    });
    final pending = await correction.pending();
    expect(pending.single.groupDir, show);
    expect(await correction.unmatched(), isEmpty);
    await db.db.update('groups', {'state': 'unmatched'}, where: 'group_dir = ?', whereArgs: [show]);
    expect((await correction.unmatched()).single.groupDir, show);
    expect(await correction.pending(), isEmpty);
    await db.db.update('groups', {'state': 'pending'}, where: 'group_dir = ?', whereArgs: [show]);
    expect(pending.single.candidates.single.name, '药屋少女的呢喃 第三季');
    expect(pending.single.folderName, '药屋少女的呢喃 第三季');
    final t = await correction.targetOfPlayablePath('webdav://conn-1/$show/50.mkv');
    expect(t!.groupDir, show);
    expect(t.files, hasLength(3));
    // 库里只存来源 id，显示时换成连接名。
    expect(t.source.label, isEmpty);
    final named = MoLibraryCorrection(
        store: () async => store, recognition: recognition, sources: () async => const [nas]);
    expect((await named.targetOfPlayablePath('webdav://conn-1/$show/50.mkv'))!.source.label, 'NAS');
  });
}

/// 只数重新处理了哪几组，别的照真的来。
class _CountingRecognition implements MoLibraryRecognition {
  _CountingRecognition(this.inner, this.processed);
  final MoLibraryRecognition inner;
  final List<String> processed;

  @override
  Future<void> reprocessGroup(MoSourceRef source, String groupDir, {bool force = true}) async {
    processed.add(groupDir);
    await inner.reprocessGroup(source, groupDir, force: force);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
