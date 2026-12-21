import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart' show MoSubjectFile;
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart' show MoEpLook;
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart' show moReleaseOfTitle;
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';

// 番剧页「片源」：一个字幕组的一种版本一排方块。画到哪、每一块是什么、合集放在哪一排。纯函数。

/// 「片源」里一块的几种样子。「有文件」只标在文件所属的那个版本上，「下载中」「出错」只标在下载器里的那一条上；别的版本
/// 有了这一集的标 [otherHave]、[otherLoading]。文件认不出是哪个组的，各排都标「有文件」。
enum MoSourceState {
  /// 这个组没发（或者没找到）。
  none,

  /// 发了，还没有。
  open,
  have,

  /// 看过，没有文件；也能下。
  gone,
  loading,
  error,

  /// 这一集别的版本有文件，这一条没有：画得浅一档，不算进「下载 N 集」，单独点照样能下。别的版本又有又在下的也是它。
  otherHave,

  /// 这一集别的版本在下（在下、排队、暂停），这一条没有：同 [otherHave]。
  otherLoading,
}

/// 一块：一集，或者一个合集。
@immutable
class MoSourceTile {
  const MoSourceTile({
    required this.key,
    required this.label,
    required this.state,
    this.number,
    this.range,
    this.batch = false,
    this.release,
    this.own,
    this.cell,
    this.fill = 0,
    this.live = false,
    this.file,
  });

  final String key;
  final String label;
  final MoSourceState state;

  /// 这一季的第几集；合集、对不上集号的是 null。
  final double? number;

  /// 合集带着哪几集；认不出来时 null。
  final ({double from, double to})? range;
  final bool batch;

  /// 这一块是哪一条发布；没发的是 null。
  final MoVersionEpisode? release;

  /// 下载器里就是这一条的任务。
  final MoQbitTorrent? own;

  /// 这一集在「剧集」里的那一块。
  final MoEpisodeCell? cell;
  final double fill;
  final bool live;

  /// 「有文件」是哪个文件，[MoSourceState.otherHave] 是别的版本的哪个文件；在下的、没有的是 null。
  final MoSubjectFile? file;

  bool covers(double n) => number == n || (range != null && range!.from <= n && n <= range!.to);

  /// 行尾「下载 N 集」数的：空框的单集。同一条已经在下载器里的不能再加一遍，文件没了的可以重新下。
  bool get countable => !batch && state == MoSourceState.open && canDownload;

  bool get canDownload => release != null && (own == null || own!.status == MoQbitStatus.filesGone);

  MoEpLook get look => switch (state) {
        MoSourceState.none => MoEpLook.pending,
        MoSourceState.open => MoEpLook.empty,
        MoSourceState.have => MoEpLook.have,
        MoSourceState.gone => MoEpLook.gone,
        MoSourceState.loading => MoEpLook.loading,
        MoSourceState.error => MoEpLook.error,
        MoSourceState.otherHave => MoEpLook.otherHave,
        MoSourceState.otherLoading => MoEpLook.otherLoading,
      };
}

/// 一排：一种版本（规格一样的合集跟在最后）；规格和哪一排都对不上的合集自己一排。
@immutable
class MoSourceRow {
  const MoSourceRow({required this.version, required this.tiles, required this.batches, this.oldest});
  final MoVersionRow version;
  final List<MoSourceTile> tiles;
  final List<MoSourceTile> batches;

  /// 取到的发布里最早的是第几集。
  final double? oldest;

  String get key => version.key;
  bool get batchOnly => version.batch;
  Iterable<MoSourceTile> get all => tiles.followedBy(batches);
  List<MoSourceTile> get countable => [for (final t in tiles) if (t.countable) t];

  /// 这一页里有比 [oldest] 还早的集：多半是没列出来，不是没发。
  bool get missingEarlier => oldest != null && tiles.any((t) => t.number != null && t.number! < oldest!);

  /// 有第 [n] 集的那一块：先找单集，再找合集。
  MoSourceTile? having(double n) =>
      tiles.where((t) => t.number == n && t.release != null).firstOrNull ?? batches.where((t) => t.covers(n)).firstOrNull;
}

