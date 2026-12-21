import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_moduo_shape.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_overview.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_library_recent.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart' show MoMiddleRow;
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库概览：今日放送、每日放送页、最近入库页。假的 Bangumi（MockClient），不联网。

MoBgmCatalogItem _cal(int id, int weekday, {int total = 0, int? rank, double? score, int? collects, String? airTime}) =>
    MoBgmCatalogItem(id: id, name: 'C$id', nameCn: '番 $id', airWeekday: weekday, ratingTotal: total, rank: rank, score: score, eps: 12, collects: collects, airTime: airTime);

MoSeriesEntry _entry(int id, String name, int collection) => MoSeriesEntry(subjectId: id, name: name, originalName: 'O$id', collection: collection);

MoBgmEpisode _ep(int id, double n, String airdate) => MoBgmEpisode(id: id, type: 0, sort: n, ep: n, airdate: airdate);

MoRecentFile _file(String rel, DateTime at, {int? subject, double? ep, String? name, MoSourceKind kind = MoSourceKind.local}) {
  final dir = rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
  return MoRecentFile(
    source: MoSourceRef(kind, kind == MoSourceKind.local ? r'D:\Anime' : 'nas'),
    relPath: rel,
    dirPath: dir,
    name: name ?? rel.substring(rel.lastIndexOf('/') + 1),
    playablePath: 'D:\\Anime\\$rel',
    firstSeen: at.millisecondsSinceEpoch,
    subjectId: subject,
    episode: ep,
  );
}

class _Subs extends MoSubscriptions {
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => const [];
}

