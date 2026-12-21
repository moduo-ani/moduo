import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 版本表、蜜柑客户端和对照、选集下载。只用页面样本和假服务，不联网。
String _f(String name) => File('test/fixtures/mikan/$name').readAsStringSync();

class _Mikan {
  final requests = <String>[];
  int status = 200;
  bool down = false;
  final Map<String, String> pages = {
    '/Home/Bangumi/4061': _f('bangumi-multi-4061.html'),
    '/Home/Bangumi/4121': _f('bangumi-single-4121.html'),
    '/Home/Bangumi/3141': _f('bangumi-long-3141.html'),
    '/Home/Bangumi/3821': _f('bangumi-single-4121.html'), // 别的番（bgm 616694）
  };
  late final client = MockClient((r) async {
    requests.add('${r.url.host}${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}');
    if (down) throw const SocketException('down');
    if (status != 200) return http.Response('', status);
    if (r.url.path == '/Home/Search') {
      final q = r.url.queryParameters['searchstr']!;
      return http.Response.bytes(utf8.encode(q.startsWith('葬送') ? _f('search-hits.html') : _f('search-none.html')), 200);
    }
    if (r.url.path == '/Home/ExpandEpisodeTable') return http.Response.bytes(utf8.encode(_f('expand-4061-382.html')), 200);
    final p = pages[r.url.path];
    if (p == null) return http.Response.bytes(utf8.encode(_f('bangumi-long-3141.html')), 404);
    return http.Response.bytes(utf8.encode(p), 200);
  });
}

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  final added = <({String? magnet, List<String>? tags, double? ep})>[];
  List<MoQbitTorrent> list = const [];
  Set<double> library = const {};

  /// 只有另一台摩多上有的。
  Set<double> onPeer = const {};
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => peers ? onPeer : library;
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
  @override
  Future<String?> add({String? magnet, ({String name, List<int> bytes})? torrentFile, String? savePath, bool sequential = false, MoDownloadGuess? guess}) async {
    added.add((magnet: magnet, tags: guess?.tags, ep: guess?.episode));
    return 'h';
  }
}

class _Subs extends MoSubscriptions {
  List<MoItemRecord> recs = const [];
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => recs;
}

