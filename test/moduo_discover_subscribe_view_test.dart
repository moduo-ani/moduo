import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart' show MoCheckBox;
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 番剧页上的「订阅」（界面）。蜜柑用页面样本；订阅和订阅源存在内存里，不开数据库。
String _f(String name) => File('test/fixtures/mikan/$name').readAsStringSync();

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => const [];
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => const {};
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
  @override
  Future<String> defaultSavePath() async => '/downloads/';
  @override
  Future<({String state, MoSourceRef? source, String relPath})> saveTargetOf(String qbitPath) async =>
      (state: 'unmapped', source: null, relPath: '');
}

class _Feeds extends MoFeeds {
  _Feeds() : super(secrets: MoSecretStore.memory());
  final List<MoFeed> list = [];
  final added = <String>[];
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoFeedView> get feeds => [for (final f in list) MoFeedView(feed: f, items: const [])];
  @override
  MoFeed? bySiteKey(String siteKey) => list.where((f) => f.siteKey == siteKey).firstOrNull;
  @override
  Future<MoFeed> addSite(String url, {required String origin, required String siteKey, required String siteName}) async {
    added.add(url);
    final now = DateTime(2026, 11, 15);
    final f = MoFeed(
        id: 'feed-$siteKey', host: Uri.parse(url).host, secretKey: 'k', origin: origin, siteKey: siteKey, siteName: siteName,
        createdAt: now, updatedAt: now);
    list.add(f);
    notifyListeners();
    return f;
  }
}

class _Subs extends MoSubscriptions {
  _Subs(MoFeeds feeds, MoDownloads dl) : super(feeds: feeds, downloads: dl);
  final List<MoSubscription> list = [];
  final downloaded = <MoFeedEntry>[];
  @override
  Future<int> download(MoSubscription sub, List<MoFeedEntry> picked, {String reason = 'manual'}) async {
    downloaded.addAll(picked);
    return picked.length;
  }

  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => List.unmodifiable(list);
  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async => const MoEvalContext();
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
  @override
  Future<MoSubscription> create({
    required String title,
    int? subjectId,
    required List<String> feedIds,
    required List<String> aliases,
    List<String> groups = const [],
    List<String> resolutions = const [],
    List<String> subtitleLangs = const [],
    List<String> mustContain = const [],
    List<String> mustNot = const [],
    MoVersionPrefs versionPrefs = MoVersionPrefs.none,
    String savePath = '',
    int totalCap = MoRule.defaultTotalCap,
    bool strictVersions = false,
    bool feedScoped = false,
    bool subjectScoped = false,
    bool feedGroups = false,
  }) async {
    final now = DateTime(2026, 11, 15);
    final sub = MoSubscription(
      follow: MoFollow(id: 'f${list.length}', subjectId: subjectId, title: title, createdAt: now, updatedAt: now),
      rule: MoRule(
        id: 'r${list.length}',
        followId: 'f${list.length}',
        feedIds: feedIds,
        aliases: aliases,
        groups: groups,
        resolutions: resolutions,
        versionPrefs: versionPrefs,
        strictVersions: strictVersions,
        savePath: savePath,
        totalCap: totalCap,
        mustContain: mustContain,
        mustNot: mustNot,
        feedScoped: feedScoped,
        feedGroups: feedGroups,
        createdAt: now,
        updatedAt: now,
      ),
    );
    list.add(sub);
    notifyListeners();
    return sub;
  }

  @override
  Future<void> updateRule(MoRule rule) async {
    final i = list.indexWhere((s) => s.rule.id == rule.id);
    list[i] = MoSubscription(follow: list[i].follow, rule: rule);
    notifyListeners();
  }
}

