/// 播放的两个时刻，给追番记录用：开始播一个文件、写了一次观看进度。
///
/// 底座在 `PlaybackService` 开始播放、`WatchHistoryDatabase` 写观看记录的地方各调一次；摩多的
/// `MoTracking.attach` 装上处理。这样追番的规则不碰播放层。
abstract final class MoPlaybackEvents {
  /// 开始播放 [path]（还没打开成功）。
  static void Function(String path)? onStart;

  /// 写了一次观看记录：位置和时长都是毫秒，[progress] 是 0–1。
  static void Function(String path, int positionMs, int durationMs, double progress)? onProgress;
}
