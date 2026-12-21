import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/player_abstraction/player_data_models.dart';
import 'package:nipaplay/utils/anime4k_shader_manager.dart';
import 'package:nipaplay/utils/crt_shader_manager.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';

/// 设置页（播放器、字幕、开发者选项）用到的播放设置。和播放层的 `MoPlayerModel`
/// 一样是一层接口：正式实现全部转给底座的 `VideoPlayerState`，测试时换成替身
/// （`VideoPlayerState` 的读写大多是扩展方法，替身没法直接冒充它）。
abstract class MoPlayerSettings implements Listenable {
  bool get hasVideo;

  bool get useHardwareDecoder;
  Future<void> setHardwareDecoderEnabled(bool value);
  PlayerUpscalerMode get erikaUpscalerMode;
  Future<void> setErikaUpscalerMode(PlayerUpscalerMode value);
  bool get isDoubleResolutionSupported;
  bool get doubleResolutionPlaybackEnabled;
  Future<void> setDoubleResolutionPlaybackEnabled(bool value);
  Anime4KProfile get anime4kProfile;
  Future<void> setAnime4KProfile(Anime4KProfile value);
  CrtProfile get crtProfile;
  Future<void> setCrtProfile(CrtProfile value);

  bool get introSkipEnabled;
  Future<void> setIntroSkipEnabled(bool value);
  PlaybackEndAction get playbackEndAction;
  Future<void> setPlaybackEndAction(PlaybackEndAction value);
  int get autoNextCountdownSeconds;
  Future<void> setAutoNextCountdownSeconds(int value);
  double get seekStepSeconds;
  Future<void> setSeekStepSeconds(double value);
  double get speedBoostRate;
  Future<void> setSpeedBoostRate(double value);
  int get skipSeconds;
  Future<void> setSkipSeconds(int value);
  bool get autoFullscreenEnabled;
  Future<void> setAutoFullscreenEnabled(bool value);
  bool get chapterMarkersEnabled;
  Future<void> setChapterMarkersEnabled(bool value);
  int get precacheBufferSizeMb;
  Future<void> setPrecacheBufferSizeMb(int value);

  String? get screenshotSaveDirectory;
  Future<void> setScreenshotSaveDirectory(String value);
  bool get screenshotCaptureIncludesSubtitles;
  Future<void> setScreenshotCaptureIncludesSubtitles(bool value);
  bool get screenshotCaptureIncludesDanmaku;
  Future<void> setScreenshotCaptureIncludesDanmaku(bool value);
  bool get screenshotCropLetterbox;
  Future<void> setScreenshotCropLetterbox(bool value);
  ScreenshotFormat get screenshotFormat;
  Future<void> setScreenshotFormat(ScreenshotFormat value);
  ScreenshotQuality get screenshotQuality;
  Future<void> setScreenshotQuality(ScreenshotQuality value);

  double get subtitleScale;
  Future<void> setSubtitleScale(double value);
  double get subtitlePosition;
  Future<void> setSubtitlePosition(double value);
  double get subtitleBorderSize;
  Future<void> setSubtitleBorderSize(double value);
  double get subtitleShadowOffset;
  Future<void> setSubtitleShadowOffset(double value);
  String get subtitleFontName;
  Future<void> setSubtitleFontName(String value);
  Future<List<String>> listSubtitleFonts();
  SubtitleStyleOverrideMode get subtitleOverrideMode;
  Future<void> setSubtitleOverrideMode(SubtitleStyleOverrideMode value);
  Future<void> resetSubtitleStyle();

  bool get spoilerPreventionEnabled;
  bool get spoilerAiDebugPrintResponse;
  Future<void> setSpoilerAiDebugPrintResponse(bool value);

