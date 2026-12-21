import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_tracker_supplement.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

/// 和 qBittorrent 的连接现在怎样。
enum MoDownloadsConnection { unconfigured, connecting, connected, unreachable, authFailed, banned, tooOld }

/// 加任务时摩多认出来的「哪部番的第几集」。
class MoDownloadGuess {
  const MoDownloadGuess({required this.subject, this.episode});
  final MoBgmSubject subject;
  final double? episode;

  List<String> get tags => [
        MoQbitTorrent.moduoTag,
        'bgm:${subject.id}',
        if (episode != null) 'ep:${_fmt(episode!)}',
      ];

  static String _fmt(double e) => e == e.roundToDouble() ? '${e.round()}' : '$e';
}

/// 下载页的数据：连接 qBittorrent、同步任务、加停删、下完入库。
///
/// - 下载页开着时每 2 秒增量同步一次；关着时只有存在摩多加的、还没下完的任务才
///   每 60 秒查一次，没有就不查（启动时查一次）。
/// - 连不上时不反复轰：页面开着每 10 秒试一次，关着按 60 秒。
/// - 摩多不自动加任何任务。
class MoDownloads extends ChangeNotifier {
  MoDownloads({
    MoDownloadsSettings? settings,
    MoQbitConnectionSource? source,
    MoManagedQbit? managed,
    MoDownloadsImport? importer,
    MoQbitClient Function(Uri url, String username, Future<String> Function() password)? clientFactory,
    MoLibraryRecognition? recognition,
    Future<MoLibraryStore> Function()? store,
    MoTrackerSettings? trackerSettings,
    DateTime Function()? clock,
  })  : settings = settings ?? MoDownloadsSettings(),
        trackerSettings = trackerSettings ?? MoTrackerSettings(),
        _clock = clock ?? DateTime.now,
        _source = source,
        _managed = managed,
        _importer = importer,
        _clientFactory = clientFactory,
        _recognition = recognition,
        _storeOf = store ?? MoLibraryStore.instance;

  static MoDownloads? _instance;
  static MoDownloads get instance => _instance ??= (MoDownloads().._followAdultView());

  /// 「显示成人向条目」开关、来源变了：订阅和下载里的海报要重画。
  void _followAdultView() => MoNet.instance.adultView.addListener(notifyListeners);
  @visibleForTesting
  static set debugInstance(MoDownloads? v) => _instance = v;

  final MoDownloadsSettings settings;

  /// 补充 Tracker 的设置。
  final MoTrackerSettings trackerSettings;
  final DateTime Function() _clock;
  final MoQbitConnectionSource? _source;
  final MoManagedQbit? _managed;
  final MoDownloadsImport? _importer;

  /// 摩多专用的那一份 qBittorrent（摩多启动和管理）。
  MoManagedQbit get managed => _managed ?? MoManagedQbit.instance;

  /// 连接从哪来：摩多专用的那一份（[managed]）。
  late final MoQbitConnectionSource source = _source ?? MoSelectedQbitSource(settings, managed);

  /// 连的是摩多专用的那一份（连不上时页面上给「启动 qBittorrent」）。
  bool get managedMode => source.kind == MoQbitMode.dedicated.name;

  /// 下载页横幅的「启动 qBittorrent」：启动好了就重新连。
  Future<MoQbitStartResult> startManaged() async {
    final r = await managed.ensureRunning();
    await load();
    return r;
  }

  bool _processRunning = false;

  /// 托管模式下连不上时：qBittorrent 进程在不在运行。没在运行不算出错（下载页用中性横幅），
  /// 在运行却连不上、或者启动失败才是出错。
  bool get managedNotRunning =>
      managedMode &&
      connection == MoDownloadsConnection.unreachable &&
      !_processRunning &&
      managed.lastStartResult != MoQbitStartResult.failed &&
      managed.lastStartResult != MoQbitStartResult.timeout &&
      // 下载组件缺失：黄色横幅。测试配置不让启动的照样是中性横幅，只是不带「启动 qBittorrent」。
      !managedMissing;

  /// 托管模式、连不上、因为随摩多带的下载组件（qbittorrent-nox）不在而没有启动（下载页黄色横幅）。
  /// 启动前找过、已经知道没有的也算。
  bool get managedMissing =>
      managedMode &&
      connection == MoDownloadsConnection.unreachable &&
      (managed.programMissing || managed.lastStartResult == MoQbitStartResult.componentMissing);

  bool _watchingManaged = false;

  Future<void> _checkProcess() async {
    if (!managedMode) return;
    if (!_watchingManaged) {
      // 启动结果变了（缺组件、启动失败）时横幅跟着变。
      _watchingManaged = true;
      managed.addListener(notifyListeners);
    }
    try {
      // 先找一下程序（结果有缓存，只在第一次真去找）。
      await managed.install();
      final running = await managed.processRunning();
      if (running != _processRunning) {
        _processRunning = running;
        notifyListeners();
      }
    } catch (_) {}
  }
  final MoQbitClient Function(Uri, String, Future<String> Function())? _clientFactory;
  final MoLibraryRecognition? _recognition;
  final Future<MoLibraryStore> Function() _storeOf;

  MoDownloadsImport get importer => _importer ?? MoDownloadsImport(settings: settings);
  MoLibraryRecognition get recognition => _recognition ?? MoLibraryRecognition.instance;

  static const visibleInterval = Duration(seconds: 2);
  static const backgroundInterval = Duration(seconds: 60);

  /// 下载页没开着、摩多自己加的任务还没下完、下载器在这台电脑上时：约 10 秒一次，下完很快就入库（原来 60 秒，最长要等一分钟）。
  /// 每次一个增量的 sync/maindata（回环地址）加读一次来源目录表；都下完了就不再查。
  static const activeLocalInterval = Duration(seconds: 10);
  static const retryInterval = Duration(seconds: 10);

