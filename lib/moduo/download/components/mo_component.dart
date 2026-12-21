import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_zip.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 单独更新的组件（反吸血和下载器）共用的东西：清单里的一项、版本比较、下载（续传、校验）、解压、
/// 「版本」一组的状态。反吸血先有这一套，下载器的单独更新把共用的部分提到这里。

String _j(String a, String b) => '$a${Platform.pathSeparator}$b';

/// 版本清单里的一项：版本、下载地址（主、备）、sha256、大小、一句「更新了什么」、发布页。
class MoComponentArtifact {
  const MoComponentArtifact({
    required this.version,
    required this.urls,
    required this.sha256,
    required this.size,
    this.notes,
    this.releasePage,
  });

  final String version;

  /// 按顺序试：第一个连不上换下一个。随摩多带的那一份没有地址（不用下载）。
  final List<Uri> urls;
  final String sha256;
  final int size;

  /// 「有新版本 5.3.1：……」冒号后面那一句。清单里没写时 null（界面只留「更新说明」）。
  final String? notes;

  /// 「更新说明」打开的发布页。
  final Uri? releasePage;

  /// 有地址、能下载。
  bool get downloadable => urls.isNotEmpty && sha256.isNotEmpty && size > 0;

  String get fileName => Uri.decodeComponent(urls.first.pathSegments.last);

  /// 确认框里「从哪里下」：只写主机名。
  String get host => urls.isEmpty ? '' : urls.first.host;

  static String? notesOf(Map<String, Object?> j) {
    final n = (j['notes'] as String?)?.trim();
    return n == null || n.isEmpty ? null : n;
  }

  factory MoComponentArtifact.fromJson(Map<String, Object?> j) => MoComponentArtifact(
        version: '${j['version']}',
        urls: [for (final u in (j['urls'] as List? ?? const [])) Uri.parse('$u')],
        sha256: '${j['sha256'] ?? ''}'.toLowerCase(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        notes: notesOf(j),
        releasePage: j['release_page'] is String ? Uri.tryParse(j['release_page'] as String) : null,
      );

  Map<String, Object?> toJson() => {
        'version': version,
        'urls': [for (final u in urls) '$u'],
        'sha256': sha256,
        'size': size,
        if (notes != null) 'notes': notes,
        if (releasePage != null) 'release_page': '$releasePage',
      };
}

/// 比较两个版本号（「9.5.10」>「9.5.9」）。数字段逐个比，非数字的部分按字符串比。
int moCompareVersions(String a, String b) {
  List<String> parts(String s) => s.trim().replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+\-_]'));
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final p = i < x.length ? x[i] : '0';
    final q = i < y.length ? y[i] : '0';
    final pi = int.tryParse(p), qi = int.tryParse(q);
    final c = (pi != null && qi != null) ? pi.compareTo(qi) : p.compareTo(q);
    if (c != 0) return c;
  }
  return 0;
}

/// sha256（放到另一个 isolate 里算，几十 MB 的包不卡界面）。
Future<String> moSha256File(String path) => Isolate.run(() async {
      final d = await crypto.sha256.bind(File(path).openRead()).first;
      return '$d';
    });

// ----------------------------------------------------------------------
// 下载
// ----------------------------------------------------------------------

enum MoComponentFailKind { network, http, verify, cancelled, disk }

class MoComponentDownloadException implements Exception {
  const MoComponentDownloadException(this.kind, {this.host = '', this.detail = ''});
  final MoComponentFailKind kind;

  /// 连不上的那个主机（「下载失败：连不上 github.com」）。
  final String host;
  final String detail;
  @override
  String toString() => 'MoComponentDownloadException($kind, $host, $detail)';
}

/// 下载进度：第几项、共几项、这一项下了多少、速度。
class MoComponentProgress {
  const MoComponentProgress({required this.index, required this.count, required this.received, required this.total, this.speed = 0});
  final int index;
  final int count;
  final int received;
  final int total;

  /// 字节 / 秒。
  final double speed;
}

/// 一次下载的取消开关。
class MoComponentCancel {
  bool cancelled = false;
  HttpClientRequest? _req;
  void cancel() {
    cancelled = true;
    try {
      _req?.abort();
    } catch (_) {}
  }
}

