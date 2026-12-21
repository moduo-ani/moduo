import 'dart:async';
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
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/net/mo_site_queue.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 番剧页的版本表并上动漫花园、ACG.RIP。蜜柑用 4061（某暗部的少女共栖，11-14 的页面样本），
/// 两个站用 11-24 的搜索样本（同一部番，多了第 7 集）。
String _mk(String name) => File('test/fixtures/mikan/$name').readAsStringSync();
String _st(String name) => File('test/fixtures/sites/$name').readAsStringSync();

MoMikanBangumi _page() => MoMikanParser.bangumiPage(4061, _mk('bangumi-multi-4061.html'));

List<MoSiteRelease> _rel(MoReleaseSite site, String file, {MoSubjectNames? names}) {
  final all = MoSiteClient(site, host: () => 'x').parseSearch(_st(file)).releases;
  return names == null ? all : all.where(names.matches).toList();
}

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  final added = <String>[];
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => const [];
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => const {};
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
  @override
  Future<String?> add({String? magnet, ({String name, List<int> bytes})? torrentFile, String? savePath, bool sequential = false, MoDownloadGuess? guess}) async {
    added.add(magnet!);
    return 'h';
  }
}

class _Subs extends MoSubscriptions {
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

void main() {
  setUpAll(() => moSiteFilterInline = true);
  tearDownAll(() => moSiteFilterInline = false);

  final toaruNames = MoSubjectNames.of(['某暗部的少女共栖'], episodeCount: 12);

  group('合并（纯函数）', () {
    test('同一条留蜜柑的；标题里的组名对上蜜柑的组就并进去（蜜柑叫别的名字也认）；来源记下来', () {
      final m = moMergeVersions(_page(), [
        MoSiteVersionsResult(MoReleaseSite.acgrip, MoSiteVersionsState.ok, releases: _rel(MoReleaseSite.acgrip, 'acgrip-rss-search.xml', names: toaruNames)),
        MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.ok, releases: _rel(MoReleaseSite.dmhy, 'dmhy-rss-search.xml', names: toaruNames)),
      ]);
      final byId = {for (final g in m.groups) g.id: g};
      // 样本里两个站的组蜜柑上都有，不另起组。
      expect(m.groups.where((g) => g.siteOnly), isEmpty);
      // 蜜柑叫「Nesuto个人发布」、标题写 [NEST]；蜜柑叫「极影字幕社」、标题写【极影字幕·毁片党】：都并进去了。
      expect(byId[1252]!.sources, containsAll(['mikan', 'acgrip']));
      expect(byId[34]!.sources, containsAll(['mikan', 'dmhy']));
      // 蜜柑样本是 11-14 的（到第 6 集），两个站有第 7 集：并进去以后 LoliHouse 更新到第 7 集。
      expect(byId[370]!.rows.first.latestEpisode, 7);
      // 只有蜜柑的组照旧，来源只有蜜柑。
      expect(byId[583]!.sources, {'mikan'});
      // 同一串标题、同一个 infohash 只有一条。
      final titles = <String>[], hashes = <String>[];
      for (final g in m.groups) {
        for (final r in g.rows) {
          for (final e in r.episodes) {
            titles.add(moReleaseTitleKey(e.row.title));
            hashes.add(e.row.infoHash);
          }
        }
      }
      expect(titles.toSet(), hasLength(titles.length));
      expect(hashes.toSet(), hasLength(hashes.length));
      // 并进蜜柑组的别站发布记着（「显示更多」以后再并一次用）。
      expect(m.extraRows[382], isNotEmpty);
    });

    test('花园先于 ACG.RIP（不管传进来的顺序）：两个站同一条标题留花园的（有 infohash）', () {
      final m = moMergeVersions(null, [
        MoSiteVersionsResult(MoReleaseSite.acgrip, MoSiteVersionsState.ok, releases: _rel(MoReleaseSite.acgrip, 'acgrip-rss-search.xml', names: toaruNames)),
        MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.ok, releases: _rel(MoReleaseSite.dmhy, 'dmhy-rss-search.xml', names: toaruNames)),
      ]);
      final lh = m.groups.firstWhere((g) => g.name == 'LoliHouse');
      final ep7 = lh.rows.first.episodes.firstWhere((e) => e.episode == 7);
      expect(ep7.row.site, 'dmhy');
      expect(ep7.row.magnet, startsWith('magnet:'));
      // NEST 只在 ACG.RIP 上：种子地址是完整地址，infohash 是代替键。
      final nest = m.groups.firstWhere((g) => g.name == 'NEST');
      final e = nest.rows.first.episodes.first;
      expect(e.row.site, 'acgrip');
      expect(e.row.torrentPath, startsWith('https://acg.rip/t/'));
      expect(e.row.infoHash, startsWith('acgrip:'));
    });

    test('蜜柑上没有的组另起一组：id 是负数、同一个组每次一样，没有订阅和「显示更多」', () {
      final r = MoSiteRelease(
          site: MoReleaseSite.dmhy, title: '[测试字幕组] 某暗部的少女共栖 - 07 [WebRip 1080p]', magnet: 'magnet:?xt=urn:btih:${'a' * 40}', infoHash: 'a' * 40);
      final m = moMergeVersions(_page(), [MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.ok, releases: [r])]);
      final g = m.groups.firstWhere((g) => g.name == '测试字幕组');
      expect(g.id, isNegative);
      expect(g.id, moSiteGroupId('测试字幕组'));
      expect(g.siteOnly, isTrue);
      expect(g.hasMore, isFalse);
      expect(g.sources, {'dmhy'});
    });

