import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/mo_discover_catalog.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/people/mo_people_pages.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 文案。
abstract final class MoDiscoverText {
  /// 「找番」不再是一个地方：这一页是首页下面的「分类浏览」。
  static const title = '分类浏览';
  static const backHome = '首页';
  static const backSearch = '搜索结果';
  static const back = '返回';
  /// 搜索框的占位字写出搜的是哪里。
  static String get searchHint => moWithName('在', MoNet.instance.sourceName, '搜索番剧');
  static const tabDaily = '每日放送';
  static const tabSeason = '本季新番';
  static const tabBrowse = '分类';
  static const refresh = '刷新';
  static const clear = '清除';
  static String updated(String ago) => '${MoNet.instance.sourceName} · $ago更新';
  static const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static String seasonLine(int year, int month, String cat, int n, String sort) => '$year 年 $month 月 · $cat · $n 部 · 按$sort';
  static const otherSeasons = '其他季度';
  static const seasonEmpty = '这一季还没有条目';
  static const year = '年份';
  static const allYears = '全部';
  static const quarter = '季度';
  static const fullYear = '全年';
  static const quarterLabels = ['1 月', '4 月', '7 月', '10 月'];
  static const tags = '标签';
  static const anyTag = '不限';
  static const sort = '排序';
  static const sortRank = '排名';
  static const sortDate = '日期';
  static const sortOnlyRank = '按标签筛选时只能按排名';
  static const sortOnlyRankSource = '按原作筛选时只能按排名';
  // 来源是 Bangumi 官方时按制作公司浏览：列这家公司参与的动画，没有评分、标签和原作。
  static const sortOnlyDateStudio = '按制作公司筛选时只能按日期';
  static const sourceOffStudio = '按制作公司筛选时不能再选原作';
  static const tagsOffStudio = '按制作公司筛选时不能再选标签';
  static const source = '原作';
  static const studio = '制作公司';
  static const anyValue = '不限';
  static const commonStudios = '常见';
  static const novelNote = '含轻小说改';
  static const otherSourceNote = '动画改、影视改';
  static String count(int n) => '$n 部';
  static const tagInput = '输入标签';
  static String tagsPicked(int n) => '已选 $n 个，最多 3 个';
  // 原创、漫画改这几个由「原作」筛选，不放在常用标签里。
  static const commonTags = ['日常', '治愈', '搞笑', '恋爱', '校园', '奇幻', '科幻', '战斗', '悬疑', '运动', '音乐', '美食', '职场', '历史'];
  static String shown(int n, int total) => '已显示 $n / $total 部';
  static String showMore(int n) => '再显示 $n 部';
  static const browseEmpty = '没有符合条件的番剧';
  static const clearFilters = '清除筛选';
  static String metaScoreEps(double? score, int eps) =>
      [if (score != null && score > 0) '${score.toStringAsFixed(1)} 分', if (eps > 0) '$eps 集'].join(' · ');
  static String metaScoreMonth(double? score, String? date) => [
        if (score != null && score > 0) '${score.toStringAsFixed(1)} 分',
        if (date != null && date.length >= 7) '${date.substring(0, 4)} 年 ${int.tryParse(date.substring(5, 7)) ?? ''} 月',
      ].join(' · ');
  static const subscribed = '已订阅';
  static String searchLine(String q, int n) => '「$q」 · $n 部';
  static String searchQuery(String q) => '「$q」';
  static String ratingCount(int n) => '${_thousands(n)} 人评分';
  static const noRating = '暂无评分';
  static String searchEmpty(String q) => '没有找到「$q」';
  static const searchEmptyHint = '可换成原名或更短的关键词';
  static String everyWeek(int weekday) => '每${weekdays[weekday - 1]}';
  static const onMikan = '蜜柑计划收录';

  // 成人向；署名在 `MoPeopleText`（`MoCreditFooter`）。
  static const adult = '成人向';
  static String get offTitle => moWithName('找番需要连接', MoNet.instance.sourceName);
  static const offBody = '只发送筛选条件和搜索词';
  static const offEnable = '开启';
  static String unreachable(String host) => '连不上 $host，可能需要代理';
  static String unreachableTitle(String host) => '连不上 $host';
  static const maybeProxy = '可能需要代理';
  static String httpError(int status) => moWithName('', MoNet.instance.sourceName, '返回错误（$status）');

  // 摩多服务所有地址都连不上：不写「可能需要代理」。
  static const moduoUnreachable = '连不上摩多服务，可在设置 → 在线服务里更换来源';
  static const moduoUnreachableTitle = '连不上摩多服务';
  static const moduoUnreachableBody = '可在设置 → 在线服务里更换来源';
  static String tooFast(int minutes) => '请求过于频繁，$minutes 分钟后重试';
  static const retry = '重试';

  static String ago(DateTime t, DateTime now) {
    final d = now.difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24) return '${d.inHours} 小时前';
    return '${d.inDays} 天前';
  }

  static String _thousands(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}

