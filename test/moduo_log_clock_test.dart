import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_log_clock.dart';

/// 播放层切换那几行日志带的时间：墙钟到毫秒，加单调时钟（Windows 上是 QueryPerformanceCounter）。
void main() {
  test('格式：[时:分:秒.毫秒 qpc=毫秒ms]，单调时钟不倒退', () {
    final a = moLogClock();
    expect(a, matches(RegExp(r'^\[\d{2}:\d{2}:\d{2}\.\d{3} qpc=\d+\.\dms\]$')));
    double qpc(String s) => double.parse(RegExp(r'qpc=([\d.]+)ms').firstMatch(s)!.group(1)!);
    final b = moLogClock();
    expect(qpc(b), greaterThanOrEqualTo(qpc(a)));
  });
}
