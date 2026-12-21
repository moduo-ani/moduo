import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/providers/watch_history_provider.dart';
import 'package:provider/provider.dart';
import 'package:nipaplay/moduo/account/mo_bangumi_dialogs.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelection, MoSelectable, MoSelectClaim, MoSelectionKeys, MoSelectionBackground;
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/library/mo_series_other_files.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';
import 'package:nipaplay/moduo/people/mo_people_widgets.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/series/mo_series_prefetch.dart';
import 'package:nipaplay/moduo/series/mo_series_related.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';

/// 番剧详情页的文字。
abstract final class MoSeriesText {
  static String play(String n) => '播放 第 $n 集';
  // 本机有的都看过了：按钮写「重看」。
  static String replay(String n) => '重看 第 $n 集';
  static String watchedTo(String t) => '看到 $t';
  static const subscribe = '订阅';
  static const noFiles = '本机还没有这部番的文件';
  static const viewSubscription = '查看订阅';
  static const waitingGroups = '已订阅，等字幕组更新';
  static const status = '状态';
  static const watched = '看到';
  static String ofTotal(int n) => '/ $n 集';
  static const eps = '集';
  static const rating = '我的评分';
  static const unrated = '未评分';
  static const episodes = '剧集';
  static const doneTag = '已看';
  static const newTag = '新';
  // 剧集列表：列标题和几种看完情况。
  static const colEp = '章节';
  static const colTitle = '标题';
  static const colAir = '放送日期';
  static const colState = '看完情况';
  static const doneFull = '已看完';
  static const notAired = '未放送';
  /// 放送日期：今年「10 月 4 日」，往年带年份。
  static String airDate(DateTime d, DateTime now) => d.year == now.year ? date(d) : '${d.year} 年 ${d.month} 月 ${d.day} 日';
  // 放送了、本机没有的集写「没有文件」，行尾「找片源」。
  static const noFile = '没有文件';
  static const findSource = '找片源';
  static const tonight = '今天';
  static String date(DateTime d) => '${d.month} 月 ${d.day} 日';
  static const markWatched = '标为看过';
  static const markUnwatched = '标为未看';
  static const subscription = '订阅';
  static const autoDownload = '自动下载';
  static const subscriptionSettings = '订阅设置';
  static const anyGroup = '不限';
  static const openFolder = '打开文件夹';
  static const showFiles = '查看文件';
  // 页签
  static const tabEpisodes = '剧集';
  static const tabSources = '片源';
  static const tabRelated = '关联';
  static const menuFiles = '文件';
  static const subscribedTag = '已订阅';
  static String localLine(int n, String size, String source) => '$n 集 · $size · $source';
  static String localFilesLine(int n, String size, String source) => '$n 个文件 · $size · $source';

  /// 另一台摩多连不上：[all] 是有文件的集全在那台上；不是时 [n] 只数别处没有的。[why] 是「连不上」或「的访问令牌不对」。
  static String peerDown(String names, int n, {required bool all, String why = '连不上'}) =>
      '$names$why，${all ? '这' : '有'} $n 集暂时播不了';
  static const peerTokenWrong = '的访问令牌不对';
  static String sources(int n) => '$n 个来源';
  static String noLocalLine(int aired) => '已放送 $aired 集 · 本机没有文件';

  /// 剧集还没取到（或没取成）时：不写「已放送 0 集」（不然在播的番会写成 0 集）。
  static const noLocal = '本机没有文件';
  static const loading = '正在取资料…';
  static String failed(String why) => '资料还没取到：$why';
  static const retry = '重试';
  static String staleSince(DateTime d, String source) => '资料更新于 ${d.month} 月 ${d.day} 日，现在连不上 $source';
  static const syncedBangumi = '已同步到 Bangumi';
  static const syncing = '正在同步…';
  static String pendingOffline(int n) => '$n 项改动待同步：连不上 Bangumi';
  static String pendingExpired(int n) => '$n 项改动待同步：令牌已到期';
  static String pendingOther(int n, String why) => '$n 项改动待同步：$why';
  static String remoteStill(String c) => 'Bangumi 上仍是「$c」';
  static const localOnly = '仅保存在本机';
  static const replaceToken = '更换令牌';
  static const afterMeta = '取到资料后同步';
  static const markToLibrary = '标成想看或在看后进媒体库';
  static String rangeWatched(int a, int b, bool watched) => '第 ${a == b ? '$a' : '$a–$b'} 集标为${watched ? '看过' : '未看'}';
  static const undo = '撤销';
  static const airing = '连载中';
  static const finished = '已完结';
  // 写开播的那个月，和搜索结果、找番卡片一样（以前写季度的第一个月，9 月底开播写成 7 月）。
  static String season(DateTime d) => '${d.year} 年 ${d.month} 月';
  static const otherFiles = '其他文件';
  static const otherUnmatched = '未对上集';
  static const otherMaybe = '可能是这部番';
  static const otherWaiting = '等章节';
  static String otherMore(int n) => '还有 $n 个';
  static const otherAssign = '指定';
}

String _num(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

String _clock(int ms) {
  final s = ms ~/ 1000;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

String _bytes(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).round()} MB';
  return '${(b / 1024).round()} KB';
}

/// 一集在页面上的样子。
class _EpRow {
  _EpRow({required this.number, required this.title, this.episodeId, this.file, this.files = const [], this.history, this.watched = false, this.airdate});
  final double number;
  final String title;
  final int? episodeId;
  final MoSubjectFile? file;

  /// 这一集本机的全部文件（不止一个时「…」菜单里列出来）。
  final List<MoSubjectFile> files;
  final WatchHistoryItem? history;
  final bool watched;
  final DateTime? airdate;

  bool get started => history != null && moHistoryStarted(history!) && !moHistoryCompleted(history!);
}

/// 全应用唯一的番剧详情页（代替找番原来的番剧页）。
///
/// 资料头、我的记录（状态、看到、评分、同步那一行）、剧集、订阅和文件、版本、署名。改了立刻存本机；
/// 一次改了不止一集时出一条带「撤销」的提示条。
class MoSeriesPage extends StatefulWidget {
  /// 测试用：换掉开播（记下要播的路径，不真的打开播放器）。
  @visibleForTesting
  static void Function(String path)? debugPlay;

  const MoSeriesPage({
    super.key,
    required this.item,
    required this.discover,
    required this.posters,
    this.onBack,
    this.backLabel = MoDiscoverText.title,
    this.onOpenSubscription,
    this.onOpenDownloads,
    this.onShowFiles,
    this.onNetworkSettings,
    this.versions,
    this.tracking,
    this.sync,
    this.account,
    this.filesOf,
    this.historyOf,
    this.episodesOf,
    this.clock,
    this.otherFilesOf,
    this.correction,
    this.libraryChanges,
    this.initialTab,
    this.relatedOf,
    this.seriesIndex,
    this.onOpenRelated,
    this.charactersOf,
  });

  /// 测试用：换掉读「角色」的地方（默认 [MoDiscover.characters]）。
  final Future<List<MoCharacterEntry>?> Function(int subjectId)? charactersOf;

  /// 进来时停在哪个页签：null 是「剧集」。后退、前进回到这一页时用离开时的页签。
  final MoSeriesTab? initialTab;

  /// 测试用：换掉读「关联」的地方（默认 [MoDiscover.related]，跟着条目资料走）。
  final Future<List<MoRelatedItem>?> Function(int subjectId)? relatedOf;

  /// 「关联」里每一部在媒体库里的样子（有没有文件、追番状态）；默认 [MoSeriesIndex.instance]。
  final MoSeriesIndex? seriesIndex;

  /// 点了「关联」里的一部；null 时照外框的导航开那部番的番剧页。
  final ValueChanged<MoRelatedItem>? onOpenRelated;

  final MoBgmCatalogItem item;
  final MoDiscover discover;
  final MoDiscoverPosters posters;
  /// 「← 本季新番」；媒体库里（左边有中栏）不放这一键，传 null。
  final VoidCallback? onBack;

  /// 「← 本季新番」：从哪个页签来就写哪个。
  final String backLabel;
  final ValueChanged<String>? onOpenSubscription;
  final VoidCallback? onOpenDownloads;

  /// 「文件」卡片的「查看文件」：切到媒体库的文件夹看法、选中这部番的文件夹；null 时不出这个键。
  final VoidCallback? onShowFiles;
  final VoidCallback? onNetworkSettings;
  final MoDiscoverVersions? versions;
  final MoTracking? tracking;
  final MoBangumiSync? sync;
  final MoBangumiAccount? account;

  /// 测试用：换掉读媒体库、观看记录、剧集的地方。
  final Future<List<MoSubjectFile>> Function(int subjectId)? filesOf;
  final Future<List<WatchHistoryItem>> Function()? historyOf;
  final Future<List<MoBgmEpisode>?> Function(int subjectId)? episodesOf;
  final DateTime Function()? clock;

  /// 测试用：换掉「其他文件」的查询（[names] 是这部番的中文名、原名、别名）。
  final Future<MoOtherFiles> Function(int subjectId, List<String> names)? otherFilesOf;

  /// 「其他文件」的「指定」打开的单个文件指定对话框用的读写；null 时用默认的。
  final MoLibraryCorrection? correction;

  /// 库有变化时通知（重读本机文件和「其他文件」）；null 时用番剧列表（[MoSeriesIndex.instance]）。
  final Listenable? libraryChanges;

  @override
  State<MoSeriesPage> createState() => _MoSeriesPageState();
}

class _MoSeriesPageState extends State<MoSeriesPage> {
  late MoBgmCatalogItem _item = widget.item;
  bool _loading = true;
  Object? _error;
  DateTime? _fetchedAt;
  List<MoBgmEpisode>? _episodes;
  List<MoSubjectFile> _files = const [];
  Map<String, WatchHistoryItem> _history = const {};

  /// 能不能写「本机没有文件」、出「找片源」了：从媒体库中栏点进来、提前读（[_pre]）还没读完时先不写（换一部番时闪一下）。
  bool _localLoaded = true;

  /// 媒体库中栏提前读的那一份（[MoSeriesPrefetch]）；番剧页注入了自己的数据来源时不用。
  MoSeriesPrefetchEntry? _pre;
  MoTrackRecord? _record;
  MoSubjectSyncInfo _syncInfo = const MoSubjectSyncInfo();
  /// 当前的页签；「找片源」带着的集数。
  late MoSeriesTab _tab = widget.initialTab ?? MoSeriesTab.episodes;
  double? _findEp;
  List<MoRelatedItem>? _related;

  /// 「角色」页签的资料；没取到、没有角色时 null 或空的，不出这个页签。
  List<MoCharacterEntry>? _characters;

