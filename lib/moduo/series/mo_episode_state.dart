import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart' show moEpisodeWordFix;
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';

// 一部番画哪几集、每一集是什么状态、下到百分之几。番剧页的「剧集」「章节」「片源」和下载页都从这里取，
// 几处写的一定对得上。纯函数，不读库、不联网。

/// 一集的状态。从上往下取第一个对得上的；「有文件」是哪个来源里有都算。
enum MoEpState {
  /// 有文件，看完了。
  watched,

  /// 有文件，看了一部分。
  partial,

  /// 有文件，没看过。
  unwatched,

  /// 没下完，下载器报错。
  error,

  /// 在下载、在排队、暂停着。
  loading,

  /// 看过，哪里都没有文件。
  gone,

  /// 还没放送；或者放送了，订的几个组都还没发。完结以后没有这一种。
  pending,

  /// 别的都不是。
  missing;

  bool get hasFile => this == watched || this == partial || this == unwatched;
}

/// [MoEpState.loading] 里细分的几种。
enum MoEpLoad { downloading, queued, paused }

/// 一集看到哪儿。
@immutable
class MoEpProgress {
  const MoEpProgress({required this.positionMs, required this.durationMs, this.completed = false});
  final int positionMs;
  final int durationMs;
  final bool completed;

  double get fraction => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);
}

/// 一集。
@immutable
class MoEpisodeCell {
  const MoEpisodeCell({
    required this.number,
    required this.state,
    this.special = false,
    this.chapterId,
    this.title = '',
    this.airdate,
    this.aired = true,
    this.load,
    this.loaded = 0,
    this.seen = 0,
    this.progress,
    this.watched = false,
    this.isNew = false,
    this.live = false,
    this.files = const [],
    this.task,
  });

  /// 这一季的第几集；SP 是它自己的编号。
  final double number;

  /// SP，排在正片后面，不算进百分比。
  final bool special;

  /// 对上的 Bangumi 章节；章节里没有的集是 null。
  final int? chapterId;
  final String title;
  final DateTime? airdate;

  /// 放送了没有（放送日期当天 0 点起算；没有日期的看它自己和后面的集有没有人发过、有没有文件）。
  final bool aired;
  final MoEpState state;

  /// [state] 是 [MoEpState.loading] 时是哪一种。
  final MoEpLoad? load;

  /// 下到百分之几（0～1）。
  final double loaded;

  /// 看到百分之几（0～1）；看完是 1。
  final double seen;
  final MoEpProgress? progress;

  /// 标了看过。
  final bool watched;

  /// 在看的番里，集号大于「看到」、有文件、还没看的。
  final bool isNew;

  /// 真的在下（有速度）：方块上的微光只给它。
  final bool live;

  /// 这一集的文件，哪个来源的都在里面。
  final List<MoSubjectFile> files;

  /// 下载中、出错时是哪个任务。
  final MoQbitTorrent? task;

  /// 方块上写的：「3」「12.5」「SP1」。
  String get label => special ? 'SP${moFormatEpisodeNumber(number)}' : moFormatEpisodeNumber(number);

  /// 选中、按键用的键；正片和 SP 可以同号。
  String get key => '${special ? 'sp' : 'ep'}:${moFormatEpisodeNumber(number)}';
}

/// 状态的写法。
abstract final class MoEpText {
  static const watched = '已看完';
  static const isNew = '新';
  static const missing = '没有文件';
  static const gone = '看完，没有文件';
  static const error = '下载出错';
  static const pending = '待更新';
  static const queued = '排队中';
  static String position(int ms) => '看到 ${clock(ms)}';
  static String loading(int percent) => '下载中 $percent%';
  static String paused(int percent) => '已暂停 $percent%';
  static String airs(DateTime d, {DateTime? now}) =>
      '${now != null && now.year != d.year ? '${d.year} 年 ' : ''}${d.month} 月 ${d.day} 日放送';
  static String episode(String label) => label.startsWith('SP') ? label : '第 $label 集';

  static String clock(int ms) {
    final s = ms ~/ 1000;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
  }

