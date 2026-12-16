import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/player/mo_mpv_panel.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_lift.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart' show moVideoHeightIn, moNextEpisodeCardTitle;
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart' show MoPlayerPopup;
import 'package:nipaplay/moduo/player/ui/mo_player_menus.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/services/file_picker_service.dart';
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/utils/subtitle_language_utils.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 播放界面建在 uosc 上（默认；`MODUO_PLAYER_UI=osc` 切回 osc.lua）：控制条、顶栏、进度条、菜单都由 mpv 那侧的 uosc 画
/// （`windows/uosc`，见那里的 来源.md），摩多这边只做两件事：
/// - 菜单的数据：字幕、音轨、倍速菜单由摩多拼好发给 uosc（`moduo-menu`，uosc 里摩多自己的 ModuoMenu），选中的那一项用摩多的命令回来
///   （`user-data/moduo/cmd`，[MoNativeVideo] 轮询后交给 [handle]），切换照摩多自己的规矩（记住选择、提示）；
/// - 托管按钮的状态：弹幕开关、上一集、下一集（没有时变灰）、全屏 / 退出全屏，用 `set-button` 告诉 uosc。
/// 按钮通知摩多执行、拖动交给宿主窗口那一层不在这里，见 windows/mpv-scripts/说明.md 末尾的约定。
abstract final class MoUosc {
  /// 默认用 uosc；`MODUO_PLAYER_UI=osc` 切回原来的 osc.lua（新界面用稳以前留着）。
  static final bool enabled = Platform.environment['MODUO_PLAYER_UI'] != 'osc';

  static List<MoSubtitlePref> _subtitles = const <MoSubtitlePref>[];
  static final Map<String, String> _buttonsSent = <String, String>{};

  /// 新的 mpv（新窗口）：按钮状态要重新告诉它。
  static void reset() {
    _buttonsSent.clear();
    _controlsShown = null;
  }

  static Future<void> _send(VideoPlayerState vs, List<String> args) async {
    try {
      await vs.player.runKernelCommand(args);
    } catch (_) {}
  }

  /// 菜单的一行：[hint] 写在右边（当前值），[sub] 是第二行（轨道的说明），[toggle] 是右边的开关。
  /// [submenu]：末尾一个 `chevron_right`，选了打开下一级菜单；[disabled]：灰掉、点不了。
  static Map<String, Object?> _item(String title, String command,
          {String? hint,
          String? sub,
          bool? toggle,
          bool active = false,
          String? icon,
          bool separator = false,
          bool submenu = false,
          bool disabled = false}) =>
      <String, Object?>{
        'title': title,
        if (hint != null && hint.isNotEmpty) 'hint': hint,
        if (sub != null && sub.isNotEmpty) 'sub': sub,
        if (toggle != null) 'toggle': toggle,
        if (active) 'active': true,
        if (icon != null) 'icon': icon,
        if (separator) 'separator': true,
        if (submenu) 'submenu': true,
        if (disabled) 'disabled': true,
        'value': 'set user-data/moduo/cmd $command',
      };

  /// 底栏按钮弹出的菜单（uosc 里摩多自己的 ModuoMenu，「弹出菜单三种」的第一种：没有标题、不压暗、控件不藏）。
  /// [title] 只用在日志里。
  /// 菜单和播放设置面板同一时间只开一个：开菜单时面板收起。
  /// [title]：标题行的菜单名（右键菜单没有标题行）；[headToggle] / [headCommand]：标题行右边的总开关和
  /// 点它执行的摩多命令（字幕菜单的「显示」）。
  static Future<void> _open(VideoPlayerState vs, String type, String title, List<Map<String, Object?>> items,
      {bool? headToggle, String? headCommand}) {
    if (MoMpvPanel.isOpen) MoMpvPanel.close();
    return _send(vs, <String>[
        'script-message-to',
        'uosc',
        'moduo-menu',
        jsonEncode(<String, Object?>{
          'type': type,
          if (type != 'moduo-context') 'title': title,
          if (headToggle != null) 'head_toggle': headToggle,
          if (headCommand != null) 'head_command': 'set user-data/moduo/cmd $headCommand',
          'items': items,
        }),
      ]);
  }

  /// 关上 uosc 里开着的菜单（开播放设置面板时）。
  static void closeMenu(VideoPlayerState vs) => unawaited(_send(vs, <String>['script-message-to', 'uosc', 'moduo-menu-close']));

