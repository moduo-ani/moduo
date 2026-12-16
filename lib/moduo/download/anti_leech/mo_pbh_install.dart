import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_zip.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';

export 'package:nipaplay/moduo/download/components/mo_component.dart'
    show moSha256File, moDirSize, moCopyDir, MoComponentExtractor;

String _j(String a, String b) => '$a${Platform.pathSeparator}$b';

/// 反吸血的文件分两处，可执行的组件不放「文档」里：
/// ```
/// [bin] = %LOCALAPPDATA%\moduo\Moduo[-配置名]\components\peerbanhelper\
///   installed.json            装的是哪两个版本（[MoPbhInstalled]，路径相对 bin）
///   app\pbh-<版本>\           PeerBanHelper.jar 和 libraries\
///   runtime\jre-<版本>\       Java 运行时
///   tmp\                      它的临时目录（-Djava.io.tmpdir，sqlite 每次解出一个 dll；没运行时清掉）
///   downloads\                下载中的压缩包（.part，取消、失败后留着续传）
/// [root] = <摩多数据目录>\peerbanhelper\（也是它的工作目录）
///   data\                     它的数据目录（配置、封禁库、日志）
///   backup\                   更新前的数据备份
///   pbh.lock                  单实例锁
/// ```
class MoPbhPaths {
  MoPbhPaths(this.root, {String? bin}) : bin = bin ?? root;
  final String root;
  final String bin;

  String get installed => _j(bin, 'installed.json');
  String get appDir => _j(bin, 'app');
  String get runtimeDir => _j(bin, 'runtime');
  String get data => _j(root, 'data');
  String get configDir => _j(data, 'config');
  String get mainConfig => _j(configDir, 'config.yml');
  String get profileConfig => _j(configDir, 'profile.yml');
  String get logsDir => _j(data, 'logs');
  String get tmp => _j(bin, 'tmp');
  String get downloads => _j(bin, 'downloads');
  String get backup => _j(root, 'backup');
  String get lock => _j(root, 'pbh.lock');

  String pbhDir(String version) => _j(appDir, 'pbh-$version');
  String jreDir(String version) => _j(runtimeDir, 'jre-$version');
}

/// 装好的一样东西。
class MoPbhInstalledPart {
  const MoPbhInstalledPart({required this.version, required this.path, this.sha256 = '', this.verified = true});

  final String version;

  /// 相对 [MoPbhPaths.bin]：PeerBanHelper 是 jar 的位置，Java 运行时是 java.exe 的位置。
  final String path;

  /// 压缩包的 sha256（导入的便携版没有对应的清单项时也记下）。
  final String sha256;

  /// 是摩多验证过的版本。
  final bool verified;

  factory MoPbhInstalledPart.fromJson(Map<String, Object?> j) => MoPbhInstalledPart(
        version: '${j['version']}',
        path: '${j['path']}',
        sha256: '${j['sha256'] ?? ''}',
        verified: j['verified'] != false,
      );

  Map<String, Object?> toJson() => {'version': version, 'path': path, 'sha256': sha256, 'verified': verified};
}

/// installed.json：现在用的 PeerBanHelper 和 Java 运行时。
class MoPbhInstalled {
  const MoPbhInstalled({required this.pbh, required this.jre});
  final MoPbhInstalledPart pbh;
  final MoPbhInstalledPart jre;

