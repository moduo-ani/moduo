import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/net/mo_site_queue.dart';

const String _rss = '<rss version="2.0"><channel><title>x</title></channel></rss>';

/// 资源站的排队：看着的那一页先发、页面关了就断开、同一份不取两次、响应超时和连不上分得开。
void main() {
  // 到了对方那里的请求（搜索词），和还没回的。
  late List<String> sent;
  late Map<String, Completer<http.Response>> held;
  setUp(() {
    sent = [];
    held = {};
  });

  MoSiteClient client({MoBangumiCache? cache, Duration? timeout}) => MoSiteClient(
        MoReleaseSite.dmhy,
        client: () => MockClient((r) {
          final kw = r.url.queryParameters['keyword'] ?? r.url.path;
          sent.add(kw);
          return (held[kw] = Completer<http.Response>()).future;
        }),
        host: () => 'dmhy.test',
        cache: cache,
        minInterval: Duration.zero,
        timeout: timeout ?? const Duration(seconds: 60),
      );
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));
  void reply(String kw) => held[kw]!.complete(http.Response(_rss, 200));
  Future<Object?> outcome(Future<Object?> f) => f.then<Object?>((_) => 'ok', onError: (Object e) => e);

  test('一次一个：后打开的那一页先发，先打开的在后，订阅源自己查的最后', () async {
    final c = client();
    final a = MoPageRequests(), b = MoPageRequests();
    final all = [
      c.search('first'),
      c.slot(() async => sent.add('feed')),
      a.run(() => c.search('a1')),
      a.run(() => c.search('a2')),
      c.search('nobody'),
      b.run(() => c.search('b')),
    ];
    await settle();
    final order = <String>[];
    while (order.length < 5) {
      final now = sent.where((s) => s != 'feed').last;
      if (order.contains(now)) break;
      order.add(now);
      reply(now);
      await settle();
    }
    await Future.wait(all);
    expect(sent, ['b', 'a1', 'a2', 'first', 'nobody', 'feed']);
  });

  test('正在取的时候排进来的：取完这个，看着的那一页先发', () async {
    final c = client();
    final feed = Completer<void>();
    final background = [
      c.slot(() async {
        sent.add('feed1');
        await feed.future;
      }),
      c.slot(() async => sent.add('feed2')),
    ];
    await settle();
    final page = MoPageRequests().run(() => c.search('page'));
    await settle();
    expect(sent, ['feed1']);
    feed.complete();
    await settle();
    expect(sent, ['feed1', 'page']);
    reply('page');
    await Future.wait([...background, page]);
    expect(sent, ['feed1', 'page', 'feed2']);
  });

  test('页面关了：没发的不发，正在取的不等了，下一个马上发；不算没取到，不冷却', () async {
    final c = client();
    final left = MoPageRequests(), now = MoPageRequests();
    final gone = [outcome(left.run(() => c.search('x1'))), outcome(left.run(() => c.search('x2')))];
    await settle();
    final mine = now.run(() => c.search('mine'));
    await settle();
    expect(sent, ['x1']);
    left.cancel();
    expect(await Future.wait(gone), everyElement(isA<MoSiteUnavailable>()));
    await settle();
    expect(sent, ['x1', 'mine']);
    expect(c.coolingUntil, isNull);
    reply('mine');
    await mine;
    expect(await outcome(left.run(() => c.search('x3'))), isA<MoSiteUnavailable>(), reason: '已经关了的页面不再发');
    expect(sent, ['x1', 'mine']);
  });

  test('同一份正在取：等它，不再排一次；取它的那一页关了，还开着的自己取', () async {
    final c = client(cache: MoMemoryBangumiCache());
    final page = MoPageRequests(), dialog = MoPageRequests();
    final one = page.run(() => c.search('x')), two = dialog.run(() => c.search('x', refresh: true));
    await settle();
    reply('x');
    await Future.wait([one, two]);
    expect(sent, ['x']);

    final gone = outcome(page.run(() => c.search('y')));
    final still = dialog.run(() => c.search('y'));
    await settle();
    page.cancel();
    await gone;
    await settle();
    expect(sent, ['x', 'y', 'y']);
    reply('y');
    expect((await still).value.releases, isEmpty);
  });

  test('真连接：页面关了、到时间了，对方都看到断开', () async {
    // 裸套接字：先回一半，一直不收尾；对方断开时这一头的流就结束。
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <Socket>[];
    addTearDown(() async {
      for (final s in sockets) {
        s.destroy();
      }
      await server.close();
    });
    final arrived = [Completer<void>(), Completer<void>()], closed = [Completer<void>(), Completer<void>()];
    server.listen((s) {
      final n = sockets.length;
      sockets.add(s);
      void gone([Object? _]) {
        if (!closed[n].isCompleted) closed[n].complete();
      }

      s.listen((_) {
        s.write('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\n<rss>');
        if (!arrived[n].isCompleted) arrived[n].complete();
      }, onDone: gone, onError: gone);
      s.done.then(gone, onError: gone);
    });
    final uri = Uri.parse('http://127.0.0.1:${server.port}/');
    Future<http.Response> get(Duration timeout, [MoPageRequests? page]) =>
        MoSiteQueue.get(IOClient(HttpClient()), uri, headers: const {}, timeout: timeout, page: page);

    final page = MoPageRequests();
    final left = expectLater(get(const Duration(seconds: 30), page), throwsA(isA<MoPageLeft>()));
    await arrived[0].future;
    expect(closed[0].isCompleted, isFalse);
    page.cancel();
    await left;
    await closed[0].future.timeout(const Duration(seconds: 5));

    final late = expectLater(get(const Duration(milliseconds: 300)), throwsA(isA<TimeoutException>()));
    await arrived[1].future;
    await late;
    await closed[1].future.timeout(const Duration(seconds: 5));
  });

  test('响应超时和连不上分得开；冷却里照上一次的原因', () async {
    final slow = client(timeout: const Duration(milliseconds: 20));
    for (var i = 0; i < 2; i++) {
      final e = await outcome(slow.search('x')) as MoSiteUnavailable;
      expect((e.timedOut, e.connectivity), (true, true), reason: i == 0 ? '超时' : '冷却里');
    }
    expect(sent, ['x']);
    final mikan = MoMikanClient(client: () => MockClient((_) => Completer<http.Response>().future), host: () => 'mikan.test', timeout: const Duration(milliseconds: 20));
    expect((await outcome(mikan.search('x')) as MoMikanUnavailable).timedOut, isTrue);
    final off = MoMikanClient(client: () => MockClient((_) async => throw const SocketException('down')), host: () => 'mikan.test');
    final e = await outcome(off.search('x')) as MoMikanUnavailable;
    expect((e.timedOut, e.connectivity), (false, true));
  });
}
