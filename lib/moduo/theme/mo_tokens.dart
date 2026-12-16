import 'package:flutter/widgets.dart';

/// 摩多设计 token 中「和主题无关」的部分：字体、字阶、圆角、间距、阴影、动效、
/// 不透明度、桌面密度下的尺寸。值全部抄自 `design/tokens.json`，
/// `test/moduo_theme_tokens_test.dart` 会逐键核对。改 token 时先改 json，再改这里。

/// `font.family` / `font.weight`
abstract final class MoFont {
  /// tokens 里 `font.family.ui` 的原样字族栈（CSS 用）。
  static const List<String> uiStack = <String>[
    'Segoe UI Variable Text',
    'Segoe UI',
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Yu Gothic UI',
    'Noto Sans CJK SC',
    'sans-serif',
  ];

  /// `font.family.uiJa`
  static const List<String> uiJaStack = <String>[
    'Segoe UI Variable Text',
    'Segoe UI',
    'Yu Gothic UI',
    'Meiryo UI',
    'Microsoft YaHei UI',
    'Noto Sans CJK JP',
    'sans-serif',
  ];

  /// `font.family.mono`
  static const List<String> monoStack = <String>[
    'Cascadia Mono',
    'Consolas',
    'Microsoft YaHei UI',
    'monospace',
  ];

  /// Flutter 里的主字体，用 `Segoe UI`
  /// （`Segoe UI Variable Text` 只有 Win11 有，Flutter 也不按 CSS 的方式回退）。
  static const String family = 'Segoe UI';

  /// 主字体之后的回退：简体中文落到雅黑 UI，最后用仓库自带的 subfont 兜底。
  static const List<String> fallback = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Yu Gothic UI',
    'subfont',
  ];

  /// 日文原名用：Yu Gothic UI 排在雅黑前面。
  static const List<String> fallbackJa = <String>[
    'Yu Gothic UI',
    'Meiryo UI',
    'Microsoft YaHei UI',
    'subfont',
  ];

  static const List<String> monoFallback = <String>[
    'Consolas',
    'Microsoft YaHei UI',
    'subfont',
  ];

  /// 只有两档字重。
  static const FontWeight regular = FontWeight.w400;
  static const FontWeight bold = FontWeight.w700;

  static const Map<String, int> weightTokens = <String, int>{
    'regular': 400,
    'bold': 700,
  };
}

/// `density.desktop.type`：字阶。`height` 是行高 ÷ 字号。颜色不在这里，
/// 跟随 `DefaultTextStyle`（由 `ThemeData.textTheme` 和 `MoColors` 决定）。
abstract final class MoText {
  static const TextStyle display = TextStyle(
    fontSize: 28,
    height: 36 / 28,
    fontWeight: MoFont.bold,
    letterSpacing: 0,
  );
  static const TextStyle titleLg = TextStyle(
    fontSize: 22,
    height: 30 / 22,
    fontWeight: MoFont.bold,
    letterSpacing: 0,
  );
  static const TextStyle title = TextStyle(
    fontSize: 18,
    height: 26 / 18,
    fontWeight: MoFont.bold,
    letterSpacing: 0,
  );
  static const TextStyle titleSm = TextStyle(
    fontSize: 15,
    height: 22 / 15,
    fontWeight: MoFont.bold,
    letterSpacing: 0,
  );
  static const TextStyle bodyLg = TextStyle(
    fontSize: 15,
    height: 24 / 15,
    fontWeight: MoFont.regular,
    letterSpacing: 0,
  );
  static const TextStyle body = TextStyle(
    fontSize: 14,
    height: 22 / 14,
    fontWeight: MoFont.regular,
    letterSpacing: 0,
  );
  static const TextStyle bodySm = TextStyle(
    fontSize: 13,
    height: 20 / 13,
    fontWeight: MoFont.regular,
    letterSpacing: 0,
  );
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    height: 18 / 12,
    fontWeight: MoFont.regular,
    letterSpacing: 0,
  );
  static const TextStyle micro = TextStyle(
    fontSize: 11,
    height: 16 / 11,
    fontWeight: MoFont.regular,
    letterSpacing: 0.2,
  );

  static const Map<String, TextStyle> tokens = <String, TextStyle>{
    'display': display,
    'titleLg': titleLg,
    'title': title,
    'titleSm': titleSm,
    'bodyLg': bodyLg,
    'body': body,
    'bodySm': bodySm,
    'caption': caption,
    'micro': micro,
  };

  /// 时间码、集数、体积这类数字用等宽数字。
  static TextStyle num(TextStyle style) => style.copyWith(
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      );
}

