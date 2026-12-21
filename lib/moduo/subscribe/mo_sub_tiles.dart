import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart' show moFormatEpisodeNumber;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';

// 下载页「全部订阅」一行里的方块：总是不超过两排。

/// 一块：一集，或者并起来的几集。
@immutable
class MoSubTile {
  const MoSubTile({required this.label, required this.look, required this.hint, this.fill = 0, this.live = false, this.wide = false});
  final String label;
  final MoEpLook look;
  final String hint;
  final double fill;
  final bool live;

  /// 宽度跟着字走。
  final bool wide;
}

/// [cells] 是放送了的正片。两排放得下就一集一块；放不下时下面一排是最近的 [columns] 集，上面一排是前面的，按有没有文件并成
/// 宽块，再放不下就从最前面收成一块。[widthOf] 量一块多宽。
({List<MoSubTile> top, List<MoSubTile> bottom}) moSubTiles(List<MoEpisodeCell> cells,
    {required int columns, required double Function(MoSubTile tile) widthOf, DateTime? now}) {
  MoSubTile one(MoEpisodeCell c) => MoSubTile(
      label: c.label, look: MoEpTile.lookOf(c), fill: MoEpTile.fillOf(c), live: c.live, wide: c.label.length > 4, hint: MoEpText.hint(c, now: now));
  if (cells.length <= columns * 2) {
    final cut = cells.length < columns ? cells.length : columns;
    return (top: [for (final c in cells.sublist(0, cut)) one(c)], bottom: [for (final c in cells.sublist(cut)) one(c)]);
  }
  final early = cells.sublist(0, cells.length - columns);
  final runs = <List<MoEpisodeCell>>[];
  for (final c in early) {
    if (runs.isNotEmpty && _kind(runs.last.last) == _kind(c)) {
      runs.last.add(c);
    } else {
      runs.add([c]);
    }
  }
  MoSubTile tile(List<MoEpisodeCell> run) => run.length == 1 ? one(run.single) : _wide(run);
  final room = MoEpTileSize.download.rowWidth(columns) + 0.01;
  var top = [for (final r in runs) tile(r)];
  final widths = [for (final t in top) widthOf(t)];
  double total(Iterable<double> w) => w.fold(-MoEpTileSize.download.gap, (a, b) => a + b + MoEpTileSize.download.gap);
  if (total(widths) > room) {
    for (var n = 2; n <= runs.length; n++) {
      final head = _wide([for (final r in runs.take(n)) ...r]);
      if (n < runs.length && total([widthOf(head), ...widths.skip(n)]) > room) continue;
      top = [head, ...top.skip(n)];
      break;
    }
  }
  return (top: top, bottom: [for (final c in cells.sublist(early.length)) one(c)]);
}

/// 并在一起的几集是一种：有文件的不分看没看过，没有文件的也不分。在下的、出错的自己一段，不能藏起来。
int _kind(MoEpisodeCell c) => c.state.hasFile
    ? 0
    : switch (c.state) {
        MoEpState.loading => 1,
        MoEpState.error => 2,
        MoEpState.pending => 3,
        _ => 4,
      };

MoSubTile _wide(List<MoEpisodeCell> run) {
  final a = moFormatEpisodeNumber(run.first.number), b = moFormatEpisodeNumber(run.last.number);
  double mean(double Function(MoEpisodeCell c) f) => run.fold(0.0, (s, c) => s + f(c)) / run.length;
  final kinds = {for (final c in run) _kind(c)};
  final missing = [for (final c in run) if (c.state == MoEpState.missing) c.number];
  final (look, fill, text) = switch (kinds.length == 1 ? kinds.single : -1) {
    0 => (MoEpLook.have, mean((c) => c.seen), _seen([for (final c in run) if (c.watched) c].length)),
    1 => (MoEpLook.loading, mean((c) => c.loaded), MoEpText.loading((mean((c) => c.loaded) * 100).floor())),
    2 => (MoEpLook.error, 0.0, MoEpText.error),
    3 => (MoEpLook.pending, 0.0, MoEpText.pending),
    // 都没有文件：看过的填灰。
    4 => run.any((c) => c.seen > 0) ? (MoEpLook.gone, mean((c) => c.seen), missing.isEmpty ? MoEpText.gone : MoEpText.missing) : (MoEpLook.empty, 0.0, MoEpText.missing),
    _ => (
        MoEpLook.mixed,
        mean((c) => c.state.hasFile ? c.seen : 0),
        missing.isEmpty ? _gone([for (final c in run) if (!c.state.hasFile) c].length) : '没有${moEpRanges(missing)}',
      ),
  };
  return MoSubTile(
    label: '$a–$b',
    look: look,
    fill: fill,
    live: look == MoEpLook.loading && run.any((c) => c.live),
    wide: true,
    hint: '第 $a–$b 集 · $text',
  );
}

String _seen(int n) => n == 0 ? '没看过' : '看过 $n 集';
String _gone(int n) => '看过没有文件 $n 集';