  /// 官方来源：用 `/persons` 补上人物 id 的导演、制作公司；摩多服务的条目自己带着。
  MoSubjectFacts? _personFacts;
  final _ratingKey = GlobalKey();
  final _scroll = ScrollController();
  final _tabsKey = GlobalKey();

  /// 这一页对应的历史里那一条路由：后退、前进回来时按它找回离开时的页签和滚动位置。
  MoRoute? _routeKey;
  double? _pendingScroll;
  MoOtherFiles _other = MoOtherFiles.empty;
  bool _otherOpen = false;
  Timer? _libraryDebounce;
  Listenable? _libraryChanges;
  WatchHistoryProvider? _watchHistory;
  Timer? _historyDebounce;
  final _epController = TextEditingController();
  final _epFocus = FocusNode();

  MoTracking get _tracking => widget.tracking ?? MoTracking.instance;
  MoBangumiSync get _sync => widget.sync ?? MoBangumiSync.instance;
  MoBangumiAccount get _account => widget.account ?? MoBangumiAccount.instance;
  DateTime _now() => (widget.clock ?? DateTime.now)();
  int get _id => widget.item.id;
  MoSeriesIndex get _index => widget.seriesIndex ?? MoSeriesIndex.instance;

  /// 剧集列表的选中：单击只选中这一行，双击或回车才打开，和来源目录的文件列表一个手感。
  final MoSelection _epSel = MoSelection();
  final FocusNode _epListFocus = FocusNode(debugLabel: 'mo-series-ep-list');

  @override
  void initState() {
    super.initState();
    _epSel.addListener(_rebuild);
    MoPeerSync.instance.addListener(_rebuild);
    _tracking.addListener(_reloadRecord);
    _sync.addListener(_reloadRecord);
    _account.addListener(_rebuild);
    _epFocus.addListener(() {
      if (!_epFocus.hasFocus) _commitEpInput();
    });
    _pre = (widget.filesOf == null && widget.episodesOf == null && widget.historyOf == null) ? MoSeriesPrefetch.of(_id) : null;
    // 提前读完的部分第一帧就用上（不等下一帧）。
    final pre = _pre;
    // 本机文件还没读到时先不写「本机没有文件」（读本机的库只要几十毫秒）：以前没有提前读的（找番页、概览卡片、键盘
    // 打开）第一帧就写，文件明明在也要等剧集取回来才改过来。
    _localLoaded = pre != null && (pre.filesValue?.isEmpty ?? false);
    if (pre != null) {
      final sv = pre.subjectValue;
      if (sv != null) _applySubject(sv.$1, sv.$2);
      if (pre.localDone) _applyLocal(pre.filesValue!, pre.episodesValue, pre.historyValue!);
    }
    unawaited(_loadSubject());
    unawaited(_loadLocal());
    // 「其他文件」等条目资料到了再找（资料里有别名，先找一次再加上别名找，数会从 39 跳到 79）：见 [_loadSubject]。
    _libraryChanges = widget.libraryChanges ?? MoSeriesIndex.instance;
    _libraryChanges!.addListener(_libraryChanged);
    unawaited(_reloadRecord());
    // 第一次同步只取了在看、看过、搁置的逐集；打开别的番时补一次。
    unawaited(_sync.refreshEpisodesOf(_id));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 观看记录变了（这一页开着时去播了一集、返回）：重算各集的「看到」、主按钮和「新」（原来要重开这一页才对）。
    WatchHistoryProvider? history;
    try {
      history = Provider.of<WatchHistoryProvider>(context, listen: false);
    } catch (_) {
      history = null;
    }
    if (!identical(history, _watchHistory)) {
      _watchHistory?.removeListener(_historyChanged);
      _watchHistory = history?..addListener(_historyChanged);
    }
    if (_routeKey != null) return;
    // 历史里的这一条：回到它时（后退、前进）用离开时的页签和位置；新开的按 [initialTab]（不记上次停在哪）。
    final route = context.getInheritedWidgetOfExactType<MoNavScope>()?.notifier?.current;
    final mine = switch (route) {
      MoLibraryRoute(:final subjectId) => subjectId == _id,
      MoSubjectRoute(:final item) => item.id == _id,
      _ => false,
    };
    if (!mine) return;
    _routeKey = route;
    final m = _moSeriesMemory[route!];
    if (m != null) {
      _tab = m.tab;
      _findEp = m.findEp;
      _pendingScroll = m.scroll;
    }
  }

  void _remember() {
    final k = _routeKey;
    if (k == null) return;
    _moSeriesMemory[k] = _MoSeriesMemory(_tab, _findEp, _scroll.hasClients ? _scroll.offset : (_pendingScroll ?? 0));
  }