/// 假的 Bangumi：`/calendar` 每天给几部（周四 8 部）。
class _Bgm {
  final requests = <http.Request>[];
  bool down = false;
  late final client = MockClient((r) async {
    requests.add(r);
    if (down) throw const SocketException('down');
    if (r.url.path == '/calendar') {
      return http.Response.bytes(
          utf8.encode(jsonEncode([
            for (var d = 1; d <= 7; d++)
              {
                'weekday': {'id': d},
                'items': [
                  for (var k = 0; k < (d == 4 ? 8 : d % 3); k++)
                    {
                      'id': d * 100 + k,
                      'name': 'Cal $d-$k',
                      'name_cn': '日历 $d-$k',
                      'air_weekday': d,
                      'rating': {'total': 100 - k, 'score': 7.0},
                    },
                ],
              },
          ])),
          200);
    }
    return http.Response('', 404);
  });
}

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 11, 19, 20); // 周四

  group('放送的数据', () {
    test('排序：在看 → 想看 → 别的番按热度（评分人数多的在前，一样多看排名）', () {
      final days = moAiringDays(
        now: now,
        entries: [_entry(1, '想看的', MoCollection.wish), _entry(2, '在看的', MoCollection.doing), _entry(3, '看过的', MoCollection.done)],
        episodesOf: const {},
        calendar: [
          _cal(1, 4, total: 5),
          _cal(2, 4, total: 1),
          _cal(3, 4, total: 9000),
          _cal(10, 4, total: 300, rank: 50),
          _cal(11, 4, total: 300, rank: 20),
          _cal(12, 4, total: 1000),
          _cal(13, 5, total: 99999),
        ],
        days: 1,
      );
      expect([for (final c in days.single) c.id], [2, 1, 3, 12, 11, 10], reason: '周五的不算；看过的算「别的番」');
      expect([for (final c in days.single) c.follow], [MoCollection.doing, MoCollection.wish, 0, 0, 0, 0], reason: '看过的不出标');
    });

    test('热度先按收藏人数（摩多服务的条目带），没有收藏人数的排在后面、再按评分人数', () {
      final days = moAiringDays(
        now: now,
        entries: const [],
        episodesOf: const {},
        calendar: [
          _cal(10, 4, total: 9000),
          _cal(11, 4, total: 10, collects: 500),
          _cal(12, 4, total: 5, collects: 2000),
          _cal(13, 4, total: 800),
        ],
        days: 1,
      );
      expect([for (final c in days.single) c.id], [12, 11, 10, 13]);
    });

    test('放送时间：按电脑时区换算，一天从本地早上 5 点算起，零点到 5 点写过 24 点', () {
      const cn = Duration(hours: 8), jp = Duration(hours: 9), ny = Duration(hours: -5);
      expect(moLocalAirTime('25:30', cn), (text: '24:30', dayShift: 0));
      expect(moLocalAirTime('23:00', cn), (text: '22:00', dayShift: 0));
      expect(moLocalAirTime('25:30', jp), (text: '25:30', dayShift: 0));
      expect(moLocalAirTime('05:30', cn), (text: '28:30', dayShift: -1), reason: '本地 4:30 还算前一天');
      expect(moLocalAirTime('06:00', ny), (text: '16:00', dayShift: -1), reason: '西边的时区换算以后归前一天那一列');
      expect(moLocalAirTime('01:00', cn), (text: '24:00', dayShift: 0), reason: '写成 01:00 也当是那一天的深夜');
      expect(moLocalAirTime('7pm', cn), isNull);
    });

    test('今日放送那一行的第二行：知道集数「第 7 集 · 时间」；补位番有时间时只留一段「7.2 分 · 时间」，没有评分「12 集 · 时间」', () {
      const cn = Duration(hours: 8);
      expect(moAiringMeta(MoAiringCard(item: _cal(1, 4, airTime: '23:30'), ep: 7), localOffset: cn), '第 7 集 · 22:30');
      expect(moAiringMeta(MoAiringCard(item: _cal(2, 4, score: 7.2, airTime: '25:00')), localOffset: cn), '7.2 分 · 24:00');
      expect(moAiringMeta(MoAiringCard(item: _cal(3, 4, airTime: '25:00')), localOffset: cn), '12 集 · 24:00');
      expect(moAiringMeta(MoAiringCard(item: _cal(4, 4, score: 7.2)), localOffset: cn), '7.2 分 · 12 集', reason: '没有时间照旧');
      expect(moAiringMeta(MoAiringCard(item: _cal(5, 4), ep: 2), localOffset: cn), '第 2 集');
    });

    test('「今天」按本地早上 5 点算；归哪一列按换算以后的本地时间', () {
      final night = DateTime(2026, 11, 20, 3); // 周五凌晨 3 点：还算周四
      expect(moAiringToday(night), DateTime(2026, 11, 19));
      expect(moAiringToday(DateTime(2026, 11, 20, 5)), DateTime(2026, 11, 20));
      final days = moAiringDays(now: night, entries: const [], episodesOf: const {}, calendar: [_cal(1, 4, airTime: '25:30')], localOffset: const Duration(hours: 8));
      expect(days[0].map((c) => c.id), [1], reason: '第一列是周四');
      final west = moAiringDays(
          now: DateTime(2026, 11, 18, 12), entries: const [], episodesOf: const {}, calendar: [_cal(2, 4, airTime: '06:00')], localOffset: const Duration(hours: -5));
      expect(west[0].map((c) => c.id), [2], reason: '周四早上 6 点（日本）在纽约是周三 16:00，归周三那一列');
    });

    test('摩多服务的放送表换成客户端的样子以后，收藏人数和放送时间都在', () {
      final v0 = moModuoToBangumi(const MoBgmCalendarCall(), {
        'items': [
          {
            'weekday': 4,
            'items': [
              {'id': 5, 'name': 'x', 'name_cn': '番 5', 'collects': 1234, 'air_time': '25:30', 'rating_total': 10},
            ],
          },
        ],
      }, null) as List;
      final item = MoBgmCatalogItem.fromJson(((((v0.single as Map)['items'] as List).single) as Map).cast<String, Object?>());
      expect((item.collects, item.airTime, item.airWeekday), (1234, '25:30', 4));
    });

    test('联网开关没开（没有放送表）：只有追的番，不补', () {
      final days = moAiringDays(
        now: now,
        entries: [_entry(1, '在看的', MoCollection.doing), _entry(2, '没标记的', MoCollection.none)],
        episodesOf: {
          1: [_ep(11, 7, '2026-11-19')],
          2: [_ep(21, 3, '2026-11-19')],
        },
        days: 1,
      );
      expect([for (final c in days.single) (c.id, c.ep)], [(1, 7.0)]);
      expect(days.single.single.item.displayName, '在看的', reason: '不在放送表里时用媒体库的名字');
    });

    test('追的番在放送表里但本机没有剧集：照样排在那一天，没有集数；本机有剧集的带集数', () {
      final days = moAiringDays(
        now: now,
        entries: [_entry(1, 'A', MoCollection.doing), _entry(2, 'B', MoCollection.doing)],
        episodesOf: {
          2: [_ep(21, 4, '2026-11-20')],
        },
        calendar: [_cal(1, 5, total: 10), _cal(2, 5, total: 20)],
      );
      expect(days[0], isEmpty);
      expect([for (final c in days[1]) (c.id, c.ep)], [(2, 4.0), (1, null)]);
    });

    test('文字：日期范围跨月、列头', () {
      expect(MoAiringText.range(DateTime(2026, 11, 19), DateTime(2026, 11, 25)), '11 月 19 日 – 25 日');
      expect(MoAiringText.range(DateTime(2026, 11, 29), DateTime(2026, 12, 5)), '11 月 29 日 – 12 月 5 日');
      expect(MoAiringText.todayNote(now), '周四 · 11 月 19 日');
      expect(MoAiringText.dayHead(0, now), '今天 · 周四');
      expect(MoAiringText.dayHead(1, DateTime(2026, 11, 20)), '周五');
    });
  });

  group('最近入库的数据', () {
    test('一部番当天入库的几集合成一张卡；没认出来的按作品文件夹一张；天从新到旧', () {
      final today = DateTime(2026, 11, 19, 10), yesterday = DateTime(2026, 11, 18, 22);
      final cards = moRecentCards([
        _file('A/1.mkv', today, subject: 1, ep: 4),
        _file('A/2.mkv', today.add(const Duration(minutes: 5)), subject: 1, ep: 5),
        _file('B/1.mkv', today.add(const Duration(hours: 1)), subject: 2, ep: 9),
        _file('下载临时/x.mkv', today, kind: MoSourceKind.local),
        _file('下载临时/Season 1/y.mkv', today, kind: MoSourceKind.local),
        _file('A/0.mkv', yesterday, subject: 1, ep: 3),
      ]);
      expect([for (final c in cards) (c.subjectId, c.files.length, c.day.day)], [
        (2, 1, 19),
        (1, 2, 19),
        (null, 2, 19),
        (1, 1, 18),
      ]);
      expect(cards[2].groupDir, '下载临时', reason: '季文件夹并到作品文件夹');
      expect(cards[2].folderName, '下载临时');
      expect(cards[1].first.episode, 4, reason: '播放键播这一批里最早的一集');
    });

    test('集数的写法', () {
      expect(moRecentEpisodes([9]), '第 9 集');
      expect(moRecentEpisodes([5, 4]), '第 4、5 集');
      expect(moRecentEpisodes([for (var i = 1; i <= 12; i++) i.toDouble()]), '第 1–12 集');
      expect(moRecentEpisodes([1, 2, 3, 5, 12.5]), '第 1–3、5、12.5 集');
      expect(moRecentEpisodes([null]), isNull);
    });

    test('播放键放最早那一集：这台自己有就放自己的，不然挑连得上的', () {
      final at = DateTime(2026, 11, 19);
      final peer1 = _file('X/1.mkv', at, subject: 1, ep: 1, kind: MoSourceKind.moduo);
      final peer2 = _file('Y/1.mkv', at, subject: 1, ep: 1, kind: MoSourceKind.moduo);
      final mine = _file('A/1.mkv', at, subject: 1, ep: 1);
      final ep2 = _file('A/2.mkv', at, subject: 1, ep: 2);
      MoRecentCard card(List<MoRecentFile> f) => moRecentCards(f).single;
      expect(card([ep2, peer1, mine]).playable((f) => false).relPath, 'A/1.mkv');
      expect(card([ep2, peer1, peer2]).playable((f) => f.relPath == 'X/1.mkv').relPath, 'Y/1.mkv');
      expect(card([ep2, peer1]).playable((f) => true).relPath, 'X/1.mkv');
    });

    test('字幕组：只有一个时写它；不止一个、或者有文件名里没有的，只写集数', () {
      final at = DateTime(2026, 11, 19);
      MoRecentCard card(List<MoRecentFile> f) => moRecentCards(f).single;
      expect(
          moRecentReleaseGroup(card([
            _file('A/1.mkv', at, subject: 1, ep: 1, name: '[纸鸢字幕社] Title - 01 [1080p].mkv'),
            _file('A/2.mkv', at, subject: 1, ep: 2, name: '[纸鸢字幕社] Title - 02 [1080p].mkv'),
          ])),
          '纸鸢字幕社');
      expect(
          moRecentReleaseGroup(card([
            _file('A/1.mkv', at, subject: 1, ep: 1, name: '[晨星字幕组] Title - 01 [1080p].mkv'),
            _file('A/2.mkv', at, subject: 1, ep: 2, name: '[纸鸢字幕社] Title - 02 [1080p].mkv'),
          ])),
          isNull);
      expect(moRecentReleaseGroup(card([_file('A/1.mkv', at, subject: 1, ep: 1, name: 'Title 01.mkv')])), isNull);
    });

    test('页头：近 30 天的部数（认出来的）和文件数（含没认出来的）；组名', () {
      final s = moRecentSummary([
        _file('A/1.mkv', now, subject: 1),
        _file('A/2.mkv', now, subject: 1),
        _file('B/1.mkv', now, subject: 2),
        _file('C/1.mkv', now),
        _file('D/1.mkv', now.subtract(const Duration(days: 40)), subject: 3),
      ], now);
      expect((s.subjects, s.files), (2, 4));
      expect(MoRecentText.day(DateTime(2026, 11, 19), now), '今天');
      expect(MoRecentText.day(DateTime(2026, 11, 18), now), '昨天');
      expect(MoRecentText.day(DateTime(2026, 11, 17), now), '11 月 17 日 周二');
      expect(MoRecentText.day(DateTime(2025, 11, 17), now), '2025 年 11 月 17 日 周一');
    });

    test('读库：「找不到了」的不列，第一次进库的从新到旧', () async {
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      addTearDown(() => db.db.close());
      Future<void> put(String rel, int firstSeen, {int? missing, int? subject}) => db.db.insert('files', {
            'source_kind': 'local',
            'source_id': r'D:\Anime',
            'rel_path': rel,
            'dir_path': rel.substring(0, rel.lastIndexOf('/')),
            'name': rel.substring(rel.lastIndexOf('/') + 1),
            'locator': 'D:\\Anime\\$rel',
            'first_seen': firstSeen,
            'last_seen': firstSeen,
            'parser_version': 1,
            'missing_since': missing,
            'subject_id': subject,
            'episode_number': subject == null ? null : 3,
          });
      await put('A/1.mkv', 100, subject: 1);
      await put('A/2.mkv', 300, subject: 1);
      await put('B/1.mkv', 200, missing: 250);
      final files = await moRecentFiles(MoLibraryStore(db));
      expect([for (final f in files) f.relPath], ['A/2.mkv', 'A/1.mkv']);
      expect(files.first.episode, 3);
    });
  });

  group('页面', () {
    late _Bgm bgm;
    late MoDiscoverSettings settings;

    late MoMemoryBangumiCache cache;
    MoDiscover discover() => MoDiscover(
          repository: () async => MoBangumiRepository(
            MoBangumiClient(httpClient: bgm.client, version: '0.1', enabled: () => false, discoverEnabled: () => settings.enabled, delay: (_) async {}),
            cache,
            clock: () => now,
          ),
          libraryCounts: () async => const {},
          subs: _Subs(),
          settings: settings,
          clock: () => now,
          mikanKnown: () async => const {},
        );
    final posters = MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false);

    setUp(() {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
      bgm = _Bgm();
      settings = MoDiscoverSettings();
      cache = MoMemoryBangumiCache();
    });

    Future<void> pump(WidgetTester tester, Widget child, {Size size = const Size(1440, 900)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: child)));
      await tester.pumpAndSettle();
    }

    final entries = [
      _entry(1, '在看甲', MoCollection.doing),
      _entry(2, '想看乙', MoCollection.wish),
      MoSeriesEntry(subjectId: 3, name: '库里的', fileEpisodes: {1}, firstSeen: 5),
    ];
    Future<List<MoBgmEpisode>?> eps(int id) async => switch (id) {
          1 => [_ep(11, 7, '2026-11-19')],
          2 => [_ep(21, 3, '2026-11-21')],
          _ => null,
        };

    Widget overview(MoDiscover d) => MoLibraryOverview(
          entries: entries,
          now: now,
          onOpenSeries: (_) {},
          historyOf: () async => const [],
          airing: MoAiringSource(discover: d, episodesOf: eps),
          posters: posters,
        );

    testWidgets('概览·联网开关关着：今日放送只有追的番，一个请求都不发', (tester) async {
      await pump(tester, overview(discover()));
      expect(find.byKey(const ValueKey('mo-air-card-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-air-card-400')), findsNothing);
      expect(bgm.requests, isEmpty);
      expect(find.byKey(const ValueKey('mo-lib-overview-today-more')), findsNothing, reason: '没给回调时不出「更多」');
    });

    testWidgets('概览·开关开着：用今天放送的别的番补满一行，只发一个放送表请求；追的番在前、带标', (tester) async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: true});
      await pump(tester, overview(discover()));
      expect(bgm.requests.map((r) => r.url.path), ['/calendar']);
      final first = tester.getTopLeft(find.byKey(const ValueKey('mo-air-card-1'))).dx;
      final filler = tester.getTopLeft(find.byKey(const ValueKey('mo-air-card-400'))).dx;
      expect(first, lessThan(filler));
      expect(find.descendant(of: find.byKey(const ValueKey('mo-air-card-1')), matching: find.text('在看')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-air-card-400')), matching: find.byKey(const ValueKey('mo-disc-follow'))), findsNothing);
      // 1440 宽、右栏放得下几张就几张，不换行。
      final ys = {for (final e in find.byType(MoAiringCardView).evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy};
      expect(ys, hasLength(1));
    });

    testWidgets('概览·今天没有放送：一行灰字', (tester) async {
      await pump(
          tester,
          MoLibraryOverview(
            entries: entries,
            now: now.add(const Duration(days: 1)),
            onOpenSeries: (_) {},
            historyOf: () async => const [],
            airing: MoAiringSource(discover: discover(), episodesOf: eps),
            posters: posters,
            onMoreAiring: () {},
          ));
      expect(find.text('今天没有放送'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-overview-today-more')), findsOneWidget);
    });

    // 媒体库页（外框外面，路由走页面自己的）：右栏的番剧页换成一行字，看得出开的是哪一部。
    Future<MoLibraryPageState> library(WidgetTester tester, {List<MoSeriesEntry>? list, MoDiscover? d}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final index = MoSeriesIndex(load: () async => list ?? entries, unrecognized: () async => 0);
      addTearDown(index.dispose);
      MoLibraryOverview.debugEpisodesOf = eps;
      addTearDown(() => MoLibraryOverview.debugEpisodesOf = null);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MoLibraryPage(
            index: index,
            discover: d ?? discover(),
            posters: posters,
            clock: () => now,
            banners: const SizedBox(),
            seriesBuilder: (context, entry, id) => Text('series $id', key: ValueKey('shot-series-$id')),
          ),
        ),
      ));
      await tester.runAsync(() => index.refresh());
      await tester.pumpAndSettle();
      return tester.state<MoLibraryPageState>(find.byType(MoLibraryPage));
    }

    List<MoMiddleRow> selectedRows(WidgetTester tester) => [for (final w in tester.widgetList<MoMiddleRow>(find.byType(MoMiddleRow))) if (w.selected) w];

    testWidgets('「更多」进去的那一页是首页的每日放送（同一个组件）：星期按钮、那一天的番；只用那一个放送表请求', (tester) async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: true});
      final page = await library(tester);
      expect(bgm.requests.map((r) => r.url.path), ['/calendar']);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(page.route, const MoLibraryRoute(view: MoLibView.airing));
      expect(find.byKey(const ValueKey('mo-home-daily')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-home-day-4')), findsOneWidget, reason: '上面一排星期的按钮');
      expect(find.byKey(const ValueKey('mo-disc-card-400')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-air-head-0')), findsNothing, reason: '七列日历没有了');
      expect(bgm.requests.map((r) => r.url.path), ['/calendar'], reason: '和概览、首页同一份缓存');
      // 这一页列出那一天全部的番，没有「显示全部」（周四 8 部，一行放不下）。
      for (var k = 0; k < 8; k++) {
        expect(find.byKey(ValueKey('mo-disc-card-${400 + k}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('mo-home-daily-more')), findsNothing);
      expect(find.byKey(const ValueKey('mo-home-daily-total')), findsNothing);
      expect(find.byKey(const ValueKey('mo-disc-updated')), findsOneWidget, reason: '页头右边来源和刷新');
      // 往下滚，星期片那一排留在顶上。
      tester.view.physicalSize = const Size(1440, 520);
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byKey(const ValueKey('mo-home-day-1'))).dy;
      await tester.drag(find.byKey(const ValueKey('mo-air-page')), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-home-day-1'))).dy, lessThan(top));
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-home-day-1'))).dy, greaterThanOrEqualTo(0));
      expect(find.byKey(const ValueKey('mo-lib-back-overview')).hitTestable(), findsNothing, reason: '页头滚上去了');
      await tester.drag(find.byKey(const ValueKey('mo-air-page')), const Offset(0, 600));
      await tester.pumpAndSettle();
      // 那一天没有：一行灰字。
      await tester.tap(find.byKey(const ValueKey('mo-home-day-3')));
      await tester.pumpAndSettle();
      expect(find.text('周三没有放送'), findsOneWidget);
      // 离开再回来回到今天。
      await tester.tap(find.byKey(const ValueKey('mo-lib-back-overview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-home-day-4'))).selected, isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-lib-back-overview')));
      await tester.pumpAndSettle();
      expect(page.route, const MoLibraryRoute());
    });

    testWidgets('「更多」进去的那一页·开关没开：不出「开启」卡片，只列在看和想看的番，星期片的数也只算这些；不发请求', (tester) async {
      await library(tester);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-home-off')), findsNothing);
      expect(find.text('开启'), findsNothing);
      expect(find.byKey(const ValueKey('mo-air-note')), findsOneWidget, reason: '页头灰字「在看和想看的番」');
      expect(find.byKey(const ValueKey('mo-disc-updated')), findsNothing);
      expect(find.byKey(const ValueKey('mo-disc-refresh')), findsNothing);
      expect(find.byKey(const ValueKey('mo-disc-card-1')), findsOneWidget, reason: '周四放第 7 集的在看甲');
      expect(find.descendant(of: find.byKey(const ValueKey('mo-disc-card-1')), matching: find.text('第 7 集')), findsOneWidget,
          reason: '第二行照概览的今日放送写集数，不空着');
      expect(find.descendant(of: find.byKey(const ValueKey('mo-home-day-4')), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-home-day-6')), matching: find.text('1')), findsOneWidget, reason: '周六的想看乙');
      expect(find.descendant(of: find.byKey(const ValueKey('mo-home-day-1')), matching: find.text('0')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-home-day-6')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-disc-card-2')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-disc-card-2')), matching: find.text('第 3 集')), findsOneWidget);
      expect(bgm.requests, isEmpty);
    });

    testWidgets('「更多」进去的那一页·开关没开、一周都没有：星期片照留，空状态没有按钮', (tester) async {
      await library(tester, list: [entries[2]]);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-air-week-empty')), findsOneWidget);
      expect(find.text('这一周没有要放送的番'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-home-day-4')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-air-week-empty')), matching: find.byType(MoButton)), findsNothing);
      expect(bgm.requests, isEmpty);
    });

    testWidgets('从媒体库右栏点开中栏里没有的番：番剧页照旧在右栏，中栏一项都不高亮（「概览」也不）；后退回到每日放送页', (tester) async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: true});
      final page = await library(tester);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-disc-card-401')));
      await tester.pumpAndSettle();
      expect(page.route.subjectId, 401);
      expect(page.route.item?.displayName, '日历 4-1', reason: '番名跟着带过去，资料取到以前就有名字');
      expect(find.byKey(const ValueKey('shot-series-401')), findsOneWidget, reason: '在媒体库右栏，不是全宽的番剧页');
      expect(find.byKey(const ValueKey('mo-lib-overview')), findsOneWidget, reason: '中栏照旧在');
      expect(selectedRows(tester), isEmpty);
    });

    testWidgets('点开的番在中栏列表里：高亮它；所在的组收着时展开、滚到看得见', (tester) async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: true});
      final page = await library(tester, list: [
        ...entries,
        for (var i = 0; i < 40; i++) MoSeriesEntry(subjectId: 900 + i, name: '没标记 $i', fileEpisodes: {1}),
        MoSeriesEntry(subjectId: 400, name: '日历 4-0', collection: MoCollection.done, fileEpisodes: {1}),
      ]);
      expect(find.byKey(const ValueKey('mo-lib-row-400')), findsNothing, reason: '「看过」默认收着');
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-disc-card-400')));
      await tester.pumpAndSettle();
      expect(page.route.subjectId, 400);
      final row = find.byKey(const ValueKey('mo-lib-row-400'));
      expect(row, findsOneWidget);
      expect(tester.widget<MoMiddleRow>(row).selected, isTrue);
      expect(selectedRows(tester), hasLength(1));
      expect(tester.getRect(row).bottom, lessThanOrEqualTo(900), reason: '滚到看得见');
      expect(tester.getRect(row).top, greaterThanOrEqualTo(0));
    });

    List<MoRecentFile> many() => [
          for (var i = 0; i < 70; i++) _file('S$i/1.mkv', now.subtract(Duration(hours: i * 3)), subject: 100 + i, ep: 1),
          _file('下载临时/a.mkv', now),
          _file('下载临时/b.mkv', now),
        ];

    Widget recent(List<MoRecentFile> files, {ValueChanged<String>? onFolder, VoidCallback? onAdd}) => MoLibraryRecentPage(
          entries: const [],
          index: MoSeriesIndex(load: () async => const [], unrecognized: () async => 0),
          now: now,
          files: () async => files,
          onOpenSeries: (_) {},
          onOpenFolder: onFolder ?? (_) {},
          onBack: () {},
          onAddSource: onAdd ?? () {},
        );

    testWidgets('最近入库页：按天分组，一次 50 张，滚到底接着加载；没认出来的文件夹一张卡，悬停出「指定」', (tester) async {
      String? folder;
      await pump(tester, recent(many(), onFolder: (k) => folder = k));
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('近 30 天入库 70 部 · 72 个文件'), findsOneWidget);
      final unrec = find.byKey(ValueKey('mo-recent-card-${const MoSourceRef(MoSourceKind.local, r'D:\Anime').key}|下载临时@2026-11-19'));
      expect(unrec, findsOneWidget);
      expect(find.descendant(of: unrec, matching: find.text('2 个文件 · 本机')), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      // 悬停高亮只在鼠标的高亮模式下出（测试平台默认是触屏）。
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await mouse.addPointer(location: const Offset(700, 800));
      await tester.pump();
      await mouse.moveTo(tester.getCenter(unrec));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.descendant(of: unrec, matching: find.text('指定')), findsOneWidget);
      await tester.tapAt(tester.getTopLeft(unrec) + const Offset(10, 60));
      await tester.pumpAndSettle();
      expect(folder, '${const MoSourceRef(MoSourceKind.local, r'D:\Anime').key}|下载临时');
      // 一次 50 张：滚到底接着加载，最后一张出来。
      expect(find.byKey(const ValueKey('mo-recent-card-169@2026-11-11')), findsNothing);
      for (var i = 0; i < 10; i++) {
        await tester.drag(find.byKey(const ValueKey('mo-recent-page')), const Offset(0, -4000));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('mo-recent-card-169@2026-11-11')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-recent-loading')), findsNothing);
    });

    testWidgets('最近入库页·还没有入库：空状态和「添加来源」', (tester) async {
      var added = 0;
      await pump(tester, recent(const [], onAdd: () => added++));
      expect(find.text('还没有入库的番剧'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-recent-add')));
      expect(added, 1);
    });

    testWidgets('媒体库页：概览的「更多」进每日放送页、最近入库页，中栏「概览」照旧选中；「← 概览」回去', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final index = MoSeriesIndex(load: () async => entries, unrecognized: () async => 0);
      addTearDown(index.dispose);
      MoLibraryRecentPage.debugFiles = () async => many();
      addTearDown(() => MoLibraryRecentPage.debugFiles = null);
      MoLibraryOverview.debugEpisodesOf = eps;
      addTearDown(() => MoLibraryOverview.debugEpisodesOf = null);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: MoLibraryPage(index: index, discover: discover(), posters: posters, clock: () => now, banners: const SizedBox())),
      ));
      await tester.runAsync(() => index.refresh());
      await tester.pumpAndSettle();
      final page = tester.state<MoLibraryPageState>(find.byType(MoLibraryPage));
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(page.route, const MoLibraryRoute(view: MoLibView.airing));
      expect(find.byKey(const ValueKey('mo-air-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-overview')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-lib-back-overview')));
      await tester.pumpAndSettle();
      expect(page.route, const MoLibraryRoute());
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-recent-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-recent-page')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview')));
      await tester.pumpAndSettle();
      expect(page.route.view, isNull);
      expect(bgm.requests, isEmpty, reason: '开关关着时这三处一个请求都不发');
    });
    testWidgets('媒体库页·开关开着：概览取一次放送表，进每日放送页不再请求（同一份缓存，6 小时内）', (tester) async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: true});
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final index = MoSeriesIndex(load: () async => entries, unrecognized: () async => 0);
      addTearDown(index.dispose);
      MoLibraryOverview.debugEpisodesOf = eps;
      addTearDown(() => MoLibraryOverview.debugEpisodesOf = null);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: MoLibraryPage(index: index, discover: discover(), posters: posters, clock: () => now, banners: const SizedBox())),
      ));
      await tester.runAsync(() => index.refresh());
      await tester.pumpAndSettle();
      expect(bgm.requests.map((r) => r.url.path), ['/calendar']);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview-today-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-disc-card-400')), findsOneWidget);
      expect(bgm.requests.map((r) => r.url.path), ['/calendar'], reason: '每日放送页用同一份缓存');
    });
  });
}
