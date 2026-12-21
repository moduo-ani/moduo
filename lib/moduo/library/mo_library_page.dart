import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/account/mo_bangumi_dialogs.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/library/mo_library_banners.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_unrecognized.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_recognition_ask.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_overview.dart';
import 'package:nipaplay/moduo/library/mo_library_group_page.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart' show MoScanRoot;
import 'package:nipaplay/moduo/library/mo_new_episode_dots.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/series/mo_series_prefetch.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/people/mo_people_pages.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/providers/dandanplay_remote_provider.dart';
import 'package:nipaplay/providers/emby_provider.dart';
import 'package:nipaplay/providers/jellyfin_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 媒体库的文字。
abstract final class MoLibraryText {
  static const title = '媒体库';
  static const addSource = '添加来源';
  static const sortStatus = '按追番状态排';
  static const sortTime = '按时间排';
  static const allKinds = '全部类型';
  static const filter = '筛选';
  static const kindTv = 'TV';
  static const kindMovie = '剧场版';
  static const kindOva = 'OVA';
  static const kindOther = '其他';
  static const only = '只看';
  static const onlyLocal = '本机有文件的';
  static const onlyAiring = '连载中的';
  static const reset = '重置';
  static const search = '搜索番剧';
  static const overview = '概览';
  static const empty = '还没有番剧';
  static const emptyBody = '添加本机文件夹、WebDAV 或 SMB，或在首页把番标成想看';
  static const goDiscover = '去首页找番';
  static String notInLibrary(String q) => '库里没有「$q」';
  static String newCount(int n) => '新 $n';

  /// 中栏行尾红点的读屏文字。
  static const newDot = '有新集';
  static String unrecognized(int n) => '$n 个未识别';

  /// 识别关着时脚上那一行行尾写这个，不写个数（一万多个「未识别」容易让人以为识别坏了）。
  static const recognitionOff = '识别未开启';
  static const remote = '远程媒体库';
  static String remoteCount(int n) => '$n 个';
  static const synced = '已同步';
  static const connectBangumi = '连接 Bangumi';
  static const bangumiUnreachable = 'Bangumi 连不上';
  static const bangumiExpired = 'Bangumi 令牌已到期';
  static const retry = '重试';
  static const replace = '更换';
  static String expiresIn(int days) => '令牌 $days 天后到期';

  /// 类型下拉上写的：全勾着「全部类型」，一个写那一个，两三个按 TV、剧场版、OVA、其他的顺序用顿号连着。
  static String kinds(Set<MoSeriesKind> kinds) {
    if (kinds.length == MoSeriesKind.values.length) return allKinds;
    return [for (final (k, label) in kindLabels) if (kinds.contains(k)) label].join('、');
  }

  static const kindLabels = [
    (MoSeriesKind.tv, kindTv),
    (MoSeriesKind.movie, kindMovie),
    (MoSeriesKind.ova, kindOva),
    (MoSeriesKind.other, kindOther),
  ];
}

/// 「概览」「文件管理」「远程媒体库」「已同步」前面的小图标：照现在的规范画；
/// 要拿掉时改成 false。
const bool moLibraryRowIcons = true;

/// 摩多的媒体库。
/// - 番剧模式：中栏头是类型多选下拉和两个排序键（按追番状态 / 按时间），筛选键在搜索框末尾；列表是番剧中文名；
///   脚上「文件管理」一行（行尾写未识别的数）、远程媒体库、同步。右栏是概览、番剧详情页。
/// - 文件管理模式：点脚上那一行（它不动，选中、箭头向下），上面的列表区往上换成文件夹大纲（全部来源 → 来源 → 目录 →
///   文件夹），没有工具行；右栏是选中的那个文件夹里的东西（像资源管理器）。再点那一行回到番剧。
/// 选哪一个由路由 `MoRoute.library(…)` 决定，后退能回到上一部番、上一个文件夹。
class MoLibraryPage extends StatefulWidget {
  const MoLibraryPage({
    super.key,
    this.active = true,
    this.legacyPage,
    this.index,
    this.sync,
    this.account,
    this.discover,
    this.posters,
    this.clock,
    this.seriesBuilder,
    this.overviewBuilder,
    this.banners,
    this.folders,
    this.folderBuilder,
    this.onAddSource,
    this.recognition,
  });

  /// 识别开关（测试注入，脚上「识别未开启」用）；默认 [MoRecognitionSettings.instance]。
  final MoRecognitionSettings? recognition;

  /// 「+」和空状态里的「添加来源」（测试注入）。默认是添加来源的对话框，加了来源以后刷新索引。
  final VoidCallback? onAddSource;

  final bool active;

  /// 远程媒体库：底座原来的媒体库页（Jellyfin、Emby、弹弹play 远程库在里面）。
  final Widget? legacyPage;
  final MoSeriesIndex? index;
  final MoBangumiSync? sync;
  final MoBangumiAccount? account;
  final MoDiscover? discover;
  final MoDiscoverPosters? posters;
  final DateTime Function()? clock;

  /// 测试用：换掉右栏的几种页面。
  final Widget Function(BuildContext context, MoSeriesEntry? entry, int subjectId)? seriesBuilder;
  final WidgetBuilder? overviewBuilder;

  /// 文件管理的数据（测试注入）；默认 [MoFolderIndex.instance]。
  final MoFolderIndex? folders;

  /// 测试用：换掉右栏的「全部来源」（key 是 null）和一个文件夹。
  final Widget Function(BuildContext context, String? folderKey)? folderBuilder;

  /// 空库时上面的扫描横幅（测试换掉；默认 [MoLibraryBanners]）。
  final Widget? banners;

  /// 截图测试用（外框里建的这一页换不了参数）：换掉右栏的番剧详情页。
  @visibleForTesting
  static Widget Function(BuildContext context, MoSeriesEntry? entry, int subjectId, VoidCallback? onShowFiles)? debugSeriesBuilder;

  /// 截图测试用：文件夹页读一个目录里的视频的地方、指定番剧用的改正（截图集要画出「指定番剧」对话框）。
  @visibleForTesting
  static Future<List<MoFolderFile>> Function(MoSourceRef source, String rel)? debugFolderFiles;
  @visibleForTesting
  static MoLibraryCorrection? debugCorrection;

  /// 测试注入：「未识别的文件」读哪些视频。
  @visibleForTesting
  static Future<List<MoFolderFile>> Function()? debugUnrecognized;

  /// 测试用：文件夹页的「重新扫描」（默认是扫描器加重新识别）。
  @visibleForTesting
  static Future<void> Function(MoSourceRef source, String rel)? debugRescan;

  @override
  State<MoLibraryPage> createState() => MoLibraryPageState();
}

/// 中栏列表里的一项（懒加载的列表按它画）。
sealed class _Item {
  const _Item();
}

class _OverviewItem extends _Item {
  const _OverviewItem();
}

class _HeaderItem extends _Item {
  const _HeaderItem(this.group, this.collapsed);
  final MoSeriesGroup group;
  final bool collapsed;
}