  /// 选中那一集右边、「章节」里写的状态；没什么可写的（有文件、没看过、也不新）是空串。
  static String stateOf(MoEpisodeCell c) => switch (c.state) {
        MoEpState.watched || MoEpState.gone => watched,
        MoEpState.partial => position(c.progress?.positionMs ?? 0),
        MoEpState.unwatched => c.isNew ? isNew : '',
        MoEpState.error => error,
        MoEpState.loading => loadOf(c),
        MoEpState.pending => pending,
        MoEpState.missing => missing,
      };

  static String loadOf(MoEpisodeCell c) {
    final pct = (c.loaded * 100).floor();
    return switch (c.load) {
      MoEpLoad.queued => queued,
      MoEpLoad.paused => paused(pct),
      _ => loading(pct),
    };
  }

  /// 停在一块上那一句，读屏也读它：「第 3 集 迟到十年的回信 · 看到 12:30」「第 7 集 下载中 45%」。
  static String hint(MoEpisodeCell c, {DateTime? now}) {
    final state = switch (c.state) {
      MoEpState.gone => gone,
      MoEpState.pending => !c.aired && c.airdate != null ? airs(c.airdate!, now: now) : pending,
      _ => stateOf(c),
    };
    return c.title.isEmpty
        ? [episode(c.label), if (state.isNotEmpty) state].join(' ')
        : ['${episode(c.label)} ${c.title}', if (state.isNotEmpty) state].join(' · ');
  }
}

// ==================================================================== 集号

/// 一部番的章节和集号：一集有两个号，这一季的第几集（`ep`），和连着上一季数的第几集（`sort`），对上哪个都算同一集。
class MoEpNumbers {
  MoEpNumbers(List<MoBgmEpisode>? chapters)
      : mains = [for (final e in chapters ?? const <MoBgmEpisode>[]) if (e.isMain) e]
          ..sort((a, b) => numberOf(a).compareTo(numberOf(b))),
        specials = [for (final e in chapters ?? const <MoBgmEpisode>[]) if (e.type == 1) e]..sort((a, b) => a.sort.compareTo(b.sort)) {
    for (final e in mains) {
      final n = numberOf(e);
      _byEp.putIfAbsent(n, () => e);
      _bySort.putIfAbsent(e.sort, () => e);
      if (n > last) last = n;
      if (e.sort > lastSort) lastSort = e.sort;
    }
  }

  /// 最多比章节多几集。再往外的多半是认错了：方块不画，自动下载也在这里停。
  static const int beyond = 3;

  /// 没有章节时最多画到第几集（认错的号不会拉出几千块来）。
  static const int limit = 3000;

  final List<MoBgmEpisode> mains;
  final List<MoBgmEpisode> specials;
  final Map<double, MoBgmEpisode> _byEp = {};
  final Map<double, MoBgmEpisode> _bySort = {};

  /// 章节里最后一集的两个号；没有章节时是 0。
  double last = 0;
  double lastSort = 0;

  bool get isEmpty => mains.isEmpty;

  static double numberOf(MoBgmEpisode e) => e.ep ?? e.sort;

  MoBgmEpisode? chapterOf(double number) => _byEp[number];

  /// 文件、任务、发布上写的集号 [n] 是这一季的第几集；对不上、也不在章节后面几集里时 null。
  ///
  /// [same]：同一个组发过的集号。第二季的 [n] 按连着数的号对上了第 1 集、但这个组已经发过「1」时，[n] 就是这一季
  /// 自己的第 [n] 集。
  double? resolve(double n, {Set<double> same = const {}}) {
    if (n != n.roundToDouble() && _byEp[n] == null && _bySort[n] == null) return null;
    if (isEmpty) return n >= 1 && n <= limit ? n : null;
    if (_byEp.containsKey(n)) return n;
    final bySort = _bySort[n];
    if (bySort != null) {
      final ep = numberOf(bySort);
      if (!(same.contains(ep) && n > last && n <= last + beyond)) return ep;
      return n;
    }
    if (n > last && n <= last + beyond) return n;
    if (n > lastSort && n <= lastSort + beyond) return last + (n - lastSort);
    return null;
  }
}

