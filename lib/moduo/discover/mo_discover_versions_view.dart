import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_source_board.dart';
import 'package:nipaplay/moduo/discover/mo_source_card.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelection;
import 'package:nipaplay/moduo/net/mo_site_queue.dart';
import 'package:nipaplay/moduo/series/mo_episode_grid.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_dialog.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/moduo/widgets/mo_on_screen.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 文案。
abstract final class MoVersionText {
  // 在番剧页「片源」页签里，标题从「版本」改成「字幕组版本」。
  static const title = '字幕组版本';
  static const source = '蜜柑计划';
  static String updated(String ago) => '蜜柑计划 · $ago更新';
  static const refresh = '刷新';
  static const repin = '重新指定';
  static String range(String a, String b) => '第 $a–$b 集';
  static String episode(String n) => '第 $n 集';
  static const unknownSpec = '规格未知';
  static const download = '下载';
  // 选中那一条的灰字，跟着下载器的状态写。
  static const qbitIdle = '下载器没有在运行，无法添加';
  static const qbitMissing = '下载器的文件不全，无法添加';
  static const qbitUnreachable = '下载器没有回应，无法添加';
  static const startQbit = '启动下载器';
  static const goSettings = '去设置';
  static String confirmTitle(int n) => '下载 $n 条？';
  static String confirmBody(String size) => '共 $size，保存到默认位置';
  static const confirm = '下载';
  static String added(int n) => '已添加 $n 个任务';
  static String addFailed(int n) => '$n 个任务添加失败';
  static const view = '查看';
  static const notOnMikan = '蜜柑计划上没有找到这部番';
  static const notOnMikanBody = '可手动搜索，或粘贴字幕组的 RSS 地址';
  static const searchMikan = '搜索蜜柑计划';
  static const pasteRss = '粘贴 RSS';
  static const noReleases = '蜜柑计划上暂无字幕组发布';
  static String unreachableTitle(String host) => '连不上 $host';
  // 番剧页连不上时多一句可以换地址。
  static String unreachable(String host) => '连不上 $host，可能需要代理，或更换蜜柑计划地址';
  static const maybeProxy = '可能需要代理，或更换蜜柑计划地址';
  // 连上了，60 秒没取完。
  static String timedOutTitle(String host) => '$host 响应超时';
  static String timedOut(String host) => '$host 响应超时，可重试，或更换蜜柑计划地址';
  static const timedOutBody = '可重试，或更换蜜柑计划地址';
  static const retry = '重试';
  static const formatChanged = '蜜柑计划的页面格式变了，暂时无法读取';
  static const formatChangedBody = '需等摩多更新，可先粘贴 RSS 订阅';
  static String httpError(int status) => '蜜柑计划返回错误（$status）';
  static String tooFast(int minutes) => '请求过于频繁，$minutes 分钟后重试';
  static const searchTitle = '在蜜柑计划里找这部番';
  static const search = '搜索';
  static const noResult = '没有结果';
  static const cancel = '取消';
  static const use = '用这部';

  // 从番剧页订阅
  static const subscribe = '订阅';
  static const subscribed = '已订阅';

  // 找某一集（从剧集行的「找片源」来）
  static String groupsHave(int n) => '$n 个字幕组有这一集';
  static String downloadEpisode(String n) => '下载第 $n 集';
  static const downloadBatch = '下载合集';
  static String oneMissing(String group, String n) => '$group还没有第 $n 集';
  // 只取到一部分发布的组（蜜柑页上只列了一部分）：没法说「还没有」，写「没找到」。
  static String oneNotFound(String group, String n) => '$group没找到第 $n 集';
  static String othersMissing(int k, String n) => '另有 $k 个字幕组还没有第 $n 集';
  static String othersNotFound(int k, String n) => '另有 $k 个字幕组没找到第 $n 集';
  static String noneHave(String n) => '还没有字幕组发布第 $n 集';
  static const showAll = '显示全部版本';
  static const addedOne = '已加入下载';

  // 别的资源站。站名各处写全名，按蜜柑计划、动漫花园、ACG.RIP 的顺序。
  static String siteLabel(String source) => switch (source) { 'dmhy' => '动漫花园', 'acgrip' => 'ACG.RIP', _ => '蜜柑计划' };
  static String siteLoading(String names) => '$names 正在查找';
  // 过了 10 秒还没回来。
  static String siteSlow(String names) => '$names 响应较慢，仍在查找';
  static String siteNone(String names) => '$names 没有找到';
  static String siteDown(String names) => '$names 连不上';
  static String siteTimedOut(String names) => '$names 响应超时';
  static String agoUpdated(String ago) => '$ago更新';
  static const allDown = '版本来源都连不上';
  static const allTimedOut = '版本来源都响应超时';
  static String someDown(String names) => '连不上$names';
  static String someTimedOut(String names) => '$names响应超时';
  static String downBody(String names) => '$names 可能需要代理，或更换站点地址';
  static const sitesTimedOutBody = '可重试，或更换站点地址';
  static const mikanNoneTail = '。蜜柑计划上没有找到这部番';
  static const noneTitle = '没有找到这部番的版本';
  static String noneBody(String names) => '$names 上都没有找到。可在蜜柑计划里手动找，或粘贴字幕组的 RSS 地址';
  static const allOff = '没有打开的版本来源';
  static const discoverOff = '找番已关闭，查不到片源';
  static const miscTitle = '其他发布';
  static const miscNote = '标题里没有集数，比如 BD、Vol 包和跨季全集，只能手动下载';
  static String miscAll(int n) => '显示全部 $n 条';
  static const crossSeason = '跨季';
  static String more(String name) => '显示 $name 更早的发布';
  static String moreLoading(String name) => '正在取 $name 更早的发布';
  static String moreFailed(String name) => '连不上 $name';
  static String moreTimedOut(String name) => '$name 响应超时';
  static String moreTip(String name) => '$name 一次只给 30 条';

  /// 9 → 「9」，9.5 → 「9.5」，个位数不补零。
  static String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// 「今天 19:42」「11 月 9 日 22:10」；跨年写年份，不写时刻（「2016 年 4 月 11 日」，放得进 124 宽）。
  static String when(DateTime t, DateTime now) {
    final l = t.toLocal();
    final hm = '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    if (l.year == now.year && l.month == now.month && l.day == now.day) return '今天 $hm';
    if (l.year != now.year) return '${l.year} 年 ${l.month} 月 ${l.day} 日';
    return '${l.month} 月 ${l.day} 日 $hm';
  }
}

/// 番剧页「片源」的字幕组版本：标题行、一个字幕组一张卡片、一个版本一排方块，一集一块，上下对齐。点一块在那一排下面看那一条
/// 发布；几种状态（加载中、蜜柑上没有、暂无字幕组、连不上、格式变了）写在标题下面。
class MoDiscoverVersionsSection extends StatefulWidget {
  const MoDiscoverVersionsSection({
    super.key,
    required this.subject,
    this.versions,
    this.onNetworkSettings,
    this.onOpenDownloads,
    this.clock,
    this.onMikanFound,
    this.onMikanMissing,
    this.episode,
    this.onClearEpisode,
    this.board = MoEpisodeBoard.empty,
    this.at,
    this.onOpenTask,
    this.requests,
  });

  /// 番剧页的请求：整页关了才取消，翻到别的页签、再翻回来接着等。不给时这一块自己的，不在了就取消。
  final MoPageRequests? requests;

  /// 这部番画哪几集、每一集什么状态（和「剧集」同一份）。
  final MoEpisodeBoard board;

  /// 「剧集」里选中的是第几集：集数多、分页时先停在它那一页。
  final double? at;

  /// 「查看」：去下载页看这个任务。
  final ValueChanged<String>? onOpenTask;

  /// 找某一集：只留有这一集的版本（合集里有的也算），行尾「下载第 N 集」，第一排的这一集先选中；null 是平常的版本表。
  final double? episode;

  /// 「第 N 集」筛选片的叉、「显示全部版本」：回到全部版本。
  final VoidCallback? onClearEpisode;

  /// 对上了蜜柑（「蜜柑计划收录」用）。
  final ValueChanged<int>? onMikanFound;

  /// 对照表给的 id 在蜜柑上取不到（搜索行不再标「蜜柑计划收录」）。
  final ValueChanged<int>? onMikanMissing;

  final MoBgmCatalogItem subject;

  /// 数据（测试注入）；默认 [MoDiscoverVersions.instance]。
  final MoDiscoverVersions? versions;
  final VoidCallback? onNetworkSettings;

  /// 去下载页（提示条的「查看」、「去下载页」、「粘贴 RSS」）。
  final VoidCallback? onOpenDownloads;
  final DateTime Function()? clock;

  @override
  State<MoDiscoverVersionsSection> createState() => _MoDiscoverVersionsSectionState();
}

class _MoDiscoverVersionsSectionState extends State<MoDiscoverVersionsSection> {
  MoDiscoverVersions get _v => widget.versions ?? MoDiscoverVersions.instance;
  MoDownloads get _dl => _v.downloads;
  DateTime _now() => (widget.clock ?? DateTime.now)();