  /// mpv 的窗口藏起来、要再露出来时：顶栏、控制条马上藏好（不淡出），光标当作不在窗口里，露出后光标真的动了才按位置
  /// 显示（不然点小球展开时控件自己闪一下）。
  static void hideUi(VideoPlayerState vs) => unawaited(_send(vs, <String>['script-message-to', 'uosc', 'moduo-hide-ui']));

  // ------------------------------------------------------------------ 字幕

  static String _embeddedTitle(MoTrackPref track) {
    final language = (track.language ?? '').trim();
    final title = (track.title ?? '').trim();
    if (language.isNotEmpty) {
      return moLanguageInOwnScript(getSubtitleLanguageName(language, unknownLabel: language));
    }
    if (title.isNotEmpty) return title;
    return '#${track.index + 1}';
  }

  static String _embeddedHint(VideoPlayerState vs, MoTrackPref track) {
    final parts = <String>[MoPlayerText.embedded];
    final tracks = vs.player.mediaInfo.subtitle ?? const [];
    final info = track.index >= 0 && track.index < tracks.length ? tracks[track.index] : null;
    final codec = (info?.metadata['codec'] ?? info?.metadata['codec_name'] ?? '').toString().trim();
    if (codec.isNotEmpty) parts.add(moSubtitleCodecLabel(codec));
    final title = (track.title ?? '').trim();
    if (title.isNotEmpty && (track.language ?? '').trim().isNotEmpty) parts.add(title);
    return parts.join(' · ');
  }

  static bool _isCurrent(MoSubtitlePref option, MoSubtitlePref current) {
    if (option.kind != current.kind) return false;
    switch (option.kind) {
      case MoSubtitleKind.off:
        return true;
      case MoSubtitleKind.external:
        return option.path == current.path;
      case MoSubtitleKind.embedded:
        return option.track!.index == current.track!.index;
    }
  }

  static Future<void> openSubtitles(VideoPlayerState vs) async {
    final tracks = await _subtitleTrackItems(vs);
    final has = _subtitles.isNotEmpty;
    // 字幕菜单：标题行「显示」开关（默认开，没有字幕也开）；轨道
    // 单选；分隔线下面字幕延迟（−、值、+，0.1 秒，点值归零，没有字幕时灰掉）、载入外挂字幕、字幕样式 ›（开播放设置
    // 面板的字幕样式页）。原来的「更多设置」去掉。
    final items = <Map<String, Object?>>[
      ...tracks,
      <String, Object?>{
        'title': MoPlayerText.subtitleDelay,
        'icon': 'timer',
        if (!has) 'disabled': true,
        'value': 'ignore',
        'stepper': <String, Object?>{
          'value': _delayText(vs.moCurrentSubtitleDelay),
          'minus': 'set user-data/moduo/cmd msub-delay-',
          'plus': 'set user-data/moduo/cmd msub-delay+',
          'reset': 'set user-data/moduo/cmd msub-delay0',
        },
      },
      _item(MoPlayerText.loadSubtitle, 'msub-load', icon: 'folder_open'),
      _item(MoPlayerText.tabSubtitleStyle, 'panel-subtitle-style', icon: 'text_fields', submenu: true),
    ];
    // 「显示」开关在标题行右边
    await _open(vs, 'moduo-subtitles', MoPlayerText.subtitles, items,
        headToggle: vs.moSubtitlesVisible, headCommand: 'msub-toggle');
  }