/// 合集带着哪几集：「01-12」「[01-04 合集]」。认不出范围时 null。
({double from, double to})? moBatchRange(MoReleaseName r, String title) {
  final a = r.episode, b = r.episodeEnd;
  if (a != null && b != null) return b > a ? (from: a, to: b) : null;
  if (!r.isBatch) return null;
  // 解析器只标了合集、没给集数时，从标题里补。
  final m = _rangeRe.firstMatch(title);
  if (m == null) return null;
  final x = double.parse(m.group(1)!), y = double.parse(m.group(2)!);
  // 「[2024-2025]」是年份。
  if (x >= 1900 && y <= 2100) return null;
  return y > x ? (from: x, to: y) : null;
}

final _rangeRe = RegExp(r'[\[【\s](\d{1,4})\s*[-~～]\s*(\d{1,4})(?=[\s\]】]|合集|Fin|END)');

/// 一个下载任务带着哪几集。合集的集号范围认不出来时是空的；单集看加任务时写的标签。
List<double> moEpisodesOfTask(MoQbitTorrent t) {
  final r = moReleaseOfTitle(t.name);
  if (r.isBatch) {
    final range = moBatchRange(r, t.name);
    if (range == null || range.to - range.from > MoEpNumbers.limit) return const [];
    return [for (var n = range.from; n <= range.to; n++) n];
  }
  final ep = t.episode;
  return ep == null ? const [] : [ep];
}

/// 订的一个组发过哪几集（最近一次取到的算）。
@immutable
class MoReleasedEpisodes {
  const MoReleasedEpisodes(this.first);

  /// 标题里的集号 → 最早哪天发的（没写时间的是 null）。
  final Map<double, DateTime?> first;
}

// ==================================================================== 完结

/// 一部番放完了没有，两个结果一起算：资料行写什么，和方块、键按不按完结画（给字幕组再留一段时间）。
@immutable
class MoCompletion {
  const MoCompletion({this.finished, this.ended = false});

  /// 写「已完结」还是「连载中」；不知道、或者还没开播时 null，不写。
  final bool? finished;

  /// 方块和键按完结画：「待更新」变成「没有文件」，「订阅」换成「找片源」。
  final bool ended;

  /// 总集数填了、章节也列够：最后一集放送满这么多天，字幕组该发完了。
  static const int graceDays = 14;

  /// 总集数没填，或者章节没列够：章节可能只占了 12 集的位，多等一阵。
  static const int unknownTotalDays = 30;

  /// 按开播日期估时，没填总集数的当它 12 集，另外再加两周。
  static const int assumedEpisodes = 12;
  static const int estimateExtraDays = 14;
}

/// 判断完结要的几样：本篇章节有几集、有日期的最晚一集是哪天、最后那一集自己有没有日期。媒体库按库里的章节一次算出来。
typedef MoChapterEnds = ({int count, DateTime? lastDated, bool lastHasDate});

MoChapterEnds moChapterEnds(List<MoBgmEpisode> chapters) {
  MoBgmEpisode? last;
  DateTime? dated;
  var count = 0;
  for (final e in chapters) {
    if (!e.isMain) continue;
    count++;
    if (last == null || MoEpNumbers.numberOf(e) >= MoEpNumbers.numberOf(last)) last = e;
    final d = DateTime.tryParse(e.airdate);
    if (d != null && (dated == null || d.isAfter(dated))) dated = d;
  }
  return (count: count, lastDated: dated, lastHasDate: last != null && DateTime.tryParse(last.airdate) != null);
}

/// [chapters] 为 null 是还没取到，不算。[total] 是条目上写的总集数，没写时 0；[start] 是开播日期。
/// [lastReleased]：最后一集最早有人发它的那天；[beyondReleased]：章节后面又有人发了新的一集时，最早是哪天，这时章节和
/// 总集数都不作准。
MoCompletion moCompletionOf({
  required int total,
  required List<MoBgmEpisode>? chapters,
  required DateTime now,
  DateTime? start,
  DateTime? lastReleased,
  DateTime? beyondReleased,
}) =>
    chapters == null
        ? const MoCompletion()
        : moCompletionFrom(
            total: total, ends: moChapterEnds(chapters), start: start, now: now, lastReleased: lastReleased, beyondReleased: beyondReleased);