/// 分类浏览页（原来找番的「分类」页签）：不分栏，最上面「← 首页」，页头标题、搜索框（和首页同一个，
/// 按 Enter 去首页的搜索结果）、更新时间和刷新；下面一行筛选（类型可以多选、年份、季度、标签、部数、排序）、
/// 海报格子、「再显示 50 部」。番剧详情页盖在列表上面，列表不拆掉，回来时筛选和滚动位置都还在。
class MoDiscoverPage extends StatefulWidget {
  const MoDiscoverPage({
    super.key,
    this.discover,
    this.posters,
    this.active = true,
    this.onOpenLibrary,
    this.onOpenSubscription,
    this.onNetworkSettings,
    this.onOpenDownloads,
    this.versions,
    this.seriesIndex,
    this.route,
    this.controlled = false,
  });

  /// 外框里（[controlled]）这一页跟着路由走：[MoSubjectRoute] 是番剧详情页，[MoBrowseRoute] 是分类浏览
  /// （带着首页点的那一项）；null 时（路由画在别的页上）不动。
  final MoRoute? route;

  /// 在外框里：打开番剧、搜索、番剧页的「←」都经 [MoNav] 走，进历史。测试里单独用这一页时是 false，
  /// 番剧页在页内切换。
  final bool controlled;

  final MoDiscover? discover;
  final MoDiscoverPosters? posters;

  /// 卡片左上角的追番状态从这里查；外框里是 [MoSeriesIndex.instance]，null 时不出这个标记。
  final MoSeriesIndex? seriesIndex;

  /// 这一页现在显示着（第一次显示时才去取数据）。
  final bool active;
  final ValueChanged<int>? onOpenLibrary;
  final ValueChanged<String>? onOpenSubscription;
  final VoidCallback? onNetworkSettings;

  /// 去下载页（版本表的提示条「查看」、「粘贴 RSS」）。
  final VoidCallback? onOpenDownloads;

  /// 版本表的数据（测试注入）；默认 [MoDiscoverVersions.instance]。
  final MoDiscoverVersions? versions;

  @override
  State<MoDiscoverPage> createState() => _MoDiscoverPageState();
}

class _MoDiscoverPageState extends State<MoDiscoverPage> {
  MoDiscover get _d => widget.discover ?? MoDiscover.instance;
  MoDiscoverPosters get _posters => widget.posters ?? MoDiscoverPosters.instance;
  MoDiscoverSettings get _settings => _d.settings;

  final _browse = MoCatalogList();

  // 筛选。类型可以多选；「全部」和另外四个互斥。
  Set<MoDiscoverCat> _cats = {MoDiscoverCat.all};
  int? _year;
  int? _quarter;
  String _sort = 'rank';
  List<String> _tags = const [];

