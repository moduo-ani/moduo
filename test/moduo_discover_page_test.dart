import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 找番页。假的 Bangumi（MockClient），不联网。

Map<String, Object?> _subject(int id, {int? rank, double score = 7.8, String date = '2026-10-04', bool nsfw = false}) => {
      'id': id,
      if (nsfw) 'nsfw': true,
      'name': 'Original $id',
      'name_cn': '番剧 $id',
      'date': date,
      'platform': 'TV',
      'images': {'common': 'https://lain.bgm.tv/c/$id.jpg', 'large': 'https://lain.bgm.tv/l/$id.jpg'},
      'rating': {'rank': rank ?? 0, 'total': 1204, 'score': score},
      'tags': [
        {'name': '2026年10月', 'count': 30},
        {'name': '原创', 'count': 20},
        {'name': '日常', 'count': 10},
      ],
      'eps': 12,
      'summary': '简介 $id',
    };

class _Bgm {
  final requests = <http.Request>[];
  bool down = false;

  /// 条目详情里带 nsfw 的条目。
  final adult = <int>{};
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
                      'images': {'common': 'https://lain.bgm.tv/c/$d$k.jpg'},
                    },
                ],
              },
          ])),
          200);
    }
    if (p == '/v0/subjects') {
      final m = r.url.queryParameters['month'];
      final offset = int.parse(r.url.queryParameters['offset'] ?? '0');
      final base = m == null ? 7000 : int.parse(m) * 100;
      final total = m == null ? 60 : 3;
      final count = (total - offset).clamp(0, 50);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'total': total,
            'data': [for (var k = 0; k < count; k++) _subject(base + offset + k, rank: offset + k + 1)],
          })),
          200);
    }
    if (p == '/v0/search/subjects') {
      final kw = (jsonDecode(r.body) as Map)['keyword'] as String;
      final data = kw == 'qwerty' ? [] : [_subject(9001, rank: 3), _subject(9002)];
      return http.Response.bytes(utf8.encode(jsonEncode({'total': data.length, 'data': data})), 200);
    }
    // 按制作公司浏览（来源是 Bangumi 官方）：列这家公司参与的动画。
    if (p == '/v0/persons/921') return http.Response.bytes(utf8.encode(jsonEncode({'id': 921, 'name': '白砂动画', 'type': 2, 'career': []})), 200);
    if (p == '/v0/persons/921/characters') return http.Response('[]', 200);
    if (p == '/v0/persons/921/subjects') {
      Map<String, Object?> s(int id, String date, String platform) =>
          {'id': id, 'type': 2, 'staff': '动画制作', 'name': 'S$id', 'name_cn': '作品$id', 'image': '', 'platform': platform, 'date': date, 'eps': 12};
      return http.Response.bytes(
          utf8.encode(jsonEncode([s(11, '2024-04-06', 'TV'), s(12, '2026-10-04', 'TV'), s(13, '2025-08-01', '剧场版'), {...s(14, '2023-01-01', 'TV'), 'type': 1}])),
          200);
    }
    final m = RegExp(r'^/v0/subjects/(\d+)$').firstMatch(p);
    if (m != null) {
      final id = int.parse(m[1]!);
      return http.Response.bytes(utf8.encode(jsonEncode(_subject(id, rank: 312, nsfw: adult.contains(id)))), 200);
    }
    return http.Response('', 404);
  });
}

class _Subs extends MoSubscriptions {
  _Subs(this._list);
  final List<MoSubscription> _list;
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => _list;
}

MoSubscription _sub(int subjectId, {String id = 'r1'}) {
  final now = DateTime(2026, 11, 14);
  return MoSubscription(
    follow: MoFollow(id: 'f', subjectId: subjectId, title: 'x', createdAt: now, updatedAt: now),
    rule: MoRule(id: id, followId: 'f', groups: const ['晨星字幕组'], resolutions: const ['1080p'], createdAt: now, updatedAt: now),
  );
}

