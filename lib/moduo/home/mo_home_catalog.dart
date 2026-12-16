import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_catalog.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 首页上番剧目录的几块：每日放送、分类浏览的入口、搜索结果，以及联网开关没开、还没有番剧时的卡片。
abstract final class MoHomeCatalogText {
  static const daily = '每日放送';
  static const browse = '分类浏览';
  static const allSubjects = '全部番剧';
  static const rowSeason = '季度';
  static const rowType = '类型';
  static const rowTag = '标签';
  static const rowSource = '原作';
  static const rowStudio = '制作公司';
  static const thisSeason = '本季新番';
  static String quarter(int year, int quarter) => '$year 年 ${quarter * 3 + 1} 月';
  static String year(int y) => '$y 年';
  static String dayTotal(String day, int n) => '$day共 $n 部';
  static const showAll = '显示全部';
  static const collapse = '收起';
  static const today = '今天';

  /// 星期片读屏念的：「周五，今天，14 部」。
  static String daySemantics(String day, {required bool today, int? count}) =>
      [day, if (today) MoHomeCatalogText.today, if (count != null) '$count 部'].join('，');

  /// 媒体库每日放送页：那一天没有（「周三没有放送」）；联网开关没开时页头的灰字。
  static String dayNone(String day) => '$day没有放送';
  static const followedOnly = '在看和想看的番';
  static const empty = '还没有番剧';
  static const emptyBody = '添加本机文件夹、WebDAV 或 SMB';
  static String scanning(String source) => '正在扫描 $source…';
  static const addSource = '添加来源';
  static const goLibrary = '去媒体库';
  static const backHome = '首页';
  static const backSearch = '搜索结果';
}

/// 首页上的一张卡片：`surface.raised` 底、`border.subtle`、圆角 8，内边距 16 × 20；左边标题 15 粗、
/// 下面一句 13 `text.secondary`；右边是键，放不下时折到下面。
class MoHomeCard extends StatelessWidget {
  const MoHomeCard({super.key, required this.title, required this.body, this.actions = const []});

  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, style: MoText.body.copyWith(fontSize: 15, color: c.textPrimary, fontWeight: MoFont.bold)),
      const SizedBox(height: MoSpace.s2),
      Text(body, style: MoText.bodySm.copyWith(color: c.textSecondary)),
    ]);
    final keys = Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: MoSpace.s4), actions[i]],
    ]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s7, vertical: MoSpace.s6),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: LayoutBuilder(builder: (context, box) {
        if (actions.isEmpty) return Align(alignment: Alignment.centerLeft, child: text);
        // 窄的时候键折到下面。
        if (box.maxWidth < 560) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, const SizedBox(height: MoSpace.s5), keys]);
        }
        return Row(children: [Expanded(child: text), const SizedBox(width: MoSpace.s6), keys]);
      }),
    );
  }
}

/// 联网开关没开时代替每日放送和分类浏览的那张卡片：「浏览番剧需要连接 Bangumi」和「开启」（不弹对话框、不发请求）。
class MoHomeOffCard extends StatelessWidget {
  const MoHomeOffCard({super.key, required this.settings, this.primary = true});

  final MoDiscoverSettings settings;

  /// 全新安装时它在「还没有番剧」下面，键是次级的。
  final bool primary;

  @override
  Widget build(BuildContext context) => MoHomeCard(
        key: const ValueKey('mo-home-off'),
        title: MoDiscoverText.offTitle,
        body: MoDiscoverText.offBody,
        actions: [
          MoButton(
            key: const ValueKey('mo-home-enable'),
            label: MoDiscoverText.offEnable,
            kind: primary ? MoButtonKind.primary : MoButtonKind.secondary,
            onTap: () => unawaited(settings.setEnabled(true)),
          ),
        ],
      );
}