  void _restoreScroll() {
    final want = _pendingScroll;
    if (want == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _pendingScroll = null;
      _scroll.jumpTo(want.clamp(0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _remember();
    _epSel.removeListener(_rebuild);
    MoPeerSync.instance.removeListener(_rebuild);
    _epSel.dispose();
    _epListFocus.dispose();
    _scroll.dispose();
    _tracking.removeListener(_reloadRecord);
    _sync.removeListener(_reloadRecord);
    _account.removeListener(_rebuild);
    _libraryChanges?.removeListener(_libraryChanged);
    _libraryDebounce?.cancel();
    _watchHistory?.removeListener(_historyChanged);
    _historyDebounce?.cancel();
    _epController.dispose();
    _epFocus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSubject() async {
    final pre = _pre;
    final ({MoBgmCatalogItem? item, Object? error}) r;
    final MoMetaSubject? meta;
    if (pre != null) {
      (r, meta) = await pre.subject;
    } else {
      r = await widget.discover.subject(_id);
      meta = await MoMetaStore.current?.subject(_id);
    }
    if (!mounted) return;
    setState(() => _applySubject(r, meta));
    unawaited(_loadOther());
    // 「关联」跟着条目资料走：摩多服务来源读刚存下的条目（不发请求），官方来源多一个请求。
    unawaited(_loadRelated());
    // 角色一个请求；官方来源再取一次制作人员（给导演、制作公司补人物 id）。都缓存 30 天。
    unawaited(_loadCharacters());
    unawaited(_loadPersons());
  }

  Future<void> _loadCharacters() async {
    if (_metaFailed) return;
    List<MoCharacterEntry>? list;
    try {
      final f = widget.charactersOf;
      list = f != null ? await f(_id) : await widget.discover.characters(_id);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _characters = list);
  }

  Future<void> _loadPersons() async {
    if (_metaFailed || MoNet.instance.sourceIsModuo) return;
    final f = _item.facts;
    if (f.directors.isEmpty && f.studios.isEmpty) return;
    final persons = await widget.discover.subjectPersons(_id);
    if (!mounted || persons == null || persons.isEmpty) return;
    setState(() => _personFacts = _item.facts.withPersons(persons));
  }

  MoSubjectFacts get _facts => _personFacts ?? _item.facts;

  void _applySubject(({MoBgmCatalogItem? item, Object? error}) r, MoMetaSubject? meta) {
    {
      _loading = false;
      _error = r.error;
      _fetchedAt = meta?.fetchedAt;
      final full = r.item;
      if (full != null) {
        _item = MoBgmCatalogItem(
          id: full.id,
          name: full.name.isNotEmpty ? full.name : _item.name,
          nameCn: full.nameCn.isNotEmpty ? full.nameCn : _item.nameCn,
          date: full.date ?? _item.date,
          airWeekday: full.airWeekday ?? _item.airWeekday,
          imageUrl: _item.imageUrl ?? full.imageUrl,
          largeImageUrl: full.largeImageUrl ?? _item.largeImageUrl,
          score: full.score ?? _item.score,
          rank: full.rank ?? _item.rank,
          ratingTotal: full.ratingTotal > 0 ? full.ratingTotal : _item.ratingTotal,
          eps: full.eps > 0 ? full.eps : _item.eps,
          platform: full.platform.isNotEmpty ? full.platform : _item.platform,
          tags: full.tags.isNotEmpty ? full.tags : _item.tags,
          summary: full.summary.isNotEmpty ? full.summary : _item.summary,
          nsfw: full.nsfw || _item.nsfw,
          mikanId: full.mikanId ?? _item.mikanId,
          facts: full.facts.isEmpty ? _item.facts : full.facts,
        );
      }
    }
  }

  Future<void> _loadRelated() async {
    List<MoRelatedItem>? g;
    try {
      final f = widget.relatedOf;
      g = f != null ? await f(_id) : await widget.discover.related(_id, includeNsfw: MoNet.instance.showAdultNow);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _related = g);
  }

  /// [filesOnly]：库变了以后只重读本机文件和观看记录，剧集照旧（不再去取资料）。
  Future<void> _loadLocal({bool filesOnly = false}) async {
    // 本机文件、剧集、观看记录三样同时读；媒体库中栏提前读过的（[MoSeriesPrefetch]）直接用那一份。
    final pre = filesOnly ? null : _pre;
    Future<List<MoSubjectFile>> filesF() async {
      try {
        final f = widget.filesOf;
        return f != null ? await f(_id) : await (await MoLibraryStore.instance()).filesOfSubject(_id);
      } catch (_) {
        return const [];
      }
    }

    Future<List<MoBgmEpisode>?> epsF() async {
      if (filesOnly) return _episodes;
      final e = widget.episodesOf;
      if (e == null) return moSeriesDefaultEpisodes(_id);
      try {
        return await e(_id);
      } catch (_) {
        return (await MoMetaStore.current?.episodes(_id))?.episodes;
      }
    }

    Future<List<WatchHistoryItem>> historyF() async {
      try {
        final h = widget.historyOf;
        return h != null ? await h() : await WatchHistoryDatabase.instance.getAllWatchHistory();
      } catch (_) {
        return const [];
      }
    }

    final filesFuture = pre?.files ?? filesF(), epsFuture = pre?.episodes ?? epsF(), historyFuture = pre?.history ?? historyF();
    final files = await filesFuture;
    // 有没有本机文件看文件列表就知道：读到就可以写「本机没有文件」（剧集、观看记录接着读）。
    if (!_localLoaded && files.isEmpty && mounted) setState(() => _localLoaded = true);
    // 本机文件和观看记录都在本机，读到就先画；剧集先用本机存着的（[_cachedEpisodes]），不等联网取。剧集资料过期了
    // （在播的番一天）要重新取，服务慢、连不上、启动时排着一串别的刷新时，以前要等它回来或超时才露出本机文件，
    // 中间写着「已放送 0 集 · 本机没有文件」。
    final all = await historyFuture;
    if (!mounted) return;
    if (!filesOnly && files.isNotEmpty && !_localLoaded) {
      final cached = await _cachedEpisodes(pre);
      if (!mounted) return;
      setState(() => _applyLocal(files, cached, all));
      _restoreScroll();
    }
    final eps = await epsFuture;
    if (!filesOnly && eps != null && eps.isNotEmpty) unawaited(_tracking.reconcile(_id, eps));
    if (!mounted) return;
    // 取剧集失败时（返回 null）接着用已经画上的那份，不清掉
    setState(() => _applyLocal(files, eps ?? _episodes, all));
    _restoreScroll();
  }

  /// 本机存着的剧集（不管新不新鲜，一个请求都不发）；测试注入了剧集来源时不用（那边自己就快）。
  Future<List<MoBgmEpisode>?> _cachedEpisodes(MoSeriesPrefetchEntry? pre) async {
    if (widget.episodesOf != null) return null;
    if (pre?.episodesValue != null) return pre!.episodesValue;
    try {
      return (await MoMetaStore.current?.episodes(_id))?.episodes;
    } catch (_) {
      return null;
    }
  }

  void _applyLocal(List<MoSubjectFile> files, List<MoBgmEpisode>? eps, List<WatchHistoryItem> all) {
    _files = files;
    _episodes = eps;
    _history = moSeriesHistoryOf(files, all);
    _localLoaded = true;
  }

  /// 观看记录变了：防抖 300 毫秒，用内存里的那份重算这一页的观看记录（不重读文件和剧集）。播放中进度一直在写，这一页在播放层下面，
  /// 重算只是一次查表。
  void _historyChanged() {
    _historyDebounce?.cancel();
    _historyDebounce = Timer(const Duration(milliseconds: 300), () {
      final h = _watchHistory;
      if (!mounted || h == null) return;
      setState(() => _history = moSeriesHistoryOf(_files, h.history));
    });
  }

  /// 库变了（扫描、识别、指定以后番剧列表重读了）：重读本机文件和「其他文件」。
  void _libraryChanged() {
    _libraryDebounce?.cancel();
    _libraryDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_loadLocal(filesOnly: true));
      unawaited(_loadOther());
    });
  }

  /// 「其他文件」：只读本机的库。番名用中文名、原名，资料库里有别名时也算上。
  Future<void> _loadOther() async {
    var other = MoOtherFiles.empty;
    // 测试换掉了读本机文件、没换这一个时不读真的库。
    if (widget.otherFilesOf == null && widget.filesOf != null) return;
    try {
      final names = <String>{
        if (_item.nameCn.trim().isNotEmpty) _item.nameCn.trim(),
        if (_item.name.trim().isNotEmpty) _item.name.trim(),
      };
      try {
        final s = (await MoMetaStore.current?.subject(_id))?.subject;
        if (s != null) names.addAll([s.nameCn, s.name, ...s.aliases].map((n) => n.trim()).where((n) => n.isNotEmpty));
      } catch (_) {}
      final f = widget.otherFilesOf;
      other = f != null ? await f(_id, names.toList()) : await (await MoLibraryStore.instance()).otherFilesOfSubject(_id, names);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _other = other);
  }

  MoLibraryCorrection? _correctionCache;
  MoLibraryCorrection get _correction => widget.correction ?? (_correctionCache ??= MoLibraryCorrection());

  /// 「其他文件」一行的「指定」：打开单个文件的指定对话框，条目预先选成这部番。
  Future<void> _assignOther(MoOtherFile o) async {
    final c = _correction;
    MoCorrectionTarget? target;
    try {
      target = await c.targetOfFile(o.file.source, o.file.relPath, subjectId: _id, title: _item.displayName);
    } catch (_) {}
    if (target == null || !mounted) return;
    final changed = await moShowCorrectionDialog(context, target, correction: c);
    if (!changed || !mounted) return;
    await Future.wait([_loadLocal(filesOnly: true), _loadOther()]);
  }

  Future<void> _reloadRecord() async {
    final r = await _tracking.record(_id);
    final info = await _sync.infoOf(_id);
    if (!mounted) return;
    setState(() {
      _record = r;
      _syncInfo = info;
      if (!_epFocus.hasFocus) _epController.text = '${r.epStatus}';
    });
  }

  // ------------------------------------------------------------------ 数据

  List<MoBgmEpisode> get _mains {
    final list = [for (final e in _episodes ?? const <MoBgmEpisode>[]) if (e.isMain) e];
    list.sort((a, b) => (a.ep ?? a.sort).compareTo(b.ep ?? b.sort));
    return list;
  }

  int get _total => _item.eps > 0 ? _item.eps : _mains.length;

  /// 在一台现在连不上的摩多上，放不了。
  static bool _down(MoSubjectFile f) => MoPeerSync.instance.unreachableFile(f);

  MoSubjectFile? _pickFile(List<MoSubjectFile> all) {
    if (all.isEmpty) return null;
    // 这台自己的来源里有时放自己的；都在别的电脑上时，先挑连得上的。
    var files = [for (final f in all) if (f.source.kind.ownedHere) f];
    if (files.isEmpty) files = [for (final f in all) if (!_down(f)) f];
    if (files.isEmpty) files = all;
    // 同一集几个文件：播上次播过的那个，没播过就播第一个。
    MoSubjectFile? best;
    DateTime? bestAt;
    for (final f in files) {
      final h = _history[moNormalizePathKey(f.playablePath)];
      if (h != null && (bestAt == null || h.lastWatchTime.isAfter(bestAt))) {
        best = f;
        bestAt = h.lastWatchTime;
      }
    }
    return best ?? files.first;
  }

  /// 这一集几个文件（几个版本、几个来源）的观看记录里最近看的那条（番剧的进度按集、取最近）。
  WatchHistoryItem? _latestHistory(List<MoSubjectFile> files) {
    WatchHistoryItem? best;
    for (final f in files) {
      final h = _history[moNormalizePathKey(f.playablePath)];
      if (h != null && (best == null || h.lastWatchTime.isAfter(best.lastWatchTime))) best = h;
    }
    return best;
  }

  List<_EpRow> get _rows {
    final watched = _record?.watched ?? const <int>{};
    final mains = _mains;
    if (mains.isNotEmpty) {
      final byEp = <int, List<MoSubjectFile>>{};
      for (final f in _files) {
        if (f.episodeId != null) (byEp[f.episodeId!] ??= []).add(f);
      }
      return [
        for (final e in mains)
          () {
            final file = _pickFile(byEp[e.id] ?? const []);
            return _EpRow(
              number: e.ep ?? e.sort,
              title: moEpisodeWordFix(e.displayName),
              episodeId: e.id,
              file: file,
              files: byEp[e.id] ?? const [],
              history: _latestHistory(byEp[e.id] ?? const []),
              watched: watched.contains(e.id),
              airdate: DateTime.tryParse(e.airdate),
            );
          }(),
      ];
    }
    // 资料没取到：按文件名排，每行只写「第 N 集」。
    final files = [..._files]..sort((a, b) => a.name.compareTo(b.name));
    return [
      for (final (i, f) in files.indexed)
        _EpRow(
          number: f.episodeNumber ?? (i + 1).toDouble(),
          title: '第 ${_num(f.episodeNumber ?? (i + 1).toDouble())} 集',
          episodeId: f.episodeId,
          file: f,
          history: _history[moNormalizePathKey(f.playablePath)],
          watched: f.episodeId != null && watched.contains(f.episodeId),
        ),
    ];
  }

  // ------------------------------------------------------------------ 动作

  void _toast(String text, MoTrackSnapshot snap) {
    BlurSnackBar.show(context, text, actionText: MoSeriesText.undo, onAction: () => unawaited(_tracking.undo(snap)));
  }

  Future<void> _setCollection(int v) async {
    final r = _record;
    if (r == null || v == r.collection) return;
    if (v == MoCollection.none && _syncInfo.everSynced && _syncInfo.remoteCollection != null) {
      final ok = await moConfirmUnmark(context, subjectId: _id, hasFiles: _files.isNotEmpty, remoteCollection: _syncInfo.remoteCollection!);
      if (!ok) return;
    }
    await _tracking.setCollection(_id, v, title: _item.displayName);
  }

  Future<void> _setEp(int n) async {
    final r = _record;
    if (r == null) return;
    final total = _total;
    final target = n.clamp(0, total > 0 ? total : 9999);
    final old = r.epStatus;
    if (target == old && _isContiguous(r)) return;
    final snap = await _tracking.setEpStatus(_id, target, episodes: _episodes, title: _item.displayName);
    if (!mounted) return;
    if ((target - old).abs() > 1) {
      final watched = target > old;
      _toast(MoSeriesText.rangeWatched(watched ? old + 1 : target + 1, watched ? target : old, watched), snap);
    }
  }

  bool _isContiguous(MoTrackRecord r) {
    final mains = _mains;
    if (mains.isEmpty) return true;
    for (final e in mains) {
      final shouldBe = (e.ep ?? e.sort) <= r.epStatus;
      if (shouldBe != r.watched.contains(e.id)) return false;
    }
    return true;
  }

  int? _committing;

  /// 输入框里的数：回车或者离开输入框时生效。同一个数只生效一次（回车以后再失去焦点不会重来，
  /// 撤销以后也不会被输入框里留着的旧数改回去）。
  void _commitEpInput() {
    final n = int.tryParse(_epController.text.trim());
    if (n == null) {
      _epController.text = '${_record?.epStatus ?? 0}';
      return;
    }
    if (n == _record?.epStatus || n == _committing) return;
    _committing = n;
    unawaited(_setEp(n).whenComplete(() => _committing = null));
  }

  Future<void> _markOne(_EpRow row, bool watched) async {
    final id = row.episodeId;
    if (id == null) return;
    await _tracking.markEpisode(_id, id, ep: row.number, state: watched ? MoEpisodeState.watched : MoEpisodeState.none, title: _item.displayName);
  }

  void _play(_EpRow row) {
    final f = row.file;
    if (f == null || _down(f)) return;
    final hook = MoSeriesPage.debugPlay;
    if (hook != null) return hook(f.playablePath);
    unawaited(moPlayVideoPath(f.playablePath));
  }

  /// 换页签（不换页面、不进后退历史）。切到「片源」时 [ep] 是「找片源」带着的集数。页签栏在屏幕上面看不到时滚回去。
  void _setTab(MoSeriesTab t, {double? ep}) {
    setState(() {
      _tab = t;
      _findEp = t == MoSeriesTab.sources ? ep : null;
    });
    _remember();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _tabsKey.currentContext;
      if (ctx != null && mounted) {
        unawaited(Scrollable.ensureVisible(ctx, duration: MoMotion.base, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart));
      }
    });
  }

  /// 资料头的「找片源」「查看订阅」、剧集行的「找片源」（带集数）：切到「片源」。
  void _goSources({double? ep}) => _setTab(MoSeriesTab.sources, ep: ep);

  List<MoSubscription> get _subs => [for (final s in widget.discover.subs.subscriptions) if (s.follow.subjectId == _id) s];

  /// 「关联」里点一部：在媒体库右栏里看的，就在媒体库右栏开（不管在不在中栏的列表里）；别处开番剧页（返回写这一部
  /// 的番名）。
  void _openRelated(MoRelatedItem it) {
    final cb = widget.onOpenRelated;
    if (cb != null) {
      cb(it);
      return;
    }
    final nav = MoNav.maybeOf(context);
    if (nav == null) return;
    if (nav.current is MoLibraryRoute) {
      nav.go(MoRoute.library(subjectId: it.id, item: MoBgmCatalogItem(id: it.id, name: it.name, nameCn: it.nameCn, imageUrl: it.imageUrl)));
    } else {
      // 返回键写来的那部番的番名，太长末尾省略。
      final name = _item.displayName;
      final back = name.characters.length > 16 ? '${name.characters.take(15)}…' : name;
      nav.go(MoRoute.subject(MoBgmCatalogItem(id: it.id, name: it.name, nameCn: it.nameCn, imageUrl: it.imageUrl), back: back));
    }
  }

  // ------------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    const layout = MoSize.layout;
    return LayoutBuilder(builder: (context, box) {
      final narrow = box.maxWidth < 1100 - 220;
      // 窄窗口（小于 1100）没有右列，「关联」变成第三个页签。
      final compact = MediaQuery.sizeOf(context).width < MoSize.layout.breakpointCompact;
      final rows = _rows;
      final hasFiles = _files.isNotEmpty;
      final subs = _subs;
      final related = _related;
      final hasRelated = related != null && related.isNotEmpty;
      var tab = _tab;
      if (tab == MoSeriesTab.related && (!compact || !hasRelated)) {
        // 窗口拉宽过 1100 时正停在「关联」：回到「剧集」。
        tab = MoSeriesTab.episodes;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab == MoSeriesTab.related) setState(() => _tab = MoSeriesTab.episodes);
        });
      }
      final chars = _characters;
      final hasCharacters = chars != null && chars.isNotEmpty;
      if (tab == MoSeriesTab.characters && !hasCharacters) {
        // 停在「角色」（后退回来时）而资料还没到：先显示「剧集」，到了再回「角色」；取不到就留在「剧集」。
        tab = MoSeriesTab.episodes;
      }
      final content = switch (tab) {
        MoSeriesTab.episodes => _episodesTab(context, rows, hasFiles),
        MoSeriesTab.sources => _sourcesTab(context, subs),
        MoSeriesTab.characters => Padding(
            padding: const EdgeInsets.only(top: MoSpace.s6),
            child: MoCharacterCard(
              characters: chars!,
              onOpenCharacter: (x) => moOpenPeople(context, MoPeopleKind.character, x.id, name: x.displayName, back: _item.displayName),
              onOpenActor: (a) => moOpenPeople(context, MoPeopleKind.person, a.id, name: a.displayName, back: _item.displayName),
            ),
          ),
        MoSeriesTab.related => Padding(padding: const EdgeInsets.only(top: MoSpace.s6), child: _relatedCard(compact: true)),
      };
      final left = Column(key: const ValueKey('mo-series-main'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _tabBar(context, tab, subscribed: subs.isNotEmpty, withRelated: compact && hasRelated, withCharacters: hasCharacters),
        content,
      ]);
      return ListView(
        key: ValueKey('mo-disc-subject-page-$_id'),
        controller: _scroll,
        // 底下给小球让出位置（外框放进 MediaQuery 的底边距）
        padding: EdgeInsets.fromLTRB(moContentPaddingX(context), layout.contentPaddingTop, moContentPaddingX(context),
            math.max(MoSpace.s11, MediaQuery.paddingOf(context).bottom)),
        children: [
          if (widget.onBack != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: MoButton(
                key: const ValueKey('mo-disc-crumb'),
                label: widget.backLabel,
                icon: Icons.arrow_back_rounded,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: widget.onBack,
              ),
            ),
            const SizedBox(height: MoSpace.s5),
          ],
          _header(context, narrow, hasFiles, subs, rows),
          const SizedBox(height: MoSpace.s8),
          _recordCard(context),
          const SizedBox(height: MoSpace.s6),
          // 分不分两列只看有没有可显示的关联，和本机有没有文件无关；页签栏只占左列。
          if (!compact && hasRelated)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: left),
              const SizedBox(width: MoSpace.s9),
              SizedBox(
                width: 320,
                child: Column(key: const ValueKey('mo-series-aside'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // 标题「关联」和页签的字在同一条线上。
                  SizedBox(
                    height: 41,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(MoRelatedText.title, style: MoText.titleSm.copyWith(color: context.mo.textPrimary, fontWeight: MoFont.bold)),
                    ),
                  ),
                  const SizedBox(height: MoSpace.s5),
                  _relatedCard(),
                ]),
              ),
            ])
          else
            left,
          // 资料没取到时没有条目可以打开，不放署名。
          if (!_metaFailed) ...[const SizedBox(height: MoSpace.s9), _credit(context)],
        ],
      );
    });
  }

  Widget _relatedCard({bool compact = false}) {
    final g = _related;
    if (g == null) return const SizedBox.shrink();
    return MoRelatedCard(items: g, posters: widget.posters, entryOf: _index.entryOf, onOpen: _openRelated, compact: compact);
  }

  /// 页签栏：高 40、字 14、两个之间空 24；订阅了的番「片源」后面跟灰字「已订阅」。Tab 只在当前页签
  /// 停一次，左右方向键换页签。页签栏不吸顶。
  Widget _tabBar(BuildContext context, MoSeriesTab current, {required bool subscribed, required bool withRelated, bool withCharacters = false}) {
    final c = context.mo;
    final tabs = [
      (MoSeriesTab.episodes, MoSeriesText.tabEpisodes, null),
      (MoSeriesTab.sources, MoSeriesText.tabSources, subscribed ? MoSeriesText.subscribedTag : null),
      if (withCharacters) (MoSeriesTab.characters, MoPeopleText.tabCharacters, null),
      if (withRelated) (MoSeriesTab.related, MoSeriesText.tabRelated, null),
    ];
    void step(int d) {
      final i = tabs.indexWhere((t) => t.$1 == current);
      final n = (i + d).clamp(0, tabs.length - 1);
      if (n != i) _setTab(tabs[n].$1);
    }

    return CallbackShortcuts(
      key: _tabsKey,
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => step(1),
      },
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
        child: Row(children: [
          for (final (i, (t, label, note)) in tabs.indexed) ...[
            if (i > 0) const SizedBox(width: MoSpace.s8),
            MoPressable(
              key: ValueKey('mo-series-tab-${t.name}'),
              onTap: () => _setTab(t),
              selected: t == current,
              focusable: t == current,
              semanticLabel: note == null ? label : '$label $note',
              focusRadius: MoRadius.sm,
              builder: (context, state) => SizedBox(
                height: 40,
                child: Stack(clipBehavior: Clip.none, children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(label, style: MoText.body.copyWith(color: t == current || state.hovered ? c.textPrimary : c.textSecondary)),
                      if (note != null) ...[
                        const SizedBox(width: MoSpace.s3),
                        Text(note, key: const ValueKey('mo-series-tab-subscribed'), style: MoText.caption.copyWith(color: c.textTertiary)),
                      ],
                    ]),
                  ),
                  if (t == current)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: -1,
                      height: 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.accentDefault,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(MoRadius.xs)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _header(BuildContext context, bool narrow, bool hasFiles, List<MoSubscription> subs, List<_EpRow> rows) {
    final c = context.mo;
    final i = _item;
    final adult = i.nsfw || MoNet.instance.moduo.isAdult(i.id);
    final noPoster = adult && !MoNet.instance.showAdultNow;
    final original = i.name.trim();
    final factStyle = MoText.num(MoText.bodySm).copyWith(color: c.textSecondary);
    final f = _facts;
    final season = f.season;
    final year = season == null ? int.tryParse(RegExp(r'^\d{4}').stringMatch(i.date ?? '') ?? '') : null;
    final sourceType = f.sourceType != null && f.sourceType != 'other' ? f.sourceType : null;
    final platformEps = [if (i.platform.isNotEmpty) i.platform, if (_total > 0) '$_total 集'].join(' · ');
    final facts = <Widget>[
      if (season != null)
        MoInlineLink(MoPeopleText.season(season),
            key: const ValueKey('mo-series-fact-season'), style: factStyle, onTap: () => _browse(year: int.parse(season.substring(0, 4)), quarter: (int.parse(season.substring(5)) - 1) ~/ 3))
      else if (year != null)
        Text(MoPeopleText.year(year), key: const ValueKey('mo-series-fact-year'), style: factStyle),
      if (platformEps.isNotEmpty) Text(platformEps, style: factStyle),
      if (sourceType != null)
        MoInlineLink(moSourceTypeNames[sourceType]!, key: const ValueKey('mo-series-fact-source'), style: factStyle, onTap: () => _browse(sourceType: sourceType)),
      if (i.airWeekday != null) Text(MoDiscoverText.everyWeek(i.airWeekday!), style: factStyle),
      if (_episodes != null && _episodes!.isNotEmpty) Text(_airing ? MoSeriesText.airing : MoSeriesText.finished, style: factStyle),
      if (i.score != null)
        KeyedSubtree(
          key: _ratingKey,
          child: MoInlineLink('Bangumi ${i.score!.toStringAsFixed(1)}', key: const ValueKey('mo-series-fact-rating'), style: factStyle, onTap: _showRating),
        ),
    ];
    final credits = _creditsLine(context);
    final tags = _tags(i);
    final metaFailed = _metaFailed;
    final stale = _error != null && _fetchedAt != null && _now().difference(_fetchedAt!) > const Duration(days: 7);
    final source = MoNet.instance.sourceIsModuo ? '摩多服务' : 'Bangumi';
    final posterWidth = narrow ? 120.0 : 168.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: posterWidth,
        child: AspectRatio(
          aspectRatio: 5 / 7,
          child: MoDiscoverPoster(
            url: noPoster ? null : i.largeImageUrl ?? i.imageUrl,
            title: i.displayName,
            posters: widget.posters,
            subjectId: i.id,
            size: i.largeImageUrl != null ? 'large' : 'common',
            radius: MoRadius.lg,
          ),
        ),
      ),
      const SizedBox(width: MoSpace.s8),
      // 右边至少和封面一样高，「播放」「订阅」那一行的底边和封面的底边齐平；简介长、
      // 右边比封面高时照旧跟在简介下面。
      Expanded(
        child: IntrinsicHeight(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: posterWidth * 7 / 5),
            child: Column(key: const ValueKey('mo-series-hero-info'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(i.displayName,
              key: const ValueKey('mo-disc-subject-title'), style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold, fontSize: 22)),
          if (_loading && i.summary.isEmpty && !metaFailed) ...[
            const SizedBox(height: MoSpace.s3),
            Text(MoSeriesText.loading, key: const ValueKey('mo-series-loading'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
          ] else if (metaFailed) ...[
            const SizedBox(height: MoSpace.s3),
            Wrap(key: const ValueKey('mo-series-meta-failed'), crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s4, runSpacing: MoSpace.s2, children: [
              Icon(Icons.cloud_off_rounded, size: MoSize.icon.sm, color: c.textSecondary),
              Text(MoSeriesText.failed('连不上 $source'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
              MoButton(label: MoSeriesText.retry, small: true, onTap: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                unawaited(_loadSubject());
              }),
              const MoNetSettingsButton(),
            ]),
          ] else ...[
            if (original.isNotEmpty && original != i.displayName)
              Padding(padding: const EdgeInsets.only(top: MoSpace.s1), child: Text(original, style: MoText.bodySm.copyWith(color: c.textTertiary))),
            const SizedBox(height: MoSpace.s4),
            Wrap(key: const ValueKey('mo-series-facts'), spacing: MoSpace.s5, runSpacing: MoSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: facts),
            if (credits != null) ...[const SizedBox(height: MoSpace.s2), credits],
            if (stale) ...[
              const SizedBox(height: MoSpace.s3),
              Row(key: const ValueKey('mo-series-stale'), children: [
                Icon(Icons.schedule_rounded, size: MoSize.icon.sm, color: c.textTertiary),
                const SizedBox(width: MoSpace.s3),
                Text(MoSeriesText.staleSince(_fetchedAt!, source), style: MoText.caption.copyWith(color: c.textTertiary)),
                const SizedBox(width: MoSpace.s3),
                MoIconButton(icon: Icons.refresh_rounded, tooltip: MoSeriesText.retry, small: true, onTap: () => unawaited(_loadSubject())),
              ]),
            ],
            if (tags.isNotEmpty || adult) ...[
              const SizedBox(height: MoSpace.s4),
              Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
                if (adult) const IntrinsicWidth(child: MoTag(MoDiscoverText.adult, key: ValueKey('mo-disc-subject-adult'), outline: true)),
                for (final t in tags) IntrinsicWidth(child: MoTag(t, outline: true)),
              ]),
            ],
            if (i.summary.trim().isNotEmpty) ...[
              const SizedBox(height: MoSpace.s5),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MoSize.layout.readingMaxWidth),
                child: Text(i.summary.trim(), maxLines: 3, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textSecondary, height: 1.6)),
              ),
            ],
          ],
          const SizedBox(height: MoSpace.s6),
          const Spacer(),
          // 动作行：左边主按钮和灰字，最右边「去 Bangumi」（资料没取到、不知道是哪个条目时不出）。
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: _primary(context, hasFiles, subs, rows))),
            if (!metaFailed && !_loading) ...[const SizedBox(width: MoSpace.s6), MoGoBangumiButton(url: 'https://bgm.tv/subject/$_id')],
          ]),
            ]),
          ),
        ),
      ),
    ]);
  }

  bool get _metaFailed => _error != null && _item.summary.isEmpty && _fetchedAt == null;

  bool get _airing {
    final eps = _episodes;
    if (eps == null) return false;
    final now = _now();
    for (final e in eps) {
      if (!e.isMain) continue;
      final d = DateTime.tryParse(e.airdate);
      if (d == null || d.isAfter(now)) return true;
    }
    return false;
  }

  List<String> _tags(MoBgmCatalogItem i) {
    final skip = RegExp(r'^(\d{4}年?(\d{1,2}月)?|TV|WEB|OVA|OAD|剧场版|日本|TV动画|动画)$', caseSensitive: false);
    // 和原作类型同名的标签不再显示（资料行里已经有原作类型）。
    const sourceNames = {'原创', '漫画改', '小说改', '轻小说改', '游戏改'};
    return [for (final t in i.tags) if (!skip.hasMatch(t) && t != i.platform && !sourceNames.contains(t)) t].take(4).toList();
  }

  /// 「导演 早川千寻　制作公司 白砂动画」：名字最多两个，多的「等 5 人」，悬停写全部；两项都没有时 null（整行不出）。
  Widget? _creditsLine(BuildContext context) {
    final c = context.mo;
    final f = _facts;
    final label = MoText.bodySm.copyWith(color: c.textTertiary);
    final name = MoText.bodySm.copyWith(color: c.textSecondary);
    Widget item(String key, String title, List<MoCredit> list, String unit, VoidCallback? Function(MoCredit c) onTap) {
      final line = moNamesLine([for (final x in list) x.displayName], unit);
      final shown = list.take(line.shown.length).toList();
      final row = Row(key: ValueKey('mo-series-credit-$key'), mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: label),
        const SizedBox(width: MoSpace.s3),
        for (final (i, x) in shown.indexed) ...[
          if (i > 0) Text('、', style: name),
          MoInlineLink(x.displayName, key: ValueKey('mo-series-credit-$key-$i'), style: name, onTap: onTap(x)),
        ],
        if (line.more != null) Text(' ${line.more}', style: name),
      ]);
      return line.more == null ? row : Tooltip(message: [for (final x in list) x.displayName].join('、'), child: row);
    }

    final items = [
      if (f.directors.isNotEmpty)
        item('director', MoPeopleText.director, f.directors, '人', (x) {
          final id = x.id;
          return id == null ? null : () => moOpenPeople(context, MoPeopleKind.person, id, name: x.displayName, back: _item.displayName);
        }),
      if (f.studios.isNotEmpty) item('studio', MoPeopleText.studio, f.studios, '家', (x) => _studioTap(x)),
    ];
    if (items.isEmpty) return null;
    return Wrap(key: const ValueKey('mo-series-credits'), spacing: MoSpace.s7, runSpacing: MoSpace.s2, children: items);
  }

  /// 点制作公司：摩多服务按 id（只有名字的按名字）筛；官方来源只有带人物 id 的能点（列这个人物参与的动画）。
  VoidCallback? _studioTap(MoCredit x) {
    if (x.id == null && !MoNet.instance.sourceIsModuo) return null;
    return () => _browse(studio: x);
  }

  /// 从资料头进分类浏览：只选这一项，别的筛选都是默认，返回键写番名。
  void _browse({int? year, int? quarter, String? sourceType, MoCredit? studio}) {
    final nav = MoNav.maybeOf(context);
    if (nav == null) return;
    _remember();
    nav.go(MoRoute.browse(year: year, quarter: quarter, sourceType: sourceType, studio: studio, back: moBackLabelOf(_item.displayName)));
  }

  /// 评分浮层。
  void _showRating() {
    final score = _item.score;
    if (score == null) return;
    final box = _ratingKey.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
    final f = _facts;
    unawaited(moShowRatingPopover(context,
        anchor: anchor,
        panel: MoRatingPanel(
          score: score,
          total: _item.ratingTotal > 0 ? _item.ratingTotal : (f.ratingCount?.fold<int>(0, (a, b) => a + b) ?? 0),
          rank: _item.rank != null && _item.rank! > 0 ? _item.rank : null,
          counts: f.ratingCount,
          collection: f.collection,
        )));
  }

  Widget _primary(BuildContext context, bool hasFiles, List<MoSubscription> subs, List<_EpRow> rows) {
    // 本机文件还没读完：先空着，不出「本机还没有这部番的文件 · 找片源」。
    if (!hasFiles && !_localLoaded) return const SizedBox.shrink();
    final c = context.mo;
    Widget withNote(Widget button, String? note, {IconData? icon}) =>
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s5, runSpacing: MoSpace.s3, children: [
          button,
          if (note != null)
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: MoSize.icon.xs, color: c.textTertiary), const SizedBox(width: MoSpace.s2)],
              Text(note, key: const ValueKey('mo-series-primary-note'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
            ]),
        ]);
    if (hasFiles) {
      final playable = [for (final r in rows) if (r.file != null) r];
      // 接下来播哪一集：和概览「接着看」、首页「继续观看」同一个函数。
      var next = moNextToPlay<_EpRow>(
        playable,
        historyOf: (r) => r.history,
        next: (r) {
          final i = playable.indexOf(r);
          return i < 0 || i + 1 >= playable.length ? null : playable[i + 1];
        },
      );
      // 没有可接着看的（没播过，或后面都看完了）：照原来的写法，第一集没标看过的，都看过时第一集。
      if (next == null) {
        for (final r in playable) {
          if (!r.watched) {
            next = r;
            break;
          }
        }
      }
      final target = next ?? (playable.isEmpty ? null : playable.first);
      if (target == null) return const SizedBox.shrink();
      final note = next != null && target.started ? MoSeriesText.watchedTo(_clock(target.history!.lastPosition)) : null;
      return withNote(
        MoButton(
          key: const ValueKey('mo-series-play'),
          label: next == null && target.watched ? MoSeriesText.replay(_num(target.number)) : MoSeriesText.play(_num(target.number)),
          icon: Icons.play_arrow_rounded,
          kind: MoButtonKind.primary,
          onTap: _down(target.file!) ? null : () => _play(target),
        ),
        note,
      );
    }
    // 本机没有文件：已订阅是次级键「查看订阅」，没订阅是主按钮「找片源」，都切到「片源」。
    if (subs.isNotEmpty) {
      return withNote(
        MoButton(key: const ValueKey('mo-disc-view-sub'), label: MoSeriesText.viewSubscription, onTap: _goSources),
        MoSeriesText.waitingGroups,
      );
    }
    return withNote(
      MoButton(key: const ValueKey('mo-series-find-source'), label: MoSeriesText.findSource, kind: MoButtonKind.primary, onTap: _goSources),
      MoSeriesText.noFiles,
      icon: Icons.info_outline_rounded,
    );
  }

  Widget _recordCard(BuildContext context) {
    final c = context.mo;
    final r = _record;
    final total = _total;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(right: MoSpace.s4), child: Text(t, style: MoText.bodySm.copyWith(color: c.textSecondary)));
    final controls = Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s8, runSpacing: MoSpace.s4, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        label(MoSeriesText.status),
        MoSelect<int>(
          key: const ValueKey('mo-series-status'),
          value: r?.collection ?? MoCollection.none,
          semanticLabel: MoSeriesText.status,
          options: [for (final v in moCollectionOrder) MoSelectOption(v, MoBgmText.collection(v))],
          onChanged: r == null ? null : (v) => unawaited(_setCollection(v)),
        ),
      ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        label(MoSeriesText.watched),
        Container(
          height: 32,
          decoration: BoxDecoration(color: c.surfaceSunken, border: Border.all(color: c.borderDefault), borderRadius: BorderRadius.circular(MoRadius.md)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            MoIconButton(
              key: const ValueKey('mo-series-ep-minus'),
              icon: Icons.remove_rounded,
              tooltip: '减一',
              small: true,
              onTap: r == null || r.epStatus <= 0 ? null : () => unawaited(_setEp(r.epStatus - 1)),
            ),
            SizedBox(
              width: 40,
              child: TextField(
                key: const ValueKey('mo-series-ep-input'),
                controller: _epController,
                focusNode: _epFocus,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                style: MoText.num(MoText.body).copyWith(color: c.textPrimary),
                cursorColor: c.accentDefault,
                decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
                onSubmitted: (_) {
                  _commitEpInput();
                  _epFocus.unfocus();
                },
              ),
            ),
            MoIconButton(
              key: const ValueKey('mo-series-ep-plus'),
              icon: Icons.add_rounded,
              tooltip: '加一',
              small: true,
              onTap: r == null || (total > 0 && r.epStatus >= total) ? null : () => unawaited(_setEp(r.epStatus + 1)),
            ),
          ]),
        ),
        const SizedBox(width: MoSpace.s3),
        Text(total > 0 ? MoSeriesText.ofTotal(total) : MoSeriesText.eps, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        label(MoSeriesText.rating),
        MoSelect<int>(
          key: const ValueKey('mo-series-rating'),
          value: r?.rating ?? 0,
          semanticLabel: MoSeriesText.rating,
          options: [const MoSelectOption(0, MoSeriesText.unrated), for (var v = 10; v >= 1; v--) MoSelectOption(v, '$v')],
          onChanged: r == null ? null : (v) => unawaited(_tracking.setRating(_id, v, title: _item.displayName)),
        ),
      ]),
    ]);
    return Container(
      key: const ValueKey('mo-series-record'),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s7, vertical: MoSpace.s5),
      decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
      child: LayoutBuilder(builder: (context, box) {
        final line = _syncLine(context);
        if (box.maxWidth < 760) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [controls, const SizedBox(height: MoSpace.s4), line]);
        }
        return Row(children: [Expanded(child: controls), const SizedBox(width: MoSpace.s6), line]);
      }),
    );
  }

  /// 「我的记录」最右边那一行（摩多账号上线以前只说 Bangumi）。
  Widget _syncLine(BuildContext context) {
    final c = context.mo;
    final r = _record;
    final info = _syncInfo;
    final a = _account;
    final s = _sync;
    Widget text(String t, {bool warn = false, IconData? icon}) => Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: MoSize.icon.sm, color: warn ? c.statusWarning : c.textTertiary), const SizedBox(width: MoSpace.s2)],
          Text(t, key: const ValueKey('mo-series-sync-line'), style: MoText.caption.copyWith(color: warn ? c.statusWarning : c.textTertiary)),
        ]);
    Widget ghost(String l, VoidCallback onTap, [Key? key]) => MoButton(key: key, label: l, kind: MoButtonKind.ghost, small: true, onTap: onTap);
    Widget group(List<Widget> children) => Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s3, children: children);
    final unknown = _error != null && _item.summary.isEmpty && _fetchedAt == null && _episodes == null;
    if (unknown) return text(MoSeriesText.afterMeta);
    // 未标记、本机又没有文件：只写这一句（还没有记录，谈不上同步）。
    if (r?.collection == MoCollection.none && _files.isEmpty && !info.everSynced) return text(MoSeriesText.markToLibrary);
    if (!a.connected) {
      return group([
        text(MoSeriesText.localOnly),
        ghost(MoBgmText.connect, () => unawaited(moShowBangumiConnectDialog(context, account: a, sync: s)), const ValueKey('mo-series-connect')),
      ]);
    }
    if (r?.collection == MoCollection.none && info.pullSkipped && info.remoteCollection != null) {
      // 原来后面跟一个「打开条目」，已去掉：资料头上就是「去 Bangumi」。
      return text(MoSeriesText.remoteStill(MoBgmText.collection(info.remoteCollection!)));
    }
    if (info.pending > 0) {
      if (a.expired) {
        return group([
          text(MoSeriesText.pendingExpired(info.pending), warn: true, icon: Icons.sync_problem_rounded),
          ghost(MoSeriesText.replaceToken, () => unawaited(moShowBangumiConnectDialog(context, account: a, sync: s))),
        ]);
      }
      if (s.failure != null && !s.syncing) {
        final offline = s.failure == MoBgmUserFailure.unavailable;
        return group([
          text(offline ? MoSeriesText.pendingOffline(info.pending) : MoSeriesText.pendingOther(info.pending, '稍后再试'), warn: true, icon: Icons.sync_problem_rounded),
          ghost(MoSeriesText.retry, () => unawaited(s.syncNow())),
          if (offline) const MoNetSettingsButton(),
        ]);
      }
      return text(MoSeriesText.syncing);
    }
    if (info.everSynced) return text(MoSeriesText.syncedBangumi, icon: Icons.check_rounded);
    return text(s.syncing ? MoSeriesText.syncing : MoSeriesText.localOnly);
  }

  bool _retryingPeers = false;

  /// 「重试」：把这部番所在的、现在连不上的几台再连一次。
  Future<void> _retryPeers(List<MoPeer> peers) async {
    setState(() => _retryingPeers = true);
    await Future.wait([for (final p in peers) MoPeerSync.instance.sync(p.host.id, fresh: true)]);
    if (mounted) setState(() => _retryingPeers = false);
  }

  /// 「剧集」页签：第一行是原来的「文件」卡片（一句灰字和两个键），下面是剧集列表，「其他文件」接在后面。
  /// 有没有本机文件都列。
  Widget _episodesTab(BuildContext context, List<_EpRow> rows, bool hasFiles) {
    final c = context.mo;
    final files = _files;
    String line;
    // 一个来源一个名字；两个本机文件夹名字可能一样，照样算两个。
    final sources = {for (final f in files) f.source.key: f.source}.values.toList();
    // 悬停：只有一个来源时写它在哪儿，几个来源时一行一个。
    final where = sources.length == 1 ? MoSourceName.where(sources.single) : sources.map(MoSourceName.line).join('\n');
    // 放不了的集：几个来源里都有的算别处那份，只数那几台独有的。
    final stuck = [for (final r in rows) if (r.file != null && _down(r.file!)) r.file!];
    final down = <String, MoPeer>{
      for (final f in stuck)
        if (MoPeerSync.instance.peerOf(f.source) case final p?) p.host.id: p,
    };
    if (stuck.isNotEmpty) {
      final token = down.isNotEmpty && down.values.every((p) => p.state == MoPeerState.badToken);
      line = MoSeriesText.peerDown({for (final f in stuck) MoSourceName.of(f.source)}.join('、'), stuck.length,
          all: stuck.length == rows.where((r) => r.file != null).length, why: token ? MoSeriesText.peerTokenWrong : '连不上');
    } else if (hasFiles) {
      final size = _bytes(files.fold<int>(0, (a, f) => a + f.size));
      final source = sources.length > 1 ? MoSeriesText.sources(sources.length) : MoSourceName.of(sources.single);
      line = _mains.isEmpty
          ? MoSeriesText.localFilesLine(files.length, size, source)
          : MoSeriesText.localLine(rows.where((r) => r.file != null).length, size, source);
    } else if (!_localLoaded) {
      line = '';
    } else {
      final now = _now();
      // 剧集资料还没取到（本机没存过、正在取或取失败）时 rows 是空的，算出来是 0：只写「本机没有文件」。
      line = _mains.isEmpty
          ? MoSeriesText.noLocal
          : MoSeriesText.noLocalLine(rows.where((r) => r.airdate != null && !r.airdate!.isAfter(now)).length);
    }
    // 「打开文件夹」只开得了这台电脑上的。
    final first = files.where((f) => f.source.kind == MoSourceKind.local).firstOrNull;
    final other = _otherSection(context);
    final lineText = Text(line,
        key: const ValueKey('mo-series-files-line'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: MoText.num(MoText.caption).copyWith(color: stuck.isEmpty ? c.textTertiary : c.statusWarning));
    return Column(key: const ValueKey('mo-series-episodes'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: MoSpace.s5),
      SizedBox(
        height: 32,
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: where.isEmpty ? lineText : Tooltip(message: where, child: lineText),
            ),
          ),
          if (first != null) ...[
            const SizedBox(width: MoSpace.s4),
            MoButton(
              key: const ValueKey('mo-series-open-folder'),
              label: MoSeriesText.openFolder,
              icon: Icons.folder_open_rounded,
              small: true,
              onTap: () {
                final dir = File(first.locator).parent.path;
                unawaited(Process.run('explorer', [dir]));
              },
            ),
          ],
          if (stuck.isNotEmpty) ...[
            const SizedBox(width: MoSpace.s3),
            MoButton(
              key: const ValueKey('mo-series-peer-retry'),
              label: MoSeriesText.retry,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: _retryingPeers ? null : () => unawaited(_retryPeers(down.values.toList())),
            ),
          ] else if (hasFiles && widget.onShowFiles != null) ...[
            const SizedBox(width: MoSpace.s3),
            MoButton(
              key: const ValueKey('mo-series-show-files'),
              label: MoSeriesText.showFiles,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: widget.onShowFiles,
            ),
          ],
        ]),
      ),
      const SizedBox(height: MoSpace.s4),
      if (rows.isNotEmpty)
        LayoutBuilder(builder: (context, box) {
          // 左列不到 760 宽时放送日期不显示
          final showAir = box.maxWidth >= 760;
          _epSel.setOrder([for (final r in rows) _epKey(r)]);
          // 单击选中、双击或回车打开；点列表里的空白处取消选中
          return MoSelectionKeys(
            focusNode: _epListFocus,
            selection: _epSel,
            columns: () => 1,
            onOpen: (key) {
              final r = rows.where((x) => _epKey(x) == key).firstOrNull;
              if (r != null && r.file != null) _play(r);
            },
            child: MoSelectionBackground(
              selection: _epSel,
              focusNode: _epListFocus,
              child: Container(
                decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  _episodeHeader(context, showAir),
                  for (final (i, r) in rows.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
                    _episodeRow(context, r, rows, showAir: showAir),
                  ],
                ]),
              ),
            ),
          );
        }),
      // 「其他文件」接在剧集列表下面，离列表 20，只在这个页签里。
      if (other != null) ...[const SizedBox(height: MoSpace.s7), other],
    ]);
  }

  /// 一个文件在「…」菜单里的写法：字幕组和规格；都认不出时写文件名。
  /// 另一台摩多上的后面加它的名字（两边常常是同一个版本，光看规格分不出来）。
  String _fileLabel(MoSubjectFile f) {
    final n = MoReleaseName.parse(f.name);
    final parts = [if (n.groups.isNotEmpty) n.groups.join('&'), if (n.resolution != null) n.resolution!];
    return [parts.isEmpty ? f.name : parts.join(' · '), if (!f.source.kind.ownedHere) MoSourceName.of(f.source)].join(' · ');
  }

  String _epKey(_EpRow r) => 'ep:${_num(r.number)}';

  /// 剧集列表最上面一行列标题：高 32，12 号 tertiary，下面一条 1px；
  /// 每一列的标题和内容贴同一条边，章节、标题、放送日期、看完情况都左对齐；操作列不写标题；不能点着排序。
  /// 列宽和行一样：章节 32 / 标题占剩下的 / 放送日期 112 / 看完情况 96 / 操作 84，列间 12，左右内边距 16 / 8。
  static const double _epNumWidth = 32;
  static const double _epAirWidth = 112;
  static const double _epStateWidth = 96;

  Widget _episodeHeader(BuildContext context, bool showAir) {
    final c = context.mo;
    final st = MoText.caption.copyWith(color: c.textTertiary);
    return Container(
      key: const ValueKey('mo-series-ep-header'),
      height: 32,
      padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Row(children: [
        SizedBox(key: const ValueKey('mo-series-col-ep'), width: _epNumWidth, child: _headCell(Text(MoSeriesText.colEp, maxLines: 1, softWrap: false, style: st))),
        const SizedBox(width: MoSpace.s5),
        Expanded(key: const ValueKey('mo-series-col-title'), child: _headCell(Text(MoSeriesText.colTitle, style: st))),
        if (showAir) ...[
          const SizedBox(width: MoSpace.s5),
          SizedBox(key: const ValueKey('mo-series-col-air'), width: _epAirWidth, child: _headCell(Text(MoSeriesText.colAir, style: st))),
        ],
        const SizedBox(width: MoSpace.s5),
        SizedBox(key: const ValueKey('mo-series-col-state'), width: _epStateWidth, child: _headCell(Text(MoSeriesText.colState, style: st))),
        const SizedBox(width: MoSpace.s5),
        const SizedBox(width: _epActionWidth),
      ]),
    );
  }

  /// 列标题一格自己一个无障碍节点（读屏一格一格读，不和整张卡片并成一句）。
  static Widget _headCell(Widget text) => Semantics(container: true, child: text);

  /// 行尾操作那一格：稿子写 64，放「找片源」加「…」放不下，留 84。
  static const double _epActionWidth = 84;

  Widget _episodeRow(BuildContext context, _EpRow r, List<_EpRow> rows, {bool showAir = true}) {
    final c = context.mo;
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final aired = r.airdate == null || !r.airdate!.isAfter(today);
    // 正在看的那一集（看到一半）：整行背景用 accent.subtle 从左填到看到的百分比，章节号青色
    // （代替原来的整行选中底）。
    final current = r.file != null && !r.watched && r.started;
    final h = r.history;
    final progress = current && h != null && h.duration > 0 ? (h.lastPosition / h.duration).clamp(0.0, 1.0) : 0.0;
    final down = r.file != null && _down(r.file!);
    Color nameColor;
    Widget status;
    Widget? action;
    // 读屏：行本身一个节点（集号、名字、状态都在它的说明里），加行尾的按钮（语义树）。
    var statusText = '';
    if (r.watched) {
      statusText = MoSeriesText.doneFull;
      // 看过、本机没有文件的：名字暗下去，行尾「找片源」。
      nameColor = r.file == null ? c.textTertiary : c.textSecondary;
      if (r.file == null && aired) action = _findSourceButton(r);
      status = Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.check_rounded, size: MoSize.icon.xs, color: c.textTertiary),
        const SizedBox(width: MoSpace.s2),
        Text(MoSeriesText.doneFull, style: MoText.caption.copyWith(color: c.textTertiary)),
      ]);
    } else if (current) {
      nameColor = c.textPrimary;
      statusText = MoSeriesText.watchedTo(_clock(r.history!.lastPosition));
      status = Text(MoSeriesText.watchedTo(_clock(r.history!.lastPosition)), style: MoText.num(MoText.caption).copyWith(color: c.accentText));
    } else if (r.file != null) {
      nameColor = c.textPrimary;
      // 「新」只给在看的番：状态是在看、集号大于「看到」、本机已有；别的空着。
      final rec = _record;
      final isNew = rec != null && rec.collection == MoCollection.doing && r.number > rec.epStatus;
      if (isNew) statusText = MoSeriesText.newTag;
      status = isNew
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: c.accentDefault, shape: BoxShape.circle)),
              const SizedBox(width: MoSpace.s2),
              Text(MoSeriesText.newTag, style: MoText.caption.copyWith(color: c.accentText)),
            ])
          : const SizedBox.shrink();
    } else if (aired) {
      nameColor = c.textTertiary;
      statusText = MoSeriesText.noFile;
      status = Text(MoSeriesText.noFile, style: MoText.caption.copyWith(color: c.textTertiary));
      action = _findSourceButton(r);
    } else {
      // 未放送：「未放送」，整行 60% 不透明；日期在放送日期那一列（窄了那一列不显示时写在这里）
      nameColor = c.textTertiary;
      final d = r.airdate!;
      statusText = MoSeriesText.notAired;
      status = Text(
          showAir ? MoSeriesText.notAired : (d == today ? MoSeriesText.tonight : MoSeriesText.date(d)),
          style: MoText.num(MoText.caption).copyWith(color: c.textTertiary));
    }
    if (r.file != null) {
      action = MoIconButton(
          icon: Icons.play_arrow_rounded, tooltip: MoSeriesText.play(_num(r.number)), small: true, onTap: down ? null : () => _play(r));
    }
    // 在连不上的那台电脑上：名字变灰；看完情况、放送日期照常。
    if (down) nameColor = c.textTertiary;
    final key = _epKey(r);
    final selected = _epSel.contains(key);
    // 单击只选中、双击（或焦点在列表上时回车）才打开；行尾的播放键单击照旧直接播
    return MoSelectable(
      key: ValueKey('mo-series-ep-${_num(r.number)}'),
      selected: selected,
      onSelect: ({required ctrl, required shift}) => _epSel.click(key, ctrl: ctrl, shift: shift),
      onOpen: () {
        if (r.file != null) _play(r);
      },
      semanticLabel: [
        '第 ${_num(r.number)} 集',
        if (r.title.isNotEmpty) r.title,
        if (statusText.isNotEmpty) statusText,
      ].join('，'),
      builder: (context, hovered) => Opacity(
        opacity: aired || r.file != null ? 1 : 0.6,
        child: Container(
        height: 40,
        color: selected ? c.stateSelected : (!current && hovered ? c.stateHover : Colors.transparent),
        // 撑满 40 高，一行里的字和行尾的键都上下居中
        child: Stack(fit: StackFit.expand, children: [
          if (current)
            Positioned.fill(
              child: FractionallySizedBox(
                key: ValueKey('mo-series-ep-progress-${_num(r.number)}'),
                alignment: Alignment.centerLeft,
                widthFactor: progress,
                child: ColoredBox(color: c.accentSubtle),
              ),
            ),
          Padding(
        padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s4),
        child: Row(children: [
          // 集号、标题、放送日期、看完情况按基线对齐：集号 13 等宽、标题 13、日期和状态 12；都左对齐
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              ExcludeSemantics(
                  child: SizedBox(
                      key: ValueKey('mo-series-ep-num-${_num(r.number)}'),
                      width: _epNumWidth,
                      child: Text(_num(r.number).padLeft(2, '0'),
                          maxLines: 1, softWrap: false, style: MoText.num(MoText.bodySm).copyWith(color: current ? c.accentText : c.textTertiary)))),
              const SizedBox(width: MoSpace.s5),
              Expanded(
                child: ExcludeSemantics(child: Text(r.title.isEmpty ? '第 ${_num(r.number)} 集' : r.title,
                    key: ValueKey('mo-series-ep-title-${_num(r.number)}'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: nameColor, fontWeight: current ? MoFont.bold : null))),
              ),
              if (showAir) ...[
                const SizedBox(width: MoSpace.s5),
                SizedBox(
                  width: _epAirWidth,
                  child: ExcludeSemantics(
                    child: Text(r.airdate == null ? '' : MoSeriesText.airDate(r.airdate!, now),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                  ),
                ),
              ],
              const SizedBox(width: MoSpace.s5),
              SizedBox(
                  key: ValueKey('mo-series-ep-state-${_num(r.number)}'),
                  width: _epStateWidth,
                  // heightFactor 1：这一格只和自己的内容一样高。不加的话它撑满整行，看完情况是空的时候
                  // 没有基线，同一行的文字就贴到顶上去了。
                  child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: ExcludeSemantics(child: status))),
            ]),
          ),
          const SizedBox(width: MoSpace.s5),
          // 行尾操作那一格：放得下「找片源」和「…」。
          SizedBox(
            width: _epActionWidth,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              // 行里的键按下不改选中（MoSelectClaim）
              if (action != null) Flexible(child: MoSelectClaim(child: action)),
              const SizedBox(width: MoSpace.s1),
              // 放送了的（或者本机已经有文件的）才有「…」。
              SizedBox(width: 28, child: r.episodeId != null && (aired || r.file != null) ? MoSelectClaim(child: _episodeMenu(context, r)) : null),
            ]),
          ),
        ]),
          ),
        ]),
      ),
      ),
    );
  }

  Widget _findSourceButton(_EpRow r) => MoButton(
        key: ValueKey('mo-series-ep-find-${_num(r.number)}'),
        label: MoSeriesText.findSource,
        kind: MoButtonKind.ghost,
        small: true,
        onTap: () => _goSources(ep: r.number),
      );

  /// 剧集行的「…」：标为看过 / 未看；这一集本机不止一个文件时，分隔线下面小标题「文件」，列出每个文件（字幕组和规格，
  /// 右边写大小），点了用那个播；默认会播的那个前面一个青色对勾。
  Widget _episodeMenu(BuildContext context, _EpRow r) => _MoEpisodeMenu(
        key: ValueKey('mo-series-ep-more-${_num(r.number)}'),
        number: _num(r.number),
        markLabel: r.watched ? MoSeriesText.markUnwatched : MoSeriesText.markWatched,
        onMark: () => unawaited(_markOne(r, !r.watched)),
        files: [
          if (r.files.length > 1)
            for (final f in r.files)
              (
                label: _fileLabel(f),
                size: _bytes(f.size),
                current: identical(f, r.file),
                play: _down(f) ? null : () => unawaited(moPlayVideoPath(f.playablePath)),
              ),
        ],
      );

  /// 「片源」页签：订阅了的最上面是「订阅」（一条一行，带自动下载的开关），下面是「字幕组版本」。版本表
  /// 只在这个页签里建，所以只在打开「片源」时才去取。找某一集时不出「订阅」那一块。
  Widget _sourcesTab(BuildContext context, List<MoSubscription> subs) {
    final c = context.mo;
    final ep = _findEp;
    return Column(key: const ValueKey('mo-series-sources'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: MoSpace.s6),
      if (ep == null && subs.isNotEmpty) ...[
        Text(MoSeriesText.subscription, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        const SizedBox(height: MoSpace.s5),
        Container(
          key: const ValueKey('mo-series-sub-card'),
          decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
          child: Column(children: [
            for (final (i, sub) in subs.indexed) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
              _subscriptionRow(context, sub, first: i == 0),
            ],
          ]),
        ),
        const SizedBox(height: MoSpace.s8),
      ],
      MoDiscoverVersionsSection(
        key: ValueKey('mo-ver-$_id'),
        subject: _item,
        versions: widget.versions,
        onOpenDownloads: widget.onOpenDownloads,
        onNetworkSettings: widget.onNetworkSettings,
        onOpenSubscription: widget.onOpenSubscription,
        onMikanFound: widget.discover.noteOnMikan,
        onMikanMissing: widget.discover.noteNotOnMikan,
        poster: MoDiscoverPoster(url: _item.imageUrl ?? _item.largeImageUrl, title: _item.displayName, posters: widget.posters, subjectId: _id, radius: MoRadius.sm),
        episode: ep,
        onClearEpisode: () => _setTab(MoSeriesTab.sources),
      ),
    ]);
  }

  /// 打开时和下载页一样，先问要不要下载已出的几集。
  Future<void> _toggleAuto(MoSubscription sub, bool on) async {
    final subs = widget.discover.subs;
    if (on) {
      await moEnableAuto(context, subs, sub, MoAutoDownloader.instance, onTasks: widget.onOpenDownloads);
    } else {
      await subs.setAuto(sub, false);
    }
    _rebuild();
  }

  /// 「订阅」里的一条（高 56）：实心铃铛、字幕组、规格，右边「自动下载」加开关、「订阅设置」（去下载页的订阅详情）。
  /// 开关的行为和原来右栏订阅卡片上的一样。
  Widget _subscriptionRow(BuildContext context, MoSubscription sub, {required bool first}) {
    final c = context.mo;
    final group = sub.rule.groups.isEmpty ? MoSeriesText.anyGroup : sub.rule.groups.join('、');
    final spec = [...sub.rule.resolutions, ...sub.rule.subtitleLangs].join(' · ').ifEmpty(MoSeriesText.anyGroup);
    return Container(
      key: ValueKey('mo-series-sub-${sub.id}'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s4, MoSpace.s5, MoSpace.s4),
      child: Row(children: [
        Icon(Icons.notifications_active_rounded, size: MoSize.icon.sm, color: c.textSecondary),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(group, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
            Text(spec, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ]),
        ),
        const SizedBox(width: MoSpace.s5),
        Text(MoSeriesText.autoDownload, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(width: MoSpace.s4),
        MoSwitch(
          key: first ? const ValueKey('mo-series-auto') : ValueKey('mo-series-auto-${sub.id}'),
          value: sub.rule.auto,
          semanticLabel: MoSeriesText.autoDownload,
          onChanged: (v) => unawaited(_toggleAuto(sub, v)),
        ),
        const SizedBox(width: MoSpace.s5),
        MoButton(
          key: ValueKey('mo-series-sub-settings-${sub.id}'),
          label: MoSeriesText.subscriptionSettings,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: widget.onOpenSubscription == null ? null : () => widget.onOpenSubscription!(sub.id),
        ),
      ]),
    );
  }

  /// 「其他文件」：可能属于这部番、但没归对的文件。默认收起，标题行写总数；没有内容时整节不出现（null）。
  Widget? _otherSection(BuildContext context) {
    final o = _other;
    if (o.isEmpty) return null;
    final c = context.mo;
    Widget group(String key, String title, List<MoOtherFile> files, int total) => Column(
          key: ValueKey('mo-series-other-$key'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: MoSpace.s4),
            Text(title, style: MoText.bodySm.copyWith(color: c.textSecondary, fontWeight: MoFont.bold)),
            const SizedBox(height: MoSpace.s3),
            Container(
              decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final (i, f) in files.indexed) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
                  _otherRow(context, f),
                ],
              ]),
            ),
            if (total > files.length)
              Padding(
                padding: const EdgeInsets.only(top: MoSpace.s3, left: MoSpace.s6),
                child: Text(MoSeriesText.otherMore(total - files.length),
                    key: ValueKey('mo-series-other-$key-more'), style: MoText.caption.copyWith(color: c.textTertiary)),
              ),
          ],
        );
    return Column(key: const ValueKey('mo-series-other'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MoMiddleGroupHeader(
        key: const ValueKey('mo-series-other-header'),
        label: MoSeriesText.otherFiles,
        count: o.total,
        collapsed: !_otherOpen,
        onCollapse: (v) => setState(() => _otherOpen = !v),
      ),
      if (_otherOpen) ...[
        if (o.unmatched.isNotEmpty) group('unmatched', MoSeriesText.otherUnmatched, o.unmatched, o.unmatchedTotal),
        if (o.maybe.isNotEmpty) group('maybe', MoSeriesText.otherMaybe, o.maybe, o.maybeTotal),
      ],
    ]);
  }

  /// 「其他文件」的一行：样子同「未识别的文件」的文件行。文件名，下面灰字写所在文件夹和状态，行尾「指定」。
  Widget _otherRow(BuildContext context, MoOtherFile o) {
    final c = context.mo;
    final f = o.file;
    final where = f.dirPath.isNotEmpty
        ? f.dirPath
        : MoSourceName.of(f.source);
    final sub = [where, if (o.waiting) MoSeriesText.otherWaiting, if (o.otherTitle != null) o.otherTitle!].join(' · ');
    return Container(
      key: ValueKey('mo-series-other-file-${f.relPath}'),
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6),
      child: Row(children: [
        Icon(Icons.movie_outlined, size: MoSize.icon.sm, color: c.textSecondary),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: Tooltip(
            message: f.name,
            waitDuration: const Duration(milliseconds: 600),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.micro.copyWith(color: c.textTertiary)),
            ]),
          ),
        ),
        const SizedBox(width: MoSpace.s5),
        MoButton(
          key: ValueKey('mo-series-other-assign-${f.relPath}'),
          label: MoSeriesText.otherAssign,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => unawaited(_assignOther(o)),
        ),
      ]),
    );
  }

  /// 署名：「资料来自 Bangumi 番组计划 · CC BY-SA 3.0」，「Bangumi 番组计划」指向这部番的条目页。
  Widget _credit(BuildContext context) => MoCreditFooter(url: 'https://bgm.tv/subject/$_id', moduo: MoNet.instance.sourceIsModuo);
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// 剧集行的「…」菜单（弹层：宽 200 起，项高 32）。
class _MoEpisodeMenu extends StatefulWidget {
  const _MoEpisodeMenu({super.key, required this.number, required this.markLabel, required this.onMark, required this.files});
  final String number;
  final String markLabel;
  final VoidCallback onMark;
  final List<({String label, String size, bool current, VoidCallback? play})> files;

