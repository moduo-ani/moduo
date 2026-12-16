import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_log_clock.dart';

/// 播放层收起来（圆形小窗）期间，视频必须停着。
///
/// 这是一个持续的状态，不是一次性的暂停：收起那一刻视频可能还在打开、缓冲、刚要起播、跳转、换下一集，之后这些流程走到
/// 「开始播放」时都要先看它。挡在三层：
/// - `VideoPlayerState.play()`：收着时不起播，只把 mpv 停住；
/// - `VideoPlayerState._setStatus`：收着时要变成「正在播放」的一律记成「已暂停」，同时把 mpv 停住；
/// - 播放器适配层（media_kit）：`state = playing`、`playDirectly()`、`setProperty('pause', 'no')` 收着时不执行。
///
/// 进播放层（点圆、后退回来、打开别的视频）时放开；放开以后要不要继续播由原来的规矩定（点圆回来保持暂停）。
abstract final class MoPlaybackHold {
  static bool _held = false;

  /// 现在收着。
  static bool get held => _held;

  /// 收起播放层。
  static void hold(String why) {
    if (_held) return;
    _held = true;
    debugPrint('[MoPlaybackHold] 收起，视频停着（$why） ${moLogClock()}');
  }

  /// 回到播放层、或者要打开一个视频。
  static void release(String why) {
    if (!_held) return;
    _held = false;
    debugPrint('[MoPlaybackHold] 放开（$why） ${moLogClock()}');
  }

  /// 拦下一次自动起播（写日志，测试和实跑用来核对）。
  static void blocked(String where) => debugPrint('[MoPlaybackHold] 拦下起播：$where ${moLogClock()}');

  /// 测试用：回到没收起的样子。
  @visibleForTesting
  static void debugReset() => _held = false;
}
