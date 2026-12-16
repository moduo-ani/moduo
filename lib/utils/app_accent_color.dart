import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/theme/mo_colors.dart';

// 摩多：强调色固定为青色。下面的枚举和存储键
// 留着不动，只是不再影响界面颜色；旧设置里存了别的预设，读到也一律当成青色。
enum AppAccentColorPreset {
  rose(
    storageKey: 'rose',
    title: '绯红',
    color: Color.fromARGB(255, 255, 46, 85),
  ),
  blue(
    storageKey: 'blue',
    title: '蓝色',
    color: Color.fromARGB(255, 42, 81, 212),
  ),
  green(
    storageKey: 'green',
    title: '荧绿',
    color: Color.fromARGB(255, 7, 255, 148),
  );

  const AppAccentColorPreset({
    required this.storageKey,
    required this.title,
    required this.color,
  });

  final String storageKey;
  final String title;
  final Color color;

  static AppAccentColorPreset fromStorageKey(String? storageKey) {
    return AppAccentColorPreset.values.firstWhere(
      (preset) => preset.storageKey == storageKey,
      orElse: () => AppAccentColorPreset.rose,
    );
  }
}

class AppAccentColors {
  const AppAccentColors._();

  static Brightness _brightness = Brightness.dark;

  /// 当前主题下的青色（`accent.default`）。深浅主题的青不同，
  /// 由主题层在每次构建时用 [syncBrightness] 同步亮度。
  static Color get current => MoColors.of(_brightness).accentDefault;

  static void syncBrightness(Brightness brightness) {
    _brightness = brightness;
  }

  /// 保留旧接口：预设不再改变强调色。
  static void setCurrent(AppAccentColorPreset preset) {}
}
