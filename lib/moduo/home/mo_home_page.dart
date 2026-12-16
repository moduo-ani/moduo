import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/meta/mo_meta_migration.dart';
import 'package:nipaplay/moduo/home/mo_home_library_index.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/providers/watch_history_provider.dart';
import 'package:nipaplay/services/playback_service.dart';
import 'package:nipaplay/services/scan_service.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';

/// 摩多外框里的首页（只在 Windows 桌面的摩多外框里用；其他平台和大屏幕模式
/// 照旧用底座的 `DashboardHomePage`）。
///
/// 继续观看、每日放送、分类浏览三块，页头搜索框；搜索结果（带搜索词的 [MoHomeRoute]）也画在这里。
/// 继续观看只读本机（观看记录 `WatchHistoryProvider`，「下一集」从媒体库文件夹找，见 [MoHomeLibraryIndex]）。
/// 每日放送、分类浏览和搜索受番剧目录的联网开关管（[MoDiscoverSettings]，默认关）：关着时只有一张「开启」的卡片，
/// 一个请求都不发。不弹启动问候（底座在 `DashboardHomePage` 里排的，这一页不排）。
class MoHomePage extends StatefulWidget {
  const MoHomePage({
    super.key,
    required this.active,
    required this.onSelectPage,
  });

  /// 首页当前在前台。切回首页时刷新一次。
  final bool active;
  final ValueChanged<String> onSelectPage;

  @override
  State<MoHomePage> createState() => _MoHomePageState();
}

class _MoHomePageState extends State<MoHomePage> {
  WatchHistoryProvider? _history;
  ScanService? _scan;
  List<String> _roots = const <String>[];
  List<MoLibraryFolder> _folders = const <MoLibraryFolder>[];
  bool _foldersLoaded = false;

  /// 上次的文件夹来自摩多媒体库（勾选了扫描目录）。
  bool _foldersFromLibrary = false;

  MoHomeData _data = const MoHomeData();
  bool _loaded = false;
  bool _wasScanning = false;
  Timer? _debounce;
  int _generation = 0;
  Locale? _locale;

  bool _libraryScanning = false;

  @override
  void initState() {
    super.initState();
    MoLibraryScanner.instance.addListener(_onLibraryScan);
    MoLibraryNames.instance.addListener(_onNamesChanged);
    MoMetaMigration.running.addListener(_onOrganizing);
    _onOrganizing();
    // 页头的搜索框只在番剧目录的联网开关开着时出现（只读本机设置，不发请求）。
    _discoverSettings.addListener(_onDiscoverSettings);
    if (!_discoverSettings.loaded) unawaited(_discoverSettings.load());
  }

  MoDiscoverSettings get _discoverSettings => MoDiscoverSettings.instance;

  void _onDiscoverSettings() {
    if (mounted) setState(() {});
  }

  bool _organizing = false;
  Timer? _organizingTimer;

  /// 第一次启动整理旧数据：超过 1 秒才在内容区提示，整理完换成内容。
  void _onOrganizing() {
    _organizingTimer?.cancel();
    if (MoMetaMigration.running.value) {
      _organizingTimer = Timer(const Duration(seconds: 1), () {
        if (mounted && MoMetaMigration.running.value) setState(() => _organizing = true);
      });
    } else if (_organizing) {
      setState(() => _organizing = false);
    }
  }

  /// 识别有了新结果（番名、海报）：重算首页。
  void _onNamesChanged() {
    _schedule(delay: _settleDelay);
  }

  /// 已经有内容时，库和识别接连变化（下完的任务一个个入库、扫描一个个文件夹）攒 300 毫秒再算一遍：首页算一遍要在界面
  /// 线程上花 90 毫秒左右，以前每变一次马上算，入库那几秒一直在重算。还没内容时马上算。
  Duration get _settleDelay => _loaded ? const Duration(milliseconds: 300) : Duration.zero;

  /// 摩多媒体库扫完一次：重算首页（只读数据库）。
  void _onLibraryScan() {
    final scanning = MoLibraryScanner.instance.isScanning;
    if (_libraryScanning && !scanning) {
      _schedule(delay: _settleDelay);
    }
    _libraryScanning = scanning;
    // 最上面那条扫描横幅跟着进度变。
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final history = context.read<WatchHistoryProvider>();
    if (!identical(history, _history)) {
      _history?.removeListener(_onHistoryChanged);
      _history = history..addListener(_onHistoryChanged);
      if (!history.isLoaded && !history.isLoading) {
        unawaited(history.loadHistory());
      }
    }
    ScanService? scan;
    try {
      scan = context.read<ScanService>();
    } catch (_) {
      scan = null;
    }
    if (!identical(scan, _scan)) {
      _scan?.removeListener(_onScanChanged);
      _scan = scan?..addListener(_onScanChanged);
      _wasScanning = scan?.isScanning ?? false;
    }
    // 第一次算不等 300 毫秒的防抖（不然首页晚出来 0.3 秒，窗口也跟着等）。
    if (!_loaded && _debounce == null) _schedule(rescanFolders: true, delay: Duration.zero);
    // 卡片第二行（「第 2 集 · 还剩 22 分钟」）是算数据时拼好的：换语言后重算一次。
    final locale = Localizations.maybeLocaleOf(context);
    if (_locale != null && locale != _locale && _loaded) {
      _schedule(delay: Duration.zero);
    }
    _locale = locale;
  }

