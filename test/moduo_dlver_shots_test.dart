import 'dart:io';

import 'moduo_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/download/components/mo_component_ui.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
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
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';

/// 截图集：设置 → 下载器的「版本」一组（下载器的单独更新），照反吸血的「版本」一组的七个状态；导入对话框的
/// 五种结果；换版本时下载页和设置页的「下载器正在更新…」。平时跳过，`MODUO_CANVAS_DIR` 设了才画。
/// 编号 F-61 起，浅色 H-11。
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
final _now = DateTime(2026, 11, 18, 14, 2);

/// 摆好状态的下载器版本：不读写文件、不联网，动作只记下来。
class _PosedQbit extends MoQbitComponent {
  _PosedQbit() : super(testProfile: () => false) {
    loaded = true;
    lastCheck = _now;
  }
  MoQbitImportCheck importResult = const MoQbitImportCheck(kind: MoQbitImportKind.verified, version: '5.3.1');
  final calls = <String>[];
  @override
  Future<void> load() async {}
  @override
  Future<void> checkUpdate() async => calls.add('check');
  @override
  Future<void> update() async => calls.add('update');
  @override
  Future<MoQbitImportCheck> checkImport(List<String> files) async => importResult;
  @override
  Future<void> applyImport(MoQbitImportCheck c) async => calls.add('import ${c.version}');
  @override
  void scheduleAutoCheck() {}
}

const _newer = MoComponentArtifact(
  version: '5.3.1',
  urls: [],
  sha256: '',
  size: 24 << 20,
  notes: '修了做种时偶尔断开的问题',
);