  MoVersionsResult? _r;
  bool _loading = true;

  /// 别的资源站的结果：没有这一项是还在取；各自到了就并进版本表，不等蜜柑、也不挡蜜柑。
  final Map<MoReleaseSite, MoSiteVersionsResult> _sites = {};

  /// 几个站合起来的。
  MoShowVersions _show = const MoShowVersions();
  MoMergedVersions? get _merged => _show.merged;

  /// 每次重新取加一：换了番、刷新以后，晚到的旧结果不要。
  int _gen = 0;

  /// 正在取「更早的发布」的站。
  final Set<MoReleaseSite> _moreLoading = {};

  /// 版本表的各组（蜜柑和别的资源站并起来的）。
  List<MoVersionGroup> get _groups => _show.all;

  void _remerge() => _show = MoShowVersions.of(_r, _sites, single: moSubjectSingle(widget.subject), full: _full);

  /// 过了 10 秒还有站没回来。
  bool _slow = false;
  Timer? _slowTimer;
  static const _slowAfter = Duration(seconds: 10);

  late MoPageRequests _requests = widget.requests ?? MoPageRequests();

  /// 选中的在哪一排（[MoSourceRow.key]）；只在同一排里选，点别的一排就重新选。
  String? _row;
  final MoSelection _sel = MoSelection();

  /// 用户点过（收起来也算）：从「找片源」进来先选中的那一集不再自动选。
  bool _touched = false;

  /// 集数多时看的是哪一页；没翻过时 null。
  int? _page;
  final Map<String, FocusNode> _nodes = {};

  /// 现在画着的几排，从上到下（方向键走到上一排、下一排）。
  List<(MoVersionGroup, MoSourceRow)> _drawn = const [];
  MoSourceLayout? _layout;

  /// 番剧页只列了一部分的组，取回来的完整列表。
  final Map<int, MoVersionGroup> _full = {};

