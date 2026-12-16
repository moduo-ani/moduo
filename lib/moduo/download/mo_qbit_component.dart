import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_zip.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/download/components/mo_component_manifest.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _j(String a, String b) => '$a${Platform.pathSeparator}$b';

/// 下载器的文案（「版本」一组照反吸血的写法，只换叫法；「qBittorrent」只在关于摩多里出现）。
abstract final class MoQbitUpdateText {
  static String versionTitle(String v) => '下载器 $v';
  static const versionNote = '和摩多本体的更新分开。更新时下载器会停一小会儿';
  static String updated(String v) => '下载器已更新到 $v';
  static const navUpdate = '有更新';
  static const importBody = '选摩多发布的下载器压缩包（.zip）。';
  static const importSame = '和现在用的版本一样';
  static const importNotQbit = '这不是下载器的压缩包';
}

/// 下载器（qbittorrent-nox）新版本放哪（可执行的组件不放「文档」里，和反吸血一样）：
/// ```
/// [bin] = %LOCALAPPDATA%\moduo\Moduo[-配置名]\components\qbittorrent\
///   installed.json        装的是哪个版本（[MoQbitInstalled]，目录相对 bin）
///   app\qbt-<版本>\       qbittorrent-nox.exe、Qt、plugins、licenses、blank-ui
///   downloads\            下载中的压缩包（.part，取消、失败后留着续传）
/// ```
/// 随摩多带的那一份在 exe 旁边的 `qbittorrent-nox\`，不动。
class MoQbitComponentPaths {
  const MoQbitComponentPaths(this.bin);
  final String bin;

  String get installed => _j(bin, 'installed.json');
  String get appDir => _j(bin, 'app');
  String get downloads => _j(bin, 'downloads');
  String dirOf(String version) => _j(appDir, 'qbt-$version');
}

/// installed.json：装在组件目录里的那个版本。
class MoQbitInstalled {
  const MoQbitInstalled({required this.version, required this.dir, this.sha256 = '', this.verified = true, this.checked = false});

  final String version;

  /// 相对 [MoQbitComponentPaths.bin]：qbittorrent-nox.exe 所在的目录。
  final String dir;

  /// 压缩包的 sha256。
  final String sha256;

  /// 是摩多验证过的版本（清单里有、校验值对得上）。
  final bool verified;

  /// 起来过、自检过了。没过的版本启动失败时自动换回随摩多带的那一份。
  final bool checked;

  MoQbitInstalled copyWith({bool? checked}) =>
      MoQbitInstalled(version: version, dir: dir, sha256: sha256, verified: verified, checked: checked ?? this.checked);

  String folder(MoQbitComponentPaths p) => _j(p.bin, dir);
  String exe(MoQbitComponentPaths p) => _j(folder(p), MoLocalApps.noxExe);

  factory MoQbitInstalled.fromJson(Map<String, Object?> j) => MoQbitInstalled(
        version: '${j['version']}',
        dir: '${j['dir']}',
        sha256: '${j['sha256'] ?? ''}',
        verified: j['verified'] != false,
        checked: j['checked'] == true,
      );

  Map<String, Object?> toJson() => {'version': version, 'dir': dir, 'sha256': sha256, 'verified': verified, 'checked': checked};

  static Future<MoQbitInstalled?> read(MoQbitComponentPaths p) async {
    try {
      final f = File(p.installed);
      if (!await f.exists()) return null;
      final r = MoQbitInstalled.fromJson((jsonDecode(await f.readAsString()) as Map).cast<String, Object?>());
      if (!await File(r.exe(p)).exists()) return null;
      return r;
    } catch (e) {
      debugPrint('[MoQbitComponent] 读 installed.json 失败: $e');
      return null;
    }
  }

