/// 从番名、种子名生成 Windows 能用的文件夹名 / 文件名（作者旧项目踩过的坑：
/// 保存路径没过滤非法字符）。纯 Dart。
///
/// - `< > : " / \ | ? *` 换成全角的同形字（「Re:Zero」→「Re：Zero」，意思不丢）；控制字符去掉；
/// - 结尾的点和空格去掉（Windows 会悄悄去掉，路径就对不上了），开头的空格去掉；
/// - `CON`、`PRN`、`AUX`、`NUL`、`COM1`–`COM9`、`LPT1`–`LPT9`（不管大小写、带不带扩展名）后面加 `_`；
/// - 最长 [maxLength] 个字符；剩下空的用 [fallback]。
String moSafeFolderName(String name, {String fallback = '未命名', int maxLength = 120}) {
  const map = {
    '<': '＜',
    '>': '＞',
    ':': '：',
    '"': '＂',
    '/': '／',
    '\\': '＼',
    '|': '｜',
    '?': '？',
    '*': '＊',
  };
  var s = name.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
  s = s.split('').map((c) => map[c] ?? c).join();
  s = s.replaceAll(RegExp(r'\s+'), ' ').trimLeft();
  if (s.length > maxLength) s = s.substring(0, maxLength);
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (s.isEmpty) return fallback;
  final stem = s.split('.').first.toUpperCase();
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$').hasMatch(stem)) s = '${s}_';
  return s;
}