/// 下载器里的任务，按哪一条发布找。
class MoSourceTasks {
  MoSourceTasks(Iterable<MoQbitTorrent> all, {int? subjectId})
      : _byHash = {for (final t in all) t.hash.toLowerCase(): t},
        _mine = [for (final t in all) if (subjectId != null && t.subjectId == subjectId) t];
  final Map<String, MoQbitTorrent> _byHash;
  final List<MoQbitTorrent> _mine;
  Map<String, MoQbitTorrent>? _byName;

  /// 媒体库里一个文件是下载器里哪个任务下的：单文件的任务对文件名，多文件的（合集）对文件所在的文件夹名。
  /// 对不上（不是摩多下的，或者任务已经删了）时 null。这部番的任务先认。
  MoQbitTorrent? fileTask(MoSubjectFile f) {
    final by = _byName ??= () {
      final m = <String, MoQbitTorrent>{};
      for (final t in [..._mine, ..._byHash.values]) {
        final path = t.contentPath.isNotEmpty ? t.contentPath : t.name;
        final last = path.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).lastOrNull?.toLowerCase();
        if (last != null) m.putIfAbsent(last, () => t);
      }
      return m;
    }();
    if (by.isEmpty) return null;
    final hit = by[f.name.toLowerCase()];
    if (hit != null) return hit;
    final dirs = f.relPath.split(RegExp(r'[\\/]'));
    for (var i = dirs.length - 2; i >= 0; i--) {
      final t = by[dirs[i].toLowerCase()];
      if (t != null) return t;
    }
    return null;
  }

  MoQbitTorrent? of(MoVersionEpisode e) {
    final h = e.row.infoHash;
    final hit = _byHash[h];
    if (hit != null || !h.contains(':')) return hit;
    // 这个站不给种子的 hash：标题一样，或者同一个组、同一种规格的同一集。
    final title = e.row.title.trim().toLowerCase();
    final sig = MoVersionSig.of(e.release).key;
    for (final t in _mine) {
      if (t.name.trim().toLowerCase() == title) return t;
      final r = moReleaseOfTitle(t.name);
      if (r.groups.isNotEmpty &&
          listEquals(r.groups, e.release.groups) &&
          r.resolution == e.release.resolution &&
          r.isBatch == e.release.isBatch &&
          (t.episode ?? r.episode) == e.release.episode &&
          MoVersionSig.of(r).key == sig) {
        return t;
      }
    }
    return null;
  }
}

/// 一个组发过的集号。
Set<double> _saidBy(MoVersionGroup g) => {
      for (final r in g.rows)
        if (!r.batch)
          for (final e in r.episodes)
            if (e.episode != null) e.episode!,
    };

/// 「片源」从第 1 集画到哪。[numbers] 是最长的那一排画哪几集；[latest] 是最新放送的那一集，各排都画到它，这样上下对得齐；
/// 提前发了后面的组自己多画几块。
({List<double> numbers, double latest}) moSourceRange(Iterable<MoVersionGroup> groups, MoEpisodeBoard board) {
  final no = board.numbers ?? MoEpNumbers(null);
  var top = 0.0;
  for (final g in groups) {
    if (g.misc) continue;
    final said = _saidBy(g);
    for (final n in said) {
      final at = no.resolve(n, same: said);
      if (at != null && at > top) top = at;
    }
  }
  var latest = 0.0;
  for (final c in board.mains) {
    if (c.number <= latest) continue;
    if (c.aired || (c.airdate == null && c.number <= top)) latest = c.number;
  }
  // 章节里没有的集没有放送日期，有人发就是放送了。
  if (top > no.last && top > latest) latest = top;
  final end = top > latest ? top : latest;
  final inside = [for (final c in board.mains) if (c.number <= end) c.number];
  final from = inside.isEmpty ? 1.0 : inside.last.floorToDouble() + 1;
  return (
    numbers: [
      // 章节从中间列起的（连着上一季数），前面不补。
      ...inside,
      for (var n = from; n <= end; n++) n,
    ],
    latest: latest,
  );
}

/// 一个文件对一排是什么：就是它、认不出是哪个组的、别的版本的。
enum _Whose { mine, unknown, other }