  /// 字幕轨道那几行（单选；没有字幕时一行「这个视频没有字幕」），最后一行下面带分隔线。顺带记下 [_subtitles]（选了
  /// msub-<序号> 时用）。
  static Future<List<Map<String, Object?>>> _subtitleTrackItems(VideoPlayerState vs) async {
    List<MoSubtitlePref> options;
    try {
      options = await vs.moSubtitleOptions();
    } catch (e) {
      debugPrint('[MoUosc] 读取字幕列表失败: $e');
      options = const <MoSubtitlePref>[];
    }
    _subtitles = options.where((o) => o.kind != MoSubtitleKind.off).toList(growable: false);
    // 列表和「当前」都照 mpv 的 track-list 和 sid（mpv 接管时；摩多自己的轨道表开片后会被清空重建）
    final current = await vs.moLiveSubtitlePref();
    final video = vs.currentVideoPath;
    final has = _subtitles.isNotEmpty;
    return <Map<String, Object?>>[
      if (!has) _item(MoPlayerText.noSubtitles, 'none', disabled: true, separator: true),
      for (var i = 0; i < _subtitles.length; i++)
        _subtitles[i].kind == MoSubtitleKind.external
            ? _item(moExternalSubtitleTitle(_subtitles[i].path!, video), 'msub-$i',
                sub: MoPlayerText.external, active: _isCurrent(_subtitles[i], current),
                separator: i == _subtitles.length - 1)
            : _item(_embeddedTitle(_subtitles[i].track!), 'msub-$i',
                sub: _embeddedHint(vs, _subtitles[i].track!), active: _isCurrent(_subtitles[i], current),
                separator: i == _subtitles.length - 1),
    ];
  }

  /// 字幕延迟的值：「+0.2 秒」「0.0 秒」「−0.3 秒」。
  static String _delayText(double seconds) {
    final v = (seconds * 10).round() / 10;
    if (v == 0) return '0.0 秒';
    return '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)} 秒';
  }

  // ------------------------------------------------------------------ 音轨、倍速

  static Future<void> openAudio(VideoPlayerState vs) async =>
      _open(vs, 'moduo-audio', MoPlayerText.audio, await _audioItems(vs));

  static Future<List<Map<String, Object?>>> _audioItems(VideoPlayerState vs) async {
    // 列表、当前那条、选了切哪条都照 mpv 的 track-list 和 aid（mpv 接管时，[MoPlayerActions.moAudioOptions]）
    final tracks = await vs.moAudioOptions();
    return <Map<String, Object?>>[
      if (tracks.isEmpty) _item(MoPlayerText.noAudioTracks, 'none'),
      for (final t in tracks)
        () {
          final i = t.index;
          final language = (t.language ?? '').trim();
          final title = (t.title ?? '').trim();
          final name = language.isNotEmpty
              ? getSubtitleLanguageName(language, unknownLabel: language)
              : (title.isNotEmpty ? title : '#${i + 1}');
          final codec = (t.codec ?? '').trim();
          return _item(language.isNotEmpty && title.isNotEmpty ? '$name · $title' : name, 'maud-$i',
              sub: <String>[if (t.external) MoPlayerText.external, if (codec.isNotEmpty) codec.toUpperCase()]
                  .join(' · '),
              active: t.active);
        }(),
    ];
  }

  static Future<void> openSpeed(VideoPlayerState vs) => _open(vs, 'moduo-speed', MoPlayerText.speed, _speedItems(vs));

  static List<Map<String, Object?>> _speedItems(VideoPlayerState vs) {
    final rate = vs.playbackRate;
    return <Map<String, Object?>>[
      for (final v in MoSpeedMenu.presets)
        _item('${v == v.roundToDouble() ? v.toStringAsFixed(1) : v}×', 'mspeed-$v',
            hint: v == 1.0 ? '正常' : null, active: (v - rate).abs() < 0.001),
    ];
  }

  // ------------------------------------------------------------------ 右键菜单、画面比例

  static String _rate(double v) => '${v == v.roundToDouble() ? v.toStringAsFixed(1) : v}×';

  static List<(VideoAspectMode, String)> get _aspects => <(VideoAspectMode, String)>[
        (VideoAspectMode.contain, MoPlayerText.aspectAuto),
        (VideoAspectMode.ratio16x9, '16:9'),
        (VideoAspectMode.ratio4x3, '4:3'),
        (VideoAspectMode.cover, MoPlayerText.aspectCover),
        (VideoAspectMode.fill, MoPlayerText.aspectFill),
      ];

  static Future<String> _currentSubtitleLabel(VideoPlayerState vs) async {
    final current = await vs.moLiveSubtitlePref();
    switch (current.kind) {
      case MoSubtitleKind.off:
        return '关';
      case MoSubtitleKind.external:
        return moExternalSubtitleTitle(current.path!, vs.currentVideoPath);
      case MoSubtitleKind.embedded:
        return _embeddedTitle(current.track!);
    }
  }

