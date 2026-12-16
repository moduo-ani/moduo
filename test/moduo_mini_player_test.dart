import 'dart:convert';

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/video_player_state.dart' show PlayerStatus;
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';

/// 圆形小窗。画面用一块色块代替。
final List<UnifiedAppPage> _pages = buildUnifiedAppPages(
  availability: const AppPageAvailability(showWebDAV: false, showDownloader: true),
);

int _indexOf(String id) => appPageIndexById(_pages, id);

class _Calls {
  int leaves = 0, enters = 0, opens = 0, closes = 0, openFiles = 0, openLinks = 0, maximizes = 0;
  final order = <String>[];
}

Future<TabController> _pump(
  WidgetTester tester, {
  bool hasVideo = true,
  String page = AppPageIds.home,
  _Calls? calls,
  bool reduceMotion = false,
  Size size = const Size(1280, 800),
  bool appChrome = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = TabController(length: _pages.length, vsync: tester, initialIndex: _indexOf(page));
  addTearDown(controller.dispose);
  final c = calls ?? _Calls();
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.darkTheme(),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: MoShellFrame(
      pageDefinitions: _pages,
      pages: [for (final p in _pages) Center(child: Text('page:${p.id}'))],
      tabController: controller,
      hasVideo: hasVideo,
      isMaximized: false,
      onMinimize: () {},
      onMaximizeRestore: () => c.maximizes++,
      onClose: () {},
      onOpenSettings: () {},
      onStartWindowDrag: () {},
      onOpenFile: () => c.openFiles++,
      onOpenLink: () => c.openLinks++,
      onLeavePlayerLayer: () {
        c.leaves++;
        c.order.add('leave');
      },
      onEnterPlayerLayer: () {
        c.enters++;
        c.order.add('enter');
      },
      onOpenMiniPlayer: () {
        c.opens++;
        c.order.add('open');
      },
      onCloseVideo: () => c.closes++,
      settingsPageBuilder: (context, id, ctx) => Center(child: Text('settings:$id')),
      playerFrameBuilder: (context) => const ColoredBox(key: ValueKey('frame'), color: Color(0xFF336699)),
      videoAspect: 16 / 9,
      miniTooltipBuilder: (context, build) => build('星屑邮局 第 8 集'),
      // 和应用里 MoShell 包标题条的一样（_wrapPlayerChrome）：悬停记录、控制条藏起来时不接点击、淡入淡出。
      playerChromeBuilder: !appChrome
          ? null
          : (context, build) => MouseRegion(
                opaque: false,
                child: IgnorePointer(
                  ignoring: false,
                  child: AnimatedOpacity(opacity: 1, duration: const Duration(milliseconds: 150), child: ExcludeFocus(child: build(false))),
                ),
              ),
    ),
  ));
  await tester.pumpAndSettle();
  return controller;
}

final _mini = find.byKey(const ValueKey('mo-mini-player'));
final _reveal = find.byType(MoMiniReveal);
bool _running(WidgetTester tester) => tester.state<MoShellFrameState>(find.byType(MoShellFrame)).miniTransitionRunning;
const double _d = MoMiniPlayer.diameter;

