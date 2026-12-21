import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/library/mo_library_resume.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart' show MoSubjectFile;
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart' show MoProgressRow;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';
import 'package:nipaplay/moduo/library/mo_library_banners.dart';
import 'package:nipaplay/moduo/library/mo_library_recent.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/services/playback_service.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';

/// 概览的文字。
abstract final class MoOverviewText {
  static const title = '概览';
  static String summary(int total, int local, int doing) => '$total 部 · 本机有 $local 部 · 在看 $doing 部';
  static const resume = '接着看';
  static const recent = '最近入库';
  static String ep(double n) => '第 ${n == n.roundToDouble() ? n.toInt() : n} 集';
  static String watchedTo(String clock) => '看到 $clock';
  static String updatedTo(double n) => '更新到${ep(n)}';
  static String seenTo(int n) => '看到第 $n 集';
  static const unseen = '未观看';
  static String total(int n) => '共 $n 集';
}

/// 媒体库右栏的概览和它的两个整栏页面：[view] 是 null 时概览，否则每日放送页、最近入库页。
/// 点放送卡：媒体库里有的进媒体库的详情页，没有的进番剧页（和首页每日放送的卡片一样）。
Widget moLibraryOverviewPane(
  BuildContext context, {
  required MoLibView? view,
  required List<MoSeriesEntry> entries,
  required MoSeriesIndex index,
  required DateTime now,
  required MoDiscover discover,
  required MoDiscoverPosters posters,
  required ValueChanged<MoLibraryRoute> go,
  required ValueChanged<String> onOpenFolder,
  required VoidCallback onAddSource,
}) {
  void openSeries(int id) => go(MoLibraryRoute(subjectId: id));
  // 从媒体库右栏点进去的番剧页一直在媒体库右栏，不管这部番在不在中栏的列表里；原来不在列表里的走
  // MoRoute.subject，开成全宽的番剧页。
  void openAiring(MoAiringCard a, String back) => go(MoLibraryRoute(subjectId: a.id, item: a.item));

  void back() => go(const MoLibraryRoute());
  final airing = MoAiringSource(discover: discover, episodesOf: MoLibraryOverview.debugEpisodesOf);
  return switch (view) {
    MoLibView.airing => MoLibraryDailyPage(
        discover: discover,
        posters: posters,
        index: index,
        entries: entries,
        now: now,
        source: airing,
        onOpen: (i) => go(MoLibraryRoute(subjectId: i.id, item: i)),
        onBack: back,
      ),
    MoLibView.recent => MoLibraryRecentPage(
        entries: entries,
        index: index,
        now: now,
        onOpenSeries: openSeries,
        onOpenFolder: onOpenFolder,
        onBack: back,
        onAddSource: onAddSource,
      ),
    null => MoLibraryOverview(
        entries: entries,
        now: now,
        onOpenSeries: openSeries,
        airing: airing,
        posters: posters,
        onOpenAiring: (a) => openAiring(a, MoAiringText.back),
        onMoreAiring: () => go(const MoLibraryRoute(view: MoLibView.airing)),
        onMoreRecent: () => go(const MoLibraryRoute(view: MoLibView.recent)),
      ),
  };
}

/// 媒体库没选番时的右栏：页头「概览」和总数；接着看、今日放送、最近入库三排。今日放送和最近入库的行尾
/// 是「更多」，进右栏的整栏页面（每日放送页、最近入库页）。
class MoLibraryOverview extends StatefulWidget {
  const MoLibraryOverview({
    super.key,
    required this.entries,
    required this.now,
    required this.onOpenSeries,
    this.historyOf,
    this.progressOf,
    this.episodesOf,
    this.banners = true,
    this.airing,
    this.posters,
    this.onOpenAiring,
    this.onMoreAiring,
    this.onMoreRecent,
  });

  /// 今日放送的数据（默认：[MoDiscover.instance] 的放送表，追的番的剧集读本机）。
  final MoAiringSource? airing;
  final MoDiscoverPosters? posters;

  /// 点了今日放送的一张卡；没给时都进媒体库里它的详情页。
  final ValueChanged<MoAiringCard>? onOpenAiring;

  /// 今日放送、最近入库行尾的「更多」。
  final VoidCallback? onMoreAiring;
  final VoidCallback? onMoreRecent;

  /// 页头下面放扫描横幅（测试可以关掉）。
  final bool banners;