/// 下载清单里的东西到 [downloadsDir]：走摩多的网络设置（[httpClient]），续传（`.part` 留着），完了核对
/// sha256（不对就删）。`file:` 地址只给测试用（假清单）。
class MoComponentDownloader {
  MoComponentDownloader({
    required this.downloadsDir,
    required this.httpClient,
    this.allowFileUrls = false,
    this.stallTimeout = const Duration(seconds: 30),
  });

  final String downloadsDir;

  /// 等响应头、两块数据之间最多等多久。
  final Duration stallTimeout;
  final HttpClient Function() httpClient;
  final bool allowFileUrls;

  String target(MoComponentArtifact a) => _j(downloadsDir, a.fileName);

  /// 下好、核对过的压缩包路径。
  Future<String> fetch(
    MoComponentArtifact a, {
    required MoComponentCancel cancel,
    void Function(int received, int total, double speed)? onProgress,
  }) async {
    if (a.urls.isEmpty) throw const MoComponentDownloadException(MoComponentFailKind.network, detail: 'no url');
    await Directory(downloadsDir).create(recursive: true);
    final done = File(target(a));
    if (await done.exists() && await done.length() == a.size) {
      if (await moSha256File(done.path) == a.sha256) return done.path;
      await done.delete();
    }
    final part = File('${done.path}.part');
    MoComponentDownloadException? last;
    for (final url in a.urls) {
      if (cancel.cancelled) throw const MoComponentDownloadException(MoComponentFailKind.cancelled);
      try {
        if (url.scheme == 'file') {
          if (!allowFileUrls) continue;
          await _copyFile(url, part, a.size, cancel, onProgress);
        } else {
          await _get(url, part, a.size, cancel, onProgress);
        }
        last = null;
        break;
      } on MoComponentDownloadException catch (e) {
        if (e.kind == MoComponentFailKind.cancelled || e.kind == MoComponentFailKind.disk) rethrow;
        last = e;
      }
    }
    if (last != null) throw last;
    if (!await part.exists()) throw MoComponentDownloadException(MoComponentFailKind.network, host: a.host);
    await part.rename(done.path);
    if (await moSha256File(done.path) != a.sha256) {
      await done.delete();
      throw const MoComponentDownloadException(MoComponentFailKind.verify);
    }
    return done.path;
  }

  Future<void> _get(Uri url, File part, int size, MoComponentCancel cancel, void Function(int, int, double)? onProgress) async {
    var have = await part.exists() ? await part.length() : 0;
    if (have > size) {
      await part.delete();
      have = 0;
    }
    if (have == size) return;
    final client = httpClient();
    IOSink? sink;
    try {
      final HttpClientResponse res;
      try {
        final req = await client.getUrl(url);
        cancel._req = req;
        req.followRedirects = true;
        req.maxRedirects = 8;
        req.headers.set(HttpHeaders.userAgentHeader, 'moduo');
        if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
        // 连上了却一直不回（被干扰的连接常这样）：30 秒算失败，换下一个地址。
        res = await req.close().timeout(stallTimeout);
      } catch (e) {
        if (cancel.cancelled) throw const MoComponentDownloadException(MoComponentFailKind.cancelled);
        throw MoComponentDownloadException(MoComponentFailKind.network, host: url.host, detail: '$e');
      }
      if (res.statusCode == 416 && have > 0) {
        // 服务器说范围不对：从头下。
        await res.drain<void>();
        await part.delete();
        return _get(url, part, size, cancel, onProgress);
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.drain<void>();
        throw MoComponentDownloadException(MoComponentFailKind.http, host: url.host, detail: '${res.statusCode}');
      }
      if (res.statusCode == 200) have = 0;
      try {
        sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      } catch (e) {
        throw MoComponentDownloadException(MoComponentFailKind.disk, detail: '$e');
      }
      var got = have;
      final speed = _Speed();
      try {
        await for (final chunk in res.timeout(stallTimeout)) {
          if (cancel.cancelled) break;
          sink.add(chunk);
          got += chunk.length;
          onProgress?.call(got, size, speed.add(chunk.length));
        }
      } catch (e) {
        if (!cancel.cancelled) throw MoComponentDownloadException(MoComponentFailKind.network, host: url.host, detail: '$e');
      }
      await sink.flush();
      if (cancel.cancelled) throw const MoComponentDownloadException(MoComponentFailKind.cancelled);
      if (got != size) throw MoComponentDownloadException(MoComponentFailKind.network, host: url.host, detail: 'short $got/$size');
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      cancel._req = null;
      client.close(force: true);
    }
  }

