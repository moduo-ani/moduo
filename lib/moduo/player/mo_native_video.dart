import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:media_kit/media_kit.dart' show MoPlayerLockDiag;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/player/mo_frame_clock.dart';
import 'package:nipaplay/moduo/player/mo_mpv_danmaku.dart';
import 'package:nipaplay/moduo/player/mo_mpv_keys.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/moduo/player/mo_playback_stats.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/mo_uosc.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/moduo/player/mo_mpv_panel.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:nipaplay/moduo/platform/mo_log_clock.dart';

/// 原生视频（Windows，mpv 自己的输出）。
///
/// 透明的 Flutter 窗口盖在 mpv 的视频窗口上面。量出来：只要 Flutter 在播放时还出帧（哪怕每秒 10 帧），显卡满载时
/// `display-resample` 就丢帧；Flutter 一帧不画时和没有叠层一样。所以：
/// - 控制条藏着、画面上没有弹幕在动（界面时钟不逐帧）时算「安静」：界面时钟不开合成泵、改成 [quietInterval] 走一次，
///   mpv 换成 `video-sync=display-resample`（跟着屏幕刷新出帧）；
/// - 一有界面在动，马上换回 `audio`、界面时钟照常。
///
/// 只在 Windows 上 mpv 自己出画时起作用（[active]）。`MODUO_NATIVE_RESAMPLE=0` 关掉换 video-sync（只停泵）。
abstract final class MoNativeVideo {
  /// 安静时界面时钟多久走一次（进度、保存位置、下一集提示照旧，只是不再每 100 毫秒一次）。
  static const Duration quietInterval = Duration(seconds: 1);

  /// 进入安静多久以后才换 display-resample（控制条刚藏起来时可能马上又出来）。
  static const Duration resampleDelay = Duration(milliseconds: 1500);

  static const MethodChannel _channel = MethodChannel('nipaplay/windows_native_video');
  // runner 只认窗口托管的那块视频面（viewId -1），不带就拒绝
  static const Map<String, Object> _surface = {'viewId': -1};

  /// 收起过渡、圆形小窗里的画面（mpv 自己出画，没有纹理可画）：离开播放层那一刻 mpv 当前那一帧（[captureForCollapse]），
  /// 视频路径 + 图。Windows 以外一直是 null。
  static final ValueNotifier<(String, ui.Image)?> frame = ValueNotifier(null);

  /// 离开播放层时（视频这时已经停住）：小球和缩略图用 runner 截好的那一帧（[_ballFromCollapse]），收起这条路上 Dart
  /// 一次都不向 mpv 要帧。
  static Future<void> captureForCollapse(VideoPlayerState vs) async {
    if (!active(vs) || !vs.hasVideo || !ownsWindow(vs)) return;
    return _ballFromCollapse(vs.currentVideoPath ?? '');
  }

