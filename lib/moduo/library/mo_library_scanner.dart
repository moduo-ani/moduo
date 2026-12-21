import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite_guard.dart' show moSqliteRetryOnceIfBusy;
import 'package:nipaplay/moduo/platform/mo_volume_info.dart';
import 'package:sqflite/sqflite.dart' show DatabaseException;
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 扫描目录所在的盘换了一块（卷序列号变了）。
class MoOtherVolume implements Exception {
  const MoOtherVolume();
}

/// 设置里那个扫描目录写的原因。
const String moOtherVolumeText = '不是原来的磁盘，未扫描';

/// 扫描进度。
@immutable
class MoScanProgress {
  const MoScanProgress({
    this.sourceLabel = '',
    this.dirsRead = 0,
    this.dirsSkipped = 0,
    this.added = 0,
    this.removed = 0,
    this.sourcesLeft = 0,
  });

  final String sourceLabel;

  /// 这个来源后面还有几个来源要扫（进度条第二行「后面还有 1 个来源」）。
  final int sourcesLeft;

  /// 真正列过的文件夹数。
  final int dirsRead;

  /// 没变、没有重读的文件夹数。
  final int dirsSkipped;
  final int added;
  final int removed;

  MoScanProgress copyWith({
    String? sourceLabel,
    int? dirsRead,
    int? dirsSkipped,
    int? added,
    int? removed,
    int? sourcesLeft,
  }) =>
      MoScanProgress(
        sourceLabel: sourceLabel ?? this.sourceLabel,
        dirsRead: dirsRead ?? this.dirsRead,
        dirsSkipped: dirsSkipped ?? this.dirsSkipped,
        added: added ?? this.added,
        removed: removed ?? this.removed,
        sourcesLeft: sourcesLeft ?? this.sourcesLeft,
      );
}

/// 一次扫描的结果。
@immutable
class MoScanResult {
  const MoScanResult({
    required this.progress,
    this.cancelled = false,
    this.errors = const <String>[],
    required this.finishedAt,
  });

  final MoScanProgress progress;
  final bool cancelled;

  /// 每个出错的扫描目录一条（「real-local：连不上」）。
  final List<String> errors;
  final DateTime finishedAt;
}

/// 扫描任务的优先级（前面的先跑）。
enum MoScanPriority {
  /// 用户点的扫描、文件管理里的刷新。
  user,

  /// 下完任务入库。
  download,

  /// 本机监视到的变动：只扫变动的文件夹。播放时不跑。
  watch,

  /// 后台：过一阵再看一次有疑点的文件夹（[MoLibraryMissingRules]）、启动后补扫、监视不了的扫描目录定时查。播放时不跑。
  background,
}

/// 一批扫描里的一个文件夹和往下走几层（null 不限）。
typedef MoFolderTarget = ({String relPath, int? depth});

/// 队列里的一个扫描任务：扫描目录全部（或一个来源），一个文件夹，或者同一个来源的一批文件夹。
class _ScanJob {
  _ScanJob.full(this.only, this.priority)
      : source = null,
        relPath = null;
  _ScanJob.folder(MoSourceRef this.source, String this.relPath, this.priority, {this.depth}) : only = null;
  _ScanJob.batch(MoSourceRef this.source, List<MoFolderTarget> this.targets, this.priority, {this.thenUnlisted = false})
      : only = null,
        relPath = null;

  /// 一批文件夹（网络来源的定时检查一轮并成一个任务）；null 时不是这一种。
  List<MoFolderTarget>? targets;

  /// 一批跑完以后，接着列记下了位置、还没列过的文件夹（「顶层两级」新冒出来的）。
  bool thenUnlisted = false;

  /// 只往下走几层（网络来源的「顶层两级」）；null 是不限。
  int? depth;

  final MoSourceRef? only;
  final MoSourceRef? source;
  final String? relPath;
  MoScanPriority priority;
  final Completer<MoScanResult?> completer = Completer<MoScanResult?>();

  bool get isFull => source == null;
  bool get isBatch => targets != null;

  /// 用户点的、下完入库的：显示进度。监视和后台那两档不显示（缺陷「扫描反复」）。
  bool get foreground => priority.index < MoScanPriority.watch.index;
}

