import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 播放时要不要「每个刷新周期都推进一次」（缺陷「播放卡顿」第二次排查）。
///
/// 原来播放时三个每帧计时器一直在跑：`VideoPlayerState` 的界面时钟、media_kit 适配层的位置插值、DFM+ 弹幕层。每个刷新
/// 周期都要一帧，240Hz 的屏上就是每秒 240 次全窗口构建加合成，哪怕 24 帧的番剧、控制条藏着、一条弹幕都没有。
///
/// 现在只有画面上真有东西要逐帧动时（有弹幕在显示，或字幕整块模式）才逐帧；别的时候界面时钟每 [MoUiClock.interval]
/// 走一次（进度、保存位置、观看记录照旧），适配层不逐帧插值、读位置时按墙钟现算。视频本身的帧靠「合成泵」（一个空的每帧
/// 计时器，不重建界面）每个刷新周期合成一次，新帧在下一个刷新点上屏，节奏和原来一样。
abstract final class MoFrameClock {
  /// 现在是不是逐帧（[MoUiClock] 切换时更新）；适配层跟着它启停自己的插值计时器。
  static final ValueNotifier<bool> perFrame = ValueNotifier<bool>(true);
}

/// 换倍速后追平（`VideoPlayerState` 的 `_moSettleAfterRateChange`）：平滑时钟领先 [leadMs] 时，这次走时把锚点往后挪多少毫秒——
/// 这段增量（[dtUs] 微秒 × 倍速）的 15%，不超过领先量。平滑时钟按八五折走，不倒退。
double moRateCatchUpShift({required double leadMs, required int dtUs, required double rate}) =>
    math.min(leadMs, dtUs / 1000.0 * rate * 0.15);

/// 拖进度保护的保底（出现过时间轴差停在约 18 秒）：同一个拖进度目标挂了 [limitMs] 毫秒播放位置还没对上，就该
/// 直接对齐到播放位置（原来的保护只在播放位置和目标相差不到 100 毫秒时才解除，没采到那个窗口就一直错下去）。
class MoSeekGuard {
  MoSeekGuard({this.limitMs = 1500});

  final int limitMs;
  double? _target;
  int _sinceMs = 0;

  /// 每次走时调：[target] 是现在的拖进度目标（没有就是 null），[nowMs] 是现在的毫秒数。返回 true 表示该强制对齐了。
  bool expired(double? target, int nowMs) {
    if (target == null) {
      _target = null;
      return false;
    }
    if (_target != target) {
      _target = target;
      _sinceMs = nowMs;
      return false;
    }
    if (nowMs - _sinceMs < limitMs) return false;
    _target = null;
    return true;
  }
}

/// `VideoPlayerState` 的界面时钟：用法和原来的 [Ticker] 一样（start、stop、dispose、isActive、isTicking），回调拿到
/// 「从开始到现在」的时间。[needsFrames] 为真时用 [Ticker]（跟着刷新周期，弹幕平滑照旧）；为假时用定时器。每次回调后
/// 再问一次 [needsFrames]，变了就换方式，换之前调 [onSwitch]（重新对齐平滑时钟的锚点：两种方式的「从开始到现在」不是
/// 同一个起点）。
/// 播放的平滑时钟（`VideoPlayerState.playbackTimeMs`）：mpv 接管、它的窗口盖着时（[MoUiClock.silentNow]）只记下值、
/// 不通知（听它的弹幕层、进度条、字幕不重画），不再盖着时 [MoUiClock.refreshAll] 让它补通知一次。
class MoPlaybackClockNotifier extends ValueNotifier<double> {
  MoPlaybackClockNotifier(super.value) {
    _all.add(this);
  }

  static final Set<MoPlaybackClockNotifier> _all = {};
  bool _held = false;

  @override
  set value(double v) {
    if (!MoUiClock.silentNow) {
      _held = false;
      super.value = v;
      return;
    }
    if (v == super.value) return;
    _held = true;
    _quietValue = v;
  }

  double? _quietValue;

  @override
  double get value => _held ? (_quietValue ?? super.value) : super.value;

  static void _releaseAll() {
    if (MoUiClock.silentNow) return;
    for (final n in _all) {
      if (n._held) {
        n._held = false;
        final v = n._quietValue;
        n._quietValue = null;
        if (v != null) n.setValueAndNotify(v);
      }
    }
  }

  void setValueAndNotify(double v) => super.value = v;

  @override
  void dispose() {
    _all.remove(this);
    super.dispose();
  }
}

class MoUiClock {
  MoUiClock(this._onTick, {required this.needsFrames, this.onSwitch}) {
    _instances.add(this);
  }

