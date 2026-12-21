import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_series_history.dart';
import 'package:nipaplay/moduo/series/mo_series_prefetch.dart' show moSeriesDefaultEpisodes;
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart' show MoAutoText;
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';

// 下载页「全部订阅」的数据：一部番一行，每一集什么状态和番剧页用同一份算法。

abstract final class MoSubShowText {
  static const anyGroup = '不限';
  static const stopped = '已停';
  static String someStopped(int n) => '$n 组已停';
  static String someOff(int n) => '$n 组已关';

  /// 订阅源不是摩多服务通知的，本机定时检查又没开。
  static const noUpdates = '不自动更新';
  static const feedRemoved = '订阅源已删除';
  static const notAired = '还没放送';
  static const noEpisodes = '还没有集数';
  static const unknownShow = '没认出是哪部番';
}

/// 「全部订阅」的一行：一部番，不管订了几个组。没认出是哪部番的，一条订阅一行。
@immutable
class MoSubShow {
  const MoSubShow({required this.key, required this.subs});
  final String key;

  /// 这部番的几条订阅，先订的在前。
  final List<MoSubscription> subs;

  int? get subjectId => subs.first.follow.subjectId;
  String get title => subs.first.follow.title;

  static String groupOf(MoSubscription s) => s.rule.groups.isEmpty ? MoSubShowText.anyGroup : s.rule.groups.join('、');

  /// 订了哪几个组。
  List<String> get groups => {for (final s in subs) groupOf(s)}.toList();
}

/// 订阅按番合起来，次序照最先订的那一条。
List<MoSubShow> moSubShows(Iterable<MoSubscription> subs) {
  final by = <String, List<MoSubscription>>{};
  for (final s in subs) {
    final id = s.follow.subjectId;
    (by[id == null ? 'sub:${s.id}' : 'bgm:$id'] ??= []).add(s);
  }
  return [for (final e in by.entries) MoSubShow(key: e.key, subs: e.value)];
}

/// 一行的开关，和它右边写什么。
@immutable
class MoSubShowState {
  const MoSubShowState({required this.on, this.text = '', this.warning = false, this.tip = '', this.canTurnOn = true, this.stopped = false});

  /// 有一个组开着就是开的。
  final bool on;
  final String text;

  /// 前面有没有黄点（被停下的才有，自己关的没有）。
  final bool warning;

  /// 停上去写的：哪个组、为什么停。
  final String tip;

  /// 还有没有能打开的：订阅源都删了的打不开。
  final bool canTurnOn;

  /// 订的组全停了。
  final bool stopped;

  @override
  bool operator ==(Object other) =>
      other is MoSubShowState &&
      other.on == on &&
      other.text == text &&
      other.warning == warning &&
      other.tip == tip &&
      other.canTurnOn == canTurnOn &&
      other.stopped == stopped;
  @override
  int get hashCode => Object.hash(on, text, warning, tip, canTurnOn, stopped);
}

/// [removed]：这条的订阅源都删了，不会再有新集；[updates]：新集能不能自己来（摩多服务通知，或者本机定时检查开着）。
MoSubShowState moSubShowState(MoSubShow show,
    {required bool Function(MoSubscription s) removed, required bool Function(MoSubscription s) updates}) {
  final on = <MoSubscription>[], stopped = <MoSubscription>[], off = <MoSubscription>[];
  for (final s in show.subs) {
    (removed(s) || (!s.rule.auto && s.rule.pausedReason != null)
            ? stopped
            : s.rule.auto
                ? on
                : off)
        .add(s);
  }
  String named(MoSubscription s, String text) => show.subs.length == 1 ? text : '${MoSubShow.groupOf(s)}：$text';
  String reason(MoSubscription s) => removed(s) ? MoSubShowText.feedRemoved : MoAutoText.pausedReason(s.rule.pausedReason, s.rule.totalCap);
  final reasons = {for (final s in stopped) reason(s)};
  // 几个组全停了、原因又一样：不写组名，只写一句。
  final why = stopped.length == show.subs.length && reasons.length == 1 ? reasons.single : [for (final s in stopped) named(s, reason(s))].join('\n');
  final canTurnOn = show.subs.any((s) => !removed(s));
  if (stopped.length == show.subs.length) {
    return MoSubShowState(on: false, text: MoSubShowText.stopped, warning: true, tip: why, canTurnOn: canTurnOn, stopped: true);
  }
  if (stopped.isNotEmpty) {
    return MoSubShowState(on: on.isNotEmpty, text: MoSubShowText.someStopped(stopped.length), warning: true, tip: why, canTurnOn: canTurnOn);
  }
  if (on.isEmpty) return const MoSubShowState(on: false);
  if (off.isNotEmpty) {
    return MoSubShowState(on: true, text: MoSubShowText.someOff(off.length), tip: [for (final s in off) MoSubShow.groupOf(s)].join('、'));
  }
  return MoSubShowState(on: true, text: on.any(updates) ? '' : MoSubShowText.noUpdates);
}

