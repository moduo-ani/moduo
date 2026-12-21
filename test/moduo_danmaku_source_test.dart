import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';

/// 直连弹弹play 的取法，对着测试里起的假弹弹play（本机回环）。不连真的弹弹play。
const _creds = MoDandanCredentials('fake-app', 'fake-secret');

class _FakeDandan {
  _FakeDandan._(this.server, this.cdn);

  final HttpServer server;
  final HttpServer cdn;
  final List<HttpRequest> requests = [];
  final List<HttpRequest> cdnRequests = [];
  int bgmtvStatus = 200;
  bool bangumiNull = false;
  int episodes = 12;
  String airDate = '2020-01-05T00:00:00';

  /// 取弹幕时改回这个（状态码、正文、头），不照常给弹幕。
  (int, String, Map<String, String>)? commentReply;

  int count(String kind) => requests.where((q) => q.uri.path.startsWith('/api/v2/$kind/')).length;
  bool crossHostRedirect = false;
  int cdnStatus = 200;
  int signatureFailures = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  static Future<_FakeDandan> start() async {
    final f = _FakeDandan._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    f.server.listen(f._handle);
    f.cdn.listen((r) {
      f.cdnRequests.add(r);
      r.response
        ..statusCode = f.cdnStatus
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(_comments))
        ..close();
    });
    return f;
  }

  static final _comments = {
    'count': 2,
    'comments': [
      {'cid': 11, 'p': '1.00,1,16777215,u1', 'm': '第一条'},
      {'cid': 12, 'p': '2.00,5,16711680,u2', 'm': '第二条'},
    ],
  };

  void _handle(HttpRequest r) {
    requests.add(r);
    final ts = int.tryParse(r.headers.value('X-Timestamp') ?? '');
    final sig = r.headers.value('X-Signature');
    final ok = r.headers.value('X-AppId') == _creds.appId &&
        ts != null &&
        sig == moDandanSignature(appId: _creds.appId, timestamp: ts, path: r.uri.path, appSecret: _creds.appSecret);
    if (!ok) {
      signatureFailures++;
      r.response
        ..statusCode = 401
        ..close();
      return;
    }
    final path = r.uri.path;
    if (path.startsWith('/api/v2/bangumi/bgmtv/')) {
      r.response
        ..statusCode = bgmtvStatus
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'success': true,
          'bangumi': bangumiNull
              ? null
              : {
                  'animeId': 17859,
                  'animeTitle': '假番',
                  'episodes': [
                    for (var i = 1; i <= episodes; i++) {'episodeId': 178590000 + i, 'episodeNumber': '$i', 'airDate': airDate},
                  ],
                },
        }))
        ..close();
      return;
    }
    final reply = commentReply;
    if (path.startsWith('/api/v2/comment/') && reply != null) {
      r.response.statusCode = reply.$1;
      reply.$3.forEach(r.response.headers.set);
      r.response
        ..headers.contentType = ContentType.json
        ..write(reply.$2)
        ..close();
      return;
    }
    if (path.startsWith('/api/v2/comment/')) {
      final target = crossHostRedirect
          ? 'http://127.0.0.1:${cdn.port}/c${r.uri.path}?${r.uri.query}'
          : '/cdn${r.uri.path}?${r.uri.query}';
      r.response
        ..statusCode = 302
        ..headers.set('Location', target)
        ..close();
      return;
    }
    if (path.startsWith('/cdn/')) {
      r.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(_comments))
        ..close();
      return;
    }
    r.response
      ..statusCode = 404
      ..close();
  }

  Future<void> close() async {
    await server.close(force: true);
    await cdn.close(force: true);
  }
}

