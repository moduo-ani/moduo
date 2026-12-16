import 'dart:io';

import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 冷启动计时：环境变量 `MODUO_STARTUP_TRACE=1` 时，把启动路上各个点的时刻（本机时间，
/// 微秒）写进 `Moduo.exe` 旁边的 `logs\startup-trace.log`，前 20 秒里每一帧的构建、光栅耗时也写进去。量的脚本拿进程
/// 创建的时刻减。没开时什么都不做（一次读环境变量）。
abstract final class MoStartupTrace {
  static final bool enabled = !kIsWeb && (Platform.environment['MODUO_STARTUP_TRACE'] == '1' || allFrames);

  /// `MODUO_FRAME_TRACE=1`：不止前 20 秒，一直记每一帧（量后台任务对切页的影响）。
  static final bool allFrames = !kIsWeb && Platform.environment['MODUO_FRAME_TRACE'] == '1';
  static final List<String> _pending = [];
  static File? _file;
  static bool _framesOn = false;
  static final Set<String> _once = {};

  /// 记一个点。[once] 为 true 时同名的只记第一次（页面重建会再走到的地方）。
  static void mark(String name, {bool once = false}) {
    if (!enabled) return;
    if (once && !_once.add(name)) return;
    _write('${DateTime.now().microsecondsSinceEpoch} mark $name');
  }

  /// 前 [window] 里的每一帧：结束时刻、构建、光栅（微秒）。
  static void traceFrames({Duration window = const Duration(seconds: 20)}) {
    if (!enabled || _framesOn) return;
    _framesOn = true;
    final until = DateTime.now().add(allFrames ? const Duration(days: 1) : window);
    late final TimingsCallback cb;
    cb = (timings) {
      final now = DateTime.now();
      // 帧的时刻用引擎的单调时钟记，换成本机时间：两边在这一刻各读一次求差（帧结束时才报，报得晚，不能用报的时刻）。
      final offset = now.microsecondsSinceEpoch - Timeline.now;
      for (final t in timings) {
        final start = t.timestampInMicroseconds(FramePhase.buildStart) + offset;
        _write('${now.microsecondsSinceEpoch} frame build=${t.buildDuration.inMicroseconds} raster=${t.rasterDuration.inMicroseconds} '
            'total=${t.totalSpan.inMicroseconds} start=$start');
      }
      if (now.isAfter(until)) SchedulerBinding.instance.removeTimingsCallback(cb);
    };
    SchedulerBinding.instance.addTimingsCallback(cb);
  }

  static void _write(String line) {
    try {
      final f = _file ??= () {
        final dir = Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}logs')..createSync(recursive: true);
        final file = File('${dir.path}${Platform.pathSeparator}startup-trace.log');
        file.writeAsStringSync('');
        return file;
      }();
      if (_pending.isNotEmpty) {
        f.writeAsStringSync('${_pending.join('\n')}\n', mode: FileMode.append);
        _pending.clear();
      }
      f.writeAsStringSync('$line\n', mode: FileMode.append, flush: false);
    } catch (_) {
      _pending.add(line);
    }
  }
}
