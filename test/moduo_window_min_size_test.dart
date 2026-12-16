import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/window/mo_window_min_size.dart';
import 'package:nipaplay/utils/ui_scale_policy.dart';

/// 最小窗口跟着界面缩放变：最小尺寸 = 960×600 × 缩放，换档时窗口太小就撑大，
/// 屏幕工作区放不下时贴到工作区、不撑出屏幕。
void main() {
  const work = Rect.fromLTWH(0, 0, 2560, 1400);

  test('每一档的最小尺寸除以缩放都不小于 100% 时的 960×600', () {
    expect(MoWindowMinSize.baseMinimum, const Size(960, 600));
    for (final s in UiScalePolicy.desktopLevels) {
      final plan = moPlanMinWindowSize(scale: s, window: const Rect.fromLTWH(0, 0, 1280, 800), workArea: work);
      expect(plan.minimum.width / s, closeTo(960, 1e-9), reason: '$s');
      expect(plan.minimum.height / s, closeTo(600, 1e-9), reason: '$s');
      expect(plan.fits, isTrue);
    }
    expect(moPlanMinWindowSize(scale: 1.5, window: Rect.zero, workArea: null).minimum, const Size(1440, 900));
  });

  test('按能用的区域算：最小值加上看不见的边框，客户区正好 960 × 600 × 缩放', () {
    expect(moMeasureWindowFrame(const Size(960, 600), const Size(944, 592)), const Size(16, 8));
    expect(moMeasureWindowFrame(const Size(960, 600), const Size(1000, 600)), isNull);
    expect(moMeasureWindowFrame(const Size(960, 600), const Size(900, 500)), isNull);
    const frame = Size(16, 8);
    final p1 = moPlanMinWindowSize(scale: 1.0, window: const Rect.fromLTWH(0, 0, 960, 600), workArea: work, frame: frame);
    expect(p1.minimum, const Size(976, 608));
    expect(p1.resizeTo, const Rect.fromLTWH(0, 0, 976, 608), reason: '以前按外框设的 960 × 600 撑到客户区够 960 × 600');
    final p15 = moPlanMinWindowSize(scale: 1.5, window: const Rect.fromLTWH(0, 0, 2000, 1000), workArea: work, frame: frame);
    expect(p15.minimum, const Size(1456, 908));
    expect(MoWindowMinSize.defaultFrame, const Size(16, 8));
  });

  test('存着的窗口比最小值小（以前的 600×400 时代存的）：启动时撑到最小值，不报错', () {
    final plan = moPlanMinWindowSize(scale: 1.0, window: const Rect.fromLTWH(100, 100, 800, 500), workArea: work);
    expect(plan.resizeTo, const Rect.fromLTWH(100, 100, 960, 600));
    expect(plan.fits, isTrue);
  });

  test('窗口够大不动；比新的最小值小就撑大，左上角不动', () {
    final big = moPlanMinWindowSize(scale: 1.5, window: const Rect.fromLTWH(100, 100, 1600, 1000), workArea: work);
    expect(big.resizeTo, isNull);
    final small = moPlanMinWindowSize(scale: 1.5, window: const Rect.fromLTWH(100, 100, 600, 400), workArea: work);
    expect(small.resizeTo, const Rect.fromLTWH(100, 100, 1440, 900));
    // 只差一边也撑
    final narrow = moPlanMinWindowSize(scale: 1.25, window: const Rect.fromLTWH(0, 0, 1300, 700), workArea: work);
    expect(narrow.resizeTo, const Rect.fromLTWH(0, 0, 1300, 750));
  });

  test('撑大后会超出工作区就往回挪，不撑出屏幕', () {
    final plan = moPlanMinWindowSize(scale: 1.5, window: const Rect.fromLTWH(2200, 1100, 600, 400), workArea: work);
    expect(plan.resizeTo, const Rect.fromLTWH(1120, 500, 1440, 900));
    // 副屏在左边、坐标是负的
    const left = Rect.fromLTWH(-1080, -185, 1080, 1880);
    final p2 = moPlanMinWindowSize(scale: 1.0, window: const Rect.fromLTWH(-500, 100, 600, 400), workArea: left);
    expect(p2.resizeTo, const Rect.fromLTWH(-960, 100, 960, 600));
  });

  test('工作区放不下这一档：最小值贴到工作区大小，窗口铺满工作区，fits 是 false', () {
    const tiny = Rect.fromLTWH(0, 0, 1280, 560); // 比如 1280×720 的屏、125% 系统缩放、任务栏占一条
    final plan = moPlanMinWindowSize(scale: 1.5, window: const Rect.fromLTWH(200, 100, 700, 450), workArea: tiny);
    expect(plan.fits, isFalse);
    expect(plan.minimum, const Size(1280, 560));
    expect(plan.resizeTo, const Rect.fromLTWH(0, 0, 1280, 560));
    expect(moPlanMinWindowSize(scale: 1.0, window: const Rect.fromLTWH(0, 0, 960, 600), workArea: const Rect.fromLTWH(0, 0, 1280, 680)).fits, isTrue);
  });

  test('最大化或全屏时只设最小尺寸，不改窗口', () {
    final plan = moPlanMinWindowSize(
        scale: 1.5, window: const Rect.fromLTWH(0, 0, 600, 400), workArea: work, canResize: false);
    expect(plan.minimum, const Size(1440, 900));
    expect(plan.resizeTo, isNull);
  });

  test('窗口所在的工作区取重叠最多的那块屏幕', () {
    const a = Rect.fromLTWH(0, 0, 2560, 1400);
    const b = Rect.fromLTWH(-1080, -185, 1080, 1880);
    expect(moWorkAreaFor(const Rect.fromLTWH(-900, 0, 800, 600), [a, b]), b);
    expect(moWorkAreaFor(const Rect.fromLTWH(-100, 0, 800, 600), [a, b]), a);
    expect(moWorkAreaFor(const Rect.fromLTWH(9000, 0, 10, 10), [a, b]), a);
    expect(moWorkAreaFor(const Rect.fromLTWH(0, 0, 10, 10), const []), isNull);
  });

  test('没准备好之前 apply 只记下来，不碰窗口', () async {
    await MoWindowMinSize.instance.apply(1.5); // 测试里没有 attach，不会调 window_manager
    expect(MoWindowMinSize.instance.fits.value, isTrue);
  });

  testWidgets('MoWindowMinSizeSync：启动时报一次，缩放变了再报，没变不报', (tester) async {
    final seen = <double>[];
    Widget app(double s) => MoWindowMinSizeSync(scale: s, onScale: seen.add, child: const SizedBox());
    await tester.pumpWidget(app(1.0));
    await tester.pumpWidget(app(1.0));
    await tester.pumpWidget(app(1.25));
    expect(seen, [1.0, 1.25]);
  });
}