/// 新集能不能自己来：蜜柑计划的由摩多服务通知，别的要开着「本机定时检查订阅源」。
bool moSubUpdates(MoSubscription s, MoFeeds feeds, MoAutoSettings settings) =>
    settings.checkHere || s.rule.feedIds.any((id) => feeds.view(id)?.feed.origin == 'site:mikan');

// ==================================================================== 每部番的集

/// 一部番在这台电脑上的资料从哪来；测试里换掉。
class MoSubSources {
  const MoSubSources({
    this.files = _files,
    this.chapters = _chapters,
    this.freshChapters = _freshChapters,
    this.subject = _subject,
    this.history = _history,
    this.gone = _gone,
  });

  /// 测试换掉；没换时测试里什么都读不到，不去碰真的库。
  @visibleForTesting
  static MoSubSources? debugInstance;

  static MoSubSources get instance => debugInstance ?? (Platform.environment['FLUTTER_TEST'] == 'true' ? none : const MoSubSources());

  /// 什么都没有的。
  static const MoSubSources none =
      MoSubSources(files: _noFiles, chapters: _noChapters, freshChapters: _noChapters, subject: _noSubject, history: _noHistory, gone: _noGone);

  final Future<List<MoSubjectFile>> Function(int id) files;

  /// 本机存着的章节，不联网。
  final Future<List<MoBgmEpisode>?> Function(int id) chapters;

  /// 章节过期了就重取（和番剧页打开时一样）。
  final Future<List<MoBgmEpisode>?> Function(int id) freshChapters;

  /// 条目上写的总集数、开播日期和海报地址，只看本机存着的。
  final Future<({int eps, String? date, String? image})?> Function(int id) subject;
  final Future<List<WatchHistoryItem>> Function() history;

  /// 看了一部分、文件后来没了的集。
  final Future<Map<int, Map<int, MoProgressRow>>> Function(Set<int> ids) gone;

  static Future<List<MoSubjectFile>> _files(int id) async => (await MoLibraryStore.instance()).filesOfSubject(id);
  static Future<List<MoBgmEpisode>?> _chapters(int id) async => (await MoMetaStore.current?.episodes(id))?.episodes;
  static Future<List<MoBgmEpisode>?> _freshChapters(int id) => moSeriesDefaultEpisodes(id);
  static Future<({int eps, String? date, String? image})?> _subject(int id) async {
    final s = (await MoMetaStore.current?.subject(id))?.catalog;
    return s == null ? null : (eps: s.eps, date: s.date, image: s.imageUrl ?? s.largeImageUrl);
  }

  static Future<List<WatchHistoryItem>> _history() => WatchHistoryDatabase.instance.getAllWatchHistory();
  static Future<Map<int, Map<int, MoProgressRow>>> _gone(Set<int> ids) async => (await MoPlayProgressStore.instance()).episodeRowsOf(ids);

