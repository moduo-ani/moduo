import 'dart:io';

import 'moduo_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_page.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_install.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_manifest.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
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

import 'support/mo_pbh_fakes.dart';

/// 截图集：设置 → 反吸血的各个状态（设置页、下载页那一行、960 宽和浅色）。平时跳过，
/// `MODUO_CANVAS_DIR` 设了才画（串行跑）。反吸血是摆好状态的假的，不起进程、
/// 不联网。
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
const _gb = 1024 * 1024 * 1024;
final _now = DateTime(2026, 11, 17, 14, 2);

class _Managed extends MoManagedQbit {
  _Managed({this.running = true})
      : super(
          apps: MoLocalApps(
              reg: (_) async => '',
              exists: (_) => false,
              environment: const {},
              processes: (_) async => const [],
              start: (_, __) async => throw StateError('截图测试里不启动程序')),
          secrets: MoSecretStore.memory(),
          dataDir: () async => Directory.systemTemp,
        );
  final bool running;
  @override
  Future<MoQbitClient?> connectedClient() async => null;
  @override
  Future<void> onAppStart() async {}
  @override
  Future<MoQbitStartResult> ensureRunning() async => lastStartResult ?? MoQbitStartResult.ready;
  @override
  Future<MoQbitInstall?> install({bool refresh = false}) async => const MoQbitInstall(exe: r'C:\Moduo\qbittorrent-nox\qbittorrent-nox.exe');
  @override
  bool get programMissing => false;
  // 老用户改用 Anime 的那一行：程序目录是编的 C:\Moduo，不去真实的临时目录试写。
  @override
  Future<String?> animeDirOffer() async => r'C:\Moduo\dkp\anime';
}

final _tasks = [
  MoQbitTorrent.fromJson('a1', {
    'name': '[字幕组] 药屋少女的呢喃 第二季 - 05 [1080P]',
    'state': 'downloading',
    'progress': 0.42,
    'size': 1288490188,
    'dlspeed': 3355443,
    'added_on': 1794900000,
  }),
  MoQbitTorrent.fromJson('a2', {
    'name': '[字幕组] 药屋少女的呢喃 第二季 - 04 [1080P]',
    'state': 'uploading',
    'progress': 1.0,
    'size': 1288490188,
    'upspeed': 1153433,
    'added_on': 1794800000,
  }),
];

class _Downloads extends MoDownloads {
  _Downloads({this.conn = MoDownloadsConnection.connected, required MoManagedQbit managed, this.list = const []})
      : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), managed: managed);
  MoDownloadsConnection conn;
  final List<MoQbitTorrent> list;
  @override
  MoDownloadsConnection get connection => conn;
  @override
  bool get managedMode => true;
  @override
  bool get managedNotRunning => conn == MoDownloadsConnection.unreachable;
  @override
  bool get managedMissing => false;
  @override
  MoQbitVersion? get version => const MoQbitVersion(app: 'v5.3.0', api: '2.16.2');
  @override
  MoQbitServerState get server => const MoQbitServerState(dlSpeed: 3355443, upSpeed: 1153433, freeSpace: 182 * _gb);
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  void setVisible(bool visible) {}
  @override
  Future<void> load() async {}
}

final _bans = MoPbhBanPage(page: 1, size: 6, total: 12, items: [
  MoPbhBan(address: '203.0.113.48', client: 'QuickPull 3.2', module: 'x.ProgressCheatBlocker', unbanAt: DateTime(2026, 11, 17, 16, 10)),
  MoPbhBan(address: '203.0.113.112', client: 'QuickPull 3.2', module: 'x.ProgressCheatBlocker', unbanAt: DateTime(2026, 11, 17, 16, 30)),
  MoPbhBan(address: '198.51.100.7', client: 'dlbox 0.9', module: 'x.ClientNameBlacklist', unbanAt: DateTime(2026, 11, 17, 19, 10)),
  MoPbhBan(address: '198.51.100.201', module: 'x.MultiDialingBlocker', unbanAt: DateTime(2026, 11, 18, 3, 20)),
  MoPbhBan(address: '2001:db8:41::9c', client: 'QuickPull 3.1', module: 'x.PeerIdBlacklist', unbanAt: DateTime(2026, 11, 18, 11, 5)),
  MoPbhBan(address: '192.0.2.66', client: 'dlbox 0.9', module: 'x.AutoRangeBan', unbanAt: DateTime(2026, 11, 20, 9)),
]);

void _release() {
  MoBangumiSync.instance.dispose();
  MoBangumiSync.debugInstance = null;
  MoDownloads.debugInstance = null;
  MoManagedQbit.debugInstance = null;
  MoQbitPrefs.debugInstance = null;
  MoNet.debugInstance = null;
  MoAntiLeech.debugInstance = null;
  MoDownloaderSettingsPage.debugPathExists = null;
  MoAntiLeechSettingsPage.debugPickFiles = null;
}

