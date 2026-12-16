import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_port_table.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_ini.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 托管模式（只用随摩多带的 qbittorrent-nox）。不启动、不修改、不结束这台电脑上
/// 真的 qBittorrent / PeerBanHelper，也不读它们的配置：进程列表是假的；「qbittorrent-nox.exe」和
/// 「qbittorrent.exe」都是 `tool/fake_qbittorrent_exe.dart`（用 Flutter 自带的 dart 跑），配置文件在临时目录里。

/// Flutter 自带的 dart（flutter_tester 在 bin/cache/artifacts/... 下面）。
String _dart() {
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    final candidate = File('${dir.path}/dart-sdk/bin/dart.exe');
    if (candidate.existsSync()) return candidate.path;
    dir = dir.parent;
  }
  return 'dart';
}

class _Lab {
  _Lab(this.root);
  final Directory root;
  final List<({Process process, MoProcessInfo info})> running = [];
  final List<(String, List<String>)> started = [];
  final List<MoProcessInfo> userProcesses = [];

  /// 随摩多带的 nox 所在的文件夹（假的）。
  String get bundledDir => '${root.path}${Platform.pathSeparator}bin${Platform.pathSeparator}qbittorrent-nox';
  String get noxExe => '$bundledDir${Platform.pathSeparator}qbittorrent-nox.exe';

  /// 以前用户自己装的图形版（假的）。
  String get guiExe => '${root.path}${Platform.pathSeparator}gui${Platform.pathSeparator}qbittorrent.exe';

  /// 测试配置里指定的程序（假的 qbittorrent.exe）。
  String get fakeExe => '${root.path}${Platform.pathSeparator}fake${Platform.pathSeparator}qbittorrent.exe';

  Future<void> install({bool nox = true, bool blankUi = true}) async {
    if (nox) await File(noxExe).create(recursive: true);
    if (blankUi) await File('$bundledDir/blank-ui/public/index.html').create(recursive: true);
    await File(guiExe).create(recursive: true);
    await File(fakeExe).create(recursive: true);
  }

  MoLocalApps apps({Future<bool> Function(int pid)? requestQuit, void Function(int pid)? kill}) => MoLocalApps(
        requestQuit: requestQuit ?? (pid) async => false,
        kill: kill ?? (pid) => stopFake(pid),
        reg: (args) async => '',
        environment: {
          'APPDATA': '${root.path}/appdata',
          'LOCALAPPDATA': '${root.path}/localappdata',
          'ProgramFiles': '${root.path}/pf',
        },
        bundledDir: bundledDir,
        processes: (spec) async {
          final names = spec.toLowerCase().split(';');
          return [
            ...userProcesses.where((p) => names.contains(p.name.toLowerCase())),
            for (final r in running)
              if (names.contains(r.info.name.toLowerCase())) r.info,
          ];
        },
        alive: (pid) async => running.any((r) => r.info.pid == pid),
        start: (exe, args) async {
          started.add((exe, args));
          final name = exe.replaceAll('/', r'\').split(r'\').last.toLowerCase();
          if (name != 'qbittorrent.exe' && name != 'qbittorrent-nox.exe') return 0;
          final p = await Process.start(_dart(), ['tool/fake_qbittorrent_exe.dart', ...args]);
          final info = MoProcessInfo(pid: p.pid, name: name, path: exe, commandLine: '"$exe" ${args.join(' ')}');
          final entry = (process: p, info: info);
          running.add(entry);
          unawaited(p.exitCode.then((_) => running.remove(entry)));
          p.stdout.drain<void>();
          p.stderr.drain<void>();
          return p.pid;
        },
      );

  /// 结束一个假的下载器（不碰别的进程号）。
  void stopFake(int pid) {
    for (final r in [...running]) {
      if (r.info.pid == pid) r.process.kill();
    }
  }

  Future<void> killAll() async {
    for (final r in [...running]) {
      r.process.kill();
      await r.process.exitCode;
    }
  }
}

/// 记下 `setPreferences` 的客户端（只有补漏会调）。
class _RecClient extends MoQbitClient {
  _RecClient(Uri url, String user, Future<String> Function() pass, this.log)
      : super(baseUrl: url, username: user, password: pass, timeout: const Duration(seconds: 3));
  final List<Map<String, Object?>> log;

