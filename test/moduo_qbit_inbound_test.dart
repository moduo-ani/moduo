import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_connection.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_ini.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';

/// 连入状态：读下载器的日志、合成结论、「设置 → 连接」那一行。日志的写法照 5.3.0 实际输出和源码，
/// 不连真的下载器和路由器。

const _tryEn = 'Trying to listen on the following list of IP addresses: "0.0.0.0:51413,[::]:51413"';
const _okEn = 'Successfully listening on IP. IP: "192.168.1.5". Port: "TCP/51413"';
const _failEn = 'Failed to listen on IP. IP: "127.0.0.1". Port: "TCP/51413". Reason: "通常每个套接字地址(协议/网络地址/端口)只允许使用一次。"';
const _mapped = 'Port forwarding succeeded. Protocol: UPnP. Local address: "192.168.1.5". External port: 51413. '
    'Message: "successfully mapped port using UPnP. local: 192.168.1.5 external port: TCP/51413"';
String _mapFail(String proto, String reason) =>
    'Port forwarding failed. Protocol: $proto. Local address: "192.168.1.5". Message: "could not map port using $proto[192.168.1.5]: $reason"';

final _t0 = DateTime(2026, 12, 18, 9);

MoPortLog _log(List<String> messages, {DateTime? at}) {
  final log = MoPortLog();
  for (final (i, m) in messages.indexed) {
    log.add(MoQbitLogEntry(id: i, time: at ?? _t0, message: m));
  }
  return log;
}

MoInbound _of(
  String status, {
  List<String> log = const [],
  bool running = true,
  bool? upnp = true,
  bool? proxy = false,
  Duration after = const Duration(minutes: 12),
  DateTime? seen,
}) =>
    moInboundOf(
      running: running,
      reachability: moReachabilityOf(status),
      log: _log(log),
      portForwarding: upnp,
      btViaProxy: proxy,
      firewalledSince: seen ?? _t0,
      now: _t0.add(after),
    );

