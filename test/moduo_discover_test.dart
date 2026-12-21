import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 找番的数据层。假的 Bangumi（MockClient），不联网。

Map<String, Object?> _subject(int id, {int? rank, double? score, String date = '2026-10-04', String platform = 'TV'}) => {
      'id': id,
      'name': 'Name $id',
      'name_cn': '番 $id',
      'date': date,
      'platform': platform,
      'images': {'common': 'https://lain.bgm.tv/pic/cover/c/$id.jpg', 'large': 'https://lain.bgm.tv/pic/cover/l/$id.jpg'},
      'rating': {'rank': rank ?? 0, 'total': 100 + id, 'score': score ?? 7.0},
      'tags': [
        {'name': '原创', 'count': 10},
        {'name': '日常', 'count': 5},
      ],
      'eps': 12,
      'summary': '简介 $id',
    };

String _calendar() => jsonEncode([
      for (var d = 1; d <= 7; d++)
        {
          'weekday': {'en': 'Day', 'cn': '星期$d', 'ja': '', 'id': d},
          'items': [
            {
              'id': 1000 + d,
              'name': 'Cal $d',
              'name_cn': '日历 $d',
              'air_date': '2026-10-0$d',
              'air_weekday': d,
              'rating': {'total': 50, 'score': 7.5},
              'rank': d * 10,
              'images': {'large': 'https://lain.bgm.tv/l/$d.jpg', 'common': 'https://lain.bgm.tv/c/$d.jpg'},
            },
          ],
        },
    ]);

class _Bgm {
  final List<http.Request> requests = [];
  int failNext = 0;
  bool connectivityFail = false;

  /// 按月份给的条目（浏览）。
  final Map<int, List<Map<String, Object?>>> byMonth = {};

  MockClient get client => MockClient((r) async {
        requests.add(r);
        if (connectivityFail) throw const SocketException('down');
        if (failNext > 0) {
          failNext--;
          return http.Response('', 503);
        }
        final path = r.url.path;
        if (path == '/calendar') return http.Response.bytes(utf8.encode(_calendar()), 200);
        if (path == '/v0/subjects') {
          final m = int.parse(r.url.queryParameters['month']!);
          final all = byMonth[m] ?? const [];
          return http.Response.bytes(utf8.encode(jsonEncode({'total': all.length, 'limit': 50, 'offset': 0, 'data': all})), 200);
        }
        if (path == '/v0/search/subjects') {
          final body = jsonDecode(r.body) as Map;
          final kw = body['keyword'] as String;
          final data = kw == '没有' ? <Object?>[] : [_subject(9001, rank: 3), _subject(9002)];
          return http.Response.bytes(utf8.encode(jsonEncode({'total': data.length, 'data': data})), 200);
        }
        if (path == '/v0/episodes') {
          final data = [
            {'id': 1, 'type': 0, 'sort': 1, 'ep': 1, 'name': 'A', 'name_cn': '一', 'airdate': '2026-10-01'},
          ];
          return http.Response.bytes(utf8.encode(jsonEncode({'total': 1, 'limit': 200, 'offset': 0, 'data': data})), 200);
        }
        final m = RegExp(r'^/v0/subjects/(\d+)$').firstMatch(path);
        if (m != null) {
          final id = int.parse(m[1]!);
          if (id == 404) return http.Response('', 404);
          return http.Response.bytes(utf8.encode(jsonEncode(_subject(id, rank: 5))), 200);
        }
        return http.Response('', 404);
      });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('出口：找番的三种请求', () {
    const ua = 'Moduo/0.1 (desktop; open-source anime player)';
    test('每日放送不带参数；浏览只带年月、分类、排序、翻页；搜索只带搜索词和排序', () {
      final cal = MoBangumiEgress.build(const MoBgmCalendarCall(), userAgent: ua);
      expect(cal.url.toString(), 'https://api.bgm.tv/calendar');
      final browse = MoBangumiEgress.build(const MoBgmBrowseCall(year: 2026, month: 10, cat: 1, offset: 50), userAgent: ua);
      expect(browse.method, 'GET');
      expect(browse.url.path, '/v0/subjects');
      expect(browse.url.queryParameters,
          {'type': '2', 'cat': '1', 'year': '2026', 'month': '10', 'sort': 'rank', 'limit': '50', 'offset': '50'});
      final find = MoBangumiEgress.build(const MoBgmFindCall('葬送的芙莉莲', sort: 'rank', offset: 20), userAgent: ua);
      expect(find.method, 'POST');
      expect(find.url.queryParameters, {'limit': '20', 'offset': '20'});
      expect(jsonDecode(find.body), {
        'keyword': '葬送的芙莉莲',
        'sort': 'rank',
        'filter': {
          'type': [2],
        },
      });
    });

    test('不合规的一律拒绝，一个字节都不发', () {
      for (final call in [
        const MoBgmBrowseCall(year: 2026, month: 13),
        const MoBgmBrowseCall(year: 1800, month: 1),
        const MoBgmBrowseCall(year: 2026, month: 1, cat: 4),
        const MoBgmBrowseCall(year: 2026, month: 1, sort: 'heat'),
        const MoBgmFindCall(r'D:\anime\[Group] Show - 01.mkv'),
        const MoBgmFindCall('Show - 01.mkv'),
        const MoBgmFindCall('x', sort: 'random'),
      ]) {
        expect(() => MoBangumiEgress.build(call, userAgent: ua), throwsA(isA<MoBangumiEgressRejected>()), reason: '$call');
      }
    });
  });

