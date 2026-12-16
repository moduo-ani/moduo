import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_mpv_default_keys.dart';

/// 由 mpv 接管播放时，mpv 窗口里的按键以摩多的快捷键设置为准：这里把摩多的快捷键表换成 mpv 的绑定。
///
/// - 对时延敏感、mpv 有完全对等命令的动作直接绑 mpv 命令（播放暂停、快进快退、逐帧前进）。
/// - 其余交回摩多自己的处理函数（`set user-data/moduo/cmd hk:<动作>`，[MoNativeVideo] 轮询后调
///   `HotkeyService.runAction`），状态和存储和摩多里一样；提示改用 mpv 的 OSD。
/// - 摩多不提供的动作（发弹幕、画中画、独立窗口：快捷键设置里也不列）占着的键按下不做事，不提示。
/// - 摩多从来没占用过的键保留 mpv 默认；摩多占用过（默认表里的，或这次播放中用过的）、现在不用的键不做事，
///   免得用户把动作改到别的键以后，原来的键变成 mpv 的另一个动作（比如 ↑ 变成快进 60 秒）。

/// 摩多快捷键的写法（`空格`、`←`、`Ctrl+S`、`Shift+Z`）换成 mpv 的键名；认不出来时 null。
String? moMpvKeyName(String moduoKey) {
  final parts = moduoKey.split('+').map((p) => p.trim()).toList();
  if (parts.isEmpty || parts.last.isEmpty) {
    // 「+」键本身：Ctrl++ 这一类
    if (moduoKey.endsWith('+')) {
      final mods = moduoKey.substring(0, moduoKey.length - 1).split('+').where((p) => p.isNotEmpty).toList();
      return _compose(mods, '+');
    }
    return null;
  }
  return _compose(parts.sublist(0, parts.length - 1), parts.last);
}

String? _compose(List<String> mods, String key) {
  var shift = false;
  final prefix = <String>[];
  for (final m in mods) {
    switch (m.toLowerCase()) {
      case 'shift':
        shift = true;
      case 'ctrl':
        prefix.add('Ctrl');
      case 'alt':
        prefix.add('Alt');
      case 'meta':
      case 'win':
        prefix.add('Meta');
      default:
        return null;
    }
  }
  const named = <String, String>{
    '空格': 'SPACE', 'Enter': 'ENTER', '←': 'LEFT', '→': 'RIGHT', '↑': 'UP', '↓': 'DOWN', 'Esc': 'ESC',
    'PageUp': 'PGUP', 'PageDown': 'PGDWN', 'Home': 'HOME', 'End': 'END', 'Tab': 'TAB', '退格': 'BS', 'Del': 'DEL',
    'Ins': 'INS', 'PrtSc': 'PRINT', '+': '+', '-': '-', '[': '[', ']': ']', ';': ';', '=': '=', ',': ',', '.': '.',
    '/': '/', '`': '`', '\\': '\\', '\'': '\'',
  };
  String name;
  if (named.containsKey(key)) {
    name = named[key]!;
    if (shift) prefix.add('Shift');
  } else if (RegExp(r'^[A-Za-z]$').hasMatch(key)) {
    // mpv：小写是不带 Shift 的字母，大写就是 Shift+字母
    name = shift ? key.toUpperCase() : key.toLowerCase();
  } else if (RegExp(r'^[0-9]$').hasMatch(key) || RegExp(r'^F([1-9]|1[0-2])$').hasMatch(key)) {
    name = key;
    if (shift) prefix.add('Shift');
  } else {
    return null;
  }
  return [...prefix, name].join('+');
}

/// 摩多的动作 → mpv 命令。[seekStep] 是摩多设置的快进快退秒数。
String? moMpvCommandFor(String action, {required num seekStep}) {
  final step = seekStep == seekStep.roundToDouble() ? seekStep.round().toString() : seekStep.toString();
  switch (action) {
    case 'play_pause':
      return 'cycle pause';
    case 'rewind':
      return 'seek -$step';
    case 'forward':
      return 'seek $step';
    case 'seek_backward_large':
      return 'seek -$moLargeSeekSeconds';
    case 'seek_forward_large':
      return 'seek $moLargeSeekSeconds';
    case 'step_forward':
      return 'frame-step';
    case 'toggle_playback_stats':
      // 摩多自己的播放统计（中文），画在 mpv 的 OSD 上（MoPlaybackStats），不再用 mpv 的英文统计页
      return 'set user-data/moduo/cmd hk:toggle_playback_stats';
    case 'fullscreen':
      return 'set user-data/moduo/cmd fullscreen';
    case 'toggle_danmaku':
      return 'set user-data/moduo/cmd danmaku';
    case 'previous_episode':
      return 'set user-data/moduo/cmd prev';
    case 'toggle_episode_panel':
      return 'set user-data/moduo/cmd panel-episodes';   // 右栏的选集面板（MoMpvPanel）
    case 'toggle_settings_panel':
      return 'set user-data/moduo/cmd panel-settings';   // 右栏的设置面板（全屏时也能开）
    case 'next_episode':
      return 'set user-data/moduo/cmd next';
    case 'screenshot':
      return 'set user-data/moduo/cmd shot-subtitles';
    case 'screenshot_original':
      return 'set user-data/moduo/cmd shot-video';
    // 交回摩多的处理函数（音量、倍速、静音、跳过、字幕、音轨、置顶……）
    case 'volume_up':
    case 'volume_down':
    case 'speed_up':
    case 'speed_down':
    case 'speed_reset':
    case 'toggle_mute':
    case 'skip':
    case 'step_backward':
    case 'cycle_audio_track':
    case 'cycle_subtitle_track':
    case 'toggle_subtitles':
    case 'subtitle_delay_minus':
    case 'subtitle_delay_plus':
    case 'subtitle_delay_reset':
    case 'toggle_always_on_top':
    case 'resize_to_video':
      return 'set user-data/moduo/cmd hk:$action';
    // 摩多不提供的（发弹幕、画中画、独立窗口）：键还是摩多占着，按下不做事（以前提示「暂不支持」，已拿掉）
    case 'send_danmaku':
    case 'toggle_picture_in_picture':
    case 'toggle_detached_player':
      return 'ignore';
    default:
      return null;
  }
}