void main() {
  late _Bgm bgm;
  late MoMemoryBangumiCache cache;
  late MoDiscoverSettings settings;
  final now = DateTime(2026, 11, 12, 20); // 周四

  MoDiscover discover({Map<int, int> library = const {}, List<MoSubscription> subs = const []}) => MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(
              httpClient: bgm.client, version: '0.1', enabled: () => false, discoverEnabled: () => settings.enabled, delay: (_) async {}),
          cache,
          clock: () => now,
        ),
        libraryCounts: () async => library,
        subs: _Subs(subs),
        settings: settings,
        clock: () => now,
        mikanKnown: () async => {9001},
      );

  final openedSubs = <String>[];
  final posters = MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false);

  Future<void> pump(WidgetTester tester, MoDiscover d, {String? opened, MoSeriesIndex? index}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
          body: MoDiscoverPage(
              discover: d, posters: posters, onOpenSubscription: openedSubs.add, versions: _NoVersions(), seriesIndex: index)),
    ));
    await tester.pumpAndSettle();
  }

  /// 照外框的样子：这一页跟着 [MoNav] 的路由走，搜索框登记给 `Ctrl F`。
  Future<(MoNav, ValueNotifier<FocusNode?>)> pumpRouted(WidgetTester tester, MoDiscover d, {MoRoute initial = const MoRoute.browse()}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = MoNav(initial: initial);
    addTearDown(nav.dispose);
    final search = ValueNotifier<FocusNode?>(null);
    addTearDown(search.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: MoNavScope(
          nav: nav,
          child: MoPageSearchScope(
            search: search,
            child: ListenableBuilder(
              listenable: nav,
              builder: (context, _) => MoDiscoverPage(
                discover: d,
                posters: posters,
                versions: _NoVersions(),
                controlled: true,
                route: nav.current.page == AppPageIds.discover ? nav.current : null,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (nav, search);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // 这些用例按 Bangumi 官方来源写；没选过来源时默认是摩多服务，另有用例（moduo_net_test）。
    MoNet.instance.bgmSource = MoBgmSource.official;
    bgm = _Bgm();
    cache = MoMemoryBangumiCache();
    settings = MoDiscoverSettings();
    // 番剧页读本机文件用片库的库（读到文件列表才写「本机没有文件」）：测试里没有真的库，给一个空的
    MoLibraryStore.debugSetInstance(_EmptyLibraryStore());
  });
  tearDown(() => MoLibraryStore.debugSetInstance(null));

  testWidgets('关着：只有标题和说明，不发请求；点「开启」后取分类浏览（全部类型、全部年份，一次请求）', (tester) async {
    SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
    await settings.load();
    await pump(tester, discover());
    expect(find.text('分类浏览'), findsOneWidget);
    expect(find.text('找番需要连接 Bangumi'), findsOneWidget);
    expect(find.text('只发送筛选条件和搜索词'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-search')), findsNothing);
    expect(bgm.requests, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mo-disc-enable')));
    await tester.pumpAndSettle();
    expect(settings.enabled, isTrue);
    expect(bgm.requests.map((r) => r.url.path), ['/v0/subjects']);
    final q = bgm.requests.single.url.queryParameters;
    expect((q['cat'], q['year'], q['month']), (null, null, null));
    expect(find.byKey(const ValueKey('mo-disc-card-7000')), findsOneWidget);
    // 原来的三个页签没有了。
    expect(find.byKey(const ValueKey('mo-disc-tab-daily')), findsNothing);
    expect(find.byKey(const ValueKey('mo-disc-tab-season')), findsNothing);
  });

  testWidgets('分类浏览：类型可以多选，「全部」和另外四个互斥；「再显示 50 部」接在后面；搜索框写出搜的是哪里', (tester) async {
    await settings.setEnabled(true);
    await pump(tester, discover());
    bool selected(String cat) => tester.widget<MoFilterChip>(find.byKey(ValueKey('mo-disc-cat-$cat'))).selected;
    expect(selected('all'), isTrue);
    expect(find.text('在 Bangumi 搜索番剧'), findsOneWidget);
    expect(find.text('60 部'), findsOneWidget);
    expect(find.text('已显示 50 / 60 部'), findsOneWidget);
    expect(find.text('7.8 分 · 2026 年 10 月'), findsWidgets);
    await tester.ensureVisible(find.byKey(const ValueKey('mo-disc-more')));
    await tester.tap(find.byKey(const ValueKey('mo-disc-more')));
    await tester.pumpAndSettle();
    expect(find.text('已显示 60 / 60 部'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-more')), findsNothing);
    // 点 TV：「全部」松开。
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-tv')));
    await tester.pumpAndSettle();
    expect((selected('all'), selected('tv')), (false, true));
    expect(bgm.requests.last.url.queryParameters['cat'], '1');
    // 再点 WEB：两个都选着，每个类型各取一次。
    final before = bgm.requests.length;
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-web')));
    await tester.pumpAndSettle();
    expect((selected('tv'), selected('web')), (true, true));
    // TV 那一页刚取过（有缓存），只多发 WEB 的一次。
    expect([for (final r in bgm.requests.skip(before)) r.url.queryParameters['cat']], ['5']);
    // 四个都松开时回到「全部」。
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-tv')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-web')));
    await tester.pumpAndSettle();
    expect((selected('all'), selected('tv'), selected('web')), (true, false, false));
    // 点「全部」：别的都松开。
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-movie')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-all')));
    await tester.pumpAndSettle();
    expect((selected('all'), selected('movie')), (true, false));
  });

  testWidgets('来源是 Bangumi 官方时按制作公司浏览：列这家公司参与的动画，只能按日期排，原作、标签不能再选；不发浏览请求', (tester) async {
    await settings.setEnabled(true);
    await pumpRouted(tester, discover(), initial: const MoRoute.browse(studio: MoCredit(id: 921, name: '白砂动画'), back: '星屑邮局'));
    expect(bgm.requests.map((r) => r.url.path), isNot(contains('/v0/subjects')));
    expect(bgm.requests.map((r) => r.url.path), contains('/v0/persons/921/subjects'));
    // 按日期排（和别处的「日期」一样从早到晚）；书籍那一条（type 1）不列。
    final cards = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('mo-disc-card-'));
    expect(tester.widgetList(cards).map((w) => (w.key! as ValueKey<String>).value), ['mo-disc-card-11', 'mo-disc-card-13', 'mo-disc-card-12']);
    expect(find.text('3 部'), findsOneWidget);
    final sort = tester.widget<MoSelect<String>>(find.byKey(const ValueKey('mo-disc-sort')));
    expect((sort.value, sort.onChanged), ('date', null));
    expect(tester.widget<MoSelect<String?>>(find.byKey(const ValueKey('mo-disc-source'))).onChanged, isNull);
    expect(tester.widget<MoPressable>(find.byKey(const ValueKey('mo-disc-tags'))).onTap, isNull);
    expect(find.byTooltip('按制作公司筛选时只能按日期'), findsOneWidget);
    expect(find.byTooltip('按制作公司筛选时不能再选原作'), findsOneWidget);
    expect(find.byTooltip('按制作公司筛选时不能再选标签'), findsOneWidget);
    // 类型筛选照样生效（按作品类型过滤参与作品）。
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-movie')));
    await tester.pumpAndSettle();
    expect(tester.widgetList(cards).map((w) => (w.key! as ValueKey<String>).value), ['mo-disc-card-13']);
  });

  testWidgets('番剧页盖在分类浏览上时点制作公司：新的分类浏览路由照常换筛选，不当成「退回来」', (tester) async {
    await settings.setEnabled(true);
    final (nav, _) = await pumpRouted(tester, discover());
    expect(find.text('60 部'), findsOneWidget);
    nav.go(const MoRoute.subject(MoBgmCatalogItem(id: 7001, name: 'S7001', nameCn: '作品7001'), back: '分类浏览'));
    await tester.pumpAndSettle();
    nav.go(const MoRoute.browse(studio: MoCredit(id: 921, name: '白砂动画'), back: '作品7001'));
    await tester.pumpAndSettle();
    expect(bgm.requests.map((r) => r.url.path), contains('/v0/persons/921/subjects'));
    expect(find.text('3 部'), findsOneWidget);
    expect(tester.widget<MoSelect<String?>>(find.byKey(const ValueKey('mo-disc-studio'))).value, '#921');
    // 退回番剧页、再退回最早那个分类浏览：换回那时的筛选。
    nav.back();
    await tester.pumpAndSettle();
    nav.back();
    await tester.pumpAndSettle();
    expect(find.text('60 部'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-studio')), findsNothing, reason: '官方来源没存下常见名单、也没带公司时不出这个下拉');
  });

  testWidgets('首页带着「本季新番」进来：今年这个季度、TV 和 WEB，季里三个月 × 两个类型（请求数和原来的本季新番一样）', (tester) async {
    await settings.setEnabled(true);
    await pumpRouted(tester, discover(), initial: const MoRoute.browse(cats: ['tv', 'web'], year: 2026, quarter: 3));
    final reqs = [for (final r in bgm.requests) if (r.url.path == '/v0/subjects') r.url.queryParameters];
    expect(reqs, hasLength(6));
    expect({for (final q in reqs) '${q['month']}/${q['cat']}'}, {'10/1', '10/5', '11/1', '11/5', '12/1', '12/5'});
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-disc-cat-tv'))).selected, isTrue);
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-disc-cat-web'))).selected, isTrue);
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-disc-cat-all'))).selected, isFalse);
    expect(find.byKey(const ValueKey('mo-disc-card-1000')), findsOneWidget);
  });

  testWidgets('连不上：没有存下来的内容时原地写「连不上」加「重试」；有内容时照常显示并出横幅', (tester) async {
    await settings.setEnabled(true);
    bgm.down = true;
    await pump(tester, discover());
    expect(find.text('连不上 api.bgm.tv'), findsOneWidget);
    expect(find.text('可能需要代理'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-retry')), findsOneWidget);
    bgm.down = false;
    await tester.tap(find.byKey(const ValueKey('mo-disc-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-card-7000')), findsOneWidget);
    bgm.down = true;
    await tester.tap(find.byKey(const ValueKey('mo-disc-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-banner')), findsOneWidget);
    expect(find.text('连不上 api.bgm.tv，可能需要代理'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-card-7000')), findsOneWidget);
  });

  testWidgets('番剧详情页：资料行、标签去掉年月、简介；本机没有文件已订阅时「查看订阅」；「← 分类浏览」回去筛选还在', (tester) async {
    await settings.setEnabled(true);
    await pump(tester, discover(library: {7001: 8}, subs: [_sub(7001)]));
    await tester.tap(find.byKey(const ValueKey('mo-disc-cat-tv')));
    await tester.pumpAndSettle();
    final requests = bgm.requests.length;
    await tester.tap(find.byKey(const ValueKey('mo-disc-card-7001')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-subject-title')), findsOneWidget);
    expect(find.text('2026 年 10 月'), findsOneWidget);
    expect(find.text('TV · 12 集'), findsOneWidget);
    expect(find.text('Bangumi 7.8'), findsOneWidget);
    expect(find.text('原创'), findsOneWidget);
    expect(find.text('2026年10月'), findsNothing);
    expect(find.text('简介 7001'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-record')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-disc-view-sub')), findsOneWidget);
    expect(find.text('已订阅，等字幕组更新'), findsOneWidget);
    expect(tester.widget<MoSeriesPage>(find.byType(MoSeriesPage)).backLabel, '分类浏览');
    await tester.tap(find.byKey(const ValueKey('mo-disc-crumb')));
    await tester.pumpAndSettle();
    expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-disc-cat-tv'))).selected, isTrue);
    expect(find.byKey(const ValueKey('mo-disc-card-7001')), findsOneWidget);
    expect(bgm.requests.where((r) => r.url.path == '/v0/subjects').length, lessThanOrEqualTo(requests), reason: '回来不重取列表');
  });

  testWidgets('番剧页最下面一行署名（「Bangumi 番组计划」指向条目页，许可证一个链接，去掉「原条目」）；成人向条目：标签最前面「成人向」，开关关着时不显示海报', (tester) async {
    await settings.setEnabled(true);
    bgm.adult.add(7002);
    await pump(tester, discover());
    await tester.tap(find.byKey(const ValueKey('mo-disc-card-7002')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-subject-adult')), findsOneWidget);
    final posters = tester.widgetList<MoDiscoverPoster>(
        find.descendant(of: find.byKey(const ValueKey('mo-disc-subject-page-7002')), matching: find.byType(MoDiscoverPoster)));
    expect(posters.every((p) => p.url == null), isTrue, reason: '没有海报的样子');
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mo-disc-credit')), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('资料来自 '), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-disc-credit-entry')), matching: find.text('Bangumi 番组计划')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-disc-credit-license')), matching: find.text('CC BY-SA 3.0')), findsOneWidget);
    expect(find.text('原条目'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-disc-crumb')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-disc-card-7003')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-disc-subject-adult')), findsNothing);
  });

  testWidgets('番剧页：同一部番几条订阅，「查看订阅」切到「片源」页签，订阅一条一行', (tester) async {
    await settings.setEnabled(true);
    openedSubs.clear();
    await pump(tester, discover(subs: [_sub(7001), _sub(7001, id: 'r2')]));
    await tester.tap(find.byKey(const ValueKey('mo-disc-card-7001')));
    await tester.pumpAndSettle();
    expect(find.text('已订阅，等字幕组更新'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-disc-view-sub')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-series-sub-card')), findsOneWidget);
    expect(find.text('订阅设置'), findsNWidgets(2));
    await tester.tap(find.text('订阅设置').last);
    expect(openedSubs, ['r2'], reason: '「订阅设置」去那一条订阅的详情');
  });

  group('找番并进首页，跟着路由走', () {
    testWidgets('分类浏览里点一部番：番剧详情页是一个路由（进历史，「← 分类浏览」）；退回来筛选、列表都还在', (tester) async {
      await settings.load();
      await settings.setEnabled(true);
      final (nav, _) = await pumpRouted(tester, discover());
      expect(find.byKey(const ValueKey('mo-disc-back-home')), findsOneWidget, reason: '最上面「← 首页」');
      expect(find.text('分类浏览'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-disc-cat-tv')));
      await tester.pumpAndSettle();
      final cards = find.byType(MoDiscoverCard);
      expect(cards, findsWidgets);
      final first = tester.widget<MoDiscoverCard>(cards.first).item;
      final requests = bgm.requests.length;
      await tester.tap(cards.first);
      await tester.pumpAndSettle();
      expect(nav.current, MoRoute.subject(first, back: '分类浏览'));
      expect(nav.canGoBack, isTrue);
      expect(find.byType(MoSeriesPage), findsOneWidget);
      expect(tester.widget<MoSeriesPage>(find.byType(MoSeriesPage)).backLabel, '分类浏览');
      await tester.tap(find.byKey(const ValueKey('mo-disc-crumb')));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.browse());
      expect(find.byType(MoSeriesPage), findsNothing);
      expect(tester.widget<MoFilterChip>(find.byKey(const ValueKey('mo-disc-cat-tv'))).selected, isTrue, reason: '筛选还在');
      expect(tester.widget<MoDiscoverCard>(find.byType(MoDiscoverCard).first).item.id, first.id);
      expect(bgm.requests.where((r) => r.url.path == '/v0/subjects').length, lessThanOrEqualTo(requests), reason: '列表没有重取');
      // 「← 首页」：去首页。
      await tester.tap(find.byKey(const ValueKey('mo-disc-back-home')));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.home());
    });

    testWidgets('页头的搜索框和首页同一个：按 Enter 去首页的搜索结果（一个路由）；搜索框登记给 Ctrl F', (tester) async {
      await settings.load();
      await settings.setEnabled(true);
      final (nav, search) = await pumpRouted(tester, discover());
      final field = tester.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('mo-disc-search')), matching: find.byType(EditableText)));
      expect(search.value, same(field.focusNode), reason: 'Ctrl F 把焦点放进这个搜索框');
      await tester.enterText(find.byKey(const ValueKey('mo-disc-search')), '邮局');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.home(query: '邮局'));
      expect(bgm.requests.where((r) => r.url.path == '/v0/search/subjects'), isEmpty, reason: '搜索结果画在首页上，这一页不搜');
    });

    testWidgets('从别处带着番进来（下载的「番剧页」）：直接是番剧详情页，「←」退回去', (tester) async {
      await settings.load();
      await settings.setEnabled(true);
      const item = MoBgmCatalogItem(id: 9001, name: 'Original 9001', nameCn: '番剧 9001');
      final (nav, _) = await pumpRouted(tester, discover(), initial: const MoRoute.downloads());
      nav.go(const MoRoute.subject(item, back: '下载'));
      await tester.pumpAndSettle();
      expect(find.byType(MoSeriesPage), findsOneWidget);
      expect(tester.widget<MoSeriesPage>(find.byType(MoSeriesPage)).backLabel, '下载');
      await tester.tap(find.byKey(const ValueKey('mo-disc-crumb')));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.downloads());
    });
  });
}

/// 番剧页的版本表在这里不测（moduo_discover_versions_view_test.dart 测）：直接回「蜜柑上没有」。
class _NoVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _NoVersions() : super(downloads: MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory())));
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async => const MoVersionsResult(MoVersionsState.notOnMikan);
}

/// 片库里什么都没有（番剧页只问这一部番的本机文件）。
class _EmptyLibraryStore extends Fake implements MoLibraryStore {
  @override
  Future<List<MoSubjectFile>> filesOfSubject(int subjectId) async => const [];
}
