import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart' show MoCollection;
import 'package:shared_preferences/shared_preferences.dart';

/// 网络来源「定时检查」的间隔（每个来源一个下拉；改的是第二层「顶层两级」）。
enum MoCheckEvery {
  m30('每 30 分钟', Duration(minutes: 30)),
  h2('每 2 小时', Duration(hours: 2)),
  day('每天', Duration(days: 1)),
  manual('只手动', null);

  const MoCheckEvery(this.label, this.every);
  final String label;
  final Duration? every;

  static MoCheckEvery parse(String? v) => values.firstWhere((e) => e.name == v, orElse: () => MoCheckEvery.h2);
}

/// 一个网络来源上一次检查的样子（设置里那一行）。
@immutable
class MoRemoteCheckStatus {
  const MoRemoteCheckStatus({this.checkedAt, this.error, this.failures = 0});
  final DateTime? checkedAt;

  /// 上一次没检查成的原因（连不上、没有权限……）；检查成了时 null。
  final String? error;

  /// 接连没检查成几次（按它拉长间隔）。
  final int failures;
}

/// 网络来源（WebDAV、SMB）的定时检查。网络来源没有变动通知，
/// 只能定时去问，按要紧程度分三层：
///
/// 1. **在追的番**：在看的番、最近 30 天进过新集的番所在的作品文件夹，各增量扫一次。每 [layer1Every]。
/// 2. **顶层两级**：扫描目录本身和它下面一层（发现新番的文件夹；新冒出来的文件夹接着扫）。每个来源可选
///    [MoCheckEvery]，默认每 2 小时。
/// 3. **整个来源**：增量扫描整个来源。每 [layer3Every]；SMB 列目录不给修改时间、每次都是全列，不定时，只在用户点扫描时做。
///
/// - 启动后 [startupDelay]、打开媒体库、从托盘回来（窗口回到前台）时补问第一、二层；离上次补问不到 [kickGap] 的不问。
/// - 连不上时按 [backoff] 拉长（5 分钟、15 分钟、1 小时、4 小时），检查成一次就恢复；一律不删东西（和扫描时「找不到了」不马上删是一个规矩）。
/// - 都排进扫描队列的后台那一档：播放时不跑；每个来源两次列目录之间至少隔它的最小间隔。
/// - 只问用户自己加的来源，不发别的请求；没有网络来源时一个定时器都不排。
class MoRemoteChecks extends ChangeNotifier with WidgetsBindingObserver {
  MoRemoteChecks({
    Future<MoLibraryStore> Function()? store,
    MoLibraryScanner? scanner,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timer,
    Set<int> Function()? watching,
    bool observeLifecycle = true,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _scanner = scanner,
        _clock = clock ?? DateTime.now,
        _timer = timer ?? Timer.new,
        _watching = watching ?? _defaultWatching,
        _observeLifecycle = observeLifecycle;

  static MoRemoteChecks? _instance;
  static MoRemoteChecks get instance => _instance ??= MoRemoteChecks();
  @visibleForTesting
  static set debugInstance(MoRemoteChecks? v) => _instance = v;

  static const Duration layer1Every = Duration(minutes: 30);
  static const Duration layer3Every = Duration(days: 1);
  static const Duration startupDelay = Duration(minutes: 1);
  static const Duration kickGap = Duration(minutes: 10);

  /// 在追的番：最近这么久进过新集的也算（在播的）。
  static const Duration recentWindow = Duration(days: 30);

  /// 第一层一轮最多问多少个作品文件夹（在看的在前，再按新集进来的先后）。
  static const int layer1Limit = 40;

  /// 连不上时第几次以后等多久再试。
  static const List<Duration> backoff = [Duration(minutes: 5), Duration(minutes: 15), Duration(hours: 1), Duration(hours: 4)];

  static const String everyKey = 'moduo_remote_check_every';
  static const String statusKey = 'moduo_remote_check_status';

  final Future<MoLibraryStore> Function() _storeOf;
  final MoLibraryScanner? _scanner;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timer;
  final Set<int> Function() _watching;
  final bool _observeLifecycle;

  MoLibraryScanner get scanner => _scanner ?? MoLibraryScanner.instance;

  final Map<String, _Src> _srcs = {};
  Map<String, MoCheckEvery> _every = {};
  Map<String, MoRemoteCheckStatus> _status = {};
  bool _attached = false;
  Timer? _startup;
  DateTime? _lastKick;

  /// 在看的番（番剧索引里收藏状态是「在看」的）。
  static Set<int> _defaultWatching() => {
        for (final e in MoSeriesIndex.instance.entries)
          if (e.collection == MoCollection.doing) e.subjectId,
      };

  /// 测试、设置页用：现在定时检查着的网络来源。
  Set<MoSourceRef> get sources => {for (final s in _srcs.values) s.source};

  /// 测试用：有没有排着的定时器。
  @visibleForTesting
  bool get hasTimers => _startup != null || _srcs.values.any((s) => s.timer != null);

  MoCheckEvery everyOf(MoSourceRef s) => _every[s.key] ?? MoCheckEvery.h2;
  MoRemoteCheckStatus? statusOf(MoSourceRef s) => _status[s.key];

  /// 外框启动时调：读设置，有网络来源时排定时检查和启动后的补问。来源加了、移除了时重新对一遍。
  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final every = prefs.getString(everyKey);
      if (every != null) {
        _every = {for (final e in (jsonDecode(every) as Map).entries) '${e.key}': MoCheckEvery.parse('${e.value}')};
      }
      final status = prefs.getString(statusKey);
      if (status != null) {
        _status = {
          for (final e in (jsonDecode(status) as Map).entries)
            '${e.key}': MoRemoteCheckStatus(
              checkedAt: (e.value as Map)['at'] is int ? DateTime.fromMillisecondsSinceEpoch((e.value as Map)['at'] as int) : null,
              error: (e.value as Map)['error'] as String?,
            ),
        };
      }
    } catch (_) {}
    MoLibraryScope.revision.addListener(_onScopeChanged);
    if (_observeLifecycle) WidgetsBinding.instance.addObserver(this);
    await sync();
    if (_srcs.isNotEmpty) {
      _startup = _timer(startupDelay, () {
        _startup = null;
        kick(force: true);
      });
    }
  }