  /// 这次刚加进下载的（下载器的列表里可能还没有）。
  final Set<String> _added = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _dl.addListener(_dlChanged);
    _v.subs.addListener(_subsChanged);
    _v.feeds.addListener(_subsChanged);
    _discoverSettings.addListener(_discoverChanged);
    unawaited(_load());
  }

  final MoDiscoverSettings _discoverSettings = MoDiscoverSettings.instance;

  /// 找番的开关关着（不是网络问题）：只出一块「开启」。
  bool get _discoverOff =>
      _r?.state == MoVersionsState.disabled || _sites.values.any((v) => v.state == MoSiteVersionsState.disabled);

  void _discoverChanged() {
    if (mounted && _discoverOff && _discoverSettings.enabled) unawaited(_load());
  }

  void _subsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(MoDiscoverVersionsSection old) {
    super.didUpdateWidget(old);
    if (old.subject.id != widget.subject.id || old.versions != widget.versions) {
      if (old.requests == null) _requests.cancel();
      _requests = widget.requests ?? MoPageRequests();
      _reset();
      unawaited(_load());
    } else if (old.episode != widget.episode) {
      _clearPick();
      _touched = false;
      _page = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = Scrollable.maybeOf(context)?.position;
    if (identical(s, _scroll)) return;
    _scroll?.removeListener(_fill);
    _scroll = s?..addListener(_fill);
  }

  @override
  void dispose() {
    if (widget.requests == null) _requests.cancel();
    _slowTimer?.cancel();
    _scroll?.removeListener(_fill);
    _sel.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    _dl.removeListener(_dlChanged);
    _v.subs.removeListener(_subsChanged);
    _v.feeds.removeListener(_subsChanged);
    _discoverSettings.removeListener(_discoverChanged);
    super.dispose();
  }

  /// 下载器里和这部番有关的变了才重画。
  int _dlSign = 0;

  void _dlChanged() {
    if (!mounted) return;
    final known = {for (final g in _groups) for (final r in _groupView(g).rows) for (final e in r.episodes) e.row.infoHash};
    final sign = Object.hashAll([
      _dl.connection,
      for (final t in _dl.torrents)
        if (t.subjectId == widget.subject.id || known.contains(t.hash.toLowerCase())) ...[t.hash, t.status, (t.progress * 100).floor(), _dl.moving(t)],
    ]);
    if (sign == _dlSign) return;
    _dlSign = sign;
    setState(() {});
  }

  void _clearPick() {
    _row = null;
    _sel.setOrder(const []);
  }

  void _reset() {
    _clearPick();
    _touched = false;
    _page = null;
    _full.clear();
    _fillStopped = false;
    _added.clear();
  }

  Future<void> _load({bool refresh = false}) async {
    _slowTimer?.cancel();
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _slow = false;
      if (refresh) _full.clear();
      _fillStopped = false;
      _refreshed = refresh;
      _sites.clear();
    });
    for (final s in MoReleaseSite.values) {
      unawaited(_loadSite(s, gen, refresh: refresh));
    }
    _slowTimer = Timer(_slowAfter, () {
      if (mounted && _anyLoading) setState(() => _slow = true);
    });
    final r = await _requests.run(() => _v.versions(widget.subject, refresh: refresh));
    if (!mounted || gen != _gen) return;
    // 对上了蜜柑的番，回到搜索结果时标「蜜柑计划收录」。
    if (r.mikanId != null) widget.onMikanFound?.call(widget.subject.id);
    if (r.mappedMissing) widget.onMikanMissing?.call(widget.subject.id);
    setState(() {
      _r = r;
      _loading = false;
      _remerge();
    });
  }

  Future<void> _loadSite(MoReleaseSite site, int gen, {bool refresh = false}) async {
    MoSiteVersionsResult r;
    try {
      r = await _requests.run(() => _v.siteVersions(widget.subject, site, refresh: refresh));
    } catch (e) {
      debugPrint('[MoDiscoverVersions] ${site.id} 没取到：$e');
      r = MoSiteVersionsResult(site, MoSiteVersionsState.unavailable, error: e);
    }
    if (!mounted || gen != _gen) return;
    setState(() {
      _sites[site] = r;
      _remerge();
    });
  }

  Future<void> _loadMore(MoReleaseSite site) async {
    final prev = _sites[site];
    if (prev == null || _moreLoading.contains(site)) return;
    final gen = _gen;
    setState(() => _moreLoading.add(site));
    try {
      final r = await _requests.run(() => _v.siteVersionsMore(widget.subject, prev));
      if (!mounted || gen != _gen) return;
      setState(() {
        _sites[site] = r;
        _remerge();
      });
      _moreFailed.remove(site);
    } catch (e) {
      debugPrint('[MoDiscoverVersions] ${site.id} 更早的发布没取到：$e');
      if (mounted && gen == _gen) setState(() => _moreFailed[site] = e is MoSiteUnavailable && e.timedOut);
    } finally {
      if (mounted) setState(() => _moreLoading.remove(site));
    }
  }

  void _networkSettings() {
    final f = widget.onNetworkSettings;
    if (f != null) {
      f();
    } else {
      MoSettingsRouter.open(UnifiedSettingEntryIds.network);
    }
  }

  void _pasteRss() {
    // 外框里走导航；单独放着的页面（测试）照旧。
    final nav = MoNav.maybeOf(context);
    if (nav != null) {
      nav.go(const MoRoute.downloads(addFeed: true));
      return;
    }
    widget.onOpenDownloads?.call();
  }

  Future<void> _searchDialog() async {
    final s = widget.subject;
    final id = await showInViewDialog<int>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoMikanSearchDialog(versions: _v, initial: s.nameCn.trim().isNotEmpty ? s.nameCn.trim() : s.name.trim()),
    );
    if (id == null || !mounted) return;
    await _v.pin(s.id, id);
    if (!mounted) return;
    setState(_reset);
    await _load();
  }

  // ------------------------------------------------------------------ 订阅

  /// 这个字幕组从找番订阅过的那条（站点订阅源对得上）；粘贴 RSS 订的不算。
  MoSubscription? _subOf(MoVersionGroup g) => _v.subscriptionOf(widget.subject.id, g, _show.mikanId, all: _show.groups);

  /// 打开订阅框；[pick] 是在哪个组、哪一排上点的「订阅」。
  Future<void> _openSubscribe([MoSubscribePick? pick]) async {
    final existing = _v.subscriptionsOf(widget.subject.id);
    await moShowSubscribe(
      context,
      subs: _v.subs,
      downloads: _dl,
      subject: widget.subject,
      existing: existing,
      versions: _v,
      found: _show,
      pick: pick,
      progress: existing.isEmpty ? '' : moEpSummary(widget.board.aired),
      onGoTasks: widget.onOpenDownloads,
    );
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ 找某一集

  /// 每个字幕组里有这一集的几排。只按已经取到的发布算，不为了判断多发请求（字幕组只列了一部分时也一样）。
  List<(MoVersionGroup, List<MoSourceRow>)> _found(double n) =>
      [for (final (g, rows) in _board.rows) (g, [for (final r in rows) if (r.having(n) != null) r])];

  // ------------------------------------------------------------------ 几排方块

  MoVersionGroup _groupView(MoVersionGroup g) => _full[g.id] ?? g;

  /// 这个组只取到一部分发布：没看到的写「没找到」，不写「还没有」。
  bool _partial(MoVersionGroup g) {
    if (_groupView(g).hasMore) return true;
    return _sites.values.any((v) => v.hasMore && g.sources.contains(v.site.id));
  }

  /// 这一栏多宽（排几块、一页几集照它算）。
  double _width = 0;

  /// 各组各排现在这一页的方块。每次重画算一次。
  late ({List<(MoVersionGroup, List<MoSourceRow>)> rows, MoSourceLayout layout, List<List<double>> pages, int page}) _board;

  void _buildBoard() {
    final groups = [for (final g in _cards) _groupView(g)];
    final range = moSourceRange(groups, widget.board);
    final layout = MoSourceLayout.of(_width, range.numbers.length);
    final pages = layout.dense ? moSourcePages(range.numbers, layout.page) : [range.numbers];
    final at = widget.episode ?? widget.at;
    var page = _page ?? (at == null ? -1 : pages.indexWhere((p) => p.isNotEmpty && at <= p.last));
    // 没有选中的：停在最新放送的那一页。
    if (page < 0) page = pages.lastIndexWhere((p) => p.isNotEmpty && p.first <= range.latest);
    page = page.clamp(0, pages.length - 1);
    final tasks = MoSourceTasks(_dl.torrents, subjectId: widget.subject.id);
    final connected = _dl.connection == MoDownloadsConnection.connected;
    final cells = moSourceCells(widget.board);
    _layout = layout;
    _board = (
      rows: [
        for (final g in groups)
          (
            g,
            moSourceRows(
              g,
              board: widget.board,
              numbers: pages[page],
              latest: range.latest,
              tasks: tasks,
              cells: cells,
              added: _added,
              total: widget.subject.eps,
              moving: (t) => connected && _dl.moving(t),
            )
          ),
      ],
      layout: layout,
      pages: pages,
      page: page,
    );
  }

  // 蜜柑的番剧页上一个组只列最近的几条。现在这一页里有更早的集没列出来时，把这个组的完整列表取回来，不然会画成「没发」。
  // 露出来的组才取，一组一个请求，排着队；有一个没取到就都不取了，等用户点「刷新」。

  /// 现在这一页里缺了早的几集、还没取过完整列表的组。每次重画算一次。
  Set<int> _short = const {};
  final Map<int, GlobalKey> _cardKeys = {};
  ScrollPosition? _scroll;
  bool _filling = false;
  bool _fillStopped = false;

  /// 这次是用户点「刷新」取的。
  bool _refreshed = false;

  void _fill() {
    if (!mounted || _filling || _fillStopped || _short.isEmpty || !TickerMode.valuesOf(context).enabled) return;
    for (final (g, _) in _board.rows) {
      final card = _cardKeys[g.id]?.currentContext;
      // [_short] 要等重画才更新，刚取到的不能再取一遍。
      if (!_short.contains(g.id) || _full.containsKey(g.id) || card == null || !moOnScreen(card)) continue;
      _filling = true;
      unawaited(_fetchFull(g).then((ok) {
        _filling = false;
        if (!ok) _fillStopped = true;
        // 取到了会重画，接着看下一组；中途换了番、点了刷新的，重新看。
        if (ok && mounted) _fill();
      }));
      return;
    }
  }

  bool _needsFull(MoVersionGroup g, List<MoSourceRow> rows) =>
      _r?.mikanId != null && g.hasMore && !g.siteOnly && !_full.containsKey(g.id) && rows.any((r) => r.missingEarlier);

  /// 没取到时 false。
  Future<bool> _fetchFull(MoVersionGroup g) async {
    final gen = _gen;
    try {
      final full = await _requests.run(() => _v.fullGroup(_show, g, refresh: _refreshed));
      if (mounted && gen == _gen) setState(() => _full[g.id] = full ?? g);
      return true;
    } catch (e) {
      debugPrint('[MoDiscoverVersions] 完整列表没取到：$e');
      // 已经换了番、重新取过的，不算这一次的错。
      return gen != _gen;
    }
  }

  // ------------------------------------------------------------------ 选中

  FocusNode _nodeOf(String row) => _nodes[row] ??= FocusNode(debugLabel: 'mo-ver-$row');

  /// 选中的是哪一排的哪几块；从「找片源」进来、还没点过时是第一排的那一集。
  ({MoSourceRow row, Set<String> keys})? _picked(List<(MoVersionGroup, MoSourceRow)> drawn) {
    if (_row != null) {
      final row = drawn.where((x) => x.$2.key == _row).firstOrNull?.$2;
      if (row == null) return null;
      final has = {for (final t in row.all) t.key};
      final keys = _sel.selected.where(has.contains).toSet();
      return keys.isEmpty ? null : (row: row, keys: keys);
    }
    final n = widget.episode;
    if (n == null || _touched || drawn.isEmpty) return null;
    final first = drawn.first.$2;
    final t = first.having(n);
    return t == null ? null : (row: first, keys: {t.key});
  }

  void _select(MoSourceRow row, MoSourceTile t, {bool ctrl = false, bool shift = false}) {
    final before = _picked(_drawn);
    final order = [for (final x in row.all) if (x.state != MoSourceState.none) x.key];
    _nodeOf(row.key).requestFocus();
    setState(() {
      _touched = true;
      if (_row != row.key) {
        final auto = before?.row.key == row.key ? before!.keys.first : null;
        _row = row.key;
        _sel.setOrder(const []);
        _sel.setOrder(order);
        if (auto != null) _sel.click(auto);
      } else {
        _sel.setOrder(order);
      }
      // 合集一次看一个，不和单集一起选。
      final many = (ctrl || shift) && !t.batch && !_sel.selected.any((k) => k.startsWith('batch:'));
      if (!many && _sel.length == 1 && _sel.contains(t.key)) {
        _clearPick();
      } else {
        _sel.click(t.key, ctrl: many && ctrl, shift: many && shift);
        if (many && shift) {
          for (final k in _sel.selected.where((k) => k.startsWith('batch:')).toList()) {
            _sel.click(k, ctrl: true);
          }
        }
        if (_sel.isEmpty) _clearPick();
      }
    });
  }

  /// 方向键走到一块：没发的跳过去，接着往同一边找。
  void _moveTo(MoSourceRow row, String key, {required bool shift}) {
    final tiles = row.all.toList();
    var i = tiles.indexWhere((t) => t.key == key);
    final from = tiles.indexWhere((t) => t.key == (_sel.focus ?? _picked(_drawn)?.keys.firstOrNull));
    final step = i >= from ? 1 : -1;
    while (i >= 0 && i < tiles.length && tiles[i].state == MoSourceState.none) {
      i += step;
    }
    if (i < 0 || i >= tiles.length || i == from) return;
    _select(row, tiles[i], shift: shift);
  }

  /// 上下键走出这一排：到上一排、下一排的同一列。
  void _leave(MoSourceRow row, {required bool down, int? column}) {
    if (column == null) return;
    var at = _drawn.indexWhere((x) => x.$2.key == row.key);
    if (at < 0) return;
    for (at += down ? 1 : -1; at >= 0 && at < _drawn.length; at += down ? 1 : -1) {
      final next = _drawn[at].$2;
      final tiles = next.all.toList();
      if (tiles.every((t) => t.state == MoSourceState.none)) continue;
      final want = moEpEnterAt(tiles.length, _layout?.columns ?? 1, down: down, column: column);
      // 那一块没发时找离它最近的。
      var best = -1;
      for (var i = 0; i < tiles.length; i++) {
        if (tiles[i].state != MoSourceState.none && (best < 0 || (i - want).abs() < (best - want).abs())) best = i;
      }
      _select(next, tiles[best]);
      return;
    }
  }

  // ------------------------------------------------------------------ 下载

  bool get _connected => _dl.connection == MoDownloadsConnection.connected;

  /// 下这几块。超过 10 条先确认。
  Future<void> _download(List<MoSourceTile> tiles) async {
    final picked = [for (final t in tiles) if (t.canDownload) t];
    if (picked.isEmpty || _busy || !_connected) return;
    if (picked.length > 10) {
      final ok = await moConfirm(
        context,
        title: MoVersionText.confirmTitle(picked.length),
        body: MoVersionText.confirmBody(MoDlText.bytes(_sizeOf(picked))),
        confirmLabel: MoVersionText.confirm,
        cancelLabel: MoVersionText.cancel,
      );
      if (!ok || !mounted) return;
    }
    // 同一条还在下载器里、文件没了的：让它重新下，不是再加一遍。
    final again = [for (final t in picked) if (t.own != null) t.own!];
    for (final t in again) {
      await _dl.start(t);
    }
    if (!mounted) return;
    final fresh = [for (final t in picked) if (t.own == null) t.release!];
    if (fresh.isNotEmpty) await _add(fresh);
  }

  static int _sizeOf(List<MoSourceTile> tiles) => tiles.fold(0, (a, t) => a + (t.release?.row.size ?? 0));

  /// 把这几条加进下载。只是加任务。
  Future<void> _add(List<MoVersionEpisode> picked) async {
    if (picked.isEmpty || _busy) return;
    setState(() => _busy = true);
    final r = await _v.download(widget.subject, picked);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _added.addAll(r.added);
    });
    if (r.failed.isNotEmpty) {
      BlurSnackBar.show(context, MoVersionText.addFailed(r.failed.length),
          actionText: MoVersionText.view, onAction: () => widget.onOpenDownloads?.call(), duration: const Duration(days: 1));
    } else if (r.added.isNotEmpty) {
      BlurSnackBar.show(context, MoVersionText.added(r.added.length),
          actionText: MoVersionText.view, onAction: () => widget.onOpenDownloads?.call());
    }
  }

  // ------------------------------------------------------------------ 画

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _width = box.maxWidth;
        _buildBoard();
        _drawn = const [];
        _short = {for (final (g, rows) in _board.rows) if (_needsFull(g, rows)) g.id};
        if (_short.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _fill());
        return Column(
          key: const ValueKey('mo-ver'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _discoverOff
              ? [_headRow(context, const []), _offBlock(context)]
              : [
                  if (widget.episode != null) _findBar(context),
                  _head(context),
                  ..._body(context),
                ],
        );
      });

  /// 找某一集时最上面一行：按下的筛选片「第 10 集 ×」，后面灰字「2 个字幕组有这一集」。
  Widget _findBar(BuildContext context) {
    final c = context.mo;
    final n = widget.episode!;
    final have = _groups.isNotEmpty ? _found(n).where((g) => g.$2.isNotEmpty).length : 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: MoSpace.s6),
      child: Row(children: [
        MoFilterChip(
          key: const ValueKey('mo-ver-find-chip'),
          label: MoVersionText.episode(MoVersionText.n(n)),
          selected: true,
          trailingIcon: Icons.close_rounded,
          onTap: widget.onClearEpisode,
        ),
        if (have > 0) ...[
          const SizedBox(width: MoSpace.s4),
          Flexible(
            child: Text(MoVersionText.groupsHave(have),
                key: const ValueKey('mo-ver-find-count'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ),
        ],
      ]),
    );
  }

  /// 找某一集时的表：只留有这一集的版本，表下面写哪些字幕组还没有。
  List<Widget> _foundBody(BuildContext context, MoVersionsResult r) {
    final c = context.mo;
    final n = widget.episode!;
    final found = _found(n);
    final have = [for (final g in found) if (g.$2.isNotEmpty) g];
    final missing = [for (final g in found) if (g.$2.isEmpty) g.$1];
    final label = MoVersionText.n(n);
    final partial = missing.any(_partial);
    final String? note = have.isEmpty
        ? MoVersionText.noneHave(label)
        : missing.isEmpty
            ? null
            : missing.length == 1
                ? (partial ? MoVersionText.oneNotFound(missing.single.name, label) : MoVersionText.oneMissing(missing.single.name, label))
                : (partial ? MoVersionText.othersNotFound(missing.length, label) : MoVersionText.othersMissing(missing.length, label));
    return [
      if (r.stale) _banner(context, r),
      ..._groupCards(context, have, find: true),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s5),
          child: Row(children: [
            Flexible(child: Text(note, key: const ValueKey('mo-ver-find-note'), style: MoText.caption.copyWith(color: c.textTertiary))),
            const SizedBox(width: MoSpace.s4),
            MoButton(key: const ValueKey('mo-ver-show-all'), label: MoVersionText.showAll, kind: MoButtonKind.ghost, small: true, onTap: widget.onClearEpisode),
          ]),
        ),
    ];
  }

  // ------------------------------------------------------------------ 各站的情况

  /// 开着的版本来源（设置 › 网络 › 版本来源里关了的、或者这次是关着的结果的不算）。
  List<String> get _activeSources => [
        if (MoMikanSettings.enabled && _r?.state != MoVersionsState.off) 'mikan',
        for (final s in MoReleaseSite.values)
          if (MoReleaseSiteSettings.enabled(s) &&
              _sites[s]?.state != MoSiteVersionsState.off &&
              _sites[s]?.state != MoSiteVersionsState.disabled)
            s.id,
      ];

  /// 只开了蜜柑计划：标题行、空状态都和原来一样。
  bool get _mikanOnly => _activeSources.length == 1 && _activeSources.single == 'mikan';

  /// 一个站这次的情况。
  _SiteSt _stOf(String source) {
    if (source == 'mikan') {
      final r = _r;
      if (r == null || _loading) return _SiteSt.loading;
      return switch (r.state) {
        MoVersionsState.ok => _SiteSt.ok,
        MoVersionsState.notOnMikan || MoVersionsState.noReleases => _SiteSt.none,
        MoVersionsState.unavailable || MoVersionsState.formatChanged => _SiteSt.down,
        MoVersionsState.disabled || MoVersionsState.off => _SiteSt.none,
      };
    }
    final v = _sites[MoReleaseSite.values.firstWhere((s) => s.id == source)];
    if (v == null) return _SiteSt.loading;
    return switch (v.state) {
      MoSiteVersionsState.ok => _SiteSt.ok,
      MoSiteVersionsState.none || MoSiteVersionsState.off || MoSiteVersionsState.disabled => _SiteSt.none,
      MoSiteVersionsState.unavailable || MoSiteVersionsState.formatChanged => _SiteSt.down,
    };
  }

  bool get _anyLoading => _activeSources.any((s) => _stOf(s) == _SiteSt.loading);

  /// 没取到的站里，连上了、等太久没取完的。
  bool _timedOut(String source) =>
      source == 'mikan' ? _r?.timedOut ?? false : _sites[MoReleaseSite.values.firstWhere((s) => s.id == source)]?.timedOut ?? false;

  /// 都取完以后的更新时间：蜜柑计划的；蜜柑计划没取到时取别的站里最近的。
  DateTime? get _fetchedAt {
    final r = _r;
    if (r != null && r.state == MoVersionsState.ok && r.fetchedAt != null) return r.fetchedAt;
    DateTime? t;
    for (final v in _sites.values) {
      final f = v.fetchedAt;
      if (f != null && (t == null || f.isAfter(t))) t = f;
    }
    return t;
  }

  /// 版本表里按组分的卡片（不含「其他发布」）。
  List<MoVersionGroup> get _cards => [for (final g in _groups) if (!g.misc) g];

  /// 「其他发布」那一组（没有时 null）。
  MoVersionGroup? get _misc => _groups.where((g) => g.misc).firstOrNull;

  /// 一个组在哪几个站有发布（按蜜柑计划、动漫花园、ACG.RIP 的顺序）。
  List<String> _sourcesOf(MoVersionGroup g) {
    final m = _merged;
    final set = <String>{
      for (final r in g.rows)
        for (final e in r.episodes) ...(m?.sitesOfRow(e.row) ?? {e.row.site ?? 'mikan'}),
    };
    return [for (final s in const ['mikan', 'dmhy', 'acgrip']) if (set.contains(s)) s];
  }

  Widget _head(BuildContext context) {
    final c = context.mo;
    final r = _r;
    final aside = MoText.caption.copyWith(color: c.textTertiary);
    if (!_mikanOnly) return _headSites(context);
    final List<Widget> right;
    if (_loading) {
      right = [
        Text(MoVersionText.source, style: aside),
        const SizedBox(width: MoSpace.s3),
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
      ];
    } else if (r != null && r.state == MoVersionsState.ok && r.fetchedAt != null) {
      right = [
        Text(MoVersionText.updated(_ago(r.fetchedAt!)), key: const ValueKey('mo-ver-source'), style: MoText.num(aside)),
        const SizedBox(width: MoSpace.s3),
        _refreshButton(),
      ];
    } else {
      right = [Text(MoVersionText.source, key: const ValueKey('mo-ver-source'), style: aside)];
    }
    return _headRow(context, right, repin: r != null && r.manual && !_loading);
  }

  /// 超过 52 集：标题右边一个翻页，管下面所有组。
  bool get _pager => _board.pages.length > 1 && _cards.isNotEmpty;

  void _turn(int page) {
    setState(() {
      _page = page;
      _touched = true;
      _clearPick();
    });
  }

  Widget _refreshButton() => MoIconButton(
        key: const ValueKey('mo-ver-refresh'),
        icon: Icons.refresh_rounded,
        tooltip: MoVersionText.refresh,
        small: true,
        onTap: () => unawaited(_load(refresh: true)),
      );

  Widget _headRow(BuildContext context, List<Widget> right, {bool repin = false}) {
    final c = context.mo;
    return Padding(
      padding: const EdgeInsets.only(bottom: MoSpace.s2),
      child: Row(children: [
        // 和番剧详情页别的小节标题一样 15 号粗体。
        Text(MoVersionText.title, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        SizedBox(width: _pager ? MoSpace.s5 : MoSpace.s6),
        if (_pager) ...[
          MoEpPager(labels: [for (final p in _board.pages) moSourcePageLabel(p)], index: _board.page, onPick: _turn),
          const SizedBox(width: MoSpace.s5),
        ],
        if (repin) ...[
          MoButton(
            key: const ValueKey('mo-ver-repin'),
            label: MoVersionText.repin,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_searchDialog()),
          ),
          const SizedBox(width: MoSpace.s3),
        ],
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 28), child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: right,
            )),
          ),
        ),
      ]),
    );
  }

  /// 几个站时标题右边一行：正常的站只写站名，后面按正在查找、没有找到、连不上排，
  /// 同一种情况的几个站用「、」连；都取完了写更新时间；有连不上的站带「网络设置」；最后是刷新键。一个版本都没有时
  /// 只留刷新键（空状态那一块里写）。
  Widget _headSites(BuildContext context) {
    final c = context.mo;
    final aside = MoText.caption.copyWith(color: c.textTertiary);
    final empty = _cards.isEmpty && _misc == null && !_anyLoading;
    final r = _r;
    if (empty) return _headRow(context, [_refreshButton()], repin: r != null && r.manual);
    final by = <_SiteSt, List<String>>{};
    for (final s in _activeSources) {
      by.putIfAbsent(_stOf(s), () => []).add(s);
    }
    String names(List<String> l) => l.map(MoVersionText.siteLabel).join('、');
    final items = <Widget>[
      for (final s in by[_SiteSt.ok] ?? const <String>[]) Text(MoVersionText.siteLabel(s), style: aside),
      if (by[_SiteSt.loading] case final l?)
        Row(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: MoSpace.s3),
          Text(_slow ? MoVersionText.siteSlow(names(l)) : MoVersionText.siteLoading(names(l)), key: const ValueKey('mo-ver-sites-loading'), style: aside),
        ]),
      if (by[_SiteSt.none] case final l?) ...[
        // 蜜柑计划没有找到时，这几个字能点：打开「在蜜柑计划里找这部番」。
        if (l.contains('mikan'))
          MoPressable(
            key: const ValueKey('mo-ver-mikan-missing'),
            onTap: () => unawaited(_searchDialog()),
            builder: (context, state) => Text(MoVersionText.siteNone(MoVersionText.siteLabel('mikan')),
                style: aside.copyWith(color: state.hovered ? c.textSecondary : null, decoration: state.hovered ? TextDecoration.underline : null)),
          ),
        if (l.any((s) => s != 'mikan')) Text(MoVersionText.siteNone(names([for (final s in l) if (s != 'mikan') s])), style: aside),
      ],
      if ((by[_SiteSt.down] ?? const <String>[]).where((s) => !_timedOut(s)).toList() case final l when l.isNotEmpty)
        Text(MoVersionText.siteDown(names(l)), key: const ValueKey('mo-ver-sites-down'), style: aside.copyWith(color: c.statusWarning)),
      if ((by[_SiteSt.down] ?? const <String>[]).where(_timedOut).toList() case final l when l.isNotEmpty)
        Text(MoVersionText.siteTimedOut(names(l)), key: const ValueKey('mo-ver-sites-timeout'), style: aside.copyWith(color: c.statusWarning)),
    ];
    final right = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) {
        right.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
          child: Text('·', style: aside.copyWith(color: c.textDisabled)),
        ));
      }
      right.add(items[i]);
    }
    final at = _fetchedAt;
    if (!_anyLoading && at != null) {
      right.add(const SizedBox(width: MoSpace.s6));
      right.add(Text(MoVersionText.agoUpdated(_ago(at)), key: const ValueKey('mo-ver-source'), style: MoText.num(aside)));
    }
    if (by.containsKey(_SiteSt.down)) {
      right.add(const SizedBox(width: MoSpace.s5));
      right.add(MoButton(
          key: const ValueKey('mo-ver-sites-net'), label: MoNetText.networkSettings, kind: MoButtonKind.ghost, small: true, onTap: _networkSettings));
    }
    right.add(const SizedBox(width: MoSpace.s3));
    right.add(_refreshButton());
    return _headRow(context, [
      Row(mainAxisSize: MainAxisSize.min, key: const ValueKey('mo-ver-sites'), children: right),
    ], repin: r != null && r.manual && !_loading);
  }

  String _ago(DateTime t) {
    final d = _now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24) return '${d.inHours} 小时前';
    return '${d.inDays} 天前';
  }

  List<Widget> _body(BuildContext context) {
    final r = _r;
    if (_mikanOnly) {
      if (r == null || (_loading && r.state != MoVersionsState.ok)) return [_skeleton(context)];
      return _mikanEmpty(context, r);
    }
    // 几个站：哪个站先回来先列哪个站的组；一个站都还没回来时出骨架；都回来了还一个版本都没有时一块空状态。
    final cards = _cards, misc = _misc;
    if (_activeSources.isEmpty) return [_emptyBlock(context)];
    if (cards.isEmpty && misc == null) {
      if (_anyLoading) return [_skeleton(context)];
      return [_emptyBlock(context)];
    }
    if (widget.episode != null) return _foundBody(context, r ?? const MoVersionsResult(MoVersionsState.ok));
    return [
      if (r != null && r.stale) _banner(context, r),
      ..._groupCards(context, _board.rows),
      ..._tail(context),
    ];
  }

  /// 版本表最下面：「其他发布」，然后「显示 ACG.RIP 更早的发布」。
  List<Widget> _tail(BuildContext context) => [
        if (_misc case final m?) ..._miscSection(context, m),
        if (_moreSite != null) _moreButton(context, _moreSite!),
      ];

  /// 一个版本都没有时的那一块（说明「一个版本都没有时」）。
  Widget _emptyBlock(BuildContext context) {
    final active = _activeSources;
    final down = [for (final s in active) if (_stOf(s) == _SiteSt.down) s];
    final none = [for (final s in active) if (_stOf(s) == _SiteSt.none) s];
    String names(List<String> l) => l.map(MoVersionText.siteLabel).join('、');
    final IconData icon;
    final String title;
    final String body;
    final List<Widget> actions;
    if (active.isEmpty) {
      // 三个站都在设置里关掉了。
      icon = Icons.toggle_off_outlined;
      title = MoVersionText.allOff;
      body = '';
      actions = [
        MoButton(key: const ValueKey('mo-ver-empty-net'), label: MoNetText.networkSettings, kind: MoButtonKind.secondary, onTap: _networkSettings),
      ];
    } else if (down.isNotEmpty) {
      icon = Icons.cloud_off_outlined;
      final late = [for (final s in down) if (_timedOut(s)) s], cut = [for (final s in down) if (!_timedOut(s)) s];
      final all = down.length == active.length;
      title = all && late.isEmpty
          ? MoVersionText.allDown
          : all && cut.isEmpty
              ? MoVersionText.allTimedOut
              : [if (cut.isNotEmpty) MoVersionText.someDown(names(cut)), if (late.isNotEmpty) MoVersionText.someTimedOut(names(late))].join('，');
      body = (cut.isEmpty ? MoVersionText.sitesTimedOutBody : MoVersionText.downBody(names(cut))) +
          (none.contains('mikan') ? MoVersionText.mikanNoneTail : '');
      actions = [
        MoButton(key: const ValueKey('mo-ver-empty-net'), label: MoNetText.networkSettings, kind: MoButtonKind.secondary, onTap: _networkSettings),
        MoButton(key: const ValueKey('mo-ver-retry'), label: MoVersionText.retry, kind: MoButtonKind.ghost, onTap: () => unawaited(_load(refresh: true))),
      ];
    } else {
      icon = Icons.search_off_rounded;
      title = MoVersionText.noneTitle;
      body = MoVersionText.noneBody(names(active));
      actions = [
        MoButton(key: const ValueKey('mo-ver-search'), label: MoVersionText.searchMikan, kind: MoButtonKind.secondary, onTap: () => unawaited(_searchDialog())),
        MoButton(key: const ValueKey('mo-ver-paste'), label: MoVersionText.pasteRss, kind: MoButtonKind.ghost, onTap: _pasteRss),
      ];
    }
    return _emptyBox(context, icon: icon, title: title, body: body, actions: actions);
  }

  /// 找番的开关关着时代替版本表的那一行。点「开启」就在原地开始查。
  Widget _offBlock(BuildContext context) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-ver-discover-off'),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [
        Expanded(child: Text(MoVersionText.discoverOff, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        const SizedBox(width: MoSpace.s5),
        MoButton(
          key: const ValueKey('mo-ver-discover-on'),
          label: MoDiscoverText.offEnable,
          small: true,
          onTap: () => unawaited(_discoverSettings.setEnabled(true)),
        ),
      ]),
    );
  }

  Widget _emptyBox(BuildContext context,
      {required IconData icon, required String title, required String body, required List<Widget> actions}) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-ver-empty'),
      margin: const EdgeInsets.only(top: MoSpace.s5),
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
      child: Column(children: [
        Icon(icon, size: 48, color: c.textDisabled),
        const SizedBox(height: MoSpace.s5),
        Text(title, key: const ValueKey('mo-ver-empty-title'), textAlign: TextAlign.center,
            style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        if (body.isNotEmpty) ...[
          const SizedBox(height: MoSpace.s3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(body, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ),
        ],
        const SizedBox(height: MoSpace.s6),
        Wrap(spacing: MoSpace.s4, runSpacing: MoSpace.s4, alignment: WrapAlignment.center, children: actions),
      ]),
    );
  }

  // ------------------------------------------------------------------ 其他发布（说明「其他发布」）

  bool _miscAll = false;

  List<Widget> _miscSection(BuildContext context, MoVersionGroup g) {
    final c = context.mo;
    final eps = [for (final r in g.rows) ...r.episodes]
      ..sort((a, b) => (b.row.published ?? DateTime(0)).compareTo(a.row.published ?? DateTime(0)));
    final shown = _miscAll || eps.length <= 5 ? eps : eps.take(5).toList();
    return [
      Padding(
        padding: const EdgeInsets.only(top: 32, bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(MoVersionText.miscTitle, key: const ValueKey('mo-ver-misc-title'),
              style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          const SizedBox(width: MoSpace.s4),
          Flexible(child: Text(MoVersionText.miscNote, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary))),
        ]),
      ),
      LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 1100 - 2 * 32;
        final rows = <Widget>[];
        for (final e in shown) {
          if (rows.isNotEmpty) rows.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
          rows.add(_miscRow(context, e, narrow: narrow));
        }
        return Container(
          key: ValueKey('mo-ver-group-${g.id}'),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            border: Border.all(color: c.borderSubtle),
            borderRadius: BorderRadius.circular(MoRadius.lg),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(MoRadius.lg), child: Column(children: rows)),
        );
      }),
      if (!_miscAll && eps.length > 5)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s3),
          child: Align(
            alignment: Alignment.centerLeft,
            child: MoButton(
              key: const ValueKey('mo-ver-misc-all'),
              label: MoVersionText.miscAll(eps.length),
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => setState(() => _miscAll = true),
            ),
          ),
        ),
    ];
  }

  /// 「其他发布」的一行：组名加标签（是什么、规格）；第二行来源和原标题；右边大小、发布时间、「下载」。
  Widget _miscRow(BuildContext context, MoVersionEpisode e, {required bool narrow}) {
    final c = context.mo;
    final rel = e.release;
    final group = rel.groups.isEmpty ? MoSiteVersionsText.noGroup : rel.groups.join('&');
    final kind = _miscKind(e);
    final sig = MoVersionSig.of(rel);
    final subs = '${sig.script?.label ?? ''}${sig.pack?.label ?? ''}';
    final tags = [
      if (kind != null) kind,
      if (rel.releaseSource != null) rel.releaseSource!,
      if (rel.resolution != null) rel.resolution!,
      if (subs.isNotEmpty) subs,
    ];
    final sources = [
      for (final s in const ['mikan', 'dmhy', 'acgrip'])
        if ((_merged?.sitesOfRow(e.row) ?? {e.row.site ?? 'mikan'}).contains(s)) MoVersionText.siteLabel(s),
    ].join('、');
    final inQbit = _added.contains(e.row.infoHash) || _tasks.of(e) != null;
    final size = e.row.size;
    return Container(
      key: ValueKey('mo-ver-misc-${e.row.infoHash}'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s5, MoSpace.s4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(group, style: MoText.bodySm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
              for (final t in tags) IntrinsicWidth(child: MoTag(t)),
            ]),
            const SizedBox(height: MoSpace.s2),
            Tooltip(
              message: e.row.title,
              waitDuration: const Duration(milliseconds: 500),
              child: Text('$sources · ${e.row.title}', maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false,
                  style: MoText.caption.copyWith(color: c.textTertiary)),
            ),
          ]),
        ),
        const SizedBox(width: MoSpace.s6),
        SizedBox(
          width: 116,
          child: Text(size == null ? '' : MoDlText.bytes(size), style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
        ),
        if (!narrow) ...[
          const SizedBox(width: MoSpace.s6),
          SizedBox(
            width: 124,
            child: Text(e.row.published == null ? '' : MoVersionText.when(e.row.published!, _now()),
                style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ),
        ],
        SizedBox(width: narrow ? MoSpace.s5 : MoSpace.s6),
        SizedBox(
          width: 148,
          child: Align(
            alignment: Alignment.centerRight,
            child: inQbit
                ? Text(MoSourceText.inQbit, style: MoText.caption.copyWith(color: c.textTertiary))
                : MoButton(
                    key: ValueKey('mo-ver-misc-dl-${e.row.infoHash}'),
                    label: MoVersionText.download,
                    kind: MoButtonKind.secondary,
                    small: true,
                    onTap: _busy ? null : () => unawaited(_add([e])),
                  ),
          ),
        ),
      ]),
    );
  }

  /// 「其他发布」一行头一个标签：认得出的写是什么（「Vol.1」「跨季」）。
  String? _miscKind(MoVersionEpisode e) {
    final m = RegExp(r'\bvol\.?\s*(\d{1,2})', caseSensitive: false).firstMatch(e.row.title);
    if (m != null) return 'Vol.${int.parse(m[1]!)}';
    final a = e.episode, b = e.episodeEnd;
    if (a != null && b != null) {
      final total = widget.subject.eps;
      if (total > 0 && (b > total || a > 1)) return MoVersionText.crossSeason;
      return MoVersionText.range(MoVersionText.n(a), MoVersionText.n(b));
    }
    return null;
  }

  // ------------------------------------------------------------------ ACG.RIP 更早的发布（说明 3）

  /// 要出「显示 ACG.RIP 更早的发布」的站（上一页是满的）。
  MoReleaseSite? get _moreSite {
    if (_mikanOnly) return null;
    for (final s in MoReleaseSite.values) {
      final v = _sites[s];
      if (v != null && v.hasMore && (v.state == MoSiteVersionsState.ok || v.state == MoSiteVersionsState.none)) return s;
    }
    return null;
  }

  /// 取「更早的发布」失败的站，是不是响应超时（键前面写「连不上 ACG.RIP」「ACG.RIP 响应超时」，键换成「重试」）。
  final Map<MoReleaseSite, bool> _moreFailed = {};

  Widget _moreButton(BuildContext context, MoReleaseSite s) {
    final c = context.mo;
    final name = MoVersionText.siteLabel(s.id);
    final loading = _moreLoading.contains(s);
    final failed = _moreFailed[s];
    return Padding(
      key: ValueKey('mo-ver-more-${s.id}'),
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        if (loading) ...[
          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: MoSpace.s3),
          Text(MoVersionText.moreLoading(name), style: MoText.bodySm.copyWith(color: c.textTertiary)),
        ] else ...[
          if (failed != null) ...[
            Text(failed ? MoVersionText.moreTimedOut(name) : MoVersionText.moreFailed(name), style: MoText.bodySm.copyWith(color: c.statusWarning)),
            const SizedBox(width: MoSpace.s3),
          ],
          MoButton(
            key: ValueKey('mo-ver-more-btn-${s.id}'),
            label: failed != null ? MoVersionText.retry : MoVersionText.more(name),
            icon: failed != null ? null : Icons.expand_more_rounded,
            kind: MoButtonKind.ghost,
            small: true,
            tooltip: MoVersionText.moreTip(name),
            onTap: () => unawaited(_loadMore(s)),
          ),
        ],
      ]),
    );
  }

  /// 蜜柑自己的几种情况（只开了蜜柑计划时，照原来整块写）。
  List<Widget> _mikanEmpty(BuildContext context, MoVersionsResult r) {
    switch (r.state) {
      case MoVersionsState.disabled || MoVersionsState.off:
        return const [];
      case MoVersionsState.notOnMikan:
        return [
          _empty(context, Icons.search_off_rounded, MoVersionText.notOnMikan, body: MoVersionText.notOnMikanBody, key: 'mo-ver-none', actions: [
            MoButton(key: const ValueKey('mo-ver-search'), label: MoVersionText.searchMikan, onTap: () => unawaited(_searchDialog())),
            MoButton(key: const ValueKey('mo-ver-paste'), label: MoVersionText.pasteRss, kind: MoButtonKind.ghost, onTap: _pasteRss),
          ]),
        ];
      case MoVersionsState.noReleases:
        // 新番常常是还没人发：这个结果会存 30 分钟（重开摩多也在），给一个「刷新」，不用干等
        return [
          _empty(context, Icons.inbox_outlined, MoVersionText.noReleases, key: 'mo-ver-nogroups', actions: [
            MoButton(key: const ValueKey('mo-ver-refresh-empty'), label: MoVersionText.refresh, onTap: () => unawaited(_load(refresh: true))),
          ]),
        ];
      case MoVersionsState.formatChanged:
        return [
          _empty(context, Icons.error_outline_rounded, MoVersionText.formatChanged, body: MoVersionText.formatChangedBody, key: 'mo-ver-format', actions: [
            MoButton(key: const ValueKey('mo-ver-paste'), label: MoVersionText.pasteRss, onTap: _pasteRss),
          ]),
        ];
      case MoVersionsState.unavailable:
        final conn = r.connectivity;
        return [
          _empty(
            context,
            Icons.cloud_off_outlined,
            r.timedOut
                ? MoVersionText.timedOutTitle(_v.host)
                : conn
                    ? MoVersionText.unreachableTitle(_v.host)
                    : _errorText(r.error),
            body: r.timedOut
                ? MoVersionText.timedOutBody
                : conn
                    ? MoVersionText.maybeProxy
                    : null,
            key: 'mo-ver-down',
            actions: [
              MoButton(key: const ValueKey('mo-ver-retry'), label: MoVersionText.retry, onTap: () => unawaited(_load(refresh: true))),
              if (conn) MoButton(label: MoNetText.networkSettings, kind: MoButtonKind.ghost, onTap: _networkSettings),
            ],
          ),
        ];
      case MoVersionsState.ok:
        if (widget.episode != null) return _foundBody(context, r);
        return [
          if (r.stale) _banner(context, r),
          ..._groupCards(context, _board.rows),
          ..._tail(context),
        ];
    }
  }

  String _errorText(Object? e) {
    if (e is MoMikanUnavailable) {
      if (e.timedOut) return MoVersionText.timedOut(_v.host);
      if (e.connectivity) return MoVersionText.unreachable(_v.host);
      final s = e.status;
      if (s != null && s != 429) return MoVersionText.httpError(s);
      return MoVersionText.tooFast(_v.retryMinutes());
    }
    return MoVersionText.unreachable(_v.host);
  }

  Widget _banner(BuildContext context, MoVersionsResult r) {
    final c = context.mo;
    return Container(
      key: const ValueKey('mo-ver-banner'),
      margin: const EdgeInsets.only(top: MoSpace.s5),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Row(children: [
        Icon(Icons.cloud_off_outlined, size: MoSize.icon.sm, color: c.statusWarning),
        const SizedBox(width: MoSpace.s4),
        Expanded(child: Text(_errorText(r.error), style: MoText.bodySm.copyWith(color: c.textPrimary))),
        if (r.connectivity) ...[
          const SizedBox(width: MoSpace.s5),
          MoButton(label: MoNetText.networkSettings, small: true, onTap: _networkSettings),
        ],
      ]),
    );
  }

  Widget _empty(BuildContext context, IconData icon, String title, {String? body, List<Widget> actions = const [], required String key}) {
    final c = context.mo;
    return Padding(
      key: ValueKey(key),
      padding: const EdgeInsets.only(top: MoSpace.s10, bottom: MoSpace.s6),
      child: Column(children: [
        Icon(icon, size: 40, color: c.textTertiary),
        const SizedBox(height: MoSpace.s6),
        Text(title, textAlign: TextAlign.center, style: MoText.title.copyWith(color: c.textPrimary)),
        if (body != null) ...[
          const SizedBox(height: MoSpace.s3),
          Text(body, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: MoSpace.s7),
          Wrap(spacing: MoSpace.s4, runSpacing: MoSpace.s4, alignment: WrapAlignment.center, children: actions),
        ],
      ]),
    );
  }

  Widget _skeleton(BuildContext context) {
    final c = context.mo;
    return Column(key: const ValueKey('mo-ver-loading'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 几个站时写在标题右边。
      if (_slow && _mikanOnly)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s5),
          child: Text(MoVersionText.siteSlow(MoVersionText.siteLabel('mikan')), key: const ValueKey('mo-ver-slow'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
        ),
      for (final h in const [112.0, 112.0, 56.0])
        Padding(padding: const EdgeInsets.only(top: MoSpace.s5), child: MoSkeleton(height: h, radius: MoRadius.lg)),
    ]);
  }

  MoSourceTasks get _tasks => MoSourceTasks(_dl.torrents, subjectId: widget.subject.id);

  /// 各组的卡片。[find]：找某一集，行尾只有「下载第 N 集」，不出「订阅」。
  List<Widget> _groupCards(BuildContext context, List<(MoVersionGroup, List<MoSourceRow>)> groups, {bool find = false}) {
    final layout = _board.layout;
    _drawn = [for (final (g, rows) in groups) for (final r in rows) (g, r)];
    final picked = _picked(_drawn);
    final subscribed = _v.subscriptionsOf(widget.subject.id).isNotEmpty;
    return [
      for (final (g, rows) in groups)
        () {
          final sub = _subOf(g);
          final sites = [for (final s in _sourcesOf(g)) MoVersionText.siteLabel(s)];
          // 放完的番不出「订阅」：常常只剩合集，订了可能一集都不会下。
          final canSubscribe = !find && sub == null && !widget.board.completion.ended && MoDiscoverVersions.canSubscribe(g, _show);
          final card = MoSourceCard(
            key: ValueKey('mo-ver-group-${g.id}'),
            group: g,
            sources: sites,
            layout: layout,
            rows: [
              for (final (i, row) in rows.indexed)
                MoSourceRowView(
                  key: ValueKey('mo-ver-row-${row.key}'),
                  row: row,
                  layout: layout,
                  specs: _specs(row.version),
                  head: layout.dense && i == 0
                      ? Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                          Flexible(child: MoSourceGroupName(g.name, oneLine: true)),
                          const SizedBox(width: MoSpace.s4),
                          MoSourceSites(group: g, sources: sites),
                        ])
                      : null,
                  actions: [
                    if (!find && sub != null && i == 0) _subscribedButton(g),
                    // 规格已经定了：一个组只在第一排放「订阅」。
                    if (canSubscribe && !row.batchOnly && (!subscribed || i == 0)) _subscribeButton(g, row),
                    if (find) _findAction(row) else if (row.countable.isNotEmpty) _rowDownload(row),
                  ],
                  focusNode: _nodeOf(row.key),
                  hintOf: (t) => moSourceHint(t, group: g.name, partial: _partial(g)),
                  selected: picked?.row.key == row.key ? picked!.keys : const {},
                  current: picked?.row.key == row.key ? (_sel.focus ?? picked!.keys.first) : null,
                  onSelect: (t, {required ctrl, required shift}) => _select(row, t, ctrl: ctrl, shift: shift),
                  onMove: (key, {required shift}) => _moveTo(row, key, shift: shift),
                  onEdge: ({required down, int? column}) => _leave(row, down: down, column: column),
                  strip: picked?.row.key == row.key ? _strip(context, [for (final t in row.all) if (picked!.keys.contains(t.key)) t]) : null,
                ),
            ],
          );
          // 一张卡片一层：几百块方块里变一块，只重画它那一张。
          return RepaintBoundary(key: _cardKeys[g.id] ??= GlobalKey(), child: card);
        }(),
    ];
  }

  Widget _subscribedButton(MoVersionGroup g) => MoButton(
        key: ValueKey('mo-ver-subscribed-${g.id}'),
        label: MoVersionText.subscribed,
        icon: Icons.notifications_active_rounded,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: () => unawaited(_openSubscribe()),
      );

  Widget _subscribeButton(MoVersionGroup g, MoSourceRow row) => MoButton(
        key: ValueKey('mo-ver-sub-${row.key}'),
        label: MoVersionText.subscribe,
        icon: Icons.notifications_outlined,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: () => unawaited(_openSubscribe((groupId: g.id, resolution: row.version.resolution, sig: row.version.sig))),
      );

  /// 行尾「下载 2 集」：这一排的空框都下，不用先选。停一会儿写是哪几集。
  Widget _rowDownload(MoSourceRow row) {
    final list = row.countable;
    final numbers = [for (final t in list) if (t.number != null) t.number!];
    return MoButton(
      key: ValueKey('mo-ver-dl-${row.key}'),
      label: MoSourceText.download(list.length),
      small: true,
      tooltip: !_connected ? _offText : (numbers.length == list.length ? moEpRanges(numbers) : null),
      onTap: !_connected || _busy ? null : () => unawaited(_download(list)),
    );
  }

  /// 选中以后下面那一条。
  Widget _strip(BuildContext context, List<MoSourceTile> tiles) {
    final c = context.mo;
    final dim = MoText.num(MoText.caption).copyWith(color: c.textTertiary);
    Widget download(List<MoSourceTile> list, String label, {bool primary = true}) => MoButton(
          key: const ValueKey('mo-ver-pick-dl'),
          label: label,
          icon: Icons.download_rounded,
          kind: primary ? MoButtonKind.primary : MoButtonKind.secondary,
          small: true,
          onTap: list.isEmpty || !_connected || _busy ? null : () => unawaited(_download(list)),
        );
    if (tiles.length > 1) {
      final can = [for (final t in tiles) if (t.canDownload) t];
      final size = _sizeOf(tiles);
      return MoSourceStrip(
        meta: _connected
            ? Text(MoSourceText.picked(tiles.length, size == 0 ? '' : MoDlText.bytes(size)), key: const ValueKey('mo-ver-pick-meta'), style: dim)
            : _offLine(context),
        action: [if (!_connected) _offAction(), download(can, MoSourceText.download(can.length))],
      );
    }
    final t = tiles.single;
    final e = t.release!;
    final view = t.own != null && !t.canDownload;
    final published = e.row.published;
    final size = e.row.size == null ? e.row.sizeText : MoDlText.bytes(e.row.size!);
    return MoSourceStrip(
      title: e.row.title,
      version: e.release.version,
      meta: _connected || view
          ? Text(
              [
                moSourceEpisode(t),
                if (size.isNotEmpty) size,
                if (published != null) MoVersionText.when(published, _now()),
                if (moSourceNote(t) case final note?) note,
              ].join(' · '),
              key: const ValueKey('mo-ver-pick-meta'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: dim)
          : _offLine(context),
      action: [
        if (view)
          MoButton(
            key: const ValueKey('mo-ver-pick-view'),
            label: MoVersionText.view,
            small: true,
            onTap: () => widget.onOpenTask != null ? widget.onOpenTask!(t.own!.hash) : widget.onOpenDownloads?.call(),
          )
        else ...[
          if (!_connected) _offAction(),
          // 已经有、别的组在下的也能再下一份。
          download([t], MoVersionText.download, primary: t.state == MoSourceState.open || t.state == MoSourceState.gone),
        ],
      ],
    );
  }

  String get _offText => _dl.managedMissing
      ? MoVersionText.qbitMissing
      : _dl.managedNotRunning
          ? MoVersionText.qbitIdle
          : MoVersionText.qbitUnreachable;

  /// 下载器没在运行时，灰字换成这一句。
  Widget _offLine(BuildContext context) {
    final c = context.mo;
    return Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
      const SizedBox(width: MoSpace.s3),
      Flexible(
        child: Text(_offText,
            key: const ValueKey('mo-ver-qbit-off'), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textSecondary)),
      ),
    ]);
  }

  Widget _offAction() => _dl.managedMissing
      ? MoButton(
          key: const ValueKey('mo-ver-qbit-settings'),
          label: MoVersionText.goSettings,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.downloader),
        )
      : _dl.managedNotRunning
          ? MoButton(
              key: const ValueKey('mo-ver-qbit-start'),
              label: MoVersionText.startQbit,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_dl.startManaged()),
            )
          : MoButton(
              key: const ValueKey('mo-ver-qbit-retry'),
              label: MoVersionText.retry,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_dl.load()),
            );

  /// 找某一集时行尾唯一的键：「下载第 N 集」（只有合集里有这一集的写「下载合集」：只能整个加进去）。这一集媒体库已有、
  /// 下载里已有、刚加过时禁用，键上写状态。
  Widget _findAction(MoSourceRow row) {
    final t = row.having(widget.episode!)!;
    final added = _added.contains(t.release!.row.infoHash);
    final done = added || !t.canDownload || t.state == MoSourceState.have || t.state == MoSourceState.loading;
    final label = added
        ? MoVersionText.addedOne
        : t.state == MoSourceState.have
            ? MoSourceText.inLibrary
            : done
                ? MoSourceText.inQbit
                : t.batch
                    ? MoVersionText.downloadBatch
                    : MoVersionText.downloadEpisode(MoVersionText.n(widget.episode!));
    return MoButton(
      key: ValueKey('mo-ver-find-dl-${row.key}'),
      label: label,
      small: true,
      tooltip: done || _connected ? null : _offText,
      onTap: done || _busy || !_connected ? null : () => unawaited(_download([t])),
    );
  }

  List<String> _specs(MoVersionRow row) {
    final s = row.sig;
    final subs = '${s.script?.label ?? ''}${s.pack?.label ?? ''}';
    final out = [if (row.resolution != null) row.resolution!, if (subs.isNotEmpty) subs, if (s.codecLabel != null) s.codecLabel!];
    return out.isEmpty ? const [MoVersionText.unknownSpec] : out;
  }
}