/// 摩多媒体库的扫描（所有扫描排一个队）。
///
/// - 只扫用户勾选的目录（`scan_roots`），**没勾的目录任何时候都不读**：列目录都
///   经过 [_GuardedLister]，不在扫描目录里的路径直接拒绝；
/// - 只在有人要扫时扫（[scan]、[scanFolder]），没有定时器、不监视文件；唯一的例外是有疑点的文件夹
///   （一次列表要去掉一大片，先没当真）过 [MoLibraryMissingRules.recheckAfter] 后在后台再列一次；
/// - 所有扫描排一个队，同一时间只跑一个：同样的请求合并（扫描中再调 [scan] 拿到的是同一个结果），
///   按 [MoScanPriority] 先后跑；正在跑后面一档的，列完手上这个文件夹就先让前面一档的跑，跑完接着来；
/// - 播放时后台那一档不跑，停止播放 [resumeAfterPlayback] 后接着跑；
/// - 能中途 [cancel]：每列完一个文件夹看一次，已经写进库的保留；排着的后台任务一起取消；
/// - 增量：本机文件夹看自己的修改时间，没变就不重读，直接用库里记的子文件夹；
///   远程来源列父文件夹时会拿到子文件夹的修改时间，没变而且下面没有子文件夹的
///   不重读（远程拿不到更深层的变化，有子文件夹的照样列）；
/// - 远程来源两次列目录之间至少隔 [MoLibraryLister.minInterval]；
/// - 不读文件内容。
class MoLibraryScanner extends ChangeNotifier {
  MoLibraryScanner({
    Future<MoLibraryStore> Function()? store,
    Future<MoLibraryLister?> Function(MoSourceRef source)? listerFor,
    Future<void> Function(Duration)? delay,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timer,
    int? Function(String path)? volumeSerial,
  })  : _volumeSerial = volumeSerial ?? MoVolumeInfo.serialOf,
        _storeOf = store ?? MoLibraryStore.instance,
        _listerFor = listerFor ?? MoLibrarySources.listerFor,
        _delay = delay ?? Future<void>.delayed,
        _clock = clock ?? DateTime.now,
        _timer = timer ?? Timer.new;

  static final MoLibraryScanner instance = MoLibraryScanner();

  /// 一个扫描目录下最多走多深、一次最多列多少个文件夹（防环路和误选整个盘）。
  static const int maxDepth = 16;
  static const int maxDirsPerScan = 50000;

  /// 停止播放以后多久，后台扫描接着跑。
  static const Duration resumeAfterPlayback = Duration(seconds: 30);

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<MoLibraryLister?> Function(MoSourceRef source) _listerFor;
  final Future<void> Function(Duration) _delay;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timer;

  /// 本机路径所在盘的卷序列号（[MoVolumeInfo.serialOf]）。
  final int? Function(String path) _volumeSerial;

  final List<_ScanJob> _queue = [];

  /// 每个来源上一次列目录的时间：远程来源两次列目录之间至少隔 [MoLibraryLister.minInterval]，跨扫描任务也算。
  final Map<String, DateTime> _lastListAt = {};

  /// 正在跑的任务（让给前面一档时是那个前面的）。
  _ScanJob? _running;
  bool _pumping = false;
  bool _debugScanning = false;
  bool _cancelRequested = false;
  MoScanProgress _progress = const MoScanProgress();
  MoScanResult? _lastResult;
  DateTime? _lastNotify;

  /// 有扫描任务在跑（哪一档都算）：库会变，读库的地方（番剧列表、识别、文件夹）等它停了再重读。
  bool get isScanning => _running != null || _debugScanning;

  /// 用户点的、下完入库的扫描在跑或者在排：只有这时界面上显示扫描进度、「立即扫描」变成「扫描中」。监视和后台那两档
  /// 安安静静地跑，不占进度条（缺陷「扫描反复」）。
  bool get isForegroundScanning => _debugScanning || _queuedAndRunning.any((j) => j.foreground);

  /// 后台（监视、后台那两档）正在扫的来源；扫全部来源、或者没在跑后台任务时 null。设置里那个来源的一行写一个安静的状态。
  MoSourceRef? get backgroundSource {
    final j = _running;
    if (j == null || j.foreground) return null;
    return j.source ?? j.only;
  }

  /// 测试用：跑过几个扫描任务。
  @visibleForTesting
  int debugJobsRun = 0;

  MoScanProgress get progress => _progress;

  /// 测试用：摆出「正在扫描」的样子（不读任何来源）；给 null 收起。
  @visibleForTesting
  void debugSetScanning(MoScanProgress? progress) {
    _debugScanning = progress != null;
    _progress = progress ?? const MoScanProgress();
    notifyListeners();
  }

  /// 测试用：排着还没跑的任务数。
  @visibleForTesting
  int get debugQueued => _queue.length;

  /// 正在扫的是哪个来源（只扫一个来源时，那一行的「扫描」变成「扫描中」）；扫全部时 null。
  MoSourceRef? get scanningOnly => _scanningOnly;
  MoSourceRef? _scanningOnly;
  MoScanResult? get lastResult => _lastResult;

  /// 启动时：库里有疑点的文件夹排好复查（只读数据库，不读来源）。
  Future<void> attach() => _scheduleRecheck();

