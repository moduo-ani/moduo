import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/models/playback_detail_context.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/player/ui/mo_playlist_view.dart';
import 'package:nipaplay/player_abstraction/player_abstraction.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/themes/nipaplay/widgets/playlist_menu.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 摩多播放层用到的播放状态和动作。
///
/// 播放逻辑全在底座的 `VideoPlayerState` 里（[MoVideoPlayerModel] 原样转过去），
/// 界面只通过这个接口读写，方便 widget 测试用假的实现。名字尽量和
/// `VideoPlayerState` 上的一样。
abstract class MoPlayerModel implements Listenable {
  bool get hasVideo;
  PlayerStatus get status;
  bool get showControls;
  void setShowControls(bool value);
  bool get isFullscreen;
  Future<void> toggleFullscreen();

  /// 在全屏里或正在切进全屏；退出全屏（动画中途按的也算数）。
  bool get moFullscreenOrEntering;
  Future<void> moExitFullscreen();
  void togglePlayPause();

  String? get currentVideoPath;
  int? get animeId;
  String? get animeTitle;
  String? get episodeTitle;

  ValueListenable<double> get playbackTimeMs;
  Duration get duration;
  Duration get position;
  double get progress;
  double get bufferedProgress;
  void seekTo(Duration position);

  List<PlayerChapter> get chapters;
  bool get chapterMarkersEnabled;
  Iterable<SkipSegment> get moSkipSegments;
  SkipSegment? get activeSkipSegment;
  bool get hasActiveSkipSegment;
  Future<void> skipCurrentSegment();

  bool get isTimelinePreviewAvailable;
  int? getTimelinePreviewBucket(Duration time);
  Future<String?> getTimelinePreview(Duration time);

  double get playbackRate;
  Future<void> setPlaybackRate(double rate);
  double get speedBoostRate;
  bool get isSpeedBoostActive;

  bool get canPlayPreviousEpisode;
  bool get canPlayNextEpisode;

  /// 下一集是哪一个（下一集提前提示的卡片用）；没有下一集返回 null。
  Future<MoNextEpisodePreview?> moPeekNextEpisode();
  Future<void> playPreviousEpisode();
  Future<void> playNextEpisode();

  /// 0 到 1。
  double get currentSystemVolume;
  void setVolume(double level);
  Future<bool> moToggleMute();

  Future<String?> captureScreenshot();

  /// 截图带不带字幕。记住上次选的，对所有视频生效；截图键和 `Ctrl S` 都用它（底座的
  /// 「截图包含字幕」那个值，存在偏好里）。
  bool get screenshotIncludesSubtitles;
  Future<void> setScreenshotIncludesSubtitles(bool value);

  /// 当前内核能不能截到字幕（Erika 不能）。不能时菜单里「带字幕」置灰、按不带字幕截，但不改用户存下的
  /// 选择。
  bool get screenshotSubtitlesSupported;

  // 字幕
  PlayerMediaInfo get mediaInfo;
  Future<List<MoSubtitlePref>> moSubtitleOptions();
  MoSubtitlePref moCurrentSubtitlePref();

  /// 现在实际显示的字幕（mpv 接管时照 mpv 的 sid），菜单标「当前」用。
  Future<MoSubtitlePref> moLiveSubtitlePref();
  bool get moSubtitlesVisible;
  Future<void> moApplySubtitlePref(MoSubtitlePref pref);
  void moRememberSubtitleState([MoSubtitlePref? applied]);
  Future<bool> moToggleSubtitles();
  double get moCurrentSubtitleDelay;
  Future<double> moAdjustSubtitleDelay(double delta);
  void forceSetExternalSubtitle(String path);

  // 音轨
  List<int> get activeAudioTracks;

  /// 音轨菜单的列表（mpv 接管时照 mpv 的 track-list 和 aid），序号给 [moSelectAudioTrack]。
  Future<List<MoAudioOption>> moAudioOptions();
  void moSelectAudioTrack(int index);