  final _query = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'mo-disc-search');
  MoBgmCatalogItem? _open;

  /// 番剧页最上面「← …」写的（路由带来的；页内打开时是「分类浏览」）。
  String? _openBack;

  /// 番剧页进来时停在哪个页签（路由带的）。
  MoSeriesTab? _openTab;

  /// 原作类型、制作公司两个筛选。
  String? _sourceType;
  MoCredit? _studio;

  /// 列表最上面「← …」：从番剧页点进来时写番名（后退回去）；null 是「← 首页」。
  String? _browseBack;

  /// 盖在列表上面的人物页、角色页。
  MoPeopleRef? _people;
  bool _started = false;

  MoNav? get _nav => widget.controlled ? MoNav.maybeOf(context) : null;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_changed);
    _d.addListener(_changed);
    widget.seriesIndex?.addListener(_changed);
    widget.seriesIndex?.attach();
    if (!_settings.loaded) unawaited(_settings.load().then((_) => _maybeStart()));
    _followRoute(null);
    _maybeStart();
  }

  /// 上一次照着显示的分类浏览路由（[_followRoute]）。
  MoBrowseRoute? _browseRoute;

  /// 外框换了路由：照着显示。带筛选的分类浏览路由换掉筛选重新取；番剧页盖在列表上面。
  void _followRoute(MoRoute? old) {
    final route = widget.route;
    if (route == null || route == old) return;
    switch (route) {
      case MoSubjectRoute(:final item, :final back, :final tab):
        _open = item;
        _openBack = back;
        _openTab = tab;
        _people = null;
      case MoPeopleRoute(:final ref):
        _open = null;
        _people = ref;
      case final MoBrowseRoute r:
        _open = null;
        _people = null;
        _browseBack = r.back;
        final cats = {for (final n in r.cats) ...MoDiscoverCat.values.where((c) => c.name == n)};
        final next = cats.isEmpty ? {MoDiscoverCat.all} : cats;
        final changed = !setEquals(next, _cats) ||
            r.year != _year ||
            r.quarter != _quarter ||
            !listEquals(r.tags, _tags) ||
            r.sourceType != _sourceType ||
            r.studio != _studio;
        // 从番剧页、人物页后退回到刚才那个分类浏览时不重取（列表、滚动位置、页里改过的筛选都还在）。从番剧页点季度、
        // 原作、制作公司进来的是新的路由，照常换筛选。
        final returning = (old is MoSubjectRoute || old is MoPeopleRoute) && r == _browseRoute && _browse.items.isNotEmpty;
        _browseRoute = r;
        if (changed && !returning) {
          _cats = next;
          _year = r.year;
          _quarter = r.year == null ? null : r.quarter;
          _sourceType = r.sourceType;
          _studio = r.studio;
          _tags = r.tags.take(3).toList();
          if (_tags.isNotEmpty) _sort = 'rank';
          _browse.reset();
          if (_started) unawaited(Future.microtask(_load));
        }
      default:
        break;
    }
  }

  @override
  void didUpdateWidget(MoDiscoverPage old) {
    super.didUpdateWidget(old);
    if (old.seriesIndex != widget.seriesIndex) {
      old.seriesIndex?.removeListener(_changed);
      widget.seriesIndex?.addListener(_changed);
      widget.seriesIndex?.attach();
    }
    if (old.route != widget.route) setState(() => _followRoute(old.route));
    _maybeStart();
  }

  /// 这部番的追番状态（没有标记的是 [MoCollection.none]，不出标记）。
  int _followOf(int subjectId) => widget.seriesIndex?.entryOf(subjectId)?.collection ?? 0;

  @override
  void dispose() {
    _settings.removeListener(_changed);
    _d.removeListener(_changed);
    widget.seriesIndex?.removeListener(_changed);
    _browse.dispose();
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _maybeStart();
  }

  void _maybeStart() {
    if (_started || !widget.active || !_settings.loaded || !_settings.enabled) return;
    _started = true;
    unawaited(_d.loadMarks());
    unawaited(_d.loadStudios());
    unawaited(_load());
  }

  Future<void> _load({bool refresh = false, bool more = false}) async {
    final s = _browse;
    if (s.loading) return;
    if (s.loaded && !refresh && !more) return;
    setState(() => s.loading = true);
    final page = more ? s.page + 1 : 0;
    final r = await _d.browse(
        cats: _cats.toList(),
        year: _year,
        quarter: _year == null ? null : _quarter,
        sort: _sortNow,
        tags: _tags,
        page: page,
        refresh: refresh,
        studio: _studio,
        sourceType: _sourceType);
    if (!mounted) return;
    setState(() => s.apply(r, page, more));
  }

  /// 只能按排名：选了标签，或来源是 Bangumi 官方时选了原作（走官方的搜索接口）。
  bool get _rankOnly => !_studioOnly && (_tags.isNotEmpty || (_sourceType != null && !MoNet.instance.sourceIsModuo));

  /// 来源是 Bangumi 官方时选了制作公司：列的是这家公司参与的动画（人物的参与作品），没有评分、标签、原作，
  /// 只能按日期排，原作和标签不能再选。
  bool get _studioOnly => _studio != null && !MoNet.instance.sourceIsModuo;

  String get _sortNow => _studioOnly ? 'date' : (_rankOnly ? 'rank' : _sort);

  void _setFilters(void Function() change) {
    setState(() {
      change();
      _browse.reset();
    });
    unawaited(_load());
  }

  /// 点一个类型：「全部」和另外四个互斥；四个都松开时回到「全部」。
  void _toggleCat(MoDiscoverCat cat) => _setFilters(() {
        if (cat == MoDiscoverCat.all) {
          _cats = {MoDiscoverCat.all};
          return;
        }
        final next = {..._cats}..remove(MoDiscoverCat.all);
        if (!next.remove(cat)) next.add(cat);
        _cats = next.isEmpty ? {MoDiscoverCat.all} : next;
      });

  /// 按 Enter 搜：去首页的搜索结果（分类浏览页的页头是同一个搜索框）。
  void _submitSearch() {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    MoNav.maybeOf(context)?.go(MoRoute.home(query: q));
    _query.clear();
    setState(() {});
  }

  /// 打开一部番：外框里进历史（番剧详情页是一个路由），不然页内换掉。
  void _openItem(MoBgmCatalogItem item) {
    final nav = _nav;
    if (nav != null) {
      nav.go(MoRoute.subject(item, back: MoDiscoverText.title));
      return;
    }
    setState(() {
      _open = item;
      _openBack = MoDiscoverText.title;
      _openTab = null;
    });
  }

  /// 「原作」下拉。来源是 Bangumi 官方时没有「其他」（官方标签搜不了「动画改或影视改」）。
  Widget _sourceSelect() {
    final moduo = MoNet.instance.sourceIsModuo;
    final off = _studioOnly;
    return Tooltip(
      message: off ? MoDiscoverText.sourceOffStudio : '',
      child: MoSelect<String?>(
        key: const ValueKey('mo-disc-source'),
        value: off ? null : _sourceType,
        semanticLabel: MoDiscoverText.source,
        prefix: MoDiscoverText.source,
        menuMinWidth: 200,
        options: [
          const MoSelectOption(null, MoDiscoverText.anyValue),
          for (final e in moSourceTypeNames.entries)
            if (e.key != 'other' || moduo)
              MoSelectOption(e.key, e.value,
                  description: e.key == 'novel' ? MoDiscoverText.novelNote : (e.key == 'other' ? MoDiscoverText.otherSourceNote : null)),
        ],
        onChanged: off ? null : (v) => _setFilters(() => _sourceType = v),
      ),
    );
  }

  /// 「制作公司」下拉：不限、从番剧页带进来的那家（不在常见里时）、「常见」一组。v1 不能按名字搜。常见名单一次都没取到
  /// 而且没带进来公司时不出这个下拉。
  Widget? _studioSelect() {
    final common = _d.commonStudios;
    final picked = _studio;
    String keyOf(MoCredit c) => c.id != null ? '#${c.id}' : c.name;
    final inCommon = picked != null && common.any((c) => keyOf(c) == keyOf(picked));
    if (common.isEmpty && picked == null) return null;
    final byKey = {for (final c in common) keyOf(c): c, if (picked != null) keyOf(picked): picked};
    return MoSelect<String?>(
      key: const ValueKey('mo-disc-studio'),
      value: picked == null ? null : keyOf(picked),
      semanticLabel: MoDiscoverText.studio,
      prefix: MoDiscoverText.studio,
      menuMinWidth: 248,
      options: [
        const MoSelectOption(null, MoDiscoverText.anyValue),
        if (picked != null && !inCommon) MoSelectOption(keyOf(picked), picked.displayName),
        for (final (i, c) in common.indexed) MoSelectOption(keyOf(c), c.displayName, groupTitle: i == 0 ? MoDiscoverText.commonStudios : null),
      ],
      onChanged: (v) => _setFilters(() {
        _studio = v == null ? null : byKey[v];
        // 官方来源选了公司以后原作、标签不再生效，清掉，免得下拉上还写着值。
        if (_studioOnly) {
          _sourceType = null;
          _tags = const [];
        }
      }),
    );
  }

  /// 番剧页的「←」：外框里退回上一步（和标题栏的后退一样）。
  void _closeItem() {
    final nav = _nav;
    if (nav != null) {
      if (nav.canGoBack) {
        nav.back();
      } else {
        nav.go(const MoRoute.browse());
      }
      return;
    }
    setState(() => _open = null);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final open = _open;
    // 全应用唯一的番剧详情页；最上面「← …」回到原来的地方。盖在列表上面，
    // 列表不拆掉：回来时筛选、滚动位置都还在。
    final list = _list(context);
    final people = _people;
    if (people != null) {
      // 人物页、角色页同样盖在列表上面。
      return Stack(fit: StackFit.expand, children: [
        Offstage(child: TickerMode(enabled: false, child: ExcludeFocus(child: list))),
        MoPeoplePage(key: ValueKey('mo-disc-people-$people'), ref: people, discover: _d, posters: _posters, seriesIndex: widget.seriesIndex, onBack: _closeItem),
      ]);
    }
    if (open == null) return list;
    return Stack(fit: StackFit.expand, children: [
      Offstage(child: TickerMode(enabled: false, child: ExcludeFocus(child: list))),
      MoSeriesPage(
        key: ValueKey('mo-disc-subject-${open.id}'),
        item: open,
        discover: _d,
        posters: _posters,
        onBack: _closeItem,
        backLabel: _openBack ?? MoDiscoverText.back,
        initialTab: _openTab,
        onOpenSubscription: widget.onOpenSubscription,
        onOpenDownloads: widget.onOpenDownloads,
        onNetworkSettings: widget.onNetworkSettings,
        versions: widget.versions,
      ),
    ]);
  }

  Widget _list(BuildContext context) {
    const layout = MoSize.layout;
    return Padding(
      padding: EdgeInsets.fromLTRB(moContentPaddingX(context), layout.contentPaddingTop, moContentPaddingX(context), 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MoButton(
            key: const ValueKey('mo-disc-back-home'),
            label: _browseBack ?? MoDiscoverText.backHome,
            icon: Icons.arrow_back_rounded,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () {
              final nav = MoNav.maybeOf(context);
              // 从番剧页点资料进来的：回到番剧页（原来的页签和滚动位置）；别的回首页。
              if (_browseBack != null && nav != null && nav.canGoBack) return nav.back();
              nav?.go(const MoRoute.home());
            },
          ),
        ),
        const SizedBox(height: MoSpace.s3),
        _head(context),
        if (!_settings.loaded)
          const SizedBox.shrink()
        else if (!_settings.enabled)
          Expanded(child: _off(context))
        else ...[
          const SizedBox(height: MoSpace.s5),
          Expanded(child: _browseBody(context)),
        ],
      ]),
    );
  }

  Widget _head(BuildContext context) {
    final c = context.mo;
    final enabled = _settings.loaded && _settings.enabled;
    return Row(children: [
      Text(MoDiscoverText.title, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
      if (enabled) ...[
        const SizedBox(width: MoSpace.s8),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: MoPageSearchRegistration(
                focusNode: _searchFocus,
                child: CallbackShortcuts(
                  bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => setState(_query.clear)},
                  child: MoTextInput(
                    key: const ValueKey('mo-disc-search'),
                    controller: _query,
                    focusNode: _searchFocus,
                    hint: MoDiscoverText.searchHint,
                    icon: Icons.search_rounded,
                    onSubmitted: (_) => _submitSearch(),
                    onChanged: (_) => setState(() {}),
                    trailing: _query.text.isEmpty
                        ? null
                        : MoIconButton(
                            key: const ValueKey('mo-disc-search-clear'),
                            icon: Icons.close_rounded,
                            tooltip: MoDiscoverText.clear,
                            small: true,
                            onTap: () => setState(_query.clear),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: MoSpace.s5),
        MoCatalogUi.updated(context, _browse, _d, () => unawaited(_load(refresh: true))),
      ],
    ]);
  }

  Widget _off(BuildContext context) {
    final c = context.mo;
    return Center(
      key: const ValueKey('mo-disc-off'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.explore_outlined, size: 48, color: c.textTertiary),
          const SizedBox(height: MoSpace.s6),
          Text(MoDiscoverText.offTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoDiscoverText.offBody, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s7),
          MoButton(
            key: const ValueKey('mo-disc-enable'),
            label: MoDiscoverText.offEnable,
            kind: MoButtonKind.primary,
            onTap: () => unawaited(_settings.setEnabled(true)),
          ),
        ]),
      ),
    );
  }

  Widget _chip(String key, String label, bool selected, VoidCallback onTap, {int? count}) =>
      MoFilterChip(key: ValueKey(key), label: label, selected: selected, onTap: onTap, count: count);

  Widget _skeletonGrid() => LayoutBuilder(builder: (context, box) {
        final cols = MoCatalogUi.columns(box.maxWidth);
        final w = MoCatalogUi.cardWidth(box.maxWidth);
        return SingleChildScrollView(
          child: Wrap(spacing: MoCatalogUi.gap, runSpacing: MoSpace.s8, children: [
            for (var i = 0; i < cols * 2; i++) SizedBox(width: w, child: MoCatalogUi.skeletonCard()),
          ]),
        );
      });

  Widget _grid(BuildContext context, MoCatalogList s, List<MoBgmCatalogItem> items, String Function(MoBgmCatalogItem) meta, {Widget? footer}) {
    return LayoutBuilder(builder: (context, box) {
      final w = MoCatalogUi.cardWidth(box.maxWidth);
      return SingleChildScrollView(
        controller: s.scroll,
        padding: const EdgeInsets.only(bottom: MoSpace.s9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FocusTraversalGroup(
            child: Wrap(spacing: MoCatalogUi.gap, runSpacing: MoSpace.s8, children: [
              for (final i in items)
                SizedBox(
                  width: w,
                  child: MoDiscoverCard(
                    item: i,
                    meta: meta(i),
                    posters: _posters,
                    subscribed: _d.subscribed(i.id),
                    follow: _followOf(i.id),
                    onTap: () => _openItem(i),
                  ),
                ),
            ]),
          ),
          if (footer != null) footer,
        ]),
      );
    });
  }

  Widget _browseBody(BuildContext context) {
    final c = context.mo;
    final s = _browse;
    final now = _d.now;
    final Widget content;
    if (s.items.isEmpty && s.error != null && !s.loading) {
      content = MoCatalogUi.errorEmpty(context, s.error!, _d, retry: () => unawaited(_load(refresh: true)), onNetworkSettings: widget.onNetworkSettings);
    } else if (s.items.isEmpty && (s.loading || !s.loaded)) {
      content = _skeletonGrid();
    } else if (s.items.isEmpty) {
      content = Center(
        key: const ValueKey('mo-disc-browse-empty'),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(MoDiscoverText.browseEmpty, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s6),
          MoButton(
            label: MoDiscoverText.clearFilters,
            onTap: () => _setFilters(() {
              _cats = {MoDiscoverCat.all};
              _year = null;
              _quarter = null;
              _tags = const [];
              _sourceType = null;
              _studio = null;
            }),
          ),
        ]),
      );
    } else {
      final banner = MoCatalogUi.errorBanner(context, s.error, _d, onNetworkSettings: widget.onNetworkSettings);
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (banner != null) banner,
        Expanded(
          child: _grid(context, s, s.items, (i) => MoCatalogUi.cardMeta(i, MoDiscoverText.metaScoreMonth(i.score, i.date)),
              footer: MoCatalogUi.moreFooter(context, s, () => unawaited(_load(more: true)))),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: MoSpace.s6),
        child: Row(children: [
          Expanded(
            child: Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final cat in MoDiscoverCat.values) _chip('mo-disc-cat-${cat.name}', cat.label, _cats.contains(cat), () => _toggleCat(cat)),
              Container(width: 1, height: 20, color: c.borderSubtle, margin: const EdgeInsets.symmetric(horizontal: MoSpace.s3)),
              MoSelect<int?>(
                key: const ValueKey('mo-disc-year'),
                value: _year,
                semanticLabel: MoDiscoverText.year,
                prefix: MoDiscoverText.year,
                options: [
                  const MoSelectOption(null, MoDiscoverText.allYears),
                  for (var y = now.year; y >= 1980; y--) MoSelectOption(y, '$y'),
                ],
                onChanged: (v) => _setFilters(() => _year = v),
              ),
              MoSelect<int?>(
                key: const ValueKey('mo-disc-quarter'),
                value: _year == null ? null : _quarter,
                semanticLabel: MoDiscoverText.quarter,
                prefix: MoDiscoverText.quarter,
                options: [
                  const MoSelectOption(null, MoDiscoverText.fullYear),
                  for (var q = 0; q < 4; q++) MoSelectOption(q, MoDiscoverText.quarterLabels[q]),
                ],
                onChanged: _year == null ? null : (v) => _setFilters(() => _quarter = v),
              ),
              _sourceSelect(),
              if (_studioSelect() case final s?) s,
              _tagButton(context),
            ]),
          ),
          const SizedBox(width: MoSpace.s5),
          if (s.loaded) Text(MoDiscoverText.count(s.total), key: const ValueKey('mo-disc-count'), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
          const SizedBox(width: MoSpace.s5),
          Tooltip(
            message: _studioOnly
                ? MoDiscoverText.sortOnlyDateStudio
                : (_tags.isNotEmpty ? MoDiscoverText.sortOnlyRank : (_rankOnly ? MoDiscoverText.sortOnlyRankSource : '')),
            child: MoSelect<String>(
              key: const ValueKey('mo-disc-sort'),
              value: _sortNow,
              semanticLabel: MoDiscoverText.sort,
              prefix: MoDiscoverText.sort,
              options: const [
                MoSelectOption('rank', MoDiscoverText.sortRank),
                MoSelectOption('date', MoDiscoverText.sortDate),
              ],
              onChanged: _rankOnly || _studioOnly ? null : (v) => _setFilters(() => _sort = v),
            ),
          ),
        ]),
      ),
      Expanded(child: content),
    ]);
  }

  Widget _tagButton(BuildContext context) {
    final c = context.mo;
    final off = _studioOnly;
    final button = MoPressable(
      key: const ValueKey('mo-disc-tags'),
      onTap: off ? null : () => unawaited(_pickTags(this.context)),
      semanticLabel: MoDiscoverText.tags,
      builder: (context, state) => Container(
        // 弹层按整个下拉框的左边缘对齐，所以 key 放在外框上，不放在里面那一行。
        key: _tagKey,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        decoration: BoxDecoration(
          color: state.hovered ? c.stateHover : c.surfaceSunken,
          border: Border.all(color: c.borderDefault),
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('${MoDiscoverText.tags} ', style: MoText.bodySm.copyWith(color: c.textTertiary)),
          Text(_tags.isEmpty ? MoDiscoverText.anyTag : _tags.join('、'), style: MoText.bodySm.copyWith(color: c.textPrimary)),
          const SizedBox(width: MoSpace.s2),
          Icon(Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textTertiary),
        ]),
      ),
    );
    if (!off) return button;
    return Tooltip(message: MoDiscoverText.tagsOffStudio, child: Opacity(opacity: MoOpacity.disabled, child: button));
  }

  final GlobalKey _tagKey = GlobalKey();

  Future<void> _pickTags(BuildContext context) async {
    final box = _tagKey.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final picked = await showInViewDialog<List<String>>(
      context: context,
      barrierColor: Colors.transparent,
      useSafeArea: false,
      builder: (_) => _MoTagPicker(initial: _tags, anchor: anchor),
    );
    if (picked != null && picked.join('|') != _tags.join('|')) _setFilters(() => _tags = picked);
  }
}

