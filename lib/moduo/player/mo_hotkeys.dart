import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/moduo_services.dart';

/// 播放器快捷键的默认键位（上下集改成
/// `Page Up` / `Page Down`，`Shift ←/→` 不再绑动作；加 `L` 选集面板；
/// 全屏的第二个键 `F` 没有加，因为底座一个动作只能存一个键，不为它改存储）。
/// `Esc` 不在这张表里（退出全屏 / 离开播放层，写死在 `HotkeyService`）。
/// 小窗 `P`、独立窗口 `W` 留在表里但不注册（功能做好之前）。
///
/// 默认值照弹弹play 的习惯，参考 mpv 常见键位，和已有的不冲突。底座的
/// `HotkeyService.loadShortcuts` 先铺这张表，再用已存的设置覆盖：**已经存过的
/// 键位不改**，只有新安装和新加的动作用这里的默认值。全部能在设置里改。
///
/// 键位字符串的写法沿用底座（`空格`、`←`、`退格`、`Shift+←`、`Ctrl+S`）。
const Map<String, String> moDefaultShortcuts = <String, String>{
  // 底座原有
  'play_pause': '空格',
  'fullscreen': 'Enter',
  'rewind': '←',
  'forward': '→',
  'toggle_danmaku': 'D',
  'volume_up': '↑',
  'volume_down': '↓',
  'speed_up': ']',
  'speed_down': '[',
  'speed_reset': '退格',
  'previous_episode': 'PageUp',
  'next_episode': 'PageDown',
  'send_danmaku': 'C',
  'skip': 'S',
  'step_forward': 'E',
  'step_backward': 'Q',
  'resize_to_video': 'R',
  'toggle_picture_in_picture': 'P',
  'toggle_detached_player': 'W',
  // 摩多新加
  'seek_backward_large': 'Ctrl+←',
  'seek_forward_large': 'Ctrl+→',
  'toggle_mute': 'M',
  'screenshot': 'Ctrl+S',
  'screenshot_original': 'Ctrl+Shift+S',
  'cycle_audio_track': 'A',
  'cycle_subtitle_track': 'J',
  'toggle_subtitles': 'V',
  'subtitle_delay_minus': 'Z',
  'subtitle_delay_plus': 'X',
  'subtitle_delay_reset': 'Shift+Z',
  'toggle_always_on_top': 'T',
  'toggle_episode_panel': 'L',
  'toggle_settings_panel': 'H',
  'toggle_playback_stats': 'I',
};

/// 大步快进快退的秒数。
const int moLargeSeekSeconds = 30;

/// 倍速只有这五档。倍速菜单、右键菜单的倍速、倍速加减键都按这五档；
/// 存着的旧值不在里面（比如 1.25）按 1.0。
const List<double> moSpeedPresets = <double>[0.5, 1.0, 1.5, 2.0, 3.0];

/// 倍速加减键一次走一档（原来是步进 0.5）；这里只是快捷键说明里的写法。
const double moSpeedStep = 0.5;

/// [rate] 是不是五档之一。
bool moIsSpeedPreset(double rate) => moSpeedPresets.any((v) => (v - rate).abs() < 0.001);

/// 存着的倍速：五档之一照旧，别的按 1.0。
double moSpeedFromStored(double? rate) => rate != null && moIsSpeedPreset(rate) ? rate : 1.0;

/// 五档里离 [rate] 最近的一档（一样近取小的）。
double moNearestSpeed(double rate) {
  var best = moSpeedPresets.first;
  for (final v in moSpeedPresets) {
    if ((v - rate).abs() < (best - rate).abs() - 0.0001) best = v;
  }
  return best;
}

/// 倍速加（[up]）或减一档；已经在头上就不动。当前值不在五档里时先按最近的一档算。
double moSpeedStepped(double rate, {required bool up}) {
  final i = moSpeedPresets.indexOf(moNearestSpeed(rate));
  final j = (i + (up ? 1 : -1)).clamp(0, moSpeedPresets.length - 1);
  return moSpeedPresets[j];
}

/// 字幕偏移加减的步进（秒）。
const double moSubtitleDelayStep = 0.1;

