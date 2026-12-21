import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_rail.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/shell/mo_shell_logic.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:provider/provider.dart';

/// 外框：入口栏、路由和历史、分栏和中栏、键盘、播放层。
final List<UnifiedAppPage> _pages = buildUnifiedAppPages(
  availability: const AppPageAvailability(
    showWebDAV: false,
    showDownloader: true,
  ),
);

int _indexOf(String id) => appPageIndexById(_pages, id);

/// 记下外框启动后收到的主机，不发请求。
class _Peers extends MoPeerSync {
  List<MoPeerHost>? hosts;
  @override
  Future<void> setHosts(List<MoPeerHost> hosts) async => this.hosts = hosts;
}

class _Harness extends StatelessWidget {
  const _Harness({
    required this.controller,
    required this.hasVideo,
    this.onOpenFile,
    this.onLeave,
    this.onEnter,
  });

  final TabController controller;
  final bool hasVideo;
  final VoidCallback? onOpenFile;
  final VoidCallback? onLeave;
  final VoidCallback? onEnter;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: AppTheme.darkTheme(),
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MoShellFrame(
        pageDefinitions: _pages,
        pages: [
          for (final page in _pages) Center(child: Text('page:${page.id}')),
        ],
        tabController: controller,
        hasVideo: hasVideo,
        isMaximized: false,
        onMinimize: () {},
        onMaximizeRestore: () {},
        onClose: () {},
        onOpenSettings: () {},
        onStartWindowDrag: () {},
        onOpenFile: onOpenFile ?? () {},
        onLeavePlayerLayer: onLeave,
        onEnterPlayerLayer: onEnter,
        settingsPageBuilder: (context, id, ctx) => Center(child: Text('settings:$id')),
        // 退出播放后的圆形小窗：画面用一块色块代替。
        playerFrameBuilder: (context) => const ColoredBox(color: Color(0xFF336699)),
        miniTooltipBuilder: (context, build) => build('测试视频 第 8 集'),
      ),
    );
  }
}

Future<void> _setWindowSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

MoShellFrameState _state(WidgetTester tester) =>
    tester.state<MoShellFrameState>(find.byType(MoShellFrame));

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey modifier, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, TabController controller,
    {bool hasVideo = false, VoidCallback? onOpenFile, VoidCallback? onLeave, VoidCallback? onEnter}) async {
  await tester.pumpWidget(_Harness(
    controller: controller,
    hasVideo: hasVideo,
    onOpenFile: onOpenFile,
    onLeave: onLeave,
    onEnter: onEnter,
  ));
  await tester.pumpAndSettle();
}