  final List<MoSeriesEntry> entries;
  final DateTime now;
  final ValueChanged<int> onOpenSeries;

  /// 测试用：换掉读观看记录、剧集的地方。
  final Future<List<WatchHistoryItem>> Function()? historyOf;
  final Future<List<MoBgmEpisode>?> Function(int subjectId)? episodesOf;

  /// 测试用：换掉「接着看」读各番进度的地方（默认 [moLoadSubjectProgress]，读摩多自己存的进度）。
  final Future<Map<int, MoSubjectProgress>> Function(Set<int> subjects)? progressOf;

  /// 截图测试用：外框里建的概览换不了参数时，从这里拿观看记录和剧集。
  @visibleForTesting
  static Future<List<WatchHistoryItem>> Function()? debugHistoryOf;
  @visibleForTesting
  static Future<Map<int, MoSubjectProgress>> Function(Set<int> subjects)? debugProgressOf;
  @visibleForTesting
  static Future<List<MoBgmEpisode>?> Function(int subjectId)? debugEpisodesOf;

  @override
  State<MoLibraryOverview> createState() => _MoLibraryOverviewState();
}

class _MoLibraryOverviewState extends State<MoLibraryOverview> {
  List<MoResumeEntry> _resume = const [];
  Map<int, List<MoBgmEpisode>> _episodes = const {};
  List<MoSeriesEntry>? _loadedFor;

  /// 放送表：联网开关没开时 null（只算追的番，不发请求）。
  List<MoBgmCatalogItem>? _calendar;
  bool _airLoaded = false;
  bool? _enabled;

  late final MoAiringSource _airing =
      widget.airing ?? MoAiringSource(discover: MoDiscover.instance, episodesOf: widget.episodesOf ?? MoLibraryOverview.debugEpisodesOf);

  @override
  void initState() {
    super.initState();
    _airing.settings.addListener(_settingsChanged);
    _peersDown = _downNow;
    MoPeerSync.instance.addListener(_peersChanged);
    unawaited(_load());
    unawaited(_loadCalendar());
  }

  @override
  void dispose() {
    _airing.settings.removeListener(_settingsChanged);
    MoPeerSync.instance.removeListener(_peersChanged);
    super.dispose();
  }

  String _peersDown = '';
  String get _downNow => [for (final p in MoPeerSync.instance.peers) if (p.unreachable) p.host.id].join(',');

  /// 另一台摩多连不上了、又连上了：「接着看」重挑放哪个文件。
  void _peersChanged() {
    final now = _downNow;
    if (now == _peersDown) return;
    _peersDown = now;
    _loadedFor = null;
    unawaited(_load());
  }

  void _settingsChanged() {
    if (_enabled != null && _airing.settings.enabled != _enabled) unawaited(_loadCalendar());
  }

  /// 今日放送用的放送表：和首页每日放送同一份、同一个缓存（6 小时内不再请求）。
  Future<void> _loadCalendar() async {
    final enabled = await _airing.enabled();
    _enabled = enabled;
    final r = enabled ? await _airing.calendar() : null;
    if (!mounted) return;
    setState(() {
      _calendar = r?.items;
      _airLoaded = true;
    });
  }

  /// 今日放送这一行：输入（条目、剧集、放送表、哪一天）没变就用上次算的。外框每次进出播放层都会重建概览，
  /// 不缓存的话每次都重算一遍放送日（缺陷「播放卡顿」返回慢半拍）。
  List<MoAiringCard> _todayAiring(List<MoSeriesEntry> entries) {
    final day = moAiringToday(widget.now);
    final c = _todayCache;
    if (c != null && identical(c.entries, entries) && identical(c.episodes, _episodes) && identical(c.calendar, _calendar) && c.day == day) {
      return c.cards;
    }
    final cards = moAiringDays(now: widget.now, entries: entries, episodesOf: _episodes, calendar: _calendar, days: 1).first;
    _todayCache = (entries: entries, episodes: _episodes, calendar: _calendar, day: day, cards: cards);
    return cards;
  }

  ({List<MoSeriesEntry> entries, Map<int, List<MoBgmEpisode>> episodes, List<MoBgmCatalogItem>? calendar, DateTime day, List<MoAiringCard> cards})?
      _todayCache;

  @override
  void didUpdateWidget(MoLibraryOverview old) {
    super.didUpdateWidget(old);
    if (!identical(old.entries, widget.entries)) unawaited(_load());
  }