/// 文件名开头的组；文件名里没写时看它在的那个文件夹（合集）。
MoReleaseName _releaseOfFile(MoSubjectFile f) {
  final r = moReleaseOfTitle(f.name);
  if (r.groups.isNotEmpty) return r;
  final parts = f.relPath.split(RegExp(r'[\\/]'));
  if (parts.length < 2) return r;
  final dir = moReleaseOfTitle(parts[parts.length - 2]);
  return dir.groups.isEmpty ? r : dir;
}

/// 一个文件是这个组的哪一排的。摩多下的：从哪一条发布下的就是那一条所在的那一排（合集里的几集算合集所在的那一排）。
/// 不是摩多下的（或者那一条不在这个组里）：组名要对上（卡的名字，或者卡里哪条标题开头写的组；别名算一样），规格挑对得
/// 最好的几种（分辨率、编码、位深、简繁、内封内嵌，两边都写了的比）；哪一种都对不上的算别的版本。
class _Owner {
  _Owner(MoVersionGroup g, this.tasks)
      : bySource = {
          for (final r in g.rows)
            for (final e in r.episodes)
              if (tasks.of(e) case final t?) t.hash.toLowerCase(): _spec(r.resolution, r.sig),
        },
        keys = {
          moGroupKeyOfName(g.name),
          for (final r in g.rows)
            for (final e in r.episodes) moGroupKey(e.release.groups),
        }..remove(''),
        specs = {for (final r in g.rows) _spec(r.resolution, r.sig): (res: r.resolution, sig: r.sig)};
  final MoSourceTasks tasks;

  /// 下载器里的任务（hash）→ 它的那一条在哪一排。
  final Map<String, String> bySource;
  final Set<String> keys;
  final Map<String, ({String? res, MoVersionSig sig})> specs;
  final _cache = <String, ({String key, Set<String> best})?>{};

  static String _spec(String? res, MoVersionSig sig) => '${res?.toLowerCase() ?? ''}|${sig.key}';

  static int? _score(MoReleaseName f, MoVersionSig fs, ({String? res, MoVersionSig sig}) s) {
    final a = f.resolution?.toLowerCase(), b = s.res?.toLowerCase();
    if (a != null && b != null && a != b) return null;
    if (fs.conflicts(s.sig)) return null;
    var n = a != null && a == b ? 1 : 0;
    if (fs.codec != null && s.sig.codec != null) n++;
    if (fs.bitDepth != null && s.sig.bitDepth != null) n++;
    if (fs.script != null && s.sig.script != null) n++;
    if (fs.pack != null && s.sig.pack != null) n++;
    return n;
  }

  ({String key, Set<String> best})? _of(MoSubjectFile f) => _cache.putIfAbsent(f.relPath, () {
        final source = tasks.fileTask(f);
        final at = source == null ? null : bySource[source.hash.toLowerCase()];
        if (at != null) return (key: '', best: {at});
        // 摩多下的、那一条不在这个组里：按任务名（发布标题）对，文件名里常常不写组。
        final named = source == null ? null : moReleaseOfTitle(source.name);
        final r = named != null && named.groups.isNotEmpty ? named : _releaseOfFile(f);
        final key = moGroupKey(r.groups);
        if (key.isEmpty) return null;
        if (!keys.contains(key)) return (key: key, best: const {});
        final fs = MoVersionSig.of(r);
        var top = -1;
        var best = <String>{};
        for (final e in specs.entries) {
          final n = _score(r, fs, e.value);
          if (n == null || n < top) continue;
          if (n > top) best = {};
          top = n;
          best.add(e.key);
        }
        return (key: key, best: best);
      });

  _Whose whose(MoSubjectFile f, MoVersionRow row) {
    final o = _of(f);
    if (o == null) return _Whose.unknown;
    return o.best.contains(_spec(row.resolution, row.sig)) ? _Whose.mine : _Whose.other;
  }

