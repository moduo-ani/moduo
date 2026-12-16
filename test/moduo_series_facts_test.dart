import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 番剧页的资料头：资料行的季度和原作类型、导演和制作公司一行、能点的字去哪、评分浮层、「去 Bangumi」、
/// 「角色」页签、新的署名。官方来源，假的 Bangumi，不联网。

Map<String, Object?> _full() => {
      'id': 1,
      'name': 'ほしくずゆうびんきょく',
      'name_cn': '星屑邮局',
      'date': '2023-09-29',
      'platform': 'TV',
      'eps': 4,
      'meta_tags': ['TV', '漫画改', '日本'],
      'tags': [
        {'name': '漫画改', 'count': 30},
        {'name': '日常', 'count': 20},
        {'name': '奇幻', 'count': 10},
      ],
      'rating': {
        'score': 7.8,
        'total': 30,
        'rank': 312,
        'count': {'1': 0, '2': 0, '3': 1, '4': 1, '5': 2, '6': 3, '7': 6, '8': 10, '9': 5, '10': 2},
      },
      'collection': {'wish': 1204, 'collect': 2108, 'doing': 3452, 'on_hold': 136, 'dropped': 58},
      'infobox': [
        {'key': '导演', 'value': '早川千尋'},
        {'key': '动画制作', 'value': '白砂動画、青灯工作室、北辰映像'},
      ],
      'summary': '开在流星坠落点旁边的小邮局。',
    };

/// 资料不全的老 OVA：没有季度、导演、制作公司、原作类型。
Map<String, Object?> _sparse() => {
      'id': 1,
      'name': 'Old OVA',
      'name_cn': '',
      'date': '2009',
      'platform': 'OVA',
      'eps': 2,
      'summary': '一部老 OVA。',
    };

List<Map<String, Object?>> _persons() => [
      {'id': 11, 'name': '早川千尋', 'type': 1, 'relation': '导演'},
      {'id': 21, 'name': '白砂動画', 'type': 2, 'relation': '动画制作'},
      {'id': 22, 'name': '青灯工作室', 'type': 2, 'relation': '动画制作'},
      {'id': 23, 'name': '北辰映像', 'type': 2, 'relation': '动画制作'},
    ];

List<Map<String, Object?>> _characters() => [
      {
        'id': 501,
        'name': 'Lila',
        'relation': '主角',
        'type': 1,
        'actors': [
          {'id': 901, 'name': '白石遥'},
        ],
      },
      {'id': 502, 'name': 'Postman', 'relation': '配角', 'type': 1, 'actors': []},
    ];