  // 弹幕（设置 › 弹幕）
  bool get danmakuVisible;
  Future<void> setDanmakuVisible(bool value);
  double get danmakuOpacity;
  Future<void> setDanmakuOpacity(double value);
  double get danmakuFontSize;
  Future<void> setDanmakuFontSize(double value);
  double get danmakuSpeedMultiplier;
  Future<void> setDanmakuSpeedMultiplier(double value);
  double get danmakuDisplayArea;
  Future<void> setDanmakuDisplayArea(double value);
  bool get blockTopDanmaku;
  Future<void> setBlockTopDanmaku(bool value);
  bool get blockBottomDanmaku;
  Future<void> setBlockBottomDanmaku(bool value);
  bool get blockScrollDanmaku;
  Future<void> setBlockScrollDanmaku(bool value);
  bool get mergeDanmaku;
  Future<void> setMergeDanmaku(bool value);
  bool get danmakuStacking;
  Future<void> setDanmakuStacking(bool value);
  double get danmakuRowGap;
  Future<void> setDanmakuRowGap(double value);

  /// 空的是默认字体。
  String get danmakuFontFamily;
  Future<void> setDanmakuFontFamily(String value);
  MoDanmakuOutline get danmakuOutline;
  Future<void> setDanmakuOutline(MoDanmakuOutline value);
  List<String> get danmakuBlockWords;

  /// 换成这一组屏蔽词（加的加、删的删）。
  Future<void> setDanmakuBlockWords(List<String> words);

  /// 设置页拿播放设置：测试放了 [MoPlayerSettingsOverride] 就用它，否则包一层
  /// 底座的 `VideoPlayerState`（并跟着它刷新）。
  static MoPlayerSettings of(BuildContext context) {
    final override =
        context.dependOnInheritedWidgetOfExactType<_MoPlayerSettingsScope>();
    if (override != null) {
      context.watch<_Tick>();
      return override.settings;
    }
    return _MoVideoPlayerSettings(context.watch<VideoPlayerState>());
  }
}

/// 测试用：把设置页的播放设置换成替身。
class MoPlayerSettingsOverride extends StatelessWidget {
  const MoPlayerSettingsOverride({
    super.key,
    required this.settings,
    required this.child,
  });

  final MoPlayerSettings settings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableProvider<_Tick>(
      create: (_) => _Tick(settings),
      child: _MoPlayerSettingsScope(settings: settings, child: child),
    );
  }
}

class _MoPlayerSettingsScope extends InheritedWidget {
  const _MoPlayerSettingsScope({required this.settings, required super.child});

  final MoPlayerSettings settings;

  @override
  bool updateShouldNotify(_MoPlayerSettingsScope oldWidget) =>
      oldWidget.settings != settings;
}

/// 把替身的变化转成 provider 能听的通知。
class _Tick extends ChangeNotifier {
  _Tick(this._source) {
    _source.addListener(notifyListeners);
  }

  final Listenable _source;

  @override
  void dispose() {
    _source.removeListener(notifyListeners);
    super.dispose();
  }
}

class _MoVideoPlayerSettings implements MoPlayerSettings {
  _MoVideoPlayerSettings(this.s);

  final VideoPlayerState s;

  @override
  void addListener(VoidCallback listener) => s.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => s.removeListener(listener);

