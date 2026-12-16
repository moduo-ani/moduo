import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/player/mo_frame_clock.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 播放统计：播放时按 `I` 显示 / 隐藏左上角的一块纯文字统计。
///
/// 显示着的时候每 2 秒采一次：mpv 的解码和输出（编码、分辨率、帧率、码率、硬解、输出帧率、丢帧、延迟帧、音画差、渲染
/// 尺寸），窗口所在那块屏的刷新率（runner 的 `moduo/window` → `displayInfo`），Flutter 这 2 秒的出帧（相邻两帧的间隔
/// 按刷新周期分档、界面线程和光栅线程超过一个刷新周期的帧数和最长一帧、在跑的计时器个数）。同时往
/// `Moduo.exe 所在目录\logs\playback-diag.log` 写一行；圆形小窗收起、展开的逐帧耗时也写进去（[log]）。
/// 日志里只有编码参数，不写文件名和路径。
///
/// 没显示时什么都不读不写。设了环境变量 `MODUO_PERF_PROBE` 时（实跑脚本用）不显示也照样采，只写到标准输出。
abstract final class MoPlaybackStats {
  /// 面板上的文字；null 表示不显示。
  static final ValueNotifier<String?> text = ValueNotifier<String?>(null);

  static bool _visible = false;
  static bool get visible => _visible;

  static final bool _envProbe = Platform.environment.containsKey('MODUO_PERF_PROBE');

  /// 只开诊断（[diag]、起播时在 mpv 日志里打的标记），不采统计：实跑脚本量起播时用，不让每 2 秒的采集掺进来。
  static final bool _envDiag = Platform.environment.containsKey('MODUO_DIAG');

  static VideoPlayerState? _vs;
  static final List<FrameTiming> _frames = <FrameTiming>[];
  static bool _collecting = false;
  static Timer? _timer;
  static final Stopwatch _since = Stopwatch();
  static Map<String, num> _lastCounters = <String, num>{};
  static Future<void> _writing = Future<void>.value();

  /// 最近一次知道的刷新周期（毫秒）。按 DWM 合成的刷新率算（Flutter 按它出帧），拿不到时按窗口所在屏，再不行 60Hz。
  static double periodMs = 1000 / 60;

  /// 测试用：日志目录（默认 `Moduo.exe` 旁边的 `logs`）。
  @visibleForTesting
  static String? logDirOverride;

  /// 测试用：不读屏幕信息（界面测试里没有 runner）。
  @visibleForTesting
  static Future<Map<Object?, Object?>?> Function()? displayInfoOverride;

  static const _channel = MethodChannel('moduo/window');
  static const _videoChannel = MethodChannel('com.alexmercerind/media_kit_video');

  /// 上一次取到的 DWM 累计计数（算两次之间的差）。
  static Map<String, int> _lastDwm = <String, int>{};

  static const List<String> _props = <String>[
    'video-format',
    'video-params/pixelformat',
    'video-params/w',
    'video-params/h',
    'container-fps',
    'video-bitrate',
    'hwdec',
    'hwdec-current',
    'estimated-vf-fps',
    'display-fps',
    'video-sync',
    'frame-drop-count',
    'decoder-frame-drop-count',
    'vo-delayed-frame-count',
    'mistimed-frame-count',
    'avsync',
    'osd-width',
    'osd-height',
    'pause',
  ];

  static const List<String> _counters = <String>[
    'frame-drop-count',
    'decoder-frame-drop-count',
    'vo-delayed-frame-count',
    'mistimed-frame-count',
  ];

  /// [VideoPlayerState] 建好时接上（只接第一个）。
  static void attach(VideoPlayerState vs) {
    _vs ??= vs;
    if (_envProbe) _start();
    if (!_semanticsWatched) {
      _semanticsWatched = true;
      // 无障碍语义树：系统里有无障碍客户端（读屏、一些输入法、远程或录屏软件的悬浮层）来问时 Flutter 才建，每帧多几毫秒。
      // 开关的那一刻记一笔（应用日志），统计最后一行也写着现在开没开。
      final b = SemanticsBinding.instance;
      debugPrint('[MoSemantics] 启动时语义树 ${b.semanticsEnabled ? '开' : '关'}');
      b.addSemanticsEnabledListener(() {
        final on = SemanticsBinding.instance.semanticsEnabled;
        debugPrint('[MoSemantics] 语义树 ${on ? '打开' : '关闭'}');
        log('语义树 ${on ? '打开' : '关闭'}');
      });
    }
  }

