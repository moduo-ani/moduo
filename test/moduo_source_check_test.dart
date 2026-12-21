// 收尾 · 启动联网检查：底座的连接状态检测在「联网识别」「找番」都关着时不发请求（结果「未检测」）；开着时
// 测的是现在的番剧资料来源，走 MoNet。不联网：真实主机都被测试拦截（MoLiveGuard）挡在建连接之前，
// 只连本机起的假服务。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_live_guard.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';
import 'package:nipaplay/moduo/net/mo_source_check.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/services/server_connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingProbe extends MoNetProbe {
  _CountingProbe(MoNet net) : super(net: net);
  int calls = 0;
  @override
  Future<MoProbeResult> bangumiApi() async {
    calls++;
    return const MoProbeResult(outcome: MoProbeOutcome.ok, host: 'x');
  }

  @override
  Future<MoProbeResult> moduo() async {
    calls++;
    return const MoProbeResult(outcome: MoProbeOutcome.ok, host: 'x');
  }
}

MoNet _net({MoModuoService? moduo}) => MoNet(
    secrets: MoSecretStore.memory(),
    readSystemRegistry: () async => '',
    moduo: moduo ?? MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: true));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoLiveGuard.debugReset();
    MoLiveGuard.debugActive = true;
  });
  tearDown(() => MoLiveGuard.debugActive = null);

  test('两个开关都关着：不发请求，结果是「未检测」（null）', () async {
    final net = _net();
    final probe = _CountingProbe(net);
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => false, discoverEnabled: () => false, net: net, probe: probe), isNull);
    expect(probe.calls, 0);
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => false, discoverEnabled: () => true, net: net, probe: probe), isTrue);
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => true, discoverEnabled: () => false, net: net, probe: probe), isTrue);
    expect(probe.calls, 2);
  });

  test('开着时测的是现在的来源：官方是 api.bgm.tv，自定义是填的地址（都经 MoNet，被测试拦截挡下）', () async {
    final net = _net();
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => true, discoverEnabled: () => false, net: net), isFalse);
    expect(MoLiveGuard.blocked, {'api.bgm.tv'});
    net
      ..bgmSource = MoBgmSource.custom
      ..bgmApi = 'https://bgm-api.mirror-check.zz';
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => true, discoverEnabled: () => false, net: net), isFalse);
    expect(MoLiveGuard.blocked, {'api.bgm.tv', 'bgm-api.mirror-check.zz'});
  });

  test('来源是摩多服务：取 /v1/meta，连上算可用', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>[];
    server.listen((r) {
      paths.add(r.uri.path);
      r.response
        ..headers.contentType = ContentType.json
        ..write('{"data_version":"2026-11-10"}')
        ..close();
    });
    addTearDown(() => server.close(force: true));
    final moduo = MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: true)..override = 'http://127.0.0.1:${server.port}';
    final net = _net(moduo: moduo)..bgmSource = MoBgmSource.moduo;
    expect(await moCheckSourceConnectivity(recognitionEnabled: () => false, discoverEnabled: () => true, net: net), isTrue);
    expect(paths, ['/v1/meta']);
    expect(MoLiveGuard.blocked, isEmpty);
  });

  test('底座的连接状态检测：全新安装时识别、找番默认开，启动检测只测现在的番剧资料来源；弹弹play 不测', () async {
    await MoRecognitionSettings.instance.load();
    await MoDiscoverSettings.instance.load();
    expect(MoRecognitionSettings.instance.enabled, isTrue);
    expect(MoDiscoverSettings.instance.enabled, isTrue);
    await ServerConnectivityService.instance.checkConnectivity();
    expect(ServerConnectivityService.instance.bangumiAvailable, isFalse, reason: '全新安装的来源是摩多服务，测试里被拦下');
    expect(ServerConnectivityService.instance.dandanplayAvailable, isNull, reason: '弹弹play 不测（底座的弹弹play 客户端没有服务器）');
    expect(MoLiveGuard.blocked, {'api.moduo.tv'}, reason: '只有番剧资料来源这一个');
  });

  test('底座的连接状态检测：自己关了识别和找番时启动检测一个请求都不发，Bangumi 是「未检测」', () async {
    SharedPreferences.setMockInitialValues(
        {MoRecognitionSettings.enabledKey: false, MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
    await MoRecognitionSettings.instance.load();
    await MoDiscoverSettings.instance.load();
    expect(MoRecognitionSettings.instance.enabled, isFalse);
    expect(MoDiscoverSettings.instance.enabled, isFalse);
    await ServerConnectivityService.instance.checkConnectivity();
    expect(ServerConnectivityService.instance.bangumiAvailable, isNull);
    expect(ServerConnectivityService.instance.dandanplayAvailable, isNull, reason: '弹弹play 不测（底座的弹弹play 客户端没有服务器）');
    expect(MoLiveGuard.blocked, isEmpty, reason: '连被拦的请求都没有');
  });
}
