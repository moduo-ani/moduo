import 'package:nipaplay/models/playback_detail_context.dart';
import 'package:nipaplay/moduo/media/mo_episode_order.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';

/// 「下一集」按解析出的集数找、跳过同一集的其他版本的来源：本机文件夹、WebDAV、
/// SMB。Jellyfin / Emby / 共享媒体库自带剧集信息，照底座原来的办法。
bool moUsesParsedEpisodeOrder(PlaybackSourceKind kind) =>
    kind == PlaybackSourceKind.localFile ||
    kind == PlaybackSourceKind.localLibrary ||
    kind == PlaybackSourceKind.webDav ||
    kind == PlaybackSourceKind.smb;

/// 剧集加载器读出的文件夹列表（已经按文件名自然排序）按集数重排。
List<T> moSortFolderEpisodes<T>(List<T> items, String Function(T item) nameOf) =>
    moSortEpisodes(items, (item) => moMediaFileName(nameOf(item)));

/// 和底座 `PlaybackPlaylist.locate` 一样找当前项的下一项，只是跳过当前这一集的
/// 其他版本（`episodes` 已经由 [moSortFolderEpisodes] 排好）。
PlaylistCursorResult moLocateNextEpisode(
  List<PlaybackDetailEpisode> episodes,
  String currentMediaKey, {
  required String Function(PlaybackDetailEpisode episode) identityOf,
}) {
  final current = episodes.indexWhere(
    (episode) => identityOf(episode) == currentMediaKey,
  );
  if (current < 0) return const PlaylistCurrentNotFound();
  final next = moNextEpisodeIndex(
    episodes,
    current,
    (episode) => moMediaFileName(episode.videoPath),
  );
  if (next == null) return const PlaylistAtEnd();
  return PlaylistHasNext(episodes[next]);
}