void main() {
  final now = DateTime(2026, 11, 15, 12);
  late _Dl dl;
  late _Feeds feeds;
  late _Subs subs;
  late MoDiscoverVersions v;
  // 要在测试体里建（假时间的 zone 里），不然蜜柑客户端的队列排在真 zone 里，界面测试里不会跑。
  void build() {
    SharedPreferences.setMockInitialValues({});
    dl = _Dl();
    feeds = _Feeds();
    subs = _Subs(feeds, dl);
    final client = MockClient((r) async {
      if (r.url.path == '/Home/Bangumi/4061') return http.Response.bytes(utf8.encode(_f('bangumi-multi-4061.html')), 200);
      if (r.url.path == '/Home/ExpandEpisodeTable') return http.Response.bytes(utf8.encode(_f('expand-4061-382.html')), 200);
      return http.Response('', 404);
    });
    final mikan = MoMikanClient(client: () => client, host: () => 'mikan.example.test', clock: () => now, delay: (_) async {});
    v = MoDiscoverVersions(
      client: mikan,
      matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {537738: 4061}), cache: MoMemoryBangumiCache()),
      downloads: dl,
      subs: subs,
      feeds: feeds,
    );
  }

  const subject = MoBgmCatalogItem(id: 537738, name: 'Toaru Anbu', nameCn: '某暗部的少女共栖', eps: 12);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: MoDiscoverVersionsSection(subject: subject, versions: v, clock: () => now, onOpenDownloads: () {}),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder subButtons() => find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-sub-'));

  testWidgets('每个版本行有「订阅」，合集行没有；点了打开订阅框，勾着那一行的组、规格先填好，自动下载默认开', (tester) async {
    build();
    MoAutoDownloader.instance.settings.enabled = false;
    await pump(tester);
    final group = find.byKey(const ValueKey('mo-ver-group-382'));
    expect(find.descendant(of: group, matching: subButtons()), findsNWidgets(3));
    await tester.tap(find.descendant(of: group, matching: subButtons()).first);
    await tester.pumpAndSettle();
    expect(find.text('订阅 某暗部的少女共栖'), findsOneWidget);
    final row = find.byKey(const ValueKey('mo-sub-group-mikan:4061:382'));
    expect(find.descendant(of: row, matching: find.text('喵萌奶茶屋')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('蜜柑计划 · 更新到第 6 集')), findsOneWidget);
    bool ticked(Finder row) => tester.widget<MoCheckBox>(find.descendant(of: row, matching: find.byType(MoCheckBox))).value;
    expect(ticked(row), isTrue);
    expect(ticked(find.byKey(const ValueKey('mo-sub-group-mikan:4061:370'))), isFalse);
    // 没有「更换」和订阅源勾选。
    expect(find.text('更换'), findsNothing);
    // 默认开着，说明带数字；总开关关着时出黄点。
    expect(find.text('自动下载之后的新集'), findsOneWidget);
    expect(find.text('每轮最多 2 条，累计最多 30 条'), findsOneWidget);
    expect(find.text('自动下载已全部暂停，在「下载 → 订阅」恢复后生效'), findsOneWidget);
    // 去掉勾：说明照写，不说全部暂停；再勾上。
    await tester.tap(find.byKey(const ValueKey('mo-sub-auto')));
    await tester.pump();
    expect(find.text('每轮最多 2 条，累计最多 30 条'), findsOneWidget);
    expect(find.text('自动下载已全部暂停，在「下载 → 订阅」恢复后生效'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-sub-auto')));
    await tester.pump();
    // 「更多条件」：标题包含、排除、累计上限，没有订阅源。
    await tester.tap(find.byKey(const ValueKey('mo-sub-more-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-sub-must')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-sub-cap')), findsOneWidget);
    expect(find.text('订阅源'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('mo-sub-mustnot')), '合集');
    // 已出的几集照这个组的发布算，默认勾着；点了「订阅」才下。
    await tester.pump();
    expect(find.text('下载已出的 6 集'), findsOneWidget);
    expect(find.textContaining('第 1–6 集 · '), findsOneWidget);
    expect(find.text('订阅并下载 6 集'), findsOneWidget);
    expect(subs.downloaded, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
    await tester.pumpAndSettle();

    final sub = subs.list.single;
    expect(sub.rule.feedScoped, isTrue);
    expect(sub.rule.groups, ['喵萌奶茶屋']);
    expect(sub.rule.resolutions, ['1080p']);
    expect(sub.rule.mustNot, ['合集']);
    expect(sub.rule.savePath, '', reason: '默认位置不写进规则');
    expect(feeds.added.single, 'https://mikan.example.test/RSS/Bangumi?bangumiId=4061&subgroupid=382');
    expect(subs.downloaded.map((e) => e.episode), [1, 2, 3, 4, 5, 6]);
    expect(subs.downloaded.every((e) => e.item.downloadUrl!.startsWith('https://mikan.example.test/Download/')), isTrue, reason: '下种子文件，不用磁链');
    expect(find.text('已订阅 某暗部的少女共栖，添加了 6 个任务'), findsOneWidget);
    expect(find.text('查看任务'), findsOneWidget);
    // 这个组立刻显示已订阅，各行不再出「订阅」；别的组照旧有。
    expect(find.byKey(const ValueKey('mo-ver-subscribed-382')), findsOneWidget);
    expect(find.descendant(of: group, matching: subButtons()), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-370')), matching: subButtons()), findsOneWidget);
    // 没订的组只在第一排有「订阅」；点「已订阅」打开订阅框。
    expect(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-370')), matching: subButtons()), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-ver-subscribed-382')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-sub-unsubscribe')), findsOneWidget);
    expect(ticked(row), isTrue);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    // 另一个组的「订阅」：同一个框，多勾上它。
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-370')), matching: subButtons()));
    await tester.pumpAndSettle();
    expect((ticked(row), ticked(find.byKey(const ValueKey('mo-sub-group-mikan:4061:370')))), (true, true));
    await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
    await tester.pumpAndSettle();
    expect([for (final s in subs.list) s.rule.groups.single], hasLength(2));
    expect(subs.list.last.rule.resolutions, ['1080p'], reason: '规格照已经定了的');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('这部番已有粘贴 RSS 订的一条：「片源」里认不出是同一个组，照样能订；框里那一条也在', (tester) async {
    build();
    await subs.create(title: '某暗部的少女共栖', subjectId: 537738, feedIds: const ['pasted'], aliases: const ['x'], groups: const ['喵萌奶茶屋']);
    await pump(tester);
    expect(find.byKey(const ValueKey('mo-ver-subscribed-382')), findsNothing);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-370')), matching: subButtons()).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-sub-group-feed:r0:喵萌奶茶屋')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-sub-group-mikan:4061:382')), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(subs.list, hasLength(1));
  });
}