void main() {
  // 外框起来时识别要是开着（默认开），会排上每天一次的识别计时器；这里只测外框，识别关着。
  setUp(() => SharedPreferences.setMockInitialValues(
      {MoRecognitionSettings.enabledKey: false, MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true}));

  group('纯逻辑', () {
    test('播放层：只在视频页且有视频、播放器没被拆出去时', () {
      expect(moIsPlayerLayerActive(currentPageId: AppPageIds.video, hasVideo: true), isTrue);
      expect(moIsPlayerLayerActive(currentPageId: AppPageIds.video, hasVideo: false), isFalse);
      expect(moIsPlayerLayerActive(currentPageId: AppPageIds.home, hasVideo: true), isFalse);
      expect(moIsPlayerLayerActive(currentPageId: AppPageIds.video, hasVideo: true, playerDetached: true), isFalse);
    });

    test('圆形小窗：不在播放层时一直在（没有视频也在），播放器拆出去时不在', () {
      expect(moShowMiniPlayer(playerLayerActive: false), isTrue);
      expect(moShowMiniPlayer(playerLayerActive: true), isFalse);
      expect(moShowMiniPlayer(playerLayerActive: false, playerDetached: true), isFalse);
    });

    test('入口栏的入口：去掉视频页、个人中心和找番（并进首页），首页、媒体库、下载在前', () {
      final ids = moMainNavEntries(_pages.map((p) => p.id).toList()).map((e) => e.pageId).toList();
      expect(ids, [AppPageIds.home, AppPageIds.mediaLibrary, AppPageIds.torrent]);
      expect(moRailEntryOfPage(AppPageIds.discover), AppPageIds.home);
      final withWebdav = moMainNavEntries(const [
        AppPageIds.home,
        AppPageIds.video,
        AppPageIds.webdav,
        AppPageIds.mediaLibrary,
        AppPageIds.account,
      ]).map((e) => e.pageId).toList();
      expect(withWebdav, [AppPageIds.home, AppPageIds.mediaLibrary, AppPageIds.webdav]);
    });

    test('MoNav：go 记历史（带对象），back / forward 带着对象回去，visit 只记不显示，replace 不记', () {
      final applied = <MoRoute>[];
      final nav = MoNav()..onApply = applied.add;
      const a = MoBgmCatalogItem(id: 1, name: 'a', nameCn: '甲');
      const b = MoBgmCatalogItem(id: 2, name: 'b', nameCn: '乙');
      expect(nav.canGoBack, isFalse);
      nav.go(const MoRoute.subject(a));
      nav.go(const MoRoute.subject(b));
      nav.go(const MoRoute.downloads(view: MoDlView.records));
      expect(applied, hasLength(3));
      nav.back();
      expect(nav.current, const MoRoute.subject(b));
      nav.back();
      expect(nav.current, const MoRoute.subject(a), reason: '后退能回到上一部番');
      expect(applied.last, const MoRoute.subject(a));
      nav.forward();
      expect(nav.current, const MoRoute.subject(b));
      expect(nav.canGoForward, isTrue);
      // visit：别处已经显示了，只记历史，不再显示一次；还会清掉前进。
      final before = applied.length;
      nav.visit(const MoRoute.page(AppPageIds.video));
      expect(applied.length, before);
      expect(nav.canGoForward, isFalse);
      expect(nav.current, const MoRoute.page(AppPageIds.video));
      // replace：不记历史。
      nav.replace(const MoRoute.home());
      nav.back();
      expect(nav.current, const MoRoute.subject(b));
      // 同一个路由再 go：不重复记，但再显示一次。
      final n = applied.length;
      nav.go(const MoRoute.subject(b));
      expect(applied.length, n + 1);
      expect(nav.backStack.last, isNot(const MoRoute.subject(b)));
      // 页面清单变了：去掉不存在的入口。
      nav.retainEntries({AppPageIds.home, AppPageIds.discover});
      expect(nav.backStack.every((r) => r.entry == AppPageIds.home || r.entry == AppPageIds.discover), isTrue);
      nav.dispose();
    });

    test('路由的默认值和相等', () {
      expect(MoRoute.forPage(AppPageIds.torrent), const MoRoute.downloads());
      expect(MoRoute.forPage(MoRoute.settingsEntry), const MoRoute.settings());
      expect(MoRoute.forPage(AppPageIds.video), const MoRoute.page(AppPageIds.video));
      expect(const MoRoute.settings(pageId: 'network'), isNot(const MoRoute.settings(pageId: 'player')));
      expect(const MoRoute.library(subjectId: 3).entry, AppPageIds.mediaLibrary);
    });

    test('中栏宽度：窗口小于 1100 时 224，否则 256；右栏内边距 20 / 32', () {
      expect(moMiddleWidth(1440), 256);
      expect(moMiddleWidth(1100), 256);
      expect(moMiddleWidth(1099), 224);
      expect(moMiddleWidth(960), 224);
      expect(moRightPaddingX(1280), 32);
      expect(moRightPaddingX(960), 20);
    });


    test('卡片标题：路径只留文件名', () {
      expect(moNowPlayingTitle(animeTitle: '星屑邮局'), '星屑邮局');
      expect(moNowPlayingTitle(animeTitle: r'D:\Videos\moduo test'), 'moduo test');
      expect(moNowPlayingTitle(videoPath: r'D:\a\b\[组] 番名 - 08.mkv'), '[组] 番名 - 08');
      expect(moNowPlayingTitle(), '');
    });

    test('播放位置格式', () {
      expect(moFormatPlaybackPosition(const Duration(seconds: 767)), '12:47');
      expect(moFormatPlaybackPosition(const Duration(hours: 1, seconds: 3)), '1:00:03');
    });

    test('以前存的「中栏收起没有」启动时删掉，别的设置不动', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MoRecognitionSettings.enabledKey: false,
        'moduo_sidebar_regular': 'collapsed',
        'moduo_middle_collapsed_${MoRoute.settingsEntry}': true,
        'moduo_middle_collapsed_${AppPageIds.mediaLibrary}': false,
        'moduo_middle_collapsed_${AppPageIds.torrent}': true,
      });
      expect(await moClearMiddleCollapsedPrefs(), 3);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.startsWith('moduo_middle_collapsed_')), isEmpty);
      expect(prefs.getString('moduo_sidebar_regular'), 'collapsed');
      expect(await moClearMiddleCollapsedPrefs(), 0);
    });
  });

  group('入口栏', () {
    testWidgets('宽 56、不随窗口变；一项 40 见方、图标 24、项与项空 4；最下面个人中心和设置；只有图标、不写字；当前项只用底色和实心图标', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      expect(tester.getSize(find.byType(MoRail)).width, MoRailStyle.width);
      final ys = [
        for (final id in [AppPageIds.home, AppPageIds.mediaLibrary, AppPageIds.torrent])
          tester.getTopLeft(find.byKey(ValueKey('mo-rail-$id'))).dy,
      ];
      expect(find.byKey(const ValueKey('mo-rail-${AppPageIds.discover}')), findsNothing, reason: '入口栏上没有找番了');
      expect([...ys]..sort(), ys);
      expect(MoRailStyle.width, 56);
      expect(tester.getSize(find.byKey(const ValueKey('mo-rail-${AppPageIds.home}'))), const Size(40, 40));
      expect(tester.getSize(find.byIcon(Icons.home_rounded)), const Size(24, 24));
      expect(ys[1] - ys[0], 40 + 4, reason: '项与项空 4');
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-rail-${AppPageIds.home}'))) - tester.getTopLeft(find.byType(MoRail)), const Offset(8, 8));
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-rail-account'))).dy,
          lessThan(tester.getTopLeft(find.byKey(const ValueKey('mo-rail-settings'))).dy));
      // 各项只有图标，入口栏里一个字都没有；名字留在悬停提示和读屏名称里（首页、下载）。
      expect(find.descendant(of: find.byType(MoRail), matching: find.byType(Text)), findsNothing);
      for (final t in ['首页  Ctrl 1', '媒体库  Ctrl 2', '下载  Ctrl 3', '设置  Ctrl ,', '个人中心']) {
        expect(find.byTooltip(t), findsOneWidget, reason: t);
      }
      final semantics = tester.ensureSemantics();
      for (final t in ['首页', '媒体库', '下载', '设置', '个人中心']) {
        expect(find.descendant(of: find.byType(MoRail), matching: find.bySemanticsLabel(t)), findsOneWidget, reason: '读屏名称 $t');
      }
      semantics.dispose();
      expect(find.byTooltip('主页'), findsNothing);
      expect(find.byTooltip('打开文件'), findsNothing);
      expect(find.byIcon(Icons.tv_outlined), findsNothing);
      // 个人中心：人像图标（不再是头像的圆和字），格子和图标都和设置一样大。
      final accountIcon = find.descendant(of: find.byKey(const ValueKey('mo-rail-account')), matching: find.byIcon(Icons.person_outline_rounded));
      expect(accountIcon, findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('mo-rail-account'))), tester.getSize(find.byKey(const ValueKey('mo-rail-settings'))));
      expect(tester.getSize(accountIcon),
          tester.getSize(find.descendant(of: find.byKey(const ValueKey('mo-rail-settings')), matching: find.byIcon(Icons.settings_outlined))));
      // 当前项：实心图标。
      final rail = tester.widget<MoRail>(find.byType(MoRail));
      expect(rail.items.first.selected, isTrue);
      expect(find.byIcon(Icons.home_rounded), findsOneWidget);
      expect(rail.account!.selected, isFalse);
      await tester.tap(find.byKey(const ValueKey('mo-rail-account')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('mo-rail-account')), matching: find.byIcon(Icons.person_rounded)), findsOneWidget);
      await _setWindowSize(tester, const Size(960, 600));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MoRail)).width, MoRailStyle.width, reason: '入口栏固定，不能收起');
    });

    testWidgets('「下载」不画任务数，数量写在悬停提示里；提示出在这一项右边、离它 8、上下居中，300 毫秒出现', (tester) async {
      expect(moRailDownloadsTooltip('下载', 2, 'Ctrl 3'), '下载 · 2 个任务正在下载  Ctrl 3');
      expect(moRailDownloadsTooltip('下载', 0, 'Ctrl 4'), '下载  Ctrl 4');
      await _setWindowSize(tester, const Size(400, 600));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: MoRailStyle.width,
              height: 600,
              child: MoRail(
                semanticLabel: 'nav',
                items: [
                  MoRailItem(
                    id: 'torrent',
                    label: '下载',
                    tooltip: moRailDownloadsTooltip('下载', 3, 'Ctrl 4'),
                    icon: Icons.download_outlined,
                    activeIcon: Icons.download_rounded,
                    selected: false,
                    onTap: () {},
                  ),
                ],
                settings: MoRailItem(id: 'settings', label: '设置', icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, selected: false, onTap: () {}),
              ),
            ),
          ),
        ),
      ));
      final item = find.byKey(const ValueKey('mo-rail-torrent'));
      expect(find.descendant(of: item, matching: find.byType(Text)), findsNothing, reason: '没有小圆片');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(item));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('下载 · 3 个任务正在下载  Ctrl 4'), findsNothing, reason: '300 毫秒以前不出');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      final tip = find.text('下载 · 3 个任务正在下载  Ctrl 4');
      expect(tip, findsOneWidget);
      final box = tester.getRect(find.ancestor(of: tip, matching: find.byType(Container)).first);
      final r = tester.getRect(item);
      expect(box.left, closeTo(r.right + 8, 0.5), reason: '在右边、离 8');
      expect(box.center.dy, closeTo(r.center.dy, 0.5), reason: '上下居中');
    });
  });

  group('外框', () {
    testWidgets('mpv 的窗口给对话框让开时，播放层底下画不透明的黑底，不透出桌面', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(AppPageIds.home));
      addTearDown(controller.dispose);
      addTearDown(() => MoNativeVideo.yielded.value = false);
      await _pump(tester, controller, hasVideo: true);
      await tester.tap(find.byKey(const ValueKey('mo-mini-player')));
      await tester.pumpAndSettle();
      expect(_state(tester).playerLayerActive, isTrue);
      Color? rootColor() => tester
          .widgetList<ColoredBox>(find.descendant(of: find.byType(Scaffold).first, matching: find.byType(ColoredBox)))
          .first
          .color;
      expect(rootColor(), Colors.transparent);
      MoNativeVideo.yielded.value = true;
      await tester.pump();
      expect(rootColor(), MoPlayerColors.canvas);
      MoNativeVideo.yielded.value = false;
      await tester.pump();
      expect(rootColor(), Colors.transparent);
    });

    testWidgets('播放层在前台时外框收起，离开后恢复', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(AppPageIds.home));
      addTearDown(controller.dispose);
      await _pump(tester, controller, hasVideo: true);
      expect(find.byType(MoRail), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-mini-player')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mo-mini-player')));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.video));
      expect(_state(tester).playerLayerActive, isTrue);
      expect(find.byType(MoRail), findsNothing);
      expect(find.byKey(const ValueKey('mo-mini-player')), findsNothing);
      final videoPage = find.text('page:${AppPageIds.video}');
      final rect = tester.getRect(find.ancestor(of: videoPage, matching: find.byType(RepaintBoundary)).first);
      expect(rect, const Rect.fromLTWH(0, 0, 1280, 800));
      expect(MoPlayerLayerScope.topRightReservedOf(tester.element(videoPage)), MoSize.layout.titlebarHeight);

      expect(find.byIcon(Icons.close_fullscreen_rounded), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(_state(tester).playerLayerActive, isFalse);
      expect(find.byType(MoRail), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-mini-player')), findsOneWidget);
      expect(MoPlayerLayerScope.topRightReservedOf(tester.element(find.text('page:${AppPageIds.home}'))), 0);
      // 画布从入口栏右边开始。
      final canvas = tester.getRect(find.ancestor(of: find.text('page:${AppPageIds.home}'), matching: find.byType(RepaintBoundary)).first);
      expect(canvas.left, greaterThanOrEqualTo(MoRailStyle.width));
    });

    testWidgets('离开播放层通知暂停，点缩略图回来通知继续', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(AppPageIds.home));
      addTearDown(controller.dispose);
      var leaves = 0;
      var enters = 0;
      await _pump(tester, controller, hasVideo: true, onLeave: () => leaves++, onEnter: () => enters++);
      await tester.tap(find.byKey(const ValueKey('mo-mini-player')));
      await tester.pumpAndSettle();
      expect((enters, leaves), (1, 0));
      expect(find.byTooltip('返回  Esc'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pumpAndSettle();
      expect((enters, leaves), (1, 1));
    });

    testWidgets('从首页搜出来的番剧页开始放，返回还在这部番；浏览番剧里也一样', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(AppPageIds.home));
      addTearDown(controller.dispose);
      await _pump(tester, controller, hasVideo: true);
      final nav = _state(tester).nav;
      const show = MoRoute.subject(MoBgmCatalogItem(id: 1, name: 'a', nameCn: '甲'), back: '搜索');
      for (final from in <MoRoute>[show, const MoRoute.browse(), show]) {
        nav.go(from);
        await tester.pumpAndSettle();
        controller.index = _indexOf(AppPageIds.video);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mo-player-back')));
        await tester.pumpAndSettle();
        expect(nav.current, from);
        expect(_state(tester).currentEntry, AppPageIds.discover);
      }
    });

    testWidgets('没有视频时别处切到视频页：视频页留在画布里（不是点圆进的空播放层）；圆形小窗是没有视频的样子', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      var picked = 0;
      await _pump(tester, controller, onOpenFile: () => picked++);
      expect(find.byKey(const ValueKey('mo-mini-player')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-mini-player-dot')), findsNothing);
      controller.index = _indexOf(AppPageIds.video);
      await tester.pumpAndSettle();
      expect(_state(tester).playerLayerActive, isFalse);
      expect(find.byType(MoRail), findsOneWidget);
      expect(picked, 0);
    });

    testWidgets('有视频时 Ctrl O 照常选文件', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      var picked = 0;
      await _pump(tester, controller, hasVideo: true, onOpenFile: () => picked++);
      expect(find.text('打开文件'), findsNothing);
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyO);
      expect(picked, 1);
      expect(controller.index, _indexOf(AppPageIds.home));
    });

    testWidgets('下载有中栏：入口栏的「下载」回到最后看的那一项', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final nav = _state(tester).nav;
      nav.go(const MoRoute.downloads(view: MoDlView.records));
      await tester.pumpAndSettle();
      expect(_state(tester).hasMiddle, isTrue);
      expect(find.byKey(const ValueKey('mo-split-middle')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.home}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.torrent}')));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.downloads(view: MoDlView.records));
    });

    testWidgets('入口栏切页和后退前进；别处切了页（比如开始播放）也记进历史', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.mediaLibrary}')));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.mediaLibrary));
      // 媒体库是摩多自己的页面。
      expect(find.byType(MoLibraryPage), findsOneWidget);
      expect(_state(tester).nav.current, const MoRoute.library());

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.home));
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.mediaLibrary));

      controller.index = _indexOf(AppPageIds.discover);
      await tester.pumpAndSettle();
      expect(_state(tester).nav.current, const MoRoute.browse(), reason: '找番那一页算首页下面的浏览番剧');
      // 浏览番剧页里也有一个「← 首页」，这里点标题栏的后退键。
      await tester.tap(find.byWidgetPredicate((w) => w is MoIconButton && w.icon == Icons.arrow_back_rounded && w.tooltip.contains('Alt')));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.mediaLibrary));
    });

    testWidgets('MoNav 往下传：页面里 go(带对象的路由) 切到那个入口，历史记着对象', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final nav = MoNav.of(tester.element(find.text('page:${AppPageIds.home}')));
      expect(nav, same(_state(tester).nav));
      nav.go(const MoRoute.downloads(view: MoDlView.records));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.torrent));
      nav.go(const MoRoute.downloads(addFeed: true));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.downloads(view: MoDlView.feeds), reason: '「添加订阅源」对话框不算一步历史，下载页换到订阅源');
      nav.back();
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.downloads(view: MoDlView.records));
      nav.back();
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.home));
    });

    testWidgets('设置是正常的入口：入口栏的设置当前项，分类在中栏（256，窄窗口 224），换分类记历史', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      await tester.tap(find.byKey(const ValueKey('mo-rail-settings')));
      await tester.pumpAndSettle();
      expect(find.text('settings:appearance'), findsOneWidget);
      expect(tester.widget<MoRail>(find.byType(MoRail)).settings.selected, isTrue);
      expect(tester.widget<MoRail>(find.byType(MoRail)).items.every((i) => !i.selected), isTrue);
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 256);
      expect(_state(tester).nav.current, isA<MoSettingsRoute>());
      // 「下载」组多了「反吸血」一行，「网络」可能在中栏下面：先滚出来。
      await tester.ensureVisible(find.byKey(const ValueKey('mo-settings-nav-network')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-settings-nav-network')));
      await tester.pumpAndSettle();
      expect(find.text('settings:network'), findsOneWidget);
      await _chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);
      expect(find.text('settings:appearance'), findsOneWidget, reason: '后退回到上一个分类');
      await _setWindowSize(tester, const Size(1000, 700));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 224);
      // 去别的入口再后退：回到设置。
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.torrent}')));
      await tester.pumpAndSettle();
      expect(find.text('settings:appearance'), findsNothing);
      await _chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);
      expect(find.text('settings:appearance'), findsOneWidget);
    });

    testWidgets('中栏始终显示；标题栏没有收起键，Ctrl B 不收起；窄窗口 224 宽', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      expect(find.byKey(const ValueKey('mo-titlebar-middle')), findsNothing);
      expect(find.byIcon(Icons.view_sidebar_outlined), findsNothing);
      expect(find.byTooltip('收起侧栏  Ctrl B'), findsNothing);
      for (final go in [
        () => tester.tap(find.byKey(const ValueKey('mo-rail-settings'))),
        () => tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.mediaLibrary}'))),
        () => tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.torrent}'))),
      ]) {
        await go();
        await tester.pumpAndSettle();
        expect(_state(tester).hasMiddle, isTrue);
        expect(find.byKey(const ValueKey('mo-titlebar-middle')), findsNothing);
        await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyB);
        expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 256, reason: 'Ctrl B 不收起 ${_state(tester).currentEntry}');
      }
      await _setWindowSize(tester, const Size(1000, 700));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 224);
    });

    testWidgets('键盘：Ctrl 1–3 切入口（首页、媒体库、下载），Ctrl 4 不用；Alt ← 后退、Ctrl O 打开文件、Ctrl , 设置', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      var picked = 0;
      await _pump(tester, controller, onOpenFile: () => picked++);
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit2);
      expect(controller.index, _indexOf(AppPageIds.mediaLibrary));
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit3);
      expect(controller.index, _indexOf(AppPageIds.torrent));
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit4);
      expect(controller.index, _indexOf(AppPageIds.torrent), reason: 'Ctrl 4 不再用');
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit1);
      expect(controller.index, _indexOf(AppPageIds.home));
      await _chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);
      expect(controller.index, _indexOf(AppPageIds.torrent));
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyO);
      expect(picked, 1);
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.comma);
      expect(find.text('settings:appearance'), findsOneWidget);
    });

    testWidgets('键盘：F6 / Shift F6 在入口栏、中栏、右栏之间跳；没有中栏的入口只在入口栏和右栏之间', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final s = _state(tester);
      Future<void> f6({bool shift = false}) async {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f6);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }

      await f6();
      expect(s.railScope.hasFocus, isTrue);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<MoRail>(), isNotNull,
          reason: '焦点落在入口栏的一项上');
      await f6();
      expect(s.pageScope.hasFocus, isTrue);
      await f6();
      expect(s.railScope.hasFocus, isTrue);

      await tester.tap(find.byKey(const ValueKey('mo-rail-settings')));
      await tester.pumpAndSettle();
      await f6();
      expect(s.settingsMiddleScope.hasFocus, isTrue, reason: '入口栏 → 中栏');
      await f6();
      expect(s.settingsRightScope.hasFocus, isTrue, reason: '中栏 → 右栏');
      await f6(shift: true);
      expect(s.settingsMiddleScope.hasFocus, isTrue, reason: 'Shift F6 倒着走');
      await f6(shift: true);
      expect(s.railScope.hasFocus, isTrue);
    });

    testWidgets('键盘：中栏一行按 Enter 选中并进右栏，右栏按 Esc 回到中栏', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final s = _state(tester);
      await tester.tap(find.byKey(const ValueKey('mo-rail-settings')));
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.descendant(of: find.byKey(const ValueKey('mo-settings-nav-network')), matching: find.text('在线服务')))).requestFocus();
      await tester.pump();
      expect(s.settingsMiddleScope.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('settings:network'), findsOneWidget);
      expect(s.settingsRightScope.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(s.settingsMiddleScope.hasFocus, isTrue);
    });

    testWidgets('媒体库：分栏、F6 走入口栏 → 中栏 → 右栏；点入口栏回到上次看的那一页', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final index = MoSeriesIndex(load: () async => const [MoSeriesEntry(subjectId: 1, name: '星屑邮局')], unrecognized: () async => 3);
      MoSeriesIndex.debugInstance = index;
      addTearDown(() => MoSeriesIndex.debugInstance = null);
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final s = _state(tester);
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.mediaLibrary}')));
      await tester.pumpAndSettle();
      expect(s.nav.current, const MoRoute.library());
      expect(s.hasMiddle, isTrue);
      expect(find.text('星屑邮局'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 256);
      // F6：入口栏 → 中栏 → 右栏。
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(s.railScope.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(s.libraryMiddleScope.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(s.libraryRightScope.hasFocus, isTrue);
      // 去「未识别的文件」，再去首页，点入口栏的「媒体库」回到「未识别的文件」。
      s.nav.go(const MoRoute.library(unrecognized: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.home}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.mediaLibrary}')));
      await tester.pumpAndSettle();
      expect(s.nav.current, const MoRoute.library(unrecognized: true));
      await _chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);
      expect(s.nav.current, const MoRoute.home());
      await _chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowRight);
      // 页面里 go(去首页搜)：首页的搜索结果画在首页上。
      s.nav.go(const MoRoute.home(query: '邮'));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.home), reason: '搜索结果画在首页上');
      // 分类浏览画在找番那一页上，入口栏上是首页。
      s.nav.go(const MoRoute.browse(tags: ['日常']));
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.discover));
      expect(tester.widget<MoRail>(find.byType(MoRail)).items.first.selected, isTrue);
      await tester.pumpWidget(const SizedBox());
      index.dispose();
    });

    testWidgets('播放层或对话框开着时外框的按键不响应', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(AppPageIds.home));
      addTearDown(controller.dispose);
      await _pump(tester, controller, hasVideo: true);
      await tester.tap(find.byKey(const ValueKey('mo-mini-player')));
      await tester.pumpAndSettle();
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit2);
      expect(controller.index, _indexOf(AppPageIds.video), reason: '播放层里 Ctrl 2 不切入口');
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pumpAndSettle();
      showDialog<void>(context: tester.element(find.text('page:${AppPageIds.home}')), builder: (_) => const AlertDialog(content: Text('弹层')));
      await tester.pumpAndSettle();
      await _chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit2);
      expect(controller.index, _indexOf(AppPageIds.home), reason: '弹层开着时不切');
    });

    testWidgets('页面左右留白：窗口小于 1100 时 20，否则 32', (tester) async {
      Future<double> padAt(Size size) async {
        await _setWindowSize(tester, size);
        late double v;
        await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
          v = moContentPaddingX(context);
          return const SizedBox();
        })));
        return v;
      }

      expect(await padAt(const Size(1280, 800)), 32);
      expect(await padAt(const Size(1100, 800)), 32);
      expect(await padAt(const Size(1000, 700)), 20);
    });

    testWidgets('加过的另一台摩多，启动就去连，不用等打开设置', (tester) async {
      SharedPreferences.setMockInitialValues({
        'shared_remote_hosts': '[{"id":"h1","displayName":"书房电脑","baseUrl":"http://127.0.0.1:1290"}]',
      });
      final peers = _Peers();
      MoPeerSync.debugInstance = peers;
      addTearDown(() => MoPeerSync.debugInstance = null);
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      // 和 main.dart 一样：用到才建。
      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => SharedRemoteLibraryProvider(),
        child: _Harness(controller: controller, hasVideo: false),
      ));
      await tester.pumpAndSettle();
      expect(peers.hosts, [(id: 'h1', name: '书房电脑', baseUrl: 'http://127.0.0.1:1290')]);
    });

    testWidgets('浅色主题、英文下也能正常构建', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(length: _pages.length, vsync: tester);
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MoShellFrame(
          pageDefinitions: _pages,
          pages: [for (final _ in _pages) const SizedBox()],
          tabController: controller,
          hasVideo: false,
          isMaximized: true,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open file'), findsNothing);
      expect(find.byTooltip('Home  Ctrl 1'), findsOneWidget);
      expect(find.byTooltip('Downloads  Ctrl 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('分栏和中栏', () {
    Widget split({List<Widget>? children}) => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: MoSplitView(
              middle: MoMiddleColumn(
                title: '设置',
                children: children ??
                    [
                      MoMiddleGroup(label: '常规', count: 2, children: [
                        MoMiddleRow(key: const ValueKey('row-a'), label: '外观', selected: true, onTap: () {}),
                        MoMiddleRow(key: const ValueKey('row-b'), label: '语言', trailingText: '中文', onTap: () {}),
                      ]),
                    ],
                footer: [MoMiddleRow(label: '未识别的文件', trailingText: '14', onTap: () {})],
              ),
              right: const Center(child: Text('right')),
            ),
          ),
        );

    testWidgets('宽度档：1440 时 256，1000 时 224（不能收起）', (tester) async {
      await _setWindowSize(tester, const Size(1440, 800));
      await tester.pumpWidget(split());
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 256);
      await _setWindowSize(tester, const Size(1000, 700));
      await tester.pumpWidget(split());
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('mo-split-middle'))).width, 224);
      expect(tester.getRect(find.text('right')).center.dx, closeTo(224 + (1000 - 224) / 2, 1));
    });

    testWidgets('一行：高 32、选中加粗（行尾灰字不加粗）；组头点了收起、方向键收起展开', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      await tester.pumpWidget(split());
      expect(tester.getSize(find.byKey(const ValueKey('row-a'))).height, 32 + MoSpace.s1);
      expect(tester.widget<Text>(find.text('外观')).style?.fontWeight, MoFont.bold);
      expect(tester.widget<Text>(find.text('语言')).style?.fontWeight, isNot(MoFont.bold));
      expect(tester.widget<Text>(find.text('中文')).style?.fontWeight, isNot(MoFont.bold));
      expect(find.text('2'), findsOneWidget, reason: '组头后面跟数量');
      final groupLabel = tester.widget<Text>(find.text('常规')).style!;
      expect([groupLabel.fontSize, groupLabel.fontWeight], [MoText.caption.fontSize, MoFont.bold], reason: '组头 12 号粗体');
      final colors = tester.element(find.text('常规')).mo;
      expect(groupLabel.color, colors.accentText, reason: '组头用偏亮的主题色');
      Color labelColor() => tester.widget<Text>(find.text('常规')).style!.color!;
      final groupCenter = tester.getCenter(find.byKey(const ValueKey('mo-middle-group-常规')));
      // 桌面上是传统模式（测试默认按触屏，悬停高亮不出）。
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(groupCenter);
      await tester.pump();
      expect(labelColor(), colors.accentHover, reason: '悬停变亮');
      final press = await tester.startGesture(groupCenter);
      await tester.pump();
      expect(labelColor(), colors.accentPressed, reason: '按下有反馈');
      await press.cancel();
      await tester.pump();
      expect(find.text('外观'), findsOneWidget, reason: '按下又取消不收起');
      await tester.tap(find.byKey(const ValueKey('mo-middle-group-常规')));
      await tester.pumpAndSettle();
      expect(find.text('外观'), findsNothing);
      // 焦点在组头：→ 展开、← 收起。
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      final header = find.descendant(of: find.byKey(const ValueKey('mo-middle-group-常规')), matching: find.byType(Focus)).first;
      tester.widget<Focus>(header).focusNode?.requestFocus();
      Focus.of(tester.element(find.text('常规'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('外观'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('外观'), findsNothing);
      // 脚：上面一条线，行尾灰字。
      expect(find.text('14'), findsOneWidget);
    });

    testWidgets('焦点环画在行里面（不往外扩）', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await tester.pumpWidget(split());
      Focus.of(tester.element(find.text('语言'))).requestFocus();
      // 焦点环只在键盘操作时画：先按一下键。
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      final row = tester.getRect(find.byKey(const ValueKey('row-b')));
      final ring = find.descendant(of: find.byKey(const ValueKey('row-b')), matching: find.byType(MoFocusRing));
      final positioned = find.descendant(of: ring, matching: find.byType(DecoratedBox)).last;
      final r = tester.getRect(positioned);
      expect(r.left, greaterThanOrEqualTo(row.left));
      expect(r.right, lessThanOrEqualTo(row.right));
    });

    testWidgets('焦点环只在键盘操作时出现：鼠标点过、留着焦点的控件不画环；按键后出现，鼠标再按下又收起', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await tester.pumpWidget(split());
      bool ringShown() => tester.widget<MoFocusRing>(find.descendant(of: find.byKey(const ValueKey('row-b')), matching: find.byType(MoFocusRing))).visible;
      // 鼠标点了这一行（下拉框关上以后焦点回到键上也是这样）：焦点在它身上，但不画环。
      await tester.tap(find.text('语言'));
      Focus.of(tester.element(find.text('语言'))).requestFocus();
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(find.text('语言'))).hasFocus, isTrue);
      expect(ringShown(), isFalse);
      // 按了键盘：环出来。
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(ringShown(), isTrue);
      // 鼠标再按下（点别处）：环收起。
      await tester.tapAt(const Offset(1000, 600));
      await tester.pump();
      expect(ringShown(), isFalse);
    });
  });

  // 鼠标侧键后退（底座的行为，留着）。
  testWidgets('鼠标侧键后退', (tester) async {
    await _setWindowSize(tester, const Size(1280, 800));
    final controller = TabController(length: _pages.length, vsync: tester);
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.tap(find.byKey(const ValueKey('mo-rail-${AppPageIds.mediaLibrary}')));
    await tester.pumpAndSettle();
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse, buttons: kBackMouseButton);
    await gesture.down(const Offset(600, 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.index, _indexOf(AppPageIds.home));
  });
}