  static Future<String> _currentAudioLabel(VideoPlayerState vs) async {
    final t = (await vs.moAudioOptions()).where((o) => o.active).firstOrNull;
    if (t == null) return '';
    final language = (t.language ?? '').trim();
    final title = (t.title ?? '').trim();
    return language.isNotEmpty
        ? getSubtitleLanguageName(language, unknownLabel: language)
        : (title.isNotEmpty ? title : '#${t.index + 1}');
  }

  /// 视频上右键：五组，右边写快捷键（照快捷键设置）或当前值；字幕、音轨、倍速、
  /// 画面比例是下一级菜单：光标停上去就在旁边展开、一级留着，下一级的
  /// 内容随这个菜单一起发过去。
  static Future<void> openContext(VideoPlayerState vs) async {
    final keys = HotkeyService().allShortcuts;
    String key(String action) => (keys[action] ?? '').trim();
    final playing = vs.status == PlayerStatus.playing;
    final shotCmd = vs.screenshotCaptureIncludesSubtitles ? 'shot-subtitles' : 'shot-video';
    final aspect = _aspects.where((a) => a.$1 == vs.videoAspectMode).map((a) => a.$2).firstOrNull ?? '';
    final subtitleLabel = await _currentSubtitleLabel(vs);
    final audioLabel = await _currentAudioLabel(vs);
    final items = <Map<String, Object?>>[
      _item(playing ? '暂停' : '播放', 'ctx-play-pause', icon: playing ? 'pause' : 'play_arrow', hint: key('play_pause')),
      _item('上一集', 'prev',
          icon: 'skip_previous', hint: key('previous_episode'), disabled: !vs.canPlayPreviousEpisode),
      _item('下一集', 'next',
          icon: 'skip_next', hint: key('next_episode'), disabled: !vs.canPlayNextEpisode, separator: true),
      _withChildren(
          _item(MoPlayerText.subtitles, 'menu-subtitles', icon: 'subtitles', hint: subtitleLabel, submenu: true),
          'moduo-subtitles',
          await _subtitleChildren(vs)),
      _withChildren(_item(MoPlayerText.audio, 'menu-audio', icon: 'graphic_eq', hint: audioLabel, submenu: true),
          'moduo-audio', await _audioItems(vs)),
      _withChildren(_item(MoPlayerText.speed, 'speed-menu', icon: 'speed', hint: _rate(vs.playbackRate), submenu: true),
          'moduo-speed', _speedItems(vs)),
      _item(vs.danmakuVisible ? '隐藏弹幕' : '显示弹幕', 'danmaku',
          icon: vs.danmakuVisible ? 'comments_disabled' : 'chat_bubble_outline',
          hint: key('toggle_danmaku'),
          separator: true),
      _item(MoPlayerText.screenshot, shotCmd, icon: 'photo_camera', hint: key('screenshot')),
      if (vs.supportsVideoAspectModes)
        _withChildren(_item(MoPlayerText.aspectRatio, 'menu-aspect', icon: 'aspect_ratio', hint: aspect, submenu: true),
            'moduo-aspect', _aspectItems(vs)),
      _item('下一帧', 'ctx-frame-step', icon: 'skip_next', hint: key('step_forward'), separator: true),
      _item('播放设置', 'panel-settings', icon: 'tune', hint: key('toggle_settings_panel')),
      _item('窗口置顶', 'hk:toggle_always_on_top',
          icon: 'push_pin', active: MoWindowPin.pinned.value, hint: key('toggle_always_on_top')),
      _item(vs.isFullscreen ? '退出全屏' : '全屏', 'fullscreen',
          icon: vs.isFullscreen ? 'fullscreen_exit' : 'fullscreen', hint: key('fullscreen'), separator: true),
      _item('关闭视频', 'close-video', icon: 'close'),
    ];
    await _open(vs, 'moduo-context', '右键菜单', items);
  }

  static Future<void> openAspect(VideoPlayerState vs) =>
      _open(vs, 'moduo-aspect', MoPlayerText.aspectRatio, _aspectItems(vs));

  static List<Map<String, Object?>> _aspectItems(VideoPlayerState vs) => <Map<String, Object?>>[
        for (final a in _aspects) _item(a.$2, 'maspect-${a.$1.name}', active: a.$1 == vs.videoAspectMode),
      ];

