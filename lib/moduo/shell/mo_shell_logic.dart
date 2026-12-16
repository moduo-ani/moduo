import 'package:flutter/material.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/theme/mo_tokens.dart';
import 'package:path/path.dart' as p;

/// 外框里不依赖界面的判断，单独放这里方便测试。

/// 窗口宽度属于哪一档：小于 1100 是窄窗口（compact），否则是宽窗口（regular）。
bool moIsCompactWidth(double windowWidth) =>
    windowWidth < MoSize.layout.breakpointCompact;

/// 播放层是否在前台：当前页是「视频播放」并且有视频。这时外框收起入口栏和
/// 标题栏，让播放页铺满窗口。播放器被拆到独立窗口时，主窗口里的这一页只是
/// 一个占位，不收外框。
bool moIsPlayerLayerActive({
  required String currentPageId,
  required bool hasVideo,
  bool playerDetached = false,
}) {
  return currentPageId == AppPageIds.video && hasVideo && !playerDetached;
}

/// 圆形小窗：不在播放层时一直在（没有视频时也在，点它进空的播放层）；播放器拆到独立窗口时不出现。
bool moShowMiniPlayer({
  required bool playerLayerActive,
  bool playerDetached = false,
}) {
  return !playerLayerActive && !playerDetached;
}

/// 入口栏的一个入口。
@immutable
class MoNavEntry {
  const MoNavEntry({
    required this.pageId,
    required this.icon,
    required this.activeIcon,
  });

  final String pageId;

  /// 常态：线性（`_outlined`）。
  final IconData icon;

  /// 当前页：实心圆角（`_rounded`）。
  final IconData activeIcon;
}

/// 不进入口栏上半部分的页面：播放页是盖住窗口的一层，个人中心在左下角；找番并进了首页
/// （那一页还在，画首页的搜索结果、浏览番剧、番剧详情页，见 [MoRoute.page]）。
const Set<String> moPagesOutsideMainNav = <String>{
  AppPageIds.video,
  AppPageIds.account,
  AppPageIds.discover,
};

/// 主入口的顺序：首页、媒体库、下载，其余页面接在后面。
const List<String> _moMainNavPriority = <String>[
  AppPageIds.home,
  AppPageIds.mediaLibrary,
  AppPageIds.torrent,
];

/// 入口栏上按 `Ctrl 1`…`Ctrl 3` 能去的前几项（`Ctrl 4` 不再用）。
const int moNavShortcutCount = 3;

/// 底座的页面在入口栏上算哪一项：找番那一页画的是首页的搜索结果、浏览番剧和番剧详情页，算首页。
String moRailEntryOfPage(String pageId) => pageId == AppPageIds.discover ? AppPageIds.home : pageId;

MoNavEntry moNavEntryFor(String pageId) {
  switch (pageId) {
    case AppPageIds.home:
      return const MoNavEntry(
        pageId: AppPageIds.home,
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
      );
    case AppPageIds.mediaLibrary:
      return const MoNavEntry(
        pageId: AppPageIds.mediaLibrary,
        icon: Icons.video_library_outlined,
        activeIcon: Icons.video_library_rounded,
      );
    case AppPageIds.discover:
      return const MoNavEntry(
        pageId: AppPageIds.discover,
        icon: Icons.explore_outlined,
        activeIcon: Icons.explore_rounded,
      );
    case AppPageIds.torrent:
      return const MoNavEntry(
        pageId: AppPageIds.torrent,
        icon: Icons.download_outlined,
        activeIcon: Icons.download_rounded,
      );
    case AppPageIds.webdav:
      return const MoNavEntry(
        pageId: AppPageIds.webdav,
        icon: Icons.dns_outlined,
        activeIcon: Icons.dns_rounded,
      );
    case AppPageIds.externalPlayerConsole:
      return const MoNavEntry(
        pageId: AppPageIds.externalPlayerConsole,
        icon: Icons.subtitles_outlined,
        activeIcon: Icons.subtitles_rounded,
      );
    default:
      return MoNavEntry(
        pageId: pageId,
        icon: Icons.circle_outlined,
        activeIcon: Icons.circle_rounded,
      );
  }
}

/// 外框专用的入口文案：首页、下载是摩多的固定叫法，
/// 不改底座的 `tabHome`、`tabTorrentDownload`。
/// 其余页面返回 null，沿用页面自己的标题。
String? moNavLabel(String pageId, AppLocalizations l10n) {
  switch (pageId) {
    case AppPageIds.home:
      return l10n.moduoNavHome;
    case AppPageIds.torrent:
      return l10n.moduoNavDownloads;
    default:
      return null;
  }
}

/// 从现有页面清单（`buildUnifiedAppPages` 的 id 顺序）得到入口栏的入口。
List<MoNavEntry> moMainNavEntries(List<String> pageIds) {
  final candidates =
      pageIds.where((id) => !moPagesOutsideMainNav.contains(id)).toList();
  final ordered = <String>[
    for (final id in _moMainNavPriority)
      if (candidates.contains(id)) id,
    for (final id in candidates)
      if (!_moMainNavPriority.contains(id)) id,
  ];
  return ordered.map(moNavEntryFor).toList(growable: false);
}

/// 「正在播放」缩略图要显示的内容。
@immutable
class MoNowPlayingInfo {
  const MoNowPlayingInfo({
    required this.title,
    this.subtitle = '',
    this.progress = 0,
  });

  final String title;
  final String subtitle;

  /// 0 到 1。
  final double progress;

  @override
  bool operator ==(Object other) =>
      other is MoNowPlayingInfo &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(title, subtitle, progress);
}

/// 「正在播放」卡片的标题：番名；没识别出番名时底座会把去掉扩展名的完整路径
/// 当标题，这里只留文件名；都没有就用视频文件名。
String moNowPlayingTitle({String? animeTitle, String? videoPath}) {
  var title = animeTitle?.trim() ?? '';
  if (title.contains('/') || title.contains('\\')) {
    title = p.windows.basename(title);
  }
  if (title.isNotEmpty) return title;
  final path = videoPath ?? '';
  return path.isEmpty ? '' : p.windows.basenameWithoutExtension(path);
}

/// 「12:47」「1:02:03」：等宽数字显示用。
String moFormatPlaybackPosition(Duration position) {
  final hours = position.inHours;
  final minutes = position.inMinutes.remainder(60);
  final seconds = position.inSeconds.remainder(60);
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  }
  return '$minutes:$ss';
}