  /// 扫描全部勾选的目录（[only] 给了时只扫这个来源）。已经在扫、在排的同样请求合并成一个。
  Future<MoScanResult> scan({MoSourceRef? only}) async {
    final result = await _enqueueFull(only, MoScanPriority.user);
    return result ?? MoScanResult(progress: const MoScanProgress(), cancelled: true, finishedAt: _clock());
  }

  /// 在后台扫（启动后补扫、监视不了的扫描目录定时查）：排在后面，播放时不跑。没跑（被取消）时 null。
  Future<MoScanResult?> scanQuietly({MoSourceRef? only, MoScanPriority priority = MoScanPriority.background}) =>
      _enqueueFull(only, priority);

  /// 只增量扫一个文件夹（下载完成后入库用；文件管理的刷新用 [MoScanPriority.user]）。这个文件夹必须
  /// 在勾选的扫描目录里；不在的返回 null，**一个字节也不读**（没勾的目录任何时候都不读）。
  /// 从包含它的扫描目录往下走到它（库里记着的文件夹直接用，没记着的列一下上一级），再只扫它和它下面。
  /// 排在队里，前面有别的扫描时等它们。
  Future<MoScanResult?> scanFolder(MoSourceRef source, String relPath,
      {MoScanPriority priority = MoScanPriority.download, int? depth}) async {
    final store = await _storeOf();
    final covered = (await _rootsOf(store)).any((r) => r.source == source && r.covers(relPath));
    if (!covered) return null;
    return _enqueueFolder(source, relPath, priority, depth: depth);
  }

  /// 同一个来源的一批文件夹并成一个任务（网络来源的定时检查一轮）：一个一个文件夹排任务时，扫描状态
  /// 一开一关、进度一次次从 0 数起。不在勾选的扫描目录里的文件夹跳过，**一个字节也不读**。[thenUnlisted]：跑完接着
  /// 列这个来源记下了位置、还没列过的文件夹。哪一个出错就停下（连不上时不接着问）。没有要扫的时返回 null。
  Future<MoScanResult?> scanFolders(MoSourceRef source, List<MoFolderTarget> targets,
      {MoScanPriority priority = MoScanPriority.background, bool thenUnlisted = false}) async {
    final store = await _storeOf();
    final roots = [for (final r in await _rootsOf(store)) if (r.source == source) r];
    final covered = [for (final t in targets) if (roots.any((r) => r.covers(t.relPath))) t];
    if (covered.isEmpty && !(thenUnlisted && roots.isNotEmpty)) return null;
    // 排着的同一个来源、同一档的一批：并进去。
    for (final j in _queue) {
      if (j.isBatch && j.source == source && j.priority == priority) {
        for (final t in covered) {
          if (!j.targets!.any((x) => x.relPath == t.relPath && x.depth == t.depth)) j.targets!.add(t);
        }
        j.thenUnlisted = j.thenUnlisted || thenUnlisted;
        return j.completer.future;
      }
    }
    return _add(_ScanJob.batch(source, [...covered], priority, thenUnlisted: thenUnlisted));
  }

  // ------------------------------------------------------------------
  // 队列
  // ------------------------------------------------------------------

  /// 归本机扫的扫描目录（另一台摩多的由它自己扫）。
  static Future<List<MoScanRoot>> _rootsOf(MoLibraryStore store) async =>
      [for (final r in await store.roots()) if (r.source.kind.ownedHere) r];

  Iterable<_ScanJob> get _queuedAndRunning => [if (_running != null) _running!, ..._queue];

  Future<MoScanResult?> _enqueueFull(MoSourceRef? only, MoScanPriority priority) {
    for (final j in _queuedAndRunning) {
      if (j.isFull && (j.only == null || j.only == only)) {
        if (priority.index < j.priority.index) j.priority = priority;
        return j.completer.future;
      }
    }
    final job = _ScanJob.full(only, priority);
    if (only == null) {
      // 扫全部：排着的只扫一个来源的并进来。
      for (final j in _queue.where((j) => j.isFull).toList()) {
        _queue.remove(j);
        if (j.priority.index < job.priority.index) job.priority = j.priority;
        j.completer.complete(job.completer.future);
      }
    }
    return _add(job);
  }

  Future<MoScanResult?> _enqueueFolder(MoSourceRef source, String relPath, MoScanPriority priority, {int? depth}) {
    // 排着的、包含这个文件夹的直接用（正在跑的可能已经走过这里，不算）。只往下走几层的不顶替走得更深的。
    for (final j in _queue) {
      if (!j.isFull &&
          j.source == source &&
          moRelWithin(relPath, j.relPath!) &&
          (j.depth == null || (depth != null && j.relPath == relPath && j.depth! >= depth))) {
        if (priority.index < j.priority.index) j.priority = priority;
        return j.completer.future;
      }
    }
    final job = _ScanJob.folder(source, relPath, priority, depth: depth);
    // 排着的、在这个文件夹下面的并进来（这一个不限层数时）。
    for (final j in _queue.where((j) => depth == null && !j.isFull && j.source == source && moRelWithin(j.relPath!, relPath)).toList()) {
      _queue.remove(j);
      if (j.priority.index < job.priority.index) job.priority = j.priority;
      j.completer.complete(job.completer.future);
    }
    return _add(job);
  }