// ==================================================================== 卡片、海报、搜索行

/// 海报：先是写番名的中性底，图到了淡入。
class MoDiscoverPoster extends StatefulWidget {
  const MoDiscoverPoster(
      {super.key,
      required this.url,
      required this.title,
      required this.posters,
      this.subjectId,
      this.size = 'common',
      this.radius = MoRadius.md,
      this.showTitle = true});
  final String? url;
  final String title;

  /// 是哪部番的海报、哪个尺寸（`common` / `large`）：有了它，海报和媒体库的存在同一套里。
  final int? subjectId;
  final String size;

  /// 没到的时候中性底上写不写番名（搜索行的小图不写，名字就在右边）。
  final bool showTitle;
  final MoDiscoverPosters posters;
  final double radius;

  @override
  State<MoDiscoverPoster> createState() => _MoDiscoverPosterState();

  /// 已经找到的海报文件（按地址；没有地址时按番剧 id 和尺寸）：同一张海报再出现时第一帧就画，不等读文件（不然番剧页
  /// 打开、换一部番时海报晚一拍）。媒体库中栏提前读番剧资料时也记在这里（[remember]）。
  static final Map<String, File> _found = <String, File>{};

  static String _key(String? url, int? subjectId, String size) => url ?? 'id:$subjectId:$size';