  /// 这一集的几个文件里，这一排的那个（[_Whose.mine]，认不出组的也算）；没有时 null，[other] 是别的版本的。
  ({MoSubjectFile? mine, MoSubjectFile? other}) pick(List<MoSubjectFile> files, MoVersionRow row) {
    MoSubjectFile? unknown, other;
    for (final f in files) {
      switch (whose(f, row)) {
        case _Whose.mine:
          return (mine: f, other: null);
        case _Whose.unknown:
          unknown ??= f;
        case _Whose.other:
          other ??= f;
      }
    }
    return (mine: unknown, other: unknown == null ? other : null);
  }
}

/// 「剧集」里的每一块，按第几集找。几个组共用一份，[moSourceRows] 的 cells。
Map<double, MoEpisodeCell> moSourceCells(MoEpisodeBoard board) => {for (final c in board.cells) if (!c.special) c.number: c};

/// 一个组的几排。[numbers] 是现在这一页要画的集；[added] 是这次刚加进下载、下载器的列表里还没有的。
List<MoSourceRow> moSourceRows(
  MoVersionGroup group, {
  required MoEpisodeBoard board,
  required List<double> numbers,
  required double latest,
  required MoSourceTasks tasks,
  Map<double, MoEpisodeCell>? cells,
  Set<String> added = const {},
  int total = 0,
  bool Function(MoQbitTorrent t)? moving,
}) {
  final no = board.numbers ?? MoEpNumbers(null);
  final cellOf = cells ?? moSourceCells(board);
  final said = _saidBy(group);
  final owner = _Owner(group, tasks);
  bool live(MoQbitTorrent t) => moving?.call(t) ?? (t.status == MoQbitStatus.downloading && t.dlspeed > 0);

  MoSourceTile single(String key, double? n, String label, MoVersionEpisode? e, MoVersionRow row) {
    final cell = n == null ? null : cellOf[n];
    if (e == null) return MoSourceTile(key: key, label: label, state: MoSourceState.none, number: n, cell: cell);
    final own = tasks.of(e);
    final files = cell != null && cell.state.hasFile ? owner.pick(cell.files, row) : null;
    // 下载器里这一集在下的就是这一条（「剧集」那一块的进度是它的）。
    final same = cell?.state == MoEpState.loading && own != null && cell!.task?.hash.toLowerCase() == own.hash.toLowerCase();
    final (state, fill, isLive) = switch (own?.status) {
      _ when files?.mine != null || (files != null && files.other == null) => (MoSourceState.have, cell!.seen, false),
      MoQbitStatus.error => (MoSourceState.error, 0.0, false),
      MoQbitStatus.downloading || MoQbitStatus.queued || MoQbitStatus.paused =>
        same ? (MoSourceState.loading, cell.loaded, cell.live) : (MoSourceState.loading, own!.progress, live(own)),
      null when added.contains(e.row.infoHash) => (MoSourceState.loading, 0.0, false),
      // 别的版本有文件、或者在下。
      _ when files != null => (MoSourceState.otherHave, 0.0, false),
      _ when cell?.state == MoEpState.loading => (MoSourceState.otherLoading, 0.0, false),
      _ => (cell?.seen ?? 0) > 0 ? (MoSourceState.gone, cell!.seen, false) : (MoSourceState.open, 0.0, false),
    };
    return MoSourceTile(
        key: key,
        label: label,
        state: state,
        number: n,
        release: e,
        own: own,
        cell: cell,
        fill: fill,
        live: isLive,
        file: files?.mine ?? files?.other);
  }

  MoSourceTile batch(MoVersionEpisode e, MoVersionRow row) {
    final a = e.episode, b = e.episodeEnd;
    ({double from, double to})? range;
    if (a != null && b != null && b >= a) {
      // 连着上一季数的，换成这一季的。
      final same = {for (var n = a; n <= b && n - a < MoEpNumbers.limit; n++) n};
      final x = no.resolve(a, same: same), y = no.resolve(b, same: same);
      range = x != null && y != null && y >= x ? (from: x, to: y) : (from: a, to: b);
    }
    final own = tasks.of(e);
    final inside = range == null ? const <MoEpisodeCell?>[] : [for (var n = range.from; n <= range.to && n - range.from < MoEpNumbers.limit; n++) cellOf[n]];
    final picks = [for (final c in inside) c != null && c.state.hasFile ? owner.pick(c.files, row) : null];
    final full = inside.isNotEmpty && picks.every((p) => p != null);
    final (state, fill, isLive) = full && picks.every((p) => p!.mine != null || p.other == null)
        ? (MoSourceState.have, inside.fold(0.0, (s, c) => s + c!.seen) / inside.length, false)
        : switch (own?.status) {
            MoQbitStatus.error => (MoSourceState.error, 0.0, false),
            MoQbitStatus.downloading || MoQbitStatus.queued || MoQbitStatus.paused => (MoSourceState.loading, own!.progress, live(own)),
            null when added.contains(e.row.infoHash) => (MoSourceState.loading, 0.0, false),
            // 每一集都有了（有的是别的版本的）：别的版本已有；有的还在下：别的版本在下。
            _ when full => (MoSourceState.otherHave, 0.0, false),
            _ when inside.isNotEmpty && inside.every((c) => c != null && (c.state.hasFile || c.state == MoEpState.loading)) =>
              (MoSourceState.otherLoading, 0.0, false),
            _ => (MoSourceState.open, 0.0, false),
          };
    // 写着 12 集、章节已经列到 13 的，列到的才算全部。
    final whole = total > 0 ? (total > no.last ? total.toDouble() : no.last) : (board.completion.finished ?? false ? no.last : 0.0);
    final all = range == null || (range.from <= 1 && whole > 0 && range.to >= whole);
    return MoSourceTile(
      key: 'batch:${e.row.infoHash}',
      label: all ? MoVersionMiscText.batch : '${MoVersionMiscText.batch} ${moFormatEpisodeNumber(range.from)}–${moFormatEpisodeNumber(range.to)}',
      state: state,
      range: range,
      batch: true,
      release: e,
      own: own,
      fill: fill,
      live: isLive,
    );
  }

  List<MoSourceTile> batchesOf(Iterable<MoVersionRow> rows) => [for (final r in rows) for (final e in r.episodes) batch(e, r)]..sort((a, b) {
      final x = a.range?.from ?? 0, y = b.range?.from ?? 0;
      if (x != y) return x.compareTo(y);
      return (b.release!.row.published ?? DateTime(0)).compareTo(a.release!.row.published ?? DateTime(0));
    });

  String spec(MoVersionRow r) => '${r.resolution ?? ''}|${r.sig.key}';
  final singles = [for (final r in group.rows) if (!r.batch) r];
  final specs = {for (final r in singles) spec(r)};
  return [
    for (final r in singles)
      () {
        final by = <double, MoVersionEpisode>{};
        final odd = <MoVersionEpisode>[];
        for (final e in r.episodes) {
          final n = e.episode;
          final at = n == null ? null : no.resolve(n, same: said);
          if (at == null || by.containsKey(at)) {
            odd.add(e);
          } else {
            by[at] = e;
          }
        }
        final top = by.keys.fold(latest, (a, b) => b > a ? b : a);
        return MoSourceRow(
          version: r,
          oldest: by.keys.fold<double?>(null, (a, b) => a == null || b < a ? b : a),
          tiles: [
            for (final n in numbers)
              if (n <= top) single('ep:${moFormatEpisodeNumber(n)}', n, moFormatEpisodeNumber(n), by[n], r),
            // 对不上这一季哪一集的（12.5、认错的号）：不丢掉，照标题里的号跟在后面。
            for (final e in odd.reversed)
              single('odd:${e.row.infoHash}', null, e.episode == null ? '?' : moFormatEpisodeNumber(e.episode!), e, r),
          ],
          batches: batchesOf(group.rows.where((b) => b.batch && spec(b) == spec(r))),
        );
      }(),
    for (final b in group.rows)
      if (b.batch && !specs.contains(spec(b))) MoSourceRow(version: b, tiles: const [], batches: batchesOf([b])),
  ];
}