  /// 这次收起 runner 截好的那一帧（圆形收起开始时在 mpv 的工作线程上截的；直接切的收起由 runner 在自己的线程上截），
  /// 缩到最宽 [maxWidth]（0：原大小）的 BGRA。不是取一次就没了：小球和缩略图都从这里取。这次收起还没有（还在截、
  /// 没截到）时是 null。只是从 runner 复制内存，不向 mpv 要任何东西（收起以后再向 mpv 要截图，占着播放器的锁等
  /// 它出帧，用户点了没反应——推测）。gen：第几次收起；hash、luma：诊断记录用（是不是这一次的、是不是黑的）。
  static Future<MoCollapseFrame?> collapseFrame({int maxWidth = 640}) async {
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('ownedCollapseFrame', {..._surface, 'maxWidth': maxWidth});
      if (r == null) return null;
      final w = r['width'], h = r['height'], b = r['bytes'];
      if (w is int && h is int && b is Uint8List && b.length == w * h * 4) {
        return MoCollapseFrame(w, h, b, (r['gen'] as num?)?.toInt() ?? 0, (r['hash'] as num?)?.toInt() ?? 0,
            (r['luma'] as num?)?.toInt() ?? 0);
      }
    } catch (_) {}
    return null;
  }

  /// 等这次收起的那一帧：每 50 毫秒问一次 runner（只复制内存），最多 [limit]；等不到是 null（留着旧图）。
  static Future<MoCollapseFrame?> awaitCollapseFrame({int maxWidth = 640, Duration limit = const Duration(seconds: 2)}) async {
    final sw = Stopwatch()..start();
    while (true) {
      final f = await collapseFrame(maxWidth: maxWidth);
      if (f != null || sw.elapsed >= limit) return f;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// 输入诊断记录（runner 的 logs\input-diag.log）里记一条：只写事件名和数字，不写标题、路径。
  static void diag(String event) {
    if (kIsWeb || !Platform.isWindows) return;
    unawaited(_channel.invokeMethod<void>('inputDiag', {..._surface, 'event': event}).catchError((_) {}));
  }

  static int _ballFetch = 0;

  /// mpv 出画时小球上的画面：这次收起 runner 截好的那一帧（[awaitCollapseFrame]，原大小），解成图交给 [frame]。等不到
  /// 就留着上一帧。视频窗口在收起开始时已经藏了。
  static Future<void> _ballFromCollapse(String path) async {
    final my = ++_ballFetch;
    final sw = Stopwatch()..start();
    final f = await awaitCollapseFrame(maxWidth: 0);
    if (my != _ballFetch) return;   // another collapse started meanwhile
    if (f == null) {
      diag('ball frame: none from this collapse within 2 s, the last one stays');
      return;
    }
    try {
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(f.bytes, f.width, f.height, ui.PixelFormat.bgra8888, done.complete);
      final image = await done.future;
      if (my != _ballFetch) {
        image.dispose();
        return;
      }
      final old = frame.value;
      frame.value = (path, image);
      if (old != null) SchedulerBinding.instance.addPostFrameCallback((_) => old.$2.dispose());
      diag('ball frame gen=${f.gen} hash=${f.hash} luma=${f.luma} in ${sw.elapsedMilliseconds} ms');
    } catch (_) {}
  }

  /// 由 mpv 接管播放（Windows 上的默认，[PlayerFactory.mpvOwnsPlayback]；只在标准内核下，Erika 照旧）：mpv 开自己的
  /// 窗口，画面、控制条、键鼠都归它，runner 把窗口钉在摩多窗口的客户区上。要摩多处理的键（返回、全屏、上一集、下一集）
  /// 见 [_startBackPoll]。
  static bool ownsWindow(VideoPlayerState vs) =>
      active(vs) && PlayerFactory.mpvOwnsPlayback && _isMediaKit(vs);

  static bool _isMediaKit(VideoPlayerState vs) {
    try {
      return vs.player.getPlayerKernelName() == 'Media Kit';
    } catch (_) {
      return false;
    }
  }

  /// 摩多外框注册：mpv 里按了「返回」时调（走摩多自己的返回，收起成圆）。
  static VoidCallback? onBack;
  static Timer? _backPoll;
  static bool _backBusy = false;

  static Stopwatch _backWatch = Stopwatch();
  static bool _backedOnce = false;

  /// mpv 里按下的、要摩多处理的键：runner 把它们绑成 `set user-data/moduo/cmd <名字>`（返回、全屏、上一集、下一集）。
  /// 这里每 30 毫秒读一次（只读属性，不让 Flutter 出帧）。osc 上的全屏按钮发的是 mpv 自己的 `cycle fullscreen`，
  /// 所以也看 `fullscreen` 属性：变成 yes 就改回 no，换成摩多窗口全屏（mpv 的窗口跟着摩多的客户区走）。
  static Timer? _uiBeat;

  /// 界面线程（Dart，和平台线程不是同一个：main.cpp 里 RunOnSeparateThread）的心跳：每 500 毫秒走一次。
  /// - 每次都通过 FFI 直接调 runner 导出的 MoUiBeat（在这个线程上调，runner 由此知道界面线程是哪个）：runner 的卡住
  ///   检测超过 1.5 秒没等到，就把界面线程的调用栈连同平台线程、mpv 窗口线程的写进 logs\stuck.log；
  /// - 晚到超过 1 秒，恢复以后往输入诊断记录补一条「停了多少毫秒」（卡着的时候写不了）。
  /// 整个会话只起一次；拿不到 MoUiBeat（不是摩多自己的 runner）就只记晚到。
  static void _startUiBeat() {
    if (_uiBeat != null || kIsWeb || !Platform.isWindows) return;
    void Function()? beat;
    try {
      beat = ffi.DynamicLibrary.executable()
          .lookupFunction<ffi.Void Function(), void Function()>('MoUiBeat', isLeaf: true);
      beat();
    } catch (_) {
      beat = null;
    }
    diag(beat != null ? 'ui beat on (MoUiBeat over FFI)' : 'ui beat: MoUiBeat not found, lateness only');
    final sw = Stopwatch()..start();
    var last = 0;
    _uiBeat = Timer.periodic(const Duration(milliseconds: 500), (_) {
      beat?.call();
      final now = sw.elapsedMilliseconds;
      final late = now - last - 500;
      last = now;
      if (late > 1000) diag('ui thread: the 500 ms beat came $late ms late (Dart busy or blocked)');
    });
  }

  /// 30 毫秒一次的命令轮询（读 user-data/moduo/cmd）是异步问 mpv 的：mpv 的核心被占着时答案不来，轮询停在那里，
  /// mpv 里要摩多处理的键（返回、全屏、上下集）都不起作用。超过 1 秒没回音记一条，回来时记用了多久。
  static final Stopwatch _pollWatch = Stopwatch();
  static bool _pollSlowLogged = false;

  static void _startBackPoll() {
    // media_kit 的播放器锁：等锁、占锁超过 1 秒的调用记进输入诊断记录（mo_timed_lock.dart）
    MoPlayerLockDiag.onEvent ??= diag;
    _startUiBeat();
    debugPrint('[MoNative] command poll started');
    _backPoll?.cancel();
    // 播放时 mpv 的窗口盖着，摩多这边应该几乎不出帧：每 5 秒记一次画了几帧（报告里的数从这里来）
    if (!_frameCounting) {
      _frameCounting = true;
      SchedulerBinding.instance.addPersistentFrameCallback((_) => _frames++);
      Timer.periodic(const Duration(seconds: 5), (_) {
        final vs = _vs;
        if (vs != null && vs.hasVideo) {
          debugPrint('[MoNative] flutter frames in 5 s: $_frames (mpv window ${ownedShown.value ? 'shown' : 'not shown'}, '
              '${vs.status.name})');
        }
        _frames = 0;
      });
    }
    _backPoll = Timer.periodic(const Duration(milliseconds: 30), (_) async {
      final vs = _vs;
      if (_pollBusy && !_pollSlowLogged && _pollWatch.elapsedMilliseconds > 1000) {
        _pollSlowLogged = true;
        diag('mpv poll: no answer for ${_pollWatch.elapsedMilliseconds} ms (mpv busy?)');
      }
      if (vs == null || !ownsWindow(vs) || _backBusy || _pollBusy) return;
      if (!vs.hasVideo) {
        if (ownedShown.value) ownedShown.value = false;
        return;
      }
      _pollBusy = true;
      _pollWatch
        ..reset()
        ..start();
      try {
        _syncBackLeaves(vs);
        final cmd = (await vs.player.getLiveProperty('user-data/moduo/cmd'))?.replaceAll('"', '') ?? '';
        if (cmd.isNotEmpty && cmd != 'none') {
          await vs.player.runKernelCommand(['set', 'user-data/moduo/cmd', 'none']);
          debugPrint('[MoNative] mpv command: $cmd');
          _runCommand(vs, cmd);
        }
        // 快进快退的秒数在设置里改了：重新下发绑定（键上的秒数跟着变）
        if (vs.seekStepSeconds != _boundSeekStep) {
          _sendBindings(vs);
        }
        // mpv 的窗口出来了（隐身也算）：外框从这时起按「已经返回」的样子画在它底下（mo_shell）
        final shown = await _channel.invokeMethod<bool>('ownWindowVisible', _surface) ?? false;
        if (shown != ownedShown.value) {
          ownedShown.value = shown;
          if (shown) {   // 新的 mpv 窗口（可能是新的 mpv）：back-leaves、上下集按钮、顶栏重新告诉它
            _sentBackLeaves = null;
            _sentEpisodeButtons = null;
            _resendTopBar();
            MoUosc.reset();
          }
          // 过渡窗口和它的 DirectComposition 设备先建好（第一次收起不用再花 ~25 ms）
          if (shown && PlayerFactory.mpvOwnsCircle) {
            unawaited(_channel.invokeMethod<void>('ownedPrepare', _surface).catchError((_) {}));
          }
          MoUiClock.refreshAll();
        }
        final pause = (await vs.player.getLiveProperty('pause'))?.replaceAll('"', '');
        // 播到结尾 mpv 自己停下（keep-open）：先别把摩多改成暂停，让它自己的「播放结束」判定照常走（只在播放中判，
        // mpv 盖着时摩多的时钟一秒才走一次，这边一改成暂停它就判不到了：不自动下一集、不记看完）。它判到以后自己改成暂停。
        // 读不下去（断网、文件没了）mpv 也是停在「结尾」：看 mpv 自己的位置离片长还远就不是播完，摩多改成暂停
        // （不算播完、不记看完、续播位置不丢；media_kit 这时可能把位置报成片长），提示一句。
        var atEnd = false;
        if (pause == 'yes' && vs.status == PlayerStatus.playing &&
            (await vs.player.getLiveProperty('eof-reached'))?.replaceAll('"', '') == 'yes') {
          final pos = double.tryParse((await vs.player.getLiveProperty('time-pos'))?.replaceAll('"', '') ?? '');
          final dur = double.tryParse((await vs.player.getLiveProperty('duration'))?.replaceAll('"', '') ?? '');
          atEnd = pos == null || dur == null || dur - pos < 3.0;
          if (!atEnd) _readStopped(vs, pos);
        }
        if (pause == 'no') _readStoppedShown = false;
        if (!atEnd && (pause == 'yes' || pause == 'no')) _syncStatus(vs, mpvPlaying: pause == 'no');
        // uosc 的控件显没显示（字幕跟着上移、回落）：大约每 90 毫秒看一次
        if (MoUosc.enabled && ++_uoscTick >= 3) {
          _uoscTick = 0;
          final shown = (await vs.player.getLiveProperty('user-data/moduo/controls-visible'))?.replaceAll('"', '');
          if (shown == 'yes' || shown == 'true') MoUosc.followControls(vs, true);
          if (shown == 'no' || shown == 'false') MoUosc.followControls(vs, false);
        }
        // 音量在 mpv 里调：大约每 300 毫秒看一次，摩多记下、存起来（下次打开沿用）
        if (++_volumeTick >= 10) {
          _volumeTick = 0;
          final vol = double.tryParse((await vs.player.getLiveProperty('volume'))?.replaceAll('"', '') ?? '');
          if (vol != null) vs.moFollowPlayerVolume(vol);
          await _followTracks(vs);
          MoUosc.syncFloats(vs);   // uosc 的浮件：跳过片头、下一集卡
        }
        final fs = (await vs.player.getLiveProperty('fullscreen'))?.replaceAll('"', '');
        if (fs == 'yes') {
          await vs.player.runKernelCommand(['set', 'fullscreen', 'no']);
          _runCommand(vs, 'fullscreen');
        }
      } catch (_) {
      } finally {
        _pollBusy = false;
        if (_pollSlowLogged) {
          _pollSlowLogged = false;
          diag('mpv poll: answered after ${_pollWatch.elapsedMilliseconds} ms');
        }
      }
    });
  }

  static bool _pollBusy = false;

  /// 播到一半读不下去（断网、文件没了）：mpv 停住。提示一次（再播起来以后才会再提示）。
  static bool _readStoppedShown = false;
  static void _readStopped(VideoPlayerState vs, double pos) {
    if (_readStoppedShown) return;
    _readStoppedShown = true;
    debugPrint('[MoNative] reading stopped at ${pos.toStringAsFixed(1)} s (not the end): paused');
    if (_isSilent()) unawaited(vs.player.runKernelCommand(['show-text', '读取中断，已暂停（Esc 返回）', '5000']));
  }

  /// 外框注册：拖到 mpv 的窗口上的文件（runner 换掉了 mpv 的拖放目标，`mpvDropFiles`），和拖到摩多页面上的一样处理。
  static void Function(List<String> paths)? onDropFiles;

  static bool _yieldBound = false;
  static void _bindYield() {
    if (_yieldBound) return;
    _yieldBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'mpvDropFiles') {
        final paths = (call.arguments as List<Object?>).whereType<String>().toList();
        debugPrint('[MoNative] files dropped on mpv window: ${paths.length}');
        if (paths.isNotEmpty) onDropFiles?.call(paths);
      }
      return null;
    });
    BlurSnackBar.osdOverride = _snackToMpv;
    AutoNextEpisodeService.instance.moRevision.addListener(_onAutoNext);
    // 打不开 / 播放中出错：摩多在播放层上显示「重试 / 返回」，mpv 的窗口要让开
    MoPlayerOpening.instance.addListener(_checkErrorYield);
  }

  static VideoPlayerState? _errorVs;
  static bool _errorYield = false;
  static void _watchErrors(VideoPlayerState vs) {
    if (identical(_errorVs, vs)) return;
    _errorVs?.removeListener(_checkErrorYield);
    _errorVs = vs;
    vs.addListener(_checkErrorYield);
  }

  static void _checkErrorYield() {
    final vs = _errorVs;
    final failed = (vs != null && vs.status == PlayerStatus.error) || MoPlayerOpening.instance.failure != null;
    if (failed == _errorYield) return;
    _errorYield = failed;
    yieldFor('playback-error', failed);
  }

  /// 测试钩子（在隐藏桌面上跑）：MODUO_TEST_PANEL_STRESS=N 时自己开关右栏的设置面板
  /// N 次，间隔 60～960 毫秒不等，中间穿插暂停 / 继续、跳回开头、进出全屏。runner 每次关上时记下 mpv 窗口的区域。
  static bool _stressStarted = false;
  static void _panelStress(VideoPlayerState vs) {
    final n = int.tryParse(Platform.environment['MODUO_TEST_PANEL_STRESS'] ?? '') ?? 0;
    if (n <= 0 || _stressStarted) return;
    _stressStarted = true;
    var seed = 7;
    int next(int max) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % max;
    unawaited(() async {
      await Future<void>.delayed(const Duration(seconds: 4));
      await vs.player.runKernelCommand(['set', 'loop-file', 'inf']);   // 测试片短：放完从头来，不退出播放
      for (var i = 0; i < n; i++) {
        if (!identical(_vs, vs) || !ownsWindow(vs)) break;
        MoMpvPanel.toggle(MoPlayerPopup.settings);
        if (i % 20 == 7) await vs.player.runKernelCommand(['cycle', 'pause']);
        if (i % 30 == 13) await vs.player.runKernelCommand(['seek', '0', 'absolute']);
        if (i % 50 == 25) unawaited(vs.toggleFullscreen());
        await Future<void>.delayed(Duration(milliseconds: 60 + next(900)));
      }
      if (MoMpvPanel.isOpen) MoMpvPanel.close();
      debugPrint('[MoNative] panel stress done: $n toggles');
    }());
  }

  /// runner 接管时加载摩多带的 osc.lua（`windows/mpv-scripts`，底栏能给右栏面板让位）。它跑起来会写
  /// `user-data/osc/visibility`；2 秒后还没有（脚本出错退出了）就打开 libmpv 内置的 osc，至少有控制条。
  static void _checkOsc(VideoPlayerState vs) {
    if (MoUosc.enabled) return;   // uosc 不写 user-data/osc/visibility
    Timer(const Duration(seconds: 2), () async {
      if (!identical(_vs, vs) || !ownsWindow(vs)) return;
      final vis = (await vs.player.getLiveProperty('user-data/osc/visibility'))?.replaceAll('"', '') ?? '';
      if (vis.isNotEmpty) return;
      final osc = (await vs.player.getLiveProperty('osc'))?.replaceAll('"', '') ?? '';
      debugPrint('[MoNative] osc not running (osc=$osc): turning on the built-in osc');
      await vs.player.runKernelCommand(['set', 'osc', 'yes']);
    });
  }

  /// mpv 的 `sid` / `aid` 变了（摩多切的、mpv 自己界面里切的、恢复、自动选都算）：
  /// - 记不记交给 [MoPlayerActions.moRecordConfirmedTrack]：这一集刚手动选过才按 mpv 的 `track-list` 记，别的不记；
  /// - 摩多那边的「当前轨道」跟上（按 mpv 的轨道 id 在摩多的轨道表里找，找不到不动），只同步状态、不记。
  /// 每个视频第一次读到的不算变。
  static String? _tracksFile;
  static String? _lastSid;
  static String? _lastAid;
  static Future<void> _followTracks(VideoPlayerState vs) async {
    if (_tracksFile != vs.currentVideoPath) {
      _tracksFile = vs.currentVideoPath;
      _lastSid = null;
      _lastAid = null;
    }
    final sid = (await vs.player.getLiveProperty('sid'))?.replaceAll('"', '').trim();
    final aid = (await vs.player.getLiveProperty('aid'))?.replaceAll('"', '').trim();
    if (sid != null && sid.isNotEmpty && sid != _lastSid) {
      final first = _lastSid == null;
      _lastSid = sid;
      if (!first) {
        _syncSubtitle(vs, sid);
        unawaited(vs.moRecordConfirmedTrack('sub', sid));
      }
    }
    if (aid != null && aid.isNotEmpty && aid != _lastAid) {
      final first = _lastAid == null;
      _lastAid = aid;
      if (!first) {
        _syncAudio(vs, aid);
        unawaited(vs.moRecordConfirmedTrack('audio', aid));
      }
    }
  }

  static void _syncSubtitle(VideoPlayerState vs, String sid) {
    final active = vs.player.activeSubtitleTracks;
    if (sid == 'no' || sid == 'false') {
      if (active.isEmpty && vs.activeExternalSubtitlePaths.isEmpty) return;
      vs.selectEmbeddedSubtitleTrack(-1);
    } else {
      final tracks = vs.player.mediaInfo.subtitle ?? const [];
      final index = tracks.indexWhere((t) => t.metadata['id']?.toString() == sid);
      if (index < 0) return;                                   // 外挂字幕、摩多的表还没对上：不动
      if (active.length == 1 && active.first == index && vs.activeExternalSubtitlePaths.isEmpty) return;
      vs.selectEmbeddedSubtitleTrack(index);
    }
    debugPrint('[MoNative] subtitle switched in mpv: sid=$sid');
  }

  static void _syncAudio(VideoPlayerState vs, String aid) {
    final tracks = vs.player.mediaInfo.audio ?? const [];
    final index = tracks.indexWhere((t) => t.metadata['id']?.toString() == aid);
    if (index < 0) return;
    final active = vs.player.activeAudioTracks;
    if (active.length == 1 && active.first == index) return;
    vs.player.activeAudioTracks = <int>[index];
    debugPrint('[MoNative] audio switched in mpv: aid=$aid');
  }

  /// 摩多的快捷键表换成 mpv 的绑定下发（[moMpvBindings]）；设置里改了快捷键时重新下发（不再占用的键还原）。
  static final Set<String> _boundKeys = {};
  static double? _boundSeekStep;
  static bool _keysListening = false;
  static void _bindKeys(VideoPlayerState vs) {
    if (!_keysListening) {
      _keysListening = true;
      HotkeyService().addListener(() {
        final v = _vs;
        if (v != null && ownsWindow(v)) _sendBindings(v);
      });
      MoPlayerUiBridge.osdOverride = _osdToMpv;
    }
    _sendBindings(vs);
  }

  static void _sendBindings(VideoPlayerState vs) {
    final bindings = moMpvBindings(HotkeyService().allShortcuts,
        seekStep: vs.seekStepSeconds, previouslyBound: Set.of(_boundKeys), contextMenu: MoUosc.enabled);
    _boundKeys
      ..clear()
      ..addAll(moMpvActionKeys(HotkeyService().allShortcuts, seekStep: vs.seekStepSeconds));
    _boundSeekStep = vs.seekStepSeconds;
    // 按住快进 / 快退键是 mpv 自己的连续跳（seek 命令随按键自动重复），不是临时倍速
    // 测试钩子：F9 当场改快捷键和快进秒数，走和设置页一样的路径
    if (Platform.environment['MODUO_TEST_LIVE_KEYS'] == '1') {
      bindings.add(('F9', 'set user-data/moduo/cmd test-live-keys'));
    }
    // 面板的测试钩子：F10 开关右栏的设置面板
    if (Platform.environment['MODUO_TEST_PANEL'] == '1') {
      bindings.add(('F10', 'set user-data/moduo/cmd test-panel'));
      bindings.add(('F11', 'cycle sub'));   // mpv 自己切字幕轨（像点 osc 的字幕按钮）：摩多要跟上（_followTracks）
    }
    unawaited(_channel.invokeMethod<void>('setOwnedBindings', {
      ..._surface,
      'bindings': [for (final b in bindings) [b.$1, b.$2]],
    }).catchError((_) {}));
    debugPrint('[MoNative] key bindings sent: ${bindings.length}');
  }

  /// mpv 的窗口盖着时，摩多的提示（音量、倍速、字幕延迟……）用 mpv 的 OSD 显示，不然看不见。
  static bool _osdToMpv(MoOsdEvent e) {
    final vs = _vs;
    if (vs == null || !_isSilent()) return false;
    if (MoUosc.enabled) return MoUosc.osd(vs, e);   // 稿子的屏幕提示（uosc 的 ModuoOsd）
    final String text;
    switch (e.kind) {
      case MoOsdKind.volume:
        text = '音量 ${(e.value * 100).round()}%';
      case MoOsdKind.seek:
        text = '${e.value >= 0 ? '+' : ''}${e.value.round()} 秒';
      case MoOsdKind.speed:
        text = '倍速 ${e.value.toStringAsFixed(e.value == e.value.roundToDouble() ? 0 : 2)}x';
      case MoOsdKind.subtitleDelay:
        text = '字幕延迟 ${e.value >= 0 ? '+' : ''}${e.value.toStringAsFixed(1)} 秒';
      case MoOsdKind.muted:
        text = e.flag ? '已静音' : '取消静音';
      case MoOsdKind.text:
        text = e.label ?? '';
    }
    if (text.isEmpty) return false;
    unawaited(vs.player.runKernelCommand(['show-text', text, '1200']));
    return true;
  }

  /// mpv 里按了截图键：mpv 自己截（`screenshot-to-file`），存到摩多的截图目录、按摩多的文件名。提示用 mpv 的 OSD。
  static Future<void> _screenshot(VideoPlayerState vs, String mode) async {
    try {
      final path = await vs.moScreenshotPathForMpv();
      // 格式跟着文件扩展名（mpv 按扩展名存）；JPEG 质量照摩多的设置
      vs.player.setProperty('screenshot-jpeg-quality', '${vs.screenshotQuality.jpegQuality}');
      final ok = await vs.player.runKernelCommand(['screenshot-to-file', path, mode]);
      debugPrint('[MoNative] screenshot ($mode) ok=$ok');
      if (MoUosc.enabled) {
        ok ? MoUosc.shotSaved(vs, path) : MoUosc.osdText(vs, '截图失败', icon: 'error');
      } else {
        await vs.player.runKernelCommand(['show-text', ok ? '已截图' : '截图失败', '1200']);
      }
    } catch (e) {
      debugPrint('[MoNative] screenshot failed: $e');
    }
  }

  /// 圆形过渡（mpv 接管、设置里打开了「返回和展开的动画」）：runner 的过渡窗口盖在 mpv 的窗口上放停住的那一帧，圆由 DWM
  /// 按刷新收放（`windows/runner/mo_circle_transition.cpp`）。[ball] 是右下角圆形小窗（窗口逻辑坐标）。
  static Future<bool> _circle(String method, Rect ball) async {
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>(method, {
        ..._surface,
        'ballX': ball.center.dx,
        'ballY': ball.center.dy,
        'ballRadius': ball.width / 2,
        'durationMs': 280.0,
      });
      debugPrint('[MoNative] $method $r');
      return true;
    } catch (e) {
      debugPrint('[MoNative] $method failed: $e');
      return false;
    }
  }

  /// mpv 盖着时外框把小球的位置和开关推过来：mpv 里按 Esc 时 runner 自己就开始收，不等这边 30 毫秒一次的轮询。
  static String? _ballSent;
  static void setOwnedBall(Rect ball, bool enabled) {
    final key = '${ball.center.dx},${ball.center.dy},${ball.width},$enabled';
    if (key == _ballSent) return;
    _ballSent = key;
    unawaited(_channel.invokeMethod<void>('setOwnedBall', {
      ..._surface,
      'ballX': ball.center.dx,
      'ballY': ball.center.dy,
      'ballRadius': ball.width / 2,
      'enabled': enabled,
    }).catchError((_) {}));
  }

  /// 返回按钮按下时先取帧（松开时圆就能马上开始收）。
  static void precaptureOwned() {
    final vs = _vs;
    if (vs == null || !ownsWindow(vs) || !PlayerFactory.mpvOwnsCircle) return;
    unawaited(_channel.invokeMethod<void>('ownedPrecapture', _surface).catchError((_) {}));
  }

  /// 点小球展开：圆从小球放大到整个画面，放完 runner 取消 mpv 的隐身。返回 false 时调用方照直接切处理。
  static Future<bool> expandOwned(Rect ball) async {
    final vs = _vs;
    if (vs == null || !ownsWindow(vs) || !PlayerFactory.mpvOwnsCircle) return false;
    _showing++;
    _quietUi();
    final ok = await _circle('ownedExpand', ball);
    if (ok) {
      Timer(const Duration(milliseconds: 320), () {
        _showing--;
        _setCloaked(false);
      });
    } else {
      _showing--;
    }
    return ok;
  }

  /// 正在让 mpv 的窗口出来的次数（圆形展开放着、showOwned 还没回）：[ensureShownInPlayerLayer] 这时不插手。
  static int _showing = 0;

  /// 进了播放层，mpv 的窗口就该出来：点小球、打开文件各自会让它出来，别的路进来时（小球状态下在首页点「继续观看」里
  /// 正在放的同一个片子：文件不用重开，直接切到播放层）以前没人管，标题栏换成播放页的、下面还是首页。
  /// 外框每次进播放层的那一帧后调；正在打开（等着露出）、让开给对话框、正在展开时不动。
  static void ensureShownInPlayerLayer(String why) {
    final vs = _vs;
    if (vs == null || !ownsWindow(vs) || !vs.hasVideo) return;
    if (_showing > 0 || revealPending.value || _yieldReasons.isNotEmpty) return;
    // 要打开另一个文件：它准备好时自己露出（[_reveal]），这里先露出会让上一个片子闪一下
    if (MoPlayerOpening.instance.pending) return;
    if (!(inPlayerLayer?.call() ?? false)) return;
    debugPrint('[MoNative] in the player layer ($why): mpv window shown (cloaked=$_ownedCloaked)');
    unawaited(showOwned());
  }
  static int _volumeTick = 0;
  static int _uoscTick = 0;

  /// mpv 里自己暂停、继续（空格、点画面、osc）时摩多的状态跟上：差别连续 3 次（约 90 毫秒）才算，摩多自己刚发的播放、
  /// 暂停还没回来时不打架。隐身（在摩多里）时状态归摩多管。
  static int _statusMismatch = 0;
  /// 看的是 mpv 的 `pause` 属性：media_kit 的「正在播放」在跳转、缓冲时也会短暂变成否，拿它比会把跳转当成暂停。
  static void _syncStatus(VideoPlayerState vs, {required bool mpvPlaying}) {
    if (_ownedCloaked) {
      _statusMismatch = 0;
      return;
    }
    final moPlaying = vs.status == PlayerStatus.playing;
    final mismatch = mpvPlaying != moPlaying && (vs.status == PlayerStatus.playing || vs.status == PlayerStatus.paused);
    _statusMismatch = mismatch ? _statusMismatch + 1 : 0;
    if (_statusMismatch < 3) return;
    _statusMismatch = 0;
    debugPrint('[MoNative] mpv ${mpvPlaying ? 'playing' : 'paused'} on its own, Moduo follows');
    if (mpvPlaying) {
      vs.play();
    } else {
      vs.pause(blockingHint: false);
    }
  }
  static bool _frameCounting = false;
  static int _frames = 0;

  /// mpv 接管时它的窗口已经出画（[_startBackPoll] 里看 `vo-configured`）。
  static final ValueNotifier<bool> ownedShown = ValueNotifier<bool>(false);

  /// mpv 的窗口里按了 Alt+F4 / 关窗：外框注册成关闭摩多。
  static VoidCallback? onClose;

  /// 控制条的「关闭该视频」（uosc）：外框注册，关掉视频、回到之前的页面。
  static VoidCallback? onCloseVideo;

  /// 标题栏浮在视频上：mpv 的窗口盖满整个客户区，标题栏由摩多那份 osc.lua 的顶栏画（返回、标题、
  /// 播放面板、置顶、最小化、最大化、关闭），跟控制条一起随鼠标出现、隐藏；按钮都交给摩多执行，按住顶栏拖的是摩多的
  /// 窗口（runner 的 MpvChildProc）。右栏面板开着时顶栏收起，面板那一栏上面露出摩多自己的标题条（两套窗口按钮不同时
  /// 出现）。

  /// 顶栏上的最小化、最大化 / 还原（双击顶栏也是）：外框注册。
  static VoidCallback? onMinimize;
  static VoidCallback? onMaximizeRestore;

  static bool? _topBarSent;
  static void setOwnedTopBar(bool on) {
    if (on == _topBarSent) return;
    _topBarSent = on;
    unawaited(_channel.invokeMethod<void>('setOwnedTopBar', {..._surface, 'on': on}).catchError((_) {}));
  }

  static bool? _maximizedSent;
  static bool? _pinnedSent;
  static double? _boostSent;
  static bool _pinHooked = false;
  static String? _titleSent;

  /// 顶栏的最大化图标（窗口最大化或全屏时是「还原」）、置顶图标和标题（番剧名、第几集）。
  static bool? _fullscreenSent;
  static String? _titleMainSent;
  static String? _titleSubSent;
  static void setOwnedWindowState(
      {required bool maximized,
      required bool pinned,
      required String title,
      bool fullscreen = false,
      String titleMain = '',
      String titleSub = ''}) {
    final vs = _vs;
    if (vs == null || !ownsWindow(vs)) return;
    // uosc 的顶栏：番名粗体、「第 8 集 · 集名」次要色，分两段给
    if (titleMain != _titleMainSent || titleSub != _titleSubSent) {
      _titleMainSent = titleMain;
      _titleSubSent = titleSub;
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/title-main', titleMain]).catchError((_) => false));
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/title-sub', titleSub]).catchError((_) => false));
    }
    if (fullscreen != _fullscreenSent) {   // uosc 的顶栏：全屏时只留面板键和退出全屏
      _fullscreenSent = fullscreen;
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/fullscreen', fullscreen ? 'yes' : 'no'])
          .catchError((_) => false));
    }
    if (maximized != _maximizedSent) {
      _maximizedSent = maximized;
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/maximized', maximized ? 'yes' : 'no'])
          .catchError((_) => false));
    }
    if (pinned != _pinnedSent) {
      _pinnedSent = pinned;
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/pinned', pinned ? 'yes' : 'no'])
          .catchError((_) => false));
    }
    // 控制条的音量细条按摩多的音量画（和滚轮、快捷键调音量时左上角那条同一个数）：它要知道音量增强，才能从
    // mpv 的 volume（摩多设的是「音量 × 增强」的立方根 × 100）倒算回来
    if (vs.volumeBoost != _boostSent) {
      _boostSent = vs.volumeBoost;
      unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/volume-boost', '${vs.volumeBoost}'])
          .catchError((_) => false));
    }
    if (title != _titleSent && title.isNotEmpty) {
      _titleSent = title;
      unawaited(vs.player.runKernelCommand(['set', 'title', title]).catchError((_) => false));
    }
  }

  /// 新的 mpv（新窗口）：顶栏开关、最大化、置顶、标题要重新告诉它。
  static void _resendTopBar() {
    _topBarSent = null;
    _maximizedSent = null;
    _pinnedSent = null;
    _boostSent = null;
    _fullscreenSent = null;
    _titleMainSent = null;
    _titleSubSent = null;
    _titleSent = null;
  }

  /// 右栏面板开关（[MoMpvPanel]）：mpv 让出 / 收回右边 [width] 逻辑像素。
  /// [float]：面板浮在画面上（[MoMpvPanel.floating]）：画面不让，mpv 的窗口只在面板那一块挖空。
  static void setOwnedPanel(bool open, double width, {bool float = false}) {
    unawaited(_channel.invokeMethod<void>('setOwnedPanel', {
      ..._surface,
      'open': open,
      'width': width,
      'float': float,
      'right': MoMpvPanel.floatRight,
      'top': MoMpvPanel.floatTop,
      'bottom': MoMpvPanel.floatBottom,
      if (float) 'height': MoMpvPanel.floatHeight,
      if (float) 'radius': MoMpvPanel.floatRadius,
    }).catchError((_) {}));
  }

  static void _runCommand(VideoPlayerState vs, String cmd) {
    if (MoUosc.enabled && MoUosc.handle(vs, cmd)) return;   // uosc 的菜单、菜单里选中的项
    switch (cmd) {
      case 'back':
        // 让开给对话框时（mpv 的窗口隐身了，可键盘焦点可能还在它那儿）：Esc 交给摩多的播放层，盖着对话框就只关对话框，
        // 不离开播放层。
        if (yielded.value) {
          MoPlayerUiBridge.handleEscape();
          return;
        }
        // 下一集倒计时中：Esc 取消自动播放下一集
        if (AutoNextEpisodeService.instance.isCountingDown) {
          AutoNextEpisodeService.instance.cancelAutoNext();
          if (MoUosc.enabled) {
            MoUosc.osdText(vs, '已取消自动播放下一集', icon: 'close');
          } else {
            unawaited(vs.player.runKernelCommand(['show-text', '已取消自动播放下一集', '1500']));
          }
          return;
        }
        // 右栏面板开着时 Esc 先关面板
        if (MoMpvPanel.isOpen) {
          MoMpvPanel.close();
          return;
        }
        // 全屏时 Esc 先退出全屏，和 mpv 自己一样
        if (vs.isFullscreen) {
          unawaited(vs.toggleFullscreen());
          return;
        }
        _backWatch = Stopwatch()..start();
        onBack?.call();
      // 顶栏左上角的返回键：一次就回摩多。菜单、播放设置面板开着时一起关掉，下一集倒计时中顺带取消
      // （不提示），不像 Esc 那样一层层退。盖着对话框时照旧只关对话框；全屏时照旧先退出全屏。
      case 'back-button':
        if (yielded.value) {
          MoPlayerUiBridge.handleEscape();
          return;
        }
        if (vs.isFullscreen) {
          unawaited(vs.toggleFullscreen());
          return;
        }
        if (AutoNextEpisodeService.instance.isCountingDown) AutoNextEpisodeService.instance.cancelAutoNext();
        if (MoUosc.enabled) MoUosc.closeMenu(vs);
        if (MoMpvPanel.isOpen) MoMpvPanel.closeNow();
        _backWatch = Stopwatch()..start();
        onBack?.call();
      case 'fullscreen':
        unawaited(vs.toggleFullscreen());
      case 'close-video':
        onCloseVideo?.call();
      // 顶栏的最小化、最大化；全屏时最大化按钮退出全屏
      case 'minimize':
        onMinimize?.call();
      case 'maximize':
        if (vs.isFullscreen) {
          unawaited(vs.toggleFullscreen());
        } else {
          onMaximizeRestore?.call();
        }
      // 双击：在顶栏里是最大化 / 还原（和系统标题栏一样），在画面上是全屏
      case 'dblclick':
        unawaited(() async {
          var onBar = false;
          if (_topBarSent == true && !vs.isFullscreen) {
            final y = double.tryParse(((await vs.player.getLiveProperty('mouse-pos/y')) ?? '').replaceAll('"', ''));
            final bar = double.tryParse(
                ((await vs.player.getLiveProperty('user-data/moduo/topbar-px')) ?? '').replaceAll('"', ''));
            onBar = y != null && bar != null && y >= 0 && y < bar;
            debugPrint('[MoNative] double click at y=$y, top bar $bar px: ${onBar ? 'maximize' : 'fullscreen'}');
          }
          if (onBar) {
            onMaximizeRestore?.call();
          } else {
            unawaited(vs.toggleFullscreen());
          }
        }());
      case 'danmaku':
        // 摩多的「显示弹幕」快捷键（D）；提示用 mpv 自己的 OSD（摩多的提示被 mpv 的窗口盖着）
        unawaited(() async {
          await vs.moToggleDanmakuVisible();
          if (MoUosc.enabled) {
            MoUosc.osdText(vs, vs.danmakuVisible ? '已显示弹幕' : '已隐藏弹幕',
                icon: vs.danmakuVisible ? 'chat_bubble_outline' : 'comments_disabled');
          } else {
            await vs.player.runKernelCommand(['show-text', vs.danmakuVisible ? '显示弹幕' : '隐藏弹幕', '1200']);
          }
        }());
      case 'shot-subtitles':
      case 'shot-video':
      case 'shot-window':
        unawaited(_screenshot(vs, cmd.substring(5)));
      case 'panel-episodes':
        MoMpvPanel.toggle(MoPlayerPopup.episodes);
      case 'panel-settings':
        MoMpvPanel.toggle(MoPlayerPopup.settings);
      // osc 的字幕、音轨按钮（runner 设的 osc 选项）：右栏开摩多的字幕、音轨菜单
      case 'panel-subtitles':
        MoMpvPanel.toggle(MoPlayerPopup.subtitles);
      // 字幕菜单的「字幕样式 ›」：播放设置面板，字幕样式页
      case 'panel-subtitle-style':
        if (MoUosc.enabled) MoUosc.closeMenu(vs);
        MoMpvPanel.controller.openSettings(MoSettingsTab.subtitleStyle);
      case 'panel-audio':
        MoMpvPanel.toggle(MoPlayerPopup.audio);
      case 'test-panel':
        if (Platform.environment['MODUO_TEST_PANEL'] == '1') MoMpvPanel.toggle(MoPlayerPopup.settings);
      case 'test-live-keys':
        if (Platform.environment['MODUO_TEST_LIVE_KEYS'] == '1') {
          unawaited(HotkeyService().updateShortcut('volume_up', 'K'));
          unawaited(vs.setSeekStepSeconds(10));
        }
      case final String hk when hk.startsWith('hk:'):
        HotkeyService().runAction(hk.substring(3));
      case 'close':
        // 先让 mpv 的窗口隐身：摩多关闭时可能要弹确认，不能被它盖住
        unawaited(_channel.invokeMethod<void>('hideOwnWindow', _surface).catchError((_) {}).whenComplete(() {
          _setCloaked(true);
          onClose?.call();
        }));
      case 'next':
        unawaited(Future.sync(vs.playNextEpisode));
      case 'prev':
        unawaited(Future.sync(vs.playPreviousEpisode));
    }
  }


  /// mpv 自己开窗时的返回（直接切）：先换摩多界面，这一帧画好以后再藏 mpv 的窗口，不黑、不露底。
  /// 小球里的画面由离开播放层时的 [captureForCollapse] 在后台取。
  /// 离开播放层之前视频在不在播（[leaveOwned] 一开始就记下）：圆形收起时 runner 先替摩多暂停再截帧，摩多判断
  /// 「离开时是不是摩多暂停的」要看它动手之前的状态。取一次就清掉；不是 mpv 出画的收起时为 null，照旧看当时的状态。
  static bool? _playingBeforeLeave;
  static bool? takePlayingBeforeLeave() {
    final v = _playingBeforeLeave;
    _playingBeforeLeave = null;
    return v;
  }

  static Future<void> leaveOwned(VideoPlayerState vs, VoidCallback leave, {bool pageUnder = false, Rect? ball}) async {
    if (_backBusy) return;
    _backBusy = true;
    // uosc 的返回键：runner 的命令监视比这边的轮询早看到，已经先暂停了，它记下了暂停前在不在播（只问 runner 的内存，
    // 不问 mpv）；问不到（Esc、摩多自己的返回键）照旧看现在的状态
    bool? early;
    try {
      early = await _channel.invokeMethod<bool>('ownedBackWasPlaying', _surface);
    } catch (_) {}
    _playingBeforeLeave = early ?? vs.status == PlayerStatus.playing;
    try {
      if (pageUnder) {
        // 页面本来就画在 mpv 的窗口底下（mo_shell）：直接隐身（或者放圆形收起），再在逻辑上离开播放层，底下这一帧几乎不变
        var circled = false;
        if (ball != null && PlayerFactory.mpvOwnsCircle) circled = await _circle('ownedCollapse', ball);
        if (!circled) {
          try {
            await _channel.invokeMethod<void>('hideOwnWindow', _surface);
          } catch (_) {}
        }
        _setCloaked(true);
        debugPrint('[MoNative] leave (page under mpv): hidden at ${_backWatch.elapsedMilliseconds} ms ${moLogClock()}');
        leave();
        return;
      }
      // direct switch: Moduo's page is drawn under mpv's window first, then the window goes; no transition frame
      leave();
      await SchedulerBinding.instance.endOfFrame;
      // endOfFrame is the UI thread's side; the page can still be rasterising when mpv's window goes (cloaking takes
      // effect at the very next composition). Measured: the first back of a session reached the screen 40-54 ms
      // later (see-through player layer meanwhile), later ones within a frame. Wait two refresh periods, 80 ms the
      // first time. (Better: keep the page rendered under mpv's window while playing - see the report.)
      final hz = ui.PlatformDispatcher.instance.views.first.display.refreshRate;
      final twoFrames = (2000 / (hz > 0 ? hz : 60)).ceil();
      await Future<void>.delayed(Duration(milliseconds: _backedOnce ? twoFrames : 80));
      _backedOnce = true;
      debugPrint('[MoNative] leave: page frame done at ${_backWatch.elapsedMilliseconds} ms ${moLogClock()}');
      try {
        await _channel.invokeMethod<void>('hideOwnWindow', _surface);
      } catch (_) {}
      _setCloaked(true);
      debugPrint('[MoNative] leave: mpv window hidden at ${_backWatch.elapsedMilliseconds} ms ${moLogClock()}');
    } finally {
      _backBusy = false;
    }
  }


  /// 展开放完、播放层回来了：mpv 的窗口重新显示（在 [leaveOwned] 里藏起来以后，runner 不会自己把它显示回来）。
  static Future<void> showOwned() async {
    final vs = _vs;
    // 没有视频（取消了打开、关了视频）：mpv 的窗口是停下以后的空壳，不放出来。以前点小球进空的播放层，圆形展开放完
    // 照样放出它，黑画面加控件盖住「没有正在播放的视频」
    if (vs == null || !ownsWindow(vs) || !vs.hasVideo) return;
    final w = Stopwatch()..start();
    _showing++;
    _quietUi();
    try {
      await _channel.invokeMethod<void>('showOwnWindow', _surface);
    } catch (_) {}
    _showing--;
    _setCloaked(false);
    debugPrint('[MoNative] mpv window shown in ${w.elapsedMilliseconds} ms ${moLogClock()}');
  }

  /// uosc 的顶栏、控制条藏好，等光标真的动了再出来（藏起 mpv 的窗口时、要露出它之前）。
  static void _quietUi() {
    final vs = _vs;
    if (vs != null && MoUosc.enabled && ownsWindow(vs)) MoUosc.hideUi(vs);
  }

  static VideoPlayerState? _vs;

  /// 播放层绑定的播放状态（[bind]），没有时 null（MoKeyForward 用）。
  static VideoPlayerState? get boundState => _vs;
  static bool _quiet = false;
  static String? _sync;
  static Timer? _resampleTimer;

  /// 现在是不是 mpv 自己出画（Windows，画在 mpv 自己的窗口里）。
  static bool active(VideoPlayerState vs) =>
      !kIsWeb && Platform.isWindows && vs.player.prefersPlatformVideoSurface;

  static bool get _resampleAllowed => Platform.environment['MODUO_NATIVE_RESAMPLE'] != '0';

  /// 播放器的界面层出现时调一次（重复调没关系）。
  static void bind(VideoPlayerState vs) {
    if (identical(_vs, vs)) return;
    _sentBackLeaves = null;
    _sentEpisodeButtons = null;
    _vs?.removeListener(_changed);
    _vs = vs;
    vs.addListener(_changed);
    debugPrint('[MoNative] bind active=${active(vs)}');
    MoUiClock.quiet = _isQuiet;
    MoUiClock.nativeOutput = () => _vs != null && active(_vs!);
    MoUiClock.silent = _isSilent;
    MoTrackMemory.mpvConfirmsOf = () {   // 手动选的轨道等 mpv 确认了再记（mo_track_memory.dart）
      final v = _vs;
      return v != null && ownsWindow(v);
    };
    if (ownsWindow(vs)) {
      _startBackPoll();
      MoMpvDanmaku.bind(vs);   // 弹幕交给 mpv 画（ASS 副字幕轨）
      _bindKeys(vs);           // mpv 窗口里的按键以摩多的快捷键设置为准
      _bindYield();            // 摩多的对话框、出错界面、提示条、下一集倒计时不被 mpv 的窗口盖住
      if (!_pinHooked) {   // 置顶变了：顶栏的图钉跟着换
        _pinHooked = true;
        MoWindowPin.pinned.addListener(() {
          final v = _vs;
          if (v == null || _maximizedSent == null || _titleSent == null) return;
          // 只换图钉：别的照上一次发的原样带上。以前只带了这三样，番名和集数两段被清空（uosc 退回去画整串标题，
          // 整串都成了粗体），全屏也被当成了否（全屏时按置顶，顶栏多出窗口键）。
          setOwnedWindowState(
              maximized: _maximizedSent!,
              pinned: MoWindowPin.pinned.value,
              title: _titleSent!,
              fullscreen: _fullscreenSent ?? false,
              titleMain: _titleMainSent ?? '',
              titleSub: _titleSubSent ?? '');
        });
      }
      _watchErrors(vs);
      _checkOsc(vs);           // 摩多带的 osc.lua 没跑起来时换回 libmpv 内置的
      _panelStress(vs);        // 测试钩子：MODUO_TEST_PANEL_STRESS
    }
    _changed();
  }

  /// mpv 的窗口出来了、没隐身：摩多这边什么都看不见。
  static bool _isSilent() {
    final vs = _vs;
    return vs != null && ownsWindow(vs) && ownedShown.value && !_ownedCloaked;
  }

  static bool _ownedCloaked = false;

  /// mpv 的窗口盖着时，摩多要露出来的东西（对话框、打不开 / 出错的界面）：mpv 暂时隐身，外框按平常的播放层画
  /// （mo_shell 看 [yielded]）；理由都没了、还在播放层，就把 mpv 的窗口显示回来。只在它真的盖着时才让。
  static final ValueNotifier<bool> yielded = ValueNotifier<bool>(false);
  static final Set<Object> _yieldReasons = {};

  /// 外框注册：现在是不是在播放层。
  static bool Function()? inPlayerLayer;

  static void yieldFor(Object reason, bool on) {
    final vs = _vs;
    if (on) {
      if (_yieldReasons.contains(reason)) return;
      if (_yieldReasons.isEmpty) {
        // 出错时摩多的 hasVideo 已经变成 false，轮询不再看 mpv 的窗口（ownedShown 跟着变 false），可它还显示着黑屏
        // 盖在「打不开」上面：出错这一种只看它有没有隐身
        final covering = reason == 'playback-error'
            ? vs != null && ownsWindow(vs) && !_ownedCloaked
            : _isSilent();
        if (!covering || !(inPlayerLayer?.call() ?? false)) {
          debugPrint('[MoNative] no need to yield for ${reason is Route ? 'dialog' : reason}: silent=${_isSilent()} '
              'playerLayer=${inPlayerLayer?.call()}');
          return;
        }
        unawaited(_channel.invokeMethod<void>('hideOwnWindow', _surface).catchError((_) {}));
        _setCloaked(true);
        yielded.value = true;
        if (vs != null) _syncBackLeaves(vs);
        debugPrint('[MoNative] mpv window yields to Moduo: ${reason is Route ? 'dialog' : reason}');
      }
      _yieldReasons.add(reason);
    } else {
      if (!_yieldReasons.remove(reason) || _yieldReasons.isNotEmpty) return;
      yielded.value = false;
      if (vs != null) _syncBackLeaves(vs);
      if (vs != null && ownsWindow(vs) && (inPlayerLayer?.call() ?? false)) unawaited(showOwned());
      debugPrint('[MoNative] mpv window back after: ${reason is Route ? 'dialog' : reason}');
    }
  }

  // ------------------------------------------------------------------ 准备好了才露出来

  /// 正在打开、摩多还没把这个文件设置完：mpv 的窗口藏着（runner 的 gateOwnWindow），外框照平常的播放层画、
  /// 盖「正在打开」。设置完、mpv 把续播位置上的那一帧画出来以后才露出窗口、开始播放。
  static final ValueNotifier<bool> revealPending = ValueNotifier<bool>(false);
  static int _gateToken = 0;
  static Stopwatch? _gateWatch;

  /// 文件已加载（mpv 打开了流、知道有哪些轨道，[markFileLoaded]）以后最多再等这么久；没等到的照样露出来开始播，
  /// 日志里写是哪一步没等到。文件加载之前（连服务器、读文件头）不设上限，一直「正在打开」加「取消」，让 mpv 自己的
  /// 网络超时去报错（网络慢时 5 秒一到露出一个还没画面的窗口反而难看）。
  static const Duration revealLimit = Duration(seconds: 5);
  static final int _testRevealHoldMs = (Platform.environment['MODUO_PROFILE'] ?? '').isNotEmpty
      ? int.tryParse(Platform.environment['MODUO_TEST_REVEAL_HOLD_MS'] ?? '') ?? 0
      : 0;
  static Stopwatch? _loadedWatch;

  /// 文件已加载：mpv 打开了流、读出了轨道（track-list/count > 0）。5 秒的兜底从第一次看到它算起（prepare 返回时
  /// 不一定已经加载，WebDAV 上实测 prepare 先回来）。
  static Future<void> _checkFileLoaded(VideoPlayerState vs) async {
    if (_loadedWatch != null) return;
    final n = int.tryParse(((await vs.player.getLiveProperty('track-list/count')) ?? '').replaceAll('"', '')) ?? 0;
    if (n <= 0) return;
    _loadedWatch = Stopwatch()..start();
    _loadedAtMs = _gateWatch?.elapsedMilliseconds;
    debugPrint('[MoNative] opening: file loaded (seen ${_gateWatch?.elapsedMilliseconds ?? 0} ms after the gate)');
  }

  /// 在播放中打开另一个视频（切集、下一集）时，清掉上一集的状态之前调：先把 mpv 停住（上一集反正要停）。
  /// 以前还抓下上一集停在的那一帧垫在「正在打开」底下；现在切集时回到黑底显示加载信息、加载完再出下一个视频，
  /// 不再抓。mpv 不接管、不在播放层、mpv 的窗口没盖着时什么都不做。
  static Future<void> holdSwitchFrame(VideoPlayerState vs) async {
    if (kIsWeb || !Platform.isWindows || !ownsWindow(vs)) return;
    if (!vs.hasVideo || !_isSilent() || !(inPlayerLayer?.call() ?? false)) return;
    try {
      vs.player.setProperty('pause', 'yes');
    } catch (_) {}
  }

  /// 打开文件前调（mpv 接管时）：返回这一次的号，[revealWhenReady]、[releaseGate] 用它（后来的打开会换号）。不接管时 null。
  static Future<int?> gateOpening(VideoPlayerState vs) async {
    if (kIsWeb || !Platform.isWindows || !PlayerFactory.mpvOwnsPlayback) return null;
    // Erika 等别的内核：没有 mpv 的窗口可等（这一次用哪个内核看设置，播放器可能还是上一个内核建的）
    if (PlayerFactory.getKernelType() != PlayerKernelType.mediaKit) return null;
    final token = ++_gateToken;
    _gateWatch = Stopwatch()..start();
    _loadedWatch = null;
    _loadedAtMs = null;
    if (token != _gateToken) return null;
    revealPending.value = true;
    unawaited(_channel.invokeMethod<void>('gateOwnWindow', {..._surface, 'on': true}).catchError((_) {}));
    debugPrint('[MoNative] opening: mpv window held until ready (#$token)');
    return token;
  }

  /// 用户取消了这次打开（「正在打开」上的取消、返回，[VideoPlayerState.moCancelOpening]）：这一次的闸作废（换号，原来那次
  /// 打开之后回来的 [revealWhenReady]、[releaseGate] 都不算数），不再盖「正在打开」，mpv 的窗口照旧藏着、不露出来。
  /// 以前取消时闸一直关着：点小球回去还是「正在打开」一直转，那次打开自己结束时 mpv 的窗口反而露了出来。
  static void cancelGate(String why) {
    if (!revealPending.value) return;
    _gateToken++;
    revealPending.value = false;
    unawaited(() async {
      try {
        await _channel.invokeMethod<void>('hideOwnWindow', _surface);
        await _channel.invokeMethod<void>('gateOwnWindow', {..._surface, 'on': false, 'show': false});
      } catch (_) {}
    }());
    debugPrint('[MoNative] opening: cancelled ($why), mpv window stays hidden');
  }

  /// 打开失败、被后来的打开顶掉时：是这一次的号才放开。
  static void releaseGate(int token, String why) {
    if (token != _gateToken || !revealPending.value) return;
    unawaited(_reveal('released: $why'));
  }

  /// 先让 runner 露出 mpv 的窗口（取消隐身、让它重画一次、等 DWM 合成），回来以后摩多这层才不再盖「正在打开」。
  /// 顺序反过来时，中间有 200 多毫秒摩多这层已经透明、mpv 的窗口还没上屏，透出桌面。
  /// 返回一句给诊断日志的耗时（runner 取消隐身、到合成完各用了多久；runner 没回时写明）。
  static Future<String> _reveal(String note) async {
    final w = Stopwatch()..start();
    var timing = 'runner did not reply';
    // 这一次打开时摩多在播放层、没在给对话框让开：mpv 的窗口照样露出来，哪怕之前返回、收成小球时藏了它（在小球状态下
    // 打开另一个片子，以前 mpv 的窗口一直隐身，摩多却以为在播，屏幕上是摩多的页面）
    final show = (inPlayerLayer?.call() ?? false) && _yieldReasons.isEmpty;
    if (show) _quietUi();
    try {
      // runner 最多等 50 毫秒就回；回不来也不能一直盖着
      final r = await _channel
          .invokeMethod<Object?>(
              'gateOwnWindow', {..._surface, 'on': false, 'mark': MoPlaybackStats.diagOn, 'show': show})
          .timeout(const Duration(milliseconds: 300));
      if (r is Map) {
        String ms(Object? v) => v is num ? v.toStringAsFixed(1) : '?';
        timing = 'uncloak ${ms(r['uncloakMs'])} ms, '
            '${r['composed'] == true ? 'composed' : 'not composed yet'} at ${ms(r['composedMs'])} ms';
      } else {
        timing = 'runner replied without timing';
      }
    } catch (_) {}
    revealPending.value = false;
    if (show) _setCloaked(false);
    debugPrint('[MoNative] opening: revealed (show=$show) after ${_gateWatch?.elapsedMilliseconds ?? 0} ms ($note)');
    return '$timing; reply after ${w.elapsedMilliseconds} ms';
  }

  /// 这一次打开的经过（播放统计里那一行，[MoPlaybackStats]）：文件已加载、准备好、露出、开播各在打开后多少毫秒，
  /// 开播后 1 秒 mpv 的丢帧、延迟帧。还没打开过是 null。
  static String? lastOpening;

  /// 打开后多少毫秒看到文件已加载（[_checkFileLoaded]）。
  static int? _loadedAtMs;

  /// 开播后 1 秒读 mpv 的丢帧计数，和刚开播时比（开头有没有跳帧），记进 [lastOpening]；诊断开着时再写一行诊断日志。
  static Future<void> _diagStart(VideoPlayerState vs, int token, String reveal) async {
    const counters = ['frame-drop-count', 'decoder-frame-drop-count', 'vo-delayed-frame-count'];
    Future<Map<String, int>> read() async => {
          for (final c in counters)
            c: int.tryParse(((await vs.player.getLiveProperty(c)) ?? '').replaceAll('"', '')) ?? -1,
        };
    final before = await read();
    await Future<void>.delayed(const Duration(seconds: 1));
    if (token != _gateToken) return;
    final after = await read();
    final diff = [
      for (final c in counters)
        '$c +${(after[c]! >= 0 && before[c]! >= 0) ? after[c]! - before[c]! : '?'}',
    ].join(', ');
    String d(String c) => (after[c]! >= 0 && before[c]! >= 0) ? '+${after[c]! - before[c]!}' : '?';
    lastOpening = '${lastOpening ?? '起播'}；开播后 1 秒 丢帧 ${d('frame-drop-count')} '
        '解码丢帧 ${d('decoder-frame-drop-count')} 延迟 ${d('vo-delayed-frame-count')}';
    if (MoPlaybackStats.diagOn) MoPlaybackStats.diag('起播：露出（$reveal）后开播；开播后 1 秒 $diff');
  }

  /// 摩多这边设置完以后调：等 mpv 报跳转做完、视频输出配好、画出了帧，弹幕轨也挂好（[danmakuSettled]），再露出窗口。
  /// 返回 false：这一次已经被后来的打开顶掉，调用方别再开始播放。
  /// [start]：露出、runner 回报这一帧已经合成上屏以后调（开始播放）。照 mpv 本体的手感：暂停着的第一帧先上屏，再开始动，
  /// 声音和画面一起开始。先放起来再露出时，藏着的那段已经在播，露出后停 0.36～0.54 秒、跳掉 1～11 帧（实机
  /// 逐帧对照）；之前露出到开始动的 0.9～1.5 秒静帧是 DwmFlush 在静止屏幕上等了 470 毫秒，已经限到 50 毫秒。
  static Future<bool> revealWhenReady(VideoPlayerState vs, int token,
      {required bool Function() danmakuSettled, void Function()? start}) async {
    var waiting = <String>[];
    // 每一项最后一次还在等的时刻（日志里看时间花在哪）
    final lastWaited = <String, int>{};
    final setupDone = _gateWatch?.elapsedMilliseconds ?? 0;
    while (true) {
      if (token != _gateToken) return false;
      // 打开失败（mpv 自己的网络超时报错等）：不再等，交给出错界面
      if (vs.status == PlayerStatus.error) {
        await _reveal('open failed');
        return false;
      }
      // 取消了（关掉视频、离开）：不再等
      if (vs.status == PlayerStatus.idle || vs.status == PlayerStatus.disposed) {
        await _reveal('cancelled');
        return false;
      }
      await _checkFileLoaded(vs);
      waiting = await _notReady(vs, danmakuSettled);
      if (_loadedWatch == null) waiting = ['file loaded', ...waiting];
      for (final w in waiting) {
        lastWaited[w] = _gateWatch?.elapsedMilliseconds ?? 0;
      }
      // 测试用（测试配置下 MODUO_TEST_REVEAL_HOLD_MS=毫秒）：露出前多等这么久（不超过 revealLimit），好在「文件已加载、
      // 还没露出」时点取消
      if (_testRevealHoldMs > 0 && (_gateWatch?.elapsedMilliseconds ?? 0) < _testRevealHoldMs) {
        waiting = [...waiting, 'test hold'];
      }
      // 文件加载之前不设上限（一直「正在打开」加「取消」）；加载以后最多 revealLimit
      final timedOut = _loadedWatch != null && _loadedWatch!.elapsed >= revealLimit;
      if (waiting.isEmpty || timedOut) break;
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    if (token != _gateToken) return false;
    final timeline = ['setup $setupDone', for (final e in lastWaited.entries) '${e.key} ${e.value}'].join(', ');
    final readyAt = _gateWatch?.elapsedMilliseconds ?? 0;
    final revealed = await _reveal(
        waiting.isEmpty ? 'ready; ms: $timeline' : 'gave up waiting for: ${waiting.join(', ')}; ms: $timeline');
    if (token != _gateToken) return false;
    if (MoPlaybackStats.diagOn) vs.player.setProperty('user-data/moduo/diag', 'reveal-replied');
    final playAt = _gateWatch?.elapsedMilliseconds ?? 0;
    start?.call();
    lastOpening = '起播 文件已加载 ${_loadedAtMs ?? '?'}ms 准备好 ${readyAt}ms 开播 ${playAt}ms'
        '${waiting.isEmpty ? '' : '（没等到：${waiting.join('、')}）'}';
    unawaited(_diagStart(vs, token, revealed));
    return true;
  }

  /// 还没好的几项（空 = 都好了）：都看 mpv 自己的属性，不按固定的毫秒数等。
  static Future<List<String>> _notReady(VideoPlayerState vs, bool Function() danmakuSettled) async {
    final p = vs.player;
    Future<String> prop(String name) async => ((await p.getLiveProperty(name)) ?? '').replaceAll('"', '');
    final out = <String>[];
    if ((await prop('seeking')) != 'no') out.add('seek');
    if ((await prop('vo-configured')) != 'yes') out.add('video output');
    if ((int.tryParse(await prop('video-params/w')) ?? 0) <= 0) out.add('first frame');
    if ((await prop('estimated-frame-number')).isEmpty) out.add('frame shown');
    if (!danmakuSettled() || MoMpvDanmaku.settling) out.add('danmaku');
    return out;
  }

  /// 离开播放层时：让开的理由一笔勾销（mpv 的窗口反正藏着）。
  static void clearYield() {
    _yieldReasons.clear();
    yielded.value = false;
  }

  /// mpv 的窗口盖着时，摩多的提示条（BlurSnackBar）用 mpv 的 OSD 显示，不然看不见。
  static bool _snackToMpv(String content) {
    final vs = _vs;
    if (vs == null || !_isSilent() || content.trim().isEmpty) return false;
    unawaited(vs.player.runKernelCommand(['show-text', content, '3000']));
    debugPrint('[MoNative] snackbar on mpv OSD: $content');
    return true;
  }

  /// 下一集倒计时：摩多的提示卡被 mpv 的窗口盖着，改在 mpv 的 OSD 上每秒显示；Esc 取消（[_runCommand] 'back'）。
  static bool _countdownShown = false;
  static void _onAutoNext() {
    final vs = _vs;
    if (vs == null) return;
    if (ownsWindow(vs)) _syncBackLeaves(vs);
    final auto = AutoNextEpisodeService.instance;
    if (auto.isCountingDown && _isSilent() && MoUosc.enabled) {
      MoUosc.syncFloats(vs);   // uosc 画下一集卡，倒计时每秒跟上
    } else if (auto.isCountingDown && _isSilent()) {
      if (!_countdownShown) debugPrint('[MoNative] next-episode countdown on mpv OSD');
      _countdownShown = true;
      unawaited(vs.player.runKernelCommand(['show-text', '${auto.moCountdownSeconds} 秒后播放下一集，Esc 取消', '1100']));
    } else if (_countdownShown && !auto.isCountingDown) {
      _countdownShown = false;
    }
  }
  static void _setCloaked(bool v) {
    if (_ownedCloaked == v) return;
    _ownedCloaked = v;
    if (v) _quietUi();
    // 隐身了（回到摩多）：时钟按平常的节奏重起，下一次走（100 毫秒内）就通知界面
    MoUiClock.refreshAll();
  }

  static bool _isQuiet() {
    final vs = _vs;
    return vs != null && active(vs) && vs.hasVideo && !vs.showControls && vs.status == PlayerStatus.playing;
  }

  /// mpv 窗口里的 Esc 这次会不会离开播放层：runner 看到 Esc 会抢先暂停、取帧、起小球动画（不等 Dart 30 毫秒一次的
  /// 轮询），只有真要离开时才该这样。让开给对话框、下一集倒计时、全屏时 Esc 只关对话框 / 取消倒计时 / 退出全屏，
  /// 写进 `user-data/moduo/back-leaves` 告诉它（之前这几种情况按 Esc 视频也被暂停，开着小球还会缩成球）。
  static bool backLeaves(VideoPlayerState vs) =>
      !yielded.value &&
      !AutoNextEpisodeService.instance.isCountingDown &&
      !vs.isFullscreen &&
      !MoMpvPanel.isOpen &&   // 右栏面板开着：Esc 只关面板（之前 runner 照样起小球，mpv 缩成球、摩多停在播放层）
      !(backBlocked?.call() ?? false);

  /// 别处再加「这时 Esc 不离开」的条件（比如右栏面板开着）。
  static bool Function()? backBlocked;

  static bool? _sentBackLeaves;
  static void _syncBackLeaves(VideoPlayerState vs) {
    final v = backLeaves(vs);
    if (v == _sentBackLeaves) return;
    _sentBackLeaves = v;
    unawaited(vs.player.runKernelCommand(['set', 'user-data/moduo/back-leaves', v ? 'yes' : 'no']).catchError((_) => false));
  }

  /// 控制条（摩多带的 osc.lua）上的上一个、下一个按钮：摩多有上一集 / 下一集时可以点，点了走摩多的上下集。
  /// 判断和摩多自己播放器上的按钮一样（VideoPlayerState.canPlayPreviousEpisode / canPlayNextEpisode）。
  static String? _sentEpisodeButtons;
  static void _syncEpisodeButtons(VideoPlayerState vs) {
    final prev = vs.hasVideo && vs.canPlayPreviousEpisode;
    final next = vs.hasVideo && vs.canPlayNextEpisode;
    final v = '$prev/$next';
    if (v == _sentEpisodeButtons) return;
    _sentEpisodeButtons = v;
    for (final (key, on) in [('osc-moduo_has_prev', prev), ('osc-moduo_has_next', next)]) {
      unawaited(vs.player.runKernelCommand(['change-list', 'script-opts', 'append', '$key=${on ? 'yes' : 'no'}'])
          .catchError((_) => false));
    }
  }

  /// 控制条上摩多托管的键再同步一次（播放设置面板开、关时，它的选中底色跟着变）。
  static void syncUoscButtons() {
    final vs0 = _vs;
    if (vs0 != null && ownsWindow(vs0)) MoUosc.syncButtons(vs0);
  }

  /// 开播放设置面板时关上 uosc 里开着的菜单（同一时间只开一个）。
  static void closeUoscMenu() {
    final vs0 = _vs;
    if (vs0 != null && ownsWindow(vs0) && MoUosc.enabled) MoUosc.closeMenu(vs0);
  }

  static void _changed() {
    final vs0 = _vs;
    if (vs0 != null && ownsWindow(vs0)) {
      _syncBackLeaves(vs0);
      _syncEpisodeButtons(vs0);
      MoUosc.syncButtons(vs0);
    }
    final q = _isQuiet();
    if (q == _quiet) return;
    _quiet = q;
    debugPrint('[MoNative] quiet=$q');
    // 界面时钟马上按新状态起（不等它下一次走，安静时一秒才走一次）。
    MoUiClock.refreshAll();
    _resampleTimer?.cancel();
    if (q) {
      _resampleTimer = Timer(resampleDelay, () {
        if (_quiet && MoUiClock.anyQuiet) _setSync('display-resample');
      });
    } else {
      _setSync('audio');
    }
  }

  static void _setSync(String mode) {
    final vs = _vs;
    if (vs == null || !active(vs) || !_resampleAllowed || _sync == mode) return;
    if (_sync == null && mode == 'audio') {
      _sync = mode; // 一开始就是 audio，不用设
      return;
    }
    _sync = mode;
    debugPrint('[MoNative] video-sync=$mode');
    try {
      vs.player.setProperty('video-sync', mode);
    } catch (_) {}
  }

  /// 测试用。
  @visibleForTesting
  static void debugReset() {
    _vs?.removeListener(_changed);
    _vs = null;
    _quiet = false;
    _sync = null;
    _resampleTimer?.cancel();
    MoUiClock.quiet = null;
    MoUiClock.nativeOutput = null;
    MoUiClock.silent = null;
  }
}

/// 摩多的对话框（showDialog / showGeneralDialog）弹出时，mpv 的窗口要是正盖着就先让开，关掉后再回来
/// （[MoNativeVideo.yieldFor]）。弹出菜单、下拉框不算。挂在 MaterialApp 上（main.dart）。
class MoMpvDialogObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is RawDialogRoute) MoNativeVideo.yieldFor(route, true);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is RawDialogRoute) MoNativeVideo.yieldFor(route, false);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is RawDialogRoute) MoNativeVideo.yieldFor(route, false);
  }
}

/// 收起时 runner 截好的一帧（[MoNativeVideo.collapseFrame]）：紧排的 BGRA，加上诊断用的第几次收起、抽样哈希、平均亮度。
class MoCollapseFrame {
  const MoCollapseFrame(this.width, this.height, this.bytes, this.gen, this.hash, this.luma);
  final int width;
  final int height;
  final Uint8List bytes;
  final int gen;
  final int hash;
  final int luma;
}