  Future<void> write(MoQbitComponentPaths p) async {
    await Directory(p.bin).create(recursive: true);
    final tmp = File('${p.installed}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()));
    await tmp.rename(p.installed);
  }
}

/// 下载器的压缩包里有什么：`qbittorrent-nox.exe` 在哪一层，旁边的 `moduo-component.json` 写的版本。
///
/// 包的格式（摩多自己发布）：zip 里一个目录（或者根上）放编好的 qbittorrent-nox 那些文件，旁边一个
/// `moduo-component.json`：`{"name": "qbittorrent-nox", "version": "5.3.1"}`。从清单下载的包以清单写的版本为准。
class MoQbitPackage {
  const MoQbitPackage({required this.path, required this.sha256, required this.prefix, this.version});
  final String path;
  final String sha256;

  /// qbittorrent-nox.exe 所在的目录（包里的路径，带「/」结尾；在根上时是空串）。
  final String prefix;

  /// moduo-component.json 里写的版本；没有这个文件时 null。
  final String? version;
}

const _metaName = 'moduo-component.json';

/// 看一个文件是不是下载器的压缩包；不是 zip、里面没有 qbittorrent-nox.exe 时 null。
Future<MoQbitPackage?> moInspectQbitPackage(String path) async {
  MoZipReader z;
  try {
    z = await MoZipReader.open(path);
  } catch (_) {
    return null;
  }
  try {
    final exes = [
      for (final e in z.entries)
        if (e.name.toLowerCase() == MoLocalApps.noxExe || e.name.toLowerCase().endsWith('/${MoLocalApps.noxExe}')) e
    ]..sort((a, b) => a.name.length.compareTo(b.name.length));
    if (exes.isEmpty) return null;
    final prefix = exes.first.name.substring(0, exes.first.name.length - MoLocalApps.noxExe.length);
    String? version;
    final meta = await z.readName('$prefix$_metaName');
    if (meta != null) {
      try {
        final j = (jsonDecode(utf8.decode(meta)) as Map).cast<String, Object?>();
        if (j['name'] == 'qbittorrent-nox' && j['version'] is String && (j['version'] as String).trim().isNotEmpty) {
          version = (j['version'] as String).trim();
        }
      } catch (_) {}
    }
    return MoQbitPackage(path: path, sha256: await moSha256File(path), prefix: prefix, version: version);
  } catch (e) {
    debugPrint('[MoQbitComponent] 看压缩包失败: $e');
    return null;
  } finally {
    await z.close();
  }
}

/// 「从本地文件导入」选了什么。
enum MoQbitImportKind { verified, unverified, older, same, notQbit }

class MoQbitImportCheck {
  const MoQbitImportCheck({required this.kind, this.version = '', this.package});
  final MoQbitImportKind kind;
  final String version;
  final MoQbitPackage? package;

  bool get usable => kind == MoQbitImportKind.verified || kind == MoQbitImportKind.unverified;
}

/// 下载器的单独更新。和反吸血的更新是同一套（[MoComponentUpdates]、[MoComponentDownloader]、
/// [MoComponentExtractor]），换版本这一步不同：
///
/// - 新版本装到组件目录（[MoQbitComponentPaths]），按版本分；启动时用随摩多带的和装好的里较新的那一份，
///   永远不用比随摩多带的更旧的（[activeInstall]）。空白网页目录、许可证跟着走（包里没有就从随摩多带的拷）。
/// - 换版本：下载 → 校验 → 让下载器正常退出（`app/shutdown`）→ 换上 → 启动 → 自检（能登录、任务数量和更新前
///   一样、摩多记的设置送得过去）→ 不过就换回原来的版本并启动。
/// - 下载器没在运行时只换上、不启动；它下次启动失败就自动换回随摩多带的那一份（[MoManagedQbit.ensureRunning]）。
/// - 只提示清单里验证过的版本（没有「也提示未验证版本」）。
class MoQbitComponent extends ChangeNotifier with MoComponentUpdates {
  MoQbitComponent({
    MoManagedQbit? managed,
    MoComponentManifestSource? manifest,
    Future<String> Function()? binDir,
    HttpClient Function()? downloadClient,
    bool Function()? testProfile,
    DateTime Function()? now,
    this.bundledVersion = moBundledQbitVersion,
    this.selfCheckTimeout = const Duration(seconds: 30),
  })  : _managed = managed,
        _manifest = manifest,
        _binDir = binDir,
        _downloadClient = downloadClient,
        _testProfile = testProfile ?? (() => !MoProfile.isDefault),
        _now = now ?? DateTime.now;