  /// 刚加的、刚点了重新下载的还没在下载器里看到时，隔这么久再问；过了 [awaitGiveUp] 不等了（没加成、哈希对不上）。
  static const awaitInterval = Duration(seconds: 1);
  static const awaitGiveUp = Duration(minutes: 2);

  /// 设置 → 连接开着时（看「连入状态」）多久同步一次、多久读一次下载器的日志。
  static const watchInterval = Duration(seconds: 5);
  static const logInterval = Duration(seconds: 30);

  MoQbitClient? _client;
  final MoQbitSyncState _sync = MoQbitSyncState();
  MoDownloadsConnection _connection = MoDownloadsConnection.unconfigured;
  MoQbitVersion? _version;
  String _host = '';
  String _url = '';
  bool _visible = false;
  bool _loaded = false;
  Timer? _timer;
  Future<void>? _refreshing;
  final Map<String, MoImportOutcome> _imports = {};
  final Map<int, MoBgmSubject> _subjects = {};
  final Set<int> _loadingSubjects = {};
  Set<String>? _handled;
  Map<int, String> _posters = const {};
  List<MoPathMapping> _mappings = const [];

  /// 路径对应（缓存一份，界面同步读）：设置里的那些，不含 [_rootMappings]。
  List<MoPathMapping> get mappings => _mappings;

  /// 下载器在这台电脑上时，每个本机来源目录都原样对上：保存位置落在任何一个本机来源目录里都能入库，
  /// 不用去设置里加对应。设置里的对应排在前面、前缀一样长时优先。
  List<MoPathMapping> _rootMappings = const [];
  List<MoPathMapping> get _effective => [..._mappings, ..._rootMappings];

  Future<void> _loadRootMappings() async {
    var next = const <MoPathMapping>[];
    if (isLocal) {
      try {
        next = moLocalRootMappings(await (await _storeOf()).roots());
      } catch (_) {}
    }
    if (_sameMappings(next, _rootMappings)) return;
    _rootMappings = next;
    // 多了能对上的目录：以前对不上、不在范围里的任务再判断一次。
    _imports.removeWhere((_, o) => o.state == MoImportState.unmapped || o.state == MoImportState.notInScope);
    notifyListeners();
  }

