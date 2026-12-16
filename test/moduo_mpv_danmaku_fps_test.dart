import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_mpv_danmaku.dart';

void main() {
  double? fps(double display, double src, {bool battery = false}) =>
      moDanmakuFilterFps(displayFps: display, sourceFps: src, onBattery: battery);

  group('plugged in: follow the display', () {
    test('24 fps anime on 240 Hz: a whole multiple of the source', () {
      expect(fps(240.002, 23.976), closeTo(239.76, 0.01));
    });
    test('60 fps on 240 Hz', () => expect(fps(240, 59.94), closeTo(239.76, 0.01)));
    test('24 fps on 144 Hz', () => expect(fps(144, 23.976), closeTo(143.856, 0.01)));
    test('24 fps on 60 Hz: the display rate, never above it', () => expect(fps(60, 23.976), 60));
    test('24 fps on 165 Hz: not a multiple, the display rate', () => expect(fps(165, 23.976), 165));
    test('60 fps on 60 Hz: no filter', () => expect(fps(60, 59.94), isNull));
    test('unknown rates: no filter', () {
      expect(fps(0, 23.976), isNull);
      expect(fps(240, 0), isNull);
    });
  });

  group('on battery: the divisor of the display rate closest to 60', () {
    test('240 Hz -> 60', () => expect(fps(240, 23.976, battery: true), 60));
    test('144 Hz -> 72 (a multiple of 24 fps)', () => expect(fps(144, 23.976, battery: true), closeTo(71.928, 0.01)));
    test('165 Hz -> 55', () => expect(fps(165, 23.976, battery: true), 55));
    test('60 Hz -> 60', () => expect(fps(60, 23.976, battery: true), 60));
    test('60 fps source on battery at 240 Hz: no filter', () => expect(fps(240, 59.94, battery: true), isNull));
  });
}