  @override
  void didUpdateWidget(covariant MoHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _schedule(rescanFolders: true, delay: Duration.zero);
    }
  }

  @override
  void dispose() {
    MoLibraryScanner.instance.removeListener(_onLibraryScan);
    MoLibraryNames.instance.removeListener(_onNamesChanged);
    MoMetaMigration.running.removeListener(_onOrganizing);
    _discoverSettings.removeListener(_onDiscoverSettings);
    _organizingTimer?.cancel();
    _debounce?.cancel();
    _history?.removeListener(_onHistoryChanged);
    _scan?.removeListener(_onScanChanged);
    super.dispose();
  }

  /// 观看记录变了：防抖 300 毫秒；还没算过时（启动时观看记录刚读完）马上算。
  void _onHistoryChanged() {
    _schedule(delay: _settleDelay);
  }

  void _onScanChanged() {
    final scan = _scan;
    if (scan == null) return;
    final rootsChanged = !listEquals(scan.scannedFolders, _roots);
    final finished = _wasScanning && !scan.isScanning;
    _wasScanning = scan.isScanning;
    if (rootsChanged || finished) {
      _schedule(rescanFolders: true);
    }
  }

  bool _pendingRescan = false;

  void _schedule({
    bool rescanFolders = false,
    Duration delay = const Duration(milliseconds: 300),
  }) {
    _pendingRescan = _pendingRescan || rescanFolders;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      _debounce = null;
      // 正在算的那一遍还没完：不打断它（打断会丢掉已经读了的库），算完再补一遍（启动时几个监听接连
      // 触发，首页从头算了三四遍才出来）。
      if (_reloading) {
        _rerun = true;
        return;
      }
      unawaited(_runReload());
    });
  }

  bool _reloading = false;
  bool _rerun = false;

  Future<void> _runReload() async {
    _reloading = true;
    try {
      _rerun = false;
      final rescan = _pendingRescan;
      _pendingRescan = false;
      await _reload(rescanFolders: rescan);
    } finally {
      _reloading = false;
    }
    // 算的时候又变了：再算一遍；已经有内容了就攒一下（启动时首页出来以后不马上接着重算，窗口和第一下点击不用等它）。
    if (_rerun && mounted) {
      _rerun = false;
      _schedule(delay: _settleDelay);
    }
  }

  Future<void> _reload({required bool rescanFolders}) async {
    final generation = ++_generation;
    final historyProvider = _history;
    if (historyProvider == null) return;
    if (!historyProvider.isLoaded) {
      // 观看记录还在加载：加载完会通知，到时候再算（先保持骨架屏）。
      if (rescanFolders) _pendingRescan = true;
      return;
    }
    try {
      final roots = List<String>.from(_scan?.scannedFolders ?? const <String>[]);
      // 勾选了扫描目录：从摩多媒体库读（只读数据库）；一个没勾：照旧读本机文件夹。
      final libraryFolders = await MoHomeLibraryIndex.fromLibrary();
      if (!mounted || generation != _generation) return;
      if (libraryFolders != null) {
        _roots = roots;
        _folders = libraryFolders;
        _foldersLoaded = true;
        _foldersFromLibrary = true;
      } else if (rescanFolders ||
          !_foldersLoaded ||
          _foldersFromLibrary ||
          !listEquals(roots, _roots)) {
        final folders = await MoHomeLibraryIndex.scan(roots);
        if (!mounted || generation != _generation) return;
        _roots = roots;
        _folders = folders;
        _foldersLoaded = true;
        _foldersFromLibrary = false;
      }
      final history = List<WatchHistoryItem>.from(historyProvider.history);
      final siblings = await _prefetchSiblings(history);
      if (!mounted || generation != _generation) return;
      final names = MoLibraryNames.instance;
      MoStartupTrace.mark('home-build-start');
      final resume = [
        for (final e in moBuildResumeEntries(
          history,
          siblings: (path) =>
              siblings[moNormalizePathKey(moParentOf(path))] ?? const <String>[],
        ))
          // 识别出的番剧带上海报：没有抓帧（多半是「下一集」卡）时用。
          switch (names.of(e.filePath)) {
            final r? => e.withSeries(r.subjectId, names.posterOf(r.subjectId)),
            null => e,
          },
      ];
      final now = DateTime.now();
      final folders = moBuildFolderEntries(_folders, history, now: now);
      MoStartupTrace.mark('home-build-end');
      final hasRemote = _hasRemoteSources();
      MoStartupTrace.mark('home-data', once: true);
      if (MoStartupTrace.enabled) WidgetsBinding.instance.addPostFrameCallback((_) => MoStartupTrace.mark('home-ready', once: true));
      setState(() {
        _loaded = true;
        _data = MoHomeData(
          resume: resume,
          recent: folders.recent,
          unseen: folders.unseen,
          unseenFolderCount: folders.unseenCount,
          unseenSeries: folders.unseenSeries,
          libraryEmpty: _folders.isEmpty && !hasRemote,
        );
      });
    } catch (e, st) {
      debugPrint('[MoHome] 读取首页数据失败: $e\n$st');
      if (mounted && generation == _generation && !_loaded) {
        setState(() => _loaded = true);
      }
    }
  }

  /// 最近看完一集的那几部番：读它们所在文件夹，找「下一集」。媒体库里已经
  /// 读过的文件夹直接用，其余本机文件夹现读；WebDAV 列目录（有缓存，列失败就
  /// 不出下一集卡）；其他远程来源不找。
  Future<Map<String, List<String>>> _prefetchSiblings(
    List<WatchHistoryItem> history,
  ) async {
    final latest = <String, WatchHistoryItem>{};
    for (final item in history) {
      if (!moHistoryStarted(item)) continue;
      final key = moSeriesKey(item);
      final existing = latest[key];
      if (existing == null || item.lastWatchTime.isAfter(existing.lastWatchTime)) {
        latest[key] = item;
      }
    }
    final candidates = latest.values.where(moHistoryCompleted).toList()
      ..sort((a, b) => b.lastWatchTime.compareTo(a.lastWatchTime));
    final known = <String, List<String>>{
      for (final f in _folders) moNormalizePathKey(f.path): f.videos,
    };
    final result = <String, List<String>>{};
    for (final item in candidates.take(20)) {
      final parentKey = moNormalizePathKey(moParentOf(item.filePath));
      if (parentKey.isEmpty || result.containsKey(parentKey)) continue;
      result[parentKey] =
          known[parentKey] ?? await MoHomeLibraryIndex.siblingsOf(item.filePath);
    }
    return result;
  }

  bool _hasRemoteSources() {
    try {
      if (WebDAVService.instance.connections.isNotEmpty) return true;
    } catch (_) {}
    try {
      if (SMBService.instance.connections.isNotEmpty) return true;
    } catch (_) {}
    return false;
  }

  /// 点番名：去媒体库里这部番的详情页。外框外面（测试）退回去媒体库。
  void _openSeries(int subjectId) {
    final nav = MoNav.maybeOf(context);
    if (nav != null) {
      nav.go(MoRoute.library(subjectId: subjectId));
    } else {
      widget.onSelectPage(AppPageIds.mediaLibrary);
    }
  }

  Future<void> _play(MoResumeEntry entry) =>
      _playPath(entry.filePath, entry.historyItem);

  Future<void> _playPath(String filePath, WatchHistoryItem? history) async {
    // 点的正是开着的那个视频（离开播放层后它会出现在「继续观看」里）：
    // 直接回到播放层接着播，不重新加载。
    final videoState = context.read<VideoPlayerState>();
    final current = videoState.currentVideoPath;
    if (videoState.hasVideo &&
        current != null &&
        moNormalizePathKey(current) == moNormalizePathKey(filePath)) {
      widget.onSelectPage(AppPageIds.video);
      return;
    }
    try {
      if (history == null) {
        await moPlayVideoPath(filePath);
        return;
      }
      await PlaybackService().play(
        PlayableItem(
          videoPath: filePath,
          title: history.animeName,
          historyItem: history,
        ),
      );
    } catch (e) {
      debugPrint('[MoHome] 播放失败: $e');
      if (mounted) BlurSnackBar.show(context, '$e');
    }
  }

  Future<void> _addRemote() async {
    final result = await moShowAddSource(context);
    if (!mounted || result == null) return;
    _schedule(rescanFolders: true, delay: Duration.zero);
  }

  @override
  Widget build(BuildContext context) {
    final nav = MoNav.maybeOf(context);
    final route = nav?.current;
    final query = route is MoHomeRoute ? route.query : null;
    final scanner = MoLibraryScanner.instance;
    final empty = _loaded && _data.libraryEmpty && _data.resume.isEmpty;
    final parts = moHomeCatalogParts(
      settings: _discoverSettings,
      discover: MoDiscover.instance,
      posters: MoDiscoverPosters.instance,
      seriesIndex: MoSeriesIndex.instance,
      nav: nav,
      query: query,
      libraryEmpty: empty,
    );
    return MoHomeView(
      data: _data,
      loading: !_loaded,
      organizing: _organizing,
      onAddSource: () => unawaited(_addRemote()),
      onPlay: (entry) => unawaited(_play(entry)),
      onOpenSeries: _openSeries,
      scanningSource: empty && scanner.isForegroundScanning ? scanner.progress.sourceLabel : null,
      onGoLibrary: () => widget.onSelectPage(AppPageIds.mediaLibrary),
      search: parts.search,
      results: parts.results,
      daily: parts.daily,
      browse: parts.browse,
      offCard: parts.offCard,
      account: ListenableBuilder(
        listenable: MoBangumiAccount.instance,
        builder: (context, _) => MoHomeAccountButton(
          name: MoBangumiAccount.instance.user?.displayName,
          onTap: () => widget.onSelectPage(AppPageIds.account),
        ),
      ),
    );
  }
}