class _RowItem extends _Item {
  const _RowItem(this.entry, {this.inSearch = false, this.first = true});
  final MoSeriesEntry entry;
  final bool inSearch;
  /// 这部番在中栏的第一行。按追番状态排时「最近观看」里的番在自己的状态组里还有一行，选中时只有第一行挂
  /// [MoLibraryPageState._selectedRowKey]（同一个 GlobalKey 挂两处，正式版里会把另一行的内容抢走）。
  final bool first;
}

class _TextItem extends _Item {
  const _TextItem(this.text, {this.key});
  final String text;
  final String? key;
}

class _AllSourcesItem extends _Item {
  const _AllSourcesItem();
}

/// 大纲的一行。
class _OutlineItem extends _Item {
  const _OutlineItem({required this.node, required this.depth, required this.hasChildren, required this.expanded, this.subtitle});
  final MoDirNode node;
  final int depth;
  final bool hasChildren;
  final bool expanded;
  final String? subtitle;
}

class _UpIntent extends Intent {
  const _UpIntent();
}

@visibleForTesting
class MoLibraryPageState extends State<MoLibraryPage> {
  /// 记着的：勾了哪几种类型、排法、在不在文件管理、大纲展开了哪些。
  static const kindsKey = 'moduo_library_kinds';
  static const sortKey = 'moduo_library_sort';
  static const filesKey = 'moduo_library_files';
  static const outlineKey = 'moduo_library_outline';

  /// 以前的设置键（旧的分组、番剧 / 文件夹两段切换）：读一次换成上面的，然后删掉。
  static const legacyGroupingKey = 'moduo_library_grouping';
  static const legacyViewKey = 'moduo_library_view';

  MoSeriesIndex get _index => widget.index ?? MoSeriesIndex.instance;
  MoBangumiSync get _sync => widget.sync ?? MoBangumiSync.instance;
  MoBangumiAccount get _account => widget.account ?? MoBangumiAccount.instance;
  DateTime _now() => (widget.clock ?? DateTime.now)();
  MoFolderIndex get _folders => widget.folders ?? MoFolderIndex.instance;

  Set<String>? _folderHits;
  String _folderHitsFor = '';

  MoSeriesGrouping _grouping = MoSeriesGrouping.status;
  MoSeriesFilter _filter = const MoSeriesFilter();
  String _query = '';
  final Map<String, bool> _collapsed = {};

  /// 大纲展开了的目录（键）；null 是还没读到设置，用默认（来源和扫描目录展开）。
  Set<String>? _expanded;
  final MenuController _filterMenu = MenuController();
  final MoMenuFocus _filterFocus = MoMenuFocus();
  MoLibraryRoute _local = const MoLibraryRoute();
  MoLibraryRoute? _lastRoute;

  /// 这一次打开过的文件夹（从番剧模式回到文件管理时回到它）。
  String? _lastFolder;

  // 分组的结果只在数据、分组方式、筛选变了的时候重算（几百部番时中栏重建不重排）。
  List<MoSeriesEntry>? _groupedFrom;
  MoSeriesGrouping? _groupedBy;
  MoSeriesFilter? _groupedFilter;
  List<MoSeriesGroup> _groups = const [];

  MoSeriesGrouping get grouping => _grouping;
  MoSeriesFilter get filter => _filter;

  @override
  void initState() {
    super.initState();
    _index.attach();
    _folders.attach();
    unawaited(_loadPrefs());
    // 打开媒体库：网络来源补问在追的番和顶层两级（离上次不到 10 分钟的不问）。
    if (widget.active) _opened();
    // 中栏的红点：订阅的新一集下完入库时冒出来，点开这部番时消失。
    MoNewEpisodeDots.instance.addListener(_dotsChanged);
    unawaited(MoNewEpisodeDots.instance.load());
  }

  @override
  void dispose() {
    MoNewEpisodeDots.instance.removeListener(_dotsChanged);
    _filterFocus.dispose();
    _middleScroll.dispose();
    super.dispose();
  }

  // 中栏跟着右栏选中：右栏的番在中栏列表里就高亮它、滚到看得见（所在的组收着时展开）；不在列表里时中栏没有
  // 一项高亮。
  final _middleScroll = ScrollController();
  final _selectedRowKey = GlobalKey();
  int? _revealedSubject;