/// 摩多新加的快捷键动作：名字、说明、图标（设置页「快捷键」用）。
@immutable
class MoHotkeyAction {
  const MoHotkeyAction(this.id, this.label, this.description, this.icon);

  final String id;
  final String label;
  final String description;
  final IconData icon;
}

const List<MoHotkeyAction> moHotkeyActions = <MoHotkeyAction>[
  MoHotkeyAction('seek_backward_large', '大步快退', '快退 30 秒',
      Icons.replay_30_rounded),
  MoHotkeyAction('seek_forward_large', '大步快进', '快进 30 秒',
      Icons.forward_30_rounded),
  MoHotkeyAction(
      'toggle_mute', '静音', '静音或取消静音（不改系统音量）', Icons.volume_off_outlined),
  MoHotkeyAction('screenshot', '截图', '截取当前画面，同截图按钮',
      Icons.photo_camera_outlined),
  MoHotkeyAction('screenshot_original', '原画截图',
      '按视频原始分辨率保存当前帧，不含界面和弹幕', Icons.high_quality_outlined),
  MoHotkeyAction(
      'cycle_audio_track', '切换音轨', '切到下一条音轨', Icons.audiotrack_outlined),
  MoHotkeyAction('cycle_subtitle_track', '切换字幕轨', '在关闭、外挂字幕、内封字幕之间轮换',
      Icons.subtitles_outlined),
  MoHotkeyAction('toggle_subtitles', '字幕开关', '显示或隐藏字幕',
      Icons.closed_caption_off_outlined),
  MoHotkeyAction('subtitle_delay_minus', '字幕提前', '字幕偏移 -0.1 秒',
      Icons.remove_circle_outline),
  MoHotkeyAction('subtitle_delay_plus', '字幕延后', '字幕偏移 +0.1 秒',
      Icons.add_circle_outline),
  MoHotkeyAction('subtitle_delay_reset', '字幕偏移归零', '把这个视频的字幕偏移恢复为 0',
      Icons.restart_alt_rounded),
  MoHotkeyAction('toggle_always_on_top', '窗口置顶', '让主窗口保持在最前面',
      Icons.push_pin_outlined),
  MoHotkeyAction('toggle_episode_panel', '选集面板', '打开或关闭播放层右侧的选集面板',
      Icons.playlist_play_rounded),
  MoHotkeyAction('toggle_settings_panel', '播放设置', '打开或关闭播放层右侧的播放设置面板',
      Icons.tune_rounded),
  MoHotkeyAction('toggle_playback_stats', '播放统计',
      '在左上角显示或隐藏解码、丢帧和出帧的统计', Icons.query_stats_rounded),
];

/// 目前隐藏的动作：设置页不列出，也不注册快捷键，代码留着。
/// - 画中画、独立窗口：会卡死。
/// - 发弹幕：摩多不做。弹幕开关照常注册。
const Set<String> moHiddenHotkeyActions = <String>{
  if (!ModuoServices.detachedPlayerWindowEnabled) ...<String>{
    'toggle_picture_in_picture',
    'toggle_detached_player',
  },
  if (!ModuoServices.danmakuToggleEnabled) 'toggle_danmaku',
  if (!ModuoServices.danmakuHotkeysEnabled) 'send_danmaku',
};

/// 上下集键位的一次性迁移记在这个偏好键上（存 `true` 表示做过了）。
const String moShortcutMigrationKey = 'moduo_shortcuts_migrated_v1';

/// 上下集键位的一次性迁移：底座每次启动都把
/// 整张快捷键表写回存储，所以用过摩多的人上下集都「存过」旧默认
/// `Shift+←` / `Shift+→`。存的值**恰好等于旧默认**才改成 `PageUp` /
/// `PageDown`；改过别的键的不动。迁移后 `Shift+←/→` 空着，不绑别的动作。
/// 返回迁移后的表（不改传入的表）。
Map<String, String> moMigrateEpisodeShortcuts(Map<String, String> saved) {
  final result = Map<String, String>.of(saved);
  if (result['previous_episode'] == 'Shift+←') {
    result['previous_episode'] = 'PageUp';
  }
  if (result['next_episode'] == 'Shift+→') {
    result['next_episode'] = 'PageDown';
  }
  return result;
}
