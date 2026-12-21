import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 在线弹幕容易多发请求、放错、停不下来的几种情况。对着测试里起的假弹弹play（本机回环），不连真的弹弹play。
const _creds = MoDandanCredentials('fake-app', 'fake-secret');

/// 假弹弹play：条目 N 的剧集表是 12 集（编号 N*1000+集号），每集两条弹幕。[slow] 是每次回答前等多久。
class _Fake {
  _Fake(this.server) {
    server.listen(_handle);
  }
  final HttpServer server;
  final List<String> asked = [];
  Duration slow = Duration.zero;

  /// 给了就照它回（状态码、正文、头）；返回 null 照常。
  (int, String, Map<String, String>)? Function(String path)? reply;

  static Future<_Fake> start() async => _Fake(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');
  int count(String kind) => asked.where((p) => p.contains('/$kind/')).length;

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    asked.add(path);
    if (slow > Duration.zero) await Future<void>.delayed(slow);
    final res = r.response..headers.contentType = ContentType.json;
    final own = reply?.call(path);
    if (own != null) {
      res.statusCode = own.$1;
      own.$3.forEach(res.headers.set);
      res.write(own.$2);
    } else if (path.contains('/bgmtv/')) {
      final id = int.parse(path.split('/').last);
      res.write(jsonEncode({
        'success': true,
        'bangumi': {
          'animeId': id,
          'animeTitle': '假番',
          'episodes': [
            for (var i = 1; i <= 12; i++) {'episodeId': id * 1000 + i, 'episodeNumber': '$i', 'airDate': '2020-01-05T00:00:00'},
          ],
        },
      }));
    } else {
      res.write(jsonEncode({
        'comments': [
          {'cid': 1, 'p': '1.00,1,16777215,u', 'm': '一'},
          {'cid': 2, 'p': '2.00,1,16777215,u', 'm': '二'},
        ],
      }));
    }
    await res.close();
  }
}