  Future<void> _load() async {
    final entries = widget.entries;
    if (identical(entries, _loadedFor)) return;
    _loadedFor = entries;
    final ids = {for (final e in entries) e.subjectId};
    // 接着看（读摩多自己存的进度，按集共用）：库里这些番，每部一张；同一集不管从几个来源、几个版本看过都只出
    // 一条，点了打开最后看的那个文件。哪一集见 [moSubjectResume]。观看记录只用来拿抓帧的缩略图。
    Map<int, MoSubjectProgress> progress = const {};
    try {
      progress = await (widget.progressOf ?? MoLibraryOverview.debugProgressOf ?? moLoadSubjectProgress)(ids);
    } catch (e) {
      debugPrint('[MoLibraryOverview] 读进度失败: ${e.runtimeType}');
    }
    List<WatchHistoryItem> history = const [];
    try {
      history = await ((widget.historyOf ?? MoLibraryOverview.debugHistoryOf)?.call() ?? WatchHistoryDatabase.instance.getAllWatchHistory());
    } catch (_) {}
    final thumbs = {for (final h in history) if (h.thumbnailPath != null) moNormalizePathKey(h.filePath): h.thumbnailPath!};
    final picked = <({MoSeriesEntry entry, MoSubjectFile file, MoProgressRow? row, bool isNext, DateTime at})>[];
    for (final entry in entries) {
      final p = progress[entry.subjectId];
      final r = p == null ? null : moSubjectResume(p, down: MoPeerSync.instance.unreachableFile);
      if (r != null) picked.add((entry: entry, file: r.file, row: r.row, isNext: r.isNext, at: r.at));
    }
    picked.sort((a, b) => b.at.compareTo(a.at));
    final resume = <MoResumeEntry>[];
    for (final e in picked.take(24)) {
      final entry = e.entry;
      final ep = e.file.episodeNumber;
      final label = moEpisodeLabel(MoReleaseName.parse(e.file.name), subjectEpisode: ep);
      final row = e.row;
      final parts = <String>[
        if (label != null) label,
        if (!e.isNext && row != null) MoOverviewText.watchedTo(_clock(row.positionMs)) else if (e.isNext) MoOverviewText.unseen,
        if (ep != null && entry.maxFileEpisode > ep) MoOverviewText.updatedTo(entry.maxFileEpisode),
      ];
      resume.add(MoResumeEntry(
        filePath: e.file.playablePath,
        title: entry.name,
        meta: parts.join(' · '),
        isNext: e.isNext,
        progress: row == null || e.isNext ? 0 : row.progress,
        lastWatchTime: e.at,
        thumbnailPath: thumbs[moNormalizePathKey(e.file.playablePath)],
        fileName: e.file.name,
        posterPath: entry.posterPath,
        subjectId: entry.subjectId,
      ));
    }
    // 今日放送：在看和想看的番的剧集（资料库里存着的）。
    final episodes = await _airing.episodes(entries);
    if (!mounted || !identical(entries, widget.entries)) return;
    setState(() {
      _resume = resume;
      _episodes = episodes;
    });
  }

