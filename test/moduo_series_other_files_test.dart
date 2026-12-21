import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_parse.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/library/mo_series_other_files.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 番剧页「其他文件」：查询（真的 SQLite，内存库）和番剧页上的一节。不联网。
const _nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');
const _names = ['药屋少女的呢喃', '薬屋のひとりごと', 'Kusuriya no Hitorigoto'];

String _ep(int i, {String title = 'Kusuriya no Hitorigoto'}) => '[LoliHouse] $title - ${i.toString().padLeft(2, '0')} [WebRip 1080p].mkv';

/// 直接往库里写一个文件（解析结果照真的解析器）。
Future<void> _put(
  MoLibraryStore store,
  String dir,
  String name, {
  MoSourceRef source = _nas,
  int? subjectId,
  String? seriesTitle,
  int? episodeId,
  bool waiting = false,
  bool missing = false,
}) async {
  final folders = dir.split('/').where((s) => s.isNotEmpty).toList();
  final parsed = moParseLibraryFile(name, folders);
  await store.database.insert('files', {
    'source_kind': source.kind.name,
    'source_id': source.id,
    'rel_path': dir.isEmpty ? name : '$dir/$name',
    'dir_path': dir,
    'name': name,
    'locator': '/${dir.isEmpty ? name : '$dir/$name'}',
    'size': 1,
    'first_seen': 1,
    'last_seen': 1,
    'parser_version': 1,
    'parsed': jsonEncode(parsed.toJson()),
    'subject_id': subjectId,
    'series_title': seriesTitle,
    'episode_id': episodeId,
    'episode_wait': waiting ? 1 : 0,
    if (missing) 'missing_since': 1,
  });
}

Future<void> _group(MoLibraryStore store, String dir, MoRecState state, {int? subjectId, String? title, MoSourceRef source = _nas}) =>
    store.database.insert('groups', {
      'source_kind': source.kind.name,
      'source_id': source.id,
      'group_dir': dir,
      'state': state.name,
      'subject_id': subjectId,
      'title': title,
    });

List<String> _rels(List<MoOtherFile> list) => [for (final o in list) o.file.relPath];

class _Subs extends MoSubscriptions {
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => const [];
}

class _NoVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _NoVersions() : super(downloads: MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory())));
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async => const MoVersionsResult(MoVersionsState.notOnMikan);
}