/// 同 [moCompletionOf]，章节只给算好的几样。
///
/// 1. 总集数填了、章节列够、最后一集有日期：当天就写已完结，满 14 天方块按完结画。
/// 2. 总集数没填，或者章节没列够（老番常常少列一两集）：有日期的最晚一集满 30 天，两样都算。
/// 3. 最后一集没有日期：有日期的最晚一集，或者最早有人发最后一集的那天，也等 30 天。都没有的（剧场版和 OVA 大多这样）按
///    开播日期估：一集的，开播那天就是它的日期；多集的，过了「集数 × 一周 ＋ 两周」两样都算。
/// 4. 开播日期也没有：不知道。
MoCompletion moCompletionFrom({
  required int total,
  required MoChapterEnds ends,
  required DateTime now,
  DateTime? start,
  DateTime? lastReleased,
  DateTime? beyondReleased,
}) {
  MoCompletion after(DateTime day, {required bool known}) {
    final days = moDaysSince(day, now);
    return known
        ? MoCompletion(finished: days >= 0, ended: days >= MoCompletion.graceDays)
        : MoCompletion(finished: days >= MoCompletion.unknownTotalDays, ended: days >= MoCompletion.unknownTotalDays);
  }

  if (beyondReleased != null) return after(beyondReleased, known: false);
  final listed = total > 0 && ends.count >= total;
  final dated = ends.lastDated;
  if (start != null && moDaysSince(start, now) < 0 && (dated == null || moDaysSince(dated, now) < 0)) return const MoCompletion();
  if (dated != null) return after(dated, known: listed && ends.lastHasDate);
  if (lastReleased != null) return after(lastReleased, known: false);
  if (start == null) return const MoCompletion();
  if (total == 1 || (total == 0 && ends.count == 1)) return after(start, known: listed);
  final done = moDaysSince(start, now) > (total > 0 ? total : MoCompletion.assumedEpisodes) * 7 + MoCompletion.estimateExtraDays;
  return MoCompletion(finished: done, ended: done);
}

/// 从 [day] 那天到 [now] 那天过了几天；当天是 0，还没到是负数。
int moDaysSince(DateTime day, DateTime now) =>
    DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;

// ==================================================================== 画哪几集

/// 一部番的方块。
@immutable
class MoEpisodeBoard {
  const MoEpisodeBoard({this.cells = const [], this.completion = const MoCompletion(), this.hasChapters = false, this.numbers});

  static const empty = MoEpisodeBoard();

  /// 正片按集号从小到大，SP 在后面。
  final List<MoEpisodeCell> cells;
  final MoCompletion completion;

  /// 条目有没有章节。
  final bool hasChapters;

  /// 这部番的集号（别处拿标题里的号来对）。
  final MoEpNumbers? numbers;

  List<MoEpisodeCell> get mains => [for (final c in cells) if (!c.special) c];

  /// 放送了的正片（下载页只画这些）。
  List<MoEpisodeCell> get aired => [for (final c in cells) if (!c.special && c.aired) c];

  MoEpisodeCell? of(String key) {
    for (final c in cells) {
      if (c.key == key) return c;
    }
    return null;
  }
}

/// 画的集 = 章节里的 ＋ 有文件的 ＋ 正在下的 ＋ 订的组发过的，按集号合起来。
///
/// - [total]、[start]：条目上写的总集数和开播日期，只用来判断完结；
/// - [files]：认成这部番的文件；[tasks]：下载器里这部番的任务；
/// - [released]：订的几个组各发过哪几集；没订阅、或者还没取到过时 null（放送了就是「没有文件」）；
/// - [watchedIds]：标了看过的章节；[epStatus]：「看到」第几集，章节里没有的集按它算；
/// - [doing]：状态是在看（「新」只给在看的番）；
/// - [progressOf]：看到哪儿；[live]：这个任务是不是真的在下；[arriving]：刚下完、正在入库，这时还写下载中，不闪一下「没有文件」。
MoEpisodeBoard moEpisodeBoard({
  required List<MoBgmEpisode>? chapters,
  required DateTime now,
  int total = 0,
  DateTime? start,
  List<MoSubjectFile> files = const [],
  List<MoQbitTorrent> tasks = const [],
  List<MoReleasedEpisodes>? released,
  Set<int> watchedIds = const {},
  int epStatus = 0,
  bool doing = false,
  MoEpProgress? Function(int? chapterId, List<MoSubjectFile> files)? progressOf,
  bool Function(MoQbitTorrent t)? live,
  bool Function(MoQbitTorrent t)? arriving,
}) =>
    MoEpisodeBoards().build(
      chapters: chapters,
      now: now,
      total: total,
      start: start,
      files: files,
      tasks: tasks,
      released: released,
      watchedIds: watchedIds,
      epStatus: epStatus,
      doing: doing,
      progressOf: progressOf,
      live: live,
      arriving: arriving,
    );