  static void remember(String? url, int? subjectId, File file, {String size = 'common'}) {
    _found[_key(url, subjectId, size)] = file;
    if (_found.length > 400) _found.remove(_found.keys.first);
  }
}

class _MoDiscoverPosterState extends State<MoDiscoverPoster> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MoDiscoverPoster old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _file = null;
      _load();
    }
  }

  void _load() {
    final u = widget.url;
    _file ??= MoDiscoverPoster._found[MoDiscoverPoster._key(u, widget.subjectId, widget.size)];
    if (u == null) {
      // 资料里没有海报地址（本机跑的摩多服务多半没有封面）：用本机存过的那张，不联网。
      final id = widget.subjectId;
      if (id != null) {
        unawaited(widget.posters.stored(id).then((f) {
          if (f != null) MoDiscoverPoster.remember(null, id, f, size: widget.size);
          if (mounted && f != null && widget.url == null && f.path != _file?.path) setState(() => _file = f);
        }));
      }
      return;
    }
    unawaited(widget.posters.file(u, subjectId: widget.subjectId, size: widget.size).then((f) {
      if (f != null) MoDiscoverPoster.remember(u, widget.subjectId, f, size: widget.size);
      if (mounted && f != null && widget.url == u && f.path != _file?.path) setState(() => _file = f);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(fit: StackFit.expand, children: [
        Container(
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            border: Border.all(color: c.borderSubtle),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
          child: widget.showTitle
              ? Text(widget.title,
                  textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textSecondary))
              : null,
        ),
        if (_file != null)
          Image.file(
            _file!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, wasSync) =>
                wasSync ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: MoMotion.base, child: child),
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
      ]),
    );
  }
}

