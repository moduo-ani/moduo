import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_source_card.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_groups.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 联名发布（`[喵萌奶茶屋&LoliHouse]`）单独一张卡：番剧页的版本表、别的站并进来、订阅、粘贴的订阅源。
/// 样本是合成的：蜜柑上喵萌奶茶屋（382）单独发一份，联名的那份挂在 LoliHouse（370）下面，LoliHouse 自己不单独发。

const _show = '药屋少女的呢喃 / Kusuriya no Hitorigoto';
const _jointSpec = '[WebRip 1080p HEVC-10bit AAC][简繁日内封字幕]';
const _nekoSpec = '[WebRip 1080p HEVC-10bit AAC][简繁内封字幕]';

String _h(String tag, int ep) => '$tag${ep.toString().padLeft(3, '0')}'.padLeft(40, '0');

MoMikanRow _row(String group, int ep, String spec, String tag) =>
    MoMikanRow(title: '[$group] $_show - ${ep.toString().padLeft(2, '0')} $spec', infoHash: _h(tag, ep), magnet: 'magnet:?xt=urn:btih:x', size: 1 << 30);

/// [loliSolo]：LoliHouse 自己也单独发了（别的番常见）。[jointInBoth]：联名的在两个组下面都列了。
MoMikanBangumi _page({bool loliSolo = false, bool jointInBoth = false}) => MoMikanBangumi(id: 4106, title: '药屋少女的呢喃', groups: [
      MoMikanGroup(id: 382, name: '喵萌奶茶屋', rows: [
        for (var e = 1; e <= 3; e++) _row('喵萌奶茶屋', e, _nekoSpec, 'a'),
        if (jointInBoth)
          for (var e = 1; e <= 3; e++) _row('喵萌奶茶屋&LoliHouse', e, _jointSpec, 'b'),
      ]),
      MoMikanGroup(id: 370, name: 'LoliHouse', hasMore: true, rows: [
        for (var e = 1; e <= 3; e++) _row('喵萌奶茶屋&LoliHouse', e, _jointSpec, 'b'),
        if (loliSolo)
          for (var e = 1; e <= 2; e++) _row('LoliHouse', e, '[WebRip 1080p HEVC-10bit AAC][简繁内封字幕]', 'c'),
      ]),
    ]);

List<MoVersionGroup> _groups(MoMikanBangumi page) => moBuildVersions(page).where((g) => !g.misc).toList();

String _item(String title, String tag, int ep) {
  final h = _h(tag, ep);
  return '<item><guid isPermaLink="false">$title</guid><link>https://mikan.example.test/Home/Episode/$h</link><title>$title</title>'
      '<torrent xmlns="https://mikanani.me/0.1/"><link>https://mikan.example.test/Home/Episode/$h</link><contentLength>1073741824</contentLength>'
      '<pubDate>2026-12-${(10 + ep).toString()}T12:00:00</pubDate></torrent>'
      '<enclosure type="application/x-bittorrent" length="1073741824" url="https://mikan.example.test/Download/20261210/$h.torrent" /></item>';
}

/// LoliHouse（370）的 RSS：联名的几集，再加一条 LoliHouse 自己发的（看按联名筛有没有筛掉它）。
final _rss = '<?xml version="1.0" encoding="utf-8"?><rss version="2.0"><channel><title>Mikan Project - 药屋少女的呢喃</title>'
    '<link>https://mikan.example.test/RSS/Bangumi?bangumiId=4106&amp;subgroupid=370</link><description>x</description>'
    '${[for (var e = 7; e <= 8; e++) _item('[喵萌奶茶屋&amp;LoliHouse] $_show - 0$e $_jointSpec', 'b', e)].join()}'
    '${_item('[LoliHouse] $_show - 09 [WebRip 1080p HEVC-10bit AAC][简繁内封字幕]', 'c', 9)}'
    '${_item('[喵萌奶茶屋] $_show - 09 $_nekoSpec', 'a', 9)}'
    '</channel></rss>';

