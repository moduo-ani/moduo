import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_frame_clock.dart';

/// 原生视频（mpv 自己的输出）下界面时钟的两个开关（第二步）。
void main() {
  tearDown(() {
    MoUiClock.quiet = null;
    MoUiClock.nativeOutput = null;
  });

  testWidgets('原生视频：不开合成泵（视频不经过 Flutter，泵只会让 Flutter 每个刷新周期出一帧）', (tester) async {
    MoUiClock.nativeOutput = () => true;
    final ticks = <Duration>[];
    final clock = MoUiClock((e) => ticks.add(e), needsFrames: () => false);
    addTearDown(clock.dispose);
    clock.start();
    expect(clock.perFrame, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: '没有每帧回调：Flutter 不用出帧');
    await tester.pump(const Duration(milliseconds: 350));
    expect(ticks.length, 3, reason: '定时器照常每 100 毫秒走一次');
    clock.stop();
  });

  testWidgets('原生视频安静（控制条藏着、没东西逐帧动）：定时器改成一秒一次；不安静了马上换回 100 毫秒，换的时候通知重新对齐', (tester) async {
    MoUiClock.nativeOutput = () => true;
    var quiet = true;
    var needs = false;
    var switches = 0;
    MoUiClock.quiet = () => quiet;
    final ticks = <Duration>[];
    final clock = MoUiClock((e) => ticks.add(e), needsFrames: () => needs, onSwitch: () => switches++);
    addTearDown(clock.dispose);
    clock.start();
    expect(MoUiClock.anyQuiet, isTrue);
    await tester.pump(const Duration(milliseconds: 2100));
    expect(ticks.length, 2, reason: '安静时一秒一次');

    // 控制条出来：MoNativeVideo 调 refreshAll，马上换回 100 毫秒（不等下一秒）。
    quiet = false;
    MoUiClock.refreshAll();
    expect(MoUiClock.anyQuiet, isFalse);
    expect(switches, 1);
    final before = ticks.length;
    await tester.pump(const Duration(milliseconds: 350));
    expect(ticks.length - before, 3);

    // 有弹幕要逐帧时不算安静，即使控制条藏着。
    quiet = true;
    needs = true;
    MoUiClock.refreshAll();
    expect(clock.perFrame, isTrue);
    expect(MoUiClock.anyQuiet, isFalse);
    clock.stop();
  });

  testWidgets('纹理模式（没有这两个开关）：和原来一样，定时器加合成泵', (tester) async {
    final clock = MoUiClock((_) {}, needsFrames: () => false);
    addTearDown(clock.dispose);
    clock.start();
    expect(SchedulerBinding.instance.transientCallbackCount, 1, reason: '合成泵');
    expect(MoUiClock.anyQuiet, isFalse);
    clock.stop();
  });
}