/// 同一部番一遍遍算（下载的进度一秒变一次）：章节、文件、记录没变时留着算好的，只重算有任务的那几集。1150 集的番算一遍要
/// 三十几毫秒，大半是没变的。一部番一个。
class MoEpisodeBoards {
  List<Object?>? _key;
  late _Base _base;

  /// 没有任务时的样子，和它是按「放送到第几集」算的。
  List<MoEpisodeCell>? _plain;
  double _plainKnown = -1;
  MoEpisodeBoard? _idle;

  /// 上一次的结果和当时的任务：任务也没变就原样还回去。
  List<Object>? _tasksKey;
  MoEpisodeBoard? _last;

  /// 参数同 [moEpisodeBoard]。[progressKey] 是 [progressOf] 用到的东西，它们变了才重算。
  ///
  /// 除了任务，别的都按「是不是同一个对象」看变没变：[chapters]、[files]、[watchedIds]、[released] 里的每一项和 [progressKey]
  /// 里的东西有变化时都要换一个新的，在原来那个里加减，画面会停在旧的样子。
  MoEpisodeBoard build({
    required List<MoBgmEpisode>? chapters,
    required DateTime now,
    int total = 0,
    DateTime? start,
    List<MoSubjectFile> files = const [],
    List<MoQbitTorrent> tasks = const [],
    List<MoReleasedEpisodes>? released,
    Set<int> watchedIds = const {},
    int epStatus = 0,
    bool doing = false,
    MoEpProgress? Function(int? chapterId, List<MoSubjectFile> files)? progressOf,
    List<Object?> progressKey = const [],
    bool Function(MoQbitTorrent t)? live,
    bool Function(MoQbitTorrent t)? arriving,
  }) {
    final key = [
      chapters, files, watchedIds, ...progressKey, ...?released, //
      released?.length, total, start, epStatus, doing, now.year, now.month, now.day,
    ];
    final had = _key;
    var same = had != null && had.length == key.length;
    for (var i = 0; same && i < key.length; i++) {
      final a = had![i], b = key[i];
      same = identical(a, b) || ((a is num || a is bool || a is DateTime) && a == b);
    }
    if (!same) {
      _key = key;
      _base = _Base(
          chapters: chapters,
          now: now,
          total: total,
          start: start,
          files: files,
          released: released,
          watchedIds: watchedIds,
          epStatus: epStatus,
          doing: doing,
          progressOf: progressOf);
      _plain = null;
      _last = null;
    }
    final b = _base;
    final tasksKey = <Object>[
      for (final t in tasks)
        (t.hash, t.name, t.episode, t.status, t.progress, t.everCompleted, live?.call(t) ?? t.dlspeed > 0, arriving?.call(t) ?? false),
    ];
    if (_last != null && listEquals(tasksKey, _tasksKey)) return _last!;
    _tasksKey = tasksKey;

    // 任务。
    final tasksOf = <double, List<MoQbitTorrent>>{};
    for (final t in tasks) {
      final eps = _episodesOf(t);
      final same = eps.length > 1 ? eps.toSet() : const <double>{};
      for (final n in eps) {
        final at = b.numbers.resolve(n, same: same);
        if (at != null) (tasksOf[at] ??= []).add(t);
      }
    }
    final known = _top([b.known, for (final e in tasksOf.entries) if (e.value.any((t) => !t.everCompleted)) e.key]);
    if (_plain == null || known != _plainKnown) {
      _plain = b.cells(known);
      _plainKnown = known;
      _idle = null;
    }
    MoEpisodeBoard board(List<MoEpisodeCell> cells) =>
        MoEpisodeBoard(cells: cells, completion: b.completion, hasChapters: !b.numbers.isEmpty, numbers: b.numbers);
    if (tasksOf.isEmpty) return _last = _idle ??= board(_plain!);
    return _last = board([
      for (final c in _plain!)
        if (!c.special && tasksOf[c.number] != null)
          b.cell(c.number, chapter: b.byId[c.chapterId], tasks: tasksOf[c.number]!, known: known, live: live, arriving: arriving)
        else
          c,
    ]);
  }

