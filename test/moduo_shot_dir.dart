import 'dart:io';

import 'package:path/path.dart' as p;

/// 存图的目录（环境变量 [name]，`MODUO_SHOTS_DIR` 或 `MODUO_CANVAS_DIR`）：没设是 null，不存图。设成空的、盘符根目录或
/// 不存在的目录时直接报错，一张都不写：空的会拼成 `/名字.png`，图就全落在盘符根目录里。
String? moShotDir(String name, {Map<String, String>? env}) {
  final v = (env ?? Platform.environment)[name];
  if (v == null) return null;
  if (v.trim().isEmpty) throw ArgumentError('$name 是空的：要么不设，要么给一个已经有的目录');
  final dir = p.normalize(p.absolute(v));
  if (p.equals(p.rootPrefix(dir), dir)) throw ArgumentError('$name 是盘符根目录（$v）：换一个目录');
  if (!Directory(dir).existsSync()) throw ArgumentError('$name 指的目录不存在（$v）：先建好');
  return v;
}
