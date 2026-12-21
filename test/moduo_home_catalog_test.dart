import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/theme/mo_colors.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 首页上的番剧目录——每日放送、分类浏览的入口、搜索结果；联网开关没开时首页一个请求都不发。
/// 假的 Bangumi（MockClient），不联网。

Map<String, Object?> _subject(int id, {int? rank}) => {
      'id': id,
      'name': 'Original $id',
      'name_cn': '番剧 $id',
      'date': '2026-10-04',
      'platform': 'TV',
      'rating': {'rank': rank ?? 0, 'total': 1204, 'score': 7.8},
      'eps': 12,
    };

class _Bgm {
  final requests = <http.Request>[];
  bool down = false;
  late final client = MockClient((r) async {
    requests.add(r);
    if (down) throw const SocketException('down');
    final p = r.url.path;
    if (p == '/calendar') {
      return http.Response.bytes(
          utf8.encode(jsonEncode([
            for (var d = 1; d <= 7; d++)
              {
                'weekday': {'id': d},
                'items': [
                  for (var k = 0; k < d; k++)
                    {
                      'id': d * 100 + k,
                      'name': 'Cal $d-$k',
                      'name_cn': '日历 $d-$k',
                      'air_date': '2026-10-0$d',
                      'air_weekday': d,
                      'rating': {'total': 10, 'score': 7.0 + k / 10},
                      'rank': k == 0 ? null : 500 - k,
                    },
                ],
              },
          ])),
          200);
    }
    if (p == '/v0/search/subjects') {
      final kw = (jsonDecode(r.body) as Map)['keyword'] as String;
      final data = kw == 'qwerty' ? [] : [_subject(9001, rank: 3), _subject(9002)];
      return http.Response.bytes(utf8.encode(jsonEncode({'total': data.length, 'data': data})), 200);
    }
    return http.Response('', 404);
  });
}

class _Subs extends MoSubscriptions {
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => const [];
}

