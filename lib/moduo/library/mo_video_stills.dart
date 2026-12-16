import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../utils/storage_service.dart';
import '../platform/mo_profile.dart';

/// 来源目录中、大图标里视频的截图：随包的 moduo-thumb.exe 在视频 18% 处截一帧，宽 480 的 webp，
/// 存在摩多自己的存储目录（`<存储目录>\stills\`），不往用户的番剧目录里写。
///   - 只截本机文件（WebDAV、SMB 要隔着网络读，先不做）；
///   - 一次只起一个 moduo-thumb；格子滚出视野就不要了，正在截的结束掉；
///   - 缓存按 路径 + 大小 + 修改时间 记，文件变了就重截；
///   - 截不出来（文件坏了、没有画面）记一个 `.fail`，同一个文件不再试；超时、被结束的这次运行内不再试；
///   - 缓存超过 [maxFiles] 张时删掉最旧的，留 [keepFiles] 张。
@immutable
class MoStillSource {
  const MoStillSource({required this.path, required this.size, this.modifiedMs});
  final String path;
  final int size;
  final int? modifiedMs;

  /// 缓存文件名：路径（不分大小写）+ 大小 + 修改时间的 sha1。
  String get key => sha1.convert(utf8.encode('${path.toLowerCase()}|$size|${modifiedMs ?? 0}')).toString();

  @override
  bool operator ==(Object other) =>
      other is MoStillSource && other.path == path && other.size == size && other.modifiedMs == modifiedMs;

  @override
  int get hashCode => Object.hash(path, size, modifiedMs);
}

/// 起一次 moduo-thumb。
abstract class MoStillJob {
  Future<int> get exitCode;
  void kill();
}

typedef MoStillLauncher = Future<MoStillJob> Function(String exe, List<String> args);

class _ProcessJob implements MoStillJob {
  _ProcessJob(this._p);
  final Process _p;
  @override
  Future<int> get exitCode => _p.exitCode;
  @override
  void kill() => _p.kill();
}

Future<MoStillJob> _launchProcess(String exe, List<String> args) async {
  final proc = await Process.start(exe, args);
  unawaited(proc.stdout.drain<void>());
  unawaited(proc.stderr.drain<void>());
  return _ProcessJob(proc);
}

String? _bundledExe() {
  if (!Platform.isWindows || Platform.environment['FLUTTER_TEST'] == 'true') return null;
  final exe = p.join(p.dirname(Platform.resolvedExecutable), 'moduo-thumb.exe');
  return File(exe).existsSync() ? exe : null;
}

Future<Directory> _defaultDir() async => Directory(p.join((await StorageService.getAppStorageDirectory()).path, 'stills'));

class MoVideoStills {
  MoVideoStills({
    Future<Directory> Function()? dir,
    String? Function()? exe,
    MoStillLauncher? launch,
    this.timeout = const Duration(seconds: 20),
    this.maxFiles = 4000,
    this.keepFiles = 3000,
  })  : _dirOf = dir ?? _defaultDir,
        _exeOf = exe ?? _bundledExe,
        _launch = launch ?? _launchProcess;

  static MoVideoStills instance = MoVideoStills();

  final Future<Directory> Function() _dirOf;
  final String? Function() _exeOf;
  final MoStillLauncher _launch;
  final Duration timeout;
  final int maxFiles;
  final int keepFiles;

  String? _exe;
  bool _exeChecked = false;
  Directory? _dir;
  Future<void>? _ready;

  final Map<String, String> _made = {};          // key -> 截图路径
  final Set<String> _failed = {};                // 有 .fail 的
  final Set<String> _skipped = {};               // 这次运行内不再试（超时、moduo-thumb 自己出错）
  final Map<String, int> _wantCount = {};
  final LinkedHashMap<String, MoStillSource> _queue = LinkedHashMap();
  final Map<String, Set<VoidCallback>> _watchers = {};
  final Set<String> _loggedShown = {};
  ({String key, MoStillJob? job, bool cancelled})? _running;

  /// 测试看的：起过几次 moduo-thumb。
  @visibleForTesting
  int launches = 0;

  /// 测试看的：缓存目录读完。
  @visibleForTesting
  Future<void> get ready => _ensureReady();

  /// 测试看的：现在在视野里的。
  @visibleForTesting
  Set<String> get wantedKeys => _wantCount.keys.toSet();