  /// 右键菜单里带下一级的那一行：下一级的内容一起带上（光标停上去就在旁边展开，不用再绕摩多一圈），
  /// [type] 定下一级的宽度。
  static Map<String, Object?> _withChildren(Map<String, Object?> row, String type, List<Map<String, Object?>> children) =>
      <String, Object?>{...row, 'children': children, 'children_type': type};

  /// 右键菜单里字幕的下一级：「显示字幕」开关（只切换，不弹底栏的字幕菜单）、轨道、载入外挂字幕、字幕样式。没有标题行，
  /// 延迟的加减留在底栏的字幕菜单里。
  static Future<List<Map<String, Object?>>> _subtitleChildren(VideoPlayerState vs) async {
    final tracks = await _subtitleTrackItems(vs);
    return <Map<String, Object?>>[
      _item('显示字幕', 'msub-toggle-ctx', icon: 'subtitles', toggle: vs.moSubtitlesVisible),
      ...tracks,
      _item(MoPlayerText.loadSubtitle, 'msub-load', icon: 'folder_open'),
      _item(MoPlayerText.tabSubtitleStyle, 'panel-subtitle-style', icon: 'text_fields'),
    ];
  }

  /// 截图选项：截带字幕的还是不带字幕的（截图键沿用这里选的）。
  static Future<void> openScreenshot(VideoPlayerState vs) async {
    final withSubs = vs.screenshotCaptureIncludesSubtitles;
    final items = <Map<String, Object?>>[
      _item(MoPlayerText.screenshotWithSubs, 'mshot-subs', active: withSubs),
      _item(MoPlayerText.screenshotNoSubs, 'mshot-video', active: !withSubs),
    ];
    await _open(vs, 'moduo-screenshot', MoPlayerText.screenshot, items);
  }

  /// uosc 菜单和按钮发回来的命令；不是这里的返回 false。
  static bool handle(VideoPlayerState vs, String cmd) {
    if (_handleFloat(vs, cmd)) return true;
    if (cmd == 'menu-subtitles') {
      unawaited(openSubtitles(vs));
    } else if (cmd == 'menu-audio') {
      unawaited(openAudio(vs));
    } else if (cmd == 'speed-menu') {
      unawaited(openSpeed(vs));
    } else if (cmd == 'menu-screenshot') {
      unawaited(openScreenshot(vs));
    } else if (cmd == 'context-menu') {
      unawaited(openContext(vs));
    } else if (cmd == 'menu-aspect') {
      unawaited(openAspect(vs));
    } else if (cmd.startsWith('maspect-')) {
      final name = cmd.substring(8);
      final mode = VideoAspectMode.values.where((m) => m.name == name).firstOrNull;
      if (mode != null) unawaited(vs.setVideoAspectMode(mode));
    } else if (cmd == 'ctx-play-pause') {
      unawaited(vs.player.runKernelCommand(['cycle', 'pause']).catchError((_) => false));
    } else if (cmd == 'ctx-frame-step') {
      unawaited(vs.player.runKernelCommand(['frame-step']).catchError((_) => false));
    } else if (cmd == 'mshot-subs' || cmd == 'mshot-video') {
      // 记下选择，再让摩多截一张（截图走 MoNativeVideo 的 shot-* 命令）
      final withSubs = cmd == 'mshot-subs';
      unawaited(vs.setScreenshotCaptureIncludesSubtitles(withSubs).then((_) => _send(vs, <String>[
            'set', 'user-data/moduo/cmd', withSubs ? 'shot-subtitles' : 'shot-video',
          ])));
    } else if (cmd == 'msub-toggle-ctx') {
      // 右键菜单字幕下一级的「显示字幕」：只切换（菜单已经收起，不弹底栏的字幕菜单）
      unawaited(vs.moToggleSubtitles());
    } else if (cmd == 'msub-toggle') {
      // 标题行的开关：切完把字幕菜单发回去换上新状态（菜单不关）
      unawaited(vs.moToggleSubtitles().then((_) => openSubtitles(vs)));
    } else if (cmd == 'msub-delay-' || cmd == 'msub-delay+' || cmd == 'msub-delay0') {
      // 字幕延迟的减、加、点值归零：改完把菜单发回去换上新值（菜单不关）
      unawaited(() async {
        if (cmd == 'msub-delay0') {
          await vs.moResetSubtitleDelays();
        } else {
          await vs.moAdjustSubtitleDelay(cmd.endsWith('+') ? 0.1 : -0.1);
        }
        await openSubtitles(vs);
      }());
    } else if (cmd == 'msub-load') {
      unawaited(() async {
        String? path;
        try {
          path = await FilePickerService().pickSubtitleFile();
        } catch (e) {
          debugPrint('[MoUosc] 选择字幕文件失败: $e');
        }
        if (path != null) moLoadSubtitleFile(MoVideoPlayerModel(vs), path);
      }());
    } else if (cmd.startsWith('msub-')) {
      final i = int.tryParse(cmd.substring(5));
      if (i == null || i < 0 || i >= _subtitles.length) return true;
      unawaited(vs.moApplySubtitlePref(_subtitles[i]).then((_) => vs.moRememberSubtitleState(_subtitles[i])));
    } else if (cmd.startsWith('maud-')) {
      final i = int.tryParse(cmd.substring(5));
      if (i != null) vs.moSelectAudioTrack(i);
    } else if (cmd.startsWith('mspeed-')) {
      final v = double.tryParse(cmd.substring(7));
      if (v != null) unawaited(vs.setPlaybackRate(v));
    } else {
      return false;
    }
    return true;
  }

