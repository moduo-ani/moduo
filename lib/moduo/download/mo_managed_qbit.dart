import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_ini.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/platform/mo_port_table.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 摩多怎么用 qBittorrent。只有 [dedicated]（摩多内置的那一个）；
/// [remote] 只留给底层的连接来源抽象（`MoQbitConnectionSource`），界面上没有入口。
enum MoQbitMode {
  /// 连别处的 qBittorrent。界面入口已去掉，只是连接来源抽象还认它。
  remote,

  /// 摩多专用的一份：随摩多带的 qbittorrent-nox，`--profile` 指到摩多数据目录下独立的配置。
  dedicated,
}

/// 「启动 qBittorrent」的结果。
enum MoQbitStartResult {
  /// 已经能连上（原来就在运行，或者刚启动好）。
  ready,

  /// 随摩多带的下载组件（qbittorrent-nox）不在；测试配置里指定的程序不在也算这个。
  componentMissing,

  /// 启动了，等了一会儿 WebUI 还是连不上。
  timeout,

  /// 启动失败（程序起不来）。
  failed,

  /// 测试配置（`MODUO_PROFILE`）下自带的 nox 要显式打开才启动（环境变量 `MODUO_QBIT_BUNDLED=1`，
  /// 或者在设置里指定程序位置 `moduo_qbit_exe`）。
  blockedInTest,
}

/// 摩多专用那一份 qBittorrent 的设置、启动和退出。只用随摩多带的
/// qbittorrent-nox：没有窗口、托盘图标、黑框，网页界面换成一页空白；**只在摩多进程活着的时候运行**，
/// 摩多退出时先让它正常退出。用户自己装的 qBittorrent 不找、不启动、不碰。
class MoManagedQbit extends ChangeNotifier {
  MoManagedQbit({
    MoLocalApps? apps,
    MoSecretStore? secrets,
    Future<Directory> Function()? dataDir,
    MoQbitClient Function(Uri url, String username, Future<String> Function() password)? clientFactory,
    MoQbitPrefs? qbitPrefs,
    MoQbitComponent? component,
    this.startTimeout = const Duration(seconds: 20),
    this.pollInterval = const Duration(milliseconds: 500),
    this.exitTimeout = const Duration(seconds: 15),
    this.repairExitTimeout = const Duration(minutes: 2),
    bool Function()? testProfile,
    bool Function()? bundledAllowedInTest,
    String Function()? programDir,
  })  : _apps = apps,
        // 跑测试时（flutter test）程序是测试器自己，不往它旁边写，当作没有程序目录。
        _programDir = programDir ??
            (() => Platform.environment['FLUTTER_TEST'] == 'true' ? '' : File(Platform.resolvedExecutable).parent.path),
        _testProfile = testProfile ?? (() => !MoProfile.isDefault),
        _bundledAllowedInTest = bundledAllowedInTest ?? (() => Platform.environment['MODUO_QBIT_BUNDLED'] == '1'),
        _secrets = secrets,
        _dataDir = dataDir ?? StorageService.getAppStorageDirectory,
        _dataDirGiven = dataDir != null,
        _clientFactory = clientFactory,
        _qbitPrefs = qbitPrefs,
        _component = component;

  final bool Function() _testProfile;
  final bool Function() _bundledAllowedInTest;

  /// 摩多程序所在的目录（`Moduo.exe` 旁边）；空串表示没有（跑测试时），默认保存位置放数据目录下。
  final String Function() _programDir;

  /// 新装的下载器选好默认保存位置以后调（外框装上：把它算进媒体库的扫描范围）。测试里没装就不做。
  static Future<void> Function(String dir)? onFreshSaveDir;

  /// 测试配置（设了 `MODUO_PROFILE`）。这时：
  /// - 设置里指定了程序位置（`moduo_qbit_exe`，比如假的 qbittorrent.exe）就只用那一个；
  /// - 没指定时用自带的 nox，但只有环境变量 `MODUO_QBIT_BUNDLED=1` 时才启动（不自动起一个真的下载器）；
  /// - 每次启动前把 BT 绑到 127.0.0.1、关 DHT 等（[moQbitLoopbackOnly]），不产生真实流量。
  bool get isTestProfile => _testProfile();

  /// 这个程序现在能不能由摩多启动。
  bool canStart(MoQbitInstall inst) => !isTestProfile || inst.fromUser || _bundledAllowedInTest();

  /// 找到的程序摩多不能启动（测试配置下没显式打开的自带 nox）。下载页横幅用：不出「启动」。
  bool get startBlocked => _install != null && !canStart(_install!);

  static MoManagedQbit? _instance;
  static MoManagedQbit get instance => _instance ??= MoManagedQbit();
  @visibleForTesting
  static set debugInstance(MoManagedQbit? v) => _instance = v;

  final MoLocalApps? _apps;
  final MoSecretStore? _secrets;
  final Future<Directory> Function() _dataDir;

  /// 数据目录是调用方给的（测试）。跑测试时没给就不往数据目录里试写、建文件夹（那是真实的「文档\moduo」）。
  final bool _dataDirGiven;
  static bool get _underTest => Platform.environment['FLUTTER_TEST'] == 'true';
  final MoQbitClient Function(Uri, String, Future<String> Function())? _clientFactory;
  final MoQbitPrefs? _qbitPrefs;
  final MoQbitComponent? _component;
  final Duration startTimeout;
  final Duration pollInterval;

