import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_frame_clock.dart';
import 'package:nipaplay/moduo/shell/mo_frame_probe.dart';

void main() {
  testWidgets('界面时钟：不需要逐帧时用定时器加一个空的合成泵；需要时换成逐帧，换的时候通知重新对齐', (tester) async {
    var needs = false;
    var switches = 0;
    final ticks = <Duration>[];
    final clock = MoUiClock((e) => ticks.add(e), needsFrames: () => needs, onSwitch: () => switches++);
    addTearDown(clock.dispose);

    clock.start();
    expect(clock.isActive, isTrue);
    expect(clock.perFrame, isFalse);
    expect(MoFrameClock.perFrame.value, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 1, reason: '不逐帧时只有合成泵（空的，不改状态）');
    await tester.pump(const Duration(milliseconds: 350));
    expect(ticks.length, 3, reason: '每 100 毫秒走一次');

    // 来了弹幕：下一次走的时候换成逐帧。
    needs = true;
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.perFrame, isTrue);
    expect(switches, 1);
    expect(MoFrameClock.perFrame.value, isTrue);
    expect(SchedulerBinding.instance.transientCallbackCount, 1);
    final before = ticks.length;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ticks.length, greaterThan(before), reason: '逐帧走');

    // 弹幕关了：换回定时器。
    needs = false;
    await tester.pump(const Duration(milliseconds: 16));
    expect(clock.perFrame, isFalse);
    expect(switches, 2);
    expect(SchedulerBinding.instance.transientCallbackCount, 1, reason: '换回定时器，合成泵接着跑');

    clock.stop();
    final stopped = ticks.length;
    await tester.pump(const Duration(milliseconds: 500));
    expect(ticks.length, stopped, reason: '停了就不走');
    expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: '停了（暂停）连合成泵也停');
    expect(clock.isActive, isFalse);
  });

  testWidgets('拖了进度：refresh 马上换成逐帧，不等下一次 100 毫秒的走时', (tester) async {
    var needs = false;
    var switches = 0;
    final clock = MoUiClock((_) {}, needsFrames: () => needs, onSwitch: () => switches++);
    addTearDown(clock.dispose);
    clock.start();
    expect(clock.perFrame, isFalse);
    needs = true; // seekTo 设了拖进度目标
    clock.refresh();
    expect(clock.perFrame, isTrue, reason: '保护要在播放位置刚追上目标的那一下对齐');
    expect(switches, 1);
    // 暂停时（停着）refresh 什么都不做；恢复时 start 直接按现在的需要开逐帧。
    clock.stop();
    clock.refresh();
    needs = true;
    clock.start();
    expect(clock.perFrame, isTrue);
    clock.stop();
  });

  test('拖进度保护的保底：同一个目标挂满 1.5 秒才该强制对齐，换了目标重新计时，没有目标不算', () {
    final guard = MoSeekGuard();
    expect(guard.expired(null, 0), isFalse);
    expect(guard.expired(98, 1000), isFalse);
    expect(guard.expired(98, 2400), isFalse);
    expect(guard.expired(5000, 2450), isFalse, reason: '又拖了一次：从这次算');
    expect(guard.expired(5000, 3900), isFalse);
    expect(guard.expired(5000, 3950), isTrue);
    expect(guard.expired(5000, 4000), isFalse, reason: '触发一次就清掉');
    expect(guard.expired(null, 9000), isFalse);
  });

  test('换倍速后追平：每次走时少走这段增量的 15%，不超过领先量；1.5 倍速领先 165 毫秒约 0.7 秒追平', () {
    expect(moRateCatchUpShift(leadMs: 165, dtUs: 4167, rate: 1.5), closeTo(0.94, 0.01));
    expect(moRateCatchUpShift(leadMs: 0.5, dtUs: 4167, rate: 1.5), 0.5, reason: '不超过领先量（不倒退）');
    var lead = 165.0;
    var t = 0;
    while (lead > 5 && t < 4000000) {
      lead -= moRateCatchUpShift(leadMs: lead, dtUs: 4167, rate: 1.5);
      t += 4167;
    }
    expect(t / 1000, lessThan(1000), reason: '一秒内收敛');
  });

  test('跳转计时：方向键的关键帧跳转在日志里标出来，点进度条的精确跳转不标', () {
    MoFrameProbe.enabled = true;
    addTearDown(() => MoFrameProbe.enabled = false);
    MoSeekTimeline.begin(10000, 15000, fast: true);
    MoSeekTimeline.reached(15040);
    expect(MoSeekTimeline.lastLine, contains('（5.0s，关键帧）'));
    MoSeekTimeline.begin(10000, 30000);
    MoSeekTimeline.reached(30010);
    expect(MoSeekTimeline.lastLine, contains('（20.0s）'));
  });
}