  @override
  bool get hasVideo => s.hasVideo;
  @override
  bool get useHardwareDecoder => s.useHardwareDecoder;
  @override
  Future<void> setHardwareDecoderEnabled(bool value) => s.setHardwareDecoderEnabled(value);
  @override
  PlayerUpscalerMode get erikaUpscalerMode => s.erikaUpscalerMode;
  @override
  Future<void> setErikaUpscalerMode(PlayerUpscalerMode value) => s.setErikaUpscalerMode(value);
  @override
  bool get isDoubleResolutionSupported => s.isDoubleResolutionSupported;
  @override
  bool get doubleResolutionPlaybackEnabled => s.doubleResolutionPlaybackEnabled;
  @override
  Future<void> setDoubleResolutionPlaybackEnabled(bool value) =>
      s.setDoubleResolutionPlaybackEnabled(value);
  @override
  Anime4KProfile get anime4kProfile => s.anime4kProfile;
  @override
  Future<void> setAnime4KProfile(Anime4KProfile value) => s.setAnime4KProfile(value);
  @override
  CrtProfile get crtProfile => s.crtProfile;
  @override
  Future<void> setCrtProfile(CrtProfile value) => s.setCrtProfile(value);
  @override
  bool get introSkipEnabled => s.introSkipEnabled;
  @override
  Future<void> setIntroSkipEnabled(bool value) => s.setIntroSkipEnabled(value);
  @override
  PlaybackEndAction get playbackEndAction => s.playbackEndAction;
  @override
  Future<void> setPlaybackEndAction(PlaybackEndAction value) => s.setPlaybackEndAction(value);
  @override
  int get autoNextCountdownSeconds => s.autoNextCountdownSeconds;
  @override
  Future<void> setAutoNextCountdownSeconds(int value) => s.setAutoNextCountdownSeconds(value);
  @override
  double get seekStepSeconds => s.seekStepSeconds;
  @override
  Future<void> setSeekStepSeconds(double value) => s.setSeekStepSeconds(value);
  @override
  double get speedBoostRate => s.speedBoostRate;
  @override
  Future<void> setSpeedBoostRate(double value) => s.setSpeedBoostRate(value);
  @override
  int get skipSeconds => s.skipSeconds;
  @override
  Future<void> setSkipSeconds(int value) => s.setSkipSeconds(value);
  @override
  bool get autoFullscreenEnabled => s.autoFullscreenEnabled;
  @override
  Future<void> setAutoFullscreenEnabled(bool value) => s.setAutoFullscreenEnabled(value);
  @override
  bool get chapterMarkersEnabled => s.chapterMarkersEnabled;
  @override
  Future<void> setChapterMarkersEnabled(bool value) => s.setChapterMarkersEnabled(value);
  @override
  int get precacheBufferSizeMb => s.precacheBufferSizeMb;
  @override
  Future<void> setPrecacheBufferSizeMb(int value) => s.setPrecacheBufferSizeMb(value);
  @override
  String? get screenshotSaveDirectory => s.screenshotSaveDirectory;
  @override
  Future<void> setScreenshotSaveDirectory(String value) => s.setScreenshotSaveDirectory(value);
  @override
  bool get screenshotCaptureIncludesSubtitles => s.screenshotCaptureIncludesSubtitles;
  @override
  Future<void> setScreenshotCaptureIncludesSubtitles(bool value) =>
      s.setScreenshotCaptureIncludesSubtitles(value);
  @override
  bool get screenshotCaptureIncludesDanmaku => s.screenshotCaptureIncludesDanmaku;
  @override
  Future<void> setScreenshotCaptureIncludesDanmaku(bool value) =>
      s.setScreenshotCaptureIncludesDanmaku(value);
  @override
  bool get screenshotCropLetterbox => s.screenshotCropLetterbox;
  @override
  Future<void> setScreenshotCropLetterbox(bool value) => s.setScreenshotCropLetterbox(value);
  @override
  ScreenshotFormat get screenshotFormat => s.screenshotFormat;
  @override
  Future<void> setScreenshotFormat(ScreenshotFormat value) => s.setScreenshotFormat(value);
  @override
  ScreenshotQuality get screenshotQuality => s.screenshotQuality;
  @override
  Future<void> setScreenshotQuality(ScreenshotQuality value) => s.setScreenshotQuality(value);
  @override
  double get subtitleScale => s.subtitleScale;
  @override
  Future<void> setSubtitleScale(double value) => s.setSubtitleScale(value);
  @override
  double get subtitlePosition => s.subtitlePosition;
  @override
  Future<void> setSubtitlePosition(double value) => s.setSubtitlePosition(value);
  @override
  double get subtitleBorderSize => s.subtitleBorderSize;
  @override
  Future<void> setSubtitleBorderSize(double value) => s.setSubtitleBorderSize(value);
  @override
  double get subtitleShadowOffset => s.subtitleShadowOffset;
  @override
  Future<void> setSubtitleShadowOffset(double value) => s.setSubtitleShadowOffset(value);
  @override
  String get subtitleFontName => s.subtitleFontName;
  @override
  Future<void> setSubtitleFontName(String value) => s.setSubtitleFontName(value);
  @override
  Future<List<String>> listSubtitleFonts() => s.listSubtitleFonts();
  @override
  SubtitleStyleOverrideMode get subtitleOverrideMode => s.subtitleOverrideMode;
  @override
  Future<void> setSubtitleOverrideMode(SubtitleStyleOverrideMode value) =>
      s.setSubtitleOverrideMode(value);
  @override
  Future<void> resetSubtitleStyle() => s.moResetSubtitleStyle();
  @override
  bool get spoilerPreventionEnabled => s.spoilerPreventionEnabled;
  @override
  bool get spoilerAiDebugPrintResponse => s.spoilerAiDebugPrintResponse;
  @override
  Future<void> setSpoilerAiDebugPrintResponse(bool value) =>
      s.setSpoilerAiDebugPrintResponse(value);