  /// 摩多退出时等 qBittorrent 退完的上限（它要存各个任务的续传数据）。
  final Duration exitTimeout;

  /// 自我修复时等下载器自己退出的上限（[_repairCredentials]：等够 2 分钟，实在不退才结束进程）。
  final Duration repairExitTimeout;

  /// 这次运行里自我修复过（[_repairCredentials]）的时刻；下载页据此说一句「已重新连接下载器」。没修过 null。
  DateTime? repairedAt;

  /// 那次修复里下载器没能自己退出、结束了进程（续传数据可能停在上一次保存，最多 5 分钟前）。
  bool repairKilled = false;

  bool _repairTried = false;

  MoLocalApps get apps => _apps ?? MoLocalApps.instance;
  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;

  /// 下载器的设置（摩多记的那一份，连上后送过去）。
  MoQbitPrefs get qbitPrefs => _qbitPrefs ?? MoQbitPrefs.instance;

  /// 下载器的版本：随摩多带的和单独更新装好的里用哪一份（[MoQbitComponent]）。
  MoQbitComponent get component => _component ?? MoQbitComponent.instance;

  static const modeKey = 'moduo_qbit_mode';

  /// 测试配置里指定的程序位置（`mo.py checkqb` 查的就是它）。正式配置不看。
  static const exeKey = 'moduo_qbit_exe';

  // 以前「用我现有的」存的连接，只在升级时清掉。
  static const existingPortKey = 'moduo_qbit_existing_port';
  static const existingUserKey = 'moduo_qbit_existing_username';
  static const existingPassSecret = 'qbittorrent.existing.password';
  static const dedicatedPortKey = 'moduo_qbit_dedicated_port';
  static const dedicatedBtPortKey = 'moduo_qbit_dedicated_bt_port';
  static const dedicatedPassSecret = 'qbittorrent.dedicated.password';
  static const dedicatedUser = 'moduo';

  /// 专用那一份 WebUI 端口挑的范围（测试配置永远不许连到正式配置的端口上）：
  /// 正式配置从 [defaultWebUiPortBase] 起、测试配置从 [testWebUiPortBase] 起，各挑 [webUiPortSpan] 个，两段不重叠。
  /// 有过测试配置记着 18181、后来用户的下载器占了这个端口，测试配置的摩多连过去连错 5 次、把本机封了一小时。
  static const defaultWebUiPortBase = 18180;
  static const testWebUiPortBase = 18380;
  static const webUiPortSpan = 200;

  /// 是不是正式配置那一段的端口。
  static bool inDefaultWebUiRange(int port) => port >= defaultWebUiPortBase && port < defaultWebUiPortBase + webUiPortSpan;

  /// 读本机端口上监听 TCP 的进程号（测试换成假的）。null 表示读不出来。
  @visibleForTesting
  static Future<Set<int>?> Function(int port) listenerPidsOf = moTcpListenerPids;
  static const startOnLaunchKey = 'moduo_qbit_start_on_launch';

  /// 以前的「退出摩多时一起退出 qBittorrent」。现在行为固定（摩多退出时 nox 一定退出），只在升级时删掉。
  static const legacyQuitWithModuoKey = 'moduo_qbit_quit_with_moduo';

  /// 以前 PeerBanHelper 卡片的两个设置（卡片已去掉，升级时删掉）。
  static const legacyPbhKeys = ['moduo_pbh_start_with_qbit', 'moduo_pbh_url'];

  /// 第一次启动下载器时的防火墙提示条出过了（只出一次，点了「知道了」才算）。
  static const firewallHintKey = 'moduo_qbit_firewall_hint_done';

  /// 已有专用配置的一次性补漏做过哪几项（[fixQueueingOff]、[fixIniKeys]、[fixNoxDefaults]）。新写的 ini
  /// 本来就有，写的时候一起记上。
  static const iniFixesKey = 'moduo_qbit_ini_fixes';

  /// 新装时选的默认保存位置。
  static const defaultSaveDirKey = 'moduo_default_save_dir';

  /// 程序目录下的默认文件夹（[animeFolder]）写不进去、退回了数据目录时，记下本来想用的那个（下载器设置里写明实际用的是哪里）。
  static const defaultSaveFallbackKey = 'moduo_default_save_fallback';

  /// 默认保存位置在 Moduo.exe 所在目录下的哪个文件夹（各级）：dkp\anime。dkp 是放用户内容的总文件夹，以后别的类型
  /// 也放它下面。只在这里定，别处都从它拼。
  static const List<String> animeFolder = ['dkp', 'anime'];

