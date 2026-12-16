import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:nipaplay/moduo/player/mo_playback_stats.dart';

/// 一段动画期间每一帧的耗时（Flutter 引擎报上来的帧耗时：构建在 UI 线程、光栅在光栅线程）。圆形小窗收起、展开时各
/// 记一行日志，用来看卡不卡（要有数字）。
///
/// 引擎是攒一批才报的（release 里大约一秒一次），所以 [stop] 之后再等一会儿才把这一段的帧凑齐、写日志。
class MoFrameProbe {
  MoFrameProbe._(this.label);

  /// 开始记：从下一帧（点下去、按下返回以后的第一帧）算起。[label] 写进日志。[clickMicros] 是点下去的时刻
  /// （`Timeline.now`，[MoBackTimeline.beganMicros]），有的话日志里多两项：点下去到第一帧画完、到遮罩第一次动的那一帧画完。
  static MoFrameProbe start(String label, {int? clickMicros}) {
    final probe = MoFrameProbe._(label).._clickMicros = clickMicros;
    if (!enabled) return probe.._done = true;
    final binding = SchedulerBinding.instance;
    binding.addTimingsCallback(probe._onTimings);
    // 帧回调拿到的「系统帧时间」就是这一帧的 vsync 开始时刻，和帧耗时里的时间戳是同一个时钟。
    binding.scheduleFrameCallback((_) => probe._startMicros ??= binding.currentSystemFrameTimeStamp.inMicroseconds);
    binding.scheduleFrame();
    return probe;
  }

  final String label;
  int? _startMicros;
  int? _endMicros;
  int? _clickMicros;
  int? _firstMoveMicros;
  final List<FrameTiming> _frames = [];
  bool _done = false;

  /// 界面测试里不记（等引擎报帧耗时的定时器会让测试报「还有定时器没走完」）。
  static bool enabled = !Platform.environment.containsKey('FLUTTER_TEST');

  /// 测试用：最后一次写的那一行。
  @visibleForTesting
  static String? lastLine;

  void _onTimings(List<FrameTiming> timings) {
    if (_done) return;
    _frames.addAll(timings);
  }

  /// 动画第一次往前走的那一帧里调（记下这一帧的 vsync 开始时刻）。
  void markFirstMove() {
    if (_done || _firstMoveMicros != null) return;
    _firstMoveMicros = SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
  }

  /// 动画结束：再等 [settle] 让引擎把这一段的帧报上来，然后写一行日志、不再记。
  void stop({Duration settle = const Duration(milliseconds: 1500), Duration tail = const Duration(milliseconds: 100)}) {
    if (_endMicros != null || _done) return;
    // 在动画最后一帧里调：这一帧的 vsync 开始时刻，再往后带 [tail]（动画放完紧接着的那一两帧，比如展开放完才切到
    // 播放层的那一帧，也算进去）。
    _endMicros = SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds + tail.inMicroseconds;
    Timer(settle, _finish);
  }

  void _finish() {
    if (_done) return;
    _done = true;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    final start = _startMicros, end = _endMicros;
    final line = start == null || end == null
        ? '[MoFrameProbe] $label：没有记到开始和结束'
        : summarize(label, _frames,
            startMicros: start,
            endMicros: end,
            periodMs: MoPlaybackStats.periodMs,
            clickMicros: _clickMicros,
            firstMoveMicros: _firstMoveMicros);
    lastLine = line;
    debugPrint(line);
    MoPlaybackStats.log(line);
  }