void main() {
  // 有界面测试的文件里默认拦掉一切 HTTP；这里要连本机的假 qBittorrent（只在 127.0.0.1）。
  setUpAll(() => HttpOverrides.global = null);

  group('读日志', () {
    test('监听：中英文都认；有一个地址成功就不算失败；换端口后重新算', () {
      expect(_log([_tryEn, _okEn]).listenFailed, isFalse);
      expect(_log([_tryEn, _okEn]).listeningSince, _t0);
      expect(_log([_tryEn, _failEn]).listenFailed, isTrue);
      expect(_log([_tryEn, _failEn, _okEn]).listenFailed, isFalse);
      final zh = _log([
        '尝试侦听下列 IP 地址列表：“0.0.0.0:51413”',
        '监听 IP 失败。IP：“127.0.0.1”。端口：“TCP/51413”。原因：“被占用”',
      ]);
      expect(zh.listenFailed, isTrue);
      zh.add(const MoQbitLogEntry(id: 9, time: null, message: '尝试侦听下列 IP 地址列表：“0.0.0.0:51414”'));
      expect(zh.listenFailed, isFalse);
      zh.add(MoQbitLogEntry(id: 10, time: _t0, message: '成功监听 IP。IP：“127.0.0.1”。端口：“TCP/51414”'));
      expect(zh.listeningSince, _t0);
    });

    test('WebUI 自己的监听、别的消息不算', () {
      final log = _log(['WebUI: Now listening on IP: 127.0.0.1, port: 8080', 'Web UI：正在监听 IP：127.0.0.1，端口：8080', 'Restored torrent.']);
      expect(log.listeningSince, isNull);
      expect(log.mapping, MoPortMapping.pending);
    });

    test('端口映射：成功、找不到路由器、路由器拒绝；有一种成功就算成功；重新打开后重新算', () {
      final ok = _log([_mapFail('NAT-PMP/PCP', 'no router found'), _mapped]);
      expect(ok.mapping, MoPortMapping.mapped);
      expect(ok.externalPort, 51413);
      expect(_log([_mapFail('UPnP', 'no router found')]).mapping, MoPortMapping.silent);
      expect(_log([_mapFail('UPnP', 'A socket operation was attempted to an unreachable network')]).mapping, MoPortMapping.silent);
      final no = _log([
        _mapFail('UPnP', 'no router found'),
        _mapFail('NAT-PMP/PCP', 'not authorized'),
      ]);
      expect(no.mapping, MoPortMapping.refused);
      expect(no.refusedMessage, 'not authorized');
      expect(_log([_mapFail('UPnP', 'unknown UPnP error (606)')]).mapping, MoPortMapping.refused);
      expect(_log([_mapFail('UPnP', 'The port mapping entry specified conflicts with a mapping assigned previously to another client')]).mapping,
          MoPortMapping.refused);
      expect(_log([_mapped, 'UPnP/NAT-PMP support: OFF']).mapping, MoPortMapping.pending);
    });

    test('同一条喂两遍不重复算；重启后编号从头来', () {
      final log = _log([_tryEn, _okEn]);
      expect(log.lastId, 1);
      expect(log.add(MoQbitLogEntry(id: 0, time: _t0, message: _tryEn)), isFalse);
      expect(log.listeningSince, isNotNull);
      log.reset();
      expect(log.lastId, -1);
      expect(log.listeningSince, isNull);
    });

    test('时间：秒和毫秒都认', () {
      final s = MoQbitLogEntry.fromJson({'id': 3, 'timestamp': 1797585600, 'type': 2, 'message': 'x'});
      final ms = MoQbitLogEntry.fromJson({'id': 3, 'timestamp': 1797585600000, 'type': 2, 'message': 'x'});
      expect(s.time, ms.time);
      expect(s.time!.toUtc().year, 2026);
    });
  });

  group('结论', () {
    test('几种状态和它们的写法、圆点', () {
      void check(MoInbound i, MoInboundState state, MoDiagDot dot, String title, String detail) {
        expect(i.state, state);
        expect(i.dot, dot);
        expect(MoConnText.inboundTitle(i), title);
        expect(MoConnText.inboundDetail(i), detail);
      }

      check(_of('connected'), MoInboundState.reachable, MoDiagDot.ok, '能连入', '别人能主动连到你');
      check(_of('firewalled', after: const Duration(minutes: 4, seconds: 20)), MoInboundState.waiting, MoDiagDot.neutral, '还没有人连入',
          '已等 4 分钟，刚启动时属正常');
      check(_of('firewalled', after: const Duration(seconds: 20)), MoInboundState.waiting, MoDiagDot.neutral, '还没有人连入', '刚启动时属正常');
      check(_of('disconnected', log: [_tryEn, _failEn]), MoInboundState.portClosed, MoDiagDot.warning, '端口没打开',
          '可能被别的程序占用，点上面的「随机」换一个');
      check(_of('disconnected'), MoInboundState.offline, MoDiagDot.warning, '没有连上网络', '连上以后才能下载和做种');
      check(_of('connected', running: false), MoInboundState.notRunning, MoDiagDot.neutral, '下载器没有在运行', '启动后才能看到');
    });

    test('外网连不进来：灰点，原因从上往下取第一个对得上的', () {
      String why({List<String> log = const [], bool? upnp = true, bool? proxy = false}) {
        final i = _of('firewalled', log: log, upnp: upnp, proxy: proxy);
        expect(i.state, MoInboundState.blocked);
        expect(i.dot, MoDiagDot.neutral);
        expect(MoConnText.inboundTitle(i), '外网连不进来');
        return MoConnText.inboundDetail(i);
      }

      expect(why(proxy: true, upnp: false, log: [_mapped]), '下载器的连接走了代理');
      expect(why(upnp: false, log: [_mapped]), '上面的「自动在路由器上打开端口」关着');
      expect(why(), '路由器没有回应，可能没开 UPnP');
      expect(why(log: [_mapFail('UPnP', 'no router found')]), '路由器没有回应，可能没开 UPnP');
      expect(why(log: [_mapFail('NAT-PMP/PCP', 'not authorized')]), '路由器没有同意打开端口');
      expect(why(log: [_mapped]), '路由器已打开端口，可能没有公网地址，或光猫那边还有一层路由');
      expect(_of('firewalled', log: [_mapFail('NAT-PMP/PCP', 'not authorized')]).routerMessage, 'not authorized');
    });

    test('摩多比下载器晚打开：按日志里开始监听的时间算，不从头等', () {
      final i = _of('firewalled', log: [_tryEn, _okEn], seen: _t0.add(const Duration(minutes: 11)), after: const Duration(minutes: 12));
      expect(i.state, MoInboundState.blocked);
    });
  });

  test('ini：日志固定写英文，新写的和每次启动前补的都有', () {
    final fresh = MoQbitIni.parse(moQbitDedicatedIni(
        webUiPort: 18182, username: 'moduo', passwordHash: MoQbitPassword.hash('pw'), torrentingPort: 42001, savePath: r'D:\M'));
    expect(fresh.get('Preferences', r'General\Locale'), 'en');
    final old = MoQbitIni.parse(moQbitPatchDedicatedIni('[Preferences]\r\nGeneral\\Locale=zh_CN\r\n', englishLog: true));
    expect(old.get('Preferences', r'General\Locale'), 'en');
  });

  group('接到下载器上（本机假 qBittorrent）', () {
    late FakeQbittorrent qbit;
    late MoDownloads d;
    var now = _t0;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      now = _t0;
      qbit = FakeQbittorrent()..connectionStatus = 'firewalled';
      await qbit.start();
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: qbit.uri.toString(), username: qbit.username, password: qbit.password);
      d = MoDownloads(settings: settings, source: MoManualQbitSource(settings), clock: () => now);
    });
    tearDown(() async {
      d.dispose();
      await qbit.close();
    });

    int logReads() => qbit.requests.where((r) => r.path == '/api/v2/log/main').length;
    void write(String m) => qbit.log.add((time: now.millisecondsSinceEpoch ~/ 1000, message: m));

    test('只有设置 → 连接开着时才读日志；隔 30 秒一次，只取新的；关了就不读', () async {
      write(_tryEn);
      write(_okEn);
      await d.load();
      expect(logReads(), 0);
      d.setWatchingInbound(true);
      await d.refresh();
      expect(logReads(), 1);
      expect(d.inboundWith(portForwarding: true).state, MoInboundState.waiting);
      now = _t0.add(const Duration(seconds: 10));
      await d.refresh();
      expect(logReads(), 1);
      now = _t0.add(const Duration(minutes: 11));
      write(_mapFail('UPnP', 'no router found'));
      await d.refresh();
      expect(logReads(), 2);
      final i = d.inboundWith(portForwarding: true);
      expect(i.state, MoInboundState.blocked);
      expect(i.reason, MoInboundReason.routerSilent);
      d.setWatchingInbound(false);
      now = _t0.add(const Duration(minutes: 20));
      await d.refresh();
      expect(logReads(), 2);
    });

    test('打开连接诊断时也读一次：端口映射写路由器的答复', () async {
      write(_mapped);
      await d.load();
      final diag = d.networkDiagnosis(prefs: await d.readNetPrefs());
      expect(logReads(), 1);
      expect(diag.items.firstWhere((x) => x.id == 'upnp').result, '已生效');
      expect(diag.items.firstWhere((x) => x.id == 'reach').result, '还没有人连入');
      expect(diag.headline, isNull);
    });

    test('日志读不到：不算连不上', () async {
      await d.load();
      d.setWatchingInbound(true);
      await qbit.close();
      qbit = FakeQbittorrent(); // tearDown 里关的是这个
      await d.refresh();
      expect(d.inboundWith().state, MoInboundState.notRunning);
    });
  });

  testWidgets('那一行：标题和说明在左，圆点加状态在右，行高 56；只显示不能点', (t) async {
    t.view.physicalSize = const Size(900, 400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> pump(MoInbound i) async {
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: Column(children: [SizedBox(width: 760, child: MoInboundRow(inbound: i))]))));
      await t.pumpAndSettle();
    }

    await pump(_of('firewalled', log: [_mapFail('NAT-PMP/PCP', 'not authorized')]));
    expect(t.getSize(find.byKey(const ValueKey('mo-dlset-inbound'))).height, 56);
    final dot = find.byKey(const ValueKey('mo-dlset-inbound-dot'));
    expect(t.getSize(dot), const Size(8, 8));
    expect(t.getTopLeft(find.text('外网连不进来')).dx - t.getTopRight(dot).dx, 8);
    expect(find.byTooltip('not authorized'), findsOneWidget);
    final c = t.element(dot).mo;
    expect((t.widget<Container>(dot).decoration! as BoxDecoration).color, c.textTertiary);
    await pump(_of('disconnected'));
    expect((t.widget<Container>(dot).decoration! as BoxDecoration).color, c.statusWarning);
    await pump(_of('connected', running: false));
    expect(t.widget<Text>(find.text('下载器没有在运行')).style!.color, c.textTertiary);
  });
}
