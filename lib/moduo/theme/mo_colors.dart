import 'package:flutter/material.dart';

/// 摩多界面颜色，对应 `design/tokens.json` 的 `color.dark` / `color.light`。
///
/// 字段名照 token 的键拼成驼峰：`surface.frame` → [surfaceFrame]，
/// `status.successSubtle` → [statusSuccessSubtle]。值只能从 tokens.json 抄，
/// `test/moduo_theme_tokens_test.dart` 会逐键核对。
///
/// 挂在 `ThemeData.extensions` 上，页面里用 `context.mo` 取（见 `mo_theme.dart`）。
@immutable
class MoColors extends ThemeExtension<MoColors> {
  const MoColors({
    required this.surfaceFrame,
    required this.surfaceCanvas,
    required this.surfaceRaised,
    required this.surfaceOverlay,
    required this.surfaceSunken,
    required this.surfaceInverse,
    required this.stateHover,
    required this.statePressed,
    required this.stateSelected,
    required this.borderSubtle,
    required this.borderDefault,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.textInverse,
    required this.textOnAccent,
    required this.accentDefault,
    required this.accentHover,
    required this.accentPressed,
    required this.accentSubtle,
    required this.accentText,
    required this.accentTextOnInverse,
    required this.focusRing,
    required this.statusSuccess,
    required this.statusSuccessSubtle,
    required this.statusWarning,
    required this.statusWarningSubtle,
    required this.statusDanger,
    required this.statusDangerSubtle,
    required this.statusInfo,
    required this.statusInfoSubtle,
    required this.scrimModal,
    required this.scrimPoster,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.windowCloseHover,
    required this.windowCloseHoverFg,
    required this.episodeHave,
    required this.episodeSeen,
    required this.episodeLoading,
    required this.episodeGone,
  });

  // surface
  final Color surfaceFrame;
  final Color surfaceCanvas;
  final Color surfaceRaised;
  final Color surfaceOverlay;
  final Color surfaceSunken;
  final Color surfaceInverse;
  // state
  final Color stateHover;
  final Color statePressed;
  final Color stateSelected;
  // border
  final Color borderSubtle;
  final Color borderDefault;
  final Color borderStrong;
  // text
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textDisabled;
  final Color textInverse;
  final Color textOnAccent;
  // accent（只表示状态）
  final Color accentDefault;
  final Color accentHover;
  final Color accentPressed;
  final Color accentSubtle;
  final Color accentText;

  /// 反色底（`surface.inverse`）上的青字：选中又是今天的那个星期片（02-颜色 2.3）。
  final Color accentTextOnInverse;
  // focus
  final Color focusRing;
  // status
  final Color statusSuccess;
  final Color statusSuccessSubtle;
  final Color statusWarning;
  final Color statusWarningSubtle;
  final Color statusDanger;
  final Color statusDangerSubtle;
  final Color statusInfo;
  final Color statusInfoSubtle;
  // scrim
  final Color scrimModal;
  final Color scrimPoster;
  // skeleton
  final Color skeletonBase;
  final Color skeletonHighlight;
  // window
  final Color windowCloseHover;
  final Color windowCloseHoverFg;
  // episode（单集方块的填充，只有方块和「章节」那张表能用）
  /// 有文件，没看的部分。
  final Color episodeHave;

  /// 有文件，看过的部分。
  final Color episodeSeen;

  /// 下好的部分。
  final Color episodeLoading;

  /// 没有文件，看过的部分。
  final Color episodeGone;

