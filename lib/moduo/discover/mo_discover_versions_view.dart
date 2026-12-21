import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';

/// 文案。
abstract final class MoVersionText {
  // 在番剧页「片源」页签里，标题从「版本」改成「字幕组版本」。
  static const title = '字幕组版本';
  static const source = '蜜柑计划';
  static String updated(String ago) => '蜜柑计划 · $ago更新';
  static const refresh = '刷新';
  static const repin = '重新指定';
  static String upTo(String n) => '更新到第 $n 集';
  static String full(int n) => '全 $n 集';
  static const batch = '合集';
  static String range(String a, String b) => '第 $a–$b 集';
  static String episode(String n) => '第 $n 集';
  static const unknownSpec = '规格未知';
  static const download = '下载';
  static String summary(int n, int picked, String size) => picked == 0 ? '$n 条' : '$n 条 · 已选 $picked 条 · $size';
  static const pickNew = '选中未下载的';
  static String downloadPicked(int n) => n == 0 ? '下载选中的' : '下载选中的 $n 条';
  static const inLibrary = '媒体库已有';
  static const inQbit = '下载里已有';
  static const downloaded = '已下载过';
  static const failed = '添加失败';
  static const sameTorrent = '下载里已有这个种子';
  static String showEarlier(int n) => '显示更早的 $n 条';
  // 选集上面那一行，跟着 qBittorrent 的状态写。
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
  static const retry = '重试';
  static const formatChanged = '蜜柑计划的页面格式变了，暂时无法读取';
  static const formatChangedBody = '需等摩多更新，可先粘贴 RSS 订阅';
  static String httpError(int status) => '蜜柑计划返回错误（$status）';
  static String tooFast(int minutes) => '请求过于频繁，$minutes 分钟后重试';
  static const slow = '正在蜜柑计划上查找这部番…';
  static const searchTitle = '在蜜柑计划里找这部番';
  static const search = '搜索';
  static const noResult = '没有结果';
  static const cancel = '取消';
  static const use = '用这部';

  // 从番剧页订阅
  static const subscribe = '订阅';
  static const subscribed = '已订阅';
  static const viewSubscription = '查看订阅';
  static String sourceLine(String upTo) => upTo.isEmpty ? '蜜柑计划' : '蜜柑计划 · $upTo';
  static String subscribedToast(String title, String group) => '已订阅 $title · $group';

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
  static String siteNone(String names) => '$names 没有找到';
  static String siteDown(String names) => '$names 连不上';
  static String agoUpdated(String ago) => '$ago更新';
  static const allDown = '版本来源都连不上';
  static String someDown(String names) => '连不上$names';
  static String downBody(String names) => '$names 可能需要代理，或更换站点地址';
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
  static String moreTip(String name) => '$name 一次只给 30 条';
  static String siteSourceLine(String site, String keyword, String upTo) =>
      upTo.isEmpty ? '$site · 关键词「$keyword」' : '$site · 关键词「$keyword」 · $upTo';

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

/// 番剧页的「版本」一块：标题行、一个字幕组一张卡片、每个版本一行，
/// 点一行展开选集；几种状态（加载中、蜜柑上没有、暂无字幕组、连不上、格式变了）写在标题下面。
/// 这一步没有订阅键，也不留位置。
class MoDiscoverVersionsSection extends StatefulWidget {
  const MoDiscoverVersionsSection({
    super.key,
    required this.subject,
    this.versions,
    this.onNetworkSettings,
    this.onOpenDownloads,
    this.onOpenSubscription,
    this.poster,
    this.clock,
    this.onMikanFound,
    this.onMikanMissing,
    this.episode,
    this.onClearEpisode,
  });

  /// 找某一集：只留有这一集的版本（合集里有的也算），行尾「下载第 N 集」；null 是平常的版本表。
  final double? episode;

  /// 「第 N 集」筛选片的叉、「显示全部版本」：回到全部版本。
  final VoidCallback? onClearEpisode;

  /// 对上了蜜柑（「蜜柑计划收录」用）。
  final ValueChanged<int>? onMikanFound;

  /// 对照表给的 id 在蜜柑上取不到（搜索行不再标「蜜柑计划收录」）。
  final ValueChanged<int>? onMikanMissing;

  final MoBgmCatalogItem subject;

