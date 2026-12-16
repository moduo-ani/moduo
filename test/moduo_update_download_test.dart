// 自动更新：只下变了的文件、断了接着下（Range）、文件被改过就整个不算准备好、镜像按顺序试、
// 下载器和 dkp 等不在这一步换、地址规矩；换版那一侧的结果文件、启动标记和跑稳后的清理。
// 服务只听 127.0.0.1，程序目录是临时目录。
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/moduo/update/mo_update_download.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:path/path.dart' as p;

void main() {
  late HttpServer server;
  final served = <String, List<int>>{};
  final requests = <String>[];
  final ranges = <String, String>{};
  // 第一次请求这个路径时只发这么多字节就断开
  final cutOnce = <String, int>{};
  late Directory tmp;
  late String app;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = Uri.decodeComponent(req.uri.path);
      requests.add(path);
      final body = served[path];
      final range = req.headers.value('range');
      if (range != null) ranges[path] = range;
      if (body == null) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      var start = 0;
      if (range != null && range.startsWith('bytes=')) {
        start = int.parse(range.substring(6, range.length - 1));
        req.response.statusCode = 206;
        req.response.headers.set('content-range', 'bytes $start-${body.length - 1}/${body.length}');
      }
      req.response.contentLength = body.length - start;
      final cut = cutOnce.remove(path);
      if (cut != null) {
        // 发了一半就断：先发头，拿到底下的连接，写一半再掐掉
        final s = await req.response.detachSocket();
        s.add(body.sublist(start, start + cut));
        await s.flush();
        s.destroy();
        return;
      }
      req.response.add(body.sublist(start));
      await req.response.close();
    });
  });
  tearDownAll(() => server.close(force: true));

  setUp(() {
    served.clear();
    requests.clear();
    ranges.clear();
    cutOnce.clear();
    tmp = Directory.systemTemp.createTempSync('mo-upd-dl-');
    app = p.join(tmp.path, 'app');
    Directory(app).createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  final rnd = Random(7);
  List<int> bytes(int n) => List<int>.generate(n, (_) => rnd.nextInt(256));
  String sha(List<int> b) => c.sha256.convert(b).toString();
  void put(String rel, List<int> b) {
    final f = File(p.joinAll([app, ...rel.split('/')]));
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(b);
  }

  Uri base() => Uri.parse('http://127.0.0.1:${server.port}/m/manifest.json');

  MoUpdateDownloader dl() => MoUpdateDownloader(appDir: app, client: () => http.Client(), env: const {'MODUO_PROFILE': 'unit'});

  /// 新版：Moduo.exe 变了，zlib.dll 没变，data/new.bin 是新加的；下载器、dkp 的项不该下
  MoUpdateManifest newVersion({List<String> urls = const [], int bigSize = 300000}) {
    final exe = bytes(bigSize), zlib = bytes(1000), nw = bytes(5000), nox = bytes(100), dkp = bytes(100);
    put('Moduo.exe', bytes(bigSize)); // 旧的
    put('zlib.dll', zlib);
    put('qbittorrent-nox/qbittorrent-nox.exe', bytes(100));
    for (final (rel, b) in [('Moduo.exe', exe), ('zlib.dll', zlib), ('data/new.bin', nw), ('qbittorrent-nox/qbittorrent-nox.exe', nox), ('dkp/x.bin', dkp)]) {
      served['/m/files/$rel'] = b;
      served['/mirror2/$rel'] = b;
    }
    return MoUpdateManifest(version: '0.2.0', build: 2, publishedAt: DateTime.utc(2026, 12, 6), urls: urls, files: [
      MoUpdateFile(path: 'Moduo.exe', size: exe.length, sha256: sha(exe)),
      MoUpdateFile(path: 'zlib.dll', size: zlib.length, sha256: sha(zlib)),
      MoUpdateFile(path: 'data/new.bin', size: nw.length, sha256: sha(nw)),
      MoUpdateFile(path: 'qbittorrent-nox/qbittorrent-nox.exe', size: nox.length, sha256: sha(nox)),
      MoUpdateFile(path: 'dkp/x.bin', size: dkp.length, sha256: sha(dkp)),
    ]);
  }

  test('路径规矩：下载器、dkp、Anime、logs、.update、..、反斜杠、盘符一律不动', () {
    expect(moUpdatePathAllowed('Moduo.exe'), isTrue);
    expect(moUpdatePathAllowed('data/flutter_assets/a.json'), isTrue);
    for (final bad in ['qbittorrent-nox/qbittorrent-nox.exe', 'dkp/a', 'Anime/a', 'LOGS/x', '.update/x', '../x', 'a/../b', 'a\\b', 'C:/x', '/x', '']) {
      expect(moUpdatePathAllowed(bad), isFalse, reason: bad);
    }
  });

  test('只下变了的文件，写 plan.txt；准备好以后 isReady', () async {
    final m = newVersion();
    final d = dl();
    expect(d.isReady(m), isFalse);
    final progress = <int>[];
    final r = await d.run(m, base(), currentVersion: '0.1.0', currentBuild: 1, onProgress: (done, total) => progress.add(done));
    expect(r.ok, isTrue);
    expect(r.fileCount, 2);
    expect(requests.toSet(), {'/m/files/Moduo.exe', '/m/files/data/new.bin'});
    final plan = File(p.join(app, '.update', '0.2.0+2', 'plan.txt')).readAsLinesSync();
    expect(plan.first, 'moduo-update-plan\t1');
    expect(plan, contains('from\t0.1.0\t1'));
    expect(plan, contains('to\t0.2.0\t2'));
    expect(plan.where((l) => l.startsWith('file\t')).map((l) => l.split('\t')[3]).toList(), ['Moduo.exe', 'data/new.bin']);
    expect(File(p.join(app, '.update', '0.2.0+2', 'files', 'data', 'new.bin')).readAsBytesSync(), served['/m/files/data/new.bin']);
    expect(progress.last, m.files[0].size + m.files[2].size);
    expect(d.isReady(m), isTrue);
    // 程序目录里的文件一个没动
    expect(File(p.join(app, 'zlib.dll')).existsSync(), isTrue);
    expect(File(p.join(app, 'data', 'new.bin')).existsSync(), isFalse);
  });

  test('断了接着下：第二次带 Range 从断的地方接着下，内容对', () async {
    final m = newVersion();
    cutOnce['/m/files/Moduo.exe'] = 120000;
    final d = dl();
    final r1 = await d.run(m, base(), currentVersion: '0.1.0', currentBuild: 1);
    expect(r1.ok, isFalse);
    expect(r1.failKind, MoUpdateDownloadFail.unreachable);
    final part = File(p.join(app, '.update', '0.2.0+2', 'files', 'Moduo.exe.part'));
    expect(part.lengthSync(), 120000);
    final r2 = await d.run(m, base(), currentVersion: '0.1.0', currentBuild: 1);
    expect(r2.ok, isTrue);
    expect(ranges['/m/files/Moduo.exe'], 'bytes=120000-');
    expect(File(p.join(app, '.update', '0.2.0+2', 'files', 'Moduo.exe')).readAsBytesSync(), served['/m/files/Moduo.exe']);
  });

  test('有一个文件被改过：丢掉，整个不算准备好（不写 plan.txt）', () async {
    final m = newVersion();
    served['/m/files/data/new.bin']![10] ^= 0xff;
    final d = dl();
    final r = await d.run(m, base(), currentVersion: '0.1.0', currentBuild: 1);
    expect(r.ok, isFalse);
    expect(r.failKind, MoUpdateDownloadFail.invalid);
    expect(File(p.join(app, '.update', '0.2.0+2', 'plan.txt')).existsSync(), isFalse);
    expect(File(p.join(app, '.update', '0.2.0+2', 'files', 'data', 'new.bin.part')).existsSync(), isFalse);
    expect(d.isReady(m), isFalse);
  });

  test('镜像按顺序试：第一个没有文件，第二个有', () async {
    final port = server.port;
    final m = newVersion(urls: ['http://127.0.0.1:$port/nothing/', 'http://127.0.0.1:$port/mirror2/']);
    final r = await dl().run(m, base(), currentVersion: '0.1.0', currentBuild: 1);
    expect(r.ok, isTrue);
    expect(requests, containsAll(['/nothing/Moduo.exe', '/mirror2/Moduo.exe']));
  });

  test('地址规矩：正式地址只认 https；本机 http 只在测试配置下认；清单没写镜像用旁边的 files/', () {
    final m = MoUpdateManifest(version: '1', build: 2, publishedAt: DateTime.utc(2026), urls: const [
      'http://example.com/a/',
      'https://cdn.example.com/m/0.2.0',
      'http://127.0.0.1:9/x/',
    ]);
    final prod = MoUpdateDownloader(appDir: app, env: const {});
    expect(prod.fileBases(m, Uri.parse('https://x/manifest.json')).map((u) => u.toString()).toList(), ['https://cdn.example.com/m/0.2.0/']);
    final test = MoUpdateDownloader(appDir: app, env: const {'MODUO_PROFILE': 't'});
    expect(test.fileBases(m, Uri.parse('https://x/manifest.json')).length, 2);
    final none = MoUpdateManifest(version: '1', build: 2, publishedAt: DateTime.utc(2026));
    expect(prod.fileBases(none, Uri.parse('https://r.example.com/moduo/manifest.json')).single.toString(), 'https://r.example.com/moduo/files/');
  });

  test('换新版本时删掉别的版本的暂存目录，run 和记录不动', () async {
    final upd = Directory(p.join(app, '.update'))..createSync();
    Directory(p.join(upd.path, '0.1.5+1', 'files')).createSync(recursive: true);
    Directory(p.join(upd.path, 'run')).createSync();
    File(p.join(upd.path, 'added.txt')).writeAsStringSync('x\n');
    final r = await dl().run(newVersion(), base(), currentVersion: '0.1.0', currentBuild: 1);
    expect(r.ok, isTrue);
    expect(Directory(p.join(upd.path, '0.1.5+1')).existsSync(), isFalse);
    expect(Directory(p.join(upd.path, 'run')).existsSync(), isTrue);
    expect(File(p.join(upd.path, 'added.txt')).existsSync(), isTrue);
  });

  group('换版那一侧', () {
    test('result.txt：换好了、新版起不来换回旧版、等不到退出', () {
      final ok = MoUpdateApplyResult.parse('ok\t0.2.0\t2\t0.1.0\t1\n')!;
      expect((ok.ok, ok.toVersion, ok.toBuild, ok.fromVersion, ok.badBuild), (true, '0.2.0', 2, '0.1.0', false));
      final bad = MoUpdateApplyResult.parse('fail\t0.2.0\t2\t0.1.0\t1\tstart\t新版启动后退出了（退出码 3）\n')!;
      expect((bad.ok, bad.stage, bad.badBuild), (false, 'start', true));
      expect(MoUpdateApplyResult.parse('fail\t0.2.0\t2\t0.1.0\t1\tbusy\t摩多或下载器没有退出')!.badBuild, isFalse);
      expect(MoUpdateApplyResult.parse('乱写'), isNull);
    });

    test('新版起来了：读结果（读完删掉）、写启动标记；跑稳后删 .old、暂存、run、记录，added.txt 留着', () async {
      final upd = Directory(p.join(app, '.update'))..createSync();
      File(p.join(upd.path, 'result.txt')).writeAsStringSync('ok\t0.2.0\t2\t0.1.0\t1\n');
      File(p.join(upd.path, 'applied.txt'))
          .writeAsStringSync('moduo-update-applied\t1\nfrom\t0.1.0\t1\nto\t0.2.0\t2\nswap\t1\tModuo.exe\nswap\t0\tdata/new.bin\nswap\t1\tdata/a.dll\ndone\n');
      File(p.join(upd.path, 'added.txt')).writeAsStringSync('data/new.bin\n');
      Directory(p.join(upd.path, '0.2.0+2', 'files')).createSync(recursive: true);
      Directory(p.join(upd.path, 'run')).createSync();
      put('Moduo.exe.old', [1]);
      put('data/a.dll.old', [1]);
      put('dkp/keep.old', [1]); // 不在记录里的 .old 不动
      final a = MoUpdateApply(appDir: app, env: const {'MODUO_PROFILE': 'unit', 'MODUO_TEST_UPDATE_STABLE_SECONDS': '0'});
      final r = await a.onShellReady(ownBuild: 2);
      expect(r!.ok, isTrue);
      expect(File(p.join(upd.path, 'result.txt')).existsSync(), isFalse);
      expect(File(p.join(upd.path, 'started-2.txt')).existsSync(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100)); // stableDelay 0：清理已经跑过
      expect(File(p.join(app, 'Moduo.exe.old')).existsSync(), isFalse);
      expect(File(p.join(app, 'data', 'a.dll.old')).existsSync(), isFalse);
      expect(File(p.join(app, 'dkp', 'keep.old')).existsSync(), isTrue);
      expect(Directory(p.join(upd.path, '0.2.0+2')).existsSync(), isFalse);
      expect(Directory(p.join(upd.path, 'run')).existsSync(), isFalse);
      expect(File(p.join(upd.path, 'applied.txt')).existsSync(), isFalse);
      expect(File(p.join(upd.path, 'started-2.txt')).existsSync(), isFalse);
      expect(File(p.join(upd.path, 'added.txt')).existsSync(), isTrue);
    });

    test('记录写的是别的构建（换回了旧版、或者换到一半）：不写标记、不清理', () async {
      final upd = Directory(p.join(app, '.update'))..createSync();
      File(p.join(upd.path, 'applied.txt')).writeAsStringSync('moduo-update-applied\t1\nto\t0.2.0\t2\nswap\t1\tModuo.exe\n');
      put('Moduo.exe.old', [1]);
      final a = MoUpdateApply(appDir: app, env: const {'MODUO_PROFILE': 'unit', 'MODUO_TEST_UPDATE_STABLE_SECONDS': '0'});
      await a.onShellReady(ownBuild: 2); // 没有 done：换到一半
      await a.onShellReady(ownBuild: 1); // 别的构建
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(File(p.join(upd.path, 'started-2.txt')).existsSync(), isFalse);
      expect(File(p.join(app, 'Moduo.exe.old')).existsSync(), isTrue);
    });

    test('没有 plan.txt 不起 moduo-update.exe；下次退出时更新可以开关', () async {
      final a = MoUpdateApply(appDir: app, env: const {});
      a.setOnExit(p.join(app, '.update', '0.2.0+2'));
      expect(a.pendingOnExit, isTrue);
      expect(await a.launchPendingOnExit(), isFalse);
      a.setOnExit(null);
      expect(a.pendingOnExit, isFalse);
      expect(jsonEncode(a.pendingStage), 'null');
    });
  });
}