  static String _clock(int ms) {
    final s = ms ~/ 1000;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(ss)}' : '$m:${two(ss)}';
  }

  Future<void> _play(MoResumeEntry e) async {
    try {
      final h = e.historyItem;
      if (h == null) {
        await moPlayVideoPath(e.filePath);
      } else {
        await PlaybackService().play(PlayableItem(videoPath: e.filePath, title: h.animeName, historyItem: h));
      }
    } catch (err) {
      debugPrint('[MoLibraryOverview] 播放失败: ${err.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final entries = widget.entries;
    final local = entries.where((e) => e.hasFiles).length;
    final doing = entries.where((e) => e.collection == MoCollection.doing).length;
    final today = _todayAiring(entries);
    final recent = [for (final e in entries) if (e.hasFiles) e]..sort((a, b) => b.firstSeen.compareTo(a.firstSeen));
    final px = moContentPaddingX(context);
    Widget head(String title, {String? note, required String key, VoidCallback? onMore}) => Padding(
          key: ValueKey(key),
          padding: const EdgeInsets.only(top: MoSpace.s9, bottom: MoSpace.s5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text(title, style: MoText.title.copyWith(color: c.textPrimary)),
            if (note != null) ...[
              const SizedBox(width: MoSpace.s4),
              Text(note, key: ValueKey('$key-note'), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ],
            const Spacer(),
            if (onMore != null) MoSectionMore(key: ValueKey('$key-more'), onTap: onMore),
          ]),
        );
    return ListView(
      key: const ValueKey('mo-lib-overview-page'),
      padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(MoOverviewText.title, style: MoText.titleLg.copyWith(color: c.textPrimary)),
          const SizedBox(width: MoSpace.s5),
          Flexible(
            child: Text(MoOverviewText.summary(entries.length, local, doing),
                key: const ValueKey('mo-lib-overview-summary'), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
          ),
        ]),
        // 扫描中、扫描范围的横幅（从首页挪过来）。
        if (widget.banners) const MoLibraryBanners(),
        if (_resume.isNotEmpty) ...[
          head(MoOverviewText.resume, key: 'mo-lib-overview-resume'),
          _row(minWidth: 220, gap: MoSpace.s7, children: [
            for (final e in _resume)
              MoResumeCard(entry: e, onTap: () => unawaited(_play(e)), onOpenSeries: e.subjectId == null ? null : () => widget.onOpenSeries(e.subjectId!)),
          ]),
        ],
        head(MoAiringText.today, note: MoAiringText.todayNote(moAiringToday(widget.now)), key: 'mo-lib-overview-today', onMore: widget.onMoreAiring),
        if (today.isNotEmpty)
          _row(minWidth: MoSize.layout.posterMinWidth, gap: MoSize.layout.posterGapX, children: [
            for (final a in today)
              MoAiringCardView(
                card: a,
                posters: widget.posters ?? MoDiscoverPosters.instance,
                onTap: () => widget.onOpenAiring != null ? widget.onOpenAiring!(a) : widget.onOpenSeries(a.id),
              ),
          ])
        else if (_airLoaded)
          // 今天一部都没有：一行 40 高的灰字，「更多」照常。
          SizedBox(
            key: const ValueKey('mo-lib-overview-today-none'),
            height: 40,
            child: Align(alignment: Alignment.centerLeft, child: Text(MoAiringText.none, style: MoText.bodySm.copyWith(color: c.textTertiary))),
          )
        else
          const SizedBox(height: 40),
        if (recent.isNotEmpty) ...[
          head(MoOverviewText.recent, key: 'mo-lib-overview-recent', onMore: widget.onMoreRecent),
          _row(minWidth: MoSize.layout.posterMinWidth, gap: MoSize.layout.posterGapX, children: [
            for (final e in recent.take(24)) _MoLibPoster(entry: e, onTap: () => widget.onOpenSeries(e.subjectId)),
          ]),
        ],
      ],
    );
  }

  /// 一排，最多放得下几张就几张，不换行。
  Widget _row({required double minWidth, required double gap, required List<Widget> children}) => LayoutBuilder(builder: (context, box) {
        final n = ((box.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, 99);
        final shown = children.take(n).toList();
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(child: i < shown.length ? shown[i] : const SizedBox.shrink()),
          ],
        ]);
      });
}

/// 最近入库的海报卡：海报（没有时写番名的字卡），番名，「看到第 3 集 · 共 13 集」。点了打开番剧详情页。
class _MoLibPoster extends StatelessWidget {
  const _MoLibPoster({required this.entry, required this.onTap});
  final MoSeriesEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final meta = [
      entry.epStatus > 0 ? MoOverviewText.seenTo(entry.epStatus) : MoOverviewText.unseen,
      if (entry.eps > 0) MoOverviewText.total(entry.eps),
    ].join(' · ');
    return MoPressable(
      key: ValueKey('mo-lib-recent-${entry.subjectId}'),
      onTap: onTap,
      tooltip: entry.name,
      semanticLabel: entry.name,
      builder: (context, state) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MoRadius.md),
            child: Stack(fit: StackFit.expand, children: [
              // 没有海报时：raised 底加描边，番名居中（13 号、secondary、最多 3 行、左右各 12）。
              Container(
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  border: Border.all(color: c.borderSubtle),
                  borderRadius: BorderRadius.circular(MoRadius.md),
                ),
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
                alignment: Alignment.center,
                child: Text(entry.name,
                    key: ValueKey('mo-lib-recent-title-${entry.subjectId}'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: MoText.bodySm.copyWith(color: c.textSecondary)),
              ),
              if (entry.posterPath != null)
                Image.file(File(entry.posterPath!), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              if (state.hovered) ColoredBox(color: Colors.black.withValues(alpha: 0.2)),
            ]),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
        Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ]),
    );
  }
}