/// 左上角的角标（黑色半透明底、白字）。
class _MoBadge extends StatelessWidget {
  const _MoBadge(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: MoSpace.s2),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3, vertical: 1),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(MoRadius.xs)),
        child: Text(label, style: MoText.caption.copyWith(color: Colors.white)),
      );
}

/// 目录卡片：海报、名字、一行资料；左上角追番状态（在看、想看、看过、搁置、抛弃，没有标记的不出），
/// 下面「已订阅」；悬停加一圈 `border.strong`。
class MoDiscoverCard extends StatelessWidget {
  const MoDiscoverCard({
    super.key,
    required this.item,
    required this.meta,
    required this.posters,
    required this.onTap,
    this.subscribed = false,
    this.follow = 0,
  });
  final MoBgmCatalogItem item;
  final String meta;
  final MoDiscoverPosters posters;
  final VoidCallback onTap;
  final bool subscribed;

  /// 追番状态（`MoCollection`）；0 是没有标记。
  final int follow;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      key: ValueKey('mo-disc-card-${item.id}'),
      onTap: onTap,
      semanticLabel: item.displayName,
      focusRadius: MoRadius.md,
      builder: (context, state) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(fit: StackFit.expand, children: [
            MoDiscoverPoster(url: item.imageUrl, title: item.displayName, posters: posters, subjectId: item.id),
            if (state.hovered)
              IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: c.borderStrong),
                    borderRadius: BorderRadius.circular(MoRadius.md),
                  ),
                ),
              ),
            Positioned(
              left: MoSpace.s3,
              top: MoSpace.s3,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (follow != 0) _MoBadge(moCollectionLabel(follow), key: const ValueKey('mo-disc-follow')),
                if (subscribed) const _MoBadge(MoDiscoverText.subscribed),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: MoSpace.s4),
        Text(item.displayName,
            maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: MoText.bodySm.copyWith(color: c.textPrimary)),
        Text(meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ]),
    );
  }
}