  void _onScopeChanged() => unawaited(sync());

  /// 按现在的扫描目录对一遍网络来源：新的排上，去掉的停下；一个都没有时不留定时器。
  Future<void> sync() async {
    if (!_attached) return;
    Set<MoSourceRef> remote;
    try {
      remote = {for (final r in await (await _storeOf()).roots()) if (r.source.kind.isRemote && r.source.kind.ownedHere) r.source};
    } catch (_) {
      return;
    }
    for (final k in _srcs.keys.where((k) => !remote.any((s) => s.key == k)).toList()) {
      _srcs.remove(k)!.timer?.cancel();
    }
    final now = _clock();
    for (final s in remote) {
      if (_srcs.containsKey(s.key)) continue;
      final src = _Src(s)
        ..due1 = now.add(layer1Every)
        ..due2 = everyOf(s).every == null ? null : now.add(everyOf(s).every!)
        ..due3 = s.kind == MoSourceKind.smb ? null : now.add(layer3Every);
      _srcs[s.key] = src;
      _schedule(src);
    }
    if (_srcs.isEmpty) {
      _startup?.cancel();
      _startup = null;
    }
    notifyListeners();
  }

  /// 设置里改了一个来源的检查间隔：存下，按新的排。
  Future<void> setEvery(MoSourceRef s, MoCheckEvery e) async {
    _every = {..._every, s.key: e};
    try {
      await (await SharedPreferences.getInstance()).setString(everyKey, jsonEncode({for (final x in _every.entries) x.key: x.value.name}));
    } catch (_) {}
    final src = _srcs[s.key];
    if (src != null) {
      src.due2 = e.every == null ? null : _clock().add(e.every!);
      _schedule(src);
    }
    notifyListeners();
  }