  // 画面和播放设置
  bool get supportsVideoAspectModes;
  VideoAspectMode get videoAspectMode;
  Future<void> setVideoAspectMode(VideoAspectMode mode);
  bool get useHardwareDecoder;
  Future<void> setHardwareDecoderEnabled(bool enabled);
  bool get introSkipEnabled;
  Future<void> setIntroSkipEnabled(bool enabled);
  PlaybackEndAction get playbackEndAction;
  Future<void> setPlaybackEndAction(PlaybackEndAction action);
  double get seekStepSeconds;
  Future<void> setSeekStepSeconds(double seconds);

  /// 播放内核的实时属性（libmpv），读不到为 null。
  Future<String?> getLiveProperty(String name);
  String get kernelName;

  // 字幕样式
  double get subtitleScale;
  Future<void> setSubtitleScale(double scale);
  double get subtitlePosition;
  Future<void> setSubtitlePosition(double position);
  double get subtitleBorderSize;
  Future<void> setSubtitleBorderSize(double value);
  double get subtitleShadowOffset;
  Future<void> setSubtitleShadowOffset(double value);
  String get subtitleFontName;
  Future<void> setSubtitleFontName(String name);
  Future<List<String>> listSubtitleFonts();
  SubtitleStyleOverrideMode get subtitleOverrideMode;
  Future<void> setSubtitleOverrideMode(SubtitleStyleOverrideMode mode);
  Future<void> moResetSubtitleStyle();

  // 弹幕（只有本地弹幕）
  bool get danmakuVisible;
  Future<void> setDanmakuVisible(bool visible);

  /// 控制条的弹幕键：切换显示并出 OSD（和 `D` 键一样）。
  Future<void> moToggleDanmaku();

  /// 「显示」四项（面板和设置 › 弹幕是同一份）。字号 0 表示跟着默认，这里给的是实际字号。
  double get danmakuOpacity;
  Future<void> setDanmakuOpacity(double value);
  double get danmakuFontSize;
  Future<void> setDanmakuFontSize(double value);
  double get danmakuSpeedMultiplier;
  Future<void> setDanmakuSpeedMultiplier(double value);
  double get danmakuDisplayArea;
  Future<void> setDanmakuDisplayArea(double value);

  /// 「类型」：三种各自屏蔽没有。
  bool get blockScrollDanmaku;
  Future<void> setBlockScrollDanmaku(bool value);
  bool get blockTopDanmaku;
  Future<void> setBlockTopDanmaku(bool value);
  bool get blockBottomDanmaku;
  Future<void> setBlockBottomDanmaku(bool value);

  /// 现在加载着的弹幕轨道（同名文件、手动打开的文件各一条）。
  List<MoDanmakuTrack> get moDanmakuTracks;
  void toggleDanmakuTrack(String trackId, bool enabled);

  /// 弹幕整体推后多少秒（负数是提前），和字幕延迟同一个方向。
  double get moDanmakuDelay;
  void moSetDanmakuDelay(double seconds);

  /// 「打开弹幕文件…」：加成一条新轨道，返回条数；读不出来时抛出。
  Future<int> moLoadDanmakuFile(String path);

  /// 重新取这一集的在线弹幕（面板里的「重试」）。
  void moRefreshOnlineDanmaku();

  /// 选集面板的内容：读剧集、切集用底座的 `PlaylistMenu`。
  Widget buildPlaylist({
    required VoidCallback onClose,
    required Widget Function(BuildContext context, MoPlaylistView view) builder,
  });
}

/// 正式的实现：全部转给底座的 `VideoPlayerState`。
class MoVideoPlayerModel implements MoPlayerModel {
  MoVideoPlayerModel(this.state);

  final VideoPlayerState state;

  @override
  void addListener(VoidCallback listener) => state.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => state.removeListener(listener);

  @override
  bool get hasVideo => state.hasVideo;
  @override
  PlayerStatus get status => state.status;
  @override
  bool get showControls => state.showControls;
  @override
  void setShowControls(bool value) => state.setShowControls(value);
  @override
  bool get isFullscreen => state.isFullscreen;
  @override
  Future<void> toggleFullscreen() => state.toggleFullscreen();
  @override
  bool get moFullscreenOrEntering => state.moFullscreenOrEntering;
  @override
  Future<void> moExitFullscreen() => state.moExitFullscreen();
  @override
  void togglePlayPause() => state.togglePlayPause();