  group('客户端：两个开关各管各的', () {
    MoBangumiClient client(_Bgm bgm, {required bool recog, required bool discover}) => MoBangumiClient(
          httpClient: bgm.client,
          version: '0.1',
          enabled: () => recog,
          discoverEnabled: () => discover,
          delay: (_) async {},
        );

    test('找番关着：每日放送、浏览、搜索都不发；识别开着也一样', () async {
      final bgm = _Bgm();
      final c = client(bgm, recog: true, discover: false);
      await expectLater(c.calendar(), throwsA(isA<MoBangumiDisabled>()));
      await expectLater(c.browse(year: 2026, month: 10), throwsA(isA<MoBangumiDisabled>()));
      await expectLater(c.find('x'), throwsA(isA<MoBangumiDisabled>()));
      expect(bgm.requests, isEmpty);
    });

    test('只开找番：目录和条目详情能发，识别用的搜索不发', () async {
      final bgm = _Bgm();
      final c = client(bgm, recog: false, discover: true);
      expect((await c.calendar()).length, 7);
      expect((await c.catalogSubject(5))!.summary, '简介 5');
      await expectLater(c.search('x'), throwsA(isA<MoBangumiDisabled>()));
      expect(bgm.requests.map((r) => r.url.path), ['/calendar', '/v0/subjects/5']);
    });

    test('只开找番：从找番进的番剧页要的剧集能发', () async {
      final bgm = _Bgm();
      final c = client(bgm, recog: false, discover: true);
      expect((await c.episodes(5)).single.sort, 1);
      expect(bgm.requests.map((r) => r.url.path), ['/v0/episodes']);
    });

    test('两个都关着：剧集不发', () async {
      final bgm = _Bgm();
      final c = client(bgm, recog: false, discover: false);
      await expectLater(c.episodes(5), throwsA(isA<MoBangumiDisabled>()));
      expect(bgm.requests, isEmpty);
    });

    test('每日放送：按星期拆开、评分和排名在不同位置也认得；条目不存在时 null', () async {
      final bgm = _Bgm();
      final c = client(bgm, recog: false, discover: true);
      final items = await c.calendar();
      expect(items.map((i) => i.airWeekday), [1, 2, 3, 4, 5, 6, 7]);
      expect(items.first.score, 7.5);
      expect(items.first.rank, 10);
      expect(items.first.imageUrl, 'https://lain.bgm.tv/c/1.jpg');
      expect(items.first.largeImageUrl, 'https://lain.bgm.tv/l/1.jpg');
      expect(await c.catalogSubject(404), isNull);
    });
  });