  /// `color.dark`
  static const MoColors dark = MoColors(
    surfaceFrame: Color(0xFF0B0D0E),
    surfaceCanvas: Color(0xFF121516),
    surfaceRaised: Color(0xFF1A1E20),
    surfaceOverlay: Color(0xFF202527),
    surfaceSunken: Color(0xFF0C0E0F),
    surfaceInverse: Color(0xFFECEFEF),
    stateHover: Color.fromRGBO(255, 255, 255, 0.06),
    statePressed: Color.fromRGBO(255, 255, 255, 0.10),
    stateSelected: Color.fromRGBO(255, 255, 255, 0.08),
    borderSubtle: Color.fromRGBO(255, 255, 255, 0.07),
    borderDefault: Color.fromRGBO(255, 255, 255, 0.12),
    borderStrong: Color.fromRGBO(255, 255, 255, 0.24),
    textPrimary: Color(0xFFECEFEF),
    textSecondary: Color(0xFFA7AFB1),
    textTertiary: Color(0xFF7C8588),
    textDisabled: Color(0xFF4F575A),
    textInverse: Color(0xFF14181A),
    textOnAccent: Color(0xFF04211F),
    accentDefault: Color(0xFF45CFC4),
    accentHover: Color(0xFF62DAD0),
    accentPressed: Color(0xFF36B5AB),
    accentSubtle: Color.fromRGBO(69, 207, 196, 0.14),
    accentText: Color(0xFF5BD6CC),
    accentTextOnInverse: Color(0xFF0A747A),
    focusRing: Color(0xFF7FE5DC),
    statusSuccess: Color(0xFF5CC98B),
    statusSuccessSubtle: Color.fromRGBO(92, 201, 139, 0.14),
    statusWarning: Color(0xFFE6B657),
    statusWarningSubtle: Color.fromRGBO(230, 182, 87, 0.14),
    statusDanger: Color(0xFFF2736D),
    statusDangerSubtle: Color.fromRGBO(242, 115, 109, 0.14),
    statusInfo: Color(0xFF74ABF7),
    statusInfoSubtle: Color.fromRGBO(116, 171, 247, 0.14),
    scrimModal: Color.fromRGBO(0, 0, 0, 0.56),
    scrimPoster: Color.fromRGBO(0, 0, 0, 0.44),
    skeletonBase: Color.fromRGBO(255, 255, 255, 0.06),
    skeletonHighlight: Color.fromRGBO(255, 255, 255, 0.11),
    windowCloseHover: Color(0xFFC42B1C),
    windowCloseHoverFg: Color(0xFFFFFFFF),
    episodeHave: Color(0xFF253D33),
    episodeSeen: Color(0xFF2A7A4E),
    episodeLoading: Color(0xFF176F78),
    episodeGone: Color.fromRGBO(255, 255, 255, 0.14),
  );

