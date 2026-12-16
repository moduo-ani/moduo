import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_connection.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_speed.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_about_components.dart';
import 'package:nipaplay/moduo/shell/mo_close_prompt.dart';
import 'package:nipaplay/services/desktop_exit_preferences.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 设置 → 下载器 / 速度 / 连接、第一次关窗口时问一次、开机启动项、关于里的内置组件。
/// 不连真的下载器：客户端是假的，只记送了什么。

class _Client extends MoQbitClient {
  _Client({this.fail = false, this.ifaces = const []})
      : super(baseUrl: Uri.parse('http://127.0.0.1:1'), username: 'u', password: () async => 'p');
  final bool fail;
  final List<({String name, String value})> ifaces;
  static final sent = <Map<String, Object?>>[];

  @override
  Future<void> setPreferences(Map<String, Object?> values) async {
    if (fail) throw const MoQbitException(MoQbitErrorKind.unreachable, 'down');
    sent.add(values);
  }

  @override
  Future<List<({String name, String value})>> networkInterfaces() async => ifaces;

  @override
  Future<List<String>> interfaceAddresses(String iface) async => const ['192.168.1.5'];
}

class _Managed extends MoManagedQbit {
  _Managed({this.client})
      : super(
          apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
          secrets: MoSecretStore.memory(),
          dataDir: () async => Directory.systemTemp,
        );
  final MoQbitClient? client;

  @override
  Future<MoQbitClient?> connectedClient() async => client;
}

class _Downloads extends MoDownloads {
  _Downloads({this.conn = MoDownloadsConnection.connected, MoManagedQbit? managed})
      : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), managed: managed ?? _Managed());
  MoDownloadsConnection conn;

  @override
  MoDownloadsConnection get connection => conn;
  @override
  bool get managedMode => true;
  @override
  bool get managedNotRunning => conn == MoDownloadsConnection.unreachable;
  @override
  MoQbitServerState get server => const MoQbitServerState(dlSpeed: 0, upSpeed: 0);
  @override
  Future<void> load() async {}
}

MoQbitPrefs _prefs() => MoQbitPrefs(secrets: MoSecretStore.memory(), testProfile: () => false);