  @override
  String? get currentVideoPath => state.currentVideoPath;
  @override
  int? get animeId => state.animeId;
  @override
  String? get animeTitle => state.animeTitle;
  @override
  String? get episodeTitle => state.episodeTitle;

  @override
  ValueListenable<double> get playbackTimeMs => state.playbackTimeMs;
  @override
  Duration get duration => state.duration;
  @override
  Duration get position => state.position;
  @override
  double get progress => state.progress;
  @override
  double get bufferedProgress => state.bufferedProgress;
  @override
  void seekTo(Duration position) => state.seekTo(position);

  @override
  List<PlayerChapter> get chapters => state.chapters;
  @override
  bool get chapterMarkersEnabled => state.chapterMarkersEnabled;
  @override
  Iterable<SkipSegment> get moSkipSegments => state.moSkipSegments;
  @override
  SkipSegment? get activeSkipSegment => state.activeSkipSegment;
  @override
  bool get hasActiveSkipSegment => state.hasActiveSkipSegment;
  @override
  Future<void> skipCurrentSegment() => state.skipCurrentSegment();

  @override
  bool get isTimelinePreviewAvailable => state.isTimelinePreviewAvailable;
  @override
  int? getTimelinePreviewBucket(Duration time) =>
      state.getTimelinePreviewBucket(time);
  @override
  Future<String?> getTimelinePreview(Duration time) =>
      state.getTimelinePreview(time);

  @override
  double get playbackRate => state.playbackRate;
  @override
  Future<void> setPlaybackRate(double rate) => state.setPlaybackRate(rate);
  @override
  double get speedBoostRate => state.speedBoostRate;
  @override
  bool get isSpeedBoostActive => state.isSpeedBoostActive;

  @override
  bool get canPlayPreviousEpisode => state.canPlayPreviousEpisode;
  @override
  bool get canPlayNextEpisode => state.canPlayNextEpisode;
  @override
  Future<MoNextEpisodePreview?> moPeekNextEpisode() async {
    final result = await state.resolvePlaylistCursor();
    if (result is! PlaylistHasNext) return null;
    final episode = result.episode;
    return MoNextEpisodePreview(
      path: episode.videoPath,
      title: episode.title,
      animeId: episode.animeId ?? episode.historyItem?.animeId,
    );
  }
  @override
  Future<void> playPreviousEpisode() => state.playPreviousEpisode();
  @override
  Future<void> playNextEpisode() => state.playNextEpisode();

  @override
  double get currentSystemVolume => state.currentSystemVolume;

  /// 底座没有直接设音量的公开方法，用加减音量走到目标值（会记住音量）。
  @override
  void setVolume(double level) {
    final delta = level.clamp(0.0, 1.0) - state.currentSystemVolume;
    if (delta.abs() < 0.005) return;
    if (delta > 0) {
      state.increaseVolume(step: delta);
    } else {
      state.decreaseVolume(step: -delta);
    }
  }

  @override
  Future<bool> moToggleMute() => state.moToggleMute();

  @override
  Future<String?> captureScreenshot() =>
      state.captureScreenshot(includeSubtitles: screenshotSubtitlesSupported ? null : false);

  @override
  bool get screenshotSubtitlesSupported => moScreenshotSubtitlesSupported();

  @override
  bool get screenshotIncludesSubtitles => state.screenshotCaptureIncludesSubtitles;
  @override
  Future<void> setScreenshotIncludesSubtitles(bool value) => state.setScreenshotCaptureIncludesSubtitles(value);

  @override
  PlayerMediaInfo get mediaInfo => state.player.mediaInfo;
  @override
  Future<List<MoSubtitlePref>> moSubtitleOptions() => state.moSubtitleOptions();
  @override
  MoSubtitlePref moCurrentSubtitlePref() => state.moCurrentSubtitlePref();

