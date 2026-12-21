import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_install.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_manifest.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_process.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';

/// 反吸血测试用的假东西：不起真的 java、不连真的 PeerBanHelper 和下载器，压缩包是测试里现做的。

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

/// 现做一个 zip（deflate，带 crc，Windows 自带的 tar 也能解）。
Uint8List moTestZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var count = 0;
  void u16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
  files.forEach((name, data) {
    final n = utf8.encode(name);
    final isDir = name.endsWith('/');
    final comp = isDir ? <int>[] : ZLibEncoder(raw: true).convert(data);
    final method = isDir ? 0 : 8;
    final offset = out.length;
    final crc = _crc32(data);
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x800);
    u16(out, method);
    u32(out, 0);
    u32(out, crc);
    u32(out, comp.length);
    u32(out, data.length);
    u16(out, n.length);
    u16(out, 0);
    out.add(n);
    out.add(comp);
    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x800);
    u16(central, method);
    u32(central, 0);
    u32(central, crc);
    u32(central, comp.length);
    u32(central, data.length);
    u16(central, n.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(n);
    count++;
  });
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out.add(cd);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, count);
  u16(out, count);
  u32(out, cd.length);
  u32(out, cdOffset);
  u16(out, 0);
  return out.takeBytes();
}

/// 和 PeerBanHelper 自带模板同样写法（两格缩进）的小模板，只有摩多要改的键。
const moTestMainTemplate = '''config-version: 48
# 语言
language: default
logger:
  hide-finish-log: false
lookup:
  dns-reverse-lookup: false
btn:
  enabled: false
  submit: true
  app-id: "example-app-id"
  app-secret: "example-app-secret"
ip-database:
  auto-update: true
proxy:
  # 0 = 不使用代理
  setting: 0
  host: "127.0.0.1"
  port: 7890
stun:
  tcp-servers:
    - "stun.example:3478"
  udp-servers:
    - "stun.example:3478"
auto-stun:
  enabled: true
privacy:
  analytics: true
''';

const moTestProfileTemplate = '''config-version: 42
ban-duration: 1209600000
ignore-peers-from-addresses:
  - 127.0.0.0/8
module:
  peer-id-blacklist:
    enabled: true
    # 封禁时间，单位：毫秒，使用 default 则跟随全局设置
    ban-duration: 259200000
  client-name-blacklist:
    enabled: true
    ban-duration: 259200000
  progress-cheat-blocker:
    enabled: true
    minimum-size: 50000000
    maximum-difference: 0.1
    rewind-maximum-difference: 0.07
    block-excessive-clients: true
    excessive-threshold: 1.5
    ban-duration: 2592000000
    max-wait-duration: 30000
    # 设置为 -1 以禁用
    fast-pcb-test-percentage: 0.1
    fast-pcb-test-block-duration: 15000
  auto-range-ban:
    enabled: true
    ban-duration: 604800000
  multi-dialing-blocker:
    enabled: true
    ban-duration: 1296000000
  expression-engine:
    enabled: true
    ban-duration: default
  ip-address-blocker-rules:
    enabled: true
    ban-duration: 259200000
    rules:
      all-in-one:
        enabled: true
  active-monitoring:
    enabled: true
    traffic-sliding-capping:
      enabled: true
  idle-connection-dos-protection:
    enabled: false
    ban-duration: 900000
  anti-vampire:
    enabled: true
    ban-duration: 14400000
''';

/// 假的 PeerBanHelper 压缩包（jar 里有 git.properties 和两个模板）。
Uint8List moTestPbhZip(String version, {String top = 'PeerBanHelper/', bool withJre = false}) {
  final jar = moTestZip({
    'git.properties': utf8.encode('git.build.version=$version\n'),
    'config.yml': utf8.encode(moTestMainTemplate),
    'profile.yml': utf8.encode(moTestProfileTemplate),
  });
  return moTestZip({
    top: const [],
    '${top}PeerBanHelper.jar': jar,
    '${top}libraries/a.jar': utf8.encode('lib'),
    if (withJre) ...{
      '${top}jre/bin/java.exe': utf8.encode('java'),
      '${top}jre/release': utf8.encode('JAVA_VERSION="25.0.5"\n'),
    },
  });
}

