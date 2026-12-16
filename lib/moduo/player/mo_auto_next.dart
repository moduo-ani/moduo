/// 播完自动下一集的倒计时里，什么样的跳转要取消倒计时。
///
/// 底座在 `seekTo` 里只要在倒计时就取消。快进冲过片尾时，到了片尾（EOF）
/// 倒计时开始之后还会再来一次落在片尾的跳转（连按 → 的后几下，或者内部
/// 恢复位置时的跳转），倒计时就被取消，停在本集片尾。
///
/// 规则：倒计时期间，跳转目标仍在片尾（离结束不到 [moAutoNextEndMargin]）的，
/// 不取消倒计时、也不真的跳；只有跳回片中（用户想接着看这一集）才取消。
const Duration moAutoNextEndMargin = Duration(milliseconds: 1500);

bool moSeekShouldCancelAutoNext({
  required Duration target,
  required Duration duration,
}) {
  if (duration <= Duration.zero) return true;
  return target < duration - moAutoNextEndMargin;
}
