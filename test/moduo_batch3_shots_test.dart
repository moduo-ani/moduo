import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'moduo_canvas.dart';
import 'moduo_shot_dir.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart';
import 'package:nipaplay/themes/nipaplay/widgets/ui_scale_wrapper.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/providers/app_language_provider.dart';
import 'package:nipaplay/providers/dandanplay_remote_provider.dart';
import 'package:nipaplay/providers/emby_provider.dart';
import 'package:nipaplay/providers/jellyfin_provider.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/providers/settings_provider.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/theme_notifier.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 外框的离线截图：显示器休眠时 PrintWindow 截不到实机，用真字体在测试里画。平时跳过；
/// `MODUO_SHOTS_DIR=<目录>` 时存：1440、1280、960 × 深浅 × 100% / 150%，每个入口一张。
/// 首页、媒体库是占位页（只画外框，页面内容不画）；下载、个人中心是摩多自己的页面在测试环境里的样子。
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

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.title);
  final String title;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final w = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: EdgeInsets.fromLTRB(moRightPaddingX(w), 24, moRightPaddingX(w), 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: MoText.titleLg.copyWith(color: c.textPrimary)),
        const SizedBox(height: 4),
        Text('（离线图：只画外框，这一页的内容不画）', style: MoText.bodySm.copyWith(color: c.textTertiary)),
      ]),
    );
  }
}

/// 外框启动时 `MoBangumiSync.instance.attach()` 装了每 6 小时一次的定时器：测试结束前收掉，换一个新的实例，
/// 不然测试框架报「A Timer is still pending」。
/// 例行识别启动 1 分钟后再排一个 24 小时的，一起停掉。
void _releaseSync() {
  MoLibraryRecognition.instance.debugCancelTimers();
  MoBangumiSync.instance.dispose();
  MoBangumiSync.debugInstance = null;
}