  static MoQbitComponent? _instance;
  static MoQbitComponent get instance => _instance ??= MoQbitComponent();
  @visibleForTesting
  static set debugInstance(MoQbitComponent? v) => _instance = v;

  final MoManagedQbit? _managed;
  final MoComponentManifestSource? _manifest;
  final Future<String> Function()? _binDir;
  final HttpClient Function()? _downloadClient;
  final bool Function() _testProfile;
  final DateTime Function() _now;

  /// 随摩多带的版本。
  final String bundledVersion;

  /// 自检时等任务数量对上的上限（下载器启动后要读一会儿续传数据）。
  final Duration selfCheckTimeout;

  MoManagedQbit get managed => _managed ?? MoManagedQbit.instance;
  bool get isTestProfile => _testProfile();
  MoComponentManifestSource get manifestSource => _manifest ?? moDefaultManifestSource(testProfile: isTestProfile);

  static const autoCheckKey = 'moduo_qbit_auto_check';
  static const lastCheckKey = 'moduo_qbit_last_check';

  @override
  String get autoCheckPrefKey => autoCheckKey;
  @override
  String get lastCheckPrefKey => lastCheckKey;
  @override
  bool get canCheckUpdates => true;
  @override
  DateTime updateClock() => _now();

  bool loaded = false;
  MoQbitComponentPaths? _paths;
  MoQbitInstalled? installed;

  /// 清单里比现在用的新的那一版（「有新版本 5.3.1」）。
  MoComponentArtifact? latest;
  MoComponentCancel? _cancel;
  Future<void>? _busy;

  /// 设置中栏「下载器」那一行行尾的灰字：知道有新版本以后写「有更新」。
  String? get navTrailing => updatePhase == MoComponentUpdatePhase.available ? MoQbitUpdateText.navUpdate : null;

  /// 装好的版本比随摩多带的新、文件也在：用它。
  bool get _installedActive {
    final i = installed;
    final p = _paths;
    return i != null && p != null && moCompareVersions(i.version, bundledVersion) > 0 && File(i.exe(p)).existsSync();
  }

  /// 现在用的版本（「下载器 5.3.0」）。
  String get activeVersion => _installedActive ? installed!.version : bundledVersion;

  /// 现在用的是装在组件目录里、还没自检过的版本。
  bool get activeUnchecked => _installedActive && !installed!.checked;

  /// 启动用哪一份：随摩多带的和装好的里较新的那一份。
  MoQbitInstall? activeInstall(MoLocalApps apps) =>
      _installedActive ? MoQbitInstall(exe: installed!.exe(_paths!)) : apps.bundledQbittorrent();

  Future<MoQbitComponentPaths> paths() async {
    if (_paths != null) return _paths!;
    return _paths = MoQbitComponentPaths(_binDir != null ? await _binDir() : _defaultBin());
  }

  static String _defaultBin() {
    final local = Platform.environment['LOCALAPPDATA'];
    final base = local == null || local.isEmpty ? Directory.systemTemp.path : local;
    return [base, 'moduo', MoProfile.suffixed('Moduo'), 'components', 'qbittorrent'].join(Platform.pathSeparator);
  }

  /// 摩多启动时（启动下载器之前）：读设置和 installed.json。装好的版本不比随摩多带的新（摩多本体升级带了更新的）
  /// 就删掉。
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    readUpdatePrefs(prefs);
    // 界面测试里外框照常调到这里：没注入目录时不碰真的 %LOCALAPPDATA%。
    if (_binDir == null && Platform.environment['FLUTTER_TEST'] == 'true') {
      loaded = true;
      notifyListeners();
      return;
    }
    final p = await paths();
    installed = await MoQbitInstalled.read(p);
    final i = installed;
    if (i != null && moCompareVersions(i.version, bundledVersion) <= 0) {
      installed = null;
      try {
        await File(p.installed).delete();
      } catch (_) {}
      await _removeUnused(null);
    }
    loaded = true;
    notifyListeners();
    scheduleAutoCheck();
    unawaited(_liveHook());
  }

