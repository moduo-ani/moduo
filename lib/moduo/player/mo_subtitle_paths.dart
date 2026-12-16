import 'package:flutter/foundation.dart';

/// 比较两个外挂字幕路径是不是同一个文件。
///
/// 底座里不同的地方存下的路径写法不一样（`D:\a\b.ass`、`D:/a/b.ass`、
/// `file:///D:/a/b.ass`、大小写不同），直接用 `==` 比会把同一个文件当成两个，
/// 字幕轨道菜单里就出现重复项、当前项也勾不上。
String moSubtitlePathKey(String path) {
  var value = path.trim();
  if (value.toLowerCase().startsWith('file://')) {
    try {
      value = Uri.parse(value).toFilePath(windows: _isWindows);
    } catch (_) {
      value = value.substring('file://'.length);
    }
  }
  final lower = value.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return value;
  }
  value = value.replaceAll('\\', '/');
  // 合并重复的斜杠（保留 UNC 开头的 //）。
  final unc = value.startsWith('//');
  value = value.replaceAll(RegExp(r'/{2,}'), '/');
  if (unc) value = '/$value';
  if (_isWindows) value = value.toLowerCase();
  return value;
}

bool moSameSubtitlePath(String a, String b) =>
    moSubtitlePathKey(a) == moSubtitlePathKey(b);

/// 去掉重复的字幕条目（按 [pathOf] 取出的路径比较），保留第一次出现的那条；
/// 被去掉的条目里只要有一个是激活的，留下的那条也算激活（[mergeActive]）。
List<T> moDedupeSubtitleEntries<T>(
  List<T> entries, {
  required String? Function(T entry) pathOf,
  void Function(T kept, T dropped)? mergeActive,
}) {
  final result = <T>[];
  final indexByKey = <String, int>{};
  for (final entry in entries) {
    final path = pathOf(entry);
    if (path == null || path.isEmpty) {
      result.add(entry);
      continue;
    }
    final key = moSubtitlePathKey(path);
    final existing = indexByKey[key];
    if (existing == null) {
      indexByKey[key] = result.length;
      result.add(entry);
    } else {
      mergeActive?.call(result[existing], entry);
    }
  }
  return result;
}

/// 外挂字幕列表里的这一条是不是属于另一个同名视频。
///
/// 底座按「视频文件名-大小」给每个视频的外挂字幕列表取存储键，不同目录里
/// 同名同大小的视频（比如同一集复制了两份）共用一份列表，另一个目录的字幕
/// 就混进了这个视频的菜单。
/// 判断：字幕不在本视频的目录里，而它所在的目录里也有一个和本视频同名的
/// 文件，就当它属于那个视频。别处手动加载的字幕（那个目录里没有同名视频）不受影响。
bool moSubtitleBelongsToTwinVideo({
  required String subtitlePath,
  required String videoPath,
  required bool Function(String path) exists,
}) {
  final sub = subtitlePath.replaceAll(r'\', '/');
  final video = videoPath.replaceAll(r'\', '/');
  final subDirEnd = sub.lastIndexOf('/');
  final videoDirEnd = video.lastIndexOf('/');
  if (subDirEnd < 0 || videoDirEnd < 0) return false;
  final subDir = sub.substring(0, subDirEnd);
  final videoDir = video.substring(0, videoDirEnd);
  if (moSubtitlePathKey(subDir) == moSubtitlePathKey(videoDir)) return false;
  final twin = '$subDir/${video.substring(videoDirEnd + 1)}';
  return exists(twin);
}

bool get _isWindows =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
