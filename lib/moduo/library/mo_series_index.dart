import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';

/// 媒体库中栏的一部番。
@immutable
class MoSeriesEntry {
  const MoSeriesEntry({
    required this.subjectId,
    required this.name,
    this.originalName = '',
    this.aliases = const [],
    this.folderTitle = '',
    this.collection = MoCollection.none,
    this.epStatus = 0,
    this.fileEpisodes = const {},
    this.lastWatched,
    this.date,
    this.platform = '',
    this.eps = 0,
    this.firstSeen = 0,
    this.posterPath,
    this.chapters = (count: 0, lastDated: null, lastHasDate: false),
  });

  final int subjectId;

  /// 显示的名字：中文名，没有用原名，连资料都没取到用文件夹里认出来的名字。
  final String name;
  final String originalName;
  final List<String> aliases;
  final String folderTitle;
  final int collection;
  final int epStatus;

  /// 本机有文件的集号。
  final Set<double> fileEpisodes;
  final DateTime? lastWatched;

  /// 放送开始日期「2026-10-04」；不知道时 null。
  final String? date;
  final String platform;
  final int eps;

  /// 最近一次入库（毫秒，这部番文件里最晚的 `first_seen`）。
  final int firstSeen;
  final String? posterPath;

  /// 本机存着的章节：本篇有几集、最后一集哪天放送；没存时 0 和 null。
  final MoChapterEnds chapters;

  bool get hasFiles => fileEpisodes.isNotEmpty;

  /// 本机有的最大集号。
  double get maxFileEpisode => fileEpisodes.isEmpty ? 0 : fileEpisodes.reduce((a, b) => a > b ? a : b);

  DateTime? get startDate => date == null ? null : DateTime.tryParse(date!);

  /// 连载中：开播了，还没放完。本机存着章节的和番剧页写的「连载中」「已完结」是一个算法（[moCompletionFrom]）；没存的按开播
  /// 日期估，集数（不知道时按 12 集）再加两周。
  bool airingAt(DateTime now) {
    final start = startDate;
    if (start == null || start.isAfter(now)) return false;
    return moCompletionFrom(total: eps, ends: chapters, start: start, now: now).finished == false;
  }

  MoSeriesKind get kind => moSeriesKindOf(platform);
}

/// 筛选里的「类型」。
enum MoSeriesKind { tv, movie, ova, other }

MoSeriesKind moSeriesKindOf(String platform) {
  final p = platform.trim().toLowerCase();
  if (p == 'tv') return MoSeriesKind.tv;
  if (p == '剧场版' || p == 'movie' || p == '电影') return MoSeriesKind.movie;
  if (p == 'ova' || p == 'oad') return MoSeriesKind.ova;
  return MoSeriesKind.other;
}

/// 排法：按追番状态（默认）、按时间（最近观看加季度）。
enum MoSeriesGrouping { status, time }

/// 筛选：类型多选、只看本机有文件的、只看连载中的。
@immutable
class MoSeriesFilter {
  const MoSeriesFilter({this.kinds = const {MoSeriesKind.tv, MoSeriesKind.movie, MoSeriesKind.ova, MoSeriesKind.other}, this.onlyLocal = false, this.onlyAiring = false});

  final Set<MoSeriesKind> kinds;
  final bool onlyLocal;
  final bool onlyAiring;

  /// 是不是默认值（不是时筛选键保持按下的样子）。
  bool get isDefault => kinds.length == MoSeriesKind.values.length && !onlyLocal && !onlyAiring;

  bool accepts(MoSeriesEntry e, DateTime now) =>
      kinds.contains(e.kind) && (!onlyLocal || e.hasFiles) && (!onlyAiring || e.airingAt(now));

  MoSeriesFilter copyWith({Set<MoSeriesKind>? kinds, bool? onlyLocal, bool? onlyAiring}) =>
      MoSeriesFilter(kinds: kinds ?? this.kinds, onlyLocal: onlyLocal ?? this.onlyLocal, onlyAiring: onlyAiring ?? this.onlyAiring);

  @override
  bool operator ==(Object other) =>
      other is MoSeriesFilter && setEquals(other.kinds, kinds) && other.onlyLocal == onlyLocal && other.onlyAiring == onlyAiring;
  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(kinds), onlyLocal, onlyAiring);
}

/// 中栏的一组。
@immutable
class MoSeriesGroup {
  const MoSeriesGroup({required this.key, required this.label, required this.entries, this.defaultCollapsed = false});
  final String key;
  final String label;
  final List<MoSeriesEntry> entries;
  final bool defaultCollapsed;
}

