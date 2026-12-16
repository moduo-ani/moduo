// 摩多的发布工具：生成测试密钥、给一份通过发版检查的构建生成并签名更新清单、验清单。
// 在 app 目录下用：dart run tool/moduo_release.dart <命令> …
//
//   keygen  --out <目录> [--name moduo-test]
//       生成一对 Ed25519 钥匙（minisign 格式）：<名字>.key（私钥，不加密）、<名字>.pub。目录里已有同名文件就停下，不覆盖。
//       私钥只放仓库外，不提交、不打印。
//   manifest --build-dir <release 构建目录> --key <私钥文件> --out <目录>
//            [--names <allowed_top.txt>] [--version X.Y.Z --build N]（默认读 pubspec）
//            [--notes <文字>] [--download-page <地址>] [--url <镜像>]…
//       只收名单（默认 windows/installer/allowed_top.txt）里的顶层名字，不收 build-commit.txt、Moduo.exp、
//       Moduo.lib；dkp、Anime、logs 本来就不在名单里。写 manifest.json 和 manifest.json.minisig。
//   verify --manifest <manifest.json> --sig <manifest.json.minisig> --pub <公钥文件>
//       验签名和受信任注释；过了退出码 0，不过退出码 1。
//   verify-files --manifest <manifest.json> --dir <目录>
//       逐个核对目录里的文件大小和 sha256；全对退出码 0。
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as c;
import 'package:nipaplay/moduo/update/mo_minisign.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';

const _copyIgnore = {'build-commit.txt', 'Moduo.exp', 'Moduo.lib', 'native_assets.json'};
const _defaultNames = 'windows/installer/allowed_top.txt';

Future<void> main(List<String> args) async {
  if (args.isEmpty) return _usage();
  final opts = _parse(args.skip(1).toList());
  try {
    switch (args.first) {
      case 'keygen':
        await _keygen(opts);
      case 'manifest':
        await _manifest(opts);
      case 'verify':
        exitCode = await _verify(opts) ? 0 : 1;
      case 'verify-files':
        exitCode = await _verifyFiles(opts) ? 0 : 1;
      default:
        _usage();
    }
  } on _Fail catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  }
}

class _Fail implements Exception {
  _Fail(this.message);
  final String message;
}

void _usage() {
  stderr.writeln('dart run tool/moduo_release.dart keygen|manifest|verify|verify-files …（见文件开头的说明）');
  exitCode = 64;
}

Map<String, List<String>> _parse(List<String> a) {
  final out = <String, List<String>>{};
  for (var i = 0; i < a.length; i++) {
    if (!a[i].startsWith('--')) throw _Fail('看不懂的参数 ${a[i]}');
    final k = a[i].substring(2);
    final v = i + 1 < a.length && !a[i + 1].startsWith('--') ? a[++i] : '';
    out.putIfAbsent(k, () => []).add(v);
  }
  return out;
}

String _one(Map<String, List<String>> o, String k, {String? or}) {
  final v = o[k]?.last;
  if (v == null || v.isEmpty) {
    if (or != null) return or;
    throw _Fail('缺 --$k');
  }
  return v;
}

Future<void> _keygen(Map<String, List<String>> o) async {
  final dir = Directory(_one(o, 'out'));
  final name = _one(o, 'name', or: 'moduo-test');
  final key = File('${dir.path}${Platform.pathSeparator}$name.key');
  final pub = File('${dir.path}${Platform.pathSeparator}$name.pub');
  if (key.existsSync() || pub.existsSync()) throw _Fail('$name.key 或 $name.pub 已经在了，不覆盖');
  dir.createSync(recursive: true);
  final sk = await MoMinisignSecretKey.generate();
  await key.writeAsString(await sk.toFileText());
  await pub.writeAsString(sk.public.toFileText());
  stdout.writeln('钥匙号 ${sk.public.keyIdHex}，公钥 ${pub.path}（私钥在同一目录，不打印）');
}

/// pubspec 的 version: X.Y.Z+N
(String, int) _pubspecVersion() {
  final m = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync());
  if (m == null) throw _Fail('pubspec.yaml 里的 version 不是 X.Y.Z+N');
  return (m.group(1)!, int.parse(m.group(2)!));
}

Future<String> _sha256(File f) async => (await c.sha256.bind(f.openRead()).first).toString();

