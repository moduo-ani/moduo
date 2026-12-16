import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/media/mo_episode_order.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';

// 首页的数据。
// 只靠本机的两样东西：观看记录和媒体库。这里是纯计算，不碰界面和文件系统，
// 方便测试；读文件夹在 mo_home_library_index.dart。

/// 和底座 `WatchHistoryProvider` 一致的「看完」判定：进度到 90%，或者离结尾
/// 不到 15 秒。
const double moCompletionProgressThreshold = 0.90;
const int moCompletionTailToleranceMs = 15000;

bool moHistoryCompleted(WatchHistoryItem item) {
  if (item.duration <= 0) return false;
  if (item.watchProgress.clamp(0.0, 1.0) >= moCompletionProgressThreshold) {
    return true;
  }
  return item.lastPosition >= item.duration - moCompletionTailToleranceMs;
}

/// 看过一点（不论看没看完）：用来判断「还没开始看」。
bool moHistoryStarted(WatchHistoryItem item) =>
    item.lastPosition > 0 || item.watchProgress > 0.01;

/// 识别出番剧了没有：有条目 ID，番名也不是路径。
bool moHistoryRecognized(WatchHistoryItem item) {
  final id = item.animeId;
  final name = item.animeName.trim();
  return id != null && id > 0 && name.isNotEmpty && !moLooksLikePath(name);
}

/// 统一路径的写法，用来比较（Windows 不分大小写、两种斜杠）。
String moNormalizePathKey(String path) {
  var value = path.trim();
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.scheme.length > 1) {
    // WebDAV 列目录给的路径可能带百分号编码，观看记录里存的是解开的，比较前统一解开。
    if (value.contains('%')) {
      try {
        value = Uri.decodeFull(value);
      } catch (_) {}
    }
    return value.toLowerCase();
  }
  value = value.replaceAll('\\', '/');
  while (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value.toLowerCase();
}

/// 路径的上一级（本机路径和地址都可以）。拿不到返回空字符串。
String moParentOf(String path) {
  final value = path.trim();
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.scheme.length > 1) {
    final index = value.lastIndexOf('/');
    return index > 0 ? value.substring(0, index) : '';
  }
  final normalized = value.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  if (index <= 0) return '';
  return value.substring(0, index);
}