  Future<MoScanResult?> _add(_ScanJob job) {
    _queue.add(job);
    // 用户点的排上了：「立即扫描」马上变成「扫描中」（前面可能还有后台任务在跑完手上那个文件夹）。
    if (job.foreground && _pumping) notifyListeners();
    unawaited(_pump());
    return job.completer.future;
  }

  /// 下一个能跑的（[below] 给了时只要比它靠前的那一档）。播放时后台那一档不跑。
  _ScanJob? _takeNext({MoScanPriority? below}) {
    _ScanJob? best;
    for (final j in _queue) {
      if (below != null && j.priority.index >= below.index) continue;
      if (j.priority.index >= MoScanPriority.watch.index && backgroundPaused) continue;
      if (best == null || j.priority.index < best.priority.index) best = j;
    }
    if (best != null) _queue.remove(best);
    return best;
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      var job = _takeNext();
      while (job != null) {
        _cancelRequested = false;
        _running = job;
        notifyListeners();
        MoScanResult? result;
        MoStartupTrace.mark('bg scan-start ${job.priority.name}');
        try {
          result = await _execute(job);
        } catch (e) {
          debugPrint('[MoLibraryScanner] 扫描出错: ${e.runtimeType}');
        }
        MoStartupTrace.mark('bg scan-end');
        final next = _takeNext();
        if (next == null) {
          // 队空了：先收起「扫描中」，再把结果交出去（和以前一样，等扫描的拿到结果时已经不在扫了）。
          _running = null;
          _scanningOnly = null;
          notifyListeners();
        }
        job.completer.complete(result);
        job = next;
      }
    } finally {
      _pumping = false;
      if (_running != null) {
        _running = null;
        _scanningOnly = null;
        notifyListeners();
      }
      // 收尾时（比如上面通知时）又有人排了任务：接着跑。
      if (_queue.any((j) => j.priority.index < MoScanPriority.watch.index || !backgroundPaused)) unawaited(_pump());
      unawaited(_scheduleRecheck());
    }
  }

  Future<MoScanResult?> _execute(_ScanJob job) async {
    final id = ++debugJobsRun;
    // 每个任务开始、结束各一行（不写路径）：实跑时数任务、看花了多久。
    final kind = job.isBatch ? 'batch(${job.targets!.length}${job.thenUnlisted ? '+unlisted' : ''})' : job.isFull ? 'full' : 'folder';
    final from = (job.source ?? job.only)?.kind.name ?? 'all';
    debugPrint('[MoLibraryScanner] 任务开始 #$id $kind ${job.priority.name} $from');
    final sw = Stopwatch()..start();
    final r = await _executeJob(job);
    debugPrint('[MoLibraryScanner] 任务结束 #$id 列了 ${r?.progress.dirsRead ?? 0} 个文件夹，'
        '${r?.errors.length ?? 0} 个错误${r?.cancelled == true ? '，取消了' : ''}，${sw.elapsedMilliseconds} 毫秒');
    return r;
  }

  Future<MoScanResult?> _executeJob(_ScanJob job) async {
    if (job.isBatch) return _runBatch(job);
    if (job.isFull) {
      _scanningOnly = job.only;
      return _run(job.only);
    }
    _scanningOnly = null;
    final store = await _storeOf();
    final covering = (await _rootsOf(store)).where((r) => r.source == job.source && r.covers(job.relPath!)).toList()
      ..sort((a, b) => b.relPath.length.compareTo(a.relPath.length));
    if (covering.isEmpty) return null;
    return _runFolder(store, covering.first, job.relPath!, depth: job.depth);
  }

  /// 每列一个文件夹之前：有比正在跑的靠前一档的，先跑它们（跑完接着来）；后台那一档在播放时停在这里等。
  Future<void> _yield() async {
    final current = _running;
    if (current == null) return;
    while (!_cancelRequested) {
      final urgent = _takeNext(below: current.priority);
      if (urgent != null) {
        final saved = (_progress, _scanningOnly);
        _running = urgent;
        notifyListeners();
        MoScanResult? result;
        try {
          result = await _execute(urgent);
        } catch (e) {
          debugPrint('[MoLibraryScanner] 扫描出错: ${e.runtimeType}');
        }
        _running = current;
        _progress = saved.$1;
        _scanningOnly = saved.$2;
        urgent.completer.complete(result);
        _notify(force: true);
        continue;
      }
      if (current.priority.index >= MoScanPriority.watch.index && backgroundPaused) {
        await (_resumed ??= Completer<void>()).future;
        continue;
      }
      return;
    }
  }

  // ------------------------------------------------------------------
  // 播放时暂停后台扫描
  // ------------------------------------------------------------------

  bool _playing = false;
  bool _coolingDown = false;
  Timer? _resumeTimer;
  Completer<void>? _resumed;

  /// 后台那一档现在不跑（正在播放，或者停止播放还不到 [resumeAfterPlayback]）。
  bool get backgroundPaused => _playing || _coolingDown;

  /// 播放器告诉扫描器现在是不是在播（壳里跟着播放状态调）。
  void setPlaybackActive(bool playing) {
    if (playing == _playing) return;
    _playing = playing;
    _resumeTimer?.cancel();
    _resumeTimer = null;
    if (playing) {
      _coolingDown = false;
      return;
    }
    _coolingDown = true;
    _resumeTimer = _timer(resumeAfterPlayback, () {
      _coolingDown = false;
      _resumeTimer = null;
      final r = _resumed;
      _resumed = null;
      r?.complete();
      unawaited(_pump());
    });
  }

  // ------------------------------------------------------------------
  // 有疑点的文件夹：过一阵再列一次
  // ------------------------------------------------------------------

  Timer? _recheckTimer;

  Future<void> _scheduleRecheck() async {
    if (_recheckTimer != null) return;
    List<({MoSourceRef source, String relPath, DateTime since})> suspects;
    try {
      suspects = await (await _storeOf()).suspectDirs();
    } catch (_) {
      return;
    }
    if (suspects.isEmpty || _recheckTimer != null) return;
    final now = _clock();
    final dueAt = suspects
        .map((s) => s.since.add(MoLibraryMissingRules.recheckAfter))
        .reduce((a, b) => a.isBefore(b) ? a : b);
    var wait = dueAt.difference(now) + const Duration(seconds: 1);
    if (wait < Duration.zero) wait = Duration.zero;
    _recheckTimer = _timer(wait, () {
      _recheckTimer = null;
      unawaited(_recheckDue());
    });
  }

  Future<void> _recheckDue() async {
    final store = await _storeOf();
    final now = _clock();
    final roots = await _rootsOf(store);
    for (final s in await store.suspectDirs()) {
      if (now.difference(s.since) < MoLibraryMissingRules.recheckAfter) continue;
      if (!roots.any((r) => r.source == s.source && r.covers(s.relPath))) continue;
      unawaited(_enqueueFolder(s.source, s.relPath, MoScanPriority.background));
    }
    unawaited(_scheduleRecheck());
  }

  /// 测试用：马上做一次「到期的疑点复查」（不等计时器）。
  @visibleForTesting
  Future<void> debugRecheckNow() => _recheckDue();

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _recheckTimer?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // 扫描本身
  // ------------------------------------------------------------------

  /// 一批文件夹（[scanFolders]）：一个一个跑，进度接着数；哪一个出错、取消了就停。
  Future<MoScanResult> _runBatch(_ScanJob job) async {
    final store = await _storeOf();
    final source = job.source!;
    _progress = const MoScanProgress();
    final errors = <String>[];
    var cancelled = false;
    final roots = [for (final r in await _rootsOf(store)) if (r.source == source) r];
    Future<bool> one(String rel, int? depth) async {
      final covering = roots.where((r) => r.covers(rel)).toList()..sort((a, b) => b.relPath.length.compareTo(a.relPath.length));
      if (covering.isEmpty) return true;
      final r = await _runFolder(store, covering.first, rel, depth: depth, fresh: false);
      errors.addAll(r.errors);
      cancelled = cancelled || r.cancelled;
      return r.errors.isEmpty && !r.cancelled && !_cancelRequested;
    }

    var ok = true;
    for (final t in [...job.targets!]) {
      if (!(ok = await one(t.relPath, t.depth))) break;
    }
    // 记下了位置、还没列过的：只看这一回开始时的那些（列的时候又记下的下一轮再说），不会自己喂自己。
    if (ok && job.thenUnlisted) {
      for (final dir in await store.unlistedDirs(source)) {
        if (!(ok = await one(dir, null))) break;
      }
    }
    final result = MoScanResult(progress: _progress, cancelled: cancelled, errors: errors, finishedAt: _clock());
    _keepResult(result);
    _notify(force: true);
    return result;
  }

  /// [fresh]：进度从 0 数起（一批里接着前一个数时 false）。
  Future<MoScanResult> _runFolder(MoLibraryStore store, MoScanRoot root, String relPath, {int? depth, bool fresh = true}) async {
    if (fresh) _progress = const MoScanProgress();
    final errors = <String>[];
    var cancelled = false;
    final rawLister = await _listerFor(root.source);
    if (rawLister == null) {
      errors.add('找不到这个来源，连接可能已删除');
    } else {
      final lister = _GuardedLister(rawLister, [root]);
      _progress = _progress.copyWith(sourceLabel: MoSourceName.of(rawLister.source));
      _notify(force: true);
      try {
        await _checkVolume(store, root);
        var rel = root.relPath;
        var locator = root.locator;
        final rest = relPath.length > rel.length
            ? relPath.substring(rel.isEmpty ? 0 : rel.length + 1).split('/').where((s) => s.isNotEmpty)
            : const <String>[];
        String? missing;
        for (final segment in rest) {
          final childRel = moRelJoin(rel, segment);
          final stored = await store.dir(root.source, childRel);
          if (stored != null && !stored.missing) {
            lister.allowStored(stored.locator);
            locator = stored.locator;
          } else {
            final last = _lastListAt[root.source.key];
            if (lister.minInterval > Duration.zero && last != null) {
              final wait = lister.minInterval - _clock().difference(last);
              if (wait > Duration.zero) await _delay(wait);
            }
            final entries = await lister.list(locator);
            _lastListAt[root.source.key] = _clock();
            // 撞上锁（外部进程读着库超过 busy_timeout）重做一次
            await moSqliteRetryOnceIfBusy('扫描写库', () => store.applyListing(
                source: root.source, relPath: rel, locator: locator, mtime: null, entries: entries, now: _clock()));
            await _noteNfo(store, lister, root.source, rel, entries);
            final hit = entries.where((e) => e.isDirectory && e.name == segment).firstOrNull;
            if (hit == null) {
              missing = childRel;
              break;
            }
            locator = hit.locator;
          }
          rel = childRel;
        }
        if (missing != null) {
          errors.add('找不到文件夹 $missing');
        } else {
          final target = MoScanRoot(id: root.id, source: root.source, relPath: relPath, locator: locator);
          final outcome = await _scanRoot(store, lister, target, maxDirsPerScan, depthLimit: depth);
          cancelled = outcome.cancelled;
        }
      } catch (e) {
        _logError('单个文件夹', e);
        errors.add(_describe(e));
      }
    }
    final result = MoScanResult(progress: _progress, cancelled: cancelled, errors: errors, finishedAt: _clock());
    _keepResult(result);
    _notify(force: true);
    return result;
  }

  /// 本机扫描目录：所在盘的卷序列号和记下的不一样（盘符被另一块盘占了）时当连不上，不扫，免得把记录当成「找不到了」。
  /// 第一次扫、或者以前没记过时记上。问不到序列号（盘不在、不是 Windows）时不管，交给列目录。
  /// 想认新的那块盘：在媒体来源里移除这个文件夹再加回来。
  Future<void> _checkVolume(MoLibraryStore store, MoScanRoot root) async {
    if (root.source.kind != MoSourceKind.local) return;
    final now = _volumeSerial(root.locator);
    if (now == null) return;
    final known = await store.rootVolumeSerial(root.id);
    if (known == null) {
      await moSqliteRetryOnceIfBusy('扫描记卷号', () => store.setRootVolumeSerial(root.id, now));
    } else if (known != now) {
      throw const MoOtherVolume();
    }
  }

  /// 请求取消正在跑的扫描；正在列的那个文件夹列完就停。排着的后台任务一起取消。
  void cancel() {
    if (_running == null) return;
    _cancelRequested = true;
    for (final j in _queue.where((j) => j.priority.index >= MoScanPriority.watch.index).toList()) {
      _queue.remove(j);
      j.completer.complete(null);
    }
    final r = _resumed;
    _resumed = null;
    r?.complete();
    notifyListeners();
  }

  bool get cancelRequested => _cancelRequested;

  Future<MoScanResult> _run(MoSourceRef? only) async {
    final store = await _storeOf();
    // 解析规则改过：先按存着的名字重新解析（不读来源）。
    await store.reparseStale();
    _progress = const MoScanProgress();
    final errors = <String>[];
    var cancelled = false;
    final roots = (await _rootsOf(store))
        .where((r) => only == null || r.source == only)
        .toList();
    // 按来源分组；同一来源里被别的扫描目录包含的不单独扫。
    final bySource = <MoSourceRef, List<MoScanRoot>>{};
    for (final root in roots) {
      bySource.putIfAbsent(root.source, () => <MoScanRoot>[]).add(root);
    }
    var dirBudget = maxDirsPerScan;
    var sourceIndex = 0;
    outer:
    for (final entry in bySource.entries) {
      final source = entry.key;
      final sourcesLeft = bySource.length - ++sourceIndex;
      final sourceRoots = entry.value
          .where((r) => !entry.value
              .any((o) => o.id != r.id && o.relPath != r.relPath && o.covers(r.relPath)))
          .toList();
      final rawLister = await _listerFor(source);
      if (rawLister == null) {
        for (final root in sourceRoots) {
          const message = '找不到这个来源，连接可能已删除';
          errors.add('${source.kind == MoSourceKind.local ? source.id : '已删除的连接'}：$message');
          await store.markRootScanned(root.id, error: message);
        }
        continue;
      }
      final lister = _GuardedLister(rawLister, sourceRoots);
      // 库里读出来的来源不带名字，连接又不在了时用列目录的那个带着的。
      _progress = _progress.copyWith(sourceLabel: MoSourceName.of(source.label.isNotEmpty ? source : rawLister.source), sourcesLeft: sourcesLeft);
      _notify(force: true);
      for (final root in sourceRoots) {
        if (_cancelRequested) {
          cancelled = true;
          break outer;
        }
        try {
          await _checkVolume(store, root);
          final outcome = await _scanRoot(store, lister, root, dirBudget);
          dirBudget -= outcome.dirs;
          if (outcome.cancelled) {
            cancelled = true;
            break outer;
          }
          await moSqliteRetryOnceIfBusy('扫描记时间', () => store.markRootScanned(root.id, at: _clock()));
        } catch (e) {
          _logError('扫描目录', e);
          final message = _describe(e);
          errors.add('${_progress.sourceLabel}：$message');
          await store.markRootScanned(root.id, error: message);
        }
      }
    }
    final result = MoScanResult(
      progress: _progress,
      cancelled: cancelled,
      errors: errors,
      finishedAt: _clock(),
    );
    _keepResult(result);
    _notify(force: true);
    return result;
  }

  Future<({int dirs, bool cancelled})> _scanRoot(
    MoLibraryStore store,
    _GuardedLister lister,
    MoScanRoot root,
    int budget, {
    int? depthLimit,
  }) async {
    final source = root.source;
    // (相对路径, locator, 父文件夹列目录时报的修改时间, 深度)
    final stack = <(String, String, DateTime?, int)>[(root.relPath, root.locator, null, 0)];
    var dirs = 0;
    while (stack.isNotEmpty) {
      if (_cancelRequested) return (dirs: dirs, cancelled: true);
      if (dirs >= budget) break;
      final (rel, locator, reported, depth) = stack.removeLast();
      final stored = await store.dir(source, rel);
      final children = stored == null ? const <MoStoredDir>[] : await store.childDirs(source, rel);
      // 要不要重读这个文件夹。
      DateTime? currentMtime;
      var needList = true;
      if (stored?.listedAt != null) {
        final statted = await lister.statDirectory(locator);
        if (statted != null) {
          currentMtime = statted;
          needList = statted.millisecondsSinceEpoch != stored!.mtime;
        } else if (reported != null && children.isEmpty) {
          currentMtime = reported;
          needList = reported.millisecondsSinceEpoch != stored!.mtime;
        }
      } else {
        currentMtime = await lister.statDirectory(locator) ?? reported;
      }
      if (!needList) {
        _progress = _progress.copyWith(dirsSkipped: _progress.dirsSkipped + 1);
        _notify();
        if (depth < (depthLimit ?? maxDepth)) {
          for (final child in children.reversed) {
            if (!root.covers(child.relPath)) continue;
            lister.allowStored(child.locator);
            stack.add((child.relPath, child.locator, null, depth + 1));
          }
        }
        continue;
      }
      // 有靠前一档的任务先让它跑；后台任务在播放时停在这里。
      await _yield();
      if (_cancelRequested) return (dirs: dirs, cancelled: true);
      // 远程节流。
      final interval = lister.minInterval;
      final lastList = _lastListAt[source.key];
      if (interval > Duration.zero && lastList != null) {
        final wait = interval - _clock().difference(lastList);
        if (wait > Duration.zero) await _delay(wait);
      }
      final entries = await lister.list(locator);
      _lastListAt[source.key] = _clock();
      dirs++;
      // 撞上锁（外部进程读着库超过 busy_timeout）重做一次
      final change = await moSqliteRetryOnceIfBusy('扫描写库', () => store.applyListing(
            source: source,
            relPath: rel,
            locator: locator,
            mtime: currentMtime?.millisecondsSinceEpoch,
            entries: entries,
            now: _clock(),
          ));
      await _noteNfo(store, lister, source, rel, entries);
      _progress = _progress.copyWith(
        dirsRead: _progress.dirsRead + 1,
        added: _progress.added + change.added,
        removed: _progress.removed + change.removed,
      );
      _notify();
      if (depth < (depthLimit ?? maxDepth)) {
        final subdirs = entries.where((e) => e.isDirectory).toList()
          ..sort((a, b) => b.name.compareTo(a.name));
        for (final e in subdirs) {
          stack.add((moRelJoin(rel, e.name), e.locator, e.modified, depth + 1));
        }
      }
    }
    return (dirs: dirs, cancelled: false);
  }

  /// 扫完的结果（设置里「已找到 N 个」那一条用）：只记用户点的、下完入库的；后台的不顶掉它。
  void _keepResult(MoScanResult result) {
    if (_running?.foreground ?? true) _lastResult = result;
  }

  void _notify({bool force = false}) {
    final now = DateTime.now();
    final last = _lastNotify;
    if (!force && last != null && now.difference(last) < const Duration(milliseconds: 200)) {
      return;
    }
    _lastNotify = now;
    notifyListeners();
  }

  /// 扫描出错写一行日志：哪一步、第几个文件夹、异常类型、SQLite 的错误码；不写路径和文件名
  /// （以前只在「任务结束」那行写个数，错误原文只在内存里，出了错查不下去）。
  void _logError(String stage, Object e) {
    final code = e is DatabaseException ? e.getResultCode() : null;
    debugPrint('[MoLibraryScanner] 出错：$stage，第 ${_progress.dirsRead + 1} 个文件夹，${e.runtimeType}'
        '${code == null ? '' : '，SQLite 错误码 $code'}');
  }

  static String _describe(Object e) {
    if (e is MoOtherVolume) return moOtherVolumeText;
    final text = e.toString();
    if (text.contains('SocketException') || text.contains('Connection refused')) {
      return '连不上';
    }
    if (text.contains('PathNotFoundException') || text.contains('cannot find')) {
      return '文件夹不存在';
    }
    if (text.contains('401') || text.contains('403')) return '没有权限，账号或密码不对';
    return text.length > 80 ? '${text.substring(0, 80)}…' : text;
  }
}