  /// 挑出这一段里的帧（帧的 vsync 开始在 [startMicros] 和 [endMicros] 之间，引擎的时钟），写成一行。
  ///
  /// 「帧耗时」取构建和光栅里长的那个（两个线程并行，哪个超过一帧的时间都会掉帧）。
  @visibleForTesting
  static String summarize(String label, List<FrameTiming> all,
      {required int startMicros, required int endMicros, double? periodMs, int? clickMicros, int? firstMoveMicros}) {
    int at(FrameTiming f) => f.timestampInMicroseconds(FramePhase.vsyncStart);
    final frames = [for (final f in all) if (at(f) >= startMicros && at(f) <= endMicros) f]..sort((a, b) => at(a).compareTo(at(b)));
    if (frames.isEmpty) return '[MoFrameProbe] $label：没有收到这一段的帧耗时（共收到 ${all.length} 帧）';
    final span = endMicros - startMicros;
    double ms(Duration d) => d.inMicroseconds / 1000;
    final costs = [for (final f in frames) math.max(ms(f.buildDuration), ms(f.rasterDuration))];
    final over16 = costs.where((c) => c > 16.7).length;
    final over33 = costs.where((c) => c > 33.4).length;
    var worst = 0;
    for (var i = 1; i < costs.length; i++) {
      if (costs[i] > costs[worst]) worst = i;
    }
    // 相邻两帧的间隔：超过两帧的时间说明中间掉了帧。
    var gaps = 0;
    var maxGap = 0.0;
    for (var i = 1; i < frames.length; i++) {
      final g = (at(frames[i]) - at(frames[i - 1])) / 1000;
      if (g > 33.4) gaps++;
      maxGap = math.max(maxGap, g);
    }
    final w = frames[worst];
    // 按这块屏的刷新周期算（240Hz 是 4.2 毫秒）：超过一个周期的帧、相邻两帧隔了两个周期以上的地方。
    var periodPart = '';
    if (periodMs != null) {
      final overP = costs.where((c) => c > periodMs).length;
      var gapsP = 0;
      for (var i = 1; i < frames.length; i++) {
        if ((at(frames[i]) - at(frames[i - 1])) / 1000 > periodMs * 1.5) gapsP++;
      }
      periodPart = '刷新周期 ${periodMs.toStringAsFixed(1)} 毫秒：超过一个周期 $overP 帧、隔了两个周期以上 $gapsP 处；';
    }
    var clickPart = '';
    if (clickMicros != null) {
      int done(FrameTiming f) => f.timestampInMicroseconds(FramePhase.rasterFinish);
      final first = (done(frames.first) - clickMicros) / 1000;
      clickPart = '点下去到第一帧画完 ${first.toStringAsFixed(1)} 毫秒';
      final moved = firstMoveMicros == null ? null : frames.where((f) => at(f) == firstMoveMicros).firstOrNull;
      if (moved != null) {
        clickPart += '、到遮罩第一次动的那一帧画完 ${((done(moved) - clickMicros) / 1000).toStringAsFixed(1)} 毫秒';
      }
      // 前几帧各阶段相对点下去的时刻（毫秒）：vsync、构建开始、构建完、光栅开始、光栅完。看第一帧是在构建前、构建和光栅
      // 之间（光栅线程忙别的），还是光栅本身慢。
      String rel(FrameTiming f, FramePhase p) => ((f.timestampInMicroseconds(p) - clickMicros) / 1000).toStringAsFixed(1);
      final head = [
        for (final f in frames.take(4))
          '${rel(f, FramePhase.vsyncStart)}/${rel(f, FramePhase.buildStart)}/${rel(f, FramePhase.buildFinish)}/'
              '${rel(f, FramePhase.rasterStart)}/${rel(f, FramePhase.rasterFinish)}',
      ].join(' ');
      // 点下去之前 40 毫秒内开始的帧（光栅线程在点下去时是不是还压着前面的帧）。
      final before = [
        for (final f in (List<FrameTiming>.of(all)..sort((a, b) => at(a).compareTo(at(b)))))
          if (at(f) < startMicros && at(f) >= clickMicros - 40000)
            '${rel(f, FramePhase.vsyncStart)}/${rel(f, FramePhase.buildFinish)}/${rel(f, FramePhase.rasterStart)}/${rel(f, FramePhase.rasterFinish)}',
      ].join(' ');
      clickPart += '；前几帧 vsync/构建开始/构建完/光栅开始/光栅完：$head；点下去前的帧 vsync/构建完/光栅开始/光栅完：${before.isEmpty ? '没有' : before}；';
    }
    final list = [for (final f in frames) '${ms(f.buildDuration).toStringAsFixed(1)}/${ms(f.rasterDuration).toStringAsFixed(1)}'].join(' ');
    return '[MoFrameProbe] $label：$clickPart${(span / 1000).round()} 毫秒里 ${frames.length} 帧，$periodPart'
        '超过 16.7 毫秒 $over16 帧、超过 33 毫秒 $over33 帧，'
        '最长一帧 ${costs[worst].toStringAsFixed(1)} 毫秒（第 ${worst + 1} 帧，构建 ${ms(w.buildDuration).toStringAsFixed(1)}、光栅 ${ms(w.rasterDuration).toStringAsFixed(1)}），'
        '间隔超过两帧 $gaps 处、最长间隔 ${maxGap.toStringAsFixed(1)} 毫秒；每帧 构建/光栅：$list';
  }
}

