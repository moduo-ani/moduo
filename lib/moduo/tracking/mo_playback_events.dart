/// 播放的几个时刻，给追番记录用：打开一个文件、画面在走、写了一次观看进度。
///
/// 底座在 `PlaybackService` 开始播放、播放器更新位置、`WatchHistoryDatabase` 写观看记录的地方各调一次；摩多的
/// `MoTracking.attach` 装上处理。这样追番的规则不碰播放层。
abstract final class MoPlaybackEvents {
  /// 开始播放 [path]（还没打开成功）。
  static void Function(String path)? onStart;

  /// 正在播 [path]，放到 [positionMs]，全长 [durationMs]。暂停、缓冲时不调；一秒至少一次，画面逐帧更新时每帧都调。
  static void Function(String path, int positionMs, int durationMs)? onPlaying;

  /// 写了一次观看记录：位置和时长都是毫秒，[progress] 是 0–1。
  static void Function(String path, int positionMs, int durationMs, double progress)? onProgress;
}