  /// `color.light`
  static const MoColors light = MoColors(
    surfaceFrame: Color(0xFFECEFEF),
    surfaceCanvas: Color(0xFFFBFCFC),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceOverlay: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFF0F3F3),
    surfaceInverse: Color(0xFF1B2022),
    stateHover: Color.fromRGBO(16, 24, 26, 0.05),
    statePressed: Color.fromRGBO(16, 24, 26, 0.09),
    stateSelected: Color.fromRGBO(16, 24, 26, 0.07),
    borderSubtle: Color.fromRGBO(16, 24, 26, 0.08),
    borderDefault: Color.fromRGBO(16, 24, 26, 0.14),
    borderStrong: Color.fromRGBO(16, 24, 26, 0.30),
    textPrimary: Color(0xFF14181A),
    textSecondary: Color(0xFF4F585B),
    textTertiary: Color(0xFF6C7578),
    textDisabled: Color(0xFFA8AFB1),
    textInverse: Color(0xFFF3F5F5),
    textOnAccent: Color(0xFFFFFFFF),
    accentDefault: Color(0xFF0B7F86),
    accentHover: Color(0xFF096F75),
    accentPressed: Color(0xFF075D62),
    accentSubtle: Color.fromRGBO(11, 127, 134, 0.10),
    accentText: Color(0xFF0A747A),
    accentTextOnInverse: Color(0xFF5BD6CC),
    focusRing: Color(0xFF0B7F86),
    statusSuccess: Color(0xFF1D8348),
    statusSuccessSubtle: Color.fromRGBO(29, 131, 72, 0.10),
    statusWarning: Color(0xFF946200),
    statusWarningSubtle: Color.fromRGBO(148, 98, 0, 0.10),
    statusDanger: Color(0xFFC5352D),
    statusDangerSubtle: Color.fromRGBO(197, 53, 45, 0.10),
    statusInfo: Color(0xFF2460C4),
    statusInfoSubtle: Color.fromRGBO(36, 96, 196, 0.10),
    scrimModal: Color.fromRGBO(16, 24, 26, 0.36),
    scrimPoster: Color.fromRGBO(0, 0, 0, 0.40),
    skeletonBase: Color.fromRGBO(16, 24, 26, 0.06),
    skeletonHighlight: Color.fromRGBO(16, 24, 26, 0.10),
    windowCloseHover: Color(0xFFC42B1C),
    windowCloseHoverFg: Color(0xFFFFFFFF),
    episodeHave: Color(0xFFE1F3E9),
    episodeSeen: Color(0xFF46AC74),
    episodeLoading: Color(0xFF8ED9D6),
    episodeGone: Color.fromRGBO(16, 24, 26, 0.12),
  );

  static MoColors of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// 按 token 路径（`surface.frame`）列出全部颜色，给一致性测试用。
  Map<String, Color> get tokens => <String, Color>{
        'surface.frame': surfaceFrame,
        'surface.canvas': surfaceCanvas,
        'surface.raised': surfaceRaised,
        'surface.overlay': surfaceOverlay,
        'surface.sunken': surfaceSunken,
        'surface.inverse': surfaceInverse,
        'state.hover': stateHover,
        'state.pressed': statePressed,
        'state.selected': stateSelected,
        'border.subtle': borderSubtle,
        'border.default': borderDefault,
        'border.strong': borderStrong,
        'text.primary': textPrimary,
        'text.secondary': textSecondary,
        'text.tertiary': textTertiary,
        'text.disabled': textDisabled,
        'text.inverse': textInverse,
        'text.onAccent': textOnAccent,
        'accent.default': accentDefault,
        'accent.hover': accentHover,
        'accent.pressed': accentPressed,
        'accent.subtle': accentSubtle,
        'accent.text': accentText,
        'accent.textOnInverse': accentTextOnInverse,
        'focus.ring': focusRing,
        'status.success': statusSuccess,
        'status.successSubtle': statusSuccessSubtle,
        'status.warning': statusWarning,
        'status.warningSubtle': statusWarningSubtle,
        'status.danger': statusDanger,
        'status.dangerSubtle': statusDangerSubtle,
        'status.info': statusInfo,
        'status.infoSubtle': statusInfoSubtle,
        'scrim.modal': scrimModal,
        'scrim.poster': scrimPoster,
        'skeleton.base': skeletonBase,
        'skeleton.highlight': skeletonHighlight,
        'window.closeHover': windowCloseHover,
        'window.closeHoverFg': windowCloseHoverFg,
        'episode.have': episodeHave,
        'episode.seen': episodeSeen,
        'episode.loading': episodeLoading,
        'episode.gone': episodeGone,
      };

  @override
  MoColors copyWith({
    Color? surfaceFrame,
    Color? surfaceCanvas,
    Color? surfaceRaised,
    Color? surfaceOverlay,
    Color? surfaceSunken,
    Color? surfaceInverse,
    Color? stateHover,
    Color? statePressed,
    Color? stateSelected,
    Color? borderSubtle,
    Color? borderDefault,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? textDisabled,
    Color? textInverse,
    Color? textOnAccent,
    Color? accentDefault,
    Color? accentHover,
    Color? accentPressed,
    Color? accentSubtle,
    Color? accentText,
    Color? accentTextOnInverse,
    Color? focusRing,
    Color? statusSuccess,
    Color? statusSuccessSubtle,
    Color? statusWarning,
    Color? statusWarningSubtle,
    Color? statusDanger,
    Color? statusDangerSubtle,
    Color? statusInfo,
    Color? statusInfoSubtle,
    Color? scrimModal,
    Color? scrimPoster,
    Color? skeletonBase,
    Color? skeletonHighlight,
    Color? windowCloseHover,
    Color? windowCloseHoverFg,
    Color? episodeHave,
    Color? episodeSeen,
    Color? episodeLoading,
    Color? episodeGone,
  }) {
    return MoColors(
      surfaceFrame: surfaceFrame ?? this.surfaceFrame,
      surfaceCanvas: surfaceCanvas ?? this.surfaceCanvas,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      surfaceInverse: surfaceInverse ?? this.surfaceInverse,
      stateHover: stateHover ?? this.stateHover,
      statePressed: statePressed ?? this.statePressed,
      stateSelected: stateSelected ?? this.stateSelected,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderDefault: borderDefault ?? this.borderDefault,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      textDisabled: textDisabled ?? this.textDisabled,
      textInverse: textInverse ?? this.textInverse,
      textOnAccent: textOnAccent ?? this.textOnAccent,
      accentDefault: accentDefault ?? this.accentDefault,
      accentHover: accentHover ?? this.accentHover,
      accentPressed: accentPressed ?? this.accentPressed,
      accentSubtle: accentSubtle ?? this.accentSubtle,
      accentText: accentText ?? this.accentText,
      accentTextOnInverse: accentTextOnInverse ?? this.accentTextOnInverse,
      focusRing: focusRing ?? this.focusRing,
      statusSuccess: statusSuccess ?? this.statusSuccess,
      statusSuccessSubtle: statusSuccessSubtle ?? this.statusSuccessSubtle,
      statusWarning: statusWarning ?? this.statusWarning,
      statusWarningSubtle: statusWarningSubtle ?? this.statusWarningSubtle,
      statusDanger: statusDanger ?? this.statusDanger,
      statusDangerSubtle: statusDangerSubtle ?? this.statusDangerSubtle,
      statusInfo: statusInfo ?? this.statusInfo,
      statusInfoSubtle: statusInfoSubtle ?? this.statusInfoSubtle,
      scrimModal: scrimModal ?? this.scrimModal,
      scrimPoster: scrimPoster ?? this.scrimPoster,
      skeletonBase: skeletonBase ?? this.skeletonBase,
      skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
      windowCloseHover: windowCloseHover ?? this.windowCloseHover,
      windowCloseHoverFg: windowCloseHoverFg ?? this.windowCloseHoverFg,
      episodeHave: episodeHave ?? this.episodeHave,
      episodeSeen: episodeSeen ?? this.episodeSeen,
      episodeLoading: episodeLoading ?? this.episodeLoading,
      episodeGone: episodeGone ?? this.episodeGone,
    );
  }

  @override
  MoColors lerp(ThemeExtension<MoColors>? other, double t) {
    if (other is! MoColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return MoColors(
      surfaceFrame: l(surfaceFrame, other.surfaceFrame),
      surfaceCanvas: l(surfaceCanvas, other.surfaceCanvas),
      surfaceRaised: l(surfaceRaised, other.surfaceRaised),
      surfaceOverlay: l(surfaceOverlay, other.surfaceOverlay),
      surfaceSunken: l(surfaceSunken, other.surfaceSunken),
      surfaceInverse: l(surfaceInverse, other.surfaceInverse),
      stateHover: l(stateHover, other.stateHover),
      statePressed: l(statePressed, other.statePressed),
      stateSelected: l(stateSelected, other.stateSelected),
      borderSubtle: l(borderSubtle, other.borderSubtle),
      borderDefault: l(borderDefault, other.borderDefault),
      borderStrong: l(borderStrong, other.borderStrong),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      textDisabled: l(textDisabled, other.textDisabled),
      textInverse: l(textInverse, other.textInverse),
      textOnAccent: l(textOnAccent, other.textOnAccent),
      accentDefault: l(accentDefault, other.accentDefault),
      accentHover: l(accentHover, other.accentHover),
      accentPressed: l(accentPressed, other.accentPressed),
      accentSubtle: l(accentSubtle, other.accentSubtle),
      accentText: l(accentText, other.accentText),
      accentTextOnInverse: l(accentTextOnInverse, other.accentTextOnInverse),
      focusRing: l(focusRing, other.focusRing),
      statusSuccess: l(statusSuccess, other.statusSuccess),
      statusSuccessSubtle: l(statusSuccessSubtle, other.statusSuccessSubtle),
      statusWarning: l(statusWarning, other.statusWarning),
      statusWarningSubtle: l(statusWarningSubtle, other.statusWarningSubtle),
      statusDanger: l(statusDanger, other.statusDanger),
      statusDangerSubtle: l(statusDangerSubtle, other.statusDangerSubtle),
      statusInfo: l(statusInfo, other.statusInfo),
      statusInfoSubtle: l(statusInfoSubtle, other.statusInfoSubtle),
      scrimModal: l(scrimModal, other.scrimModal),
      scrimPoster: l(scrimPoster, other.scrimPoster),
      skeletonBase: l(skeletonBase, other.skeletonBase),
      skeletonHighlight: l(skeletonHighlight, other.skeletonHighlight),
      windowCloseHover: l(windowCloseHover, other.windowCloseHover),
      windowCloseHoverFg: l(windowCloseHoverFg, other.windowCloseHoverFg),
      episodeHave: l(episodeHave, other.episodeHave),
      episodeSeen: l(episodeSeen, other.episodeSeen),
      episodeLoading: l(episodeLoading, other.episodeLoading),
      episodeGone: l(episodeGone, other.episodeGone),
    );
  }
}

