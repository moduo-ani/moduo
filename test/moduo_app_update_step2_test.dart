// 自动更新第 2 步的状态（「自动下载、提示安装」）：
// 「自动更新」开着查到新版本就在后台下，下好进「已准备好」、提示一次；关着什么都不自动做，点「下载」才下；
// 「退出时更新」记住；「重启并更新」走退出流程；连不上过一会儿接着下；
// 取消过的、换回过的版本不再自动下，用户点「下载」「重试」才下；出了构建号更大的版本照常自动下。
// 服务只听 127.0.0.1，程序目录是临时目录。（界面那几条在 moduo_app_update_step2_ui_test.dart：testWidgets 会把 HTTP 都改成 400）
import 'dart:io';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:nipaplay/moduo/update/mo_update_download.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCheck extends MoUpdateCheck {
  _FakeCheck(this.result) : super(urls: const ['http://127.0.0.1/m/manifest.json'], current: () async => ('0.1.0', 1));
  MoUpdateResult result;
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<MoUpdateResult> check() async {
    calls++;
    return result;
  }
}

void main() {
  late HttpServer server;
  final served = <String, List<int>>{};
  final slow = <String>{};
  var requests = 0;
  late Directory tmp;
  late String app;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests++;
      final path = Uri.decodeComponent(req.uri.path);
      final body = served[path];
      if (body == null) {
        req.response.statusCode = 404;
      } else if (slow.contains(path)) {
        // 慢慢发：每 64 KB 停 30 毫秒（取消要在下的中途点）
        req.response.contentLength = body.length;
        for (var i = 0; i < body.length; i += 65536) {
          req.response.add(body.sublist(i, (i + 65536).clamp(0, body.length)));
          await req.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      } else {
        req.response.add(body);
      }
      try {
        await req.response.close();
      } catch (_) {}
    });
  });
  tearDownAll(() => server.close(force: true));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    served.clear();
    slow.clear();
    requests = 0;
    tmp = Directory.systemTemp.createTempSync('mo-upd-s2-');
    app = p.join(tmp.path, 'app');
    Directory(app).createSync();
    File(p.join(app, 'Moduo.exe')).writeAsBytesSync([1, 2, 3]);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  final exe = List<int>.generate(2 << 20, (i) => i % 251);
  MoUpdateManifest manifest({int build = 2}) => MoUpdateManifest(
      version: '0.$build.0',
      build: build,
      publishedAt: DateTime.utc(2026, 12, 6, 12),
      notes: '说明',
      files: [MoUpdateFile(path: 'Moduo.exe', size: exe.length, sha256: c.sha256.convert(exe).toString())]);

  MoUpdateResult available({int build = 2}) => MoUpdateResult(MoUpdateStatus.available,
      manifest: manifest(build: build),
      currentVersion: '0.1.0',
      currentBuild: 1,
      manifestUrl: 'http://127.0.0.1:${server.port}/m/manifest.json');

  MoAppUpdates make(_FakeCheck check, {MoUpdateApply? apply}) => MoAppUpdates(
        check: check,
        downloader: MoUpdateDownloader(appDir: app, client: () => http.Client(), env: const {'MODUO_PROFILE': 'unit'}),
        apply: apply ?? MoUpdateApply(appDir: app, env: const {}),
        canDownload: () => true,
        retryDelays: const [Duration(milliseconds: 200)],
      );

  Future<void> until(bool Function() cond) async {
    for (var i = 0; i < 300 && !cond(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  test('自动更新开着、自动查到：后台下，下好进「已准备好」，提示一次（不出「有新版本」那条）；再查同一个版本不再下、不再提示', () async {
    served['/m/files/Moduo.exe'] = exe;
    final u = make(_FakeCheck(available()));
    var found = 0, ready = 0;
    final phases = <MoAppUpdatePhase>[];
    u.onAutoFound = (_) => found++;
    u.onReady = (_) => ready++;
    u.addListener(() => phases.add(u.phase));
    await u.checkNow(manual: false);
    await until(() => u.phase == MoAppUpdatePhase.ready);
    expect(u.phase, MoAppUpdatePhase.ready);
    expect(phases, containsAllInOrder([MoAppUpdatePhase.downloading, MoAppUpdatePhase.verifying, MoAppUpdatePhase.ready]));
    expect((found, ready), (0, 1));
    expect(u.navTrailing, MoUpdateText.navUpdate);
    expect(u.readyStage, p.join(app, '.update', '0.2.0+2'));
    expect(File(p.join(app, '.update', '0.2.0+2', 'plan.txt')).existsSync(), isTrue);
    // 程序目录里的文件没动
    expect(File(p.join(app, 'Moduo.exe')).readAsBytesSync(), [1, 2, 3]);
    await u.checkNow(manual: false);
    await u.checkNow();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    expect(ready, 1);
  });

  test('自动更新关着：手点「检查更新」查到只写「有新版本」，不下；点「下载」才下', () async {
    served['/m/files/Moduo.exe'] = exe;
    final u = make(_FakeCheck(available()));
    await u.load();
    await u.setAutoCheck(false);
    await u.checkNow();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(u.phase, MoAppUpdatePhase.available);
    expect(requests, 0);
    await u.download();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    expect(u.phase, MoAppUpdatePhase.ready);
  });

  test('「取消」：停下、回到「有新版本」，这个版本不再自动下；点「下载」接着下；构建号更大的新版本照常自动下', () async {
    served['/m/files/Moduo.exe'] = exe;
    slow.add('/m/files/Moduo.exe');
    final check = _FakeCheck(available());
    final u = make(check);
    await u.checkNow(manual: false);
    await until(() => u.phase == MoAppUpdatePhase.downloading && u.downloadDone > 0);
    u.cancelDownload();
    await until(() => u.phase == MoAppUpdatePhase.available);
    expect(u.phase, MoAppUpdatePhase.available);
    expect((await SharedPreferences.getInstance()).getInt(MoAppUpdates.noAutoKey), 2);
    expect(File(p.join(app, '.update', '0.2.0+2', 'files', 'Moduo.exe.part')).existsSync(), isTrue);
    final before = requests;
    await u.checkNow(manual: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(u.phase, MoAppUpdatePhase.available);
    expect(requests, before);
    slow.clear();
    await u.download();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    expect(u.phase, MoAppUpdatePhase.ready);
    // 构建号更大的
    served['/m/files/Moduo.exe'] = exe;
    check.result = available(build: 3);
    (await SharedPreferences.getInstance()).setInt(MoAppUpdates.noAutoKey, 2);
    final u2 = make(check);
    await u2.checkNow(manual: false);
    await until(() => u2.phase == MoAppUpdatePhase.ready);
    expect(u2.phase, MoAppUpdatePhase.ready);
  });

  test('「退出时更新」：交给换版那一侧、记住；重开以后还是「已准备好」、照样退出时换', () async {
    served['/m/files/Moduo.exe'] = exe;
    final apply = MoUpdateApply(appDir: app, env: const {});
    final u = make(_FakeCheck(available()), apply: apply);
    await u.checkNow();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    await u.setApplyOnExit(true);
    expect(apply.pendingOnExit, isTrue);
    expect(apply.pendingStage, u.readyStage);

    final apply2 = MoUpdateApply(appDir: app, env: const {});
    final u2 = make(_FakeCheck(available()), apply: apply2);
    await u2.load();
    expect(u2.phase, MoAppUpdatePhase.ready);
    expect(u2.applyOnExit, isTrue);
    expect(apply2.pendingOnExit, isTrue);
    await u2.setApplyOnExit(false);
    expect(apply2.pendingStage, isNull);
  });

  test('「重启并更新」：记下要换（重启那种），走外壳给的退出流程', () async {
    served['/m/files/Moduo.exe'] = exe;
    final apply = MoUpdateApply(appDir: app, env: const {});
    final u = make(_FakeCheck(available()), apply: apply);
    var exits = 0;
    u.exitApp = () async => exits++;
    await u.checkNow();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    await u.restartAndUpdate();
    expect(exits, 1);
    expect(apply.pendingStage, u.readyStage);
    expect(apply.pendingOnExit, isFalse);
  });

  test('连不上：「下载 0.2.0 失败」，过一会儿自己接着下，服务好了就准备好', () async {
    final u = make(_FakeCheck(available()));
    await u.checkNow();
    await until(() => u.phase == MoAppUpdatePhase.downloadFailed);
    expect(u.phase, MoAppUpdatePhase.downloadFailed);
    expect(u.downloadFail, MoUpdateDownloadFail.unreachable);
    served['/m/files/Moduo.exe'] = exe;
    await until(() => u.phase == MoAppUpdatePhase.ready);
    expect(u.phase, MoAppUpdatePhase.ready);
  });

  test('换回旧版以后：「更新失败、已换回」一直写着，不再自动下；重开以后照旧；点「重试」回到「已准备好」', () async {
    served['/m/files/Moduo.exe'] = exe;
    final u = make(_FakeCheck(available()));
    await u.checkNow();
    await until(() => u.phase == MoAppUpdatePhase.ready);
    MoUpdateApplyResult? told;
    u.onApplied = (r) => told = r;
    // 新版起不来、moduo-update.exe 换回旧文件（暂存文件挪回暂存目录），旧版起来读到的结果
    await u.applied(MoUpdateApplyResult.parse('fail\t0.2.0\t2\t0.1.0\t1\tstart\t新版启动后退出了'));
    expect(told!.rolledBack, isTrue);
    expect(u.phase, MoAppUpdatePhase.applyFailed);
    expect(u.navTrailing, MoUpdateText.navUpdate);
    await u.checkNow(manual: false);
    expect(u.phase, MoAppUpdatePhase.applyFailed);

    final u2 = make(_FakeCheck(available()));
    await u2.load();
    expect(u2.phase, MoAppUpdatePhase.applyFailed);
    expect(u2.lastApply!.fromVersion, '0.1.0');
    final before = requests;
    await u2.checkNow(manual: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(u2.phase, MoAppUpdatePhase.applyFailed);
    expect(requests, before);
    await u2.download();
    await until(() => u2.phase == MoAppUpdatePhase.ready);
    expect(u2.phase, MoAppUpdatePhase.ready);
    expect(u2.lastApply, isNull);
  });

  test('换上以后：记着的清单就是装着的版本，留作「已更新到」提示条的更新说明，不再算「有新版本」', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(MoAppUpdates.availableKey, manifest(build: 2).toJsonText());
    final u = MoAppUpdates(
        check: MoUpdateCheck(urls: const ['http://127.0.0.1/m/manifest.json'], current: () async => ('0.2.0', 2)),
        downloader: MoUpdateDownloader(appDir: app, env: const {}),
        canDownload: () => true);
    await u.applied(MoUpdateApplyResult.parse('ok\t0.2.0\t2\t0.1.0\t1'));
    expect(u.justInstalled?.version, '0.2.0');
    expect(u.phase, MoAppUpdatePhase.idle);
    expect(u.lastApply!.ok, isTrue);
    expect(prefs.getString(MoAppUpdates.availableKey), isNull);
  });
}
