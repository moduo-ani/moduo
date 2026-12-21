import 'dart:io';

import 'moduo_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
import 'package:nipaplay/moduo/shell/mo_close_prompt.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/providers/app_language_provider.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/providers/settings_provider.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/theme_notifier.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 截图集：设置里的「下载」三页。平时跳过，`MODUO_CANVAS_DIR`
/// 设了才画（串行跑）。数据全是编的，不连下载器、不读这台机器的设置。
const _fonts = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
  'Microsoft YaHei': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

Future<void> _loadFonts() async {
  for (final e in _fonts.entries) {
    final l = FontLoader(e.key);
    for (final p in e.value) {
      l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await l.load();
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final rel in ['artifacts/material_fonts/materialicons-regular.otf', 'bin/cache/artifacts/material_fonts/materialicons-regular.otf']) {
      final f = File('${dir.path}/$rel');
      if (f.existsSync()) {
        await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
        return;
      }
    }
    dir = dir.parent;
  }
}

final List<UnifiedAppPage> _pages = buildUnifiedAppPages(availability: const AppPageAvailability(showWebDAV: false, showDownloader: true));

const _save = r'D:\Anime\下载';
const _gb = 1024 * 1024 * 1024;

class _Client extends MoQbitClient {
  _Client({this.ifaces = const [(name: '以太网', value: 'ethernet_1'), (name: 'WLAN', value: 'wireless_1')]})
      : super(baseUrl: Uri.parse('http://127.0.0.1:1'), username: 'u', password: () async => 'p');
  final List<({String name, String value})> ifaces;
  @override
  Future<void> setPreferences(Map<String, Object?> values) async {}
  @override
  Future<List<({String name, String value})>> networkInterfaces() async => ifaces;
  @override
  Future<List<String>> interfaceAddresses(String iface) async => const ['192.168.1.5', 'fe80::1'];
}

class _Managed extends MoManagedQbit {
  _Managed({this.running = true, this.ifaces})
      : super(
          apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const [], start: (_, __) async => throw StateError('截图测试里不启动程序')),
          secrets: MoSecretStore.memory(),
          dataDir: () async => Directory.systemTemp,
        );
  final bool running;
  final List<({String name, String value})>? ifaces;
  @override
  Future<MoQbitClient?> connectedClient() async => running ? (ifaces == null ? _Client() : _Client(ifaces: ifaces!)) : null;

  // 截图集里什么程序都不启动（外框启动时会调 onAppStart）。
  @override
  Future<void> onAppStart() async {}
  @override
  Future<MoQbitStartResult> ensureRunning() async => lastStartResult ?? MoQbitStartResult.ready;
  @override
  Future<MoQbitInstall?> install({bool refresh = false}) async => const MoQbitInstall(exe: r'C:\Moduo\qbittorrent-nox\qbittorrent-nox.exe');
  @override
  bool get programMissing => false;
  // 老用户改用 Anime 的那一行：程序目录是编的 C:\Moduo（和上面 qBittorrent 的位置一致），不去真实的临时目录试写。
  @override
  Future<String?> animeDirOffer() async => r'C:\Moduo\dkp\anime';
}

class _Downloads extends MoDownloads {
  _Downloads({this.conn = MoDownloadsConnection.connected, this.missing = false, required MoManagedQbit managed})
      : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), managed: managed);
  MoDownloadsConnection conn;
  bool missing;

  /// 连入状态：外网连不进来，路由器没有回应。
  static const _blocked = MoInbound(MoInboundState.blocked, reason: MoInboundReason.routerSilent);
  @override
  MoInbound inboundWith({bool? portForwarding}) =>
      conn == MoDownloadsConnection.connected ? _blocked : const MoInbound(MoInboundState.notRunning);
  @override
  MoDownloadsConnection get connection => conn;
  @override
  bool get managedMode => true;
  @override
  bool get managedNotRunning => conn == MoDownloadsConnection.unreachable && !missing;
  @override
  bool get managedMissing => missing;
  @override
  MoQbitVersion? get version => const MoQbitVersion(app: 'v5.3.0', api: '2.16.2');
  @override
  MoQbitServerState get server => const MoQbitServerState(dlSpeed: 3355443, upSpeed: 1153433, freeSpace: 182 * _gb);
  @override
  Future<void> load() async {}
}

void _release() {
  MoBangumiSync.instance.dispose();
  MoBangumiSync.debugInstance = null;
  MoDownloads.debugInstance = null;
  MoManagedQbit.debugInstance = null;
  MoQbitPrefs.debugInstance = null;
  MoNet.debugInstance = null;
  MoDownloaderSettingsPage.debugPathExists = null;
}

