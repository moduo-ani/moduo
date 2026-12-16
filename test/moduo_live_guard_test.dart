// 测试配置下不连真实站点（收尾任务）：只放行回环地址、测试域名和本机网卡上的地址，别的按「连不上」处理。
// 不联网：被拦的请求在建连接之前就失败；放行的只连本机起的服务。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/net/mo_live_guard.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoLiveGuard.debugReset();
    MoLiveGuard.debugActive = true;
  });
  tearDown(() => MoLiveGuard.debugActive = null);

  test('放行：回环地址、保留的测试域名、本机网卡上的地址；别的都不放（包括局域网里别人的机器）', () {
    for (final h in ['localhost', '127.0.0.1', '127.8.8.8', '::1', '[::1]', 'rss.example.test', 'mikan.example.test', 'a.example', 'x.invalid', 'example.com', 'api.example.net', 'img.example.org']) {
      expect(MoLiveGuard.allows(h), isTrue, reason: h);
    }
    for (final h in ['api.bgm.tv', 'lain.bgm.tv', 'mikanani.me', 'mikanime.tv', 'share.dmhy.org', 'acg.rip', 'api.dandanplay.net', 'github.com', 'example.com.evil.net', 'notexample.com', '192.168.1.20', '10.0.0.5']) {
      expect(MoLiveGuard.allows(h), isFalse, reason: h);
    }
    MoLiveGuard.debugAddLocal('192.168.1.20');
    expect(MoLiveGuard.allows('192.168.1.20'), isTrue, reason: '本机自己的地址');
    expect(MoLiveGuard.allows('192.168.1.21'), isFalse);
  });

  test('只在测试配置下拦；放开时什么都不拦', () {
    expect(MoLiveGuard.check(Uri.parse('https://mikanani.me/')), isA<SocketException>());
    expect(MoLiveGuard.blocked, contains('mikanani.me'));
    MoLiveGuard.debugActive = false;
    expect(MoLiveGuard.check(Uri.parse('https://mikanani.me/')), isNull);
  });

  test('摩多的联网出口：被拦的主机建连接之前就失败，算「连不上」；本机的照常连', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => r.response
      ..write('ok')
      ..close());
    addTearDown(() => server.close(force: true));
    final net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '');
    final client = net.client();
    final ok = await client.get(Uri.parse('http://127.0.0.1:${server.port}/'));
    expect(ok.body, 'ok');
    Object? error;
    try {
      await client.get(Uri.parse('https://mikanani.me/Home/Bangumi/1'));
    } catch (e) {
      error = e;
    }
    expect(error, isNotNull);
    expect(moIsConnectivityError(error!), isTrue);
    expect('$error', contains('测试配置已拦下 mikanani.me'));
  });

  test('全局拦截套在别的 HttpClient 外面：底座直接 new HttpClient() 的请求也拦', () async {
    final guarded = MoGuardedHttpClient(HttpClient());
    addTearDown(guarded.close);
    await expectLater(guarded.getUrl(Uri.parse('https://api.dandanplay.net/api/v2/x')), throwsA(isA<SocketException>()));
    await expectLater(guarded.get('lain.bgm.tv', 443, '/'), throwsA(isA<SocketException>()));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => r.response.close());
    addTearDown(() => server.close(force: true));
    final req = await guarded.getUrl(Uri.parse('http://127.0.0.1:${server.port}/'));
    expect((await req.close()).statusCode, 200);
  });

  test('Bangumi 客户端经出口发到被拦的主机：报「连不上」，冷却，不是崩溃', () async {
    final net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '', moduo: MoModuoService(builtinApi: const [], publicKeys: const {}));
    final c = MoBangumiClient(httpClient: net.client(), version: '0.1.0', enabled: () => true, endpoint: () => net.bangumiEndpoint, delay: (_) async {});
    await expectLater(c.subject(400602), throwsA(isA<MoBangumiUnavailable>().having((e) => e.connectivity, 'connectivity', isTrue)));
    expect(MoLiveGuard.blocked, contains('api.bgm.tv'));
  });
}
