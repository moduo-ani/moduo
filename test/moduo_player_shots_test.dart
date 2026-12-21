import 'dart:io';

import 'moduo_canvas.dart';
import 'moduo_d1_shots.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_playlist_view.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/player_abstraction/player_abstraction.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 截图集 P：播放器（播放层）。外框里放播放层，画面是占位的渐变，播放状态是编的（和 moduo_player_ui_test.dart
/// 的假对象同一套：星屑邮局第 8 集，12:47 / 23:40）。平时跳过，`MODUO_CANVAS_DIR` 时存图。
const _fonts = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
  'Microsoft YaHei': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

Future<void> _loadFonts() async {
  for (final e in _fonts.entries) {
    final l = FontLoader(e.key);
    for (final p in e.value) {
      l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await l.load();
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final rel in ['artifacts/material_fonts/materialicons-regular.otf', 'bin/cache/artifacts/material_fonts/materialicons-regular.otf']) {
      final f = File('${dir.path}/$rel');
      if (f.existsSync()) {
        await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
        return;
      }
    }
    dir = dir.parent;
  }
}

final List<UnifiedAppPage> _pages = buildUnifiedAppPages(availability: const AppPageAvailability(showWebDAV: false, showDownloader: true));

/// 占位的画面：斜着的深色渐变（真实画面是播放内核画的，测试里没有）。
class _Frame extends StatelessWidget {
  const _Frame();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2B3A44), Color(0xFF151C21), Color(0xFF0B0E10)],
          ),
        ),
      );
}

