import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_settings_tab.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_danmaku_page.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_playlist_view.dart';
import 'package:nipaplay/player_abstraction/player_abstraction.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';

// ----------------------------------------------------------------- 假对象

class _FakeModel extends ChangeNotifier implements MoPlayerModel {
  final ValueNotifier<double> timeMs = ValueNotifier<double>(767000);
  bool fullscreen = false;
  int fullscreenToggles = 0;
  bool controlsVisible = true;
  PlayerStatus statusValue = PlayerStatus.playing;
  double rate = 1.0;
  SkipSegment? skipSegment;
  List<int> audioTracks = <int>[0];
  MoSubtitlePref subtitle =
      const MoSubtitlePref.embedded(MoTrackPref(index: 0, language: 'chi'));
  double volume = 0.65;

  @override
  final PlayerMediaInfo mediaInfo = PlayerMediaInfo(
    duration: 1420000,
    subtitle: <PlayerSubtitleStreamInfo>[
      PlayerSubtitleStreamInfo(
        title: '晨星字幕组',
        language: 'chi',
        metadata: const <String, String>{'codec': 'ass'},
        rawRepresentation: '',
      ),
    ],
    audio: <PlayerAudioStreamInfo>[
      PlayerAudioStreamInfo(
        codec: PlayerAudioCodecParams(name: 'flac', channels: 2),
        language: 'jpn',
        rawRepresentation: '',
      ),
      PlayerAudioStreamInfo(
        codec: PlayerAudioCodecParams(name: 'aac', channels: 2),
        language: 'jpn',
        title: '评论音轨',
        rawRepresentation: '',
      ),
    ],
  );

  @override
  bool get hasVideo => true;
  @override
  PlayerStatus get status => statusValue;
  @override
  bool get showControls => controlsVisible;
  @override
  void setShowControls(bool value) {
    controlsVisible = value;
    notifyListeners();
  }

  @override
  bool get isFullscreen => fullscreen;
  @override
  Future<void> toggleFullscreen() async {
    fullscreenToggles++;
    fullscreen = !fullscreen;
    notifyListeners();
  }

  /// 正在切进全屏（动画中途）。
  bool enteringFullscreen = false;
  @override
  bool get moFullscreenOrEntering => fullscreen || enteringFullscreen;
  @override
  Future<void> moExitFullscreen() async {
    if (enteringFullscreen) {
      enteringFullscreen = false;
      notifyListeners();
      return;
    }
    if (fullscreen) await toggleFullscreen();
  }

  @override
  void togglePlayPause() {
    statusValue = statusValue == PlayerStatus.playing
        ? PlayerStatus.paused
        : PlayerStatus.playing;
    notifyListeners();
  }

  @override
  String? get currentVideoPath => r'D:\anime\星屑邮局\星屑邮局 08.mkv';
  @override
  int? get animeId => null;
  @override
  String? get animeTitle => '星屑邮局';
  @override
  String? get episodeTitle => '没有地址的明信片';

  @override
  ValueListenable<double> get playbackTimeMs => timeMs;
  @override
  Duration get duration => const Duration(minutes: 23, seconds: 40);
  @override
  Duration get position => Duration(milliseconds: timeMs.value.round());
  @override
  double get progress => position.inMilliseconds / duration.inMilliseconds;
  @override
  double get bufferedProgress => 0.71;
  @override
  void seekTo(Duration position) {
    timeMs.value = position.inMilliseconds.toDouble();
  }

  @override
  List<PlayerChapter> get chapters => const <PlayerChapter>[];
  @override
  bool get chapterMarkersEnabled => true;
  @override
  Iterable<SkipSegment> get moSkipSegments =>
      skipSegment == null ? const <SkipSegment>[] : <SkipSegment>[skipSegment!];
  @override
  SkipSegment? get activeSkipSegment => skipSegment;
  @override
  bool get hasActiveSkipSegment => skipSegment != null;
  @override
  Future<void> skipCurrentSegment() async {}

  @override
  bool get isTimelinePreviewAvailable => false;
  @override
  int? getTimelinePreviewBucket(Duration time) => null;
  @override
  Future<String?> getTimelinePreview(Duration time) async => null;

  @override
  double get playbackRate => rate;
  @override
  Future<void> setPlaybackRate(double value) async {
    rate = value;
    notifyListeners();
  }

  @override
  double get speedBoostRate => 3.0;
  @override
  bool get isSpeedBoostActive => false;

  @override
  bool get canPlayPreviousEpisode => true;
  @override
  bool get canPlayNextEpisode => true;
  @override
  Future<void> playPreviousEpisode() async {}
  @override
  Future<void> playNextEpisode() async {}
  @override
  Future<MoNextEpisodePreview?> moPeekNextEpisode() async => null;

  @override
  double get currentSystemVolume => volume;
  @override
  void setVolume(double level) {
    volume = level;
    notifyListeners();
  }

  @override
  Future<bool> moToggleMute() async => false;
  @override
  Future<String?> captureScreenshot() async {
    screenshots.add(screenshotSubs);
    return null;
  }

  final List<bool> screenshots = <bool>[];
  bool screenshotSubs = true;
  bool screenshotSubsSupported = true;
  @override
  bool get screenshotSubtitlesSupported => screenshotSubsSupported;
  @override
  bool get screenshotIncludesSubtitles => screenshotSubs;
  @override
  Future<void> setScreenshotIncludesSubtitles(bool value) async {
    screenshotSubs = value;
    notifyListeners();
  }

  @override
  Future<List<MoSubtitlePref>> moSubtitleOptions() async => <MoSubtitlePref>[
        const MoSubtitlePref.off(),
        const MoSubtitlePref.embedded(MoTrackPref(index: 0, language: 'chi')),
      ];
  @override
  MoSubtitlePref moCurrentSubtitlePref() => subtitle;
  @override
  Future<MoSubtitlePref> moLiveSubtitlePref() async => subtitle;
  @override
  bool get moSubtitlesVisible => subtitle.kind != MoSubtitleKind.off;
  @override
  Future<void> moApplySubtitlePref(MoSubtitlePref pref) async {
    subtitle = pref;
    notifyListeners();
  }

  @override
  void moRememberSubtitleState([MoSubtitlePref? applied]) {}
  @override
  Future<bool> moToggleSubtitles() async => moSubtitlesVisible;
  @override
  double get moCurrentSubtitleDelay => 0.2;
  @override
  Future<double> moAdjustSubtitleDelay(double delta) async => 0.2 + delta;
  @override
  void forceSetExternalSubtitle(String path) {}

  @override
  List<int> get activeAudioTracks => audioTracks;
  @override
  Future<List<MoAudioOption>> moAudioOptions() async {
    final tracks = mediaInfo.audio ?? const [];
    return [
      for (var i = 0; i < tracks.length; i++)
        MoAudioOption(
          index: i,
          title: tracks[i].title,
          language: tracks[i].language,
          codec: tracks[i].codec.name,
          channels: tracks[i].codec.channels,
          external: tracks[i].isExternal,
          active: (audioTracks.isEmpty ? 0 : audioTracks.first) == i,
        ),
    ];
  }
  @override
  void moSelectAudioTrack(int index) {
    audioTracks = <int>[index];
    notifyListeners();
  }

  @override
  bool get supportsVideoAspectModes => true;
  @override
  VideoAspectMode get videoAspectMode => VideoAspectMode.contain;
  @override
  Future<void> setVideoAspectMode(VideoAspectMode mode) async {}
  @override
  bool get useHardwareDecoder => true;
  @override
  Future<void> setHardwareDecoderEnabled(bool enabled) async {}
  @override
  bool get introSkipEnabled => false;
  @override
  Future<void> setIntroSkipEnabled(bool enabled) async {}
  @override
  PlaybackEndAction get playbackEndAction => PlaybackEndAction.autoNext;
  @override
  Future<void> setPlaybackEndAction(PlaybackEndAction action) async {}
  @override
  double get seekStepSeconds => 5;
  @override
  Future<void> setSeekStepSeconds(double seconds) async {}

  @override
  Future<String?> getLiveProperty(String name) async => null;
  @override
  String get kernelName => 'Media Kit';

  @override
  double get subtitleScale => 1.0;
  @override
  Future<void> setSubtitleScale(double scale) async {}
  @override
  double get subtitlePosition => 95;
  @override
  Future<void> setSubtitlePosition(double position) async {}
  @override
  double get subtitleBorderSize => 2.0;
  @override
  Future<void> setSubtitleBorderSize(double value) async {}
  @override
  double get subtitleShadowOffset => 1.0;
  @override
  Future<void> setSubtitleShadowOffset(double value) async {}
  @override
  String get subtitleFontName => '';
  @override
  Future<void> setSubtitleFontName(String name) async {}
  @override
  Future<List<String>> listSubtitleFonts() async => const <String>[];
  @override
  SubtitleStyleOverrideMode get subtitleOverrideMode =>
      SubtitleStyleOverrideMode.auto;
  @override
  Future<void> setSubtitleOverrideMode(SubtitleStyleOverrideMode mode) async {}
  @override
  Future<void> moResetSubtitleStyle() async {}