void main() {
  final key = GlobalKey();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoAutostart.debugInstance = MoPrefsAutostart();
    MoSecretStore.debugOverride = MoSecretStore.memory();
  });
  tearDown(() => MoSecretStore.debugOverride = null);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(seconds: 1));
  }

  /// 摩多记的设置（下载器的值），加一条「下完入库」的对应。
  Future<MoQbitPrefs> setupPrefs({Map<String, Object?> more = const {}, MoNet? net}) async {
    final p = MoQbitPrefs(secrets: MoSecretStore.memory(), testProfile: () => false, net: net);
    await p.recordFresh(savePath: _save, listenPort: 51413);
    if (more.isNotEmpty) await p.set(more);
    await MoDownloadsSettings(secrets: MoSecretStore.memory()).setMappings(const [
      MoPathMapping(qbitPrefix: _save, source: MoSourceRef(MoSourceKind.local, r'D:\Anime', label: r'D:\Anime'), relPath: ''),
    ]);
    MoQbitPrefs.debugInstance = p;
    return p;
  }

  Future<void> host(
    WidgetTester t, {
    required String page,
    int width = 1440,
    bool light = false,
    MoDownloadsConnection conn = MoDownloadsConnection.connected,
    bool missing = false,
    MoQbitStartResult? lastStart,
    bool starting = false,
    List<({String name, String value})>? ifaces,
    bool Function(String)? exists,
  }) async {
    await t.runAsync(_loadFonts);
    final size = Size(width.toDouble(), width == 960 ? 600 : 900);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final managed = _Managed(running: conn == MoDownloadsConnection.connected, ifaces: ifaces)
      ..lastStartResult = lastStart
      ..starting = starting;
    MoManagedQbit.debugInstance = managed;
    MoDownloads.debugInstance = _Downloads(conn: conn, missing: missing, managed: managed);
    MoDownloaderSettingsPage.debugPathExists = exists ?? (_) => true;
    final controller = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, AppPageIds.home));
    addTearDown(controller.dispose);
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeNotifier>(create: (_) => ThemeNotifier(initialThemeMode: light ? ThemeMode.light : ThemeMode.dark)),
          ChangeNotifierProvider<AppearanceSettingsProvider>(create: (_) => AppearanceSettingsProvider()),
          ChangeNotifierProvider<SettingsProvider>(create: (_) => SettingsProvider()),
          ChangeNotifierProvider<AppLanguageProvider>(create: (_) => AppLanguageProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MoShellFrame(
            pageDefinitions: _pages,
            pages: [for (final _ in _pages) const SizedBox()],
            tabController: controller,
            hasVideo: false,
            isMaximized: false,
            onMinimize: () {},
            onMaximizeRestore: () {},
            onClose: () {},
            onOpenSettings: () {},
            onStartWindowDrag: () {},
            onOpenFile: () {},
            // 圆形小窗播放层以外一直在：没有视频时右下角是空的圆，截图集里每屏都该有。
            playerFrameBuilder: (context) => const ColoredBox(color: Colors.black),
            settingsPageBuilder: moBuildSettingsPage,
          ),
        ),
      ),
    ));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
    await settle(t);
    // 960 宽时窗口只有 600 高，「下载器」「连接」在设置导航的可见范围下面，先滚出来再点（不然点空，停在外观页）。
    await Scrollable.ensureVisible(t.element(find.byKey(ValueKey('mo-settings-nav-$page'))), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    await settle(t);
    await t.tap(find.byKey(ValueKey('mo-settings-nav-$page')));
    await settle(t);
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _release();
  }

  Future<void> cv(WidgetTester t, String id, String page, String state, String note, String test, {int width = 1440, bool light = false}) =>
      moCanvasShot(t, key, id: id, page: page, state: state, note: note, test: test, width: width, light: light);

  BuildContext overlayContext(WidgetTester t) => t.element(find.byType(MoSettingsPage));

  testWidgets('截图集 F 下载设置 下载器', (t) async {
    const test = '截图集 F 下载设置 下载器';
    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader);
    await cv(t, 'F-11', '下载器', '正常', '在运行，临时位置关着，一条对应', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, width: 960);
    await cv(t, 'F-11', '下载器', '正常', '960 宽', test, width: 960);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, light: true);
    await cv(t, 'H-08', '下载器', '正常', '1440 宽，浅色', test, light: true);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, conn: MoDownloadsConnection.unreachable);
    await cv(t, 'F-12', '下载器', '没有在运行', '中性横幅、灰点、「启动」；标题栏没有下载速度', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, conn: MoDownloadsConnection.unreachable, starting: true);
    await cv(t, 'F-13', '下载器', '正在启动', '横幅前面转圈', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, conn: MoDownloadsConnection.unreachable, lastStart: MoQbitStartResult.timeout);
    await cv(t, 'F-14', '下载器', '启动失败', '红横幅、「重试」', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader, conn: MoDownloadsConnection.unreachable, missing: true);
    await cv(t, 'F-15', '下载器', '文件不全', '红横幅，没有键', test);
    await done(t);

    await setupPrefs(more: {'temp_path_enabled': true, 'temp_path': r'E:\临时'});
    await host(t, page: MoSettingsPageIds.downloader, exists: (p) => !p.startsWith('D:'));
    await cv(t, 'F-16', '下载器', '位置打不开', '保存位置所在的盘不在：黄点；临时位置开着', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader);
    BlurSnackBar.show(overlayContext(t), MoShellText.firewallHint,
        actionText: MoShellText.gotIt, onAction: () {}, duration: const Duration(seconds: 30));
    await settle(t);
    await cv(t, 'F-17', '下载器', '第一次启动的提示', '底部提示条带「知道了」', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.downloader);
    final ctx = overlayContext(t);
    // ignore: unawaited_futures
    moAskKeepRunning(ctx);
    await settle(t);
    await cv(t, 'F-18', '任意页', '第一次关窗口', '对话框「关闭窗口后继续在后台运行？」', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 F 下载设置 速度', (t) async {
    const test = '截图集 F 下载设置 速度';
    await setupPrefs();
    await host(t, page: MoSettingsPageIds.speed);
    await cv(t, 'F-19', '速度', '默认', '平时两项不限，按时间限速关着', test);
    await done(t);

    // 按时间限速：一整天的时间段，画的时候一定「现在在时间段里」。
    await setupPrefs(more: {'scheduler_enabled': true, 'schedule_from_hour': 0, 'schedule_from_min': 0, 'schedule_to_hour': 23, 'schedule_to_min': 59});
    await host(t, page: MoSettingsPageIds.speed);
    await cv(t, 'F-20', '速度', '按时间限速', '开着，现在在时间段里（青点那一行）', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.speed);
    await t.enterText(find.byKey(const ValueKey('mo-dlset-dl_limit')), '0');
    await settle(t);
    await cv(t, 'F-21', '速度', '填得不对', '下载限速红框和红字', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.speed);
    BlurSnackBar.show(overlayContext(t), MoDlSetText.notApplied, actionText: MoDlSetText.retry, onAction: () {}, duration: const Duration(seconds: 30));
    await settle(t);
    await cv(t, 'F-22', '速度', '没有改成', '底部提示条带「重试」', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 F 下载设置 连接', (t) async {
    const test = '截图集 F 下载设置 连接';
    await setupPrefs();
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-23', '连接', '上半页', '默认值', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.connection, light: true);
    await cv(t, 'H-09', '连接', '上半页', '1440 宽，浅色', test, light: true);
    await done(t);

    await setupPrefs();
    MoDlSettingsAnchor.pending = MoDlSettingsAnchor.discovery;
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-24', '连接', '往下', '滚到「找到其他下载者」，看得到协议和隐私、网卡、代理（不用代理）', test);
    await done(t);

    for (final w in [1440, 960]) {
      await setupPrefs(more: {'moduo_proxy_mode': 'custom', 'moduo_proxy_kind': 'SOCKS5', 'moduo_proxy_host': '127.0.0.1', 'moduo_proxy_port': 1080, 'moduo_proxy_user': 'moduo'});
      MoDlSettingsAnchor.pending = MoDlSettingsAnchor.proxy;
      await host(t, page: MoSettingsPageIds.connection, width: w);
      await cv(t, 'F-25', '连接', '代理单独填写', w == 960 ? '960 宽' : 'SOCKS5，填完；下面那行开关关着', test, width: w);
      await done(t);
    }

    await setupPrefs(more: {'moduo_proxy_mode': 'custom', 'moduo_proxy_kind': 'HTTP', 'moduo_proxy_host': '127.0.0.1', 'moduo_proxy_port': 8080});
    MoDlSettingsAnchor.pending = MoDlSettingsAnchor.proxy;
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-26', '连接', 'HTTP 代理', '黄点提示', test);
    await done(t);

    await setupPrefs(more: {'moduo_proxy_mode': 'custom', 'moduo_proxy_kind': 'SOCKS5', 'moduo_proxy_host': '127.0.0.1'});
    MoDlSettingsAnchor.pending = MoDlSettingsAnchor.proxy;
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-27', '连接', '代理没填完', '端口空着，黄点', test);
    await done(t);

    final net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '',
        moduo: MoModuoService(builtinApi: const [], publicKeys: const {}));
    await net.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: 7890);
    MoNet.debugInstance = net;
    await setupPrefs(more: {'moduo_proxy_mode': 'moduo'}, net: net);
    MoDlSettingsAnchor.pending = MoDlSettingsAnchor.proxy;
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-28', '连接', '代理和摩多一样', '第二行写着地址', test);
    await done(t);

    await setupPrefs(more: {'current_network_interface': 'vpn_1', 'current_interface_name': 'VPN'});
    MoDlSettingsAnchor.pending = MoDlSettingsAnchor.discovery;
    await host(t, page: MoSettingsPageIds.connection);
    await cv(t, 'F-29', '连接', '网卡不在了', '黄点；下面有「地址」一行', test);
    await done(t);

    await setupPrefs();
    await host(t, page: MoSettingsPageIds.connection, conn: MoDownloadsConnection.unreachable);
    MoDlSettingsAnchor.pending = null;
    await cv(t, 'F-30', '连接', '没有在运行', '横幅；网卡下拉禁用（往下滚才看得到）', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 F 关于 内置的组件', (t) async {
    const test = '截图集 F 关于 内置的组件';
    await setupPrefs();
    await host(t, page: MoSettingsPageIds.about);
    await cv(t, 'F-31', '关于', '内置的组件', '三行加「全部组件和许可证」', test);
    await done(t);
  }, skip: moCanvasSkip);
}