// ==================================================================== 写法

abstract final class MoSourceText {
  static const open = '可下';
  static String missing(String group, String n) => '$group还没有第 $n 集';
  // 只取到一部分发布的组：没法说「还没有」。
  static String notFound(String group, String n) => '$group没找到第 $n 集';
  static const inLibrary = '媒体库已有';
  static const inQbit = '下载里已有';
  static String range(String a, String b) => '第 $a–$b 集';
  static String download(int n) => '下载 $n 集';
  static String picked(int n, String size) => size.isEmpty ? '已选 $n 集' : '已选 $n 集 · $size';
}

/// 「晨星字幕组 1080p」：一条标题是哪个组的什么规格；都认不出来时是空串。
String moSourceOf(String title) {
  final r = moReleaseOfTitle(title);
  final group = moGroupNameOf(r.groups);
  return [if (group != null) group, if (r.resolution != null) r.resolution!].join(' ');
}

/// 一块写作「第 5 集」「第 1–6 集」「合集」。
String moSourceEpisode(MoSourceTile t) {
  final r = t.range;
  if (r != null) return MoSourceText.range(moFormatEpisodeNumber(r.from), moFormatEpisodeNumber(r.to));
  return t.batch ? MoVersionMiscText.batch : MoEpText.episode(t.label);
}