void main() {
  late _FakeDandan fake;
  late Directory dir;

  setUp(() async {
    fake = await _FakeDandan.start();
    dir = await Directory.systemTemp.createTemp('mo_ddp_cache_');
  });
  tearDown(() async {
    await fake.close();
    await dir.delete(recursive: true);
  });

  MoDirectDanmakuSource source({DateTime Function()? clock}) => MoDirectDanmakuSource(
        credentials: _creds,
        cache: MoDanmakuCache(dir, clock: clock),
        client: http.Client.new,
        base: fake.base,
        clock: clock,
      );

  test('剧集表 → 对上第 3 集 → 取弹幕（同一主机的 302 也签名）；请求都签对了', () async {
    final r = await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect(r.kind, MoDanmakuFetchKind.loaded);
    expect(r.episode!.episodeId, 178590003);
    expect(r.comments, hasLength(2));
    expect(r.comments.first['source'], 'dandanplay');
    expect(fake.signatureFailures, 0);
    expect(fake.requests.map((q) => q.uri.path), [
      '/api/v2/bangumi/bgmtv/425998',
      '/api/v2/comment/178590003',
      '/cdn/api/v2/comment/178590003',
    ]);
    expect(fake.requests[1].uri.queryParameters, {'withRelated': 'true', 'chConvert': '1'});
  });

  test('第二季：连续号 27、本季第 2 集，表是从 1 编的 → 按本季第几集取', () async {
    final r = await source().fetch(MoDanmakuQuery(
        subjectId: 548156, sort: 27, ep: 2, mains: [for (var i = 1; i <= 12; i++) (sort: 25.0 + i, ep: i.toDouble())]));
    expect(r.episode!.episodeId, 178590002);
  });

  test('发出去的只有条目号、episodeId 和两个参数：没有文件名、路径', () async {
    await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    for (final q in fake.requests) {
      expect(q.uri.toString(), matches(RegExp(r'^/(cdn/)?api/v2/(bangumi/bgmtv/\d+|comment/\d+(\?withRelated=(true|false)&chConvert=[01])?)$')));
      expect(q.headers.value('X-AppSecret'), isNull, reason: '密钥本身不发');
    }
  });

  test('跳到别的主机（加速服务）：不带签名头', () async {
    fake.crossHostRedirect = true;
    final r = await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 5));
    expect(r.kind, MoDanmakuFetchKind.loaded);
    expect(fake.cdnRequests, hasLength(1));
    expect(fake.cdnRequests.single.headers.value('X-AppId'), isNull);
    expect(fake.cdnRequests.single.headers.value('X-Signature'), isNull);
  });

  test('重看命中缓存：一个请求都不发；过了缓存时长才重取', () async {
    var now = DateTime(2026, 11, 24, 12);
    final s = source(clock: () => now);
    await s.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    final n = fake.requests.length;
    final again = await s.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect(again.fromCache, isTrue);
    expect(fake.requests.length, n);
    // 存在盘上：重启（换一个新的缓存对象）还在。老番（2020 年开播）弹幕留 7 天、剧集表留 7 天
    now = now.add(const Duration(days: 6, hours: 23));
    expect((await source(clock: () => now).fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3))).fromCache, isTrue);
    expect(fake.requests.length, n);
    now = now.add(const Duration(hours: 2));
    await s.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect(fake.requests.length, n + 3);
  });

  test('连放同一部 3 集：剧集表 1 次、弹幕 3 次', () async {
    for (var i = 1; i <= 3; i++) {
      expect((await source().fetch(MoDanmakuQuery(subjectId: 425998, sort: i.toDouble()))).kind, MoDanmakuFetchKind.loaded);
    }
    expect((fake.count('bangumi'), fake.count('comment')), (1, 3));
  });

  test('在播的番新出的一集不在存着的表里：表放了半天以上才重取一次；没收录的番也一样', () async {
    var now = DateTime(2026, 11, 24, 12);
    fake.airDate = '2026-11-23T00:00:00';
    fake.episodes = 3;
    Future<MoDanmakuFetchKind> play(double sort) async =>
        (await source(clock: () => now).fetch(MoDanmakuQuery(subjectId: 425998, sort: sort))).kind;
    expect(await play(3), MoDanmakuFetchKind.loaded);
    expect(await play(4), MoDanmakuFetchKind.notMatched);
    expect(fake.count('bangumi'), 1, reason: '表刚取的，不为没对上再问');
    fake.episodes = 4;
    now = now.add(const Duration(hours: 13));
    expect(await play(4), MoDanmakuFetchKind.loaded);
    expect(await play(4), MoDanmakuFetchKind.loaded);
    expect((fake.count('bangumi'), fake.count('comment')), (2, 2));

    fake.bangumiNull = true;
    final before = fake.count('bangumi');
    Future<void> unknown() => source(clock: () => now).fetch(const MoDanmakuQuery(subjectId: 1, sort: 1));
    await unknown();
    await unknown();
    expect(fake.count('bangumi'), before + 1);
    now = now.add(const Duration(hours: 13));
    await unknown();
    expect(fake.count('bangumi'), before + 2);
  });

  group('次数用完', () {
    const third = MoDanmakuQuery(subjectId: 425998, sort: 3), fifth = MoDanmakuQuery(subjectId: 425998, sort: 5);

    test('停到下一个 UTC 零点（北京时间早上 8 点）：这段时间一个请求都不发，重启也记得；过了才再问', () async {
      var now = DateTime.utc(2026, 12, 20, 10);   // 北京时间 18:00
      MoDirectDanmakuSource s() => source(clock: () => now);
      expect((await s().fetch(third)).kind, MoDanmakuFetchKind.loaded);
      fake.commentReply = (403, '', const {'x-error-message': 'Daily quota exceeded'});
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.quota);
      final n = fake.requests.length;
      fake.commentReply = null;
      now = DateTime.utc(2026, 12, 20, 23, 59);
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.quota);
      expect((await s().fetch(const MoDanmakuQuery(subjectId: 77, sort: 1))).failure, MoDanmakuFailure.quota, reason: '剧集表也不白问');
      expect((await s().fetch(third)).fromCache, isTrue, reason: '取过的照样看得到');
      expect(fake.requests.length, n);
      now = DateTime.utc(2026, 12, 21, 0, 1);
      expect((await s().fetch(fifth)).kind, MoDanmakuFetchKind.loaded);
    });

    test('没说等多久的 429：先停 10 分钟，同一天再碰上才停到重置；第二天重新算', () async {
      var now = DateTime.utc(2026, 12, 20, 10);
      MoDirectDanmakuSource s() => source(clock: () => now);
      await s().fetch(third);
      fake.commentReply = (429, '', const {});
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.busy);
      final n = fake.count('comment');
      now = now.add(const Duration(minutes: 9));
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.busy);
      expect(fake.count('comment'), n);
      now = now.add(const Duration(minutes: 2));
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.quota);
      expect(fake.count('comment'), n + 1);
      now = DateTime.utc(2026, 12, 20, 23, 59);
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.quota);
      expect(fake.count('comment'), n + 1);
      now = DateTime.utc(2026, 12, 21, 9);
      expect((await s().fetch(fifth)).failure, MoDanmakuFailure.busy);
    });

    test('停到什么时候：有 Retry-After 照它，看不懂的按重置；每月的到下个月初；北京时间零点到 8 点之间也对', () {
      final now = DateTime.utc(2026, 12, 20, 10);
      DateTime at(DateTime now, {String? retryAfter, bool monthly = false}) =>
          moDandanStopAfter(now, quota: true, monthly: monthly, retryAfter: retryAfter).until;
      expect(at(now, retryAfter: '3600'), now.add(const Duration(hours: 1)));
      expect(at(now, retryAfter: 'Mon, 21 Dec 2026 03:00:00 GMT'), DateTime.utc(2026, 12, 21, 3));
      for (final v in [null, '', '0', 'soon', 'Mon, 14 Dec 2026 00:00:00 GMT']) {
        expect(at(now, retryAfter: v), DateTime.utc(2026, 12, 21), reason: '$v');
      }
      expect(at(DateTime.utc(2026, 12, 20, 17)), DateTime.utc(2026, 12, 21), reason: '北京时间 21 日凌晨 1 点：停到 8 点');
      expect(at(DateTime.utc(2026, 12, 31, 20)), DateTime.utc(2027));
      expect(at(now, monthly: true), DateTime.utc(2027));
      expect(at(DateTime.utc(2026, 11, 3), monthly: true), DateTime.utc(2026, 12));
    });

    test('电脑时间快了几分钟，刚过零点就再问、又说用完：先停 10 分钟，不又停一整天', () {
      final now = DateTime.utc(2026, 12, 21, 0, 1);
      final before = (at: DateTime.utc(2026, 12, 20, 10), until: DateTime.utc(2026, 12, 21), quota: true);
      final first = moDandanStopAfter(now, quota: true, before: before);
      expect(first, (at: now, until: now.add(const Duration(minutes: 10)), quota: true));
      expect(moDandanStopAfter(first.until, quota: true, before: first).until, DateTime.utc(2026, 12, 22));
    });

    test('文档没写限额回什么：402、429，和原因里明说次数、配额用完的；别的各归各的', () {
      String refused(int code, String message) => jsonEncode({'success': false, 'errorCode': code, 'errorMessage': message});
      for (final (status, body, header, failure) in <(int, String, String?, MoDanmakuFailure?)>[
        (429, '', null, MoDanmakuFailure.busy),
        (503, '', 'API rate limit', MoDanmakuFailure.busy),
        (402, '', null, MoDanmakuFailure.quota),
        (403, '', 'Daily quota exceeded', MoDanmakuFailure.quota),
        (429, '', 'monthly limit reached', MoDanmakuFailure.quota),
        (403, '', '时间戳超出允许范围', MoDanmakuFailure.denied),
        (403, '', '今日请求已达上限', MoDanmakuFailure.quota),
        (200, refused(5, '签名验证失败'), null, MoDanmakuFailure.server),
        (200, refused(5, '没有权限'), null, MoDanmakuFailure.server),
        (200, refused(9, '今日调用次数已超出限额'), null, MoDanmakuFailure.quota),
        for (final m in ['Missing Authentication Headers', 'Invalid Timestamp', 'Invalid AppId', 'Invalid Signature', 'Invalid AppSecret'])
          (403, '', m, MoDanmakuFailure.denied),
        (401, '', null, MoDanmakuFailure.denied),
        (200, refused(1, '服务器内部错误'), null, MoDanmakuFailure.server),
        (500, 'x', null, MoDanmakuFailure.server),
        (200, refused(4, '没有这部作品'), null, null),
        (404, '', null, null),
      ]) {
        final r = moReadDandanReply(status, body, errorHeader: header);
        expect((r.body, r.failure), (null, failure), reason: '$status $body $header');
      }
      expect(moReadDandanReply(200, '{"count":0,"comments":[]}').body, isNotNull);
      expect(moReadDandanReply(429, '', errorHeader: 'monthly limit reached').monthly, isTrue);
      expect(moReadDandanReply(200, refused(9, '本月调用次数已用完')).monthly, isTrue);
      expect(moReadDandanReply(200, refused(9, '今日调用次数已用完')).monthly, isFalse);
    });

    test('加速服务自己的错（跳转以后回的 403、429）：不算密钥不对，也不算次数用完', () async {
      fake.crossHostRedirect = true;
      for (final status in [401, 403, 429, 402]) {
        fake.cdnStatus = status;
        expect((await source().fetch(fifth)).failure, MoDanmakuFailure.server, reason: '$status');
      }
      fake.cdnStatus = 200;
      expect((await source().fetch(fifth)).kind, MoDanmakuFetchKind.loaded, reason: '没有停');
    });

    test('停的时间不可信（电脑时间改过）就不理', () async {
      final cache = MoDanmakuCache(dir, clock: () => DateTime(2026, 1, 1));
      final stop = (at: DateTime(2026, 1, 1), until: DateTime(2026, 1, 2), quota: true);
      await cache.stop('a comments', (at: DateTime(2029), until: DateTime(2030), quota: true));
      expect(await cache.stopOf('a comments'), isNull);
      await cache.stop('a comments', stop);
      expect(await cache.stopOf('a comments'), stop);
      expect(await cache.stopOf('b comments'), isNull, reason: '换了一把钥匙就不算');
    });
  });

  test('取不到新的时先用旧的缓存；不自动重试', () async {
    var now = DateTime(2026, 11, 24, 12);
    await source(clock: () => now).fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    now = now.add(const Duration(days: 8));
    fake.bgmtvStatus = 500;
    fake.commentReply = (500, '', const {});
    final n = fake.requests.length;
    final r = await source(clock: () => now).fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect((r.kind, r.fromCache, r.comments.length), (MoDanmakuFetchKind.loaded, true, 2));
    expect(fake.requests.length, n + 2, reason: '剧集表、弹幕各问一次');
  });

  test('转简体关掉时参数是 0，和开着的缓存分开', () async {
    final s = source();
    await s.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    await s.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3, chConvert: false));
    final comments = fake.requests.where((q) => q.uri.path == '/api/v2/comment/178590003').toList();
    expect(comments.map((q) => q.uri.queryParameters['chConvert']), ['1', '0']);
  });

  test('没收录这部番、对不上集：没对上，不猜', () async {
    fake.bangumiNull = true;
    final a = await source().fetch(const MoDanmakuQuery(subjectId: 1, sort: 3));
    expect(a.kind, MoDanmakuFetchKind.notMatched);
    fake.bangumiNull = false;
    final b = await source().fetch(const MoDanmakuQuery(subjectId: 2, sort: 30));
    expect(b.kind, MoDanmakuFetchKind.notMatched);
    expect(fake.requests.where((q) => q.uri.path.contains('/comment/')), isEmpty, reason: '没对上就不取弹幕');
  });

  test('过期很久的缓存文件取新的时候删掉', () async {
    final old = File('${dir.path}/comment_1_1r.json')..writeAsStringSync('{}');
    old.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 15)));
    final fresh = File('${dir.path}/comment_2_1r.json')..writeAsStringSync('{}');
    await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
  });

  group('缓存占多大', () {
    // 每个 1000 字节，隔一天用一次，0 最久没用
    Future<MoDanmakuCache> full(DateTime now) async {
      for (var i = 0; i < 6; i++) {
        File('${dir.path}/comment_${i}_1r.json')
          ..writeAsStringSync(jsonEncode({'comments': <Object>[], 'at': now.millisecondsSinceEpoch, 'x': ''}).padRight(1000))
          ..setLastModifiedSync(now.subtract(Duration(days: 6 - i)));
      }
      return MoDanmakuCache(dir, clock: () => now, maxBytes: 4500);
    }

    List<String> names() => dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

    test('超过上限：最久没用的先删；刚看过的留着；停到什么时候不算也不删', () async {
      final now = DateTime.now();
      final cache = await full(now);
      File('${dir.path}/stopped.json').writeAsStringSync('{"at":1}'.padRight(9000));
      File('${dir.path}/stopped.json').setLastModifiedSync(now.subtract(const Duration(days: 300)));
      await cache.readComments(0, ch: true, related: true);
      await cache.writeSeries(7, '');
      expect(names(), ['bgmtv_7.json', 'comment_0_1r.json', 'comment_3_1r.json', 'comment_4_1r.json', 'comment_5_1r.json', 'stopped.json']);
    });

    test('刚写的这一份再大也留着', () async {
      final cache = await full(DateTime.now());
      await cache.writeSeries(7, 'x' * 9000);
      expect(names(), ['bgmtv_7.json']);
    });

    test('清除：都删，只留停到什么时候', () async {
      final cache = await full(DateTime.now());
      final stop = (at: DateTime(2099), until: DateTime(2100), quota: true);
      await cache.stop('a series', stop);
      await cache.clear();
      expect(names(), ['stopped.json']);
      expect(await cache.lastStop('a series'), stop);
      await MoDanmakuCache(Directory('${dir.path}/none')).clear();
    });
  });

  test('跳转那一步的正文一直不结束：到时间算没取到，不一直等', () async {
    final stuck = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => stuck.close(force: true));
    stuck.listen((r) async {
      r.response
        ..statusCode = 302
        ..contentLength = 100
        ..headers.set('Location', '/next')
        ..write('x');
      await r.response.flush();
    });
    final s = MoDirectDanmakuSource(
        credentials: _creds,
        cache: MoDanmakuCache(dir),
        client: http.Client.new,
        base: Uri.parse('http://127.0.0.1:${stuck.port}'),
        timeout: const Duration(milliseconds: 300));
    final r = await s.fetch(const MoDanmakuQuery(subjectId: 1, sort: 1)).timeout(const Duration(seconds: 5));
    expect(r.failure, MoDanmakuFailure.unreachable);
  });

  test('没取到的原因：不认密钥（401）、那边出错（500）、连不上、次数用完（402）；404 当没找到', () async {
    final wrong = MoDirectDanmakuSource(
        credentials: const MoDandanCredentials('fake-app', 'wrong'), cache: MoDanmakuCache(dir), client: http.Client.new, base: fake.base);
    final a = await wrong.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect((a.kind, a.failure), (MoDanmakuFetchKind.failed, MoDanmakuFailure.denied));
    fake.bgmtvStatus = 500;
    expect((await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3))).failure, MoDanmakuFailure.server);
    final dead = MoDirectDanmakuSource(
        credentials: _creds, cache: MoDanmakuCache(dir), client: http.Client.new, base: Uri.parse('http://127.0.0.1:1'));
    final c = await dead.fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3));
    expect((c.kind, c.failure), (MoDanmakuFetchKind.failed, MoDanmakuFailure.unreachable));
    expect(dir.listSync(), isEmpty, reason: '没取到的不进缓存');
    fake.bgmtvStatus = 402;
    expect((await source().fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3))).failure, MoDanmakuFailure.quota);
    fake.bgmtvStatus = 404;
    expect((await MoDirectDanmakuSource(credentials: _creds, cache: MoDanmakuCache(Directory('${dir.path}/b')), client: http.Client.new, base: fake.base)
            .fetch(const MoDanmakuQuery(subjectId: 425998, sort: 3))).kind, MoDanmakuFetchKind.notMatched);
  });

  group('密钥的两种来源', () {
    test('先本机文件，再程序自带的；都没有就是没配置；测试时不用自带的', () async {
      Future<MoDandanCredentials?> resolve(MoDandanCredentials? file, String id, String secret, {Map<String, String> env = const {}}) =>
          moResolveDandanCredentials(readFile: () async => file, defineAppId: id, defineAppSecret: secret, env: env);
      final file = (await resolve(_creds, 'b', 'c'))!;
      expect((file.appId, file.builtIn), ('fake-app', false));
      final own = (await resolve(null, ' b ', 'c'))!;
      expect((own.appId, own.builtIn), ('b', true));
      expect(await resolve(null, 'b', ''), isNull);
      expect(await resolve(null, '', ''), isNull);
      expect(await resolve(null, 'b', 'c', env: {'MODUO_PROFILE': 'walk'}), isNull);
      // 明说这次要连真的才用自带的；单元测试里不认
      expect((await resolve(null, 'b', 'c', env: {'MODUO_PROFILE': 'walk', 'MODUO_ALLOW_LIVE': '1'}))!.builtIn, isTrue);
      expect(await resolve(null, 'b', 'c', env: {'FLUTTER_TEST': 'true', 'MODUO_PROFILE': 'walk', 'MODUO_ALLOW_LIVE': '1'}), isNull);
      // 自带的解不开：当没有密钥
      expect(await resolve(null, 'b', 'v1.AAAA'), isNull);
    });

    test('仓库的构建没有注入（值不进仓库）', () {
      expect(moDandanDefineAppId, isEmpty);
      expect(moDandanDefineAppSecret, isEmpty);
    });

    test('假服务地址只在测试时认，要像个网址', () {
      const official = 'https://api.dandanplay.net';
      Uri base(Map<String, String> env) => MoDirectDanmakuSource.defaultBase(env: env);
      expect('${base(const {})}', official);
      expect('${base({'MODUO_TEST_DANDANPLAY_BASE': 'http://127.0.0.1:18990'})}', official, reason: '正式配置不看');
      expect(base({'MODUO_PROFILE': 'walk', 'MODUO_TEST_DANDANPLAY_BASE': 'http://127.0.0.1:18990'}).port, 18990);
      expect('${base({'MODUO_PROFILE': 'walk', 'MODUO_TEST_DANDANPLAY_BASE': '不是网址'})}', official);
    });
  });
}