/// 文件名的自然排序：数字按数值比（`2` 排在 `10` 前面），其余不分大小写。
int moNaturalCompare(String a, String b) {
  final ra = RegExp(r'(\d+)|(\D+)');
  final pa = ra.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final pb = ra.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final x = pa[i];
    final y = pb[i];
    final nx = int.tryParse(x);
    final ny = int.tryParse(y);
    int c;
    if (nx != null && ny != null) {
      c = nx.compareTo(ny);
      if (c == 0) c = x.length.compareTo(y.length);
    } else {
      c = x.compareTo(y);
    }
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// 「继续观看」的一张卡。
@immutable
class MoResumeEntry {
  const MoResumeEntry({
    required this.filePath,
    required this.title,
    required this.meta,
    required this.isNext,
    required this.progress,
    required this.lastWatchTime,
    this.thumbnailPath,
    this.historyItem,
    this.fileName = '',
    this.posterPath,
    this.subjectId,
    this.episodeTitle,
  });

  /// 集名（悬停提示里写；第二行只写「第 N 集」）。
  final String? episodeTitle;

  /// 识别出的番剧的海报：没有抓帧时用。
  final String? posterPath;

  /// 识别出的番（点番名去媒体库里的番剧详情页）；没识别时 null。
  final int? subjectId;

  /// 带上识别出的番和它的海报。
  MoResumeEntry withSeries(int subjectId, String? poster) => MoResumeEntry(
        filePath: filePath,
        title: title,
        meta: meta,
        isNext: isNext,
        progress: progress,
        lastWatchTime: lastWatchTime,
        thumbnailPath: thumbnailPath,
        historyItem: historyItem,
        fileName: fileName,
        posterPath: poster,
        subjectId: subjectId,
        episodeTitle: episodeTitle,
      );

  MoResumeEntry withPoster(String? poster) => MoResumeEntry(
        filePath: filePath,
        title: title,
        meta: meta,
        isNext: isNext,
        progress: progress,
        lastWatchTime: lastWatchTime,
        thumbnailPath: thumbnailPath,
        historyItem: historyItem,
        fileName: fileName,
        posterPath: poster,
        subjectId: subjectId,
        episodeTitle: episodeTitle,
      );

  /// 点卡片要播的文件。
  final String filePath;

  /// 卡片第一行：作品名（识别出来的是番名，没识别的按 [MoMediaDisplayName]）。
  final String title;

  /// 第二行：「第 49 集 · 还剩 13 分钟」「第 50 集 · 未观看 · 24 分钟」或
  /// 「还剩 10 分钟」。
  final String meta;

  /// 完整文件名（带扩展名），放在 tooltip 第二行。
  final String fileName;

  /// 上一集看完了、这是库里的下一集：左上角「下一集」，没有进度条。
  final bool isNext;

  /// 0 到 1。下一集卡片是 0。
  final double progress;
  final DateTime lastWatchTime;
  final String? thumbnailPath;

  /// 播放时交给底座（接着记录的位置播）。下一集没有记录时为 null。
  final WatchHistoryItem? historyItem;

  /// 卡片的 tooltip：「继续播放 xxx」「播放 xxx」，下一行是完整文件名。
  String get tooltip {
    final action = '${isNext ? MoHomeText.play : MoHomeText.resumePlay} $title';
    final name = episodeTitle?.trim() ?? '';
    return [
      action,
      if (name.isNotEmpty && !meta.startsWith(name)) name,
      if (fileName.isNotEmpty && fileName != title) fileName,
    ].join('\n');
  }
}

/// 媒体库里的一个文件夹（番剧识别做好之前，首页按文件夹算）。
@immutable
class MoLibraryFolder {
  const MoLibraryFolder({
    required this.path,
    required this.name,
    required this.videos,
    required this.latestModified,
    this.series,
  });

  /// 识别出的番剧；没识别时 null，按文件夹出卡。
  final MoFolderSeries? series;

  final String path;
  final String name;

  /// 自然排序后的视频路径。
  final List<String> videos;

  /// 文件夹里最新一个视频的修改时间，当作「添加时间」。
  final DateTime latestModified;
}

/// 识别出的番剧（文件夹卡换成海报卡用）。
@immutable
class MoFolderSeries {
  const MoFolderSeries({
    required this.subjectId,
    required this.title,
    this.posterPath,
    this.totalEpisodes,
    this.episodeNumbers = const <String, double>{},
  });

  final int subjectId;

  /// 番名（Bangumi 中文名，没有时原名）。
  final String title;

  /// 本机海报文件；还没下好或下载失败时 null。
  final String? posterPath;

  /// 条目的本篇集数；不知道时 null。
  final int? totalEpisodes;

  /// 播放路径 → 条目内的集数。
  final Map<String, double> episodeNumbers;
}

/// 首页一张海报卡。识别之前是中性底加文件夹图标；识别之后是海报、番名、
/// 「看到第 3 集 · 共 12 集」和底边进度。
@immutable
class MoPosterEntry {
  const MoPosterEntry({
    required this.folderPath,
    required this.title,
    required this.meta,
    this.videos = const <String>[],
    this.subjectId,
    this.posterPath,
    this.progress = 0,
    this.watched = false,
  });

  /// 识别出的条目；null 是识别之前的文件夹卡。
  final int? subjectId;

  /// 本机海报文件；null 时用占位。
  final String? posterPath;

  /// 看到哪了（0～1），底边进度用；看完或没看时不画。
  final double progress;

  /// 全看完了（标题降成次要颜色）。
  final bool watched;

  final String folderPath;

  /// 清洗后的文件夹名。
  final String title;
  final String meta;

  /// 文件夹里的视频（自然排序）。点卡片时从里面挑接下来该看的那一集。
  final List<String> videos;
}

/// 文件夹卡点了播哪一集：按解析出的集数排；有没看完的就接着看
/// （几集都没看完时取最近看的那一集）；否则第一个没看过的集（同一集有几个版本，
/// 看完其中一个就算这一集看过了）；都看完了就第一集。返回要播的路径和它的观看
/// 记录（没有记录时是 null）。文件夹里没有视频时返回 null。
(String, WatchHistoryItem?)? moFolderNextVideo(
  List<String> videos,
  List<WatchHistoryItem> history,
) {
  if (videos.isEmpty) return null;
  final sorted = moSortEpisodes(videos, moMediaFileName);
  final byPath = <String, WatchHistoryItem>{
    for (final item in history) moNormalizePathKey(item.filePath): item,
  };
  WatchHistoryItem? historyOf(String path) => byPath[moNormalizePathKey(path)];

  // 1. 没看完的：取最近看的那一集。
  WatchHistoryItem? unfinished;
  for (final path in sorted) {
    final h = historyOf(path);
    if (h == null || !moHistoryStarted(h) || moHistoryCompleted(h)) continue;
    if (unfinished == null || h.lastWatchTime.isAfter(unfinished.lastWatchTime)) {
      unfinished = h;
    }
  }
  // 有观看记录的就用记录里的路径（写法和播放器认的一样，续播位置才对得上）。
  if (unfinished != null) return (unfinished.filePath, unfinished);

  // 2. 第一个没看过的集（按集分组，同一集任一版本看完就算看过）。
  final keys = <MoEpisodeKey>[for (final path in sorted) MoEpisodeKey.of(moMediaFileName(path))];
  bool watched(int i) {
    final h = historyOf(sorted[i]);
    return h != null && moHistoryCompleted(h);
  }

  var i = 0;
  while (i < sorted.length) {
    var j = i + 1;
    while (j < sorted.length && keys[j].sameEpisode(keys[i])) {
      j++;
    }
    final groupWatched = [for (var k = i; k < j; k++) watched(k)].any((w) => w);
    if (!groupWatched) {
      final h = historyOf(sorted[i]);
      return (h?.filePath ?? sorted[i], h);
    }
    i = j;
  }

  // 3. 都看完了：第一集。
  final h = historyOf(sorted.first);
  return (h?.filePath ?? sorted.first, h);
}

/// 首页要显示的全部内容。某一栏是空的就整栏不显示。
@immutable
class MoHomeData {
  const MoHomeData({
    this.resume = const <MoResumeEntry>[],
    this.recent = const <MoPosterEntry>[],
    this.unseen = const <MoPosterEntry>[],
    this.unseenFolderCount = 0,
    this.unseenSeries = false,
    this.libraryEmpty = false,
  });

  final List<MoResumeEntry> resume;
  final List<MoPosterEntry> recent;
  final List<MoPosterEntry> unseen;

  /// 「还没开始看」标题后面的「6 个文件夹」。
  final int unseenFolderCount;

  /// 「还没开始看」里都是识别出来的番：数量写「3 部」。
  final bool unseenSeries;

  /// 媒体库里什么都没有（没加过文件夹，也没有远程来源）：显示
  /// 「先告诉摩多，番剧放在哪里」。
  final bool libraryEmpty;

  bool get isEmpty => resume.isEmpty && recent.isEmpty && unseen.isEmpty;
}

/// 观看记录里同一部番（识别出来的按条目，没识别的按所在文件夹）分一组。
String moSeriesKey(WatchHistoryItem item) {
  final id = item.animeId;
  if (moHistoryRecognized(item) && id != null) return 'anime:$id';
  final parent = moParentOf(item.filePath);
  if (parent.isEmpty) return 'file:${moNormalizePathKey(item.filePath)}';
  return 'dir:${moNormalizePathKey(parent)}';
}

/// 观看记录（或还没有记录的下一集）给人看的名字。旧记录里没识别的视频，番名
/// 存的是文件名甚至本机路径，这里不用它，按文件路径重新取（不改记录本身）。
MoMediaDisplayName moHistoryDisplayName(WatchHistoryItem? item, String filePath) {
  if (item != null && moHistoryRecognized(item)) {
    return MoMediaDisplayName.of(
      videoPath: filePath,
      animeId: item.animeId,
      animeTitle: item.animeName,
      episodeTitle: item.episodeTitle,
    );
  }
  return MoMediaDisplayName.of(videoPath: filePath);
}

String _resumeTitle(WatchHistoryItem? item, String filePath) {
  final work = moHistoryDisplayName(item, filePath).work;
  if (work.isNotEmpty) return work;
  return item?.animeName.trim() ?? '';
}

String _resumeMeta(WatchHistoryItem? item, String filePath, String left) {
  final episode = moResumeEpisode(moHistoryDisplayName(item, filePath), filePath);
  if (episode.isEmpty) return left;
  return '$episode · $left';
}

final _episodeTitleNumber = RegExp(r'^第\s*(\d+(?:\.\d+)?)\s*[话話集回]');

/// 「继续观看」第二行的集：知道集号时一律「第 N 集」——先看文件名，再看集名开头的「第 5 话」
/// 这类写法；都没有集号时用解析出的「OVA 2」这类说法，纯集名不写（在悬停提示里）。
String moResumeEpisode(MoMediaDisplayName d, String filePath) {
  // 媒体库认出的番：写条目里的集号（第三季的第 2 集写「第 2 集」，不写文件名里的连续集号 50），和播放层标题、
  // 番剧页一样。只有媒体库那一支带 release，它的 episode 是 moEpisodeLabel 按条目集号拼的。
  final subjectEpisode = d.episode;
  if (d.recognized && d.release != null && subjectEpisode != null && subjectEpisode.startsWith('第 ')) return subjectEpisode;
  final fromRelease = d.release?.episodeLabel ?? MoReleaseName.parse(moMediaFileName(filePath)).episodeLabel;
  if (fromRelease != null && fromRelease.isNotEmpty) return fromRelease;
  for (final t in [d.episode, d.episodeTitle]) {
    final m = t == null ? null : _episodeTitleNumber.firstMatch(t.trim());
    if (m != null) return '第 ${m[1]} 集';
  }
  return '';
}

/// 这部番接下来播哪一集。概览「接着看」、首页「继续观看」、番剧页主按钮都用它：
/// - 最近一次播放的那一集没看完：就是它；
/// - 看完了：它后面第一集本机有文件、还没看完的（[next] 给出后面一集，没有时 null）；
/// - 后面没有了：null（不出现在「接着看」里，番剧页照没有可接着看时的写法）。
/// 「最近」按播放时间（[played] 里观看记录的 `lastWatchTime`），不按集号大小。
T? moNextToPlay<T>(
  Iterable<T> played, {
  required WatchHistoryItem? Function(T episode) historyOf,
  required T? Function(T episode) next,
}) {
  T? latest;
  WatchHistoryItem? latestHistory;
  for (final e in played) {
    final h = historyOf(e);
    if (h == null || !moHistoryStarted(h)) continue;
    if (latestHistory == null || h.lastWatchTime.isAfter(latestHistory.lastWatchTime)) {
      latest = e;
      latestHistory = h;
    }
  }
  if (latestHistory == null) return null;
  if (!moHistoryCompleted(latestHistory)) return latest;
  final seen = <T>{};
  for (var e = next(latest as T); e != null && seen.add(e); e = next(e)) {
    final h = historyOf(e);
    if (h == null || !moHistoryCompleted(h)) return e;
  }
  return null;
}

/// 算「继续观看」：每部番只出一张卡，按最后观看时间从新到旧。哪一集由 [moNextToPlay] 定：
/// - 没看完的那一集：继续播放，带进度和「还剩 N 分钟」；
/// - 还没开始看的下一集：「下一集」。
///
/// [siblings] 给出一组的同级视频（已按自然顺序）；拿不到（远程来源）时返回空。
List<MoResumeEntry> moBuildResumeEntries(
  List<WatchHistoryItem> history, {
  required List<String> Function(String filePath) siblings,
  int limit = 12,
}) {
  final latest = <String, WatchHistoryItem>{};
  final playedBySeries = <String, List<WatchHistoryItem>>{};
  final byPath = <String, WatchHistoryItem>{};
  for (final item in history) {
    if (item.filePath.trim().isEmpty) continue;
    byPath[moNormalizePathKey(item.filePath)] = item;
    // 只有真正看过的才算「最近看的那一集」（扫描入库的记录进度是 0）。
    if (!moHistoryStarted(item)) continue;
    final key = moSeriesKey(item);
    playedBySeries.putIfAbsent(key, () => []).add(item);
    final existing = latest[key];
    if (existing == null || item.lastWatchTime.isAfter(existing.lastWatchTime)) {
      latest[key] = item;
    }
  }
  final ordered = latest.values.toList()
    ..sort((a, b) => b.lastWatchTime.compareTo(a.lastWatchTime));

  final entries = <MoResumeEntry>[];
  final lefts = <String>[];
  for (final latestItem in ordered) {
    if (entries.length >= limit) break;
    // 摩多：同级视频按解析出的集数排，下一集跳过同一集的其他版本（mo_episode_order.dart）；
    // 一集算不算看完，看这一集所有版本里最近的那条记录。
    final list = moSortEpisodes(siblings(latestItem.filePath), moMediaFileName);
    final keys = [for (final p in list) MoEpisodeKey.of(moMediaFileName(p))];
    final indexOf = <String, int>{for (var i = 0; i < list.length; i++) moNormalizePathKey(list[i]): i};
    WatchHistoryItem? historyOf(String path) {
      final key = moNormalizePathKey(path);
      final i = indexOf[key];
      WatchHistoryItem? best = byPath[key];
      if (i == null) return best;
      for (var j = 0; j < list.length; j++) {
        if (j == i || !keys[j].sameEpisode(keys[i])) continue;
        final h = byPath[moNormalizePathKey(list[j])];
        if (h != null && moHistoryStarted(h) && (best == null || h.lastWatchTime.isAfter(best.lastWatchTime))) best = h;
      }
      return best;
    }

    final target = moNextToPlay<String>(
      [for (final h in playedBySeries[moSeriesKey(latestItem)]!) h.filePath],
      historyOf: historyOf,
      next: (p) {
        final i = indexOf[moNormalizePathKey(p)];
        if (i == null) return null;
        final n = moNextEpisodeIndex(list, i, moMediaFileName);
        return n == null ? null : list[n];
      },
    );
    if (target == null) continue;
    final targetHistory = historyOf(target);
    final item = targetHistory != null && moHistoryStarted(targetHistory) ? targetHistory : null;
    if (item != null) {
      if (item.duration <= 0 || item.lastPosition <= 0) continue;
      final left = Duration(
        milliseconds: (item.duration - item.lastPosition).clamp(0, item.duration),
      );
      entries.add(MoResumeEntry(
        filePath: item.filePath,
        title: _resumeTitle(item, item.filePath),
        meta: _resumeMeta(item, item.filePath, MoHomeText.remaining(left)),
        fileName: moMediaFileName(item.filePath),
        episodeTitle: item.episodeTitle,
        isNext: false,
        progress: (item.lastPosition / item.duration).clamp(0.0, 1.0),
        lastWatchTime: item.lastWatchTime,
        thumbnailPath: item.thumbnailPath,
        historyItem: item,
      ));
      lefts.add(MoHomeText.remaining(left));
      continue;
    }
    // 还没开始看的下一集。
    final nextPath = target;
    final nextHistory = byPath[moNormalizePathKey(nextPath)];
    final duration = nextHistory != null && nextHistory.duration > 0
        ? Duration(milliseconds: nextHistory.duration)
        : null;
    entries.add(MoResumeEntry(
      filePath: nextPath,
      title: _resumeTitle(nextHistory, nextPath),
      meta: _resumeMeta(nextHistory, nextPath, MoHomeText.unwatched(duration)),
      fileName: moMediaFileName(nextPath),
      episodeTitle: nextHistory?.episodeTitle,
      isNext: true,
      progress: 0,
      lastWatchTime: latestItem.lastWatchTime,
      thumbnailPath: nextHistory?.thumbnailPath,
      historyItem: nextHistory,
    ));
    lefts.add(MoHomeText.unwatched(duration));
  }
  // 按作品名合并，同名只留最近看的那一张；entries 已经是从新到旧。
  final mergedEntries = <MoResumeEntry>[];
  final mergedLefts = <String>[];
  final seenWorks = <String>{};
  for (var i = 0; i < entries.length; i++) {
    final key = entries[i].title.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (key.isNotEmpty && !seenWorks.add(key)) continue;
    mergedEntries.add(entries[i]);
    mergedLefts.add(lefts[i]);
  }
  entries
    ..clear()
    ..addAll(mergedEntries);
  lefts
    ..clear()
    ..addAll(mergedLefts);
  // 合并之后同一个列表里还有「作品名加集」完全一样的两张卡时，在集后面加一个
  // 能区分它们的词。
  final names = <MoMediaDisplayName>[
    for (final e in entries) moHistoryDisplayName(e.historyItem, e.filePath),
  ];
  final extra = moDisambiguators(names);
  return <MoResumeEntry>[
    for (var i = 0; i < entries.length; i++)
      if (extra[i].isEmpty)
        entries[i]
      else
        MoResumeEntry(
          filePath: entries[i].filePath,
          title: entries[i].title,
          meta: <String>[
            if (names[i].episodeLine.isNotEmpty) names[i].episodeLine,
            extra[i],
            lefts[i],
          ].join(' · '),
          fileName: entries[i].fileName,
          isNext: entries[i].isNext,
          progress: entries[i].progress,
          lastWatchTime: entries[i].lastWatchTime,
          thumbnailPath: entries[i].thumbnailPath,
          historyItem: entries[i].historyItem,
        ),
  ];
}

/// 算「最近添加」和「还没开始看」。识别之前按文件夹出卡；识别出同一个条目的几个
/// 文件夹（本机和 WebDAV 各一份、不同字幕组）合成一张海报卡。
({List<MoPosterEntry> recent, List<MoPosterEntry> unseen, int unseenCount, bool unseenSeries})
    moBuildFolderEntries(
  List<MoLibraryFolder> folders,
  List<WatchHistoryItem> history, {
  required DateTime now,
  int limit = 24,
}) {
  final started = <String>{
    for (final item in history)
      if (moHistoryStarted(item)) moNormalizePathKey(item.filePath),
  };
  final completed = <String>{
    for (final item in history)
      if (moHistoryCompleted(item)) moNormalizePathKey(item.filePath),
  };
  final historyByKey = <String, WatchHistoryItem>{
    for (final item in history) moNormalizePathKey(item.filePath): item,
  };
  // 同一个条目的文件夹合起来：视频合在一起，时间取最新的，路径取最新那个文件夹的。
  final merged = <MoLibraryFolder>[];
  final bySubject = <int, int>{};
  final sorted = folders.where((f) => f.videos.isNotEmpty).toList()
    ..sort((a, b) => b.latestModified.compareTo(a.latestModified));
  for (final f in sorted) {
    final s = f.series;
    if (s == null) {
      merged.add(f);
      continue;
    }
    final at = bySubject[s.subjectId];
    if (at == null) {
      bySubject[s.subjectId] = merged.length;
      merged.add(f);
      continue;
    }
    final m = merged[at];
    final ms = m.series!;
    merged[at] = MoLibraryFolder(
      path: m.path,
      name: m.name,
      videos: [...m.videos, ...f.videos],
      latestModified: m.latestModified,
      series: MoFolderSeries(
        subjectId: ms.subjectId,
        title: ms.title,
        posterPath: ms.posterPath ?? s.posterPath,
        totalEpisodes: ms.totalEpisodes ?? s.totalEpisodes,
        episodeNumbers: {...ms.episodeNumbers, ...s.episodeNumbers},
      ),
    );
  }
  final withVideos = merged
    ..sort((a, b) {
      final c = b.latestModified.compareTo(a.latestModified);
      return c != 0 ? c : moNaturalCompare(a.name, b.name);
    });
  MoPosterEntry entry(MoLibraryFolder f, String plainMeta) {
    final s = f.series;
    if (s == null) {
      return MoPosterEntry(
        folderPath: f.path,
        title: moCleanFolderName(f.name),
        meta: plainMeta,
        videos: f.videos,
      );
    }
    // 开始看的集和看完的集，都按条目内集数去重（同一集两个版本只算一次）。
    // 「看到第 N 集」「看了 N 集」按开始看的算（看了一半也不算「未观看」，和
    // 「还没开始看」的判断一致）；「已看完」和底边进度按看完的算。
    final startedEps = <double>{};
    final done = <double>{};
    var maxFileEpisode = 0.0;
    var fileNumbersInRange = true;
    final total = s.totalEpisodes;
    for (final v in f.videos) {
      final n = s.episodeNumbers[v];
      final fileEpisode = MoReleaseName.parse(v).episode;
      final key = moNormalizePathKey(v);
      if (n != null &&
          (fileEpisode == null || total == null || fileEpisode < 1 || fileEpisode > total)) {
        fileNumbersInRange = false;
      }
      if (!started.contains(key)) continue;
      startedEps.add(n ?? -startedEps.length - 1);
      if (fileEpisode != null && fileEpisode > maxFileEpisode) maxFileEpisode = fileEpisode;
      if (n != null && completed.contains(key)) done.add(n);
    }
    final count = done.length;
    final watched = total != null && total > 0 && count >= total;
    // 「看到第 N 集」的 N 是文件里的集号（和继续观看卡、播放层一样）；文件集号不在
    // 1 到总集数之间（连续集数）、或者解析不出集号（剧场版）时改写数量「看了 3 集」。
    var meta = MoHomeText.seriesMeta(
      seen: maxFileEpisode,
      watchedCount: startedEps.length,
      total: total,
      byCount: !fileNumbersInRange || maxFileEpisode <= 0,
      finished: watched,
    );
    // 只有 1 集的条目（剧场版、单集 OVA）：不写集数，开始看了写「还剩 52 分钟」。
    if (total == 1 && (watched || startedEps.isEmpty)) {
      meta = MoHomeText.singleEpisodeMeta(finished: watched);
    } else if (total == 1) {
      WatchHistoryItem? latest;
      for (final v in f.videos) {
        final item = historyByKey[moNormalizePathKey(v)];
        if (item == null || !moHistoryStarted(item)) continue;
        if (latest == null || item.lastWatchTime.isAfter(latest.lastWatchTime)) latest = item;
      }
      if (latest != null && latest.duration > 0) {
        final left = Duration(milliseconds: (latest.duration - latest.lastPosition).clamp(0, latest.duration));
        meta = MoHomeText.remaining(left);
      }
    }
    return MoPosterEntry(
      folderPath: f.path,
      title: s.title,
      meta: meta,
      videos: f.videos,
      subjectId: s.subjectId,
      posterPath: s.posterPath,
      progress: total != null && total > 0 && !watched ? (count / total).clamp(0.0, 1.0) : 0,
      watched: watched,
    );
  }

  final recent = <MoPosterEntry>[
    for (final f in withVideos.take(limit))
      entry(f,
          '${MoHomeText.videoCount(f.videos.length)} · ${MoHomeText.day(f.latestModified, now)}'),
  ];
  final unseenFolders = withVideos
      .where((f) => !f.videos.any((v) => started.contains(moNormalizePathKey(v))))
      .toList();
  final unseen = <MoPosterEntry>[
    for (final f in unseenFolders.take(limit))
      entry(f, '${MoHomeText.videoCount(f.videos.length)} · ${MoHomeText.neverWatched}'),
  ];
  return (
    recent: recent,
    unseen: unseen,
    unseenCount: unseenFolders.length,
    // 都识别出来了：栏目旁写「3 部」，不写「3 个文件夹」。
    unseenSeries: unseenFolders.isNotEmpty && unseenFolders.every((f) => f.series != null),
  );
}