  bool get enabled {
    if (!_exeChecked) {
      _exe = _exeOf();
      _exeChecked = true;
    }
    return _exe != null;
  }

  /// 已经截好的截图（没有时 null）。缓存目录读进来之前也是 null，读完会通知 [watch] 的格子。
  /// 测试配置下每个文件第一次给出截图时记一行日志（测试据此判断格子拿到了截图）。
  String? stillOf(MoStillSource s) {
    final path = _made[s.key];
    if (path != null && !MoProfile.isDefault && _loggedShown.add(s.key)) {
      debugPrint('[MoStills] 显示 ${p.basename(s.path)}');
    }
    return path;
  }

  /// [key] 的截图好了（或缓存读进来了）时调 [onChange]；返回取消函数。
  VoidCallback watch(String key, VoidCallback onChange) {
    (_watchers[key] ??= <VoidCallback>{}).add(onChange);
    return () {
      final set = _watchers[key];
      set?.remove(onChange);
      if (set != null && set.isEmpty) _watchers.remove(key);
    };
  }

  /// 格子进了视野。
  void want(MoStillSource s) {
    if (!enabled) return;
    final key = s.key;
    _wantCount[key] = (_wantCount[key] ?? 0) + 1;
    if (_wantCount[key] == 1 && !_done(key) && _running?.key != key) _queue[key] = s;
    unawaited(_pump());
  }

  /// 格子出了视野或者没了。
  void drop(MoStillSource s) {
    final key = s.key;
    final n = (_wantCount[key] ?? 0) - 1;
    if (n > 0) {
      _wantCount[key] = n;
      return;
    }
    _wantCount.remove(key);
    _queue.remove(key);
    final r = _running;
    if (r != null && r.key == key && !r.cancelled) {
      _running = (key: key, job: r.job, cancelled: true);
      r.job?.kill();
    }
  }

  bool _done(String key) => _made.containsKey(key) || _failed.contains(key) || _skipped.contains(key);

  void _notify(String key) {
    for (final cb in [...?_watchers[key]]) {
      cb();
    }
  }

  Future<void> _ensureReady() => _ready ??= _load();

  Future<void> _load() async {
    final dir = await _dirOf();
    _dir = dir;
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final files = <File>[];
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        final dot = name.indexOf('.');
        if (dot <= 0) continue;
        final key = name.substring(0, dot), ext = name.substring(dot);
        if (ext == '.webp') {
          _made[key] = e.path;
          files.add(e);
        } else if (ext == '.fail') {
          _failed.add(key);
          files.add(e);
        } else if (ext == '.part') {
          try {
            e.deleteSync();
          } catch (_) {}
        }
      }
      if (files.length > maxFiles) await _prune(files);
    } catch (e) {
      debugPrint('[MoStills] 缓存目录读不了：$e');
    }
    for (final key in [..._watchers.keys]) {
      if (_made.containsKey(key)) _notify(key);
    }
    for (final key in [..._queue.keys]) {
      if (_done(key)) _queue.remove(key);
    }
  }

  Future<void> _prune(List<File> files) async {
    final dated = <(File, DateTime)>[];
    for (final f in files) {
      try {
        dated.add((f, f.statSync().modified));
      } catch (_) {}
    }
    dated.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (f, _) in dated.take(dated.length - keepFiles)) {
      final name = p.basename(f.path);
      final key = name.substring(0, name.indexOf('.'));
      try {
        f.deleteSync();
      } catch (_) {
        continue;
      }
      _made.remove(key);
      _failed.remove(key);
    }
  }

  Future<void> _pump() async {
    await _ensureReady();
    if (_running != null || _queue.isEmpty || _dir == null) return;
    final key = _queue.keys.first;
    final s = _queue.remove(key)!;
    if (_done(key)) {
      unawaited(_pump());
      return;
    }
    _running = (key: key, job: null, cancelled: false);
    final tmp = p.join(_dir!.path, '$key.part');
    final out = p.join(_dir!.path, '$key.webp');
    final sw = Stopwatch()..start();
    var code = -1;
    var timedOut = false;
    try {
      final job = await _launch(_exe!, [
        '--start=18%', '--frames=1', '--audio=no', '--sub=no', '--hwdec=no', '--vf=scale=w=480:h=-2',
        '--ovc=libwebp', '--ovcopts=quality=80', '--of=image2', '--o=$tmp', '--', s.path, //
      ]);
      launches++;
      final cancelled = _running?.cancelled ?? false;
      _running = (key: key, job: job, cancelled: cancelled);
      if (cancelled) job.kill();
      code = await job.exitCode.timeout(timeout, onTimeout: () {
        timedOut = true;
        job.kill();
        return -1;
      });
    } catch (e) {
      debugPrint('[MoStills] moduo-thumb 起不来：$e');
    }
    final cancelled = _running?.cancelled ?? false;
    final tmpFile = File(tmp);
    if (!cancelled && code == 0 && tmpFile.existsSync() && tmpFile.lengthSync() > 0) {
      try {
        tmpFile.renameSync(out);
        _made[key] = out;
        debugPrint('[MoStills] 截好 ${p.basename(s.path)} ${sw.elapsedMilliseconds}ms');
        _notify(key);
      } catch (e) {
        _skipped.add(key);
        debugPrint('[MoStills] 存不下：$e');
      }
    } else if (!cancelled && code == 2) {
      _failed.add(key);
      try {
        File(p.join(_dir!.path, '$key.fail')).writeAsStringSync('');
      } catch (_) {}
      debugPrint('[MoStills] 截不出 ${p.basename(s.path)}');
    } else if (!cancelled) {
      _skipped.add(key);
      debugPrint('[MoStills] 没截成 ${p.basename(s.path)}（${timedOut ? '超时' : '退出码 $code'}）');
    }
    try {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
    } catch (_) {}
    _running = null;
    // 结束掉的那个又被要了（滚回来了），重新排上
    if (cancelled && (_wantCount[key] ?? 0) > 0 && !_done(key)) _queue[key] = s;
    unawaited(_pump());
  }
}