Future<void> _pump(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(1440, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: child)));
  await t.pumpAndSettle();
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(ValueKey(key)), text);
  await t.pump();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoAutostart.debugInstance = MoPrefsAutostart();
    _Client.sent.clear();
  });

  group('速度', () {
    testWidgets('没在运行：横幅写改动会在启动后生效；平时两项留空（不限），限速时 2048 / 1024；改了记下等启动后送', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await _pump(t, MoSpeedSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p));
      expect(find.text('下载器没有在运行，改动会在它启动后生效'), findsOneWidget);
      expect(find.text('留空为不限'), findsOneWidget);
      expect(find.text('下载页的限速键打开时，改用这一组'), findsOneWidget);
      final dl = t.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('mo-dlset-dl_limit')), matching: find.byType(EditableText)));
      expect(dl.controller.text, '');
      final alt = t.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('mo-dlset-alt_dl_limit')), matching: find.byType(EditableText)));
      expect(alt.controller.text, '2048');
      await _type(t, 'mo-dlset-dl_limit', '0');
      expect(find.byKey(const ValueKey('mo-dlset-dl_limit-bad')), findsOneWidget);
      expect(find.text('填 1 以上的整数，或留空'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(p.number('dl_limit'), 0, reason: '填错的不记');
      await _type(t, 'mo-dlset-dl_limit', '300');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(p.number('dl_limit'), 300);
      expect(_Client.sent, isEmpty);
    });

    testWidgets('在运行：送过去（限速换成字节/秒）；送不过去时退回原值，出「没有改成」带「重试」', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await _pump(t, MoSpeedSettingsPage(downloads: _Downloads(managed: _Managed(client: _Client())), prefs: p));
      expect(find.byKey(const ValueKey('mo-dlset-banner-running')), findsNothing);
      await _type(t, 'mo-dlset-up_limit', '512');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(_Client.sent.single, {'up_limit': 512 * 1024});
      await t.pumpWidget(const SizedBox());
      await _pump(t, MoSpeedSettingsPage(downloads: _Downloads(managed: _Managed(client: _Client(fail: true))), prefs: p));
      await _type(t, 'mo-dlset-up_limit', '64');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('没有改成：下载器没有回应'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(p.number('up_limit'), 512);
      // 提示条 4 秒后自己收起来，等它收完。
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    });

    testWidgets('按时间限速：开了才有时间段和哪几天；现在在时间段里时青点', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await p.set({'scheduler_enabled': true, 'schedule_from_hour': 1, 'schedule_to_hour': 7});
      await _pump(t, MoSpeedSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p, now: () => DateTime(2026, 11, 17, 3, 0)));
      expect(find.text('时间段'), findsOneWidget);
      expect(find.text('结束早于开始时，算到第二天'), findsOneWidget);
      expect(find.text('哪几天'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dlset-schedule-active')), findsOneWidget);
    });

    test('时间段：结束早于开始算到第二天；工作日、周末、单独某天', () {
      bool on(DateTime n, int f, int to, int days) =>
          moScheduleActive(now: n, fromHour: f, fromMin: 0, toHour: to, toMin: 0, days: days);
      final tueNight = DateTime(2026, 11, 17, 23, 30); // 周二
      expect(on(tueNight, 22, 6, 0), isTrue);
      expect(on(DateTime(2026, 11, 17, 5, 0), 22, 6, 0), isTrue);
      expect(on(DateTime(2026, 11, 17, 12, 0), 22, 6, 0), isFalse);
      expect(on(tueNight, 22, 6, 1), isTrue);
      expect(on(tueNight, 22, 6, 2), isFalse);
      expect(on(tueNight, 22, 6, 4), isTrue); // 3 = 周一，4 = 周二
      expect(on(tueNight, 22, 6, 3), isFalse);
    });
  });

  group('连接', () {
    testWidgets('默认值；端口填错红字；「随机」换一个 49152 以上的；没在运行时网卡下拉禁用', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await _pump(t, MoConnectionSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p));
      expect(find.text('下载器没有在运行，改动会在它启动后生效'), findsOneWidget);
      for (final s in ['监听端口', '连接数上限', 'DHT', '用户交换（PeX）', '本地发现', '连接协议', '加密', '匿名模式', '使用的网卡', '不用代理']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('下载器启动后才能选'), findsOneWidget);
      expect(find.text('同时上传的人数上限'), findsOneWidget);
      expect(find.textContaining('上传槽'), findsNothing);
      await _type(t, 'mo-dlset-listen_port', '80');
      expect(find.text('填 1024 到 65535'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mo-dlset-random-port')));
      await t.pumpAndSettle();
      expect(p.number('listen_port'), inInclusiveRange(49152, 65535));
      // 连接数留空 = 不限（-1）。
      await _type(t, 'mo-dlset-max_connec', '');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(p.number('max_connec'), -1);
    });

    testWidgets('代理：单独填写展开几格；没填完黄点；HTTP 时黄点提示 UDP；SOCKS4 没有用户名和密码', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await p.set({'moduo_proxy_mode': 'custom'});
      await _pump(t, MoConnectionSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p));
      expect(find.byKey(const ValueKey('mo-dlset-proxy-fields')), findsOneWidget);
      expect(find.text('还没填完，现在没有走代理'), findsOneWidget);
      expect(find.text('和其他下载者的连接也走代理'), findsOneWidget);
      await p.set({'moduo_proxy_host': '127.0.0.1', 'moduo_proxy_port': 8080, 'moduo_proxy_kind': 'HTTP'});
      await t.pumpAndSettle();
      expect(find.text('HTTP 代理带不了 UDP 的 Tracker，能用 SOCKS5 时选 SOCKS5'), findsOneWidget);
      await p.set({'moduo_proxy_kind': 'SOCKS4'});
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dlset-proxy-user')), findsNothing);
      expect(find.text('摩多不提供代理。走代理后，Tracker 记下的是代理的地址，别人可能连不上你'), findsOneWidget);
    });

    testWidgets('代理和摩多一样：第二行写设置 → 网络里的代理', (t) async {
      final net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '',
          moduo: MoModuoService(builtinApi: const [], publicKeys: const {}));
      await net.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: 7890);
      final p = MoQbitPrefs(secrets: MoSecretStore.memory(), testProfile: () => false, net: net);
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await p.set({'moduo_proxy_mode': 'moduo'});
      await _pump(t, MoConnectionSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p, net: net));
      expect(find.text('设置 → 在线服务里的代理：127.0.0.1:7890'), findsOneWidget);
    });

    testWidgets('选中的网卡现在不在：仍然写着它的名字，黄点；下面有「地址」一行', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      await p.set({'current_network_interface': 'vpn_1', 'current_interface_name': 'VPN'});
      final d = _Downloads(managed: _Managed(client: _Client(ifaces: const [(name: '以太网', value: 'ethernet_1')])));
      await _pump(t, MoConnectionSettingsPage(downloads: d, prefs: p));
      expect(find.text('这块网卡现在不在，下载和做种都连不上'), findsOneWidget);
      expect(find.text('VPN'), findsOneWidget);
      expect(find.text('地址'), findsOneWidget);
    });

    testWidgets('从诊断来：滚到「代理」一组', (t) async {
      final p = _prefs();
      await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
      t.view.physicalSize = const Size(1440, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      MoDlSettingsAnchor.pending = MoDlSettingsAnchor.proxy;
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: MoConnectionSettingsPage(downloads: _Downloads(conn: MoDownloadsConnection.unreachable), prefs: p))));
      await t.pumpAndSettle();
      expect(MoDlSettingsAnchor.pending, isNull);
      final y = t.getTopLeft(find.text('代理')).dy;
      expect(y, inInclusiveRange(0, 80), reason: '组标题在画布顶上往下 24 左右');
    });
  });

  group('运行和关窗口', () {
    test('第一次关窗口时问一次：用户自己动过开关、以前选过「关闭窗口时」的不问', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await DesktopExitPreferences.closeAsked(), isFalse);
      await DesktopExitPreferences.setKeepRunningInBackground(true);
      expect(await DesktopExitPreferences.closeAsked(), isTrue);
      SharedPreferences.setMockInitialValues({DesktopExitPreferences.key: 'close'});
      expect(await DesktopExitPreferences.closeAsked(), isTrue);
    });

    testWidgets('对话框：标题、正文、「继续运行」「退出摩多」；Esc 关掉是 null', (t) async {
      bool? result = false;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () async => result = await moAskKeepRunning(context), child: const Text('go')))),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('关闭窗口后继续在后台运行？'), findsOneWidget);
      expect(find.text('摩多会缩到系统托盘，下载和做种不中断。以后可以在设置里更改。'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mo-close-prompt-quit')));
      await t.pumpAndSettle();
      expect(result, isFalse);
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mo-close-prompt-keep')));
      await t.pumpAndSettle();
      expect(result, isTrue);
    });

    test('开机启动项：写当前用户的 Run，命令行带 --autostart；关掉时删掉；测试配置只记在设置里', () async {
      final calls = <List<String>>[];
      var stored = '';
      final a = MoRegistryAutostart(
        exe: r'C:\Moduo\Moduo.exe',
        reg: (args) async {
          calls.add(args);
          if (args.first == 'add') stored = args[args.indexOf('/d') + 1];
          if (args.first == 'delete') stored = '';
          final out = stored.isEmpty ? '' : '    Moduo    REG_SZ    $stored';
          return ProcessResult(0, stored.isEmpty && args.first == 'query' ? 1 : 0, out, '');
        },
      );
      expect(await a.enabled(), isFalse);
      await a.setEnabled(true);
      expect(calls.last, containsAllInOrder(['add', MoAutostart.runKey, '/v', 'Moduo']));
      expect(stored, r'"C:\Moduo\Moduo.exe" --autostart');
      expect(calls.last, isNot(contains('HKLM')));
      expect(await a.enabled(), isTrue);
      await a.setEnabled(false);
      expect(calls.last.first, 'delete');
      expect(MoAutostart.launchedAtLogin(['--autostart']), isTrue);
      expect(MoAutostart.launchedAtLogin(const []), isFalse);
      final fake = MoPrefsAutostart();
      await fake.setEnabled(true);
      expect(await fake.enabled(), isTrue);
    });
  });

  group('关于摩多：内置的组件', () {
    testWidgets('三行加「全部组件和许可证」，每行有「许可证」「源码」；进下一层列出其余的', (t) async {
      var all = false;
      await _pump(t, Column(children: [
        MoAboutComponentsGroup(onShowAll: () => all = true, downloads: _Downloads(conn: MoDownloadsConnection.unreachable)),
      ]));
      expect(find.text('内置的组件'), findsOneWidget);
      expect(find.text('下载和做种 · 5.3.0'), findsOneWidget);
      expect(find.text('反吸血 · 开启时另外下载'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('许可证'), findsNWidgets(3));
      expect(find.text('源码'), findsNWidgets(3));
      await t.tap(find.byTooltip('全部组件和许可证'));
      expect(all, isTrue);
      await t.pumpWidget(const SizedBox());
      var licenses = false;
      await _pump(t, MoAllComponentsBody(onBack: () {}, qbitVersion: '5.3.0', onShowLicenses: () => licenses = true));
      // 顺序：uosc 挨着 libmpv，libdatachannel 挨着 libtorrent
      const order = ['qBittorrent', 'PeerBanHelper', 'libmpv', 'uosc', 'libtorrent', 'libdatachannel', 'Qt', 'OpenSSL', 'Boost', 'zlib'];
      final ys = [for (final n in order) t.getTopLeft(find.byKey(ValueKey('mo-about-component-$n'))).dy];
      for (var i = 1; i < ys.length; i++) {
        expect(ys[i], greaterThan(ys[i - 1]), reason: order[i]);
      }
      expect(find.text('WebTorrent 连接 · 0.24.1'), findsOneWidget);
      expect(find.text('许可证全文'), findsOneWidget);
      expect(find.text('上面这些和摩多用到的其他开源库'), findsOneWidget);
      await t.tap(find.byTooltip('许可证全文'));
      expect(licenses, isTrue);
    });
  });
}
