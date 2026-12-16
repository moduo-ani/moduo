import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

import 'mo_native_video.dart';

/// 一段时间里摩多自己画的帧有多慢（比如收起以后「继续观看」换成新的一帧时拖小球卡一下）：收集这段时间的
/// FrameTiming，结束时往输入诊断记录（logs\input-diag.log）写一行：几帧、最慢的构建和光栅各多少毫秒、超过一个刷新周期
/// 的有几帧。只记数字。
abstract final class MoFrameWatch {
  static void watch(String label, Duration span) {
    final timings = <ui.FrameTiming>[];
    void collect(List<ui.FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);
    Timer(span, () {
      SchedulerBinding.instance.removeTimingsCallback(collect);
      final displays = ui.PlatformDispatcher.instance.displays;
      final hz = displays.isEmpty ? 60.0 : displays.first.refreshRate;
      final period = 1000.0 / (hz > 0 ? hz : 60.0);
      var worstBuild = 0.0, worstRaster = 0.0, worstTotal = 0.0, over = 0;
      for (final t in timings) {
        final build = t.buildDuration.inMicroseconds / 1000.0;
        final raster = t.rasterDuration.inMicroseconds / 1000.0;
        final total = t.totalSpan.inMicroseconds / 1000.0;
        if (build > worstBuild) worstBuild = build;
        if (raster > worstRaster) worstRaster = raster;
        if (total > worstTotal) worstTotal = total;
        if (total > period) over++;
      }
      MoNativeVideo.diag('frames $label (${span.inMilliseconds} ms, ${hz.round()} Hz): ${timings.length} frames, '
          'worst build ${worstBuild.toStringAsFixed(1)} ms, worst raster ${worstRaster.toStringAsFixed(1)} ms, '
          'worst total ${worstTotal.toStringAsFixed(1)} ms, over one refresh (${period.toStringAsFixed(1)} ms): $over');
    });
  }
}
