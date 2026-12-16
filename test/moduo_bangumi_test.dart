import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

/// Bangumi 客户端、出口守门、缓存。不联网（MockClient）。
void main() {
  group('出口：只发作品名一类的文字', () {
    test('像路径、像文件名的搜索词一律拒绝', () {
      for (final bad in [
        r'D:\Anime\药屋少女的呢喃',
        r'药屋\49.mkv',
        '/连载中/2026年10月TV/药屋少女的呢喃',
        '连载中/2026年10月TV/药屋',
        'C:',
        'webdav://conn-1/x',
        '[Group] Kusuriya no Hitorigoto - 49 [1080p].mkv',
        'Show 01.ass',
        '',
        '   ',
        'a\nb',
        'x' * 101,
      ]) {
        expect(MoBangumiEgress.rejectReason(bad), isNotNull, reason: bad);
        expect(() => MoBangumiEgress.build(MoBgmSearchCall(bad), userAgent: 'ua'),
            throwsA(isA<MoBangumiEgressRejected>()), reason: bad);
      }
    });

    test('正常的番名可以发，番名里一个斜杠也可以（Fate/Zero）', () {
      for (final ok in ['药屋少女的呢喃', 'Kusuriya no Hitorigoto', 'Fate/Zero', 'Re：从零开始的异世界生活 夺还篇']) {
        expect(MoBangumiEgress.rejectReason(ok), isNull, reason: ok);
      }
    });

    test('请求只去 api.bgm.tv，搜索的请求体里只有搜索词、排序和筛选', () {
      final r = MoBangumiEgress.build(
          const MoBgmSearchCall('药屋少女的呢喃 第三季', yearFrom: 2025, yearTo: 2026),
          userAgent: 'Moduo/0.1.0 (desktop; open-source anime player)');
      expect(r.url.host, 'api.bgm.tv');
      expect(r.url.path, '/v0/search/subjects');
      expect(r.method, 'POST');
      final body = jsonDecode(r.body) as Map;
      expect(body.keys.toSet(), {'keyword', 'sort', 'filter'});
      expect(body['keyword'], '药屋少女的呢喃 第三季');
      expect(body['filter'], {
        'type': [2],
        'air_date': ['>=2025-01-01', '<2027-01-01'],
      });
      expect(r.headers['User-Agent'], 'Moduo/0.1.0 (desktop; open-source anime player)');
      expect(r.headers.containsKey('Authorization'), isFalse);
      for (final call in const [MoBgmSubjectCall(1), MoBgmEpisodesCall(1), MoBgmRelationsCall(1)]) {
        expect(MoBangumiEgress.build(call, userAgent: 'ua').url.host, 'api.bgm.tv');
      }
    });

    test('图片只能从 Bangumi 图床下', () {
      expect(MoBangumiEgress.build(MoBgmImageCall(Uri.parse('https://lain.bgm.tv/r/400/pic/cover/l/a.jpg')),
              userAgent: 'ua').url.host,
          'lain.bgm.tv');
      for (final bad in ['https://example.com/a.jpg', 'http://lain.bgm.tv/a.jpg', 'https://lain.bgm.tv/a.jpg?x=1']) {
        expect(() => MoBangumiEgress.build(MoBgmImageCall(Uri.parse(bad)), userAgent: 'ua'),
            throwsA(isA<MoBangumiEgressRejected>()), reason: bad);
      }
    });

    test('解析器给的候选名都过得了出口，也不带路径和扩展名', () {
      const names = [
        ('[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv',
            ['连载中.做种', '2026年10月TV', '药屋少女的呢喃 第三季']),
        ('Neonpunk.Edgewalkers.S02E01.1080p.NF.WEB-DL.mkv',
            ['2026年10月TV', '霓虹朋克：边缘行走者 2', 'Neonpunk.Edgewalkers.S02.1080p.NF.WEB-DL']),
        ('01.mkv', ['D:', 'Anime', '[Group] Show Title [1080p]']),
        ('4K内嵌中字.mp4', ['做种中', '超时空辉夜姬！']),
        ('Glass Runner 2049.1080p.WEB-DL.H264.AC3-EVX.mkv', ['电影', '玻璃杀手2049', 'Glass Runner 2049.1080p.WEB-DL.H264.AC3-EVX']),
      ];
      for (final (file, dirs) in names) {
        final w = MoWorkInfo.of(file, dirs);
        expect(w.searchTitles, isNotEmpty, reason: file);
        for (final t in w.searchTitles) {
          expect(MoBangumiEgress.rejectReason(t), isNull, reason: '$file → $t');
          expect(t.contains('.mkv') || t.contains('.mp4') || t.contains(r'\'), isFalse, reason: t);
          for (final d in dirs.where((d) => d.length > 3)) {
            expect(t.contains('/$d') || t.contains('$d/'), isFalse, reason: t);
          }
        }
      }
    });
  });

  group('番剧资料来源', () {
    final custom = MoBgmEndpoint(
      api: Uri.parse('https://bgm.example.com/proxy'),
      image: Uri.parse('https://img.example.com/bgm'),
    );

    test('自定义地址只换主机和路径前缀，带出去的内容不变', () {
      final official = MoBangumiEgress.build(const MoBgmSearchCall('药屋少女的呢喃'), userAgent: 'ua');
      final r = MoBangumiEgress.build(const MoBgmSearchCall('药屋少女的呢喃'), userAgent: 'ua', endpoint: custom);
      expect(r.url.toString(), 'https://bgm.example.com/proxy/v0/search/subjects?limit=${official.url.queryParameters['limit']}');
      expect(r.body, official.body);
      expect(r.headers, official.headers);
      expect(MoBangumiEgress.build(const MoBgmSubjectCall(7), userAgent: 'ua', endpoint: custom).url.toString(),
          'https://bgm.example.com/proxy/v0/subjects/7');
    });

    test('自定义地址下出口照样拦文件名一类的搜索词', () {
      expect(() => MoBangumiEgress.build(const MoBgmSearchCall(r'D:\anime\a.mkv'), userAgent: 'ua', endpoint: custom),
          throwsA(isA<MoBangumiEgressRejected>()));
    });

    test('图片：先按 Bangumi 图床检查，再换成自定义图片地址；没填图片地址时照旧', () {
      final url = Uri.parse('https://lain.bgm.tv/r/400/pic/cover/l/a.jpg');
      expect(MoBangumiEgress.build(MoBgmImageCall(url), userAgent: 'ua', endpoint: custom).url.toString(),
          'https://img.example.com/bgm/r/400/pic/cover/l/a.jpg');
      expect(() => MoBangumiEgress.build(MoBgmImageCall(Uri.parse('https://example.com/a.jpg')), userAgent: 'ua', endpoint: custom),
          throwsA(isA<MoBangumiEgressRejected>()));
      final apiOnly = MoBgmEndpoint(api: Uri.parse('https://bgm.example.com'));
      expect(MoBangumiEgress.build(MoBgmImageCall(url), userAgent: 'ua', endpoint: apiOnly).url, url);
    });

    test('客户端按设置的地址发；连不上时标成连接问题', () async {
      final hosts = <String>[];
      final c = MoBangumiClient(
        httpClient: MockClient((r) async {
          hosts.add(r.url.host);
          throw http.ClientException('down');
        }),
        version: '0.1.0',
        enabled: () => true,
        endpoint: () => custom,
        delay: (_) async {},
      );
      try {
        await c.search('药屋');
        fail('应该出错');
      } on MoBangumiUnavailable catch (e) {
        expect(e.connectivity, isTrue);
      }
      expect(hosts, ['bgm.example.com']);
    });
  });

  group('客户端', () {
    MoBangumiClient client(http.Client http, {bool enabled = true, List<Duration>? delays, DateTime Function()? clock}) =>
        MoBangumiClient(
          httpClient: http,
          version: '0.1.0',
          enabled: () => enabled,
          delay: (d) async => delays?.add(d),
          clock: clock,
        );

    test('联网识别关着：一个请求都不发', () async {
      var sent = 0;
      final c = client(MockClient((r) async {
        sent++;
        return http.Response('{}', 200);
      }), enabled: false);
      await expectLater(c.search('药屋少女的呢喃'), throwsA(isA<MoBangumiDisabled>()));
      await expectLater(c.episodes(1), throwsA(isA<MoBangumiDisabled>()));
      expect(sent, 0);
      expect(c.requestsSent, 0);
    });

    test('User-Agent 只写项目名和版本', () async {
      String? ua;
      final c = client(MockClient((r) async {
        ua = r.headers['User-Agent'];
        return http.Response(jsonEncode({'data': []}), 200);
      }));
      await c.search('药屋少女的呢喃');
      expect(ua, 'Moduo/0.1.0 (desktop; open-source anime player)');
    });

    test('串行、两次请求之间至少隔 1.1 秒', () async {
      final delays = <Duration>[];
      final now = DateTime(2026, 11, 14);
      final c = client(MockClient((r) async => http.Response(jsonEncode({'data': []}), 200)),
          delays: delays, clock: () => now);
      await Future.wait([c.search('a1'), c.search('b2'), c.search('c3')]);
      expect(c.requestsSent, 3);
      expect(delays, [const Duration(milliseconds: 1100), const Duration(milliseconds: 1100)]);
    });

    test('服务器出错后冷却：冷却期里不再发，不重试；过了冷却期才再发', () async {
      var now = DateTime(2026, 11, 14);
      var sent = 0;
      final c = client(MockClient((r) async {
        sent++;
        return http.Response('oops', 503);
      }), clock: () => now);
      await expectLater(c.search('药屋'), throwsA(isA<MoBangumiUnavailable>()));
      expect(sent, 1);
      for (var i = 0; i < 5; i++) {
        await expectLater(c.search('药屋'), throwsA(isA<MoBangumiUnavailable>()));
      }
      expect(sent, 1, reason: '冷却期里一个都不发');
      now = now.add(const Duration(seconds: 31));
      await expectLater(c.search('药屋'), throwsA(isA<MoBangumiUnavailable>()));
      expect(sent, 2);
      expect(c.coolingUntil!.difference(now), const Duration(seconds: 60), reason: '第二次失败冷却翻倍');
    });

    test('429 照 Retry-After 冷却', () async {
      final now = DateTime(2026, 11, 14);
      final c = client(MockClient((r) async => http.Response('', 429, headers: {'retry-after': '120'})),
          clock: () => now);
      await expectLater(c.search('药屋'), throwsA(isA<MoBangumiUnavailable>()));
      expect(c.coolingUntil, now.add(const Duration(seconds: 120)));
    });

    test('网络错误也冷却；成功一次清零', () async {
      var now = DateTime(2026, 11, 14);
      var fail = true;
      final c = client(MockClient((r) async {
        if (fail) throw http.ClientException('down');
        return http.Response(jsonEncode({'data': []}), 200);
      }), clock: () => now);
      await expectLater(c.search('药屋'), throwsA(isA<MoBangumiUnavailable>()));
      fail = false;
      now = now.add(const Duration(minutes: 1));
      await c.search('药屋');
      expect(c.consecutiveFailures, 0);
      expect(c.coolingUntil, isNull);
    });

    test('条目不存在返回 null，章节分页取完', () async {
      final c = client(MockClient((r) async {
        if (r.url.path == '/v0/subjects/9') return http.Response('{}', 404);
        final offset = int.parse(r.url.queryParameters['offset'] ?? '0');
        final count = offset == 0 ? 200 : 30;
        return http.Response(
            jsonEncode({
              'total': 230,
              'data': [
                for (var i = 0; i < count; i++) {'id': offset + i + 1, 'type': 0, 'sort': offset + i + 1, 'ep': offset + i + 1},
              ],
            }),
            200);
      }));
      expect(await c.subject(9), isNull);
      final eps = await c.episodes(5);
      expect(eps, hasLength(230));
      expect(eps.last.sort, 230);
    });
  });

  group('缓存', () {
    test('没过期直接用缓存，不发请求；过期了才请求', () async {
      var now = DateTime(2026, 11, 14);
      var sent = 0;
      final c = MoBangumiClient(
        httpClient: MockClient((r) async {
          sent++;
          return http.Response(
              jsonEncode({
                'data': [
                  {'id': 1, 'name': 'A', 'name_cn': '甲'},
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
        version: '0.1.0',
        enabled: () => true,
        delay: (_) async {},
        clock: () => now,
      );
      final repo = MoBangumiRepository(c, MoMemoryBangumiCache(), clock: () => now);
      expect((await repo.search('甲')).single.nameCn, '甲');
      expect((await repo.search(' 甲 ')).single.id, 1, reason: '搜索词规范化后同一条');
      expect(sent, 1);
      now = now.add(const Duration(days: 8));
      await repo.search('甲');
      expect(sent, 2);
    });

    test('过期了又连不上（或关了联网识别）：用过期的缓存；连过期的也没有才报错', () async {
      var now = DateTime(2026, 11, 14);
      var online = true;
      var enabled = true;
      final c = MoBangumiClient(
        httpClient: MockClient((r) async {
          if (!online) throw http.ClientException('offline');
          return http.Response(jsonEncode({'data': [{'id': 1, 'name': 'A'}]}), 200);
        }),
        version: '0.1.0',
        enabled: () => enabled,
        delay: (_) async {},
        clock: () => now,
      );
      final repo = MoBangumiRepository(c, MoMemoryBangumiCache(), clock: () => now);
      await repo.search('A');
      now = now.add(const Duration(days: 30));
      online = false;
      expect((await repo.search('A')).single.id, 1);
      enabled = false;
      expect((await repo.search('A')).single.id, 1);
      await expectLater(repo.search('B'), throwsA(isA<MoBangumiDisabled>()));
    });

    test('还在放送的章节一天就过期，完结的 30 天', () {
      final now = DateTime(2026, 11, 14);
      MoBgmEpisode ep(String airdate) => MoBgmEpisode(id: 1, type: 0, sort: 1, ep: 1, airdate: airdate);
      expect(MoBangumiRepository.isAiring([ep('2026-11-07'), ep('')], now), isTrue);
      expect(MoBangumiRepository.isAiring([ep('2026-12-11')], now), isTrue);
      expect(MoBangumiRepository.isAiring([ep('2020-01-01'), ep('2020-03-01')], now), isFalse);
    });
  });
}