  /// 去订阅详情（字幕组卡片上的「已订阅」、订阅成功提示条的「查看」）。
  final ValueChanged<String>? onOpenSubscription;

  /// 订阅确认框里的小海报。
  final Widget? poster;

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
  MoMergedVersions? _merged;

  /// 每次重新取加一：换了番、刷新以后，晚到的旧结果不要。
  int _gen = 0;

  /// 正在取「更早的发布」的站。
  final Set<MoReleaseSite> _moreLoading = {};

  /// 版本表的各组（蜜柑和别的资源站并起来的）。
  List<MoVersionGroup> get _groups => _merged?.groups ?? _r?.groups ?? const [];

  void _remerge() {
    final r = _r;
    final ok = r != null && r.state == MoVersionsState.ok;
    final siteOk = [for (final v in _sites.values) if (v.state == MoSiteVersionsState.ok) v];
    if (siteOk.isEmpty) {
      _merged = null;
    } else if (ok && r.page == null) {
      // 没有蜜柑原页（测试注入的结果）：蜜柑的组照旧，别站的另起。
      final m = moMergeVersions(null, siteOk, single: moSubjectSingle(widget.subject));
      _merged = MoMergedVersions([...r.groups.where((g) => !g.misc), ...m.groups], m.extraRows);
    } else {
      _merged = moMergeVersions(ok ? r.page : null, siteOk, single: moSubjectSingle(widget.subject));
    }
  }
  bool _slow = false;
  Timer? _slowTimer;

  /// 展开着的那一行（[MoVersionRow.key]）；同时只展开一行。
  String? _open;

  /// 番剧页只列了一部分的组，取回来的完整列表。
  final Map<int, MoVersionGroup> _full = {};
  final Set<int> _fullLoading = {};
  final Map<int, Object> _fullError = {};

  Map<String, MoEpisodeLocal> _local = const {};
  Set<String> _qbit = const {};
  final Set<String> _picked = {};
  final Set<String> _added = {};
  final Set<String> _failed = {};
  bool _all = false;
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
      _reset();
      unawaited(_load());
    } else if (old.episode != widget.episode) {
      setState(() => _open = null);
      unawaited(_refreshFound());
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _dl.removeListener(_dlChanged);
    _v.subs.removeListener(_subsChanged);
    _v.feeds.removeListener(_subsChanged);
    _discoverSettings.removeListener(_discoverChanged);
    super.dispose();
  }

  void _dlChanged() {
    if (!mounted || _open == null) return;
    final q = _v.qbitHashes();
    if (q.length != _qbit.length || !q.containsAll(_qbit)) setState(() => _qbit = q);
  }

  void _reset() {
    _open = null;
    _full.clear();
    _fullLoading.clear();
    _fullError.clear();
    _picked.clear();
    _added.clear();
    _failed.clear();
    _all = false;
  }

