import 'dart:developer' show Timeline;

/// 日志行里的时间（以前返回那几行日志没有时间，慢了多少没法证实）。
///
/// `[12:34:56.789 qpc=123456789.0ms]`：
/// - 前面是本机墙钟，到毫秒；
/// - `qpc` 是单调时钟的毫秒数：Dart 的 [Timeline.now] 在 Windows 上取 QueryPerformanceCounter，和 Python 的
///   `time.perf_counter()`、C++ 的 QueryPerformanceCounter 是同一个时钟（开机起算），测试脚本可以直接对上，
///   不受改系统时间影响。mpv 日志里的时间是 mpv 自己起算的秒数，对不上，靠这一列和墙钟去对。
String moLogClock() {
  final w = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final qpcMs = Timeline.now / 1000.0;
  return '[${two(w.hour)}:${two(w.minute)}:${two(w.second)}.${w.millisecond.toString().padLeft(3, '0')} '
      'qpc=${qpcMs.toStringAsFixed(1)}ms]';
}