/// 只放行扫描目录里的路径。扫描器列目录都经过它，所以就算逻辑出错，也不会去读
/// 没勾选的目录（用户的冷硬盘）。
/// 片库记录第一步「读」：这一层的 `tvshow.nfo` 记下在不在；新出现的、变了的读一次内容，记下里面的条目号和标题。
/// 读失败不报错（记成没读到，下次 sig 变了再读）；扫描器不往片库里写。扫描器的「不读文件内容」只对视频成立：
/// 这里只读这一个小文本文件。
Future<void> _noteNfo(MoLibraryStore store, MoLibraryLister lister, MoSourceRef source, String rel, List<MoListedEntry> entries) async {
  try {
    final todo = await store.noteFolderNfo(source, rel, entries);
    if (todo == null) return;
    final bytes = await lister.readSmall(todo.locator);
    // 摩多自己写的（可选的写入，mo_library_nfo_writer.dart）不当识别依据：里面就是摩多的识别结果，拿回来当依据的话
    // 撤销改正就退不回自动识别。
    final ours = bytes != null && moIsModuoNfo(bytes);
    final info = bytes == null || ours ? null : moParseTvShowNfoBytes(bytes);
    await store.saveFolderNfo(source, rel, todo.sig, info);
    debugPrint('[MoLibraryScanner] tvshow.nfo ${bytes == null ? '读不出' : ours ? '摩多写的，不当依据' : info?.bangumiId != null ? '有 Bangumi 号' : info == null ? '里面没有能用的' : '只有标题或 TMDB 号'}');
  } catch (e) {
    debugPrint('[MoLibraryScanner] tvshow.nfo 没记成: ${e.runtimeType}');
  }
}