/// 跳转（点进度条、快进快退）：从按下去到播放位置到达新位置用了多久（播放统计开着时写进诊断日志）；
/// 同时记这一段的逐帧耗时（[MoFrameProbe]，「跳转」那一行）。
abstract final class MoSeekTimeline {
  static Stopwatch? _sw;
  static double _from = 0;
  static double _target = 0;
  static bool _fast = false;
  static MoFrameProbe? _probe;
  static Timer? _stopTimer;

  /// 测试用：最后一次写的那一行。
  @visibleForTesting
  static String? lastLine;

  /// [fast]：关键帧跳转（方向键）。
  static void begin(double fromMs, double targetMs, {bool fast = false}) {
    if (!MoFrameProbe.enabled) return;
    _sw = Stopwatch()..start();
    _from = fromMs;
    _target = targetMs;
    _fast = fast;
    _stopTimer?.cancel();
    _probe?.stop(tail: Duration.zero);
    final probe = _probe = MoFrameProbe.start('跳转', clickMicros: Timeline.now);
    _stopTimer = Timer(const Duration(milliseconds: 600), () => probe.stop(tail: Duration.zero));
  }

  /// 播放位置到了新位置（拖进度的保护解除时）。[forced] 是保底超时对齐的。
  static void reached(int playerMs, {bool forced = false}) {
    final sw = _sw;
    if (sw == null) return;
    _sw = null;
    final line = '[MoSeek] 从 ${(_from / 1000).toStringAsFixed(1)}s 跳到 ${(_target / 1000).toStringAsFixed(1)}s'
        '（${((_target - _from) / 1000).toStringAsFixed(1)}s${_fast ? '，关键帧' : ''}），${forced ? '保底超时对齐' : '播放位置到新位置'}用了 ${sw.elapsedMilliseconds} 毫秒'
        '（到时播放位置 ${(playerMs / 1000).toStringAsFixed(2)}s）';
    lastLine = line;
    debugPrint(line);
    MoPlaybackStats.log(line);
  }
}

/// 从点下返回到遮罩动画第一帧之间的几个时刻（「收起慢半拍」要有毫秒数）。[begin] 开始计时，
/// [mark] 记一笔，[end] 写一行日志。没在计时时 [mark] 什么都不做。
abstract final class MoBackTimeline {
  static Stopwatch? _sw;
  static final List<String> _marks = [];

  static bool get running => _sw != null;

  /// 最近一次 [begin] 的时刻（`Timeline.now`，和引擎报的帧时间戳是同一个钟）。
  static int? beganMicros;

  static void begin(String label) {
    if (!MoFrameProbe.enabled) return;
    beganMicros = Timeline.now;
    _marks
      ..clear()
      ..add(label);
    _sw = Stopwatch()..start();
  }

  static void mark(String what) {
    final sw = _sw;
    if (sw == null) return;
    _marks.add('$what +${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)}ms');
  }

  static void end(String what) {
    if (_sw == null) return;
    mark(what);
    final line = '[MoBackTimeline] ${_marks.join('，')}';
    debugPrint(line);
    MoPlaybackStats.log(line);
    _sw = null;
  }
}