/// 小节标题（18 粗），右边可以跟东西。
class MoHomeSectionTitle extends StatelessWidget {
  const MoHomeSectionTitle({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return SizedBox(
      height: 32,
      child: Row(children: [
        Text(title, style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        const Spacer(),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// 卡片左上角的追番状态（没有标记是 0）。
int Function(int) moFollowLookup(MoSeriesIndex? index) => (id) => index?.entryOf(id)?.collection ?? 0;

/// 每日放送里的顺序：在看和想看的排最前，其余按排名，没有排名的排最后。
List<MoBgmCatalogItem> moDailyOrder(Iterable<MoBgmCatalogItem> items, int Function(int subjectId) followOf) {
  int group(MoBgmCatalogItem i) {
    final f = followOf(i.id);
    return f == MoCollection.doing || f == MoCollection.wish ? 0 : 1;
  }

  final list = items.toList();
  list.sort((a, b) {
    final g = group(a).compareTo(group(b));
    if (g != 0) return g;
    final ra = a.rank, rb = b.rank;
    if (ra != null && rb != null) return ra.compareTo(rb);
    if (ra != null) return -1;
    if (rb != null) return 1;
    return (a.date ?? '9999').compareTo(b.date ?? '9999');
  });
  return list;
}

/// 每日放送：标题右边更新时间和刷新；七个星期片（「周五 14」，一样宽，今天的星期两个字青色，默认选中今天）；
/// 这一天的海报卡只排一行，下面「今天共 N 部」和「显示全部」（原地展开，摩多记着）。放的是这一天所有在播的番。
///
/// [page]：媒体库概览「更多」进去的每日放送页，同一个组件：自己滚动，星期片那一排往下滚时留在顶上，格子列出
/// 那一天全部的番（一行一行地建，海报滚进来才取），没有「显示全部」；那一天没有时一行「周三没有放送」。
/// [offline]：联网开关没开（只在 [page] 用）：只列在看和想看的番（[local]，按星期分好、排好；null 是还在读），
/// 不发请求，页头没有来源和刷新；一周都没有时星期片下面放 [emptyWeek]。
class MoHomeDaily extends StatefulWidget {
  const MoHomeDaily({
    super.key,
    required this.discover,
    required this.posters,
    this.seriesIndex,
    required this.onOpen,
    this.onNetworkSettings,
    this.page = false,
    this.leading,
    this.offline = false,
    this.local,
    this.localMeta,
    this.emptyWeek,
  });

  final MoDiscover discover;
  final MoDiscoverPosters posters;
  final MoSeriesIndex? seriesIndex;
  final ValueChanged<MoBgmCatalogItem> onOpen;
  final VoidCallback? onNetworkSettings;
  final bool page;

  /// [page] 时放在页头上面的（「← 概览」）。
  final Widget? leading;
  final bool offline;
  final Map<int, List<MoBgmCatalogItem>>? local;

  /// [offline] 时卡片的第二行（星期几、条目 → 「第 7 集」「第 7 集 · 23:30」，照概览的今日放送）；
  /// null 或返回 null 时照首页写评分和集数。
  final String? Function(int weekday, MoBgmCatalogItem item)? localMeta;
  final Widget? emptyWeek;

  static const expandedKey = 'moduo_home_daily_expanded';

  /// 那排星期片的宽度（一样宽，11-首页）。
  static const double dayChipWidth = 72;

  @override
  State<MoHomeDaily> createState() => _MoHomeDailyState();
}

class _MoHomeDailyState extends State<MoHomeDaily> {
  final _list = MoCatalogList();
  // 「今天」和媒体库的今日放送同一个算法：零点到 5 点还算前一天。
  late int _weekday = moAiringToday(widget.discover.now).weekday;
  bool _expanded = false;

  MoDiscover get _d => widget.discover;

  @override
  void initState() {
    super.initState();
    _d.addListener(_changed);
    widget.seriesIndex?.addListener(_changed);
    unawaited(_d.loadMarks());
    if (!widget.offline) unawaited(_load());
    if (!widget.page) unawaited(_readExpanded());
  }

  @override
  void dispose() {
    _d.removeListener(_changed);
    widget.seriesIndex?.removeListener(_changed);
    _list.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _readExpanded() async {
    try {
      final v = (await SharedPreferences.getInstance()).getBool(MoHomeDaily.expandedKey) ?? false;
      if (mounted && v != _expanded) setState(() => _expanded = v);
    } catch (_) {}
  }

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);
    final v = _expanded;
    unawaited(SharedPreferences.getInstance().then((p) => p.setBool(MoHomeDaily.expandedKey, v)).catchError((_) => false));
  }

  Future<void> _load({bool refresh = false}) async {
    if (_list.loading) return;
    setState(() => _list.loading = true);
    final r = await _d.calendar(refresh: refresh);
    if (!mounted) return;
    setState(() => _list.apply(r, 0, false));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final s = _list;
    final todayW = moAiringToday(_d.now).weekday;
    final followOf = moFollowLookup(widget.seriesIndex);
    final offline = widget.offline;
    final local = widget.local;
    List<MoBgmCatalogItem> dayItems(int w) => offline ? (local?[w] ?? const []) : s.items.where((i) => i.airWeekday == w).toList();
    final counts = {for (var w = 1; w <= 7; w++) w: dayItems(w).length};
    // 联网时照 [moDailyOrder] 排；开关没开时 [local] 已经照今日放送排好（在看 → 想看 → 热度）。
    final items = offline ? dayItems(_weekday) : moDailyOrder(dayItems(_weekday), followOf);
    final noContent = !offline && s.items.isEmpty && s.error != null && !s.loading;
    final weekEmpty = offline && local != null && counts.values.every((n) => n == 0);
    final showCounts = offline ? local != null && !weekEmpty : s.loaded && s.items.isNotEmpty;
    final banner = offline || s.items.isEmpty ? null : MoCatalogUi.errorBanner(context, s.error, _d, onNetworkSettings: widget.onNetworkSettings);
    final updated = offline || noContent ? null : MoCatalogUi.updated(context, s, _d, () => unawaited(_load(refresh: true)));

    // 只写星期和部数，一样宽；今天那一片的星期两个字青色，悬停写「今天」。
    Widget chip(int w) {
      final today = w == todayW;
      final name = MoDiscoverText.weekdays[w - 1];
      final n = showCounts ? counts[w] : null;
      return MoFilterChip(
        key: ValueKey('mo-home-day-$w'),
        label: name,
        marked: today,
        width: MoHomeDaily.dayChipWidth,
        tooltip: today ? MoHomeCatalogText.today : null,
        semanticLabel: MoHomeCatalogText.daySemantics(name, today: today, count: n),
        selected: _weekday == w,
        onTap: () => setState(() => _weekday = w),
        count: n,
      );
    }

    Widget card(MoBgmCatalogItem i) => MoDiscoverCard(
          item: i,
          meta: (offline ? widget.localMeta?.call(_weekday, i) : null) ?? MoCatalogUi.cardMeta(i, MoDiscoverText.metaScoreEps(i.score, i.eps)),
          posters: widget.posters,
          subscribed: _d.subscribed(i.id),
          follow: followOf(i.id),
          onTap: () => widget.onOpen(i),
        );

    Widget errorBox() => Container(
          height: 224,
          decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
          child: MoCatalogUi.errorEmpty(context, s.error!, _d,
              retry: () => unawaited(_load(refresh: true)), onNetworkSettings: widget.onNetworkSettings, key: const ValueKey('mo-home-daily-error')),
        );

    Widget skeleton(double width) {
      final cols = MoCatalogUi.columns(width);
      final w = MoCatalogUi.cardWidth(width);
      return Wrap(spacing: MoCatalogUi.gap, children: [
        for (var i = 0; i < cols; i++) SizedBox(width: w, child: MoCatalogUi.skeletonCard()),
      ]);
    }

    if (widget.page) {
      return _page(context,
          chip: chip, card: card, items: items, updated: updated, banner: banner, noContent: noContent, errorBox: errorBox, weekEmpty: weekEmpty, skeleton: skeleton);
    }

    return Column(key: const ValueKey('mo-home-daily'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MoHomeSectionTitle(title: MoHomeCatalogText.daily, trailing: updated),
      const SizedBox(height: MoSpace.s5),
      if (noContent)
        // 连不上、也没有存下来的内容：这一块原地换成空状态。
        errorBox()
      else ...[
        if (banner != null) banner,
        Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [for (var w = 1; w <= 7; w++) chip(w)]),
        const SizedBox(height: MoSpace.s6),
        LayoutBuilder(builder: (context, box) {
          final cols = MoCatalogUi.columns(box.maxWidth);
          final w = MoCatalogUi.cardWidth(box.maxWidth);
          // 加载中：一行海报骨架。
          if (s.items.isEmpty) return skeleton(box.maxWidth);
          final shown = _expanded ? items : items.take(cols).toList();
          final dayName = _weekday == todayW ? MoHomeCatalogText.today : MoDiscoverText.weekdays[_weekday - 1];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FocusTraversalGroup(
              child: Wrap(spacing: MoCatalogUi.gap, runSpacing: MoSpace.s8, children: [
                for (final i in shown) SizedBox(width: w, child: card(i)),
              ]),
            ),
            const SizedBox(height: MoSpace.s5),
            Row(children: [
              Text(MoHomeCatalogText.dayTotal(dayName, items.length),
                  key: const ValueKey('mo-home-daily-total'), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
              if (items.length > cols) ...[
                const SizedBox(width: MoSpace.s4),
                MoButton(
                  key: const ValueKey('mo-home-daily-more'),
                  label: _expanded ? MoHomeCatalogText.collapse : MoHomeCatalogText.showAll,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: _toggleExpanded,
                ),
              ],
            ]),
          ]);
        }),
      ],
    ]);
  }

  /// 媒体库的每日放送页：页头「每日放送」；星期片那一排滚动时留在顶上；格子一行一行地建。
  Widget _page(
    BuildContext context, {
    required Widget Function(int) chip,
    required Widget Function(MoBgmCatalogItem) card,
    required List<MoBgmCatalogItem> items,
    required Widget? updated,
    required Widget? banner,
    required bool noContent,
    required Widget Function() errorBox,
    required bool weekEmpty,
    required Widget Function(double) skeleton,
  }) {
    final c = context.mo;
    final px = moContentPaddingX(context);
    final pad = EdgeInsets.symmetric(horizontal: px);
    final offline = widget.offline;
    final ready = offline ? widget.local != null : _list.items.isNotEmpty;
    const chipsHeight = 28.0 + MoSpace.s6;
    return CustomScrollView(key: const ValueKey('mo-air-page'), slivers: [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, 0),
        sliver: SliverToBoxAdapter(
          child: Column(key: const ValueKey('mo-home-daily'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (widget.leading != null) ...[widget.leading!, const SizedBox(height: MoSpace.s3)],
            SizedBox(
              height: 32,
              child: Row(children: [
                Text(MoHomeCatalogText.daily, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                if (offline) ...[
                  const SizedBox(width: MoSpace.s5),
                  Flexible(
                    child: Text(MoHomeCatalogText.followedOnly,
                        key: const ValueKey('mo-air-note'), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textTertiary)),
                  ),
                ],
                const Spacer(),
                if (updated != null) updated,
              ]),
            ),
            const SizedBox(height: MoSpace.s5),
            if (banner != null) banner,
          ]),
        ),
      ),
      if (noContent)
        SliverPadding(padding: pad, sliver: SliverToBoxAdapter(child: errorBox()))
      else ...[
        SliverPersistentHeader(
          pinned: true,
          delegate: _MoPinnedRow(
            height: chipsHeight,
            child: ColoredBox(
              key: const ValueKey('mo-air-days'),
              color: c.surfaceCanvas,
              child: Padding(
                padding: pad,
                child: Align(
                  alignment: Alignment.topLeft,
                  // 窄窗口放不下七片时横着滚，不换行（这一排的高度固定）。
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (var w = 1; w <= 7; w++) ...[if (w > 1) const SizedBox(width: MoSpace.s3), chip(w)],
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (weekEmpty)
          SliverToBoxAdapter(child: widget.emptyWeek ?? const SizedBox.shrink())
        else if (!ready)
          SliverPadding(
            padding: pad,
            sliver: SliverLayoutBuilder(builder: (context, box) => SliverToBoxAdapter(child: offline ? const SizedBox.shrink() : skeleton(box.crossAxisExtent))),
          )
        else if (items.isEmpty)
          SliverPadding(
            padding: pad,
            sliver: SliverToBoxAdapter(
              child: SizedBox(
                height: 40,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(MoHomeCatalogText.dayNone(MoDiscoverText.weekdays[_weekday - 1]),
                      key: const ValueKey('mo-air-day-none'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(px, 0, px, MoSpace.s11),
            sliver: SliverLayoutBuilder(builder: (context, box) {
              final cols = MoCatalogUi.columns(box.crossAxisExtent);
              final w = MoCatalogUi.cardWidth(box.crossAxisExtent);
              final rows = (items.length + cols - 1) ~/ cols;
              return SliverList.builder(
                itemCount: rows,
                itemBuilder: (context, row) {
                  final from = row * cols, to = math.min(from + cols, items.length);
                  return Padding(
                    padding: EdgeInsets.only(bottom: row == rows - 1 ? 0 : MoSpace.s8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (var k = from; k < to; k++) ...[if (k > from) const SizedBox(width: MoCatalogUi.gap), SizedBox(width: w, child: card(items[k]))],
                    ]),
                  );
                },
              );
            }),
          ),
      ],
    ]);
  }
}

class _MoPinnedRow extends SliverPersistentHeaderDelegate {
  _MoPinnedRow({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_MoPinnedRow old) => true;
}

/// 分类浏览的入口：五行筛选片（季度、类型、原作、制作公司、标签），点了进分类浏览页、
/// 那一项已经选好；右边「全部番剧 ›」。都是本机就有的内容，不联网也显示：制作公司用本机存下的名单（[MoDiscover.commonStudios]），
/// 一次都没取到过时这一行不出。
class MoHomeBrowseEntry extends StatelessWidget {
  const MoHomeBrowseEntry({super.key, required this.now, required this.onBrowse, this.studios = const []});

  final DateTime now;
  final ValueChanged<MoBrowseRoute> onBrowse;

  /// 常见制作公司（摩多服务每次导入时挑的十家）。
  final List<MoCredit> studios;

  /// 季度那一行：本季新番（今年这个季度、TV 和 WEB），往前三个季度，再往前三年。
  static List<(String, MoBrowseRoute)> seasonChips(DateTime now) {
    final current = MoSeason.of(now);
    final out = <(String, MoBrowseRoute)>[
      (MoHomeCatalogText.thisSeason, MoBrowseRoute(cats: const ['tv', 'web'], year: current.year, quarter: current.index)),
    ];
    var s = current;
    for (var i = 0; i < 3; i++) {
      s = s.previous;
      out.add((MoHomeCatalogText.quarter(s.year, s.index), MoBrowseRoute(year: s.year, quarter: s.index)));
    }
    for (var y = now.year - 1; y >= now.year - 3; y--) {
      out.add((MoHomeCatalogText.year(y), MoBrowseRoute(year: y)));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    Widget row(String label, List<(String, MoBrowseRoute)> chips, String keyPrefix) => Padding(
          padding: const EdgeInsets.only(top: MoSpace.s4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 64,
              height: 32,
              child: Align(alignment: Alignment.centerLeft, child: Text(label, style: MoText.caption.copyWith(color: c.textTertiary))),
            ),
            Expanded(
              child: Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
                for (var i = 0; i < chips.length; i++)
                  MoFilterChip(key: ValueKey('$keyPrefix-$i'), label: chips[i].$1, selected: false, onTap: () => onBrowse(chips[i].$2)),
              ]),
            ),
          ]),
        );
    return Column(key: const ValueKey('mo-home-browse'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MoHomeSectionTitle(
        title: MoHomeCatalogText.browse,
        trailing: MoButton(
          key: const ValueKey('mo-home-browse-all'),
          label: '${MoHomeCatalogText.allSubjects} ›',
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => onBrowse(const MoBrowseRoute()),
        ),
      ),
      const SizedBox(height: MoSpace.s2),
      row(MoHomeCatalogText.rowSeason, seasonChips(now), 'mo-home-browse-season'),
      row(MoHomeCatalogText.rowType, [
        for (final cat in MoDiscoverCat.values)
          if (cat != MoDiscoverCat.all) (cat.label, MoBrowseRoute(cats: [cat.name])),
      ], 'mo-home-browse-type'),
      row(MoHomeCatalogText.rowSource, [
        for (final e in moSourceTypeNames.entries)
          if (e.key != 'other') (e.value, MoBrowseRoute(sourceType: e.key)),
      ], 'mo-home-browse-source'),
      if (studios.isNotEmpty)
        row(MoHomeCatalogText.rowStudio, [for (final s in studios) (s.displayName, MoBrowseRoute(studio: s))], 'mo-home-browse-studio'),
      row(MoHomeCatalogText.rowTag, [for (final t in MoDiscoverText.commonTags) (t, MoBrowseRoute(tags: [t]))], 'mo-home-browse-tag'),
    ]);
  }
}

/// 首页上番剧目录的那几块。番剧目录的联网开关没开时只给「开启」那张卡片，其余都是 null：
/// 首页一个请求都不发（全新安装、默认设置下启动没有任何外部请求）。
typedef MoHomeCatalogParts = ({Widget? search, Widget? results, Widget? daily, Widget? browse, Widget? offCard});

MoHomeCatalogParts moHomeCatalogParts({
  required MoDiscoverSettings settings,
  required MoDiscover discover,
  required MoDiscoverPosters posters,
  MoSeriesIndex? seriesIndex,
  MoNav? nav,
  String? query,
  bool libraryEmpty = false,
  VoidCallback? onNetworkSettings,
}) {
  if (!settings.loaded) return (search: null, results: null, daily: null, browse: null, offCard: null);
  if (!settings.enabled) {
    return (search: null, results: null, daily: null, browse: null, offCard: MoHomeOffCard(settings: settings, primary: !libraryEmpty));
  }
  void open(MoBgmCatalogItem item, String back) => nav?.go(MoRoute.subject(item, back: back));
  return (
    search: MoHomeSearch(query: query),
    results: query == null
        ? null
        : MoHomeSearchResults(
            key: ValueKey('mo-home-results-$query'),
            query: query,
            discover: discover,
            posters: posters,
            seriesIndex: seriesIndex,
            onNetworkSettings: onNetworkSettings,
            onOpen: (i) => open(i, MoHomeCatalogText.backSearch),
          ),
    daily: MoHomeDaily(
        discover: discover,
        posters: posters,
        seriesIndex: seriesIndex,
        onNetworkSettings: onNetworkSettings,
        onOpen: (i) => open(i, MoHomeCatalogText.backHome)),
    browse: ListenableBuilder(
      listenable: discover,
      builder: (context, _) {
        unawaited(discover.loadStudios(fetch: false));
        return MoHomeBrowseEntry(now: discover.now, studios: discover.commonStudios, onBrowse: (r) => nav?.go(r));
      },
    ),
    offCard: null,
  );
}

/// 首页的搜索结果：一行「「搜索词」 · N 部」，下面一部一行；名字后面的灰色标签先是追番状态，
/// 再是「已订阅」。
class MoHomeSearchResults extends StatefulWidget {
  const MoHomeSearchResults(
      {super.key, required this.query, required this.discover, required this.posters, this.seriesIndex, required this.onOpen, this.onNetworkSettings});

  final String query;
  final MoDiscover discover;
  final MoDiscoverPosters posters;
  final MoSeriesIndex? seriesIndex;
  final ValueChanged<MoBgmCatalogItem> onOpen;
  final VoidCallback? onNetworkSettings;

  @override
  State<MoHomeSearchResults> createState() => _MoHomeSearchResultsState();
}

class _MoHomeSearchResultsState extends State<MoHomeSearchResults> {
  final _list = MoCatalogList();
  String? _searched;

  MoDiscover get _d => widget.discover;

  @override
  void initState() {
    super.initState();
    _d.addListener(_changed);
    widget.seriesIndex?.addListener(_changed);
    unawaited(_d.loadMarks());
    unawaited(_run());
  }

  @override
  void didUpdateWidget(MoHomeSearchResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) unawaited(_run());
  }

  @override
  void dispose() {
    _d.removeListener(_changed);
    widget.seriesIndex?.removeListener(_changed);
    _list.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _run({bool more = false, bool refresh = false}) async {
    final q = widget.query.trim();
    if (q.isEmpty) return;
    if (!more && _searched != q) _list.reset();
    setState(() {
      _searched = q;
      _list.loading = true;
    });
    final page = more ? _list.page + 1 : 0;
    final r = await _d.find(q, page: page, refresh: refresh);
    if (!mounted || _searched != q) return;
    setState(() => _list.apply(r, page, more));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final s = _list;
    final q = widget.query.trim();
    final followOf = moFollowLookup(widget.seriesIndex);
    final Widget body;
    if (s.items.isEmpty && s.error != null && !s.loading) {
      body = SizedBox(height: 320, child: MoCatalogUi.errorEmpty(context, s.error!, _d, retry: () => unawaited(_run(refresh: true)), onNetworkSettings: widget.onNetworkSettings));
    } else if (s.items.isEmpty && (s.loading || !s.loaded)) {
      body = Column(children: [
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: MoSpace.s4),
            child: Row(children: [
              SizedBox(width: 56, child: MoSkeleton(aspectRatio: 2 / 3, radius: MoRadius.sm)),
              SizedBox(width: MoSpace.s6),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [MoSkeleton(height: 14, width: 200), SizedBox(height: MoSpace.s3), MoSkeleton(height: 12, width: 120)])),
            ]),
          ),
      ]);
    } else if (s.items.isEmpty) {
      body = SizedBox(
        height: 320,
        child: Center(
          key: const ValueKey('mo-disc-search-empty'),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.search_off_rounded, size: 40, color: c.textTertiary),
            const SizedBox(height: MoSpace.s6),
            Text(MoDiscoverText.searchEmpty(q), style: MoText.title.copyWith(color: c.textPrimary)),
            const SizedBox(height: MoSpace.s3),
            Text(MoDiscoverText.searchEmptyHint, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ]),
        ),
      );
    } else {
      final banner = MoCatalogUi.errorBanner(context, s.error, _d, onNetworkSettings: widget.onNetworkSettings);
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (banner != null) banner,
        for (final i in s.items)
          MoDiscoverSearchRow(
            item: i,
            query: q,
            posters: widget.posters,
            subscribed: _d.subscribed(i.id),
            follow: followOf(i.id),
            onMikan: _d.onMikan(i.id),
            onTap: () => widget.onOpen(i),
          ),
        MoCatalogUi.moreFooter(context, s, () => unawaited(_run(more: true)), step: 20),
      ]);
    }
    return Column(key: const ValueKey('mo-home-results'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 还在搜、没搜成时不写「0 部」。
      Text(s.loaded && s.error == null ? MoDiscoverText.searchLine(q, s.total) : MoDiscoverText.searchQuery(q),
          key: const ValueKey('mo-disc-search-line'), style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
      const SizedBox(height: MoSpace.s5),
      body,
    ]);
  }
}

/// 首页页头的搜索框：占位字写出搜的是哪里；搜全部番剧，按 Enter 才搜，结果是一个路由（首页的搜索结果，
/// 进历史）。清除键或 `Esc` 清掉搜索词，回到搜索以前的样子。`Ctrl F` 把焦点放进来。
class MoHomeSearch extends StatefulWidget {
  const MoHomeSearch({super.key, this.query});

