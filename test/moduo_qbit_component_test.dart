import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/download/components/mo_component_manifest.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mo_pbh_fakes.dart' show moTestZip;

/// 下载器的单独更新（2026-11-18）。不起真的下载器：进程、连接、任务数都是假的；压缩包现做，清单用 `file:` 地址。

String _sep = Platform.pathSeparator;

/// 一个下载器压缩包：`qbittorrent-nox/` 下面是 exe 和 Qt，旁边 moduo-component.json 写版本。
List<int> _qbitZip(String? version, {bool exe = true, bool licenses = false, String top = 'qbittorrent-nox/'}) => moTestZip({
      '$top': const [],
      if (exe) '${top}qbittorrent-nox.exe': utf8.encode('nox $version'),
      '${top}Qt6Core.dll': utf8.encode('qt'),
      if (version != null) '${top}moduo-component.json': utf8.encode(jsonEncode({'name': 'qbittorrent-nox', 'version': version})),
      if (licenses) '${top}licenses/COPYING': utf8.encode('own license'),
    });

class _Manifest implements MoComponentManifestSource {
  _Manifest(this.qbit);
  MoComponentArtifact? qbit;
  bool fail = false;
  @override
  Future<MoComponentManifest> fetch() async {
    if (fail) throw const SocketException('down');
    final b = MoBuiltinComponentManifest.manifest;
    return MoComponentManifest(pbh: b.pbh, jre: b.jre, qbit: qbit);
  }
}

class _Prefs extends MoQbitPrefs {
  _Prefs() : super(secrets: MoSecretStore.memory(), testProfile: () => true);
  bool ok = true;
  int pushes = 0;
  @override
  Future<bool> pushAll(MoQbitClient c) async {
    pushes++;
    return ok;
  }
}

class _Client extends MoQbitClient {
  _Client(this.count) : super(baseUrl: Uri.parse('http://127.0.0.1:18180'), username: 'moduo', password: () async => 'p');
  final int Function() count;
  @override
  Future<List<MoQbitTorrent>> torrents({String? category, String? tag}) async =>
      [for (var i = 0; i < count(); i++) MoQbitTorrent.fromJson('h$i', const {})];
  @override
  void close() {}
}

/// [up] 为 true 时连得上的客户端（真的 MoManagedQbit 用）。
class _UpClient extends MoQbitClient {
  _UpClient(this.up) : super(baseUrl: Uri.parse('http://127.0.0.1:18180'), username: 'moduo', password: () async => 'p');
  final bool Function() up;
  @override
  Future<MoQbitVersion> connect() async {
    if (!up()) throw const MoQbitException(MoQbitErrorKind.unreachable);
    return const MoQbitVersion(app: 'v5.3.0', api: '2.11.2');
  }

  @override
  Future<void> setPreferences(Map<String, Object?> values) async {}
  @override
  Future<Map<String, Object?>> preferences() async => const {};
  @override
  void close() {}
}

/// 假的托管下载器：在不在运行、任务数、启动用了哪个程序，都记下来。
class _Managed extends MoManagedQbit {
  _Managed(MoLocalApps apps, this.prefs) : super(apps: apps, secrets: MoSecretStore.memory(), testProfile: () => false);
  final _Prefs prefs;
  late MoQbitComponent comp;
  bool running = true;
  int tasks = 3;

  /// 新版本起来以后报几个任务（null 时和原来一样）。
  int? tasksAfterStart;
  MoQbitStartResult startWith = MoQbitStartResult.ready;
  final log = <String>[];

  @override
  MoQbitComponent get component => comp;
  @override
  MoQbitPrefs get qbitPrefs => prefs;
  @override
  Future<bool> processRunning() async => running;
  @override
  Future<MoQbitClient?> connectedClient() async => running ? _Client(() => tasks) : null;
  @override
  Future<void> shutdownForExit() async {
    log.add('shutdown');
    running = false;
  }

  @override
  Future<MoQbitStartResult> ensureRunning() async {
    final exe = (await install())!.exe;
    final installed = exe.contains('${_sep}qbt-');
    log.add('start ${installed ? exe.split(_sep).reversed.elementAt(1) : 'bundled'}');
    lastStartResult = startWith;
    if (startWith == MoQbitStartResult.ready) {
      running = true;
      if (tasksAfterStart != null && installed) tasks = tasksAfterStart!;
    }
    return startWith;
  }

  @override
  void setUpdating(bool v) {
    log.add('updating $v');
    super.setUpdating(v);
  }
}