  /// [animeFolder] 给人看的写法（`dkp\anime`）。
  static String get animeFolderLabel => animeFolder.join(r'\');

  /// [base] 下的 [animeFolder]。
  static String animeDirUnder(String base) => [base, ...animeFolder].join(Platform.pathSeparator);

  /// 关掉队列（ini 里改，或者已经在运行时用 WebAPI 改）。
  static const fixQueueingOff = 'queueing-off';

  /// 补文件关联不再询问、WebUI 两处的键（只能改 ini，要等 qBittorrent 没在运行）。
  static const fixIniKeys = 'ini-keys-2611';

  /// 续传数据 5 分钟存一次、不查对端国家（[moQbitNoxDefaults]；运行中也能用 WebAPI 改）。
  static const fixNoxDefaults = 'nox-defaults-2611';

  /// 摩多这次启动的 qBittorrent 的进程号。
  int? _startedPid;
  int? get startedPid => _startedPid;

  /// 上一次「启动 qBittorrent」的结果（设置的状态行、下载页横幅用）。
  MoQbitStartResult? lastStartResult;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  // ------------------------------------------------------------------
  // 设置
  // ------------------------------------------------------------------

  /// 只有摩多专用的一份。以前存的「用我现有的」「连接别处的」（更早没存方式、默认就是连接别处的）
  /// 升级后落到这一种，旧连接不留（地址、用户名、密码都清掉）。
  Future<MoQbitMode> mode() async {
    final prefs = await _prefs;
    if (prefs.getString(modeKey) != MoQbitMode.dedicated.name) {
      await prefs.setString(modeKey, MoQbitMode.dedicated.name);
      await _forgetOldConnections(prefs);
    }
    for (final k in [legacyQuitWithModuoKey, ...legacyPbhKeys]) {
      if (prefs.containsKey(k)) await prefs.remove(k);
    }
    return MoQbitMode.dedicated;
  }

  Future<void> _forgetOldConnections(SharedPreferences prefs) async {
    await prefs.remove(existingPortKey);
    await prefs.remove(existingUserKey);
    await prefs.remove(MoDownloadsSettings.urlKey);
    await prefs.remove(MoDownloadsSettings.usernameKey);
    for (final key in [existingPassSecret, MoDownloadsSettings.passwordSecret]) {
      try {
        await secrets.delete(key);
      } catch (_) {}
    }
  }

  Future<bool> startOnLaunch() async => (await _prefs).getBool(startOnLaunchKey) ?? true;
  Future<void> setStartOnLaunch(bool v) async => (await _prefs).setBool(startOnLaunchKey, v);

  /// 第一次真的启动下载器时为 true，直到用户点了提示条上的「知道了」（[dismissFirewallHint]）。
  bool firewallHintPending = false;

  Future<void> dismissFirewallHint() async {
    firewallHintPending = false;
    await (await _prefs).setBool(firewallHintKey, true);
    notifyListeners();
  }

  /// 正在启动（已经起了进程、还没连上）。设置页和下载页的「正在启动…」。
  bool starting = false;

  /// 正在换版本（单独更新：退出、换上、启动、自检）。设置页和下载页的「下载器正在更新…」。
  bool updating = false;

  void setUpdating(bool v) {
    if (updating == v) return;
    updating = v;
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // 程序
  // ------------------------------------------------------------------

  MoQbitInstall? _install;
  bool _searched = false;

  /// 用哪个程序：正式配置用随摩多带的 nox 和单独更新装好的里较新的那一份（[MoQbitComponent.activeInstall]）；
  /// 测试配置里指定了位置就用那一个（不在就是 null，不换成自带的）。
  Future<MoQbitInstall?> install({bool refresh = false}) async {
    if (_searched && !refresh) return _install;
    final chosen = isTestProfile ? ((await _prefs).getString(exeKey) ?? '') : '';
    _install = chosen.isNotEmpty ? apps.userQbittorrent(chosen) : component.activeInstall(apps);
    _searched = true;
    return _install;
  }

  /// 找过、下载组件不在。启动之前就知道，下载页和设置直接显示「下载组件缺失」。
  bool get programMissing => _searched && _install == null;

  /// 摩多专用那一份的 profile 目录。
  Future<String> dedicatedProfile() async {
    final base = await _dataDir();
    final path = '${base.path}${Platform.pathSeparator}qbittorrent';
    // 数据目录有时带「/」（文档目录接口给的），界面上和命令行里统一成 Windows 的写法。
    return Platform.isWindows ? path.replaceAll('/', r'\') : path;
  }

  Future<File> _dedicatedIni() async =>
      File('${await dedicatedProfile()}${Platform.pathSeparator}qBittorrent${Platform.pathSeparator}config${Platform.pathSeparator}qBittorrent.ini');

  // ------------------------------------------------------------------
  // 连接
  // ------------------------------------------------------------------

  /// 专用那一份连哪里；还没准备好（端口没写）时 null。
  Future<MoQbitEndpoint?> endpoint() async {
    final prefs = await _prefs;
    await mode();
    final port = prefs.getInt(dedicatedPortKey);
    if (port == null) return null;
    return MoQbitEndpoint(
      url: Uri.parse('http://127.0.0.1:$port'),
      username: dedicatedUser,
      password: () async => await secrets.read(dedicatedPassSecret) ?? '',
    );
  }

  MoQbitClient _client(MoQbitEndpoint e) =>
      _clientFactory?.call(e.url, e.username, e.password) ??
      MoQbitClient(baseUrl: e.url, username: e.username, password: e.password, timeout: const Duration(seconds: 3));

  /// 连一次：连上 null，连不上返回原因。
  Future<MoQbitErrorKind?> _probe(MoQbitEndpoint e) async {
    final c = _client(e);
    try {
      await c.connect();
      return null;
    } on MoQbitException catch (err) {
      return err.kind;
    } finally {
      c.close();
    }
  }

  /// 测试配置：WebUI 端口换到测试那一段里一个空着的（写 ini 的两节和偏好）。下载器在运行时不改（它退出时会用内存里的
  /// 设置把 ini 写回去），返回 false。
  Future<bool> _moveWebUiPort(String why) async {
    final profile = await dedicatedProfile();
    if (await apps.dedicatedQbitPid(profile) != null) return false;
    final file = await _dedicatedIni();
    final prefs = await _prefs;
    final old = prefs.getInt(dedicatedPortKey);
    final port = await _freePort(preferred: testWebUiPortBase, avoid: {8080, if (old != null) old});
    if (await file.exists()) {
      final ini = MoQbitIni.parse(await file.readAsString());
      ini
        ..set('Preferences', r'WebUI\Port', '$port')
        ..set('WebUI', 'Port', '$port');
      await file.writeAsString(ini.toString());
    }
    await prefs.setInt(dedicatedPortKey, port);
    debugPrint('[MoManagedQbit] 测试配置：$why，WebUI 端口换成 $port');
    return true;
  }

  /// 测试配置连之前核对：这个端口上监听的是不是自己这份 profile 起的那个下载器（[ourPid]，没在运行时 null）。
  /// 读不出监听表时当作是（只能靠端口分段）；没人监听也算是（连不上而已）。
  Future<bool> _portIsOurs(MoQbitEndpoint e, int? ourPid) async {
    if (!isTestProfile) return true;
    final owners = await listenerPidsOf(e.url.port);
    if (owners == null || owners.isEmpty) return true;
    if (ourPid != null && owners.contains(ourPid)) return true;
    debugPrint('[MoManagedQbit] 测试配置：端口 ${e.url.port} 上是别的程序（进程 ${owners.join('、')}），不连');
    return false;
  }

  /// 下载器不认摩多存的密码：密码错，或者错了几次被它封了。
  static bool _wrongPassword(MoQbitErrorKind? k) => k == MoQbitErrorKind.authFailed || k == MoQbitErrorKind.banned;

  /// ini 里写的 WebUI 端口和摩多记的不一样（这一份被别的程序改过，比如从另一份设置目录起过下载器）。
  Future<bool> _iniPortDiffers(MoQbitEndpoint e) async {
    try {
      final file = await _dedicatedIni();
      if (!await file.exists()) return false;
      final ini = MoQbitIni.parse(await file.readAsString());
      final port = int.tryParse((ini.get('Preferences', r'WebUI\Port') ?? ini.get('WebUI', 'Port') ?? '').trim());
      return port != null && port != e.url.port;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------
  // 专用那一份
  // ------------------------------------------------------------------

  /// 专用那一份首次启动前写好 ini（WebUI、127.0.0.1、不冲突的端口、随机密码、法律声明、关队列、
  /// 续传 5 分钟、不查对端国家……见 [moQbitDedicatedIni]）。已经写过就不动（后来加的键由
  /// [patchDedicatedIni] 补）。端口挑空着的，不读用户自己那一份 qBittorrent 的配置。
  /// 空白网页界面的目录：用的那一份旁边的（测试配置里指定的程序用随摩多带的）。
  String? _blankUiDir() {
    final inst = _install;
    return inst == null || inst.fromUser ? apps.blankUiDir() : apps.blankUiDir(folder: inst.folder);
  }

  Future<void> prepareDedicated() async {
    final ini = await _dedicatedIni();
    final prefs = await _prefs;
    if (await ini.exists() && prefs.getInt(dedicatedPortKey) != null && await secrets.read(dedicatedPassSecret) != null) {
      // 以前的测试配置记着正式那一段的端口：搬到测试那一段（下载器没在运行时才改 ini）
      final old = prefs.getInt(dedicatedPortKey)!;
      if (isTestProfile && inDefaultWebUiRange(old)) await _moveWebUiPort('记着正式配置那一段的端口 $old');
      return;
    }
    final avoid = <int>{8080};
    // 挑端口不在 0.0.0.0 上试绑：那样会让 Windows 防火墙弹「允许访问」。
    final webPort = await _freePort(preferred: isTestProfile ? testWebUiPortBase : defaultWebUiPortBase, avoid: avoid);
    avoid.add(webPort);
    // 监听端口第一次在 49152 到 65535 之间随机挑，挑空着的。
    final btPort = await _freePort(preferred: qbitPrefs.randomListenPort(), avoid: avoid, udp: true);
    final password = MoQbitPassword.randomPassword();
    final hash = await MoQbitPassword.hashInBackground(password);
    final saveDir = await chooseDefaultSaveDir();
    await ini.parent.create(recursive: true);
    await ini.writeAsString(moQbitDedicatedIni(
      webUiPort: webPort,
      username: dedicatedUser,
      passwordHash: hash,
      torrentingPort: btPort,
      savePath: saveDir,
      blankUiDir: _blankUiDir(),
      loopbackOnly: isTestProfile,
    ));
    await secrets.write(dedicatedPassSecret, password);
    await prefs.setInt(dedicatedPortKey, webPort);
    await prefs.setInt(dedicatedBtPortKey, btPort);
    await prefs.setStringList(iniFixesKey, const [fixQueueingOff, fixIniKeys, fixNoxDefaults]);
    // 新装的：设置的默认值记成一份，连上后整份送过去。
    await qbitPrefs.recordFresh(savePath: saveDir, listenPort: btPort);
    final hook = onFreshSaveDir;
    if (hook != null) {
      try {
        await hook(saveDir);
      } catch (e) {
        debugPrint('[MoManagedQbit] 默认保存位置没加进媒体库: ${e.runtimeType}');
      }
    }
  }

  /// 新装时的默认保存位置：像 Steam 把游戏放在软件目录下那样，用 `Moduo.exe` 所在目录下的
  /// [animeFolder]（dkp\anime）；测试配置（`MODUO_PROFILE`）下用配置自己的数据目录，不写真实的程序目录。程序目录写不进去时（比如
  /// 装在 Program Files）退回原来的位置（数据目录下的 downloads），记下 [defaultSaveFallbackKey]。文件夹在这里建好。
  @visibleForTesting
  Future<String> chooseDefaultSaveDir() async {
    final sep = Platform.pathSeparator;
    String win(String p) => Platform.isWindows ? p.replaceAll('/', r'\') : p;
    final data = win((await _dataDir()).path);
    final program = _programDir();
    final base = isTestProfile || program.isEmpty ? data : win(program);
    final anime = animeDirUnder(base);
    final prefs = await _prefs;
    if (await _writable(anime)) {
      await prefs.remove(defaultSaveFallbackKey);
      await prefs.setString(defaultSaveDirKey, anime);
      return anime;
    }
    final fallback = '$data${sep}downloads';
    await Directory(fallback).create(recursive: true);
    await prefs.setString(defaultSaveFallbackKey, anime);
    await prefs.setString(defaultSaveDirKey, fallback);
    return fallback;
  }

  /// 老用户点过「不用」（不再提议改用程序目录下的默认文件夹）。
  static const animeDeclinedKey = 'moduo_anime_dir_declined';

  /// 程序目录下的 [animeFolder]（测试配置、跑测试时是数据目录下的）：老用户可以在下载器设置里改用它。
  /// 点过「不用」、或者程序目录写不进去时 null。只试写一个小文件（马上删），不建文件夹。
  Future<String?> animeDirOffer() async {
    if (_underTest && !_dataDirGiven) return null;
    final prefs = await _prefs;
    if (prefs.getBool(animeDeclinedKey) ?? false) return null;
    final base = await _animeBase();
    try {
      final probe = File('$base${Platform.pathSeparator}.moduo-write-test');
      await Directory(base).create(recursive: true);
      await probe.writeAsString('');
      await probe.delete();
    } catch (_) {
      return null;
    }
    return animeDirUnder(base);
  }

  /// 「改用」：建好 [animeFolder]，记成默认保存位置（下载器那一份由调用方送）。返回路径；建不了时抛错。
  Future<String> adoptAnimeDir() async {
    if (_underTest && !_dataDirGiven) throw StateError('跑测试时没给数据目录');
    final dir = animeDirUnder(await _animeBase());
    await Directory(dir).create(recursive: true);
    final prefs = await _prefs;
    await prefs.remove(defaultSaveFallbackKey);
    await prefs.setString(defaultSaveDirKey, dir);
    return dir;
  }

  /// 「不用」：记下，以后不再提议。
  Future<void> declineAnimeDir() async => (await _prefs).setBool(animeDeclinedKey, true);

  /// [animeFolder] 放在哪个目录下：程序目录；测试配置、跑测试时是数据目录。
  Future<String> _animeBase() async {
    String win(String p) => Platform.isWindows ? p.replaceAll('/', r'\') : p;
    final program = _programDir();
    return isTestProfile || program.isEmpty ? win((await _dataDir()).path) : win(program);
  }

  /// 建得了这个文件夹、也能在里面写文件（写一个小文件马上删掉）。
  static Future<bool> _writable(String dir) async {
    try {
      await Directory(dir).create(recursive: true);
      final probe = File('$dir${Platform.pathSeparator}.moduo-write-test');
      await probe.writeAsString('');
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> _fixesDone() async => ((await _prefs).getStringList(iniFixesKey) ?? const []).toSet();

  Future<void> _markFixed(Iterable<String> fixes) async =>
      (await _prefs).setStringList(iniFixesKey, {...await _fixesDone(), ...fixes}.toList());

  /// 启动前改 ini（只在专用那一份没在运行时改：运行中的 qBittorrent 退出时会用内存里的设置写回去）：
  /// - 后来加的键（[moQbitPatchDedicatedIni]），每项只做一次；
  /// - 每次都写：日志用英文（[moQbitEnglishLog]）；空白网页界面（[moQbitBlankWebUi]，WebAPI 能把它关掉，所以
  ///   每次补回来）；测试配置下只绑本机。
  @visibleForTesting
  Future<void> patchDedicatedIni() async {
    final done = await _fixesDone();
    final queueing = !done.contains(fixQueueingOff);
    final keys = !done.contains(fixIniKeys);
    final nox = !done.contains(fixNoxDefaults);
    final blank = _blankUiDir();
    final file = await _dedicatedIni();
    if (!await file.exists()) return;
    if (await apps.dedicatedQbitPid(await dedicatedProfile()) != null) return;
    try {
      final text = await file.readAsString();
      final patched = moQbitPatchDedicatedIni(text,
          queueingOff: queueing, keys: keys, noxDefaults: nox, englishLog: true, blankUiDir: blank, loopbackOnly: isTestProfile);
      if (patched != text) await file.writeAsString(patched);
      await _markFixed([fixQueueingOff, fixIniKeys, fixNoxDefaults]);
    } catch (e) {
      debugPrint('[MoManagedQbit] 补 ini 失败: $e');
    }
  }

  /// 专用那一份已经在运行、ini 改不了：队列和两项默认用 WebAPI 改一次。其余的等下次没运行时补。
  Future<void> _fixRunning(MoQbitEndpoint e) async {
    final done = await _fixesDone();
    final values = <String, Object?>{
      if (!done.contains(fixQueueingOff)) 'queueing_enabled': false,
      if (!done.contains(fixNoxDefaults)) ...{'save_resume_data_interval': 5, 'resolve_peer_countries': false},
    };
    if (values.isEmpty) return;
    final c = _client(e);
    try {
      await c.setPreferences(values);
      await _markFixed([
        if (values.containsKey('queueing_enabled')) fixQueueingOff,
        if (values.containsKey('save_resume_data_interval')) fixNoxDefaults,
      ]);
    } catch (err) {
      debugPrint('[MoManagedQbit] 改 qBittorrent 设置失败: $err');
    } finally {
      c.close();
    }
  }

  /// 读系统端口表（测试换成假的）。null 表示读不出来。
  @visibleForTesting
  static Future<Set<int>?> Function({required bool udp}) usedPortsOf = moUsedLocalPorts;

  /// 第一次给下载器挑端口（只在 [prepareDedicated] 里，已经配好的安装不走这里）。不在 0.0.0.0 上试绑，免得防火墙弹窗：
  /// 先看系统端口表里有没有人占着（TCP，[udp] 时连 UDP），再在 127.0.0.1 上试绑一下；端口表读不出来时只在 127.0.0.1 上试。
  @visibleForTesting
  static Future<int> freePortForTest({required int preferred, required Set<int> avoid, bool udp = false}) =>
      _freePort(preferred: preferred, avoid: avoid, udp: udp);

  static Future<int> _freePort({required int preferred, required Set<int> avoid, bool udp = false}) async {
    final used = await usedPortsOf(udp: udp);
    for (var port = preferred; port < preferred + 200 && port < 65535; port++) {
      if (avoid.contains(port) || (used?.contains(port) ?? false)) continue;
      if (await _isFreeOnLoopback(port, udp: udp)) return port;
    }
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final p = s.port;
    await s.close();
    return p;
  }

  static Future<bool> _isFreeOnLoopback(int port, {bool udp = false}) async {
    try {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await s.close();
      if (udp) {
        final u = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, port);
        u.close();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------
  // 启动 / 退出
  // ------------------------------------------------------------------

  /// 保证专用那一份 qBittorrent 在运行、能连上。用的是单独更新装好、还没自检过的版本而起不来（下载器当时没在运行，
  /// 换上以后第一次启动）：换回随摩多带的那一份再启动一次。换版本的过程中（[updating]）由更新自己处理。
  Future<MoQbitStartResult> ensureRunning() async {
    var r = await _ensureRunning();
    if (!updating && _install != null && !_install!.fromUser && component.activeUnchecked) {
      if (r == MoQbitStartResult.failed || r == MoQbitStartResult.timeout) {
        await shutdownForExit();
        await component.dropUnchecked();
        await install(refresh: true);
        r = await _ensureRunning();
      } else if (r == MoQbitStartResult.ready) {
        await component.markChecked();
      }
    }
    lastStartResult = r;
    notifyListeners();
    return r;
  }

  /// 专用那一份的 qBittorrent 进程在不在运行（只看进程，不连 WebUI）。
  Future<bool> processRunning() async => await apps.dedicatedQbitPid(await dedicatedProfile()) != null;

  /// 以前用户自己装的图形版（qbittorrent.exe）正用这份专用 profile 在运行：要换成自带的 nox。
  bool _isOldGui(MoProcessInfo p, MoQbitInstall inst) =>
      inst.isNox && p.name.toLowerCase() == MoLocalApps.guiExe && !_samePath(p.path, inst.exe);

  static bool _samePath(String a, String b) => a.replaceAll('/', r'\').toLowerCase() == b.replaceAll('/', r'\').toLowerCase();

  Future<MoQbitStartResult> _ensureRunning() async {
    final inst = await install();
    if (inst == null) return MoQbitStartResult.componentMissing;
    await prepareDedicated();
    var e = await endpoint();
    if (e == null) return MoQbitStartResult.failed;
    final profile = await dedicatedProfile();
    var proc = await apps.dedicatedQbitProcess(profile);
    // 测试配置：端口上是别人（比如用户正式配置的下载器）就不连，换个端口再起自己的
    if (!await _portIsOurs(e, proc?.pid)) {
      if (proc != null || !await _moveWebUiPort('端口被别的程序占着')) return MoQbitStartResult.failed;
      e = (await endpoint())!;
    }
    final first = await _probe(e);
    if (first != null && proc != null && (_wrongPassword(first) || await _iniPortDiffers(e))) {
      final r = await _repairCredentials(inst, profile, proc.pid, e, why: first);
      if (r != null) return r;
    }
    if (first == null) {
      // 用这份 profile 的是以前的图形版：走 app/shutdown 让它正常退出，再用 nox 启动。
      // 只动用这份专用 profile 的那个进程，用户自己的那一份不碰。
      if (proc != null && _isOldGui(proc, inst) && canStart(inst)) {
        if (!await _shutdownAndWait(e, proc.pid)) return MoQbitStartResult.failed;
        proc = null;
      } else {
        await _fixRunning(e);
        await _syncPrefs(e);
        return MoQbitStartResult.ready;
      }
    }
    if (proc == null) {
      if (!canStart(inst)) return MoQbitStartResult.blockedInTest;
      await patchDedicatedIni();
      try {
        _startedPid = await apps.start(inst.exe, ['--profile=$profile', if (inst.isNox) '--confirm-legal-notice']);
      } catch (e) {
        debugPrint('[MoManagedQbit] 启动失败: $e');
        return MoQbitStartResult.failed;
      }
      // 第一次启动下载器：Windows 防火墙会弹框，摩多出一次提示条。
      if (!((await _prefs).getBool(firewallHintKey) ?? false) && !firewallHintPending) {
        firewallHintPending = true;
      }
    }
    starting = true;
    notifyListeners();
    try {
      final deadline = DateTime.now().add(startTimeout);
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(pollInterval);
        final k = await _probe(e);
        if (k == null) {
          await _fixRunning(e);
          await _syncPrefs(e);
          return MoQbitStartResult.ready;
        }
        // 刚启动的这一份不认密码（ini 被别处改过）：别再一直试（错 5 次它会封本机一小时），直接修
        if (_wrongPassword(k) && !_repairTried) {
          final pid = await apps.dedicatedQbitPid(profile);
          if (pid != null) {
            starting = false;
            final r = await _repairCredentials(inst, profile, pid, e, why: k);
            if (r != null) return r;
          }
        }
      }
      return MoQbitStartResult.timeout;
    } finally {
      starting = false;
    }
  }

  /// 自我修复：专用那一份下载器不认摩多存的密码（或 ini 里的 WebUI 端口和摩多记的不一样）。
  ///
  /// 起因：从另一份设置目录（比如另一个 %APPDATA%）跑 `Moduo.exe --start-downloader`，那边没有
  /// 端口和密码，[prepareDedicated] 就重新生成了一份写进 Documents 里真的 ini；用户自己的摩多拿着原来的密码，
  /// 每次打开都连错 5 次、被封一小时，管不了自己的下载器。
  ///
  /// 做法：
  /// 1. 不经 WebAPI 让它正常退出（[MoLocalApps.requestQuit]，WM_QUIT：照常存续传数据再退），最多等
  ///    [repairExitTimeout]；实在不退才结束进程（[repairKilled]，续传数据停在上一次保存，ini 里是 5 分钟一次）；
  /// 2. 改 ini：新的随机密码（存进 [secrets]），WebUI 端口和 BT 监听端口写回摩多自己记的那两个；别的不动；
  /// 3. 照常启动、连上，连上时 [_syncPrefs] 把摩多记着的设置整份送过去（被别处冲掉的设置也就回来了）。
  ///
  /// 只修摩多自己托管的这一份（用专用 profile 的那个进程），一次运行只试一次，测试配置下不让启动的不修。
  /// 返回 null 表示没修（照原来的路走）。
  Future<MoQbitStartResult?> _repairCredentials(MoQbitInstall inst, String profile, int pid, MoQbitEndpoint e,
      {required MoQbitErrorKind why}) async {
    if (_repairTried || !canStart(inst)) return null;
    _repairTried = true;
    debugPrint('[MoManagedQbit] 下载器不认存着的密码（${why.name}）或端口对不上：自己修');
    starting = true;
    notifyListeners();
    try {
      // 1. 正常退出
      var exited = !await apps.alive(pid);
      if (!exited) {
        final sent = await apps.requestQuit(pid);
        debugPrint('[MoManagedQbit] 修复：${sent ? '发了退出（WM_QUIT），等它存好续传数据自己退' : '退出没发出去'}');
        final sw = Stopwatch()..start();
        // 没发出去就不空等（等也不会退）：短短等一下，然后走最后一步
        final deadline = DateTime.now().add(sent ? repairExitTimeout : const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          if (!await apps.alive(pid)) {
            exited = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        debugPrint('[MoManagedQbit] 修复：${exited ? '${sw.elapsedMilliseconds} 毫秒正常退出' : '${sw.elapsedMilliseconds ~/ 1000} 秒没退'}');
      }
      if (!exited) {
        apps.kill(pid);
        for (var i = 0; i < 25 && await apps.alive(pid); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        if (await apps.alive(pid)) {
          debugPrint('[MoManagedQbit] 修复：结束进程也没停下，放弃');
          return MoQbitStartResult.failed;
        }
        repairKilled = true;
        debugPrint('[MoManagedQbit] 修复：结束了进程');
      }
      // 2. 改 ini：密码、两个端口
      final file = await _dedicatedIni();
      if (!await file.exists()) return MoQbitStartResult.failed;
      final password = MoQbitPassword.randomPassword();
      final hash = await MoQbitPassword.hashInBackground(password);
      final prefs = await _prefs;
      final ini = MoQbitIni.parse(await file.readAsString());
      final pw = moQbitPasswordIniValue(hash);
      for (final (section, prefix) in const [('Preferences', r'WebUI\'), ('WebUI', '')]) {
        ini
          ..set(section, '${prefix}Username', dedicatedUser)
          ..set(section, '${prefix}Password_PBKDF2', pw)
          ..set(section, '${prefix}Port', '${e.url.port}');
      }
      final bt = prefs.getInt(dedicatedBtPortKey);
      if (bt != null) ini.set('BitTorrent', r'Session\Port', '$bt');
      await file.writeAsString(ini.toString());
      await secrets.write(dedicatedPassSecret, password);
      // 3. 启动、连上
      await patchDedicatedIni();
      try {
        _startedPid = await apps.start(inst.exe, ['--profile=$profile', if (inst.isNox) '--confirm-legal-notice']);
      } catch (err) {
        debugPrint('[MoManagedQbit] 修复后启动失败: $err');
        return MoQbitStartResult.failed;
      }
      final deadline = DateTime.now().add(startTimeout);
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(pollInterval);
        if (await _probe(e) == null) {
          await _fixRunning(e);
          await _syncPrefs(e);
          repairedAt = DateTime.now();
          debugPrint('[MoManagedQbit] 修复好了：已重新连接下载器${repairKilled ? '（下载器是被结束的）' : ''}');
          return MoQbitStartResult.ready;
        }
      }
      return MoQbitStartResult.timeout;
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  /// 刚连上：把摩多记的设置送过去（没记过的先从下载器读一遍，见 [MoQbitPrefs.syncOnConnect]）。
  Future<void> _syncPrefs(MoQbitEndpoint e) async {
    final c = _client(e);
    try {
      await qbitPrefs.syncOnConnect(c);
    } finally {
      c.close();
    }
  }

  /// 连着下载器的一个客户端（设置页送改动用）；没在运行、连不上时 null。用完要 close。
  Future<MoQbitClient?> connectedClient() async {
    final e = await endpoint();
    if (e == null) return null;
    final c = _client(e);
    try {
      await c.connect();
      return c;
    } catch (_) {
      c.close();
      return null;
    }
  }

  /// 「重新启动」：让下载器正常退出，再启动（做种会断几秒，不确认）。
  Future<MoQbitStartResult> restart() async {
    starting = true;
    notifyListeners();
    try {
      await shutdownForExit();
    } finally {
      starting = false;
    }
    return ensureRunning();
  }

  /// 走 WebAPI 的 `app/shutdown`，等进程 [pid] 退出（上限 [exitTimeout]）。退了返回 true。
  Future<bool> _shutdownAndWait(MoQbitEndpoint e, int pid) async {
    final c = _client(e);
    try {
      await c.shutdownApp();
    } catch (err) {
      debugPrint('[MoManagedQbit] 让 qBittorrent 退出失败: $err');
    } finally {
      c.close();
    }
    final deadline = DateTime.now().add(exitTimeout);
    while (DateTime.now().isBefore(deadline)) {
      if (!await apps.alive(pid)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !await apps.alive(pid);
  }

  /// 摩多启动时：设置里开着「摩多启动时启动 qBittorrent」才启动。测试配置下没显式打开的自带 nox 不启动。
  Future<void> onAppStart() async {
    if (!await startOnLaunch()) return;
    final inst = await install();
    if (inst != null && !canStart(inst)) {
      lastStartResult = MoQbitStartResult.blockedInTest;
      notifyListeners();
      return;
    }
    await ensureRunning();
  }

  /// 摩多退出时（「退出」、关窗口不留后台、关机注销）：用专用 profile 的 qBittorrent 一定退出，
  /// 走 WebAPI 的 `app/shutdown` 让它正常保存，等它退完（上限 [exitTimeout]）。不管是不是这次启动的：
  /// 上次摩多异常退出留下、这次连上的那一份也一样（nox 只在摩多进程活着的时候运行）。用户自己的不动。
  /// 正常退出等不到时（命令行 `--stop-downloader`）：结束用专用 profile 的那一个进程。结束了返回 true。
  Future<bool> killDedicated() async {
    final pid = await apps.dedicatedQbitPid(await dedicatedProfile());
    if (pid == null) return true;
    apps.kill(pid);
    for (var i = 0; i < 25; i++) {
      if (!await apps.alive(pid)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !await apps.alive(pid);
  }

  Future<void> shutdownForExit() async {
    final pid = _startedPid ?? await apps.dedicatedQbitPid(await dedicatedProfile());
    if (pid == null) return;
    final e = await endpoint();
    if (e == null) return;
    await _shutdownAndWait(e, pid);
    _startedPid = null;
  }
}

/// 下载页用的连接来源：摩多专用的那一份（[MoManagedQbit]）。远程那条分支只为连接来源抽象留着，
/// 界面上已经没有入口，升级时也会落到专用的一份。
class MoSelectedQbitSource implements MoQbitConnectionSource {
  MoSelectedQbitSource(this.settings, this.managed);
  final MoDownloadsSettings settings;
  final MoManagedQbit managed;

  MoQbitMode _last = MoQbitMode.remote;

  @override
  String get kind => _last.name;

  @override
  bool get editable => _last == MoQbitMode.remote;

  @override
  Future<MoQbitEndpoint?> endpoint() async {
    _last = await managed.mode();
    if (_last == MoQbitMode.remote) return MoManualQbitSource(settings).endpoint();
    return managed.endpoint();
  }
}