void main() {
  final key = GlobalKey();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  /// 只往前走一小段：播放中控制层 2.5 秒没动静会淡出，拍之前不能等太久。
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> cv(WidgetTester t, String id, String state, String note, {required String test}) =>
      moCanvasShot(t, key, id: id, page: '播放器', state: state, note: note, test: test);

  Future<(MoPlayerUiController, _FakeModel)> host(WidgetTester t, {bool fullscreen = false}) async {
    await t.runAsync(_loadFonts);
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tabs = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, AppPageIds.video));
    addTearDown(tabs.dispose);
    final ui = MoPlayerUiController();
    addTearDown(ui.dispose);
    final vs = _FakeModel()..fullscreen = fullscreen;
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MoShellFrame(
          pageDefinitions: _pages,
          pages: [
            for (final p in _pages)
              p.id == AppPageIds.video
                  ? Stack(children: [const Positioned.fill(child: _Frame()), MoPlayerOverlay(controller: ui, model: vs)])
                  : const SizedBox.shrink(),
          ],
          tabController: tabs,
          hasVideo: true,
          isMaximized: false,
          onMinimize: () {},
          onMaximizeRestore: () {},
          onClose: () {},
          onOpenSettings: () {},
          onStartWindowDrag: () {},
          onOpenFile: () {},
          onCloseVideo: () {},
          playerChromeBuilder: (context, build) => build(fullscreen),
          playerTitleBuilder: (context) => const MoPlayerTitles(title: '星屑邮局', episode: '第 8 集'),
        ),
      ),
    ));
    await settle(t);
    return (ui, vs);
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    MoBangumiSync.instance.dispose();
    MoBangumiSync.debugInstance = null;
  }

  /// 关掉开着的菜单、面板，控制层重新出来。
  Future<void> reset(WidgetTester t, MoPlayerUiController ui, _FakeModel vs) async {
    ui.close();
    vs.setShowControls(true);
    await settle(t);
  }

  testWidgets('弹幕截图：控制条（弹幕开、关）、弹幕页签（两条轨道、没有轨道）', (t) async {
    final (ui, vs) = await host(t);
    await moD1Shot(t, key, '控制条-弹幕开');
    vs.danmakuShown = false;
    vs.notifyListeners();
    await settle(t);
    await moD1Shot(t, key, '控制条-弹幕关');
    vs.danmakuShown = true;
    ui.openSettings(MoSettingsTab.danmaku);
    await settle(t);
    await moD1Shot(t, key, '面板-弹幕-没有轨道');
    vs.danmakuTracks = const [
      MoDanmakuTrack(id: 'ep08', name: '[晨星字幕组] 星屑邮局 - 08 [1080p].xml', count: 1284, enabled: true, auto: true),
      MoDanmakuTrack(id: 'extra', name: '星屑邮局 08 补充弹幕.json', count: 312, enabled: false),
    ];
    vs.danmakuDelay = 0.5;
    vs.notifyListeners();
    await settle(t);
    await moD1Shot(t, key, '面板-弹幕-两条轨道');
    await finish(t);
  }, skip: moD1ShotsSkip);

  testWidgets('截图集 P 播放器 控制层和菜单', (t) async {
    const test = '截图集 P 播放器 控制层和菜单';
    await HotkeyService().loadShortcuts();
    final (ui, vs) = await host(t);
    await cv(t, 'P-01', '播放中', '1440 宽；星屑邮局第 8 集，12:47 / 23:40，鼠标在画面上，控制层出来；下一集右边是方块的「关闭该视频」', test: test);

    vs.statusValue = PlayerStatus.paused;
    vs.notifyListeners();
    await settle(t);
    await cv(t, 'P-02', '暂停', '暂停时控制层一直在', test: test);
    vs.statusValue = PlayerStatus.playing;
    vs.notifyListeners();
    await reset(t, ui, vs);

    await t.tap(find.byIcon(Icons.subtitles_outlined));
    await settle(t);
    await cv(t, 'P-03', '字幕菜单', '内封一条中文字幕，字幕延迟 +0.2 秒', test: test);
    await reset(t, ui, vs);

    await t.tap(find.byIcon(Icons.graphic_eq_rounded));
    await settle(t);
    await cv(t, 'P-04', '音轨菜单', '两条音轨：FLAC 2.0、评论音轨', test: test);
    await reset(t, ui, vs);

    await t.tap(find.text('1.0×'));
    await settle(t);
    await cv(t, 'P-05', '倍速菜单', '0.5～3.0', test: test);
    await reset(t, ui, vs);

    await t.tap(find.byIcon(Icons.playlist_play_rounded));
    await settle(t);
    await cv(t, 'P-06', '选集面板', '同一文件夹的第 5～9 集，当前第 8 集', test: test);
    await reset(t, ui, vs);

    await t.tap(find.byIcon(Icons.tune_rounded));
    await settle(t);
    await cv(t, 'P-07', '播放设置 · 画面', '四个页签，弹幕置灰', test: test);
    await t.tap(find.text('字幕样式'));
    await settle(t);
    await cv(t, 'P-08', '播放设置 · 字幕样式', '字号、位置、描边、阴影、字体', test: test);
    await t.tap(find.text('播放信息'));
    await settle(t);
    await cv(t, 'P-09', '播放设置 · 播放信息', '文件、内核、音视频参数', test: test);
    await reset(t, ui, vs);

    MoPlayerUiBridge.openContextMenu(const Offset(820, 420));
    await settle(t);
    await cv(t, 'P-10', '右键菜单', '在画面上点右键；最下面是「关闭视频」', test: test);
    await reset(t, ui, vs);

    vs.skipSegment = SkipSegment(kind: SkipSegmentKind.opening, source: SkipSegmentSource.values.first, startSeconds: 60, endSeconds: 150);
    vs.notifyListeners();
    await settle(t);
    await cv(t, 'P-11', '跳过片头', '在片头里：「跳过片头」，带按键提示 S', test: test);
    vs.skipSegment = null;
    vs.notifyListeners();
    await reset(t, ui, vs);

    ui.showOsd(const MoOsdEvent.volume(0.65));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await cv(t, 'P-12', '音量提示', '按 ↑ ↓ 或滚轮调音量时的提示，1.2 秒后消失', test: test);
    await t.pump(const Duration(seconds: 2));
    await reset(t, ui, vs);

    moShowScreenshotResult(t.element(find.byType(MoPlayerLayerBody)), r'C:\Users\me\Pictures\Moduo\星屑邮局 08 12-47.jpg');
    // 提示条淡入：第一帧只是起点，再走 400 毫秒才完全出来。
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await cv(t, 'P-13', '截图提示条', '「截图已保存」加「打开文件夹」，路径在悬停提示里', test: test);
    await t.pump(const Duration(seconds: 6));
    await reset(t, ui, vs);

    vs.nextPreview = const MoNextEpisodePreview(path: r'D:\anime\星屑邮局\[晨星字幕组] 星屑邮局 - 09 [1080p].mkv', title: '第 9 集');
    vs.timeMs.value = const Duration(minutes: 23, seconds: 30).inMilliseconds.toDouble();
    await settle(t);
    await settle(t);
    await cv(t, 'P-14', '下一集提示', '剩 10 秒：倒计时卡，「立即播放」「取消」', test: test);
    await finish(t);
  }, skip: moCanvasSkip);

  // 打开视频时外框盖的那一层：「正在打开」、等了超过 10 秒、「打不开」。打开状态用全局的
  // MoPlayerOpening（外框里的那一层读它），底座的播放状态是假的。
  testWidgets('截图集 P 播放器 正在打开、打不开', (t) async {
    const test = '截图集 P 播放器 正在打开、打不开';
    const path = r'D:\anime\星屑邮局\[晨星字幕组] 星屑邮局 - 09 [1080p].mkv';
    final opening = MoPlayerOpening.instance;
    addTearDown(opening.clear);
    final vps = _FakeVideoState();
    await t.runAsync(_loadFonts);
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tabs = TabController(length: _pages.length, vsync: t, initialIndex: appPageIndexById(_pages, AppPageIds.video));
    addTearDown(tabs.dispose);
    opening.begin(PlayableItem(videoPath: path), now: DateTime.now());
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: ChangeNotifierProvider<VideoPlayerState>.value(
        value: vps,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MoShellFrame(
            pageDefinitions: _pages,
            pages: [for (final p in _pages) p.id == AppPageIds.video ? const _Frame() : const SizedBox.shrink()],
            tabController: tabs,
            hasVideo: false,
            playerOpening: true,
            isMaximized: false,
            onMinimize: () {},
            onMaximizeRestore: () {},
            onClose: () {},
            onOpenSettings: () {},
            onStartWindowDrag: () {},
            onOpenFile: () {},
            onCloseVideo: () {},
            playerChromeBuilder: (context, build) => build(false),
            playerTitleBuilder: (context) => const MoPlayerTitles(title: '星屑邮局', episode: '第 9 集'),
          ),
        ),
      ),
    ));
    await settle(t);
    await cv(t, 'P-16', '正在打开', '1440 宽；从媒体库点了第 9 集：转圈和「正在打开 星屑邮局 第 9 集」', test: test);

    opening.begin(PlayableItem(videoPath: path), now: DateTime.now().subtract(const Duration(seconds: 11)));
    vps.set('statusMessages', <String>['正在初始化播放器...', '正在读取视频文件...']);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    await cv(t, 'P-16a', '正在打开 · 超过 10 秒', '等了 10 秒还没开始播：下面一行在等什么，和「取消」', test: test);

    vps.set('status', PlayerStatus.error);
    vps.set('error', '播放器打开媒体失败: 找不到文件');
    await settle(t);
    await cv(t, 'P-17', '打不开', '播放器报错：原因一行，「重试」「返回」', test: test);
    opening.clear();
    await finish(t);
  }, skip: moCanvasSkip);

  testWidgets('截图集 P 播放器 全屏', (t) async {
    const test = '截图集 P 播放器 全屏';
    await host(t, fullscreen: true);
    await cv(t, 'P-15', '全屏', '全屏时顶栏只有返回和标题，没有窗口按钮', test: test);
    await finish(t);
  }, skip: moCanvasSkip);
}

