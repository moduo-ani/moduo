/// 打开文件时从哪里接着播：保存的位置落在片尾 3 秒以内或超出片长时从头播。
///
/// 超出片长的情况：同一路径换成了更短的文件（换了版本、换了来源）。以前照样跳到那个位置，mpv 直接到尾、画面停住，
/// 进度却按「位置 / 片长」记成 9.99 这样大于 1 的值，选集面板、账户页（≥ 0.9）和 Bangumi 同步（≥ 0.95）都会当成看完。
/// 片尾 3 秒以内：接着播马上就结束，等于没得看；正常播完时摩多本来就把位置记回 0。
/// 片长还不知道（0）时照旧用保存的位置。
int moResumePosition(int savedMs, int durationMs) {
  if (savedMs <= 0) return 0;
  if (durationMs > 0 && savedMs >= durationMs - moResumeTailMs) return 0;
  return savedMs;
}

/// 片尾这么多毫秒以内的保存位置不接着播。
const int moResumeTailMs = 3000;
