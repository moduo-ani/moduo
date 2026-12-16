import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_text.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_install.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_manifest.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_process.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_zip.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'mo_anti_leech_text.dart';

/// 反吸血最上面那一行的状态（12.18「反吸血页」的表）。
enum MoAlPhase {
  /// 关着（下没下载过看 [MoAntiLeech.installed]）。
  off,
  downloading,

  /// 正在校验和解压。
  verifying,
  starting,
  downloadFailed,
  verifyFailed,
  startFailed,
  running,

  /// 改了设置，正在停 → 写配置 → 起。
  applying,
  stopping,

  /// 换版本的时候。
  updating,

  /// 开着，下载器没在运行：「下载器启动后开始工作」。
  waitingDownloader,

  /// 测试配置下不自动启动（要显式打开）。
  blockedInTest,
}

/// 「版本」一组的状态（和下载器共用，见 [MoComponentUpdatePhase]）。
typedef MoAlUpdatePhase = MoComponentUpdatePhase;

/// 启动失败的原因（界面换成一句话）。
enum MoAlStartError { files, exited, timeout, port, locked, downloader }

/// 「从本地文件导入」选了什么（12.18 导入对话框的表；多选时把几个包合起来看）。
enum MoAlImportKind { verified, unverified, older, notPbh, missingJre, missingPbh }

class MoAlImportCheck {
  const MoAlImportCheck({required this.kind, this.version = '', this.pbh, this.jre, this.pbhVerified = false, this.jreVerified = false});
  final MoAlImportKind kind;

  /// 选的 PeerBanHelper 版本（只选了 Java 运行时时是运行时的版本）。
  final String version;
  final MoPbhPackage? pbh;
  final MoPbhPackage? jre;
  final bool pbhVerified;
  final bool jreVerified;

  bool get usable => kind == MoAlImportKind.verified || kind == MoAlImportKind.unverified;
}

/// 反吸血（PeerBanHelper）：可选组件的下载和安装、藏起来运行、设置、更新。
///
/// - 只用 PeerBanHelper；默认关；第一次开启时确认后下载清单里的两样东西（[MoPbhManifestSource]）。
/// - java.exe 普通模式启动（看不见的控制台），只绑 127.0.0.1、随机端口和令牌；单实例锁；放进 Job 对象
///   （摩多崩了它跟着退）；退出发 Ctrl+C，10 秒没退再强杀。
/// - 连下载器只用 API Key；摩多自己照旧用账号密码。
/// - 设置改动：停 → 改配置 → 起，1 秒内没再改才做。
/// - 两个上游缺陷：启动完成后、单个解封后补封 [moPbhSentinel]；列表和计数里不显示它。
class MoAntiLeech extends ChangeNotifier with MoComponentUpdates {
  MoAntiLeech({
    MoManagedQbit? managed,
    MoSecretStore? secrets,
    MoPbhHost? host,
    MoPbhManifestSource? manifest,
    Future<Directory> Function()? dataDir,
    Future<String> Function()? binDir,
    HttpClient Function()? downloadClient,
    MoPbhApi Function(int port, String token)? apiFactory,
    bool Function()? testProfile,
    bool Function()? autoStartAllowedInTest,
    MoProxyRoute? Function()? proxyRoute,
    this.debounce = const Duration(seconds: 1),
    this.bootTimeout = const Duration(seconds: 90),
    this.exitTimeout = const Duration(seconds: 10),
    this.pollInterval = const Duration(seconds: 5),
    this.healthTimeout = const Duration(seconds: 20),
    DateTime Function()? now,
  })  : _managed = managed,
        _secrets = secrets,
        _host = host,
        _manifest = manifest,
        _dataDir = dataDir ?? StorageService.getAppStorageDirectory,
        _dataDirInjected = dataDir != null,
        _binDir = binDir,
        _downloadClient = downloadClient,
        _apiFactory = apiFactory,
        _testProfile = testProfile ?? (() => !MoProfile.isDefault),
        _autoStartAllowedInTest = autoStartAllowedInTest ?? (() => Platform.environment['MODUO_PBH_AUTOSTART'] == '1'),
        _proxyRoute = proxyRoute,
        _now = now ?? DateTime.now;

  static MoAntiLeech? _instance;
  static MoAntiLeech get instance => _instance ??= MoAntiLeech();
  @visibleForTesting
  static set debugInstance(MoAntiLeech? v) => _instance = v;

  final MoManagedQbit? _managed;
  final MoSecretStore? _secrets;
  MoPbhHost? _host;
  final MoPbhManifestSource? _manifest;
  final Future<Directory> Function() _dataDir;
  final bool _dataDirInjected;
  final Future<String> Function()? _binDir;
  final HttpClient Function()? _downloadClient;
  final MoPbhApi Function(int, String)? _apiFactory;
  final bool Function() _testProfile;
  final bool Function() _autoStartAllowedInTest;
  final MoProxyRoute? Function()? _proxyRoute;
  final DateTime Function() _now;
  final Duration debounce;
  final Duration bootTimeout;
  final Duration exitTimeout;
  final Duration pollInterval;
  final Duration healthTimeout;

  MoManagedQbit get managed => _managed ?? MoManagedQbit.instance;
  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;
  MoPbhHost get host => _host ??= MoWinPbhHost();

  bool get isTestProfile => _testProfile();

  MoPbhManifestSource get manifestSource => _manifest ?? moDefaultManifestSource(testProfile: isTestProfile);

  static const enabledKey = 'moduo_al_enabled';
  static const settingsKey = 'moduo_al_settings';
  static const autoCheckKey = 'moduo_al_auto_check';
  static const lastCheckKey = 'moduo_al_last_check';
  static const dismissedAlertsKey = 'moduo_al_dismissed_alerts';
  static const apiKeySecret = 'peerbanhelper.qbit.api_key';
  static const btnSecret = 'peerbanhelper.btn.app_secret';

  /// 摩多补封过几次哨兵（每次都在它的封禁历史里记一条，「累计封过」要减掉）。删除组件时清零。
  static const sentinelBansKey = 'moduo_al_sentinel_bans';

  Future<void> _banSentinel(MoPbhApi api) async {
    await api.ban(const [moPbhSentinel]);
    final prefs = await _prefs;
    await prefs.setInt(sentinelBansKey, (prefs.getInt(sentinelBansKey) ?? 0) + 1);
  }

