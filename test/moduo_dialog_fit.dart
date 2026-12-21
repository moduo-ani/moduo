import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 查弹窗在矮窗口里点不点得中用的几个窗口（能用的大小）：最小窗口，外框 1080×710 和 1280×800。
const moFitSizes = <Size>[Size(960, 600), Size(1064, 702), Size(1264, 792)];

/// 这些测试都要按 Windows 跑：弹窗自己的那条路由（`showInViewDialog`）只有桌面上才走。
final moFitVariant = TargetPlatformVariant.only(TargetPlatform.windows);

/// 一个空页面，底下照外框的样子给播放小球让出一块。弹窗从 [onContext] 给的地方打开。
Future<void> moPumpFitPage(WidgetTester t, Size window, ValueChanged<BuildContext> onContext, {Widget Function(Widget app)? wrap}) async {
  expect(defaultTargetPlatform, TargetPlatform.windows, reason: '测试要带 moFitVariant');
  t.view.physicalSize = window;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = MaterialApp(
    key: UniqueKey(),
    theme: AppTheme.darkTheme(),
    home: Scaffold(
      body: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: EdgeInsets.only(bottom: moMiniBallBottomInset(MoMiniPos.initial))),
          child: Builder(builder: (context) {
            onContext(context);
            return const SizedBox.expand();
          }),
        ),
      ),
    ),
  );
  await t.pumpWidget(wrap?.call(app) ?? app);
}

/// 最上面的那个弹窗：下面一排每个键都在窗口里，而且在键的正中点下去点中的就是它，不是弹窗外面。返回各个键的位置。
Map<String, Rect> moExpectDialogFits(WidgetTester t) {
  final frame = find.byType(MoDialogFrame).last;
  final window = Offset.zero & t.view.physicalSize;
  final out = <String, Rect>{};
  for (final a in t.widget<MoDialogFrame>(frame).actions) {
    final inAction = find.descendant(of: frame, matching: find.byWidget(a));
    for (final e in find.descendant(of: inAction, matching: find.byType(MoButton), matchRoot: true).evaluate()) {
      final label = (e.widget as MoButton).label;
      final box = e.renderObject! as RenderBox;
      final r = box.localToGlobal(Offset.zero) & box.size;
      final size = '${window.width.round()}×${window.height.round()}';
      expect(window.contains(r.topLeft) && window.contains(r.bottomRight), isTrue, reason: '「$label」画到窗口外面了：$r，窗口 $size');
      expect(t.hitTestOnBinding(r.center).path.any((x) => x.target == box), isTrue, reason: '「$label」点不中：$r，窗口 $size');
      out[label] = r;
    }
  }
  expect(out, isNotEmpty);
  return out;
}

/// 三种窗口下各打开一次，查一遍，再点一下 [cancel]，弹窗要关掉。[prepare] 在打开以后做点什么（展开、填字）。
Future<void> moCheckDialogFits(
  WidgetTester t,
  void Function(BuildContext context) open, {
  String cancel = '取消',
  Future<void> Function()? prepare,
  Widget Function(Widget app)? wrap,
}) async {
  for (final size in moFitSizes) {
    late BuildContext ctx;
    await moPumpFitPage(t, size, (c) => ctx = c, wrap: wrap);
    open(ctx);
    await t.pumpAndSettle();
    await prepare?.call();
    final at = moExpectDialogFits(t);
    await t.tapAt(at[cancel]!.center);
    await t.pumpAndSettle();
    expect(find.byType(MoDialogFrame), findsNothing, reason: '点了「$cancel」没关，窗口 $size');
  }
}
