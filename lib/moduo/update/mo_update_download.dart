// 自动更新第 2 步：后台只下变了的文件。
//
// - 拿验过签名的清单和程序目录里的文件比 sha256（另一个 isolate 里算，不卡界面），只下不一样的；
//   下载器（qbittorrent-nox\）以后作为组件单独更新，这一步不下不换；dkp、Anime、logs、.update 本来就不在清单里，也一律跳过。
// - 下到 <程序目录>\.update\<版本>+<构建号>\files\<路径>，先写 <路径>.part，断了下次从断的地方接着下（Range）。
//   镜像按清单里的顺序试；清单没写镜像时用清单地址旁边的 files/。正式地址只认 https，测试配置下才认本机的 http。
// - 每下完一个文件就核对大小和 sha256，不对就删掉换下一个镜像；都不对，这次更新不算准备好（不写 plan.txt）。
// - 都下好、都核对过，最后写 plan.txt（moduo-update.exe 照它换文件）。有 plan.txt 才算「准备好了」。
// - 一律走网络设置里的代理（MoNet）。下载期间摩多照常放片、下载器照常做种：只是后台的网络请求和写文件。
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:path/path.dart' as p;

/// 这一步动不动这个路径（清单里的相对路径，/ 分隔）。
bool moUpdatePathAllowed(String rel) {
  if (rel.isEmpty || rel.startsWith('/') || rel.contains('\\') || rel.contains(':')) return false;
  final segs = rel.split('/');
  if (segs.any((s) => s.isEmpty || s == '.' || s == '..')) return false;
  return !const {'dkp', 'anime', 'logs', '.update', 'qbittorrent-nox'}.contains(segs.first.toLowerCase());
}

/// 暂存目录的名字：`0.2.0+2`（版本里只留字母、数字、点和横线）。
String moUpdateStageName(MoUpdateManifest m) => moUpdateStageNameOf(m.version, m.build);

String moUpdateStageNameOf(String version, int build) {
  final v = version.replaceAll(RegExp(r'[^0-9A-Za-z.\-]'), '');
  return '${v.isEmpty ? 'v' : v}+$build';
}

/// 文件的 sha256（小写十六进制）；文件不在返回 null。在调用方的 isolate 里同步算。
String? moSha256FileSync(String path) {
  final f = File(path);
  if (!f.existsSync()) return null;
  final sink = _DigestSink();
  final conv = c.sha256.startChunkedConversion(sink);
  final raf = f.openSync();
  try {
    final buf = Uint8List(1 << 20);
    for (;;) {
      final n = raf.readIntoSync(buf);
      if (n <= 0) break;
      conv.add(n == buf.length ? buf : Uint8List.sublistView(buf, 0, n));
    }
  } finally {
    raf.closeSync();
  }
  conv.close();
  return sink.value.toString();
}

class _DigestSink implements Sink<c.Digest> {
  late c.Digest value;
  @override
  void add(c.Digest data) => value = data;
  @override
  void close() {}
}

/// 在另一个 isolate 里挑出 [dir] 下和清单不一样（不在、大小不对、sha256 不对）的文件。
Future<List<MoUpdateFile>> moUpdateDiffer(String dir, List<MoUpdateFile> files) => Isolate.run(() {
      final out = <MoUpdateFile>[];
      for (final f in files) {
        final path = p.joinAll([dir, ...f.path.split('/')]);
        final file = File(path);
        if (!file.existsSync() || file.lengthSync() != f.size || moSha256FileSync(path) != f.sha256) out.add(f);
      }
      return out;
    });

enum MoUpdateDownloadFail {
  /// 连不上、断了（下次接着下）
  unreachable,

  /// 下下来的文件和清单对不上（大小或 sha256），每个镜像都这样
  invalid,

  /// 磁盘空间不够
  disk,

  /// 用户点了「取消」（.part 留着，再点「下载」接着下）
  cancelled,

  /// 别的（写不了文件、清单里没有要换的文件等）
  other,
}

class MoUpdateDownloadResult {
  const MoUpdateDownloadResult.ok(this.stageDir, this.fileCount, this.bytes)
      : failKind = null,
        failHost = '';
  const MoUpdateDownloadResult.fail(this.failKind, {this.failHost = ''})
      : stageDir = '',
        fileCount = 0,
        bytes = 0;

  final String stageDir;
  final int fileCount;
  final int bytes;
  final MoUpdateDownloadFail? failKind;
  final String failHost;
  bool get ok => failKind == null;
}

class _Fail implements Exception {
  _Fail(this.kind, [this.host = '']);
  final MoUpdateDownloadFail kind;
  final String host;
}

class _Cancelled implements Exception {}

class MoUpdateDownloader {
  MoUpdateDownloader({String? appDir, http.Client Function()? client, Map<String, String>? env})
      : appDir = appDir ?? File(Platform.resolvedExecutable).parent.path,
        _client = client,
        _env = env ?? Platform.environment;

  final String appDir;
  final http.Client Function()? _client;
  final Map<String, String> _env;