  // ------------------------------------------------------------------
  // 状态
  // ------------------------------------------------------------------

  bool loaded = false;
  bool enabled = false;
  MoPbhSettings settings = const MoPbhSettings();
  MoPbhInstalled? installed;
  MoPbhPaths? _paths;
  MoAlPhase phase = MoAlPhase.off;

  /// 下载失败时连不上的主机；启动失败的原因。
  String failHost = '';
  MoAlStartError? startError;

  /// 「校验不过」其实是解压时写不进文件（安全软件拦了写 .dll，实测这台机器上 Java 运行时就是这样）。
  bool failBlocked = false;

  static bool _blocked(Object e) => MoComponentExtractor.blocked(e);

  /// 「正在停止…」超过 1 秒才写。
  bool stoppingVisible = false;

  int? memory;
  MoPbhCounts? counts;

  /// 下载器在它那边是不是 HEALTHY；没查过时 null。
  bool? downloaderOk;
  String downloaderMessage = '';
  List<MoPbhAlert> alerts = const [];
  Set<String> _dismissed = {};
  MoPbhSubRule? subRule;

  /// 订阅封禁名单最近一次更新失败（连不上 bcr.pbh-btn.com）。
  bool subFailed = false;
  bool subUpdating = false;

  /// 已下载组件占的磁盘（「占用 258 MB」）。
  int? diskBytes;

  // 版本（其余的状态在 [MoComponentUpdates] 里）
  MoPbhManifest? latest;

  @override
  String get autoCheckPrefKey => autoCheckKey;
  @override
  String get lastCheckPrefKey => lastCheckKey;
  @override
  bool get canCheckUpdates => installed != null;
  @override
  DateTime updateClock() => _now();

  MoPbhProc? _proc;
  MoPbhApi? _api;
  RandomAccessFile? _lock;
  Timer? _applyTimer;
  Timer? _pollTimer;
  MoPbhCancel? _cancel;
  bool _stoppingNow = false;
  Future<void>? _busy;
  final List<String> _recentLines = [];
  int? _apiPort;
  String? _apiToken;

  int? get pid => _proc?.pid;
  bool get running => phase == MoAlPhase.running && _proc != null;
  bool get isDownloaded => installed != null;

  /// 「版本」一组和关于页写的版本。
  String? get pbhVersion => installed?.pbh.version;

  /// 设置中栏「反吸血」那一行行尾的灰字：未开启 / 有更新。
  String? get navTrailing {
    if (!loaded) return null;
    if (!enabled || phase == MoAlPhase.off) return MoAlText.navOff;
    if (updatePhase == MoAlUpdatePhase.available) return MoAlText.navUpdate;
    return null;
  }

  /// 下载页中栏脚那一行：有任务而反吸血没在运行（从没开启、关着、启动失败都算）。
  bool reminderFor({required bool hasTasks}) {
    if (!hasTasks || !loaded) return false;
    if (!enabled) return true;
    return const {MoAlPhase.off, MoAlPhase.startFailed, MoAlPhase.downloadFailed, MoAlPhase.verifyFailed, MoAlPhase.blockedInTest}
        .contains(phase);
  }

  /// 提醒那一行写「反吸血启动失败」「查看」。
  bool get reminderFailed => enabled && phase == MoAlPhase.startFailed;