class _GuardedLister extends MoLibraryLister {
  _GuardedLister(this._inner, this._roots);

  final MoLibraryLister _inner;
  final List<MoScanRoot> _roots;

  /// 已经确认在扫描目录里的 locator（扫描目录自己，和从它们列出来的子文件夹）。
  late final Set<String> _allowed = {for (final r in _roots) r.locator};

  @override
  MoSourceRef get source => _inner.source;

  @override
  String get rootLocator => _inner.rootLocator;

  @override
  Duration get minInterval => _inner.minInterval;

  void _check(String locator) {
    if (!_allowed.contains(locator)) {
      throw StateError('拒绝读取扫描目录以外的路径');
    }
  }

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    _check(locator);
    final entries = await _inner.list(locator);
    for (final e in entries) {
      if (e.isDirectory) _allowed.add(e.locator);
      if (!e.isDirectory && moIsTvShowNfoName(e.name)) _allowedFiles.add(e.locator);
    }
    return entries;
  }

  /// 列出来的 `tvshow.nfo`：只有这些能读内容。
  final Set<String> _allowedFiles = {};

  @override
  Future<Uint8List?> readSmall(String locator, {int maxBytes = moNfoMaxBytes}) {
    if (!_allowedFiles.contains(locator)) throw StateError('拒绝读取扫描目录以外的文件');
    return _inner.readSmall(locator, maxBytes: maxBytes);
  }

  @override
  Future<DateTime?> statDirectory(String locator) {
    _check(locator);
    return _inner.statDirectory(locator);
  }

  /// 库里记着的子文件夹（没重读时直接往下走）也算在扫描目录里。
  void allowStored(String locator) => _allowed.add(locator);
}