/// 状态组的顺序和名字。
const List<(int, String)> moStatusGroups = [
  (MoCollection.doing, '在看'),
  (MoCollection.wish, '想看'),
  (MoCollection.done, '看过'),
  (MoCollection.onHold, '搁置'),
  (MoCollection.dropped, '抛弃'),
  (MoCollection.none, '没有标记'),
];

String moCollectionLabel(int c) => moStatusGroups.firstWhere((g) => g.$1 == c, orElse: () => moStatusGroups.last).$2;

/// 组里的排序：按最近看的时间，再按名字。原来「有新集的在前」（按「新 N」）已去掉：红点点开就消失，按它排的话
/// 点了的那一行会跳走。
int moCompareSeries(MoSeriesEntry a, MoSeriesEntry b) {
  final ta = a.lastWatched?.millisecondsSinceEpoch ?? 0, tb = b.lastWatched?.millisecondsSinceEpoch ?? 0;
  if (ta != tb) return tb - ta;
  return a.name.compareTo(b.name);
}

/// 季度的第一个月（1、4、7、10）。
DateTime moQuarterOf(DateTime d) => DateTime(d.year, ((d.month - 1) ~/ 3) * 3 + 1);

/// 「最近观看」：多少天里看过的、最多几部。
const int moRecentWatchedDays = 30;
const int moRecentWatchedMax = 5;

/// 「最近观看」那一组：[moRecentWatchedDays] 天里看过的，最近看的在上，最多 [moRecentWatchedMax] 部；一部都没有时 null。
MoSeriesGroup? _recentGroup(List<MoSeriesEntry> list, DateTime now, String key) {
  final recent = [
    for (final e in list)
      if (e.lastWatched case final t? when !t.isAfter(now) && now.difference(t).inDays < moRecentWatchedDays) e
  ]..sort((a, b) => b.lastWatched!.compareTo(a.lastWatched!));
  if (recent.isEmpty) return null;
  return MoSeriesGroup(key: key, label: '最近观看', entries: recent.take(moRecentWatchedMax).toList());
}

/// 分组：
/// - 按追番状态：第一组「最近观看」（和按时间的那一组一样），然后在看、想看、看过、搁置、
///   抛弃、没有标记；一部都没有的组不显示；「看过」「抛弃」默认收起；
/// - 按时间：第一组「最近观看」（30 天里看过的，最近看的在上，最多 5 部；这些番在自己的季度里照样列着），
///   然后最近四个季度各一组（新的在上），更早的合成「2025 年及更早」并默认收起；不知道放送日期的放在最后
///   「没有放送时间」一组，也默认收起。
List<MoSeriesGroup> moGroupSeries(Iterable<MoSeriesEntry> entries, {required MoSeriesGrouping grouping, required DateTime now, MoSeriesFilter filter = const MoSeriesFilter()}) {
  final list = [for (final e in entries) if (filter.accepts(e, now)) e];
  if (grouping == MoSeriesGrouping.status) {
    return [
      if (_recentGroup(list, now, 'status-recent') case final recent?) recent,
      for (final (c, label) in moStatusGroups)
        if (list.where((e) => e.collection == c).toList()..sort(moCompareSeries) case final members when members.isNotEmpty)
          MoSeriesGroup(key: 'status-$c', label: label, entries: members, defaultCollapsed: c == MoCollection.done || c == MoCollection.dropped),
    ];
  }
  final current = moQuarterOf(now);
  // 还没开播的（季度在现在以后）各有一组，排在最上面；然后是最近四个季度。
  final future = {
    for (final e in list)
      if (e.startDate case final d? when moQuarterOf(d).isAfter(current)) moQuarterOf(d)
  }.toList()
    ..sort((a, b) => b.compareTo(a));
  final recentQuarters = [for (var i = 0; i < 4; i++) DateTime(current.year, current.month - 3 * i)];
  final quarters = [...future, ...recentQuarters];
  final groups = <MoSeriesGroup>[];
  if (_recentGroup(list, now, 'time-recent') case final recent?) groups.add(recent);
  for (final q in quarters) {
    final members = [
      for (final e in list)
        if (e.startDate case final d? when moQuarterOf(d) == q) e
    ]..sort(moCompareSeries);
    if (members.isNotEmpty) groups.add(MoSeriesGroup(key: 'season-${q.year}-${q.month}', label: '${q.year} 年 ${q.month} 月', entries: members));
  }
  final oldest = recentQuarters.last;
  final rest = [
    for (final e in list)
      if (e.startDate case final d? when moQuarterOf(d).isBefore(oldest)) e
  ]..sort(moCompareSeries);
  if (rest.isNotEmpty) {
    final before = DateTime(oldest.year, oldest.month - 3);
    final label = before.month == 10 ? '${before.year} 年及更早' : '${before.year} 年 ${before.month} 月及更早';
    groups.add(MoSeriesGroup(key: 'season-earlier', label: label, entries: rest, defaultCollapsed: true));
  }
  final undated = [for (final e in list) if (e.startDate == null) e]..sort(moCompareSeries);
  if (undated.isNotEmpty) {
    groups.add(MoSeriesGroup(key: 'season-undated', label: '没有放送时间', entries: undated, defaultCollapsed: true));
  }
  return groups;
}