  // ------------------------------------------------------------------ 屏幕提示

  /// 屏幕提示（稿子的样子，uosc 的 ModuoOsd 画）：一次一条，停 1.2 秒。
  static void osdText(VideoPlayerState vs, String text, {String icon = 'info', String? sub}) {
    unawaited(_send(vs, <String>[
      'script-message-to', 'uosc', 'moduo-osd',
      jsonEncode(<String, Object?>{'icon': icon, 'text': text, if (sub != null) 'sub': sub}),
    ]));
  }

  static String _iconOf(MoOsdIcon icon) => switch (icon) {
        MoOsdIcon.subtitles => 'subtitles',
        MoOsdIcon.audio => 'graphic_eq',
        MoOsdIcon.pin => 'push_pin',
        MoOsdIcon.info => 'info',
        MoOsdIcon.danmaku => 'chat_bubble_outline',
        MoOsdIcon.danmakuOff => 'comments_disabled',
      };

  /// 摩多的 OSD 事件（音量、跳转、倍速、字幕延迟、静音、其他状态）照参数表的文案和图标发给 uosc。
  static bool osd(VideoPlayerState vs, MoOsdEvent e) {
    final Map<String, Object?> data;
    switch (e.kind) {
      case MoOsdKind.volume:
        final level = e.value.clamp(0.0, 1.0);
        data = <String, Object?>{
          'icon': level <= 0 ? 'volume_off' : (level < 0.5 ? 'volume_down' : 'volume_up'),
          'text': '${(e.value * 100).round()}%',
          'volume': level,
        };
      case MoOsdKind.seek:
        final s = e.value.round();
        data = <String, Object?>{
          'icon': s >= 0 ? 'fast_forward' : 'fast_rewind',
          'text': '${s >= 0 ? '+' : '−'}${s.abs()} 秒',
          'sub_time': true,
        };
      case MoOsdKind.speed:
        final r = e.value;
        data = <String, Object?>{'icon': 'speed', 'text': '倍速 ${r == r.roundToDouble() ? r.toStringAsFixed(1) : r}×'};
      case MoOsdKind.subtitleDelay:
        data = <String, Object?>{
          'icon': 'subtitles',
          'text': '字幕延迟 ${e.value >= 0 ? '+' : '−'}${e.value.abs().toStringAsFixed(1)} 秒',
        };
      case MoOsdKind.muted:
        data = <String, Object?>{'icon': e.flag ? 'volume_off' : 'volume_up', 'text': e.flag ? '已静音' : '已取消静音'};
      case MoOsdKind.text:
        final label = e.label ?? '';
        if (label.isEmpty) return false;
        data = <String, Object?>{'icon': _iconOf(e.icon), 'text': label};
    }
    unawaited(_send(vs, <String>['script-message-to', 'uosc', 'moduo-osd', jsonEncode(data)]));
    return true;
  }

  // ------------------------------------------------------------------ 浮件（跳过片头、下一集卡）、截图提示条

  /// 片尾开始或剩 15 秒时提前出的下一集卡：和摩多自己的浮件用同一个类（[MoNextEpisodePrompt]）。
  static MoNextEpisodePrompt? _prompt;
  static String? _floatsSent;

