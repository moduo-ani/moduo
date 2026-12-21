import 'dart:convert';
import 'dart:io';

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
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart' show MoQbitTorrent;
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_dialog.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 番剧页的页签：剧集、片源、窄窗口的「关联」，右栏的「关联」卡片。不联网：Bangumi 和蜜柑都是假的。

Map<String, Object?> _subject() => {
      'id': 1,
      'name': '薬屋のひとりごと',
      'name_cn': '药屋少女的呢喃',
      'date': '2025-01-10',
      'platform': 'TV',
      'eps': 4,
      'rating': {'score': 8.1, 'total': 10},
      'summary': '猫猫是一名药师。',
    };

List<MoBgmEpisode> _eps() => [for (var i = 1; i <= 4; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话', airdate: '2025-01-${10 + 7 * (i - 1)}')];

MoSubjectFile _file(int ep, {String name = ''}) => MoSubjectFile(
      source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
      relPath: 'Kusuriya/$ep$name.mkv',
      dirPath: 'Kusuriya',
      name: name.isEmpty ? '$ep.mkv' : name,
      locator: 'D:\\Anime\\Kusuriya\\$ep$name.mkv',
      playablePath: 'D:\\Anime\\Kusuriya\\$ep$name.mkv',
      size: 1 << 30,
      episodeId: 100 + ep,
      episodeNumber: ep.toDouble(),
    );

class _Subs extends MoSubscriptions {
  _Subs(this._list, {super.downloads});
  final List<MoSubscription> _list;
  final autoCalls = <(String, bool)>[];
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => _list;
  @override
  Future<void> setAuto(MoSubscription sub, bool on, {String? reason}) async => autoCalls.add((sub.id, on));
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

class _Dl extends MoDownloads {
  _Dl([this.list = const []]) : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  final List<MoQbitTorrent> list;
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => list;
}

String _hash(int i) => i.toRadixString(16).padLeft(40, '0');

/// 假的版本表：晨星字幕组有第 1–3 集，纸鸢字幕社有第 1–4 集。数着取了几次、加了哪些下载。
class _Ver extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _Ver(MoDownloads dl, MoSubscriptions subs) : super(downloads: dl, subs: subs);
  var calls = 0;
  final added = <String>[];

  /// 晨星字幕组在蜜柑页上只列了一部分（「显示更多」那种）。
  bool partial = false;
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async {
    calls++;
    final page = MoMikanBangumi(id: 9, title: 'x', groups: [
      MoMikanGroup(id: 1, name: '晨星字幕组', hasMore: partial, rows: [
        for (var e = 1; e <= 3; e++) MoMikanRow(title: '[晨星字幕组] Kusuriya no Hitorigoto - 0$e [1080p][简体内嵌].mp4', infoHash: _hash(100 + e), magnet: 'magnet:?xt=urn:btih:${_hash(100 + e)}'),
      ]),
      MoMikanGroup(id: 2, name: '纸鸢字幕社', rows: [
        for (var e = 1; e <= 4; e++) MoMikanRow(title: '[纸鸢字幕社] Kusuriya no Hitorigoto - 0$e [1080p][简体内嵌].mp4', infoHash: _hash(200 + e), magnet: 'magnet:?xt=urn:btih:${_hash(200 + e)}'),
      ]),
    ]);
    return MoVersionsResult(MoVersionsState.ok, mikanId: 9, groups: moBuildVersions(page), fetchedAt: DateTime.now());
  }

  @override
  Future<({Set<String> added, Map<String, Object> failed})> download(MoBgmCatalogItem subject, List<MoVersionEpisode> picked) async {
    added.addAll(picked.map((e) => e.row.infoHash));
    return (added: {for (final e in picked) e.row.infoHash}, failed: <String, Object>{});
  }
}

MoRelatedItem _rel(int id, String name, {String relation = '续集', String platform = 'TV', String? date, int eps = 12}) =>
    MoRelatedItem(id: id, relation: relation, name: name, nameCn: name, platform: platform, date: date, eps: eps);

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
  late MoFeedStore store;
  late MoTracking tracking;
  late MoBangumiAccount account;
  late MoBangumiSync sync;
  final now = DateTime(2026, 11, 15, 20);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => _eps(), subjectOf: (_) async => null);
    account = MoBangumiAccount(
        clock: () => now,
        secrets: MoSecretStore.memory(),
        client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
    sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
  });
  tearDown(() async {
    sync.dispose();
    await store.db.close();
  });

  MoSubscription sub0({bool auto = false}) {
    final t = DateTime(2026, 11, 1);
    return MoSubscription(
      follow: MoFollow(id: 'f', subjectId: 1, title: 'x', createdAt: t, updatedAt: t),
      rule: MoRule(id: 'r1', followId: 'f', groups: const ['晨星字幕组'], resolutions: const ['1080p'], auto: auto, createdAt: t, updatedAt: t),
    );
  }

  late _Subs subs;
  late _Ver ver;
  MoRelatedItem? opened;

  Widget page({
    List<MoSubjectFile> files = const [],
    List<MoSubscription> subscriptions = const [],
    List<MoRelatedItem>? related,
    MoSeriesIndex? index,
    MoSeriesTab? initialTab,
    List<MoQbitTorrent> tasks = const [],
    List<MoBgmEpisode>? episodes,
    Key? key,
  }) {
    final dl = _Dl(tasks);
    subs = _Subs(subscriptions, downloads: dl);
    ver = _Ver(dl, subs);
    return MoSeriesPage(
      key: key,
      item: const MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃'),
      discover: MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(
            httpClient: MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode(_subject())), 200, headers: {'content-type': 'application/json; charset=utf-8'})),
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
      versions: ver,
      tracking: tracking,
      sync: sync,
      account: account,
      filesOf: (_) async => files,
      historyOf: () async => const [],
      episodesOf: (_) async => episodes ?? _eps(),
      clock: () => now,
      relatedOf: (_) async => related,
      seriesIndex: index ?? MoSeriesIndex(load: () async => const [], unrecognized: () async => 0),
      onOpenRelated: (it) => opened = it,
      initialTab: initialTab,
    );
  }

  Future<void> pump(WidgetTester tester, Widget child, {Size size = const Size(1440, 1400), MoNav? nav}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget body = child;
    if (nav != null) body = MoNavScope(nav: nav, child: body);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: body)));
    await _settle(tester);
  }

  // 摩多服务排好的样子（每项带显示分组）。Bangumi 记成「续集」的 OVA 在番外组，关系名照旧。
  List<MoRelatedItem> groups() => [
        _rel(10, '前传那一部', relation: '前传', date: '2023-01-01').withGroup(moGroupPrequel),
        for (var i = 0; i < 7; i++) _rel(20 + i, '后续第 $i 部', date: '2027-0${i + 1}-01').withGroup(moGroupSequel),
        _rel(30, '番外那一部', relation: '番外篇', platform: 'OVA', date: '2025-06-01', eps: 2).withGroup(moGroupExtra),
        _rel(32, '续集那一部 OVA', platform: 'OVA', date: '2025-08-01', eps: 1).withGroup(moGroupExtra),
        _rel(31, '总集篇那一部', relation: '总集篇', date: '2025-07-01', eps: 1).withGroup(moGroupOther),
      ];

  testWidgets('默认设置（联网开关都关着）：进番剧页一个外部请求都不发（条目、剧集、关联都读本机，版本表没建）', (tester) async {
    final requests = <http.Request>[];
    subs = _Subs(const []);
    ver = _Ver(_Dl(), subs);
    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: MoSeriesPage(
          item: const MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃'),
          discover: MoDiscover(
            repository: () async => MoBangumiRepository(
              MoBangumiClient(
                httpClient: MockClient((r) async {
                  requests.add(r);
                  return http.Response('{}', 200);
                }),
                version: '0.1',
                enabled: () => false,
                discoverEnabled: () => false,
                delay: (_) async {},
              ),
              MoMemoryBangumiCache(),
            ),
            libraryCounts: () async => const {},
            subs: subs,
            clock: () => now,
          ),
          posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
          versions: ver,
          tracking: tracking,
          sync: sync,
          account: account,
          filesOf: (_) async => const [],
          historyOf: () async => const [],
          episodesOf: (_) async => _eps(),
          clock: () => now,
          seriesIndex: MoSeriesIndex(load: () async => const [], unrecognized: () async => 0),
        ),
      ),
    ));
    await _settle(tester);
    expect(requests, isEmpty);
    expect(ver.calls, 0);
    expect(find.byKey(const ValueKey('mo-series-aside')), findsNothing, reason: '关联取不到时不出右列');
  });

  testWidgets('版本表只在打开「片源」时才建、才取；默认停在「剧集」，页签栏两个页签，「查看版本」不在了', (tester) async {
    await pump(tester, page(files: [_file(1)]));
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsOneWidget);
    expect(ver.calls, 0, reason: '进番剧页不取版本表');
    expect(find.text('查看版本'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
    await _settle(tester);
    expect(ver.calls, 1);
    expect(find.text('字幕组版本'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsNothing);
  });

  testWidgets('剧集行的「找片源」带着集数到「片源」：只留有这一集的版本，「下载第 4 集」只加这一集；「显示全部版本」回到全部', (tester) async {
    await pump(tester, page());
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters')), matching: find.text('没有文件')), findsNWidgets(4));
    await tester.tap(find.byKey(const ValueKey('mo-series-ep-find-4')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-series-sources')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-ver-find-chip')), matching: find.text('第 4 集')), findsOneWidget);
    expect(find.text('1 个字幕组有这一集'), findsOneWidget);
    expect(find.text('晨星字幕组还没有第 4 集'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-group-1')), findsNothing, reason: '没有这一集的字幕组不列');
    expect(find.text('订阅'), findsNothing, reason: '找某一集时不出「订阅」');
    // 进来第一排的那一集已经选中，下面写着那一条发布。
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-ver-pick-title'))).data, '[纸鸢字幕社] Kusuriya no Hitorigoto - 04 [1080p][简体内嵌].mp4');
    expect(find.byKey(const ValueKey('mo-ver-pick-dl')), findsOneWidget);
    final dl = find.text('下载第 4 集');
    expect(dl, findsOneWidget);
    await tester.tap(dl);
    await _settle(tester);
    expect(ver.added, [_hash(204)], reason: '只加这一集');
    expect(find.text('已加入下载'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-ver-show-all')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-ver-find-chip')), findsNothing);
    expect(find.byKey(const ValueKey('mo-ver-group-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-group-2')), findsOneWidget);
    // 提示条走完。
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('找某一集：只取到一部分发布的字幕组写「没找到」，不写「还没有」', (tester) async {
    final p = page();
    ver.partial = true;
    await pump(tester, p);
    await tester.tap(find.byKey(const ValueKey('mo-series-ep-find-4')));
    await _settle(tester);
    expect(find.text('晨星字幕组没找到第 4 集'), findsOneWidget);
    expect(find.text('晨星字幕组还没有第 4 集'), findsNothing);
  });

  group('资料头的键', () {
    // 一周一集，[aired] 集已经放了；0 是还没开播。
    List<MoBgmEpisode> weekly(int aired, {int total = 12}) => [
          for (var i = 1; i <= total; i++)
            MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话',
                airdate: DateTime(now.year, now.month, now.day - 1 - 7 * (aired - i)).toIso8601String().substring(0, 10)),
        ];
    List<String> keys(WidgetTester t) => [
          for (final w in t.widgetList<MoButton>(find.descendant(of: find.byKey(const ValueKey('mo-series-actions')), matching: find.byType(MoButton))))
            '${w.kind == MoButtonKind.primary ? '主 ' : ''}${w.label}',
        ];
    MoSubscription sub(String id, {bool auto = true, String? paused}) {
      final s = sub0();
      return MoSubscription(
          follow: s.follow,
          rule: MoRule(id: id, followId: 'f', groups: const ['晨星字幕组'], auto: auto, pausedReason: paused, createdAt: now, updatedAt: now));
    }

    testWidgets('还没放完：没订阅的给「订阅」，有文件时主按钮是「播放」', (t) async {
      await pump(t, page(episodes: weekly(6)));
      expect(keys(t), ['主 订阅']);
      expect(find.text('本机还没有这部番的文件'), findsNothing);
      await pump(t, page(episodes: weekly(6), files: [_file(1)], key: UniqueKey()));
      expect(keys(t), ['主 播放 第 1 集', '订阅']);
      final play = t.getRect(find.byKey(const ValueKey('mo-series-play'))), subscribe = t.getRect(find.byKey(const ValueKey('mo-series-subscribe')));
      expect((subscribe.left - play.right, subscribe.height), (8, 32));
    });

    testWidgets('订了的写现在怎么样：已订阅、停了一个照旧、自己关了、全停了（黄点代替铃铛）', (t) async {
      for (final (subs, label, icon) in [
        ([sub('r1')], '已订阅', Icons.notifications_active_rounded),
        ([sub('r1'), sub('r2', auto: false, paused: MoAutoPause.otherWork('潮汐图书馆'))], '已订阅', Icons.notifications_active_rounded),
        ([sub('r1', auto: false)], '自动下载已关', Icons.notifications_outlined),
        ([sub('r1', auto: false, paused: MoAutoPause.cap)], '自动下载已停', null),
      ]) {
        await pump(t, page(episodes: weekly(6), files: [_file(1)], subscriptions: subs, key: UniqueKey()));
        expect(keys(t), ['主 播放 第 1 集', label]);
        final b = t.widget<MoButton>(find.byKey(const ValueKey('mo-series-subscribed')));
        expect((b.icon, b.dot != null), (icon, icon == null));
      }
      await pump(t, page(episodes: weekly(6), subscriptions: [sub('r1')], key: UniqueKey()));
      expect(keys(t), ['已订阅']);
    });

    testWidgets('放完了：没订阅时不出「订阅」，没有文件的给「找片源」；以前订的照旧写「已订阅」', (t) async {
      await pump(t, page(files: [_file(1)]));
      expect(keys(t), ['主 播放 第 1 集']);
      await pump(t, page(key: UniqueKey()));
      expect(keys(t), ['主 找片源']);
      await pump(t, page(files: [_file(1)], subscriptions: [sub('r1')], key: UniqueKey()));
      expect(keys(t), ['主 播放 第 1 集', '已订阅']);
    });

    testWidgets('还没开播：不放键；订过的照旧写', (t) async {
      await pump(t, page(episodes: weekly(0)));
      expect(keys(t), isEmpty);
      await pump(t, page(episodes: weekly(0), subscriptions: [sub('r1')], key: UniqueKey()));
      expect(keys(t), ['已订阅']);
    });

    testWidgets('点了打开订阅框，换页签也在；「片源」里没有「订阅」那一块，页签上不写「已订阅」', (t) async {
      await pump(t, page(episodes: weekly(6), files: [_file(1)], subscriptions: [sub('r1')]));
      expect(find.text('已订阅'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
      await _settle(t);
      expect(find.byKey(const ValueKey('mo-series-sub-card')), findsNothing);
      await t.tap(find.byKey(const ValueKey('mo-series-subscribed')));
      await _settle(t);
      expect(find.byType(MoSubscribeDialog), findsOneWidget);
      expect(find.text('订阅 x'), findsOneWidget);
      expect(find.text('已有 1 集，没有第 2–6 集'), findsOneWidget);
    });
  });

  testWidgets('进来时停在「片源」（下载页订阅里的「番剧页」）', (tester) async {
    await pump(tester, page(files: [_file(1)], initialTab: MoSeriesTab.sources));
    expect(find.byKey(const ValueKey('mo-series-sources')), findsOneWidget);
    expect(ver.calls, 1);
  });

  testWidgets('「关联」：有关联才分两列，右列宽 320；每组先 5 部、「显示全部 7 部」原地展开再「收起」；「其他」默认收起；有文件的亮、没有的暗，追番状态写在行尾；点一行开那部番', (tester) async {
    final index = MoSeriesIndex(
        load: () async => [MoSeriesEntry(subjectId: 10, name: '前传那一部', collection: MoCollection.done, fileEpisodes: {1})], unrecognized: () async => 0);
    await tester.runAsync(index.refresh);
    await pump(tester, page(files: [_file(1)], related: groups(), index: index));
    final aside = find.byKey(const ValueKey('mo-series-aside'));
    expect(aside, findsOneWidget);
    expect(tester.getSize(aside).width, 320);
    expect(tester.getTopLeft(aside).dx, greaterThan(tester.getTopRight(find.byKey(const ValueKey('mo-series-main'))).dx));
    // 页签的字和「关联」的标题在同一条线上。
    expect(tester.getCenter(find.text('关联')).dy, closeTo(tester.getCenter(find.text('剧集').first).dy, 2));
    expect(find.byKey(const ValueKey('mo-related-row-26')), findsNothing, reason: '后续 7 部先显示 5 部');
    await tester.tap(find.byKey(const ValueKey('mo-related-sequel-all')));
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-related-row-26')), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-related-sequel-all')), matching: find.byIcon(Icons.expand_less_rounded)), findsOneWidget);
    // 「番外」组照常展开，第二行前面写 Bangumi 的关系名；记成续集的 OVA 照样写「续集」。
    expect(find.text('番外篇 · OVA · 2025 · 2 集'), findsOneWidget);
    expect(find.text('续集 · OVA · 2025'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-related-row-31')), findsNothing, reason: '「其他」默认收起');
    expect(find.descendant(of: find.byKey(const ValueKey('mo-related-others-toggle')), matching: find.text('1')), findsOneWidget, reason: '「其他」后面写条数');
    await tester.tap(find.byKey(const ValueKey('mo-related-others-toggle')));
    await tester.pump();
    expect(find.text('总集篇 · TV · 2025'), findsOneWidget, reason: '只有 1 集不写集数');
    // 组的先后：前传、后续、番外、其他。
    double y(String g) => tester.getTopLeft(find.byKey(ValueKey('mo-related-$g'))).dy;
    expect(y(moGroupPrequel) < y(moGroupSequel) && y(moGroupSequel) < y(moGroupExtra) && y(moGroupExtra) < y(moGroupOther), isTrue);
    final c = tester.element(aside).mo;
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-related-title-10'))).style!.color, c.textPrimary);
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-related-title-20'))).style!.color, c.textTertiary);
    expect(find.byKey(const ValueKey('mo-related-tag-10')), findsOneWidget);
    expect(find.text('有文件'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-related-row-10')));
    expect(opened?.id, 10);
  });

  testWidgets('从 OVA 页进来（药屋少女的呢喃这种）：最上面是「正篇」，列它所属的电视动画各季，不分前传后续；组名里没有「主线」', (tester) async {
    await pump(
        tester,
        page(files: [_file(1)], related: [
          _rel(40, '药屋少女的呢喃', relation: '前传', date: '2023-10-21', eps: 24).withGroup(moGroupMain),
          _rel(41, '药屋少女的呢喃 第2期', relation: '', date: '2025-01-10', eps: 24).withGroup(moGroupMain),
          _rel(42, '药屋少女的呢喃 OVA 2', platform: 'OVA', date: '2025-07-01', eps: 1).withGroup(moGroupExtra),
        ]));
    expect(find.text('正篇'), findsOneWidget);
    expect(find.textContaining('主线'), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('mo-related-main'))).dy, lessThan(tester.getTopLeft(find.byKey(const ValueKey('mo-related-extra'))).dy));
    expect(find.text('TV · 2023 · 24 集'), findsOneWidget, reason: '「正篇」不写关系名');
    expect(find.text('续集 · OVA · 2025'), findsOneWidget);
    expect(find.text('前传'), findsNothing, reason: '不分前传、后续两组');
  });

  testWidgets('没有关联：单列，页签栏和内容占满整行', (tester) async {
    await pump(tester, page(files: [_file(1)]));
    expect(find.byKey(const ValueKey('mo-series-aside')), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('mo-series-main'))).width, greaterThan(1300));
  });

  testWidgets('窗口小于 1100：没有右列，「关联」是第三个页签；拉宽以后回到「剧集」', (tester) async {
    await pump(tester, page(files: [_file(1)], related: groups()), size: const Size(1000, 1400));
    expect(find.byKey(const ValueKey('mo-series-aside')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-series-tab-related')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-related')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-related-row-25')), findsOneWidget, reason: '窄窗口每组先 6 部');
    tester.view.physicalSize = const Size(1440, 1400);
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-series-tab-related')), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-aside')), findsOneWidget);
  });

  testWidgets('后退回到这一页时停在离开时的页签；新开的（新的一条历史）照默认停在「剧集」', (tester) async {
    const item = MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃');
    final nav = MoNav(initial: const MoRoute.home());
    nav.go(const MoRoute.subject(item, back: '首页'));
    await pump(tester, page(files: [_file(1)]), nav: nav);
    await tester.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
    await _settle(tester);
    // 离开（去了别处，页面拆掉），再后退回来：同一条历史。
    await tester.pumpWidget(const SizedBox());
    await pump(tester, page(files: [_file(1)]), nav: nav);
    expect(find.byKey(const ValueKey('mo-series-sources')), findsOneWidget);
    // 换一部番再进来（新的一条历史）：照默认。
    nav.go(const MoRoute.subject(item, back: '分类浏览'));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, page(files: [_file(1)]), nav: nav);
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsOneWidget);
  });

  testWidgets('去看任务、去来源目录再后退：停在离开时的位置，选中的还是那一集', (tester) async {
    const item = MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃');
    final nav = MoNav(initial: const MoRoute.home());
    addTearDown(nav.dispose);
    nav.go(const MoRoute.subject(item));
    const task = MoQbitTorrent(hash: 'h4', name: '[晨星字幕组] Kusuriya - 04', state: 'downloading', progress: 0.4, dlspeed: 1, tags: ['moduo', 'bgm:1', 'ep:4']);
    Widget made() => page(files: [_file(1), _file(3)], tasks: const [task]);
    const small = Size(1440, 520);
    String picked() => tester.widget<Text>(find.byKey(const ValueKey('mo-series-panel-ep'))).data!;
    double offset() => tester.state<ScrollableState>(find.descendant(of: find.byType(MoSeriesPage), matching: find.byType(Scrollable)).first).position.pixels;

    /// 去了别处页面拆掉，再后退回来。
    Future<void> leaveAndBack() async {
      await tester.pumpWidget(const SizedBox());
      nav.back();
      await pump(tester, made(), size: small, nav: nav);
    }

    await pump(tester, made(), size: small, nav: nav);
    // 出错、在下的那一集下面的「查看」：带着那个任务去。
    Future<void> pick(int ep) async {
      final tile = find.byKey(ValueKey('mo-series-tile-$ep'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);
    }

    await pick(4);
    expect(picked(), '第 4 集');
    Finder panel(String text) => find.descendant(of: find.byKey(const ValueKey('mo-series-panel')), matching: find.text(text));
    final view = panel('查看');
    await tester.ensureVisible(view);
    await tester.pumpAndSettle();
    final at = offset();
    expect(at, greaterThan(0));
    await tester.tap(view);
    expect(nav.current, const MoRoute.downloads(subjectId: 1, task: 'h4'));
    expect((nav.current as MoDownloadsRoute).subjectName, '药屋少女的呢喃');
    await leaveAndBack();
    expect((picked(), offset()), ('第 4 集', at));

    // 第一行的「下载任务」：只列这部番的，不打开哪个任务。
    final tasks = find.byKey(const ValueKey('mo-series-tasks'));
    await tester.ensureVisible(tasks);
    await tester.pumpAndSettle();
    await tester.tap(tasks);
    expect(nav.current, const MoRoute.downloads(subjectId: 1));
    await leaveAndBack();
    expect(picked(), '第 4 集');

    // 选中那一集的文件的「来源目录」：那个文件夹，选中那个文件。
    await pick(3);
    final folder = panel('来源目录');
    await tester.ensureVisible(folder);
    await tester.pumpAndSettle();
    final there = offset();
    await tester.tap(folder);
    final r = nav.current as MoLibraryRoute;
    expect((r.folders, r.file), (true, _file(3).relPath));
    expect(r.folder, endsWith('|Kusuriya'));
    await leaveAndBack();
    expect((picked(), offset()), ('第 3 集', there));
  });

  testWidgets('一集有不止一个文件：选中以后下面都列出来，「播放」会播的那个打勾；「…」里只有标为看过', (tester) async {
    await pump(tester, page(files: [_file(1, name: '[晨星字幕组] Kusuriya - 01 [1080p].mkv'), _file(1, name: '[纸鸢字幕社] Kusuriya - 01 [720p].mkv')]));
    expect(find.text('[晨星字幕组] Kusuriya - 01 [1080p].mkv'), findsOneWidget);
    expect(find.text('[纸鸢字幕社] Kusuriya - 01 [720p].mkv'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-panel')), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-series-ep-more-1')));
    await tester.pumpAndSettle();
    expect(find.text('标为看过'), findsOneWidget);
  });
}