  void _set(MoAlPhase p) {
    phase = p;
    notifyListeners();
  }

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<MoPbhPaths> paths() async {
    if (_paths != null) return _paths!;
    final base = (await _dataDir()).path;
    var root = '$base${Platform.pathSeparator}peerbanhelper';
    if (Platform.isWindows) root = root.replaceAll('/', r'\');
    return _paths = MoPbhPaths(root, bin: _binDir != null ? await _binDir() : _defaultBin());
  }

  /// 组件（可执行文件）放哪：%LOCALAPPDATA%\moduo\Moduo[-配置名]\components\peerbanhelper。测试里注入了数据目录、
  /// 没注入这一项时和数据放在一起。
  String? _defaultBin() {
    if (_dataDirInjected) return null;
    final local = Platform.environment['LOCALAPPDATA'];
    if (!Platform.isWindows || local == null || local.isEmpty) return null;
    return [local, 'moduo', MoProfile.suffixed('Moduo'), 'components', 'peerbanhelper'].join(Platform.pathSeparator);
  }

  // ------------------------------------------------------------------
  // 读设置
  // ------------------------------------------------------------------

  Future<void> load() async {
    final prefs = await _prefs;
    enabled = prefs.getBool(enabledKey) ?? false;
    readUpdatePrefs(prefs);
    _dismissed = (prefs.getStringList(dismissedAlertsKey) ?? const []).toSet();
    final raw = prefs.getString(settingsKey);
    if (raw != null) {
      try {
        settings = MoPbhSettings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
      } catch (_) {}
    }
    final p = await paths();
    if (p.bin != p.root) {
      // 开发期间装在数据目录（「文档」）里的组件：换了位置以后不再用，删掉。
      for (final old in ['app', 'runtime', 'tmp', 'downloads', 'installed.json']) {
        final e = '${p.root}${Platform.pathSeparator}$old';
        try {
          if (await Directory(e).exists()) await Directory(e).delete(recursive: true);
          if (await File(e).exists()) await File(e).delete();
        } catch (_) {}
      }
    }
    installed = await MoPbhInstalled.read(p);
    loaded = true;
    notifyListeners();
    unawaited(refreshDisk());
  }

  Future<void> refreshDisk() async {
    final p = await paths();
    if (installed == null) {
      diskBytes = null;
    } else {
      var n = 0;
      for (final d in [p.appDir, p.runtimeDir, p.data]) {
        n += await moDirSize(d);
      }
      diskBytes = n;
    }
    notifyListeners();
  }

  Future<void> _saveSettings() async => (await _prefs).setString(settingsKey, jsonEncode(settings.toJson()));

  Future<void> _setEnabled(bool v) async {
    enabled = v;
    await (await _prefs).setBool(enabledKey, v);
  }

  // ------------------------------------------------------------------
  // 摩多启动 / 退出
  // ------------------------------------------------------------------

  bool _listening = false;

  /// 摩多启动时：读设置，跟着下载器起来。测试配置下不自动启动（要 `MODUO_PBH_AUTOSTART=1`，或者在设置里打开）。
  Future<void> onAppStart() async {
    if (!loaded) await load();
    if (!_listening) {
      _listening = true;
      managed.addListener(_onManaged);
    }
    scheduleAutoCheck();
    if (await _liveHook()) return;
    if (!enabled) return;
    if (installed == null) {
      // 开着但组件没了（被删了）：当关着。
      await _setEnabled(false);
      notifyListeners();
      return;
    }
    if (isTestProfile && !_autoStartAllowedInTest()) {
      _set(MoAlPhase.blockedInTest);
      return;
    }
    await _startWhenDownloaderReady();
  }

  /// 测试配置的实机测试用（不点界面）：环境变量 `MODUO_PBH_LIVE` =
  /// `import:<文件;文件>`（从本地文件导入并开启）、`download`（下载并开启）、`update`（起来后检查更新并更新，
  /// 结果写到 `live-update-done`）、`disable`（起来后关掉）。正式配置不看。
  Future<bool> _liveHook() async {
    if (!isTestProfile) return false;
    final v = Platform.environment['MODUO_PBH_LIVE'] ?? '';
    if (v.startsWith('import:') && installed == null) {
      final c = await checkImport(v.substring('import:'.length).split(';'));
      debugPrint('[MoAntiLeech] 实机测试：导入 ${c.kind.name} ${c.version}');
      await applyImport(c);
      return true;
    }
    if (v.startsWith('probe:')) {
      await _probe(v.substring('probe:'.length));
      return true;
    }
    if (v == 'download' && installed == null) {
      await downloadAndEnable();
      return true;
    }
    if (v == 'update' || v == 'disable') {
      unawaited(() async {
        final end = _now().add(const Duration(minutes: 3));
        while (phase != MoAlPhase.running && _now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (v == 'disable') {
          await disable();
          return;
        }
        await checkUpdate();
        await update();
        final p = await paths();
        await File('${p.root}${Platform.pathSeparator}live-update-done').writeAsString(
            'updatePhase=${updatePhase.name} phase=${phase.name} installed=${installed?.pbh.version} failedVersion=$updateFailedVersion');
      }());
    }
    return false;
  }

  /// 实机试验（只在测试配置、`MODUO_PBH_LIVE=probe:<结果.json>`）：摩多进程自己、摩多起的 tar，各往
  /// `MODUO_PBH_PROBE_DIRS`（用「|」分开）里的每个目录写两个小 .dll（一个是几个字节的文本，一个是
  /// `MODUO_PBH_PROBE_ZIP` 里那个无害的系统转发 dll），记下成没成，试完删掉。
  static const _sysName = 'api-ms-win-core-console-l1-1-0.dll';

  Future<void> _probe(String out) async {
    final env = Platform.environment;
    final dirs = (env['MODUO_PBH_PROBE_DIRS'] ?? '').split('|').where((d) => d.isNotEmpty);
    final zip = env['MODUO_PBH_PROBE_ZIP'] ?? '';
    final z = await MoZipReader.open(zip);
    final pe = (await z.readName('probe/pe.dll'))!;
    await z.close();
    final result = <String, Object?>{};
    for (final d in dirs) {
      final r = <String, String>{};
      final self = Directory('$d${Platform.pathSeparator}self');
      try {
        await self.create(recursive: true);
        for (final (name, bytes) in [('text.dll', utf8.encode('moduo probe')), ('pe.dll', pe), (_sysName, pe)]) {
          try {
            await File('${self.path}${Platform.pathSeparator}$name').writeAsBytes(bytes, flush: true);
            r['self_$name'] = 'ok';
          } catch (e) {
            r['self_$name'] = '$e';
          }
        }
      } catch (e) {
        r['self_dir'] = '$e';
      }
      final tarDir = Directory('$d${Platform.pathSeparator}tar');
      try {
        await tarDir.create(recursive: true);
        final res = await Process.run(MoPbhInstaller.tarExe(), ['-xf', zip, '-C', tarDir.path]);
        r['tar_exit'] = '${res.exitCode}';
        r['tar_stderr'] = '${res.stderr}'.trim();
        for (final name in ['text.dll', 'pe.dll', _sysName]) {
          r['tar_$name'] = await File('${tarDir.path}${Platform.pathSeparator}probe${Platform.pathSeparator}$name').exists() ? 'ok' : 'missing';
        }
      } catch (e) {
        r['tar_dir'] = '$e';
      }
      for (final x in [self, tarDir]) {
        try {
          if (await x.exists()) await x.delete(recursive: true);
        } catch (e) {
          r['cleanup_${x.path}'] = '$e';
        }
      }
      result[d] = r;
    }
    await File(out).writeAsString(const JsonEncoder.withIndent(' ').convert(result));
  }

  bool get _downloaderReady => managed.lastStartResult == MoQbitStartResult.ready;

  void _onManaged() {
    if (!enabled || installed == null) return;
    if (phase == MoAlPhase.waitingDownloader && _downloaderReady) unawaited(_run(_start));
  }

  Future<void> _startWhenDownloaderReady() async {
    if (!_downloaderReady) {
      _set(MoAlPhase.waitingDownloader);
      return;
    }
    await _run(_start);
  }

  /// 一次只做一件事（启动、停止、更新互相等）。
  Future<void> _run(Future<void> Function() job) {
    final prev = _busy ?? Future<void>.value();
    final next = prev.catchError((_) {}).then((_) => job());
    _busy = next;
    return next.whenComplete(() {
      if (identical(_busy, next)) _busy = null;
    });
  }

  /// 摩多退出时（「退出」、关窗口不留后台、关机注销）：和下载器一样先正常退出。已封的地址留着（下次启动接着用）。
  Future<void> shutdownForExit() async {
    _applyTimer?.cancel();
    cancelAutoCheck();
    _cancel?.cancel();
    await _stopProcess();
  }

  // ------------------------------------------------------------------
  // 开 / 关
  // ------------------------------------------------------------------

  /// 打开开关（已经下载过：直接启动，不再确认）。没下载过的由界面先确认，再调 [downloadAndEnable]。
  Future<void> enable() async {
    if (installed == null) return downloadAndEnable();
    await _setEnabled(true);
    await _startWhenDownloaderReady();
  }

  /// 关掉开关：它正常退出，已经封的地址一起解封（它那边全部解封，下载器里的封禁表清空）。
  Future<void> disable() async {
    _applyTimer?.cancel();
    _cancel?.cancel();
    await _setEnabled(false);
    await _run(() async {
      final api = _api;
      if (api != null) {
        try {
          await api.unbanAll();
        } catch (_) {}
      }
      await _stopProcess();
      await _clearDownloaderBans();
      _set(MoAlPhase.off);
    });
  }

  Future<void> _clearDownloaderBans() async {
    final c = await managed.connectedClient();
    if (c == null) return;
    try {
      await c.setPreferences({'banned_IPs': ''});
    } catch (e) {
      debugPrint('[MoAntiLeech] 清空下载器的封禁表失败: $e');
    } finally {
      c.close();
    }
  }

  /// 「重试」：启动失败、连不上下载器、测试配置下没自动启动。
  Future<void> retry() async {
    if (installed == null) return downloadAndEnable();
    if (!enabled) await _setEnabled(true);
    if (downloaderOk == false && downloaderMessage.toLowerCase().contains('api key')) {
      try {
        await secrets.delete(apiKeySecret);
      } catch (_) {}
    }
    await _run(() async {
      await _stopProcess();
      if (!_downloaderReady) {
        _set(MoAlPhase.waitingDownloader);
        return;
      }
      await _start();
    });
  }

  // ------------------------------------------------------------------
  // 下载、导入
  // ------------------------------------------------------------------

  MoPbhDownloader _downloader(MoPbhPaths p) => MoPbhDownloader(
        paths: p,
        httpClient: _downloadClient ?? (() => MoNet.instance.httpClient(connectionTimeout: const Duration(seconds: 20))),
        allowFileUrls: isTestProfile,
      );

  /// 开启前的确认框里要下载的东西（版本、主机、大小）。
  Future<MoPbhManifest> manifestForEnable() => manifestSource.fetch();

  /// 「下载并开启」：下清单里的两样（已经有的那样不下），校验、解压，然后启动。
  Future<void> downloadAndEnable() async {
    await _setEnabled(true);
    final ok = await _download();
    if (ok) await _startWhenDownloaderReady();
  }

  Future<bool> _download() async {
    final p = await paths();
    final cancel = _cancel = MoPbhCancel();
    failHost = '';
    failBlocked = false;
    try {
      final m = await manifestSource.fetch();
      final need = [
        if (installed?.pbh.version != m.pbh.version || installed?.pbh.verified == false) m.pbh,
        if (installed?.jre.version != m.jre.version) m.jre,
      ];
      final files = <MoPbhArtifactKind, String>{};
      for (final (i, a) in need.indexed) {
        progress = MoPbhProgress(index: i + 1, count: need.length, received: 0, total: a.size);
        _set(MoAlPhase.downloading);
        files[a.kind] = await _downloader(p).fetch(a, cancel: cancel, onProgress: (got, total, speed) {
          progress = MoPbhProgress(index: i + 1, count: need.length, received: got, total: total, speed: speed);
          notifyListeners();
        });
      }
      progress = null;
      _set(MoAlPhase.verifying);
      final pbhPkg = files[MoPbhArtifactKind.pbh] == null ? null : await moInspectPbhPackage(files[MoPbhArtifactKind.pbh]!);
      final jrePkg = files[MoPbhArtifactKind.jre] == null ? null : await moInspectPbhPackage(files[MoPbhArtifactKind.jre]!);
      if ((pbhPkg != null && (!pbhPkg.hasPbh || pbhPkg.pbhVersion != m.pbh.version)) || (jrePkg != null && !jrePkg.hasJre)) {
        for (final f in files.values) {
          try {
            await File(f).delete();
          } catch (_) {}
        }
        _set(MoAlPhase.verifyFailed);
        return false;
      }
      await _installFresh(p, pbhPkg, jrePkg, pbhVerified: true, jreVerified: true);
      for (final f in files.values) {
        try {
          await File(f).delete();
        } catch (_) {}
      }
      return true;
    } on MoPbhDownloadException catch (e) {
      debugPrint('[MoAntiLeech] 下载没有成: $e');
      progress = null;
      switch (e.kind) {
        case MoPbhFailKind.cancelled:
          await _setEnabled(false);
          _set(MoAlPhase.off);
        case MoPbhFailKind.verify:
          _set(MoAlPhase.verifyFailed);
        default:
          failHost = e.host;
          _set(MoAlPhase.downloadFailed);
      }
      return false;
    } catch (e) {
      debugPrint('[MoAntiLeech] 安装失败: $e');
      progress = null;
      failBlocked = _blocked(e);
      _set(e is MoZipException || failBlocked ? MoAlPhase.verifyFailed : MoAlPhase.downloadFailed);
      return false;
    } finally {
      _cancel = null;
    }
  }

  MoAlImportCheck? _lastImport;

  /// 解压被拦以后的「重试」：上次是导入就再导入一次，是下载就再走一遍（下好的包不会重下）。
  Future<void> retryInstall() async {
    final c = _lastImport;
    if (c != null && installed == null) return applyImport(c);
    return downloadAndEnable();
  }

  /// 取消下载：已经下的部分留着，下次接着下；回到「没有开启」。
  void cancelDownload() => _cancel?.cancel();

  Future<void> _installFresh(MoPbhPaths p, MoPbhPackage? pbhPkg, MoPbhPackage? jrePkg,
      {required bool pbhVerified, required bool jreVerified}) async {
    final inst = MoPbhInstaller(p);
    final pbh = pbhPkg == null ? installed!.pbh : await inst.installPbh(pbhPkg, verified: pbhVerified);
    MoPbhInstalledPart jre;
    if (jrePkg == null) {
      jre = installed!.jre;
    } else if (pbhPkg != null && identical(pbhPkg, jrePkg) && jrePkg.jrePrefix!.startsWith(pbhPkg.pbhPrefix!)) {
      // 便携版：运行时就在 PeerBanHelper 的目录里，不再单独解一份。
      final inner = jrePkg.jrePrefix!.substring(pbhPkg.pbhPrefix!.length).replaceAll('/', Platform.pathSeparator);
      final dir = File('${p.bin}${Platform.pathSeparator}${pbh.path}').parent.path;
      jre = MoPbhInstalledPart(
        version: jrePkg.jreVersion ?? 'unknown',
        path: '$dir${Platform.pathSeparator}${inner}bin${Platform.pathSeparator}java.exe'.substring(p.bin.length + 1),
        sha256: jrePkg.sha256,
        verified: jreVerified,
      );
    } else {
      jre = await inst.installJre(jrePkg, verified: jreVerified);
    }
    final rec = MoPbhInstalled(pbh: pbh, jre: jre);
    await rec.write(p);
    installed = rec;
    await inst.removeUnused(rec);
    unawaited(refreshDisk());
  }

  /// 看用户选的文件（一个便携版，或者 PeerBanHelper 和 Java 运行时两个压缩包）。
  Future<MoAlImportCheck> checkImport(List<String> files) async {
    final m = await manifestSource.fetch();
    MoPbhPackage? pbh, jre;
    for (final f in files) {
      final pkg = await moInspectPbhPackage(f);
      if (pkg == null) continue;
      if (pkg.hasPbh && pbh == null) pbh = pkg;
      if (pkg.hasJre && jre == null) jre = pkg;
    }
    if (pbh == null && jre == null) return const MoAlImportCheck(kind: MoAlImportKind.notPbh);
    // 只选了运行时（12.18：主按钮禁用）。
    if (pbh == null) return MoAlImportCheck(kind: MoAlImportKind.missingPbh, version: jre!.jreVersion ?? '', jre: jre);
    final pbhVerified = pbh.pbhVersion == m.pbh.version &&
        (pbh.sha256 == m.pbh.sha256 || (m.pbh.jarSha256 != null && pbh.jarSha256 == m.pbh.jarSha256));
    final bundled = jre != null && identical(jre, pbh);
    // 两个包分开选时，运行时那个要是清单里的（对不上照「不是这两样」写）；便携版自带的运行时不查。
    if (jre != null && !bundled && jre.sha256 != m.jre.sha256) {
      return const MoAlImportCheck(kind: MoAlImportKind.notPbh);
    }
    final jreVerified = jre != null && (bundled ? (pbhVerified && jre.jreVersion == m.jre.version) : true);
    final v = pbh.pbhVersion!;
    if (installed != null && moCompareVersions(v, installed!.pbh.version) < 0) {
      return MoAlImportCheck(kind: MoAlImportKind.older, version: v, pbh: pbh, jre: jre);
    }
    // 只选了 PeerBanHelper：运行时没装过，或者这个版本要换运行时（清单里写的和装着的不一样）。
    final inst = installed;
    if (jre == null && (inst == null || (v == m.pbh.version && inst.jre.version != m.jre.version))) {
      return MoAlImportCheck(kind: MoAlImportKind.missingJre, version: v, pbh: pbh);
    }
    return MoAlImportCheck(
      kind: pbhVerified ? MoAlImportKind.verified : MoAlImportKind.unverified,
      version: v,
      pbh: pbh,
      jre: jre,
      pbhVerified: pbhVerified,
      jreVerified: jreVerified,
    );
  }

  /// 「导入并开启」/「导入并更新」：同样走校验、启动；已经装过的走更新的那一套（自检、失败换回）。
  Future<void> applyImport(MoAlImportCheck c) async {
    if (!c.usable) return;
    _lastImport = c;
    final p = await paths();
    if (installed == null) {
      await _setEnabled(true);
      _set(MoAlPhase.verifying);
      try {
        await _installFresh(p, c.pbh, c.jre, pbhVerified: c.pbhVerified, jreVerified: c.jreVerified);
      } catch (e) {
        debugPrint('[MoAntiLeech] 导入失败: $e');
        failBlocked = _blocked(e);
        _set(MoAlPhase.verifyFailed);
        return;
      }
      await _startWhenDownloaderReady();
      return;
    }
    await _run(() => _swap(p, pbhPkg: c.pbh, jrePkg: c.jre, pbhVerified: c.pbhVerified, jreVerified: c.jreVerified));
  }

  /// 「删除」已下载的组件：PeerBanHelper、Java 运行时、封禁记录都删掉。
  Future<void> deleteComponents() async {
    await _run(() async {
      await _stopProcess();
      final p = await paths();
      try {
        await _lock?.close();
      } catch (_) {}
      _lock = null;
      for (final dir in {p.root, p.bin}) {
        final d = Directory(dir);
        if (!await d.exists()) continue;
        try {
          await d.delete(recursive: true);
        } catch (e) {
          debugPrint('[MoAntiLeech] 删除组件失败: $e');
        }
      }
      await (await _prefs).remove(sentinelBansKey);
      installed = null;
      diskBytes = null;
      latest = null;
      updatePhase = MoAlUpdatePhase.idle;
      await _setEnabled(false);
      _set(MoAlPhase.off);
    });
  }

  // ------------------------------------------------------------------
  // 启动 / 停止
  // ------------------------------------------------------------------

  static String _randomToken() {
    final r = Random.secure();
    return List.generate(32, (_) => '0123456789abcdefghijklmnopqrstuvwxyz'[r.nextInt(36)]).join();
  }

  static Future<int> _freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  static String _norm(String path) => path.replaceAll('/', r'\').replaceAll(RegExp(r'\\+$'), '').toLowerCase();

  /// 下载器的 API Key（凭据存储里没有就让下载器生成一个）。
  Future<String?> _apiKey() async {
    final saved = await secrets.read(apiKeySecret);
    if (saved != null && saved.isNotEmpty) return saved;
    final c = await managed.connectedClient();
    if (c == null) return null;
    try {
      final key = await c.rotateApiKey();
      await secrets.write(apiKeySecret, key);
      return key;
    } catch (e) {
      debugPrint('[MoAntiLeech] 生成 API Key 失败: $e');
      return null;
    } finally {
      c.close();
    }
  }

  /// 它的代理：「需要联网的功能」都关着时指向本机一个没人监听的端口（零对外连接）；开了任意一项，换成摩多的网络设置。
  Future<MoPbhProxy> _proxy() async {
    if (!settings.needsNetwork) return MoPbhProxy.blackhole(await _freePort());
    final r = _proxyRoute != null ? _proxyRoute() : MoNet.instance.routeFor(Uri.parse('https://github.com/'));
    if (r == null) return const MoPbhProxy.direct();
    return MoPbhProxy(setting: r.kind == MoProxyKind.socks5 ? 2 : 1, host: r.host, port: r.port);
  }

  Future<(String, String)> _templates(String jar) async {
    final z = await MoZipReader.open(jar);
    try {
      final main = await z.readName('config.yml');
      final profile = await z.readName('profile.yml');
      if (main == null || profile == null) throw const MoZipException('no templates');
      return (utf8.decode(main), utf8.decode(profile));
    } finally {
      await z.close();
    }
  }

  /// 按摩多记的设置从 jar 里的模板写 config.yml 和 profile.yml。
  @visibleForTesting
  Future<void> writeConfig() async {
    final p = await paths();
    final inst = installed!;
    final (mainTpl, profileTpl) = await _templates(inst.jar(p));
    String? installationId;
    final old = File(p.mainConfig);
    if (await old.exists()) installationId = moPbhInstallationId(await old.readAsString());
    final e = await managed.endpoint();
    final key = await _apiKey();
    final downloader = e == null || key == null
        ? null
        : MoPbhClientConfig(endpoint: '${e.url}', apiKey: key, ignorePrivate: settings.ignorePrivate);
    final main = moPbhMainConfig(mainTpl,
        settings: settings,
        proxy: await _proxy(),
        downloader: downloader,
        btnAppSecret: settings.btn ? (await secrets.read(btnSecret) ?? '') : '',
        installationId: installationId);
    final profile = moPbhProfileConfig(profileTpl, settings);
    await Directory(p.configDir).create(recursive: true);
    await File(p.mainConfig).writeAsString(main);
    await File(p.profileConfig).writeAsString(profile);
  }

  Future<bool> _takeLock(MoPbhPaths p) async {
    if (_lock != null) return true;
    try {
      await Directory(p.root).create(recursive: true);
      final f = await File(p.lock).open(mode: FileMode.write);
      try {
        await f.lock(FileLock.exclusive);
      } catch (_) {
        await f.close();
        return false;
      }
      _lock = f;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _releaseLock() async {
    final l = _lock;
    _lock = null;
    if (l == null) return;
    try {
      await l.unlock();
    } catch (_) {}
    try {
      await l.close();
    } catch (_) {}
  }

  /// 没在运行时清掉临时目录（sqlite 每次启动解出的 dll）和旧日志（它不限保留，实测约 4.7 MB / 天）。
  Future<void> _cleanup(MoPbhPaths p) async {
    final tmp = Directory(p.tmp);
    if (await tmp.exists()) {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    }
    await tmp.create(recursive: true);
    final logs = Directory(p.logsDir);
    if (!await logs.exists()) return;
    final cutoff = _now().subtract(const Duration(days: 7));
    await for (final e in logs.list()) {
      if (e is! File || e.path.toLowerCase().endsWith('latest.log')) continue;
      try {
        if ((await e.lastModified()).isBefore(cutoff)) await e.delete();
      } catch (_) {}
    }
  }

  void _fail(MoAlStartError e) {
    startError = e;
    _set(MoAlPhase.startFailed);
  }

  /// 启动它，等到能用（接口回 JSON 且日志里有「启动完成」），核对数据目录，补封哨兵。成功返回 true。
  Future<bool> _start({bool selfTest = false}) async {
    final inst = installed;
    if (inst == null) return false;
    final p = await paths();
    if (phase != MoAlPhase.applying && phase != MoAlPhase.updating) _set(MoAlPhase.starting);
    startError = null;
    downloaderOk = null;
    if (!await File(inst.java(p)).exists() || !await File(inst.jar(p)).exists()) {
      _fail(MoAlStartError.files);
      return false;
    }
    if (!await _takeLock(p)) {
      _fail(MoAlStartError.locked);
      return false;
    }
    // 上次摩多异常退出留下的（命令行里带这个数据目录的 java）：先结束。
    for (final pid in await host.leftovers(p.data)) {
      await host.killPid(pid);
    }
    await _cleanup(p);
    try {
      await writeConfig();
    } catch (e) {
      debugPrint('[MoAntiLeech] 写配置失败: $e');
      _fail(MoAlStartError.files);
      return false;
    }
    final port = await _freePort();
    final token = _randomToken();
    final MoPbhProc proc;
    try {
      proc = await host.start(
        inst.java(p),
        moPbhArgs(jar: inst.jar(p), dataDir: p.data, tmpDir: p.tmp, port: port, token: token, ipdb: settings.geo),
        workingDirectory: p.root,
      );
    } catch (e) {
      debugPrint('[MoAntiLeech] 启动失败: $e');
      _fail(MoAlStartError.exited);
      return false;
    }
    host.killWithModuo(proc.pid);
    _proc = proc;
    _apiPort = port;
    _apiToken = token;
    var booted = false;
    var exited = false;
    _recentLines.clear();
    proc.lines.listen((line) {
      if (moPbhBootLine(line)) booted = true;
      _recentLines.add(line);
      if (_recentLines.length > 40) _recentLines.removeAt(0);
    });
    unawaited(proc.exitCode.then((_) {
      exited = true;
      _onExited(proc);
    }));
    final api = _apiFactory?.call(port, token) ?? MoPbhApi(port: port, token: token);
    _api = api;
    final deadline = _now().add(bootTimeout);
    var ready = false;
    while (_now().isBefore(deadline)) {
      if (exited) break;
      if (booted && await api.ready()) {
        ready = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!ready) {
      final why = exited ? MoAlStartError.exited : MoAlStartError.timeout;
      await _stopProcess(quiet: true);
      _fail(why);
      return false;
    }
    try {
      final st = await api.status();
      if (_norm(st.dataDir) != _norm(p.data)) {
        // 这个端口上回答的是另一个（同端口两个实例都能绑上，实测报告 §6.3）。
        await _stopProcess(quiet: true);
        _fail(MoAlStartError.port);
        return false;
      }
    } catch (_) {}
    try {
      await _banSentinel(api);
    } catch (e) {
      debugPrint('[MoAntiLeech] 补封哨兵失败: $e');
    }
    if (selfTest) return true;
    _set(MoAlPhase.running);
    _startPolling();
    if (settings.subscription) unawaited(updateSubscription(quiet: true));
    return true;
  }

  void _onExited(MoPbhProc proc) {
    if (!identical(_proc, proc)) return;
    _proc = null;
    _api?.close();
    _api = null;
    _pollTimer?.cancel();
    if (_stoppingNow) return;
    if (phase == MoAlPhase.running) {
      // 它自己退了（崩了）：照启动失败写，「重试」能再起。
      startError = MoAlStartError.exited;
      unawaited(_releaseLock());
      _set(MoAlPhase.startFailed);
    }
  }

  /// 让它正常退出：Ctrl+C，[exitTimeout] 内没退就强杀。
  Future<void> _stopProcess({bool quiet = false}) async {
    final proc = _proc;
    _pollTimer?.cancel();
    if (proc == null) {
      await _releaseLock();
      return;
    }
    _stoppingNow = true;
    final prevPhase = phase;
    Timer? visible;
    if (!quiet) {
      visible = Timer(const Duration(seconds: 1), () {
        stoppingVisible = true;
        notifyListeners();
      });
      if (prevPhase == MoAlPhase.running) _set(MoAlPhase.stopping);
    }
    try {
      final sent = await host.sendCtrlC(proc.pid);
      var done = false;
      if (sent) {
        done = await proc.exitCode.then((_) => true).timeout(exitTimeout, onTimeout: () => false);
      }
      if (!done) {
        proc.kill();
        await proc.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => -1);
      }
    } finally {
      visible?.cancel();
      stoppingVisible = false;
      _stoppingNow = false;
      if (identical(_proc, proc)) _proc = null;
      _api?.close();
      _api = null;
      await _releaseLock();
      try {
        final p = await paths();
        final tmp = Directory(p.tmp);
        if (await tmp.exists()) await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }

  // ------------------------------------------------------------------
  // 运行中：状态
  // ------------------------------------------------------------------

  void _startPolling() {
    _pollTimer?.cancel();
    unawaited(refresh());
    _pollTimer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  /// 读内存、计数、下载器状态、告警、订阅规则。
  Future<void> refresh() async {
    final api = _api;
    final proc = _proc;
    if (api == null || proc == null || phase != MoAlPhase.running) return;
    memory = host.workingSet(proc.pid);
    try {
      final sentinel = await api.sentinelBanned();
      counts = await api.counts(sentinelBanned: sentinel, sentinelBans: (await _prefs).getInt(sentinelBansKey) ?? 0);
      try {
        final s = await api.downloaderStatus(MoPbhClientConfig.id);
        downloaderOk = s.status == 'HEALTHY' || s.status.isEmpty;
        downloaderMessage = s.message;
      } catch (_) {
        downloaderOk = false;
      }
      alerts = [for (final a in await api.alerts()) if (!_dismissed.contains(a.id)) a];
      subRule = await api.subRule();
    } catch (e) {
      debugPrint('[MoAntiLeech] 读状态失败: $e');
    }
    notifyListeners();
  }

  /// 告警的「知道了」。
  Future<void> dismissAlert(MoPbhAlert a) async {
    _dismissed.add(a.id);
    alerts = [for (final x in alerts) if (x.id != a.id) x];
    await (await _prefs).setStringList(dismissedAlertsKey, _dismissed.toList());
    notifyListeners();
  }

  /// 「订阅封禁名单」的「立即更新」「重试」。
  Future<void> updateSubscription({bool quiet = false}) async {
    final api = _api;
    if (api == null) return;
    subUpdating = !quiet;
    notifyListeners();
    try {
      await api.updateSubRule();
      subFailed = false;
    } catch (_) {
      subFailed = true;
    }
    try {
      subRule = await api.subRule();
    } catch (_) {}
    subUpdating = false;
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // 封禁列表
  // ------------------------------------------------------------------

  Future<MoPbhBanPage?> bans({int page = 1, int pageSize = 50, String search = ''}) async {
    final api = _api;
    if (api == null) return null;
    try {
      return await api.bans(page: page, pageSize: pageSize, search: search);
    } catch (e) {
      debugPrint('[MoAntiLeech] 读封禁列表失败: $e');
      return null;
    }
  }

  /// 解封一个地址；然后补封哨兵，让它把封禁表整个重写到下载器里（单个解封它不推，实测报告 §5.3）。
  Future<void> unban(String address) async {
    final api = _api;
    if (api == null) return;
    await api.unban([address]);
    try {
      await _banSentinel(api);
    } catch (_) {}
    unawaited(refresh());
  }

  /// 全部解封（之后补回哨兵）。
  Future<void> unbanAll() async {
    final api = _api;
    if (api == null) return;
    await api.unbanAll();
    try {
      await _banSentinel(api);
    } catch (_) {}
    unawaited(refresh());
  }

  // ------------------------------------------------------------------
  // 改设置
  // ------------------------------------------------------------------

  /// 「正在应用」时这三组禁用。
  bool get applying => phase == MoAlPhase.applying;

  /// 改「封禁哪些」「怎么封」「需要联网的功能」：存下来；在运行时停 → 改配置 → 起，1 秒内没再改才做。
  Future<void> updateSettings(MoPbhSettings next, {String? btnAppSecret}) async {
    if (btnAppSecret != null) await secrets.write(btnSecret, btnAppSecret);
    settings = next.markTouched(settings);
    await _saveSettings();
    if (phase == MoAlPhase.running || phase == MoAlPhase.applying) {
      _set(MoAlPhase.applying);
      _applyTimer?.cancel();
      _applyTimer = Timer(debounce, () => unawaited(_run(_apply)));
    } else {
      notifyListeners();
    }
  }

  Future<void> _apply() async {
    if (phase != MoAlPhase.applying) return;
    await _stopProcess(quiet: true);
    await _start();
  }

  // ------------------------------------------------------------------
  // 更新
  // ------------------------------------------------------------------

  /// 「检查更新」：只提示清单里的版本（摩多验证过的）。
  @override
  Future<void> checkUpdate() async {
    final inst = installed;
    if (inst == null) return;
    await runUpdateCheck(() async {
      final m = await manifestSource.fetch();
      final newer = moCompareVersions(m.pbh.version, inst.pbh.version) > 0 ||
          (moCompareVersions(m.pbh.version, inst.pbh.version) == 0 && m.jre.version != inst.jre.version);
      latest = newer ? m : null;
      return newer;
    });
  }

  /// 「更新」：下载、校验、备份数据、换上新版本、自检；不过就换回原来的版本和数据。
  Future<void> update() async {
    final m = latest;
    final inst = installed;
    if (m == null || inst == null) return;
    final p = await paths();
    final cancel = _cancel = MoPbhCancel();
    updateFailedVersion = '';
    try {
      final need = [
        if (m.pbh.version != inst.pbh.version) m.pbh,
        if (m.jre.version != inst.jre.version) m.jre,
      ];
      final files = <MoPbhArtifactKind, String>{};
      updatePhase = MoAlUpdatePhase.downloading;
      for (final (i, a) in need.indexed) {
        files[a.kind] = await fetchWithProgress(_downloader(p), a, cancel, index: i + 1, count: need.length);
      }
      progress = null;
      updatePhase = MoAlUpdatePhase.installing;
      notifyListeners();
      final pbhPkg = files[MoPbhArtifactKind.pbh] == null ? null : await moInspectPbhPackage(files[MoPbhArtifactKind.pbh]!);
      final jrePkg = files[MoPbhArtifactKind.jre] == null ? null : await moInspectPbhPackage(files[MoPbhArtifactKind.jre]!);
      if ((pbhPkg != null && (!pbhPkg.hasPbh || pbhPkg.pbhVersion != m.pbh.version)) || (jrePkg != null && !jrePkg.hasJre)) {
        markUpdateFailed(m.pbh.version);
        return;
      }
      await _run(() => _swap(p, pbhPkg: pbhPkg, jrePkg: jrePkg, pbhVerified: true, jreVerified: true, target: m.pbh.version));
      for (final f in files.values) {
        try {
          await File(f).delete();
        } catch (_) {}
      }
    } on MoPbhDownloadException catch (e) {
      progress = null;
      if (e.kind == MoPbhFailKind.cancelled) {
        updatePhase = MoAlUpdatePhase.available;
        notifyListeners();
      } else {
        markUpdateFailed(m.pbh.version);
      }
    } finally {
      _cancel = null;
    }
  }

  /// 换版本：停 → 备份 data\ → 解压新版本、写 installed.json → 起 → 自检。不过就换回去；换回去也起不来就是启动失败。
  Future<void> _swap(MoPbhPaths p,
      {MoPbhPackage? pbhPkg, MoPbhPackage? jrePkg, required bool pbhVerified, required bool jreVerified, String? target}) async {
    final old = installed!;
    final wasOn = enabled;
    final version = target ?? pbhPkg?.pbhVersion ?? old.pbh.version;
    updatePhase = MoAlUpdatePhase.installing;
    _set(MoAlPhase.updating);
    await _stopProcess(quiet: true);
    final backup = '${p.backup}${Platform.pathSeparator}${old.pbh.version}-${_now().millisecondsSinceEpoch}';
    var ok = false;
    try {
      await moCopyDir(p.data, backup);
      final inst = MoPbhInstaller(p);
      final pbh = pbhPkg == null ? old.pbh : await inst.installPbh(pbhPkg, verified: pbhVerified);
      final jre = jrePkg == null ? old.jre : await inst.installJre(jrePkg, verified: jreVerified);
      installed = MoPbhInstalled(pbh: pbh, jre: jre);
      await installed!.write(p);
      if (!_downloaderReady) {
        // 下载器没在运行：没法自检，先换上，等下载器起来再启动。
        ok = true;
      } else {
        ok = await _start(selfTest: true) && await selfTest(expectedVersion: pbh.version);
      }
    } catch (e) {
      debugPrint('[MoAntiLeech] 更新失败: $e');
      ok = false;
    }
    if (ok) {
      try {
        await Directory(backup).delete(recursive: true);
      } catch (_) {}
      await MoPbhInstaller(p).removeUnused(installed!);
      latest = null;
      updatePhase = MoAlUpdatePhase.idle;
      justUpdatedTo = installed!.pbh.version;
      unawaited(refreshDisk());
      if (_proc != null && wasOn) {
        _set(MoAlPhase.running);
        _startPolling();
      } else if (_proc != null) {
        await _stopProcess(quiet: true);
        _set(MoAlPhase.off);
      } else {
        _set(wasOn ? MoAlPhase.waitingDownloader : MoAlPhase.off);
      }
      return;
    }
    // 换回原来的版本和数据。
    await _stopProcess(quiet: true);
    try {
      final data = Directory(p.data);
      if (await data.exists()) await data.delete(recursive: true);
      await moCopyDir(backup, p.data);
      await Directory(backup).delete(recursive: true);
    } catch (e) {
      debugPrint('[MoAntiLeech] 换回数据失败: $e');
    }
    installed = old;
    await old.write(p);
    // 没装成的那个版本的目录也删掉（实机看到 app\pbh-9.5.7 留着）。
    await MoPbhInstaller(p).removeUnused(old);
    updateFailedVersion = version;
    updatePhase = MoAlUpdatePhase.failed;
    if (wasOn && _downloaderReady) {
      _set(MoAlPhase.updating);
      if (!await _start()) return; // 换回去也启动不了：启动失败（_start 已经写好）。
    } else {
      _set(wasOn ? MoAlPhase.waitingDownloader : MoAlPhase.off);
    }
  }

  /// 新版本起来后的自检（不产生 BT 流量）：版本、数据目录、下载器 HEALTHY、
  /// 计数、封禁列表和哨兵、订阅规则接口、告警、规则开关按配置生效。
  @visibleForTesting
  Future<bool> selfTest({required String expectedVersion}) async {
    final api = _api;
    final p = await paths();
    if (api == null) return false;
    try {
      final st = await api.status();
      if (st.version != expectedVersion || _norm(st.dataDir) != _norm(p.data)) return false;
      if (!(await api.downloaderIds()).contains(MoPbhClientConfig.id)) return false;
      final deadline = _now().add(healthTimeout);
      var healthy = false;
      while (_now().isBefore(deadline)) {
        if ((await api.downloaderStatus(MoPbhClientConfig.id)).status == 'HEALTHY') {
          healthy = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!healthy) return false;
      await api.counts(sentinelBanned: true);
      await api.bans(pageSize: 5);
      if (!await api.sentinelBanned()) return false;
      if (await api.subRule() == null) return false;
      await api.alerts();
      if (await api.moduleAvailable('progress-cheat-blocker') != settings.progressCheat) return false;
      return true;
    } catch (e) {
      debugPrint('[MoAntiLeech] 自检没过: $e');
      return false;
    }
  }

  /// 测试用：这次起它用的端口和令牌。
  @visibleForTesting
  (int?, String?) get debugApi => (_apiPort, _apiToken);

  /// 测试用：最近几行日志（启动失败时看原因）。
  List<String> get recentLines => List.unmodifiable(_recentLines);
}
