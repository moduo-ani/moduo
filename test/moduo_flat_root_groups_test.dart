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
import 'package:nipaplay/moduo/library/mo_library_parse.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 识别-混放文件夹分组：一个文件夹里混着几部番时按作品名拆开认；只有一部的和以前
/// 完全一样。服务端是假的（MockClient），不连任何真实站点。
void main() {
  sqfliteFfiInit();

  MoRecFile f(String rel, {String? title, List<String> also = const [], double? ep, String? kind = 'episode', int? season}) =>
      MoRecFile(relPath: rel, title: title, episode: ep, kind: kind, season: season, searchTitles: [if (title != null) title, ...also]);

  group('拆组规则', () {
    test('只有一部番（中文名、英文名混着写的）：原样一组，键就是文件夹', () {
      final files = [
        f('a/1.mkv', title: '药屋少女的呢喃', also: ['Kusuriya no Hitorigoto'], ep: 1),
        f('a/2.mkv', title: 'Kusuriya no Hitorigoto', ep: 2),
        f('a/3.mkv', title: 'Kusuriya no Hitorigoto', ep: 3),
        f('a/NCOP.mkv', title: 'NCOP', kind: 'extra'),
      ];
      expect(moSplitMixedGroup('a', files), {'a': files});
    });

    test('一部番的几季放在一个文件夹：不拆（对集时沿续集走，和以前一样）', () {
      final files = [
        f('a/1.mkv', title: 'Re Zero kara Hajimeru Isekai Seikatsu', ep: 1, season: 1),
        f('a/2.mkv', title: 'Re Zero kara Hajimeru Isekai Seikatsu', ep: 30, season: 2),
        f('a/3.mkv', title: 'Re Zero', ep: 60, season: 3),
      ];
      expect(moSplitMixedGroup('a', files).keys, ['a']);
    });

    test('混着几部番：按作品名拆开，键是「文件夹//作品名」；SP、特典、解析不出作品名的跟着最大的那一堆', () {
      final files = [
        f('1.mkv', title: 'Kusuriya no Hitorigoto', ep: 49),
        f('2.mkv', title: 'Kusuriya no Hitorigoto', ep: 50),
        f('3.mkv', title: 'Sousou no Frieren', ep: 1),
        f('4.mkv', title: 'Kusuriya no Hitorigoto', ep: 1, kind: 'sp'),
        f('5.mkv'),
      ];
      final r = moSplitMixedGroup('', files);
      expect(r.keys.toSet(), {'//Kusuriya no Hitorigoto', '//Sousou no Frieren'});
      expect(r['//Kusuriya no Hitorigoto']!.map((x) => x.relPath).toSet(), {'1.mkv', '2.mkv', '4.mkv', '5.mkv'});
      expect(r['//Sousou no Frieren']!.single.relPath, '3.mkv');
      expect(moGroupDirOf('//Sousou no Frieren'), '');
      expect(moGroupTitleOf('//Sousou no Frieren'), 'Sousou no Frieren');
      expect(moGroupDirOf('下载/新番'), '下载/新番');
      expect(moGroupTitleOf('下载/新番'), isNull);
    });

    test('一个文件夹里放着几部不同的剧场版：一部一组', () {
      final r = moSplitMixedGroup('剧场版', [
        f('剧场版/a.mkv', title: '你的名字', kind: 'movie'),
        f('剧场版/b.mkv', title: '天气之子', kind: 'movie'),
      ]);
      expect(r.length, 2);
    });

    // 本机另有一份真实目录清单时（环境变量 MODUO_TEST_REAL_LISTING 指过去）才跑；清单不放仓库。
    final realListing = Platform.environment['MODUO_TEST_REAL_LISTING'];
    test('真实清单（81 组）：一组都不拆（金标的分组不变）', () {
      final listing = File(realListing!);
      if (!listing.existsSync()) return;
      final groups = moListingGroups(jsonDecode(listing.readAsStringSync()) as Map);
      expect(groups.length, 81);
      for (final e in groups.entries) {
        expect(moSplitMixedGroup(e.key, e.value).keys, [e.key], reason: e.key);
      }
    }, skip: realListing != null && File(realListing).existsSync() ? false : '没有真实清单');
  });

  group('识别', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late MoRecognitionSettings settings;
    late MoLibraryRecognition recognition;
    late List<Map<String, Object?>> batches;
    const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');

    http.Response json(Object? body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

    Map<String, Object?> auto() => {
          'state': 'auto',
          'subject_id': 568244,
          'score': 0.93,
          'candidates': [
            {'subject': {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'eps': 12}, 'score': 0.93},
          ],
          'chain': {
            'subjects': [
              {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'eps': 12},
            ],
            'episodes': {
              '568244': [
                for (var i = 1; i <= 12; i++) {'id': 9000 + i, 'type': 0, 'sort': 48 + i, 'ep': i, 'name': '', 'name_cn': '第$i话'},
              ],
            },
            'relations': {},
          },
        };

    MoListedEntry v(String name, String locator) => MoListedEntry(name: name, isDirectory: false, locator: locator, size: 1);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoLibraryStore(db);
      settings = MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true);
      batches = [];
      final client = MoBangumiClient(
        httpClient: MockClient((r) async {
          if (r.url.path == '/v1/meta') return json({'data_version': '1', 'matcher_version': '1.0.0+o.a'});
          if (r.url.path == '/v1/match/batch') {
            final body = (jsonDecode(r.body) as Map).cast<String, Object?>();
            batches.add(body);
            return json({
              'matcher_version': '1.0.0+o.a',
              'results': [
                for (final g in (body['groups'] as List).cast<Map>())
                  (g['titles'] as List).any((t) => '$t'.toLowerCase().contains('kusuriya'))
                      ? auto()
                      : {'state': 'unmatched', 'subject_id': null, 'score': 0.1, 'candidates': [], 'chain': null},
              ],
            });
          }
          return json({}, 404);
        }),
        version: '0.1.0',
        enabled: () => settings.enabled,
        endpoint: () => MoBgmEndpoint.moduo(apiBases: [Uri.parse('http://127.0.0.1:18731')]),
        delay: (_) async {},
      );
      final posters = await Directory.systemTemp.createTemp('mo_posters');
      addTearDown(() => posters.delete(recursive: true));
      recognition = MoLibraryRecognition(
        store: () async => store,
        repository: (s) async => MoBangumiRepository(client, MoDbBangumiCache(s.database)),
        settings: settings,
        names: MoLibraryNames(),
        posterDir: () async => posters,
        moveWatchHistory: (a, b) async => 0,
      );
      await store.setRoots(nas, {'': '/'});
      // 下载根目录里平铺着两部番。
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 1, entries: [
        v('[Nekomoe] Kusuriya no Hitorigoto - 49 [1080p].mkv', '/k49.mkv'),
        v('[Nekomoe] Kusuriya no Hitorigoto - 50 [1080p].mkv', '/k50.mkv'),
        v('[SubsPlease] Some Other Show - 01 (1080p).mkv', '/o1.mkv'),
      ]);
    });

    tearDown(() async {
      MoMediaDisplayName.recognizedLookup = null;
      recognition.dispose();
      await db.close();
    });

    Future<Map<String, Object?>> file(String like) async =>
        (await db.db.query('files', where: 'name LIKE ?', whereArgs: ['%$like%'])).single;

    test('平铺在根目录的两部番：拆成两组分别认，各自的结论', () async {
      final groups = await store.recognitionGroups();
      expect(groups.map((g) => g.group.groupDir).toSet(), {'//Kusuriya no Hitorigoto', '//Some Other Show'});
      await recognition.run();
      expect(batches.single['groups'] as List, hasLength(2), reason: '两组一批发');
      final stored = await store.storedGroups();
      expect(stored['${nas.key}|//Kusuriya no Hitorigoto']!.state, MoRecState.auto);
      expect(stored['${nas.key}|//Some Other Show']!.state, MoRecState.unmatched);
      expect((await file('Kusuriya no Hitorigoto - 50'))['episode_id'], 9002);
      expect((await file('Some Other Show'))['subject_id'], isNull, reason: '不再被药屋带着认错');
      // 首页卡片的「这是哪部」找得到它所在的那一组。
      final at = await store.groupOfPlayablePath('webdav://conn-1/o1.mkv');
      expect(at!.groupDir, '//Some Other Show');
    });

    test('以前整个根目录算一组、结论已经存着：拆开以后旧的那一组去掉，两组重新认；单个文件的人工指定照旧生效', () async {
      final whole = MoRecGroup(groupDir: '', files: [for (final g in await store.recognitionGroups(includeMissing: true)) ...g.group.files]);
      await store.writeRecognition(
        source: nas,
        group: whole,
        result: const MoRecResult(state: MoRecState.auto, subject: MoBgmSubject(id: 568244, name: 'x')),
        filesSig: moGroupFilesSignature(whole.files.map((x) => x.relPath)),
        state: MoRecState.auto,
        matcher: 'moduo:1.0.0+o.a',
      );
      await store.putOverride(nas, const MoOverride(relPath: '[SubsPlease] Some Other Show - 01 (1080p).mkv', scope: 'file', ignored: true));
      await recognition.run();
      final stored = await store.storedGroups();
      expect(stored.containsKey('${nas.key}|'), isFalse, reason: '旧的整组去掉');
      expect(stored['${nas.key}|//Kusuriya no Hitorigoto']!.state, MoRecState.auto);
      expect((await file('Some Other Show'))['subject_id'], isNull, reason: '单个文件指定的「不是番剧」照旧');
    });

    test('从文件夹页指定整个文件夹（含「不是番剧」）：几组合起来当一个文件夹；指定以后不再拆', () async {
      final correction = MoLibraryCorrection(store: () async => store, recognition: recognition, sources: () async => const []);
      final t = await correction.target(nas, '');
      expect(t, isNotNull);
      expect(t!.files, hasLength(3));
      await correction.markNotAnime(t);
      final groups = await store.recognitionGroups();
      expect(groups.single.group.groupDir, '', reason: '整个文件夹有了人工指定：一组');
      expect((await store.storedGroups())['${nas.key}|']!.state, MoRecState.ignored);
    });

    test('拆开的那一组在待确认里改正：人工指定记在这一组（键是「文件夹//作品名」），别的组不动', () async {
      await recognition.run();
      final correction = MoLibraryCorrection(store: () async => store, recognition: recognition, sources: () async => const []);
      final t = (await correction.target(nas, '//Some Other Show'))!;
      expect(t.files.single.relPath, contains('Some Other Show'));
      await correction.markNotAnime(t);
      final stored = await store.storedGroups();
      expect(stored['${nas.key}|//Some Other Show']!.state, MoRecState.ignored);
      expect(stored['${nas.key}|//Kusuriya no Hitorigoto']!.state, MoRecState.auto);
      expect((await store.overrides(nas)).single.relPath, '//Some Other Show');
    });

    test('按文件夹点名重认（下完入库、刷新）：这个文件夹拆开的几组都认', () async {
      await recognition.reprocessGroup(nas, '', force: false);
      final stored = await store.storedGroups();
      expect(stored.keys.toSet(), {'${nas.key}|//Kusuriya no Hitorigoto', '${nas.key}|//Some Other Show'});
    });

    test('文件暂时找不到了：组的键不变（拆组时连找不到了的一起算）', () async {
      await recognition.run();
      batches.clear();
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 2, entries: [
        v('[Nekomoe] Kusuriya no Hitorigoto - 49 [1080p].mkv', '/k49.mkv'),
        v('[Nekomoe] Kusuriya no Hitorigoto - 50 [1080p].mkv', '/k50.mkv'),
      ]);
      await recognition.run();
      expect(batches, isEmpty, reason: '不重认');
      expect((await store.storedGroups()).containsKey('${nas.key}|//Some Other Show'), isTrue, reason: '结论留着');
    });
  });
}

/// 真实清单（`_listing_*.json`）→ 作品组（和 test/moduo_match_golden_test.dart 一样的算法）。
Map<String, List<MoRecFile>> moListingGroups(Map listing) {
  const video = {'mkv', 'mp4', 'avi', 'ts', 'm2ts', 'webm', 'mov', 'wmv', 'flv', 'rmvb', 'm4v'};
  final groups = <String, List<MoRecFile>>{};
  for (final e in (listing['entries'] as List).cast<Map>()) {
    if (e['dir'] == true) continue;
    final path = e['path'] as String;
    final parts = path.split('/');
    final name = parts.last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!video.contains(ext)) continue;
    final folders = parts.sublist(1, parts.length - 1);
    final dir = moRecognitionGroupDir(folders.join('/'));
    final parsed = moParseLibraryFile(name, folders);
    groups.putIfAbsent(dir, () => []).add(MoRecFile(
        relPath: parts.sublist(1).join('/'),
        title: parsed.title,
        season: parsed.season,
        episode: parsed.episode,
        kind: parsed.kind,
        year: parsed.year,
        searchTitles: parsed.searchTitles));
  }
  return groups;
}