/// 应用图标和品牌标的颜色，对应 `color.brand`（tokens 0.2.0 起）。不随主题变化。
abstract final class MoBrandColors {
  /// 前面那一帧。
  static const Color front = Color(0xFF45CFC4);

  /// 后面那一帧。
  static const Color back = Color(0xFF0B7F86);

  /// 播放三角。
  static const Color glyph = Color(0xFF04211F);

  /// 带底板版本的底色。
  static const Color tile = Color(0xFF121516);

  static const Map<String, Color> tokens = <String, Color>{
    'front': front,
    'back': back,
    'glyph': glyph,
    'tile': tile,
  };
}

/// 播放层颜色，对应 `color.player`。恒为深色，不随应用主题变化。
abstract final class MoPlayerColors {
  static const Color canvas = Color(0xFF000000);
  static const Color scrimTop = Color.fromRGBO(0, 0, 0, 0.70);
  static const Color scrimBottom = Color.fromRGBO(0, 0, 0, 0.82);
  static const Color panel = Color.fromRGBO(17, 20, 21, 0.94);
  static const Color panelBorder = Color.fromRGBO(255, 255, 255, 0.10);
  static const Color panelDivider = Color.fromRGBO(255, 255, 255, 0.08);
  static const Color text = Color(0xFFFFFFFF);
  static const Color textSecondary = Color.fromRGBO(255, 255, 255, 0.72);
  static const Color textTertiary = Color.fromRGBO(255, 255, 255, 0.50);
  static const Color textDisabled = Color.fromRGBO(255, 255, 255, 0.28);
  static const Color hover = Color.fromRGBO(255, 255, 255, 0.10);
  static const Color pressed = Color.fromRGBO(255, 255, 255, 0.16);
  static const Color selected = Color.fromRGBO(255, 255, 255, 0.12);
  static const Color track = Color.fromRGBO(255, 255, 255, 0.22);
  static const Color trackBuffered = Color.fromRGBO(255, 255, 255, 0.42);
  static const Color trackPlayed = Color(0xFF45CFC4);
  static const Color thumb = Color(0xFFFFFFFF);
  static const Color chapterMark = Color.fromRGBO(0, 0, 0, 0.60);
  static const Color accent = Color(0xFF45CFC4);
  static const Color accentText = Color(0xFF5BD6CC);
  static const Color onAccent = Color(0xFF04211F);
  static const Color osd = Color.fromRGBO(17, 20, 21, 0.86);
  static const Color subtitle = Color(0xFFFFFFFF);
  static const Color subtitleOutline = Color(0xFF000000);

  static const Map<String, Color> tokens = <String, Color>{
    'canvas': canvas,
    'scrimTop': scrimTop,
    'scrimBottom': scrimBottom,
    'panel': panel,
    'panelBorder': panelBorder,
    'panelDivider': panelDivider,
    'text': text,
    'textSecondary': textSecondary,
    'textTertiary': textTertiary,
    'textDisabled': textDisabled,
    'hover': hover,
    'pressed': pressed,
    'selected': selected,
    'track': track,
    'trackBuffered': trackBuffered,
    'trackPlayed': trackPlayed,
    'thumb': thumb,
    'chapterMark': chapterMark,
    'accent': accent,
    'accentText': accentText,
    'onAccent': onAccent,
    'osd': osd,
    'subtitle': subtitle,
    'subtitleOutline': subtitleOutline,
  };
}