  /// 摩多的轮询里大约每 300 毫秒调一次：算出现在该有的浮件（同摩多自己的浮件 MoPlayerFloats 的规矩：
  /// 播完后的倒计时卡 > 提前出的下一集卡 > 跳过片头片尾），只在变了时发给 uosc。
  static void syncFloats(VideoPlayerState vs) {
    if (!enabled) return;
    final prompt = _prompt ??= MoNextEpisodePrompt();
    prompt.tick(MoVideoPlayerModel(vs));
    final service = AutoNextEpisodeService.instance;
    Map<String, Object?>? next;
    if (service.isCountingDown) {
      final total = service.countdownDurationSeconds;
      next = <String, Object?>{
        'title': '下一集 · ${service.remainingSeconds} 秒后播放',
        'name': moNextEpisodeCardTitle(
            path: service.nextEpisodePath, title: service.nextEpisodeTitle, animeId: service.moNextEpisodeAnimeId),
        'progress': total > 0 ? service.remainingSeconds / total : 0,
      };
    } else if (prompt.visible && prompt.preview != null) {
      final p = prompt.preview!;
      final total = prompt.totalSeconds;
      next = <String, Object?>{
        'title': prompt.counting ? '下一集 · ${prompt.remainingSeconds} 秒后播放' : '下一集',
        'name': moNextEpisodeCardTitle(path: p.path, title: p.title, animeId: p.animeId),
        if (prompt.counting && total > 0) 'progress': prompt.remainingSeconds / total,
      };
    }
    Map<String, Object?>? skip;
    final segment = vs.activeSkipSegment;
    if (next == null && vs.hasActiveSkipSegment && segment != null) {
      skip = <String, Object?>{
        'text': segment.kind == SkipSegmentKind.ending ? MoPlayerText.skipEndingButton : MoPlayerText.skipOpeningButton,
        if (moShortcutOf('skip') != null) 'key': moShortcutOf('skip'),
      };
    }
    final json = jsonEncode(<String, Object?>{if (next != null) 'next': next, if (skip != null) 'skip': skip});
    if (json == _floatsSent) return;
    _floatsSent = json;
    unawaited(_send(vs, <String>['script-message-to', 'uosc', 'moduo-floats', json]));
  }

  static String? _lastShot;

  /// 截图已保存：右下角提示条，带「打开」（在资源管理器里选中这个文件）。
  static void shotSaved(VideoPlayerState vs, String path) {
    _lastShot = path;
    unawaited(_send(vs, <String>[
      'script-message-to', 'uosc', 'moduo-toast',
      jsonEncode(<String, Object?>{'text': '截图已保存', 'action': '打开', 'command': 'open-shot'}),
    ]));
  }

  static bool _handleFloat(VideoPlayerState vs, String cmd) {
    final service = AutoNextEpisodeService.instance;
    final prompt = _prompt;
    switch (cmd) {
      case 'float-skip':
        unawaited(vs.skipCurrentSegment());
      case 'float-next-play':
        if (service.isCountingDown) {
          service.moPlayNow();
        } else {
          prompt?.playNow();
        }
      case 'float-next-cancel':
        if (service.isCountingDown) {
          service.cancelAutoNext();
        } else {
          prompt?.cancel();
        }
      case 'open-shot':
        final path = _lastShot;
        if (path != null && Platform.isWindows) unawaited(Process.start('explorer', <String>['/select,', path]));
      default:
        return false;
    }
    return true;
  }

  // ------------------------------------------------------------------ 字幕上移

  static bool? _controlsShown;

  /// 控件出来时字幕上移到离底 112、隐藏后回到 40（参数表「字幕」）。uosc 在控件显隐变化时写
  /// `user-data/moduo/controls-visible`，[MoNativeVideo] 的轮询读到后交给这里；上移本身是摩多原来的
  /// [MoSubtitleLift]（内核字幕调 sub-pos，ASS 上移期间临时打开覆盖）。
  static void followControls(VideoPlayerState vs, bool shown) {
    if (shown == _controlsShown) return;
    _controlsShown = shown;
    final view = ui.PlatformDispatcher.instance.views.first;
    final ratio = view.devicePixelRatio > 0 ? view.devicePixelRatio : 1.0;
    final area = ui.Size(view.physicalSize.width / ratio, view.physicalSize.height / ratio);
    MoSubtitleLift.update(
      controlsVisible: shown && vs.hasVideo,
      videoHeight: moVideoHeightIn(area, vs.aspectRatio),
      player: vs.player,
      kernelAss: _kernelAssActive(vs),
    );
  }