List<MoBgmEpisode> _eps() => [for (var i = 1; i <= 4; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话', airdate: '2023-10-0${i + 1}')];

class _Subs extends MoSubscriptions {
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => const [];
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

class _Ver extends MoDiscoverVersions {
  _Ver(MoSubscriptions subs) : super(downloads: MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory())), subs: subs);
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async => const MoVersionsResult(MoVersionsState.notOnMikan);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  sqfliteFfiInit();
  late MoFeedStore store;
  late MoTracking tracking;
  late MoBangumiAccount account;
  late MoBangumiSync sync;
  final now = DateTime(2026, 11, 15, 20);
  late List<String> paths;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // 这些用例按 Bangumi 官方来源写；没选过来源时默认是摩多服务，另有用例（moduo_net_test）。
    MoNet.instance.bgmSource = MoBgmSource.official;
    store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => _eps(), subjectOf: (_) async => null);
    account = MoBangumiAccount(
        clock: () => now,
        secrets: MoSecretStore.memory(),
        client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
    sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
    paths = [];
  });
  tearDown(() async {
    sync.dispose();
    await store.db.close();
  });

  Widget page(Map<String, Object?> subject, {List<Map<String, Object?>>? characters}) {
    http.Response json(Object v) => http.Response.bytes(utf8.encode(jsonEncode(v)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    final subs = _Subs();
    return MoSeriesPage(
      item: const MoBgmCatalogItem(id: 1, name: '', nameCn: '星屑邮局'),
      discover: MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(
            httpClient: MockClient((r) async {
              paths.add(r.url.path);
              return switch (r.url.path) {
                '/v0/subjects/1' => json(subject),
                '/v0/subjects/1/persons' => json(_persons()),
                '/v0/subjects/1/characters' => json(characters ?? const []),
                '/v0/subjects/1/subjects' => json(const []),
                _ => http.Response('', 404),
              };
            }),
            version: '0.1',
            enabled: () => true,
            discoverEnabled: () => true,
            delay: (_) async {},
          ),
          MoMemoryBangumiCache(),
        ),
        libraryCounts: () async => const {},
        subs: subs,
        clock: () => now,
      ),
      posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
      versions: _Ver(subs),
      tracking: tracking,
      sync: sync,
      account: account,
      filesOf: (_) async => const [],
      historyOf: () async => const [],
      episodesOf: (_) async => _eps(),
      clock: () => now,
      relatedOf: (_) async => const [],
      seriesIndex: MoSeriesIndex(load: () async => const [], unrecognized: () async => 0),
    );
  }

  Future<MoNav> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = MoNav(initial: const MoRoute.subject(MoBgmCatalogItem(id: 1, name: '', nameCn: '星屑邮局')));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: MoNavScope(nav: nav, child: child))));
    await _settle(tester);
    return nav;
  }

  testWidgets('资料行：季度（9 月 29 日开播算 10 月）、TV · 4 集、原作类型、Bangumi 7.8；标签里不再有「漫画改」', (tester) async {
    await pump(tester, page(_full(), characters: _characters()));
    expect(find.text('2023 年 10 月'), findsOneWidget);
    expect(find.text('TV · 4 集'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-fact-source')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-fact-source')), matching: find.text('漫画改')), findsOneWidget);
    expect(find.text('漫画改'), findsOneWidget, reason: '和原作类型同名的标签不显示');
    expect(find.text('日常'), findsOneWidget);
    expect(find.text('Bangumi 7.8'), findsOneWidget);
  });

  testWidgets('导演和制作公司一行：名字有中文名用中文名，最多两个，多的「等 3 家」，悬停写全部；官方来源用 /persons 补上 id', (tester) async {
    await pump(tester, page(_full(), characters: _characters()));
    expect(paths, contains('/v0/subjects/1/persons'));
    expect(find.text('导演'), findsOneWidget);
    expect(find.text('早川千尋'), findsOneWidget);
    expect(find.text('制作公司'), findsOneWidget);
    expect(find.text('白砂動画'), findsOneWidget);
    expect(find.text('青灯工作室'), findsOneWidget);
    expect(find.text('北辰映像'), findsNothing);
    expect(find.text(' 等 3 家'), findsOneWidget);
    final tip = tester.widget<Tooltip>(find.ancestor(of: find.byKey(const ValueKey('mo-series-credit-studio')), matching: find.byType(Tooltip)).first);
    expect(tip.message, '白砂動画、青灯工作室、北辰映像');
  });

  testWidgets('能点的字：季度、原作类型、制作公司去分类浏览（只选这一项，返回写番名），导演去人物页', (tester) async {
    final nav = await pump(tester, page(_full(), characters: _characters()));
    await tester.tap(find.byKey(const ValueKey('mo-series-fact-season')));
    expect(nav.current, const MoRoute.browse(year: 2023, quarter: 3, back: '星屑邮局'));
    nav.back();
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mo-series-fact-source')));
    expect(nav.current, const MoRoute.browse(sourceType: 'manga', back: '星屑邮局'));
    nav.back();
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mo-series-credit-studio-0')));
    expect(nav.current, const MoRoute.browse(studio: MoCredit(id: 21, name: '白砂動画'), back: '星屑邮局'));
    nav.back();
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mo-series-credit-director-0')));
    expect(nav.current, const MoRoute.people(MoPeopleRef(MoPeopleKind.person, 11, back: '星屑邮局')));
  });

  testWidgets('评分浮层：点「Bangumi 7.8」打开，评分、人数、排名、分布、收藏人数；按 Esc 关掉', (tester) async {
    await pump(tester, page(_full(), characters: _characters()));
    await tester.tap(find.byKey(const ValueKey('mo-series-fact-rating')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-rating-panel')), findsOneWidget);
    expect(find.text('30 人评分'), findsOneWidget);
    expect(find.text('Bangumi 排名 #312'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-rating-bar-10')), findsOneWidget);
    expect(find.text('3,452'), findsOneWidget);
    final anchor = tester.getBottomLeft(find.byKey(const ValueKey('mo-series-fact-rating')));
    final panel = tester.getTopLeft(find.byKey(const ValueKey('mo-rating-panel')));
    expect(panel.dy, greaterThan(anchor.dy), reason: '浮在评分的下面');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-rating-panel')), findsNothing);
  });

  testWidgets('「去 Bangumi」在动作行最右边；同步那一格没有「打开条目」；署名是新写法', (tester) async {
    await pump(tester, page(_full(), characters: _characters()));
    expect(find.byKey(const ValueKey('mo-go-bangumi')), findsOneWidget);
    final right = tester.getTopRight(find.byKey(const ValueKey('mo-go-bangumi'))).dx;
    final record = tester.getTopRight(find.byKey(const ValueKey('mo-series-record'))).dx;
    expect(right, moreOrLessEquals(record, epsilon: 0.5), reason: '右边缘和「我的记录」对齐');
    expect(find.text('打开条目'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mo-disc-credit')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Bangumi 番组计划'), findsOneWidget);
    expect(find.text('原条目'), findsNothing);
  });

  testWidgets('「角色」页签：有角色资料才出现，排在「片源」后面；点开是角色卡片，CV 只写原版', (tester) async {
    await pump(tester, page(_full(), characters: _characters()));
    final tabs = [
      for (final t in ['episodes', 'sources', 'characters']) tester.getTopLeft(find.byKey(ValueKey('mo-series-tab-$t'))).dx,
    ];
    expect(tabs, orderedEquals([...tabs]..sort()));
    await tester.tap(find.byKey(const ValueKey('mo-series-tab-characters')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-series-characters')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-char-row-501')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-cv-901')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsNothing);
  });

  testWidgets('资料不全：只知道年份写「2009 年」不能点；没有导演、制作公司那一行；没有角色就没有页签', (tester) async {
    await pump(tester, page(_sparse()));
    expect(find.text('2009 年'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-fact-season')), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-fact-source')), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-credits')), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-tab-characters')), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-fact-rating')), findsNothing, reason: '没有评分就没有浮层的入口');
    expect(paths, isNot(contains('/v0/subjects/1/persons')), reason: '资料表里没有导演和制作公司时不取制作人员');
  });
}