  /// 正在看的搜索结果的搜索词（填在框里）。
  final String? query;

  @override
  State<MoHomeSearch> createState() => _MoHomeSearchState();
}

class _MoHomeSearchState extends State<MoHomeSearch> {
  late final _text = TextEditingController(text: widget.query ?? '');
  final _focus = FocusNode(debugLabel: 'mo-home-search');

  @override
  void didUpdateWidget(MoHomeSearch old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _text.text = widget.query ?? '';
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final q = _text.text.trim();
    if (q.isEmpty) return;
    MoNav.maybeOf(context)?.go(MoRoute.home(query: q));
  }

  void _clear() {
    _text.clear();
    setState(() {});
    if (widget.query != null) MoNav.maybeOf(context)?.replace(const MoRoute.home());
  }

  @override
  Widget build(BuildContext context) => MoPageSearchRegistration(
        focusNode: _focus,
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _clear},
          child: MoTextInput(
            key: const ValueKey('mo-home-search'),
            controller: _text,
            focusNode: _focus,
            hint: MoDiscoverText.searchHint,
            icon: Icons.search_rounded,
            onSubmitted: (_) => _submit(),
            onChanged: (_) => setState(() {}),
            trailing: _text.text.isEmpty && widget.query == null
                ? null
                : MoIconButton(
                    key: const ValueKey('mo-home-search-clear'),
                    icon: Icons.close_rounded,
                    tooltip: MoDiscoverText.clear,
                    small: true,
                    onTap: _clear,
                  ),
          ),
        ),
      );
}