  @override
  State<_MoEpisodeMenu> createState() => _MoEpisodeMenuState();
}

class _MoEpisodeMenuState extends State<_MoEpisodeMenu> {
  final _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final check = MoSize.icon.sm;
    Widget item({required String key, required String label, required VoidCallback? onTap, bool current = false, String? trailing}) => moMenuItemTheme(
          context,
          MenuItemButton(
            key: ValueKey(key),
            onPressed: onTap,
            style: moMenuItemStyle(context, minWidth: 200 - MoSpace.s2 * 2 - 2),
            leadingIcon: SizedBox(width: check, child: current ? Icon(Icons.check_rounded, size: check, color: c.accentDefault) : null),
            trailingIcon: trailing == null ? null : Text(trailing, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(label,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: onTap == null ? c.textDisabled : c.textPrimary)),
            ),
          ),
        );
    return MenuAnchor(
      onClose: () {
        _focus.onClose();
        if (mounted) setState(() {});
      },
      onOpen: () => setState(() {}),
      alignmentOffset: Offset(MoSize.control.iconButtonSm - 200, MoSpace.s2),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
      ),
      menuChildren: [
        _focus.wrap([
          item(key: 'mo-series-ep-mark-${widget.number}', label: widget.markLabel, onTap: widget.onMark),
          if (widget.files.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.symmetric(vertical: MoSpace.s2), child: Divider(height: 1, thickness: 1, color: c.borderSubtle)),
            Padding(
              padding: const EdgeInsets.fromLTRB(MoSpace.s4, MoSpace.s2, MoSpace.s4, MoSpace.s2),
              child: Text(MoSeriesText.menuFiles, key: ValueKey('mo-series-ep-files-${widget.number}'), style: MoText.caption.copyWith(color: c.textTertiary)),
            ),
            for (final (i, f) in widget.files.indexed)
              item(key: 'mo-series-ep-file-${widget.number}-$i', label: f.label, onTap: f.play, current: f.current, trailing: f.size),
          ],
        ]),
      ],
      builder: (context, controller, _) => Focus(
        focusNode: _focus.button,
        skipTraversal: true,
        child: MoIconButton(
          icon: Icons.more_horiz_rounded,
          small: true,
          tooltip: '更多',
          selected: controller.isOpen,
          onTap: () => controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    );
  }
}

/// 离开一页番剧页时记下的页签、「找片源」的集数和滚动位置，按历史里那一条路由对象记（后退、前进回到它时还原）。
class _MoSeriesMemory {
  const _MoSeriesMemory(this.tab, this.findEp, this.scroll);
  final MoSeriesTab tab;
  final double? findEp;
  final double scroll;
}

final Expando<_MoSeriesMemory> _moSeriesMemory = Expando<_MoSeriesMemory>('mo-series-memory');

/// 这部番本机文件的观看记录（按播放路径对上，键是 [moNormalizePathKey]）。
@visibleForTesting
Map<String, WatchHistoryItem> moSeriesHistoryOf(List<MoSubjectFile> files, List<WatchHistoryItem> all) {
  try {
    final keys = {for (final f in files) moNormalizePathKey(f.playablePath)};
    return {for (final x in all) if (keys.contains(moNormalizePathKey(x.filePath))) moNormalizePathKey(x.filePath): x};
  } catch (_) {
    return const {};
  }
}