  // ------------------------------------------------------------------
  // 检查和更新
  // ------------------------------------------------------------------

  @override
  Future<void> checkUpdate() => runUpdateCheck(() async {
        final q = (await manifestSource.fetch()).qbit;
        final newer = q != null && q.downloadable && moCompareVersions(q.version, activeVersion) > 0;
        latest = newer ? q : null;
        return newer;
      });

  MoComponentDownloader _downloader(MoQbitComponentPaths p) => MoComponentDownloader(
        downloadsDir: p.downloads,
        httpClient: _downloadClient ?? (() => MoNet.instance.httpClient(connectionTimeout: const Duration(seconds: 20))),
        allowFileUrls: isTestProfile,
      );

  void cancelDownload() => _cancel?.cancel();

  /// 「更新」：下载、校验、换上（[_swap]）。
  Future<void> update() async {
    final a = latest;
    if (a == null) return;
    // 先放好取消开关：点了「更新」马上点「取消」也算。
    final cancel = _cancel = MoComponentCancel();
    updateFailedVersion = '';
    updatePhase = MoComponentUpdatePhase.downloading;
    String? file;
    try {
      final p = await paths();
      file = await fetchWithProgress(_downloader(p), a, cancel);
      progress = null;
      updatePhase = MoComponentUpdatePhase.installing;
      notifyListeners();
      final pkg = await moInspectQbitPackage(file);
      if (pkg == null || (pkg.version != null && pkg.version != a.version)) {
        markUpdateFailed(a.version);
        return;
      }
      final rec = await _install(p, pkg, version: a.version, verified: true);
      await _run(() => _swap(p, rec));
    } on MoComponentDownloadException catch (e) {
      debugPrint('[MoQbitComponent] 下载没有成: $e');
      progress = null;
      if (e.kind == MoComponentFailKind.cancelled) {
        updatePhase = MoComponentUpdatePhase.available;
        notifyListeners();
      } else {
        markUpdateFailed(a.version);
      }
    } catch (e) {
      debugPrint('[MoQbitComponent] 更新失败: $e');
      markUpdateFailed(a.version);
    } finally {
      _cancel = null;
      if (file != null) {
        try {
          await File(file).delete();
        } catch (_) {}
      }
    }
  }

  /// 看用户选的文件（下载器的压缩包）。
  Future<MoQbitImportCheck> checkImport(List<String> files) async {
    final m = await manifestSource.fetch();
    for (final f in files) {
      final pkg = await moInspectQbitPackage(f);
      final v = pkg?.version;
      if (pkg == null || v == null) continue;
      final c = moCompareVersions(v, activeVersion);
      if (c < 0) return MoQbitImportCheck(kind: MoQbitImportKind.older, version: v, package: pkg);
      if (c == 0) return MoQbitImportCheck(kind: MoQbitImportKind.same, version: v, package: pkg);
      final q = m.qbit;
      final verified = q != null && q.version == v && q.sha256.isNotEmpty && q.sha256 == pkg.sha256;
      return MoQbitImportCheck(kind: verified ? MoQbitImportKind.verified : MoQbitImportKind.unverified, version: v, package: pkg);
    }
    return const MoQbitImportCheck(kind: MoQbitImportKind.notQbit);
  }

  /// 「导入并更新」：和更新一样换上、自检，不过就换回。
  Future<void> applyImport(MoQbitImportCheck c) async {
    final pkg = c.package;
    if (!c.usable || pkg == null) return;
    final p = await paths();
    updateFailedVersion = '';
    updatePhase = MoComponentUpdatePhase.installing;
    notifyListeners();
    try {
      final rec = await _install(p, pkg, version: c.version, verified: c.kind == MoQbitImportKind.verified);
      await _run(() => _swap(p, rec));
    } catch (e) {
      debugPrint('[MoQbitComponent] 导入失败: $e');
      markUpdateFailed(c.version);
    }
  }