void main() {
  late _Fake fake;
  late Directory dir;
  late DateTime now;
  late List<String> logs;
  final origPrint = debugPrint;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    logs = [];
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    now = DateTime(2026, 12, 20, 20);
    fake = await _Fake.start();
    dir = await Directory.systemTemp.createTemp('moduo_danmaku_check');
  });
  tearDown(() async {
    debugPrint = origPrint;
    await fake.server.close(force: true);
    await dir.delete(recursive: true);
  });

  MoDirectDanmakuSource source() => MoDirectDanmakuSource(
      credentials: _creds, cache: MoDanmakuCache(dir, clock: () => now), client: http.Client.new, base: fake.base, clock: () => now);
  final mains = [for (var i = 1; i <= 12; i++) (sort: i.toDouble(), ep: i.toDouble())];

  /// 播放那一层用的样子：路径 `条目/集号`。
  MoOnlineDanmaku service({Future<MoDanmakuSource> Function(MoDandanCredentials c)? sourceOf}) => MoOnlineDanmaku(
        credentials: () async => _creds,
        lookup: (path) async {
          final p = path.split('/');
          return MoOnlineEpisodeRef(subjectId: int.parse(p[0]), sort: double.parse(p[1]), ep: double.parse(p[1]), mains: mains);
        },
        sourceOf: sourceOf ?? (_) async => source(),
        recognitionOn: () => true,
      );

  late String playing;
  late List<(String, int)> installed;
  setUp(() => (playing, installed) = ('', []));
  Future<void> play(MoOnlineDanmaku s, String path) {
    playing = path;
    return s.loadFor(path, stillCurrent: () => playing == path, install: (f) async => installed.add((path, f.episode!.episodeId)));
  }

  group('一集只取一次', () {
    test('同一集同时要了两次（关了又马上打开、连着改转简体）：只发一份', () async {
      fake.slow = const Duration(milliseconds: 60);
      final s = service();
      await Future.wait([play(s, '7/3'), play(s, '7/3')]);
      expect(fake.count('bgmtv'), 1);
      expect(fake.count('comment'), 1);
    });

    test('连着换了 5 集：剧集表只取一次，只取最后停下的那一集的弹幕', () async {
      fake.slow = const Duration(milliseconds: 60);
      final s = service();
      final all = <Future<void>>[];
      for (var e = 1; e <= 5; e++) {
        all.add(play(s, '7/$e'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future.wait(all);
      expect(installed, [('7/5', 7005)], reason: '装的只有最后一集的');
      expect(fake.count('bgmtv'), 1);
      expect(fake.asked.where((p) => p.contains('/comment/')), ['/api/v2/comment/7005']);
    });

    test('剧集表还没回来就换了别的番：前一部的弹幕不用再要', () async {
      fake.slow = const Duration(milliseconds: 60);
      final s = service();
      final a = play(s, '7/1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final b = play(s, '8/1');
      await Future.wait([a, b]);
      expect(fake.asked, isNot(contains('/api/v2/comment/7001')));
    });
  });

  group('关掉开关', () {
    test('取到一半关掉：后面的请求不再发', () async {
      fake.slow = const Duration(milliseconds: 80);
      final s = service();
      final loading = play(s, '7/3');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await s.setEnabled(false);
      final off = play(s, '7/3'); // 关掉时播放那一层会再叫一次，只为了改状态
      await Future.wait([loading, off]);
      expect(fake.count('comment'), 0);
      expect(installed, isEmpty);
    });
  });

  group('认错', () {
    MoDandanEpisode ep(int n) => MoDandanEpisode(episodeId: 100 + n, number: '$n');
    test('这一季只有 12 集、表里却有 24 集（两季合在一起）：分不清是哪一季，不猜', () {
      final r = moMatchDandanEpisode(sort: 3, ep: 3, type: moBgmEpMain, episodes: [for (var i = 1; i <= 24; i++) ep(i)], mains: mains);
      expect(r?.number, isNull);
    });
  });

  group('回答不对', () {
    test('剧集表回了 200 但不是要的东西（登录页、半截的正文）：算没取到，不当成「没有这部番」存半天', () async {
      fake.reply = (p) => p.contains('/bgmtv/') ? (200, '<html>login</html>', const {}) : null;
      final r = await source().fetch(MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains));
      expect(r.kind, MoDanmakuFetchKind.failed);
      fake.reply = null;
      final again = await source().fetch(MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains));
      expect(again.kind, MoDanmakuFetchKind.loaded);
    });

    test('密钥或时间不对（403），说明里带了「超出」「限制」这类字：不当成次数用完停到第二天', () {
      for (final why in ['Timestamp exceeds the allowed range', '时间戳超出允许范围', '该应用没有权限，接口访问受限制']) {
        expect(moReadDandanReply(403, '', errorHeader: why).failure, MoDanmakuFailure.denied, reason: why);
      }
    });

    test('取的过程里出了没料到的错：状态不能一直停在「正在取」', () async {
      final s = service(sourceOf: (_) async => throw const FileSystemException('拿不到目录'));
      try {
        await play(s, '7/3');
      } catch (_) {}
      expect(s.status.value.state, isNot(MoOnlineDanmakuState.loading));
    });
  });

  group('缓存', () {
    test('存的时候电脑时间错成了明年，后来改对了：不能一直当成新的', () async {
      final wrong = now.add(const Duration(days: 400));
      File('${dir.path}/bgmtv_7.json')
        ..writeAsStringSync(jsonEncode({'body': '', 'at': wrong.millisecondsSinceEpoch})) // 那时没有这部番
        ..setLastModifiedSync(wrong);
      final r = await source().fetch(MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains));
      expect(fake.asked, isNotEmpty);
      expect(r.kind, MoDanmakuFetchKind.loaded);
    });

    test('写不进缓存（磁盘满、没有权限）：次数用完以后也要停，不能每放一集再问一次', () async {
      File('${dir.path}/x').createSync();
      final blocked = Directory('${dir.path}/x/cache'); // 上面是个文件，建不出来
      MoDirectDanmakuSource s() => MoDirectDanmakuSource(
          credentials: _creds, cache: MoDanmakuCache(blocked, clock: () => now), client: http.Client.new, base: fake.base, clock: () => now);
      fake.reply = (_) => (429, '', const {});
      for (var i = 0; i < 3; i++) {
        await s().fetch(MoDanmakuQuery(subjectId: 7, sort: 1, ep: 1, mains: mains));
      }
      expect(fake.asked, hasLength(1));
    });
  });

  test('不停重试：连不上、签名不对、出错时放一次只发一次', () async {
    for (final reply in [(401, '', <String, String>{}), (500, '', <String, String>{}), (200, '{"success":false,"errorCode":1}', <String, String>{})]) {
      fake.asked.clear();
      fake.reply = (_) => reply;
      await play(service(), '9/1');
      expect(fake.asked, hasLength(1), reason: '$reply');
    }
  });

  test('日志里没有密钥、签名、路径、条目号', () async {
    fake.reply = (p) => p.contains('/comment/') ? (403, 'nope', const {'x-error-message': 'Invalid signature fake-secret'}) : null;
    await play(service(), '7/3');
    final text = logs.join('\n');
    expect(text, isNotEmpty);
    for (final s in ['fake-secret', 'fake-app', '7/3', '7003', 'X-Signature', 'http']) {
      expect(text, isNot(contains(s)));
    }
  });
}