  static bool _sameMappings(List<MoPathMapping> a, List<MoPathMapping> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i].qbitPrefix == b[i].qbitPrefix && a[i].source == b[i].source].every((x) => x);

  /// qBittorrent 在这台电脑上时，它的保存路径就是本机路径：自动加一条「原样对应」（用户可以改）。
  /// 每个路径只自动加一次，用户删掉的不再加回来。
  Future<void> _autoMapLocal(MoQbitClient c) async {
    try {
      final paths = <String>{await c.defaultSavePath(), ...(await c.categories()).values}
        ..removeWhere((p) => p.trim().isEmpty);
      final done = await settings.autoMapped();
      var list = await settings.mappings();
      var roots = <MoSourceRef>{};
      try {
        roots = {
          for (final r in await (await _storeOf()).roots())
            if (r.source.kind == MoSourceKind.local) r.source,
        };
      } catch (_) {}
      var changed = false;
      for (final p in paths) {
        final key = MoPathMapping.norm(p);
        if (done.contains(key)) continue;
        await settings.markAutoMapped(key);
        if (list.any((m) => m.map(p) != null)) continue;
        list = [...list, moLocalIdentityMapping(p, roots)];
        changed = true;
      }
      if (changed) {
        await settings.setMappings(list);
        _mappings = list;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[MoDownloads] 自动对应本机路径失败: $e');
    }
  }

  /// 设置里改了路径对应之后调用：重读，没入库的任务下次同步时再判断一次。
  Future<void> reloadMappings() async {
    _mappings = await settings.mappings();
    await _loadRootMappings();
    _imports.removeWhere((_, o) => o.state == MoImportState.unmapped || o.state == MoImportState.notInScope);
    notifyListeners();
    if (_connection == MoDownloadsConnection.connected) unawaited(_refreshNow());
  }

  /// 按路径对应，qBittorrent 的 [qbitPath] 在摩多里是哪里（同步，用缓存）。
  ({MoSourceRef source, String relPath})? mapPath(String qbitPath) {
    final sorted = _effective
      ..sort((a, b) => MoPathMapping.norm(b.qbitPrefix).length.compareTo(MoPathMapping.norm(a.qbitPrefix).length));
    for (final m in sorted) {
      final rel = m.map(qbitPath);
      if (rel != null) return (source: m.source, relPath: rel);
    }
    return null;
  }

  /// 「打开位置」：对到本机来源的已完成任务，返回本机文件夹；qBittorrent 就在这台电脑上
  /// 时，它报的路径本身就是本机路径；别的 null。
  String? localFolderOfSync(MoQbitTorrent t) {
    final at = MoDownloadsImport.locate(t, _effective);
    if (at != null && at.source.kind == MoSourceKind.local) {
      return at.relPath.isEmpty ? at.source.id : '${at.source.id}/${at.relPath}';
    }
    if (isLocal) {
      final folder = MoDownloadsImport.folderOf(t);
      return folder.isEmpty ? null : folder;
    }
    return null;
  }

  MoDownloadsConnection get connection => _connection;
  MoQbitVersion? get version => _version;

  /// 地址里的主机名，本机写「本机」。只连本机那一份，界面上不写它。
  String get host => moIsLocalHost(_host) ? '本机' : _host;

  /// 地址是这台电脑。
  bool get isLocal => moIsLocalHost(_host);
  String get url => _url;
  bool get plaintext => _url.startsWith('http://') && !isLocal;
  bool get configured => _connection != MoDownloadsConnection.unconfigured;
  MoQbitServerState get server => _sync.server;

  /// 正在下载的任务数（侧栏「下载」旁边的数字、标题栏的速度用）；连不上时 0，不显示。
  int get activeCount => _connection == MoDownloadsConnection.connected
      ? _sync.torrents.where((t) => t.status == MoQbitStatus.downloading).length
      : 0;

  /// 任务，新加的在前。
  List<MoQbitTorrent> get torrents => _sync.torrents..sort((a, b) => b.addedOn.compareTo(a.addedOn));

  MoImportOutcome importOf(MoQbitTorrent t) =>
      _imports[t.hash] ?? MoImportOutcome(t.finished ? MoImportState.working : MoImportState.notFinished);

  /// 媒体库里下过的海报（任务行的小海报）；没有时 null。
  String? posterOf(MoQbitTorrent t) => t.subjectId == null ? null : posterOfSubject(t.subjectId!);

  /// 成人向条目在「显示成人向条目」关着时没有海报。
  String? posterOfSubject(int id) => MoNet.instance.hidePoster(id) ? null : _posters[id];

  /// 按路径对应，这个任务的视频在摩多里的位置；对不上时 null。
  Future<({MoSourceRef source, String relPath})?> locate(MoQbitTorrent t) async =>
      MoDownloadsImport.locate(t, [...await settings.mappings(), ..._rootMappings]);

  /// 已入库任务的视频在摩多里怎么播（T1「播放」）：在媒体库里找那个文件夹下的
  /// 视频，种子名对得上的优先。找不到时 null。
  Future<String?> playablePathOf(MoQbitTorrent t) async {
    final at = await locate(t);
    if (at == null) return null;
    try {
      final store = await _storeOf();
      final rows = await store.database.query('files',
          columns: ['rel_path', 'locator'],
          where: 'source_kind = ? AND source_id = ? AND $moPresentSql AND (dir_path = ? OR substr(dir_path, 1, ?) = ?)',
          whereArgs: [at.source.kind.name, at.source.id, at.relPath, at.relPath.length + 1, '${at.relPath}/'],
          orderBy: 'rel_path');
      if (rows.isEmpty) return null;
      final want = t.contentPath.replaceAll(r'\', '/').split('/').last.toLowerCase();
      final hit = rows.firstWhere(
        (r) => (r['rel_path']! as String).split('/').last.toLowerCase() == want,
        orElse: () => rows.firstWhere(
          (r) => (r['rel_path']! as String).toLowerCase().contains(t.name.toLowerCase()),
          orElse: () => rows.first,
        ),
      );
      return MoLibrarySources.playablePath(at.source.kind, at.source.id, hit['locator']! as String);
    } catch (e) {
      debugPrint('[MoDownloads] 找不到要播的文件: $e');
      return null;
    }
  }

  /// 本机来源里的文件夹（「打开位置」用）；不是本机来源时 null。
  Future<String?> localFolderOf(MoQbitTorrent t) async {
    final at = await locate(t);
    if (at == null || at.source.kind != MoSourceKind.local) return null;
    return at.relPath.isEmpty ? at.source.id : '${at.source.id}/${at.relPath}';
  }

  /// 任务里的文件（详情栏）。
  Future<List<MoQbitFile>> files(MoQbitTorrent t) async {
    final c = _client;
    if (c == null) return const [];
    try {
      return await c.files(t.hash);
    } on MoQbitException {
      return const [];
    }
  }

  MoBgmSubject? subjectOf(MoQbitTorrent t) {
    final id = t.subjectId;
    if (id == null) return null;
    final s = _subjects[id];
    if (s == null && _loadingSubjects.add(id)) unawaited(_loadSubject(id));
    return s;
  }

  Future<void> _loadSubject(int id) async {
    try {
      final repo = await recognition.repositoryFor(await _storeOf());
      final s = await repo.subject(id);
      if (s == null) return;
      _subjects[id] = s;
      notifyListeners();
    } catch (_) {
      // 联网识别关着且没缓存：只显示种子名。
    }
  }

  // ------------------------------------------------------------------
  // 连接
  // ------------------------------------------------------------------

  /// 启动时（或设置改了以后）读设置；配好了就连一次。
  Future<void> load() async {
    _loaded = true;
    _mappings = await settings.mappings();
    _client?.close();
    _client = null;
    _sync.reset();
    _resetPortLog();
    _version = null;
    final endpoint = await source.endpoint();
    if (endpoint == null) {
      _url = '';
      _host = '';
      // 专用那一份还没准备好（没找到程序，或者还没启动过）：当作「没有在运行」，下载页给横幅和
      // 「启动 qBittorrent」，不出「还没有设置下载器」（没有要用户设置的连接）。
      _setConnection(managedMode ? MoDownloadsConnection.unreachable : MoDownloadsConnection.unconfigured);
      unawaited(_checkProcess());
      _schedule();
      return;
    }
    _url = endpoint.url.toString();
    _host = endpoint.url.host;
    _client = _make(endpoint.url, endpoint.username, endpoint.password);
    await _connect();
  }

  MoQbitClient _make(Uri url, String user, Future<String> Function() password) =>
      _clientFactory?.call(url, user, password) ?? MoQbitClient(baseUrl: url, username: user, password: password);

  Future<void> _connect() async {
    final c = _client;
    if (c == null) return;
    _setConnection(MoDownloadsConnection.connecting);
    try {
      _version = await c.connect();
      _sync.reset();
      _resetPortLog();
      _setConnection(MoDownloadsConnection.connected);
      MoStartupTrace.mark('downloader-connected', once: true);
      if (isLocal) await _autoMapLocal(c);
      await _loadRootMappings();
      // 媒体库里下过的海报（添加对话框和任务行的小海报）。
      try {
        _posters = await (await _storeOf()).posterPaths();
      } catch (_) {}
      await _refreshNow();
    } on MoQbitException catch (e) {
      _setConnection(_connectionOf(e));
    }
    _schedule();
  }

  static MoDownloadsConnection _connectionOf(MoQbitException e) => switch (e.kind) {
        MoQbitErrorKind.unreachable || MoQbitErrorKind.rejected => MoDownloadsConnection.unreachable,
        MoQbitErrorKind.authFailed => MoDownloadsConnection.authFailed,
        MoQbitErrorKind.banned => MoDownloadsConnection.banned,
        MoQbitErrorKind.tooOld => MoDownloadsConnection.tooOld,
      };

  void _setConnection(MoDownloadsConnection c) {
    if (_connection == c) return;
    _connection = c;
    notifyListeners();
    if (c == MoDownloadsConnection.unreachable) unawaited(_checkProcess());
  }

  /// 设置里的「测试连接」：用填的内容试一次，不保存。返回版本或抛 [MoQbitException]。
  Future<MoQbitVersion> test({required String url, required String username, required String password}) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const MoQbitException(MoQbitErrorKind.unreachable, 'bad url');
    }
    final c = _make(uri, username.trim(), () async => password);
    try {
      return await c.connect();
    } finally {
      await c.logout();
      c.close();
    }
  }

  /// 保存连接并连上。
  Future<void> save({required String url, required String username, required String password}) async {
    await settings.saveConnection(url: url, username: username, password: password);
    await load();
  }

  /// 断开：忘掉地址、用户名、密码。
  Future<void> forget() async {
    await _client?.logout();
    await settings.forgetConnection();
    await load();
  }

  // ------------------------------------------------------------------
  // 同步
  // ------------------------------------------------------------------

  /// 下载页显示 / 隐藏时调用。
  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (visible) {
      // 用户可能刚去勾了扫描范围：没入库的再判断一次（不读来源，只看设置）。
      _imports.removeWhere((_, o) => o.state == MoImportState.unmapped || o.state == MoImportState.notInScope);
    }
    if (!_loaded) {
      unawaited(load());
      return;
    }
    if (visible && _connection == MoDownloadsConnection.connected) unawaited(_refreshNow());
    _schedule();
  }

  /// 设置 → 连接开着 / 关了：开着时同步下载器的状态，并读它的日志（「连入状态」那一行）。
  void setWatchingInbound(bool on) {
    if (_watchingInbound == on) return;
    _watchingInbound = on;
    if (!on) {
      _schedule();
      return;
    }
    if (!_loaded) {
      unawaited(load());
      return;
    }
    if (_connection == MoDownloadsConnection.connected) {
      unawaited(_refreshNow().whenComplete(_schedule));
    } else {
      _schedule();
    }
  }

  /// 还有谁开着要看进度的页面（番剧页上有正在下的集）：和下载页开着时一样勤地问。[who] 离开时传 false。
  void watch(Object who, bool on) {
    if (on ? !_watchers.add(who) : !_watchers.remove(who)) return;
    if (_visible || _client == null) return;
    if (on && _watchers.length == 1) unawaited(_refreshNow());
    _schedule();
  }

  final Set<Object> _watchers = {};
  bool get _shown => _visible || _watchers.isNotEmpty;

  /// 交给下载器了、还没看到它动起来的任务 → 什么时候交的。下载器答应了以后过一会儿才登记上，只马上问一次常常没有，
  /// 又没有别的在下的话，就一直不知道有这个任务：番剧页不变，下完也不入库。
  final Map<String, DateTime> _awaiting = {};

  void _await(String hash) => _awaiting[hash.toLowerCase()] = _clock();

  void _settleAwaiting() {
    if (_awaiting.isEmpty) return;
    for (final t in _sync.torrents) {
      if (t.status != MoQbitStatus.filesGone) _awaiting.remove(t.hash.toLowerCase());
    }
    final now = _clock();
    _awaiting.removeWhere((_, at) => now.difference(at) >= awaitGiveUp);
  }

  bool get _needsBackground => _sync.torrents.any((t) => t.addedByModuo && !_done(t) && t.status != MoQbitStatus.filesGone);

  /// 真的下完了。检查文件的时候，下载器报的进度是检查到哪了，不是下了多少：快查完时也是 100%，文件可能一块都没有。
  static bool _done(MoQbitTorrent t) => t.finished && t.status != MoQbitStatus.checking;

  /// 后台查的间隔：下载器在本机时快一些（[activeLocalInterval]），远程的照旧 60 秒。
  Duration get _backgroundEvery => isLocal ? activeLocalInterval : backgroundInterval;

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_client == null || _disposed) return;
    final Duration? every = switch (_connection) {
      MoDownloadsConnection.connected when _awaiting.isNotEmpty => awaitInterval,
      MoDownloadsConnection.connected => _shown
          ? visibleInterval
          : _watchingInbound
              ? watchInterval
              : (_needsBackground ? _backgroundEvery : null),
      MoDownloadsConnection.unreachable || MoDownloadsConnection.connecting =>
        _shown || _watchingInbound ? retryInterval : (_needsBackground ? backgroundInterval : null),
      // 密码不对、被封：不自动再试，等用户改设置。
      _ => null,
    };
    if (every == null) return;
    _timer = Timer(every, () {
      if (_connection == MoDownloadsConnection.connected) {
        unawaited(_refreshNow().whenComplete(_schedule));
      } else {
        unawaited(_connect());
      }
    });
  }

  @visibleForTesting
  Duration? get debugNextInterval {
    if (_timer == null) return null;
    return switch (_connection) {
      MoDownloadsConnection.connected when _awaiting.isNotEmpty => awaitInterval,
      MoDownloadsConnection.connected => _shown
          ? visibleInterval
          : _watchingInbound
              ? watchInterval
              : _backgroundEvery,
      _ => _shown || _watchingInbound ? retryInterval : backgroundInterval,
    };
  }

  /// 立刻同步一次（下拉刷新、操作之后）。
  Future<void> refresh() => _refreshNow();

  Future<void> _refreshNow() {
    final pending = _refreshing ??= _doRefresh();
    return pending.whenComplete(() {
      if (identical(_refreshing, pending)) _refreshing = null;
    });
  }

  Future<void> _doRefresh() async {
    final c = _client;
    if (c == null) return;
    MoStartupTrace.mark('bg dl-poll');
    try {
      final known = _sync.rid;
      final data = await c.syncMainData(known);
      // 接着上次的编号要、却给了全量：下载器重启过，日志的编号也从头来了。
      if (known > 0 && data['full_update'] == true) _resetPortLog();
      final changed = _sync.apply(data);
      _settleAwaiting();
      if (_connection != MoDownloadsConnection.connected) _setConnection(MoDownloadsConnection.connected);
      if (changed) {
        if (_sync.torrents.any((t) => t.subjectId != null)) {
          try {
            _posters = await (await _storeOf()).posterPaths();
          } catch (_) {}
        }
        notifyListeners();
      }
      _trackStalls();
      if (_watchingInbound) await _readPortLog(c);
      await _checkFinished();
      await _supplementPendingTorrents();
    } on MoQbitException catch (e) {
      _setConnection(_connectionOf(e));
    }
  }

  // ------------------------------------------------------------------
  // 连接诊断（只读）
  // ------------------------------------------------------------------

  DateTime? _firewalledSince;
  bool _watchingInbound = false;

  /// 从下载器的日志里攒出来的端口情况（只在内存里）；还没读到过时 null。
  MoPortLog? _portLog;
  DateTime? _logReadAt;

  void _resetPortLog() {
    _portLog = null;
    _logReadAt = null;
  }

  /// 读日志里新的那几条；隔 [logInterval] 才读一次（[force] 时马上读）。读不到不算出错。
  Future<void> _readPortLog(MoQbitClient c, {bool force = false}) async {
    final now = _clock(), last = _logReadAt;
    if (!force && last != null && now.difference(last) < logInterval) return;
    _logReadAt = now;
    try {
      final log = _portLog ?? MoPortLog();
      log.addAll(await c.logAfter(log.lastId));
      _portLog = log;
      // 没有新内容也要重画：「已等 N 分钟」在走。
      notifyListeners();
    } catch (_) {}
  }

  /// 别人连不连得进来。[portForwarding]：设置页传开关现在的样子，不传时用最近一次从下载器读到的。
  MoInbound inboundWith({bool? portForwarding}) => moInboundOf(
        running: connection == MoDownloadsConnection.connected,
        reachability: moReachabilityOf(server.connection),
        log: _portLog,
        portForwarding: portForwarding ?? lastNetPrefs?.portForwarding,
        btViaProxy: lastNetPrefs?.btViaProxy,
        firewalledSince: _firewalledSince,
        now: _clock(),
      );

  final Map<String, DateTime> _stalledSince = {};

  /// 记下从什么时候起一直是 firewalled、每个任务从什么时候起不动（只在内存里）。
  void _trackStalls() {
    final now = _clock();
    if (_sync.server.connection == 'firewalled') {
      _firewalledSince ??= now;
    } else {
      _firewalledSince = null;
    }
    final live = <String>{};
    var changed = false;
    for (final t in _sync.torrents) {
      if (moTorrentStalled(t)) {
        _stalledSince.putIfAbsent(t.hash, () => now);
        live.add(t.hash);
      }
      if (t.status == MoQbitStatus.downloading && t.dlspeed > 0) {
        if (_speedAt[t.hash] == null) changed = true;
        _speedAt[t.hash] = now;
      }
    }
    _stalledSince.removeWhere((h, _) => !live.contains(h));
    final before = _speedAt.length;
    final running = {for (final t in _sync.torrents) if (t.status == MoQbitStatus.downloading) t.hash};
    _speedAt.removeWhere((h, at) => !running.contains(h) || now.difference(at) > speedHold);
    if (changed || _speedAt.length != before) notifyListeners();
  }

  /// 没有速度多久才算停了：速度时有时无的，界面上不跟着一闪一闪。
  static const speedHold = Duration(seconds: 5);

  final Map<String, DateTime> _speedAt = {};

  /// 这个任务是不是真的在下：有速度，或者刚停下不到 [speedHold]。连不上下载器时都不算。
  bool moving(MoQbitTorrent t) => _connection == MoDownloadsConnection.connected && _speedAt.containsKey(t.hash);

  /// 刚下完、正在入库：这时库里还查不到它。
  bool arriving(MoQbitTorrent t) =>
      t.completionOn > 0 &&
      _clock().difference(DateTime.fromMillisecondsSinceEpoch(t.completionOn * 1000)).inSeconds.abs() < 60 &&
      switch (importOf(t).state) { MoImportState.working || MoImportState.imported => true, _ => false };

  /// 任务从什么时候起不动；在动时 null。
  DateTime? stalledSince(MoQbitTorrent t) => _stalledSince[t.hash];

  /// 最近一次读到的设置（图标键上的黄点用；打开诊断侧栏、点「重新检查」时才读）。
  MoQbitNetPrefs? lastNetPrefs;

  /// 最近一次检查的时间（侧栏「刚刚检查」）。
  DateTime? lastDiagnosedAt;

  /// 读 qBittorrent 的设置里和连通有关的几项（只读）。读不到时 null。
  Future<MoQbitNetPrefs?> readNetPrefs() async {
    final c = _client;
    if (c == null) return null;
    try {
      final p = MoQbitNetPrefs.parse(await c.preferences());
      lastNetPrefs = p;
      await _readPortLog(c, force: true);
      return p;
    } catch (_) {
      return null;
    } finally {
      lastDiagnosedAt = _clock();
    }
  }

  /// 现在的时间（界面上写「几分钟前检查」用）。
  DateTime now() => _clock();

  /// 整体诊断（用最近一次同步到的状态；[prefs] 由 [readNetPrefs] 取）。
  MoNetDiagnosis networkDiagnosis({MoQbitNetPrefs? prefs}) => moDiagnoseNetwork(
        server: _sync.server,
        version: _version,
        prefs: prefs ?? lastNetPrefs,
        log: _portLog,
        firewalledSince: _firewalledSince,
        now: _clock(),
      );

  /// 一个任务的 Tracker（详情栏打开时取）。连不上时 null。
  Future<List<MoQbitTracker>?> trackersOf(MoQbitTorrent t) async {
    final c = _client;
    if (c == null) return null;
    try {
      return await c.trackers(t.hash);
    } catch (_) {
      return null;
    }
  }

  /// 任务不动的原因；没到时间或没有可说的原因时 null。
  MoStallDiagnosis? stallOf(MoQbitTorrent t, {List<MoQbitTracker>? trackers, MoNetDiagnosis? network}) => moDiagnoseTorrent(
        torrent: t,
        trackers: trackers,
        network: network ?? networkDiagnosis(),
        stalledSince: _stalledSince[t.hash],
        now: _clock(),
      );

  // ------------------------------------------------------------------
  // 补充 Tracker（默认关）
  // ------------------------------------------------------------------

  /// 摩多加了、等着补 Tracker 的任务（hash → 加的时间）。磁链要等元数据到了才知道是不是私有，
  /// 每次同步看一次；一天还读不到就放弃（不补）。只在内存里。
  final Map<String, DateTime> _supplementPending = {};
  static const supplementGiveUp = Duration(days: 1);

  @visibleForTesting
  Map<String, DateTime> get debugSupplementPending => _supplementPending;

  Future<void> _supplementPendingTorrents() async {
    final c = _client;
    if (c == null || _supplementPending.isEmpty) return;
    final now = _clock();
    final byHash = {for (final t in _sync.torrents) t.hash: t};
    final list = await trackerSettings.list();
    for (final e in Map.of(_supplementPending).entries) {
      final t = byHash[e.key];
      if (t == null) {
        if (now.difference(e.value) > supplementGiveUp) _supplementPending.remove(e.key);
        continue;
      }
      final r = await moSupplementTrackers(c, t, list);
      if (r.outcome == MoSupplementOutcome.unknown || r.outcome == MoSupplementOutcome.failed) {
        if (now.difference(e.value) > supplementGiveUp) _supplementPending.remove(e.key);
        continue;
      }
      _supplementPending.remove(e.key);
    }
  }

  /// 能不能给这个任务补（详情栏的按钮用；只读）。
  Future<MoTrackerEligibility> trackerEligibility(MoQbitTorrent t) async {
    final c = _client;
    if (c == null) return MoTrackerEligibility.unknown;
    return moTrackerEligibility(c, t);
  }

  /// 手动「补充 Tracker」：用设置里的列表，只加不删，私有种子和读不到的不加。
  Future<MoSupplementResult> supplementTrackers(MoQbitTorrent t) async {
    final c = _client;
    if (c == null) return const MoSupplementResult(MoSupplementOutcome.failed);
    final r = await moSupplementTrackers(c, t, await trackerSettings.list());
    _supplementPending.remove(t.hash);
    return r;
  }

  /// 一个任务下完入了库（这次刚入的；以前入过的不再报）。订阅那边挂上它，给订阅的番冒红点。还没挂上时
  /// 入了库的先记着，挂上时补报（启动时下载器第一次同步就可能入库，比订阅挂上早）。
  void Function(MoQbitTorrent t)? get onImported => _onImported;
  set onImported(void Function(MoQbitTorrent t)? v) {
    _onImported = v;
    if (v == null) return;
    final pending = [..._importedPending];
    _importedPending.clear();
    for (final t in pending) {
      v(t);
    }
  }

  void Function(MoQbitTorrent t)? _onImported;
  final List<MoQbitTorrent> _importedPending = [];

  /// 新下完的任务入库（每个任务只做一次，记在偏好文件里）。
  Future<void> _checkFinished() async {
    final handled = _handled ??= await settings.handled();
    // 来源目录可能刚加过或移除过（只读一张小表）。
    await _loadRootMappings();
    for (final t in _sync.torrents) {
      if (!_done(t) || t.status == MoQbitStatus.filesGone) continue;
      final key = _handledKey(t);
      final known = _imports[t.hash];
      if (handled.contains(key)) {
        // 以前入过库的，界面上显示「已入库」，不再扫。
        if (known == null) _imports[t.hash] = const MoImportOutcome(MoImportState.imported);
        continue;
      }
      if (known != null && known.state != MoImportState.working) continue;
      _imports[t.hash] = const MoImportOutcome(MoImportState.working);
      notifyListeners();
      final outcome = await importer.importFinished(t, mappings: _effective);
      _imports[t.hash] = outcome;
      if (outcome.state == MoImportState.imported) {
        handled.add(key);
        await settings.markHandled(key);
        final report = _onImported;
        if (report != null) {
          report(t);
        } else {
          _importedPending.add(t);
        }
      }
      notifyListeners();
    }
  }

  /// 用户把目录勾进扫描范围、或者加了路径对应之后，再试一次入库。
  Future<void> retryImport(MoQbitTorrent t) async {
    _imports.remove(t.hash);
    await _checkFinished();
  }

  // ------------------------------------------------------------------
  // 操作
  // ------------------------------------------------------------------

  Future<void> _act(Future<void> Function(MoQbitClient c) action) async {
    final c = _client;
    if (c == null) throw const MoQbitException(MoQbitErrorKind.unreachable, 'not configured');
    await action(c);
    await _refreshNow();
    _schedule();
  }

  Future<void> stop(MoQbitTorrent t) => _act((c) => c.stop([t.hash]));

  /// 继续。文件不见了的先查再开始：查完把缺的重新下。两个一起发，本来停着的任务只查不开始时，查完又停下。
  Future<void> start(MoQbitTorrent t) => _act((c) async {
        if (t.state == 'missingFiles') {
          await c.recheck([t.hash]);
          // 重新下完以后完成时间还是原来那个，不忘掉的话当成入过库了，下回来的文件要等扫描才看得到。
          _imports.remove(t.hash);
          (_handled ??= await settings.handled()).remove(_handledKey(t));
          await settings.unmarkHandled(_handledKey(t));
        }
        await c.start([t.hash]);
        if (t.state == 'missingFiles') _await(t.hash);
      });

  static String _handledKey(MoQbitTorrent t) => '${t.hash}|${t.completionOn}';

  /// 删除任务；[deleteFiles] 为 true 时连 qBittorrent 那台机器上的文件一起删
  /// （界面上必须先确认）。
  Future<void> delete(MoQbitTorrent t, {required bool deleteFiles}) =>
      _act((c) => c.delete([t.hash], deleteFiles: deleteFiles));

  Future<void> toggleSpeedLimits() => _act((c) => c.toggleSpeedLimitsMode());

  /// qBittorrent 的默认保存路径（加任务对话框里没填时显示）。
  Future<String> defaultSavePath() async {
    final c = _client;
    if (c == null) return '';
    try {
      return await c.defaultSavePath();
    } catch (_) {
      return '';
    }
  }

  /// 默认保存位置（加任务时不另给就用它）：摩多记的那份，没有时问下载器；都没有时空串。
  Future<String> baseSavePath() async {
    final saved = await settings.savePath();
    return saved.isNotEmpty ? saved : await defaultSavePath();
  }

  /// 按番剧分文件夹（下载-按番剧分文件夹）：知道是哪部番时的保存位置 = 默认保存位置 + 这部番的文件夹（一个条目一个，
  /// 记下来以后不换，[MoDownloadsSettings.seriesFolderFor]）。文件夹名用番名（[MoBgmSubject.displayName]：中文名，没有时
  /// 原名；几个入口带来的条目就是媒体库里那一部）。开关关着、或者不知道默认保存位置时 null（照旧放在默认那一层）。[remember] 为 false
  /// 时只算不记（对话框里预览）。
  Future<String?> seriesSavePath(MoBgmSubject subject, {bool remember = true}) async {
    if (!await settings.seriesFolders()) return null;
    final base = await baseSavePath();
    if (base.isEmpty) return null;
    final folder = await settings.seriesFolderFor(subject.id, subject.displayName, remember: remember);
    return moJoinSavePath(base, folder);
  }

  /// 加一个任务（用户在「添加下载」里点「开始下载」）。摩多加的都带 `moduo` 标签，
  /// 认出来的再带 `bgm:`、`ep:`。分类不存在时先建。
  ///
  /// [magnet] 是 http / https 的种子地址时，摩多自己走联网出口把种子下下来、确认是种子，
  /// 再以文件交给 qBittorrent；私有种子多带一个 `private` 标签。下不下来时抛
  /// [MoTorrentFetchException]，不交给 qBittorrent 去试。地址不进日志。
  ///
  /// 返回加进去的任务的 infohash（磁链的 btih 或种子文件 info 的 SHA-1，十六进制小写）；认不出时
  /// null。订阅记下它，之后按它核实 qBittorrent 里真有这个任务。
  ///
  /// 没给 [savePath]、但知道是哪部番（[guess]，番剧页的版本下载、订阅）时，放进这部番的文件夹
  /// （[seriesSavePath]）；给了 [savePath]（订阅自己填的、对话框里的）照用，不再加一层。文件名、种子自带的文件夹不改，
  /// 不用下载器的自动管理。
  Future<String?> add({
    String? magnet,
    ({String name, List<int> bytes})? torrentFile,
    String? savePath,
    bool sequential = false,
    MoDownloadGuess? guess,
  }) async {
    final c0 = _client;
    if (c0 == null) throw const MoQbitException(MoQbitErrorKind.unreachable, 'not configured');
    var tags = guess?.tags ?? const [MoQbitTorrent.moduoTag];
    var file = torrentFile;
    var link = magnet?.trim();
    if (link != null && MoTorrentFetcher.isTorrentUrl(link)) {
      final url = Uri.tryParse(link);
      if (url == null || url.host.isEmpty) throw const MoTorrentFetchException(MoTorrentFetchErrorKind.http);
      final got = await torrentFetcher.fetch(url);
      file = (name: got.name, bytes: got.bytes);
      link = null;
      if (got.info.isPrivate) tags = [...tags, MoQbitTorrent.privateTag];
    } else if (file != null) {
      try {
        if (MoTorrentInfo.parse(file.bytes).isPrivate) tags = [...tags, MoQbitTorrent.privateTag];
      } on FormatException {
        // 不像种子：照样交给 qBittorrent，由它判断。
      }
    }
    final addTags = tags;
    final addFile = file;
    final addLink = link;
    var target = (savePath ?? '').trim();
    if (target.isEmpty && guess != null) target = await seriesSavePath(guess.subject) ?? '';
    // 打开了补充 Tracker 时，加完以后补；私有种子从一开始就不排队。
    String? addedHash;
    var addedPrivate = tags.contains(MoQbitTorrent.privateTag);
    if (addFile != null) {
      try {
        final info = MoTorrentInfo.parse(addFile.bytes);
        addedHash = info.infoHash;
        addedPrivate = addedPrivate || info.isPrivate;
      } on FormatException {
        addedHash = null;
      }
    } else if (addLink != null) {
      addedHash = moMagnetInfoHash(addLink);
    }
    final supplementHash = !addedPrivate && await trackerSettings.enabled() ? addedHash : null;
    await _act((c) async {
        final category = await settings.category();
        if (category.isNotEmpty) {
          try {
            final existing = await c.categories();
            if (!existing.containsKey(category)) await c.createCategory(category);
          } on MoQbitException {
            // 建不了分类就不放分类。
          }
        }
        await c.add(
          urls: addLink == null || addLink.isEmpty ? const [] : [addLink],
          torrent: addFile,
          savePath: target.isNotEmpty ? target : (await settings.savePath()),
          category: category,
          tags: addTags,
          sequential: sequential,
        );
        if (addedHash != null) _await(addedHash);
        if (supplementHash != null) _supplementPending[supplementHash] = _clock();
      });
    return addedHash;
  }

  /// 摩多自己下种子文件用的（测试里换成走假代理的）。
  MoTorrentFetcher torrentFetcher = MoTorrentFetcher();

  /// 改一个任务的识别结果（「不对，手动选」之后）：换掉 `bgm:`、`ep:` 标签。
  Future<void> setGuess(MoQbitTorrent t, MoDownloadGuess guess) => _act((c) async {
        final old = [for (final tag in t.tags) if (tag.startsWith('bgm:') || tag.startsWith('ep:')) tag];
        if (old.isNotEmpty) await c.removeTags([t.hash], old);
        await c.addTags([t.hash], guess.tags);
      });

  // ------------------------------------------------------------------
  // 加任务时识别
  // ------------------------------------------------------------------

  /// 磁链里的显示名（`dn=`）；没有时 null。
  static String? magnetName(String magnet) {
    final q = magnet.indexOf('?');
    if (!magnet.startsWith('magnet:') || q < 0) return null;
    try {
      final dn = Uri.splitQueryString(magnet.substring(q + 1))['dn'];
      return (dn == null || dn.trim().isEmpty) ? null : dn.trim();
    } catch (_) {
      return null;
    }
  }

  /// 按种子名认「哪部番的第几集」：只发作品名，联网识别关着时
  /// 只用缓存；认不准返回 null，界面上让用户手动选。
  /// 媒体库里认得这部作品时，它在媒体库里的名字（Bangumi 缓存里的中文名，没有时用识别时记下
  /// 的作品名）；认不得时 null。只查本地，不联网（订阅预览的组名）。
  Future<String?> libraryNameFor(String releaseTitle, {int? season}) async {
    try {
      final store = await _storeOf();
      final hit = await store.subjectForReleaseTitle(releaseTitle, season: season);
      if (hit == null) return null;
      final cached = await store.cachedSubject(hit.subjectId);
      if (cached != null) return cached.displayName;
      return hit.workTitle.isEmpty ? null : hit.workTitle;
    } catch (_) {
      return null;
    }
  }

  /// 联网识别开着没有（订阅对话框里「是哪部番」那一块的写法用）。
  Future<bool> onlineRecognitionEnabled() async {
    try {
      return (await recognition.repositoryFor(await _storeOf())).client.isEnabled;
    } catch (_) {
      return false;
    }
  }

  /// qBittorrent 上的这个保存位置下完会不会入库：对应到摩多的哪个来源、在不在扫描范围里
  /// （订阅的保存位置那一行用）。只查本地。
  Future<({String state, MoSourceRef? source, String relPath})> saveTargetOf(String qbitPath) async {
    final at = mapPath(qbitPath);
    if (at == null) return (state: 'unmapped', source: null, relPath: '');
    try {
      final roots = await (await _storeOf()).roots();
      final inScope = roots.any((r) => r.source == at.source && r.covers(at.relPath));
      return (state: inScope ? 'inScope' : 'notInScope', source: at.source, relPath: at.relPath);
    } catch (_) {
      return (state: 'notInScope', source: at.source, relPath: at.relPath);
    }
  }

  /// Bangumi 缓存里的条目详情；没有缓存时 null。只查本地，不联网。
  Future<MoBgmSubject?> cachedSubject(int id) async {
    try {
      return await (await _storeOf()).cachedSubject(id);
    } catch (_) {
      return null;
    }
  }

  /// 媒体库里这个条目已有的集（文件里的数）；查不到时空集。只查本地。[peers]：看另一台摩多上有的。
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async {
    try {
      return await (await _storeOf()).fileEpisodesOfSubject(subjectId, peers: peers);
    } catch (_) {
      return const {};
    }
  }

  /// 媒体库里这个条目已有的章节和这个条目的章节缓存（「库里已有这一集」比章节用）。
  /// 只查本地，查不到时都是空的。[peers] 同 [libraryEpisodesOf]。
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async {
    try {
      final store = await _storeOf();
      return (ids: await store.fileEpisodeIdsOfSubject(subjectId, peers: peers), chapters: await store.cachedEpisodes(subjectId));
    } catch (_) {
      return (ids: const <int>{}, chapters: null);
    }
  }

  /// 上一次 [guess] 没认出来，是因为连不上 Bangumi（网络问题或者需要代理）。
  bool lastGuessUnreachable = false;

  Future<MoDownloadGuess?> guess(String torrentName) async {
    lastGuessUnreachable = false;
    try {
      final w = MoWorkInfo.of(torrentName, const []);
      final store = await _storeOf();
      final repo = await recognition.repositoryFor(store);
      // 先看媒体库里有没有同名的、已经认出来的文件（新的一集最常见），不联网。
      final title = w.release.title;
      if (title != null && title.isNotEmpty) {
        final hit = await store.subjectForReleaseTitle(title, season: w.season);
        if (hit != null) {
          MoBgmSubject? subject;
          try {
            subject = await repo.subject(hit.subjectId);
          } catch (_) {}
          subject ??= MoBgmSubject(id: hit.subjectId, name: hit.workTitle);
          // 集号就是文件里的数：「- 53」写第 53 集，不换算成条目内第几集，
          // 和首页、播放层一致。
          return MoDownloadGuess(subject: subject, episode: w.release.episode);
        }
      }
      final group = MoRecGroup(groupDir: '', files: [
        MoRecFile(
          relPath: torrentName,
          title: w.release.title,
          season: w.season,
          episode: w.release.episode,
          kind: w.kind?.name,
          year: w.year,
          searchTitles: w.searchTitles,
        ),
      ]);
      final r = await MoRecognizer(repo).recognize(group);
      lastGuessUnreachable = r.state == MoRecState.error && r.connectivity;
      if (r.state != MoRecState.auto || r.subject == null) return null;
      final match = r.files[torrentName];
      return MoDownloadGuess(subject: r.subject!, episode: w.release.episode ?? match?.episodeNumber);
    } on MoBangumiDisabled {
      return null;
    } catch (e) {
      debugPrint('[MoDownloads] 加任务时识别出错: $e');
      return null;
    }
  }

  /// 「不对，手动选」的搜索。
  Future<List<MoBgmSubject>> searchSubjects(String keyword) async {
    final MoBangumiRepository repo = await recognition.repositoryFor(await _storeOf());
    return repo.search(keyword);
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    if (_watchingManaged) managed.removeListener(notifyListeners);
    _disposed = true;
    _timer?.cancel();
    _client?.close();
    super.dispose();
  }
}