  /// 一个任务带着哪几集：要拆标题，名字没变就不再拆。
  final Map<String, (String, double?, List<double>)> _eps = {};
  List<double> _episodesOf(MoQbitTorrent t) {
    final had = _eps[t.hash];
    if (had != null && had.$1 == t.name && had.$2 == t.episode) return had.$3;
    final eps = moEpisodesOfTask(t);
    _eps[t.hash] = (t.name, t.episode, eps);
    return eps;
  }
}

double _top(Iterable<double> keys) => keys.fold(0.0, (a, b) => b > a ? b : a);

/// 和任务无关的那一半。
class _Base {
  _Base({
    required this.chapters,
    required this.now,
    required this.total,
    required this.start,
    required List<MoSubjectFile> files,
    required this.released,
    required this.watchedIds,
    required this.epStatus,
    required this.doing,
    required this.progressOf,
  }) : numbers = MoEpNumbers(chapters) {
    _placeFiles(files);
    for (final r in released ?? const <MoReleasedEpisodes>[]) {
      final same = r.first.keys.toSet();
      for (final MapEntry(key: n, value: at) in r.first.entries) {
        final ep = numbers.resolve(n, same: same);
        if (ep == null) continue;
        final old = out[ep];
        if (!out.containsKey(ep) || (at != null && (old == null || at.isBefore(old)))) out[ep] = at;
      }
    }
    lastOut = _top(out.keys);
    known = _top([_top(filesOf.keys), lastOut]);
    completion = moCompletionOf(
      total: total,
      chapters: chapters,
      now: now,
      start: start,
      lastReleased: out[numbers.last],
      beyondReleased: numbers.isEmpty || lastOut <= numbers.last ? null : out[lastOut],
    );
  }

  final List<MoBgmEpisode>? chapters;
  final DateTime now;
  final int total;
  final DateTime? start;
  final List<MoReleasedEpisodes>? released;
  final Set<int> watchedIds;
  final int epStatus;
  final bool doing;
  final MoEpProgress? Function(int? chapterId, List<MoSubjectFile> files)? progressOf;
  final MoEpNumbers numbers;
  late final Map<int, MoBgmEpisode> byId = {for (final e in numbers.mains) e.id: e};

  final filesOf = <double, List<MoSubjectFile>>{};
  final specialFiles = <int, List<MoSubjectFile>>{};

  /// 订的组发过的：第几集 → 最早哪天。
  final out = <double, DateTime?>{};
  late final double lastOut;

  /// 这一集自己、或者后面的集有文件、有人发过，就算放送了（在下载的另外算）。
  late final double known;
  late final MoCompletion completion;

  // 文件：对上章节的按章节，章节里没有的按文件名里的号。
  void _placeFiles(List<MoSubjectFile> files) {
    final specialIds = {for (final e in numbers.specials) e.id};
    final loose = <MoSubjectFile>[];
    for (final f in files) {
      final id = f.episodeId;
      if (byId[id] case final e?) {
        (filesOf[MoEpNumbers.numberOf(e)] ??= []).add(f);
      } else if (id != null && specialIds.contains(id)) {
        (specialFiles[id] ??= []).add(f);
      } else if (f.looseNumber case final n?) {
        final at = numbers.resolve(n);
        // 对得上章节的号、却没有对上章节的，识别时就没敢认，留给「其他文件」。
        if (at != null && (numbers.isEmpty || at > numbers.last)) (filesOf[at] ??= []).add(f);
      } else if (numbers.isEmpty) {
        loose.add(f);
      }
    }
    // 没有章节、文件名里也都没有集号：按文件名排，一个文件一集。
    if (filesOf.isEmpty && loose.isNotEmpty) {
      loose.sort((a, b) => a.name.compareTo(b.name));
      for (final (i, f) in loose.indexed) {
        filesOf[i + 1.0] = [f];
      }
    }
  }