/// 「搜索蜜柑计划」对话框（560 宽）：搜索框先填好番名，结果是单选列表，「用这部」返回蜜柑番剧 id。
class MoMikanSearchDialog extends StatefulWidget {
  const MoMikanSearchDialog({super.key, required this.versions, required this.initial});
  final MoDiscoverVersions versions;
  final String initial;

  @override
  State<MoMikanSearchDialog> createState() => _MoMikanSearchDialogState();
}

class _MoMikanSearchDialogState extends State<MoMikanSearchDialog> {
  late final _q = TextEditingController(text: widget.initial);
  List<MoMikanSearchHit>? _hits;
  bool _busy = false;
  Object? _error;
  int? _picked;
  final _requests = MoPageRequests();

  /// 过了 10 秒还没回来。
  bool _slow = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) unawaited(_search());
  }

  @override
  void dispose() {
    _requests.cancel();
    _slowTimer?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _slowTimer = Timer(_MoDiscoverVersionsSectionState._slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
    try {
      final hits = await _requests.run(() => widget.versions.searchMikan(q));
      if (!mounted) return;
      setState(() {
        _hits = hits;
        _picked = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      _slowTimer?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _slow = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final hits = _hits;
    Widget list;
    if (_slow) {
      list = Padding(
        padding: const EdgeInsets.symmetric(vertical: MoSpace.s7),
        child: Text(MoVersionText.siteSlow(MoVersionText.siteLabel('mikan')),
            key: const ValueKey('mo-mikan-search-slow'), textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textTertiary)),
      );
    } else if (_error != null) {
      final e = _error;
      final text = e is MoMikanUnavailable && e.connectivity
          ? (e.timedOut ? MoVersionText.timedOut(widget.versions.host) : MoVersionText.unreachable(widget.versions.host))
          : e is MoMikanFormatChanged
              ? MoVersionText.formatChanged
              : e is MoMikanUnavailable && e.status != null && e.status != 429
                  ? MoVersionText.httpError(e.status!)
                  : MoVersionText.tooFast(widget.versions.retryMinutes());
      list = Padding(
        padding: const EdgeInsets.symmetric(vertical: MoSpace.s7),
        child: Text(text, key: const ValueKey('mo-mikan-search-error'), textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.statusWarning)),
      );
    } else if (hits == null) {
      list = const SizedBox(height: MoSpace.s7);
    } else if (hits.isEmpty) {
      list = Padding(
        padding: const EdgeInsets.symmetric(vertical: MoSpace.s7),
        child: Text(MoVersionText.noResult,
            key: const ValueKey('mo-mikan-search-empty'), textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textTertiary)),
      );
    } else {
      list = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final h in hits)
              MoPressable(
                key: ValueKey('mo-mikan-hit-${h.id}'),
                onTap: () => setState(() => _picked = h.id),
                selected: _picked == h.id,
                semanticLabel: h.title,
                builder: (context, state) => Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                  decoration: BoxDecoration(
                    color: _picked == h.id ? c.stateSelected : (state.hovered ? c.stateHover : Colors.transparent),
                    borderRadius: BorderRadius.circular(MoRadius.md),
                  ),
                  child: Row(children: [
                    _MoRadioDot(on: _picked == h.id),
                    const SizedBox(width: MoSpace.s4),
                    Expanded(child: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))),
                  ]),
                ),
              ),
          ],
        ),
      );
    }
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoVersionText.searchTitle,
      autofocus: false,
      showClose: true,
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: MoTextInput(
              key: const ValueKey('mo-mikan-search-input'),
              controller: _q,
              icon: Icons.search_rounded,
              autofocus: true,
              onSubmitted: (_) => unawaited(_search()),
            ),
          ),
          const SizedBox(width: MoSpace.s4),
          _busy
              ? const SizedBox(width: 56, child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))))
              : MoButton(key: const ValueKey('mo-mikan-search-go'), label: MoVersionText.search, onTap: () => unawaited(_search())),
        ]),
        const SizedBox(height: MoSpace.s5),
        list,
      ]),
      actions: [
        MoButton(label: MoVersionText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-mikan-use'),
          label: MoVersionText.use,
          kind: MoButtonKind.primary,
          onTap: _picked == null ? null : () => Navigator.of(context).pop(_picked),
        ),
      ],
    );
  }
}

class _MoRadioDot extends StatelessWidget {
  const _MoRadioDot({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? c.accentDefault : c.borderStrong, width: 1.5)),
      child: on
          ? Center(child: Container(width: 8, height: 8, decoration: BoxDecoration(color: c.accentDefault, shape: BoxShape.circle)))
          : null,
    );
  }
}

/// 一个版本来源这次的情况（标题右边那一行、空状态用）。
enum _SiteSt { ok, loading, none, down }