void main() {
  final out = moShotDir('MODUO_SHOTS_DIR');
  final skip = out == null;
  final key = GlobalKey();

  // 设备标识固定一个编的（不然每次随机生成，截图 F-05 每次渲染都不一样）。
  setUp(() => SharedPreferences.setMockInitialValues({'media_server_device_id_generated_v1': '3f2a9c1e-7b4d-4e8a-9c61-5d0f2b8e4a17'}));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> shot(WidgetTester t, String name, double dpr) async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: dpr);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File('$out/$name.png').writeAsBytesSync(bytes!);
  }

  Future<TabController> host(WidgetTester t,
      {required Size size,
      required bool light,
      required double dpr,
      bool hasVideo = false,
      double uiScale = 1,
      Widget Function(BuildContext, String, MoSettingsContext)? settingsPageBuilder}) async {
    await t.runAsync(_loadFonts);
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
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
          // 设置 → 媒体来源要的（截图 F-05）；测试里都没连。
          ChangeNotifierProvider<JellyfinProvider>(create: (_) => JellyfinProvider()),
          ChangeNotifierProvider<EmbyProvider>(create: (_) => EmbyProvider()),
          ChangeNotifierProvider<DandanplayRemoteProvider>(create: (_) => DandanplayRemoteProvider()),
          ChangeNotifierProvider<SharedRemoteLibraryProvider>(create: (_) => SharedRemoteLibraryProvider()),
        ],
        child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // 界面缩放（截图 F-10）：和应用一样在 MaterialApp 里套 UiScaleWrapper。
        builder: uiScale == 1 ? null : (context, child) => UiScaleWrapper(scale: uiScale, child: child ?? const SizedBox.shrink()),
        home: MoShellFrame(
          pageDefinitions: _pages,
          pages: [
            for (final p in _pages)
              _Placeholder(switch (p.id) { AppPageIds.home => '首页', AppPageIds.mediaLibrary => '媒体库', _ => p.id }),
          ],
          tabController: controller,
          hasVideo: hasVideo,
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          // 退出播放后的圆形小窗：画面用一块渐变代替。
          playerFrameBuilder: (context) => const DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2B4A6F), Color(0xFF8A5A83)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          ),
          miniTooltipBuilder: (context, build) => build('星屑邮局 第 8 集'),
          settingsPageBuilder: settingsPageBuilder ?? moBuildSettingsPage,
        ),
      ),
      ),
    ));
    await settle(t);
    return controller;
  }

  const sizes = [Size(1440, 900), Size(1280, 800), Size(960, 600)];
  const entries = [AppPageIds.home, AppPageIds.mediaLibrary, AppPageIds.torrent, 'settings', AppPageIds.account];
  const names = {
    AppPageIds.home: '首页',
    AppPageIds.mediaLibrary: '媒体库',
    AppPageIds.torrent: '下载',
    'settings': '设置',
    AppPageIds.account: '个人中心',
  };

  for (final size in sizes) {
    for (final light in [false, true]) {
      for (final dpr in [1.0, 1.5]) {
        final tag = '${size.width.toInt()}-${light ? '浅' : '深'}-${(dpr * 100).toInt()}';
        testWidgets('外框 $tag', (t) async {
          final controller = await host(t, size: size, light: light, dpr: dpr, hasVideo: true);
          for (final e in entries) {
            if (e == 'settings') {
              await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
            } else {
              await t.tap(find.byKey(ValueKey('mo-rail-$e')));
            }
            await settle(t);
            await shot(t, '$tag-${names[e]}', dpr);
          }
          expect(controller.index, appPageIndexById(_pages, AppPageIds.account));
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(minutes: 1));
          _releaseSync();
        }, skip: skip);
      }
    }
  }

  // ------------------------------------------------------------------ 截图集
  Future<void> cv(WidgetTester t, String id, String state, String note, {int width = 1440, bool light = false, double scale = 1, required String test}) =>
      moCanvasShot(t, key, id: id, page: '设置', state: state, note: note, test: test, width: width, light: light, scale: scale);
  Future<void> openSettings(WidgetTester t, String id) async {
    await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
    await settle(t);
    await Scrollable.ensureVisible(t.element(find.byKey(ValueKey('mo-settings-nav-$id'))), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    await settle(t);
    await t.tap(find.byKey(ValueKey('mo-settings-nav-$id')));
    await settle(t);
  }

  for (final size in const [Size(1440, 900), Size(960, 600)]) {
    final w = size.width.toInt();
    final test = '截图集 F 设置 $w';
    testWidgets(test, (t) async {
      await host(t, size: size, light: false, dpr: 1);
      await openSettings(t, MoSettingsPageIds.appearance);
      await cv(t, 'F-01', '外观', '$w 宽；设置的第一页，主题选的深色', width: w, test: test);
      if (w == 1440) {
        for (final (id, page, name, note) in const [
          ('F-02', MoSettingsPageIds.network, '在线服务', '代理和资料源，都是默认值'),
          // F-03（下载器）撤掉了：下载器页换成新版，画在 moduo_dlset_shots_test.dart 的 F-11 起。
          ('F-04', MoSettingsPageIds.subscriptions, '订阅', '没有订阅，默认值'),
          ('F-05', MoSettingsPageIds.sources, '媒体来源', '测试环境的默认来源（只有本机）'),
          ('F-06', MoSettingsPageIds.storage, '存储', '默认目录'),
          ('F-07', MoSettingsPageIds.shortcuts, '快捷键', '默认键位'),
          ('F-08', MoSettingsPageIds.about, '关于', '版本号是测试环境里的'),
        ]) {
          // 设置导航比窗口高（下载下面多了速度、连接），靠下的几项先滚出来再点。
          await Scrollable.ensureVisible(t.element(find.byKey(ValueKey('mo-settings-nav-$page'))), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
          await settle(t);
          await t.tap(find.byKey(ValueKey('mo-settings-nav-$page')));
          await settle(t);
          await cv(t, id, name, '1440 宽；$note', test: test);
        }
        // 刚才点「关于」时导航滚下去了，回到最上面再点「外观」。
        Scrollable.of(t.element(find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.appearance}')))).position.jumpTo(0);
        await settle(t);
        await t.tap(find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.appearance}')));
        await settle(t);
        FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
        await t.sendKeyEvent(LogicalKeyboardKey.f6);
        await t.sendKeyEvent(LogicalKeyboardKey.f6);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(t);
        await cv(t, 'F-09', '键盘焦点在中栏', '1440 宽；按两次 F6 到中栏，再按一次 ↓', test: test);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      _releaseSync();
    }, skip: moCanvasSkip);
  }

  testWidgets('截图集 F 设置 界面缩放、浅色', (t) async {
    const test = '截图集 F 设置 界面缩放、浅色';
    SharedPreferences.setMockInitialValues({'ui_scale_factor': 1.5});
    await host(t, size: const Size(1440, 900), light: false, dpr: 1, uiScale: 1.5);
    await openSettings(t, MoSettingsPageIds.appearance);
    await cv(t, 'F-10', '外观·界面缩放 150%', '1440 宽的窗口，设置里界面缩放选 150%（内容按 960 宽排）', scale: 1.5, test: test);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _releaseSync();
    SharedPreferences.setMockInitialValues({});
    await host(t, size: const Size(1440, 900), light: true, dpr: 1);
    await openSettings(t, MoSettingsPageIds.appearance);
    await cv(t, 'H-06', '外观', '1440 宽，浅色', light: true, test: test);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _releaseSync();
  }, skip: moCanvasSkip);

  // 「待确认和没识别出来的」列表：媒体来源页的「去确认」打开的那个。数据是编的（不读库），
  // 其中一组摩多服务说可能不是番剧。
  testWidgets('截图集 F 设置 待确认', (t) async {
    const test = '截图集 F 设置 待确认';
    await host(t, size: const Size(1440, 900), light: false, dpr: 1);
    await openSettings(t, MoSettingsPageIds.sources);
    final correction = _ShotPending();
    unawaited(moShowPendingDialog(t.element(find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.sources}'))), correction: correction));
    await settle(t);
    await cv(t, 'F-71', '待确认列表', '1440 宽；媒体来源页点「去确认」：待确认一组，摩多服务说可能不是番剧，副文字写「可能不是番剧」；没识别出来的三组，后两组是同一个文件夹（「未整理」）里混着的两部番拆开的，写各自的作品名', test: test);
    await t.tap(find.byKey(const ValueKey('mo-pending-change-${_ShotPending.notAnimeDir}')));
    await settle(t);
    await cv(t, 'F-72', '指定番剧：可能不是番剧', '1440 宽；列表里点那一组的「改…」：候选上方一行灰字「可能不是番剧」，「不是番剧」仍由用户点', test: test);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _releaseSync();
  }, skip: moCanvasSkip);

  // 媒体来源有网络来源时：每个网络来源下面一行「定时检查」。三个编的网络来源摆出三种样子——
  // 上次检查的时间、尚未检查、没查成的原因（黄点）——第一个来源行上还有「待复查」。扫描范围和检查状态都是编的，
  // 经媒体来源页的测试入口传进去，不读库、不连网络。
  testWidgets('截图集 F 设置 媒体来源 网络来源', (t) async {
    const test = '截图集 F 设置 媒体来源 网络来源';
    final year = DateTime.now().year;
    final scope = _ShotScope([
      MoScopeSourceRow(
          source: _ShotScope.anime,
          roots: [MoScanRoot(id: 1, source: _ShotScope.anime, relPath: '', locator: _ShotScope.anime.id, lastScanAt: DateTime(year, 11, 18, 21, 30))],
          videoCount: 86),
      MoScopeSourceRow(
          source: _ShotScope.nas,
          roots: [MoScanRoot(id: 2, source: _ShotScope.nas, relPath: '', locator: '/', lastScanAt: DateTime(year, 11, 18, 21, 40))],
          videoCount: 214),
      const MoScopeSourceRow(
          source: _ShotScope.study,
          roots: [MoScanRoot(id: 3, source: _ShotScope.study, relPath: '番剧', locator: '/share/番剧')],
          videoCount: 0),
      MoScopeSourceRow(
          source: _ShotScope.bedroom,
          roots: [MoScanRoot(id: 4, source: _ShotScope.bedroom, relPath: '', locator: '/', lastScanAt: DateTime(year, 11, 17, 20, 5))],
          videoCount: 37),
    ]);
    await host(t, size: const Size(1440, 900), light: false, dpr: 1, settingsPageBuilder: (context, id, ctx) {
      if (id != MoSettingsPageIds.sources) return moBuildSettingsPage(context, id, ctx);
      return MoSourcesPage(
        scope: scope,
        checkStatusOf: (s) => switch (s.id) {
          'nas' => MoRemoteCheckStatus(checkedAt: DateTime(year, 11, 18, 21, 40)),
          'bedroom' => const MoRemoteCheckStatus(error: '没有权限（账号或密码不对）', failures: 2),
          _ => null,
        },
        suspectOf: (s) => s.id == 'nas',
      );
    });
    await openSettings(t, MoSettingsPageIds.sources);
    await cv(t, 'F-74', '媒体来源 · 网络来源', '1440 宽；三个网络来源（编的）：客厅 NAS 上次检查 11 月 18 日 21:40、来源行写「待复查」，书房 SMB 尚未检查，卧室 DAV 没查成（黄点写原因）；右边是检查间隔', test: test);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _releaseSync();
  }, skip: moCanvasSkip);

  // 媒体来源 › 本机的「选择目录」对话框：两个本机文件夹（路径是编的），最上一层行尾有「移除」。
  // 对话框只靠扫描范围列目录，这里换成编的列目录器，不读真实的磁盘、不碰库。
  testWidgets('截图集 F 设置 选择目录', (t) async {
    const test = '截图集 F 设置 选择目录';
    await host(t, size: const Size(1440, 900), light: false, dpr: 1);
    await openSettings(t, MoSettingsPageIds.sources);
    final scope = MoLibraryScope(
      store: () async => throw StateError('截图测试不读库'),
      sources: () async => [_ShotLister.anime, _ShotLister.series],
      listerFor: (s) async => _ShotLister(s),
    );
    final rows = [
      MoScopeSourceRow(source: _ShotLister.anime, roots: [MoScanRoot(id: 1, source: _ShotLister.anime, relPath: '', locator: _ShotLister.anime.id)], videoCount: 86),
      MoScopeSourceRow(
          source: _ShotLister.series,
          roots: [MoScanRoot(id: 2, source: _ShotLister.series, relPath: '2026 秋', locator: '${_ShotLister.series.id}\\2026 秋')],
          videoCount: 24),
    ];
    unawaited(showInViewDialog<bool>(
      context: t.element(find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.sources}'))),
      builder: (_) => MoScanScopeDialog(scope: scope, rows: rows),
    ));
    await settle(t);
    await t.tap(find.text('番剧').last);
    await settle(t);
    await cv(t, 'F-73', '选择目录 · 本机', '1440 宽；媒体来源页点本机的「选择目录」：两个本机文件夹，第二个展开、只勾了「2026 秋」；最上一层行尾「移除」', test: test);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    _releaseSync();
  }, skip: moCanvasSkip);

  testWidgets('设置-中栏收起、焦点在入口栏（F6）', (t) async {
    await host(t, size: const Size(1280, 800), light: false, dpr: 1, hasVideo: true);
    await t.tap(find.byKey(const ValueKey('mo-rail-settings')));
    await settle(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    await shot(t, '附-设置-中栏收起', 1);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    await t.sendKeyEvent(LogicalKeyboardKey.f6);
    await settle(t);
    await shot(t, '附-焦点在入口栏', 1);
    await t.sendKeyEvent(LogicalKeyboardKey.f6);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(t);
    await shot(t, '附-焦点在中栏', 1);
    await t.pumpWidget(const SizedBox());
    _releaseSync();
  }, skip: skip);
}

/// 截图 F-71、F-72 的待确认列表：不读库，编四组。待确认只放一组（列表里两个「改…」截图上分不开跳到哪）。
class _ShotPending extends MoLibraryCorrection {
  _ShotPending() : super(recognition: MoLibraryRecognition(settings: MoRecognitionSettings()..debugSet(enabled: true)));

  static const _nas = MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS');
  static const notAnimeDir = '其他/2025 夏 海边录像';
  static const _sea = MoBgmSubject(id: 910001, name: 'Umibe no Natsu', nameCn: '海边的夏天', date: '2019-07-05', platform: 'TV', eps: 12);

  @override
  bool get searchEnabled => true;

  @override
  Future<List<MoCorrectionTarget>> pending() async => [
        MoCorrectionTarget(
          source: _nas,
          groupDir: notAnimeDir,
          files: [for (var i = 1; i <= 4; i++) MoRecFile(relPath: '$notAnimeDir/2025-07-1$i 海边.mp4', title: '2025-07-1$i 海边')],
          state: MoRecState.pending,
          candidates: const [(id: 910001, name: '海边的夏天', score: 0.38)],
          reason: MoMatchReason.notAnime,
        ),
      ];

  @override
  Future<List<MoCorrectionTarget>> unmatched() async => [
        MoCorrectionTarget(
          source: _nas,
          groupDir: 'anime/新建文件夹',
          files: [for (var i = 1; i <= 5; i++) MoRecFile(relPath: 'anime/新建文件夹/Hanabi Sketch - 0$i [1080p].mp4', title: 'Hanabi Sketch', episode: i.toDouble())],
          state: MoRecState.unmatched,
        ),
        // 「未整理」里混着两部番，识别时拆成两组：列表里写各自的作品名，不写文件夹名。
        for (final (title, n) in const [('Kohaku Houkago', 6), ('Tsukimi Ressha', 4)])
          MoCorrectionTarget(
            source: _nas,
            groupDir: 'anime/未整理$moGroupSplitMark$title',
            files: [for (var i = 1; i <= n; i++) MoRecFile(relPath: 'anime/未整理/$title - 0$i [1080p].mkv', title: title, episode: i.toDouble())],
            state: MoRecState.unmatched,
          ),
      ];

  @override
  Future<MoBgmSubject?> subject(int id) async => id == _sea.id ? _sea : null;

  @override
  Future<Uint8List?> posterOf(MoBgmSubject subject) async => null;

  @override
  Future<List<MoBgmSubject>> search(String keyword) async => const [];

  @override
  Future<List<MoCorrectionPreview>> preview(MoCorrectionTarget target, MoBgmSubject subject,
          {int offset = 0, MoEpisodeMode mode = MoEpisodeMode.auto, int limit = 3}) async =>
      const [];
}

/// 截图 F-73 的本机文件夹：编的两个文件夹和下面几层（不读真实的磁盘）。
class _ShotLister extends MoLibraryLister {
  _ShotLister(this.source);

  static const anime = MoSourceRef(MoSourceKind.local, r'D:\Anime', label: 'Anime');
  static const series = MoSourceRef(MoSourceKind.local, r'E:\番剧', label: '番剧');

  @override
  final MoSourceRef source;

  @override
  String get rootLocator => source.id;

  @override
  Duration get minInterval => Duration.zero;

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    final names = locator == series.id
        ? const ['2025', '2026 秋', '剧场版']
        : locator == anime.id
            ? const ['下载', '完结', '连载中']
            : const <String>[];
    return [for (final n in names) MoListedEntry(name: n, isDirectory: true, locator: '$locator\$n')];
  }
}

/// 截图 F-74 的扫描范围：编的本机文件夹和三个网络来源，不读库（来源行直接给好）。
class _ShotScope extends MoLibraryScope {
  _ShotScope(this._shotRows)
      : super(
          store: () async => throw StateError('截图测试不读库'),
          sources: () async => const [anime, nas, study, bedroom],
          listerFor: (_) async => null,
        );

  static const anime = MoSourceRef(MoSourceKind.local, r'D:\Anime', label: 'Anime');
  static const nas = MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS', address: 'https://nas.local/dav');
  static const study = MoSourceRef(MoSourceKind.smb, 'study', label: '书房');
  static const bedroom = MoSourceRef(MoSourceKind.webdav, 'bedroom', label: '卧室 DAV', address: 'https://bedroom.local/dav');

  final List<MoScopeSourceRow> _shotRows;

  @override
  List<MoScopeSourceRow> get rows => _shotRows;

  @override
  bool get hasRoots => true;

  @override
  Future<void> load() async {}
}