/// 搜索结果的一行。
class MoDiscoverSearchRow extends StatelessWidget {
  const MoDiscoverSearchRow({
    super.key,
    required this.item,
    required this.query,
    required this.posters,
    required this.onTap,
    this.subscribed = false,
    this.follow = 0,
    this.onMikan = false,
  });
  final MoBgmCatalogItem item;
  final String query;
  final MoDiscoverPosters posters;
  final VoidCallback onTap;
  final bool subscribed;

  /// 追番状态（`MoCollection`）；0 是没有标记。和卡片一样排在「已订阅」前面。
  final int follow;

  /// 「蜜柑计划收录」：描边标签，排在追番状态、「已订阅」后面。
  final bool onMikan;

  List<TextSpan> _highlight(String text, Color accent) {
    final q = query.trim();
    if (q.isEmpty) return [TextSpan(text: text)];
    final lower = text.toLowerCase();
    final ql = q.toLowerCase();
    final out = <TextSpan>[];
    var i = 0;
    while (true) {
      final at = lower.indexOf(ql, i);
      if (at < 0) break;
      if (at > i) out.add(TextSpan(text: text.substring(i, at)));
      out.add(TextSpan(text: text.substring(at, at + q.length), style: TextStyle(color: accent)));
      i = at + q.length;
    }
    if (i < text.length) out.add(TextSpan(text: text.substring(i)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final name = item.displayName;
    final original = item.name.trim();
    final meta = [
      if (item.date != null && item.date!.length >= 7) '${item.date!.substring(0, 4)} 年 ${int.tryParse(item.date!.substring(5, 7))} 月',
      if (item.platform.isNotEmpty) item.platform,
      if (item.eps > 0) '${item.eps} 集',
    ].join(' · ');
    Widget tag(String t) => Container(
          margin: const EdgeInsets.only(left: MoSpace.s3),
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3, vertical: 1),
          decoration: BoxDecoration(color: c.stateSelected, borderRadius: BorderRadius.circular(MoRadius.xs)),
          child: Text(t, style: MoText.caption.copyWith(color: c.textSecondary)),
        );
    return MoPressable(
      key: ValueKey('mo-disc-row-${item.id}'),
      onTap: onTap,
      semanticLabel: name,
      builder: (context, state) => Container(
        height: 108,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s4),
        decoration: BoxDecoration(
          color: state.hovered ? c.stateHover : Colors.transparent,
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(children: [
          SizedBox(
              width: 56,
              child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: MoDiscoverPoster(
                      url: item.imageUrl, title: name, posters: posters, subjectId: item.id, radius: MoRadius.sm, showTitle: false))),
          const SizedBox(width: MoSpace.s6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                Flexible(
                  child: Text.rich(TextSpan(children: _highlight(name, c.accentText)),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.body.copyWith(color: c.textPrimary)),
                ),
                if (item.nsfw)
                  const Padding(
                    padding: EdgeInsets.only(left: MoSpace.s3),
                    child: MoTag(MoDiscoverText.adult, key: ValueKey('mo-disc-adult'), outline: true),
                  ),
                if (follow != 0) tag(moCollectionLabel(follow)),
                if (subscribed) tag(MoDiscoverText.subscribed),
                if (onMikan)
                  const Padding(
                    padding: EdgeInsets.only(left: MoSpace.s3),
                    child: MoTag(MoDiscoverText.onMikan, key: ValueKey('mo-disc-on-mikan'), outline: true),
                  ),
              ]),
              if (original.isNotEmpty && original != name)
                Text(original, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
              const SizedBox(height: MoSpace.s2),
              Text(meta, style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
            ]),
          ),
          SizedBox(
            width: 120,
            child: item.score == null
                ? Text(MoDiscoverText.noRating, textAlign: TextAlign.right, style: MoText.caption.copyWith(color: c.textTertiary))
                : Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.star_rounded, size: MoSize.icon.sm, color: c.statusWarning),
                      const SizedBox(width: MoSpace.s2),
                      Text(item.score!.toStringAsFixed(1),
                          style: MoText.num(MoText.body).copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                    ]),
                    Text(MoDiscoverText.ratingCount(item.ratingTotal), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                  ]),
          ),
        ]),
      ),
    );
  }
}