/// 搜索：边打边筛，匹配中文名、原名、别名（和文件夹里认出来的名字）；不区分大小写。
List<MoSeriesEntry> moSearchSeries(Iterable<MoSeriesEntry> entries, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  bool hit(String s) => s.toLowerCase().contains(q);
  return [
    for (final e in entries)
      if (hit(e.name) || hit(e.originalName) || hit(e.folderTitle) || e.aliases.any(hit)) e
  ]..sort(moCompareSeries);
}

/// 从文件、追番、资料、观看记录拼出番剧列表（纯函数，测试直接调）。本机有文件的、或者标了状态的番都在里面。
List<MoSeriesEntry> moBuildSeriesEntries({
  required Iterable<MoRecognizedFileRow> files,
  required List<({int subjectId, String title, int collection, int epStatus})> follows,
  required Map<int, MoBgmSubject> subjects,
  Map<String, DateTime> watchedAt = const {},
  Map<int, int> firstSeen = const {},
  Map<int, String> posters = const {},
  Map<int, MoChapterEnds> chapters = const {},
}) {
  final fileEps = <int, Set<double>>{};
  final folderTitle = <int, String>{};
  final lastWatched = <int, DateTime>{};
  for (final f in files) {
    final set = fileEps.putIfAbsent(f.subjectId, () => <double>{});
    final ep = f.episodeNumber ?? f.episodeSort;
    if (ep != null) {
      set.add(ep);
    } else {
      set.add(-1); // 认出了番、没认出集：算本机有文件，不算新集
    }
    if (f.seriesTitle.isNotEmpty) folderTitle.putIfAbsent(f.subjectId, () => f.seriesTitle);
    final t = watchedAt[MoLibraryNames.keyOf(f.playablePath)];
    if (t != null && (lastWatched[f.subjectId]?.isBefore(t) ?? true)) lastWatched[f.subjectId] = t;
  }
  final byFollow = {for (final f in follows) f.subjectId: f};
  final ids = <int>{...fileEps.keys, for (final f in follows) if (f.collection != MoCollection.none) f.subjectId};
  return [
    for (final id in ids)
      () {
        final s = subjects[id];
        final follow = byFollow[id];
        final cn = s?.nameCn.trim() ?? '';
        final orig = s?.name.trim() ?? '';
        final folder = folderTitle[id] ?? '';
        final name = cn.isNotEmpty ? cn : (orig.isNotEmpty ? orig : (folder.isNotEmpty ? folder : (follow?.title.trim() ?? '#$id')));
        return MoSeriesEntry(
          subjectId: id,
          name: name.isEmpty ? '#$id' : name,
          originalName: orig,
          aliases: s?.aliases ?? const [],
          folderTitle: folder.isNotEmpty ? folder : (follow?.title ?? ''),
          collection: follow?.collection ?? MoCollection.none,
          epStatus: follow?.epStatus ?? 0,
          fileEpisodes: {for (final e in fileEps[id] ?? const <double>{}) e},
          lastWatched: lastWatched[id],
          date: s?.date,
          platform: s?.platform ?? '',
          eps: s?.eps ?? 0,
          firstSeen: firstSeen[id] ?? 0,
          posterPath: posters[id],
          chapters: chapters[id] ?? (count: 0, lastDated: null, lastHasDate: false),
        );
      }(),
  ];
}

/// 媒体库的番剧列表：本机有文件的番和标了状态的番。读数据库只在数据变了的时候（识别结果、追番记录、
/// 扫描完、观看记录刷新），中栏重建不读库。
class MoSeriesIndex extends ChangeNotifier {
  MoSeriesIndex({
    Future<List<MoSeriesEntry>> Function()? load,
    Future<int> Function()? unrecognized,
  })  : _loadOverride = load,
        _unrecognizedOverride = unrecognized;