  @override
  bool get danmakuVisible => s.danmakuVisible;
  @override
  Future<void> setDanmakuVisible(bool value) => s.setDanmakuVisible(value);
  @override
  double get danmakuOpacity => s.danmakuOpacity;
  @override
  Future<void> setDanmakuOpacity(double value) => s.setDanmakuOpacity(value);
  @override
  double get danmakuFontSize =>
      s.danmakuFontSize <= 0 ? s.actualDanmakuFontSize : s.danmakuFontSize;
  @override
  Future<void> setDanmakuFontSize(double value) =>
      s.setDanmakuFontSize(value, commit: true);
  @override
  double get danmakuSpeedMultiplier => s.danmakuSpeedMultiplier;
  @override
  Future<void> setDanmakuSpeedMultiplier(double value) =>
      s.setDanmakuSpeedMultiplier(value);
  @override
  double get danmakuDisplayArea => s.danmakuDisplayArea;
  @override
  Future<void> setDanmakuDisplayArea(double value) => s.setDanmakuDisplayArea(value);
  @override
  bool get blockTopDanmaku => s.blockTopDanmaku;
  @override
  Future<void> setBlockTopDanmaku(bool value) => s.setBlockTopDanmaku(value);
  @override
  bool get blockBottomDanmaku => s.blockBottomDanmaku;
  @override
  Future<void> setBlockBottomDanmaku(bool value) => s.setBlockBottomDanmaku(value);
  @override
  bool get blockScrollDanmaku => s.blockScrollDanmaku;
  @override
  Future<void> setBlockScrollDanmaku(bool value) => s.setBlockScrollDanmaku(value);
  @override
  bool get mergeDanmaku => s.mergeDanmaku;
  @override
  Future<void> setMergeDanmaku(bool value) => s.setMergeDanmaku(value);
  @override
  bool get danmakuStacking => s.danmakuStacking;
  @override
  Future<void> setDanmakuStacking(bool value) => s.setDanmakuStacking(value);
  @override
  double get danmakuRowGap => s.danmakuDfmPlusTrackGap;
  @override
  Future<void> setDanmakuRowGap(double value) => s.setDanmakuDfmPlusTrackGap(value);
  @override
  String get danmakuFontFamily => s.danmakuFontFamily;
  @override
  Future<void> setDanmakuFontFamily(String value) => s.setDanmakuFontFamily(value);
  @override
  MoDanmakuOutline get danmakuOutline =>
      MoDanmakuOutline.of(s.danmakuOutlineStyle, s.next2DanmakuOutlineWidth, s.danmakuShadowStyle);
  @override
  Future<void> setDanmakuOutline(MoDanmakuOutline value) =>
      s.moSetDanmakuOutline(value.style, value.width, value.shadowStyle);
  @override
  List<String> get danmakuBlockWords => List<String>.of(s.danmakuBlockWords);
  @override
  Future<void> setDanmakuBlockWords(List<String> words) async {
    final current = List<String>.of(s.danmakuBlockWords);
    for (final w in current) {
      if (!words.contains(w)) await s.removeDanmakuBlockWord(w);
    }
    for (final w in words) {
      if (!current.contains(w)) await s.addDanmakuBlockWord(w);
    }
  }
}