  MoEpisodeCell cell(
    double n, {
    required double known,
    MoBgmEpisode? chapter,
    bool special = false,
    List<MoQbitTorrent> tasks = const [],
    bool Function(MoQbitTorrent t)? live,
    bool Function(MoQbitTorrent t)? arriving,
  }) {
    final id = chapter?.id;
    final mine = special ? (specialFiles[id] ?? const <MoSubjectFile>[]) : (filesOf[n] ?? const <MoSubjectFile>[]);
    final airdate = chapter == null ? null : DateTime.tryParse(chapter.airdate);
    final p = progressOf?.call(id, mine);
    // 章节里没有的集，追番记录标不了：看「看到」第几集，和这个文件看没看完。
    final watched = id != null ? watchedIds.contains(id) : (n <= epStatus || (p?.completed ?? false));
    final partly = p != null && !p.completed && p.positionMs > 0;
    final seen = watched ? 1.0 : (partly ? p.fraction : 0.0);
    // 整部放完了的，没有日期的集也放送了。
    final aired = special || chapter == null || n <= known || (airdate == null ? completion.finished ?? false : moDaysSince(airdate, now) >= 0);

    // 下完过、正在校验或者移动文件的，库里可能一时没有。
    final busy = tasks.any((t) => t.everCompleted && t.status == MoQbitStatus.checking);
    MoEpState state;
    MoQbitTorrent? task;
    MoEpLoad? load;
    if (mine.isNotEmpty || busy) {
      state = watched
          ? MoEpState.watched
          : partly
              ? MoEpState.partial
              : MoEpState.unwatched;
    } else {
      // 下完以后文件没了又重新下的，状态是下载中、排队、暂停，也算。
      bool opened(MoQbitTorrent t) => switch (t.status) {
            MoQbitStatus.downloading || MoQbitStatus.queued || MoQbitStatus.paused || MoQbitStatus.error => true,
            MoQbitStatus.checking => !t.everCompleted,
            MoQbitStatus.seeding || MoQbitStatus.completed => arriving?.call(t) ?? false,
            MoQbitStatus.filesGone => false,
          };
      final open = [for (final t in tasks) if (opened(t)) t];
      final running = [for (final t in open) if (t.status != MoQbitStatus.error) t];
      if (running.isNotEmpty) {
        // 同一集有几个任务：先写在下的，再看下得最多的。出错以后又从别的组下的，写在下的那个。
        running.sort((a, b) {
          final r = _loadRank(a).compareTo(_loadRank(b));
          return r != 0 ? r : b.progress.compareTo(a.progress);
        });
        task = running.first;
        state = MoEpState.loading;
        load = _loadOf(task);
      } else if (open.isNotEmpty) {
        task = open.first;
        state = MoEpState.error;
      } else if (watched) {
        state = MoEpState.gone;
      } else if (!completion.ended && !numbers.isEmpty && !special && (!aired || (released != null && n > lastOut))) {
        state = MoEpState.pending;
      } else {
        state = MoEpState.missing;
      }
    }
    final number = special ? (chapter!.ep != null && chapter.ep! > 0 ? chapter.ep! : chapter.sort) : n;
    // 还没有集名的章节常常只写「第3话」，和集数重了，当它没有集名。
    final title = moEpisodeWordFix(chapter?.displayName ?? '');
    return MoEpisodeCell(
      number: number,
      special: special,
      chapterId: id,
      title: title == MoEpText.episode(moFormatEpisodeNumber(number)) ? '' : title,
      airdate: airdate,
      aired: aired,
      state: state,
      load: load,
      loaded: task?.progress.clamp(0.0, 1.0) ?? 0,
      seen: seen,
      progress: p,
      watched: watched,
      isNew: state == MoEpState.unwatched && doing && !special && n > epStatus,
      live: state == MoEpState.loading && task != null && (live?.call(task) ?? (task.status == MoQbitStatus.downloading && task.dlspeed > 0)),
      files: mine,
      task: task,
    );
  }

