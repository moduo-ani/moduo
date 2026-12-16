import 'package:flutter/widgets.dart';

/// 外框告诉页面播放层的情况。不在摩多外框里时取不到（[maybeOf] 为 null）。
///
/// - [topRightReserved]：播放层在前台时，窗口右上角有多高一条被外框的标题条
///   占用（底座播放页右上角的按钮组据此往下让）。不在播放层时为 0。
/// - [playerLayerActive]：播放层是否在前台（「视频播放」页在前台且有视频）。
/// - [onLeave]：离开播放层（视频暂停、保持打开，回到进来之前的页面）。
/// - [onCloseVideo]：关闭视频（先回到进来之前的页面，再停止播放、记下看到哪）。
class MoPlayerLayerScope extends InheritedWidget {
  const MoPlayerLayerScope({
    super.key,
    required this.topRightReserved,
    this.playerLayerActive = false,
    this.onLeave,
    this.onCloseVideo,
    required super.child,
  });

  final double topRightReserved;
  final bool playerLayerActive;
  final VoidCallback? onLeave;
  final VoidCallback? onCloseVideo;

  static MoPlayerLayerScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MoPlayerLayerScope>();

  static double topRightReservedOf(BuildContext context) =>
      maybeOf(context)?.topRightReserved ?? 0;

  /// 是否在摩多外框里（Windows 桌面）。是的话播放页用摩多的新播放层。
  static bool inShellOf(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(MoPlayerLayerScope oldWidget) =>
      topRightReserved != oldWidget.topRightReserved ||
      playerLayerActive != oldWidget.playerLayerActive;
}
