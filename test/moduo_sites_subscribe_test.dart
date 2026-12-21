import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 从番剧页订阅动漫花园、ACG.RIP 的组（按番剧认的规则），以及发布标题里 ` / ` 的老问题
/// （老订阅按旧结果存的别名两种都认，不做数据迁移）。
String _st(String name) => File('test/fixtures/sites/$name').readAsStringSync();

List<MoFeedEntry> _entries(String rss) => [for (final g in moGroupFeedItems(const MoFeedParser().parse(rss).items)) ...g.entries];

MoFeedEntry _e(String title, {String? category}) {
  final it = MoFeedItem(title: title, magnet: 'magnet:?xt=urn:btih:${(title.hashCode.abs().toString() * 8).substring(0, 40)}', category: category);
  return MoFeedEntry(item: it, release: moReleaseOfTitle(title));
}

MoBgmEpisode _ep(double sort) => MoBgmEpisode(id: sort.toInt(), type: 0, sort: sort);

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
  final now = DateTime(2026, 11, 24, 12);

  group('发布标题里的 ` / `（老问题）', () {
    test('两个站的样本：按文件名解析时 108 条里 84 条认不出字幕组；改了以后都认得出，中文名也在', () {
      final all = [..._entries(_st('dmhy-rss-search.xml')), ..._entries(_st('acgrip-rss-search.xml')), ..._entries(_st('acgrip-rss-search-p2.xml'))];
      expect(all, hasLength(108));
      final oldNoGroup = all.where((e) => MoWorkInfo.of(e.item.title, const []).release.groups.isEmpty).length;
      expect(oldNoGroup, 84);
      expect(all.every((e) => e.release.groups.isNotEmpty), isTrue);
      expect(all.every((e) => e.workTitle == '某暗部的少女共栖' || e.workTitle == '某暗部的少女共棲'), isTrue);
    });

    test('预览按作品归组：同一部番简繁写法、不同组的写法归成一组', () {
      final groups = moGroupFeedItems(const MoFeedParser().parse(_st('dmhy-rss-search.xml')).items);
      expect(groups.where((g) => g.title != null), hasLength(1));
      expect(groups.first.entries, hasLength(54));
    });

    test('按旧结果存的规则改完照样合：别名是旧的（只剩罗马音）也认；字幕组以前认不出、现在认得出', () {
      final entries = _entries(_st('dmhy-rss-search.xml'));
      // 以前从预览建的规则：作品名是按文件名解析出来的「Toaru Anbu no Item」，没有选字幕组。
      final old = MoRule(id: 'r', followId: 'f', aliases: const ['Toaru Anbu no Item'], createdAt: now, updatedAt: now);
      final before = [for (final e in entries) if (MoWorkInfo.of(e.item.title, const []).release.title == 'Toaru Anbu no Item') e];
      final checks = moEvaluateRule(old, entries);
      expect(checks.length, greaterThanOrEqualTo(before.length), reason: '以前认得的现在都还认得');
      for (final e in before) {
        expect(checks.any((c) => identical(c.entry, e)), isTrue, reason: e.item.title);
      }
      // 用新名字（中文名）建的规则也认；字幕组按标题认得出了。
      final fresh = MoRule(id: 'r', followId: 'f', aliases: const ['某暗部的少女共栖'], groups: const ['LoliHouse'], createdAt: now, updatedAt: now);
      final adds = [for (final c in moEvaluateRule(fresh, entries)) if (c.willAdd) c.entry];
      expect(adds, isNotEmpty);
      expect(adds.every((e) => e.item.title.startsWith('[LoliHouse]')), isTrue);
    });

    test('蜜柑的订阅（按订阅源认）照旧：自动下载的「别的番」检查认老别名', () {
      final entries = _entries(_st('dmhy-rss-search.xml')).where((e) => e.item.title.startsWith('[LoliHouse]')).toList();
      final rule = MoRule(id: 'r', followId: 'f', aliases: const ['Toaru Anbu no Item'], feedScoped: true, createdAt: now, updatedAt: now);
      expect(moAutoTooWide(rule, entries), isNull);
    });
  });

  group('按番剧认的规则（别的资源站）', () {
    List<MoFeedEntry> load(String name) => [
          for (final l in File('test/fixtures/sites/titles-$name.tsv').readAsLinesSync())
            if (l.contains('\t')) _e(l.split('\t')[1]),
        ];
    MoRule rule({List<String> groups = const ['喵萌奶茶屋'], List<String> aliases = const ['葬送的芙莉莲', '葬送のフリーレン']}) =>
        MoRule(id: 'r', followId: 'f', aliases: aliases, groups: groups, subjectScoped: true, createdAt: now, updatedAt: now);

    test('存法：feed_scoped 是 2，读回来是按番剧认，不是按订阅源认', () {
      final r = MoRule.fromRow(rule().toRow());
      expect(r.toRow()['feed_scoped'], 2);
      expect((r.subjectScoped, r.feedScoped, r.siteRule), (true, false, true));
      expect(MoRule.fromRow(MoRule(id: 'r', followId: 'f', feedScoped: true, createdAt: now, updatedAt: now).toRow()).subjectScoped, isFalse);
    });

    test('订阅匹配到的 = 番剧页那个组列出来的：芙莉莲第一季、喵萌奶茶屋；第二季、剧场版、别的组不算', () {
      final entries = load('frieren');
      final chapters = [for (var i = 1; i <= 28; i++) _ep(i.toDouble())];
      // 不合规则的（别的组）也会列出来、标成跳过：只看合规则的。
      final checks = [
        for (final c in moEvaluateRule(rule(), entries, library: MoLibraryEpisodes(numbers: const {}, chapters: chapters)))
          if (c.skip != MoSkipReason.notMatching) c,
      ];
      expect(checks, isNotEmpty);
      for (final c in checks) {
        expect(c.entry.item.title, contains('喵萌奶茶屋'));
        expect(c.entry.item.title.contains('第二季'), isFalse);
      }
      // 每一条都是番剧页筛选会列出来的。
      final m = moSubjectNamesOfRule(rule(), chapters);
      expect(checks.every((c) => m.matches(moSiteReleaseOfEntry(c.entry))), isTrue);
      // 接着编号的第二季（喵萌的 [29-38]）不算第一季。
      expect(checks.where((c) => c.entry.item.title.contains('[29-38]')), isEmpty);
      // 第二季的订阅只认第二季的。
      final s2 = [
        for (final c in moEvaluateRule(rule(aliases: const ['葬送的芙莉莲 第二季']), entries,
            library: MoLibraryEpisodes(numbers: const {}, chapters: [for (var i = 29; i <= 38; i++) _ep(i.toDouble())])))
          if (c.skip != MoSkipReason.notMatching) c,
      ];
      expect(s2, isNotEmpty);
      expect(s2.every((c) => c.entry.item.title.contains('喵萌奶茶屋')), isTrue);
    });

    test('认不出作品名的不算；音乐分类的不算；联合组的名字照样对上', () {
      final r = rule(groups: const ['喵萌奶茶屋&LoliHouse'], aliases: const ['药屋少女的呢喃 第二季']);
      final lib = MoLibraryEpisodes(numbers: const {}, chapters: [for (var i = 25; i <= 48; i++) _ep(i.toDouble())]);
      final checks = moEvaluateRule(r, [
        _e('[喵萌奶茶屋&LoliHouse] 药师少女的独语 / 药屋少女的呢喃 / Kusuriya no Hitorigoto - 27 [WebRip 1080p HEVC-10bit AAC][简繁日内封字幕]'),
        _e('[喵萌奶茶屋&LoliHouse] 某别的番 - 27 [WebRip 1080p]'),
        _e('[喵萌奶茶屋&LoliHouse] 药屋少女的呢喃 第二季 OP [FLAC]', category: '音樂'),
      ], library: lib);
      // 别的番、音乐分类的连「不合规则」都不列（不是这部番）。
      expect(checks.map((c) => c.entry.item.title), [contains('Kusuriya no Hitorigoto - 27')]);
      expect(checks.single.willAdd, isTrue);
    });

    test('自动下载不做蜜柑那种「别的番」检查（已经按番剧筛过）', () {
      final entries = load('frieren').where((e) => e.item.title.contains('喵萌')).toList();
      expect(moAutoTooWide(rule(), entries), isNull);
    });
  });

  group('订阅源闸门：一组，各管各的', () {
    test('三个站的闸门都接上，按 origin 找；同一个不重复接', () {
      final feeds = MoFeeds(secrets: MoSecretStore.memory());
      feeds.addSiteGate(MoMikanFeedGate(() async => throw UnimplementedError()));
      for (final s in MoReleaseSite.values) {
        feeds.addSiteGate(MoSiteFeedGate(s, () async => throw UnimplementedError()));
        feeds.addSiteGate(MoSiteFeedGate(s, () async => throw UnimplementedError()));
      }
      expect(feeds.siteGates, hasLength(3));
      MoFeed f(String origin) => MoFeed(id: origin, host: 'h', secretKey: 'k', origin: origin, createdAt: now, updatedAt: now);
      expect(feeds.siteGates.where((g) => g.handles(f('site:dmhy'))), hasLength(1));
      expect(feeds.siteGates.where((g) => g.handles(f('site:acgrip'))), hasLength(1));
      expect(feeds.siteGates.where((g) => g.handles(f('site:mikan'))), hasLength(1));
      expect(feeds.siteGates.where((g) => g.handles(f('manual'))), isEmpty);
    });
  });

  group('从番剧页订阅别的资源站的组', () {
    late Directory dir;
    late MoFeedStore store;
    late MoFeeds feeds;
    late MoSubscriptions subs;
    late MoDiscoverVersions v;
    late List<Uri> dmhyRequests;

    setUp(() async {
      moSiteFilterInline = true;
      dir = await Directory.systemTemp.createTemp('mo_sites_sub');
      store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
      dmhyRequests = [];
      final dmhyHttp = MockClient((r) async {
        dmhyRequests.add(r.url);
        return http.Response.bytes(utf8.encode(_st('dmhy-rss-search.xml')), 200, headers: {'content-type': 'application/xml'});
      });
      final mikanHttp = MockClient((r) async => http.Response('', 404));
      final mikan = MoMikanClient(client: () => mikanHttp, host: () => 'mikan.test', clock: () => now, delay: (_) async {});
      final dmhy = MoSiteClient(MoReleaseSite.dmhy, client: () => dmhyHttp, host: () => 'dmhy.test', clock: () => now, delay: (_) async {});
      final acg = MoSiteClient(MoReleaseSite.acgrip,
          client: () => MockClient((_) async => http.Response.bytes(utf8.encode(_st('acgrip-rss-none.xml')), 200)),
          host: () => 'acg.test',
          clock: () => now,
          delay: (_) async {});
      feeds = MoFeeds(secrets: MoSecretStore.memory(), store: () async => store, client: MoFeedClient(client: dmhyHttp), clock: () => now);
      feeds.addSiteGate(MoSiteFeedGate(MoReleaseSite.dmhy, () async => dmhy));
      subs = MoSubscriptions(feeds: feeds, downloads: _Dl(), store: () async => store, clock: () => now);
      await subs.load();
      v = MoDiscoverVersions(
        client: mikan,
        matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {}), cache: MoMemoryBangumiCache()),
        downloads: _Dl(),
        subs: subs,
        feeds: feeds,
        siteClients: {MoReleaseSite.dmhy: dmhy, MoReleaseSite.acgrip: acg},
      );
    });

    tearDown(() async {
      moSiteFilterInline = false;
      await store.db.close();
      await dir.delete(recursive: true);
    });

    const subject = MoBgmCatalogItem(id: 537738, name: 'とある暗部の少女共棲', nameCn: '某暗部的少女共栖', eps: 12);

    test('建好站点订阅源（这个站搜这部番的 RSS）、追番和按番剧认的规则；同一个组只建一次；同一部番两个组共用一个订阅源', () async {
      final site = await v.siteVersions(subject, MoReleaseSite.dmhy);
      final groups = moMergeVersions(null, [site]).groups;
      final lh = groups.firstWhere((g) => g.name == 'LoliHouse');
      expect(MoDiscoverVersions.siteToSubscribe(lh, {MoReleaseSite.dmhy: site}), MoReleaseSite.dmhy);
      final sub = await v.subscribeSite(subject, site, lh, row: lh.rows.first);
      final r = sub.rule;
      expect((r.subjectScoped, r.feedScoped), (true, false));
      expect(r.groups, ['LoliHouse']);
      expect(r.aliases, ['某暗部的少女共栖', 'とある暗部の少女共棲']);
      expect(r.auto, isFalse);
      expect(r.totalCap, MoRule.defaultTotalCap);
      final feed = feeds.bySiteKey('dmhy:kw:某暗部的少女共栖')!;
      expect((feed.origin, feed.siteName), ('site:dmhy', '某暗部的少女共栖 · 动漫花园'));
      expect(r.feedIds, [feed.id]);
      // 地址：这个站的搜索 RSS（经过闸门，主机换成设置里的）。
      expect(dmhyRequests.last.path, '/topics/rss/rss.xml');
      expect(dmhyRequests.last.queryParameters['keyword'], '某暗部的少女共栖');
      // 同一个组再订：还是那条。
      expect((await v.subscribeSite(subject, site, lh, row: lh.rows.first)).id, sub.id);
      expect(v.siteSubscriptionFor(MoReleaseSite.dmhy, '某暗部的少女共栖', 'LoliHouse')?.id, sub.id);
      // 另一个组：新订阅，同一个订阅源。
      final tsdm = groups.firstWhere((g) => g.name.startsWith('TSDM'));
      final sub2 = await v.subscribeSite(subject, site, tsdm, row: tsdm.rows.first);
      expect(sub2.id, isNot(sub.id));
      expect(sub2.rule.feedIds, [feed.id]);
      expect(feeds.feeds.where((f) => f.feed.isSite), hasLength(1));
    });

    test('订阅源删掉了的照原来的站和组建回来；自己粘贴的建不回来，原样留着', () async {
      final site = await v.siteVersions(subject, MoReleaseSite.dmhy);
      final lh = moMergeVersions(null, [site]).groups.firstWhere((g) => g.name == 'LoliHouse');
      final sub = await v.subscribeSite(subject, site, lh, row: lh.rows.first);
      expect(await v.reviveFeeds(sub.rule), sub.rule.feedIds, reason: '还在的不动');
      final old = sub.rule.feedIds.single;
      await feeds.remove(old);
      dmhyRequests.clear();
      final ids = await v.reviveFeeds(sub.rule);
      expect(ids.single, isNot(old));
      expect(feeds.bySiteKey('dmhy:kw:某暗部的少女共栖')!.id, ids.single);
      expect(dmhyRequests.last.queryParameters['keyword'], '某暗部的少女共栖');
      await subs.updateRule(sub.rule.copyWith(feedIds: ids));
      expect(moRuleStale(subs.byId(sub.id)!.rule, feeds), isFalse);
      expect(await v.reviveFeeds(sub.rule.copyWith(feedIds: const ['没有这个'])), ['没有这个']);
    });

    test('在动漫花园订的组：蜜柑上也有了、或者别的站上的同一个组，都算订着；别的番的不算', () async {
      final site = await v.siteVersions(subject, MoReleaseSite.dmhy);
      final show = MoShowVersions.of(null, {MoReleaseSite.dmhy: site}, single: false);
      final lh = show.groups.firstWhere((g) => g.name == 'LoliHouse');
      expect(MoDiscoverVersions.canSubscribe(lh, show), isTrue);
      expect(v.subscriptionOf(subject.id, lh, null), isNull);
      final now = DateTime(2026, 12, 18);
      final sub = await v.subscribeGroup(subject, show, lh,
          MoRule(id: 'd', followId: 'd', resolutions: const ['1080p'], mustNot: const ['合集'], totalCap: 12, createdAt: now, updatedAt: now));
      expect((sub.rule.subjectScoped, sub.rule.resolutions.single, sub.rule.mustNot.single, sub.rule.totalCap), (true, '1080p', '合集', 12));
      expect(v.subscriptionOf(subject.id, lh, null)?.id, sub.id);
      const onMikan = MoVersionGroup(id: 77, name: 'LoliHouse', rows: []);
      expect(v.subscriptionOf(subject.id, onMikan, 4061)?.id, sub.id);
      expect(v.subscriptionOf(subject.id + 1, lh, null), isNull);
      expect(v.subscriptionOf(subject.id, const MoVersionGroup(id: 78, name: '别的组', rows: []), 4061), isNull);
      expect(MoDiscoverVersions.canSubscribe(onMikan, show), isFalse, reason: '没对上蜜柑');
    });

    test('来源那一行：「动漫花园 · 关键词「…」」；订阅源删掉以后写站名、标成不再更新（订阅留着）', () async {
      final site = await v.siteVersions(subject, MoReleaseSite.dmhy);
      final lh = moMergeVersions(null, [site]).groups.firstWhere((g) => g.name == 'LoliHouse');
      final sub = await v.subscribeSite(subject, site, lh, row: lh.rows.first);
      expect(moRuleSource(sub.rule, feeds), (label: '动漫花园 · 关键词「某暗部的少女共栖」', removed: false));
      expect(moRuleStale(sub.rule, feeds), isFalse);
      await feeds.remove(sub.rule.feedIds.single);
      expect(subs.byId(sub.id), isNotNull, reason: '删订阅源时订阅留着');
      expect(moRuleSource(sub.rule, feeds), (label: '动漫花园', removed: true));
      expect(moRuleStale(sub.rule, feeds), isTrue);
      // 重开以后照样认得（删掉的订阅源从库里读回来）。
      final again = MoFeeds(secrets: MoSecretStore.memory(), store: () async => store, clock: () => now);
      await again.load();
      expect(moRuleSource(sub.rule, again), (label: '动漫花园', removed: true));
    });

    test('「版本来源」里关了这个站：它的订阅源不自动拉，手动刷新当连不上', () async {
      MoReleaseSiteSettings.debugSetEnabled(MoReleaseSite.dmhy, false);
      addTearDown(() => MoReleaseSiteSettings.debugSetEnabled(MoReleaseSite.dmhy, null));
      final gate = MoSiteFeedGate(MoReleaseSite.dmhy, () async => throw UnimplementedError());
      final f = MoFeed(id: 'x', host: 'h', secretKey: 'k', origin: 'site:dmhy', createdAt: now, updatedAt: now);
      expect(gate.blockedUntil(f)!.year, 9999);
      await expectLater(gate.run(f, () async => 'x'), throwsA(isA<MoFeedException>()));
    });

    test('「合集和其他」和蜜柑的组不能这样订', () async {
      final site = await v.siteVersions(subject, MoReleaseSite.dmhy);
      final misc = MoVersionGroup(id: moMiscGroupId, name: '合集和其他', rows: const []);
      expect(MoDiscoverVersions.siteToSubscribe(misc, {MoReleaseSite.dmhy: site}), isNull);
      final mikanGroup = MoVersionGroup(id: 382, name: '喵萌奶茶屋', rows: const []);
      expect(MoDiscoverVersions.siteToSubscribe(mikanGroup, {MoReleaseSite.dmhy: site}), isNull);
    });
  });
}