  /// 原生视频（`MoNativeVideo`）：视频由 mpv 自己上屏，合成泵没有用（它只是让 Flutter 每个刷新周期去取一次视频纹理），
  /// 原生模式下一直不开。null 或返回 false 时照旧。
  static bool Function()? nativeOutput;

  /// 原生视频「安静」（控制条藏着、没有东西逐帧动）：定时器改成 [quietInterval] 走一次。Flutter 在播放时出帧会让
  /// mpv 的 display-resample 丢帧。
  static bool Function()? quiet;
  static const Duration quietInterval = Duration(seconds: 1);

  /// 由 mpv 接管播放、它的窗口盖着摩多：界面上没有一样东西看得见，时钟按安静走（一秒一次、不逐帧），走的时候只更新
  /// 进度这些字段、不通知界面重建（[silentNow]，VideoPlayerState 的界面时钟看它）。
  static bool Function()? silent;
  static bool get silentNow {
    try {
      return silent?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  static final Set<MoUiClock> _instances = {};

  /// 原生视频的安静状态变了：每个时钟马上按新状态重起。
  static void refreshAll() {
    MoPlaybackClockNotifier._releaseAll();
    for (final c in _instances.toList()) {
      c._check();
    }
  }

  /// 有没有时钟正处在安静状态（定时器、一秒一次）。
  static bool get anyQuiet => _instances.any((c) => c._active && !c._perFrame && c._quietNow);

  final FutureOr<void> Function(Duration elapsed) _onTick;
  final bool Function() needsFrames;
  final VoidCallback? onSwitch;

  /// 不逐帧时多久走一次。
  static const Duration interval = Duration(milliseconds: 100);

  late final Ticker _ticker = Ticker(_fromTicker, debugLabel: 'mo-ui-clock');

  /// 不逐帧时的「合成泵」：一个什么都不做的每帧计时器（实机 240Hz 复量）。只靠纹理通知时，新的视频帧
  /// 要先申请一帧、再等下一个刷新点，帧落的位置更乱（新帧上屏间隔不匀的比例多 3～4 个百分点，没上屏的帧也多）。泵让引擎每个
  /// 刷新周期都合成一次（不改任何状态，界面不重建），新帧在下一个刷新点就被取走，和原来一样。播放时才开（[start] 到 [stop]）。
  late final Ticker _pump = Ticker((_) {}, debugLabel: 'mo-compose-pump');
  Timer? _timer;
  final Stopwatch _stopwatch = Stopwatch();
  bool _active = false;
  bool _perFrame = true;
  bool _quietNow = false;
  bool _disposed = false;

  bool get isActive => _active;
  bool get isTicking => _active;

  /// 测试用：现在是不是逐帧。
  @visibleForTesting
  bool get perFrame => _perFrame;

  void start() {
    if (_active || _disposed) return;
    _active = true;
    _perFrame = !silentNow && _ask();
    _begin();
  }

  void stop() {
    if (!_active) return;
    _active = false;
    _end();
  }

  void dispose() {
    stop();
    _disposed = true;
    _instances.remove(this);
    _ticker.dispose();
    _pump.dispose();
  }

  bool _ask() {
    try {
      return needsFrames();
    } catch (_) {
      return true;
    }
  }

  bool _askQuiet() {
    try {
      return quiet?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  bool _askNative() {
    try {
      return nativeOutput?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  void _begin() {
    MoFrameClock.perFrame.value = _perFrame;
    _quietNow = !_perFrame && (silentNow || _askQuiet());
    if (_perFrame) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _stopwatch
        ..reset()
        ..start();
      _timer = Timer.periodic(_quietNow ? quietInterval : interval, (_) => _fromTimer());
      if (!_pump.isActive && !_askNative()) _pump.start();
      if (quiet != null) debugPrint('[MoUiClock] timer quiet=$_quietNow native=${_askNative()} pump=${_pump.isActive}');
    }
  }

  void _end() {
    if (_ticker.isActive) _ticker.stop();
    if (_pump.isActive) _pump.stop();
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
  }

  void _fromTicker(Duration elapsed) {
    _onTick(elapsed);
    _check();
  }

  void _fromTimer() {
    if (!_active) return;
    _onTick(_stopwatch.elapsed);
    _check();
  }

  /// 马上再问一次要不要逐帧（比如刚拖了进度：拖进度的保护要逐帧检查，见 `VideoPlayerState.seekTo`），不等下一次走。
  void refresh() => _check();

  void _check() {
    if (!_active) return;
    final want = !silentNow && _ask();
    final quietWanted = !want && (silentNow || _askQuiet());
    if (want == _perFrame && quietWanted == _quietNow) return;
    _end();
    _perFrame = want;
    onSwitch?.call();
    _begin();
  }
}