  @override
  Future<void> setPreferences(Map<String, Object?> values) async {
    log.add(values);
    await super.setPreferences(values);
  }
}

/// 旧版写的专用 ini：去掉 [WebUI] 节、文件关联、续传间隔、查对端国家那几行，队列是 qBittorrent
/// 首次启动时按老用户写的 true。
String _oldStyleIni(String fresh) {
  final out = <String>[];
  var skip = false;
  for (final line in fresh.split('\r\n')) {
    if (line.startsWith('[')) skip = line == '[WebUI]';
    if (skip ||
        line.contains('NeverCheckFileAssocation') ||
        line.contains('SaveResumeDataInterval') ||
        line.contains('ResolvePeerCountries')) {
      continue;
    }
    out.add(line.replaceAll('QueueingSystemEnabled=false', 'QueueingSystemEnabled=true'));
  }
  return out.join('\r\n');
}

void main() {
  late Directory root;
  late _Lab lab;
  late MoSecretStore secrets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('mo_managed');
    lab = _Lab(root);
    secrets = MoSecretStore.memory();
  });

  tearDown(() async {
    await lab.killAll();
    await root.delete(recursive: true);
  });

  MoManagedQbit managed({
    Duration timeout = const Duration(seconds: 30),
    bool testProfile = false,
    bool bundledInTest = false,
    MoQbitClient Function(Uri, String, Future<String> Function())? clientFactory,
    MoLocalApps? apps,
    Duration repairExitTimeout = const Duration(minutes: 2),
  }) =>
      MoManagedQbit(
        apps: apps ?? lab.apps(),
        repairExitTimeout: repairExitTimeout,
        secrets: secrets,
        dataDir: () async => Directory('${root.path}/moduo'),
        startTimeout: timeout,
        pollInterval: const Duration(milliseconds: 200),
        testProfile: () => testProfile,
        bundledAllowedInTest: () => bundledInTest,
        clientFactory: clientFactory,
        qbitPrefs: MoQbitPrefs(secrets: secrets, testProfile: () => testProfile),
      );

  Future<File> iniOf(MoManagedQbit m) async => File('${await m.dedicatedProfile()}/qBittorrent/config/qBittorrent.ini');

  group('自带的 qbittorrent-nox', () {
    test('首次启动：写好 ini（续传 5 分钟、不查对端国家、空白网页界面），带 --profile 和 --confirm-legal-notice 启动 nox', () async {
      await lab.install();
      final m = managed();
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      final profile = await m.dedicatedProfile();
      expect(lab.started.single.$1, lab.noxExe);
      expect(lab.started.single.$2, ['--profile=$profile', '--confirm-legal-notice']);
      expect(m.startedPid, isNotNull);
      final ini = MoQbitIni.parse(await (await iniOf(m)).readAsString());
      expect(ini.get('BitTorrent', r'Session\SaveResumeDataInterval'), '5');
      expect(ini.get('Preferences', r'Connection\ResolvePeerCountries'), 'false');
      expect(ini.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(ini.get('WebUI', 'AlternativeUIEnabled'), 'true');
      expect(ini.get('WebUI', 'RootFolder'), '"${'${lab.bundledDir}/blank-ui'.replaceAll(r'\', '/')}"');
      // 正式配置不改监听网卡（BT 要能被连入）。
      expect(ini.get('BitTorrent', r'Session\InterfaceAddress'), isNull);
      final e = (await m.endpoint())!;
      expect(e.isLocal, isTrue);
      final prefs = await SharedPreferences.getInstance();
      final pass = await secrets.read(MoManagedQbit.dedicatedPassSecret);
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains(pass!)), reason: k);
      }
      // 再调一次：已经在运行，不再启动第二个。
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(lab.started, hasLength(1));
    });

    // 从另一份设置目录（另一个 %APPDATA%）起过下载器，Documents 里真的 ini 被换了密码和 BT 端口；用户的摩多拿着原来的密码，
    // 每次打开连错 5 次、被封一小时。摩多自己修：正常退出（WM_QUIT）→ 写回密码和自己记的两个端口 → 重新启动、连上。
    group('下载器不认存着的密码：自我修复', () {
      Future<(MoManagedQbit, List<int>)> broken({bool exits = true, Duration repairExit = const Duration(minutes: 2),
          Duration timeout = const Duration(seconds: 30)}) async {
        await lab.install();
        expect(await managed().ensureRunning(), MoQbitStartResult.ready);
        final prefs = await SharedPreferences.getInstance();
        // 摩多自己记的 BT 端口（ini 里的被别处换掉了）
        await prefs.setInt(MoManagedQbit.dedicatedBtPortKey, 46062);
        // 别处换了 ini 里的密码：摩多存的这个下载器不认
        await secrets.write(MoManagedQbit.dedicatedPassSecret, 'not-the-one-in-ini');
        final quits = <int>[];
        final m = managed(
          timeout: timeout,
          repairExitTimeout: repairExit,
          apps: lab.apps(requestQuit: (pid) async {
            quits.add(pid);
            if (exits) lab.stopFake(pid);
            return true;
          }),
        );
        return (m, quits);
      }

      test('正常退出、写回密码和两个端口、重新启动连上；下载页据此说一句', () async {
        final (m, quits) = await broken();
        expect(await m.ensureRunning(), MoQbitStartResult.ready);
        expect(quits, hasLength(1), reason: '先让它自己退（WM_QUIT），不经 WebAPI');
        expect(lab.started, hasLength(2), reason: '原来那一次，加修好后重新启动的一次');
        expect(m.repairedAt, isNotNull);
        expect(m.repairKilled, isFalse);
        expect(await secrets.read(MoManagedQbit.dedicatedPassSecret), isNot('not-the-one-in-ini'));
        final ini = MoQbitIni.parse(await (await iniOf(m)).readAsString());
        final port = (await m.endpoint())!.url.port;
        expect(ini.get('BitTorrent', r'Session\Port'), '46062', reason: 'BT 端口回到摩多自己记的');
        expect(ini.get('Preferences', r'WebUI\Port'), '$port');
        expect(ini.get('WebUI', 'Port'), '$port');
        expect(ini.get('BitTorrent', r'Session\SaveResumeDataInterval'), '5', reason: '别的键照旧');
        final c = await m.connectedClient();
        expect(c, isNotNull, reason: '新密码连得上');
        c!.close();
        // 关摩多：照常走 WebAPI 让它退
        await m.shutdownForExit();
        expect(lab.running, isEmpty);
      });

      test('等不到它自己退：等满上限才结束进程，记下来', () async {
        final (m, quits) = await broken(exits: false, repairExit: const Duration(seconds: 1));
        expect(await m.ensureRunning(), MoQbitStartResult.ready);
        expect(quits, hasLength(1));
        expect(m.repairKilled, isTrue);
        expect(m.repairedAt, isNotNull);
      });

      test('退出消息没发出去：不空等 2 分钟，几秒后就结束进程', () async {
        await lab.install();
        expect(await managed().ensureRunning(), MoQbitStartResult.ready);
        await secrets.write(MoManagedQbit.dedicatedPassSecret, 'not-the-one-in-ini');
        final m = managed(apps: lab.apps(requestQuit: (pid) async => false));
        final sw = Stopwatch()..start();
        expect(await m.ensureRunning(), MoQbitStartResult.ready);
        expect(sw.elapsed, lessThan(const Duration(seconds: 40)));
        expect(m.repairKilled, isTrue);
      });

      test('一次运行只修一次：修好以后又坏了，不再动它', () async {
        final (m, quits) = await broken(timeout: const Duration(seconds: 2));
        expect(await m.ensureRunning(), MoQbitStartResult.ready);
        await secrets.write(MoManagedQbit.dedicatedPassSecret, 'broken-again');
        expect(await m.ensureRunning(), isNot(MoQbitStartResult.ready));
        expect(quits, hasLength(1));
      });

      test('测试配置下不让启动自带的：不修（不让它退）', () async {
        await lab.install();
        // 正式配置下先起好一份，再换成测试配置的摩多去连
        expect(await managed().ensureRunning(), MoQbitStartResult.ready);
        await secrets.write(MoManagedQbit.dedicatedPassSecret, 'not-the-one-in-ini');
        final quits = <int>[];
        final m = managed(
          testProfile: true,
          timeout: const Duration(seconds: 2),
          apps: lab.apps(requestQuit: (pid) async {
            quits.add(pid);
            return true;
          }),
        );
        expect(await m.ensureRunning(), isNot(MoQbitStartResult.ready));
        expect(quits, isEmpty);
        expect(m.repairedAt, isNull);
      });
    });

    test('下载组件缺失：不启动任何程序，下载页是「下载组件缺失」不是「没有在运行」；不去找用户装的 qBittorrent', () async {
      await lab.install(nox: false);
      await File('${root.path}/pf/qBittorrent/qbittorrent.exe').create(recursive: true);
      final m = managed();
      expect(await m.install(), isNull);
      expect(await m.ensureRunning(), MoQbitStartResult.componentMissing);
      await m.onAppStart();
      expect(lab.started, isEmpty);
      final d = MoDownloads(settings: MoDownloadsSettings(secrets: secrets), managed: m, store: () async => throw StateError('no library'));
      addTearDown(d.dispose);
      await d.load();
      for (var i = 0; i < 50 && !d.managedMissing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(d.managedMissing, isTrue);
      expect(d.managedNotRunning, isFalse);
    });

    test('测试配置：自带的 nox 不自动启动，显式打开（MODUO_QBIT_BUNDLED=1）才启动，而且只绑 127.0.0.1、关 DHT 等', () async {
      await lab.install();
      final m = managed(testProfile: true, timeout: const Duration(seconds: 2));
      final inst = await m.install();
      expect(inst!.exe, lab.noxExe);
      expect(m.canStart(inst), isFalse);
      await m.onAppStart();
      expect(m.lastStartResult, MoQbitStartResult.blockedInTest);
      expect(await m.ensureRunning(), MoQbitStartResult.blockedInTest);
      expect(lab.started, isEmpty);

      final allowed = managed(testProfile: true, bundledInTest: true);
      expect(await allowed.ensureRunning(), MoQbitStartResult.ready);
      expect(lab.started.single.$1, lab.noxExe);
      final ini = MoQbitIni.parse(await (await iniOf(allowed)).readAsString());
      expect(ini.get('BitTorrent', r'Session\InterfaceAddress'), '127.0.0.1');
      expect(ini.get('BitTorrent', r'Session\DHTEnabled'), 'false');
      expect(ini.get('BitTorrent', r'Session\LSDEnabled'), 'false');
      expect(ini.get('BitTorrent', r'Session\PeXEnabled'), 'false');
      expect(ini.get('Network', 'PortForwardingEnabled'), 'false');
    });

    // 测试配置的下载器端口和正式配置分开一段，永远不连到正式配置的端口上（测试配置连错 5 次会把本机封掉）。
    group('测试配置的端口', () {
      tearDown(() => MoManagedQbit.listenerPidsOf = moTcpListenerPids);

      test('测试配置从 ${MoManagedQbit.testWebUiPortBase} 起挑，正式配置从 ${MoManagedQbit.defaultWebUiPortBase} 起，两段不重叠', () async {
        await lab.install();
        final t = managed(testProfile: true, bundledInTest: true);
        expect(await t.ensureRunning(), MoQbitStartResult.ready);
        final port = (await t.endpoint())!.url.port;
        expect(port, greaterThanOrEqualTo(MoManagedQbit.testWebUiPortBase));
        expect(MoManagedQbit.inDefaultWebUiRange(port), isFalse);
        expect(MoManagedQbit.defaultWebUiPortBase + MoManagedQbit.webUiPortSpan, lessThanOrEqualTo(MoManagedQbit.testWebUiPortBase));
      });

      test('以前的测试配置记着正式那一段的端口：下次准备时搬到测试那一段（ini 两节一起改）', () async {
        await lab.install();
        final t = managed(testProfile: true, bundledInTest: true);
        await t.prepareDedicated();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(MoManagedQbit.dedicatedPortKey, 18181);
        final f = await iniOf(t);
        final ini = MoQbitIni.parse(await f.readAsString())
          ..set('Preferences', r'WebUI\Port', '18181')
          ..set('WebUI', 'Port', '18181');
        await f.writeAsString(ini.toString());
        expect(await t.ensureRunning(), MoQbitStartResult.ready);
        final port = prefs.getInt(MoManagedQbit.dedicatedPortKey)!;
        expect(MoManagedQbit.inDefaultWebUiRange(port), isFalse);
        final after = MoQbitIni.parse(await f.readAsString());
        expect(after.get('Preferences', r'WebUI\Port'), '$port');
        expect(after.get('WebUI', 'Port'), '$port');
      });

      test('端口上是别的程序（不是自己这份 profile 起的）：不连，换个端口起自己的', () async {
        await lab.install();
        final t = managed(testProfile: true, bundledInTest: true);
        await t.prepareDedicated();
        final first = (await t.endpoint())!.url.port;
        // 假装 first 上监听的是别人（进程号 4242），别的端口照真的看（假下载器自己的进程号在里面）
        MoManagedQbit.listenerPidsOf = (port) async => port == first ? {4242} : null;
        expect(await t.ensureRunning(), MoQbitStartResult.ready);
        final now = (await t.endpoint())!.url.port;
        expect(now, isNot(first));
        expect(MoManagedQbit.inDefaultWebUiRange(now), isFalse);
      });

      test('正式配置不核对（用户自己的就是正式配置那一份）', () async {
        await lab.install();
        MoManagedQbit.listenerPidsOf = (port) async => {4242};
        final m = managed();
        expect(await m.ensureRunning(), MoQbitStartResult.ready);
      });
    });

    test('测试配置里指定了程序位置：只用那一个（假的 qbittorrent.exe，不带 --confirm-legal-notice）；不在了不换成自带的', () async {
      await lab.install();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MoManagedQbit.exeKey, lab.fakeExe);
      final m = managed(testProfile: true);
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(lab.started.single.$1, lab.fakeExe);
      expect(lab.started.single.$2, ['--profile=${await m.dedicatedProfile()}']);
      await m.shutdownForExit();

      await prefs.setString(MoManagedQbit.exeKey, '${root.path}/gone/qbittorrent.exe');
      final gone = managed(testProfile: true, bundledInTest: true);
      expect(await gone.ensureRunning(), MoQbitStartResult.componentMissing);
      expect(lab.started, hasLength(1));
      // 正式配置不看这个设置。
      final normal = managed();
      expect((await normal.install())!.exe, lab.noxExe);
    });

    test('摩多退出：nox 一定退出（走 app/shutdown，等它退完）；上次留下、这次连上的那一份也一样；用户自己的不动', () async {
      await lab.install();
      lab.userProcesses.add(MoProcessInfo(pid: 999998, name: 'qbittorrent.exe', path: lab.guiExe, commandLine: '"${lab.guiExe}"'));
      final m = managed();
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      final first = lab.running.single.process;
      await m.shutdownForExit();
      expect(await first.exitCode.timeout(const Duration(seconds: 10)), 0);
      expect(lab.running, isEmpty);

      // 摩多异常退出、nox 留下：下次启动直接连上，退出时照样让它退。
      await managed().ensureRunning();
      final left = lab.running.single.process;
      final next = managed();
      expect(await next.ensureRunning(), MoQbitStartResult.ready);
      expect(next.startedPid, isNull);
      expect(lab.started, hasLength(2));
      await next.shutdownForExit();
      expect(await left.exitCode.timeout(const Duration(seconds: 10)), 0);
      expect(lab.userProcesses.single.pid, 999998);
    });

    test('以前的图形版正用这份专用 profile 在运行：先 app/shutdown 让它退出，再用 nox 启动；用户自己那一份不碰', () async {
      await lab.install();
      lab.userProcesses.add(MoProcessInfo(pid: 999997, name: 'qbittorrent.exe', path: lab.guiExe, commandLine: '"${lab.guiExe}"'));
      final m = managed();
      await m.prepareDedicated();
      final profile = await m.dedicatedProfile();
      await lab.apps().start(lab.guiExe, ['--profile=$profile']);
      final gui = lab.running.single.process;
      // 等假的图形版起来。
      for (var i = 0; i < 100 && !await m.processRunning(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(await gui.exitCode.timeout(const Duration(seconds: 10)), 0);
      expect(lab.started.last.$1, lab.noxExe);
      expect(lab.started.last.$2, contains('--confirm-legal-notice'));
      expect(lab.running.single.info.name, 'qbittorrent-nox.exe');
      expect(lab.userProcesses.single.pid, 999997);
    });

    test('每次启动前把空白网页界面的两个键补回来（WebAPI 能把它关掉）', () async {
      await lab.install();
      final m = managed();
      await m.ensureRunning();
      await m.shutdownForExit();
      final file = await iniOf(m);
      final edited = MoQbitIni.parse(await file.readAsString())..set('WebUI', 'AlternativeUIEnabled', 'false');
      await file.writeAsString(edited.toString());
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(MoQbitIni.parse(await file.readAsString()).get('WebUI', 'AlternativeUIEnabled'), 'true');
    });

    test('以前的「退出摩多时一起退出」设置：升级时删掉', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(MoManagedQbit.legacyQuitWithModuoKey, true);
      await managed().mode();
      expect(prefs.containsKey(MoManagedQbit.legacyQuitWithModuoKey), isFalse);
    });

    test('专用那一份的端口：WebUI 不用 8080；用户自己那一份的配置文件不读也不改', () async {
      await lab.install();
      final userIni = File('${root.path}/appdata/qBittorrent/qBittorrent.ini');
      await userIni.create(recursive: true);
      await userIni.writeAsString('[BitTorrent]\r\nSession\\Port=46000\r\n');
      final before = await userIni.lastModified();
      final m = managed();
      await m.prepareDedicated();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(MoManagedQbit.dedicatedBtPortKey), isNotNull);
      expect(prefs.getInt(MoManagedQbit.dedicatedPortKey), isNot(8080));
      expect(await userIni.readAsString(), '[BitTorrent]\r\nSession\\Port=46000\r\n');
      expect(await userIni.lastModified(), before);
    });
  });

  group('只剩摩多专用的一份', () {
    test('以前选的「用我现有的」：升级后落到专用的一份，旧的端口、用户名、密码都清掉', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MoManagedQbit.modeKey, 'existing');
      await prefs.setInt(MoManagedQbit.existingPortKey, 18099);
      await prefs.setString(MoManagedQbit.existingUserKey, 'me');
      await secrets.write(MoManagedQbit.existingPassSecret, 'pw');
      final m = managed();
      expect(await m.mode(), MoQbitMode.dedicated);
      expect(prefs.getString(MoManagedQbit.modeKey), 'dedicated');
      expect(prefs.getInt(MoManagedQbit.existingPortKey), isNull);
      expect(prefs.getString(MoManagedQbit.existingUserKey), isNull);
      expect(await secrets.read(MoManagedQbit.existingPassSecret), isNull);
    });

    test('以前选的「连接别处的」：升级后落到专用的一份，填过的地址和账号不留', () async {
      await lab.install();
      final settings = MoDownloadsSettings(secrets: secrets);
      await settings.saveConnection(url: 'http://192.168.1.20:8080', username: 'admin', password: 'p');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MoManagedQbit.modeKey, 'remote');
      final m = managed();
      final source = MoSelectedQbitSource(settings, m);
      expect(await source.endpoint(), isNull); // 专用那一份还没准备好
      expect(source.kind, 'dedicated');
      expect(source.editable, isFalse);
      expect(await settings.url(), isEmpty);
      expect(await settings.password(), isEmpty);
      await m.prepareDedicated();
      expect((await source.endpoint())!.isLocal, isTrue);
    });

    test('3b 之前的设置（没存方式、填过地址）：也落到专用的一份，地址清掉；之后不再重复清', () async {
      await lab.install();
      final settings = MoDownloadsSettings(secrets: secrets);
      await settings.saveConnection(url: 'http://192.168.1.20:8080', username: 'admin', password: 'p');
      final m = managed();
      expect(await m.mode(), MoQbitMode.dedicated);
      expect(await settings.url(), isEmpty);
      await m.prepareDedicated();
      final pass = await secrets.read(MoManagedQbit.dedicatedPassSecret);
      expect(await m.mode(), MoQbitMode.dedicated);
      expect(await secrets.read(MoManagedQbit.dedicatedPassSecret), pass);
    });

    test('用户自己开着的那一份：摩多不连它，另起专用的一份；退出时也不动它', () async {
      await lab.install();
      final m = managed();
      lab.userProcesses.add(MoProcessInfo(pid: 999998, name: 'qbittorrent.exe', path: lab.guiExe, commandLine: '"${lab.guiExe}"'));
      expect(await m.processRunning(), isFalse);
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(lab.started.single.$2, ['--profile=${await m.dedicatedProfile()}', '--confirm-legal-notice']);
      final ours = lab.running.single.process;
      await m.shutdownForExit();
      expect(await ours.exitCode.timeout(const Duration(seconds: 10)), 0);
      expect(lab.userProcesses.single.pid, 999998);
    });
  });

  group('第一次挑端口不在 0.0.0.0 上试（防火墙不弹窗）', () {
    tearDown(() => MoManagedQbit.usedPortsOf = moUsedLocalPorts);

    test('系统端口表里占着的端口跳过', () async {
      final base = 40000 + DateTime.now().millisecond * 10;
      MoManagedQbit.usedPortsOf = ({required bool udp}) async => {base, base + 1};
      expect(await MoManagedQbit.freePortForTest(preferred: base, avoid: const {}, udp: true), base + 2);
    });

    test('端口表读不出来：只在 127.0.0.1 上试，127.0.0.1 上被占的跳过', () async {
      final held = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(held.close);
      MoManagedQbit.usedPortsOf = ({required bool udp}) async => null;
      final got = await MoManagedQbit.freePortForTest(preferred: held.port, avoid: const {});
      expect(got, isNot(held.port));
    });

    test('已经配好端口的安装：再准备一次不读端口表、端口和配置一个字节不变', () async {
      await lab.install();
      final m = managed();
      await m.prepareDedicated();
      final prefs = await SharedPreferences.getInstance();
      final web = prefs.getInt(MoManagedQbit.dedicatedPortKey);
      final bt = prefs.getInt(MoManagedQbit.dedicatedBtPortKey);
      final ini = await (await iniOf(m)).readAsBytes();
      var asked = 0;
      MoManagedQbit.usedPortsOf = ({required bool udp}) async {
        asked++;
        return {web!, bt!};
      };
      await managed().prepareDedicated();
      expect(asked, 0);
      expect(prefs.getInt(MoManagedQbit.dedicatedPortKey), web);
      expect(prefs.getInt(MoManagedQbit.dedicatedBtPortKey), bt);
      expect(await (await iniOf(m)).readAsBytes(), ini);
    });

    test('新装：两个端口都避开端口表里占着的', () async {
      await lab.install();
      final taken = <int>{for (var p = 18180; p < 18190; p++) p};
      MoManagedQbit.usedPortsOf = ({required bool udp}) async => taken;
      final m = managed();
      await m.prepareDedicated();
      final prefs = await SharedPreferences.getInstance();
      expect(taken, isNot(contains(prefs.getInt(MoManagedQbit.dedicatedPortKey))));
      expect(prefs.getInt(MoManagedQbit.dedicatedPortKey), greaterThanOrEqualTo(18190));
    });
  });

  group('已有专用配置的补漏', () {
    test('新写的：一起记成已补，启动前只补每次都写的键', () async {
      await lab.install();
      final m = managed();
      await m.prepareDedicated();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(MoManagedQbit.iniFixesKey),
          unorderedEquals([MoManagedQbit.fixQueueingOff, MoManagedQbit.fixIniKeys, MoManagedQbit.fixNoxDefaults]));
      final ini = await iniOf(m);
      final before = await ini.readAsString();
      expect(MoQbitIni.parse(before).get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(await ini.readAsString(), before);
    });

    test('旧的、没在运行：启动前补上各项，只补一次；之后用户自己打开队列不再覆盖', () async {
      await lab.install();
      final m = managed();
      await m.prepareDedicated();
      final ini = await iniOf(m);
      await ini.writeAsString(_oldStyleIni(await ini.readAsString()));
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(MoManagedQbit.iniFixesKey);

      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      var parsed = MoQbitIni.parse(await ini.readAsString());
      expect(parsed.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'false');
      expect(parsed.get('Preferences', r'Win32\NeverCheckFileAssocation'), 'true');
      expect(parsed.get('BitTorrent', r'Session\SaveResumeDataInterval'), '5');
      expect(parsed.get('Preferences', r'Connection\ResolvePeerCountries'), 'false');
      expect(parsed.get('WebUI', 'AlternativeUIEnabled'), 'true');
      expect(parsed.get('WebUI', 'Port'), '${prefs.getInt(MoManagedQbit.dedicatedPortKey)}');
      expect(parsed.get('WebUI', 'Password_PBKDF2'), parsed.get('Preferences', r'WebUI\Password_PBKDF2'));
      expect(prefs.getStringList(MoManagedQbit.iniFixesKey),
          unorderedEquals([MoManagedQbit.fixQueueingOff, MoManagedQbit.fixIniKeys, MoManagedQbit.fixNoxDefaults]));

      final process = lab.running.single.process;
      await m.shutdownForExit();
      expect(await process.exitCode.timeout(const Duration(seconds: 10)), 0);
      // 用户自己打开了队列：下次启动不改回去。
      final edited = MoQbitIni.parse(await ini.readAsString())..set('BitTorrent', r'Session\QueueingSystemEnabled', 'true');
      await ini.writeAsString(edited.toString());
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      parsed = MoQbitIni.parse(await ini.readAsString());
      expect(parsed.get('BitTorrent', r'Session\QueueingSystemEnabled'), 'true');
    });

    test('旧的、已经在运行：不改文件，用 WebAPI 改一次队列和两项默认；其余的等下次没运行时补', () async {
      await lab.install();
      final first = managed();
      expect(await first.ensureRunning(), MoQbitStartResult.ready);
      final ini = await iniOf(first);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(MoManagedQbit.iniFixesKey);
      final before = await ini.readAsString();

      final writes = <Map<String, Object?>>[];
      final m = managed(clientFactory: (url, user, pass) => _RecClient(url, user, pass, writes));
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      // 第一次是补漏；之后是摩多记的设置整份送一遍。
      expect(writes.first, {'queueing_enabled': false, 'save_resume_data_interval': 5, 'resolve_peer_countries': false});
      expect(writes.where((w) => w.containsKey('queueing_enabled')), hasLength(1));
      expect(prefs.getStringList(MoManagedQbit.iniFixesKey),
          unorderedEquals([MoManagedQbit.fixQueueingOff, MoManagedQbit.fixNoxDefaults]));
      expect(await ini.readAsString(), before);
      // 正在运行时也不补 ini。
      await m.patchDedicatedIni();
      expect(await ini.readAsString(), before);
      // 再连一次：补漏不再调。
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(writes.where((w) => w.containsKey('queueing_enabled')), hasLength(1));
    });
  });

  group('下载器的设置：摩多记一份、连上后送过去', () {
    test('新装的：写 ini 时把默认值记成一份（监听端口 49152 以上随机），连上后整份送过去（限速换成字节/秒）', () async {
      await lab.install();
      final writes = <Map<String, Object?>>[];
      final m = managed(clientFactory: (url, user, pass) => _RecClient(url, user, pass, writes));
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      final prefs = await SharedPreferences.getInstance();
      final bt = prefs.getInt(MoManagedQbit.dedicatedBtPortKey)!;
      expect(bt, inInclusiveRange(49152, 65535));
      expect(prefs.getString(MoQbitPrefs.storeKey), isNotNull);
      final push = writes.lastWhere((w) => w.containsKey('listen_port'));
      expect(push['listen_port'], bt);
      expect(push['alt_dl_limit'], 2048 * 1024);
      expect(push['alt_up_limit'], 1024 * 1024);
      expect(push['dl_limit'], 0);
      expect(push['max_connec'], 500);
      expect(push['proxy_type'], 'None');
      // 新装的默认存到 dkp\anime（跑测试时没有程序目录，放在数据目录下）。
      expect(push['save_path'], endsWith(r'dkp\anime'));
      expect(push['save_path'], isNot(contains(r'\flutter\')), reason: '不写测试器旁边');
    });

    test('从旧版本升上来（摩多还没记过）：第一次连上先从下载器读一遍当初值，不往回送', () async {
      await lab.install();
      final first = managed();
      expect(await first.ensureRunning(), MoQbitStartResult.ready);
      await first.shutdownForExit();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(MoQbitPrefs.storeKey);
      final writes = <Map<String, Object?>>[];
      final p = MoQbitPrefs(secrets: secrets, testProfile: () => false);
      final m = MoManagedQbit(
        apps: lab.apps(),
        secrets: secrets,
        dataDir: () async => Directory('${root.path}/moduo'),
        pollInterval: const Duration(milliseconds: 200),
        testProfile: () => false,
        clientFactory: (url, user, pass) => _RecClient(url, user, pass, writes),
        qbitPrefs: p,
      );
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(p.recorded, isTrue);
      expect(writes.where((w) => w.containsKey('listen_port')), isEmpty);
      // 假下载器的设置读进来了（它的 listen_port 是 46563）。
      expect(p.number('listen_port'), 46563);
    });

    test('「重新启动」：让下载器正常退出再起一个；第一次启动时出一次防火墙提示，点「知道了」后不再出', () async {
      await lab.install();
      final m = managed();
      expect(await m.ensureRunning(), MoQbitStartResult.ready);
      expect(m.firewallHintPending, isTrue);
      await m.dismissFirewallHint();
      expect(m.firewallHintPending, isFalse);
      final firstProc = lab.running.single.process;
      expect(await m.restart(), MoQbitStartResult.ready);
      expect(await firstProc.exitCode.timeout(const Duration(seconds: 10)), 0);
      expect(lab.started, hasLength(2));
      expect(m.firewallHintPending, isFalse);
    });

    test('以前 PeerBanHelper 卡片的设置：升级时删掉', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('moduo_pbh_start_with_qbit', true);
      await prefs.setString('moduo_pbh_url', 'http://127.0.0.1:9898/');
      await managed().mode();
      expect(prefs.containsKey('moduo_pbh_start_with_qbit'), isFalse);
      expect(prefs.containsKey('moduo_pbh_url'), isFalse);
    });
  });
}