  static Future<MoPbhInstalled?> read(MoPbhPaths p) async {
    try {
      final f = File(p.installed);
      if (!await f.exists()) return null;
      final j = (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>();
      final r = MoPbhInstalled(
        pbh: MoPbhInstalledPart.fromJson((j['pbh'] as Map).cast<String, Object?>()),
        jre: MoPbhInstalledPart.fromJson((j['jre'] as Map).cast<String, Object?>()),
      );
      if (!await File(_j(p.bin, r.pbh.path)).exists() || !await File(_j(p.bin, r.jre.path)).exists()) return null;
      return r;
    } catch (e) {
      debugPrint('[MoPbh] 读 installed.json 失败: $e');
      return null;
    }
  }

  Future<void> write(MoPbhPaths p) async {
    await Directory(p.bin).create(recursive: true);
    final tmp = File('${p.installed}.tmp');
    await tmp.writeAsString(jsonEncode({'pbh': pbh.toJson(), 'jre': jre.toJson()}));
    await tmp.rename(p.installed);
  }

  String jar(MoPbhPaths p) => _j(p.bin, pbh.path);
  String java(MoPbhPaths p) => _j(p.bin, jre.path);
}

/// 一个压缩包里有什么（下载完核对、「从本地文件导入」判断用）。
class MoPbhPackage {
  const MoPbhPackage({
    required this.path,
    required this.sha256,
    this.pbhPrefix,
    this.pbhVersion,
    this.jarSha256,
    this.jrePrefix,
    this.jreVersion,
  });

  final String path;
  final String sha256;

  /// PeerBanHelper.jar 所在的目录（包里的路径，带「/」结尾；在根上时是空串）。
  final String? pbhPrefix;

  /// jar 里 git.properties 的 `git.build.version`。
  final String? pbhVersion;
  final String? jarSha256;

  /// Java 运行时的根目录（`bin/java.exe` 的上两层）。
  final String? jrePrefix;

  /// 运行时 `release` 文件里的 JAVA_VERSION。
  final String? jreVersion;

  bool get hasPbh => pbhPrefix != null && pbhVersion != null;
  bool get hasJre => jrePrefix != null;
}

/// 看一个文件是不是 PeerBanHelper / Java 运行时的压缩包；不是 zip 时 null。
Future<MoPbhPackage?> moInspectPbhPackage(String path) async {
  MoZipReader z;
  try {
    z = await MoZipReader.open(path);
  } catch (_) {
    return null;
  }
  try {
    String? pbhPrefix, pbhVersion, jarSha, jrePrefix, jreVersion;
    // jar：名字是 PeerBanHelper.jar、旁边有 libraries/ 的那一个（路径最短的）。
    final jars = [
      for (final e in z.entries)
        if (e.name == 'PeerBanHelper.jar' || e.name.endsWith('/PeerBanHelper.jar')) e
    ]..sort((a, b) => a.name.length.compareTo(b.name.length));
    for (final e in jars) {
      final prefix = e.name.substring(0, e.name.length - 'PeerBanHelper.jar'.length);
      if (!z.entries.any((x) => x.name.startsWith('${prefix}libraries/'))) continue;
      final bytes = await z.read(e);
      jarSha = '${crypto.sha256.convert(bytes)}';
      final jar = await MoZipReader.fromBytes(bytes);
      try {
        final props = await jar.readName('git.properties');
        if (props != null) {
          final m = RegExp(r'^git\.build\.version=(.+)$', multiLine: true).firstMatch(utf8.decode(props, allowMalformed: true));
          pbhVersion = m?.group(1)?.trim();
        }
      } finally {
        await jar.close();
      }
      if (pbhVersion != null) {
        pbhPrefix = prefix;
        break;
      }
    }
    final javas = [
      for (final e in z.entries)
        if (e.name == 'bin/java.exe' || e.name.endsWith('/bin/java.exe')) e
    ]..sort((a, b) => a.name.length.compareTo(b.name.length));
    if (javas.isNotEmpty) {
      jrePrefix = javas.first.name.substring(0, javas.first.name.length - 'bin/java.exe'.length);
      final rel = await z.readName('${jrePrefix}release');
      if (rel != null) {
        final m = RegExp(r'^JAVA_VERSION="?([^"\r\n]+)"?', multiLine: true).firstMatch(utf8.decode(rel, allowMalformed: true));
        jreVersion = m?.group(1)?.trim();
      }
    }
    if (pbhPrefix == null && jrePrefix == null) {
      return MoPbhPackage(path: path, sha256: '');
    }
    return MoPbhPackage(
      path: path,
      sha256: await moSha256File(path),
      pbhPrefix: pbhPrefix,
      pbhVersion: pbhVersion,
      jarSha256: jarSha,
      jrePrefix: jrePrefix,
      jreVersion: jreVersion,
    );
  } catch (e) {
    debugPrint('[MoPbh] 看压缩包失败: $e');
    return null;
  } finally {
    await z.close();
  }
}

// ----------------------------------------------------------------------
// 下载（共用的那一套在 components/mo_component.dart，这里留反吸血原来的名字）
// ----------------------------------------------------------------------

typedef MoPbhFailKind = MoComponentFailKind;
typedef MoPbhDownloadException = MoComponentDownloadException;
typedef MoPbhProgress = MoComponentProgress;
typedef MoPbhCancel = MoComponentCancel;

/// 下载到反吸血组件目录下的 downloads\。
class MoPbhDownloader extends MoComponentDownloader {
  MoPbhDownloader({
    required this.paths,
    required super.httpClient,
    super.allowFileUrls,
    super.stallTimeout,
  }) : super(downloadsDir: paths.downloads);

