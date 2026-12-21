/// 这一次打开的视频算不算真的看起来了：放满 [need]，或者放到了片尾（不到 60 秒的短片）。误点进去几秒就退出的不算。
///
/// 只数画面在走的时间：暂停、缓冲、拖进度条都不算，从 8:20 续播也要再放这么久。打开别的视频、把同一个文件重新打开，
/// 都从头数。倍速按实际过的时间算。
///
/// 看的是播放器现在的位置，不是观看记录：打开以前看完的视频时，记录里的旧进度会原样写一遍，那不算这次看完。
class MoPlayedMeter {
  MoPlayedMeter({this.need = const Duration(seconds: 60), int Function()? clockMs}) : _clockMs = clockMs ?? _monotonic();

  final Duration need;

  /// 只往前走的毫秒数（不受改系统时间影响）。
  final int Function() _clockMs;

  static int Function() _monotonic() {
    final w = Stopwatch()..start();
    return () => w.elapsedMilliseconds;
  }

  /// 两次位置变化隔得比这久，中间不是连着放的（暂停过），这一段不算。播放时最慢 1 秒报一次。
  static const maxGapMs = 3000;

  /// 放到这里算到片尾（和「看完一集」的比例一样）。
  static const endProgress = 0.9;

  String? _path;
  int? _position;
  int _at = 0;
  int _played = 0;
  bool _reached = false;

  /// 这次是从片尾之前开始放的。接着片尾放的不算「放到了片尾」。
  bool _fromBeforeEnd = false;

  Duration get played => Duration(milliseconds: _played);

  /// 要打开一个视频了：从头数。
  void open() {
    _path = null;
    _position = null;
    _played = 0;
    _reached = false;
    _fromBeforeEnd = false;
  }

  /// 正在播 [path]，放到 [positionMs]，全长 [durationMs]。这一次刚够时返回 true，只返回一次。
  bool tick(String path, int positionMs, int durationMs) {
    if (path != _path) {
      open();
      _path = path;
    }
    if (_reached) return false;
    final last = _position;
    // 播放器的位置不是每次都变：没变时先不动，等变了一起算。
    if (last == positionMs) return false;
    final now = _clockMs();
    final gap = now - _at;
    _position = positionMs;
    _at = now;
    final atEnd = durationMs > 0 && positionMs >= durationMs * endProgress;
    if (last == null) {
      _fromBeforeEnd = !atEnd;
      return false;
    }
    if (positionMs > last && gap <= maxGapMs) _played += gap;
    return _reached = _played >= need.inMilliseconds || (atEnd && _fromBeforeEnd);
  }
}
