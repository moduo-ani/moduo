import 'package:flutter/material.dart';

import 'mo_colors.dart';
import 'mo_tokens.dart';

export 'mo_colors.dart';
export 'mo_tokens.dart';

/// 摩多主题的入口：由 token 组装 `ThemeData`，以及在页面里取 token 的便捷扩展。
abstract final class MoTheme {
  /// 强调色固定为青色，外观设置里不再提供选择。枚举和存储键留在
  /// `lib/utils/app_accent_color.dart`，旧值读到一律当成青色。
  static bool get showAccentColorPicker => false;

  /// 按设计 token 组装 `ThemeData`。
  /// 调用方（`AppTheme`）还会再套一层 `applyHansLocale`。
  static ThemeData build(Brightness brightness) {
    final c = MoColors.of(brightness);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accentDefault,
      onPrimary: c.textOnAccent,
      secondary: c.accentDefault,
      onSecondary: c.textOnAccent,
      surface: c.surfaceCanvas,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderDefault,
      outlineVariant: c.borderSubtle,
      error: c.statusDanger,
      onError: c.textInverse,
    );
    const textTheme = TextTheme(
      headlineMedium: MoText.display,
      titleLarge: MoText.titleLg,
      titleMedium: MoText.title,
      titleSmall: MoText.titleSm,
      bodyLarge: MoText.bodyLg,
      bodyMedium: MoText.body,
      labelLarge: MoText.bodySm,
      bodySmall: MoText.caption,
      labelSmall: MoText.micro,
    );
    final base = ThemeData(
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: MoFont.family,
      fontFamilyFallback: MoFont.fallback,
      textTheme: textTheme,
      scaffoldBackgroundColor: c.surfaceCanvas,
      // tooltip：反色实底、12 号字、圆角 4，停留 500ms 出现。
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.symmetric(
          horizontal: MoSpace.s4,
          vertical: MoSpace.s2,
        ),
        decoration: BoxDecoration(
          color: c.surfaceInverse,
          borderRadius: BorderRadius.circular(MoRadius.sm),
        ),
        textStyle: MoText.caption.copyWith(
          color: c.textInverse,
          fontFamily: MoFont.family,
          fontFamilyFallback: MoFont.fallback,
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[c],
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: c.textPrimary,
        displayColor: c.textPrimary,
      ),
    );
  }
}

extension MoThemeContext on BuildContext {
  /// 当前主题的摩多颜色。没挂扩展的局部主题按亮度兜底。
  MoColors get mo {
    final theme = Theme.of(this);
    return theme.extension<MoColors>() ?? MoColors.of(theme.brightness);
  }

  MoShadows get moShadows => MoShadows.of(Theme.of(this).brightness);
}
