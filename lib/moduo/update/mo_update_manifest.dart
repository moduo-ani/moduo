// 摩多的更新清单：manifest.json + manifest.json.minisig。
//
// 版本号的规则：pubspec 的 `version: X.Y.Z+N` 是唯一来源。
//   - X.Y.Z 是给人看的版本（安装包向导、开始菜单卸载项、摩多「关于」、清单的 version 都写它）；
//   - N 是构建号，每发一版加 1、只增不减，比新旧只看它（清单的 build）——不用解析各种写法的版本字符串；
//   - Windows 文件版本写 X.Y.Z.N。
//
// 清单的样子：
//   {"format":1,"app":"moduo","version":"0.1.0","build":1,"publishedAt":"2026-12-06T08:00:00Z",
//    "notes":"……","downloadPage":"","urls":[],
//    "files":[{"path":"Moduo.exe","size":123,"sha256":"…"}, …]}
// 签名里的受信任注释写 `moduo version:X.Y.Z build:N`，验过签名以后再核对它和 JSON 里的一致（防止拿别的版本的签名配这份清单）。
import 'dart:convert';

import 'package:nipaplay/moduo/update/mo_minisign.dart';

class MoUpdateFile {
  const MoUpdateFile({required this.path, required this.size, required this.sha256});

  /// 相对程序目录、用 / 分隔，比如 `data/app.so`。
  final String path;
  final int size;
  final String sha256;

  Map<String, Object> toJson() => {'path': path, 'size': size, 'sha256': sha256};
}

class MoUpdateManifest {
  const MoUpdateManifest({
    required this.version,
    required this.build,
    required this.publishedAt,
    this.notes = '',
    this.downloadPage = '',
    this.urls = const [],
    this.files = const [],
  });

  static const int format = 1;

  final String version;
  final int build;
  final DateTime publishedAt;
  final String notes;

  /// 「去下载页」打开的地址；空着就不给入口。
  final String downloadPage;

  /// 下载文件的镜像（按顺序试）。
  final List<String> urls;
  final List<MoUpdateFile> files;

  String get trustedComment => 'moduo version:$version build:$build';

  Map<String, Object> toJson() => {
        'format': format,
        'app': 'moduo',
        'version': version,
        'build': build,
        'publishedAt': publishedAt.toUtc().toIso8601String(),
        'notes': notes,
        'downloadPage': downloadPage,
        'urls': urls,
        'files': [for (final f in files) f.toJson()],
      };

  /// 发布工具写文件用：缩进、末尾换行，字节就是签名的对象。
  String toJsonText() => '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  static MoUpdateManifest parse(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      throw const MoMinisignException('清单不是 JSON');
    }
    if (j is! Map || j['app'] != 'moduo' || j['format'] != format) throw const MoMinisignException('不是摩多的清单，或者格式版本不认识');
    final version = j['version'];
    final build = j['build'];
    if (version is! String || version.isEmpty || build is! int || build < 1) throw const MoMinisignException('清单里的版本号不对');
    final files = <MoUpdateFile>[];
    for (final f in (j['files'] as List? ?? const [])) {
      if (f is! Map || f['path'] is! String || f['size'] is! int || f['sha256'] is! String) {
        throw const MoMinisignException('清单里的文件项不对');
      }
      files.add(MoUpdateFile(path: f['path'] as String, size: f['size'] as int, sha256: f['sha256'] as String));
    }
    return MoUpdateManifest(
      version: version,
      build: build,
      publishedAt: DateTime.tryParse(j['publishedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      notes: j['notes'] as String? ?? '',
      downloadPage: j['downloadPage'] as String? ?? '',
      urls: [for (final u in (j['urls'] as List? ?? const [])) if (u is String) u],
      files: files,
    );
  }

  /// 先验签名、再解析，再核对受信任注释和内容一致。过不了抛 [MoMinisignException]。
  static Future<MoUpdateManifest> verifyAndParse(List<int> manifestBytes, String signatureText, MoMinisignPublicKey key) async {
    final trusted = await moMinisignVerify(manifestBytes, signatureText, key);
    final m = parse(utf8.decode(manifestBytes, allowMalformed: true));
    if (trusted != m.trustedComment) throw const MoMinisignException('签名里的版本和清单里的对不上');
    return m;
  }
}
