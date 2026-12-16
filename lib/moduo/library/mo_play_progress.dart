import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';

/// 一个视频的播放进度画成什么样：没看过什么都不画；看到一半画主题色细条；看完不画条，
/// 换成对勾。
enum MoPlayState { none, partial, done }

class MoPlayMark {
  const MoPlayMark(this.state, [this.progress = 0]);
  final MoPlayState state;

  /// 看到一半时的比例（0～1）。
  final double progress;

  static const none = MoPlayMark(MoPlayState.none);
  static const done = MoPlayMark(MoPlayState.done);
}

/// 来源目录里各个视频的播放进度，读摩多自己存的那份（[MoPlayProgressStore]）：
/// - 认出是番剧某一集的：按集——这一集各个版本、各个来源共用一个进度；看完的判定和番剧页剧集行的「已看完」一样（追番
///   记录里标了看过）；
/// - 没认出的：按文件（内容指纹，撞了按路径），观看记录判定看完就是看完。
class MoPlayProgress {
  MoPlayProgress._(this._rows, this._fileKeys, this._watchedEpisodes);

  static final empty = MoPlayProgress._(const {}, const {}, const {});

  /// 测试里替换（不读库）。
  @visibleForTesting
  static Future<MoPlayProgress> Function(List<MoFolderFile> videos)? debugLoad;

  final Map<String, MoProgressRow> _rows;

  /// 文件（来源|相对路径）→ 它的「文件」键。
  final Map<String, String> _fileKeys;
  final Set<int> _watchedEpisodes;

  static String _id(MoFolderFile f) => '${f.source.key}|${f.relPath}';

  /// [rows]：键 → 进度；[fileKeys]：文件（来源|相对路径）→ 它的「文件」键；[watchedOf]：一部番标了看过的集。
  @visibleForTesting
  static MoPlayProgress build(Map<String, MoProgressRow> rows,
          {Map<String, String> fileKeys = const {}, Map<int, Set<int>> watchedOf = const {}}) =>
      MoPlayProgress._(rows, fileKeys, {for (final s in watchedOf.values) ...s});

  /// 片库里的一个视频在 [MoPlayProgressStore] 里算键用的样子。
  static MoLibraryFileRef ref(MoFolderFile v) => MoLibraryFileRef(
        source: v.source,
        relPath: v.relPath,
        name: v.name,
        playablePath: v.playablePath,
        size: v.size,
        mtimeMs: v.modified?.millisecondsSinceEpoch,
        subjectId: v.subjectId,
        episodeId: v.episodeId,
      );

  static Future<MoPlayProgress> load(List<MoFolderFile> videos) async {
    final debug = debugLoad;
    if (debug != null) return debug(videos);
    // flutter test 里不读真的库（要测进度的测试用 [debugLoad]）
    if (Platform.environment['FLUTTER_TEST'] == 'true') return empty;
    final store = await MoPlayProgressStore.instance();
    final fileKeys = await store.fileKeys([for (final v in videos) ref(v)]);
    final rows = await store.rows([
      ...fileKeys.values,
      for (final v in videos)
        if (v.episodeId != null && v.subjectId != null) MoPlayProgressStore.episodeKey(v.episodeId!),
    ]);
    final watched = <int, Set<int>>{};
    for (final sid in {for (final v in videos) if (v.subjectId != null && v.episodeId != null) v.subjectId!}) {
      try {
        watched[sid] = (await MoTracking.instance.record(sid)).watched;
      } catch (_) {}
    }
    return build(rows, fileKeys: fileKeys, watchedOf: watched);
  }

  MoPlayMark of(MoFolderFile f) {
    final ep = f.episodeId;
    if (ep != null && f.subjectId != null) {
      if (_watchedEpisodes.contains(ep)) return MoPlayMark.done;
      final row = _rows[MoPlayProgressStore.episodeKey(ep)];
      // 看完了但追番里没标看过：和剧集行一样不算看完，也不画条
      return row == null || row.completed ? MoPlayMark.none : _partial(row);
    }
    final key = _fileKeys[_id(f)];
    final row = key == null ? null : _rows[key];
    if (row == null) return MoPlayMark.none;
    if (row.completed) return MoPlayMark.done;
    return _partial(row);
  }

  static MoPlayMark _partial(MoProgressRow row) {
    if (row.durationMs <= 0 || row.positionMs <= 0) return MoPlayMark.none;
    return MoPlayMark(MoPlayState.partial, row.progress);
  }
}