  Future<void> _copyFile(Uri url, File part, int size, MoComponentCancel cancel, void Function(int, int, double)? onProgress) async {
    final src = File(url.toFilePath());
    if (!await src.exists()) throw const MoComponentDownloadException(MoComponentFailKind.network, host: 'localhost', detail: 'missing');
    final sink = part.openWrite();
    var got = 0;
    final speed = _Speed();
    try {
      await for (final c in src.openRead()) {
        if (cancel.cancelled) throw const MoComponentDownloadException(MoComponentFailKind.cancelled);
        sink.add(c);
        got += c.length;
        onProgress?.call(got, size, speed.add(c.length));
      }
    } finally {
      await sink.close();
    }
  }
}

class _Speed {
  final _marks = <(DateTime, int)>[];
  var _total = 0;
  double add(int n) {
    final now = DateTime.now();
    _total += n;
    _marks.add((now, _total));
    while (_marks.length > 2 && now.difference(_marks.first.$1) > const Duration(seconds: 2)) {
      _marks.removeAt(0);
    }
    final dt = now.difference(_marks.first.$1).inMilliseconds;
    if (dt < 200) return 0;
    return (_total - _marks.first.$2) * 1000 / dt;
  }
}

// ----------------------------------------------------------------------
// 解压
// ----------------------------------------------------------------------

/// 把压缩包里 [prefix] 下面的内容解到一个目录：先解到 `<dest>.new`，成了再改名。安全软件不让写 .dll 时换 Windows
/// 自带的 tar：很多文件写不进去就整个再解一次；只有几个写不进去（杀毒软件正在查那几个）就只补那几个，隔几秒再试。
abstract final class MoComponentExtractor {
  /// 测试可以换掉：用哪个 tar（默认 System32 里的 bsdtar，Windows 10 1803 起自带、微软签名）。
  static String Function() tarExe = () => '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\tar.exe';

  static Future<void> extract(String zip, String prefix, String dest) async {
    final staging = Directory('$dest.new');
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    final z = await MoZipReader.open(zip);
    try {
      // 有的安全软件不让不认识的程序写 .dll（Java 运行时的 api-ms-win-*.dll 被拒过）。
      final denied = <MoZipEntry, FileSystemException>{};
      await z.extractTo(staging.path, prefix: prefix, denied: Platform.isWindows ? denied : null);
      if (denied.length > few) {
        _log(denied);
        await _drop(staging);
        await staging.create(recursive: true);
        await extractWithTar(zip, prefix, staging.path);
      } else if (denied.isNotEmpty) {
        await _fill(z, zip, prefix, staging.path, denied);
      }
    } catch (e) {
      await _drop(staging);
      rethrow;
    } finally {
      await z.close();
    }
    final d = Directory(dest);
    if (await d.exists()) await d.delete(recursive: true);
    await staging.rename(dest);
  }

  /// 写不进去的不超过这么多个时，只补这几个。
  static const int few = 10;

  /// 补那几个文件以前各等多久：先马上换 tar 试一次，再隔几秒。测试可以换掉 [wait]。
  static const List<Duration> retryAfter = [Duration.zero, Duration(seconds: 3), Duration(seconds: 8)];
  static Future<void> Function(Duration d) wait = Future<void>.delayed;

  static void _log(Map<MoZipEntry, FileSystemException> denied) {
    debugPrint('[MoComponent] 解压：${denied.length} 个文件写不进去');
    for (final e in denied.entries.take(few)) {
      debugPrint('[MoComponent] ${e.key.name}：系统错误 ${e.value.osError?.errorCode ?? '没给'} ${e.value.osError?.message ?? e.value.message}');
    }
  }