String _taskText(MoQbitTorrent t) {
  final percent = (t.progress * 100).floor();
  return switch (t.status) {
    MoQbitStatus.error => MoEpText.error,
    MoQbitStatus.queued => MoEpText.queued,
    MoQbitStatus.paused => MoEpText.paused(percent),
    _ => MoEpText.loading(percent),
  };
}

/// 停在一块上那一句，读屏也读它。[partial]：这个组只取到一部分发布。
String moSourceHint(MoSourceTile t, {required String group, bool partial = false}) {
  if (t.state == MoSourceState.none) return partial ? MoSourceText.notFound(group, t.label) : MoSourceText.missing(group, t.label);
  final cell = t.cell;
  final state = switch (t.state) {
    MoSourceState.have => cell == null ? '' : MoEpText.stateOf(cell),
    // 和以前一样写这一集的样子（有文件的写看到哪，在下的写进度）。
    MoSourceState.otherHave => cell == null ? '' : MoEpText.stateOf(cell),
    MoSourceState.otherLoading => cell == null ? '' : MoEpText.loadOf(cell),
    MoSourceState.gone => MoEpText.gone,
    MoSourceState.loading => cell != null && cell.state == MoEpState.loading
        ? MoEpText.loadOf(cell)
        : (t.own == null ? MoEpText.queued : _taskText(t.own!)),
    MoSourceState.error => MoEpText.error,
    _ => MoSourceText.open,
  };
  final title = cell?.title ?? '';
  final head = t.batch && t.range != null ? '${MoVersionMiscText.batch} ${moSourceEpisode(t)}' : moSourceEpisode(t);
  return title.isEmpty ? [head, if (state.isNotEmpty) state].join(' ') : ['$head $title', if (state.isNotEmpty) state].join(' · ');
}

/// 选中那一条的灰字后面加的：「媒体库已有 · 晨星字幕组 1080p」「下载中 45%」「下载里已有 · …」；可下的不加。
String? moSourceNote(MoSourceTile t) {
  String by(String head, String title) {
    final who = moSourceOf(title);
    return who.isEmpty ? head : '$head · $who';
  }

  final own = t.own;
  switch (t.state) {
    case MoSourceState.have:
      final file = t.file ?? t.cell?.files.firstOrNull;
      return file == null ? MoSourceText.inLibrary : by(MoSourceText.inLibrary, file.name);
    case MoSourceState.otherHave:
      final file = t.file;
      return file == null ? MoSourceText.inLibrary : by(MoSourceText.inLibrary, file.name);
    case MoSourceState.otherLoading:
      final other = t.cell?.task;
      return other == null ? MoSourceText.inQbit : by(MoSourceText.inQbit, other.name);
    case MoSourceState.error:
      return MoEpText.error;
    case MoSourceState.loading:
      if (own != null && own.status != MoQbitStatus.filesGone && own.status != MoQbitStatus.seeding && own.status != MoQbitStatus.completed) {
        return _taskText(own);
      }
      final other = t.cell?.task;
      return other == null ? MoEpText.queued : by(MoSourceText.inQbit, other.name);
    case MoSourceState.gone || MoSourceState.open:
      return own == null || own.status == MoQbitStatus.filesGone ? null : MoSourceText.inQbit;
    case MoSourceState.none:
      return null;
  }
}
