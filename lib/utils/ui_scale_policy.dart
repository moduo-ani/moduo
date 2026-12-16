import 'dart:math' as math;
import 'dart:ui' show Size;

class UiScalePolicy {
  static const min = 0.5;

  /// 手动缩放的上限（摩多：界面缩放改成下拉的几档，最大一档 150%）。电视的自动缩放另用 [tvMax]。
  static const max = 1.5;

  /// 电视自动缩放的上限（底座原来的值）。
  static const tvMax = 1.3;
  static const step = 0.05;

  /// 摩多桌面的界面缩放只给这几档（设置 › 外观是下拉）。
  static const desktopLevels = <double>[0.8, 0.9, 1.0, 1.1, 1.25, 1.5];

  /// 不在档上的值（以前滑杆存的）就近取一档；一样近时取小的。
  static double nearestDesktopLevel(double value) {
    var best = desktopLevels.first;
    for (final level in desktopLevels) {
      if ((level - value).abs() < (best - value).abs() - 1e-9) best = level;
    }
    return best;
  }

  /// Match NipaPlay's desktop-sized controls to a TV's actual output. Up to
  /// 1080p, compensate for Android's logical density in this layout; above 1080p,
  /// retain the same content density instead of making 4K controls tiny.
  /// Physical PPI and viewing distance are not reliably available from Android.
  static double forTelevisionDisplay({
    required Size physicalSize,
    required double devicePixelRatio,
  }) {
    if (!physicalSize.width.isFinite ||
        !physicalSize.height.isFinite ||
        physicalSize.isEmpty ||
        !devicePixelRatio.isFinite ||
        devicePixelRatio <= 0) {
      return 1.0;
    }
    final resolutionScale = math.max(
      1.0,
      math.max(
          physicalSize.longestSide / 1920, physicalSize.shortestSide / 1080),
    );
    final scale = (resolutionScale / devicePixelRatio).clamp(min, tvMax);
    return ((scale / step).round() * step).clamp(min, tvMax).toDouble();
  }
}
