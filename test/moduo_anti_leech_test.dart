import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_install.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_manifest.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_process.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_zip.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mo_pbh_fakes.dart';

/// 反吸血（PeerBanHelper）。不起真的 java、不连真的接口和下载器；压缩包是现做的，清单用 `file:` 地址。
void main() {
  late Directory tmp;
  late MoPbhLab lab;
  late MoFakePbhHost host;
  late MoFakeManaged managed;
  late MoTestManifestSource manifest;
  late MoSecretStore secrets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('moduo-al');
    lab = MoPbhLab('${tmp.path}${Platform.pathSeparator}data${Platform.pathSeparator}peerbanhelper${Platform.pathSeparator}data');
    host = MoFakePbhHost(lab);
    managed = MoFakeManaged();
    secrets = MoSecretStore.memory();
    final pk = Directory('${tmp.path}${Platform.pathSeparator}pkgs')..createSync();
    manifest = MoTestManifestSource(await moTestManifest(pk));
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  MoAntiLeech make({MoProxyRoute? route}) => MoAntiLeech(
        managed: managed,
        secrets: secrets,
        host: host,
        manifest: manifest,
        dataDir: () async => Directory('${tmp.path}${Platform.pathSeparator}data'),
        apiFactory: (port, token) => MoFakePbhApi(lab, port, token),
        testProfile: () => true,
        autoStartAllowedInTest: () => false,
        proxyRoute: () => route,
        debounce: const Duration(milliseconds: 60),
        pollInterval: const Duration(hours: 1),
        healthTimeout: const Duration(seconds: 2),
      );

  Future<void> until(bool Function() cond, {Duration max = const Duration(seconds: 10)}) async {
    final end = DateTime.now().add(max);
    while (!cond()) {
      if (DateTime.now().isAfter(end)) fail('等不到');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  group('YAML 和配置', () {
    test('按路径改值：列表块一起换掉；找不到键时抛', () {
      var t = moYamlSet(moTestMainTemplate, 'stun.udp-servers', '[]');
      expect(t, contains('  udp-servers: []'));
      expect(t, contains('  udp-servers: []\nauto-stun:'));
      // 别的列表不动。
      expect(t, contains('  tcp-servers:\n    - "stun.example:3478"\n'));
      t = moYamlSet(t, 'proxy.setting', '1');
      expect(moYamlGet(t, 'proxy.setting'), '1');
      // 同名的键在别的块里不会被改到。
      expect(moYamlGet(moYamlSet(moTestProfileTemplate, 'module.progress-cheat-blocker.enabled', 'false'),
          'module.peer-id-blacklist.enabled'), 'true');
      expect(() => moYamlSet(t, 'nope.key', '1'), throwsStateError);
    });

    test('config.yml：中文、不发统计、STUN 清空、不更新 IP 库、代理、下载器只填 API Key', () {
      final t = moPbhMainConfig(moTestMainTemplate,
          settings: const MoPbhSettings(),
          proxy: const MoPbhProxy.blackhole(50999),
          downloader: const MoPbhClientConfig(endpoint: 'http://127.0.0.1:18180', apiKey: 'qbt_x'),
          installationId: 'abc');
      expect(moYamlGet(t, 'language'), '"zh_cn"');
      expect(moYamlGet(t, 'privacy.analytics'), 'false');
      expect(moYamlGet(t, 'stun.udp-servers'), '[]');
      expect(moYamlGet(t, 'stun.tcp-servers'), '[]');
      expect(moYamlGet(t, 'auto-stun.enabled'), 'false');
      expect(moYamlGet(t, 'ip-database.auto-update'), 'false');
      expect(moYamlGet(t, 'btn.enabled'), 'false');
      expect(moYamlGet(t, 'logger.hide-finish-log'), 'true');
      expect(moYamlGet(t, 'proxy.setting'), '1');
      expect(moYamlGet(t, 'proxy.port'), '50999');
      expect(moYamlGet(t, 'client.moduo-qbit.api-key'), '"qbt_x"');
      expect(moYamlGet(t, 'client.moduo-qbit.username'), '""');
      expect(moYamlGet(t, 'client.moduo-qbit.password'), '""');
      expect(moPbhInstallationId(t), 'abc');
      // BTN 开着时写 App ID 和 Secret。
      final b = moPbhMainConfig(moTestMainTemplate,
          settings: const MoPbhSettings(btn: true, btnAppId: 'id1'),
          proxy: const MoPbhProxy.direct(),
          downloader: null,
          btnAppSecret: 's3');
      expect(moYamlGet(b, 'btn.enabled'), 'true');
      expect(moYamlGet(b, 'btn.app-id'), '"id1"');
      expect(moYamlGet(b, 'btn.app-secret'), '"s3"');
      expect(moYamlGet(b, 'proxy.setting'), '0');
    });

    test('profile.yml：六个开关和它那边检测项的对应、订阅只动 all-in-one、不按流量限速', () {
      final t = moPbhProfileConfig(
          moTestProfileTemplate,
          const MoPbhSettings(
              progressCheat: false, clientList: false, behavior: false, multiDial: false, rangeBan: false, idle: true, banDays: 7));
      expect(moYamlGet(t, 'module.progress-cheat-blocker.enabled'), 'false');
      expect(moYamlGet(t, 'module.client-name-blacklist.enabled'), 'false');
      expect(moYamlGet(t, 'module.peer-id-blacklist.enabled'), 'false');
      expect(moYamlGet(t, 'module.anti-vampire.enabled'), 'false');
      expect(moYamlGet(t, 'module.multi-dialing-blocker.enabled'), 'false');
      expect(moYamlGet(t, 'module.auto-range-ban.enabled'), 'false');
      expect(moYamlGet(t, 'module.idle-connection-dos-protection.enabled'), 'true');
      expect(moYamlGet(t, 'module.ip-address-blocker-rules.enabled'), 'true');
      expect(moYamlGet(t, 'module.ip-address-blocker-rules.rules.all-in-one.enabled'), 'false');
      expect(moYamlGet(t, 'module.active-monitoring.traffic-sliding-capping.enabled'), 'false');
    });

    test('最长封多久：每个模块自己的时长和选的比，取短的；本来就短的不拉长，写 default 的跟着总的', () {
      const hour = 3600 * 1000, day = 24 * hour;
      List<Object?> of(int days) {
        final t = moPbhProfileConfig(moTestProfileTemplate, MoPbhSettings(banDays: days));
        return [
          for (final k in ['', 'module.progress-cheat-blocker.', 'module.multi-dialing-blocker.', 'module.auto-range-ban.', 'module.client-name-blacklist.', 'module.peer-id-blacklist.', 'module.ip-address-blocker-rules.', 'module.anti-vampire.', 'module.idle-connection-dos-protection.', 'module.expression-engine.'])
            if (moYamlGet(t, '${k}ban-duration') case final v) int.tryParse(v!) ?? v,
        ];
      }

      expect(of(1), [day, day, day, day, day, day, day, 4 * hour, hour ~/ 4, 'default']);
      expect(of(7), [7 * day, 7 * day, 7 * day, 7 * day, 3 * day, 3 * day, 3 * day, 4 * hour, hour ~/ 4, 'default']);
      expect(of(14), [14 * day, 14 * day, 14 * day, 7 * day, 3 * day, 3 * day, 3 * day, 4 * hour, hour ~/ 4, 'default']);
      expect(of(30), [14 * day, 30 * day, 15 * day, 7 * day, 3 * day, 3 * day, 3 * day, 4 * hour, hour ~/ 4, 'default']);
    });

    test('「谎报进度」的快速测试和进度倒退一直关着，开关怎么设都一样；它那一块别的检查和默认值不动', () {
      const block = 'module.progress-cheat-blocker';
      for (final on in [true, false]) {
        final t = moPbhProfileConfig(moTestProfileTemplate, MoPbhSettings(progressCheat: on));
        expect(moYamlGet(t, '$block.fast-pcb-test-percentage'), '-1');
        expect(moYamlGet(t, '$block.rewind-maximum-difference'), '-1');
        for (final k in ['minimum-size', 'maximum-difference', 'block-excessive-clients', 'excessive-threshold', 'max-wait-duration', 'fast-pcb-test-block-duration']) {
          expect(moYamlGet(t, '$block.$k'), moYamlGet(moTestProfileTemplate, '$block.$k'), reason: k);
        }
      }
    });

    test('默认值：前五个开、占着连接不传输关、最长封 1 天、联网的三项关', () {
      const s = MoPbhSettings();
      expect([s.progressCheat, s.clientList, s.behavior, s.multiDial, s.rangeBan], everyElement(isTrue));
      expect(s.idle, isFalse);
      expect(s.banDays, 1);
      expect(s.needsNetwork, isFalse);
      // 以前默认 14 天：存下的 14 没记「动过」，是默认值，跟着新的；自己选过的不改。
      expect(MoPbhSettings.fromJson({'ban_days': 14}).banDays, 1);
      expect(MoPbhSettings.fromJson({'ban_days': 14, 'touched': ['idle']}).banDays, 1);
      expect(MoPbhSettings.fromJson({'ban_days': 14, 'touched': ['ban_days']}).banDays, 14);
      expect(MoPbhSettings.fromJson({'ban_days': 3, 'touched': ['ban_days']}).banDays, 1, reason: '没有这一档');
      // 「不检查私有种子」默认开；以前存下的设置里没记「动过」的跟着新默认，动过的不改。
      expect(s.ignorePrivate, isTrue);
      expect(MoPbhSettings.fromJson({'ignore_private': false}).ignorePrivate, isTrue);
      expect(MoPbhSettings.fromJson({'ignore_private': false, 'touched': ['ignore_private']}).ignorePrivate, isFalse);
      final changed = s.copyWith(ignorePrivate: false, banDays: 7).markTouched(s);
      expect(changed.touched, {'ignore_private', 'ban_days'});
      expect(MoPbhSettings.fromJson(changed.toJson()).ignorePrivate, isFalse);
      expect(MoPbhSettings.fromJson(changed.toJson()).banDays, 7);
    });

    test('启动参数：只绑 127.0.0.1、内存上限 512 MB、临时目录、没开归属地时关 IP 库', () {
      final a = moPbhArgs(jar: r'C:\p\a.jar', dataDir: r'C:\p\data', tmpDir: r'C:\p\tmp', port: 5000, token: 't', ipdb: false);
      expect(a, containsAll(['-Xmx512m', '-Dpbh.serverAddress=127.0.0.1', '-Dpbh.port=5000', '-Dpbh.apiToken=t',
          r'-Djava.io.tmpdir=C:\p\tmp', r'-Dorg.sqlite.tmpdir=C:\p\tmp', '-XX:-UsePerfData', '-Dpbh.forceDisableIPDB=true']));
      expect(a.sublist(a.length - 3), ['-jar', r'C:\p\a.jar', 'nogui']);
      expect(moPbhArgs(jar: 'a', dataDir: 'd', tmpDir: 't', port: 1, token: 't', ipdb: true), isNot(contains('-Dpbh.forceDisableIPDB=true')));
    });
  });

  group('压缩包', () {
    test('路径检查：绝对路径、盘符、「..」、反斜杠都不解', () {
      expect(moZipSafeName('PeerBanHelper/libraries/a.jar'), isTrue);
      expect(moZipSafeName('PeerBanHelper/'), isTrue);
      for (final bad in ['/etc/x', 'C:/x', '../x', 'a/../../x', r'a\b', 'a//b', 'a/./b']) {
        expect(moZipSafeName(bad), isFalse, reason: bad);
      }
    });

    test('有不安全的路径时整个不解', () async {
      final f = File('${tmp.path}/bad.zip')..writeAsBytesSync(moTestZip({'ok.txt': [1], '../evil.txt': [2]}));
      final z = await MoZipReader.open(f.path);
      await expectLater(z.extractTo('${tmp.path}/out'), throwsA(isA<MoZipException>()));
      await z.close();
      expect(File('${tmp.path}/evil.txt').existsSync(), isFalse);
      expect(File('${tmp.path}/out/ok.txt').existsSync(), isFalse);
    });

    test('认包：PeerBanHelper 的版本（jar 里的 git.properties）、运行时的版本、便携版两样都有、别的不认', () async {
      final p = File('${tmp.path}/p.zip')..writeAsBytesSync(moTestPbhZip('9.5.7'));
      final j = File('${tmp.path}/j.zip')..writeAsBytesSync(moTestJreZip('25.0.5'));
      final port = File('${tmp.path}/Portable.zip')..writeAsBytesSync(moTestPbhZip('9.5.7', withJre: true));
      final other = File('${tmp.path}/o.zip')..writeAsBytesSync(moTestZip({'readme.txt': [1]}));
      final notZip = File('${tmp.path}/n.zip')..writeAsStringSync('hello');
      final pp = (await moInspectPbhPackage(p.path))!;
      expect([pp.hasPbh, pp.hasJre, pp.pbhVersion, pp.pbhPrefix], [true, false, '9.5.7', 'PeerBanHelper/']);
      final jj = (await moInspectPbhPackage(j.path))!;
      expect([jj.hasPbh, jj.hasJre, jj.jreVersion, jj.jrePrefix], [false, true, '25.0.5', 'jdk-25.0.5-jre/']);
      final both = (await moInspectPbhPackage(port.path))!;
      expect([both.hasPbh, both.hasJre, both.jrePrefix], [true, true, 'PeerBanHelper/jre/']);
      final o = (await moInspectPbhPackage(other.path))!;
      expect([o.hasPbh, o.hasJre], [false, false]);
      expect(await moInspectPbhPackage(notZip.path), isNull);
    });

    test('安全软件不让写 .dll 时的退路：用 Windows 自带的 tar 解同一个前缀', () async {
      final z = File('${tmp.path}${Platform.pathSeparator}jre.zip')..writeAsBytesSync(moTestJreZip('25.0.5'));
      final dest = Directory('${tmp.path}${Platform.pathSeparator}out')..createSync();
      await MoPbhInstaller(MoPbhPaths(tmp.path)).extractWithTar(z.path, 'jdk-25.0.5-jre/', dest.path);
      expect(File('${dest.path}${Platform.pathSeparator}bin${Platform.pathSeparator}java.exe').readAsStringSync(), 'java');
      expect(File('${dest.path}${Platform.pathSeparator}release').existsSync(), isTrue);
      expect(Directory('${dest.path}${Platform.pathSeparator}.tar').existsSync(), isFalse);
    }, skip: !Platform.isWindows);

    group('只有几个文件写不进去', () {
      final waits = <Duration>[];
      late Map<String, int> deny;
      late File zip;
      late String dest;
      final oldTar = MoComponentExtractor.tarExe;
      setUp(() {
        waits.clear();
        MoComponentExtractor.wait = (d) async => waits.add(d);
        // 每个名字还要拦几次。
        deny = {};
        MoZipReader.debugBeforeWrite = (name) {
          final n = deny[name] ?? 0;
          if (n <= 0) return;
          deny[name] = n - 1;
          throw FileSystemException('Cannot create file', name, const OSError('拒绝访问。', 5));
        };
        zip = File('${tmp.path}${Platform.pathSeparator}jre.zip')..writeAsBytesSync(moTestJreZip('25.0.5'));
        dest = '${tmp.path}${Platform.pathSeparator}jre';
      });
      tearDown(() {
        MoComponentExtractor.tarExe = oldTar;
        MoComponentExtractor.wait = Future<void>.delayed;
        MoZipReader.debugBeforeWrite = null;
      });
      String java() => File('$dest${Platform.pathSeparator}bin${Platform.pathSeparator}java.exe').readAsStringSync();

      test('马上用 tar 补那一个', () async {
        deny['jdk-25.0.5-jre/bin/java.exe'] = 9;
        await MoComponentExtractor.extract(zip.path, 'jdk-25.0.5-jre/', dest);
        expect(java(), 'java');
        expect(waits, isEmpty);
        expect(Directory('$dest${Platform.pathSeparator}.tar').existsSync(), isFalse);
      });

      test('tar 也不行：隔几秒再试，成了就装好', () async {
        MoComponentExtractor.tarExe = () => r'C:\Windows\System32\whoami.exe';
        deny['jdk-25.0.5-jre/bin/java.exe'] = 2;
        await MoComponentExtractor.extract(zip.path, 'jdk-25.0.5-jre/', dest);
        expect(java(), 'java');
        expect(waits, const [Duration(seconds: 3), Duration(seconds: 8)]);
      });

      test('一直不行：算被拦了，日志有系统错误码，不留半截', () async {
        final logs = <String>[];
        final old = debugPrint;
        debugPrint = (s, {wrapWidth}) => logs.add('$s');
        addTearDown(() => debugPrint = old);
        MoComponentExtractor.tarExe = () => r'C:\Windows\System32\whoami.exe';
        deny['jdk-25.0.5-jre/bin/java.exe'] = 99;
        await expectLater(MoComponentExtractor.extract(zip.path, 'jdk-25.0.5-jre/', dest), throwsA(predicate(MoComponentExtractor.blocked)));
        expect(logs, contains('[MoComponent] jdk-25.0.5-jre/bin/java.exe：系统错误 5 拒绝访问。'));
        expect(Directory(dest).existsSync(), isFalse);
        expect(Directory('$dest.new').existsSync(), isFalse);
      });
    }, skip: !Platform.isWindows);

    test('版本比较', () {
      expect(moCompareVersions('9.5.10', '9.5.9'), greaterThan(0));
      expect(moCompareVersions('v9.5.5', '9.5.5'), 0);
      expect(moCompareVersions('9.5', '9.5.1'), lessThan(0));
    });
  });

  group('开启、运行、关掉', () {
    test('下载并开启：下两样、校验、解压，启动后核对数据目录、补封哨兵；参数和 Job 对象', () async {
      final al = make();
      await al.load();
      expect(al.phase, MoAlPhase.off);
      expect(al.navTrailing, MoAlText.navOff);
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      expect(al.enabled, isTrue);
      expect(al.installed!.pbh.version, '9.5.5');
      expect(al.installed!.jre.version, '25.0.5');
      final p = await al.paths();
      expect(File(al.installed!.jar(p)).existsSync(), isTrue);
      expect(File(al.installed!.java(p)).existsSync(), isTrue);
      // 下载的压缩包装好后删掉。
      expect(Directory(p.downloads).listSync(), isEmpty);
      final args = lab.started.single;
      expect(args.first, endsWith('java.exe'));
      expect(args, contains('-Dpbh.datadir=${p.data}'));
      expect(host.jobbed, [host.current!.pid]);
      expect(lab.bans, contains(moPbhSentinel));
      // 配置：代理指向本机一个端口（联网的三项都关着）；下载器只用 API Key。
      final main = File(p.mainConfig).readAsStringSync();
      expect(moYamlGet(main, 'proxy.setting'), '1');
      expect(moYamlGet(main, 'proxy.host'), '"127.0.0.1"');
      expect(moYamlGet(main, 'client.moduo-qbit.api-key'), startsWith('"qbt_'));
      expect(await secrets.read(MoAntiLeech.apiKeySecret), startsWith('qbt_'));
      expect(al.navTrailing, isNull);
      await al.refresh();
      expect(al.memory, 412 * 1024 * 1024);
      expect(al.counts!.banned, 0);
      expect(al.downloaderOk, isTrue);
      await al.shutdownForExit();
      expect(lab.ctrlC, 1);
      expect(lab.kills, 0);
    });

    test('组件放在单独的目录（%LOCALAPPDATA%）里，数据和配置留在数据目录', () async {
      final bin = '${tmp.path}${Platform.pathSeparator}local${Platform.pathSeparator}components';
      final al = MoAntiLeech(
        managed: managed,
        secrets: secrets,
        host: host,
        manifest: manifest,
        dataDir: () async => Directory('${tmp.path}${Platform.pathSeparator}data'),
        binDir: () async => bin,
        apiFactory: (port, token) => MoFakePbhApi(lab, port, token),
        testProfile: () => true,
        pollInterval: const Duration(hours: 1),
      );
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      final p = await al.paths();
      expect(p.bin, bin);
      expect(al.installed!.jar(p), startsWith(bin));
      expect(al.installed!.java(p), startsWith(bin));
      expect(File('$bin${Platform.pathSeparator}installed.json').existsSync(), isTrue);
      expect(File(p.mainConfig).path, startsWith('${tmp.path}${Platform.pathSeparator}data'));
      expect(lab.started.single, contains('-Djava.io.tmpdir=$bin${Platform.pathSeparator}tmp'));
      expect(Directory('${p.root}${Platform.pathSeparator}app').existsSync(), isFalse);
      await al.disable();
      await al.deleteComponents();
      expect(Directory(bin).existsSync(), isFalse);
    });

    test('取消下载：已经下的部分留着，回到没有开启', () async {
      final al = make();
      await al.load();
      // 一个永远不完的 HTTP 下载：换成连不上的地址，先取消。
      manifest.manifest = MoPbhManifest(
        pbh: MoPbhArtifact(
            kind: MoPbhArtifactKind.pbh, version: '9.5.5', urls: [Uri.parse('http://127.0.0.1:9/PeerBanHelper_9.5.5.zip')], sha256: 'x', size: 10),
        jre: manifest.manifest.jre,
      );
      final f = al.downloadAndEnable();
      al.cancelDownload();
      await f;
      expect(al.phase, anyOf(MoAlPhase.off, MoAlPhase.downloadFailed));
    });

    test('下载失败：写连不上的主机；校验不过：删掉文件', () async {
      final al = make();
      await al.load();
      manifest.manifest = MoPbhManifest(
        pbh: MoPbhArtifact(
            kind: MoPbhArtifactKind.pbh, version: '9.5.5', urls: [Uri.parse('http://127.0.0.1:9/a.zip')], sha256: 'x', size: 10),
        jre: manifest.manifest.jre,
      );
      await al.downloadAndEnable();
      expect(al.phase, MoAlPhase.downloadFailed);
      expect(al.failHost, '127.0.0.1');
      // sha256 对不上。
      final pk = Directory('${tmp.path}/pk2')..createSync();
      final good = await moTestManifest(pk);
      manifest.manifest = MoPbhManifest(
        pbh: MoPbhArtifact(kind: MoPbhArtifactKind.pbh, version: '9.5.5', urls: good.pbh.urls, sha256: '0' * 64, size: good.pbh.size),
        jre: good.jre,
      );
      await al.downloadAndEnable();
      expect(al.phase, MoAlPhase.verifyFailed);
      expect(File((await al.paths()).downloads + Platform.pathSeparator + good.pbh.fileName).existsSync(), isFalse);
    });

    test('连上了却一直不回：等一会儿算下载失败（不一直卡在下载中）', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final held = <Socket>[];
      server.listen(held.add); // 收下连接，什么都不回。
      final p = MoPbhPaths('${tmp.path}${Platform.pathSeparator}dl');
      final d = MoPbhDownloader(paths: p, httpClient: HttpClient.new, stallTimeout: const Duration(milliseconds: 300));
      final a = MoPbhArtifact(
          kind: MoPbhArtifactKind.pbh, version: '9.5.5', urls: [Uri.parse('http://127.0.0.1:${server.port}/a.zip')], sha256: 'x', size: 10);
      await expectLater(d.fetch(a, cancel: MoPbhCancel()),
          throwsA(isA<MoPbhDownloadException>().having((e) => e.kind, 'kind', MoPbhFailKind.network).having((e) => e.host, 'host', '127.0.0.1')));
      for (final s in held) {
        s.destroy();
      }
      await server.close();
    });

    test('下载器没在运行：先不起，下载器起来后自动启动', () async {
      managed.setReady(false);
      final al = make();
      await al.onAppStart();
      await al.downloadAndEnable();
      expect(al.phase, MoAlPhase.waitingDownloader);
      expect(lab.started, isEmpty);
      managed.setReady(true);
      await until(() => al.phase == MoAlPhase.running);
      await al.shutdownForExit();
    });

    test('测试配置下不自动启动：摩多启动时开着也只显示，点「重试」才起', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      await al.shutdownForExit();
      lab.started.clear();
      final again = make();
      await again.onAppStart();
      expect(again.phase, MoAlPhase.blockedInTest);
      expect(lab.started, isEmpty);
      expect(again.reminderFor(hasTasks: true), isTrue);
      await again.retry();
      expect(again.phase, MoAlPhase.running);
      await again.shutdownForExit();
    });

    test('以前装好的：升级以后一启动就换成新配置，不用重装；用户自己选过的封禁时长还在', () async {
      final old = make();
      await old.load();
      await old.downloadAndEnable();
      await until(() => old.phase == MoAlPhase.running);
      await old.updateSettings(old.settings.copyWith(banDays: 7));
      await until(() => old.phase == MoAlPhase.running);
      await old.shutdownForExit();
      // 上一版写的那份：这几样还是它自己的默认值。
      final profile = File((await old.paths()).profileConfig);
      const block = 'module.progress-cheat-blocker';
      var before = profile.readAsStringSync();
      for (final (k, v) in [('fast-pcb-test-percentage', '0.1'), ('rewind-maximum-difference', '0.07'), ('ban-duration', '2592000000')]) {
        before = moYamlSet(before, '$block.$k', v);
      }
      profile.writeAsStringSync(before);
      lab.started.clear();

      final upgraded = make();
      await upgraded.load();
      await upgraded.retry();
      expect(upgraded.phase, MoAlPhase.running);
      expect(lab.started, hasLength(1));
      final now = profile.readAsStringSync();
      expect([for (final k in ['fast-pcb-test-percentage', 'rewind-maximum-difference', 'enabled', 'ban-duration']) moYamlGet(now, '$block.$k')],
          ['-1', '-1', 'true', '${7 * 86400000}']);
      await upgraded.shutdownForExit();
    });

    test('以前装好的、没动过封禁时长：存着的 14 天当默认值，升级后按 1 天写', () async {
      final old = make();
      await old.load();
      await old.downloadAndEnable();
      await until(() => old.phase == MoAlPhase.running);
      await old.updateSettings(old.settings.copyWith(idle: true));
      await until(() => old.phase == MoAlPhase.running);
      await old.shutdownForExit();
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(MoAntiLeech.settingsKey)!) as Map;
      expect(saved['touched'], ['idle']);
      await prefs.setString(MoAntiLeech.settingsKey, jsonEncode({...saved, 'ban_days': 14}));

      final upgraded = make();
      await upgraded.load();
      expect((upgraded.settings.banDays, upgraded.settings.idle), (1, true));
      await upgraded.retry();
      final now = File((await upgraded.paths()).profileConfig).readAsStringSync();
      expect([moYamlGet(now, 'ban-duration'), moYamlGet(now, 'module.progress-cheat-blocker.ban-duration')], everyElement('86400000'));
      await upgraded.shutdownForExit();
    });

    test('关掉：它那边全部解封、正常退出，下载器里的封禁表清空', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      lab.bans.addAll(['203.0.113.7', '198.51.100.9']);
      await al.disable();
      expect(al.phase, MoAlPhase.off);
      expect(al.enabled, isFalse);
      expect(lab.calls, contains('unban *'));
      expect(lab.ctrlC, 1);
      expect(managed.sent.last, {'banned_IPs': ''});
      // 关着（下载过）：再打开直接启动，不再下载。
      await al.enable();
      expect(al.phase, MoAlPhase.running);
      expect(lab.started, hasLength(2));
      await al.shutdownForExit();
    });

    test('Ctrl+C 没反应：10 秒（这里调短）后强杀', () async {
      final al = MoAntiLeech(
        managed: managed,
        secrets: secrets,
        host: host,
        manifest: manifest,
        dataDir: () async => Directory('${tmp.path}${Platform.pathSeparator}data'),
        apiFactory: (port, token) => MoFakePbhApi(lab, port, token),
        testProfile: () => true,
        exitTimeout: const Duration(milliseconds: 100),
        pollInterval: const Duration(hours: 1),
      );
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      lab.ignoreCtrlC = true;
      await al.shutdownForExit();
      expect(lab.kills, 1);
    });

    test('启动失败：进程退了、启动后没有响应、数据目录对不上（别的实例）', () async {
      final al = make();
      await al.load();
      lab.exitOnStart = true;
      await al.downloadAndEnable();
      expect(al.phase, MoAlPhase.startFailed);
      expect(al.startError, MoAlStartError.exited);
      expect(al.reminderFor(hasTasks: true), isTrue);
      expect(al.reminderFailed, isTrue);
      lab.exitOnStart = false;
      lab.dataDir = r'C:\other\data';
      await al.retry();
      expect(al.startError, MoAlStartError.port);
      lab.dataDir = (await al.paths()).data;
      await al.retry();
      expect(al.phase, MoAlPhase.running);
      expect(al.reminderFor(hasTasks: true), isFalse);
      await al.shutdownForExit();
    });

    test('它自己退了（崩了）：照启动失败写', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      host.current!.finish(1);
      await until(() => al.phase == MoAlPhase.startFailed);
      expect(al.startError, MoAlStartError.exited);
    });
  });

  group('改设置', () {
    test('连着改几项：1 秒（这里调短）内没再改才重启一次；期间是「正在应用」；新配置写进 profile.yml', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      await al.updateSettings(al.settings.copyWith(progressCheat: false));
      expect(al.phase, MoAlPhase.applying);
      expect(al.applying, isTrue);
      await al.updateSettings(al.settings.copyWith(banDays: 7));
      await until(() => al.phase == MoAlPhase.running);
      expect(lab.started, hasLength(2));
      expect(lab.ctrlC, 1);
      final prof = File((await al.paths()).profileConfig).readAsStringSync();
      expect(moYamlGet(prof, 'module.progress-cheat-blocker.enabled'), 'false');
      expect(moYamlGet(prof, 'ban-duration'), '${7 * 86400000}');
      // 记下来了：下次启动照用。
      final again = make();
      await again.load();
      expect(again.settings.banDays, 7);
      await al.shutdownForExit();
    });

    test('没在运行时改：只存，不出「正在应用」', () async {
      final al = make();
      await al.load();
      await al.updateSettings(al.settings.copyWith(idle: true));
      expect(al.phase, MoAlPhase.off);
      expect(lab.started, isEmpty);
    });

    test('需要联网的功能：开了任意一项才换成摩多的网络设置（SOCKS 是 2，HTTP 是 1，没有代理是直连）', () async {
      final al = make(route: const MoProxyRoute(kind: MoProxyKind.socks5, host: '127.0.0.1', port: 7890));
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      final p = await al.paths();
      expect(moYamlGet(File(p.mainConfig).readAsStringSync(), 'proxy.port'), isNot('7890'));
      await al.updateSettings(al.settings.copyWith(geo: true));
      await until(() => al.phase == MoAlPhase.running);
      final main = File(p.mainConfig).readAsStringSync();
      expect(moYamlGet(main, 'proxy.setting'), '2');
      expect(moYamlGet(main, 'proxy.port'), '7890');
      expect(moYamlGet(main, 'ip-database.auto-update'), 'true');
      expect(lab.started.last, isNot(contains('-Dpbh.forceDisableIPDB=true')));
      await al.shutdownForExit();
    });

    test('订阅封禁名单：开着时启动后更新一次；失败记下（「更新失败」）', () async {
      final al = make();
      await al.load();
      await al.updateSettings(al.settings.copyWith(subscription: true));
      lab.subFails = true;
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      await until(() => lab.calls.contains('sub update'));
      await until(() => al.subFailed);
      lab.subFails = false;
      await al.updateSubscription();
      expect(al.subFailed, isFalse);
      await al.shutdownForExit();
    });
  });

  group('封禁列表', () {
    test('列表和计数里没有哨兵；单个解封后补封哨兵（让它重写下载器的表）', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      lab.bans.addAll(['203.0.113.7', '203.0.113.2']);
      final page = (await al.bans())!;
      expect(page.items.map((b) => b.address), isNot(contains(moPbhSentinel)));
      expect(page.total, 2);
      await al.refresh();
      expect(al.counts!.banned, 2);
      // 哨兵补封过几次记着（「累计封过」减掉它）。
      expect((await SharedPreferences.getInstance()).getInt(MoAntiLeech.sentinelBansKey), greaterThanOrEqualTo(1));
      lab.calls.clear();
      await al.unban('203.0.113.7');
      expect(lab.calls, ['unban 203.0.113.7', 'ban $moPbhSentinel']);
      lab.calls.clear();
      await al.unbanAll();
      expect(lab.calls, ['unban *', 'ban $moPbhSentinel']);
      expect((await al.bans())!.items, isEmpty);
      await al.shutdownForExit();
    });
  });

  group('导入', () {
    Future<String> write(String name, List<int> bytes) async {
      final f = File('${tmp.path}${Platform.pathSeparator}$name');
      await f.writeAsBytes(bytes);
      return f.path;
    }

    test('两个包、清单里的版本、校验对得上：摩多验证过；没装过时只选 PeerBanHelper：还缺运行时', () async {
      final al = make();
      await al.load();
      final c = await al.checkImport([manifest.manifest.pbh.urls.first.toFilePath(), manifest.manifest.jre.urls.first.toFilePath()]);
      expect(c.kind, MoAlImportKind.verified);
      expect(c.version, '9.5.5');
      final only = await al.checkImport([manifest.manifest.pbh.urls.first.toFilePath()]);
      expect(only.kind, MoAlImportKind.missingJre);
      final junk = await al.checkImport([await write('x.zip', moTestZip({'a.txt': [1]}))]);
      expect(junk.kind, MoAlImportKind.notPbh);
      // 只选了运行时：还缺 PeerBanHelper。
      final onlyJre = await al.checkImport([manifest.manifest.jre.urls.first.toFilePath()]);
      expect(onlyJre.kind, MoAlImportKind.missingPbh);
      expect(onlyJre.usable, isFalse);
      // 两个包分开选、运行时那个对不上清单：照「不是这两样」。
      final otherJre = await al.checkImport([manifest.manifest.pbh.urls.first.toFilePath(), await write('jre2.zip', moTestJreZip('25.0.9'))]);
      expect(otherJre.kind, MoAlImportKind.notPbh);
      await al.applyImport(c);
      await until(() => al.phase == MoAlPhase.running);
      expect(al.installed!.pbh.verified, isTrue);
      await al.shutdownForExit();
    });

    test('便携版（自带 Java 运行时）：一个包就能导入并开启，运行时用包里自带的那份', () async {
      final al = make();
      await al.load();
      final c = await al.checkImport([await write('PeerBanHelper_Windows_9.5.7_Portable.zip', moTestPbhZip('9.5.7', withJre: true))]);
      expect(c.kind, MoAlImportKind.unverified);
      expect(identical(c.pbh, c.jre), isTrue);
      await al.applyImport(c);
      await until(() => al.phase == MoAlPhase.running);
      final p = await al.paths();
      expect(al.installed!.pbh.version, '9.5.7');
      expect(al.installed!.java(p), startsWith(p.pbhDir('9.5.7')));
      expect(File(al.installed!.java(p)).existsSync(), isTrue);
      expect(Directory(p.runtimeDir).existsSync(), isFalse);
      expect(lab.started.single.first, al.installed!.java(p));
      await al.shutdownForExit();
    });

    test('没验证过的版本可以导入；比现在的旧不行', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      final newer = await al.checkImport([await write('Portable.zip', moTestPbhZip('9.5.7', withJre: true))]);
      expect(newer.kind, MoAlImportKind.unverified);
      expect(newer.version, '9.5.7');
      final older = await al.checkImport([await write('old.zip', moTestPbhZip('9.4.0'))]);
      expect(older.kind, MoAlImportKind.older);
      expect(older.usable, isFalse);
      await al.shutdownForExit();
    });
  });

  group('更新', () {
    test('检查：清单里没有更新的版本时已是最新；有时「有更新」', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      await al.checkUpdate();
      expect(al.updatePhase, MoAlUpdatePhase.idle);
      expect(al.lastCheck, isNotNull);
      manifest.fail = true;
      await al.checkUpdate();
      expect(al.updatePhase, MoAlUpdatePhase.checkFailed);
      manifest.fail = false;
      final pk = Directory('${tmp.path}/pk3')..createSync();
      manifest.manifest = await moTestManifest(pk, pbh: '9.5.6', notes: '新增两条客户端识别规则');
      await al.checkUpdate();
      expect(al.updatePhase, MoAlUpdatePhase.available);
      expect(al.latest!.pbh.notes, '新增两条客户端识别规则');
      expect(al.navTrailing, MoAlText.navUpdate);
      await al.shutdownForExit();
    });

    test('更新成了：只下 PeerBanHelper 那一项，自检过了删备份和旧版本，提示「已更新到」', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      lab.bans.add('203.0.113.7');
      final pk = Directory('${tmp.path}/pk4')..createSync();
      manifest.manifest = await moTestManifest(pk, pbh: '9.5.6');
      await al.checkUpdate();
      lab.version = '9.5.6';
      await al.update();
      expect(al.updatePhase, MoAlUpdatePhase.idle);
      expect(al.phase, MoAlPhase.running);
      expect(al.installed!.pbh.version, '9.5.6');
      expect(al.justUpdatedTo, '9.5.6');
      final p = await al.paths();
      expect(Directory(p.pbhDir('9.5.5')).existsSync(), isFalse);
      expect(Directory(p.backup).existsSync() ? Directory(p.backup).listSync() : const [], isEmpty);
      expect(lab.bans, contains('203.0.113.7'));
      await al.shutdownForExit();
    });

    test('自检不过：换回原来的版本和数据，「更新失败」；还在运行', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      final p = await al.paths();
      await File('${p.data}${Platform.pathSeparator}marker.txt').writeAsString('old');
      final pk = Directory('${tmp.path}/pk5')..createSync();
      manifest.manifest = await moTestManifest(pk, pbh: '9.5.6');
      await al.checkUpdate();
      // 新版本起来后报的版本不对（自检第一项不过）。
      lab.version = '9.5.5';
      await al.update();
      expect(al.updatePhase, MoAlUpdatePhase.failed);
      expect(al.updateFailedVersion, '9.5.6');
      expect(al.installed!.pbh.version, '9.5.5');
      expect((await MoPbhInstalled.read(p))!.pbh.version, '9.5.5');
      expect(Directory(p.pbhDir('9.5.6')).existsSync(), isFalse);
      expect(File('${p.data}${Platform.pathSeparator}marker.txt').readAsStringSync(), 'old');
      expect(al.phase, MoAlPhase.running);
      await al.shutdownForExit();
    });

    test('换回去也起不来：启动失败', () async {
      final al = make();
      await al.load();
      await al.downloadAndEnable();
      await until(() => al.phase == MoAlPhase.running);
      final pk = Directory('${tmp.path}/pk6')..createSync();
      manifest.manifest = await moTestManifest(pk, pbh: '9.5.6');
      await al.checkUpdate();
      lab.exitOnStart = true;
      await al.update();
      expect(al.updatePhase, MoAlUpdatePhase.failed);
      expect(al.phase, MoAlPhase.startFailed);
    });
  });

  test('删除组件：PeerBanHelper、运行时、封禁记录都删掉，回到没有开启', () async {
    final al = make();
    await al.load();
    await al.downloadAndEnable();
    await until(() => al.phase == MoAlPhase.running);
    await al.disable();
    await al.refreshDisk();
    expect(al.diskBytes, greaterThan(0));
    await al.deleteComponents();
    expect(al.installed, isNull);
    expect(Directory((await al.paths()).root).existsSync(), isFalse);
    expect(al.phase, MoAlPhase.off);
  });

  test('提醒：有任务而没在运行才出；没任务不出', () async {
    final al = make();
    await al.load();
    expect(al.reminderFor(hasTasks: false), isFalse);
    expect(al.reminderFor(hasTasks: true), isTrue);
    expect(al.reminderFailed, isFalse);
  });

  test('清单：随摩多带的一份是实测过的 9.5.5 和 Temurin 25.0.5', () async {
    final m = await const MoBuiltinPbhManifest().fetch();
    expect(m.pbh.version, '9.5.5');
    expect(m.pbh.size, 65414903);
    expect(m.pbh.host, 'github.com');
    expect(m.jre.host, 'mirrors.tuna.tsinghua.edu.cn');
    expect(m.jre.urls, hasLength(2));
    expect(MoPbhManifest.fromJson(m.toJson()).pbh.sha256, m.pbh.sha256);
  });

  test('启动完成的日志行', () {
    expect(moPbhBootLine('[INFO] 启动完成，用时 2 秒'), isTrue);
    expect(moPbhBootLine('[INFO] 已检查 3 个种子'), isFalse);
  });

  test('接口：封禁一条的写法（客户端、模块、解封时间、归属地）', () {
    final b = MoPbhBan.fromJson({
      'address': '203.0.113.7',
      'banMetadata': {
        'peer': {'clientName': 'Xunlei'},
        'context': 'x.ProgressCheatBlocker',
        'unbanAt': 1795000000000,
      },
      'ipGeoData': {
        'country': {'name': '中国'},
        'city': {'name': '上海'}
      },
    });
    expect(b.client, 'Xunlei');
    expect(b.module, 'x.ProgressCheatBlocker');
    expect(b.unbanAt, isNotNull);
    expect(b.geo, '中国 上海');
  });
}