  static bool _semanticsWatched = false;

  /// `I` 键。
  static void toggle() {
    if (_visible) {
      log('统计关闭');
      _visible = false;
      text.value = null;
      _hideOnMpv();
      if (!_envProbe) _stop();
    } else {
      _visible = true;
      text.value = '播放统计：正在采集…';
      _showOnMpv(const ['播放统计：正在采集…']);
      unawaited(_openLog());
      _lastDwm = <String, int>{};
      unawaited(_takeFrameStats()); // 清零插件里攒下的计数，下一次取的就是这 2 秒的
      _start();
    }
  }

  /// 统计显示着时往诊断日志里写一行（前面带时刻）；没显示时什么都不做。
  static void log(String line) {
    if (!_visible) return;
    _append('${_clock()} $line');
  }

  /// 诊断开着：统计显示着（写诊断日志），或设了 `MODUO_PERF_PROBE` / `MODUO_DIAG`（实跑脚本，写标准输出）。都没开时 [diag] 什么都不做，
  /// 调用方也别为它去读 mpv 的属性。
  static bool get diagOn => _visible || _envProbe || _envDiag;

  /// 诊断开着时记一行：统计显示着写进诊断日志，`MODUO_PERF_PROBE` 时打到标准输出（`[MoDiag]` 开头）。
  static void diag(String line) {
    if (_visible) _append('${_clock()} $line');
    if (_envProbe || _envDiag) debugPrint('[MoDiag] $line');
  }