// ----------------------------------------------------------------- 假对象（照 moduo_player_ui_test.dart）

/// 「正在打开」那一层读的底座播放状态（照 moduo_finish_test.dart）：只回这几项。
class _FakeVideoState extends ChangeNotifier implements VideoPlayerState {
  final Map<String, Object?> values = <String, Object?>{
    'status': PlayerStatus.loading,
    'hasVideo': false,
    'error': null,
    'statusMessages': <String>['正在初始化播放器...'],
    'currentVideoPath': null,
  };

  void set(String key, Object? value) {
    values[key] = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString().replaceFirst('Symbol("', '').replaceFirst('")', '');
    if (invocation.isGetter && values.containsKey(name)) return values[name];
    return super.noSuchMethod(invocation);
  }
}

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
  Future<MoNextEpisodePreview?> moPeekNextEpisode() async => nextPreview;

  /// 截图 P-14：下一集是哪一集。
  MoNextEpisodePreview? nextPreview;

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
  void moRefreshOnlineDanmaku() {}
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
    const paths = <String>[
      '[晨星字幕组] 星屑邮局 - 05 [1080p].mkv',
      '[晨星字幕组] 星屑邮局 - 06 [1080p].mkv',
      '[晨星字幕组] 星屑邮局 - 07 [1080p].mkv',
      '[晨星字幕组] 星屑邮局 - 08 [1080p].mkv',
      '[晨星字幕组] 星屑邮局 - 09 [1080p].mkv',
    ];
    return Builder(
      builder: (context) => builder(
        context,
        MoPlaylistView(
          loading: false,
          error: null,
          title: '星屑邮局',
          paths: paths,
          displayNameOf: (p) => '第 ${int.parse(p.split(' - ')[1].substring(0, 2))} 集',
          isCurrent: (p) => p.contains(' - 08 '),
          remoteHistoryOf: (_) => null,
          play: (_) async => onClose(),
        ),
      ),
    );
  }
}