  /// 一个任务都没有时的样子；[known] 是放送到第几集了。
  List<MoEpisodeCell> cells(double known) => [
        if (numbers.isEmpty)
          for (var n = 1.0; n <= known; n++) cell(n, known: known)
        else ...[
          for (final e in numbers.mains) cell(MoEpNumbers.numberOf(e), chapter: e, known: known),
          for (var n = numbers.last.floorToDouble() + 1; n <= known; n++) cell(n, known: known),
        ],
        for (final e in numbers.specials)
          if (specialFiles.containsKey(e.id)) cell(e.sort, chapter: e, special: true, known: known),
      ];
}

int _loadRank(MoQbitTorrent t) => switch (t.status) {
      MoQbitStatus.downloading || MoQbitStatus.seeding || MoQbitStatus.completed => 0,
      MoQbitStatus.checking => 1,
      MoQbitStatus.queued => 2,
      _ => 3,
    };

MoEpLoad _loadOf(MoQbitTorrent t) => switch (t.status) {
      MoQbitStatus.queued => MoEpLoad.queued,
      MoQbitStatus.paused => MoEpLoad.paused,
      _ => MoEpLoad.downloading,
    };

// ==================================================================== 下到哪了

/// 下到百分之几：（有文件的 ＋ 看过没有文件的 ＋ 正在下的按各自的百分比）÷ 不是「待更新」的。往下取整，真的全有了才是 100；
/// SP 不算；一集可算的都没有时 null。
int? moEpPercent(Iterable<MoEpisodeCell> cells) {
  var n = 0, whole = 0;
  var sum = 0.0;
  for (final c in cells) {
    if (c.special || c.state == MoEpState.pending) continue;
    n++;
    if (c.state.hasFile || c.state == MoEpState.gone) {
      whole++;
      sum += 1;
    } else if (c.state == MoEpState.loading) {
      sum += c.loaded;
    }
  }
  if (n == 0) return null;
  if (whole == n) return 100;
  // 加一点点再取整：0.58 × 100 在浮点数里是 57.99。
  return (sum / n * 100 + 1e-9).floor().clamp(0, 99);
}

/// 停在百分比上的那一句：「已有 4 集，正在下第 7、8 集，没有第 5 集，第 6 集下载出错」。没有的那一段不写；一集可算的都没有、也没有
/// 待更新的时候是空串。
String moEpSummary(Iterable<MoEpisodeCell> cells) {
  final by = <MoEpState, List<double>>{};
  var have = 0, n = 0;
  for (final c in cells) {
    if (c.special) continue;
    if (c.state == MoEpState.pending && !c.aired) continue;
    n++;
    if (c.state.hasFile) {
      have++;
    } else {
      (by[c.state] ??= []).add(c.number);
    }
  }
  if (n == 0) return '';
  if (have == n) return '$n 集都有了';
  String? part(MoEpState s, String Function(String eps) text) => by[s] == null ? null : text(moEpRanges(by[s]!));
  return [
    if (have > 0) '已有 $have 集',
    if (by[MoEpState.gone] case final g?) '看过没有文件 ${g.length} 集',
    part(MoEpState.loading, (e) => '正在下$e'),
    part(MoEpState.missing, (e) => '没有$e'),
    part(MoEpState.error, (e) => '$e下载出错'),
    part(MoEpState.pending, (e) => '$e${MoEpText.pending}'),
  ].nonNulls.join('，');
}

/// 「第 5–9 集」「第 7、8 集」：连着三集以上的并起来；最多写 [max] 段，再多写「第 88、203、391、512、700 集等 7 集」。
/// [eps] 从小到大。
String moEpRanges(List<double> eps, {int max = 5}) {
  final parts = <String>[];
  for (var i = 0; i < eps.length;) {
    var j = i;
    while (j + 1 < eps.length && eps[j + 1] - eps[j] == 1) {
      j++;
    }
    if (j - i >= 2) {
      parts.add('${moFormatEpisodeNumber(eps[i])}–${moFormatEpisodeNumber(eps[j])}');
    } else {
      for (var k = i; k <= j; k++) {
        parts.add(moFormatEpisodeNumber(eps[k]));
      }
    }
    i = j + 1;
  }
  if (parts.length <= max) return '第 ${parts.join('、')} 集';
  return '第 ${parts.take(max).join('、')} 集等 ${eps.length} 集';
}