  static Future<void> _fill(MoZipReader z, String zip, String prefix, String dest, Map<MoZipEntry, FileSystemException> denied) async {
    var left = denied;
    for (final d in retryAfter) {
      _log(left);
      if (d > Duration.zero) {
        await wait(d);
        final again = <MoZipEntry, FileSystemException>{};
        await z.extractTo(dest, prefix: prefix, only: left.keys.toList(), denied: again);
        left = again;
      }
      if (left.isNotEmpty) left = await _tarFew(zip, prefix, dest, left);
      if (left.isEmpty) {
        debugPrint('[MoComponent] 写不进去的补上了');
        return;
      }
    }
    _log(left);
    throw left.values.first;
  }

  /// 用 tar 只解这几个，解出来大小对的挪到位。返回还是没有的。
  static Future<Map<MoZipEntry, FileSystemException>> _tarFew(
      String zip, String prefix, String dest, Map<MoZipEntry, FileSystemException> denied) async {
    final sep = Platform.pathSeparator;
    final tmp = Directory('$dest$sep.tar');
    await tmp.create(recursive: true);
    try {
      final r = await Process.run(tarExe(), ['-xf', zip, '-C', tmp.path, for (final e in denied.keys) e.name]);
      if (r.exitCode != 0) debugPrint('[MoComponent] tar ${r.exitCode}：${'${r.stderr}'.trim()}');
      final left = <MoZipEntry, FileSystemException>{};
      for (final MapEntry(key: e, value: x) in denied.entries) {
        final f = File('${tmp.path}$sep${e.name.replaceAll('/', sep)}');
        try {
          if (!await f.exists() || await f.length() != e.size) {
            left[e] = x;
            continue;
          }
          final to = File('$dest$sep${e.name.substring(prefix.length).replaceAll('/', sep)}');
          if (await to.exists()) await to.delete();
          await f.rename(to.path);
        } on FileSystemException catch (y) {
          left[e] = y;
        }
      }
      return left;
    } finally {
      await _drop(tmp);
    }
  }

  static Future<void> _drop(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  /// 用 Windows 自带的 tar 把 [prefix] 下面的内容解到 [dest]（先解到 dest 里的一个临时目录，再把 prefix 那一层挪上来）。
  static Future<void> extractWithTar(String zip, String prefix, String dest) async {
    final tmp = '$dest${Platform.pathSeparator}.tar';
    await Directory(tmp).create(recursive: true);
    final args = ['-xf', zip, '-C', tmp, if (prefix.isNotEmpty) prefix];
    final r = await Process.run(tarExe(), args);
    if (r.exitCode != 0) throw FileSystemException('tar ${r.exitCode}: ${r.stderr}', zip);
    final top = prefix.isEmpty ? tmp : '$tmp${Platform.pathSeparator}${prefix.replaceAll('/', Platform.pathSeparator)}';
    await for (final e in Directory(top).list()) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (name == '.tar') continue;
      await e.rename('$dest${Platform.pathSeparator}$name');
    }
    await Directory(tmp).delete(recursive: true);
  }

  /// 写不进文件（安全软件拦了写 .dll）。
  static bool blocked(Object e) =>
      e is FileSystemException && (moWriteDenied(e) || e.message.startsWith('tar '));
}

/// 一个目录（和下面所有文件）占多少字节。
Future<int> moDirSize(String path) async {
  final d = Directory(path);
  if (!await d.exists()) return 0;
  var n = 0;
  try {
    await for (final e in d.list(recursive: true, followLinks: false)) {
      if (e is File) {
        try {
          n += await e.length();
        } catch (_) {}
      }
    }
  } catch (_) {}
  return n;
}

/// 复制一个目录（更新前备份数据、给新版本补上空白网页和许可证用）。
Future<void> moCopyDir(String from, String to) async {
  final src = Directory(from);
  if (!await src.exists()) return;
  await Directory(to).create(recursive: true);
  await for (final e in src.list(recursive: true, followLinks: false)) {
    final rel = e.path.substring(from.length + 1);
    final target = _j(to, rel);
    if (e is Directory) {
      await Directory(target).create(recursive: true);
    } else if (e is File) {
      await File(target).parent.create(recursive: true);
      await e.copy(target);
    }
  }
}

// ----------------------------------------------------------------------
// 「版本」一组
// ----------------------------------------------------------------------