  void _revealSeries(MoLibraryRoute r, List<MoSeriesEntry> entries) {
    final id = r.subjectId;
    if (id == _revealedSubject) return;
    _revealedSubject = id;
    if (id == null || r.folderView || _query.trim().isNotEmpty) return;
    for (final g in _groupsOf(entries)) {
      if (!g.entries.any((e) => e.subjectId == id)) continue;
      if (_collapsed[g.key] ?? g.defaultCollapsed) _collapsed[g.key] = false;
      final items = _items(entries);
      final at = items.indexWhere((i) => i is _RowItem && i.entry.subjectId == id);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected(at));
      return;
    }
  }

  /// 选中的那一行没建出来（懒加载的列表、离得远）时先按行高估一个位置跳过去，下一帧再精确地滚到看得见。
  void _scrollToSelected(int index, {bool retried = false}) {
    if (!mounted) return;
    final ctx = _selectedRowKey.currentContext;
    if (ctx != null) {
      unawaited(Scrollable.ensureVisible(ctx, duration: MoMotion.base, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _selectedRowKey.currentContext;
        if (c != null && mounted) {
          unawaited(Scrollable.ensureVisible(c, duration: MoMotion.base, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd));
        }
      });
      return;
    }
    if (retried || index < 0 || !_middleScroll.hasClients) return;
    final p = _middleScroll.position;
    _middleScroll.jumpTo((index * 34.0).clamp(0, p.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected(index, retried: true));
  }

  void _dotsChanged() {
    if (mounted) setState(() {});
  }

  /// 右栏显示了这部番的番剧页（媒体库在前台）：它的红点消失。放到帧后，不在 build 里改状态。
  void _noteOpened(int subjectId) {
    if (!widget.active || !MoNewEpisodeDots.instance.has(subjectId)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) unawaited(MoNewEpisodeDots.instance.clear(subjectId));
    });
  }

  /// 进了媒体库：网络来源该检查的检查，另外几台摩多隔了一阵没问的问一次。
  void _opened() {
    MoRemoteChecks.instance.libraryOpened();
    MoPeerSync.instance.refreshStale();
  }

  @override
  void didUpdateWidget(MoLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) _opened();
    if (oldWidget.index != widget.index) {
      _index.attach();
      _groupedFrom = null;
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // 以前的键：照旧值换成新的，然后删掉（不留没人读的键）。
      final legacyGrouping = prefs.getString(legacyGroupingKey);
      if (legacyGrouping != null) {
        if (!prefs.containsKey(sortKey)) await prefs.setString(sortKey, legacyGrouping == 'season' ? MoSeriesGrouping.time.name : MoSeriesGrouping.status.name);
        await prefs.remove(legacyGroupingKey);
      }
      final legacyView = prefs.getString(legacyViewKey);
      if (legacyView != null) {
        if (!prefs.containsKey(filesKey)) await prefs.setBool(filesKey, legacyView == 'folders');
        await prefs.remove(legacyViewKey);
      }
      final kinds = prefs.getStringList(kindsKey);
      final sort = prefs.getString(sortKey);
      final outline = prefs.getStringList(outlineKey);
      if (!mounted) return;
      setState(() {
        if (kinds != null) {
          final set = {for (final k in MoSeriesKind.values) if (kinds.contains(k.name)) k};
          if (set.isNotEmpty) _filter = _filter.copyWith(kinds: set);
        }
        if (sort == MoSeriesGrouping.time.name) _grouping = MoSeriesGrouping.time;
        if (outline != null) _expanded = outline.toSet();
      });
      // 上次在文件管理：进来时还是它（只在右栏是概览时换，不改用户点进来的那一页）。
      if ((prefs.getBool(filesKey) ?? false) && mounted && route.overview) _replace(const MoLibraryRoute(folders: true));
    } catch (_) {}
  }

  void _save(Future<void> Function(SharedPreferences p) f) => unawaited(SharedPreferences.getInstance().then(f).catchError((_) {}));

  void _replace(MoLibraryRoute r) {
    final nav = MoNav.maybeOf(context);
    if (nav != null && nav.current is MoLibraryRoute) {
      nav.replace(r);
    } else {
      setState(() => _local = r);
    }
  }

  /// 进出文件管理（脚上那一行、提上来以后的那一行）。
  void _setFiles(bool files) {
    _save((p) => p.setBool(filesKey, files));
    if (files) {
      final last = _lastFolder;
      _go(MoLibraryRoute(folders: true, folder: last != null && _folders.nodeOf(last) != null ? last : null));
    } else {
      _go(const MoLibraryRoute());
    }
  }

  void _setGrouping(MoSeriesGrouping g) {
    setState(() => _grouping = g);
    _save((p) => p.setString(sortKey, g.name));
  }

  void _setKinds(Set<MoSeriesKind> kinds) {
    if (kinds.isEmpty) return; // 最后勾着的那一个去不掉。
    setState(() => _filter = _filter.copyWith(kinds: kinds));
    _save((p) => p.setStringList(kindsKey, [for (final k in MoSeriesKind.values) if (kinds.contains(k)) k.name]));
  }

  /// 现在右栏显示哪一个：外框里看路由（离开媒体库时记住最后一个），外框外面（测试）用自己的。
  MoLibraryRoute get route {
    final nav = MoNav.maybeOf(context);
    final r = nav == null ? _local : ((nav.current is MoLibraryRoute ? _lastRoute = nav.current as MoLibraryRoute : null) ?? _lastRoute ?? const MoLibraryRoute());
    // 「未识别的文件」的旧路由：进文件管理（文件管理没有筛选）。
    return r;
  }

  void _go(MoLibraryRoute r) {
    final nav = MoNav.maybeOf(context);
    if (nav != null) {
      nav.go(r);
    } else {
      setState(() => _local = r);
    }
  }

  void _openFolder(String? key) => _go(MoLibraryRoute(folders: true, folder: key));

  /// 「未识别的文件」：中栏大纲只留有未识别文件的文件夹，右栏列出那些文件。
  void _openUnrecognized() {
    _save((p) => p.setBool(filesKey, true));
    _go(const MoLibraryRoute(unrecognized: true));
  }

  List<MoSeriesGroup> _groupsOf(List<MoSeriesEntry> entries) {
    if (!identical(entries, _groupedFrom) || _groupedBy != _grouping || _groupedFilter != _filter) {
      _groups = moGroupSeries(entries, grouping: _grouping, now: _now(), filter: _filter);
      _groupedFrom = entries;
      _groupedBy = _grouping;
      _groupedFilter = _filter;
    }
    return _groups;
  }

  List<_Item> _items(List<MoSeriesEntry> entries) {
    final q = _query.trim();
    if (q.isNotEmpty) {
      // 搜索：分组消失，结果平铺；搜不到写「库里没有「…」」。下面不再接「去首页搜」那一行。
      final hits = moSearchSeries(entries, q);
      return [
        if (hits.isEmpty) _TextItem(MoLibraryText.notInLibrary(q), key: 'mo-lib-not-found') else for (final e in hits) _RowItem(e, inSearch: true),
      ];
    }
    final out = <_Item>[const _OverviewItem()];
    // 库是空的：中栏只有「概览」，「还没有番剧」只在右栏的空状态里写一次。
    if (_index.loaded && entries.isEmpty) return out;
    final seen = <int>{};
    for (final g in _groupsOf(entries)) {
      final collapsed = _collapsed[g.key] ?? g.defaultCollapsed;
      out.add(_HeaderItem(g, collapsed));
      if (!collapsed) {
        for (final e in g.entries) {
          out.add(_RowItem(e, first: seen.add(e.subjectId)));
        }
      }
    }
    return out;
  }

  Future<void> _addSource() async {
    final custom = widget.onAddSource;
    if (custom != null) return custom();
    final r = await moShowAddSource(context);
    if (r != null) unawaited(_index.refresh());
  }

  int _remoteCount(BuildContext context) {
    var n = 0;
    bool connected<T>(bool Function(T p) test) {
      try {
        return test(Provider.of<T>(context, listen: false));
      } catch (_) {
        return false;
      }
    }

    if (connected<JellyfinProvider>((p) => p.isConnected)) n++;
    if (connected<EmbyProvider>((p) => p.isConnected)) n++;
    if (connected<DandanplayRemoteProvider>((p) => p.isConnected)) n++;
    return n;
  }

  // ------------------------------------------------------------------ 大纲

  /// 大纲里来源下面那一层：只有一个扫描目录时直接列它下面的文件夹（不多一层）；几个扫描目录时列这几个目录。
  List<MoDirNode> _outlineChildren(MoDirNode n) {
    if (!n.isSource) return n.children;
    final roots = <MoDirNode>[
      for (final r in _folders.sources[n.source.key]?.roots ?? const <MoScanRoot>[])
        if (_folders.nodeOf(moFolderKey(n.source, r.relPath)) case final x?) x,
    ]; // 扫描目录照加的先后排（和「全部来源」里的卡片一样）。
    if (roots.length == 1) return roots.single.children;
    if (roots.length > 1) return roots;
    return n.children;
  }

  /// 默认展开：来源、几个扫描目录时的那几个目录。
  bool _isExpanded(MoDirNode n) {
    final set = _expanded;
    if (set != null) return set.contains(n.key);
    return n.isSource || n.isRoot;
  }

  void _toggle(MoDirNode n, bool expand) {
    final set = _expanded ??= {
      for (final t in _folders.trees) ...[t.key, for (final c in _outlineChildren(t)) if (c.isRoot) c.key],
    };
    setState(() => expand ? set.add(n.key) : set.remove(n.key));
    _save((p) => p.setStringList(outlineKey, set.toList()..sort()));
  }

  /// 打开的文件夹在大纲里露出来（从右栏进子文件夹、点地址栏时把它的上几层展开）。
  String? _revealedFor;
  void _reveal(String? key) {
    if (key == null || key == _revealedFor) return;
    _revealedFor = key;
    final n = _folders.nodeOf(key);
    if (n == null) return;
    final set = _expanded ??= {
      for (final t in _folders.trees) ...[t.key, for (final c in _outlineChildren(t)) if (c.isRoot) c.key],
    };
    var changed = false;
    for (var p = n.parent; p != null; p = p.parent) {
      changed |= set.add(p.key);
    }
    if (changed) _save((p) => p.setStringList(outlineKey, set.toList()..sort()));
  }

  /// 文件管理的大纲：全部来源 → 来源 → 目录 → 文件夹。搜索、「只看有未识别文件的」时只留匹配的和它们的上几层，全部展开。
  List<_Item> _outlineItems(MoLibraryRoute r) {
    final q = _query.trim();
    if (q != _folderHitsFor) {
      _folderHitsFor = q;
      _folderHits = null;
      if (q.isNotEmpty) {
        unawaited(_folders.search(q).then((hits) {
          if (mounted && _folderHitsFor == q) setState(() => _folderHits = hits);
        }));
      }
    }
    final ql = q.toLowerCase();
    final hits = _folderHits ?? const <String>{};
    final onlyUnrecognized = r.unrecognized;
    final filtering = q.isNotEmpty || onlyUnrecognized;
    final memo = <String, bool>{};
    bool selfMatch(MoDirNode n) {
      if (q.isEmpty) return true;
      return hits.contains(n.key) || (!n.isSource && n.name.toLowerCase().contains(ql));
    }

    bool visible(MoDirNode n) => memo[n.key] ??= () {
          if (onlyUnrecognized && n.unrecognized == 0) return false;
          if (selfMatch(n) && q.isNotEmpty) return true;
          if (q.isEmpty) return true;
          return _outlineChildren(n).any(visible);
        }();

    final out = <_Item>[if (q.isEmpty) const _AllSourcesItem()];
    void walk(List<MoDirNode> list, int depth) {
      final shown = [for (final n in list) if (visible(n)) n];
      final subs = moSiblingSubtitles(shown);
      for (final n in shown) {
        final kids = [for (final k in _outlineChildren(n)) if (visible(k)) k];
        final expanded = filtering || _isExpanded(n);
        out.add(_OutlineItem(node: n, depth: depth, hasChildren: kids.isNotEmpty, expanded: expanded, subtitle: subs[n.key]));
        if (expanded && kids.isNotEmpty) walk(kids, depth + 1);
      }
    }

    walk(_folders.trees, 0);
    if (q.isNotEmpty && out.whereType<_OutlineItem>().isEmpty) out.add(_TextItem(MoLibraryText.notInLibrary(q), key: 'mo-lib-not-found'));
    return out;
  }

  // ------------------------------------------------------------------ 键盘

  bool get _focusInText {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// 退格：文件管理里回到上一级（焦点在输入框里时不管）。
  void _up() {
    final r = route;
    if (!r.folderView || r.folder == null) return;
    _openFolder(_folders.nodeOf(r.folder!)?.parent?.key);
  }

  /// 这一页没露出来时最后一次造的样子（同 MoDownloadsPage：路由一变读路由的页面都会被通知重建，藏着的这一页原样给回
  /// 上一次的部件，下面整棵不重建、不重排）。露出来时照常重建。
  Widget? _hiddenBuild;

  @override
  Widget build(BuildContext context) {
    if (widget.active) {
      _hiddenBuild = null;
      if (MoStartupTrace.enabled) WidgetsBinding.instance.addPostFrameCallback((_) => MoStartupTrace.mark('library-shown', once: true));
      return _buildPage(context);
    }
    MoStartupTrace.mark('library-prebuilt', once: true);
    return _hiddenBuild ??= _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{SingleActivator(LogicalKeyboardKey.backspace): _UpIntent()},
      child: Actions(
        actions: <Type, Action<Intent>>{_UpIntent: _UpAction(this)},
        child: ListenableBuilder(
          listenable: Listenable.merge([_index, _sync, _account, _folders]),
          builder: (context, _) {
            final r = route;
            if (r.folderView && r.folder != null) {
              _lastFolder = r.folder;
              _reveal(r.folder);
            }
            final entries = _index.entries;
            _revealSeries(r, entries);
            return MoSplitView(
              middle: _middle(context, r, entries),
              right: KeyedSubtree(key: ValueKey('mo-lib-right-$r'), child: _right(context, r, entries)),
            );
          },
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 中栏

  Widget _middle(BuildContext context, MoLibraryRoute r, List<MoSeriesEntry> entries) {
    final files = r.folderView;
    final items = files ? _outlineItems(r) : _items(entries);
    return MoMiddleColumn(
      title: MoLibraryText.title,
      listController: files ? null : _middleScroll,
      // 「+」只管添加来源：点了直接出添加来源的对话框，没有菜单（打开文件、打开链接
      // 只在播放器页的空播放层里，Ctrl O 还在）。
      action: MoIconButton(
        key: const ValueKey('mo-lib-add'),
        icon: Icons.add_rounded,
        small: true,
        tooltip: MoLibraryText.addSource,
        onTap: () => unawaited(_addSource()),
      ),
      // 文件管理里没有工具行（类型、排法不适用），搜索框紧跟标题。
      toolbar: files ? null : _toolbar(context),
      search: _search(context, r),
      itemCount: items.length,
      itemBuilder: (context, i) => _itemWidget(context, items[i], r),
      footer: _footer(context, r),
      // 进出文件管理：脚上那一行不动，上面的列表区整块往上换成大纲（回去时往下）。
      bodySwitchKey: files ? 'files' : 'series',
      bodySwitchUp: files,
    );
  }

  /// 番剧模式的工具行：类型多选下拉占剩下的宽度，右边两个排序键（总有一个是按下的）。
  Widget _toolbar(BuildContext context) {
    return Row(children: [
      Expanded(child: _MoKindSelect(kinds: _filter.kinds, onChanged: _setKinds)),
      const SizedBox(width: MoSpace.s4),
      _MoSortToggle(value: _grouping, onChanged: _setGrouping),
    ]);
  }

  /// 搜索框。番剧模式末尾是筛选键，弹层出在搜索框下面、和搜索框等宽；文件管理没有筛选，占位写「搜索」。
  Widget _search(BuildContext context, MoLibraryRoute r) {
    if (r.folderView) {
      return MoMiddleSearch(
        key: const ValueKey('mo-lib-search-files'),
        hint: MoFolderText.search,
        onChanged: (v) => setState(() => _query = v),
      );
    }
    final c = context.mo;
    final width = moMiddleWidth(MediaQuery.sizeOf(context).width) - 1 - MoMiddleStyle.inset * 2;
    final active = _filter.onlyLocal || _filter.onlyAiring;
    return MenuAnchor(
      controller: _filterMenu,
      onClose: () {
        _filterFocus.onClose();
        if (mounted) setState(() {});
      },
      onOpen: () => setState(() {}),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s4)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
      ),
      alignmentOffset: const Offset(0, MoSpace.s2),
      menuChildren: [
        _filterFocus.wrap([
          StatefulBuilder(builder: (context, setMenu) {
            void apply(VoidCallback f) {
              setState(f);
              setMenu(() {});
            }

            return SizedBox(width: width - MoSpace.s4 * 2 - 2, child: _seriesFilter(context, apply));
          }),
        ]),
      ],
      builder: (context, controller, _) => MoMiddleSearch(
        key: const ValueKey('mo-lib-search-series'),
        hint: MoLibraryText.search,
        onChanged: (v) => setState(() => _query = v),
        // 筛选键往右挪，图标中心和上面「按时间排」那个键对齐：
        // 输入框右内边距 12 + 半个筛选键 12，比排序键组的内边距 2 + 半个键 15 多 7（两边的边框一样）。
        trailing: Transform.translate(
          offset: const Offset(MoSpace.s5 + 12 - 2 - 15, 0),
          child: SizedBox(
            width: 24,
            height: 24,
            child: MoPressable(
              key: const ValueKey('mo-lib-filter'),
              focusNode: _filterFocus.button,
              tooltip: MoLibraryText.filter,
              semanticLabel: MoLibraryText.filter,
              selected: controller.isOpen || active,
              focusRadius: MoRadius.sm,
              onTap: () => controller.isOpen ? controller.close() : controller.open(),
              builder: (context, state) => Container(
                decoration: BoxDecoration(
                  color: controller.isOpen || active ? c.stateSelected : (state.hovered ? c.stateHover : null),
                  borderRadius: BorderRadius.circular(MoRadius.sm),
                ),
                child: Icon(Icons.filter_list_rounded, size: MoSize.icon.sm, color: controller.isOpen || active ? c.textPrimary : c.textSecondary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _check(BuildContext context, String label, bool value, ValueChanged<bool> onChanged, String key) {
    final c = context.mo;
    return InkWell(
      key: ValueKey(key),
      onTap: () => onChanged(!value),
      child: SizedBox(
        height: 32,
        child: Row(children: [
          Checkbox(value: value, activeColor: c.accentDefault, onChanged: (v) => onChanged(v ?? false)),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        ]),
      ),
    );
  }

  Widget _menuHead(BuildContext context, String s) =>
      Padding(padding: const EdgeInsets.only(left: MoSpace.s2, bottom: MoSpace.s2), child: Text(s, style: MoText.micro.copyWith(color: context.mo.textTertiary)));

  /// 番剧模式的筛选：只看本机有文件的、连载中的。
  Widget _seriesFilter(BuildContext context, void Function(VoidCallback) apply) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _menuHead(context, MoLibraryText.only),
      _check(context, MoLibraryText.onlyLocal, _filter.onlyLocal, (v) => apply(() => _filter = _filter.copyWith(onlyLocal: v)), 'mo-lib-filter-local'),
      _check(context, MoLibraryText.onlyAiring, _filter.onlyAiring, (v) => apply(() => _filter = _filter.copyWith(onlyAiring: v)), 'mo-lib-filter-airing'),
      const SizedBox(height: MoSpace.s2),
      Align(
        alignment: Alignment.centerRight,
        child: MoButton(
          key: const ValueKey('mo-lib-filter-reset'),
          label: MoLibraryText.reset,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: !_filter.onlyLocal && !_filter.onlyAiring ? null : () => apply(() => _filter = _filter.copyWith(onlyLocal: false, onlyAiring: false)),
        ),
      ),
    ]);
  }

  Widget _itemWidget(BuildContext context, _Item item, MoLibraryRoute r) {
    final c = context.mo;
    switch (item) {
      case _OverviewItem():
        return MoMiddleRow(
          key: const ValueKey('mo-lib-overview'),
          label: MoLibraryText.overview,
          icon: moLibraryRowIcons ? Icons.grid_view_rounded : null,
          selected: r.overview,
          onTap: () => _go(const MoLibraryRoute()),
        );
      case _HeaderItem(:final group, :final collapsed):
        return MoMiddleGroupHeader(
          key: ValueKey('mo-lib-group-${group.key}'),
          label: group.label,
          count: group.entries.length,
          collapsed: collapsed,
          onCollapse: (v) => setState(() => _collapsed[group.key] = v),
          // 点分组名：右栏是这一组的全部；折叠展开只由前面的折叠键管
          onOpen: () => _go(MoLibraryRoute(group: group.key)),
          selected: r.group == group.key,
        );
      case _RowItem(:final entry, :final inSearch, :final first):
        final dot = MoNewEpisodeDots.instance.has(entry.subjectId);
        return MoMiddleRow(
          key: ValueKey('mo-lib-row-${entry.subjectId}'),
          label: entry.name,
          tooltip: entry.name,
          selected: r.subjectId == entry.subjectId,
          // 本机没有文件、只是在追的番：名字淡一些。
          dimmed: !entry.hasFiles,
          // 订阅的新一集下完入了库：行尾一个红点（代替原来的「新 N」）。
          trailing: dot ? MoNewDot(key: ValueKey('mo-lib-dot-${entry.subjectId}')) : null,
          // 搜索时行尾写这部番的状态（有红点时仍然是红点）。
          trailingText: inSearch ? moCollectionLabel(entry.collection) : null,
          onTap: () => _go(MoLibraryRoute(subjectId: entry.subjectId)),
        ).prefetchSeries(entry.subjectId, discover: widget.discover, posters: widget.posters)
            .keyedIf(first && r.subjectId == entry.subjectId, _selectedRowKey);
      case _TextItem(:final text, :final key):
        return Padding(
          key: key == null ? null : ValueKey(key),
          padding: const EdgeInsets.fromLTRB(MoSpace.s4, MoSpace.s4, MoSpace.s4, MoSpace.s4),
          child: Text(text, style: MoText.bodySm.copyWith(color: c.textTertiary)),
        );
      case _AllSourcesItem():
        return MoMiddleRow(
          key: const ValueKey('mo-lib-all-sources'),
          label: MoFolderText.allSources,
          icon: moLibraryRowIcons ? Icons.apps_rounded : null,
          selected: r.folderView && r.folder == null,
          onTap: () => _openFolder(null),
        );
      case _OutlineItem(:final node, :final depth, :final hasChildren, :final expanded, :final subtitle):
        final down = node.isSource && _folders.unreachable(node.source);
        final toggle = SizedBox(
          width: MoSize.icon.sm,
          height: MoSize.icon.sm,
          child: !hasChildren
              ? null
              : MoPressable(
                  key: ValueKey('mo-lib-tree-toggle-${node.key}'),
                  onTap: () => _toggle(node, !expanded),
                  semanticLabel: expanded ? '收起' : '展开',
                  focusRadius: MoRadius.sm,
                  builder: (context, state) => Icon(expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                      size: MoSize.icon.sm, color: state.hovered ? c.textPrimary : c.textTertiary),
                ),
        );
        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            if (hasChildren) const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _toggle(node, false),
            if (hasChildren) const SingleActivator(LogicalKeyboardKey.arrowRight): () => _toggle(node, true),
          },
          child: MoMiddleRow(
            key: ValueKey('mo-lib-tree-${node.key}'),
            label: node.isSource ? MoSourceName.outline(node.source) : node.name,
            subtitle: subtitle,
            tooltip: node.isSource ? MoSourceName.line(node.source) : moFolderFullPath(node.source, node.rel),
            semanticLabel: node.isSource ? MoSourceName.of(node.source) : null,
            indent: depth * 12.0,
            leading: toggle,
            icon: !node.isSource
                ? null
                : switch (node.source.kind) {
                    MoSourceKind.local => Icons.laptop_rounded,
                    MoSourceKind.moduo => Icons.devices_outlined,
                    _ => Icons.dns_outlined,
                  },
            selected: r.folder == node.key,
            // 行尾只在来源连不上时写黄字「连不上」（不写未识别）。
            trailing: down
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(MoFolderText.unreachable, key: ValueKey('mo-lib-unreachable-${node.key}'), style: MoText.micro.copyWith(color: c.statusWarning)),
                  )
                : null,
            onTap: () => _openFolder(node.key),
          ),
        );
    }
  }

  List<Widget> _footer(BuildContext context, MoLibraryRoute r) {
    final c = context.mo;
    final unrecognized = _index.unrecognizedCount;
    final remote = _remoteCount(context);
    return [
      // 脚上的第一行「文件管理」，行尾写未识别的数（是 0 不写）和箭头。两种模式都在原位：
      // 点了进文件管理时这一行不动（选中、箭头向下），上面的列表区往上换成大纲；再点回番剧。
      MoMiddleRow(
        key: ValueKey(r.folderView ? 'mo-lib-files-bar' : 'mo-lib-files'),
        label: MoFolderText.files,
        icon: moLibraryRowIcons ? (r.folderView ? Icons.folder_open_outlined : Icons.folder_outlined) : null,
        selected: r.folderView,
        tooltip: r.folderView ? MoFolderText.filesCollapse : MoFolderText.files,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (unrecognized > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              // 点这几个字进「未识别的文件」；点这一行别的地方照旧开关文件管理。识别关着时写「识别
              // 未开启」，进去的页顶上有「开启」。
              child: ListenableBuilder(
                listenable: widget.recognition ?? MoRecognitionSettings.instance,
                builder: (context, _) {
                  final off = moRecognitionOff(widget.recognition ?? MoRecognitionSettings.instance, unrecognized);
                  final label = off ? MoLibraryText.recognitionOff : MoLibraryText.unrecognized(unrecognized);
                  return MoPressable(
                    key: const ValueKey('mo-lib-unrecognized'),
                    onTap: _openUnrecognized,
                    semanticLabel: label,
                    builder: (context, state) => Text(label,
                        style: MoText.micro.copyWith(
                            color: state.hovered || r.unrecognized ? c.accentText : c.textTertiary,
                            decoration: state.hovered ? TextDecoration.underline : TextDecoration.none,
                            decorationColor: c.accentText)),
                  );
                },
              ),
            ),
          const SizedBox(width: MoSpace.s3),
          Icon(r.folderView ? Icons.expand_more_rounded : Icons.expand_less_rounded, size: MoSize.icon.sm, color: c.textTertiary),
        ]),
        onTap: () => _setFiles(!r.folderView),
      ),
      // 远程媒体库：Jellyfin、Emby、弹弹play 远程访问连了几个；一个都没连时不显示。点了是底座原来的媒体库页。
      // 另一台摩多在「来源目录」和番剧列表里。
      if (remote > 0 && widget.legacyPage != null)
        MoMiddleRow(
          key: const ValueKey('mo-lib-remote'),
          label: MoLibraryText.remote,
          icon: moLibraryRowIcons ? Icons.devices_outlined : null,
          trailingText: MoLibraryText.remoteCount(remote),
          selected: r.remote,
          onTap: () => _go(const MoLibraryRoute(remote: true)),
        ),
      _syncRow(context),
    ];
  }

  /// 账号同步那一行：只写最需要用户知道的那一件事。点这一行进个人中心，「更换」直接开连接对话框。
  Widget _syncRow(BuildContext context) {
    final c = context.mo;
    final a = _account;
    final s = _sync;
    final icon = moLibraryRowIcons ? Icons.sync_rounded : null;
    void toAccount() => MoNav.maybeOf(context)?.go(const MoRoute.account());
    void connect() => unawaited(moShowBangumiConnectDialog(context, account: a, sync: s));
    Widget action(String label, VoidCallback onTap, {bool warn = false, required String key}) => MoPressable(
          key: ValueKey(key),
          onTap: onTap,
          semanticLabel: label,
          focusInset: true,
          builder: (context, state) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s2),
            child: Text(label,
                style: MoText.micro.copyWith(
                    color: warn ? c.statusWarning : (state.hovered ? c.textPrimary : c.textSecondary),
                    decoration: state.hovered ? TextDecoration.underline : null)),
          ),
        );
    if (!a.connected) {
      return MoMiddleRow(key: const ValueKey('mo-lib-sync'), label: MoLibraryText.connectBangumi, icon: moLibraryRowIcons ? Icons.link_rounded : null, onTap: connect);
    }
    if (a.expired) {
      return MoMiddleRow(
        key: const ValueKey('mo-lib-sync'),
        label: MoLibraryText.bangumiExpired,
        icon: icon,
        trailing: action(MoLibraryText.replace, connect, warn: true, key: 'mo-lib-sync-replace'),
        onTap: toAccount,
      );
    }
    if (s.failure == MoBgmUserFailure.unavailable || s.failure == MoBgmUserFailure.rateLimited) {
      return MoMiddleRow(
        key: const ValueKey('mo-lib-sync'),
        label: MoLibraryText.bangumiUnreachable,
        icon: icon,
        trailing: action(MoLibraryText.retry, () => unawaited(s.syncNow()), key: 'mo-lib-sync-retry'),
        onTap: toAccount,
      );
    }
    final days = a.daysLeft;
    final at = s.lastSyncAt;
    return MoMiddleRow(
      key: const ValueKey('mo-lib-sync'),
      label: MoLibraryText.synced,
      icon: icon,
      trailing: a.expiringSoon && days != null
          ? Text(MoLibraryText.expiresIn(days), key: const ValueKey('mo-lib-sync-expiring'), style: MoText.micro.copyWith(color: c.statusWarning))
          : null,
      trailingText: at == null ? null : moAgo(at, _now()),
      onTap: toAccount,
    );
  }

  // ------------------------------------------------------------------ 右栏

  Widget _right(BuildContext context, MoLibraryRoute r, List<MoSeriesEntry> entries) {
    if (r.remote) return widget.legacyPage ?? const SizedBox.shrink();
    if (r.folderView) {
      final key = r.folder;
      final custom = widget.folderBuilder;
      if (r.unrecognized) {
        return MoUnrecognizedPage(
          key: const ValueKey('mo-lib-unrecognized-page'),
          index: _folders,
          load: MoLibraryPage.debugUnrecognized,
          recognition: widget.recognition,
          correction: MoLibraryPage.debugCorrection,
          onOpenFolder: _openFolder,
          onChanged: () => unawaited(_index.refresh()),
        );
      }
      if (custom != null) return custom(context, key);
      if (key == null) return MoAllSourcesPage(index: _folders, clock: widget.clock, onOpenFolder: _openFolder, onOpenUnrecognized: _openUnrecognized);
      return MoFolderPage(
        key: ValueKey('mo-lib-folder-page-$key'),
        folderKey: key,
        index: _folders,
        seriesIndex: _index,
        clock: widget.clock,
        files: MoLibraryPage.debugFolderFiles,
        correction: MoLibraryPage.debugCorrection,
        rescan: MoLibraryPage.debugRescan,
        onOpenSeries: (sid) => _go(MoLibraryRoute(subjectId: sid)),
        onOpenFolder: _openFolder,
        onOpenUnrecognized: _openUnrecognized,
        onChanged: () => unawaited(_index.refresh()),
      );
    }
    final groupKey = r.group;
    if (groupKey != null) {
      final g = _groupsOf(entries).where((g) => g.key == groupKey).firstOrNull;
      if (g != null) return MoLibraryGroupPage(group: g, onOpen: (sid) => _go(MoLibraryRoute(subjectId: sid)));
    }
    final people = r.people;
    if (people != null) {
      // 人物页、角色页：从右栏的番剧页点进来的，留在右栏，中栏一行都不高亮。
      return MoPeoplePage(
        key: ValueKey('mo-lib-people-$people'),
        ref: people,
        discover: widget.discover ?? MoDiscover.instance,
        posters: widget.posters ?? MoDiscoverPosters.instance,
        seriesIndex: _index,
      );
    }
    final id = r.subjectId;
    if (id != null) {
      _noteOpened(id);
      final entry = _index.entryOf(id);
      final showFiles = _folders.foldersOfSubject(id).isEmpty
          ? null
          : () {
              _save((p) => p.setBool(filesKey, true));
              _openFolder(_folders.foldersOfSubject(id).first.key);
            };
      final custom = widget.seriesBuilder;
      if (custom != null) return custom(context, entry, id);
      final debug = MoLibraryPage.debugSeriesBuilder;
      if (debug != null) return debug(context, entry, id, showFiles);
      return MoSeriesPage(
        key: ValueKey('mo-lib-series-$id'),
        // 不在中栏列表里的番：先用点进来时带着的番名和海报（路由的 item），资料取到再换。
        item: entry != null
            ? MoBgmCatalogItem(id: id, name: entry.originalName, nameCn: entry.name)
            : (r.item ?? MoBgmCatalogItem(id: id, name: '', nameCn: '')),
        discover: widget.discover ?? MoDiscover.instance,
        posters: widget.posters ?? MoDiscoverPosters.instance,
        onOpenSubscription: (sub) => MoNav.maybeOf(context)?.go(MoRoute.downloads(subscriptionId: sub)),
        onOpenDownloads: () => MoNav.maybeOf(context)?.go(const MoRoute.downloads()),
        sync: widget.sync,
        account: widget.account,
        clock: widget.clock,
        onShowFiles: showFiles,
      );
    }
    // 概览和它「更多」进的整栏页面；最近入库页库是空的时候有自己的空状态。
    if (_index.loaded && entries.isEmpty && r.view != MoLibView.recent) return _empty(context);
    final custom = r.view == null ? widget.overviewBuilder?.call(context) : null;
    return custom ??
        moLibraryOverviewPane(context,
            view: r.view,
            entries: entries,
            index: _index,
            now: _now(),
            discover: widget.discover ?? MoDiscover.instance,
            posters: widget.posters ?? MoDiscoverPosters.instance,
            go: _go,
            onOpenFolder: _openFolder,
            onAddSource: () => unawaited(_addSource()));
  }

  /// 库是空的：右栏正中是空状态。
  Widget _empty(BuildContext context) {
    final c = context.mo;
    // 正在扫描、还没选扫描范围时上面一条横幅（从首页挪过来）。
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.symmetric(horizontal: moContentPaddingX(context)), child: widget.banners ?? const MoLibraryBanners()),
      Expanded(child: _emptyBody(context, c)),
    ]);
  }

  Widget _emptyBody(BuildContext context, MoColors c) {
    return Center(
      key: const ValueKey('mo-lib-empty'),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: moContentPaddingX(context)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.video_library_outlined, size: MoSize.icon.empty, color: c.textTertiary),
          const SizedBox(height: MoSpace.s6),
          Text(MoLibraryText.empty, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoLibraryText.emptyBody, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s7),
          Row(mainAxisSize: MainAxisSize.min, children: [
            MoButton(
              key: const ValueKey('mo-lib-empty-add'),
              label: MoLibraryText.addSource,
              kind: MoButtonKind.primary,
              onTap: () => unawaited(_addSource()),
            ),
            const SizedBox(width: MoSpace.s4),
            MoButton(
              key: const ValueKey('mo-lib-empty-discover'),
              label: MoLibraryText.goDiscover,
              onTap: () => MoNav.maybeOf(context)?.go(const MoRoute.home()),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// 退格回到上一级：文件管理里、焦点不在输入框里时才接（不然交给输入框删字）。
class _UpAction extends Action<_UpIntent> {
  _UpAction(this.page);
  final MoLibraryPageState page;

  @override
  bool isEnabled(_UpIntent intent) {
    final r = page.route;
    return r.folderView && r.folder != null && !page._focusInText;
  }

  @override
  Object? invoke(_UpIntent intent) {
    page._up();
    return null;
  }
}

/// 类型下拉：点开是多选，TV、剧场版、OVA、其他；最后勾着的那一个去不掉。下拉上的字照
/// [MoLibraryText.kinds]，放不下在末尾省略，悬停提示写全。
class _MoKindSelect extends StatefulWidget {
  const _MoKindSelect({required this.kinds, required this.onChanged});
  final Set<MoSeriesKind> kinds;
  final ValueChanged<Set<MoSeriesKind>> onChanged;

  @override
  State<_MoKindSelect> createState() => _MoKindSelectState();
}

class _MoKindSelectState extends State<_MoKindSelect> {
  final MoMenuFocus _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final label = MoLibraryText.kinds(widget.kinds);
    return LayoutBuilder(
      builder: (context, box) => MenuAnchor(
        onClose: () {
          _focus.onClose();
          if (mounted) setState(() {});
        },
        onOpen: () => setState(() {}),
        alignmentOffset: const Offset(0, MoSpace.s2),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: WidgetStatePropertyAll(Size(box.maxWidth, 0)),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
        ),
        menuChildren: [
          _focus.wrap([
            StatefulBuilder(
              builder: (context, setMenu) => Column(mainAxisSize: MainAxisSize.min, children: [
                for (final (k, text) in MoLibraryText.kindLabels)
                  InkWell(
                    key: ValueKey('mo-lib-kind-${k.name}'),
                    onTap: () {
                      final on = widget.kinds.contains(k);
                      final next = on ? ({...widget.kinds}..remove(k)) : {...widget.kinds, k};
                      if (next.isEmpty) return;
                      widget.onChanged(next);
                      setMenu(() {});
                    },
                    child: SizedBox(
                      height: 32,
                      width: box.maxWidth - MoSpace.s2 * 2 - 2,
                      child: Row(children: [
                        IgnorePointer(child: Checkbox(value: widget.kinds.contains(k), activeColor: c.accentDefault, onChanged: (_) {})),
                        Text(text, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ]),
        ],
        builder: (context, controller, _) => Tooltip(
          message: widget.kinds.length > 1 && widget.kinds.length < MoSeriesKind.values.length ? label : '',
          waitDuration: const Duration(milliseconds: 600),
          child: MoPressable(
            key: const ValueKey('mo-lib-kinds'),
            focusNode: _focus.button,
            semanticLabel: label,
            onTap: () => controller.isOpen ? controller.close() : controller.open(),
            builder: (context, state) => Container(
              height: MoSize.control.heightMd,
              padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s4),
              decoration: BoxDecoration(
                color: controller.isOpen ? c.stateSelected : c.surfaceRaised,
                border: Border.all(color: state.hovered || controller.isOpen ? c.borderStrong : c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Row(children: [
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))),
                const SizedBox(width: MoSpace.s4),
                Icon(Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textTertiary),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// 两个排序键：书签「按追番状态排」、时钟「按时间排」，总有一个是按下的。
class _MoSortToggle extends StatelessWidget {
  const _MoSortToggle({required this.value, required this.onChanged});
  final MoSeriesGrouping value;
  final ValueChanged<MoSeriesGrouping> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    Widget button(MoSeriesGrouping g, IconData icon, String tip) => MoPressable(
          key: ValueKey('mo-lib-sort-${g.name}'),
          onTap: () => onChanged(g),
          selected: value == g,
          tooltip: tip,
          semanticLabel: tip,
          focusRadius: MoRadius.sm,
          builder: (context, state) => Container(
            width: 30,
            height: MoSize.control.heightMd - 6,
            decoration: BoxDecoration(
              color: value == g ? c.stateSelected : (state.hovered ? c.stateHover : null),
              borderRadius: BorderRadius.circular(MoRadius.sm),
            ),
            child: Icon(icon, size: MoSize.icon.sm, color: value == g ? c.textPrimary : c.textSecondary),
          ),
        );
    return Container(
      height: MoSize.control.heightMd,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        button(MoSeriesGrouping.status, Icons.bookmark_border_rounded, MoLibraryText.sortStatus),
        button(MoSeriesGrouping.time, Icons.schedule_rounded, MoLibraryText.sortTime),
      ]),
    );
  }
}

/// 中栏行尾的红点：实心小圆点，`status.danger`，没有数字；读屏写「有新集」。占的地方和原来的「新 N」一样高。
class MoNewDot extends StatelessWidget {
  const MoNewDot({super.key});

  static const double size = 8;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Semantics(
      label: MoLibraryText.newDot,
      child: SizedBox(
        width: 20,
        height: 20,
        child: Center(
          child: Container(width: size, height: size, decoration: BoxDecoration(color: c.statusDanger, shape: BoxShape.circle)),
        ),
      ),
    );
  }
}

/// 「新 N」：青色标签。媒体库中栏已换成红点（[MoNewDot]），这个只剩下载页的订阅行在用（订阅里还没下的集）。
class MoNewTag extends StatelessWidget {
  const MoNewTag(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final label = MoLibraryText.newCount(count);
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
      decoration: BoxDecoration(color: c.accentSubtle, borderRadius: BorderRadius.circular(MoRadius.sm)),
      child: Center(
        widthFactor: 1,
        child: Text(label, maxLines: 1, softWrap: false, style: moMicroCentered.copyWith(color: c.accentText)),
      ),
    );
  }
}

/// 「2 分钟前」「3 小时前」「11 月 14 日」。
String moAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return '刚刚';
  if (d.inHours < 1) return '${d.inMinutes} 分钟前';
  if (d.inDays < 1) return '${d.inHours} 小时前';
  if (d.inDays < 7) return '${d.inDays} 天前';
  return '${at.month} 月 ${at.day} 日';
}

extension on Widget {
  /// 满足 [cond] 时套一层 [key]（中栏选中的那一行，用来滚到看得见）。
  Widget keyedIf(bool cond, GlobalKey key) => cond ? KeyedSubtree(key: key, child: this) : this;
}


/// 中栏番剧行：鼠标停在上面一会儿（[_MoSeriesPrefetchOnHover.hoverDelay]）或按下时提前读这部番的资料（[MoSeriesPrefetch]），
/// 松开打开番剧页时第一帧就整页画好。扫过整列不会每一行都读。
extension MoSeriesPrefetchRow on Widget {
  Widget prefetchSeries(int subjectId, {MoDiscover? discover, MoDiscoverPosters? posters}) =>
      _MoSeriesPrefetchOnHover(subjectId: subjectId, discover: discover, posters: posters, child: this);
}

class _MoSeriesPrefetchOnHover extends StatefulWidget {
  const _MoSeriesPrefetchOnHover({required this.subjectId, required this.child, this.discover, this.posters});
  final int subjectId;
  final Widget child;
  final MoDiscover? discover;
  final MoDiscoverPosters? posters;

  static const Duration hoverDelay = Duration(milliseconds: 80);

  @override
  State<_MoSeriesPrefetchOnHover> createState() => _MoSeriesPrefetchOnHoverState();
}

class _MoSeriesPrefetchOnHoverState extends State<_MoSeriesPrefetchOnHover> {
  Timer? _timer;

  void _warm() {
    _timer?.cancel();
    _timer = null;
    if (!mounted || !moSeriesPrefetchEnabled) return;
    MoSeriesPrefetch.warm(widget.subjectId, context: context, discover: widget.discover, posters: widget.posters);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) {
          if (!moSeriesPrefetchEnabled) return;
          _timer?.cancel();
          _timer = Timer(_MoSeriesPrefetchOnHover.hoverDelay, _warm);
        },
        onExit: (_) {
          _timer?.cancel();
          _timer = null;
        },
        child: Listener(onPointerDown: (_) => _warm(), child: widget.child),
      );
}
