import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_moves.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 联网识别的开关。默认开：没存过的按开算，存过的值照旧，不迁移；联网功能一般要用户先同意，
/// 识别破例，不再先问。
class MoRecognitionSettings extends ChangeNotifier {
  MoRecognitionSettings({Future<SharedPreferences> Function()? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  static final MoRecognitionSettings instance = MoRecognitionSettings();

  static const String enabledKey = 'moduo_bangumi_recognition';
  static const String promptKey = 'moduo_bangumi_prompt_answered';

  final Future<SharedPreferences> Function() _prefs;
  bool _enabled = false;
  bool _promptAnswered = false;
  bool _loaded = false;

  /// 默认开；读到设置之前当关着，不发请求。
  bool get enabled => _enabled;

  /// 动过开关（以前还有首次询问的「不用」「开启」）。现在不再问，只是照旧记着。
  bool get promptAnswered => _promptAnswered;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      final prefs = await _prefs();
      _enabled = prefs.getBool(enabledKey) ?? true;
      _promptAnswered = prefs.getBool(promptKey) ?? false;
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  /// 开关。关掉时已有的识别结果和缓存都留着。
  Future<void> setEnabled(bool value) async {
    _enabled = value;
    _promptAnswered = true;
    notifyListeners();
    final prefs = await _prefs();
    await prefs.setBool(enabledKey, value);
    await prefs.setBool(promptKey, true);
  }

  @visibleForTesting
  void debugSet({bool? enabled, bool? promptAnswered}) {
    if (enabled != null) _enabled = enabled;
    if (promptAnswered != null) _promptAnswered = promptAnswered;
    _loaded = true;
    notifyListeners();
  }
}

/// 认出来的名字，按播放路径查（显示名、选集面板、首页用）。只读内存，扫描或识别
/// 之后从数据库重读。
class MoLibraryNames extends ChangeNotifier {
  MoLibraryNames() {
    // 「显示成人向条目」开关、来源变了：海报要重画。
    MoNet.instance.adultView.addListener(notifyListeners);
  }

  static final MoLibraryNames instance = MoLibraryNames();

  Map<String, MoRecognizedFileRow> _byPath = const {};
  Map<int, String> _posters = const {};
  int _revision = 0;

  int get revision => _revision;

  /// 全部认出来的文件（媒体库的番剧列表用）。
  Iterable<MoRecognizedFileRow> get rows => _byPath.values;

  static String keyOf(String path) => path.trim().replaceAll(r'\', '/').toLowerCase();

  MoRecognizedFileRow? of(String? path) {
    if (path == null || path.isEmpty) return null;
    return _byPath[keyOf(path)];
  }

  /// 条目的海报文件（本机路径）；没有时 null。
  /// 成人向条目在「显示成人向条目」关着时没有海报。
  String? posterOf(int subjectId) => MoNet.instance.hidePoster(subjectId) ? null : _posters[subjectId];

  Future<void> reload(MoLibraryStore store) async {
    try {
      final rows = await store.recognizedFiles();
      _byPath = {for (final r in rows) keyOf(r.playablePath): r};
      _posters = await store.posterPaths();
    } catch (e) {
      debugPrint('[MoLibraryNames] 读识别结果失败: $e');
    }
    _revision++;
    notifyListeners();
  }

  /// 测试用。
  @visibleForTesting
  void debugSet(List<MoRecognizedFileRow> rows, {Map<int, String> posters = const {}}) {
    _byPath = {for (final r in rows) keyOf(r.playablePath): r};
    _posters = posters;
    _revision++;
    notifyListeners();
  }

  /// 装到 [MoMediaDisplayName] 上：识别出来的番名优先。
  void install() {
    MoMediaDisplayName.recognizedLookup = (path) {
      final r = of(path);
      if (r == null || r.seriesTitle.isEmpty) return null;
      return (work: r.seriesTitle, episodeTitle: r.episodeTitle, episodeNumber: r.episodeNumber);
    };
  }
}

/// 每组记下是哪种认法认的（服务端刮削）：来源加认番规则的版本。
/// - `bangumi:<版本>`：来源是 Bangumi 官方或自定义地址，在本机认；
/// - `moduo:<服务端的 matcher_version>`：摩多服务认的（`/v1/match`）；
/// - `moduo-local:<版本>`：来源是摩多服务，但它没有认番接口，在本机用它的通用接口认。
/// 以前的行没有记（null），算 `bangumi`。
String moMatcherTag({required bool moduo, String? serverVersion}) => !moduo
    ? 'bangumi:$moMatchVersion'
    : serverVersion != null
        ? 'moduo:$serverVersion'
        : 'moduo-local:$moMatchVersion';

/// 认法的大版本（`moduo:1.0.0+o.ab` → `1`）；以前没记的算 1。
String moMatcherMajor(String? tag) {
  if (tag == null) return '1';
  final v = tag.contains(':') ? tag.substring(tag.indexOf(':') + 1) : tag;
  return v.split('.').first;
}

/// 上次的结论这次还用不用（文件没变时）：
/// - 自动认出的：一直用，除非认番规则的大版本变了（换来源也不重认，免得番名自己变）；
/// - 待确认、认不出的：认法一样才用；换了来源、服务端的规则或改正表更新了，就重认；
/// - 以前没记认法的行算 Bangumi 认的。
/// 按片库里写着的号、或从备份导进来的结果认的（认法标签 `nfo:` / `folder:` / `import:`）。
bool moIsFolderHintTag(String? tag) =>
    tag != null && (tag.startsWith('nfo:') || tag.startsWith('folder:') || tag.startsWith('import:'));

/// 作品组的每个文件，把 [titles]（tvshow.nfo 里的标题、原标题）排在搜索词最前面。
MoRecGroup moGroupWithTitles(MoRecGroup group, List<String> titles) => MoRecGroup(
      groupDir: group.groupDir,
      files: [
        for (final f in group.files)
          MoRecFile(
            relPath: f.relPath,
            title: f.title,
            season: f.season,
            episode: f.episode,
            kind: f.kind,
            year: f.year,
            searchTitles: [...titles, ...f.searchTitles.where((t) => !titles.contains(t))],
          ),
      ],
    );

bool moKeepPrevious(MoRecState state, String? previousTag, String currentTag) {
  if (state == MoRecState.auto) return moMatcherMajor(previousTag) == moMatcherMajor(currentTag);
  final prev = previousTag ?? 'bangumi:$moMatchVersion';
  if (prev.startsWith('bangumi:') && currentTag.startsWith('bangumi:')) return true;
  return prev == currentTag;
}

/// 番剧识别的调度：联网识别打开时，扫描完成后对有变化的作品组识别；
/// 开关刚打开时对还没识别的全部识别一次。
///
/// - 同一时间只跑一个；
/// - 作品组里的文件没变、上次已经有结论（认出、待确认、认不出）的不再查；上次
///   没识别成（离线）的下次再试；
/// - 人工指定优先：整组指定了条目的按它对集，标成「不是番剧」的不识别；
/// - 认出来的条目下载海报（走缓存，失败一天之内不再试）。
class MoLibraryRecognition extends ChangeNotifier {
  MoLibraryRecognition({
    Future<MoLibraryStore> Function()? store,
    Future<MoBangumiRepository> Function(MoLibraryStore store)? repository,
    MoRecognitionSettings? settings,
    MoLibraryNames? names,
    Future<Directory> Function()? posterDir,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timer,
    Future<int> Function(String from, String to)? moveWatchHistory,
    Future<SharedPreferences> Function()? prefs,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _repositoryOf = repository,
        settings = settings ?? MoRecognitionSettings.instance,
        names = names ?? MoLibraryNames.instance,
        _posterDirOf = posterDir,
        _clock = clock ?? DateTime.now,
        _timer = timer ?? Timer.new,
        _moveWatchHistory = moveWatchHistory ?? WatchHistoryDatabase.instance.movePath,
        _prefs = prefs ?? SharedPreferences.getInstance;

  static final MoLibraryRecognition instance = MoLibraryRecognition();

  /// 扫描触发的识别：最后一次扫描完以后等多久再认（攒成一批发）。下完任务入库的那一组不等。
  static const Duration batchDelay = Duration(seconds: 30);

  /// 摩多服务的番剧库数据版本（`/v1/meta` 的 `data_version`）变了时，认不出、待确认的组最多多久重认一次。
  static const Duration dataVersionRetryEvery = Duration(days: 1);

  /// 来源是 Bangumi 官方（没有数据版本）时，认不出、待确认的组多久重认一次。
  static const Duration bangumiRetryEvery = Duration(days: 7);

  /// 启动后多久、之后每隔多久做一次「数据版本变没变」的例行识别（只在联网识别开着时）。
  static const Duration dailyFirst = Duration(minutes: 1);
  static const Duration dailyEvery = Duration(days: 1);

  static const String dataVersionKey = 'moduo_data_version';
  static const String retryAtKey = 'moduo_unmatched_retry_at';
  static const String metaAtKey = 'moduo_meta_checked_at';

  /// 摩多服务的元信息平时多久问一次（有组要交给服务端认时照问）。
  static const Duration metaEvery = Duration(days: 1);

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<MoBangumiRepository> Function(MoLibraryStore store)? _repositoryOf;
  final MoRecognitionSettings settings;
  final MoLibraryNames names;
  final Future<Directory> Function()? _posterDirOf;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timer;
  final Future<int> Function(String from, String to) _moveWatchHistory;
  final Future<SharedPreferences> Function() _prefs;
  Timer? _afterScanTimer;
  Timer? _dailyTimer;

  MoBangumiRepository? _repository;
  Future<void>? _running;
  int _done = 0;
  int _total = 0;
  MoRecognitionCounts _counts = const MoRecognitionCounts();
  String? _lastError;
  bool _attached = false;
  bool _scannerWasScanning = false;

  bool get isRunning => _running != null;

  /// 扫描完了，正等着开始识别。
  bool get isScheduled => _afterScanTimer != null;
  int get done => _done;
  int get total => _total;
  MoRecognitionCounts get counts => _counts;
  String? get lastError => _lastError;

  /// [lastError] 是不是「连不上 Bangumi」那一类。
  bool get lastErrorConnectivity => _lastError != null && _lastErrorConnectivity;
  bool _lastErrorConnectivity = false;

  /// 外框启动时调：读开关、读识别结果，扫描完成后自动识别，开关打开时识别一次。
  Future<void> attach({MoLibraryScanner? scanner}) async {
    if (_attached) return;
    _attached = true;
    names.install();
    await settings.load();
    final s = scanner ?? MoLibraryScanner.instance;
    s.addListener(() {
      final scanning = s.isScanning;
      if (_scannerWasScanning && !scanning) scheduleAfterScan();
      _scannerWasScanning = scanning;
    });
    // 例行识别：看摩多服务的数据版本变没变（来源是 Bangumi 官方时看到没到 7 天），顺手认有变化的组。只在联网识别
    // 开着时排（关着时一个请求都不发）。
    if (settings.enabled) _armDaily(dailyFirst);
    var wasEnabled = settings.enabled;
    settings.addListener(() {
      if (settings.enabled && !wasEnabled) {
        unawaited(run());
        if (_dailyTimer == null) _armDaily(dailyEvery);
      }
      wasEnabled = settings.enabled;
    });
    // 换了番剧资料来源（比如从 Bangumi 官方换成摩多服务）：新的、待确认、认不出的组用新来源再认一次；
    // 自动认出的和人工指定的不动（moKeepPrevious）。
    var wasModuo = MoNet.instance.bangumiEndpoint.moduo;
    MoNet.instance.addListener(() {
      final nowModuo = MoNet.instance.bangumiEndpoint.moduo;
      if (nowModuo != wasModuo && settings.enabled) unawaited(run());
      wasModuo = nowModuo;
    });
    try {
      final store = await _storeOf();
      await names.reload(store);
      _counts = await store.recognitionCounts();
      notifyListeners();
      // 以前识别的单集条目（剧场版）补上集：启动时就补，不等下一次扫描。排在番名后面，
      // 只读本机存着的资料、一个请求都不发；补到了再读一次番名。
      try {
        if (await _fillSingleEpisodes(store, await _repo(store), localOnly: true)) await names.reload(store);
      } catch (e) {
        debugPrint('[MoRecognition] 单集条目补集号跳过: ${e.runtimeType}');
      }
    } catch (e) {
      debugPrint('[MoRecognition] 读识别结果失败: $e');
    }
  }

  /// 扫描完了：等 [batchDelay] 没有新的扫描再认（攒成一批）。改名、搬家的迁移不联网，联网识别关着也做。
  void scheduleAfterScan() {
    _afterScanTimer?.cancel();
    _afterScanTimer = _timer(batchDelay, () {
      _afterScanTimer = null;
      unawaited(_afterScan());
    });
  }

  Future<void> _afterScan() async {
    if (settings.enabled) {
      await run();
      return;
    }
    try {
      final store = await _storeOf();
      if (await _migrate(store)) {
        await names.reload(store);
        _counts = await store.recognitionCounts();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[MoRecognition] 迁移改名搬家的文件失败: ${e.runtimeType}');
    }
  }

  void _armDaily(Duration after) {
    _dailyTimer?.cancel();
    _dailyTimer = _timer(after, () {
      _dailyTimer = null;
      if (!settings.enabled) return;
      _armDaily(dailyEvery);
      unawaited(run());
    });
  }

  /// 改名、搬家的文件跟上（[MoLibraryMoves.migrateMoved]），观看进度挪到新路径。迁了东西返回 true。
  Future<bool> _migrate(MoLibraryStore store) async {
    try {
      final r = await store.migrateMoved(now: _clock());
      for (final (from, to) in r.playablePaths) {
        try {
          await _moveWatchHistory(from, to);
        } catch (e) {
          debugPrint('[MoRecognition] 观看进度没挪成: ${e.runtimeType}');
        }
      }
      return r.files > 0;
    } catch (e) {
      debugPrint('[MoRecognition] 迁移改名搬家的文件失败: ${e.runtimeType}');
      return false;
    }
  }

  @override
  void dispose() {
    _afterScanTimer?.cancel();
    _dailyTimer?.cancel();
    super.dispose();
  }

  /// 测试收尾用：停掉排着的识别（单例不能 dispose，下一条测试还要用）。
  @visibleForTesting
  void debugCancelTimers() {
    _afterScanTimer?.cancel();
    _afterScanTimer = null;
    _dailyTimer?.cancel();
    _dailyTimer = null;
  }

  /// 人工改正（`MoLibraryCorrection`）也用同一个客户端和缓存。
  Future<MoBangumiRepository> repositoryFor(MoLibraryStore store) => _repo(store);

  Future<MoBangumiRepository> _repo(MoLibraryStore store) async {
    final existing = _repository;
    if (existing != null) return existing;
    final factory = _repositoryOf;
    if (factory != null) return _repository = await factory(store);
    var version = '0';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    // 走摩多自己的联网出口（代理）和番剧资料来源（官方或自定义地址）。
    final client = MoBangumiClient(
      httpClient: MoNet.instance.client(),
      version: version,
      enabled: () => settings.enabled,
      // 找番用同一个客户端：同一条串行队列和冷却，开关各管各的。
      discoverEnabled: () => MoDiscoverSettings.instance.enabled,
      endpoint: () => MoNet.instance.bangumiEndpoint,
      settingsRevision: () => MoNet.instance.revision,
      // 摩多服务：记住连上的地址，地址表一天取一次、验过签才换。
      onModuoGood: (base) => unawaited(MoNet.instance.moduo.markGood(base)),
      onModuoAllFailed: () => MoNet.instance.moduo.markAllFailed(),
      onAdult: (ids) => unawaited(MoNet.instance.moduo.noteAdult(ids)),
      moduoMetaDue: () => MoNet.instance.moduo.metaDue,
      onModuoMeta: (endpoints) => MoNet.instance.moduo.offer(endpoints),
    );
    // 条目和剧集存进番剧资料库；搜索、关联、找番的列表还在旧缓存里按时间过期。
    return _repository = MoBangumiRepository(client, MoDbBangumiCache(store.database), meta: store.meta);
  }

  /// 识别有变化的作品组。联网识别关着时什么都不做（不发请求）。
  Future<void> run() {
    final running = _running;
    if (running != null) return running;
    if (!settings.enabled) return Future<void>.value();
    MoStartupTrace.mark('bg recognize-start');
    final future = _run().whenComplete(() {
      MoStartupTrace.mark('bg recognize-end');
      _running = null;
      notifyListeners();
    });
    _running = future;
    notifyListeners();
    return future;
  }

  /// 只重新处理一个作品组（人工改正之后）。联网识别关着时也能用：数据从缓存里取，
  /// 缓存里没有的这次处理不了（留到联网后）；标成「不是番剧」不需要任何数据。
  ///
  /// [force] 为 false 时（下完任务入库、文件管理里列到了变化）照平常的规矩：文件没变的不动，已认出的组多了
  /// 文件在本机对集；为 true 时（人工改正、「重新识别该文件夹内容」）整组重来。
  Future<void> reprocessGroup(MoSourceRef source, String groupDir, {bool force = true}) async {
    if (!source.kind.ownedHere) return;
    final running = _running;
    if (running != null) await running;
    final future = _run(only: '${source.key}|$groupDir', force: force).whenComplete(() {
      _running = null;
      notifyListeners();
    });
    _running = future;
    notifyListeners();
    await future;
  }

  Future<void> _run({String? only, bool force = true}) async {
    final store = await _storeOf();
    await store.reparseStale();
    // 改名、搬家的文件先跟上（不联网）：迁过来的识别结果、结论下面就不用再认。
    await _migrate(store);
    final repository = await _repo(store);
    final recognizer = MoRecognizer(repository);
    _lastError = null;
    // 照平常的规矩（文件没变的不动）：扫描后、例行识别、下完入库；人工改正那种整组重来的不算。
    final routine = only == null || !force;
    // 来源是摩多服务时由服务端认（服务端刮削）；元信息（认番规则的版本、番剧库的数据版本）只在一天没问过、或者这一遍
    // 有组要交给服务端认时才问（什么都不用认时一个请求都不发），平时用上次记下的。没有认番接口的旧服务
    // 照旧在本机认。
    final moduo = repository.client.isModuo;
    _metaDataVersion = null;
    final askMeta = moduo && (settings.enabled || only != null);
    var metaFetched = askMeta && (only != null || await _metaDue());
    var serverVersion = askMeta ? await _serverMatchVersion(repository.client, fetch: metaFetched) : null;
    final currentTag = moMatcherTag(moduo: moduo, serverVersion: serverVersion);
    // 番剧库的数据版本变了（摩多服务，一天最多一次）、或者到了 7 天（Bangumi 官方）：认不出、待确认的组再认一次。
    final retryUnmatched = only == null && settings.enabled && await _unmatchedRetryDue(moduo: moduo);
    // 只认还在的文件；组里的文件都「找不到了」的组结论留着（不删、不认），文件回来就接上。签名把找不到了的
    // 也算进去：文件暂时不见、又回来都不重认。人工指定跟着改名、搬家走时只看还在的组。
    final groups = await store.recognitionGroups();
    final withMissing = await store.recognitionGroups(includeMissing: true);
    final stored = await store.storedGroups();
    final liveKeys = {for (final g in groups) '${g.source.key}|${g.group.groupDir}'};
    final allFiles = {
      for (final g in withMissing) '${g.source.key}|${g.group.groupDir}': [for (final f in g.group.files) f.relPath],
    };
    await store.pruneGroups(allFiles.keys.toSet());
    final overridesBySource = <String, List<MoOverride>>{};
    for (final g in groups) {
      overridesBySource[g.source.key] ??= await store.overrides(g.source);
    }
    final todo = <MoRecognitionTask>[];
    for (final g in groups) {
      final key = '${g.source.key}|${g.group.groupDir}';
      // 按文件夹点名时（下完入库、文件管理里的刷新、重新识别），这个文件夹拆开的几组都算。
      if (only != null && key != only && '${g.source.key}|${moGroupDirOf(g.group.groupDir)}' != only) continue;
      final sig = moGroupFilesSignature(allFiles[key] ?? g.group.files.map((f) => f.relPath));
      final overrides = overridesBySource[g.source.key]!;
      var override = overrides
          .where((o) => o.scope == 'group' && o.relPath == g.group.groupDir)
          .firstOrNull;
      var forcePending = false;
      MoOverride? hint;
      if (override == null) {
        // 文件夹改名或移动了：按文件名找回原来的人工指定（找不到对应文件夹的那些）。
        final follow = moFollowOverride(
          g.group,
          [
            for (final o in overrides)
              if (o.scope == 'group' && !liveKeys.contains('${g.source.key}|${o.relPath}')) o,
          ],
        );
        if (follow.override != null) {
          await store.moveOverride(g.source, follow.override!.relPath, g.group.groupDir);
          override = MoOverride(
            relPath: g.group.groupDir,
            scope: 'group',
            subjectId: follow.override!.subjectId,
            ignored: follow.override!.ignored,
            episodeOffset: follow.override!.episodeOffset,
            episodeMode: follow.override!.episodeMode,
            subjectTitle: follow.override!.subjectTitle,
            fileNames: follow.override!.fileNames,
          );
        }
        forcePending = follow.partial;
        hint = follow.hint;
      }
      // 片库里写着的条目号（tvshow.nfo、文件夹名里的 [bangumi-123]）：排在人工改正后面、自动识别前面（片库记录
      // 第一步「读」）。只有 TMDB 号的 NFO 给标题，排在搜索词最前面。
      final external = override == null ? await store.folderHint(g.source, g.group.groupDir) : null;
      final extId = external?.bangumiId;
      final group = extId == null && external != null && external.titles.isNotEmpty
          ? moGroupWithTitles(g.group, external.titles)
          : g.group;
      final previous = stored[key];
      final retry = retryUnmatched &&
          override == null &&
          previous != null &&
          (previous.state == MoRecState.pending || previous.state == MoRecState.unmatched);
      final settled = routine &&
          !retry &&
          override == null &&
          !forcePending &&
          previous != null &&
          previous.state != MoRecState.error &&
          previous.filesSig == sig &&
          (extId != null
              // 按片库里的号认过、号没变：不动
              ? previous.subjectId == extId && previous.matcher == external!.matcher
              // 原来按片库里的号认的、现在没有了（NFO 删了、文件夹改名了）：重认
              : !moIsFolderHintTag(previous.matcher) && moKeepPrevious(previous.state, previous.matcher, currentTag));
      // 有人工指定的组：只要文件没变、上次已经按它处理过就不再动。
      final settledManual = routine &&
          override != null &&
          previous != null &&
          previous.filesSig == sig &&
          (override.ignored
              ? previous.state == MoRecState.ignored
              : previous.state == MoRecState.manual && previous.subjectId == override.subjectId);
      if (settled || settledManual) continue;
      // 已认出（自动、人工指定）的组多了文件、作品名没变：用本机存的章节对集，不联网。
      final keepSubject = previous != null &&
          previous.subjectId != null &&
          (override == null
              ? previous.state == MoRecState.auto &&
                  (extId != null
                      ? previous.subjectId == extId && previous.matcher == external!.matcher
                      : !moIsFolderHintTag(previous.matcher) && moKeepPrevious(previous.state, previous.matcher, currentTag))
              : !override.ignored && previous.state == MoRecState.manual && previous.subjectId == override.subjectId);
      if (routine && !forcePending && keepSubject &&
          await _appendLocally(store, repository, g.source, g.group, previous.subjectId!, override, sig)) {
        continue;
      }
      todo.add(MoRecognitionTask(g.source, group, sig, override,
          forcePending: forcePending, hint: hint, external: extId == null ? null : external));
    }
    _done = 0;
    _total = todo.length;
    notifyListeners();
    // 要自动认的组先一次批量问服务端（一批 20 组）。
    // 有要交给服务端认的组、这一遍还没问过元信息：现在问（服务有没有认番接口、规则的版本）。
    if (askMeta && !metaFetched && todo.any((t) => t.external == null && (t.override == null || (!t.override!.ignored && t.override!.subjectId == null)))) {
      metaFetched = true;
      serverVersion = await _serverMatchVersion(repository.client, fetch: true);
    }
    final served = serverVersion == null || (!settings.enabled && only == null)
        ? const <MoRecognitionTask, MoRecResult>{}
        : await _matchOnServer(repository.client, [
            for (final t in todo)
              if (t.external == null && (t.override == null || (!t.override!.ignored && t.override!.subjectId == null))) t,
          ]);
    for (final t in todo) {
      MoRecResult result;
      MoRecState? state;
      String? matcher;
      final o = t.override;
      if (o != null && o.ignored) {
        result = const MoRecResult(state: MoRecState.ignored);
        state = MoRecState.ignored;
      } else if (o != null && o.subjectId != null) {
        result = await _manual(repository, recognizer, o, t.group);
        state = result.state == MoRecState.error ? MoRecState.error : MoRecState.manual;
      } else if (!settings.enabled && only == null) {
        // 联网识别关着：片库里的号也只存着（扫描时已经记下），等打开才生效
        continue;
      } else if (t.external != null) {
        // 片库里写着的号：照「指定条目」那条路对集，状态算自动认出（不是用户改的），认法记 nfo / folder
        final ext = t.external!;
        result = await _manual(repository, recognizer,
            MoOverride(relPath: t.group.groupDir, scope: 'group', subjectId: ext.bangumiId), t.group);
        state = result.state == MoRecState.error ? MoRecState.error : MoRecState.auto;
        matcher = ext.matcher;
      } else {
        final fromServer = served[t];
        result = fromServer ?? await recognizer.recognize(t.group);
        matcher = fromServer != null ? currentTag : moMatcherTag(moduo: moduo);
        final hinted = t.hint;
        if (t.forcePending && result.state != MoRecState.error) {
          // 文件夹像是从一个人工改过的文件夹挪过来的，但对不全：不自动认定，放进待确认，
          // 原先手动指定的那部排在候选第一个。
          result = MoRecResult(
            state: MoRecState.pending,
            score: result.score,
            candidates: [
              if (hinted?.subjectId != null)
                MoRecCandidate(
                  subject: MoBgmSubject(id: hinted!.subjectId!, name: hinted.subjectTitle ?? ''),
                  score: 1,
                  detail: '原先手动指定的',
                ),
              ...result.candidates.where((c) => c.subject.id != hinted?.subjectId),
            ],
            queries: result.queries,
          );
        }
      }
      await store.writeRecognition(
        source: t.source,
        group: t.group,
        result: result,
        filesSig: t.signature,
        state: state,
        now: _clock(),
        matcher: matcher,
      );
      // 单个文件的人工指定（文件夹看法里「指定」，6d）：写在组的结果之后，盖掉那几个文件。
      for (final o in overridesBySource[t.source.key] ?? const <MoOverride>[]) {
        if (o.scope != 'file') continue;
        final file = t.group.files.where((f) => f.relPath == o.relPath).firstOrNull;
        if (file == null) continue;
        if (o.ignored) {
          await store.writeFileMatch(t.source, o.relPath);
          continue;
        }
        if (o.subjectId == null) continue;
        final r = await _manual(
            repository,
            recognizer,
            MoOverride(
                relPath: t.group.groupDir,
                scope: 'group',
                subjectId: o.subjectId,
                subjectTitle: o.subjectTitle,
                episodeOffset: o.episodeOffset,
                episodeMode: o.episodeMode),
            MoRecGroup(groupDir: t.group.groupDir, files: [file]));
        if (r.state == MoRecState.error) continue;
        final m = r.files[o.relPath];
        await store.writeFileMatch(
          t.source,
          o.relPath,
          subjectId: o.subjectId,
          subjectTitle: m?.subjectTitle ?? r.subject?.displayName ?? o.subjectTitle,
          episodeId: m?.episodeId,
          episodeNumber: m?.episodeNumber,
          episodeSort: m?.episodeSort,
          episodeTitle: m?.episodeTitle,
        );
      }
      _done++;
      notifyListeners();
      if (result.state == MoRecState.error) {
        // 离线、冷却中、开关被关掉：剩下的下次再说，不接着撞。
        _lastError = result.error;
        _lastErrorConnectivity = result.connectivity;
        if (only == null) break;
      }
    }
    await _retryWaiting(store, repository, refresh: settings.enabled);
    await _fillSingleEpisodes(store, repository);
    await _downloadPosters(store, repository);
    await names.reload(store);
    _counts = await store.recognitionCounts();
    notifyListeners();
  }

  /// 已认出的组多了文件：新文件的作品名（和季）都是组里已有的那几个，就用本机存的条目、章节、续集对集，一个请求
  /// 都不发；章节里没有的集只记番名、标成「等章节」（[_retryWaiting] 以后再对），不对到别的集。只是少了文件时只换
  /// 签名。作品名对不上、本机没有这个条目时返回 false，照平常整组重认。
  Future<bool> _appendLocally(MoLibraryStore store, MoBangumiRepository repository, MoSourceRef source, MoRecGroup group,
      int subjectId, MoOverride? override, String sig) async {
    final matches = await store.fileMatches(source, group.files.map((f) => f.relPath));
    final fresh = [for (final f in group.files) if (matches[f.relPath]?.subjectId == null) f];
    final known = [for (final f in group.files) if (matches[f.relPath]?.subjectId != null) f];
    if (known.isEmpty) return false;
    if (fresh.isEmpty) {
      await store.writeAppended(source: source, groupDir: group.groupDir, filesSig: sig, matches: const {}, now: _clock());
      return true;
    }
    String norm(String? t) => (t ?? '').trim().toLowerCase();
    final titles = {for (final f in known) norm(f.title)};
    final seasons = {for (final f in known) f.season};
    if (fresh.any((f) => !titles.contains(norm(f.title)) || !seasons.contains(f.season))) return false;
    final subject = await repository.localSubject(subjectId);
    if (subject == null) return false;
    final mapped = await _mapLocally(repository, subject, fresh, override: override, known: known, matches: matches);
    await store.writeAppended(
      source: source,
      groupDir: group.groupDir,
      filesSig: sig,
      matches: {for (final f in fresh) f.relPath: mapped[f.relPath]},
      waiting: {for (final f in fresh) if (_waitsForEpisode(f, mapped[f.relPath])) f.relPath},
      now: _clock(),
    );
    return true;
  }

  /// 正片或特别篇、解析出了集号，却没对上章节：等章节更新。
  static bool _waitsForEpisode(MoRecFile f, MoRecFileMatch? m) =>
      m?.episodeId == null && f.episode != null && (f.isMain || f.isSpecial);

  /// 在本机对集：人工指定的照它的偏移和对法；自动认出的照组里已有文件的对法（按条目内集数对的接着按它，按连续集数
  /// 对的接着按它，看不出来的照平常的规矩）。
  Future<Map<String, MoRecFileMatch>> _mapLocally(
    MoBangumiRepository repository,
    MoBgmSubject subject,
    List<MoRecFile> files, {
    MoOverride? override,
    List<MoRecFile> known = const [],
    Map<String, ({int? subjectId, int? episodeId, double? episodeNumber, double? episodeSort})> matches = const {},
  }) {
    var mode = MoEpisodeMode.auto;
    if (override != null) {
      mode = override.episodeMode;
    } else {
      var byEp = 0, bySort = 0;
      for (final f in known) {
        final m = matches[f.relPath];
        if (f.episode == null || m?.episodeId == null) continue;
        if (m!.episodeNumber == f.episode && m.episodeSort != f.episode) byEp++;
        if (m.episodeSort == f.episode && m.episodeNumber != f.episode) bySort++;
      }
      if (byEp > 0 && bySort == 0) mode = MoEpisodeMode.ep;
      if (bySort > 0 && byEp == 0) mode = MoEpisodeMode.sort;
    }
    return MoMatcher(_LocalCatalog(repository)).mapEpisodes(subject, files, offset: override?.episodeOffset ?? 0, mode: mode);
  }

  /// 标着「等章节」的文件再对一次：先照原来的规矩更新那部番的章节（在播的一天一次，[MoBangumiRepository.episodes]
  /// 自己看缓存新不新鲜；联网识别关着时不取），再在本机对。对上了清掉标记，还没有的接着等。
  Future<void> _retryWaiting(MoLibraryStore store, MoBangumiRepository repository, {required bool refresh}) async {
    final List<({MoSourceRef source, String groupDir, int subjectId, MoRecFile file})> waiting;
    try {
      waiting = await store.waitingFiles();
    } catch (_) {
      return;
    }
    if (waiting.isEmpty) return;
    final allGroups = await store.recognitionGroups();
    final stored = await store.storedGroups();
    // 文件 → 它所在的作品组（混着几部番的文件夹拆开了，不能只看文件夹）。
    final groupOf = {
      for (final g in allGroups)
        for (final f in g.group.files) '${g.source.key}|${f.relPath}': g.group.groupDir,
    };
    final byGroup = <String, List<({MoSourceRef source, String groupDir, int subjectId, MoRecFile file})>>{};
    for (final w in waiting) {
      final dir = groupOf['${w.source.key}|${w.file.relPath}'] ?? w.groupDir;
      byGroup.putIfAbsent('${w.source.key}|$dir|${w.subjectId}', () => []).add((source: w.source, groupDir: dir, subjectId: w.subjectId, file: w.file));
    }
    final refreshed = <int>{};
    for (final list in byGroup.values) {
      final first = list.first;
      try {
        if (refresh && refreshed.add(first.subjectId)) {
          try {
            await repository.episodes(first.subjectId);
          } catch (_) {}
        }
        final subject = await repository.localSubject(first.subjectId);
        if (subject == null) continue;
        final override = (await store.overrides(first.source))
            .where((o) => o.scope == 'group' && o.relPath == first.groupDir && o.subjectId == first.subjectId)
            .firstOrNull;
        final files = [for (final w in list) w.file];
        final groupRels = allGroups
            .where((g) => g.source == first.source && g.group.groupDir == first.groupDir)
            .expand((g) => g.group.files)
            .toList();
        final matches = await store.fileMatches(first.source, groupRels.map((f) => f.relPath));
        final known = [for (final f in groupRels) if (matches[f.relPath]?.episodeId != null) f];
        final mapped = await _mapLocally(repository, subject, files, override: override, known: known, matches: matches);
        final done = {for (final f in files) if (!_waitsForEpisode(f, mapped[f.relPath])) f.relPath: mapped[f.relPath]};
        if (done.isEmpty) continue;
        final sig = stored['${first.source.key}|${first.groupDir}']?.filesSig;
        if (sig == null) continue;
        await store.writeAppended(source: first.source, groupDir: first.groupDir, filesSig: sig, matches: done, now: _clock());
      } catch (e) {
        debugPrint('[MoRecognition] 等章节的文件再对一次失败: ${e.runtimeType}');
      }
    }
  }

  /// 离上次问元信息超过 [metaEvery]（或者从没问过）。
  Future<bool> _metaDue() async {
    try {
      final at = (await _prefs()).getInt(metaAtKey);
      return at == null || _clock().millisecondsSinceEpoch - at >= metaEvery.inMilliseconds;
    } catch (_) {
      return true;
    }
  }

  /// 数据版本变没变、到没到 7 天（[retryUnmatched]）。只读写本机记录，不发请求。
  Future<bool> _unmatchedRetryDue({required bool moduo}) async {
    SharedPreferences prefs;
    try {
      prefs = await _prefs();
    } catch (_) {
      return false;
    }
    final now = _clock().millisecondsSinceEpoch;
    final lastAt = prefs.getInt(retryAtKey);
    if (moduo) {
      final version = _metaDataVersion;
      if (version == null) return false;
      final known = prefs.getString(dataVersionKey);
      if (known == null) {
        await prefs.setString(dataVersionKey, version);
        return false;
      }
      if (known == version) return false;
      if (lastAt != null && now - lastAt < dataVersionRetryEvery.inMilliseconds) return false;
      await prefs.setString(dataVersionKey, version);
      await prefs.setInt(retryAtKey, now);
      return true;
    }
    if (lastAt == null) {
      await prefs.setInt(retryAtKey, now);
      return false;
    }
    if (now - lastAt < bangumiRetryEvery.inMilliseconds) return false;
    await prefs.setInt(retryAtKey, now);
    return true;
  }

  /// 上一次 `/v1/meta` 回来的 `data_version`（这一遍识别里取的；没取到时 null）。
  String? _metaDataVersion;

  Future<MoRecResult> _manual(
      MoBangumiRepository repository, MoRecognizer recognizer, MoOverride o, MoRecGroup group) async {
    try {
      final subject = await repository.subject(o.subjectId!);
      if (subject == null) {
        return const MoRecResult(state: MoRecState.error, error: '指定的条目不存在');
      }
      final files = await recognizer.mapEpisodes(subject, group.files,
          offset: o.episodeOffset, mode: o.episodeMode);
      return MoRecResult(state: MoRecState.manual, subject: subject, score: 1, files: files);
    } on MoBangumiDisabled {
      return const MoRecResult(state: MoRecState.error, error: '识别未开启');
    } on MoBangumiUnavailable catch (e) {
      return MoRecResult(state: MoRecState.error, error: e.moduo ? '连不上摩多服务（${e.reason}）' : '暂时连不上 Bangumi（${e.reason}）', connectivity: e.connectivity);
    } on MoBangumiHttpError catch (e) {
      return MoRecResult(state: MoRecState.error, error: 'Bangumi 返回 ${e.status}');
    }
  }

  /// 摩多服务认番规则的版本（`/v1/meta` 的 `matcher_version`）；服务没有认番接口时 null。问不到时用上次记下的。
  Future<String?> _serverMatchVersion(MoBangumiClient client, {bool fetch = true}) async {
    const key = 'moduo_match_version';
    SharedPreferences? prefs;
    try {
      prefs = await _prefs();
    } catch (_) {}
    if (!fetch) return prefs?.getString(key);
    try {
      await prefs?.setInt(metaAtKey, _clock().millisecondsSinceEpoch);
      final m = await client.meta();
      if (m is Map) {
        // 同一个回复里顺手记下番剧库的数据版本（变了就重认认不出的组）。
        final dv = m['data_version'];
        _metaDataVersion = dv == null ? null : '$dv';
        final v = m['matcher_version'];
        final version = v is String && v.isNotEmpty ? v : null;
        if (version == null) {
          await prefs?.remove(key);
        } else {
          await prefs?.setString(key, version);
        }
        return version;
      }
    } catch (e) {
      debugPrint('[MoRecognition] 摩多服务的元信息没取到: ${e.runtimeType}');
    }
    return prefs?.getString(key);
  }

  /// 一批组交给摩多服务认（`/v1/match/batch`）。只发解析出的作品名、季、年份、类型、集号；自动认出时拿回来的
  /// 续集链在本机对集。服务没有认番接口（404）时返回空的，调用方在本机认；连不上、冷却中、开关关着时这些组都记成
  /// 「这次没识别成」。
  Future<Map<MoRecognitionTask, MoRecResult>> _matchOnServer(MoBangumiClient client, List<MoRecognitionTask> tasks) async {
    final out = <MoRecognitionTask, MoRecResult>{};
    final send = <(MoRecognitionTask, MoMatchQuery)>[];
    for (final t in tasks) {
      final q = MoMatchQuery.ofGroup(t.group);
      // 像路径、像文件名的作品名不发（和搜索词同一个检查）。
      final titles = [for (final s in q.titles) if (MoBangumiEgress.rejectReason(s) == null) s.trim()];
      if (titles.isEmpty) {
        out[t] = const MoRecResult(state: MoRecState.unmatched, error: '没有可用于搜索的作品名', reason: MoMatchReason.none);
        continue;
      }
      send.add((t, MoMatchQuery(titles: titles, season: q.season, year: q.year, episodes: q.episodes, movieLike: q.movieLike)));
    }
    for (var i = 0; i < send.length; i += MoBangumiEgress.maxMatchGroups) {
      final chunk = send.sublist(i, math.min(i + MoBangumiEgress.maxMatchGroups, send.length));
      try {
        final r = await client.match([for (final (_, q) in chunk) q.toJson()]);
        for (final (j, (t, q)) in chunk.indexed) {
          out[t] = await _fromServer(r.results[j], q, t.group);
        }
      } catch (e) {
        if (e is MoBangumiHttpError && e.status == 404) {
          // 旧的服务端：没有认番接口，在本机认（剩下的都是）。
          return {for (final x in out.entries) if (x.value.state == MoRecState.unmatched && x.value.error != null) x.key: x.value};
        }
        if (moRecErrorOf(e) == null) debugPrint('[MoLibraryRecognition] 摩多服务认番出错 ${e.runtimeType}: $e');
        // 界面上只写「摩多服务认番出错」（类名和原话只进日志，界面上写中文）
        final err = moRecErrorOf(e) ?? const MoRecResult(state: MoRecState.error, error: '摩多服务认番出错');
        for (final (t, _) in send.sublist(i)) {
          out[t] = err;
        }
        break;
      }
    }
    return out;
  }

  /// 服务端回来的一组 → 识别结果；自动认出时用回来的续集链对集（和本机认的对法一样）。
  Future<MoRecResult> _fromServer(Map<String, Object?> r, MoMatchQuery q, MoRecGroup group) async {
    final state = MoRecState.values.firstWhere((s) => s.name == r['state'], orElse: () => MoRecState.unmatched);
    final candidates = [
      for (final c in (r['candidates'] as List? ?? const []))
        if (c is Map && c['subject'] is Map) MoRecCandidate.fromMatchJson(c),
    ];
    final queries = q.queries().take(MoMatcher.maxQueries).toList();
    final score = (r['score'] as num?)?.toDouble() ?? 0;
    final reason = r['reason'] as String?;
    if (state != MoRecState.auto || r['chain'] is! Map) {
      return MoRecResult(state: state == MoRecState.auto ? MoRecState.pending : state, score: score, candidates: candidates.take(3).toList(), queries: queries, reason: reason);
    }
    final chain = MoMatchChain.fromJson(r['chain'] as Map);
    // 链存一份到本机：以后这部多一集时在本机对集，不用再问服务端。
    try {
      await (await _repo(await _storeOf())).rememberChain(chain);
    } catch (e) {
      debugPrint('[MoRecognition] 续集链没存下: ${e.runtimeType}');
    }
    final id = (r['subject_id'] as num?)?.toInt();
    final subject = chain.subjects[id] ?? (candidates.isEmpty ? null : candidates.first.subject);
    if (subject == null) return MoRecResult(state: MoRecState.pending, score: score, candidates: candidates.take(3).toList(), queries: queries);
    final files = await MoMatcher(chain.catalog).mapEpisodes(subject, group.files);
    return MoRecResult(state: MoRecState.auto, subject: subject, score: score, candidates: candidates.take(3).toList(), files: files, queries: queries);
  }

  /// 以前识别的库里，单集条目（剧场版、单集 OVA）的文件只记了条目、没记集：补成那一集。不重新识别；
  /// 拿不到条目或剧集时跳过。[localOnly]（启动时）只读本机存着的资料、不发请求；识别完那一遍资料是刚取的，
  /// 照常走 [repository]。条目写着不止一集时不读剧集。补到了东西返回 true。
  Future<bool> _fillSingleEpisodes(MoLibraryStore store, MoBangumiRepository repository, {bool localOnly = false}) async {
    final rows = (await store.filesWithoutEpisode()).where((r) => r.file.isUnnumberedFeature).toList();
    final singles = <int, MoRecFileMatch?>{};
    var changed = false;
    for (final r in rows) {
      if (!singles.containsKey(r.subjectId)) {
        MoRecFileMatch? m;
        try {
          final subject = localOnly ? await repository.localSubject(r.subjectId) : await repository.subject(r.subjectId);
          final episodes = subject == null || subject.eps > 1
              ? null
              : (localOnly ? await repository.localEpisodes(subject.id) : await repository.episodes(subject.id));
          final e = subject == null || episodes == null ? null : moSingleMainEpisode(subject, episodes);
          if (subject != null && e != null) {
            m = MoRecFileMatch(
                subjectId: subject.id,
                subjectTitle: subject.displayName,
                episodeId: e.id,
                episodeNumber: e.ep,
                episodeSort: e.sort,
                episodeTitle: e.displayName);
          }
        } catch (e) {
          debugPrint('[MoLibraryRecognition] 单集条目补集号跳过: ${e.runtimeType}');
        }
        singles[r.subjectId] = m;
      }
      final m = singles[r.subjectId];
      if (m != null) {
        await store.setFileEpisode(r.source, r.file.relPath, m);
        changed = true;
      }
    }
    return changed;
  }

  /// 认出来的条目下载海报。失败的一天之内不再试。
  Future<void> _downloadPosters(MoLibraryStore store, MoBangumiRepository repository) async {
    final rows = await store.database.rawQuery(
        'SELECT DISTINCT subject_id FROM files WHERE subject_id IS NOT NULL');
    Directory? dir;
    // 追番的番（[fillFollowPosters] 记下的）也算还在用（不然没文件的追番封面 30 天后会被删）。番剧列表还没读过时
    // 只按有文件的算；删掉的追番封面，读列表以后会再补。
    await _prunePosters(store, {for (final r in rows) r['subject_id']! as int, ...?_keepPosters});
    for (final r in rows) {
      final id = r['subject_id']! as int;
      final existing = await store.poster(id);
      if (existing?.path != null && File(existing!.path!).existsSync()) continue;
      final failed = existing?.failedAt;
      if (failed != null && _clock().difference(failed) < const Duration(days: 1)) continue;
      MoBgmSubject? subject;
      try {
        subject = await repository.subject(id);
      } catch (_) {
        subject = null;
      }
      final url = subject?.imageUrl;
      if (url == null) {
        await store.writePoster(id, failedAt: _clock());
        continue;
      }
      try {
        dir ??= await _posterDir();
        final bytes = await repository.client.image(Uri.parse(url));
        final ext = p.extension(Uri.parse(url).path).isEmpty ? '.jpg' : p.extension(Uri.parse(url).path);
        // 有番剧资料库时海报按（条目、尺寸）命名，和找番的海报放在一起。
        final file = File(p.join(dir.path, store.meta != null ? '$id-common$ext' : '$id$ext'));
        await file.writeAsBytes(bytes, flush: true);
        await store.writePoster(id, url: url, path: file.path, now: _clock());
      } on MoBangumiDisabled {
        return;
      } catch (e) {
        debugPrint('[MoRecognition] 海报下载失败 $id: $e');
        await store.writePoster(id, url: url, failedAt: _clock());
        if (e is MoBangumiUnavailable) return;
      }
    }
  }

  /// 番剧列表里的番（[fillFollowPosters] 每次都记下）：清理海报时都算还在用。null：还没读过番剧列表。
  Set<int>? _keepPosters;
  bool _fillingPosters = false;
  final Set<int> _posterTried = {};

  /// 补完一部歇多久：Bangumi 客户端是一条串行队列，用户点开的页面排在后面时最多等这一个。
  @visibleForTesting
  static Duration followPosterGap = const Duration(milliseconds: 1500);

  /// 追番的封面：从 Bangumi 收藏同步来、本机没有文件的番，没人给它们取条目资料和封面，概览上是灰底。
  /// 番剧列表读完以后调（[series] 是整个列表）：没有封面的一部一部补，在看的先、想看的其次；条目资料走客户端
  /// 的串行队列，图和识别下的封面放在一起（`common`）。识别、找番两个开关都关着时客户端一个请求都不发。
  /// 连不上、冷却中就停，下次读列表再试；同一次启动里试过的不再试，没封面地址、下载失败的一天之内不再试。
  Future<void> fillFollowPosters(Iterable<({int subjectId, int collection, bool hasPoster})> series) async {
    final list = series.toList();
    _keepPosters = {for (final s in list) s.subjectId};
    if (_fillingPosters) return;
    // 3 在看、1 想看、4 搁置、2 看过、5 抛弃、0 没收藏（只有文件）。
    int rank(int c) => const {3: 0, 1: 1, 4: 2, 2: 3, 5: 4}[c] ?? 5;
    final todo = [for (final s in list) if (!s.hasPoster && !_posterTried.contains(s.subjectId)) s]
      ..sort((a, b) => rank(a.collection).compareTo(rank(b.collection)));
    if (todo.isEmpty) return;
    _fillingPosters = true;
    var got = 0;
    try {
      final store = await _storeOf();
      final repository = await _repo(store);
      for (final s in todo) {
        _posterTried.add(s.subjectId);
        try {
          if (await _fetchPoster(store, repository, s.subjectId)) got++;
        } on MoBangumiDisabled {
          _posterTried.remove(s.subjectId);
          break;
        } on MoBangumiUnavailable {
          _posterTried.remove(s.subjectId);
          break;
        }
        if (got > 0 && got % 10 == 0) await names.reload(store);
        await Future<void>.delayed(followPosterGap);
      }
      if (got % 10 != 0) await names.reload(store);
      debugPrint('[MoRecognition] 追番封面补了 $got 张（排了 ${todo.length} 部）');
    } catch (e) {
      debugPrint('[MoRecognition] 追番封面没补成: ${e.runtimeType}');
    } finally {
      _fillingPosters = false;
    }
  }

  /// 一部番的封面（`common`）：本机已经有、一天之内失败过的不取。下好了返回 true。关着、连不上照样抛出
  /// （[MoBangumiDisabled]、[MoBangumiUnavailable]），没有封面地址、别的失败记一笔、返回 false。
  Future<bool> _fetchPoster(MoLibraryStore store, MoBangumiRepository repository, int id) async {
    final existing = await store.poster(id);
    if (existing?.path != null && File(existing!.path!).existsSync()) return false;
    final failed = existing?.failedAt;
    if (failed != null && _clock().difference(failed) < const Duration(days: 1)) return false;
    final subject = await repository.subject(id);
    final url = subject?.imageUrl;
    if (url == null) {
      await store.writePoster(id, failedAt: _clock());
      return false;
    }
    try {
      final dir = await _posterDir();
      final bytes = await repository.client.image(Uri.parse(url));
      final ext = p.extension(Uri.parse(url).path).isEmpty ? '.jpg' : p.extension(Uri.parse(url).path);
      final file = File(p.join(dir.path, store.meta != null ? '$id-common$ext' : '$id$ext'));
      await file.writeAsBytes(bytes, flush: true);
      await store.writePoster(id, url: url, path: file.path, now: _clock());
      return true;
    } on MoBangumiDisabled {
      rethrow;
    } catch (e) {
      debugPrint('[MoRecognition] 海报下载失败 $id: $e');
      await store.writePoster(id, url: url, failedAt: _clock());
      if (e is MoBangumiUnavailable) rethrow;
      return false;
    }
  }

  /// 媒体库里已经没有的条目，删掉它们的海报（文件和记录）。海报只按需下载、一部番
  /// 一张（约 50 KB），没有别的上限；这样缓存不会比媒体库大。
  ///
  /// 有番剧资料库时海报和找番共用一套：媒体库里没有、而且 30 天没重取过的才删（找番看过的番
  /// 留一阵，免得翻回去又下一遍）。
  Future<void> _prunePosters(MoLibraryStore store, Set<int> live) async {
    final m = store.meta;
    if (m != null) {
      final now = _clock();
      for (final r in await m.allPosters()) {
        if (live.contains(r.subjectId)) continue;
        final at = r.fetchedAt ?? r.failedAt;
        if (at != null && now.difference(at) < const Duration(days: 30)) continue;
        final path = r.path;
        if (path != null) {
          try {
            final f = File(path);
            if (f.existsSync()) f.deleteSync();
          } catch (_) {}
        }
        await m.deletePoster(r.subjectId, r.size);
      }
      return;
    }
    final rows = await store.database.query('posters', columns: ['subject_id', 'path']);
    for (final r in rows) {
      final id = r['subject_id']! as int;
      if (live.contains(id)) continue;
      final path = r['path'] as String?;
      if (path != null) {
        try {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      await store.database.delete('posters', where: 'subject_id = ?', whereArgs: [id]);
    }
  }

  Future<Directory> _posterDir() async {
    final custom = _posterDirOf;
    final dir = custom != null
        ? await custom()
        : Directory(p.join((await StorageService.getAppStorageDirectory()).path, 'posters'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// 重读数量（设置页打开时）。
  Future<void> refreshCounts() async {
    try {
      final store = await _storeOf();
      _counts = await store.recognitionCounts();
      notifyListeners();
    } catch (_) {}
  }
}

/// 只读本机存着的条目、章节、续集（多一集在本机对集）。本机没有的条目当作没有，没有的章节、续集
/// 当作空：对不上就是对不上，不会去联网。
class _LocalCatalog implements MoMatchCatalog {
  _LocalCatalog(this.repository);
  final MoBangumiRepository repository;

  @override
  Future<List<MoBgmSubject>> search(String keyword, {int? yearFrom, int? yearTo}) async => const [];
  @override
  Future<MoBgmSubject?> subject(int id) => repository.localSubject(id);
  @override
  Future<List<MoBgmEpisode>> episodes(int subjectId) async => await repository.localEpisodes(subjectId) ?? const [];
  @override
  Future<List<MoBgmRelation>> relations(int subjectId) async => await repository.localRelations(subjectId) ?? const [];
}

/// 一个要识别的作品组。
class MoRecognitionTask {
  MoRecognitionTask(this.source, this.group, this.signature, this.override,
      {this.forcePending = false, this.hint, this.external});

  /// 片库里写着的 Bangumi 条目号（tvshow.nfo、文件夹名）；没有人工改正时用它，不交给服务端认。
  final MoFolderHint? external;

  final MoSourceRef source;
  final MoRecGroup group;
  final String signature;
  final MoOverride? override;

  /// 像是从人工改过的文件夹挪过来、但文件对不全：自动认出来也只算待确认。
  final bool forcePending;

  /// 那条对不全的人工指定（它的条目排在候选第一个）。
  final MoOverride? hint;
}

/// 文件夹改名或移动以后，从「找不到原文件夹的人工指定」里找它原来的那条：按文件名
/// 比，八成以上的文件名对得上就算同一个（[override]）；对得上一部分但不到八成的，
/// 不跟、但这一组不自动认定，放进待确认（[partial]）。
({MoOverride? override, bool partial, MoOverride? hint}) moFollowOverride(
    MoRecGroup group, List<MoOverride> orphans) {
  if (orphans.isEmpty) return (override: null, partial: false, hint: null);
  final names = {
    for (final f in group.files) f.relPath.substring(f.relPath.lastIndexOf('/') + 1),
  };
  MoOverride? best;
  var bestRatio = 0.0;
  for (final o in orphans) {
    if (o.fileNames.isEmpty) continue;
    final common = o.fileNames.where(names.contains).length;
    if (common == 0) continue;
    final ratio = common / (names.length > o.fileNames.length ? names.length : o.fileNames.length);
    if (ratio > bestRatio) {
      bestRatio = ratio;
      best = o;
    }
  }
  if (best == null) return (override: null, partial: false, hint: null);
  if (bestRatio >= 0.8) return (override: best, partial: false, hint: null);
  return (override: null, partial: true, hint: best);
}