/// runner 在 mpv 接管时先绑好的键（`windows_native_video.cpp` 的 AttachMpvOwnWindow，两边要一致）：还原时先回到这些。
const Map<String, String> moMpvFixedKeys = <String, String>{
  'ESC': 'set user-data/moduo/cmd back',
  'q': 'set user-data/moduo/cmd back',
  'Q': 'set user-data/moduo/cmd back',
  'f': 'set user-data/moduo/cmd fullscreen',
  // 双击：摩多看鼠标在不在顶栏里（顶栏里最大化 / 还原，画面上全屏，MoNativeVideo 的 dblclick）
  'MBTN_LEFT_DBL': 'set user-data/moduo/cmd dblclick',
  'ENTER': 'set user-data/moduo/cmd fullscreen',
  'PGDWN': 'set user-data/moduo/cmd next',
  'PGUP': 'set user-data/moduo/cmd prev',
  '>': 'set user-data/moduo/cmd next',
  '<': 'set user-data/moduo/cmd prev',
  'CLOSE_WIN': 'set user-data/moduo/cmd close',
  'd': 'set user-data/moduo/cmd danmaku',
  'D': 'set user-data/moduo/cmd danmaku',
  's': 'set user-data/moduo/cmd shot-subtitles',
  'S': 'set user-data/moduo/cmd shot-video',
  'Ctrl+s': 'set user-data/moduo/cmd shot-window',
};

/// mpv 默认键里会绕开摩多改状态的（音量、静音、倍速、字幕偏移、轨道、置顶、弹幕副字幕）改成摩多的对应动作，
/// 会关掉 mpv、换文件、改窗口大小的改成摩多的返回、上下集或不用。null 表示照旧用 mpv 的默认。
String? moMpvYieldedDefault(String command) {
  const cmd = 'set user-data/moduo/cmd';
  String hk(String action) => '$cmd hk:$action';
  final c = command.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (c.startsWith('add volume -')) return hk('volume_down');
  if (c.startsWith('add volume')) return hk('volume_up');
  if (c == 'cycle mute') return hk('toggle_mute');
  if (c == 'set speed 1') return hk('speed_reset');
  if (c == 'multiply speed 1/1.1' || c == 'multiply speed 0.5') return hk('speed_down');
  if (c.startsWith('multiply speed')) return hk('speed_up');
  if (c.startsWith('add sub-delay -')) return hk('subtitle_delay_minus');
  if (c.startsWith('add sub-delay')) return hk('subtitle_delay_plus');
  if (c == 'cycle sub' || c == 'cycle sub down') return hk('cycle_subtitle_track');
  if (c == 'cycle audio') return hk('cycle_audio_track');
  if (c == 'cycle sub-visibility') return hk('toggle_subtitles');
  if (c == 'cycle secondary-sub-visibility') return '$cmd danmaku';   // 副字幕就是弹幕
  if (c == 'cycle ontop') return hk('toggle_always_on_top');
  if (c == 'cycle fullscreen') return '$cmd fullscreen';
  if (c == 'set fullscreen no' || c.startsWith('quit')) return '$cmd back';
  if (c == 'playlist-next') return '$cmd next';
  if (c == 'playlist-prev') return '$cmd prev';
  if (c == 'screenshot') return '$cmd shot-subtitles';
  if (c == 'screenshot video') return '$cmd shot-video';
  if (c == 'screenshot window') return '$cmd shot-window';
  if (c.startsWith('screenshot') || c.startsWith('set window-scale') || c.contains('playlist-play-index') ||
      c.contains('playlist-pos')) {
    return 'ignore';
  }
  return null;
}