  @override
  Future<MoSubtitlePref> moLiveSubtitlePref() => state.moLiveSubtitlePref();
  @override
  bool get moSubtitlesVisible => state.moSubtitlesVisible;
  @override
  Future<void> moApplySubtitlePref(MoSubtitlePref pref) =>
      state.moApplySubtitlePref(pref);
  @override
  void moRememberSubtitleState([MoSubtitlePref? applied]) => state.moRememberSubtitleState(applied);
  @override
  Future<bool> moToggleSubtitles() => state.moToggleSubtitles();
  @override
  double get moCurrentSubtitleDelay => state.moCurrentSubtitleDelay;
  @override
  Future<double> moAdjustSubtitleDelay(double delta) =>
      state.moAdjustSubtitleDelay(delta);
  @override
  void forceSetExternalSubtitle(String path) =>
      state.forceSetExternalSubtitle(path);

  @override
  List<int> get activeAudioTracks => state.player.activeAudioTracks;
  @override
  void moSelectAudioTrack(int index) => state.moSelectAudioTrack(index);

  @override
  Future<List<MoAudioOption>> moAudioOptions() => state.moAudioOptions();

  @override
  bool get supportsVideoAspectModes => state.supportsVideoAspectModes;
  @override
  VideoAspectMode get videoAspectMode => state.videoAspectMode;
  @override
  Future<void> setVideoAspectMode(VideoAspectMode mode) =>
      state.setVideoAspectMode(mode);
  @override
  bool get useHardwareDecoder => state.useHardwareDecoder;
  @override
  Future<void> setHardwareDecoderEnabled(bool enabled) =>
      state.setHardwareDecoderEnabled(enabled);
  @override
  bool get introSkipEnabled => state.introSkipEnabled;
  @override
  Future<void> setIntroSkipEnabled(bool enabled) =>
      state.setIntroSkipEnabled(enabled);
  @override
  PlaybackEndAction get playbackEndAction => state.playbackEndAction;
  @override
  Future<void> setPlaybackEndAction(PlaybackEndAction action) =>
      state.setPlaybackEndAction(action);
  @override
  double get seekStepSeconds => state.seekStepSeconds;
  @override
  Future<void> setSeekStepSeconds(double seconds) =>
      state.setSeekStepSeconds(seconds);

  @override
  Future<String?> getLiveProperty(String name) =>
      state.player.getLiveProperty(name);
  @override
  String get kernelName => state.player.getPlayerKernelName();

  @override
  double get subtitleScale => state.subtitleScale;
  @override
  Future<void> setSubtitleScale(double scale) => state.setSubtitleScale(scale);
  @override
  double get subtitlePosition => state.subtitlePosition;
  @override
  Future<void> setSubtitlePosition(double position) =>
      state.setSubtitlePosition(position);
  @override
  double get subtitleBorderSize => state.subtitleBorderSize;
  @override
  Future<void> setSubtitleBorderSize(double value) =>
      state.setSubtitleBorderSize(value);
  @override
  double get subtitleShadowOffset => state.subtitleShadowOffset;
  @override
  Future<void> setSubtitleShadowOffset(double value) =>
      state.setSubtitleShadowOffset(value);
  @override
  String get subtitleFontName => state.subtitleFontName;
  @override
  Future<void> setSubtitleFontName(String name) =>
      state.setSubtitleFontName(name);
  @override
  Future<List<String>> listSubtitleFonts() => state.listSubtitleFonts();
  @override
  SubtitleStyleOverrideMode get subtitleOverrideMode =>
      state.subtitleOverrideMode;
  @override
  Future<void> setSubtitleOverrideMode(SubtitleStyleOverrideMode mode) =>
      state.setSubtitleOverrideMode(mode);
  @override
  Future<void> moResetSubtitleStyle() => state.moResetSubtitleStyle();