  // 弹幕
  bool danmakuShown = true;
  List<MoDanmakuTrack> danmakuTracks = <MoDanmakuTrack>[];
  double danmakuDelay = 0;
  final List<String> loadedDanmakuFiles = <String>[];
  @override
  bool get danmakuVisible => danmakuShown;
  @override
  Future<void> setDanmakuVisible(bool visible) async {
    danmakuShown = visible;
    notifyListeners();
  }

  int danmakuToggles = 0;
  double danmakuOpacityValue = 1.0;
  double danmakuFontValue = 25;
  double danmakuSpeedValue = 1.0;
  double danmakuAreaValue = 1.0;
  @override
  Future<void> moToggleDanmaku() async {
    danmakuToggles++;
    await setDanmakuVisible(!danmakuShown);
  }

  @override
  double get danmakuOpacity => danmakuOpacityValue;
  @override
  Future<void> setDanmakuOpacity(double value) async {
    danmakuOpacityValue = value;
    notifyListeners();
  }

  @override
  double get danmakuFontSize => danmakuFontValue;
  @override
  Future<void> setDanmakuFontSize(double value) async {
    danmakuFontValue = value;
    notifyListeners();
  }

  @override
  double get danmakuSpeedMultiplier => danmakuSpeedValue;
  @override
  Future<void> setDanmakuSpeedMultiplier(double value) async {
    danmakuSpeedValue = value;
    notifyListeners();
  }

  @override
  double get danmakuDisplayArea => danmakuAreaValue;
  @override
  Future<void> setDanmakuDisplayArea(double value) async {
    danmakuAreaValue = value;
    notifyListeners();
  }

  @override
  bool blockScrollDanmaku = false;
  @override
  Future<void> setBlockScrollDanmaku(bool value) async {
    blockScrollDanmaku = value;
    notifyListeners();
  }

  @override
  bool blockTopDanmaku = false;
  @override
  Future<void> setBlockTopDanmaku(bool value) async {
    blockTopDanmaku = value;
    notifyListeners();
  }

  @override
  bool blockBottomDanmaku = true;
  @override
  Future<void> setBlockBottomDanmaku(bool value) async {
    blockBottomDanmaku = value;
    notifyListeners();
  }

  @override
  List<MoDanmakuTrack> get moDanmakuTracks => danmakuTracks;
  @override
  void toggleDanmakuTrack(String trackId, bool enabled) {
    danmakuTracks = [
      for (final t in danmakuTracks)
        t.id == trackId
            ? MoDanmakuTrack(id: t.id, name: t.name, count: t.count, enabled: enabled, auto: t.auto)
            : t,
    ];
    notifyListeners();
  }

  @override
  double get moDanmakuDelay => danmakuDelay;
  @override
  void moSetDanmakuDelay(double seconds) {
    danmakuDelay = seconds;
    notifyListeners();
  }

  @override
  void moRefreshOnlineDanmaku() => onlineRetries++;
  int onlineRetries = 0;
  @override
  Future<int> moLoadDanmakuFile(String path) async {
    loadedDanmakuFiles.add(path);
    if (path.endsWith('.bad')) throw const FormatException('bad');
    if (path.endsWith('.empty')) throw const MoDanmakuFileEmpty();
    return 42;
  }

  @override
  Widget buildPlaylist({
    required VoidCallback onClose,
    required Widget Function(BuildContext context, MoPlaylistView view) builder,
  }) {
    const paths = <String>['ep07.mkv', 'ep08.mkv', 'ep09.mkv'];
    return Builder(
      builder: (context) => builder(
        context,
        MoPlaylistView(
          loading: false,
          error: null,
          title: '星屑邮局',
          paths: paths,
          displayNameOf: (p) => p,
          isCurrent: (p) => p == 'ep08.mkv',
          remoteHistoryOf: (_) => null,
          play: (_) async => onClose(),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- 测试外壳

class _OverlayHarness extends StatelessWidget {
  const _OverlayHarness({
    required this.videoState,
    required this.controller,
    this.theme,
    this.onLeave,
    this.onCloseVideo,
    this.video,
  });

  final _FakeModel videoState;
  final MoPlayerUiController controller;
  final ThemeData? theme;
  final VoidCallback? onLeave;
  final VoidCallback? onCloseVideo;
  final _VideoGestures? video;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: theme ?? AppTheme.darkTheme(),
      home: Scaffold(
        body: MoPlayerLayerScope(
          topRightReserved: 40,
          playerLayerActive: true,
          onLeave: onLeave,
          onCloseVideo: onCloseVideo,
          child: Stack(
            children: [
              Positioned.fill(
                child: video == null
                    ? const ColoredBox(color: Colors.black)
                    : Listener(
                        onPointerSignal: (_) => video!.wheel++,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => video!.taps++,
                          onDoubleTap: () => video!.doubleTaps++,
                          onSecondaryTap: () => video!.secondaryTaps++,
                          onHorizontalDragStart: (_) => video!.drags++,
                          child: const ColoredBox(color: Colors.black),
                        ),
                      ),
              ),
              MoPlayerOverlay(controller: controller, model: videoState),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底座视频区的手势（`VideoPlayerUI`：点一下暂停、双击全屏、右键菜单、横向拖动快进、滚轮音量）收到了几次。
class _VideoGestures {
  int taps = 0;
  int doubleTaps = 0;
  int secondaryTaps = 0;
  int drags = 0;
  int wheel = 0;
  int get total => taps + doubleTaps + secondaryTaps + drags + wheel;
  @override
  String toString() => 'taps $taps, double $doubleTaps, secondary $secondaryTaps, drags $drags, wheel $wheel';
}

Future<void> _setWindowSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<(MoPlayerUiController, _FakeModel)> _pumpOverlay(
  WidgetTester tester, {
  ThemeData? theme,
  VoidCallback? onLeave,
  VoidCallback? onCloseVideo,
  Size size = const Size(1440, 900),
  _VideoGestures? video,
}) async {
  await _setWindowSize(tester, size);
  final controller = MoPlayerUiController();
  addTearDown(controller.dispose);
  final vs = _FakeModel();
  await tester.pumpWidget(_OverlayHarness(
    videoState: vs,
    controller: controller,
    theme: theme,
    onLeave: onLeave,
    onCloseVideo: onCloseVideo,
    video: video,
  ));
  await tester.pump();
  return (controller, vs);
}

Color? _panelColor(WidgetTester tester, Finder panel) {
  final container = tester.widget<Container>(find
      .descendant(of: panel, matching: find.byType(Container))
      .first);
  final decoration = container.decoration as BoxDecoration?;
  return decoration?.color;
}

// ------------------------------------------------------------------ 测试

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{MoRecognitionSettings.enabledKey: false});
  });

  group('快捷键默认表', () {
    const expected = <String, String>{
      'play_pause': '空格',
      'fullscreen': 'Enter',
      'rewind': '←',
      'forward': '→',
      'seek_backward_large': 'Ctrl+←',
      'seek_forward_large': 'Ctrl+→',
      'volume_up': '↑',
      'volume_down': '↓',
      'toggle_mute': 'M',
      'speed_up': ']',
      'speed_down': '[',
      'speed_reset': '退格',
      'previous_episode': 'PageUp',
      'next_episode': 'PageDown',
      'step_backward': 'Q',
      'step_forward': 'E',
      'skip': 'S',
      'toggle_episode_panel': 'L',
      'cycle_audio_track': 'A',
      'cycle_subtitle_track': 'J',
      'toggle_subtitles': 'V',
      'subtitle_delay_minus': 'Z',
      'subtitle_delay_plus': 'X',
      'subtitle_delay_reset': 'Shift+Z',
      'screenshot': 'Ctrl+S',
      'screenshot_original': 'Ctrl+Shift+S',
      'toggle_always_on_top': 'T',
      'resize_to_video': 'R',
      'toggle_danmaku': 'D',
      'send_danmaku': 'C',
    };

    test('和默认表一致', () {
      for (final entry in expected.entries) {
        expect(moDefaultShortcuts[entry.key], entry.value,
            reason: entry.key);
      }
    });

    test('注册的键没有重复，Shift ←/→ 不再绑动作', () {
      final active = Map<String, String>.of(moDefaultShortcuts)
        ..removeWhere((id, _) => moHiddenHotkeyActions.contains(id));
      final keys = active.values.toList();
      expect(keys.toSet().length, keys.length, reason: '$active');
      expect(keys, isNot(contains('Shift+←')));
      expect(keys, isNot(contains('Shift+→')));
      // Enter 只管全屏（「Enter 执行浮件」作废）。
      expect(active.entries.where((e) => e.value == 'Enter').map((e) => e.key),
          <String>['fullscreen']);
    });

    test('小窗 P 和独立窗口 W 不在设置页、不注册', () {
      expect(moHiddenHotkeyActions,
          containsAll(<String>['toggle_picture_in_picture', 'toggle_detached_player']));
    });

    test('选集面板出现在设置页的快捷键列表里', () {
      expect(moHotkeyActions.map((a) => a.id), contains('toggle_episode_panel'));
    });

    test('界面上的键名写法', () {
      expect(moKeyLabel('PageUp'), 'Page Up');
      expect(moKeyLabel('PageDown'), 'Page Down');
      expect(moKeyLabel('Ctrl+Shift+S'), 'Ctrl Shift S');
      expect(moKeyLabel('空格'), '空格');
    });

    test('改过的键位不动（底座的存法，一个动作一个键）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MoRecognitionSettings.enabledKey: false,
        'keyboard_shortcuts':
            '{"previous_episode":"Ctrl+PageUp","next_episode":"N","play_pause":"K"}',
      });
      await HotkeyService().loadShortcuts();
      expect(HotkeyService().allShortcuts['previous_episode'], 'Ctrl+PageUp');
      expect(HotkeyService().allShortcuts['next_episode'], 'N');
      expect(HotkeyService().allShortcuts['play_pause'], 'K');
      expect(HotkeyService().allShortcuts['toggle_episode_panel'], 'L');
      SharedPreferences.setMockInitialValues(<String, Object>{MoRecognitionSettings.enabledKey: false});
      await HotkeyService().loadShortcuts();
      expect(HotkeyService().allShortcuts['previous_episode'], 'PageUp');
    });
  });

  group('上下集键位的一次性迁移', () {
    test('只有恰好等于旧默认的才改', () {
      expect(
        moMigrateEpisodeShortcuts(<String, String>{
          'previous_episode': 'Shift+←',
          'next_episode': 'Shift+→',
          'rewind': '←',
        }),
        <String, String>{
          'previous_episode': 'PageUp',
          'next_episode': 'PageDown',
          'rewind': '←',
        },
      );
      expect(
        moMigrateEpisodeShortcuts(<String, String>{
          'previous_episode': 'Shift+←',
          'next_episode': 'N',
        }),
        <String, String>{'previous_episode': 'PageUp', 'next_episode': 'N'},
      );
      // 迁移后 Shift ←/→ 空着，不绑别的动作。
      final migrated = moMigrateEpisodeShortcuts(Map<String, String>.of(
          <String, String>{...moDefaultShortcuts,
            'previous_episode': 'Shift+←', 'next_episode': 'Shift+→'}));
      expect(migrated.values, isNot(contains('Shift+←')));
      expect(migrated.values, isNot(contains('Shift+→')));
    });

    test('启动时做一次并记下来；做过之后用户再改回 Shift 也不动', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MoRecognitionSettings.enabledKey: false,
        'keyboard_shortcuts':
            '{"previous_episode":"Shift+←","next_episode":"Shift+→"}',
      });
      await HotkeyService().loadShortcuts();
      expect(HotkeyService().allShortcuts['previous_episode'], 'PageUp');
      expect(HotkeyService().allShortcuts['next_episode'], 'PageDown');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(moShortcutMigrationKey), isTrue);
      // 用户之后自己又设回 Shift+←：不再迁移。
      await prefs.setString('keyboard_shortcuts',
          '{"previous_episode":"Shift+←","next_episode":"Shift+→"}');
      await HotkeyService().loadShortcuts();
      expect(HotkeyService().allShortcuts['previous_episode'], 'Shift+←');
      expect(HotkeyService().allShortcuts['next_episode'], 'Shift+→');
      SharedPreferences.setMockInitialValues(<String, Object>{MoRecognitionSettings.enabledKey: false});
      await HotkeyService().loadShortcuts();
    });