  /// 把压缩包解到 app\qbt-<版本>\；包里没有空白网页、许可证时从随摩多带的那一份拷过去。还没写进 installed.json。
  Future<MoQbitInstalled> _install(MoQbitComponentPaths p, MoQbitPackage pkg, {required String version, required bool verified}) async {
    final dest = p.dirOf(version);
    await MoComponentExtractor.extract(pkg.path, pkg.prefix, dest);
    final bundled = managed.apps.bundledDir;
    for (final sub in ['blank-ui', 'licenses']) {
      if (!await Directory(_j(dest, sub)).exists()) await moCopyDir(_j(bundled, sub), _j(dest, sub));
    }
    return MoQbitInstalled(version: version, dir: dest.substring(p.bin.length + 1), sha256: pkg.sha256, verified: verified);
  }

  /// 一次只换一次。
  Future<void> _run(Future<void> Function() job) {
    final prev = _busy ?? Future<void>.value();
    final next = prev.catchError((_) {}).then((_) => job());
    _busy = next;
    return next.whenComplete(() {
      if (identical(_busy, next)) _busy = null;
    });
  }

  /// 换版本：记下任务数量 → 让下载器正常退出 → 写 installed.json → 启动 → 自检。不过就换回原来的版本并启动。
  /// 下载器原来没在运行：只换上，不启动（下次启动失败时自动换回，见 [MoManagedQbit.ensureRunning]）。
  Future<void> _swap(MoQbitComponentPaths p, MoQbitInstalled next) async {
    final prev = installed;
    final prevVersion = activeVersion;
    updatePhase = MoComponentUpdatePhase.installing;
    notifyListeners();
    final wasRunning = await managed.processRunning();
    var ok = false;
    managed.setUpdating(true);
    try {
      int? before;
      if (wasRunning) {
        before = await _taskCount();
        if (before == null) throw StateError('连不上下载器，数不了任务');
        await managed.shutdownForExit();
        if (await managed.processRunning()) throw StateError('下载器没有退出');
      }
      installed = next;
      await next.write(p);
      await managed.install(refresh: true);
      if (!wasRunning) {
        ok = true;
      } else {
        ok = await _startAndCheck(before!);
        if (ok) {
          installed = next.copyWith(checked: true);
          await installed!.write(p);
        }
      }
    } catch (e) {
      debugPrint('[MoQbitComponent] 换版本失败: $e');
      ok = false;
    }
    if (ok) {
      await _removeUnused(installed);
      latest = null;
      progress = null;
      updatePhase = MoComponentUpdatePhase.idle;
      justUpdatedTo = installed!.version;
      managed.setUpdating(false);
      notifyListeners();
      return;
    }
    // 换回原来的版本。
    if (wasRunning && await managed.processRunning()) await managed.shutdownForExit();
    installed = prev;
    try {
      if (prev == null) {
        final f = File(p.installed);
        if (await f.exists()) await f.delete();
      } else {
        await prev.write(p);
      }
    } catch (e) {
      debugPrint('[MoQbitComponent] 换回 installed.json 失败: $e');
    }
    await managed.install(refresh: true);
    // 没装成的那个版本的目录也删掉。
    await _removeUnused(prev);
    managed.setUpdating(false);
    markUpdateFailed(next.version);
    debugPrint('[MoQbitComponent] 更新到 ${next.version} 没有成功，换回 $prevVersion');
    if (wasRunning) await managed.ensureRunning();
  }