/// 摩多动作占用的 mpv 键（下一次下发时，不再占用的要还原）。
Set<String> moMpvActionKeys(Map<String, String> shortcuts, {required num seekStep}) => {
      for (final e in shortcuts.entries)
        if (moMpvCommandFor(e.key, seekStep: seekStep) != null && moMpvKeyName(e.value.trim()) != null)
          moMpvKeyName(e.value.trim())!,
    };

/// 鼠标、多媒体键（快捷键设置里不列）：滚轮、侧键、双击、播放暂停键这些照摩多的对应动作（[moMpvYieldedDefault]）。
bool moMpvIsDeviceKey(String key) {
  final k = key.split('+').last;
  return k.startsWith('MBTN') ||
      k.startsWith('WHEEL') ||
      const {
        'PLAY', 'PAUSE', 'PLAYPAUSE', 'PLAYONLY', 'PAUSEONLY', 'STOP', 'FORWARD', 'REWIND', 'NEXT', 'PREV',
        'VOLUME_UP', 'VOLUME_DOWN', 'MUTE', 'CLOSE_WIN',
      }.contains(k);
}

/// 视频上右键、菜单键、Shift+F10：摩多的播放面板（开着就关上，和「播放设置」那个键同一个动作），不再是 mpv 的
/// 英文右键菜单（里面的 Quit 会关掉播放内核）。
const Set<String> moMpvPanelKeys = {'MBTN_RIGHT', 'MENU', 'Shift+F10'};

const Set<String> _moSeekFlashActions = {'rewind', 'forward', 'seek_backward_large', 'seek_forward_large'};

/// 生成这一次要下发的绑定：（mpv 键名, 命令）。
/// - 先放摩多动作的键；摩多占用过、这次不用的键（默认快捷键表里的，加上 [previouslyBound]：上一次下发时动作占用的）
///   不做事，Esc 和关窗口还原成 runner 绑的返回、关闭。
/// - 右键、菜单键：摩多的播放面板（[moMpvPanelKeys]）。
/// - runner 固定绑的键（[moMpvFixedKeys]）只留 Esc（返回）、关窗、双击全屏和全屏的备用键 F（没被别的动作占用时）；
///   q、>、< 这些设置里没列的不响应。
/// - mpv 自己的默认键：鼠标、多媒体键照摩多的对应动作，其余一律不响应：它们会出 mpv 的英文提示（Contrast、
///   Sub Scale、A-V delay……）、绕开摩多（音量、窗口大小），或者把剪贴板当文件打开（Ctrl+V）。
/// 这样键盘上会响应的键就是快捷键设置里列的那些，加上 Esc 和 F。
/// [contextMenu]：右键、菜单键弹右键菜单（uosc 时），不开面板。
List<(String, String)> moMpvBindings(Map<String, String> shortcuts,
    {required num seekStep, Set<String> previouslyBound = const {}, bool contextMenu = false}) {
  final out = <String, String>{};
  for (final entry in shortcuts.entries) {
    final command = moMpvCommandFor(entry.key, seekStep: seekStep);
    final key = entry.value.trim().isEmpty ? null : moMpvKeyName(entry.value.trim());
    if (command == null || key == null) continue;
    // uosc 时 ←→ 这几个跳转键让控制条出来 2.5 秒
    out[key] = contextMenu && _moSeekFlashActions.contains(entry.key)
        ? '$command; script-message-to uosc moduo-seek-flash'
        : command;
  }
  final occupied = {...moMpvActionKeys(moDefaultShortcuts, seekStep: seekStep), ...previouslyBound};
  for (final key in occupied) {
    if (out.containsKey(key)) continue;
    out[key] = (key == 'ESC' || key == 'CLOSE_WIN') ? moMpvFixedKeys[key]! : 'ignore';
  }
  for (final key in moMpvPanelKeys) {
    out.putIfAbsent(key, () => contextMenu ? 'set user-data/moduo/cmd context-menu' : 'set user-data/moduo/cmd panel-settings');
  }
  // uosc 时单击画面暂停 / 继续：uosc 判断是单击（不是拖窗口、不是双击）再暂停
  if (contextMenu) out.putIfAbsent('MBTN_LEFT', () => 'script-binding uosc/moduo-click');
  final fBackup = !shortcuts.values.any((v) => v.trim().toUpperCase() == 'F');
  for (final e in moMpvFixedKeys.entries) {
    if (out.containsKey(e.key)) continue;
    final keep = const {'ESC', 'CLOSE_WIN', 'MBTN_LEFT_DBL'}.contains(e.key) || (e.key == 'f' && fBackup);
    out[e.key] = keep ? e.value : 'ignore';
  }
  for (final e in moMpvDefaultKeys.entries) {
    if (out.containsKey(e.key)) continue;
    final yielded = moMpvIsDeviceKey(e.key) ? moMpvYieldedDefault(e.value) : null;
    out[e.key] = yielded ?? 'ignore';
  }
  return [for (final e in out.entries) (e.key, e.value)];
}