  String get updateDir => p.join(appDir, '.update');
  String stageDir(MoUpdateManifest m) => p.join(updateDir, moUpdateStageName(m));
  String planPath(MoUpdateManifest m) => p.join(stageDir(m), 'plan.txt');

  /// 这次要换的文件：清单里允许动的、和程序目录里不一样的。
  Future<List<MoUpdateFile>> changedFiles(MoUpdateManifest m) =>
      moUpdateDiffer(appDir, [for (final f in m.files) if (moUpdatePathAllowed(f.path)) f]);

  /// 这个版本已经准备好了：plan.txt 在、写的是这个构建，里面的文件都在暂存目录里、大小对（sha256 由 moduo-update.exe 换之前再核对）。
  bool isReady(MoUpdateManifest m) {
    final plan = File(planPath(m));
    if (!plan.existsSync()) return false;
    try {
      final lines = plan.readAsLinesSync();
      if (lines.isEmpty || lines.first != 'moduo-update-plan\t1' || !lines.contains('to\t${_clean(m.version)}\t${m.build}')) return false;
      for (final l in lines.where((l) => l.startsWith('file\t'))) {
        final f = l.split('\t');
        final file = File(p.joinAll([stageDir(m), 'files', ...f[3].split('/')]));
        if (!file.existsSync() || file.lengthSync() != int.parse(f[1])) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 文件从哪下：清单里的镜像（按顺序），没写就用清单地址旁边的 files/。正式地址只认 https；测试配置下认本机 http。
  List<Uri> fileBases(MoUpdateManifest m, Uri manifestUri) {
    final raw = m.urls.isNotEmpty ? m.urls : [manifestUri.resolve('files/').toString()];
    final out = <Uri>[];
    for (final r in raw) {
      var u = Uri.tryParse(r);
      if (u == null || !u.hasAuthority) continue;
      if (!u.path.endsWith('/')) u = u.replace(path: '${u.path}/');
      final local = u.scheme == 'http' && (u.host == '127.0.0.1' || u.host == 'localhost') && (_env['MODUO_PROFILE'] ?? '').isNotEmpty;
      if (u.scheme == 'https' || local) out.add(u);
    }
    return out;
  }

  /// 下这个版本。[onProgress]：已有的字节（含接着下的部分）和要下的总字节。[cancelled] 返回 true 时停下（.part 留着）。
  Future<MoUpdateDownloadResult> run(MoUpdateManifest m, Uri manifestUri,
      {required String currentVersion,
      required int currentBuild,
      void Function(int done, int total)? onProgress,
      void Function()? onVerifying,
      bool Function()? cancelled}) async {
    final stage = stageDir(m);
    try {
      _dropOtherStages(stage);
      final changed = await changedFiles(m);
      if (changed.isEmpty) {
        debugPrint('[MoUpdate] ${m.version} 和现在的文件一样，没有要换的');
        return const MoUpdateDownloadResult.fail(MoUpdateDownloadFail.other);
      }
      final bases = fileBases(m, manifestUri);
      if (bases.isEmpty) {
        debugPrint('[MoUpdate] 清单里没有能用的下载地址');
        return const MoUpdateDownloadResult.fail(MoUpdateDownloadFail.other);
      }
      final filesDir = p.join(stage, 'files');
      // 暂存里已经下好、核对过的不再下（上次下到一半）
      // （isolate 传回来的是拷贝，按路径比）
      final need = {for (final f in await moUpdateDiffer(filesDir, changed)) f.path};
      final total = changed.fold<int>(0, (s, f) => s + f.size);
      var done = changed.where((f) => !need.contains(f.path)).fold<int>(0, (s, f) => s + f.size);
      for (final f in changed.where((f) => need.contains(f.path))) {
        final part = File('${p.joinAll([filesDir, ...f.path.split('/')])}.part');
        if (part.existsSync()) done += part.lengthSync().clamp(0, f.size);
      }
      onProgress?.call(done, total);
      debugPrint('[MoUpdate] ${m.version}：要换 ${changed.length} 个文件（${_mb(total)}），还要下 ${need.length} 个');
      for (final f in changed.where((f) => need.contains(f.path))) {
        await _fetch(f, bases, p.joinAll([filesDir, ...f.path.split('/')]), (n) {
          done += n;
          onProgress?.call(done, total);
        }, cancelled);
      }
      // 都下完了：暂存里要换的文件整批再核对一遍（「正在校验」），有一个不对就丢掉、这次不算准备好
      onVerifying?.call();
      final bad = await moUpdateDiffer(filesDir, changed);
      if (bad.isNotEmpty) {
        debugPrint('[MoUpdate] 校验时 ${bad.first.path} 等 ${bad.length} 个文件不对，丢掉');
        for (final f in bad) {
          _delete(File(p.joinAll([filesDir, ...f.path.split('/')])));
        }
        return const MoUpdateDownloadResult.fail(MoUpdateDownloadFail.invalid);
      }
      _writePlan(m, stage, changed, currentVersion, currentBuild);
      debugPrint('[MoUpdate] ${m.version} 准备好了：${changed.length} 个文件，${_mb(total)}');
      return MoUpdateDownloadResult.ok(stage, changed.length, total);
    } on _Fail catch (e) {
      return MoUpdateDownloadResult.fail(e.kind, failHost: e.host);
    } on _Cancelled {
      debugPrint('[MoUpdate] 用户取消了下载（.part 留着，再下时接着下）');
      return const MoUpdateDownloadResult.fail(MoUpdateDownloadFail.cancelled);
    } on FileSystemException catch (e) {
      debugPrint('[MoUpdate] 写不了文件：${e.message} ${e.osError?.message ?? ''}');
      // Windows：112 磁盘满（ERROR_DISK_FULL），39 ERROR_HANDLE_DISK_FULL
      final code = e.osError?.errorCode;
      return MoUpdateDownloadResult.fail(code == 112 || code == 39 ? MoUpdateDownloadFail.disk : MoUpdateDownloadFail.other);
    }
  }

  /// .update 里别的版本的暂存目录（旧的、下到一半又出了更新的）删掉；run（moduo-update.exe 的拷贝）、记录、日志不动。
  void _dropOtherStages(String keep) {
    final dir = Directory(updateDir);
    if (!dir.existsSync()) return;
    for (final e in dir.listSync()) {
      if (e is Directory && p.basename(e.path).contains('+') && !p.equals(e.path, keep)) {
        try {
          e.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _fetch(MoUpdateFile f, List<Uri> bases, String dest, void Function(int) onBytes, bool Function()? cancelled) async {
    var kind = MoUpdateDownloadFail.unreachable;
    var host = '';
    for (final base in bases) {
      final uri = base.resolve(f.path.split('/').map(Uri.encodeComponent).join('/'));
      host = uri.host;
      final part = File('$dest.part');
      try {
        await _download(uri, f, part, onBytes, cancelled);
        final sha = await Isolate.run(() => moSha256FileSync(part.path));
        if (sha != f.sha256) {
          debugPrint('[MoUpdate] ${uri.host} 的 ${f.path} 没通过核对，丢掉');
          _delete(part);
          kind = MoUpdateDownloadFail.invalid;
          continue;
        }
        final out = File(dest);
        if (out.existsSync()) out.deleteSync();
        part.renameSync(dest);
        return;
      } on _Cancelled {
        rethrow;
      } on _Fail catch (e) {
        kind = e.kind;
        if (e.kind == MoUpdateDownloadFail.invalid) _delete(part);
      } on FileSystemException {
        rethrow;
      } catch (e) {
        debugPrint('[MoUpdate] ${uri.host} 下 ${f.path} 断了：${e.runtimeType}');
        // 连接、超时、TLS、服务器报错：留着 .part，下次接着下
        if (kind != MoUpdateDownloadFail.invalid) kind = MoUpdateDownloadFail.unreachable;
      }
    }
    throw _Fail(kind, host);
  }

  Future<void> _download(Uri uri, MoUpdateFile f, File part, void Function(int) onBytes, bool Function()? cancelled) async {
    part.parent.createSync(recursive: true);
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > f.size) {
      _delete(part);
      have = 0;
    }
    if (have == f.size) return;
    final client = _client?.call() ?? MoNet.instance.client(strictTls: true);
    try {
      final req = http.Request('GET', uri);
      if (have > 0) req.headers['Range'] = 'bytes=$have-';
      final resp = await client.send(req).timeout(const Duration(seconds: 20));
      var append = false;
      if (resp.statusCode == 206 && have > 0) {
        final range = resp.headers['content-range'] ?? '';
        append = range.startsWith('bytes $have-');
        if (!append) throw HttpException('Content-Range 对不上：$range', uri: uri);
        debugPrint('[MoUpdate] ${f.path} 从 ${_mb(have)} 接着下');
      } else if (resp.statusCode == 200) {
        if (have > 0) onBytes(-have);   // 服务器不支持接着下：从头来
        have = 0;
      } else {
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      final sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      try {
        await for (final chunk in resp.stream.timeout(const Duration(seconds: 30))) {
          have += chunk.length;
          if (have > f.size) throw _Fail(MoUpdateDownloadFail.invalid, uri.host);
          sink.add(chunk);
          onBytes(chunk.length);
          if (cancelled?.call() ?? false) throw _Cancelled();
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (have != f.size) throw HttpException('只下了 $have / ${f.size} 字节', uri: uri);
    } finally {
      client.close();
    }
  }

  void _writePlan(MoUpdateManifest m, String stage, List<MoUpdateFile> files, String curVersion, int curBuild) {
    final b = StringBuffer()
      ..writeln('moduo-update-plan\t1')
      ..writeln('from\t${_clean(curVersion)}\t$curBuild')
      ..writeln('to\t${_clean(m.version)}\t${m.build}');
    for (final f in files) {
      b.writeln('file\t${f.size}\t${f.sha256.toLowerCase()}\t${f.path}');
    }
    final tmp = File(p.join(stage, 'plan.txt.tmp'));
    tmp.writeAsStringSync(b.toString(), flush: true);
    tmp.renameSync(p.join(stage, 'plan.txt'));
  }

  static String _clean(String v) => v.replaceAll(RegExp(r'[\t\r\n]'), ' ');

  static void _delete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  static String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
}