void main() {
  group('版本表', () {
    test('4061：每个字幕组按分辨率和版本签名分行，同一集只留修正版号最高的；行按最近更新排', () {
      final page = MoMikanParser.bangumiPage(4061, _f('bangumi-multi-4061.html'));
      final groups = moBuildVersions(page);
      expect(groups.length, page.groups.length);
      for (final g in groups) {
        final keys = g.rows.map((r) => r.key).toSet();
        expect(keys.length, g.rows.length, reason: '同一组里的行不重复');
        for (final r in g.rows.where((r) => !r.batch)) {
          final eps = r.episodes.map((e) => e.episode).toList();
          expect(eps.toSet().length, eps.length, reason: '${g.name} 同一行里同一集只有一条');
          expect(r.latestEpisode, eps.whereType<double>().reduce((a, b) => a > b ? a : b));
        }
      }
      final miao = groups.firstWhere((g) => g.id == 382);
      expect(miao.hasMore, isTrue);
      expect(miao.rows.first.resolution, isNotNull);
    });

    test('合集单独一行（4121 有「01-04 合集」）', () {
      final groups = moBuildVersions(MoMikanParser.bangumiPage(4121, _f('bangumi-single-4121.html')));
      final batch = [for (final g in groups) ...g.rows.where((r) => r.batch)];
      expect(batch, isNotEmpty);
      expect(batch.first.latestEpisode, isNull);
      expect(batch.first.episodes.first.episodeEnd, 4);
    });
  });

  group('蜜柑客户端', () {
    late _Mikan m;
    late MoMemoryBangumiCache cache;
    var now = DateTime(2026, 11, 14, 12);
    MoMikanClient client({bool enabled = true}) => MoMikanClient(
        client: () => m.client, host: () => 'mikan.example.test', cache: cache, enabled: () => enabled, clock: () => now, delay: (_) async {});
    setUp(() {
      m = _Mikan();
      cache = MoMemoryBangumiCache();
      now = DateTime(2026, 11, 14, 12);
    });

    test('地址用设置里的域名；30 分钟内用缓存；404 是没有这部番；关着时不发', () async {
      final c = client();
      final p = await c.bangumi(4061);
      expect(p.value.bgmId, 537738);
      expect(m.requests.single, 'mikan.example.test/Home/Bangumi/4061');
      now = now.add(const Duration(minutes: 20));
      await c.bangumi(4061);
      expect(m.requests, hasLength(1));
      await expectLater(c.bangumi(9), throwsA(isA<MoMikanNotFound>()));
      final off = client(enabled: false);
      await expectLater(off.bangumi(4121), throwsA(isA<MoBangumiDisabled>()));
      expect(m.requests, hasLength(2));
      expect(c.torrentUrl('/Download/20261114/abc.torrent'), 'https://mikan.example.test/Download/20261114/abc.torrent');
    });

    test('对方迟迟不回响应头：按时放弃，算连不上', () async {
      final c = MoMikanClient(
          client: () => _Hang(), host: () => 'mikan.example.test', cache: cache, enabled: () => true, clock: () => now,
          delay: (_) async {}, timeout: const Duration(milliseconds: 50));
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>().having((e) => e.connectivity, 'connectivity', isTrue)));
    });

    test('连不上进冷却，冷却里不发；有缓存时用过期的并写原因', () async {
      final c = client();
      await c.bangumi(4061);
      now = now.add(const Duration(hours: 1));
      m.down = true;
      final stale = await c.bangumi(4061);
      expect((stale.error as MoMikanUnavailable).connectivity, isTrue);
      expect(stale.value.groups, isNotEmpty);
      final n = m.requests.length;
      await expectLater(c.bangumi(4121), throwsA(isA<MoMikanUnavailable>()));
      expect(m.requests.length, n, reason: '冷却里不发');
    });

    test('429：照对方的写法进冷却，亲手重试也要等', () async {
      m.status = 429;
      final c = client();
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>().having((e) => e.status, 'status', 429)));
      final until = c.coolingUntil;
      expect(until, isNotNull);
      m.status = 200;
      c.retryByUser();
      expect(c.coolingUntil, until);
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>()));
      expect(m.requests, hasLength(1), reason: '对方要求的照旧等');
    });

    test('等 60 秒才算超时；超时写日志，写明多久', () async {
      expect(MoMikanClient().timeout, const Duration(seconds: 60));
      expect(MoSiteClient(MoReleaseSite.dmhy).timeout, const Duration(seconds: 60));
      final logs = <String>[];
      final old = debugPrint;
      debugPrint = (s, {wrapWidth}) => logs.add('$s');
      addTearDown(() => debugPrint = old);
      for (final c in [
        MoMikanClient(client: () => _Hang(), host: () => 'mikan.example.test', clock: () => now, delay: (_) async {}, timeout: const Duration(milliseconds: 50)),
      ]) {
        await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>()));
      }
      await expectLater(
          MoSiteClient(MoReleaseSite.dmhy,
                  client: () => _Hang(), host: () => 'dmhy.example.test', clock: () => now, delay: (_) async {}, timeout: const Duration(milliseconds: 50))
              .search('x'),
          throwsA(isA<MoSiteUnavailable>()));
      expect(logs.where((l) => l.contains('超时')), [startsWith('[MoMikan] 没取到：超时'), startsWith('[MoSite] dmhy 没取到：超时')]);
    });

    test('用户亲手重试：自己定的冷却不拦，离上一次失败至少 3 秒；再失败冷却不变长；自动的照旧等', () async {
      final waits = <Duration>[];
      final c = MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', clock: () => now, delay: (d) async { waits.add(d); now = now.add(d); });
      m.down = true;
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>()));
      expect(c.coolingUntil, now.add(const Duration(seconds: 30)));
      var n = c.requestsSent;
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>()));
      expect(c.requestsSent, n, reason: '没说是亲手点的，冷却里不发');

      waits.clear();
      c.retryByUser();
      await expectLater(c.bangumi(4061), throwsA(isA<MoMikanUnavailable>()));
      expect(c.requestsSent, n + 1);
      expect(waits, [const Duration(seconds: 3)], reason: '刚失败完就点，隔 3 秒再发');
      expect(c.coolingUntil, now.add(const Duration(seconds: 30)), reason: '亲手点的失败了，冷却不翻倍');

      now = now.add(const Duration(seconds: 10));
      waits.clear();
      m.down = false;
      c.retryByUser();
      await c.bangumi(4061);
      expect(waits, isEmpty, reason: '已经隔够了，马上发');
      expect(c.coolingUntil, isNull);
      c.retryByUser();
      expect(c.coolingUntil, isNull, reason: '没在冷却，什么都不变');
    });
  });

  group('Bangumi 条目对蜜柑', () {
    late _Mikan m;
    late MoMemoryBangumiCache cache;
    var now = DateTime(2026, 11, 14, 12);
    MoMikanMatcher matcher(Map<int, int> data) => MoMikanMatcher(
          client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', cache: cache, clock: () => now, delay: (_) async {}),
          data: () async => MoBangumiData(data),
          cache: cache,
          clock: () => now,
        );
    setUp(() {
      m = _Mikan();
      cache = MoMemoryBangumiCache();
      now = DateTime(2026, 11, 14, 12);
    });

    test('来源是摩多服务时先用条目里的 sites，在节选表前面；它连不上就照旧', () async {
      MoMikanMatcher withService(Future<int?> Function(int) service) => MoMikanMatcher(
            client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', cache: cache, clock: () => now, delay: (_) async {}),
            data: () async => MoBangumiData(const {537738: 4061}),
            cache: cache,
            service: service,
            clock: () => now,
          );
      expect((await withService((_) async => 9999).match(537738, nameCn: 'x', name: 'y')).id, 9999);
      expect((await withService((_) async => null).match(537738, nameCn: 'x', name: 'y')).id, 4061);
      expect((await withService((_) async => throw const SocketException('x')).match(537738, nameCn: 'x', name: 'y')).id, 4061);
      expect(m.requests, isEmpty);
    });

    test('先查 bangumi-data：查到了不发请求', () async {
      expect((await matcher({537738: 4061}).match(537738, nameCn: 'x', name: 'y')).id, 4061);
      expect(m.requests, isEmpty);
    });

    test('查不到：搜蜜柑，逐个打开候选页，页里的 bgm.tv 链接对得上才算；结果存下来', () async {
      final mt = matcher({});
      // 搜「葬送的芙莉莲」命中 3141（404）和 3821（页里是 bgm 616694）。
      expect((await mt.match(616694, nameCn: '葬送的芙莉莲', name: 'Sousou no Frieren')).id, 3821);
      final n = m.requests.length;
      expect((await mt.match(616694, nameCn: '葬送的芙莉莲', name: 'x')).id, 3821);
      expect(m.requests.length, n, reason: '第二次直接用存下来的');
    });

    test('手动指定的对应排在 bangumi-data 前面，不过期', () async {
      final mt = matcher({616694: 4121});
      await mt.pin(616694, 3821);
      expect(await mt.manualFor(616694), 3821);
      now = now.add(const Duration(days: 400));
      expect((await mt.match(616694, nameCn: 'x', name: 'y')).id, 3821);
      expect(m.requests, isEmpty);
      expect(await mt.manualFor(537738), isNull);
    });

    test('都对不上：返回 null，6 小时内不再搜', () async {
      final mt = matcher({});
      expect((await mt.match(1, nameCn: '没有这部番', name: 'nothing here')).id, isNull);
      final n = m.requests.length;
      expect((await mt.match(1, nameCn: '没有这部番', name: 'nothing here')).id, isNull);
      expect(m.requests.length, n);
      now = now.add(const Duration(hours: 7));
      await mt.match(1, nameCn: '没有这部番', name: 'nothing here');
      expect(m.requests.length, greaterThan(n));
    });

    test('搜索词：中文名、原名和前 8、6、5、4 个字', () {
      expect(MoMikanMatcher.queries('某暗部的少女共栖', 'Toaru Anbu'), ['某暗部的少女共栖', 'Toaru Anbu', '某暗部的少女', '某暗部的少', '某暗部的', 'Toaru An', 'Toaru', 'Toar']);
    });

    test('随应用打包的快照：格式、对照条数', () {
      final d = MoBangumiData.parse(File('assets/moduo/bangumi_data_mikan.json').readAsStringSync());
      expect(d.length, greaterThan(3000));
      expect(d.mikanOf(537738), 4061);
      expect(d.mikanOf(137722), 641);
      expect(d.startOf(425587), DateTime(2024, 5, 4));
      expect(d.startOf(1), isNull);
    });
  });

  group('核对对照表', () {
    late _Mikan m;
    late MoMemoryBangumiCache cache;
    var now = DateTime(2026, 11, 14, 12);
    setUp(() {
      m = _Mikan();
      cache = MoMemoryBangumiCache();
      now = DateTime(2026, 11, 14, 12);
    });

    MoDiscoverVersions versions(Map<int, int> data, {Map<int, String> starts = const {}, Future<int?> Function(int)? service}) {
      final c = MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', cache: cache, clock: () => now, delay: (_) async {});
      return MoDiscoverVersions(
        client: c,
        matcher: MoMikanMatcher(
            client: c, data: () async => MoBangumiData(data, starts: starts), cache: cache, service: service, clock: () => now),
        downloads: _Dl(),
        subs: _Subs(),
      );
    }

    const frieren = MoBgmCatalogItem(id: 616694, name: 'Sousou no Frieren', nameCn: '葬送的芙莉莲');
    List<String> pagesOf(Iterable<String> r) => [for (final x in r) if (x.contains('/Home/Bangumi/')) x.split('/').last];

    test('对得上、或者页上没有链接：照表的用，只取那一页', () async {
      final r = await versions({616694: 3821}).versions(frieren);
      expect((r.state, r.mikanId, r.mappedMissing), (MoVersionsState.ok, 3821, false));
      expect(m.requests, ['mikan.example.test/Home/Bangumi/3821']);
      m.requests.clear();
      m.pages['/Home/Bangumi/4121'] = _f('bangumi-single-4121.html').replaceAll('bgm.tv/subject/', 'bgm.tv/x/');
      final noLink = await versions({7: 4121}).versions(const MoBgmCatalogItem(id: 7, name: 'x', nameCn: '没有这部番'));
      expect((noLink.state, noLink.mikanId), (MoVersionsState.ok, 4121));
      expect(m.requests, ['mikan.example.test/Home/Bangumi/4121']);
    });

    test('页上是别的番：改走搜索，搜到就用搜到的；7 天里不再取那一页', () async {
      final v = versions({616694: 4061});
      final r = await v.versions(frieren);
      expect((r.state, r.mikanId, r.mappedMissing), (MoVersionsState.ok, 3821, false));
      expect(pagesOf(m.requests), containsAllInOrder(['4061', '3821']));
      m.requests.clear();
      now = now.add(const Duration(days: 6));
      expect((await v.versions(frieren)).mikanId, 3821);
      expect(m.requests, ['mikan.example.test/Home/Bangumi/3821']);
    });

    test('判错的满 7 天重新核对：蜜柑改好了链接就又用表的', () async {
      final v = versions({616694: 4061});
      await v.versions(frieren);
      m.pages['/Home/Bangumi/4061'] = m.pages['/Home/Bangumi/3821']!;
      m.requests.clear();
      now = now.add(const Duration(days: 7, minutes: 1));
      expect((await v.versions(frieren)).mikanId, 4061);
      expect(pagesOf(m.requests), ['4061']);
    });

    test('表换了 id：马上用新的，不等 7 天', () async {
      await versions({616694: 4061}).versions(frieren);
      m.requests.clear();
      expect((await versions({616694: 4121}).versions(frieren)).mikanId, 4121);
      expect(pagesOf(m.requests), ['4121']);
    });

    test('搜不到：蜜柑没有，记作「对照取不到」；6 小时里再开不发请求，过了再搜一次，判错的时间不往后延', () async {
      const other = MoBgmCatalogItem(id: 999, name: 'qq', nameCn: '没有这部番');
      final v = versions({999: 4061});
      final r = await v.versions(other);
      expect((r.state, r.mappedMissing, r.mikanId), (MoVersionsState.notOnMikan, true, null));
      m.requests.clear();
      final again = await v.versions(other);
      expect((again.state, again.mappedMissing), (MoVersionsState.notOnMikan, true));
      expect(m.requests, isEmpty);
      now = now.add(const Duration(days: 4));
      await v.versions(other);
      expect(m.requests, isNotEmpty);
      expect(pagesOf(m.requests), isEmpty);
      m.requests.clear();
      now = now.add(const Duration(days: 4));
      await v.versions(other);
      expect(pagesOf(m.requests), ['4061']);
    });

    test('表里的 id 蜜柑上没有（404）：也走搜索', () async {
      final r = await versions({616694: 9999}).versions(frieren);
      expect((r.state, r.mikanId, r.mappedMissing), (MoVersionsState.ok, 3821, false));
    });

    test('搜索时连不上：写连不上，不退回去用错的那一页，也不记成判错', () async {
      final v = versions({616694: 4061});
      await v.mikanClient().then((c) => c.bangumi(4061));
      m.down = true;
      final r = await v.versions(frieren);
      expect(r.state, MoVersionsState.unavailable);
      expect(await cache.read('mikan_map', '616694'), isNull);
    });

    test('手动指定的不核对', () async {
      final v = versions({616694: 3821});
      await v.pin(616694, 4061);
      final r = await v.versions(frieren);
      expect((r.mikanId, r.manual), (4061, true));
      expect(pagesOf(m.requests), ['4061']);
    });

    group('一页对着两个条目', () {
      MoMikanBangumi page(int id, int bgm) => MoMikanBangumi(id: id, title: 'x', bgmId: bgm);
      MoMikanMatcher matcher(MoBangumiData data, {Future<int?> Function(int)? service}) => MoMikanMatcher(
          client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', delay: (_) async {}), data: () async => data, service: service);

      test('随应用的表里现有的几对都算对', () async {
        final mt = matcher(MoBangumiData.parse(File('assets/moduo/bangumi_data_mikan.json').readAsStringSync()));
        for (final (id, a, b) in const [(3343, 488960, 425587), (3464, 425998, 510728), (3712, 519956, 519958)]) {
          expect(await mt.isPageOf(a, id, page(id, b)), isTrue, reason: '$a');
          expect(await mt.isPageOf(b, id, page(id, a)), isTrue, reason: '$b');
        }
      });

      test('差一年的不算：第二季指到了第一季的页；开播日期表里没有时用条目自己的', () async {
        const first = {100: '2025-10-01'};
        expect(await matcher(MoBangumiData(const {100: 50, 200: 50}, starts: const {...first, 200: '2026-10-01'})).isPageOf(200, 50, page(50, 100)), isFalse);
        final mt = matcher(MoBangumiData(const {100: 50}, starts: first), service: (_) async => 50);
        expect(await mt.isPageOf(200, 50, page(50, 100), date: '2026-10-01'), isFalse);
        expect(await mt.isPageOf(200, 50, page(50, 100), date: '2025-11-01'), isTrue);
        expect(await mt.isPageOf(200, 50, page(50, 100)), isTrue, reason: '不知道日期时不比');
      });

      test('那个条目指到别的页、或者哪儿都没有：不算；随应用的表里没有时问摩多服务', () async {
        expect(await matcher(MoBangumiData(const {100: 51})).isPageOf(200, 50, page(50, 100)), isFalse);
        expect(await matcher(MoBangumiData(const {})).isPageOf(200, 50, page(50, 100)), isFalse);
        expect(await matcher(MoBangumiData(const {}), service: (id) async => id == 100 ? 50 : null).isPageOf(200, 50, page(50, 100)), isTrue);
        expect(await matcher(MoBangumiData(const {}), service: (_) async => throw const SocketException('x')).isPageOf(200, 50, page(50, 100)), isFalse);
      });
    });
  });

  group('选集下载和本机状态', () {
    late _Mikan m;
    setUp(() => m = _Mikan());

    MoDiscoverVersions versions(_Dl dl, _Subs subs) => MoDiscoverVersions(
          client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', clock: () => DateTime(2026, 11, 14), delay: (_) async {}),
          matcher: MoMikanMatcher(
            client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', delay: (_) async {}),
            data: () async => MoBangumiData({537738: 4061}),
          ),
          downloads: dl,
          subs: subs,
        );

    test('版本表：对上了就有；对不上、连不上、格式变了各是各的状态', () async {
      final v = versions(_Dl(), _Subs());
      const subject = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: '某暗部的少女共栖');
      expect((await v.versions(subject)).state, MoVersionsState.ok);
      expect((await v.versions(const MoBgmCatalogItem(id: 2, name: 'qq', nameCn: 'qqqqqq'))).state, MoVersionsState.notOnMikan);
      m.pages['/Home/Bangumi/4061'] = _f('bangumi-multi-4061.html').replaceAll('leftbar-nav', 'nav2');
      expect((await v.versions(subject, refresh: true)).state, MoVersionsState.formatChanged);
    });

    test('对照表给的 id 蜜柑上取不到：记作「对照取不到」，搜索行不再标「蜜柑计划收录」；本机记下、重开还在；以后对上了又标', () async {
      SharedPreferences.setMockInitialValues({});
      final v = MoDiscoverVersions(
        client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', clock: () => DateTime(2026, 11, 14), delay: (_) async {}),
        matcher: MoMikanMatcher(
          client: MoMikanClient(client: () => m.client, host: () => 'mikan.example.test', delay: (_) async {}),
          data: () async => MoBangumiData({537738: 4061, 999: 9999}),
        ),
        downloads: _Dl(),
        subs: _Subs(),
      );
      final missing = await v.versions(const MoBgmCatalogItem(id: 999, name: 'x', nameCn: 'y'));
      expect((missing.state, missing.mappedMissing), (MoVersionsState.notOnMikan, true));
      final searched = await v.versions(const MoBgmCatalogItem(id: 2, name: 'qq', nameCn: 'qqqqqq'));
      expect((searched.state, searched.mappedMissing), (MoVersionsState.notOnMikan, false), reason: '搜不到不是对照取不到');

      MoDiscover discover() => MoDiscover(libraryCounts: () async => {}, subs: _Subs(), settings: MoDiscoverSettings(), mikanKnown: () async => {999});
      final d = discover();
      await d.loadMarks();
      expect(d.onMikan(999), isTrue);
      d.noteNotOnMikan(999);
      expect(d.onMikan(999), isFalse);
      await Future<void>.delayed(Duration.zero);
      final again = discover();
      await again.loadMarks();
      expect(again.onMikan(999), isFalse, reason: '本机记下了');
      again.noteOnMikan(999);
      expect(again.onMikan(999), isTrue);
    });

    test('下载：用种子地址（设置里的域名），带 bgm 和 ep 标签；不带别的参数', () async {
      final dl = _Dl();
      final v = versions(dl, _Subs());
      const subject = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: '某暗部的少女共栖');
      final r = await v.versions(subject);
      final row = r.groups.first.rows.first;
      final res = await v.download(subject, row.episodes.take(2).toList());
      expect(res.added, hasLength(2));
      expect(res.failed, isEmpty);
      expect(dl.added.first.magnet, startsWith('https://mikan.example.test/Download/'));
      expect(dl.added.first.tags, containsAll(['moduo', 'bgm:537738']));
      expect(dl.added.first.tags!.any((t) => t.startsWith('ep:')), isTrue);
    });
  });
}

/// 收下请求后一直不回（连响应头都不回）的客户端：测超时管不管整个请求。
class _Hang extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Completer<http.StreamedResponse>().future;
}
