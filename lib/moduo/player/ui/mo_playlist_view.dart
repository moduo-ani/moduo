import 'package:nipaplay/models/watch_history_model.dart';

/// 底座选集列表（`PlaylistMenu`）读出来的数据，交给摩多的选集面板画。
///
/// 读剧集、切集的逻辑（本机文件夹、WebDAV、SMB、共享媒体库、Jellyfin、Emby
/// 各走各的路，切集还要处理弹幕映射和播放会话）都留在底座里，摩多只换外观。
class MoPlaylistView {
  const MoPlaylistView({
    required this.loading,
    required this.error,
    required this.title,
    required this.paths,
    required this.displayNameOf,
    required this.isCurrent,
    required this.remoteHistoryOf,
    required this.play,
  });

  final bool loading;
  final String? error;

  /// 番名（底座读到的话）。
  final String? title;

  /// 同一部番（或同一个文件夹）里的视频，按集数排好。
  final List<String> paths;
  final String Function(String path) displayNameOf;
  final bool Function(String path) isCurrent;

  /// 共享媒体库的观看记录（底座顺带读到的），其他来源为 null。
  final WatchHistoryItem? Function(String path) remoteHistoryOf;

  /// 切到这一集。切完底座会调 `onClose`。
  final Future<void> Function(String path) play;
}
