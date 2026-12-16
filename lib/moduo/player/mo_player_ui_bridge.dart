import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 播放层浮在左上角的 OSD 显示的是哪一类变化。
enum MoOsdKind { volume, seek, speed, subtitleDelay, muted, text }

/// 文字 OSD 前面的图标。
enum MoOsdIcon { subtitles, audio, pin, info, danmaku, danmakuOff }

/// 一条 OSD：音量（图标、短进度条、百分比）、快进快退（「+5 秒  12:52」）、
/// 倍速、字幕延迟。一次只显示一条，新的替换旧的。
@immutable
class MoOsdEvent {
  const MoOsdEvent._(
    this.kind, {
    this.value = 0,
    this.position,
    this.flag = false,
    this.label,
    this.icon = MoOsdIcon.info,
  });

  /// 音量，0 到 1。
  const MoOsdEvent.volume(double level) : this._(MoOsdKind.volume, value: level);

  /// 快进快退了 [deltaSeconds] 秒，现在在 [position]。
  const MoOsdEvent.seek(double deltaSeconds, Duration position)
      : this._(MoOsdKind.seek, value: deltaSeconds, position: position);

  const MoOsdEvent.speed(double rate) : this._(MoOsdKind.speed, value: rate);

  const MoOsdEvent.subtitleDelay(double seconds)
      : this._(MoOsdKind.subtitleDelay, value: seconds);

  const MoOsdEvent.muted(bool muted) : this._(MoOsdKind.muted, flag: muted);

  /// 其他「状态变了」的提示（已关闭字幕、字幕：简体中文、窗口已置顶）：
  /// 播放层里一律用 OSD，不用提示条。
  const MoOsdEvent.text(String label, {MoOsdIcon icon = MoOsdIcon.info})
      : this._(MoOsdKind.text, label: label, icon: icon);

  final MoOsdKind kind;
  final double value;
  final Duration? position;
  final bool flag;
  final String? label;
  final MoOsdIcon icon;
}

/// 新播放层（`lib/moduo/player/ui/`）在前台时登记的入口，底座的快捷键服务、
/// 音量浮层、续播服务通过它把事情交给新界面。没登记（其他平台、旧播放界面、
/// 离开了播放层）时一律照底座原来的做法。
abstract class MoPlayerUiHandle {
  /// `Esc`：关掉最上层的菜单或面板；全屏时退出全屏；否则离开播放层。
  /// 返回 true 表示已经处理。
  bool handleEscape();

  /// `L`：打开或关闭选集面板。
  void toggleEpisodePanel();

  void toggleSettingsPanel();

  void showOsd(MoOsdEvent event);

  /// 播到最后一集结尾且没有下一集：回到进来之前的页面并关闭视频。
  void handlePlaylistFinished();

  /// 画面上点了右键（全局坐标）。
  void openContextMenu(Offset globalPosition);

  /// 控制层现在不该自动隐藏：开着菜单或面板、鼠标停在控制条上、暂停中。
  bool get holdsControls;
}

abstract final class MoPlayerUiBridge {
  static MoPlayerUiHandle? _handle;

  /// 新播放层是否在前台。
  static bool get active => _handle != null;

  static void attach(MoPlayerUiHandle handle) => _handle = handle;

  static void detach(MoPlayerUiHandle handle) {
    if (identical(_handle, handle)) _handle = null;
  }

  static bool handleEscape() => _handle?.handleEscape() ?? false;

  static bool toggleEpisodePanel() {
    final handle = _handle;
    if (handle == null) return false;
    handle.toggleEpisodePanel();
    return true;
  }

  static bool toggleSettingsPanel() {
    final handle = _handle;
    if (handle == null) return false;
    handle.toggleSettingsPanel();
    return true;
  }

  /// 由 mpv 接管播放、它的窗口盖着时，提示改由 mpv 的 OSD 显示（[MoNativeVideo] 设）。返回 true 表示已经显示。
  static bool Function(MoOsdEvent event)? osdOverride;

  /// 有新播放层时显示 OSD 并返回 true；没有时返回 false，调用方照旧处理。
  static bool showOsd(MoOsdEvent event) {
    if (osdOverride?.call(event) ?? false) return true;
    final handle = _handle;
    if (handle == null) return false;
    handle.showOsd(event);
    return true;
  }

  /// 右键菜单。有新播放层时返回 true。
  static bool openContextMenu(Offset globalPosition) {
    final handle = _handle;
    if (handle == null) return false;
    handle.openContextMenu(globalPosition);
    return true;
  }

  /// 控制层是否该保持显示（底座的自动隐藏据此不隐藏）。
  static bool get holdsControls => _handle?.holdsControls ?? false;

  static bool handlePlaylistFinished() {
    final handle = _handle;
    if (handle == null) return false;
    handle.handlePlaylistFinished();
    return true;
  }

  /// 播放层里提示条离窗口底边多远（右下角、控制条上方；有浮件时叠在浮件上面）。
  /// 新播放层不在前台时为 null，提示条照底座原来的位置。
  static final ValueNotifier<double?> toastBottom = ValueNotifier<double?>(null);

  /// 播放层里提示条离窗口右边多远。
  static const double toastRight = 24;

  /// 鼠标停在外框画的播放层标题条上（这时控制层不隐藏）。
  static final ValueNotifier<bool> topBarHovered = ValueNotifier<bool>(false);

  /// 当前静音状态（libmpv `mute`）。快捷键和控制条都走 `moToggleMute`，
  /// 它会更新这里，控制条的音量图标据此变化。
  static final ValueNotifier<bool> muted = ValueNotifier<bool>(false);
}