/// 一个格子里的截图：进了视野（所在的滚动区域里，上下多算半屏）才去要，出了视野就不要了；
/// [builder] 拿到截图路径（还没有、截不出来时 null）。
class MoVideoStillView extends StatefulWidget {
  const MoVideoStillView({super.key, required this.source, required this.builder, this.stills});
  final MoStillSource source;
  final Widget Function(BuildContext context, String? stillPath) builder;
  final MoVideoStills? stills;

  @override
  State<MoVideoStillView> createState() => _MoVideoStillViewState();
}

class _MoVideoStillViewState extends State<MoVideoStillView> {
  MoVideoStills get _stills => widget.stills ?? MoVideoStills.instance;
  ScrollPosition? _position;
  VoidCallback? _unwatch;
  bool _visible = false;
  bool _active = true;
  bool _checkQueued = false;

  @override
  void initState() {
    super.initState();
    _unwatch = _stills.watch(widget.source.key, _changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pos = Scrollable.maybeOf(context)?.position;
    if (!identical(pos, _position)) {
      _position?.removeListener(_queueCheck);
      _position = pos;
      _position?.addListener(_queueCheck);
    }
    _active = TickerMode.valuesOf(context).enabled;   // 页面藏在后面（Offstage）时不算在视野里
    _queueCheck();
  }

  @override
  void didUpdateWidget(MoVideoStillView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || !identical(old.stills, widget.stills)) {
      final before = old.stills ?? MoVideoStills.instance;
      _unwatch?.call();
      if (_visible) before.drop(old.source);
      _visible = false;
      _unwatch = _stills.watch(widget.source.key, _changed);
      _queueCheck();
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_queueCheck);
    _unwatch?.call();
    if (_visible) _stills.drop(widget.source);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _queueCheck() {
    if (_checkQueued) return;
    _checkQueued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkQueued = false;
      if (mounted) _check();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _check() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    var visible = _active;
    if (visible) {
      final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
      if (viewport is RenderBox && viewport.attached && viewport.hasSize) {
        final mine = box.localToGlobal(Offset.zero) & box.size;
        final view = viewport.localToGlobal(Offset.zero) & viewport.size;
        visible = mine.overlaps(view.inflate(view.height / 2));
      }
    }
    if (visible == _visible) return;
    _visible = visible;
    visible ? _stills.want(widget.source) : _stills.drop(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    _queueCheck();   // 窗口变宽变窄、换看法时格子会挪，没有滚动也要重看一次
    return widget.builder(context, _stills.stillOf(widget.source));
  }
}