  group('缓存和过期', () {
    late _Bgm bgm;
    late MoMemoryBangumiCache cache;
    var now = DateTime(2026, 11, 14, 12);
    MoBangumiRepository repo() => MoBangumiRepository(
          MoBangumiClient(httpClient: bgm.client, version: '0.1', enabled: () => false, discoverEnabled: () => true, delay: (_) async {}, clock: () => now),
          cache,
          clock: () => now,
        );
    setUp(() {
      bgm = _Bgm();
      cache = MoMemoryBangumiCache();
      now = DateTime(2026, 11, 14, 12);
    });

    test('同时要两次每日放送（首页和媒体库一起开）：只发一个请求', () async {
      final r = repo();
      final both = await Future.wait([r.calendar(), r.calendar()]);
      expect(both.map((x) => x.value.length), [7, 7]);
      expect(bgm.requests, hasLength(1));
    });

    test('每日放送 6 小时内用缓存；「刷新」不管过没过期都去取', () async {
      final r = repo();
      await r.calendar();
      now = now.add(const Duration(hours: 5));
      await r.calendar();
      expect(bgm.requests, hasLength(1));
      await r.calendar(refresh: true);
      expect(bgm.requests, hasLength(2));
      now = now.add(const Duration(hours: 7));
      await r.calendar();
      expect(bgm.requests, hasLength(3));
    });

    test('取不到时用过期的缓存并告诉界面原因；连缓存都没有时把错误抛出去', () async {
      final r = repo();
      await expectLater(() async {
        bgm.connectivityFail = true;
        await r.calendar();
      }(), throwsA(isA<MoBangumiUnavailable>()));
      bgm.connectivityFail = false;
      final fresh = await repo().calendar();
      expect(fresh.stale, isFalse);
      now = now.add(const Duration(days: 1));
      bgm.connectivityFail = true;
      final stale = await repo().calendar();
      expect(stale.stale, isTrue);
      expect((stale.error as MoBangumiUnavailable).connectivity, isTrue);
      expect(stale.value, hasLength(7));
    });

    test('浏览：最近几个月 1 天，往年 30 天', () async {
      final r = repo();
      await r.browse(year: 2026, month: 10);
      await r.browse(year: 2019, month: 4);
      now = now.add(const Duration(days: 2));
      await r.browse(year: 2026, month: 10);
      await r.browse(year: 2019, month: 4);
      expect(bgm.requests.map((q) => q.url.queryParameters['year']), ['2026', '2019', '2026']);
    });
  });

