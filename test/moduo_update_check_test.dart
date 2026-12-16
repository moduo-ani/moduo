// 摩多自己的更新检查：没地址时零请求；本机服务上的签名清单能验、能比版本；
// 改过的、别的钥匙签的、取不到的都算失败（不报「有新版本」）；测试地址只认本机。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/update/mo_minisign.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';

void main() {
  late MoMinisignSecretKey sk;
  late MoMinisignSecretKey other;
  late HttpServer server;
  final served = <String, List<int>>{};
  var requests = 0;

  setUpAll(() async {
    sk = await MoMinisignSecretKey.generate();
    other = await MoMinisignSecretKey.generate();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests++;
      final body = served[req.uri.path];
      if (body == null) {
        req.response.statusCode = 404;
      } else {
        req.response.add(body);
      }
      await req.response.close();
    });
  });
  tearDownAll(() => server.close(force: true));
  setUp(() {
    served.clear();
    requests = 0;
  });

  String url(String path) => 'http://127.0.0.1:${server.port}$path';

  Future<void> publish(int build, {MoMinisignSecretKey? signer, bool tamper = false}) async {
    final m = MoUpdateManifest(
        version: '0.$build.0', build: build, publishedAt: DateTime.utc(2026, 12, 6), notes: '说明', downloadPage: 'https://example.com/moduo');
    final bytes = utf8.encode(m.toJsonText());
    served['/m/manifest.json.minisig'] = utf8.encode(await (signer ?? sk).sign(bytes, trustedComment: m.trustedComment));
    if (tamper) bytes[bytes.length ~/ 2] ^= 1;
    served['/m/manifest.json'] = bytes;
  }

  MoUpdateCheck check({List<String>? urls}) => MoUpdateCheck(
      urls: urls ?? [url('/m/manifest.json')], client: () => http.Client(), key: sk.public, current: () async => ('0.3.0', 3));

  test('没有发布地址：notConfigured，一个请求也不发', () async {
    var built = 0;
    final r = await MoUpdateCheck(urls: const [], client: () {
      built++;
      return http.Client();
    }, key: sk.public, current: () async => ('0.3.0', 3)).check();
    expect(r.status, MoUpdateStatus.notConfigured);
    expect([built, requests], [0, 0]);
    expect(moUpdateManifestUrls, isEmpty, reason: '正式版现在没有地址');
  });

  test('构建号比现在大：有新版本，带下载页和说明；一样大：已是最新', () async {
    await publish(4);
    final r = await check().check();
    expect(r.status, MoUpdateStatus.available);
    expect([r.manifest!.version, r.manifest!.downloadPage, r.manifest!.notes], ['0.4.0', 'https://example.com/moduo', '说明']);
    expect(requests, 2, reason: '清单和签名各一个');
    await publish(3);
    expect((await check().check()).status, MoUpdateStatus.upToDate);
    await publish(2);
    expect((await check().check()).status, MoUpdateStatus.upToDate, reason: '旧的不算新版本');
  });

  test('改过一个字节、别的钥匙签的、取不到：failed，不报有新版本', () async {
    await publish(9, tamper: true);
    expect((await check().check()).status, MoUpdateStatus.failed);
    await publish(9, signer: other);
    expect((await check().check()).status, MoUpdateStatus.failed);
    served.clear();
    expect((await check().check()).status, MoUpdateStatus.failed);
  });

  test('第一个地址不行就试下一个', () async {
    await publish(5);
    final r = await check(urls: [url('/nothing/manifest.json'), url('/m/manifest.json')]).check();
    expect(r.status, MoUpdateStatus.available);
  });

  test('测试地址只在测试配置下、只认本机的 http', () {
    expect(moTestUpdateUrl({'MODUO_TEST_UPDATE_URL': 'http://127.0.0.1:9/m.json'}), isNull, reason: '没设 MODUO_PROFILE');
    expect(moTestUpdateUrl({'MODUO_PROFILE': 'audit-x', 'MODUO_TEST_UPDATE_URL': 'http://127.0.0.1:9/m.json'}), 'http://127.0.0.1:9/m.json');
    expect(moTestUpdateUrl({'MODUO_PROFILE': 'audit-x', 'MODUO_TEST_UPDATE_URL': 'http://localhost:9/m.json'}), isNotNull);
    expect(moTestUpdateUrl({'MODUO_PROFILE': 'audit-x', 'MODUO_TEST_UPDATE_URL': 'https://127.0.0.1/m.json'}), isNull);
    expect(moTestUpdateUrl({'MODUO_PROFILE': 'audit-x', 'MODUO_TEST_UPDATE_URL': 'http://example.com/m.json'}), isNull);
  });

  group('测试钥匙不能配正式发布地址', () {
    test('测试钥匙加发布地址算有问题；不填地址、或者换了正式钥匙都没问题', () {
      expect(moUpdateReleaseKeyProblem(keyIsTest: true, releaseUrls: ['https://example.com/manifest.json']), isNotNull);
      expect(moUpdateReleaseKeyProblem(keyIsTest: true, releaseUrls: const []), isNull);
      expect(moUpdateReleaseKeyProblem(keyIsTest: false, releaseUrls: ['https://example.com/manifest.json']), isNull);
    });

    test('仓库里的常量过这一条', () {
      expect(moUpdateReleaseKeyProblem(), isNull, reason: '换成正式钥匙（moUpdateKeyIsTest = false）之前不能填 moUpdateManifestUrls');
    });

    test('发版脚本编之前查同一条：测试钥匙加发布地址就停下，现在的仓库能过', () async {
      final tmp = await Directory.systemTemp.createTemp('moduo_keycheck');
      addTearDown(() => tmp.delete(recursive: true));
      final upd = Directory('${tmp.path}/lib/moduo/update')..createSync(recursive: true);
      File('${upd.path}/mo_update_keys.dart').writeAsStringSync(File('lib/moduo/update/mo_update_keys.dart').readAsStringSync());
      final check = File('lib/moduo/update/mo_update_check.dart').readAsStringSync();
      Future<ProcessResult> run(String root) => Process.run('python', [
            '-I',
            '-X',
            'utf8',
            '-c',
            'import sys; sys.path.insert(0, sys.argv[1]); import build_release; build_release.check_update_key(sys.argv[2])',
            '${Directory.current.path}/tool/release',
            root,
          ], stdoutEncoding: utf8, stderrEncoding: utf8);
      File('${upd.path}/mo_update_check.dart').writeAsStringSync(check);
      expect((await run(tmp.path)).exitCode, 0);
      expect((await run(Directory.current.path)).exitCode, 0);
      File('${upd.path}/mo_update_check.dart').writeAsStringSync(check.replaceFirst(
          'const List<String> moUpdateManifestUrls = [];', "const List<String> moUpdateManifestUrls = ['https://example.com/manifest.json'];"));
      final bad = await run(tmp.path);
      expect(bad.exitCode, isNot(0));
      expect('${bad.stderr}', contains('测试钥匙'));
    });
  });
}
