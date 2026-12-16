/// 摩多：media_kit 的播放器锁（[NativePlayer.lock]，所有播放器共用一把）换成带计时的这一把。用法不变
/// （`synchronized(computation, label: ...)`），多做两件事，供摩多的输入诊断记录（logs\input-diag.log）用：
/// - 一个调用等锁超过 1 秒：记一条（谁在等、锁在谁手里、等了多久）；等到了再记一条实际等了多久；
/// - 一个调用占着锁超过 1 秒：记一条（谁、占了多久）。
/// 起因：收起播放器后给「继续观看」截缩略图的那一下占着这把锁等 mpv 出帧，用户点了没反应（推测，记录用来证实）。
/// 只记方法名和毫秒数。摩多不设 [MoPlayerLockDiag.onEvent] 时什么也不记。
library;

import 'dart:async';

import 'package:synchronized/synchronized.dart';

/// 摩多设的回调：一条事件文字（方法名和毫秒数）。
abstract final class MoPlayerLockDiag {
  static void Function(String event)? onEvent;
}

class MoTimedLock {
  final Lock _lock = Lock();
  String? _holder;

  Future<T> synchronized<T>(FutureOr<T> Function() computation, {String label = '?'}) {
    final asked = Stopwatch()..start();
    Timer? warn;
    if (MoPlayerLockDiag.onEvent != null) {
      warn = Timer(const Duration(seconds: 1), () {
        MoPlayerLockDiag.onEvent?.call('player lock: "$label" still waiting after 1 s, held by "${_holder ?? '?'}"');
      });
    }
    return _lock.synchronized(() async {
      warn?.cancel();
      final waited = asked.elapsedMilliseconds;
      if (waited > 1000) {
        MoPlayerLockDiag.onEvent?.call('player lock: "$label" waited $waited ms');
      }
      _holder = label;
      final held = Stopwatch()..start();
      try {
        return await computation();
      } finally {
        _holder = null;
        if (held.elapsedMilliseconds > 1000) {
          MoPlayerLockDiag.onEvent?.call('player lock: "$label" held it ${held.elapsedMilliseconds} ms');
        }
      }
    });
  }
}