void main() {
  late _Bgm bgm;
  late MoDiscoverSettings settings;
  final now = DateTime(2026, 11, 12, 20); // 周四
  final posters = MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false);

  MoDiscover discover({DateTime? at}) => MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(httpClient: bgm.client, version: '0.1', enabled: () => false, discoverEnabled: () => settings.enabled, delay: (_) async {}),
          MoMemoryBangumiCache(),
          clock: () => at ?? now,
        ),
        libraryCounts: () async => const {},
        subs: _Subs(),
        settings: settings,
        clock: () => at ?? now,
        mikanKnown: () async => {9001},
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // 这些用例按 Bangumi 官方来源写；没选过来源时默认是摩多服务，另有用例（moduo_net_test）。
    MoNet.instance.bgmSource = MoBgmSource.official;
    bgm = _Bgm();
    settings = MoDiscoverSettings();
  });

  Future<void> pump(WidgetTester tester, Widget child, {double width = 1440}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets('联网开关关着：首页只有「开启」那张卡片，一个请求都不发；点了「开启」才取每日放送', (tester) async {
    SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
    await settings.load();
    expect(settings.enabled, isFalse);
    final d = discover();
    final nav = MoNav();
    addTearDown(nav.dispose);
    await pump(
      tester,
      MoNavScope(
        nav: nav,
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) {
            final parts = moHomeCatalogParts(settings: settings, discover: d, posters: posters, nav: nav, libraryEmpty: true);
            return MoHomeView(
              data: const MoHomeData(libraryEmpty: true),
              loading: false,
              onPlay: (_) {},
              onAddSource: () {},
              search: parts.search,
              results: parts.results,
              daily: parts.daily,
              browse: parts.browse,
              offCard: parts.offCard,
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('mo-home-off')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-home-search')), findsNothing);
    expect(find.byKey(const ValueKey('mo-home-daily')), findsNothing);
    expect(find.byKey(const ValueKey('mo-home-browse')), findsNothing);
    expect(bgm.requests, isEmpty, reason: '开关关着时首页一个请求都不发');
    await tester.tap(find.byKey(const ValueKey('mo-home-enable')));
    await tester.pumpAndSettle();
    expect(settings.enabled, isTrue);
    expect(bgm.requests.map((r) => r.url.path), ['/calendar'], reason: '进首页时只为每日放送发请求');
    expect(find.byKey(const ValueKey('mo-home-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-home-browse')), findsOneWidget);
  });

  testWidgets('每日放送：七个筛选片带部数，今天默认；在看和想看的排最前，其余按排名、没排名的最后；只排一行，「显示全部」原地展开并记着', (tester) async {
    await settings.setEnabled(true);
    // 周四有 4 部：401、402、403 有排名（499、498、497），400 没有。400 标了在看，排最前。
    final index = MoSeriesIndex(load: () async => [
          MoSeriesEntry(subjectId: 400, name: 'a', collection: MoCollection.doing, fileEpisodes: {1}),
          MoSeriesEntry(subjectId: 401, name: 'b', collection: MoCollection.done, fileEpisodes: {1}),
        ], unrecognized: () async => 0);
    addTearDown(index.dispose);
    await tester.runAsync(() => index.refresh());
    final opened = <int>[];
    // 宽 400：一行放两张。
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          child: SingleChildScrollView(
              child: MoHomeDaily(discover: discover(), posters: posters, seriesIndex: index, onOpen: (i) => opened.add(i.id))),
        ),
      ),
    );
    // 星期按钮只写星期和数量、一样宽；今天那一个不写「今天」，用颜色标。
    expect(find.text('今天 周四'), findsNothing);
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-home-day-4'))).marked, isTrue);
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-home-day-3'))).marked, isFalse);
    expect(tester.getSize(find.byKey(const ValueKey('mo-home-day-4'))).width, tester.getSize(find.byKey(const ValueKey('mo-home-day-1'))).width);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-home-day-1')), matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-home-day-4')), matching: find.text('4')), findsOneWidget);
    // 颜色（11-首页）：今天那一片只有星期两个字青色，部数照别的片；选中又是今天时反色底上用 accent.textOnInverse。
    const c = MoColors.dark;
    Color colorOf(int w, String text) =>
        tester.widget<Text>(find.descendant(of: find.byKey(ValueKey('mo-home-day-$w')), matching: find.text(text))).style!.color!;
    expect(colorOf(4, '周四'), c.accentTextOnInverse, reason: '默认选中今天');
    expect(colorOf(4, '4'), c.textInverse.withValues(alpha: 0.7), reason: '部数照选中的样子');
    expect(colorOf(1, '周一'), c.textSecondary);
    expect(colorOf(1, '1'), c.textTertiary);
    expect(find.byTooltip('今天'), findsOneWidget, reason: '只有今天那一片有悬停提示');
    final sem = tester.ensureSemantics();
    await tester.pump();
    expect(find.bySemanticsLabel('周四，今天，4 部'), findsOneWidget);
    expect(find.bySemanticsLabel('周一，1 部'), findsOneWidget);
    sem.dispose();
    expect(find.byType(MoDiscoverCard), findsNWidgets(2), reason: '只排一行');
    expect(find.byKey(const ValueKey('mo-disc-card-400')), findsOneWidget, reason: '在看的排最前，哪怕没有排名');
    expect(find.byKey(const ValueKey('mo-disc-card-403')), findsOneWidget, reason: '其余按排名');
    expect(find.text('今天共 4 部'), findsOneWidget);
    expect(find.text('显示全部'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-home-daily-more')));
    await tester.pumpAndSettle();
    final xs = [for (final id in [400, 403, 402, 401]) tester.getTopLeft(find.byKey(ValueKey('mo-disc-card-$id')))];
    expect(xs.map((o) => o.dy * 10000 + o.dx).toList(), orderedEquals([...xs.map((o) => o.dy * 10000 + o.dx)]..sort()));
    expect(find.text('收起'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool(MoHomeDaily.expandedKey), isTrue);
    await tester.tap(find.byKey(const ValueKey('mo-disc-card-402')));
    expect(opened, [402]);
    // 换一天：「周一共 1 部」，一行放得下，没有「显示全部」。
    await tester.tap(find.byKey(const ValueKey('mo-home-day-1')));
    await tester.pumpAndSettle();
    expect(find.text('周一共 1 部'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-home-daily-more')), findsNothing);
    expect(colorOf(4, '周四'), c.accentText, reason: '没选中的今天：青字，不加底');
    expect(colorOf(4, '4'), c.textTertiary);
    expect(colorOf(1, '周一'), c.textInverse);
  });

  testWidgets('每日放送的「今天」和媒体库今日放送一样：零点到 5 点还算前一天', (tester) async {
    await settings.setEnabled(true);
    final index = MoSeriesIndex(load: () async => const [], unrecognized: () async => 0);
    addTearDown(index.dispose);
    await pump(
      tester,
      SingleChildScrollView(
          child: MoHomeDaily(discover: discover(at: DateTime(2026, 11, 13, 3)), posters: posters, seriesIndex: index, onOpen: (_) {})),
    );
    // 11 月 13 日周五凌晨 3 点：今天还是周四。
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-home-day-4'))).marked, isTrue);
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-home-day-5'))).marked, isFalse);
    expect(find.bySemanticsLabel(RegExp(r'^周四，今天')), findsOneWidget);
  });

  testWidgets('每日放送连不上：没有存下来的内容时原地换成空状态（重试、网络设置）；有内容时照常显示，上面一条黄色横幅', (tester) async {
    await settings.setEnabled(true);
    bgm.down = true;
    await pump(tester, SingleChildScrollView(child: MoHomeDaily(discover: discover(), posters: posters, onOpen: (_) {})));
    expect(find.byKey(const ValueKey('mo-home-daily-error')), findsOneWidget);
    expect(find.text('连不上 api.bgm.tv'), findsOneWidget);
    expect(find.text('可能需要代理'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-home-day-1')), findsNothing);
    bgm.down = false;
    await tester.tap(find.byKey(const ValueKey('mo-disc-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-card-400')), findsOneWidget);
    bgm.down = true;
    await tester.tap(find.byKey(const ValueKey('mo-disc-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-banner')), findsOneWidget);
    expect(find.text('连不上 api.bgm.tv，可能需要代理'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-card-400')), findsOneWidget, reason: '内容照常');
  });

  testWidgets('分类浏览的入口：季度（本季新番、往前三季、再往前三年）、类型、原作、制作公司、标签五行；点了带着那一项去分类浏览；不联网', (tester) async {
    final went = <MoBrowseRoute>[];
    const studio = MoCredit(id: 37702, name: '若鸿文化', nameCn: '杭州若鸿文化股份有限公司');
    await pump(tester, SingleChildScrollView(child: MoHomeBrowseEntry(now: now, onBrowse: went.add, studios: const [studio, MoCredit(id: 7357, name: 'MAPPA')])));
    for (final t in ['本季新番', '2026 年 7 月', '2026 年 4 月', '2026 年 1 月', '2025 年', '2024 年', '2023 年', 'TV', '剧场版', 'OVA', 'WEB', '原创', '轻小说改', '若鸿文化', 'MAPPA', '历史']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('全部'), findsNothing, reason: '类型那一行没有「全部」');
    expect(find.text('其他'), findsNothing, reason: '原作那一行没有「其他」');
    for (final label in ['季度', '类型', '原作', '制作公司', '标签']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.getSize(find.ancestor(of: find.text('制作公司'), matching: find.byType(SizedBox)).first).width, 64, reason: '灰字那一格宽 64');
    await tester.tap(find.text('本季新番'));
    await tester.tap(find.text('2026 年 7 月'));
    await tester.tap(find.text('2025 年'));
    await tester.tap(find.text('剧场版'));
    await tester.tap(find.text('漫画改'));
    await tester.tap(find.text('若鸿文化'));
    await tester.tap(find.text('治愈'));
    await tester.tap(find.byKey(const ValueKey('mo-home-browse-all')));
    expect(went, const [
      MoBrowseRoute(cats: ['tv', 'web'], year: 2026, quarter: 3),
      MoBrowseRoute(year: 2026, quarter: 2),
      MoBrowseRoute(year: 2025),
      MoBrowseRoute(cats: ['movie']),
      MoBrowseRoute(sourceType: 'manga'),
      MoBrowseRoute(studio: studio),
      MoBrowseRoute(tags: ['治愈']),
      MoBrowseRoute(),
    ]);
    expect(bgm.requests, isEmpty);
  });

  testWidgets('分类浏览的入口：常见制作公司一次都没取到时没有「制作公司」那一行', (tester) async {
    await pump(tester, SingleChildScrollView(child: MoHomeBrowseEntry(now: now, onBrowse: (_) {})));
    expect(find.text('制作公司'), findsNothing);
    expect(find.text('原作'), findsOneWidget);
  });

  testWidgets('搜索结果：一行「「搜索词」 · N 部」，一部一行带评分人数、「蜜柑计划收录」；没结果写出搜索词；没搜成时不写「0 部」', (tester) async {
    await settings.setEnabled(true);
    final opened = <int>[];
    final d = discover();
    await pump(tester, SingleChildScrollView(child: MoHomeSearchResults(query: '番剧', discover: d, posters: posters, onOpen: (i) => opened.add(i.id))));
    expect(find.text('「番剧」 · 2 部'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-row-9001')), findsOneWidget);
    expect(find.text('1,204 人评分'), findsNWidgets(2));
    expect(find.descendant(of: find.byKey(const ValueKey('mo-disc-row-9001')), matching: find.text('蜜柑计划收录')), findsOneWidget);
    expect(find.text('蜜柑计划收录'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-disc-row-9002')));
    expect(opened, [9002]);
    await pump(tester, SingleChildScrollView(child: MoHomeSearchResults(query: 'qwerty', discover: d, posters: posters, onOpen: (_) {})));
    expect(find.text('没有找到「qwerty」'), findsOneWidget);
    expect(find.text('可换成原名或更短的关键词'), findsOneWidget);
    bgm.down = true;
    await pump(tester, SingleChildScrollView(child: MoHomeSearchResults(query: '另一部', discover: d, posters: posters, onOpen: (_) {})));
    expect(find.byKey(const ValueKey('mo-disc-retry')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-disc-search-line'))).data, '「另一部」');
    expect(find.textContaining('0 部'), findsNothing);
  });

  testWidgets('首页的搜索框：占位字写出搜的是哪里；按 Enter 是一个路由；清除键清掉搜索词回到首页（不再记一步）', (tester) async {
    final nav = MoNav();
    addTearDown(nav.dispose);
    await pump(
      tester,
      MoNavScope(
        nav: nav,
        child: ListenableBuilder(
          listenable: nav,
          builder: (context, _) {
            final r = nav.current;
            return SizedBox(width: 440, child: MoHomeSearch(query: r is MoHomeRoute ? r.query : null));
          },
        ),
      ),
    );
    expect(find.text('在 Bangumi 搜索番剧'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('mo-home-search')), '邮局');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(nav.current, const MoRoute.home(query: '邮局'));
    expect(nav.canGoBack, isTrue);
    await tester.tap(find.byKey(const ValueKey('mo-home-search-clear')));
    await tester.pumpAndSettle();
    expect(nav.current, const MoRoute.home());
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    expect(MoDiscoverText.searchHint, '在 Bangumi 搜索番剧');
    expect(moWithName('在', '摩多服务', '搜索番剧'), '在摩多服务搜索番剧', reason: '中文名前后不空格');
    expect(find.byType(MoFilterChip), findsNothing);
  });
}