  static void _start() {
    if (_collecting) return;
    _collecting = true;
    _frames.clear();
    _lastCounters = <String, num>{};
    _since
      ..reset()
      ..start();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_tick()));
  }

  static void _stop() {
    if (!_collecting) return;
    _collecting = false;
    _timer?.cancel();
    _timer = null;
    _since.stop();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _frames.clear();
  }

  static void _onTimings(List<FrameTiming> timings) => _frames.addAll(timings);

  static Future<Map<Object?, Object?>?> _displayInfo() async {
    final override = displayInfoOverride;
    if (override != null) return override();
    if (!Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<Map<Object?, Object?>>('displayInfo');
    } catch (_) {
      return null;
    }
  }

  static Future<void> _tick() async {
    final vs = _vs;
    final frames = List<FrameTiming>.of(_frames);
    _frames.clear();
    final seconds = math.max(_since.elapsedMicroseconds / 1e6, 0.001);
    _since
      ..reset()
      ..start();

    final display = await _displayInfo();
    final hz = (display?['hz'] as num?)?.toDouble();
    final dwmHz = (display?['dwmHz'] as num?)?.toDouble();
    final rate = (dwmHz != null && dwmHz > 1) ? dwmHz : ((hz != null && hz > 1) ? hz : 60.0);
    periodMs = 1000 / rate;

    final screenLine = _dwmLine(display, seconds);
    final frameStats = vs != null && vs.hasVideo ? await _takeFrameStats() : null;
    final values = <String, String>{};
    if (vs != null && vs.hasVideo) {
      for (final p in _props) {
        try {
          values[p] = (await vs.player.getLiveProperty(p)) ?? '-';
        } catch (_) {
          values[p] = '?';
        }
      }
    }
    final f = summarizeFrames(frames, periodMs: periodMs, seconds: seconds);
    final tickers = SchedulerBinding.instance.transientCallbackCount;
    final screen = display == null
        ? '屏幕 未知'
        : '屏幕 ${hz?.round() ?? '?'}Hz ${display['width'] ?? '?'}×${display['height'] ?? '?'}'
            '${display['primary'] == true ? ' 主屏' : ' 副屏'} 合成 ${dwmHz?.toStringAsFixed(1) ?? '?'}Hz';
    final window = windowLine(display, values);
    final watchdog = await _watchdogLine();
    final lines = <String>[
      if (values.isEmpty) '没有视频' else ..._mpvLines(values),
      if (window != null) window,
      if (frameStats != null) summarizeVideoFrames(frameStats, periodMs: periodMs, seconds: seconds),
      if (screenLine != null) '$screen | $screenLine' else screen,
      // 这一次打开的经过（文件已加载、准备好、开播，开播后 1 秒的丢帧）和建 mpv 窗口时的看门狗
      if (MoNativeVideo.lastOpening != null) MoNativeVideo.lastOpening!,
      if (watchdog != null) watchdog,
      ...f,
      // 时间轴差：弹幕、字幕用的平滑时钟减去播放位置（界面时钟不逐帧时也不该差出去）。
      '计时器 $tickers  逐帧 ${MoFrameClock.perFrame.value ? '是' : '否'}  '
          '时间轴差 ${vs == null || !vs.hasVideo ? '-' : '${(vs.playbackTimeMs.value - vs.position.inMilliseconds).round()}ms'}  '
          '位置 ${vs == null ? '-' : (vs.position.inMilliseconds / 1000).toStringAsFixed(1)}s  '
          '状态 ${vs?.status.name ?? '-'}  '
          '语义树 ${SemanticsBinding.instance.semanticsEnabled ? '开' : '关'}',
    ];
    if (_visible) {
      text.value = lines.join('\n');
      _showOnMpv(lines);
      if (values.isNotEmpty) _append('${_clock()} ${lines.join(' | ')}');
    }
    if (_envProbe) debugPrint('[MoPerf] ${lines.join(' | ')}');
  }

  static const _nativeChannel = MethodChannel('nipaplay/windows_native_video');

  /// 建 mpv 窗口时的看门狗（runner 的 `watchdogStatus`）：这次运行里触发过几次、上一次 force-window=yes 用了多久。
  /// 不是 mpv 接管、拿不到时 null。
  static Future<String?> _watchdogLine() async {
    final vs = _vs;
    if (!Platform.isWindows || vs == null || !MoNativeVideo.ownsWindow(vs)) return null;
    try {
      // runner 的每个方法都要带 viewId（窗口里那块视频面，和 MoNativeVideo 一样是 -1），不带会被拒
      final r = await _nativeChannel
          .invokeMethod<Map<Object?, Object?>>('watchdogStatus', const <String, Object>{'viewId': -1});
      if (r == null) return null;
      final ms = (r['lastForceWindowMs'] as num?)?.toInt() ?? -1;
      return '看门狗 触发 ${r['hits'] ?? '?'} 次  上次建窗口 ${ms < 0 ? '-' : '${ms}ms'}';
    } catch (_) {
      return null;
    }
  }

  /// mpv 接管时摩多这层被 mpv 的窗口盖着：统计改画在 mpv 的 OSD 上（osd-overlay，左上角，跟着 mpv 的窗口大小缩放）。
  static const String _osdId = '4207';

  static void _showOnMpv(List<String> lines) {
    final vs = _vs;
    if (vs == null || !MoNativeVideo.ownsWindow(vs)) return;
    unawaited(vs.player
        .runKernelCommand(['osd-overlay', _osdId, 'ass-events', assText(lines), '1920', '1080', '20', 'no', 'no'])
        .catchError((_) => false));
  }

  static void _hideOnMpv() {
    final vs = _vs;
    if (vs == null || !MoNativeVideo.ownsWindow(vs)) return;
    unawaited(vs.player.runKernelCommand(['osd-overlay', _osdId, 'none', '']).catchError((_) => false));
  }

  /// 统计的几行写成一段 ASS：左上角、小字、白字黑边。行里的花括号和反斜杠换掉（ASS 里是控制符）。
  @visibleForTesting
  static String assText(List<String> lines) {
    String clean(String l) => l.replaceAll('\\', '/').replaceAll('{', '(').replaceAll('}', ')');
    return '{\\an7\\fs22\\bord1.5\\shad0\\1c&HFFFFFF&\\3c&H000000&}${lines.map(clean).join('\\N')}';
  }

  /// 窗口：客户区大小、普通 / 最大化 / 全屏，视频实际显示的大小（按比例放进客户区）和相对片源的缩放。
  @visibleForTesting
  static String? windowLine(Map<Object?, Object?>? display, Map<String, String> mpv) {
    final cw = (display?['clientW'] as num?)?.toDouble();
    final ch = (display?['clientH'] as num?)?.toDouble();
    if (cw == null || ch == null || cw <= 0 || ch <= 0) return null;
    final mode = display?['fullscreen'] == true ? '全屏' : (display?['maximized'] == true ? '最大化' : '普通窗口');
    var text = '窗口 $mode 客户区 ${cw.round()}×${ch.round()}';
    final vw = double.tryParse(mpv['video-params/w'] ?? '');
    final vh = double.tryParse(mpv['video-params/h'] ?? '');
    if (vw != null && vh != null && vw > 0 && vh > 0) {
      final scale = math.min(cw / vw, ch / vh);
      text += ' 画面 ${(vw * scale).round()}×${(vh * scale).round()}（缩放 ${scale.toStringAsFixed(2)}）';
    }
    return text;
  }

  /// 视频帧上屏（media_kit 插件里的计数，[_takeFrameStats]）。
  static Future<Map<Object?, Object?>?> _takeFrameStats() async {
    if (!Platform.isWindows) return null;
    try {
      return await _videoChannel.invokeMethod<Map<Object?, Object?>>('Moduo.TakeFrameStats');
    } catch (_) {
      return null;
    }
  }

  /// DWM 这 2 秒：合成了几帧、漏掉几帧（全局，不只是摩多）。
  static String? _dwmLine(Map<Object?, Object?>? display, double seconds) {
    if (display == null || display['dwmFrames'] == null) return null;
    int v(String k) => (display[k] as num?)?.toInt() ?? 0;
    final now = {for (final k in const ['dwmRefresh', 'dwmFrames', 'dwmMissed', 'dwmDropped']) k: v(k)};
    final before = _lastDwm;
    _lastDwm = now;
    if (before.isEmpty) return null;
    int d(String k) => now[k]! - (before[k] ?? now[k]!);
    return 'DWM 刷新 ${(d('dwmRefresh') / seconds).round()}/秒 合成 ${(d('dwmFrames') / seconds).round()}/秒 '
        '漏 ${d('dwmMissed')} 丢 ${d('dwmDropped')}';
  }

  /// 视频帧上屏：mpv 每秒画完几帧、Flutter 合成取到几个新帧、几帧没被取到就被盖掉；画完到被取到的延迟；相邻两个新帧被
  /// 取到的间隔按刷新周期分档（60 帧的片源在 240Hz 上应该全在 4）。
  @visibleForTesting
  static String summarizeVideoFrames(Map<Object?, Object?> m, {required double periodMs, required double seconds}) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    List<double> l(String k) => [for (final x in (m[k] as List<Object?>? ?? const [])) (x as num).toDouble()];
    final latency = l('latencyMs');
    final interval = l('intervalMs');
    final avg = latency.isEmpty ? 0.0 : latency.reduce((a, b) => a + b) / latency.length;
    final maxLat = latency.isEmpty ? 0.0 : latency.reduce(math.max);
    final buckets = <int, int>{};
    for (final x in interval) {
      final k = (x / periodMs).round().clamp(0, 9);
      buckets[k] = (buckets[k] ?? 0) + 1;
    }
    final keys = buckets.keys.toList()..sort();
    final dist = keys.isEmpty ? '-' : keys.map((k) => '${k == 9 ? '9+' : k}:${buckets[k]}').join(' ');
    return '上屏 画完 ${(n('rendered') / seconds).round()}/秒 取到新帧 ${(n('newComposites') / seconds).round()}/秒 '
        '没上屏 ${n('skipped')} 合成取纹理 ${(n('allComposites') / seconds).round()}/秒 '
        '延迟 平均 ${avg.toStringAsFixed(1)} 最长 ${maxLat.toStringAsFixed(1)} 间隔(刷新周期) $dist'
        '${_spread(l('renderIntervalMs'))}';
  }

  /// mpv 两次画完之间的间隔：平均、标准差、最短、最长（看 mpv 出帧本身匀不匀）。
  static String _spread(List<double> l) {
    if (l.length < 2) return '';
    final mean = l.reduce((a, b) => a + b) / l.length;
    final sd = math.sqrt(l.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / l.length);
    return ' 画完间隔 平均 ${mean.toStringAsFixed(2)} 标准差 ${sd.toStringAsFixed(2)} '
        '${l.reduce(math.min).toStringAsFixed(1)}～${l.reduce(math.max).toStringAsFixed(1)}';
  }

  static List<String> _mpvLines(Map<String, String> v) {
    String n(String k, [int digits = 2]) {
      final d = double.tryParse(v[k] ?? '');
      return d == null ? (v[k] ?? '-') : d.toStringAsFixed(digits);
    }

    final bitrate = double.tryParse(v['video-bitrate'] ?? '');
    final mbps = bitrate == null ? '-' : '${(bitrate / 1e6).toStringAsFixed(1)}Mbps';
    final delta = <String>[];
    for (final k in _counters) {
      final now = num.tryParse(v[k] ?? '');
      final before = _lastCounters[k];
      delta.add(now == null || before == null ? '?' : '+${now - before}');
      if (now != null) _lastCounters[k] = now;
    }
    return <String>[
      '视频 ${v['video-format']} ${v['video-params/pixelformat']} ${v['video-params/w']}×${v['video-params/h']} '
          '${n('container-fps')}fps $mbps 硬解 ${cnValue(v['hwdec-current'])}（设的 ${cnValue(v['hwdec'])}）',
      '输出 ${n('estimated-vf-fps')}fps 渲染 ${v['osd-width']}×${v['osd-height']} 音画差 ${n('avsync', 3)} '
          '同步 ${cnValue(v['video-sync'])} 显示 ${n('display-fps')}fps 暂停 ${cnValue(v['pause'])}',
      '丢帧 ${v['frame-drop-count']} 解码丢帧 ${v['decoder-frame-drop-count']} 延迟 ${v['vo-delayed-frame-count']} '
          '时间不对 ${v['mistimed-frame-count']}（这 2 秒 ${delta.join('/')}）',
    ];
  }

  /// mpv 原样带出来的值换成中文（是 / 否、同步方式），解码器名这类技术标识照旧。
  @visibleForTesting
  static String cnValue(String? value) {
    final v = (value ?? '').replaceAll('"', '').trim();
    const names = <String, String>{
      'yes': '是',
      'no': '否',
      'audio': '音频',
      'display-resample': '显示·重采样',
      'display-resample-vdrop': '显示·重采样丢帧',
      'display-resample-desync': '显示·重采样不同步',
      'display-adrop': '显示·丢音频',
      'display-vdrop': '显示·丢帧',
      'display-desync': '显示·不同步',
      'desync': '不同步',
    };
    if (v.isEmpty) return '-';
    return names[v] ?? v;
  }

  /// 一段帧的统计：每秒几帧、相邻两帧（按 vsync 开始时刻）间隔几个刷新周期、界面线程（构建）和光栅线程超过一个
  /// 刷新周期的帧数和最长一帧、只合成没构建的帧。
  @visibleForTesting
  static List<String> summarizeFrames(List<FrameTiming> frames, {required double periodMs, required double seconds}) {
    double ms(Duration d) => d.inMicroseconds / 1000;
    int at(FrameTiming f) => f.timestampInMicroseconds(FramePhase.vsyncStart);
    final sorted = List<FrameTiming>.of(frames)..sort((a, b) => at(a).compareTo(at(b)));
    final buckets = <int>[0, 0, 0, 0];
    for (var i = 1; i < sorted.length; i++) {
      final k = ((at(sorted[i]) - at(sorted[i - 1])) / 1000 / periodMs).round().clamp(1, 4);
      buckets[k - 1]++;
    }
    final builds = [for (final f in sorted) ms(f.buildDuration)];
    final rasters = [for (final f in sorted) ms(f.rasterDuration)];
    int over(List<double> l) => l.where((x) => x > periodMs).length;
    String worst(List<double> l) => (l.isEmpty ? 0.0 : l.reduce(math.max)).toStringAsFixed(1);
    final noBuild = builds.where((b) => b < 0.05).length;
    final p = periodMs.toStringAsFixed(1);
    return <String>[
      '出帧 ${(sorted.length / seconds).toStringAsFixed(0)}/秒 间隔(刷新周期) 1:${buckets[0]} 2:${buckets[1]} '
          '3:${buckets[2]} 4+:${buckets[3]} 只合成 $noBuild',
      '界面 >${p}ms ${over(builds)} 最长 ${worst(builds)}  光栅 >${p}ms ${over(rasters)} 最长 ${worst(rasters)}',
    ];
  }

  static String _clock() {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
        '.${t.millisecond.toString().padLeft(3, '0')}';
  }

  static File _logFile() {
    final dir = logDirOverride ?? '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}logs';
    return File('$dir${Platform.pathSeparator}playback-diag.log');
  }

  /// 打开统计时：日志超过 4MB 换成 `.old`，写一行开头。
  static Future<void> _openLog() async {
    final file = _logFile();
    _writing = _writing.then((_) async {
      try {
        await file.parent.create(recursive: true);
        if (await file.exists() && await file.length() > 4 * 1024 * 1024) {
          final old = File('${file.path}.old');
          if (await old.exists()) await old.delete();
          await file.rename(old.path);
        }
      } catch (_) {}
    });
    _append('${_clock()} ==== 统计打开 构建 ${_buildStamp()} Windows ${Platform.operatingSystemVersion}');
  }

  /// 构建号：`datapp.so` 的修改时间和大小（每次构建都不一样；发版时和提交号一起记进文件清单）。
  static String _buildStamp() {
    try {
      final sep = Platform.pathSeparator;
      final so = File('${File(Platform.resolvedExecutable).parent.path}${sep}data${sep}app.so');
      if (!so.existsSync()) return '未知';
      final st = so.statSync();
      final t = st.modified;
      String two(int v) => v.toString().padLeft(2, '0');
      return 'app.so ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} ${st.size}';
    } catch (_) {
      return '未知';
    }
  }

  static void _append(String line) {
    final file = _logFile();
    _writing = _writing.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString('$line\n', mode: FileMode.append);
      } catch (_) {}
    });
  }

  /// 测试用：等日志写完。
  @visibleForTesting
  static Future<void> debugFlush() => _writing;

  /// 测试用：手动采一次。
  @visibleForTesting
  static Future<void> debugTick() => _tick();

  @visibleForTesting
  static void debugReset() {
    _stop();
    _visible = false;
    text.value = null;
    _vs = null;
    periodMs = 1000 / 60;
  }
}

/// 播放层左上角的统计文字（[MoPlaybackStats.text]）：等宽、半透明黑底，不接收点击。
class MoPlaybackStatsView extends StatelessWidget {
  const MoPlaybackStatsView({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: MoPlaybackStats.text,
      builder: (context, value, _) {
        if (value == null) return const SizedBox.shrink();
        return IgnorePointer(
          child: DecoratedBox(
            key: const ValueKey('mo-playback-stats'),
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: BorderRadius.circular(MoRadius.sm),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Text(
                value,
                style: const TextStyle(
                  fontFamily: 'Consolas',
                  fontFamilyFallback: MoFont.monoFallback,
                  fontSize: 12,
                  height: 1.45,
                  color: MoPlayerColors.text,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