MoShellFrameState _state(WidgetTester tester) => tester.state<MoShellFrameState>(find.byType(MoShellFrame));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
    MoMiniPlayerPosition.instance.value = MoMiniPos.initial;
    // 下面原有的用例按放圆形遮罩写的（以后恢复动画时照样要对）；默认的直接切在「直接切」那一组里测。
    MoMiniPlayer.animated = true;
  });
  tearDown(() => MoMiniPlayer.animated = false);

  group('直接切（默认）', () {
    setUp(() => MoMiniPlayer.animated = false);

    testWidgets('返回：下一帧就是摩多界面和圆，播放层（顶栏、控制条）同一帧不见；暂停在换页面那一帧之后才通知、只通知一次', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, page: AppPageIds.video, calls: calls);
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      expect(calls.leaves, 0, reason: '换页面那一帧不被暂停拖住');
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(_running(tester), isFalse, reason: '不放遮罩');
      expect(find.text('page:${AppPageIds.video}'), findsNothing, reason: '播放层同一帧不见');
      expect(find.byKey(const ValueKey('mo-player-back')), findsNothing, reason: '顶栏同一帧不见');
      expect(_mini, findsOneWidget);
      expect(calls.leaves, 1, reason: '这一帧之后通知暂停');
      await tester.pumpAndSettle();
      expect(calls.leaves, 1);
      expect(calls.closes, 0);
    });

    testWidgets('点左上角返回不等双击超时（标题条拖动区不占着手势竞技场；缺陷「返回慢半拍」，实测按钮晚 300 毫秒才生效）', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, page: AppPageIds.video, calls: calls, appChrome: true);
      final back = find.byKey(const ValueKey('mo-player-back'));
      final g = await tester.startGesture(tester.getCenter(back), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 70));
      await g.up();
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home), reason: '松开后下一帧就回到摩多界面');
      await tester.pumpAndSettle();
    });

    testWidgets('标题条空白处双击照样最大化；双击返回不算', (tester) async {
      final calls = _Calls();
      await _pump(tester, page: AppPageIds.video, calls: calls, appChrome: true);
      // 标题条中间偏左的空白（正中间是播放层的提示条）。
      const blank = Offset(400, 20);
      await tester.tapAt(blank);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(blank);
      await tester.pump();
      expect(calls.maximizes, 1);
      // 隔得久的两下不算双击。
      await tester.tapAt(blank);
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls.maximizes, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('没有视频：有视频时是 runner 放圆的话（mpv 接管、开着圆形过渡），空页的展开、收起也放圆', (tester) async {
      MoShellFrame.ownedCircleForTest = true;
      MoShellFrame.uoscChromeForTest = true;
      addTearDown(() {
        MoShellFrame.ownedCircleForTest = null;
        MoShellFrame.uoscChromeForTest = null;
      });
      final controller = await _pump(tester, hasVideo: false, calls: _Calls());
      await tester.tap(_mini);
      await tester.pump();
      expect(_running(tester), isTrue, reason: '点下去下一帧圆就开始放');
      expect(find.text('没有正在播放的视频'), findsOneWidget);
      // 空页没有标题：右边的键照样贴右（以前跑到了中间）
      final close = find.byKey(const ValueKey('mo-player-close'));
      expect(tester.getTopRight(close).dx, 1280);
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-player-back'))), Offset.zero);
      expect(tester.widget<MoMiniReveal>(_reveal).leaving, isFalse);
      await tester.pump(const Duration(milliseconds: 16));   // 圆从这一帧开始走
      await tester.pump(MoMiniPlayer.transition + const Duration(milliseconds: 20));
      expect(_running(tester), isFalse, reason: '和有视频时一样 280 毫秒放完');
      expect(controller.index, _indexOf(AppPageIds.video));
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home), reason: '下面马上换回页面');
      expect(_running(tester), isTrue);
      expect(tester.widget<MoMiniReveal>(_reveal).leaving, isTrue);
      await tester.pumpAndSettle();
      expect(_state(tester).emptyPlayerOpen, isFalse);
      expect(_mini, findsOneWidget);
    });

    testWidgets('没有视频、有视频时也直接切（关了圆形过渡）：空页也直接切', (tester) async {
      MoShellFrame.ownedCircleForTest = false;
      addTearDown(() => MoShellFrame.ownedCircleForTest = null);
      final controller = await _pump(tester, hasVideo: false, calls: _Calls());
      await tester.tap(_mini);
      await tester.pump();
      expect(_running(tester), isFalse);
      expect(controller.index, _indexOf(AppPageIds.video));
      await tester.pumpAndSettle();
    });

    testWidgets('点圆：下一帧就是播放层，不放遮罩', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, calls: calls);
      await tester.tap(_mini);
      await tester.pump();
      expect(_running(tester), isFalse);
      expect(controller.index, _indexOf(AppPageIds.video));
      expect(_state(tester).playerLayerActive, isTrue);
      expect(find.text('page:${AppPageIds.video}'), findsOneWidget);
      expect(calls.opens, 1, reason: '回来照旧保持暂停');
      await tester.pumpAndSettle();
    });

    testWidgets('关闭视频：直接回到原来的页面，马上关掉视频', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, page: AppPageIds.video, calls: calls);
      final scope = MoPlayerLayerScope.maybeOf(tester.element(find.text('page:${AppPageIds.video}')))!;
      scope.onCloseVideo!();
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(_running(tester), isFalse);
      expect(calls.closes, 1);
      await tester.pumpAndSettle();
    });
  });

  group('位置', () {
    test('默认右下角离边 24；窗口变小挤回来，离边至少 12，上面让开标题栏', () {
      expect(_d, 76);
      expect(MoMiniPos.initial.rectIn(const Size(1280, 800)), const Rect.fromLTWH(1280 - 24 - _d, 800 - 24 - _d, _d, _d));
      const far = MoMiniPos(MoMiniCorner.topLeft, 900, 700);
      expect(far.rectIn(const Size(400, 300)), const Rect.fromLTWH(400 - 12 - _d, 300 - 12 - _d, _d, _d));
      const top = MoMiniPos(MoMiniCorner.topLeft, 0, 0);
      expect(top.rectIn(const Size(800, 600), topInset: 40), const Rect.fromLTWH(12, 52, _d, _d));
    });

    test('松手时按离最近的角记偏移；记下的和设置里读回来的一样', () async {
      const size = Size(1000, 600);
      expect(MoMiniPos.fromRect(const Rect.fromLTWH(100, 80, _d, _d), size), const MoMiniPos(MoMiniCorner.topLeft, 100, 80));
      expect(MoMiniPos.fromRect(const Rect.fromLTWH(800, 80, _d, _d), size), const MoMiniPos(MoMiniCorner.topRight, 1000 - 800 - _d, 80));
      expect(MoMiniPos.fromRect(const Rect.fromLTWH(100, 500, _d, _d), size), const MoMiniPos(MoMiniCorner.bottomLeft, 100, 600 - 500 - _d));
      expect(MoMiniPos.fromRect(const Rect.fromLTWH(800, 500, _d, _d), size), const MoMiniPos(MoMiniCorner.bottomRight, 1000 - 800 - _d, 600 - 500 - _d));
      const pos = MoMiniPos(MoMiniCorner.topRight, 136, 80);
      expect(MoMiniPos.fromJson(jsonDecode(jsonEncode(pos.toJson()))), pos);
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false, MoMiniPlayerPosition.prefsKey: jsonEncode(pos.toJson())});
      final p = MoMiniPlayerPosition();
      await p.load();
      expect(p.value, pos);
    });
  });

  group('样子和层级', () {
    testWidgets('有视频、不在播放层时出现在右下角：直径 76，1 像素描边，浮层阴影，右上角红点；悬停提示「番名 第 N 集」', (tester) async {
      await _pump(tester);
      expect(_mini, findsOneWidget);
      expect(tester.getRect(_mini), const Rect.fromLTWH(1280 - 24 - _d, 800 - 24 - _d, _d, _d));
      // 红点：status.danger，直径 10，圆心压在圆的边上、右上 45 度。
      final dot = find.byKey(const ValueKey('mo-mini-player-dot'));
      expect(dot, findsOneWidget);
      expect(tester.getSize(dot), const Size(MoMiniPlayer.dotSize, MoMiniPlayer.dotSize));
      final dotDeco = tester.widget<Container>(dot).decoration! as BoxDecoration;
      expect(dotDeco.color, tester.element(_mini).mo.statusDanger);
      final ring = tester.getRect(_mini);
      expect((tester.getCenter(dot) - ring.center).distance, closeTo(_d / 2, 0.01));
      expect(tester.getCenter(dot).dx, greaterThan(ring.center.dx));
      expect(tester.getCenter(dot).dy, lessThan(ring.center.dy));
      final box = tester.widget<Container>(find.descendant(of: _mini, matching: find.byType(Container)).first);
      final deco = box.decoration! as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect((deco.border! as Border).top.width, 1);
      expect(deco.boxShadow, tester.element(_mini).moShadows.overlay);
      expect(find.descendant(of: _mini, matching: find.byKey(const ValueKey('frame'))), findsOneWidget);
      // 圆里的画面是模糊的（高斯 8），红点不模糊。
      final blur = find.byKey(const ValueKey('mo-mini-player-blur'));
      expect(find.descendant(of: blur, matching: find.byKey(const ValueKey('frame'))), findsOneWidget);
      expect(find.descendant(of: blur, matching: dot), findsNothing);
      expect(tester.widget<ImageFiltered>(blur).imageFilter, ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8, tileMode: TileMode.clamp));
      // 悬停提示。
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(_mini));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('星屑邮局 第 8 集'), findsOneWidget);
      // 入口栏里没有原来的缩略图了。
      expect(find.byKey(const ValueKey('mo-rail-now-playing')), findsNothing);
    });

    testWidgets('没有视频时也在：表面色底、播放图标、没有红点，悬停「播放器」，右键没有菜单；播放层开着时不显示', (tester) async {
      await _pump(tester, hasVideo: false);
      expect(_mini, findsOneWidget);
      expect(tester.getRect(_mini), const Rect.fromLTWH(1280 - 24 - _d, 800 - 24 - _d, _d, _d));
      expect(find.byKey(const ValueKey('mo-mini-player-dot')), findsNothing);
      expect(find.byKey(const ValueKey('mo-mini-player-idle')), findsOneWidget);
      expect(find.descendant(of: _mini, matching: find.byKey(const ValueKey('frame'))), findsNothing);
      expect(find.byKey(const ValueKey('mo-mini-player-blur')), findsNothing, reason: '没有视频时的播放图标不模糊');
      final box = tester.widget<Container>(find.descendant(of: _mini, matching: find.byType(Container)).first);
      expect((box.decoration! as BoxDecoration).color, tester.element(_mini).mo.surfaceRaised);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(_mini));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('播放器'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(_mini, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('关闭该视频'), findsNothing);
      expect(_state(tester).playerLayerActive, isFalse);
      await _pump(tester, page: AppPageIds.video);
      expect(_state(tester).playerLayerActive, isTrue);
      expect(_mini, findsNothing);
    });

    testWidgets('在设置页之上，点得到', (tester) async {
      final calls = _Calls();
      await _pump(tester, calls: calls);
      await tester.tap(find.byTooltip('设置  Ctrl ,'));
      await tester.pumpAndSettle();
      expect(find.textContaining('settings:'), findsOneWidget);
      expect(_mini, findsOneWidget);
      expect(tester.hitTestOnBinding(tester.getCenter(_mini)).path.any((e) => e.target is RenderObject && (e.target as RenderObject).debugCreator.toString().contains('MoMiniPlayerCircle')), isTrue,
          reason: '圆在设置页上面，点击落在圆上');
    });

    testWidgets('对话框盖在圆上面', (tester) async {
      await _pump(tester);
      showDialog<void>(context: tester.element(find.text('page:${AppPageIds.home}')), builder: (_) => const Dialog(child: SizedBox(width: 2000, height: 2000)));
      await tester.pumpAndSettle();
      final hits = tester.hitTestOnBinding(tester.getCenter(_mini)).path;
      expect(hits.any((e) => e.target is RenderObject && (e.target as RenderObject).debugCreator.toString().contains('MoMiniPlayerCircle')), isFalse);
    });
  });

  group('点、右键、拖', () {
    testWidgets('右键：菜单只有「关闭该视频」，点了关掉视频', (tester) async {
      final calls = _Calls();
      await _pump(tester, calls: calls);
      await tester.tap(_mini, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('关闭该视频'), findsOneWidget);
      expect(find.byType(PopupMenuItem<String>), findsOneWidget);
      await tester.tap(find.text('关闭该视频'));
      await tester.pumpAndSettle();
      expect(calls.closes, 1);
      expect(_state(tester).playerLayerActive, isFalse, reason: '右键不进播放层');
    });

    testWidgets('左键点：点下去那一刻播放层（视频那一页、顶栏）就完整地在最上面，圆形遮罩从圆放大约 280 毫秒，放完下面才切到播放层', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, calls: calls);
      final circle = tester.getRect(_mini);
      expect(find.text('page:${AppPageIds.video}'), findsNothing, reason: '平时播放层不显示');
      await tester.tap(_mini);
      await tester.pump();
      expect(calls.opens, 1);
      expect(_running(tester), isTrue);
      expect(find.text('page:${AppPageIds.video}'), findsOneWidget, reason: '视频那一页一开始就在');
      expect(find.byKey(const ValueKey('mo-player-back')), findsOneWidget, reason: '顶栏一开始就在，遮罩只是把它露出来');
      final reveal = tester.widget<MoMiniReveal>(_reveal);
      expect(reveal.leaving, isFalse);
      expect(reveal.circle, circle);
      expect(_mini, findsOneWidget, reason: '圆还在下面，展开的开头从它淡入');
      expect(tester.getRect(find.byKey(const ValueKey('mo-player-layer'))), const Rect.fromLTWH(0, 0, 1280, 800), reason: '播放层按整个窗口排，不缩放');
      await tester.pump(const Duration(milliseconds: 140));
      expect(_running(tester), isTrue);
      expect(controller.index, _indexOf(AppPageIds.home), reason: '下面还是原来的界面');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(_running(tester), isFalse);
      expect(controller.index, _indexOf(AppPageIds.video));
      expect(_state(tester).playerLayerActive, isTrue);
      expect(_mini, findsNothing);
      expect(calls.order, ['open', 'enter'], reason: '先让外框记下「保持暂停」，再进播放层');
    });

    testWidgets('遮罩的预热帧：没在过渡时按过渡的画法画（裁成圆、只切掉四个角），1 号帧带一点点淡出；不给就和平时一样不裁', (tester) async {
      Future<void> pumpReveal(int? warm) => tester.pumpWidget(Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 400,
                height: 300,
                child: MoMiniReveal(
                  circle: null,
                  leaving: true,
                  progress: const AlwaysStoppedAnimation<double>(0),
                  warm: warm,
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ));
      await pumpReveal(null);
      expect(tester.widget<ClipOval>(find.byType(ClipOval)).clipBehavior, Clip.none);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      await pumpReveal(0);
      expect(tester.widget<ClipOval>(find.byType(ClipOval)).clipBehavior, Clip.antiAlias);
      final clip = tester.widget<ClipOval>(find.byType(ClipOval)).clipper!.getClip(const Size(400, 300));
      expect(clip.width / 2, lessThan(250), reason: '圆切到四个角（半对角线 250）');
      expect(clip.width / 2, greaterThan(247));
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      await pumpReveal(1);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, closeTo(0.99, 0.001));
    });

    testWidgets('遮罩的样子：圆心一直在圆形小窗的圆心，半径从盖满窗口到小窗的半径；收起最后、展开开头那一段圆里淡出淡入', (tester) async {
      const size = Size(1280, 800);
      final circle = MoMiniPos.initial.rectIn(size, topInset: 40);
      final far = circle.center.distance; // 离左上角最远
      final start = MoMiniReveal.geometry(size, circle, leaving: true, t: 0);
      expect(start.center, circle.center);
      expect(start.radius, greaterThan(far), reason: '一开始盖满整个窗口');
      expect(start.opacity, 1);
      final end = MoMiniReveal.geometry(size, circle, leaving: true, t: 1);
      expect(end.radius, closeTo(_d / 2, 0.001));
      expect(end.opacity, 0, reason: '收完淡出，露出下面真的圆');
      expect(MoMiniReveal.geometry(size, circle, leaving: true, t: 0.7).opacity, 1);
      expect(MoMiniReveal.geometry(size, circle, leaving: true, t: 0.875).opacity, closeTo(0.5, 0.001));
      final open0 = MoMiniReveal.geometry(size, circle, leaving: false, t: 0);
      expect(open0.radius, closeTo(_d / 2, 0.001));
      expect(open0.opacity, 0, reason: '展开开头是下面的圆，播放层从它淡入');
      expect(MoMiniReveal.geometry(size, circle, leaving: false, t: 0.25).opacity, 1);
      expect(MoMiniReveal.geometry(size, circle, leaving: false, t: 1).radius, greaterThan(far));
      // 半径一路单调，不回弹。
      var last = double.infinity;
      for (var i = 0; i <= 20; i++) {
        final r = MoMiniReveal.geometry(size, circle, leaving: true, t: i / 20).radius;
        expect(r, lessThanOrEqualTo(last));
        last = r;
      }
    });

    testWidgets('平时（没在收起、展开）播放层外面不裁剪，只在过渡时裁成圆（缺陷「播放卡顿」）', (tester) async {
      await _pump(tester, page: AppPageIds.video);
      RenderClipOval clip() => tester.renderObject<RenderClipOval>(find.descendant(of: _reveal, matching: find.byType(ClipOval)).first);
      expect(clip().clipBehavior, Clip.none, reason: '平时不裁，视频每一帧不用多合成一遍');
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(clip().clipBehavior, Clip.antiAlias, reason: '收的时候裁成圆');
      await tester.pumpAndSettle();
    });

    testWidgets('返回：通知暂停、下面马上是摩多界面（圆也在），播放层的样子用圆形遮罩收到圆的位置，收完就是圆', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, page: AppPageIds.video, calls: calls);
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      expect(calls.leaves, 1, reason: '点下返回就暂停，不等换页面的那一帧（暂停的重建和换页面并进同一帧）');
      await tester.pump();
      expect(calls.leaves, 1, reason: '换页面那一帧之后不再通知第二次');
      expect(controller.index, _indexOf(AppPageIds.home), reason: '下面的页面马上换回来');
      expect(find.byKey(const ValueKey('mo-mini-transition')), findsOneWidget);
      final mid = tester.widget<MoMiniReveal>(_reveal);
      expect(mid.leaving, isTrue);
      expect(mid.circle, MoMiniPos.initial.rectIn(const Size(1280, 800), topInset: MoSize.layout.titlebarHeight));
      expect(_mini, findsOneWidget, reason: '真的圆在遮罩下面，收完淡出时露出来');
      expect(find.text('page:${AppPageIds.video}'), findsOneWidget, reason: '播放层原地还在，只是被圆裁着');
      await tester.pumpAndSettle();
      expect(calls.leaves, 1);
      expect(_running(tester), isFalse);
      expect(find.text('page:${AppPageIds.video}'), findsNothing);
      expect(_mini, findsOneWidget);
      // 再点圆回去。
      await tester.tap(_mini);
      await tester.pumpAndSettle();
      expect(_state(tester).playerLayerActive, isTrue);
    });

    testWidgets('系统关了动画效果：不放遮罩，直接切换', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, reduceMotion: true, calls: calls);
      await tester.tap(_mini);
      await tester.pump();
      expect(_running(tester), isFalse);
      expect(controller.index, _indexOf(AppPageIds.video));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pump();
      expect(_running(tester), isFalse);
      expect(_mini, findsOneWidget);
    });

    testWidgets('关闭视频（控制条、画面右键菜单）：照返回的遮罩收起，收完再关掉视频', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, page: AppPageIds.video, calls: calls);
      final scope = MoPlayerLayerScope.maybeOf(tester.element(find.text('page:${AppPageIds.video}')))!;
      scope.onCloseVideo!();
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(tester.widget<MoMiniReveal>(_reveal).leaving, isTrue);
      expect(calls.closes, 0, reason: '收的时候圆里还是原来的画面');
      await tester.pumpAndSettle();
      expect(_running(tester), isFalse);
      expect(calls.closes, 1);
    });

    testWidgets('按下一挪就拖（不用等），松手停在那里、记下；拖的时候不算点击；按下没挪、松手是点击', (tester) async {
      final calls = _Calls();
      await _pump(tester, calls: calls);
      final start = tester.getCenter(_mini);
      final g = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 16));
      await g.moveBy(const Offset(-400, -300));
      await tester.pump();
      await g.moveBy(const Offset(-100, -50));
      await tester.pump();
      expect(tester.getCenter(_mini), start + const Offset(-500, -350));
      await g.up();
      await tester.pumpAndSettle();
      expect(calls.opens, 0, reason: '拖动不算点击');
      expect(_state(tester).playerLayerActive, isFalse);
      final rect = tester.getRect(_mini);
      expect(rect.center, start + const Offset(-500, -350), reason: '不吸边');
      final saved = MoMiniPos.fromJson(jsonDecode((await SharedPreferences.getInstance()).getString(MoMiniPlayerPosition.prefsKey)!));
      expect(saved, MoMiniPos.fromRect(rect, const Size(1280, 800)));
      expect(saved!.corner, MoMiniCorner.topRight, reason: '圆心在窗口右上那一块');
      // 拖不出窗口。
      final g2 = await tester.startGesture(tester.getCenter(_mini), kind: PointerDeviceKind.mouse);
      await g2.moveBy(const Offset(-2000, -2000));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(_mini).topLeft, Offset(12, MoSize.layout.titlebarHeight + 12));
      // 挪一两个像素不算拖（拖动有阈值）：还是点击。
      final before = tester.getRect(_mini);
      final g3 = await tester.startGesture(tester.getCenter(_mini), kind: PointerDeviceKind.mouse);
      await g3.moveBy(const Offset(1, 0));
      await g3.up();
      await tester.pump();
      expect(calls.opens, 1);
      await tester.pumpAndSettle();
      expect(before.topLeft, Offset(12, MoSize.layout.titlebarHeight + 12));
      // 按住等很久不挪，松手也是点击（没有长按）。
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pumpAndSettle();
      final g4 = await tester.startGesture(tester.getCenter(_mini), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 800));
      await g4.up();
      await tester.pump();
      expect(calls.opens, 2);
      await tester.pumpAndSettle();
    });

    testWidgets('右键按住拖不动圆（只认左键）', (tester) async {
      await _pump(tester);
      final before = tester.getRect(_mini);
      final g = await tester.startGesture(tester.getCenter(_mini), kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
      await g.moveBy(const Offset(-300, -200));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(_mini), before);
    });

    testWidgets('窗口变小：圆挤回窗口里，离边至少 12', (tester) async {
      await _pump(tester);
      MoMiniPlayerPosition.instance.value = const MoMiniPos(MoMiniCorner.topLeft, 1250, 780);
      await tester.pumpAndSettle();
      expect(tester.getRect(_mini).bottomRight, const Offset(1280 - 12, 800 - 12));
      tester.view.physicalSize = const Size(900, 600);
      await tester.pumpAndSettle();
      expect(tester.getRect(_mini).bottomRight, const Offset(900 - 12, 600 - 12));
    });
  });

  group('没有视频时', () {
    testWidgets('点圆进空的播放层：「没有正在播放的视频」、打开文件（主按钮）、打开链接；左上角有返回；也是圆形遮罩', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, hasVideo: false, calls: calls);
      await tester.tap(_mini);
      await tester.pump();
      expect(_running(tester), isTrue);
      expect(find.text('没有正在播放的视频'), findsOneWidget, reason: '空状态一开始就在');
      expect(calls.opens, 0, reason: '没有视频，不用记「保持暂停」');
      expect(tester.widget<MoMiniReveal>(_reveal).leaving, isFalse);
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.video));
      expect(_state(tester).playerLayerActive, isTrue);
      expect(_state(tester).emptyPlayerOpen, isTrue);
      expect(find.text('没有正在播放的视频'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-player-back')), findsOneWidget);
      // 主按钮在左。
      final file = find.byKey(const ValueKey('mo-player-empty-open-file'));
      final link = find.byKey(const ValueKey('mo-player-empty-open-link'));
      expect(find.descendant(of: file, matching: find.text('打开文件')), findsOneWidget);
      expect(find.descendant(of: link, matching: find.text('打开链接')), findsOneWidget);
      expect(tester.getCenter(file).dx, lessThan(tester.getCenter(link).dx));
      await tester.tap(file);
      await tester.tap(link);
      expect(calls.openFiles, 1);
      expect(calls.openLinks, 1);
      // 返回：收起成圆，回到首页。
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pump();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(tester.widget<MoMiniReveal>(_reveal).leaving, isTrue);
      expect(find.text('没有正在播放的视频'), findsOneWidget, reason: '收的时候空状态原地还在');
      await tester.pumpAndSettle();
      expect(find.text('没有正在播放的视频'), findsNothing);
      expect(_state(tester).emptyPlayerOpen, isFalse);
      expect(_mini, findsOneWidget);
      expect(calls.leaves, 1, reason: '没有视频也通知外框：收起以后要停着（视频可能正在打开）');
    });

    testWidgets('空的播放层里 Esc 返回、Ctrl O 打开文件', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, hasVideo: false, calls: calls);
      await tester.tap(_mini);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(calls.openFiles, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.index, _indexOf(AppPageIds.home));
      expect(_state(tester).playerLayerActive, isFalse);
    });
  });

  group('播放规则不变', () {
    testWidgets('圆在的时候打开另一个视频（底座切到播放页）：照现在的规矩直接进播放层，不放遮罩，圆消失', (tester) async {
      final calls = _Calls();
      final controller = await _pump(tester, calls: calls);
      controller.index = _indexOf(AppPageIds.video);
      await tester.pump();
      expect(_running(tester), isFalse);
      await tester.pumpAndSettle();
      expect(_state(tester).playerLayerActive, isTrue);
      expect(_mini, findsNothing);
      expect(calls.opens, 0, reason: '不是从圆进来的，不要求保持暂停');
      expect(calls.enters, 1);
    });

    test('回到播放层要不要继续播：点圆回来的保持暂停；别的照旧（离开时摩多暂停的才继续，打开另一个视频时不继续）', () {
      bool resume({bool keepPaused = false, bool pausedByLeaving = true, String? opening}) => moShouldResumeOnEnter(
            pausedByLeaving: pausedByLeaving,
            keepPaused: keepPaused,
            leftPath: 'a.mkv',
            currentPath: 'a.mkv',
            openingPath: opening,
            hasVideo: true,
            status: PlayerStatus.paused,
          );
      expect(resume(keepPaused: true), isFalse);
      expect(resume(), isTrue, reason: '后退回到播放页（不是点圆）照旧继续');
      expect(resume(pausedByLeaving: false), isFalse);
      expect(resume(opening: 'b.mkv'), isFalse);
    });

    testWidgets('返回时照旧通知离开（暂停、记进度），只通知一次', (tester) async {
      final calls = _Calls();
      await _pump(tester, page: AppPageIds.video, calls: calls);
      await tester.tap(find.byKey(const ValueKey('mo-player-back')));
      await tester.pumpAndSettle();
      expect(calls.leaves, 1);
      expect(calls.closes, 0, reason: '返回不关视频');
    });
  });

  group('截图集出图的入口', () {
    testWidgets('默认位置、拖到别处（直接设位置）、悬停提示、右键菜单都能摆出来', (tester) async {
      await _pump(tester);
      expect(tester.getRect(_mini).bottomRight, const Offset(1280 - 24, 800 - 24));
      MoMiniPlayerPosition.instance.value = const MoMiniPos(MoMiniCorner.topRight, 120, 160);
      await tester.pumpAndSettle();
      expect(tester.getRect(_mini).topRight, const Offset(1280 - 120, 160));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(_mini));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('星屑邮局 第 8 集'), findsOneWidget);
      // 提示在圆下面，不压住圆。
      expect(tester.getRect(find.text('星屑邮局 第 8 集')).top, greaterThan(tester.getRect(_mini).bottom));
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(_mini, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-mini-player-close')), findsOneWidget);
    });
  });
}
