import 'dart:io';

import 'package:path/path.dart' as p;

/// 内置 Web 服务按路径读本机文件的接口只许读这些根目录里的东西：
/// `image_proxy` 的本机路径限制在媒体库根目录和应用自己的数据、缓存目录；
/// `danmaku/video_info` 限制在媒体库根目录。
///
/// 比较前先规范化（去掉 `.`、`..`、重复分隔符），再把目标和根目录都解析成真实
/// 路径（展开符号链接、Windows 的目录联接），防止用 `..` 或链接绕出去。目标不
/// 存在时直接拒绝。
class MoPathGuard {
  MoPathGuard({p.Context? context}) : _p = context ?? p.context;

  final p.Context _p;

  /// 只看字符串：[target] 规范化后是不是等于或在某个根目录里面。相对路径、带
  /// NUL 的路径一律不算。
  bool isWithinAny(String target, Iterable<String> roots) {
    if (!_sane(target)) return false;
    final normalized = _p.normalize(target);
    for (final root in roots) {
      if (!_sane(root)) continue;
      final r = _p.normalize(root);
      if (_p.equals(normalized, r) || _p.isWithin(r, normalized)) return true;
    }
    return false;
  }

  bool _sane(String value) {
    final v = value.trim();
    return v.isNotEmpty && !v.contains('\u0000') && _p.isAbsolute(v);
  }

  /// 真实路径：展开符号链接和目录联接；不存在或读不了返回 null。
  static Future<String?> realPath(String path) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return null;
      return await File(path).resolveSymbolicLinks();
    } catch (_) {
      return null;
    }
  }

  /// 按真实路径判断 [target] 在不在 [roots] 里。
  Future<bool> allows(String target, Iterable<String> roots) async {
    if (!_sane(target)) return false;
    final real = await realPath(_p.normalize(target));
    if (real == null) return false;
    final realRoots = <String>[];
    for (final root in roots) {
      if (!_sane(root)) continue;
      realRoots.add(await realPath(_p.normalize(root)) ?? _p.normalize(root));
    }
    return isWithinAny(real, realRoots);
  }
}