  static Future<List<MoSubjectFile>> _noFiles(int id) async => const [];
  static Future<List<MoBgmEpisode>?> _noChapters(int id) async => null;
  static Future<({int eps, String? date, String? image})?> _noSubject(int id) async => null;
  static Future<List<WatchHistoryItem>> _noHistory() async => const [];
  static Future<Map<int, Map<int, MoProgressRow>>> _noGone(Set<int> ids) async => const {};
}

class _Local {
  List<MoSubjectFile> files = const [];
  List<MoBgmEpisode>? chapters;
  ({int eps, String? date, String? image})? subject;
  MoTrackRecord? record;
  Map<String, WatchHistoryItem> history = const {};
  Map<int, MoProgressRow> gone = const {};
  final MoEpisodeBoards boards = MoEpisodeBoards();
}

/// 订了的每部番画哪几集、每一集什么状态。文件、章节、记录在页面露出来时读一遍，变了再读；下载的进度现算。
class MoSubBoards extends ChangeNotifier {
  MoSubBoards({required this.subs, MoDownloads? downloads, MoSubSources? sources, DateTime Function()? clock, Listenable? library})
      : downloads = downloads ?? subs.downloads,
        _sources = sources ?? MoSubSources.instance,
        _clock = clock ?? DateTime.now,
        _library = library {
    subs.addListener(_subsChanged);
    subs.tracking.addListener(_recordsChanged);
    _library?.addListener(_recordsChanged);
  }

  final MoSubscriptions subs;
  final MoDownloads downloads;
  final MoSubSources _sources;
  final DateTime Function() _clock;

  /// 媒体库变了时通知。
  final Listenable? _library;
  final Map<int, _Local> _locals = {};
  Timer? _debounce;
  bool _active = false;
  bool _disposed = false;

  /// 正在读；这期间又要读的，读完再来一遍。
  Future<void>? _reading;
  bool _again = false;