  final MoPbhPaths paths;
}

// ----------------------------------------------------------------------
// 安装
// ----------------------------------------------------------------------

/// 把压缩包解到 app\ 和 runtime\ 下面（先解到 .new，成了再改名）。返回装好的一项（还没写进 installed.json：
/// 更新时要等自检过了才换）。
class MoPbhInstaller {
  MoPbhInstaller(this.paths);
  final MoPbhPaths paths;

  Future<MoPbhInstalledPart> installPbh(MoPbhPackage pkg, {required bool verified}) async {
    final version = pkg.pbhVersion!;
    final dest = paths.pbhDir(version);
    await _extract(pkg.path, pkg.pbhPrefix!, dest);
    return MoPbhInstalledPart(
      version: version,
      path: _rel('$dest${Platform.pathSeparator}PeerBanHelper.jar'),
      sha256: pkg.sha256,
      verified: verified,
    );
  }

  Future<MoPbhInstalledPart> installJre(MoPbhPackage pkg, {required bool verified}) async {
    final version = pkg.jreVersion ?? 'unknown';
    final dest = paths.jreDir(version);
    await _extract(pkg.path, pkg.jrePrefix!, dest);
    return MoPbhInstalledPart(
      version: version,
      path: _rel(_j(_j(dest, 'bin'), 'java.exe')),
      sha256: pkg.sha256,
      verified: verified,
    );
  }

  String _rel(String abs) => abs.substring(paths.bin.length + 1);

  Future<void> _extract(String zip, String prefix, String dest) => MoComponentExtractor.extract(zip, prefix, dest);

  /// 测试可以换掉：用哪个 tar（见 [MoComponentExtractor.tarExe]）。
  static String Function() get tarExe => MoComponentExtractor.tarExe;
  static set tarExe(String Function() v) => MoComponentExtractor.tarExe = v;

  @visibleForTesting
  Future<void> extractWithTar(String zip, String prefix, String dest) => MoComponentExtractor.extractWithTar(zip, prefix, dest);

  /// 不再用的版本目录（更新成功后删旧版本；只留 installed.json 里的两项）。
  Future<void> removeUnused(MoPbhInstalled keep) async {
    for (final dir in [paths.appDir, paths.runtimeDir]) {
      final d = Directory(dir);
      if (!await d.exists()) continue;
      await for (final e in d.list()) {
        final rel = e.path.substring(paths.bin.length + 1);
        if (keep.pbh.path.startsWith(rel + Platform.pathSeparator) || keep.jre.path.startsWith(rel + Platform.pathSeparator)) continue;
        try {
          await e.delete(recursive: true);
        } catch (err) {
          debugPrint('[MoPbh] 删旧版本失败: $err');
        }
      }
    }
  }
}