  Future<void> _load({bool refresh = false}) async {
    _slowTimer?.cancel();
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _slow = false;
      if (refresh) _full.clear();
      _sites.clear();
    });
    for (final s in MoReleaseSite.values) {
      unawaited(_loadSite(s, gen, refresh: refresh));
    }
    _slowTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && _loading) setState(() => _slow = true);
    });
    final r = await _v.versions(widget.subject, refresh: refresh);
    _slowTimer?.cancel();
    if (!mounted || gen != _gen) return;
    // 对上了蜜柑的番，回到搜索结果时标「蜜柑计划收录」。
    if (r.mikanId != null) widget.onMikanFound?.call(widget.subject.id);
    if (r.mappedMissing) widget.onMikanMissing?.call(widget.subject.id);
    setState(() {
      _r = r;
      _loading = false;
      _slow = false;
      _remerge();
    });
    unawaited(_refreshFound());
    final open = _open;
    if (open != null) {
      final row = _rowOf(open);
      if (row == null) {
        setState(() => _open = null);
      } else {
        unawaited(_refreshLocal(row));
      }
    }
  }

  Future<void> _loadSite(MoReleaseSite site, int gen, {bool refresh = false}) async {
    MoSiteVersionsResult r;
    try {
      r = await _v.siteVersions(widget.subject, site, refresh: refresh);
    } catch (e) {
      debugPrint('[MoDiscoverVersions] ${site.id} 没取到：$e');
      r = MoSiteVersionsResult(site, MoSiteVersionsState.unavailable, error: e);
    }
    if (!mounted || gen != _gen) return;
    setState(() {
      _sites[site] = r;
      _remerge();
    });
    unawaited(_refreshFound());
  }

  Future<void> _loadMore(MoReleaseSite site) async {
    final prev = _sites[site];
    if (prev == null || _moreLoading.contains(site)) return;
    final gen = _gen;
    setState(() => _moreLoading.add(site));
    try {
      final r = await _v.siteVersionsMore(widget.subject, prev);
      if (!mounted || gen != _gen) return;
      setState(() {
        _sites[site] = r;
        _remerge();
      });
      _moreFailed.remove(site);
    } catch (e) {
      debugPrint('[MoDiscoverVersions] ${site.id} 更早的发布没取到：$e');
      if (mounted && gen == _gen) setState(() => _moreFailed.add(site));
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
  MoSubscription? _subOf(MoVersionGroup g) {
    if (g.siteOnly) {
      final site = MoDiscoverVersions.siteToSubscribe(g, _sites);
      final kw = site == null ? null : _sites[site]?.keyword;
      return site == null || kw == null ? null : _v.siteSubscriptionFor(site, kw, g.name);
    }
    final id = _r?.mikanId;
    return id == null ? null : _v.subscriptionFor(id, g.id);
  }

  /// 这一组能不能从番剧页订：蜜柑的组要对上了蜜柑；别站的组要知道用哪个站（「合集和其他」不能订）。
  bool _canSubscribeGroup(MoVersionGroup g) =>
      g.siteOnly ? MoDiscoverVersions.siteToSubscribe(g, _sites) != null : _r?.mikanId != null;

  Future<void> _subscribe(MoVersionGroup g, MoVersionRow row) async {
    final mikanId = _r?.mikanId;
    final siteKind = MoDiscoverVersions.siteToSubscribe(g, _sites);
    final site = siteKind == null ? null : _sites[siteKind];
    if (g.siteOnly ? site == null : mikanId == null) return;
    final s = widget.subject;
    final entries = await _v.feedEntriesOf(_groupView(g));
    if (!mounted) return;
    final r = await showInViewDialog<MoSubscribeResult>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoSubscribeDialog(
        subs: _v.subs,
        downloads: _dl,
        site: MoSiteSubscribe(
          subjectId: s.id,
          title: s.displayName,
          poster: widget.poster,
          groupName: g.name,
          sourceLine: site != null
              ? MoVersionText.siteSourceLine(MoVersionText.siteLabel(site.site.id), site.keyword!, _upTo(row))
              : MoVersionText.sourceLine(_upTo(row)),
          entries: entries,
          // 蜜柑的页上只列最近的几条，更早的另取（同展开那一行）。
          loadAll: _groupView(g).hasMore && !g.siteOnly
              ? () async {
                  await _fetchFull(g);
                  return _v.feedEntriesOf(_groupView(g));
                }
              : null,
          resolution: row.resolution,
          sig: row.sig,
          otherSubs: _v.subscriptionsOf(s.id).length,
          create: (draft, {required bool auto}) =>
              site != null ? _v.subscribeSite(s, site, g, draft: draft, auto: auto) : _v.subscribe(s, mikanId!, g, draft: draft, auto: auto),
        ),
      ),
    );
    if (r == null || !mounted) return;
    setState(() {});
    BlurSnackBar.show(context, MoVersionText.subscribedToast(s.displayName, g.name),
        actionText: MoVersionText.view, onAction: () => widget.onOpenSubscription?.call(r.sub.id));
    await moDownloadAired(context, _v.subs, r.sub, r.aired,
        done: (n) => MoAiredText.subscribedToast(s.displayName, n), onTasks: () => widget.onOpenDownloads?.call());
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ 找某一集

  /// 这一行里是 [n] 那一集的发布（合集行：覆盖到这一集的合集）；没有时 null。
  static MoVersionEpisode? episodeIn(MoVersionRow row, double n) {
    for (final e in row.episodes) {
      if (row.batch) {
        final a = e.episode, b = e.episodeEnd;
        if (a != null && b != null && a <= n && n <= b) return e;
      } else if (e.episode == n) {
        return e;
      }
    }
    return null;
  }

  /// 每个字幕组里有这一集的行。只按已经取到的发布算，不为了判断多发请求（字幕组只列了一部分时也一样）。
  List<(MoVersionGroup, List<(MoVersionRow, MoVersionEpisode)>)> _found(double n) => [
        for (final g in _groups)
          (g, [for (final row in _groupView(g).rows) if (episodeIn(row, n) case final e?) (row, e)]),
      ];

  /// 找某一集时，这一集在本机的状态（媒体库已有、下载里已有）：只读本机，不发请求。
  Future<void> _refreshFound() async {
    final n = widget.episode;
    if (n == null || _groups.isEmpty) return;
    final eps = [for (final (_, rows) in _found(n)) for (final (_, e) in rows) e];
    if (eps.isEmpty) return;
    await _refreshLocalOf(eps);
  }

  // ------------------------------------------------------------------ 行和选集

  MoVersionGroup _groupView(MoVersionGroup g) => _full[g.id] ?? g;

  MoVersionRow? _rowOf(String key) {
    for (final g in _groups) {
      for (final r in g.rows) {
        if (r.key == key) {
          final full = _full[g.id];
          if (full != null) {
            for (final fr in full.rows) {
              if (fr.key == key) return fr;
            }
          }
          return r;
        }
      }
    }
    return null;
  }

  Future<void> _toggle(MoVersionGroup g, MoVersionRow row) async {
    if (_open == row.key) {
      setState(() => _open = null);
      return;
    }
    setState(() {
      _open = row.key;
      _picked.clear();
      _failed.clear();
      _all = false;
      _local = const {};
      _qbit = _v.qbitHashes();
    });
    if (g.hasMore && !g.siteOnly && !_full.containsKey(g.id)) await _fetchFull(g);
    final now = _rowOf(row.key);
    if (now != null && _open == row.key) await _refreshLocal(now);
  }

  Future<void> _fetchFull(MoVersionGroup g) async {
    final id = _r?.mikanId;
    if (id == null) return;
    setState(() {
      _fullLoading.add(g.id);
      _fullError.remove(g.id);
    });
    try {
      final full = await _v.expandGroup(id, g, extra: _merged?.extraRows[g.id] ?? const []);
      if (!mounted) return;
      setState(() {
        if (full != null) _full[g.id] = full;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _fullError[g.id] = e);
    } finally {
      if (mounted) setState(() => _fullLoading.remove(g.id));
    }
  }

  Future<void> _refreshLocal(MoVersionRow row) => _refreshLocalOf(row.episodes);

  Future<void> _refreshLocalOf(List<MoVersionEpisode> episodes) async {
    try {
      final st = await _v.localStates(widget.subject.id, episodes);
      if (!mounted) return;
      setState(() {
        _local = st;
        _qbit = _v.qbitHashes();
      });
    } catch (e) {
      debugPrint('[MoDiscoverVersions] 本机状态没读出来：$e');
    }
  }

  bool _locked(MoVersionEpisode e) => _qbit.contains(e.row.infoHash) || _added.contains(e.row.infoHash);

  String? _status(MoVersionEpisode e) {
    final h = e.row.infoHash;
    if (_failed.contains(h)) return MoVersionText.failed;
    if (_added.contains(h)) return MoVersionText.inQbit;
    return switch (_local[h]) {
      MoEpisodeLocal.inLibrary => MoVersionText.inLibrary,
      MoEpisodeLocal.inQbit => MoVersionText.inQbit,
      MoEpisodeLocal.downloaded => MoVersionText.downloaded,
      _ => _qbit.contains(h) ? MoVersionText.inQbit : null,
    };
  }

  Future<void> _download(MoVersionRow row) async {
    final picked = [for (final e in row.episodes) if (_picked.contains(e.row.infoHash) && !_locked(e)) e];
    if (picked.isEmpty || _busy) return;
    final size = picked.fold<int>(0, (a, e) => a + (e.row.size ?? 0));
    if (picked.length > 10) {
      final ok = await moConfirm(
        context,
        title: MoVersionText.confirmTitle(picked.length),
        body: MoVersionText.confirmBody(MoDlText.bytes(size)),
        confirmLabel: MoVersionText.confirm,
        cancelLabel: MoVersionText.cancel,
      );
      if (!ok || !mounted) return;
    }
    await _add(picked);
  }

  /// 把这几条加进下载（选集的「下载选中的」、找某一集的「下载第 N 集」）。规矩和原来一样：只是加任务。
  Future<void> _add(List<MoVersionEpisode> picked) async {
    if (picked.isEmpty || _busy) return;
    setState(() => _busy = true);
    final r = await _v.download(widget.subject, picked);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _added.addAll(r.added);
      _failed
        ..removeAll(r.added)
        ..addAll(r.failed.keys);
      _picked.removeAll(r.added);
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
  Widget build(BuildContext context) {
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
  }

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
    final partial = missing.any((g) => _groupView(g).hasMore);
    final String? note = have.isEmpty
        ? MoVersionText.noneHave(label)
        : missing.isEmpty
            ? null
            : missing.length == 1
                ? (partial ? MoVersionText.oneNotFound(missing.single.name, label) : MoVersionText.oneMissing(missing.single.name, label))
                : (partial ? MoVersionText.othersNotFound(missing.length, label) : MoVersionText.othersMissing(missing.length, label));
    return [
      if (r.stale) _banner(context, r),
      for (final (g, rows) in have) _group(context, g, found: rows),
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
        const SizedBox(width: MoSpace.s6),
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
          Text(MoVersionText.siteLoading(names(l)), style: aside),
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
      if (by[_SiteSt.down] case final l?)
        Text(MoVersionText.siteDown(names(l)), key: const ValueKey('mo-ver-sites-down'), style: aside.copyWith(color: c.statusWarning)),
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
      for (final g in cards) _group(context, g),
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
      title = down.length == active.length ? MoVersionText.allDown : MoVersionText.someDown(names(down));
      body = MoVersionText.downBody(names(down)) + (none.contains('mikan') ? MoVersionText.mikanNoneTail : '');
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
    final st = _status(e);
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
            child: st != null && _locked(e)
                ? Text(st, style: MoText.caption.copyWith(color: c.textTertiary))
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

  /// 取「更早的发布」失败的站（键前面写「连不上 ACG.RIP」，键换成「重试」）。
  final Set<MoReleaseSite> _moreFailed = {};

  Widget _moreButton(BuildContext context, MoReleaseSite s) {
    final c = context.mo;
    final name = MoVersionText.siteLabel(s.id);
    final loading = _moreLoading.contains(s);
    final failed = _moreFailed.contains(s);
    return Padding(
      key: ValueKey('mo-ver-more-${s.id}'),
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        if (loading) ...[
          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: MoSpace.s3),
          Text(MoVersionText.moreLoading(name), style: MoText.bodySm.copyWith(color: c.textTertiary)),
        ] else ...[
          if (failed) ...[
            Text(MoVersionText.moreFailed(name), style: MoText.bodySm.copyWith(color: c.statusWarning)),
            const SizedBox(width: MoSpace.s3),
          ],
          MoButton(
            key: ValueKey('mo-ver-more-btn-${s.id}'),
            label: failed ? MoVersionText.retry : MoVersionText.more(name),
            icon: failed ? null : Icons.expand_more_rounded,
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
            conn ? MoVersionText.unreachableTitle(_v.host) : _errorText(r.error),
            body: conn ? MoVersionText.maybeProxy : null,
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
          for (final g in _cards) _group(context, g),
          ..._tail(context),
        ];
    }
  }

  String _errorText(Object? e) {
    if (e is MoMikanUnavailable) {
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
      if (_slow)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s5),
          child: Text(MoVersionText.slow, key: const ValueKey('mo-ver-slow'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
        ),
      for (final h in const [112.0, 112.0, 56.0])
        Padding(padding: const EdgeInsets.only(top: MoSpace.s5), child: MoSkeleton(height: h, radius: MoRadius.lg)),
    ]);
  }

  /// [found]：找某一集时这个组里有这一集的行（行尾只有「下载第 N 集」，不出「订阅」、不展开选集）。
  Widget _group(BuildContext context, MoVersionGroup g0, {List<(MoVersionRow, MoVersionEpisode)>? found}) {
    final c = context.mo;
    final g = _groupView(g0);
    final sub = _subOf(g0);
    // 左列不到 760 宽时收一收：字幕组那一格 184 → 148，不写发布时间。
    return LayoutBuilder(builder: (context, box) {
      final narrow = box.maxWidth < 760;
      final rows = <Widget>[];
      if (found != null) {
        for (final (row, e) in found) {
          if (rows.isNotEmpty) rows.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
          rows.add(_row(context, g0, row, false, found: e, narrow: narrow));
        }
      } else {
        for (final row in g.rows) {
          if (rows.isNotEmpty) rows.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
          final open = _open == row.key;
          rows.add(_row(context, g0, row, open, canSubscribe: sub == null && !row.batch && _canSubscribeGroup(g0), narrow: narrow));
          if (open) rows.add(_episodes(context, g0, row));
        }
      }
      return Container(
      key: ValueKey('mo-ver-group-${g.id}'),
      margin: const EdgeInsets.only(top: MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoRadius.lg),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: narrow ? 148 : 184,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s6, MoSpace.s4, MoSpace.s6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.name, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold, height: 24 / 15)),
                  // 来源（说明「组头的来源」）：组名下面一行灰字，每个组都写；站名之间空 8，放不下整个站名换行。
                  const SizedBox(height: MoSpace.s1),
                  Wrap(
                    key: ValueKey('mo-ver-src-${g.id}'),
                    spacing: MoSpace.s4,
                    children: [
                      for (final s in _sourcesOf(g0))
                        Text(MoVersionText.siteLabel(s), style: MoText.caption.copyWith(color: c.textTertiary, height: 18 / 12)),
                    ],
                  ),
                  // 字幕组这一层标「已订阅」，点了去那条订阅的详情。
                  if (sub != null) ...[
                    const SizedBox(height: MoSpace.s3),
                    Transform.translate(
                      offset: Offset(-MoSize.control.paddingSm, 0),
                      child: MoButton(
                        key: ValueKey('mo-ver-subscribed-${g.id}'),
                        label: MoVersionText.subscribed,
                        icon: Icons.notifications_active_rounded,
                        kind: MoButtonKind.ghost,
                        small: true,
                        tooltip: MoVersionText.viewSubscription,
                        onTap: widget.onOpenSubscription == null ? null : () => widget.onOpenSubscription!(sub.id),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: c.borderSubtle),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)),
          ]),
        ),
      ),
    );
    });
  }

  List<String> _specs(MoVersionRow row) {
    final s = row.sig;
    final subs = '${s.script?.label ?? ''}${s.pack?.label ?? ''}';
    final out = [if (row.resolution != null) row.resolution!, if (subs.isNotEmpty) subs, if (s.codecLabel != null) s.codecLabel!];
    return out.isEmpty ? const [MoVersionText.unknownSpec] : out;
  }

  String _upTo(MoVersionRow row) {
    if (row.batch) {
      final e = row.episodes.isEmpty ? null : row.episodes.first;
      final a = e?.episode, b = e?.episodeEnd;
      if (a != null && b != null) return MoVersionText.range(MoVersionText.n(a), MoVersionText.n(b));
      return MoVersionText.batch;
    }
    final last = row.latestEpisode;
    if (last == null) return '';
    final total = widget.subject.eps;
    if (total > 0 && last >= total) return MoVersionText.full(total);
    return MoVersionText.upTo(MoVersionText.n(last));
  }

  Widget _row(BuildContext context, MoVersionGroup g, MoVersionRow row, bool open,
      {bool canSubscribe = false, MoVersionEpisode? found, bool narrow = false}) {
    final c = context.mo;
    final updated = row.updated;
    return MoPressable(
      key: ValueKey('mo-ver-row-${row.key}'),
      onTap: found != null ? null : () => unawaited(_toggle(g, row)),
      focusable: false,
      semanticLabel: _specs(row).join(' '),
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        color: open ? c.stateSelected : (state.hovered ? c.stateHover : Colors.transparent),
        padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s5, MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
              if (row.batch) const MoTag(MoVersionText.batch, outline: true),
              for (final t in _specs(row)) IntrinsicWidth(child: MoTag(t)),
            ]),
          ),
          const SizedBox(width: MoSpace.s6),
          SizedBox(width: 116, child: Text(_upTo(row), style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary))),
          if (!narrow) ...[
            const SizedBox(width: MoSpace.s6),
            SizedBox(
              width: 124,
              child: Text(updated == null ? '' : MoVersionText.when(updated, _now()),
                  style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ),
          ],
          SizedBox(width: narrow ? MoSpace.s5 : MoSpace.s6),
          // 操作区定宽 148、靠右：有没有「订阅」键，前面三列都在原位。
          SizedBox(
            width: 148,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (found != null)
                _findAction(row, found)
              else ...[
              if (canSubscribe) ...[
                MoButton(
                  key: ValueKey('mo-ver-sub-${row.key}'),
                  label: MoVersionText.subscribe,
                  icon: Icons.notifications_outlined,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(_subscribe(g, row)),
                ),
                const SizedBox(width: MoSpace.s2),
              ],
              MoButton(
                key: ValueKey('mo-ver-dl-${row.key}'),
                label: MoVersionText.download,
                small: true,
                trailingIcon: open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                onTap: () => unawaited(_toggle(g, row)),
              ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  /// 找某一集时行尾唯一的键：「下载第 N 集」（合集行写「下载合集」：只能整个加进去）。这一集媒体库已有、下载里已有、
  /// 刚加过时禁用，键上写状态。
  Widget _findAction(MoVersionRow row, MoVersionEpisode e) {
    final st = _status(e);
    final added = _added.contains(e.row.infoHash);
    final local = _local[e.row.infoHash];
    final done = added || _locked(e) || local == MoEpisodeLocal.inLibrary || local == MoEpisodeLocal.inQbit;
    final label = added
        ? MoVersionText.addedOne
        : done && st != null
            ? st
            : row.batch
                ? MoVersionText.downloadBatch
                : MoVersionText.downloadEpisode(MoVersionText.n(widget.episode!));
    return MoButton(
      key: ValueKey('mo-ver-find-dl-${row.key}'),
      label: label,
      small: true,
      onTap: done || _busy || _dl.connection != MoDownloadsConnection.connected ? null : () => unawaited(_add([e])),
    );
  }

  Widget _episodes(BuildContext context, MoVersionGroup g, MoVersionRow row) {
    final c = context.mo;
    final compact = MediaQuery.sizeOf(context).width < 1100;
    final eps = row.episodes;
    final picked = [for (final e in eps) if (_picked.contains(e.row.infoHash) && !_locked(e)) e];
    final size = picked.fold<int>(0, (a, e) => a + (e.row.size ?? 0));
    final connected = _dl.connection == MoDownloadsConnection.connected;
    final loadingFull = _fullLoading.contains(g.id);
    final fullError = _fullError[g.id];
    final shown = _all || eps.length <= 30 ? eps : eps.take(30).toList();
    final dim = MoText.num(MoText.bodySm).copyWith(color: c.textTertiary);

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s5, MoSpace.s4),
      child: Row(children: [
        Expanded(
          child: connected
              ? Text(MoVersionText.summary(eps.length, picked.length, MoDlText.bytes(size)),
                  key: const ValueKey('mo-ver-eps-summary'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary))
              : Row(children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
                  const SizedBox(width: MoSpace.s3),
                  Flexible(
                    child: Text(
                        _dl.managedMissing
                            ? MoVersionText.qbitMissing
                            : _dl.managedNotRunning
                                ? MoVersionText.qbitIdle
                                : MoVersionText.qbitUnreachable,
                        key: const ValueKey('mo-ver-qbit-off'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(color: c.textSecondary)),
                  ),
                ]),
        ),
        if (!connected) ...[
          const SizedBox(width: MoSpace.s4),
          if (_dl.managedMissing)
            MoButton(
              key: const ValueKey('mo-ver-qbit-settings'),
              label: MoVersionText.goSettings,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.downloader),
            )
          else if (_dl.managedNotRunning)
            MoButton(
              key: const ValueKey('mo-ver-qbit-start'),
              label: MoVersionText.startQbit,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_dl.startManaged()),
            )
          else
            MoButton(
              key: const ValueKey('mo-ver-qbit-retry'),
              label: MoVersionText.retry,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => unawaited(_dl.load()),
            ),
        ],
        const SizedBox(width: MoSpace.s4),
        MoButton(
          key: const ValueKey('mo-ver-pick-new'),
          label: MoVersionText.pickNew,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => setState(() {
            for (final e in eps) {
              if (_status(e) == null && !_locked(e)) _picked.add(e.row.infoHash);
            }
          }),
        ),
        const SizedBox(width: MoSpace.s4),
        MoButton(
          key: const ValueKey('mo-ver-download'),
          label: MoVersionText.downloadPicked(picked.length),
          kind: MoButtonKind.primary,
          icon: Icons.download_rounded,
          small: true,
          onTap: picked.isEmpty || !connected || _busy ? null : () => unawaited(_download(row)),
        ),
      ]),
    );

    final children = <Widget>[bar];
    if (loadingFull) {
      for (var i = 0; i < 3; i++) {
        children.add(const Padding(
          padding: EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s3, MoSpace.s5, MoSpace.s3),
          child: MoSkeleton(height: 16),
        ));
      }
    } else {
      if (fullError != null) {
        children.add(Padding(
          key: const ValueKey('mo-ver-full-error'),
          padding: const EdgeInsets.fromLTRB(MoSpace.s6, 0, MoSpace.s5, MoSpace.s4),
          child: Row(children: [
            Expanded(child: Text(_errorText(fullError), style: MoText.bodySm.copyWith(color: c.statusWarning))),
            MoButton(label: MoVersionText.retry, small: true, onTap: () => unawaited(_fetchFull(g))),
          ]),
        ));
      }
      for (final e in shown) {
        children.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
        children.add(_episodeRow(context, e, compact, dim));
      }
      if (shown.length < eps.length) {
        children.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: MoSpace.s3),
          child: Center(
            child: MoButton(
              key: const ValueKey('mo-ver-earlier'),
              label: MoVersionText.showEarlier(eps.length - shown.length),
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => setState(() => _all = true),
            ),
          ),
        ));
      }
    }
    return Container(
      key: const ValueKey('mo-ver-eps'),
      color: c.surfaceSunken,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  Widget _episodeRow(BuildContext context, MoVersionEpisode e, bool compact, TextStyle dim) {
    final c = context.mo;
    final h = e.row.infoHash;
    final locked = _locked(e);
    final on = _picked.contains(h) && !locked;
    final st = _status(e);
    final a = e.episode, b = e.episodeEnd;
    final label = a == null
        ? MoVersionText.batch
        : b != null
            ? MoVersionText.range(MoVersionText.n(a), MoVersionText.n(b))
            : MoVersionText.episode(MoVersionText.n(a));
    final version = e.release.version;
    final published = e.row.published;
    final box = Opacity(opacity: locked ? MoOpacity.disabled : 1, child: MoCheckBox(value: on));
    return MoPressable(
      key: ValueKey('mo-ver-ep-$h'),
      onTap: locked
          ? null
          : () => setState(() {
                if (!_picked.remove(h)) _picked.add(h);
              }),
      focusable: false,
      semanticLabel: label,
      builder: (context, state) => Container(
        height: 40,
        color: state.hovered && !locked ? c.stateHover : Colors.transparent,
        child: Row(children: [
          SizedBox(
            width: 44,
            child: Padding(
              padding: const EdgeInsets.only(left: MoSpace.s6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: locked ? Tooltip(message: MoVersionText.sameTorrent, child: box) : box,
              ),
            ),
          ),
          SizedBox(
            width: 104,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
              child: Row(children: [
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary))),
                if (version != null && version > 1) ...[
                  const SizedBox(width: MoSpace.s3),
                  IntrinsicWidth(child: MoTag('v$version')),
                ],
              ]),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
              child: Tooltip(
                message: e.row.title,
                waitDuration: const Duration(milliseconds: 500),
                child: Text(e.row.title, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: dim),
              ),
            ),
          ),
          SizedBox(
            width: 76,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
              child: Text(e.row.size == null ? e.row.sizeText : MoDlText.bytes(e.row.size!), maxLines: 1, style: dim),
            ),
          ),
          if (!compact)
            SizedBox(
              width: 132,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                child: Text(published == null ? '' : MoVersionText.when(published, _now()), maxLines: 1, style: dim),
              ),
            ),
          SizedBox(
            width: 136,
            child: Padding(
              padding: const EdgeInsets.only(left: MoSpace.s4, right: MoSpace.s5),
              child: Text(st ?? '',
                  key: ValueKey('mo-ver-st-$h'),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.caption.copyWith(color: st == MoVersionText.failed ? c.statusWarning : c.textTertiary)),
            ),
          ),
        ]),
      ),
    );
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

  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) unawaited(_search());
  }

  @override
  void dispose() {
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
    try {
      final hits = await widget.versions.searchMikan(q);
      if (!mounted) return;
      setState(() {
        _hits = hits;
        _picked = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final hits = _hits;
    Widget list;
    if (_error != null) {
      final e = _error;
      final text = e is MoMikanUnavailable && e.connectivity
          ? MoVersionText.unreachable(widget.versions.host)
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