Future<void> _manifest(Map<String, List<String>> o) async {
  final buildDir = Directory(_one(o, 'build-dir'));
  if (!File('${buildDir.path}${Platform.pathSeparator}Moduo.exe').existsSync()) throw _Fail('${buildDir.path} 里没有 Moduo.exe');
  final names = {
    for (final l in File(_one(o, 'names', or: _defaultNames)).readAsLinesSync())
      if (l.trim().isNotEmpty && !l.startsWith('#')) l.trim()
  };
  final tops = {
    for (final e in buildDir.listSync()) e.uri.pathSegments.where((s) => s.isNotEmpty).last
  }..removeAll({..._copyIgnore, 'logs'});
  final outside = tops.difference(names);
  final missing = names.difference(tops);
  if (outside.isNotEmpty) throw _Fail('构建里有名单以外的顶层名字 $outside，停下（新产物先人看过再进名单）');
  if (missing.isNotEmpty) throw _Fail('构建里缺名单上的 $missing，停下');
  final (pv, pb) = _pubspecVersion();
  final version = _one(o, 'version', or: pv);
  final build = int.parse(_one(o, 'build', or: '$pb'));
  final files = <MoUpdateFile>[];
  final root = buildDir.absolute.path;
  for (final name in names.toList()..sort()) {
    final p = '$root${Platform.pathSeparator}$name';
    final list = FileSystemEntity.isDirectorySync(p)
        ? Directory(p).listSync(recursive: true).whereType<File>().toList()
        : [File(p)];
    for (final f in list) {
      final rel = f.absolute.path.substring(root.length + 1).replaceAll(r'\', '/');
      files.add(MoUpdateFile(path: rel, size: f.lengthSync(), sha256: await _sha256(f)));
    }
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  final m = MoUpdateManifest(
    version: version,
    build: build,
    publishedAt: DateTime.now().toUtc(),
    notes: _one(o, 'notes', or: ''),
    downloadPage: _one(o, 'download-page', or: ''),
    urls: [for (final u in o['url'] ?? const <String>[]) if (u.isNotEmpty) u],
    files: files,
  );
  final sk = await MoMinisignSecretKey.parse(File(_one(o, 'key')).readAsStringSync());
  final out = Directory(_one(o, 'out'))..createSync(recursive: true);
  final bytes = utf8.encode(m.toJsonText());
  final sig = await sk.sign(bytes, trustedComment: m.trustedComment, untrustedComment: 'moduo manifest, key ${sk.public.keyIdHex}');
  await File('${out.path}${Platform.pathSeparator}manifest.json').writeAsBytes(bytes);
  await File('${out.path}${Platform.pathSeparator}manifest.json.minisig').writeAsString(sig);
  final total = files.fold<int>(0, (s, f) => s + f.size);
  stdout.writeln('清单：$version（构建 $build），${files.length} 个文件，${(total / 1048576).toStringAsFixed(1)} MB，钥匙号 ${sk.public.keyIdHex} → ${out.path}');
}

Future<bool> _verify(Map<String, List<String>> o) async {
  final bytes = File(_one(o, 'manifest')).readAsBytesSync();
  final sig = File(_one(o, 'sig')).readAsStringSync();
  final pub = MoMinisignPublicKey.parse(File(_one(o, 'pub')).readAsStringSync());
  try {
    final m = await MoUpdateManifest.verifyAndParse(bytes, sig, pub);
    stdout.writeln('验过：${m.version}（构建 ${m.build}），${m.files.length} 个文件');
    return true;
  } on MoMinisignException catch (e) {
    stdout.writeln('没验过：${e.message}');
    return false;
  }
}

Future<bool> _verifyFiles(Map<String, List<String>> o) async {
  final m = MoUpdateManifest.parse(File(_one(o, 'manifest')).readAsStringSync());
  final dir = _one(o, 'dir');
  var bad = 0;
  for (final f in m.files) {
    final file = File('$dir${Platform.pathSeparator}${f.path.replaceAll('/', Platform.pathSeparator)}');
    if (!file.existsSync() || file.lengthSync() != f.size || await _sha256(file) != f.sha256) {
      bad++;
      if (bad <= 10) stdout.writeln('不一致：${f.path}');
    }
  }
  stdout.writeln('${m.files.length} 个文件，不一致 $bad 个');
  return bad == 0;
}