  static bool _kernelAssActive(VideoPlayerState vs) {
    try {
      if (vs.isKernelRenderedExternalAssActive) return true;
      final tracks = vs.player.mediaInfo.subtitle ?? const [];
      for (final i in vs.player.activeSubtitleTracks) {
        if (i < 0 || i >= tracks.length) continue;
        final meta = tracks[i].metadata;
        final codec = (meta['codec'] ?? meta['codec_name'] ?? '').toString().toLowerCase();
        if (codec.contains('ass') || codec.contains('ssa')) return true;
      }
    } catch (_) {}
    return false;
  }

  // ------------------------------------------------------------------ 托管按钮

  static void _button(VideoPlayerState vs, String name, Map<String, Object?> data) {
    final json = jsonEncode(data);
    if (_buttonsSent[name] == json) return;
    _buttonsSent[name] = json;
    unawaited(_send(vs, <String>['script-message-to', 'uosc', 'set-button', name, json]));
  }

  /// 弹幕开关、上一集 / 下一集（没有时变灰）、全屏 / 退出全屏：摩多的状态一变就告诉 uosc（只在变了时发）。
  static void syncButtons(VideoPlayerState vs) {
    if (!enabled) return;
    final danmaku = vs.danmakuVisible;
    _button(vs, 'moduo_danmaku', <String, Object?>{
      'icon': danmaku ? 'chat_bubble_outline' : 'comments_disabled',
      'tooltip': danmaku ? '隐藏弹幕' : '显示弹幕',
      'command': 'set user-data/moduo/cmd hk:toggle_danmaku',
    });
    final prev = vs.hasVideo && vs.canPlayPreviousEpisode;
    final next = vs.hasVideo && vs.canPlayNextEpisode;
    _button(vs, 'moduo_prev', <String, Object?>{
      'icon': 'skip_previous', 'tooltip': '上一集', 'command': 'set user-data/moduo/cmd prev', if (!prev) 'disabled': true,
    });
    _button(vs, 'moduo_next', <String, Object?>{
      'icon': 'skip_next', 'tooltip': '下一集', 'command': 'set user-data/moduo/cmd next', if (!next) 'disabled': true,
    });
    final rate = vs.playbackRate;
    _button(vs, 'moduo_speed', <String, Object?>{
      'icon': 'speed',
      'text': '${rate == rate.roundToDouble() ? rate.toStringAsFixed(1) : rate}×',
      if ((rate - 1.0).abs() > 0.001) 'accent': true,
      'tooltip': '倍速',
      'command': 'set user-data/moduo/cmd speed-menu',
    });
    final withSubs = vs.screenshotCaptureIncludesSubtitles;
    _button(vs, 'moduo_shot', <String, Object?>{
      'icon': 'photo_camera',
      'tooltip': '截图',
      'command': 'set user-data/moduo/cmd ${withSubs ? 'shot-subtitles' : 'shot-video'}',
    });
    _button(vs, 'moduo_shot_more', <String, Object?>{
      'icon': 'arrow_drop_up', 'tooltip': '截图选项', 'command': 'set user-data/moduo/cmd menu-screenshot',
    });
    // 播放设置（从顶栏挪到控制条，截图和全屏之间）：面板开着时选中底色
    final settingsKey = (HotkeyService().allShortcuts['toggle_settings_panel'] ?? '').trim();
    _button(vs, 'moduo_settings', <String, Object?>{
      'icon': 'tune',
      'tooltip': settingsKey.isEmpty ? '播放设置' : '播放设置  $settingsKey',
      'command': 'set user-data/moduo/cmd panel-settings',
      'selected': MoMpvPanel.isOpen && MoMpvPanel.controller.popup != MoPlayerPopup.episodes,
    });
    final fs = vs.isFullscreen;
    _button(vs, 'moduo_fullscreen', <String, Object?>{
      'icon': fs ? 'fullscreen_exit' : 'fullscreen',
      'tooltip': fs ? '退出全屏' : '全屏',
      'command': 'set user-data/moduo/cmd fullscreen',
    });
  }
}