/// 假的 Java 运行时压缩包。
Uint8List moTestJreZip(String version) => moTestZip({
      'jdk-$version-jre/': const [],
      'jdk-$version-jre/bin/java.exe': utf8.encode('java'),
      'jdk-$version-jre/release': utf8.encode('JAVA_VERSION="$version"\n'),
    });

/// 写好两个包，返回指向它们的清单（`file:` 地址）。
Future<MoPbhManifest> moTestManifest(Directory dir, {String pbh = '9.5.5', String jre = '25.0.5', String? notes}) async {
  final pz = File('${dir.path}${Platform.pathSeparator}PeerBanHelper_$pbh.zip');
  final jz = File('${dir.path}${Platform.pathSeparator}OpenJDK-jre-$jre.zip');
  await pz.writeAsBytes(moTestPbhZip(pbh));
  await jz.writeAsBytes(moTestJreZip(jre));
  MoPbhArtifact art(MoPbhArtifactKind k, String v, File f) => MoPbhArtifact(
        kind: k,
        version: v,
        urls: [Uri.file(f.path)],
        sha256: '${sha256.convert(f.readAsBytesSync())}',
        size: f.lengthSync(),
        notes: k == MoPbhArtifactKind.pbh ? notes : null,
        releasePage: Uri.parse('https://example.invalid/releases/$v'),
      );
  return MoPbhManifest(pbh: art(MoPbhArtifactKind.pbh, pbh, pz), jre: art(MoPbhArtifactKind.jre, jre, jz));
}

class MoTestManifestSource implements MoPbhManifestSource {
  MoTestManifestSource(this.manifest);
  MoPbhManifest manifest;
  bool fail = false;
  @override
  Future<MoPbhManifest> fetch() async {
    if (fail) throw const SocketException('down');
    return manifest;
  }
}

/// 假的 PeerBanHelper：启动、接口、封禁表都在内存里（重启后封禁还在，模拟它的库）。
class MoPbhLab {
  MoPbhLab(this.dataDir);
  String dataDir;
  String version = '9.5.5';
  final Set<String> bans = {};
  int banCounter = 0;
  bool healthy = true;
  String healthMessage = '';
  bool bootFails = false;
  bool exitOnStart = false;
  bool subFails = false;
  bool subEnabled = false;
  DateTime? subUpdated;
  final List<MoPbhAlert> alerts = [];
  final Map<String, bool> modules = {'progress-cheat-blocker': true};
  final List<List<String>> started = [];
  int ctrlC = 0;
  int kills = 0;
  bool ignoreCtrlC = false;
  final List<String> calls = [];
}

class MoFakePbhProc implements MoPbhProc {
  MoFakePbhProc(this.lab, this.pid) {
    if (lab.exitOnStart) {
      Future<void>.delayed(const Duration(milliseconds: 20), () => finish(1));
    } else if (!lab.bootFails) {
      Future<void>.delayed(const Duration(milliseconds: 20), () {
        if (!_exit.isCompleted) _ctl.add('[INFO] 启动完成，用时 2 秒');
      });
    }
  }
  final MoPbhLab lab;
  @override
  final int pid;
  final _ctl = StreamController<String>.broadcast();
  final _exit = Completer<int>();
  @override
  Stream<String> get lines => _ctl.stream;
  @override
  Future<int> get exitCode => _exit.future;
  void finish(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  void kill() {
    lab.kills++;
    finish(-1);
  }
}

class MoFakePbhHost implements MoPbhHost {
  MoFakePbhHost(this.lab);
  final MoPbhLab lab;
  var _pid = 4000;
  MoFakePbhProc? current;
  final List<int> jobbed = [];

  @override
  Future<MoPbhProc> start(String exe, List<String> args, {required String workingDirectory}) async {
    lab.started.add([exe, ...args]);
    return current = MoFakePbhProc(lab, ++_pid);
  }