const _subject = MoBgmSubject(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃', eps: 4);

class _FakeCorrection extends MoLibraryCorrection {
  _FakeCorrection() : super(recognition: MoLibraryRecognition(settings: MoRecognitionSettings()..debugSet(enabled: true)));
  final calls = <String>[];
  Future<void> Function()? onAssign;

  @override
  bool get searchEnabled => true;
  @override
  Future<MoBgmSubject?> subject(int id) async => id == 1 ? _subject : null;
  @override
  Future<Uint8List?> posterOf(MoBgmSubject subject) async => null;
  @override
  Future<List<MoCorrectionPreview>> preview(MoCorrectionTarget target, MoBgmSubject subject,
          {int offset = 0, MoEpisodeMode mode = MoEpisodeMode.auto, int limit = 3}) async =>
      const [];

  @override
  Future<MoCorrectionTarget?> targetOfFile(MoSourceRef source, String relPath, {int? subjectId, String? title}) async {
    calls.add('target:$relPath:$subjectId');
    return MoCorrectionTarget(
      source: source,
      groupDir: 'x',
      files: [MoRecFile(relPath: relPath, episode: 3, kind: 'episode')],
      state: MoRecState.unmatched,
    ).forFile(relPath, subjectId: subjectId, title: title);
  }

  @override
  Future<void> assign(MoCorrectionTarget target, MoBgmSubject subject, {int offset = 0, MoEpisodeMode mode = MoEpisodeMode.auto}) async {
    calls.add('assign:${target.fileRelPath}:${subject.id}');
    await onAssign?.call();
  }
}

MoSubjectFile _subjectFile(String rel, {int? episodeId, double? number}) => MoSubjectFile(
      source: _nas,
      relPath: rel,
      dirPath: rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '',
      name: rel.split('/').last,
      locator: '/$rel',
      playablePath: 'webdav://conn-1/$rel',
      size: 1 << 30,
      episodeId: episodeId,
      episodeNumber: number,
    );

MoOtherFile _other(String rel, {bool waiting = false, String? otherTitle}) => MoOtherFile(file: _subjectFile(rel), waiting: waiting, otherTitle: otherTitle);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  sqfliteFfiInit();
  setUp(() => MoSeriesPage.debugChaptersOpen = true);
  tearDown(() => MoSeriesPage.debugChaptersOpen = null);

  group('查询', () {
    late MoLibraryStore store;
    setUp(() async {
      store = MoLibraryStore(await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi));
    });
    tearDown(() => store.database.close());

    test('几部番的文件一次读出来：对上章节的带章节，没对上的带文件名里的集号（特典不带）', () async {
      await _put(store, 'a', _ep(1), subjectId: 1, episodeId: 101);
      await _put(store, 'a', _ep(13), subjectId: 1, waiting: true);
      await _put(store, 'a', '[LoliHouse] Kusuriya no Hitorigoto - NCOP1 [1080p].mkv', subjectId: 1);
      await _put(store, 'b', _ep(2, title: 'Other'), subjectId: 2);
      await _put(store, 'b', _ep(3, title: 'Other'), subjectId: 3);
      final m = await store.filesOfSubjects({1, 2});
      expect(m.keys, unorderedEquals([1, 2]));
      expect({for (final f in m[1]!) (f.episodeId, f.looseNumber)}, {(101, null), (null, 13.0), (null, null)});
      expect(m[2]!.single.looseNumber, 2);
      expect(await store.filesOfSubject(9), isEmpty);
    });

    test('未对上集：归在这部番名下、没对上集的正片和剧场版；特典、找不到了的、对上了集的不列；等章节照列', () async {
      const dir = 'TV/药屋少女的呢喃';
      await _put(store, dir, _ep(1), subjectId: 1, seriesTitle: '药屋少女的呢喃', episodeId: 101);
      await _put(store, dir, _ep(13), subjectId: 1, seriesTitle: '药屋少女的呢喃');
      await _put(store, dir, _ep(14), subjectId: 1, seriesTitle: '药屋少女的呢喃', waiting: true);
      await _put(store, dir, _ep(15), subjectId: 1, seriesTitle: '药屋少女的呢喃', missing: true);
      await _put(store, dir, '[LoliHouse] Kusuriya no Hitorigoto - NCOP [WebRip 1080p].mkv', subjectId: 1);
      await _put(store, dir, '[LoliHouse] Kusuriya no Hitorigoto - PV1 [WebRip 1080p].mkv', subjectId: 1);
      await _put(store, dir, '[LoliHouse] Kusuriya no Hitorigoto - Menu01 [WebRip 1080p].mkv', subjectId: 1);
      // 组认成了这部番、文件本身没对上（没写条目）的。
      await _put(store, dir, _ep(16));
      await _group(store, dir, MoRecState.auto, subjectId: 1, title: '药屋少女的呢喃');
      final r = await store.otherFilesOfSubject(1, _names);
      expect(_rels(r.unmatched), ['$dir/${_ep(13)}', '$dir/${_ep(14)}', '$dir/${_ep(16)}']);
      expect(r.unmatched.map((o) => o.waiting), [false, true, false]);
      expect(r.unmatchedTotal, 3);
      expect(r.maybe, isEmpty);
    });

    test('可能是这部番：未识别、待确认、认成了别的番（写那部的番名）；「不是番剧」的组、名字对不上的不列', () async {
      await _put(store, 'A', _ep(1));
      await _group(store, 'A', MoRecState.unmatched);
      await _put(store, 'B', _ep(2));
      await _group(store, 'B', MoRecState.pending);
      await _put(store, 'C', _ep(3), subjectId: 2, seriesTitle: '别的番', episodeId: 201);
      await _group(store, 'C', MoRecState.auto, subjectId: 2, title: '别的番');
      // 组认成了别的番、文件没对上：写组的番名。
      await _put(store, 'D', _ep(4));
      await _group(store, 'D', MoRecState.manual, subjectId: 3, title: '第三部');
      await _put(store, 'E', _ep(5));
      await _group(store, 'E', MoRecState.ignored);
      await _put(store, 'F', _ep(6, title: 'Sousou no Frieren'));
      await _group(store, 'F', MoRecState.unmatched);
      // 一个包含另一个、都至少 4 个字也算。
      await _put(store, 'G', _ep(7, title: 'Kusuriya no Hitorigoto S2'));
      // 特典、找不到了的不列。
      await _put(store, 'A', '[LoliHouse] Kusuriya no Hitorigoto - NCED [WebRip 1080p].mkv');
      await _put(store, 'A', _ep(8), missing: true);
      final r = await store.otherFilesOfSubject(1, _names);
      expect(_rels(r.maybe), ['A/${_ep(1)}', 'B/${_ep(2)}', 'C/${_ep(3)}', 'D/${_ep(4)}', 'G/${_ep(7, title: 'Kusuriya no Hitorigoto S2')}']);
      expect(r.maybe.map((o) => o.otherTitle), [null, null, '别的番', '第三部', null]);
      expect(r.unmatched, isEmpty);
    });

    test('名字太短不算包含；没有名字时这一组是空的', () async {
      await _put(store, 'A', _ep(1, title: '药屋'));
      expect((await store.otherFilesOfSubject(1, ['药屋少女的呢喃'])).maybe, isEmpty);
      expect((await store.otherFilesOfSubject(1, ['药屋'])).maybe, hasLength(1));
      expect((await store.otherFilesOfSubject(1, const [])).isEmpty, isTrue);
    });

    test('混放拆开的文件夹：按拆出来的组看结论', () async {
      // 放在来源根上（文件夹名不进作品名），两部番各两集。
      const dir = '';
      final files = [_ep(1), _ep(2), _ep(1, title: 'Sousou no Frieren'), _ep(2, title: 'Sousou no Frieren')];
      for (final f in files) {
        await _put(store, dir, f, subjectId: f.contains('Kusuriya') && f.contains('01') ? 1 : null, episodeId: f.contains('Kusuriya') && f.contains('01') ? 101 : null);
      }
      final split = moSplitMixedGroup(dir, [for (final f in files) moRecFileOf(f, jsonEncode(moParseLibraryFile(f, const []).toJson()))]);
      expect(split, hasLength(2));
      for (final e in split.entries) {
        final mine = e.value.any((f) => f.relPath.contains('Kusuriya'));
        await _group(store, e.key, MoRecState.auto, subjectId: mine ? 1 : 9, title: mine ? '药屋少女的呢喃' : '葬送的芙莉莲');
      }
      final r = await store.otherFilesOfSubject(1, _names);
      expect(_rels(r.unmatched), [_ep(2)]);
      expect(r.maybe, isEmpty, reason: '芙莉莲那一组的名字对不上');
    });

    test('每组最多 50 个，另记总数', () async {
      for (var i = 1; i <= 60; i++) {
        await _put(store, 'A', _ep(i), subjectId: 1);
        await _put(store, 'B', _ep(i));
      }
      final r = await store.otherFilesOfSubject(1, _names);
      expect(r.unmatched, hasLength(50));
      expect(r.unmatchedTotal, 60);
      expect(r.maybe, hasLength(50));
      expect(r.maybeTotal, 60);
      expect(r.total, 120);
    });

    test('量一下：几千个文件的库', () async {
      // 400 个作品文件夹 × 12 集 = 4800 个文件；一部番 12 集在里面，另有一个文件夹 12 集没识别。
      final titles = [for (var i = 0; i < 400; i++) 'Show Number $i'];
      await store.database.transaction((txn) async {
        for (var g = 0; g < titles.length; g++) {
          final dir = 'TV/${titles[g]}';
          for (var e = 1; e <= 12; e++) {
            final name = _ep(e, title: g == 0 ? 'Kusuriya no Hitorigoto' : g == 1 ? 'Kusuriya no Hitorigoto' : titles[g]);
            await txn.insert('files', {
              'source_kind': 'webdav',
              'source_id': 'conn-1',
              'rel_path': '$dir/$name',
              'dir_path': dir,
              'name': name,
              'locator': '/$dir/$name',
              'size': 1,
              'first_seen': 1,
              'last_seen': 1,
              'parser_version': 1,
              'parsed': jsonEncode(moParseLibraryFile(name, ['TV', titles[g]]).toJson()),
              'subject_id': g == 1 ? null : 1000 + g,
              'episode_id': g == 1 ? null : 100000 + g * 100 + e,
            });
          }
          await txn.insert('groups', {
            'source_kind': 'webdav',
            'source_id': 'conn-1',
            'group_dir': dir,
            'state': g == 1 ? 'unmatched' : 'auto',
            'subject_id': g == 1 ? null : 1000 + g,
            'title': g == 1 ? null : titles[g],
          });
        }
      });
      await store.otherFilesOfSubject(1000, _names); // 预热
      final times = <int>[];
      MoOtherFiles? r;
      for (var i = 0; i < 5; i++) {
        final sw = Stopwatch()..start();
        r = await store.otherFilesOfSubject(1000, _names);
        times.add(sw.elapsedMilliseconds);
      }
      times.sort();
      // ignore: avoid_print
      print('[其他文件] 4800 个文件：${times.join(' / ')} 毫秒（中位 ${times[2]}）');
      expect(r!.maybeTotal, 12);
      expect(r.unmatched, isEmpty);
    });
  });

  group('番剧页', () {
    late MoFeedStore feed;
    late MoTracking tracking;
    late MoBangumiAccount account;
    late MoBangumiSync sync;
    final now = DateTime(2026, 11, 18, 20);
    var episodeCalls = 0;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      episodeCalls = 0;
      feed = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      final eps = [for (var i = 1; i <= 4; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话', airdate: '2025-01-10')];
      tracking = MoTracking(store: () async => feed, clock: () => now, episodesOf: (_) async => eps, subjectOf: (_) async => null);
      account = MoBangumiAccount(
          clock: () => now,
          secrets: MoSecretStore.memory(),
          client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
      sync = MoBangumiSync(account: account, tracking: tracking, store: () async => feed, clock: () => now, pushDelay: const Duration(hours: 1));
    });
    tearDown(() async {
      sync.dispose();
      await feed.db.close();
    });

    var subjectFetched = false;
    MoDiscover discover() => MoDiscover(
          repository: () async => MoBangumiRepository(
            MoBangumiClient(
              httpClient: MockClient((r) async => (subjectFetched = true, http.Response.bytes(
                  utf8.encode(jsonEncode({'id': 1, 'name': '薬屋のひとりごと', 'name_cn': '药屋少女的呢喃', 'eps': 4, 'summary': '猫猫是一名药师。'})), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'})).$2),
              version: '0.1',
              enabled: () => true,
              discoverEnabled: () => true,
              delay: (_) async {},
            ),
            MoMemoryBangumiCache(),
          ),
          libraryCounts: () async => const {},
          subs: _Subs(),
          clock: () => now,
        );

    Future<void> pump(
      WidgetTester tester, {
      required Future<MoOtherFiles> Function(int, List<String>) other,
      Future<List<MoSubjectFile>> Function(int)? files,
      MoLibraryCorrection? correction,
      Listenable? changes,
    }) async {
      tester.view.physicalSize = const Size(1440, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MoSeriesPage(
            item: const MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃'),
            discover: discover(),
            posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
            versions: _NoVersions(),
            tracking: tracking,
            sync: sync,
            account: account,
            filesOf: files ?? (_) async => [_subjectFile('TV/1.mkv', episodeId: 101, number: 1)],
            historyOf: () async => const [],
            episodesOf: (_) async => [if (++episodeCalls > 0) for (var i = 1; i <= 4; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话', airdate: '2025-01-10')],
            clock: () => now,
            otherFilesOf: other,
            correction: correction,
            libraryChanges: changes ?? ChangeNotifier(),
          ),
        ),
      ));
      await _settle(tester);
    }

    Future<void> open(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const ValueKey('mo-series-other-header')));
      await tester.tap(find.byKey(const ValueKey('mo-series-other-header')));
      await tester.pump();
    }

    testWidgets('整节没有内容时不出现；番名（中文名、原名）传给查询', (tester) async {
      List<String>? asked;
      await pump(tester, other: (id, names) async {
        asked = names;
        return MoOtherFiles.empty;
      });
      expect(find.byKey(const ValueKey('mo-series-other')), findsNothing);
      expect(find.text('其他文件'), findsNothing);
      expect(asked, containsAll(['药屋少女的呢喃', '薬屋のひとりごと']));
    });

    testWidgets('等条目资料到了才找（资料里的别名一起算，数不会先少后多）', (tester) async {
      subjectFetched = false;
      final calls = <bool>[];
      await pump(tester, other: (id, names) async {
        calls.add(subjectFetched);
        return MoOtherFiles.empty;
      });
      expect(calls, [true]);
    });

    testWidgets('默认收起，标题写总数；点开两组各有小标题，「等章节」、别的番名写在灰字里，多的写「还有 N 个」', (tester) async {
      await pump(tester,
          other: (_, __) async => MoOtherFiles(
                unmatched: [_other('TV/药屋/13.mkv'), _other('TV/药屋/14.mkv', waiting: true)],
                unmatchedTotal: 52,
                maybe: [_other('杂/Kusuriya 05.mkv', otherTitle: '别的番'), _other('Kusuriya 06.mkv')],
                maybeTotal: 2,
              ));
      expect(find.byKey(const ValueKey('mo-series-other')), findsOneWidget);
      expect(find.text('其他文件'), findsOneWidget);
      expect(find.text('54'), findsOneWidget);
      expect(find.text('未对上集'), findsNothing, reason: '默认收起');
      // 接在「剧集」页签的剧集列表下面。
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-series-other'))).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('mo-series-ep-4'))).dy));
      await open(tester);
      expect(find.text('未对上集'), findsOneWidget);
      expect(find.text('可能是这部番'), findsOneWidget);
      expect(find.text('13.mkv'), findsOneWidget);
      expect(find.text('TV/药屋'), findsOneWidget);
      expect(find.text('TV/药屋 · 等章节'), findsOneWidget);
      expect(find.text('杂 · 别的番'), findsOneWidget);
      expect(find.text('NAS'), findsOneWidget, reason: '直接放在来源根下的写来源的名字');
      expect(find.text('还有 50 个'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-series-other-maybe-more')), findsNothing);
      expect(find.text('指定'), findsNWidgets(4));
      // 再点收起。
      await tester.tap(find.byKey(const ValueKey('mo-series-other-header')));
      await tester.pump();
      expect(find.text('未对上集'), findsNothing);
    });

    testWidgets('只有一组时只出那一组', (tester) async {
      await pump(tester, other: (_, __) async => MoOtherFiles(unmatched: [_other('A/1.mkv')], unmatchedTotal: 1));
      await open(tester);
      expect(find.text('未对上集'), findsOneWidget);
      expect(find.text('可能是这部番'), findsNothing);
    });

    testWidgets('只有「可能是这部番」时只出那一组；本机没有这部番的文件时也出现，在「剧集」页签里、剧集下面', (tester) async {
      await pump(tester, files: (_) async => const [], other: (_, __) async => MoOtherFiles(maybe: [_other('A/1.mkv')], maybeTotal: 1));
      await open(tester);
      expect(find.text('未对上集'), findsNothing);
      expect(find.text('可能是这部番'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-series-other'))).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('mo-series-ep-4'))).dy));
      expect(find.byKey(const ValueKey('mo-ver-1')), findsNothing, reason: '版本表只在「片源」页签里');
    });

    testWidgets('接真的查询：特典、找不到了的不列；认成别的番时写番名', (tester) async {
      late MoLibraryStore store;
      late Directory tmp;
      await tester.runAsync(() async {
        // 内存库只有一个（番剧页的追番库已经占了），媒体库放在临时文件夹里，测完删掉。
        tmp = await Directory.systemTemp.createTemp('mo_other_files');
        store = MoLibraryStore(await MoLibraryDb.openAt('${tmp.path}${Platform.pathSeparator}lib.db', factory: databaseFactoryFfi));
        await _put(store, 'TV/药屋', _ep(13), subjectId: 1);
        await _put(store, 'TV/药屋', '[LoliHouse] Kusuriya no Hitorigoto - NCOP [WebRip 1080p].mkv', subjectId: 1);
        await _put(store, 'TV/药屋', _ep(14), subjectId: 1, missing: true);
        await _put(store, 'X', _ep(5), subjectId: 7, seriesTitle: '别的番', episodeId: 705);
      });
      addTearDown(() => tester.runAsync(() async {
            await store.database.close();
            await tmp.delete(recursive: true);
          }));
      // 别名（资料库里的）测试里没有，替查询补上。
      await pump(tester, other: (id, names) => store.otherFilesOfSubject(id, [...names, 'Kusuriya no Hitorigoto']));
      await _settle(tester);
      expect(find.text('2'), findsWidgets);
      await open(tester);
      expect(find.text(_ep(13)), findsOneWidget);
      expect(find.text(_ep(14)), findsNothing);
      expect(find.textContaining('NCOP'), findsNothing);
      expect(find.text(_ep(5)), findsOneWidget);
      expect(find.text('X · 别的番'), findsOneWidget);
    });

    testWidgets('点「指定」打开单个文件指定对话框、条目预选这部番；指定完这一行消失、出现在剧集里', (tester) async {
      final correction = _FakeCorrection();
      var assigned = false;
      correction.onAssign = () async => assigned = true;
      await pump(
        tester,
        files: (_) async => [
          _subjectFile('TV/1.mkv', episodeId: 101, number: 1),
          if (assigned) _subjectFile('杂/3.mkv', episodeId: 103, number: 3),
        ],
        other: (_, __) async => assigned ? MoOtherFiles.empty : MoOtherFiles(maybe: [_other('杂/3.mkv')], maybeTotal: 1),
        correction: correction,
      );
      expect(find.byKey(const ValueKey('mo-series-ep-3')), findsOneWidget);
      expect(find.byTooltip('播放 第 3 集'), findsNothing);
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('mo-series-other-assign-杂/3.mkv')));
      await _settle(tester);
      expect(correction.calls, ['target:杂/3.mkv:1']);
      expect(find.text('指定番剧'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-correction-candidate-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-correction-save')));
      await _settle(tester);
      expect(correction.calls.last, 'assign:杂/3.mkv:1');
      expect(find.text('指定番剧'), findsNothing);
      expect(find.byKey(const ValueKey('mo-series-other')), findsNothing, reason: '没有别的文件了，整节不出现');
      expect(find.byTooltip('播放 第 3 集'), findsOneWidget, reason: '出现在剧集里');
    });

    testWidgets('库有变化时跟着刷新', (tester) async {
      final changes = ChangeNotifier();
      var calls = 0;
      var list = MoOtherFiles.empty;
      await pump(tester, changes: changes, other: (_, __) async {
        calls++;
        return list;
      });
      expect(find.byKey(const ValueKey('mo-series-other')), findsNothing);
      list = MoOtherFiles(unmatched: [_other('A/1.mkv')], unmatchedTotal: 1);
      changes.notifyListeners();
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);
      expect(calls, 2);
      expect(find.byKey(const ValueKey('mo-series-other')), findsOneWidget);
      expect(episodeCalls, 1, reason: '库变了只重读文件，不再去取剧集');
    });
  });
}
