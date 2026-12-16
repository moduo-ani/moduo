// 从视频路径或地址取出给人看的名字（未识别视频的番名、标题），以及判断一段
// 文字能不能发给第三方服务。
//
// 规则：只留文件名，去掉目录和扩展名。Windows 的反斜杠路径、`file://` 和
// `http(s)://`（WebDAV 等）地址都要切开；地址里的百分号编码要解开。

const Set<String> _videoExtensions = <String>{
  '.mp4',
  '.mkv',
  '.avi',
  '.mov',
  '.flv',
  '.wmv',
  '.webm',
  '.m4v',
  '.ts',
  '.m2ts',
  '.mpg',
  '.mpeg',
  '.rmvb',
  '.rm',
  '.3gp',
  '.ogv',
  '.iso',
};

/// 路径或地址看起来是不是视频文件（按扩展名）。首页、拖放、文件夹索引用。
bool moIsVideoPath(String pathOrUrl) {
  final name = moMediaFileName(pathOrUrl);
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return false;
  return _videoExtensions.contains(name.substring(dot).toLowerCase());
}

/// 路径或地址的最后一段（不去扩展名）。
String moMediaFileName(String pathOrUrl) {
  var value = pathOrUrl.trim();
  if (value.isEmpty) return '';
  final uri = Uri.tryParse(value);
  final hasScheme = uri != null && uri.hasScheme && uri.scheme.length > 1;
  if (hasScheme) {
    // 去掉查询串和片段，取路径最后一段。
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty) {
      value = segments.last;
    } else {
      value = uri.host;
    }
  } else {
    value = value.replaceAll('\\', '/');
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final index = value.lastIndexOf('/');
    if (index >= 0) value = value.substring(index + 1);
  }
  if (value.contains('%')) {
    try {
      value = Uri.decodeComponent(value);
    } catch (_) {
      // 不是合法的百分号编码就原样用。
    }
  }
  return value;
}

/// 未识别视频的番名：文件名去掉扩展名。拿不到就返回空字符串。
String moTitleFromMediaPath(String pathOrUrl) {
  final name = moMediaFileName(pathOrUrl);
  final dot = name.lastIndexOf('.');
  if (dot > 0) {
    final extension = name.substring(dot).toLowerCase();
    if (_videoExtensions.contains(extension)) {
      return name.substring(0, dot).trim();
    }
  }
  return name.trim();
}

/// 一段文字看起来是不是本机路径或地址：带盘符（`C:\`、`C:/`）、反斜杠、
/// 以 `/` 开头的绝对路径、`\\server\share`、或者带协议的地址。
bool moLooksLikePath(String text) {
  final value = text.trim();
  if (value.isEmpty) return false;
  if (value.contains('\\')) return true;
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(value)) return true;
  if (value.startsWith('/')) return true;
  if (RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://').hasMatch(value)) return true;
  return false;
}

/// 发给第三方（AniList 等）的番名：是路径就只留文件名；整理后为空就不发
/// （返回 null）。
String? moSanitizeTitleForThirdParty(String? title) {
  if (title == null) return null;
  var value = title.trim();
  if (value.isEmpty) return null;
  if (moLooksLikePath(value)) {
    value = moTitleFromMediaPath(value);
  }
  value = value.trim();
  if (value.isEmpty || moLooksLikePath(value)) return null;
  return value;
}

/// 打开视频时加载态写的名字：「番名 集名」，缺哪个就不写哪个；都没有时用
/// 文件名（不能出现「null」）。
String moLoadingTitle({
  String? animeTitle,
  String? episodeTitle,
  required String videoPath,
}) {
  final parts = <String>[
    for (final t in <String?>[animeTitle, episodeTitle])
      if (t != null && t.trim().isNotEmpty && t.trim() != 'null') t.trim(),
  ];
  if (parts.length == 2 && parts[0] == parts[1]) parts.removeLast();
  return parts.isEmpty ? moMediaFileName(videoPath) : parts.join(' ');
}