  @override
  Future<bool> sendCtrlC(int pid) async {
    lab.ctrlC++;
    if (!lab.ignoreCtrlC && current?.pid == pid) current!.finish(130);
    return true;
  }

  @override
  void killWithModuo(int pid) => jobbed.add(pid);

  @override
  int? workingSet(int pid) => 412 * 1024 * 1024;

  @override
  Future<List<int>> leftovers(String dataDir) async => const [];

  @override
  Future<void> killPid(int pid) async {}
}

class MoFakePbhApi extends MoPbhApi {
  MoFakePbhApi(this.lab, int port, String token) : super(port: port, token: token);
  final MoPbhLab lab;

  @override
  Future<({String version, String dataDir})> status() async => (version: lab.version, dataDir: lab.dataDir);
  @override
  Future<bool> ready() async => true;
  @override
  Future<List<String>> downloaderIds() async => const ['moduo-qbit'];
  @override
  Future<({String status, String message})> downloaderStatus(String id) async =>
      (status: lab.healthy ? 'HEALTHY' : 'ERROR', message: lab.healthMessage);
  @override
  Future<MoPbhCounts> counts({required bool sentinelBanned, int sentinelBans = 0}) async =>
      MoPbhCounts(banned: lab.bans.length - (sentinelBanned ? 1 : 0), total: lab.banCounter);
  @override
  Future<MoPbhBanPage> bans({int page = 1, int pageSize = 50, String search = ''}) async {
    final all = [for (final b in lab.bans) if (b != moPbhSentinel && b.contains(search)) b];
    final items = all.skip((page - 1) * pageSize).take(pageSize).map((a) => MoPbhBan(
          address: a,
          client: a.endsWith('.2') ? '' : 'Xunlei 0019',
          module: 'com.ghostchu.peerbanhelper.module.impl.rule.ProgressCheatBlocker',
          unbanAt: DateTime(2026, 11, 20, 3, 20),
        ));
    return MoPbhBanPage(page: page, size: pageSize, total: all.length, items: items.toList());
  }

  @override
  Future<bool> sentinelBanned() async => lab.bans.contains(moPbhSentinel);
  @override
  Future<int> ban(List<String> addresses) async {
    lab.calls.add('ban ${addresses.join(',')}');
    lab.bans.addAll(addresses);
    return addresses.length;
  }

  @override
  Future<int> unban(List<String> addresses) async {
    lab.calls.add('unban ${addresses.join(',')}');
    if (addresses.contains('*')) {
      final n = lab.bans.length;
      lab.bans.clear();
      return n;
    }
    lab.bans.removeAll(addresses);
    return addresses.length;
  }

  @override
  Future<MoPbhSubRule?> subRule([String id = 'all-in-one']) async =>
      MoPbhSubRule(id: id, enabled: lab.subEnabled, lastUpdate: lab.subUpdated, count: lab.subUpdated == null ? 0 : 1204);
  @override
  Future<void> updateSubRule([String id = 'all-in-one']) async {
    lab.calls.add('sub update');
    if (lab.subFails) throw const MoPbhApiException(500, 'down');
  }

  @override
  Future<List<MoPbhAlert>> alerts() async => List.of(lab.alerts);
  @override
  Future<bool> moduleAvailable(String module) async => lab.modules[module] ?? false;
}

/// 假的下载器连接：记下送过去的设置和 API Key 请求。
class MoFakeQbitClient extends MoQbitClient {
  MoFakeQbitClient(this.sent) : super(baseUrl: Uri.parse('http://127.0.0.1:18180'), username: 'moduo', password: () async => 'p');
  final List<Map<String, Object?>> sent;
  static int rotations = 0;
  @override
  Future<void> setPreferences(Map<String, Object?> values) async => sent.add(values);
  @override
  Future<String> rotateApiKey() async {
    rotations++;
    return 'qbt_${'k' * 27}$rotations';
  }