  /// 章节多久问一次过没过期。真过了期才会发请求，多久算过期由资料库定。
  static const chapterCheck = Duration(hours: 1);
  final Map<int, DateTime> _chaptersAt = {};
  bool _refreshing = false;

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    subs.removeListener(_subsChanged);
    subs.tracking.removeListener(_recordsChanged);
    _library?.removeListener(_recordsChanged);
    super.dispose();
  }

  Set<int> get _ids => {for (final s in subs.subscriptions) if (s.follow.subjectId case final id?) id};

  /// 页面露没露出来：露出来时重读一遍（在别的页看过了一集、另一台摩多上多了一集）。
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) unawaited(reload());
  }

  void _subsChanged() {
    if (_active && _ids.any((id) => !_locals.containsKey(id))) unawaited(reload());
  }

  void _recordsChanged() {
    if (!_active) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(reload()));
  }

  Future<void> reload() {
    if (_reading != null) {
      _again = true;
      return _reading!;
    }
    return _reading = () async {
      do {
        _again = false;
        await _read();
      } while (_again && !_disposed);
      _reading = null;
      unawaited(_refreshChapters());
    }();
  }

  static Future<T> _try<T>(Future<T> Function() f, T or) async {
    try {
      return await f();
    } catch (_) {
      return or;
    }
  }

  Future<void> _read() async {
    final ids = _ids;
    final historyF = _try(_sources.history, const <WatchHistoryItem>[]);
    final goneF = _try(() => _sources.gone(ids), const <int, Map<int, MoProgressRow>>{});
    final read = await Future.wait([
      for (final id in ids)
        () async {
          final files = _try(() => _sources.files(id), const <MoSubjectFile>[]);
          final chapters = _try(() => _sources.chapters(id), null);
          final subject = _try(() => _sources.subject(id), null);
          final record = _try<MoTrackRecord?>(() => subs.tracking.record(id), null);
          return (id: id, files: await files, chapters: await chapters, subject: await subject, record: await record);
        }(),
    ]);
    final history = await historyF, gone = await goneF;
    if (_disposed) return;
    _locals.removeWhere((id, _) => !ids.contains(id));
    for (final r in read) {
      final l = _locals[r.id] ??= _Local();
      // 没变的留着原来那个对象：[MoEpisodeBoards] 按对象看变没变。
      if (!_sameFiles(l.files, r.files)) l.files = r.files;
      if (!_sameChapters(l.chapters, r.chapters ?? l.chapters)) l.chapters = r.chapters;
      l.subject = r.subject ?? l.subject;
      final old = l.record, now = r.record;
      l.record = old == null || now == null || !setEquals(old.watched, now.watched) || old.epStatus != now.epStatus || old.collection != now.collection ? now : old;
      _setHistory(l, history);
      final g = gone[r.id] ?? const <int, MoProgressRow>{};
      if (!mapEquals({for (final e in l.gone.entries) e.key: (e.value.positionMs, e.value.completed)}, {for (final e in g.entries) e.key: (e.value.positionMs, e.value.completed)})) {
        l.gone = g;
      }
    }
    notifyListeners();
  }

  /// 观看记录变了（外面拿着内存里的那一份时直接给，不重读库）。
  void setHistory(List<WatchHistoryItem> all) {
    if (!_active || _locals.isEmpty) return;
    for (final l in _locals.values) {
      _setHistory(l, all);
    }
    notifyListeners();
  }

  static void _setHistory(_Local l, List<WatchHistoryItem> all) {
    final next = moSeriesHistoryOf(l.files, all);
    (int, int, double, DateTime) sign(WatchHistoryItem h) => (h.lastPosition, h.duration, h.watchProgress, h.lastWatchTime);
    if (mapEquals({for (final e in l.history.entries) e.key: sign(e.value)}, {for (final e in next.entries) e.key: sign(e.value)})) return;
    l.history = next;
  }

  static bool _sameFiles(List<MoSubjectFile> a, List<MoSubjectFile> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.relPath != y.relPath || x.source.key != y.source.key || x.episodeId != y.episodeId || x.looseNumber != y.looseNumber) return false;
    }
    return true;
  }

  static bool _sameChapters(List<MoBgmEpisode>? a, List<MoBgmEpisode>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.id != y.id || x.type != y.type || x.sort != y.sort || x.ep != y.ep || x.airdate != y.airdate || x.displayName != y.displayName) return false;
    }
    return true;
  }

  /// 章节过期了的一部一部重取，和打开番剧页时一样；页面不露着就停。
  Future<void> _refreshChapters() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      for (final id in _ids) {
        if (!_active || _disposed) return;
        final at = _chaptersAt[id], now = _clock();
        if (at != null && now.difference(at) < chapterCheck) continue;
        _chaptersAt[id] = now;
        final list = await _try(() => _sources.freshChapters(id), null);
        final l = _locals[id];
        if (_disposed || l == null || list == null || _sameChapters(l.chapters, list)) continue;
        l.chapters = list;
        notifyListeners();
      }
    } finally {
      _refreshing = false;
    }
  }

  /// 海报的地址（库里没有这部番的海报时用）。
  String? imageOf(MoSubShow show) => _locals[show.subjectId]?.subject?.image;

  /// 这部番的集；没认出是哪部番、还没读到时 null。
  MoEpisodeBoard? boardOf(MoSubShow show) {
    final id = show.subjectId;
    final l = _locals[id];
    if (id == null || l == null) return null;
    final released = [for (final s in show.subs) if (subs.releasedOf(s, l.chapters) case final r?) r];
    final record = l.record;
    return l.boards.build(
      chapters: l.chapters,
      now: _clock(),
      total: l.subject?.eps ?? 0,
      start: DateTime.tryParse(l.subject?.date ?? ''),
      files: l.files,
      tasks: [for (final t in downloads.torrents) if (t.subjectId == id) t],
      released: released.isEmpty ? null : released,
      watchedIds: record?.watched ?? _noMarks,
      epStatus: record?.epStatus ?? 0,
      doing: record?.collection == MoCollection.doing,
      progressOf: (chapterId, files) => moEpProgressOf(chapterId, files, history: l.history, gone: l.gone),
      progressKey: [l.history, l.gone],
      live: downloads.moving,
      arriving: downloads.arriving,
    );
  }

  static const _noMarks = <int>{};
}