  /// 下载器里现在有几个任务；连不上时 null。
  Future<int?> _taskCount() async {
    final c = await managed.connectedClient();
    if (c == null) return null;
    try {
      return (await c.torrents()).length;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// 启动新版本、自检：能登录、任务数量和更新前一样（启动后要读一会儿续传数据，等到 [selfCheckTimeout]）、
  /// 摩多记的设置送得过去。
  Future<bool> _startAndCheck(int before) async {
    if (await managed.ensureRunning() != MoQbitStartResult.ready) return false;
    final c = await managed.connectedClient();
    if (c == null) return false;
    try {
      final end = _now().add(selfCheckTimeout);
      while (true) {
        final n = (await c.torrents()).length;
        if (n == before) break;
        if (_now().isAfter(end)) {
          debugPrint('[MoQbitComponent] 自检没过：任务 $n 个，更新前 $before 个');
          return false;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!await managed.qbitPrefs.pushAll(c)) return false;
      return true;
    } catch (e) {
      debugPrint('[MoQbitComponent] 自检没过: $e');
      return false;
    } finally {
      c.close();
    }
  }

  /// 删掉 app\ 下除了 [keep] 以外的版本目录。
  Future<void> _removeUnused(MoQbitInstalled? keep) async {
    final p = await paths();
    final d = Directory(p.appDir);
    if (!await d.exists()) return;
    final keepDir = keep == null ? null : keep.folder(p).toLowerCase();
    await for (final e in d.list()) {
      if (e.path.toLowerCase() == keepDir) continue;
      try {
        await e.delete(recursive: true);
      } catch (err) {
        debugPrint('[MoQbitComponent] 删旧版本失败: $err');
      }
    }
  }

  /// 下载器启动失败，而用的是没自检过的版本：换回随摩多带的那一份（[MoManagedQbit.ensureRunning] 调）。
  Future<void> dropUnchecked() async {
    final i = installed;
    if (i == null) return;
    debugPrint('[MoQbitComponent] ${i.version} 启动失败，换回随摩多带的 $bundledVersion');
    final p = await paths();
    installed = null;
    try {
      await File(p.installed).delete();
    } catch (_) {}
    await _removeUnused(null);
    markUpdateFailed(i.version);
  }

  /// 没自检过的版本正常启动了：记下（以后启动失败不再自动换回）。
  Future<void> markChecked() async {
    final i = installed;
    if (i == null || i.checked) return;
    installed = i.copyWith(checked: true);
    await installed!.write(await paths());
  }

  /// 测试配置的实机测试用（不点界面）：环境变量 `MODUO_QBIT_LIVE` = `update`（下载器起来后检查更新并更新）
  /// 或 `import:<文件>`（起来后导入并更新）。结果写到组件目录的 `live-done.txt`。正式配置不看。
  Future<void> _liveHook() async {
    if (!isTestProfile) return;
    final v = Platform.environment['MODUO_QBIT_LIVE'] ?? '';
    if (v.isEmpty) return;
    final end = _now().add(const Duration(minutes: 2));
    while (managed.lastStartResult != MoQbitStartResult.ready && _now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    // 先加一个停着的本地种子（`MODUO_QBIT_LIVE_ADD`），自检数任务时不是 0 个。测试配置下 BT 只绑本机。
    final add = Platform.environment['MODUO_QBIT_LIVE_ADD'] ?? '';
    if (add.isNotEmpty && await _taskCount() == 0) {
      final c = await managed.connectedClient();
      try {
        await c?.add(torrent: (name: 'live.torrent', bytes: await File(add).readAsBytes()), stopped: true, savePath: File(add).parent.path);
      } catch (e) {
        debugPrint('[MoQbitComponent] 实机测试：加种子失败: $e');
      } finally {
        c?.close();
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (v == 'update') {
      await checkUpdate();
      await update();
    } else if (v.startsWith('import:')) {
      await applyImport(await checkImport([v.substring('import:'.length)]));
    }
    final p = await paths();
    await File(_j(p.bin, 'live-done.txt')).writeAsString('updatePhase=${updatePhase.name} active=$activeVersion '
        'failed=$updateFailedVersion start=${managed.lastStartResult?.name} tasks=${await _taskCount()} exe=${managed.startedPid}');
  }
}
