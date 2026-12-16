import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_splash.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

// 启动屏（方案 A）。
void main() {
  setUp(MoSplashGate.debugReset);
  tearDown(MoSplashGate.debugReset);

  // 外面故意给 Flutter 默认的浅色主题：主题还没读出来时的那一段就是这样。
  Widget app(Widget home, {bool disableAnimations = false}) => MaterialApp(
        theme: ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: disableAnimations ? MediaQuery(data: const MediaQueryData(disableAnimations: true), child: home) : home,
      );

  MoSplash splash({Brightness brightness = Brightness.dark, Key? key, VoidCallback? onClose, VoidCallback? onMinimize}) => MoSplash(
        key: key,
        brightness: brightness,
        onMinimize: onMinimize ?? () {},
        onMaximizeRestore: () {},
        onClose: onClose ?? () {},
        onStartDrag: () {},
      );

  final bar = find.byKey(const ValueKey('mo-splash-bar'));
  final name = find.text(MoSplashText.name);

  testWidgets('第一帧就有窗口按钮，能关、能最小化', (t) async {
    var closed = 0;
    var minimized = 0;
    await t.pumpWidget(app(splash(onClose: () => closed++, onMinimize: () => minimized++)));
    expect(find.byType(MoWindowButtons), findsOneWidget);
    expect(name, findsOneWidget);
    expect(find.byKey(const ValueKey('mo-splash-mark')), findsOneWidget);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.tap(find.byIcon(Icons.remove_rounded));
    expect(closed, 1);
    expect(minimized, 1);
    // 不写版本号。
    expect(find.textContaining(RegExp(r'v?\d+\.\d+')), findsNothing);
  });

  testWidgets('超过 1 秒才出细条，出来时品牌标和名字不挪', (t) async {
    await t.pumpWidget(app(splash()));
    final before = t.getCenter(name);
    expect(bar, findsNothing);
    await t.pump(const Duration(milliseconds: 999));
    expect(bar, findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    expect(bar, findsOneWidget);
    expect(t.getSize(bar), const Size(96, 2));
    expect(t.getCenter(name), before);
    // 细条在名字下面 24（稿子：间距 16 加 8）。
    expect(t.getTopLeft(bar).dy - t.getBottomLeft(name).dy, 24);
    await t.pump(const Duration(milliseconds: 300));
  });

  testWidgets('主题读出来以后换一份启动屏，1 秒照原来的算，不重新数', (t) async {
    await t.pumpWidget(app(splash(key: const ValueKey('boot'))));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpWidget(app(splash(key: const ValueKey('overlay'))));
    expect(bar, findsNothing);
    await t.pump(const Duration(milliseconds: 400));
    expect(bar, findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
  });

  testWidgets('不到 1 秒进了主界面：什么都不出，计时停掉', (t) async {
    await t.pumpWidget(app(splash()));
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpWidget(app(const SizedBox.shrink()));
    await t.pump(const Duration(seconds: 2));
    expect(MoSplashGate.slow.value, isFalse);
  });

  for (final b in Brightness.values) {
    testWidgets('跟着主题，不闪白：${b.name}', (t) async {
      final c = MoColors.of(b);
      await t.pumpWidget(app(splash(brightness: b)));
      final m = t.widget<Material>(find.byKey(const ValueKey('mo-splash')));
      expect(m.color, c.surfaceFrame);
      expect(t.widget<Text>(name).style?.color, c.textPrimary);
      if (b == Brightness.dark) expect(m.color, isNot(Colors.white));
    });
  }

  testWidgets('开机自动启动：不显示启动屏，只留外框和窗口按钮', (t) async {
    MoSplashGate.configure(const ['--autostart']);
    expect(MoSplashGate.skip, isTrue);
    await t.pumpWidget(app(splash()));
    expect(name, findsNothing);
    expect(find.byKey(const ValueKey('mo-splash-mark')), findsNothing);
    expect(find.byType(MoWindowButtons), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(bar, findsNothing);
    expect(MoSplashGate.slow.value, isFalse);
  });

  test('平常启动要启动屏', () {
    MoSplashGate.configure(const []);
    expect(MoSplashGate.skip, isFalse);
  });

  testWidgets('系统关了动画：细条那一段停在正中', (t) async {
    await t.pumpWidget(app(splash(), disableAnimations: true));
    await t.pump(const Duration(seconds: 1));
    expect(bar, findsOneWidget);
    final seg = find.descendant(of: bar, matching: find.byType(DecoratedBox));
    final x0 = t.getTopLeft(seg).dx;
    await t.pump(const Duration(milliseconds: 450));
    expect(t.getTopLeft(seg).dx, x0);
    expect(t.getCenter(seg).dx, closeTo(t.getCenter(bar).dx, 0.01));
  });
}