class _Managed extends MoManagedQbit {
  _Managed(this.qc, {bool updating = false})
      : super(
          apps: MoLocalApps(
              reg: (_) async => '',
              exists: (_) => false,
              environment: const {},
              processes: (_) async => const [],
              start: (_, __) async => throw StateError('截图测试里不启动程序')),
          secrets: MoSecretStore.memory(),
          dataDir: () async => Directory.systemTemp,
        ) {
    this.updating = updating;
  }
  final MoQbitComponent qc;
  @override
  MoQbitComponent get component => qc;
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

void _release() {
  MoBangumiSync.instance.dispose();
  MoBangumiSync.debugInstance = null;
  MoDownloads.debugInstance = null;
  MoManagedQbit.debugInstance = null;
  MoQbitPrefs.debugInstance = null;
  MoNet.debugInstance = null;
  MoQbitComponent.debugInstance = null;
  MoDownloaderSettingsPage.debugPathExists = null;
  MoDownloaderSettingsPage.debugPickFiles = null;
}

void main() {
  final key = GlobalKey();

  setUp(() {
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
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

  _PosedQbit posed(void Function(_PosedQbit q) f) => _PosedQbit()..apply(f);

  Future<void> host(
    WidgetTester t,
    _PosedQbit qc, {
    int width = 1440,
    bool light = false,
    bool updating = false,
    bool downloadsPage = false,
    bool scroll = true,
  }) async {
    await t.runAsync(_loadFonts);
    final size = Size(width.toDouble(), width == 960 ? 600 : 900);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    MoQbitComponent.debugInstance = qc;
    final managed = _Managed(qc, updating: updating);
    MoManagedQbit.debugInstance = managed;
    final conn = updating ? MoDownloadsConnection.unreachable : MoDownloadsConnection.connected;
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
            settingsPageBuilder: (context, id, ctx) => id == MoSettingsPageIds.downloader
                ? MoDownloaderSettingsPage(now: () => _now)
                : moBuildSettingsPage(context, id, ctx),
          ),
        ),
      ),
    ));
    await settle(t);
    if (downloadsPage) return;
    await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
    await settle(t);
    const page = MoSettingsPageIds.downloader;
    await t.ensureVisible(find.byKey(const ValueKey('mo-settings-nav-$page')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mo-settings-nav-$page')));
    await settle(t);
    if (scroll) {
      await t.ensureVisible(find.text(MoComponentText.gVersion).first);
      await settle(t);
    }
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _release();
  }

  Future<void> cv(WidgetTester t, String id, String page, String state, String note, String test, {int width = 1440, bool light = false}) =>
      moCanvasShot(t, key, id: id, page: page, state: state, note: note, test: test, width: width, light: light);

  testWidgets('截图集 F 下载器 版本', (t) async {
    const test = '截图集 F 下载器 版本';
    await host(t, posed((_) {}));
    await cv(t, 'F-61', '下载器', '版本：已是最新', '滚到最下面的「版本」一组：「下载器 5.3.0」「已是最新 · 今天 14:02 检查」、「从文件导入…」「检查更新」；「自动检查更新」关着', test);
    await done(t);

    await host(t, posed((_) {}), width: 960);
    await cv(t, 'F-61', '下载器', '版本：已是最新', '960 宽', test, width: 960);
    await done(t);

    await host(t, posed((_) {}), light: true);
    await cv(t, 'H-11', '下载器', '版本：已是最新', '1440 宽，浅色', test, light: true);
    await done(t);

    await host(t, posed((q) => q.updatePhase = MoComponentUpdatePhase.checking));
    await cv(t, 'F-62', '下载器', '版本：正在检查', '转圈「正在检查…」', test);
    await done(t);

    await host(t, posed((q) => q
      ..latest = _newer
      ..updatePhase = MoComponentUpdatePhase.available));
    await cv(t, 'F-63', '下载器', '版本：有新版本', '「有新版本 5.3.1：…」、主按钮「更新」（清单里没有发布页时不出「更新说明」）；设置中栏「下载器」行尾「有更新」', test);
    await done(t);

    await host(t, posed((q) => q
      ..latest = _newer
      ..updatePhase = MoComponentUpdatePhase.downloading
      ..progress = const MoComponentProgress(index: 1, count: 1, received: 9 << 20, total: 24 << 20, speed: 2.4 * 1024 * 1024)));
    await cv(t, 'F-64', '下载器', '版本：下载中', '「正在下载 5.3.1」、进度条、「取消」', test);
    await done(t);

    await host(t, posed((q) => q
      ..latest = _newer
      ..updatePhase = MoComponentUpdatePhase.installing), updating: true, scroll: false);
    await cv(t, 'F-65', '下载器', '版本：正在换', '下载器停一小会儿：页头横幅转圈「下载器正在更新…」，「运行」一组状态「正在更新…」，没有键', test);
    await t.ensureVisible(find.text(MoComponentText.gVersion).first);
    await settle(t);
    await cv(t, 'F-65a', '下载器', '版本：正在换', '滚到「版本」：转圈「正在换成新版本…」', test);
    await done(t);

    await host(t, posed((q) => q
      ..updatePhase = MoComponentUpdatePhase.failed
      ..updateFailedVersion = '5.3.1'));
    await cv(t, 'F-66', '下载器', '版本：更新失败', '黄点「更新到 5.3.1 没有成功，已换回 5.3.0」、「从文件导入…」「重试」', test);
    await done(t);

    await host(t, posed((q) => q
      ..updatePhase = MoComponentUpdatePhase.checkFailed
      ..checkFailHost = 'moduo.example'));
    await cv(t, 'F-67', '下载器', '版本：检查失败', '红字「检查失败：连不上 …」、「网络设置」「检查更新」', test);
    await done(t);

    for (final (id, kind, version, note) in [
      ('F-68', MoQbitImportKind.verified, '5.3.1', '摩多验证过（绿点），主按钮「导入并更新」'),
      ('F-68a', MoQbitImportKind.unverified, '5.3.2', '没验证过的版本（黄点），可以导入'),
      ('F-68b', MoQbitImportKind.older, '5.2.0', '比现在用的旧（红字，主按钮禁用）'),
      ('F-68c', MoQbitImportKind.same, '5.3.0', '和现在用的一样（红字，主按钮禁用）'),
      ('F-68d', MoQbitImportKind.notQbit, '', '不是下载器的压缩包（红字，主按钮禁用）'),
    ]) {
      MoDownloaderSettingsPage.debugPickFiles = () async => [r'D:\下载\moduo-downloader-5.3.1.zip'];
      await host(t, posed((q) => q.importResult = MoQbitImportCheck(kind: kind, version: version)));
      await t.tap(find.byKey(const ValueKey('mo-dlver-import-file')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-dlver-import-pick')));
      await settle(t);
      await cv(t, id, '下载器', '从文件导入', note, test);
      await done(t);
    }

    await host(t, posed((q) => q.updatePhase = MoComponentUpdatePhase.installing), updating: true, downloadsPage: true);
    await cv(t, 'F-69', '下载页', '下载器正在更新', '横幅转圈「下载器正在更新…」，没有「启动」；中栏头上灰点「下载器正在更新…」', test);
    await done(t);

    await host(t, posed((_) {}));
    BlurSnackBar.show(t.element(find.byType(MoSettingsPage)), MoQbitUpdateText.updated('5.3.1'), duration: const Duration(seconds: 30));
    await settle(t);
    await cv(t, 'F-70', '下载器', '更新成了', '提示条「下载器已更新到 5.3.1」', test);
    await done(t);
  }, skip: moCanvasSkip);

  testWidgets('下载器的「版本」一组：按状态写、键能点、导入对话框的结果', (t) async {
    final qc = posed((q) => q
      ..latest = _newer
      ..updatePhase = MoComponentUpdatePhase.available);
    await host(t, qc);
    expect(find.byKey(const ValueKey('mo-dlver-version-available')), findsOneWidget);
    expect(find.text(MoQbitUpdateText.versionTitle('5.3.0')), findsOneWidget);
    expect(find.text('有新版本 5.3.1：修了做种时偶尔断开的问题'), findsOneWidget);
    expect(find.text(MoQbitUpdateText.versionNote), findsOneWidget);
    // 设置中栏「下载器」那一行：「有更新」。
    expect(
        find.descendant(of: find.byKey(const ValueKey('mo-settings-nav-downloader')), matching: find.text(MoQbitUpdateText.navUpdate)),
        findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-dlver-update')));
    await settle(t);
    expect(qc.calls, ['update']);
    await done(t);

    final idle = posed((_) {});
    MoDownloaderSettingsPage.debugPickFiles = () async => [r'D:\x\a.zip'];
    await host(t, idle);
    expect(find.text('已是最新 · 今天 14:02 检查'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-dlver-check')));
    await settle(t);
    expect(idle.calls, ['check']);
    for (final (kind, usable) in [
      (MoQbitImportKind.verified, true),
      (MoQbitImportKind.same, false),
    ]) {
      idle.importResult = MoQbitImportCheck(kind: kind, version: '5.3.1');
      await t.tap(find.byKey(const ValueKey('mo-dlver-import-file')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('mo-dlver-import-pick')));
      await settle(t);
      expect(find.byKey(ValueKey('mo-dlver-import-${kind.name}')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mo-dlver-import-ok')));
      await settle(t);
      if (!usable) {
        expect(find.byKey(const ValueKey('mo-dlver-import')), findsOneWidget);
        await t.tap(find.text(MoComponentText.cancel).last);
        await settle(t);
      }
    }
    expect(idle.calls, ['check', 'import 5.3.1']);
    await done(t);

    // 换版本时：横幅「下载器正在更新…」，状态行「正在更新…」，都没有键。
    await host(t, posed((q) => q.updatePhase = MoComponentUpdatePhase.installing), updating: true, scroll: false);
    expect(find.byKey(const ValueKey('mo-dlset-banner-updating')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dlset-banner-action-updating')), findsNothing);
    expect(find.byKey(const ValueKey('mo-dlset-status-updating')), findsOneWidget);
    await done(t);

    await host(t, posed((_) {}), updating: true, downloadsPage: true);
    expect(find.byKey(const ValueKey('mo-dl-banner-updating')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dl-start-qbit')), findsNothing);
    await done(t);
  });
}

extension on _PosedQbit {
  void apply(void Function(_PosedQbit q) f) => f(this);
}