// ==================================================================== 标签弹层

class _MoTagPicker extends StatefulWidget {
  const _MoTagPicker({required this.initial, this.anchor});
  final List<String> initial;

  /// 「标签」下拉在屏幕上的位置；弹层从它下面弹出、左边缘对齐，右边放不下时右边缘对齐。
  final Rect? anchor;

  @override
  State<_MoTagPicker> createState() => _MoTagPickerState();
}

class _MoTagPickerState extends State<_MoTagPicker> {
  late final List<String> _tags = [...widget.initial];
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toggle(String t) {
    setState(() {
      if (_tags.contains(t)) {
        _tags.remove(t);
      } else if (_tags.length < 3) {
        _tags.add(t);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final full = _tags.length >= 3;
    final extra = [for (final t in _tags) if (!MoDiscoverText.commonTags.contains(t)) t];
    Widget chip(String t) {
      final on = _tags.contains(t);
      final disabled = !on && full;
      return MoFilterChip(key: ValueKey('mo-disc-tag-$t'), label: t, selected: on, onTap: disabled ? null : () => _toggle(t));
    }

    final screen = MediaQuery.sizeOf(context);
    final a = widget.anchor;
    double? left = a?.left;
    if (a != null && a.left + 336 > screen.width - MoSpace.s5) left = (a.right - 336).clamp(MoSpace.s5, screen.width - 336);
    final top = a == null ? null : a.bottom + MoSpace.s2;
    final panel = GestureDetector(
          onTap: () {},
          child: Material(
            color: Colors.transparent,
            child: Container(
              key: const ValueKey('mo-disc-tag-picker'),
              width: 336,
              padding: const EdgeInsets.all(MoSpace.s6),
              decoration: BoxDecoration(
                color: c.surfaceOverlay,
                border: Border.all(color: c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.lg),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MoTextInput(
                  key: const ValueKey('mo-disc-tag-input'),
                  controller: _input,
                  hint: MoDiscoverText.tagInput,
                  autofocus: true,
                  onSubmitted: (v) {
                    final t = v.trim();
                    if (t.isNotEmpty && !_tags.contains(t) && _tags.length < 3) setState(() => _tags.add(t));
                    _input.clear();
                  },
                ),
                const SizedBox(height: MoSpace.s5),
                Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
                  for (final t in extra) chip(t),
                  for (final t in MoDiscoverText.commonTags) chip(t),
                ]),
                const SizedBox(height: MoSpace.s5),
                Row(children: [
                  Expanded(
                    child: Text(MoDiscoverText.tagsPicked(_tags.length), style: MoText.caption.copyWith(color: c.textTertiary)),
                  ),
                  MoButton(
                    key: const ValueKey('mo-disc-tag-clear'),
                    label: MoDiscoverText.clear,
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: () => setState(_tags.clear),
                  ),
                ]),
              ]),
            ),
          ),
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(_tags),
      child: Stack(children: [
        if (left == null || top == null) Center(child: panel) else Positioned(left: left, top: top, child: panel),
      ]),
    );
  }
}