  static MoSeriesIndex? _instance;
  static MoSeriesIndex get instance => _instance ??= MoSeriesIndex();
  @visibleForTesting
  static set debugInstance(MoSeriesIndex? v) => _instance = v;

  final Future<List<MoSeriesEntry>> Function()? _loadOverride;
  final Future<int> Function()? _unrecognizedOverride;

  List<MoSeriesEntry> _entries = const [];
  Map<int, MoSeriesEntry> _byId = const {};
  int _unrecognized = 0;
  bool _loaded = false;
  bool _attached = false;
  Timer? _debounce;
  Future<void>? _running;
  bool _again = false;

  /// 上一次读库用了多久（报告用）。
  Duration lastLoad = Duration.zero;

  List<MoSeriesEntry> get entries => _entries;
  MoSeriesEntry? entryOf(int subjectId) => _byId[subjectId];
  bool get loaded => _loaded;

  /// 没认出来的文件有几个（中栏脚「未识别的文件」）。
  int get unrecognizedCount => _unrecognized;

  /// 媒体库第一次打开时调：读一次，之后数据变了再读。
  void attach() {
    if (_attached) return;
    _attached = true;
    MoLibraryNames.instance.addListener(_changed);
    MoTracking.instance.addListener(_changed);
    MoLibraryScanner.instance.addListener(_scanChanged);
    unawaited(refresh());
  }

  bool _wasScanning = false;
  void _scanChanged() {
    final scanning = MoLibraryScanner.instance.isScanning;
    if (_wasScanning && !scanning) _changed();
    _wasScanning = scanning;
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => unawaited(refresh()));
  }

  /// 重读（同一时间只跑一次，跑的时候又来了就再跑一次）。
  Future<void> refresh() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final f = _load().whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        unawaited(refresh());
      }
    });
    _running = f;
    return f;
  }

  Future<void> _load() async {
    final sw = Stopwatch()..start();
    try {
      final list = await (_loadOverride?.call() ?? _loadFromStores());
      _entries = list;
      _byId = {for (final e in list) e.subjectId: e};
      _unrecognized = await (_unrecognizedOverride?.call() ?? countUnrecognized());
      // 没有封面的追番在后台补；测试换了数据来源时不补。
      if (_loadOverride == null) {
        unawaited(MoLibraryRecognition.instance.fillFollowPosters(
            [for (final e in list) (subjectId: e.subjectId, collection: e.collection, hasPoster: e.posterPath != null)]));
      }
    } catch (e) {
      debugPrint('[MoSeriesIndex] 读番剧列表失败: ${e.runtimeType}');
    }
    lastLoad = sw.elapsed;
    _loaded = true;
    debugPrint('[MoSeriesIndex] ${_entries.length} 部番，${lastLoad.inMilliseconds} 毫秒');
    notifyListeners();
  }

  static Future<List<MoSeriesEntry>> _loadFromStores() async {
    final names = MoLibraryNames.instance;
    final follows = await MoTracking.instance.followSummaries();
    final store = await MoLibraryStore.instance();
    final ids = <int>{for (final r in names.rows) r.subjectId, for (final f in follows) f.subjectId};
    final meta = await MoMetaStore.instance();
    final subjects = <int, MoBgmSubject>{
      for (final e in (await meta.subjects(ids)).entries)
        if (e.value.subject case final s?) e.key: s,
    };
    final watchedAt = <String, DateTime>{};
    try {
      for (final h in await WatchHistoryDatabase.instance.getAllWatchHistory()) {
        watchedAt[MoLibraryNames.keyOf(h.filePath)] = h.lastWatchTime;
      }
    } catch (_) {}
    return moBuildSeriesEntries(
      files: names.rows,
      follows: follows,
      subjects: subjects,
      watchedAt: watchedAt,
      firstSeen: await store.subjectFirstSeen(),
      chapters: await meta.chapterEnds(ids),
      posters: {for (final id in ids) if (names.posterOf(id) case final p?) id: p},
    );
  }

  /// 未识别只有一个算法：没对上番剧的视频文件。番剧模式脚上「文件管理」那一行、
  /// 文件管理右栏的灰字都是这个数（[MoFolderIndex.unrecognizedTotal] 和它同一个口径）。
  static Future<int> countUnrecognized({MoLibraryStore? store}) async {
    store ??= await MoLibraryStore.instance();
    return store.unrecognizedVideoCount();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_attached) {
      MoLibraryNames.instance.removeListener(_changed);
      MoTracking.instance.removeListener(_changed);
      MoLibraryScanner.instance.removeListener(_scanChanged);
    }
    super.dispose();
  }
}
