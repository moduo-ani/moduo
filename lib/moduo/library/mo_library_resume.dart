import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';

/// 一部番在概览「接着看」里要用的东西（按集共用的进度）：片库里认成它的文件、各集「集」那一行的进度、追番里
/// 标了看过的集。
@immutable
class MoSubjectProgress {
  const MoSubjectProgress({required this.files, required this.rows, this.watched = const {}});
  final List<MoSubjectFile> files;

  /// 集 id → 进度（[MoPlayProgressStore] 的 `ep:<集 id>`）。
  final Map<int, MoProgressRow> rows;
  final Set<int> watched;
}

/// 「接着看」里这部番出哪一集（一部番只出一条，不管从几个来源、几个版本看过）：
/// - 最近看的那一集（各集「集」那一行里最近写的）没看完：就是它，打开最后看的那个文件；
/// - 看完了（观看记录判定看完，或追番里标了看过）：后面第一集片库里有文件、还没看完的；它看了一半就接着它，没看过就是
///   「下一集」；文件优先选和上次同一个来源的，再是这台自己的；
/// - [down] 说放不了的（在一台连不上的摩多上），同一集有别的就用别的；
/// - 后面没有了、或者一集都没看过：null。
/// [at] 是最近那次看的时间，排序用。
({MoSubjectFile file, MoProgressRow? row, bool isNext, DateTime at})? moSubjectResume(MoSubjectProgress p,
    {bool Function(MoSubjectFile f)? down}) {
  final inLibrary = {for (final f in p.files) if (f.episodeId != null) f.episodeId!};
  int? latestEp;
  MoProgressRow? latest;
  p.rows.forEach((ep, row) {
    if (!inLibrary.contains(ep) || (row.positionMs <= 0 && !row.completed)) return;
    if (latest == null || row.updatedAt.isAfter(latest!.updatedAt)) {
      latest = row;
      latestEp = ep;
    }
  });
  final last = latest;
  if (last == null) return null;
  bool done(int ep) => p.watched.contains(ep) || (p.rows[ep]?.completed ?? false);
  MoSubjectFile pick(int ep, {String? source, String? rel}) {
    final all = [for (final f in p.files) if (f.episodeId == ep) f]..sort((a, b) => a.relPath.compareTo(b.relPath));
    final up = [for (final f in all) if (!(down?.call(f) ?? false)) f];
    final c = up.isEmpty ? all : up;
    return c.where((f) => f.source.key == source && f.relPath == rel).firstOrNull ??
        c.where((f) => f.source.key == source).firstOrNull ??
        c.where((f) => f.source.kind.ownedHere).firstOrNull ??
        c.first;
  }

  if (!done(latestEp!)) {
    return (file: pick(latestEp!, source: last.lastSource, rel: last.lastRel), row: last, isNext: false, at: last.updatedAt);
  }
  double? numberOf(int ep) {
    for (final f in p.files) {
      if (f.episodeId == ep && f.episodeNumber != null) return f.episodeNumber;
    }
    return null;
  }

  final from = numberOf(latestEp!);
  if (from == null) return null;
  final later = <int, double>{
    for (final f in p.files)
      if (f.episodeId != null && f.episodeNumber != null && f.episodeNumber! > from) f.episodeId!: f.episodeNumber!,
  };
  for (final ep in later.keys.toList()..sort((a, b) => later[a]!.compareTo(later[b]!))) {
    if (done(ep)) continue;
    final row = p.rows[ep];
    final partial = row != null && row.positionMs > 0 && !row.completed;
    return (
      file: pick(ep, source: partial ? row.lastSource : last.lastSource, rel: partial ? row.lastRel : null),
      row: partial ? row : null,
      isNext: !partial,
      at: last.updatedAt,
    );
  }
  return null;
}

/// 默认的取数：这几部番里有观看进度的那些（读 [MoPlayProgressStore]、片库、追番记录）。flutter test 里不读库，返回空。
Future<Map<int, MoSubjectProgress>> moLoadSubjectProgress(Set<int> subjects) async {
  if (subjects.isEmpty || Platform.environment['FLUTTER_TEST'] == 'true') return const {};
  final store = await MoPlayProgressStore.instance();
  final rows = await store.episodeRowsOf(subjects);
  final library = await MoLibraryStore.instance();
  final out = <int, MoSubjectProgress>{};
  for (final e in rows.entries) {
    Set<int> watched = const {};
    try {
      watched = (await MoTracking.instance.record(e.key)).watched;
    } catch (_) {}
    out[e.key] = MoSubjectProgress(files: await library.filesOfSubject(e.key), rows: e.value, watched: watched);
  }
  return out;
}