    test('没结果、出错的站不并；什么都没有时是空表', () {
      expect(moMergeVersions(null, [const MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.unavailable)]).groups, isEmpty);
      final m = moMergeVersions(_page(), [const MoSiteVersionsResult(MoReleaseSite.dmhy, MoSiteVersionsState.none)]);
      expect(m.groups.every((g) => g.sources.length == 1 && g.sources.first == 'mikan'), isTrue);
    });

    test('集数范围：用章节缓存里本篇的 sort；没有章节时是 null', () {
      const s = MoBgmCatalogItem(id: 1, name: 'B', nameCn: 'A 第二季', eps: 12);
      MoBgmEpisode ep(double sort, {int type = 0}) =>
          MoBgmEpisode(id: sort.toInt(), type: type, sort: sort, name: '', nameCn: '', airdate: '');
      final f = moSubjectFilterOf(s, [ep(13), ep(24), ep(14), ep(1, type: 1)]);
      expect(f.range, (13.0, 24.0));
      expect(f.names, ['A 第二季', 'B']);
      expect(f.count, 12);
      expect(moSubjectFilterOf(s, null).range, isNull);
    });
  });

  group('一个站的结果', () {
    late List<Uri> sent;
    late http.Response Function(http.Request) reply;
    MoSiteClient client(MoReleaseSite site) => MoSiteClient(site,
        client: () => MockClient((r) async {
              sent.add(r.url);
              return reply(r);
            }),
        host: () => '${site.id}.test',
        delay: (_) async {});

    setUp(() {
      sent = [];
      MoReleaseSiteSettings.debugSetEnabled(MoReleaseSite.dmhy, null);
    });

    test('中文名搜：筛过的是这部番的', () async {
      reply = (_) => http.Response.bytes(utf8.encode(_st('dmhy-rss-search.xml')), 200);
      const s = MoBgmCatalogItem(id: 1, name: 'とある暗部の少女共棲', nameCn: '某暗部的少女共栖', eps: 12);
      final r = await moSiteVersions(client(MoReleaseSite.dmhy), s);
      expect(r.state, MoSiteVersionsState.ok);
      expect(r.releases, hasLength(54));
      expect(r.keyword, '某暗部的少女共栖');
      expect(sent, hasLength(1));
    });

    test('中文名一条都对不上时再用原名搜一次', () async {
      reply = (req) => http.Response.bytes(
          utf8.encode(req.url.queryParameters['keyword'] == 'とある暗部の少女共棲' ? _st('dmhy-rss-search.xml') : _st('dmhy-rss-none.xml')), 200);
      const s = MoBgmCatalogItem(id: 1, name: 'とある暗部の少女共棲', nameCn: '暗部少女', eps: 12);
      final r = await moSiteVersions(client(MoReleaseSite.dmhy), s);
      expect(sent.map((u) => u.queryParameters['keyword']), ['暗部少女', 'とある暗部の少女共棲']);
      expect(r.state, MoSiteVersionsState.ok);
      expect(r.keyword, 'とある暗部の少女共棲');
      expect(r.releases, isNotEmpty);
    });

    test('都搜不到是 none；连不上是 unavailable（带不带「网络设置」照错误）；不是 RSS 是 formatChanged', () async {
      const s = MoBgmCatalogItem(id: 1, name: 'x', nameCn: 'y', eps: 12);
      reply = (_) => http.Response.bytes(utf8.encode(_st('dmhy-rss-none.xml')), 200);
      expect((await moSiteVersions(client(MoReleaseSite.dmhy), s)).state, MoSiteVersionsState.none);
      final down = MoSiteClient(MoReleaseSite.dmhy,
          client: () => MockClient((_) async => throw const SocketException('down')), host: () => 'h.test', delay: (_) async {});
      final r = await moSiteVersions(down, s);
      expect(r.state, MoSiteVersionsState.unavailable);
      expect(r.connectivity, isTrue);
      reply = (_) => http.Response.bytes(utf8.encode('<html>blocked</html>'), 200);
      expect((await moSiteVersions(client(MoReleaseSite.dmhy), s)).state, MoSiteVersionsState.formatChanged);
    });

    test('ACG.RIP 第一页满了有「更早的发布」：取第 2 页接在后面，第 2 页不满就没有下一页', () async {
      reply = (req) => http.Response.bytes(
          utf8.encode(req.url.path.contains('/page/2') ? _st('acgrip-rss-search-p2.xml') : _st('acgrip-rss-search.xml')), 200);
      const s = MoBgmCatalogItem(id: 1, name: 'x', nameCn: '某暗部的少女共栖', eps: 12);
      final c = client(MoReleaseSite.acgrip);
      final r1 = await moSiteVersions(c, s);
      expect(r1.hasMore, isTrue);
      expect(r1.page, 1);
      expect(r1.releases, hasLength(30));
      final r2 = await moSiteVersionsMore(c, s, r1);
      expect(r2.page, 2);
      expect(r2.hasMore, isFalse);
      expect(r2.releases, hasLength(54));
      expect(sent.map((u) => u.path), ['/1.xml', '/1/page/2.xml']);
      expect(await moSiteVersionsMore(c, s, r2), same(r2), reason: '没有下一页就不再发');
    });

    test('「版本来源」关了这个站：不发请求', () async {
      MoReleaseSiteSettings.debugSetEnabled(MoReleaseSite.dmhy, false);
      addTearDown(() => MoReleaseSiteSettings.debugSetEnabled(MoReleaseSite.dmhy, null));
      reply = (_) => http.Response('', 200);
      const s = MoBgmCatalogItem(id: 1, name: 'x', nameCn: 'y', eps: 12);
      expect((await moSiteVersions(client(MoReleaseSite.dmhy), s)).state, MoSiteVersionsState.off);
      expect(sent, isEmpty);
    });
  });

  group('番剧页', () {
    final now = DateTime(2026, 11, 24, 12);
    late _Dl dl;
    late bool acgDown;

    MoDiscoverVersions versions({Map<int, int> data = const {537738: 4061}, bool gateMikan = false, String? dmhyXml}) {
      final mikanHttp = MockClient((r) async {
        if (gateMikan) await Future<void>.delayed(const Duration(seconds: 3));
        if (r.url.path == '/Home/Search') return http.Response.bytes(utf8.encode(_mk('search-none.html')), 200);
        if (r.url.path == '/Home/Bangumi/4061') return http.Response.bytes(utf8.encode(_mk('bangumi-multi-4061.html')), 200);
        return http.Response.bytes(utf8.encode(_mk('bangumi-long-3141.html')), 404);
      });
      final cache = MoMemoryBangumiCache();
      final mikan = MoMikanClient(client: () => mikanHttp, host: () => 'mikan.test', cache: cache, clock: () => now, delay: (_) async {});
      final dmhy = MoSiteClient(MoReleaseSite.dmhy,
          client: () => MockClient((_) async => http.Response.bytes(utf8.encode(dmhyXml ?? _st('dmhy-rss-search.xml')), 200)),
          host: () => 'dmhy.test',
          cache: cache,
          clock: () => now,
          delay: (_) async {});
      final acg = MoSiteClient(MoReleaseSite.acgrip,
          client: () => MockClient((r) async {
                if (acgDown) throw const SocketException('down');
                if (dmhyXml != null) return http.Response.bytes(utf8.encode(_st('acgrip-rss-none.xml')), 200);
                return http.Response.bytes(utf8.encode(_st(r.url.path.contains('/page/2') ? 'acgrip-rss-search-p2.xml' : 'acgrip-rss-search.xml')), 200);
              }),
          host: () => 'acg.test',
          cache: cache,
          clock: () => now,
          delay: (_) async {});
      return MoDiscoverVersions(
        client: mikan,
        matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(data), cache: cache, clock: () => now),
        downloads: dl,
        subs: _Subs(),
        siteClients: {MoReleaseSite.dmhy: dmhy, MoReleaseSite.acgrip: acg},
      );
    }

    Future<void> pump(WidgetTester tester, MoDiscoverVersions v, MoBgmCatalogItem subject, {bool settle = true}) async {
      tester.view.physicalSize = const Size(1440, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: MoDiscoverVersionsSection(subject: subject, versions: v, clock: () => now),
            ),
          ),
        ),
      ));
      if (settle) await tester.pumpAndSettle();
    }

    setUp(() {
      dl = _Dl();
      acgDown = false;
    });

    test('「重试」三个站都不受冷却限制；别的时候打开照旧等', () async {
      var sent = <String>[];
      var down = true;
      http.Client net() => MockClient((r) async {
            sent.add(r.url.host);
            if (down) throw const SocketException('down');
            return http.Response('', 404);
          });
      final mikan = MoMikanClient(client: net, host: () => 'mikan.test', clock: () => now, delay: (_) async {});
      final v = MoDiscoverVersions(
        client: mikan,
        matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {537738: 4061}), clock: () => now),
        downloads: dl,
        subs: _Subs(),
        siteClients: {for (final s in MoReleaseSite.values) s: MoSiteClient(s, client: net, host: () => '${s.id}.test', clock: () => now, delay: (_) async {})},
      );
      const toaru = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: '某暗部的少女共栖', eps: 12);
      Future<List<String>> load({bool refresh = false}) async {
        sent = [];
        await Future.wait([v.versions(toaru, refresh: refresh), for (final s in MoReleaseSite.values) v.siteVersions(toaru, s, refresh: refresh)]);
        return sent..sort();
      }

      expect(await load(), ['acgrip.test', 'dmhy.test', 'mikan.test']);
      expect(await load(), isEmpty, reason: '冷却里，打开页面不发');
      expect(await load(refresh: true), ['acgrip.test', 'dmhy.test', 'mikan.test'], reason: '点「重试」就发');
      expect(await load(), isEmpty, reason: '又失败了，照旧冷却');
      sent = [];
      await expectLater(v.searchMikan('某暗部'), throwsA(isA<MoMikanUnavailable>()));
      expect(sent, ['mikan.test'], reason: '「搜索蜜柑计划」也是亲手点的');
      down = false;
      expect(await load(refresh: true), contains('mikan.test'));
    });

    const toaru = MoBgmCatalogItem(id: 537738, name: 'とある暗部の少女共棲', nameCn: '某暗部的少女共栖', eps: 12);

    testWidgets('三个站并成一张表：组名下面一行写来源（每个组都写）；标题右边写各站的情况，连不上的带「网络设置」', (tester) async {
      acgDown = true;
      await pump(tester, versions(), toaru);
      expect(find.byKey(const ValueKey('mo-ver-group-370')), findsOneWidget);
      Iterable<String> src(int id) =>
          tester.widgetList<Text>(find.descendant(of: find.byKey(ValueKey('mo-ver-src-$id')), matching: find.byType(Text))).map((t) => t.data!);
      expect(src(370), ['蜜柑计划', '动漫花园']);
      expect(src(583), ['蜜柑计划']);
      expect(find.text('ACG.RIP 连不上'), findsOneWidget);
      expect(find.text('刚刚更新'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-ver-sites-net')), findsOneWidget);
      // LoliHouse 有第 7 集了（来自花园）。
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('mo-ver-group-370')),
              matching: find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.endsWith('-ep:7'))),
          findsWidgets);
    });

    testWidgets('蜜柑还没回来时先画别的站的；蜜柑回来以后并进去', (tester) async {
      await pump(tester, versions(gateMikan: true), toaru, settle: false);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // 别的站先到：已经有组了（这时还没有蜜柑的组 id，都是负数）。
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('mo-ver-group--')), findsWidgets);
      expect(find.byKey(const ValueKey('mo-ver-loading')), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-ver-group-370')), findsOneWidget);
      expect(find.text('刚刚更新'), findsOneWidget);
      expect(find.text('蜜柑计划'), findsWidgets);
      // 只列了一部分的组接着取完整列表，这个假站每次都要等 3 秒。
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    // 三个站都不回，等到超时；[reset] 里的站一连就断。
    (MoDiscoverVersions, List<String>) stuck({Set<String> reset = const {}}) {
      final sent = <String>[];
      http.Client net() => MockClient((r) {
            sent.add(r.url.host);
            if (reset.contains(r.url.host)) throw const SocketException('down');
            return Completer<http.Response>().future;
          });
      final mikan = MoMikanClient(client: net, host: () => 'mikan.test', clock: () => now, delay: (_) async {});
      return (
        MoDiscoverVersions(
          client: mikan,
          matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {537738: 4061}), clock: () => now),
          downloads: dl,
          subs: _Subs(),
          siteClients: {for (final s in MoReleaseSite.values) s: MoSiteClient(s, client: net, host: () => '${s.id}.test', clock: () => now, delay: (_) async {})},
        ),
        sent
      );
    }

    testWidgets('等的时候写正在查找，过 10 秒写响应较慢；到 60 秒写响应超时，和连不上分开写', (tester) async {
      final (v, sent) = stuck(reset: {'acgrip.test'});
      await pump(tester, v, toaru, settle: false);
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('蜜柑计划、动漫花园 正在查找'), findsOneWidget);
      expect(find.text('ACG.RIP 连不上'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('蜜柑计划、动漫花园 响应较慢，仍在查找'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-ver-loading')), findsOneWidget);
      await tester.pump(const Duration(seconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('连不上ACG.RIP，蜜柑计划、动漫花园响应超时'), findsOneWidget);
      expect(find.textContaining('响应较慢'), findsNothing);
      expect(find.byKey(const ValueKey('mo-ver-retry')), findsOneWidget);
      expect(sent.toSet(), {'mikan.test', 'dmhy.test', 'acgrip.test'});
    });

    testWidgets('都响应超时：不写连不上、不提代理', (tester) async {
      final (v, _) = stuck();
      await pump(tester, v, toaru, settle: false);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.text('版本来源都响应超时'), findsOneWidget);
      expect(find.text('可重试，或更换站点地址'), findsOneWidget);
      expect(find.textContaining('连不上'), findsNothing);
      expect(find.textContaining('代理'), findsNothing);
    });

    testWidgets('等着的时候离开：取消，不留计时；番剧页给了请求的，翻到别的页签不取消', (tester) async {
      final (v, sent) = stuck();
      await pump(tester, v, toaru, settle: false);
      await tester.pump(const Duration(seconds: 1));
      // 走到这里以后还有 60 秒的计时没停的话，测试框架会报错。
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
      expect((await v.mikanClient()).coolingUntil, isNull);

      final page = MoPageRequests();
      Widget tab(bool sources) => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
              body: SingleChildScrollView(
                  child: sources ? MoDiscoverVersionsSection(subject: toaru, versions: v, clock: () => now, requests: page) : const SizedBox())));
      sent.clear();
      await tester.pumpWidget(tab(true));
      await tester.pump(const Duration(seconds: 1));
      expect(sent..sort(), ['acgrip.test', 'dmhy.test', 'mikan.test']);
      await tester.pumpWidget(tab(false));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(tab(true));
      await tester.pump(const Duration(seconds: 1));
      expect(sent, hasLength(3), reason: '翻回来接着等，不再发');
      page.cancel();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('蜜柑上没有这部番、别的站有：照样列版本，标题右边「蜜柑计划 没有找到」能点（打开搜索蜜柑计划）；别站的组也能订', (tester) async {
      await pump(tester, versions(data: const {}), toaru);
      expect(find.byKey(const ValueKey('mo-ver-none')), findsNothing);
      expect(find.text('蜜柑计划 没有找到'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-ver-mikan-missing')), findsOneWidget);
      expect(find.text('LoliHouse'), findsOneWidget);
      expect(find.text('订阅'), findsWidgets);
      expect(find.textContaining(RegExp(r'^下载 \d+ 集$')), findsWidgets);
    });

    testWidgets('ACG.RIP 第一页满了：那一行有「ACG.RIP 更早的发布」，点了取下一页，取完没有下一页就不再出', (tester) async {
      await pump(tester, versions(), toaru);
      expect(find.text('显示 ACG.RIP 更早的发布'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-ver-more-btn-acgrip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-ver-more-acgrip')), findsNothing);
    });

    testWidgets('别站的发布能下载：花园给磁链，ACG.RIP 给完整的种子地址', (tester) async {
      final v = versions(data: const {});
      await pump(tester, v, toaru);
      // 直接用数据层下载（界面上的选集和蜜柑的一样）。
      final dm = await v.siteVersions(toaru, MoReleaseSite.dmhy);
      final ac = await v.siteVersions(toaru, MoReleaseSite.acgrip);
      final m = moMergeVersions(null, [dm, ac]);
      final nest = m.groups.firstWhere((g) => g.name == 'NEST').rows.first.episodes.first;
      final lh = m.groups.firstWhere((g) => g.name == 'LoliHouse').rows.first.episodes.first;
      final r = await v.download(toaru, [nest, lh]);
      expect(r.failed, isEmpty);
      expect(dl.added, contains(startsWith('https://acg.rip/t/')));
      expect(dl.added, contains(startsWith('magnet:?xt=urn:btih:')));
    });

    String rss(List<(String, String)> items) => '<?xml version="1.0" encoding="utf-8"?><rss version="2.0"><channel><title>t</title>'
        '${[for (final (i, (t, cat)) in items.indexed) '<item><title><![CDATA[$t]]></title><link>http://x/topics/view/$i.html</link>'
            '<pubDate>Sat, 21 Nov 2026 09:25:53 +0800</pubDate><enclosure url="magnet:?xt=urn:btih:${(i + 1).toString() * 40}" length="1" type="application/x-bittorrent" />'
            '<category><![CDATA[$cat]]></category></item>'].join()}</channel></rss>';

    testWidgets('TV 番：认得出是这部番、没有集数的包放在最下面「其他发布」，一条一行、只能下载；音乐分类的不出现', (tester) async {
      final xml = rss([
        ('[测试组] 某暗部的少女共栖 / Toaru Anbu no Item - 03 [WebRip 1080p]', '動畫'),
        ('[测试组] 某暗部的少女共栖 / Toaru Anbu no Item [BDRip 1080p HEVC]', '動畫'),
        ('[某音乐] 某暗部的少女共栖 OP 主题歌 [FLAC]', '音樂'),
      ]);
      await pump(tester, versions(data: const {}, dmhyXml: xml), toaru);
      expect(find.text('其他发布'), findsOneWidget);
      expect(find.text('标题里没有集数，比如 BD、Vol 包和跨季全集，只能手动下载'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-ver-group-$moMiscGroupId')), findsOneWidget);
      // 测试组：按组分的卡片一处，其他发布那一行的组名一处。
      expect(find.text('测试组'), findsNWidgets(2));
      expect(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-$moMiscGroupId')), matching: find.text('订阅')), findsNothing);
      // 最下面：合集和其他在测试组下面。
      final yMisc = tester.getTopLeft(find.byKey(const ValueKey('mo-ver-group-$moMiscGroupId'))).dy;
      final yGroup = tester.getTopLeft(find.text('测试组').first).dy;
      expect(yMisc, greaterThan(yGroup));
      // 一行写来源和原标题；「下载」整条加进下载。
      expect(find.textContaining('动漫花园 · [测试组] 某暗部的少女共栖 / Toaru Anbu no Item [BDRip 1080p HEVC]'), findsOneWidget);
      expect(find.textContaining('FLAC'), findsNothing);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-ver-group-$moMiscGroupId')), matching: find.text('下载')).first);
      await tester.pumpAndSettle();
      expect(dl.added, hasLength(1));
      expect(find.text('下载里已有'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10)); // 提示条自己收起
      await tester.pumpAndSettle();
    });

    testWidgets('剧场版条目：没有集数的发布直接列成版本', (tester) async {
      const movie = MoBgmCatalogItem(id: 99, name: '劇場版 某暗部', nameCn: '某暗部 代号：白', eps: 1, platform: '剧场版');
      final xml = rss([('[甲组] 某暗部 代号：白 / Bou Code White [Movie][BDRip 1080p]', '動畫')]);
      await pump(tester, versions(data: const {}, dmhyXml: xml), movie);
      expect(find.text('甲组'), findsOneWidget);
      expect(find.text('其他发布'), findsNothing);
      expect(find.text('1080p'), findsOneWidget);
    });
  });
}
