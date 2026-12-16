import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_volume_info.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 一个本机扫描目录现在怎么跟着变动（设置页、测试看）。
enum MoWatchMode {
  /// 用系统的变动通知。
  watching,

  /// 监视不了（网络映射盘、UNC 路径，或者监视起不来、丢了通知）：每 [MoLibraryWatcher.pollEvery] 做一次增量扫描。
  polling,

  /// 扫描目录不在了（可移动盘拔了）：每 [MoLibraryWatcher.offlineEvery] 看一下它回来没有。
  offline,
}

/// 本机扫描目录的变动监视。
///
/// - 摩多运行期间（收在托盘里也算）监视勾选的本机扫描目录（[Directory.watch]，系统通知，不轮询、不读文件内容）；
///   没勾的目录任何时候都不读；
/// - 变动按文件夹归并：一个文件夹最后一次变动之后等 [quietFor]，再看里面视频的大小和修改时间，和上次一样才算写完
///   （还在变就再等，最多等 [maxWait]），然后只扫那个文件夹（排进扫描队列的「监视」那一档，播放时不跑）；
/// - 不理会的变动：摩多自己的数据目录、下载器的临时位置、「.」开头和系统文件夹里的、不是视频的文件（`.!qB` 这类没下完的
///   文件也是）；
/// - 网络映射盘、UNC 路径不监视（系统通知常丢），每 [pollEvery] 做一次增量扫描；监视起不来、出错时也退回这样；
/// - 扫描目录不在了（可移动盘拔了）：每 [offlineEvery] 看一下根在不在（只看在不在，不列目录），回来了补一次增量扫描、
///   接着监视（换了一块盘的由扫描器按卷序列号挡掉）；
/// - 启动后 [startupDelay] 在后台把本机扫描目录补扫一次（可以关）。
class MoLibraryWatcher extends ChangeNotifier {
  MoLibraryWatcher({
    Future<MoLibraryStore> Function()? store,
    MoLibraryScanner? scanner,
    Stream<FileSystemEvent> Function(String path)? watch,
    MoDriveKind Function(String path)? driveKind,
    bool Function(String path)? exists,
    Future<List<String>> Function()? excluded,
    Timer Function(Duration, void Function())? timer,
    DateTime Function()? clock,
    Future<Map<String, (int, int)>> Function(String dir)? snapshot,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _scanner = scanner,
        _watch = watch ?? ((path) => Directory(path).watch(recursive: true)),
        _driveKind = driveKind ?? MoVolumeInfo.kindOf,
        _exists = exists ?? ((path) => Directory(path).existsSync()),
        _excluded = excluded ?? (() async => await excludedProvider?.call() ?? const <String>[]),
        _timer = timer ?? Timer.new,
        _clock = clock ?? DateTime.now,
        _snapshot = snapshot ?? _videoSnapshot;

  static MoLibraryWatcher? _instance;
  static MoLibraryWatcher get instance => _instance ??= MoLibraryWatcher();
  @visibleForTesting
  static set debugInstance(MoLibraryWatcher? v) => _instance = v;

  /// 一个文件夹最后一次变动之后等多久再看。
  static const Duration quietFor = Duration(seconds: 10);

  /// 文件一直在变（拷大文件）时最多等多久。
  static const Duration maxWait = Duration(minutes: 10);

  /// 监视不了的扫描目录多久做一次增量扫描。
  static const Duration pollEvery = Duration(minutes: 10);

  /// 不在了的扫描目录多久看一次回来没有。
  static const Duration offlineEvery = Duration(seconds: 30);

  /// 启动后多久补扫。
  static const Duration startupDelay = Duration(minutes: 1);

  /// 不理会的目录（外框装上：摩多自己的数据目录、下载器的临时位置）。
  static Future<List<String>> Function()? excludedProvider;

  static const String watchKey = 'moduo_library_watch';
  static const String startupKey = 'moduo_library_startup_check';

  /// 「监视本机文件夹的变动」，默认开。
  static Future<bool> watchEnabled() async => (await SharedPreferences.getInstance()).getBool(watchKey) ?? true;

  /// 「启动时扫描一次」，默认开。
  static Future<bool> startupEnabled() async => (await SharedPreferences.getInstance()).getBool(startupKey) ?? true;

  final Future<MoLibraryStore> Function() _storeOf;
  final MoLibraryScanner? _scanner;
  final Stream<FileSystemEvent> Function(String path) _watch;
  final MoDriveKind Function(String path) _driveKind;
  final bool Function(String path) _exists;
  final Future<List<String>> Function() _excluded;
  final Timer Function(Duration, void Function()) _timer;
  final DateTime Function() _clock;
  final Future<Map<String, (int, int)>> Function(String dir) _snapshot;

  MoLibraryScanner get scanner => _scanner ?? MoLibraryScanner.instance;

  final Map<String, _RootWatch> _roots = {};
  List<String> _excludedDirs = const [];
  bool _running = false;
  bool _listening = false;
  Timer? _startupTimer;

  bool get running => _running;

  /// 测试、设置页用：每个扫描目录（locator）现在怎么跟着变动。
  Map<String, MoWatchMode> get modes => {for (final e in _roots.entries) e.key: e.value.mode};

  /// 外框启动时调：开着监视就开始；开着启动补扫就排上。来源变了（加了、移除了、勾选存了）时重新对一遍。
  Future<void> attach() async {
    if (!_listening) {
      _listening = true;
      MoLibraryScope.revision.addListener(_onScopeChanged);
    }
    if (await watchEnabled()) await start();
    if (await startupEnabled()) {
      _startupTimer?.cancel();
      _startupTimer = _timer(startupDelay, () {
        _startupTimer = null;
        unawaited(_startupScan());
      });
    }
  }

  void _onScopeChanged() {
    if (_running) unawaited(sync());
  }

  /// 开始监视（设置里打开时）。
  Future<void> start() async {
    _running = true;
    await sync();
  }

  /// 停下全部监视（设置里关掉时、退出时）。
  Future<void> stop() async {
    _running = false;
    for (final r in _roots.values) {
      r.dispose();
    }
    _roots.clear();
    notifyListeners();
  }

  /// 按现在勾选的本机扫描目录对一遍：新的开始监视，去掉的停下。
  Future<void> sync() async {
    if (!_running) return;
    List<MoScanRoot> roots;
    try {
      roots = [for (final r in await (await _storeOf()).roots()) if (r.source.kind == MoSourceKind.local) r];
      _excludedDirs = [for (final d in await _excluded()) if (d.trim().isNotEmpty) _norm(d)];
    } catch (e) {
      debugPrint('[MoLibraryWatcher] 读扫描目录失败: ${e.runtimeType}');
      return;
    }
    final want = {for (final r in roots) r.locator: r};
    for (final k in _roots.keys.where((k) => !want.containsKey(k)).toList()) {
      _roots.remove(k)!.dispose();
    }
    for (final e in want.entries) {
      if (_roots.containsKey(e.key)) continue;
      final w = _RootWatch(e.value);
      _roots[e.key] = w;
      _begin(w);
    }
    notifyListeners();
  }

  void _begin(_RootWatch w) {
    w.cancelTimers();
    final path = w.root.locator;
    if (!_exists(path)) {
      _offline(w);
      return;
    }
    final kind = _driveKind(path);
    if (kind == MoDriveKind.remote) {
      _poll(w);
      return;
    }
    try {
      w.sub = _watch(path).listen((e) => _onEvent(w, e), onError: (Object e) => _lost(w), onDone: () => _lost(w));
      w.mode = MoWatchMode.watching;
    } catch (e) {
      debugPrint('[MoLibraryWatcher] 监视起不来: ${e.runtimeType}');
      _poll(w);
    }
    notifyListeners();
  }

  /// 监视出错、断了：根还在就补一次增量扫描、退回定时查（之后试着重新监视）；根不在了就等它回来。
  void _lost(_RootWatch w) {
    if (!_roots.containsValue(w)) return;
    w.sub?.cancel();
    w.sub = null;
    if (!_exists(w.root.locator)) {
      _offline(w);
      return;
    }
    unawaited(scanner.scanQuietly(only: w.root.source));
    _poll(w, retryWatch: true);
  }

  void _poll(_RootWatch w, {bool retryWatch = false}) {
    w.mode = MoWatchMode.polling;
    w.poll?.cancel();
    w.poll = _timer(pollEvery, () {
      w.poll = null;
      if (!_roots.containsValue(w)) return;
      if (!_exists(w.root.locator)) {
        _offline(w);
        return;
      }
      unawaited(scanner.scanQuietly(only: w.root.source));
      // 网络盘一直定时查；本机盘出过错的试着重新监视。
      if (retryWatch && _driveKind(w.root.locator) != MoDriveKind.remote) {
        _begin(w);
      } else {
        _poll(w, retryWatch: retryWatch);
      }
    });
    notifyListeners();
  }

  void _offline(_RootWatch w) {
    w.mode = MoWatchMode.offline;
    w.poll?.cancel();
    w.poll = _timer(offlineEvery, () {
      w.poll = null;
      if (!_roots.containsValue(w)) return;
      if (_exists(w.root.locator)) {
        // 回来了：补一次增量扫描（换了一块盘的由扫描器按卷序列号挡掉），接着监视。
        unawaited(scanner.scanQuietly(only: w.root.source));
        _begin(w);
      } else {
        _offline(w);
      }
    });
    notifyListeners();
  }

  /// 一次变动：算出要扫的文件夹（来源里的相对路径），按文件夹归并、等写完。
  void _onEvent(_RootWatch w, FileSystemEvent e) {
    // 文件夹自己的「修改」（里面多了、少了东西）不用管：里面的文件各自有通知；文件夹的增、删、改名才扫上一级。
    if (e is FileSystemModifyEvent && e.isDirectory) return;
    final rel = relDirOf(w.root, e.path, isDirectory: e.isDirectory, excluded: _excludedDirs);
    if (rel == null) return;
    final pending = w.pending.putIfAbsent(rel, () => _Pending(_clock()));
    pending.timer?.cancel();
    pending.timer = _timer(quietFor, () => unawaited(_settle(w, rel)));
  }

  /// 等写完：和上次看的一样才扫，还在变就再等（最多 [maxWait]）。
  Future<void> _settle(_RootWatch w, String rel) async {
    final pending = w.pending[rel];
    if (pending == null || !_roots.containsValue(w)) return;
    final dir = _absolute(w.root, rel);
    Map<String, (int, int)> now;
    try {
      now = await _snapshot(dir);
    } catch (_) {
      now = const {};
    }
    final stable = pending.last != null && mapEquals(pending.last, now);
    if (!stable && _clock().difference(pending.first) < maxWait) {
      pending.last = now;
      pending.timer = _timer(quietFor, () => unawaited(_settle(w, rel)));
      return;
    }
    w.pending.remove(rel);
    await _scanFolder(w, rel);
  }

  Future<void> _scanFolder(_RootWatch w, String rel) async {
    // 文件夹没了（删了、改名了）：扫还在的最近一级上级。
    var target = rel;
    while (target != w.root.relPath && !_exists(_absolute(w.root, target))) {
      target = moRelParent(target);
      if (!w.root.covers(target)) {
        target = w.root.relPath;
        break;
      }
    }
    try {
      await scanner.scanFolder(w.root.source, target, priority: MoScanPriority.watch);
    } catch (e) {
      debugPrint('[MoLibraryWatcher] 扫变动的文件夹失败: ${e.runtimeType}');
    }
  }

  Future<void> _startupScan() async {
    try {
      final sources = {for (final r in await (await _storeOf()).roots()) if (r.source.kind == MoSourceKind.local) r.source};
      for (final s in sources) {
        unawaited(scanner.scanQuietly(only: s));
      }
    } catch (e) {
      debugPrint('[MoLibraryWatcher] 启动补扫失败: ${e.runtimeType}');
    }
  }

  /// 测试用：马上做启动补扫（不等计时器）。
  @visibleForTesting
  Future<void> debugStartupScan() => _startupScan();

  @override
  void dispose() {
    _startupTimer?.cancel();
    if (_listening) MoLibraryScope.revision.removeListener(_onScopeChanged);
    for (final r in _roots.values) {
      r.dispose();
    }
    _roots.clear();
    super.dispose();
  }

  static String _norm(String path) => p.normalize(path).replaceAll('\\', '/').toLowerCase();

  static String _absolute(MoScanRoot root, String rel) =>
      rel.isEmpty ? root.source.id : p.joinAll([root.source.id, ...rel.split('/')]);

  /// 一次变动要扫哪个文件夹（来源里的相对路径，`/` 拼）；不用理会时 null：
  /// - 不在这个扫描目录里，或者在 [excluded]（摩多的数据目录、下载器的临时位置）里；
  /// - 路上有「.」开头或系统文件夹；
  /// - 是文件、但不是视频（字幕、`.!qB` 这类没下完的、隐藏文件）。
  /// 文件的变动扫它所在的文件夹；文件夹自己的增、删、改名扫它的上一级（上一级列表里才看得出它多了、少了）。
  @visibleForTesting
  static String? relDirOf(MoScanRoot root, String path, {required bool isDirectory, List<String> excluded = const []}) {
    final n = _norm(path);
    for (final x in excluded) {
      if (n == x || n.startsWith('$x/')) return null;
    }
    final base = _norm(root.source.id);
    if (n != base && !n.startsWith('$base/')) return null;
    final rel = n == base ? '' : p.relative(path, from: root.source.id).replaceAll('\\', '/');
    final parts = rel.split('/').where((s) => s.isNotEmpty).toList();
    final name = parts.isEmpty ? '' : parts.last;
    // 路上（不含最后一段）有要跳过的文件夹。
    for (final s in parts.take(parts.isEmpty ? 0 : parts.length - 1)) {
      if (moIsIgnoredFolderName(s)) return null;
    }
    final String dir;
    if (isDirectory) {
      if (name.isNotEmpty && moIsIgnoredFolderName(name)) return null;
      dir = parts.length <= 1 ? '' : parts.sublist(0, parts.length - 1).join('/');
    } else {
      // 删掉、改名的东西事件里分不清是文件还是文件夹：有扩展名、不是视频的算文件，不理；没有扩展名的按文件夹算。
      final hasExt = name.contains('.') && !name.startsWith('.');
      if (hasExt && !moIsListedFileName(name, all: false)) return null;
      if (!hasExt && moIsIgnoredFolderName(name)) return null;
      dir = parts.length <= 1 ? '' : parts.sublist(0, parts.length - 1).join('/');
    }
    // 扫描目录自己被改名、删掉：它的上一级不在范围里，扫它自己。
    if (root.covers(dir)) return dir;
    return moRelWithin(rel, root.relPath) ? root.relPath : null;
  }

  /// 一个文件夹里视频的大小和修改时间（只看文件信息，不读内容）。
  static Future<Map<String, (int, int)>> _videoSnapshot(String dir) async {
    final out = <String, (int, int)>{};
    final d = Directory(dir);
    if (!d.existsSync()) return out;
    await for (final e in d.list(followLinks: false)) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (!moIsListedFileName(name, all: false)) continue;
      try {
        final st = await e.stat();
        out[name] = (st.size, st.modified.millisecondsSinceEpoch);
      } catch (_) {}
    }
    return out;
  }
}

class _RootWatch {
  _RootWatch(this.root);
  final MoScanRoot root;
  MoWatchMode mode = MoWatchMode.watching;
  StreamSubscription<FileSystemEvent>? sub;
  Timer? poll;
  final Map<String, _Pending> pending = {};

  void cancelTimers() {
    poll?.cancel();
    poll = null;
  }

  void dispose() {
    sub?.cancel();
    sub = null;
    cancelTimers();
    for (final x in pending.values) {
      x.timer?.cancel();
    }
    pending.clear();
  }
}

class _Pending {
  _Pending(this.first);
  final DateTime first;
  Map<String, (int, int)>? last;
  Timer? timer;
}