  group('找番的服务', () {
    late _Bgm bgm;
    late MoMemoryBangumiCache cache;
    final now = DateTime(2026, 11, 14, 12);
    MoDiscover discover({Map<int, int> library = const {}}) => MoDiscover(
          repository: () async => MoBangumiRepository(
              MoBangumiClient(httpClient: bgm.client, version: '0.1', enabled: () => false, discoverEnabled: () => true, delay: (_) async {}),
              cache,
              clock: () => now),
          libraryCounts: () async => library,
          clock: () => now,
        );
    setUp(() {
      bgm = _Bgm();
      cache = MoMemoryBangumiCache();
    });

    test('季度：秋季是 10、11、12 月；TV 和 WEB 各取一页，合起来去重，有排名的按排名、没排名的按评分人数', () async {
      bgm.byMonth[10] = [_subject(1, rank: 30), _subject(2), _subject(3, rank: 5)];
      bgm.byMonth[11] = [_subject(3, rank: 5), _subject(4, rank: 1)];
      bgm.byMonth[12] = [_subject(5)];
      final d = discover();
      expect(d.currentSeason, const MoSeason(2026, 3));
      expect(d.currentSeason.label, '2026 年秋');
      final r = await d.season(d.currentSeason);
      expect(r.error, isNull);
      expect(r.items.map((i) => i.id), [4, 3, 1, 5, 2]);
      expect(bgm.requests.map((q) => '${q.url.queryParameters['month']}/${q.url.queryParameters['cat']}'), ['10/1', '10/5', '11/1', '11/5', '12/1', '12/5']);
    });

    test('冬季跨不了年：2027 冬是 2027 年 1–3 月；上一季是 2026 秋', () {
      expect(const MoSeason(2027, 0).months, [1, 2, 3]);
      expect(const MoSeason(2027, 0).previous, const MoSeason(2026, 3));
    });

    test('联网开关关着：结果里写清是关着，不当成网络问题', () async {
      final d = MoDiscover(
        repository: () async => MoBangumiRepository(
            MoBangumiClient(httpClient: bgm.client, version: '0.1', enabled: () => true, discoverEnabled: () => false, delay: (_) async {}),
            cache),
      );
      final r = await d.calendar();
      expect(r.disabled, isTrue);
      expect(r.connectivity, isFalse);
      expect(bgm.requests, isEmpty);
    });

    test('搜索有结果和没结果；番剧资料带简介、标签、评分', () async {
      final d = discover();
      expect((await d.find('葬送')).items.map((i) => i.id), [9001, 9002]);
      expect((await d.find('没有')).items, isEmpty);
      final s = await d.subject(42);
      expect(s.item!.summary, '简介 42');
      expect(s.item!.tags, ['原创', '日常']);
      expect(s.item!.rank, 5);
    });

    test('库里已有几集只查本地', () async {
      final d = discover(library: {42: 3});
      await d.loadMarks();
      expect(d.inLibrary(42), isTrue);
      expect(d.libraryEpisodes(42), 3);
      expect(d.inLibrary(43), isFalse);
      expect(bgm.requests, isEmpty);
    });

    test('设置：默认开，读到之前当关着；关了以后一直记着', () async {
      SharedPreferences.setMockInitialValues({});
      final s = MoDiscoverSettings();
      expect((s.loaded, s.enabled), (false, false));
      await s.load();
      expect(s.enabled, isTrue);
      await s.setEnabled(false);
      final again = MoDiscoverSettings();
      await again.load();
      expect(again.enabled, isFalse);
    });

    test('设置：以前默认关的时候存过「关」的，改成开，只改一次', () async {
      SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false});
      final s = MoDiscoverSettings();
      await s.load();
      expect(s.enabled, isTrue);
      final p = await SharedPreferences.getInstance();
      expect((p.getBool(MoDiscoverSettings.enabledKey), p.getBool(MoDiscoverSettings.defaultOnKey)), (true, true));
      await s.setEnabled(false);
      final again = MoDiscoverSettings();
      await again.load();
      await again.load();
      expect(again.enabled, isFalse);
    });
  });

  group('海报', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('mo_disc_posters'));
    tearDown(() async => dir.delete(recursive: true));

    test('同时最多 4 张；存下来的下次直接读；关着时不下载；不是 Bangumi 图床的不发', () async {
      var active = 0;
      var peak = 0;
      final gate = Completer<void>();
      var enabled = true;
      final hosts = <String>[];
      final posters = MoDiscoverPosters(
        dir: () async => dir,
        enabled: () => enabled,
        endpoint: () => MoBgmEndpoint.official,
        client: () => MockClient((r) async {
          hosts.add(r.url.host);
          active++;
          if (active > peak) peak = active;
          await gate.future;
          active--;
          return http.Response.bytes([1, 2, 3], 200);
        }),
      );
      final futures = [for (var i = 0; i < 10; i++) posters.file('https://lain.bgm.tv/pic/$i.jpg')];
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(peak, 4);
      gate.complete();
      final files = await Future.wait(futures);
      expect(files.every((f) => f != null && f.lengthSync() == 3), isTrue);
      expect(posters.requests, 10);
      expect(await posters.file('https://lain.bgm.tv/pic/3.jpg'), isNotNull);
      expect(posters.requests, 10);
      enabled = false;
      expect(await posters.file('https://lain.bgm.tv/pic/new.jpg'), isNull);
      enabled = true;
      expect(await posters.file('https://evil.example.com/x.jpg'), isNull);
      expect(hosts.toSet(), {'lain.bgm.tv'});
    });

    test('每日放送给的是 http 的图床地址（真实样本 calendar.json）：换成 https 去取', () async {
      final urls = <Uri>[];
      final posters = MoDiscoverPosters(
        dir: () async => dir,
        enabled: () => true,
        endpoint: () => MoBgmEndpoint.official,
        client: () => MockClient((r) async {
          urls.add(r.url);
          return http.Response.bytes([1, 2, 3], 200);
        }),
      );
      final sample = File('test/fixtures/bangumi/calendar.json').readAsStringSync();
      final url = RegExp(r'"large":"(http:[^"]+)"').firstMatch(sample)!.group(1)!.replaceAll(r'\/', '/');
      expect(url, startsWith('http://lain.bgm.tv/'));
      expect(await posters.file(url), isNotNull);
      expect(urls.single.scheme, 'https');
      expect(urls.single.host, 'lain.bgm.tv');
      expect(await posters.file('http://evil.example.com/x.jpg'), isNull, reason: '别的主机的 http 照旧不发');
      expect(urls, hasLength(1));
    });
  });

  test('目录条目的写法统一：搜索接口的 image 字段和顶层评分', () {
    final i = MoBgmCatalogItem.fromJson({'id': 1, 'name': 'A', 'image': 'https://lain.bgm.tv/a.jpg', 'score': 8.1, 'rank': 12, 'eps_count': 24});
    expect((i.imageUrl, i.score, i.rank, i.eps), ('https://lain.bgm.tv/a.jpg', 8.1, 12, 24));
    final back = MoBgmCatalogItem.fromJson(i.toJson());
    expect((back.imageUrl, back.score, back.rank, back.eps), ('https://lain.bgm.tv/a.jpg', 8.1, 12, 24));
  });
}