List<MoFeedEntry> _entries() => [for (final g in moGroupFeedItems(const MoFeedParser().parse(_rss).items)) ...g.entries];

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
}

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 12, 20, 12);

  group('组名', () {
    test('别名：Nekomoe kissaten 就是喵萌奶茶屋；联名的键和写法', () {
      expect(moGroupKey(['Nekomoe kissaten', 'LoliHouse']), moGroupKey(['喵萌奶茶屋', 'LoliHouse']));
      expect(moGroupKey(['喵萌奶茶屋']), moGroupKey(['Nekomoe kissaten']));
      expect(moGroupKeyOfName('喵萌奶茶屋 & LoliHouse'), moGroupKey(['喵萌奶茶屋', 'LoliHouse']));
      expect(moJointName(['Nekomoe kissaten', 'LoliHouse']), '喵萌奶茶屋 & LoliHouse');
      expect(moGroupNameOf(['喵萌奶茶屋', 'LoliHouse']), '喵萌奶茶屋 & LoliHouse');
      expect(moGroupNameOf(['LoliHouse']), 'LoliHouse');
      expect(moGroupNameOf(const []), isNull);
      // 别名表里另外几条：英文缩写和蜜柑上的中文名是同一个组。
      const same = {'KTXP': '极影字幕社', 'DMG': '动漫国字幕组', 'Airota': '千夏字幕组', 'Kamigami': '诸神字幕组'};
      for (final e in same.entries) {
        expect(moGroupKey([e.key]), moGroupKey([e.value]), reason: e.key);
      }
      expect(moGroupAliases, hasLength(same.length + 1));
      // 别的组不受影响。
      expect(moGroupKey(['LoliHouse']), isNot(moGroupKey(['喵萌奶茶屋'])));
    });
  });

  group('卡片上的名字', () {
    Future<void> pump(WidgetTester t, String name, double width) => t.pumpWidget(MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: Align(alignment: Alignment.topLeft, child: SizedBox(width: width, child: MoSourceGroupName(name)))),
        ));

    testWidgets('联名一个组一行，「&」跟在前一个组后面；放得下时不出悬停', (t) async {
      await pump(t, '喵萌奶茶屋 & LoliHouse', 200);
      expect(find.text('喵萌奶茶屋 &'), findsOneWidget);
      expect(find.text('LoliHouse'), findsOneWidget);
      expect(find.byType(Tooltip), findsNothing);
    });

    testWidgets('一行放不下就省略，悬停写全名；不是联名的照旧折行', (t) async {
      const name = 'Moonlight Encoders Workshop & 星落时分字幕组';
      await pump(t, name, 120);
      expect(find.text('Moonlight Encoders Workshop &'), findsOneWidget);
      final tips = t.widgetList<Tooltip>(find.byType(Tooltip)).toList();
      expect(tips, isNotEmpty);
      expect(tips.every((x) => x.message == name), isTrue);
      final line = t.widget<Text>(find.text('Moonlight Encoders Workshop &'));
      expect((line.maxLines, line.overflow), (1, TextOverflow.ellipsis));

      await pump(t, 'Moonlight Encoders Workshop', 120);
      expect(t.widget<Text>(find.text('Moonlight Encoders Workshop')).maxLines, isNull);
      expect(find.byType(Tooltip), findsNothing);
    });
  });

  group('版本表', () {
    test('联名单独一张卡「喵萌奶茶屋 & LoliHouse」，记着在蜜柑 370 下面；LoliHouse 拆空了不显示', () {
      final groups = _groups(_page());
      expect([for (final g in groups) g.name], ['喵萌奶茶屋', '喵萌奶茶屋 & LoliHouse']);
      final joint = groups[1];
      expect((joint.joint, joint.mikanSource, joint.mikanGroupId, joint.siteOnly, joint.hasMore), (true, 370, 370, false, true));
      expect(joint.id, isNegative, reason: '和蜜柑的组号分开');
      expect(joint.rows.single.episodes.map((e) => e.row.title).every((t) => t.startsWith('[喵萌奶茶屋&LoliHouse]')), isTrue);
      expect(groups[0].rows.single.episodes.every((e) => e.row.title.startsWith('[喵萌奶茶屋]')), isTrue);
    });

    test('LoliHouse 自己也发了：LoliHouse 的卡留着，只放它自己发的', () {
      final groups = _groups(_page(loliSolo: true));
      expect([for (final g in groups) g.name], ['喵萌奶茶屋', 'LoliHouse', '喵萌奶茶屋 & LoliHouse']);
      final lh = groups.firstWhere((g) => g.id == 370);
      expect(lh.rows.expand((r) => r.episodes).every((e) => e.row.title.startsWith('[LoliHouse]')), isTrue);
    });

    test('两个组下面都列了同一份联名：只有一张联名卡，一集一条', () {
      final groups = _groups(_page(jointInBoth: true));
      final joints = groups.where((g) => g.joint).toList();
      expect(joints, hasLength(1));
      expect(joints.single.rows.single.episodes, hasLength(3));
    });

    test('动漫花园、ACG.RIP 的联名（中文名、英文名写的）并进联名那张卡；蜜柑没有这部时自己一张，名字一样', () {
      MoSiteRelease rel(MoReleaseSite site, String group, int ep) => MoSiteRelease(
          site: site, title: '[$group] $_show - ${ep.toString().padLeft(2, '0')} $_jointSpec', infoHash: _h(site == MoReleaseSite.dmhy ? 'd' : 'e', ep));
      final sites = [
        MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.ok, releases: [rel(MoReleaseSite.dmhy, '喵萌奶茶屋&LoliHouse', 4)]),
        MoSiteVersionsResult(MoReleaseSite.acgrip, MoSiteVersionsState.ok, releases: [rel(MoReleaseSite.acgrip, 'Nekomoe kissaten&LoliHouse', 5)]),
      ];
      final m = moMergeVersions(_page(), sites);
      final groups = m.groups.where((g) => !g.misc).toList();
      expect([for (final g in groups) g.name], ['喵萌奶茶屋', '喵萌奶茶屋 & LoliHouse']);
      final joint = groups[1];
      expect(joint.mikanSource, 370);
      expect([for (final e in joint.rows.single.episodes) e.episode], containsAll([1.0, 2.0, 3.0, 4.0, 5.0]));
      expect(joint.sources, {'mikan', 'dmhy', 'acgrip'});

      final alone = moMergeVersions(null, sites).groups.where((g) => !g.misc).toList();
      expect([for (final g in alone) (g.name, g.siteOnly)], [('喵萌奶茶屋 & LoliHouse', true)]);
      expect(alone.single.id, joint.id, reason: '同一个联名同一个组号');
    });
  });

  group('订阅的规则', () {
    MoRule rule({bool feedGroups = false, bool feedScoped = true, List<String> groups = const ['喵萌奶茶屋 & LoliHouse']}) =>
        MoRule(id: 'r', followId: 'f', groups: groups, feedScoped: feedScoped, feedGroups: feedGroups, createdAt: now, updatedAt: now);

    test('从联名卡订的：订阅源里只要联名的（LoliHouse 自己发的、喵萌奶茶屋自己发的都不要）；存成 3，读回来一样', () {
      final adds = [for (final c in moEvaluateRule(rule(feedGroups: true), _entries())) if (c.willAdd) c.entry.item.title];
      expect(adds, hasLength(2));
      expect(adds.every((t) => t.startsWith('[喵萌奶茶屋&LoliHouse]')), isTrue);
      final back = MoRule.fromRow(rule(feedGroups: true).toRow());
      expect((rule(feedGroups: true).toRow()['feed_scoped'], back.feedScoped, back.feedGroups, back.subjectScoped), (3, true, true, false));
      // 以前从组卡订的照旧：订阅源里的都算。
      expect(rule(groups: const ['LoliHouse']).toRow()['feed_scoped'], 1);
      expect(MoRule.fromRow(rule(groups: const ['LoliHouse']).toRow()).feedGroups, isFalse);
      expect([for (final c in moEvaluateRule(rule(groups: const ['LoliHouse']), _entries())) if (c.willAdd) c].length, greaterThan(2));
    });

    test('粘贴的、按番剧认的规则写联名的名字：整个对上才算；写单个组的照旧（联名里有这个组也算）', () {
      MoReleaseName r(String group) => moReleaseOfTitle('[$group] $_show - 07 $_jointSpec');
      final pasted = rule(feedScoped: false);
      expect(moRuleGroupMatches(pasted, r('喵萌奶茶屋&LoliHouse')), isTrue);
      expect(moRuleGroupMatches(pasted, r('Nekomoe kissaten&LoliHouse')), isTrue);
      expect(moRuleGroupMatches(pasted, r('LoliHouse')), isFalse);
      expect(moRuleGroupMatches(pasted, r('喵萌奶茶屋')), isFalse);
      expect(moRuleGroupMatches(rule(feedScoped: false, groups: const ['LoliHouse']), r('喵萌奶茶屋&LoliHouse')), isTrue);
      final site = MoRule(id: 'r', followId: 'f', groups: const ['喵萌奶茶屋 & LoliHouse'], subjectScoped: true, createdAt: now, updatedAt: now);
      expect(moRuleGroupMatches(site, r('喵萌奶茶屋&LoliHouse')), isTrue);
      expect(moRuleGroupMatches(site, r('Nekomoe kissaten&LoliHouse')), isTrue);
      expect(moRuleGroupMatches(site, r('喵萌奶茶屋')), isFalse);
    });

    test('订阅源里一条联名的组名写「喵萌奶茶屋 & LoliHouse」，不只写第一个组', () {
      final joint = _entries().firstWhere((e) => e.release.groups.length > 1);
      expect(joint.groupName, '喵萌奶茶屋 & LoliHouse');
      expect(joint.group, '喵萌奶茶屋', reason: '记录里存的照旧');
    });
  });

  group('订阅（数据库）', () {
    late Directory dir;
    late MoFeedStore store;
    late http.Client client;
    late MoMikanClient mikan;
    const subject = MoBgmCatalogItem(id: 900106, name: 'Kusuriya no Hitorigoto', nameCn: '药屋少女的呢喃', eps: 24);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mo_joint');
      store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
      client = MockClient((r) async {
        if (r.url.path == '/RSS/Bangumi' || r.url.host == 'rss.example.test') return http.Response.bytes(utf8.encode(_rss), 200);
        return http.Response('', 404);
      });
      mikan = MoMikanClient(client: () => client, host: () => 'mikan.example.test', clock: () => now, delay: (_) async {});
    });

    tearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });

    /// 摩多启动一次：从同一个库读订阅源和订阅。
    Future<({MoFeeds feeds, MoSubscriptions subs, MoDiscoverVersions v})> start() async {
      final feeds = MoFeeds(
          secrets: MoSecretStore.memory(), store: () async => store, client: MoFeedClient(client: client), clock: () => now,
          siteGate: MoMikanFeedGate(() async => mikan));
      final dl = _Dl();
      final subs = MoSubscriptions(feeds: feeds, downloads: dl, store: () async => store, clock: () => now);
      await feeds.load();
      await subs.load();
      final v = MoDiscoverVersions(
        client: mikan,
        matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {900106: 4106}), cache: MoMemoryBangumiCache()),
        downloads: dl,
        subs: subs,
        feeds: feeds,
      );
      return (feeds: feeds, subs: subs, v: v);
    }

    test('装新版以前在 LoliHouse（370）那张卡订的：新版里自动挂到联名卡下，不用重订；再点订阅还是那一条', () async {
      // 旧版本从 LoliHouse 那张卡订时写进库的：370 的订阅源，按订阅源认、组写 LoliHouse。
      final before = await start();
      final feed = await before.feeds.addSite(mikan.rssUrl(4106, 370), origin: MoMikanFeedGate.origin, siteKey: 'mikan:4106:370', siteName: 'LoliHouse');
      final old = await before.subs.create(
          title: '药屋少女的呢喃', subjectId: subject.id, feedIds: [feed.id], aliases: const ['药屋少女的呢喃'], groups: const ['LoliHouse'],
          resolutions: const ['1080p'], feedScoped: true);
      final rows = await store.db.query('rules', where: 'id = ?', whereArgs: [old.id]);
      expect(rows.single['feed_scoped'], 1);

      // 新版启动。
      final after = await start();
      final groups = _groups(_page());
      final joint = groups.firstWhere((g) => g.joint), neko = groups.firstWhere((g) => g.id == 382);
      expect(after.v.subscriptionOf(subject.id, joint, 4106, all: groups)?.id, old.id);
      expect(after.v.subscriptionOf(subject.id, neko, 4106, all: groups), isNull);
      final again = await after.v.subscribe(subject, 4106, joint, row: joint.rows.single, all: groups);
      expect(again.id, old.id);
      expect(after.subs.subscriptions, hasLength(1));
      // 订阅框里那一行写联名的名字。
      final row = moSubRowsOf(after.subs.byId(old.id)!, after.subs).on.single;
      expect(row.found(joint, const []).name, '喵萌奶茶屋 & LoliHouse');
    });

    test('LoliHouse 自己也发了的番：从联名卡订一条新的（370 的订阅源、按联名筛），和 LoliHouse 那张卡的各是各的', () async {
      final s = await start();
      final groups = _groups(_page(loliSolo: true));
      final joint = groups.firstWhere((g) => g.joint), lh = groups.firstWhere((g) => g.id == 370);
      final j = await s.v.subscribe(subject, 4106, joint, row: joint.rows.single, all: groups);
      expect((j.rule.feedScoped, j.rule.feedGroups), (true, true));
      expect(j.rule.groups, ['喵萌奶茶屋 & LoliHouse']);
      final feed = s.feeds.view(j.rule.feedIds.single)!.feed;
      expect((feed.origin, feed.siteKey), ('site:mikan', 'mikan:4106:370'));
      expect(s.v.subscriptionFor(4106, 370), isNull, reason: '联名那条不算 LoliHouse 的');
      expect(s.v.subscriptionOf(subject.id, lh, 4106, all: groups), isNull);
      expect(s.v.subscriptionOf(subject.id, joint, 4106, all: groups)?.id, j.id);
      final adds = [for (final c in await s.subs.dryRun(j)) if (c.willAdd) c.entry.item.title];
      expect(adds, hasLength(2));
      expect(adds.every((t) => t.startsWith('[喵萌奶茶屋&LoliHouse]')), isTrue);

      final l = await s.v.subscribe(subject, 4106, lh, row: lh.rows.first, all: groups);
      expect(l.id, isNot(j.id));
      expect(l.rule.feedIds, j.rule.feedIds, reason: '共用 370 的订阅源');
      expect(l.rule.feedGroups, isFalse);
      expect(s.v.subscriptionOf(subject.id, lh, 4106, all: groups)?.id, l.id);
      expect(s.v.subscriptionOf(subject.id, joint, 4106, all: groups)?.id, j.id);
      // 重启以后照样认得。
      final again = await start();
      expect(again.v.subscriptionOf(subject.id, joint, 4106, all: groups)?.id, j.id);
      expect(again.v.subscriptionOf(subject.id, lh, 4106, all: groups)?.id, l.id);
    });

    test('粘贴的订阅源：联名单独一行「喵萌奶茶屋 & LoliHouse」，不挂在喵萌奶茶屋下面', () async {
      final s = await start();
      final f = await s.feeds.add('https://rss.example.test/feed?key=abc');
      final rows = moPastedRows(s.subs, const ['药屋少女的呢喃'], {f.id}, groups: const ['喵萌奶茶屋']);
      final by = {for (final r in rows) r.name: r.entries.length};
      expect(by, {'喵萌奶茶屋': 1, '喵萌奶茶屋 & LoliHouse': 2, 'LoliHouse': 1});
    });
  });
}