/// 「版本」一组的状态：已是最新、正在检查、有新版本、下载中、正在换成新版本、更新失败、检查失败。
enum MoComponentUpdatePhase { idle, checking, available, downloading, installing, failed, checkFailed }

/// 单独更新的组件的「版本」一组：检查更新、自动检查（每天一次，默认关）、下载进度、失败的版本、更新成了的提示。
/// 换版本本身各组件自己做（反吸血要备份数据，下载器要先让它正常退出）。
mixin MoComponentUpdates on ChangeNotifier {
  MoComponentUpdatePhase updatePhase = MoComponentUpdatePhase.idle;
  DateTime? lastCheck;
  bool autoCheck = false;
  String updateFailedVersion = '';
  String checkFailHost = '';

  /// 更新成了：提示条「反吸血已更新到 9.5.6」「下载器已更新到 5.3.1」用，读完清掉。
  String? justUpdatedTo;

  /// 下载进度（下载中、更新中）。
  MoComponentProgress? progress;

  Timer? _autoCheckTimer;

  /// 「自动检查更新」和上次检查时间存在哪两个键。
  String get autoCheckPrefKey;
  String get lastCheckPrefKey;

  /// 现在能不能检查（反吸血要先下载过）。
  bool get canCheckUpdates;

  DateTime updateClock();

  /// 「检查更新」：只提示清单里的版本（摩多验证过的）。
  Future<void> checkUpdate();

  void readUpdatePrefs(SharedPreferences prefs) {
    autoCheck = prefs.getBool(autoCheckPrefKey) ?? false;
    final lc = prefs.getInt(lastCheckPrefKey);
    lastCheck = lc == null ? null : DateTime.fromMillisecondsSinceEpoch(lc);
  }

  Future<void> setAutoCheck(bool v) async {
    autoCheck = v;
    await (await SharedPreferences.getInstance()).setBool(autoCheckPrefKey, v);
    scheduleAutoCheck();
    notifyListeners();
  }

  /// 开着「自动检查更新」时，距上次检查满一天就查一次。
  void scheduleAutoCheck() {
    _autoCheckTimer?.cancel();
    if (!autoCheck || !canCheckUpdates) return;
    final last = lastCheck;
    final due = last == null ? Duration.zero : last.add(const Duration(days: 1)).difference(updateClock());
    _autoCheckTimer = Timer(due.isNegative ? Duration.zero : due, () async {
      await checkUpdate();
      scheduleAutoCheck();
    });
  }

  void cancelAutoCheck() => _autoCheckTimer?.cancel();

  /// 检查的公共部分：转圈、记下检查时间、有更新的版本时「有新版本」、连不上时「检查失败」。[check] 返回有没有
  /// 更新的版本。
  Future<void> runUpdateCheck(Future<bool> Function() check) async {
    updatePhase = MoComponentUpdatePhase.checking;
    notifyListeners();
    try {
      final newer = await check();
      lastCheck = updateClock();
      await (await SharedPreferences.getInstance()).setInt(lastCheckPrefKey, lastCheck!.millisecondsSinceEpoch);
      updatePhase = newer ? MoComponentUpdatePhase.available : MoComponentUpdatePhase.idle;
    } catch (e) {
      debugPrint('[MoComponent] 检查更新失败: $e');
      checkFailHost = e is SocketException ? (e.address?.host ?? '') : '';
      updatePhase = MoComponentUpdatePhase.checkFailed;
    }
    notifyListeners();
  }

  /// 下载一项，进度写到 [progress]（第 [index] 项、共 [count] 项）。
  Future<String> fetchWithProgress(MoComponentDownloader d, MoComponentArtifact a, MoComponentCancel cancel,
      {int index = 1, int count = 1}) async {
    progress = MoComponentProgress(index: index, count: count, received: 0, total: a.size);
    notifyListeners();
    return d.fetch(a, cancel: cancel, onProgress: (got, total, speed) {
      progress = MoComponentProgress(index: index, count: count, received: got, total: total, speed: speed);
      notifyListeners();
    });
  }

  /// 「更新到 [version] 没有成功，已换回……」。
  void markUpdateFailed(String version) {
    progress = null;
    updateFailedVersion = version;
    updatePhase = MoComponentUpdatePhase.failed;
    notifyListeners();
  }
}