  @override
  bool get danmakuVisible => state.danmakuVisible;
  @override
  Future<void> setDanmakuVisible(bool visible) => state.setDanmakuVisible(visible);
  @override
  Future<void> moToggleDanmaku() => state.moToggleDanmakuVisible();
  @override
  double get danmakuOpacity => state.danmakuOpacity;
  @override
  Future<void> setDanmakuOpacity(double value) => state.setDanmakuOpacity(value);
  @override
  double get danmakuFontSize =>
      state.danmakuFontSize <= 0 ? state.actualDanmakuFontSize : state.danmakuFontSize;
  @override
  Future<void> setDanmakuFontSize(double value) =>
      state.setDanmakuFontSize(value, commit: true);
  @override
  double get danmakuSpeedMultiplier => state.danmakuSpeedMultiplier;
  @override
  Future<void> setDanmakuSpeedMultiplier(double value) =>
      state.setDanmakuSpeedMultiplier(value);
  @override
  double get danmakuDisplayArea => state.danmakuDisplayArea;
  @override
  Future<void> setDanmakuDisplayArea(double value) => state.setDanmakuDisplayArea(value);
  @override
  bool get blockScrollDanmaku => state.blockScrollDanmaku;
  @override
  Future<void> setBlockScrollDanmaku(bool value) => state.setBlockScrollDanmaku(value);
  @override
  bool get blockTopDanmaku => state.blockTopDanmaku;
  @override
  Future<void> setBlockTopDanmaku(bool value) => state.setBlockTopDanmaku(value);
  @override
  bool get blockBottomDanmaku => state.blockBottomDanmaku;
  @override
  Future<void> setBlockBottomDanmaku(bool value) => state.setBlockBottomDanmaku(value);
  @override
  List<MoDanmakuTrack> get moDanmakuTracks => moDanmakuTracksOf(
      state.danmakuTracks, state.danmakuTrackEnabled);
  @override
  void toggleDanmakuTrack(String trackId, bool enabled) =>
      state.toggleDanmakuTrack(trackId, enabled);
  @override
  double get moDanmakuDelay => -state.manualDanmakuOffset;
  @override
  void moSetDanmakuDelay(double seconds) =>
      state.setManualDanmakuOffset(-seconds);
  @override
  Future<int> moLoadDanmakuFile(String path) => state.moLoadDanmakuFile(path);
  @override
  void moRefreshOnlineDanmaku() => state.moRefreshOnlineDanmaku();

  @override
  Widget buildPlaylist({
    required VoidCallback onClose,
    required Widget Function(BuildContext context, MoPlaylistView view) builder,
  }) {
    return PlaylistMenu(onClose: onClose, moBuilder: builder);
  }
}

/// 一条弹幕轨道（播放面板「弹幕」页签的一行）。
@immutable
class MoDanmakuTrack {
  const MoDanmakuTrack({
    required this.id,
    required this.name,
    required this.count,
    required this.enabled,
    this.auto = false,
  });

  final String id;

  /// 文件名（带扩展名）；没有文件的轨道是轨道名。
  final String name;
  final int count;
  final bool enabled;

  /// 打开视频时自动载入的（同名文件），第二行写「自动载入」。
  final bool auto;
}

/// 轨道的文件名：有文件路径时取最后一段（WebDAV 路径里的转义解开），否则用轨道名。
String? _moTrackFileName(Map<String, dynamic> track) {
  final path = (track['filePath'] as String?)?.trim() ?? '';
  if (path.isNotEmpty) {
    final last = path.split(RegExp(r'[\\/]')).last;
    try {
      return Uri.decodeComponent(last);
    } catch (_) {
      return last;
    }
  }
  final name = (track['name'] as String?)?.trim() ?? '';
  return name.isEmpty ? null : name;
}

/// 底座的轨道表换成界面用的行。时间轴告知轨道（摩多默认关）不列。
List<MoDanmakuTrack> moDanmakuTracksOf(
    Map<String, Map<String, dynamic>> tracks, Map<String, bool> enabled) {
  return <MoDanmakuTrack>[
    for (final entry in tracks.entries)
      if (entry.key != 'timeline')
        MoDanmakuTrack(
          id: entry.key,
          name: _moTrackFileName(entry.value) ?? entry.key,
          count: (entry.value['count'] as num?)?.toInt() ?? 0,
          enabled: enabled[entry.key] ?? true,
          auto: entry.value['moAuto'] == true,
        ),
  ];
}

/// 当前内核能不能截到字幕：Erika 不能（设置页里「截图里带上字幕」原来在 Erika 下也是灰的）。
bool moScreenshotSubtitlesSupported() => PlayerFactory.getKernelType() != PlayerKernelType.erika;