/// 9.5.6 的清单（「有新版本」用，带一句「更新了什么」）。
final _newer = MoPbhManifest(
  pbh: MoPbhArtifact(
    kind: MoPbhArtifactKind.pbh,
    version: '9.5.6',
    urls: [Uri.parse('https://github.com/PBH-BTN/PeerBanHelper/releases/download/v9.5.6/PeerBanHelper_9.5.6.zip')],
    sha256: '0' * 64,
    size: 65 << 20,
    notes: '新增两条客户端识别规则',
    releasePage: Uri.parse('https://github.com/PBH-BTN/PeerBanHelper/releases/tag/v9.5.6'),
  ),
  jre: MoBuiltinPbhManifest.manifest.jre,
);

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

  /// 摆好的反吸血。
  MoPosedAntiLeech posed({bool installed = true, bool enabled = true, MoAlPhase phase = MoAlPhase.running}) {
    final al = MoPosedAntiLeech(page: _bans)
      ..enabled = enabled
      ..phase = phase
      ..memory = 412 << 20
      ..downloaderOk = true
      ..counts = const MoPbhCounts(banned: 12, total: 348)
      ..lastCheck = _now
      ..diskBytes = 258 << 20;
    if (installed) al.posedInstalled();
    return al;
  }

  Future<void> host(
    WidgetTester t,
    MoAntiLeech al, {
    String page = MoSettingsPageIds.antiLeech,
    int width = 1440,
    bool light = false,
    MoDownloadsConnection conn = MoDownloadsConnection.connected,
    bool downloadsPage = false,
  }) async {
    await t.runAsync(_loadFonts);
    final size = Size(width.toDouble(), width == 960 ? 600 : 900);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    MoAntiLeech.debugInstance = al;
    final managed = _Managed(running: conn == MoDownloadsConnection.connected);
    MoManagedQbit.debugInstance = managed;
    MoDownloads.debugInstance = _Downloads(conn: conn, managed: managed, list: downloadsPage ? _tasks : const []);
    MoDownloaderSettingsPage.debugPathExists = (_) => true;
    final start = downloadsPage ? AppPageIds.torrent : AppPageIds.home;
    final controller = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, start));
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
            pages: [
              for (final p in _pages)
                if (downloadsPage && p.id == AppPageIds.torrent) const MoDownloadsPage(active: true) else const SizedBox(),
            ],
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
            settingsPageBuilder: (context, id, ctx) => id == MoSettingsPageIds.antiLeech
                ? MoAntiLeechSettingsPage(now: () => _now)
                : moBuildSettingsPage(context, id, ctx),
          ),
        ),
      ),
    ));
    await settle(t);
    if (downloadsPage) return;
    await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
    await settle(t);
    // 960 × 600 时这一行在中栏下面，先滚出来。
    await t.ensureVisible(find.byKey(ValueKey('mo-settings-nav-$page')));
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

  Future<void> scrollTo(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).first);
    await settle(t);
  }

  testWidgets('截图集 F 反吸血 开启之前', (t) async {
    const test = '截图集 F 反吸血 开启之前';
    await host(t, posed(installed: false, enabled: false, phase: MoAlPhase.off));
    await cv(t, 'F-32', '反吸血', '没有开启', '开关关着，下面那行灰字；设置中栏这一行行尾「未开启」', test);
    await t.tap(find.byKey(const ValueKey('mo-al-switch')));
    await settle(t);
    await cv(t, 'F-33', '反吸血', '开启前确认', '对话框，两行要下载的东西', test);
    await done(t);

    await host(t, posed(installed: false, enabled: false, phase: MoAlPhase.off), width: 960);
    await t.tap(find.byKey(const ValueKey('mo-al-switch')));
    await settle(t);
    await cv(t, 'F-33', '反吸血', '开启前确认', '960 宽', test, width: 960);
    await done(t);

    for (final (id, kind, version, note) in [
      ('F-34', MoAlImportKind.unverified, '9.5.7', '选了一个没验证过的版本（黄点）'),
      ('F-34a', MoAlImportKind.verified, '9.5.5', '摩多验证过（绿点）'),
      ('F-34b', MoAlImportKind.notPbh, '', '不是这两样（红字，主按钮禁用）'),
      ('F-34c', MoAlImportKind.missingJre, '9.5.5', '只选了 PeerBanHelper、还没有运行时（红字）'),
      ('F-34d', MoAlImportKind.missingPbh, '25.0.5', '只选了 Java 运行时（红字）'),
    ]) {
      final al = posed(installed: false, enabled: false, phase: MoAlPhase.off)
        ..importResult = MoAlImportCheck(kind: kind, version: version);
      MoAntiLeechSettingsPage.debugPickFiles = () async => [r'D:\下载\PeerBanHelper_9.5.7_Windows_Portable.zip'];
      await host(t, al);
      await t.tap(find.byKey(const ValueKey('mo-al-switch')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-al-confirm-import')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-al-import-pick')));
      await settle(t);
      await cv(t, id, '反吸血', '从文件导入', note, test);
      await done(t);
    }

    await host(
        t,
        posed(installed: false, phase: MoAlPhase.downloading)
          ..progress = const MoPbhProgress(index: 1, count: 2, received: 36 << 20, total: 62 << 20, speed: 2.1 * 1024 * 1024));
    await cv(t, 'F-35', '反吸血', '下载中', '进度条、「取消」', test);
    await done(t);

    await host(t, posed(installed: false, phase: MoAlPhase.verifying));
    await cv(t, 'F-36', '反吸血', '校验', '转圈', test);
    await done(t);

    await host(t, posed(phase: MoAlPhase.starting));
    await cv(t, 'F-37', '反吸血', '启动中', '转圈', test);
    await done(t);

    await host(t, posed(installed: false, phase: MoAlPhase.downloadFailed)..failHost = 'github.com');
    await cv(t, 'F-38', '反吸血', '下载失败', '红字，三个键', test);
    await done(t);

    await host(t, posed(installed: false, phase: MoAlPhase.verifyFailed));
    await cv(t, 'F-39', '反吸血', '校验不过', '红字，两个键', test);
    await done(t);

    await host(t, posed(installed: false, phase: MoAlPhase.verifyFailed)..failBlocked = true);
    await cv(t, 'F-39a', '反吸血', '解压时被拦', '安全软件不让写 .dll：红字「解压失败：文件写不进去…」、「从文件导入…」「重试」', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 F 反吸血 运行中', (t) async {
    const test = '截图集 F 反吸血 运行中';
    await host(t, posed(phase: MoAlPhase.startFailed)..startError = MoAlStartError.timeout);
    await cv(t, 'F-40', '反吸血', '启动失败', '红字、「重试」、开关开着', test);
    await done(t);

    await host(t, posed());
    await cv(t, 'F-41', '反吸血', '在运行', '页面上半：两行的卡片、封禁哪些、怎么封', test);
    await done(t);

    await host(t, posed(), width: 960);
    await cv(t, 'F-41', '反吸血', '在运行', '960 宽', test, width: 960);
    await done(t);

    await host(t, posed(), light: true);
    await cv(t, 'H-10', '反吸血', '在运行', '1440 宽，浅色', test, light: true);
    await done(t);

    await host(t, posed(phase: MoAlPhase.applying));
    await cv(t, 'F-42', '反吸血', '正在应用', '最上面那一行转圈「正在应用…」；下面的开关、下拉置灰', test);
    await done(t);

    await host(t, posed()..downloaderOk = false);
    await cv(t, 'F-43', '反吸血', '连不上下载器', '红字、「重试」', test);
    await done(t);

    await host(t, posed()..alerts = const [MoPbhAlert(id: 'a', text: '封禁名单更新失败：连不上 bcr.pbh-btn.com')]);
    await cv(t, 'F-44', '反吸血', '有告警', '黄色横幅带「知道了」', test);
    await done(t);

    final sub = posed()
      ..settings = const MoPbhSettings(subscription: true)
      ..subRule = MoPbhSubRule(id: 'all-in-one', enabled: true, lastUpdate: DateTime(2026, 11, 17, 12), count: 1204);
    await host(t, sub);
    await scrollTo(t, MoAlText.gNet);
    await cv(t, 'F-45', '反吸血', '联网的功能', '滚到这一组；订阅封禁名单开着', test);
    await done(t);

    final subFail = posed()
      ..settings = const MoPbhSettings(subscription: true)
      ..subFailed = true
      ..subRule = MoPbhSubRule(id: 'all-in-one', enabled: true, lastUpdate: DateTime(2026, 11, 15, 12), count: 1180);
    await host(t, subFail);
    await scrollTo(t, MoAlText.gNet);
    await cv(t, 'F-46', '反吸血', '名单更新失败', '滚到「需要联网的功能」；第一行红字、「网络设置」「重试」', test);
    await done(t);

    await host(t, posed());
    await scrollTo(t, MoAlText.gNet);
    await t.tap(find.byKey(const ValueKey('mo-al-btn-settings')));
    await settle(t);
    await cv(t, 'F-47', '反吸血', 'BTN', '对话框', test);
    await done(t);

    final btnOn = posed()..settings = const MoPbhSettings(btn: true, btnAppId: 'moduo-demo');
    await host(t, btnOn);
    await scrollTo(t, MoAlText.gNet);
    await t.tap(find.byKey(const ValueKey('mo-al-btn-settings')));
    await settle(t);
    await cv(t, 'F-47a', '反吸血', 'BTN 开着', '对话框主按钮「保存」、左下「关闭 BTN」', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 F 反吸血 版本和其他', (t) async {
    const test = '截图集 F 反吸血 版本和其他';
    await host(t, posed()..latest = _newer..updatePhase = MoAlUpdatePhase.available);
    await scrollTo(t, MoAlText.gVersion);
    await cv(t, 'F-48', '反吸血', '有新版本', '「版本」那一行带「更新说明」「更新」；下面是「自动检查更新」', test);
    await done(t);

    await host(
        t,
        posed()
          ..latest = _newer
          ..updatePhase = MoAlUpdatePhase.downloading
          ..progress = const MoPbhProgress(index: 1, count: 1, received: 19 << 20, total: 62 << 20, speed: 1.8 * 1024 * 1024));
    await scrollTo(t, MoAlText.gVersion);
    await cv(t, 'F-49', '反吸血', '更新中', '进度条', test);
    await done(t);

    await host(t, posed()..updatePhase = MoAlUpdatePhase.failed..updateFailedVersion = '9.5.6');
    await scrollTo(t, MoAlText.gVersion);
    await cv(t, 'F-50', '反吸血', '更新失败', '黄点「已换回 9.5.5」', test);
    await done(t);

    await host(t, posed()..updatePhase = MoAlUpdatePhase.checkFailed..checkFailHost = 'github.com');
    await scrollTo(t, MoAlText.gVersion);
    await cv(t, 'F-51', '反吸血', '检查失败', '红字、「网络设置」', test);
    await done(t);

    await host(t, posed(enabled: false, phase: MoAlPhase.off));
    await cv(t, 'F-52', '反吸血', '关着（已下载）', '多一行「已下载的组件」「删除」', test);
    await t.tap(find.byKey(const ValueKey('mo-al-delete')));
    await settle(t);
    await cv(t, 'F-58', '反吸血', '删除组件', '确认框，红色的「删除」', test);
    await done(t);

    await host(t, posed(phase: MoAlPhase.waitingDownloader), conn: MoDownloadsConnection.unreachable);
    await cv(t, 'F-53', '反吸血', '下载器没在运行', '页头横幅；灰点「下载器启动后开始工作」', test);
    await done(t);

    await host(t, posed());
    await t.tap(find.byKey(const ValueKey('mo-al-banlist-open')));
    await settle(t);
    await cv(t, 'F-54', '反吸血', '封禁列表', '六行，搜索框、「全部解封」、翻页', test);
    await t.tap(find.byKey(const ValueKey('mo-al-unban-all')));
    await settle(t);
    await cv(t, 'F-59', '反吸血', '全部解封', '确认框', test);
    await done(t);

    await host(t, posed(), width: 960);
    await t.tap(find.byKey(const ValueKey('mo-al-banlist-open')));
    await settle(t);
    await cv(t, 'F-54', '反吸血', '封禁列表', '960 宽（去掉「原因」一列）', test, width: 960);
    await done(t);

    await host(t, posed()..page = const MoPbhBanPage(page: 1, size: 50, total: 0, items: []));
    await t.tap(find.byKey(const ValueKey('mo-al-banlist-open')));
    await settle(t);
    await cv(t, 'F-55', '反吸血', '封禁列表是空的', '空状态', test);
    await done(t);

    await host(t, posed(installed: false, enabled: false, phase: MoAlPhase.off), downloadsPage: true);
    await cv(t, 'F-56', '下载页', '反吸血没有开启', '中栏最下面一行黄点「反吸血没有开启」「开启」；有任务', test);
    await done(t);

    await host(t, posed(phase: MoAlPhase.startFailed), downloadsPage: true);
    await cv(t, 'F-56a', '下载页', '反吸血启动失败', '中栏最下面一行「反吸血启动失败」「查看」', test);
    await done(t);

    await host(t, posed(), page: MoSettingsPageIds.about);
    await scrollTo(t, '内置的组件');
    await cv(t, 'F-57', '关于', '内置的组件', 'PeerBanHelper 下载了以后写版本', test);
    await done(t);

    await host(t, posed()..justUpdatedTo = null);
    BlurSnackBar.show(t.element(find.byType(MoSettingsPage)), MoAlText.updated('9.5.6'), duration: const Duration(seconds: 30));
    await settle(t);
    await cv(t, 'F-60', '反吸血', '更新成了', '提示条「反吸血已更新到 9.5.6」', test);
    await done(t);
  }, skip: moCanvasSkip);
}
