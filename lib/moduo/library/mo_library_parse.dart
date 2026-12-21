import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';

/// 解析结果的版本。解析规则改了就加一，库里旧版本的行会按存着的名字重新解析
/// （`MoLibraryStore.reparseStale`，不读来源）。
const int moLibraryParserVersion = 4;

/// 媒体库里一个文件解析出的字段（写进 `files` 表）。
@immutable
class MoLibraryParsed {
  const MoLibraryParsed({
    this.title,
    this.season,
    this.episode,
    this.episodeEnd,
    this.kind,
    this.year,
    this.workTitle,
    this.groups = const <String>[],
    this.searchTitles = const <String>[],
  });

  /// 文件名里的作品名（原样）。
  final String? title;

  /// 季：文件名里的，没有时取文件夹名里的。
  final int? season;
  final double? episode;
  final double? episodeEnd;

  /// `MoReleaseKind.name`；特典文件夹里的文件按文件夹的类型算。
  final String? kind;
  final int? year;

  /// 显示用的作品名（原文，不转简体）。
  final String? workTitle;
  final List<String> groups;

  /// 识别时拿去搜的候选名（转了简体、去了季数和噪声，最多 3 个）。
  final List<String> searchTitles;

  Map<String, Object?> toJson() => {
        if (title != null) 'title': title,
        if (season != null) 'season': season,
        if (episode != null) 'episode': episode,
        if (episodeEnd != null) 'episodeEnd': episodeEnd,
        if (kind != null) 'kind': kind,
        if (year != null) 'year': year,
        if (workTitle != null) 'workTitle': workTitle,
        if (groups.isNotEmpty) 'groups': groups,
        if (searchTitles.isNotEmpty) 'searchTitles': searchTitles,
      };
}

/// 解析一个视频：[name] 是文件名，[folders] 是从上到下的文件夹名。
MoLibraryParsed moParseLibraryFile(String name, List<String> folders) {
  final info = MoWorkInfo.of(name, folders);
  return MoLibraryParsed(
    title: info.release.title,
    season: info.season,
    episode: info.release.episode,
    episodeEnd: info.release.episodeEnd,
    kind: info.kind?.name,
    year: info.year,
    workTitle: info.workTitle,
    groups: info.release.groups,
    searchTitles: info.searchTitles,
  );
}
