import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart' show MoProgressRow;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';

// 一部番的每一集看到哪儿了：番剧页和下载页的「全部订阅」用同一份算法。

/// 这部番本机文件的观看记录（按播放路径对上，键是 [moNormalizePathKey]）。
Map<String, WatchHistoryItem> moSeriesHistoryOf(List<MoSubjectFile> files, List<WatchHistoryItem> all) {
  try {
    final keys = {for (final f in files) moNormalizePathKey(f.playablePath)};
    return {for (final x in all) if (keys.contains(moNormalizePathKey(x.filePath))) moNormalizePathKey(x.filePath): x};
  } catch (_) {
    return const {};
  }
}

/// 一个文件在观看记录里的键：集数多的番一次重画要查几千次，算过的留着。
final Expando<String> _keys = Expando();

/// 这一集几个文件（几个版本、几个来源）的观看记录里最近看的那条（番剧的进度按集、取最近）。
WatchHistoryItem? moLatestHistoryOf(List<MoSubjectFile> files, Map<String, WatchHistoryItem> history) {
  if (history.isEmpty) return null;
  WatchHistoryItem? best;
  for (final f in files) {
    final h = history[_keys[f] ??= moNormalizePathKey(f.playablePath)];
    if (h != null && (best == null || h.lastWatchTime.isAfter(best.lastWatchTime))) best = h;
  }
  return best;
}

/// 这一集看到哪儿；没看过是 null。没有文件的看 [gone]：看了一部分、文件后来没了的集，按章节 id 记着。
MoEpProgress? moEpProgressOf(int? chapterId, List<MoSubjectFile> files,
    {required Map<String, WatchHistoryItem> history, Map<int, MoProgressRow> gone = const {}}) {
  final h = moLatestHistoryOf(files, history);
  if (h != null) {
    final done = moHistoryCompleted(h);
    return done || moHistoryStarted(h) ? MoEpProgress(positionMs: h.lastPosition, durationMs: h.duration, completed: done) : null;
  }
  final row = files.isEmpty ? gone[chapterId] : null;
  return row == null || row.positionMs <= 0 ? null : MoEpProgress(positionMs: row.positionMs, durationMs: row.durationMs, completed: row.completed);
}