    test('新安装没有可迁移的，也记下已做过', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{MoRecognitionSettings.enabledKey: false});
      await HotkeyService().loadShortcuts();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(moShortcutMigrationKey), isTrue);
      expect(HotkeyService().allShortcuts['previous_episode'], 'PageUp');
    });
  });

  group('文案和名字', () {
    test('加载态不写 null', () {
      expect(
        moLoadingTitle(
            animeTitle: '星屑邮局', episodeTitle: null, videoPath: r'D:\a\b.mkv'),
        '星屑邮局',
      );
      expect(
        moLoadingTitle(
            animeTitle: '[TestSub] Moduo Test - 04 [1080p]',
            episodeTitle: 'null',
            videoPath: r'D:\a\b.mkv'),
        '[TestSub] Moduo Test - 04 [1080p]',
      );
      expect(
        moLoadingTitle(
            animeTitle: '星屑邮局', episodeTitle: '第 8 集', videoPath: 'x.mkv'),
        '星屑邮局 第 8 集',
      );
      expect(moLoadingTitle(videoPath: r'D:\anime\ep01.mkv'), 'ep01.mkv');
    });

    test('外挂字幕写语言名或不同的那一段', () {
      const video = r'D:\ext\[TestSub] Moduo Ext Test - 01 [1080p].mkv';
      String t(String name) =>
          moExternalSubtitleTitle(r'D:\ext\' + name, video);
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].CHS.ass'), '简体中文');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].sc.ass'), '简体中文');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].zh-Hans.srt'), '简体中文');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].CHT.ass'), '繁體中文');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].tc.ass'), '繁體中文');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].ass'), '同名字幕');
      expect(t('[TestSub] Moduo Ext Test - 01 [1080p].signs.ass'), 'signs');
      expect(t('其他字幕.ass'), '其他字幕');
      expect(
          moExternalSubtitleTag(
              r'D:\ext\[TestSub] Moduo Ext Test - 01 [1080p].CHS.ass', video),
          'CHS');
    });

    test('选集面板标题：番名，没识别时写文件夹名', () {
      expect(
          moEpisodesPanelTitle(
              animeId: 12, animeTitle: '星屑邮局', videoPath: r'D:\x\ep.mkv'),
          '星屑邮局');
      expect(
          moEpisodesPanelTitle(
              animeTitle: '[TestSub] Moduo Test - 04 [1080p]',
              videoPath: r'D:\Videos\acceptance\series\ep04.mkv'),
          'series');
      // 文件名里没有作品名时用文件夹名。
      expect(
          moEpisodesPanelTitle(videoPath: 'webdav://conn/番剧/星屑邮局/01.mkv'),
          '星屑邮局');
      // 文件名里有作品名时写作品名。
      expect(
          moEpisodesPanelTitle(
              videoPath: r'D:\a\BD\[组] Hoshikuzu Post Office - 08 [1080p].mkv'),
          'Hoshikuzu Post Office');
    });

    test('编码写短名，色彩写 SDR / HDR', () {
      expect(
          moVideoCodecLabel('H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10',
              profile: 'High', pixelFormat: 'yuv420p'),
          'H.264 High');
      expect(moVideoCodecLabel('H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10'),
          'H.264');
      expect(
          moVideoCodecLabel('HEVC / H.265',
              profile: 'Main 10', pixelFormat: 'yuv420p10'),
          'HEVC Main 10 · 10 bit');
      expect(moColorLabel(matrix: 'bt.709', gamma: 'bt.1886'), 'BT.709 · SDR');
      expect(moColorLabel(matrix: 'bt.2020-ncl', gamma: 'pq'),
          'BT.2020 · HDR（PQ）');
    });

    test('发弹幕的 C 不注册、设置页不列；弹幕开关 D 注册', () {
      expect(moHiddenHotkeyActions, contains('send_danmaku'));
      expect(moHiddenHotkeyActions, isNot(contains('toggle_danmaku')));
    });
  });

  group('格式', () {
    test('时间、倍速、字幕延迟', () {
      expect(moFormatClock(const Duration(minutes: 12, seconds: 47)), '12:47');
      expect(moFormatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
          '1:02:03');
      expect(moFormatRate(1.0), '1.0×');
      expect(moFormatRate(1.25), '1.25×');
      expect(moFormatRate(0.75), '0.75×');
      expect(moFormatDelay(0.2), '+0.2 秒');
      expect(moFormatDelay(0), '0 秒');
      expect(moFormatDelay(-1.5), '-1.5 秒');
    });
  });

  group('控制条和菜单', () {
    testWidgets('控制条排列：没有小窗；弹幕开关在字幕键左边', (tester) async {
      await _pumpOverlay(tester);
      expect(find.byKey(const ValueKey('mo-play-pause')), findsOneWidget);
      for (final icon in <IconData>[
        Icons.skip_previous_rounded,
        Icons.skip_next_rounded,
        Icons.subtitles_outlined,
        Icons.graphic_eq_rounded,
        Icons.playlist_play_rounded,
        Icons.photo_camera_outlined,
        Icons.tune_rounded,
        Icons.fullscreen_rounded,
      ]) {
        expect(find.byIcon(icon), findsOneWidget, reason: '$icon');
      }
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.textContaining('12:47 / 23:40', findRichText: true),
          findsOneWidget);
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);
      expect(find.byKey(const ValueKey('mo-danmaku-toggle')), findsOneWidget);
      // 从左到右：上一集 < 播放 < 下一集 < 弹幕 < 字幕 < 倍速 < 选集 < 设置 < 全屏。
      final xs = <double>[
        tester.getCenter(find.byIcon(Icons.skip_previous_rounded)).dx,
        tester.getCenter(find.byKey(const ValueKey('mo-play-pause'))).dx,
        tester.getCenter(find.byIcon(Icons.skip_next_rounded)).dx,
        tester.getCenter(find.byKey(const ValueKey('mo-danmaku-toggle'))).dx,
        tester.getCenter(find.byIcon(Icons.subtitles_outlined)).dx,
        tester.getCenter(find.text('1.0×')).dx,
        tester.getCenter(find.byIcon(Icons.playlist_play_rounded)).dx,
        tester.getCenter(find.byIcon(Icons.tune_rounded)).dx,
        tester.getCenter(find.byIcon(Icons.fullscreen_rounded)).dx,
      ];
      expect(xs, orderedEquals(List<double>.of(xs)..sort()));
    });

    testWidgets('播放层的按钮不接键盘焦点（空格、方向键是播放快捷键）',
        (tester) async {
      await _pumpOverlay(tester);
      for (final finder in <Finder>[
        find.byKey(const ValueKey('mo-play-pause')),
        find.byIcon(Icons.skip_next_rounded),
        find.byIcon(Icons.tune_rounded),
      ]) {
        expect(
          find.ancestor(
            of: finder,
            matching: find.byWidgetPredicate(
                (w) => w is ExcludeFocus && w.excluding),
          ),
          findsWidgets,
        );
      }
      // 方向键、空格不会让任何按钮拿到焦点。
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null) {
        expect(
          find.ancestor(
              of: find.byElementPredicate((e) => identical(e, focused)),
              matching: find.byType(MoPButton)),
          findsNothing,
        );
      }
    });

    testWidgets('窄窗口把音轨和截图收进播放设置面板', (tester) async {
      final (ui, _) = await _pumpOverlay(tester, size: const Size(1000, 640));
      expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
      expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
      ui.openSettings(MoSettingsTab.picture);
      await tester.pump();
      expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
      expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
      // 组名写「更多」。
      expect(find.text('更多'), findsOneWidget);
    });

    testWidgets('浮件不跟控制层走：显示时在控制条上方 16，隐藏时离底边 24',
        (tester) async {
      final (_, vs) = await _pumpOverlay(tester);
      vs.skipSegment = SkipSegment(
        kind: SkipSegmentKind.opening,
        source: SkipSegmentSource.values.first,
        startSeconds: 60,
        endSeconds: 150,
      );
      vs.notifyListeners();
      await tester.pumpAndSettle();
      final button = find.byType(MoSkipButton);
      expect(button, findsOneWidget);
      expect(tester.getBottomLeft(button).dy, 900 - 96 - 16);
      vs.setShowControls(false);
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(tester.getBottomLeft(button).dy, 900 - 24);
      // 控制层藏着时也能点。
      expect(tester.widget<MoSkipButton>(button).onTap, isNotNull);
      final ignoring = find.ancestor(
          of: button,
          matching: find.byWidgetPredicate(
              (w) => w is IgnorePointer && w.ignoring));
      expect(ignoring, findsNothing);
    });

    testWidgets('提示条位置：控制条上方，有浮件时叠在浮件上面 8',
        (tester) async {
      final (_, vs) = await _pumpOverlay(tester);
      await tester.pumpAndSettle();
      expect(MoPlayerUiBridge.toastBottom.value, 96 + 16);
      vs.skipSegment = SkipSegment(
        kind: SkipSegmentKind.opening,
        source: SkipSegmentSource.values.first,
        startSeconds: 60,
        endSeconds: 150,
      );
      vs.notifyListeners();
      await tester.pumpAndSettle();
      expect(MoPlayerUiBridge.toastBottom.value, 96 + 16 + 40 + 8);
      vs.setShowControls(false);
      await tester.pumpAndSettle();
      expect(MoPlayerUiBridge.toastBottom.value, 24 + 40 + 8);
      expect(moToastBottom(showControls: false, floatsHeight: 0), 24);
      // 离开播放层后提示条回到底座原来的位置。
      await tester.pumpWidget(const SizedBox.shrink());
      expect(MoPlayerUiBridge.toastBottom.value, isNull);
    });

    testWidgets('状态变化走 OSD：已关闭字幕；S 往后跳的 OSD「+90 秒」',
        (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      ui.showOsd(const MoOsdEvent.text('已关闭字幕', icon: MoOsdIcon.subtitles));
      await tester.pump();
      expect(find.text('已关闭字幕'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-player-osd')), findsOneWidget);
      ui.showOsd(const MoOsdEvent.seek(90, Duration(minutes: 2, seconds: 5)));
      await tester.pump();
      expect(find.text('+90 秒'), findsOneWidget);
      expect(find.text('2:05'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('截图键旁的小箭头选带不带字幕：记住上次选的，截图键和右键菜单都用它', (tester) async {
      final (ui, vs) = await _pumpOverlay(tester);
      final shotKey = moShortcutOf('screenshot')!;
      Finder tooltip(String m) => find.byWidgetPredicate((w) => w is Tooltip && w.message == m);
      expect(tooltip('截图（带字幕）  $shotKey'), findsOneWidget);
      expect(tooltip('截图选项'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-screenshot-options')));
      await tester.pump();
      expect(ui.popup, MoPlayerPopup.screenshot);
      expect(find.byKey(const ValueKey('mo-screenshot-menu')), findsOneWidget);
      expect(find.text('$shotKey 用上次选的'), findsOneWidget);
      expect(find.text('带字幕'), findsOneWidget);
      expect(find.text('不带字幕'), findsOneWidget);
      // 点菜单里的一项：按它截一张、记住它、菜单关掉。
      await tester.tap(find.byKey(const ValueKey('mo-screenshot-no-subs')));
      await tester.pump();
      await tester.pump();
      expect(vs.screenshotSubs, isFalse);
      expect(vs.screenshots, [false]);
      expect(ui.popup, MoPlayerPopup.none);
      expect(tooltip('截图（不带字幕）  $shotKey'), findsOneWidget);
      // 点截图键：用上次选的。
      await tester.tap(find.byKey(const ValueKey('mo-screenshot')));
      await tester.pump();
      expect(vs.screenshots, [false, false]);
      // 截图键上点右键也开这个菜单。
      await tester.tap(find.byKey(const ValueKey('mo-screenshot')), buttons: kSecondaryButton);
      await tester.pump();
      expect(ui.popup, MoPlayerPopup.screenshot);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Erika 内核截不到字幕：「带字幕」置灰写「当前内核不支持」，按不带字幕截，存下的选择不动', (tester) async {
      final (ui, vs) = await _pumpOverlay(tester);
      vs.screenshotSubsSupported = false;
      vs.notifyListeners();
      await tester.pump();
      final shotKey = moShortcutOf('screenshot')!;
      expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == '截图（不带字幕）  $shotKey'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-screenshot-options')));
      await tester.pump();
      expect(find.text('当前内核不支持'), findsOneWidget);
      final withSubs = tester.widget<MoPItem>(find.byKey(const ValueKey('mo-screenshot-with-subs')));
      expect(withSubs.onTap, isNull);
      expect(withSubs.checked, isFalse);
      expect(tester.widget<MoPItem>(find.byKey(const ValueKey('mo-screenshot-no-subs'))).checked, isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-screenshot-with-subs')), warnIfMissed: false);
      await tester.pump();
      expect(ui.popup, MoPlayerPopup.screenshot, reason: '点灰的那一项不截、菜单不关');
      expect(vs.screenshots, isEmpty);
      expect(vs.screenshotSubs, isTrue, reason: '存下的选择不动，换回别的内核还是带字幕');
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('截图提示条：只写「截图已保存」加「打开文件夹」，完整路径放悬停提示', (tester) async {
      await _pumpOverlay(tester);
      final ctx = tester.element(find.byType(MoPlayerLayerBody));
      moShowScreenshotResult(ctx, 'C:/Users/me/Pictures/Moduo/a very long file name.jpg');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('截图已保存'), findsOneWidget);
      expect(find.text('打开文件夹'), findsOneWidget);
      expect(find.textContaining('a very long file name'), findsNothing);
      expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').endsWith('a very long file name.jpg')),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('字幕、音轨、倍速菜单各自弹出，再点一次关闭', (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      await tester.tap(find.byIcon(Icons.subtitles_outlined));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-subtitle-menu')), findsOneWidget);
      expect(find.text(MoPlayerText.subtitleDelay), findsOneWidget);
      expect(find.text('+0.2 秒'), findsOneWidget);
      expect(find.text(MoPlayerText.loadSubtitle), findsOneWidget);
      // 内封轨：语言名用它自己的文字写，下面一行来源和格式。
      expect(find.textContaining('内封 · ASS'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.graphic_eq_rounded));
      await tester.pump();
      await tester.pump();   // 音轨列表是读出来的（mpv 接管时照 mpv 的 track-list）
      expect(find.byKey(const ValueKey('mo-subtitle-menu')), findsNothing);
      expect(find.byKey(const ValueKey('mo-audio-menu')), findsOneWidget);
      expect(find.text('FLAC · 2.0 声道'), findsOneWidget);
      // 底座没有音频延迟和响度均衡：不做假的。
      expect(find.text('音频延迟'), findsNothing);
      expect(find.text('响度均衡'), findsNothing);

      await tester.tap(find.text('1.0×'));
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-speed-menu')), findsOneWidget);
      // 倍速只有五档，没有自定义滑杆和「按住 → 临时倍速」的提示
      for (final label in <String>['0.5', '1.5', '2.0', '3.0']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      for (final label in <String>['0.75', '1.25', '1.75', '自定义']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.textContaining('临时'), findsNothing);
      await tester.tap(find.text('1.5'));
      await tester.pump();
      expect(find.text('1.5×'), findsOneWidget);

      await tester.tap(find.text('1.5×'));
      await tester.pump();
      expect(ui.popup, MoPlayerPopup.none);
    });

    testWidgets('选集面板、播放设置面板的四个页签', (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-settings-panel')), findsOneWidget);
      for (final tab in <String>['画面', '字幕样式', '弹幕', '播放信息']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
      expect(find.text(MoPlayerText.hardwareDecoding), findsOneWidget);
      expect(find.text(MoPlayerText.autoNext), findsOneWidget);
      // 底座没有的设置项不出现。
      expect(find.text('去色带'), findsNothing);
      expect(find.text('亮度'), findsNothing);
      expect(find.text('用外部播放器打开'), findsNothing);

      // 弹幕页签。
      await tester.tap(find.text('弹幕'));
      await tester.pump();
      expect(ui.settingsTab, MoSettingsTab.danmaku);
      expect(find.text(MoPlayerText.showDanmaku), findsOneWidget);

      await tester.tap(find.text('字幕样式'));
      await tester.pump();
      expect(find.text(MoPlayerText.fontSize), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-reset-subtitle-style')),
          findsOneWidget);
      expect(find.text('简繁转换'), findsNothing);

      await tester.tap(find.text('播放信息'));
      await tester.pump();
      expect(find.text(MoPlayerText.copyAll), findsOneWidget);
      expect(find.text('星屑邮局 08.mkv'), findsOneWidget);

      // 字幕菜单里的「字幕样式」直接进这一页。
      ui.close();
      await tester.pump();
      await tester.tap(find.byIcon(Icons.subtitles_outlined));
      await tester.pump();
      await tester.tap(find.text(MoPlayerText.subtitleStyle));
      await tester.pump();
      expect(ui.popup, MoPlayerPopup.settings);
      expect(ui.settingsTab, MoSettingsTab.subtitleStyle);
    });

    testWidgets('弹幕：弹幕键一直能点，提示写动作（隐藏弹幕 / 显示弹幕），点了走带 OSD 的切换', (tester) async {
      final (_, model) = await _pumpOverlay(tester);
      final toggle = find.byKey(const ValueKey('mo-danmaku-toggle'));
      expect(find.descendant(of: toggle, matching: find.byIcon(Icons.chat_bubble_outline_rounded)),
          findsOneWidget);
      expect(tester.widget<MoPButton>(toggle).tooltip, startsWith(MoPlayerText.hideDanmaku));
      expect(tester.widget<MoPButton>(toggle).onTap, isNotNull);
      await tester.tap(toggle);
      await tester.pump();
      expect(model.danmakuToggles, 1);
      expect(model.danmakuShown, isFalse);
      expect(find.descendant(of: toggle, matching: find.byIcon(Icons.comments_disabled_outlined)),
          findsOneWidget);
      expect(tester.widget<MoPButton>(toggle).tooltip, startsWith(MoPlayerText.showDanmaku));
      // 没有弹幕时也能点、不变灰。
      expect(tester.widget<MoPButton>(toggle).onTap, isNotNull);
    });

    group('弹幕：轨道第一行是在线弹幕', () {
      const row = ValueKey('mo-danmaku-online');
      Finder inRow(Finder f) => find.descendant(of: find.byKey(row), matching: f);

      Future<(_FakeModel, MoOnlineDanmaku)> pump(WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final model = _FakeModel();
        final online = MoOnlineDanmaku(credentials: () async => null);
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: MoDanmakuPage(videoState: model, online: online))));
        return (model, online);
      }

      testWidgets('没有状态、不是这个视频的状态：不出这一行', (tester) async {
        final (_, online) = await pump(tester);
        expect(find.byKey(row), findsNothing);
        expect(find.text(MoPlayerText.noDanmaku), findsOneWidget);
        online.status.value = const MoOnlineDanmakuStatus(MoOnlineDanmakuState.loading, videoPath: 'D:/other.mkv');
        await tester.pump();
        expect(find.byKey(row), findsNothing);
      });

      testWidgets('各种状态各写一句；能做什么行尾放什么键', (tester) async {
        final (model, online) = await pump(tester);
        for (final (state, failure, text, button) in <(MoOnlineDanmakuState, MoDanmakuFailure?, String, String?)>[
          (MoOnlineDanmakuState.loading, null, '正在取弹幕', null),
          (MoOnlineDanmakuState.notMatched, null, '弹弹play 上没有找到这一集', null),
          (MoOnlineDanmakuState.notRecognized, null, '这一集没认出来，取不到', null),
          (MoOnlineDanmakuState.recognitionOff, null, '联网识别关着，认不出这一集', '去设置'),
          (MoOnlineDanmakuState.notConfigured, null, '没有配置，取不到', '去设置'),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.unreachable, '连不上 api.dandanplay.net', '重试'),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.denied, '弹弹play 拒绝了请求，密钥或电脑时间可能不对', null),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.quota, '今天的在线弹幕次数用完了', null),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.server, '弹弹play 那边出错了，稍后再试', '重试'),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.busy, '请求太频繁，稍后再试', '重试'),
          (MoOnlineDanmakuState.failed, MoDanmakuFailure.internal, '没有取到弹幕', '重试'),
          (MoOnlineDanmakuState.hidden, null, '弹幕没有显示，打开后再取', null),
          (MoOnlineDanmakuState.off, null, '在线弹幕关着', '打开'),
        ]) {
          online.status.value = MoOnlineDanmakuStatus(state, videoPath: model.currentVideoPath, failure: failure);
          await tester.pump();
          expect(inRow(find.text('弹弹play开放弹幕网络')), findsOneWidget);
          expect(inRow(find.text(text)), findsOneWidget, reason: text);
          for (final b in ['去设置', '重试', '打开']) {
            expect(inRow(find.text(b)), b == button ? findsOneWidget : findsNothing, reason: '$text $b');
          }
          expect(find.text(MoPlayerText.noDanmaku), findsNothing, reason: '有这一行就不再写「没有弹幕」');
          expect(tester.getSize(find.byKey(row)).height, greaterThanOrEqualTo(52));
        }
        await online.setEnabled(false);
        await tester.tap(inRow(find.text('打开')));
        await tester.pump();
        expect(online.enabled, isTrue);
        online.status.value = MoOnlineDanmakuStatus(MoOnlineDanmakuState.failed,
            videoPath: model.currentVideoPath, failure: MoDanmakuFailure.unreachable);
        await tester.pump();
        await tester.tap(inRow(find.text('重试')));
        expect(model.onlineRetries, 1);
      });

      testWidgets('「去设置」：联网识别去网络页，没有配置去弹幕页', (tester) async {
        final (model, online) = await pump(tester);
        final opened = <String?>[];
        void open(String? id) => opened.add(id);
        MoSettingsRouter.register(open);
        addTearDown(() => MoSettingsRouter.unregister(open));
        for (final state in [MoOnlineDanmakuState.recognitionOff, MoOnlineDanmakuState.notConfigured]) {
          online.status.value = MoOnlineDanmakuStatus(state, videoPath: model.currentVideoPath);
          await tester.pump();
          await tester.tap(inRow(find.text('去设置')));
        }
        expect(opened, [MoSettingsPageIds.network, MoSettingsPageIds.danmaku]);
      });

      testWidgets('取到了：条数和对上的那一集，行尾的开关管这条轨道，排在本机文件上面', (tester) async {
        final (model, online) = await pump(tester);
        model.danmakuTracks = const [
          MoDanmakuTrack(id: 'ep08', name: '星屑邮局 08.xml', count: 312, enabled: true, auto: true),
          MoDanmakuTrack(id: 'dandanplay', name: '弹弹play开放弹幕网络', count: 1284, enabled: true),
        ];
        online.status.value = MoOnlineDanmakuStatus(MoOnlineDanmakuState.loaded,
            videoPath: model.currentVideoPath,
            count: 1284,
            episode: const MoDandanEpisode(episodeId: 1, number: '8', title: '没有地址的明信片'));
        await tester.pump();
        expect(find.text('弹弹play开放弹幕网络'), findsOneWidget, reason: '不重复列一遍');
        expect(inRow(find.text('1,284 条 · 第 8 集 没有地址的明信片')), findsOneWidget);
        expect(tester.getTopLeft(find.byKey(row)).dy, lessThan(tester.getTopLeft(find.text('星屑邮局 08.xml')).dy));
        await tester.tap(inRow(find.byType(MoPSwitch)));
        await tester.pump();
        expect(model.danmakuTracks.last.enabled, isFalse);
      });
    });

    testWidgets('弹幕：页签从上到下是显示弹幕、轨道（最后一行载入）、弹幕延迟、显示四项', (tester) async {
      final (ui, model) = await _pumpOverlay(tester, size: const Size(1440, 1200));
      ui.openSettings(MoSettingsTab.danmaku);
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-danmaku-empty')), findsOneWidget);
      expect(find.text(MoPlayerText.noDanmaku), findsOneWidget);

      model.danmakuTracks = const [
        MoDanmakuTrack(id: 'ep08', name: '星屑邮局 08.xml', count: 1284, enabled: true, auto: true),
        MoDanmakuTrack(id: 'extra', name: '补充.json', count: 7, enabled: true),
      ];
      model.notifyListeners();
      await tester.pump();
      expect(find.text('星屑邮局 08.xml'), findsOneWidget);
      expect(find.text('1,284 条 · ${MoPlayerText.danmakuAutoLoaded}'), findsOneWidget);
      expect(find.text('7 条'), findsOneWidget);

      double y(Finder f) => tester.getTopLeft(f).dy;
      final order = <Finder>[
        find.byKey(const ValueKey('mo-danmaku-visible')),
        find.byKey(const ValueKey('mo-danmaku-track-ep08')),
        find.byKey(const ValueKey('mo-danmaku-track-extra')),
        find.byKey(const ValueKey('mo-danmaku-load')),
        find.byKey(const ValueKey('mo-danmaku-delay')),
        find.byKey(const ValueKey('mo-danmaku-opacity')),
        find.byKey(const ValueKey('mo-danmaku-font')),
        find.byKey(const ValueKey('mo-danmaku-speed')),
        find.byKey(const ValueKey('mo-danmaku-area')),
        find.byKey(const ValueKey('mo-danmaku-types')),
        find.byKey(const ValueKey('mo-danmaku-more')),
      ];
      final ys = order.map(y).toList();
      expect(ys, orderedEquals(List<double>.of(ys)..sort()));
      expect(find.text(MoPlayerText.danmakuDelay), findsOneWidget);
      expect(find.text(MoPlayerText.loadDanmakuFile), findsOneWidget);
      expect(find.text(MoPlayerText.opacity), findsOneWidget);

      final trackSwitch = find.descendant(
          of: find.byKey(const ValueKey('mo-danmaku-track-ep08')), matching: find.byType(MoPSwitch));
      await tester.tap(trackSwitch);
      await tester.pump();
      expect(model.danmakuTracks.first.enabled, isFalse);
      expect(model.danmakuTracks.first.auto, isTrue);

      // 弹幕延迟：「+」延后 0.5 秒，「−」提前 0.5 秒，点中间的值归零。
      final stepper = find.byKey(const ValueKey('mo-danmaku-delay'));
      await tester.tap(find.descendant(of: stepper, matching: find.byIcon(Icons.add_rounded)));
      await tester.pump();
      expect(model.danmakuDelay, 0.5);
      expect(find.text(moFormatDelay(0.5)), findsOneWidget);
      await tester.tap(find.descendant(of: stepper, matching: find.byIcon(Icons.remove_rounded)));
      await tester.tap(find.descendant(of: stepper, matching: find.byIcon(Icons.remove_rounded)));
      await tester.pump();
      expect(model.danmakuDelay, -0.5);
      await tester.tap(find.descendant(of: stepper, matching: find.byKey(const ValueKey('mo-stepper-reset'))));
      await tester.pump();
      expect(model.danmakuDelay, 0);

      // 显示区域：点开列出六档，最后一档叫「满屏」。
      expect(find.text(MoPlayerText.displayAreaLabel(1.0)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-area')));
      await tester.pump();
      for (final a in MoDanmakuAreas.all) {
        expect(find.byKey(ValueKey('mo-danmaku-area-$a')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-area-0.25')));
      await tester.pump();
      expect(model.danmakuAreaValue, 0.25);
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-area')));   // 收起
      await tester.pump();

      // 类型：值写开着的；点开三行，能多选，点了不收起；都关着写「都不显示」。
      final typeRow = find.byKey(const ValueKey('mo-danmaku-types'));
      Finder type(String id) => find.byKey(ValueKey('mo-danmaku-type-$id'));
      String shown() => tester.widget<MoPItem>(typeRow).value!;
      expect(shown(), '滚动、顶部');
      await tester.tap(typeRow);
      await tester.pump();
      for (final id in ['bottom', 'scroll', 'top', 'bottom']) {
        await tester.ensureVisible(type(id));
        await tester.tap(type(id));
        await tester.pump();
      }
      expect((model.blockScrollDanmaku, model.blockTopDanmaku, model.blockBottomDanmaku), (true, true, true));
      expect(shown(), '都不显示');

      // 更多弹幕设置：打开设置 › 弹幕的「样式」。
      String? opened;
      void handler(String? id) => opened = id;
      MoSettingsRouter.register(handler);
      addTearDown(() => MoSettingsRouter.unregister(handler));
      final more = find.byKey(const ValueKey('mo-danmaku-more'));
      await tester.ensureVisible(more);
      await tester.tap(more);
      expect((opened, MoDanmakuSettingsTab.wanted.value), ('danmaku', MoDanmakuSettingsTab.style));
      MoDanmakuSettingsTab.wanted.value = null;

      // 只有本地弹幕：没有在线、匹配、发送这类入口；面板里没有屏蔽词。
      for (final text in <String>['在线弹幕', '匹配弹幕', '发送弹幕', '弹弹play', '屏蔽词']) {
        expect(find.textContaining(text), findsNothing, reason: text);
      }
    });

    test('弹幕：显示区域的叫法（满屏不叫全屏）、不透明度不低于 10%', () {
      expect(MoDanmakuAreas.all.map(MoPlayerText.displayAreaLabel).toList(),
          ['单行', '1/8 屏', '1/4 屏', '半屏', '3/4 屏', '满屏']);
      expect(MoDanmakuRanges.snapOpacity(0.02), 0.1);
      expect(MoDanmakuRanges.snapOpacity(0.83), closeTo(0.85, 1e-9));
      // 以前的 1/3、2/3 对到最近的一档
      expect(MoDanmakuAreas.snap(0.33), 0.25);
      expect(MoDanmakuAreas.snap(0.67), 0.75);
      expect(moFormatCount(1284), '1,284');
      expect(moFormatCount(1234567), '1,234,567');
      expect(moFormatCount(7), '7');
    });

    testWidgets('弹幕：「载入弹幕文件…」加成一条轨道；格式认不出、文件里没弹幕各一种提示', (tester) async {
      final model = _FakeModel();
      String? next = r'D:\Anime\ep08.xml';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MoDanmakuPage(videoState: model, pickFile: () async => next),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-load')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(model.loadedDanmakuFiles, [r'D:\Anime\ep08.xml']);
      expect(find.text(MoPlayerText.danmakuLoaded(42)), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      next = r'D:\Anime\broken.bad';
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-load')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(MoPlayerText.danmakuFileUnreadable), findsOneWidget);
      expect(MoPlayerText.danmakuFileUnreadable, '没能载入弹幕文件，格式认不出来');
      await tester.pump(const Duration(seconds: 5));

      next = r'D:\Anime\nothing.empty';
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-load')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(MoPlayerText.danmakuFileEmpty), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      // 取消选择：什么都不做。
      next = null;
      await tester.tap(find.byKey(const ValueKey('mo-danmaku-load')));
      await tester.pump();
      expect(model.loadedDanmakuFiles, hasLength(3));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('跳过片头按钮带 S 的按键提示', (tester) async {
      await HotkeyService().loadShortcuts();
      final (_, vs) = await _pumpOverlay(tester);
      vs.skipSegment = SkipSegment(
        kind: SkipSegmentKind.opening,
        source: SkipSegmentSource.values.first,
        startSeconds: 60,
        endSeconds: 150,
      );
      vs.notifyListeners();
      await tester.pump();
      expect(find.text(MoPlayerText.skipOpeningButton), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
    });

    testWidgets('OSD 显示一条，1.2 秒后消失', (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      ui.showOsd(const MoOsdEvent.volume(0.65));
      await tester.pump();
      expect(find.text('65%'), findsOneWidget);
      ui.showOsd(const MoOsdEvent.speed(1.5));
      await tester.pump();
      expect(find.text('65%'), findsNothing);
      expect(find.text('倍速 1.5×'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('倍速 1.5×'), findsNothing);
    });

    testWidgets('音量 OSD：填充那段按音量画出来（3 高），数字跟着应用的字体族', (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      ui.showOsd(const MoOsdEvent.volume(0.65));
      await tester.pump();
      final osd = find.byKey(const ValueKey('mo-player-osd'));
      final fill = find.descendant(of: osd, matching: find.byType(FractionallySizedBox));
      expect(tester.getSize(fill), const Size(96 * 0.65, 3));
      expect(tester.getTopLeft(fill).dx, tester.getTopLeft(find.descendant(of: osd, matching: find.byType(ClipRRect))).dx);
      // DefaultTextStyle 是 merge：外面的字体族带进来，不落到引擎默认字体。
      final outer = DefaultTextStyle.of(tester.element(osd)).style.fontFamily;
      expect(outer, isNotNull);
      expect(DefaultTextStyle.of(tester.element(find.text('65%'))).style.fontFamily, outer);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('浮在画面上的菜单不点穿', () {
    /// 面板里的空白处：左边内边距那一条的中间（圆角外的角落不算面板）。
    Offset blankIn(WidgetTester tester, Finder panel) {
      final r = tester.getRect(panel);
      return Offset(r.left + 3, r.center.dy);
    }

    /// 在空白处点一下、快速点两下、右键、滚轮、横向拖动：后面的视频一次都收不到。
    Future<void> poke(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(at, buttons: kSecondaryButton);
      await tester.pump();
      await tester.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 40)));
      await tester.pump();
      await tester.dragFrom(at, const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 500));
    }

    final menus = <(String, MoPlayerPopup, String)>[
      ('字幕', MoPlayerPopup.subtitles, 'mo-subtitle-menu'),
      ('音轨', MoPlayerPopup.audio, 'mo-audio-menu'),
      ('倍速', MoPlayerPopup.speed, 'mo-speed-menu'),
      ('截图选项', MoPlayerPopup.screenshot, 'mo-screenshot-menu'),
      ('选集面板', MoPlayerPopup.episodes, 'mo-episodes-panel'),
      ('播放设置面板', MoPlayerPopup.settings, 'mo-settings-panel'),
    ];
    for (final (name, popup, key) in menus) {
      testWidgets('$name：点面板空白处不传给视频；点面板外只关面板', (tester) async {
        final video = _VideoGestures();
        final (ui, vs) = await _pumpOverlay(tester, video: video);
        ui.toggle(popup);
        await tester.pump();
        await tester.pump();
        final panel = find.byKey(ValueKey(key));
        expect(panel, findsOneWidget);
        await poke(tester, blankIn(tester, panel));
        expect(video.total, 0, reason: '$video');
        expect(ui.popup, popup, reason: '点面板里面不关面板');
        expect(vs.fullscreenToggles, 0);
        // 面板外（画面中间偏左上）：只关面板，视频收不到这一下，也不算双击的第一下。
        await tester.tapAt(const Offset(200, 200));
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.popup, MoPlayerPopup.none);
        expect(video.total, 0, reason: '$video');
        // 再点一次才是对视频的操作（这一下不和关面板那一下凑成双击）。
        await tester.tapAt(const Offset(200, 200));
        await tester.pump(const Duration(milliseconds: 500));
        expect(video.taps, 1, reason: '$video');
        expect(video.doubleTaps, 0, reason: '$video');
      });
    }

    testWidgets('右键菜单：点空白处不传给视频；点外面只关菜单', (tester) async {
      final video = _VideoGestures();
      final (ui, _) = await _pumpOverlay(tester, video: video);
      expect(MoPlayerUiBridge.openContextMenu(const Offset(400, 300)), isTrue);
      await tester.pump();
      final panel = find.byKey(const ValueKey('mo-context-menu'));
      await poke(tester, blankIn(tester, panel));
      expect(video.total, 0, reason: '$video');
      expect(ui.popup, MoPlayerPopup.contextMenu);
      await tester.tapAt(const Offset(1200, 200));
      await tester.pump(const Duration(milliseconds: 500));
      expect(ui.popup, MoPlayerPopup.none);
      expect(video.total, 0, reason: '$video');
    });

    testWidgets('Esc 只关面板', (tester) async {
      final video = _VideoGestures();
      final (ui, vs) = await _pumpOverlay(tester, video: video);
      ui.toggle(MoPlayerPopup.settings);
      await tester.pump();
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(ui.popup, MoPlayerPopup.none);
      expect(vs.fullscreenToggles, 0);
    });

    testWidgets('控制条的空白处：不触发播放 / 暂停', (tester) async {
      final video = _VideoGestures();
      await _pumpOverlay(tester, video: video);
      // 控制条按钮那一行，时间和字幕键之间的空白。
      final time = tester.getRect(find.byKey(const ValueKey('mo-play-pause')));
      await poke(tester, Offset(700, time.center.dy));
      expect(video.total, 0, reason: '$video');
    });

    testWidgets('跳过片头按钮不是面板：点它只做它自己的事，旁边的画面照常响应', (tester) async {
      final video = _VideoGestures();
      final (_, vs) = await _pumpOverlay(tester, video: video);
      vs.skipSegment = SkipSegment(
        kind: SkipSegmentKind.opening,
        source: SkipSegmentSource.values.first,
        startSeconds: 60,
        endSeconds: 150,
      );
      vs.notifyListeners();
      await tester.pumpAndSettle();
      final skip = find.byType(MoSkipButton);
      expect(skip, findsOneWidget);
      await tester.tap(skip);
      await tester.pump(const Duration(milliseconds: 500));
      expect(video.total, 0, reason: '$video');
      await tester.tapAt(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 500));
      expect(video.taps, 1);
    });
  });

  group('返回、Esc、关闭视频', () {
    testWidgets('Esc：先关菜单，全屏时退出全屏，否则离开播放层', (tester) async {
      var leaves = 0;
      final (ui, vs) = await _pumpOverlay(tester, onLeave: () => leaves++);
      expect(MoPlayerUiBridge.active, isTrue);

      ui.open(MoPlayerPopup.subtitles);
      await tester.pump();
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(ui.popup, MoPlayerPopup.none);
      expect(leaves, 0);

      vs.fullscreen = true;
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(vs.fullscreenToggles, 1);
      expect(vs.isFullscreen, isFalse);
      expect(leaves, 0);

      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(leaves, 1);
    });

    testWidgets('播放层上面盖着对话框：Esc 只关对话框，不离开播放层；点框外关不掉的对话框也不离开', (tester) async {
      var leaves = 0;
      await _pumpOverlay(tester, onLeave: () => leaves++);
      final ctx = tester.element(find.byType(MoPlayerOverlay));
      unawaited(showDialog<void>(context: ctx, builder: (_) => const AlertDialog(content: Text('关闭窗口后继续在后台运行？'))));
      await tester.pumpAndSettle();
      expect(find.text('关闭窗口后继续在后台运行？'), findsOneWidget);
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('关闭窗口后继续在后台运行？'), findsNothing);
      expect(leaves, 0);

      unawaited(showDialog<void>(
          context: ctx, barrierDismissible: false, builder: (_) => const AlertDialog(content: Text('必须选一项'))));
      await tester.pumpAndSettle();
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('必须选一项'), findsOneWidget);
      expect(leaves, 0);
      Navigator.of(tester.element(find.text('必须选一项'))).pop();
      await tester.pumpAndSettle();
      // 对话框都关了：Esc 照旧离开播放层。
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(leaves, 1);
    });

    testWidgets('切进全屏的动画中途按 Esc：退出全屏，不离开播放层（按一次就够）',
        (tester) async {
      var leaves = 0;
      final (_, vs) = await _pumpOverlay(tester, onLeave: () => leaves++);
      vs.enteringFullscreen = true;
      expect(MoPlayerUiBridge.handleEscape(), isTrue);
      expect(vs.enteringFullscreen, isFalse);
      expect(vs.isFullscreen, isFalse);
      expect(leaves, 0);
    });

    testWidgets('L 打开或关闭选集面板', (tester) async {
      final (ui, _) = await _pumpOverlay(tester);
      expect(MoPlayerUiBridge.toggleEpisodePanel(), isTrue);
      expect(ui.popup, MoPlayerPopup.episodes);
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-episodes-panel')), findsOneWidget);
      // 没识别的视频按解析出的集数写，序号是真实集数。
      expect(find.text('第 8 集'), findsOneWidget);
      expect(find.text('08'), findsOneWidget);
      expect(find.textContaining('正在播放 · 12:47'), findsOneWidget);
      expect(MoPlayerUiBridge.toggleEpisodePanel(), isTrue);
      expect(ui.popup, MoPlayerPopup.none);
    });

    testWidgets('右键菜单最下面是「关闭视频」', (tester) async {
      var closes = 0;
      final (ui, _) = await _pumpOverlay(tester, onCloseVideo: () => closes++);
      expect(MoPlayerUiBridge.openContextMenu(const Offset(400, 300)), isTrue);
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-context-menu')), findsOneWidget);
      final close = find.byKey(const ValueKey('mo-context-close-video'));
      expect(close, findsOneWidget);
      // 「关闭视频」在最下面。
      final items = find.descendant(
        of: find.byKey(const ValueKey('mo-context-menu')),
        matching: find.byType(Icon),
      );
      final lastIconY = tester.getCenter(items.last).dy;
      expect(tester.getCenter(close).dy, closeTo(lastIconY, 1));
      await tester.tap(close);
      await tester.pump();
      expect(closes, 1);
      expect(ui.popup, MoPlayerPopup.none);
    });

    testWidgets('控制条上的「关闭该视频」：方块图标，在下一集右边、音量和时间左边；点了关闭视频', (tester) async {
      var closes = 0;
      await _pumpOverlay(tester, onCloseVideo: () => closes++);
      final close = find.byKey(const ValueKey('mo-close-video'));
      expect(close, findsOneWidget);
      expect(find.descendant(of: close, matching: find.byIcon(Icons.stop_rounded)), findsOneWidget);
      expect(find.byTooltip('关闭该视频'), findsOneWidget);
      final next = tester.getCenter(find.byIcon(Icons.skip_next_rounded)).dx;
      // 音量键和时间在它右边。
      final time = tester.getRect(find.textContaining('12:47 / 23:40', findRichText: true)).left;
      expect(tester.getCenter(close).dx, greaterThan(next));
      expect(tester.getRect(close).right + 40, lessThan(time), reason: '中间还隔着音量键');
      await tester.tap(close);
      await tester.pump();
      expect(closes, 1);
    });

    testWidgets('播完最后一集：关闭视频', (tester) async {
      var closes = 0;
      await _pumpOverlay(tester, onCloseVideo: () => closes++);
      expect(MoPlayerUiBridge.handlePlaylistFinished(), isTrue);
      expect(closes, 1);
    });

    testWidgets('暂停时、开着菜单时控制层不隐藏', (tester) async {
      final (ui, vs) = await _pumpOverlay(tester);
      expect(MoPlayerUiBridge.holdsControls, isFalse);
      vs.statusValue = PlayerStatus.paused;
      expect(MoPlayerUiBridge.holdsControls, isTrue);
      vs.statusValue = PlayerStatus.playing;
      ui.open(MoPlayerPopup.speed);
      expect(MoPlayerUiBridge.holdsControls, isTrue);
      ui.close();
      expect(MoPlayerUiBridge.holdsControls, isFalse);
    });

    testWidgets('按任意键时控制层出现，2.5 秒后淡出', (tester) async {
      final (_, vs) = await _pumpOverlay(tester);
      vs.setShowControls(false);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(vs.showControls, isTrue);
      await tester.pump(const Duration(milliseconds: 2600));
      expect(vs.showControls, isFalse);
    });

    testWidgets('离开播放层后不再接管快捷键', (tester) async {
      await _pumpOverlay(tester);
      expect(MoPlayerUiBridge.active, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(MoPlayerUiBridge.active, isFalse);
      expect(MoPlayerUiBridge.handleEscape(), isFalse);
    });
  });

  group('播放层永远是深色', () {
    for (final light in <bool>[false, true]) {
      testWidgets(light ? '浅色应用主题' : '深色应用主题', (tester) async {
        final (ui, _) = await _pumpOverlay(
          tester,
          theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
        );
        for (final popup in <MoPlayerPopup>[
          MoPlayerPopup.subtitles,
          MoPlayerPopup.audio,
          MoPlayerPopup.speed,
          MoPlayerPopup.settings,
        ]) {
          ui.open(popup);
          await tester.pump();
          final panel = find.byType(MoPPanel).first;
          expect(_panelColor(tester, panel), MoPlayerColors.panel,
              reason: '$popup');
        }
        // 播放层里没有改造的 Material 件也按深色主题画，tooltip 是播放层的深色面。
        final themed = Theme.of(tester.element(find.byType(MoPlayerLayerBody)));
        expect(themed.brightness, Brightness.dark);
        final tooltip = themed.tooltipTheme.decoration as BoxDecoration?;
        expect(tooltip?.color, MoPlayerColors.panel);
      });
    }
  });

  group('外框里的标题条', () {
    final pages = buildUnifiedAppPages(
      availability: const AppPageAvailability(
        showWebDAV: false,
        showDownloader: true,
      ),
    );

    Widget frame(
      TabController controller, {
      bool fullscreen = false,
      VoidCallback? onCloseVideo,
      _VideoGestures? video,
    }) {
      return MaterialApp(
        theme: AppTheme.lightTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MoShellFrame(
          pageDefinitions: pages,
          pages: [
            for (final page in pages)
              page.id == AppPageIds.video && video != null
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => video.taps++,
                      onDoubleTap: () => video.doubleTaps++,
                      child: const ColoredBox(color: Colors.black),
                    )
                  : Center(child: Text('page:${page.id}')),
          ],
          tabController: controller,
          hasVideo: true,
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          onCloseVideo: onCloseVideo,
          playerChromeBuilder: (context, build) => build(fullscreen),
          playerTitleBuilder: (context) =>
              const MoPlayerTitles(title: '星屑邮局', episode: '第 8 集'),
        ),
      );
    }

    testWidgets('返回、标题、置顶、窗口按钮；没有临时收起按钮和小窗', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(
        length: pages.length,
        vsync: tester,
        initialIndex: appPageIndexById(pages, AppPageIds.video),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(frame(controller));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-player-back')), findsOneWidget);
      expect(find.text('星屑邮局'), findsOneWidget);
      expect(find.text('第 8 集'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-player-pin')), findsOneWidget);
      expect(find.byTooltip('最小化'), findsOneWidget);
      expect(find.byIcon(Icons.close_fullscreen_rounded), findsNothing);
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);
      // 返回在最左边，窗口按钮在最右边。
      expect(tester.getTopLeft(find.byKey(const ValueKey('mo-player-back'))).dx,
          lessThan(40));
    });

    testWidgets('uosc 界面时摩多自己画的顶栏照 uosc 的样子（空页的返回键也一样）', (tester) async {
      MoShellFrame.uoscChromeForTest = true;
      addTearDown(() => MoShellFrame.uoscChromeForTest = null);
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(
        length: pages.length,
        vsync: tester,
        initialIndex: appPageIndexById(pages, AppPageIds.video),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(frame(controller));
      await tester.pumpAndSettle();
      // 返回键 40 × 40 贴左上角，图标 20 离左离顶各 10
      final back = find.byKey(const ValueKey('mo-player-back'));
      expect(tester.getRect(find.descendant(of: back, matching: find.byType(Container)).first),
          const Rect.fromLTWH(0, 0, 40, 40));
      // 图标是 uosc 那套图标字体里同名的字形（测试里没有那个字体，不量字形的框）
      final backKey = tester.widget<MoUoscTopKey>(back);
      expect((backKey.glyph, backKey.width), ('arrow_back', 40.0));
      // 右边：置顶、最小化、最大化、关闭都是 46 × 40 挨着贴右
      final close = find.byKey(const ValueKey('mo-player-close'));
      expect(tester.getRect(find.descendant(of: close, matching: find.byType(Container)).first),
          const Rect.fromLTWH(1280 - 46, 0, 46, 40));
      final pin = find.byKey(const ValueKey('mo-player-pin'));
      expect(tester.getRect(find.descendant(of: pin, matching: find.byType(Container)).first),
          const Rect.fromLTWH(1280 - 46 * 4, 0, 46, 40));
      // 没置顶：空心图钉（同一个字形只描边），置顶：实心
      expect(tester.widget<MoUoscTopKey>(pin).glyph, 'push_pin');
      expect(tester.widget<MoUoscTopKey>(pin).outline, isTrue);
      final pinText = tester.widget<Text>(find.descendant(of: pin, matching: find.byType(Text)));
      expect(pinText.style!.foreground!.style, PaintingStyle.stroke);
      expect(pinText.style!.foreground!.strokeWidth, 1.5);
      MoWindowPin.pinned.value = true;
      addTearDown(() => MoWindowPin.pinned.value = false);
      await tester.pump();
      expect(tester.widget<MoUoscTopKey>(pin).outline, isFalse);
      expect(tester.widget<Text>(find.descendant(of: pin, matching: find.byType(Text))).style!.foreground, isNull);
      // 窗口键：图标平时白 72%
      final minText = tester.widget<Text>(
          find.descendant(of: find.byKey(const ValueKey('mo-player-minimize')), matching: find.byType(Text)));
      expect(minText.style!.color!.a, closeTo(0.72, 0.01));
      expect(minText.style!.fontFamily, MoUoscTopKey.fontFamily);
    });

    testWidgets('顶栏的空白处：点一下、双击都不传给视频（双击只最大化窗口）', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(
        length: pages.length,
        vsync: tester,
        initialIndex: appPageIndexById(pages, AppPageIds.video),
      );
      addTearDown(controller.dispose);
      final video = _VideoGestures();
      await tester.pumpWidget(frame(controller, video: video));
      await tester.pumpAndSettle();
      // 标题和右边窗口按钮之间的空白。
      await tester.tapAt(const Offset(700, 20));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(const Offset(700, 20));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(700, 20));
      await tester.pump(const Duration(milliseconds: 500));
      expect(video.total, 0, reason: '$video');
      // 顶栏下面的画面照常。
      await tester.tapAt(const Offset(700, 300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(video.taps, 1);
    });

    testWidgets('全屏时没有窗口按钮，返回和标题还在', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(
        length: pages.length,
        vsync: tester,
        initialIndex: appPageIndexById(pages, AppPageIds.video),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(frame(controller, fullscreen: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-player-back')), findsOneWidget);
      expect(find.byTooltip('最小化'), findsNothing);
    });

    testWidgets('关闭视频：先回到进来之前的页面再停止播放', (tester) async {
      await _setWindowSize(tester, const Size(1280, 800));
      final controller = TabController(
        length: pages.length,
        vsync: tester,
        initialIndex: appPageIndexById(pages, AppPageIds.home),
      );
      addTearDown(controller.dispose);
      var closes = 0;
      await tester.pumpWidget(frame(controller, onCloseVideo: () => closes++));
      await tester.pumpAndSettle();
      controller.index = appPageIndexById(pages, AppPageIds.video);
      await tester.pumpAndSettle();
      final scope = MoPlayerLayerScope.maybeOf(
          tester.element(find.text('page:${AppPageIds.video}')));
      expect(scope?.playerLayerActive, isTrue);
      scope!.onCloseVideo!();
      await tester.pumpAndSettle();
      expect(closes, 1);
      expect(controller.index, appPageIndexById(pages, AppPageIds.home));
    });
  });
}