void main() {
  late Directory tmp;
  late String bundled;
  late String bin;
  late _Manifest manifest;
  late _Managed managed;
  late MoQbitComponent qc;

  Future<File> writeZip(String name, List<int> bytes) async => File('${tmp.path}$_sep$name')..writeAsBytesSync(bytes);

  MoComponentArtifact art(File f, String version, {String? notes}) => MoComponentArtifact(
        version: version,
        urls: [Uri.file(f.path)],
        sha256: '${sha256.convert(f.readAsBytesSync())}',
        size: f.lengthSync(),
        notes: notes,
        releasePage: Uri.parse('https://example.invalid/qbt/$version'),
      );

  MoQbitComponent make() {
    final c = MoQbitComponent(
      managed: managed,
      manifest: manifest,
      binDir: () async => bin,
      testProfile: () => true,
      selfCheckTimeout: const Duration(milliseconds: 300),
    );
    managed.comp = c;
    return c;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('moduo-qbt-comp');
    bundled = '${tmp.path}${_sep}app${_sep}qbittorrent-nox';
    bin = '${tmp.path}${_sep}local${_sep}components${_sep}qbittorrent';
    await File('$bundled${_sep}qbittorrent-nox.exe').create(recursive: true);
    await File('$bundled${_sep}blank-ui${_sep}public${_sep}index.html').create(recursive: true);
    await File('$bundled${_sep}licenses${_sep}COPYING').create(recursive: true);
    manifest = _Manifest(const MoComponentArtifact(version: '5.3.0', urls: [], sha256: '', size: 0));
    managed = _Managed(MoLocalApps(bundledDir: bundled), _Prefs());
    qc = make();
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('清单：随摩多带的一份里下载器只有随包带的 5.3.0（不用下载）；旧格式的清单没有这一项', () {
    final q = MoBuiltinComponentManifest.manifest.qbit!;
    expect([q.version, q.downloadable], [moBundledQbitVersion, false]);
    final old = MoComponentManifest.fromJson({
      'pbh': MoBuiltinComponentManifest.manifest.pbh.toJson(),
      'jre': MoBuiltinComponentManifest.manifest.jre.toJson(),
    });
    expect(old.qbit, isNull);
    final j = MoComponentManifest.fromJson({
      ...old.toJson(),
      'qbit': {'version': '5.3.1', 'urls': ['https://example.invalid/q.zip'], 'sha256': 'AB', 'size': 9, 'notes': ' 修了一处 '},
    });
    expect([j.qbit!.version, j.qbit!.sha256, j.qbit!.notes, j.qbit!.downloadable], ['5.3.1', 'ab', '修了一处', true]);
  });

  test('认包：exe 在哪一层、moduo-component.json 的版本；没有 exe、不是 zip 的不认', () async {
    final a = (await moInspectQbitPackage((await writeZip('a.zip', _qbitZip('5.3.1'))).path))!;
    expect([a.prefix, a.version], ['qbittorrent-nox/', '5.3.1']);
    final root = (await moInspectQbitPackage((await writeZip('r.zip', _qbitZip('5.3.2', top: ''))).path))!;
    expect([root.prefix, root.version], ['', '5.3.2']);
    final noMeta = (await moInspectQbitPackage((await writeZip('n.zip', _qbitZip(null))).path))!;
    expect(noMeta.version, isNull);
    expect(await moInspectQbitPackage((await writeZip('x.zip', _qbitZip('5.3.1', exe: false))).path), isNull);
    final txt = File('${tmp.path}${_sep}t.zip')..writeAsStringSync('hello');
    expect(await moInspectQbitPackage(txt.path), isNull);
  });

  test('启动用哪一份：没装过用随摩多带的；装了更新的用它；不比随摩多带的新的删掉', () async {
    await qc.load();
    expect(qc.activeVersion, '5.3.0');
    expect(qc.activeInstall(managed.apps)!.exe, '$bundled${_sep}qbittorrent-nox.exe');

    final p = await qc.paths();
    Future<void> put(String v) async {
      await File('${p.dirOf(v)}${_sep}qbittorrent-nox.exe').create(recursive: true);
      await MoQbitInstalled(version: v, dir: p.dirOf(v).substring(bin.length + 1), checked: true).write(p);
    }

    await put('5.3.1');
    final c2 = make();
    await c2.load();
    expect(c2.activeVersion, '5.3.1');
    expect(c2.activeInstall(managed.apps)!.exe, '${p.dirOf('5.3.1')}${_sep}qbittorrent-nox.exe');

    // 摩多本体升级以后随包带的更新了：装着的旧版本不再用，删掉。
    await put('5.2.9');
    final c3 = make();
    await c3.load();
    expect(c3.activeVersion, '5.3.0');
    expect(c3.installed, isNull);
    expect(File(p.installed).existsSync(), isFalse);
    expect(Directory(p.appDir).listSync(), isEmpty);
  });

  test('检查更新：清单里只有随包带的版本时已是最新；有更新的、能下载的版本时「有新版本」和「有更新」', () async {
    await qc.load();
    await qc.checkUpdate();
    expect(qc.updatePhase, MoComponentUpdatePhase.idle);
    expect(qc.lastCheck, isNotNull);
    expect(qc.navTrailing, isNull);

    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1', notes: '修了一处');
    await qc.checkUpdate();
    expect(qc.updatePhase, MoComponentUpdatePhase.available);
    expect([qc.latest!.version, qc.latest!.notes], ['5.3.1', '修了一处']);
    expect(qc.navTrailing, MoQbitUpdateText.navUpdate);

    manifest.fail = true;
    await qc.checkUpdate();
    expect(qc.updatePhase, MoComponentUpdatePhase.checkFailed);
  });

  test('更新成了：正常退出 → 换上 → 启动 → 自检（任务数、设置送得过去）；空白网页和许可证跟着走', () async {
    await qc.load();
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    expect(qc.updatePhase, MoComponentUpdatePhase.idle, reason: qc.updateFailedVersion);
    expect(qc.activeVersion, '5.3.1');
    expect(qc.installed!.checked, isTrue);
    expect(qc.justUpdatedTo, '5.3.1');
    expect(managed.log, ['updating true', 'shutdown', 'start qbt-5.3.1', 'updating false']);
    expect(managed.prefs.pushes, 1);
    final p = await qc.paths();
    final dir = p.dirOf('5.3.1');
    expect(File('$dir${_sep}blank-ui${_sep}public${_sep}index.html').existsSync(), isTrue);
    expect(File('$dir${_sep}licenses${_sep}COPYING').existsSync(), isTrue);
    expect(File('$dir${_sep}moduo-component.json').existsSync(), isTrue);
    // 下载的包用完删掉。
    expect(Directory(p.downloads).listSync(), isEmpty);
    // 再启动一次摩多：还是用 5.3.1。
    final again = make();
    await again.load();
    expect(again.activeVersion, '5.3.1');
  });

  test('包里自带许可证时用包里的', () async {
    await qc.load();
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1', licenses: true)), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    final p = await qc.paths();
    expect(File('${p.dirOf('5.3.1')}${_sep}licenses${_sep}COPYING').readAsStringSync(), 'own license');
  });

  test('自检不过（任务数对不上）：换回原来的版本并启动，「更新失败」，新版本的目录删掉', () async {
    await qc.load();
    managed.tasksAfterStart = 1;
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    expect(qc.updatePhase, MoComponentUpdatePhase.failed);
    expect(qc.updateFailedVersion, '5.3.1');
    expect(qc.activeVersion, '5.3.0');
    expect(managed.log, ['updating true', 'shutdown', 'start qbt-5.3.1', 'shutdown', 'updating false', 'start bundled']);
    final p = await qc.paths();
    expect(File(p.installed).existsSync(), isFalse);
    expect(Directory(p.appDir).listSync(), isEmpty);
    expect(managed.updating, isFalse);
  });

  test('新版本起不来、设置送不过去：都换回', () async {
    await qc.load();
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    managed.startWith = MoQbitStartResult.timeout;
    await qc.checkUpdate();
    await qc.update();
    expect([qc.updatePhase, qc.activeVersion], [MoComponentUpdatePhase.failed, '5.3.0']);

    managed.startWith = MoQbitStartResult.ready;
    managed.running = true;
    managed.prefs.ok = false;
    await qc.checkUpdate();
    await qc.update();
    expect([qc.updatePhase, qc.activeVersion], [MoComponentUpdatePhase.failed, '5.3.0']);
  });

  test('包里写的版本和清单对不上：不换，「更新失败」', () async {
    await qc.load();
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.9')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    expect([qc.updatePhase, qc.activeVersion], [MoComponentUpdatePhase.failed, '5.3.0']);
    expect(managed.log, isEmpty);
  });

  test('下载器没在运行：只换上，不启动；取消下载回到「有新版本」', () async {
    await qc.load();
    managed.running = false;
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    expect(qc.activeVersion, '5.3.1');
    expect(qc.installed!.checked, isFalse);
    expect(qc.activeUnchecked, isTrue);
    expect(managed.log, ['updating true', 'updating false']);

    // 取消：已经下的留着。
    manifest.qbit = art(await writeZip('q2.zip', _qbitZip('5.3.2')), '5.3.2');
    await qc.checkUpdate();
    final f = qc.update();
    qc.cancelDownload();
    await f;
    expect(qc.updatePhase, MoComponentUpdatePhase.available);
  });

  test('没自检过的版本启动失败：换回随摩多带的那一份（失败记成「更新失败」）', () async {
    await qc.load();
    managed.running = false;
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    await qc.dropUnchecked();
    expect(qc.activeVersion, '5.3.0');
    expect([qc.updatePhase, qc.updateFailedVersion], [MoComponentUpdatePhase.failed, '5.3.1']);
    final p = await qc.paths();
    expect(Directory(p.appDir).listSync(), isEmpty);
  });

  test('托管下载器：换上的版本没自检过、启动失败时自动换回随摩多带的再启动；正常起来了就记成自检过', () async {
    // 先在下载器没运行时换上 5.3.1（没自检过）。
    await qc.load();
    managed.running = false;
    manifest.qbit = art(await writeZip('q.zip', _qbitZip('5.3.1')), '5.3.1');
    await qc.checkUpdate();
    await qc.update();
    expect(qc.activeUnchecked, isTrue);

    // 真的 MoManagedQbit：5.3.1 起不来（程序退了），随摩多带的能起来。
    final started = <String>[];
    var bundledUp = false;
    MoManagedQbit? real;
    final apps = MoLocalApps(
      bundledDir: bundled,
      processes: (_) async => const [],
      alive: (_) async => false,
      start: (exe, args) async {
        started.add(exe.contains('${_sep}qbt-') ? '5.3.1' : 'bundled');
        if (exe.contains('${_sep}qbt-')) throw const ProcessException('nox', [], 'exited');
        bundledUp = true;
        return 4242;
      },
    );
    real = MoManagedQbit(
      apps: apps,
      secrets: MoSecretStore.memory(),
      dataDir: () async => Directory('${tmp.path}${_sep}data'),
      qbitPrefs: managed.prefs,
      component: qc,
      testProfile: () => false,
      pollInterval: const Duration(milliseconds: 10),
      startTimeout: const Duration(seconds: 2),
      clientFactory: (url, user, pass) => _UpClient(() => bundledUp),
    );
    final r = await real.ensureRunning();
    expect(r, MoQbitStartResult.ready);
    expect(started, ['5.3.1', 'bundled']);
    expect(qc.activeVersion, '5.3.0');
    expect([qc.updatePhase, qc.updateFailedVersion], [MoComponentUpdatePhase.failed, '5.3.1']);

    // 正常起来的没自检过的版本：记成自检过。
    final p = await qc.paths();
    await File('${p.dirOf('5.3.2')}${_sep}qbittorrent-nox.exe').create(recursive: true);
    await MoQbitInstalled(version: '5.3.2', dir: p.dirOf('5.3.2').substring(bin.length + 1)).write(p);
    await qc.load();
    expect(qc.activeUnchecked, isTrue);
    final ok = MoManagedQbit(
      apps: MoLocalApps(bundledDir: bundled, processes: (_) async => const [], alive: (_) async => false, start: (exe, args) async {
        bundledUp = true;
        return 1;
      }),
      secrets: MoSecretStore.memory(),
      dataDir: () async => Directory('${tmp.path}${_sep}data2'),
      qbitPrefs: managed.prefs,
      component: qc,
      testProfile: () => false,
      pollInterval: const Duration(milliseconds: 10),
      clientFactory: (url, user, pass) => _UpClient(() => true),
    );
    expect(await ok.ensureRunning(), MoQbitStartResult.ready);
    expect([qc.activeVersion, qc.activeUnchecked], ['5.3.2', false]);
  });

  test('导入：验证过的、没验证过的、旧的、一样的、不是下载器的', () async {
    await qc.load();
    final good = await writeZip('good.zip', _qbitZip('5.3.1'));
    manifest.qbit = art(good, '5.3.1');
    expect((await qc.checkImport([good.path])).kind, MoQbitImportKind.verified);
    final other = await writeZip('other.zip', _qbitZip('5.3.2'));
    expect((await qc.checkImport([other.path])).kind, MoQbitImportKind.unverified);
    expect((await qc.checkImport([(await writeZip('old.zip', _qbitZip('5.2.0'))).path])).kind, MoQbitImportKind.older);
    expect((await qc.checkImport([(await writeZip('same.zip', _qbitZip('5.3.0'))).path])).kind, MoQbitImportKind.same);
    expect((await qc.checkImport([(await writeZip('no.zip', _qbitZip(null))).path])).kind, MoQbitImportKind.notQbit);
    expect((await qc.checkImport([(await writeZip('pbh.zip', moTestZip({'a.txt': [1]}))).path])).kind, MoQbitImportKind.notQbit);

    final c = await qc.checkImport([other.path]);
    await qc.applyImport(c);
    expect(qc.activeVersion, '5.3.2');
    expect(qc.installed!.verified, isFalse);
    expect(managed.log, ['updating true', 'shutdown', 'start qbt-5.3.2', 'updating false']);
  });
}
