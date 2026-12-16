/// libmpv 的 `hwdec-current` 换成给人看的解码方式：
/// `d3d11va` → 「硬解 - d3d11va」；`no` 或空 → 「软解」；读不到 → 「未知」。
String moMpvDecoderLabel(String? hwdecCurrent) {
  final value = (hwdecCurrent ?? '').trim();
  if (hwdecCurrent == null) return '未知';
  if (value.isEmpty || value == 'no' || value == 'false') return '软解';
  return '硬解 - $value';
}