/// `radius`
abstract final class MoRadius {
  static const double none = 0;
  static const double xs = 2;
  static const double sm = 4;
  static const double md = 6;
  static const double lg = 8;
  static const double xl = 12;
  static const double full = 999;

  static const Map<String, double> tokens = <String, double>{
    'none': none,
    'xs': xs,
    'sm': sm,
    'md': md,
    'lg': lg,
    'xl': xl,
    'full': full,
  };
}

/// `space`。token 的键是数字（`space.5` = 12），Dart 里写成 `s5`。
abstract final class MoSpace {
  static const double s0 = 0;
  static const double s1 = 2;
  static const double s2 = 4;
  static const double s3 = 6;
  static const double s4 = 8;
  static const double s5 = 12;
  static const double s6 = 16;
  static const double s7 = 20;
  static const double s8 = 24;
  static const double s9 = 32;
  static const double s10 = 40;
  static const double s11 = 48;
  static const double s12 = 64;

  static const Map<String, double> tokens = <String, double>{
    '0': s0,
    '1': s1,
    '2': s2,
    '3': s3,
    '4': s4,
    '5': s5,
    '6': s6,
    '7': s7,
    '8': s8,
    '9': s9,
    '10': s10,
    '11': s11,
    '12': s12,
  };
}

/// `elevation`：三档阴影，分深浅两套。普通卡片不用阴影。
@immutable
class MoShadows {
  const MoShadows._({
    required this.raised,
    required this.overlay,
    required this.dialog,
  });

  final List<BoxShadow> raised;
  final List<BoxShadow> overlay;
  final List<BoxShadow> dialog;

  static const MoShadows dark = MoShadows._(
    raised: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 1),
        blurRadius: 2,
        spreadRadius: 0,
        color: Color.fromRGBO(0, 0, 0, 0.30),
      ),
    ],
    overlay: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 2),
        blurRadius: 6,
        spreadRadius: 0,
        color: Color.fromRGBO(0, 0, 0, 0.30),
      ),
      BoxShadow(
        offset: Offset(0, 12),
        blurRadius: 32,
        spreadRadius: 0,
        color: Color.fromRGBO(0, 0, 0, 0.45),
      ),
    ],
    dialog: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 4),
        blurRadius: 12,
        spreadRadius: 0,
        color: Color.fromRGBO(0, 0, 0, 0.35),
      ),
      BoxShadow(
        offset: Offset(0, 28),
        blurRadius: 72,
        spreadRadius: 0,
        color: Color.fromRGBO(0, 0, 0, 0.55),
      ),
    ],
  );

  static const MoShadows light = MoShadows._(
    raised: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 1),
        blurRadius: 2,
        spreadRadius: 0,
        color: Color.fromRGBO(16, 24, 26, 0.06),
      ),
    ],
    overlay: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 2),
        blurRadius: 6,
        spreadRadius: 0,
        color: Color.fromRGBO(16, 24, 26, 0.08),
      ),
      BoxShadow(
        offset: Offset(0, 12),
        blurRadius: 32,
        spreadRadius: 0,
        color: Color.fromRGBO(16, 24, 26, 0.14),
      ),
    ],
    dialog: <BoxShadow>[
      BoxShadow(
        offset: Offset(0, 4),
        blurRadius: 12,
        spreadRadius: 0,
        color: Color.fromRGBO(16, 24, 26, 0.10),
      ),
      BoxShadow(
        offset: Offset(0, 28),
        blurRadius: 72,
        spreadRadius: 0,
        color: Color.fromRGBO(16, 24, 26, 0.22),
      ),
    ],
  );

  static MoShadows of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  Map<String, List<BoxShadow>> get tokens => <String, List<BoxShadow>>{
        'raised': raised,
        'overlay': overlay,
        'dialog': dialog,
      };
}