  @override
  void close() {}
}

/// 假的自带下载器：只回答「在不在运行」和地址。
class MoFakeManaged extends MoManagedQbit {
  MoFakeManaged({bool ready = true}) {
    if (ready) lastStartResult = MoQbitStartResult.ready;
  }
  final List<Map<String, Object?>> sent = [];
  @override
  Future<MoQbitEndpoint?> endpoint() async =>
      MoQbitEndpoint(url: Uri.parse('http://127.0.0.1:18180'), username: 'moduo', password: () async => 'p');
  @override
  Future<MoQbitClient?> connectedClient() async =>
      lastStartResult == MoQbitStartResult.ready ? MoFakeQbitClient(sent) : null;
  void setReady(bool v) {
    lastStartResult = v ? MoQbitStartResult.ready : MoQbitStartResult.timeout;
    notifyListeners();
  }
}

/// 摆好状态的反吸血（界面测试和截图集用）：不起进程、不读写文件，动作只记下来。
class MoPosedAntiLeech extends MoAntiLeech {
  MoPosedAntiLeech({MoPbhManifest? manifest, this.page})
      : _m = manifest ?? MoBuiltinPbhManifest.manifest,
        super(secrets: MoSecretStore.memory(), testProfile: () => false) {
    loaded = true;
  }
  final MoPbhManifest _m;
  final calls = <String>[];
  MoPbhBanPage? page;
  MoAlImportCheck importResult = const MoAlImportCheck(kind: MoAlImportKind.verified, version: '9.5.5');

  /// 装好了 9.5.5 和 25.0.5。
  void posedInstalled({String pbh = '9.5.5'}) => installed = MoPbhInstalled(
        pbh: MoPbhInstalledPart(version: pbh, path: r'app\pbh-9.5.5\PeerBanHelper.jar'),
        jre: const MoPbhInstalledPart(version: '25.0.5', path: r'runtime\jre-25.0.5\bin\java.exe'),
      );

  void pose(void Function(MoPosedAntiLeech a) f) {
    f(this);
    notifyListeners();
  }

  @override
  Future<void> load() async {}
  @override
  Future<void> onAppStart() async {}
  @override
  Future<void> refreshDisk() async {}
  @override
  Future<MoPbhManifest> manifestForEnable() async => _m;
  @override
  Future<void> downloadAndEnable() async => calls.add('download');
  @override
  Future<void> enable() async => calls.add('enable');
  @override
  Future<void> disable() async => calls.add('disable');
  @override
  Future<void> retry() async => calls.add('retry');
  @override
  Future<void> retryInstall() async => calls.add('retryInstall');
  @override
  Future<void> deleteComponents() async => calls.add('delete');
  @override
  Future<void> updateSettings(MoPbhSettings next, {String? btnAppSecret}) async {
    calls.add('settings');
    settings = next;
    notifyListeners();
  }

  @override
  Future<void> checkUpdate() async => calls.add('check');
  @override
  Future<void> update() async => calls.add('update');
  @override
  Future<void> setAutoCheck(bool v) async {
    autoCheck = v;
    notifyListeners();
  }

  @override
  Future<MoPbhBanPage?> bans({int page = 1, int pageSize = 50, String search = ''}) async {
    final p = this.page;
    if (p == null) return null;
    final items = [for (final b in p.items) if (b.address.contains(search) || b.client.contains(search)) b];
    return MoPbhBanPage(page: page, size: pageSize, total: search.isEmpty ? p.total : items.length, items: items);
  }

  @override
  Future<void> unban(String address) async => calls.add('unban $address');
  @override
  Future<void> unbanAll() async => calls.add('unban *');
  @override
  Future<MoAlImportCheck> checkImport(List<String> files) async => importResult;
  @override
  Future<void> applyImport(MoAlImportCheck c) async => calls.add('import ${c.version}');
  @override
  Future<void> updateSubscription({bool quiet = false}) async => calls.add('sub update');
  @override
  Future<void> dismissAlert(MoPbhAlert a) async {
    calls.add('dismiss ${a.id}');
    alerts = [for (final x in alerts) if (x.id != a.id) x];
    notifyListeners();
  }
}
