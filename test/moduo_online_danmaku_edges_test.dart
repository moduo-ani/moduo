import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';

/// 在线弹幕：合了季的表、快到零点时太频繁、200 里说拒绝、清理缓存。都用假的回答，不发请求。
const _creds = MoDandanCredentials('fake-app', 'fake-secret');

void main() {
  final mains = [for (var i = 1; i <= 12; i++) (sort: i.toDouble(), ep: i.toDouble())];

  /// 两季合在一张表里：1～12 是 2024 年 1 月起每周一集，13～24 是 2025 年 1 月起。[title] 给集名。
  List<MoDandanEpisode> joined(String Function(int n) title) => [
        for (var i = 1; i <= 24; i++)
          MoDandanEpisode(
              episodeId: 100 + i,
              number: '$i',
              title: title(i),
              airDate: (i <= 12 ? DateTime(2024, 1, 7) : DateTime(2025, 1, 5)).add(Duration(days: 7 * ((i - 1) % 12)))),
      ];

  group('合了季的表：播出日期差了一年，集名碰巧一样，不能算对上', () {
    // 第二季第 n 集（Bangumi 从 1 编），播出日期和表里的第 12+n 集一样
    MoDandanEpisode? second(int n, List<String> titles, List<MoDandanEpisode> table) => moMatchDandanEpisode(
        sort: n.toDouble(),
        ep: n.toDouble(),
        type: moBgmEpMain,
        episodes: table,
        mains: mains,
        airDate: DateTime(2025, 1, 5).add(Duration(days: 7 * (n - 1))),
        titles: titles);

    test('Episode 3', () {
      expect(second(3, ['Episode 3', ''], joined((n) => '第$n话 Episode ${(n - 1) % 12 + 1}'))?.number, isNull);
    });
    test('第三話', () {
      expect(second(3, ['第三話', ''], joined((n) => n == 3 ? '第三話' : '第$n话'))?.number, isNull);
    });
    test('最終回', () {
      expect(second(12, ['最終回', ''], joined((n) => n % 12 == 0 ? '第$n话 最終回' : '第$n话'))?.number, isNull);
    });
    test('Bangumi 接着编（15）、本季第 3 集：日期对上的那条要取到，不因为集名碰巧一样分不清', () {
      final r = moMatchDandanEpisode(
          sort: 15,
          ep: 3,
          type: moBgmEpMain,
          episodes: joined((n) => '第$n话 Episode ${(n - 1) % 12 + 1}'),
          mains: [for (var i = 1; i <= 12; i++) (sort: 12.0 + i, ep: i.toDouble())],
          airDate: DateTime(2025, 1, 19),
          titles: ['Episode 3', '']);
      expect(r?.number, '15');
    });
  });

  test('快到 UTC 零点时太频繁，过了零点又一次：是新的一天，先停 10 分钟，不停一整天', () {
    final first = moDandanStopAfter(DateTime.utc(2026, 12, 20, 23, 55), quota: false);
    expect(first.until.toUtc(), DateTime.utc(2026, 12, 21, 0, 5));
    final second = moDandanStopAfter(DateTime.utc(2026, 12, 21, 0, 6), quota: false, before: first);
    expect(second.until.difference(DateTime.utc(2026, 12, 21, 0, 6)), lessThan(const Duration(hours: 1)));
  });

  group('缓存', () {
    late Directory dir;
    late List<String> asked;
    setUp(() async => (dir, asked) = (await Directory.systemTemp.createTemp('moduo_danmaku_check'), []));
    tearDown(() => dir.delete(recursive: true));

    MoDirectDanmakuSource source(http.Response Function(http.Request r) reply, {DateTime? now, int maxBytes = 200 << 20}) =>
        MoDirectDanmakuSource(
            credentials: _creds,
            cache: MoDanmakuCache(dir, clock: () => now ?? DateTime(2026, 12, 20, 20), maxBytes: maxBytes),
            client: () => MockClient((r) async {
                  asked.add(r.url.path);
                  return reply(r);
                }),
            base: Uri.parse('http://127.0.0.1:1'),
            clock: () => now ?? DateTime(2026, 12, 20, 20));
    http.Response json(Object o) =>
        http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    final table = {
      'success': true,
      'bangumi': {
        'animeId': 7,
        'episodes': [for (var i = 1; i <= 12; i++) {'episodeId': 7000 + i, 'episodeNumber': '$i', 'airDate': '2020-01-05T00:00:00'}],
      },
    };
    const comments = {'comments': [{'cid': 1, 'p': '1.00,1,16777215,u', 'm': '一'}]};

    test('200 里写着 success: false（签名、参数不对）：不当成「没有这部番」存半天', () async {
      final q = MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains);
      await source((_) => json({'success': false, 'errorCode': 5, 'errorMessage': '签名验证失败'})).fetch(q);
      final r = await source((r) => json(r.url.path.contains('bgmtv') ? table : comments)).fetch(q);
      expect(r.kind, MoDanmakuFetchKind.loaded);
    });

    test('电脑时间退回几年前再放一次（断网）：旧缓存还能用，改对以后也没有误删别的', () async {
      final q = MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains);
      http.Response ok(http.Request r) => json(r.url.path.contains('bgmtv') ? table : comments);
      expect((await source(ok).fetch(q)).kind, MoDanmakuFetchKind.loaded);
      final r = await source((_) => throw const SocketException('x'), now: DateTime(2020)).fetch(q);
      expect(r.kind, MoDanmakuFetchKind.loaded);
      asked.clear();
      expect((await source(ok).fetch(q)).kind, MoDanmakuFetchKind.loaded);
      expect(asked, isEmpty);
    });

    test('超过上限清理时，只动自己目录里的文件，正在看的这一集留着', () async {
      final outside = File('${dir.parent.path}/moduo_check_outside_$pid.txt')..writeAsStringSync('x' * 5000);
      addTearDown(outside.deleteSync);
      Directory('${dir.path}/sub').createSync();
      final inner = File('${dir.path}/sub/keep.txt')..writeAsStringSync('x' * 5000);
      final s = source((r) => json(r.url.path.contains('bgmtv') ? table : comments), maxBytes: 400);
      await s.fetch(MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains));
      await s.fetch(MoDanmakuQuery(subjectId: 7, sort: 2, ep: 2, mains: mains));
      expect(outside.existsSync() && inner.existsSync(), isTrue);
      expect(File('${dir.path}/comment_7002_1r.json').existsSync(), isTrue);
      debugPrint(dir.listSync().map((e) => e.uri.pathSegments.last).join(' '));
    });
  });
}