/// `motion`
abstract final class MoMotion {
  static const Duration instant = Duration(milliseconds: 80);
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 180);
  static const Duration slow = Duration(milliseconds: 260);
  static const Duration slower = Duration(milliseconds: 400);

  static const Cubic standard = Cubic(0.2, 0, 0, 1);
  static const Cubic enter = Cubic(0, 0, 0, 1);
  static const Cubic exit = Cubic(0.4, 0, 1, 1);
  static const Cubic linear = Cubic(0, 0, 1, 1);

  // motion.player
  static const Duration controlsHideDelay = Duration(milliseconds: 2500);
  static const Duration controlsFade = Duration(milliseconds: 180);
  static const Duration osdHold = Duration(milliseconds: 1200);
  static const Duration cursorHideDelay = Duration(milliseconds: 2500);

  static const Map<String, Duration> durationTokens = <String, Duration>{
    'instant': instant,
    'fast': fast,
    'base': base,
    'slow': slow,
    'slower': slower,
  };

  static const Map<String, Cubic> easingTokens = <String, Cubic>{
    'standard': standard,
    'enter': enter,
    'exit': exit,
    'linear': linear,
  };

  static const Map<String, Duration> playerTokens = <String, Duration>{
    'controlsHideDelay': controlsHideDelay,
    'controlsFade': controlsFade,
    'osdHold': osdHold,
    'cursorHideDelay': cursorHideDelay,
  };
}

/// `opacity`
abstract final class MoOpacity {
  static const double disabled = 0.4;
  static const double watched = 0.56;
  static const double posterHoverScrim = 0.44;

  static const Map<String, double> tokens = <String, double>{
    'disabled': disabled,
    'watched': watched,
    'posterHoverScrim': posterHoverScrim,
  };
}

/// `density.desktop` 下的尺寸：`MoSize.icon.md`、`MoSize.layout.sidebarWidth`……
/// 安卓阶段在这里按平台分两套，键名不变。
abstract final class MoSize {
  static const MoIconSizes icon = MoIconSizes._();
  static const MoControlSizes control = MoControlSizes._();
  static const MoLayoutSizes layout = MoLayoutSizes._();
  static const MoPlayerSizes player = MoPlayerSizes._();
}

/// `density.desktop.icon`
@immutable
class MoIconSizes {
  const MoIconSizes._();
  final double xs = 14;
  final double sm = 16;
  final double md = 20;
  final double lg = 24;
  final double xl = 32;
  final double empty = 48;

  Map<String, double> get tokens => <String, double>{
        'xs': xs,
        'sm': sm,
        'md': md,
        'lg': lg,
        'xl': xl,
        'empty': empty,
      };
}

/// `density.desktop.control`
@immutable
class MoControlSizes {
  const MoControlSizes._();
  final double heightSm = 28;
  final double heightMd = 32;
  final double heightLg = 40;
  final double paddingSm = 8;
  final double paddingMd = 12;
  final double paddingLg = 16;
  final double iconButtonSm = 28;
  final double iconButtonMd = 32;
  final double iconButtonLg = 40;
  final double rowHeight = 40;
  final double rowHeightTwoLine = 56;
  final double focusRingWidth = 2;
  final double focusRingOffset = 2;

  Map<String, double> get tokens => <String, double>{
        'heightSm': heightSm,
        'heightMd': heightMd,
        'heightLg': heightLg,
        'paddingSm': paddingSm,
        'paddingMd': paddingMd,
        'paddingLg': paddingLg,
        'iconButtonSm': iconButtonSm,
        'iconButtonMd': iconButtonMd,
        'iconButtonLg': iconButtonLg,
        'rowHeight': rowHeight,
        'rowHeightTwoLine': rowHeightTwoLine,
        'focusRingWidth': focusRingWidth,
        'focusRingOffset': focusRingOffset,
      };
}