  /// 打开媒体库时（媒体库页变成当前页）：补问第一、二层。
  void libraryOpened() => kick();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从托盘回来、窗口回到前台：补问第一、二层。
    if (state == AppLifecycleState.resumed) kick();
  }

  /// 补问第一、二层：离上次补问不到 [kickGap] 的不问（[force] 时照问）；连不上正在拉长间隔的来源不问。
  /// 启动后 [startupDelay] 以内的不问：启动时窗口拿到焦点、打开媒体库都会来问，统一等启动后那一次（缺陷「扫描反复」：
  /// 以前一启动就问，一分钟后又强制问一遍）。
  void kick({bool force = false}) {
    if (!_attached || _srcs.isEmpty) return;
    if (!force && _startup != null) return;
    final now = _clock();
    final last = _lastKick;
    if (!force && last != null && now.difference(last) < kickGap) return;
    _lastKick = now;
    for (final src in _srcs.values) {
      if (src.backoffUntil != null && now.isBefore(src.backoffUntil!)) continue;
      // 第二层选了「只手动」的来源，补问时也不问它。
      unawaited(_run(src, {1, if (everyOf(src.source).every != null) 2}));
    }
  }

  void _schedule(_Src src) {
    src.timer?.cancel();
    src.timer = null;
    final now = _clock();
    DateTime? next;
    for (final d in [src.due1, src.due2, src.due3]) {
      if (d != null && (next == null || d.isBefore(next))) next = d;
    }
    final back = src.backoffUntil;
    if (back != null && back.isAfter(now)) next = back;
    if (next == null) return;
    var wait = next.difference(now);
    if (wait < Duration.zero) wait = Duration.zero;
    src.timer = _timer(wait, () {
      src.timer = null;
      if (!_srcs.containsValue(src)) return;
      final t = _clock();
      final layers = <int>{
        if (!src.due1.isAfter(t)) 1,
        if (src.due2 != null && !src.due2!.isAfter(t)) 2,
        if (src.due3 != null && !src.due3!.isAfter(t)) 3,
      };
      // 连不上后到点重试：至少问第一、二层。
      if (layers.isEmpty) layers.addAll(const {1, 2});
      unawaited(_run(src, layers));
    });
  }

  Future<void> _run(_Src src, Set<int> layers) async {
    // 正在跑：记下来，这一轮跑完再补上（定时到点和补问撞在一起时不丢）。
    if (src.running) {
      src.pending.addAll(layers);
      return;
    }
    src.running = true;
    final s = src.source;
    final errors = <String>[];
    void take(MoScanResult? r) {
      if (r != null) errors.addAll(r.errors);
    }

    final full = layers.contains(3) && s.kind != MoSourceKind.smb;
    try {
      final store = await _storeOf();
      if (full) {
        // 整个来源走一遍，第一、二层也就都问到了。
        take(await scanner.scanQuietly(only: s));
      } else if (layers.contains(1) || layers.contains(2)) {
        // 第一、二层这一轮要问的文件夹并成一个任务（缺陷「扫描反复」：以前一个文件夹一个任务）。
        final targets = <MoFolderTarget>[
          if (layers.contains(1))
            for (final dir in await store.watchedFolders(s, _watching(), _clock().subtract(recentWindow), limit: layer1Limit))
              (relPath: dir, depth: null),
          if (layers.contains(2))
            for (final r in await store.roots())
              if (r.source == s) (relPath: r.relPath, depth: 1),
        ];
        // 顶层下面新冒出来的文件夹（记下了位置、还没列过）接着扫。
        take(await scanner.scanFolders(s, targets, priority: MoScanPriority.background, thenUnlisted: layers.contains(2)));
      }
    } catch (e) {
      errors.add('$e');
    } finally {
      src.running = false;
    }
    final now = _clock();
    if (errors.isNotEmpty) {
      src.failures++;
      src.backoffUntil = now.add(backoff[(src.failures - 1).clamp(0, backoff.length - 1)]);
      _status = {..._status, s.key: MoRemoteCheckStatus(checkedAt: _status[s.key]?.checkedAt, error: errors.first, failures: src.failures)};
    } else {
      src.failures = 0;
      src.backoffUntil = null;
      _status = {..._status, s.key: MoRemoteCheckStatus(checkedAt: now)};
      if (layers.contains(1) || full) src.due1 = now.add(layer1Every);
      if (layers.contains(2) || full) src.due2 = everyOf(s).every == null ? null : now.add(everyOf(s).every!);
      if (layers.contains(3) && src.due3 != null) src.due3 = now.add(layer3Every);
    }
    unawaited(_saveStatus());
    if (_srcs.containsValue(src)) {
      final more = {...src.pending}..removeAll(errors.isEmpty ? layers : const <int>{});
      src.pending.clear();
      if (more.isNotEmpty && errors.isEmpty) {
        unawaited(_run(src, more));
      } else {
        _schedule(src);
      }
    }
    notifyListeners();
  }

  Future<void> _saveStatus() async {
    try {
      await (await SharedPreferences.getInstance()).setString(statusKey, jsonEncode({
        for (final e in _status.entries) e.key: {'at': e.value.checkedAt?.millisecondsSinceEpoch, 'error': e.value.error},
      }));
    } catch (_) {}
  }

  /// 测试用：马上跑一次这个来源的这几层（不等定时器）。
  @visibleForTesting
  Future<void> debugRun(MoSourceRef s, Set<int> layers) async {
    final src = _srcs[s.key];
    if (src != null) await _run(src, layers);
  }

  @override
  void dispose() {
    _startup?.cancel();
    for (final s in _srcs.values) {
      s.timer?.cancel();
    }
    _srcs.clear();
    if (_attached) {
      MoLibraryScope.revision.removeListener(_onScopeChanged);
      if (_observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}

class _Src {
  _Src(this.source);
  final MoSourceRef source;
  late DateTime due1;
  DateTime? due2;
  DateTime? due3;
  Timer? timer;
  int failures = 0;
  DateTime? backoffUntil;
  bool running = false;

  /// 跑着的时候又到点、又补问的几层。
  final Set<int> pending = {};
}