/// `density.desktop.layout`
@immutable
class MoLayoutSizes {
  const MoLayoutSizes._();
  final double windowMinWidth = 960;
  final double windowMinHeight = 600;
  final double windowDefaultWidth = 1280;
  final double windowDefaultHeight = 800;
  final double titlebarHeight = 40;
  final double windowButtonWidth = 46;
  final double sidebarWidth = 220;
  final double sidebarCollapsedWidth = 56;
  final double navItemHeight = 36;
  final double canvasRadius = 10;
  final double contentPaddingX = 32;
  final double contentPaddingCompactX = 20;
  final double contentPaddingTop = 24;
  final double readingMaxWidth = 760;
  final double settingsNavWidth = 208;
  final double detailAsideWidth = 320;
  final double breakpointCompact = 1100;
  final double breakpointWide = 1600;
  final double posterMinWidth = 144;
  final double posterMinWidthWide = 168;
  final double posterAspectW = 2;
  final double posterAspectH = 3;
  final double posterGapX = 20;
  final double posterGapY = 28;
  final double thumbAspectW = 16;
  final double thumbAspectH = 9;
  final double dialogWidthSm = 400;
  final double dialogWidthMd = 560;
  final double dialogWidthLg = 760;
  final double popoverMinWidth = 200;
  final double popoverMaxWidth = 360;

  Map<String, double> get tokens => <String, double>{
        'windowMinWidth': windowMinWidth,
        'windowMinHeight': windowMinHeight,
        'windowDefaultWidth': windowDefaultWidth,
        'windowDefaultHeight': windowDefaultHeight,
        'titlebarHeight': titlebarHeight,
        'windowButtonWidth': windowButtonWidth,
        'sidebarWidth': sidebarWidth,
        'sidebarCollapsedWidth': sidebarCollapsedWidth,
        'navItemHeight': navItemHeight,
        'canvasRadius': canvasRadius,
        'contentPaddingX': contentPaddingX,
        'contentPaddingCompactX': contentPaddingCompactX,
        'contentPaddingTop': contentPaddingTop,
        'readingMaxWidth': readingMaxWidth,
        'settingsNavWidth': settingsNavWidth,
        'detailAsideWidth': detailAsideWidth,
        'breakpointCompact': breakpointCompact,
        'breakpointWide': breakpointWide,
        'posterMinWidth': posterMinWidth,
        'posterMinWidthWide': posterMinWidthWide,
        'posterAspectW': posterAspectW,
        'posterAspectH': posterAspectH,
        'posterGapX': posterGapX,
        'posterGapY': posterGapY,
        'thumbAspectW': thumbAspectW,
        'thumbAspectH': thumbAspectH,
        'dialogWidthSm': dialogWidthSm,
        'dialogWidthMd': dialogWidthMd,
        'dialogWidthLg': dialogWidthLg,
        'popoverMinWidth': popoverMinWidth,
        'popoverMaxWidth': popoverMaxWidth,
      };
}

/// `density.desktop.player`
@immutable
class MoPlayerSizes {
  const MoPlayerSizes._();
  final double topBarHeight = 40;
  final double controlBarHeight = 96;
  final double controlBarPaddingX = 24;
  final double seekTrackHeight = 4;
  final double seekTrackHeightHover = 6;
  final double seekThumbSize = 14;
  final double seekHitHeight = 20;
  final double buttonSize = 40;
  final double playButtonSize = 48;
  final double iconSize = 24;
  final double volumeSliderWidth = 88;
  final double menuWidth = 300;
  final double sidePanelWidth = 380;
  final double previewThumbWidth = 176;
  final double subtitleBottomIdle = 40;
  final double subtitleBottomWithControls = 112;

  Map<String, double> get tokens => <String, double>{
        'topBarHeight': topBarHeight,
        'controlBarHeight': controlBarHeight,
        'controlBarPaddingX': controlBarPaddingX,
        'seekTrackHeight': seekTrackHeight,
        'seekTrackHeightHover': seekTrackHeightHover,
        'seekThumbSize': seekThumbSize,
        'seekHitHeight': seekHitHeight,
        'buttonSize': buttonSize,
        'playButtonSize': playButtonSize,
        'iconSize': iconSize,
        'volumeSliderWidth': volumeSliderWidth,
        'menuWidth': menuWidth,
        'sidePanelWidth': sidePanelWidth,
        'previewThumbWidth': previewThumbWidth,
        'subtitleBottomIdle': subtitleBottomIdle,
        'subtitleBottomWithControls': subtitleBottomWithControls,
      };
}
