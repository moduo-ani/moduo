// 可选的联调测试：起本机的服务端可执行文件（只听 127.0.0.1，随机端口），
// 识别和找番的几种请求各走一遍，测完按 PID 停掉。只在设了 MODUO_SERVER_EXE 和 MODUO_SERVER_DB 时跑：
//
//   MODUO_SERVER_EXE=<服务端的 server.exe> MODUO_SERVER_DB=<条目库 .db> \
//     flutter test --no-pub test/moduo_service_live_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

void main() {
  final exe = Platform.environment['MODUO_SERVER_EXE'];
  final db = Platform.environment['MODUO_SERVER_DB'];
  final skip = exe == null || db == null || !File(exe).existsSync() || !File(db).existsSync();
  Process? server;
  late Uri base;

  setUpAll(() async {
    if (skip) return;
    // 服务端在它自己的仓库目录里跑（要用 data/ 下的繁简表）。
    final repo = File(exe).parent.parent.path;
    final port = await _freePort();
    server = await Process.start(exe, ['--db', db, '--host', '127.0.0.1', '--port', '$port'], workingDirectory: repo);
    final ready = Completer<void>();
    server!.stdout.transform(utf8.decoder).listen((s) {
      if (s.contains('127.0.0.1:$port') && !ready.isCompleted) ready.complete();
    });
    server!.stderr.drain<void>();
    await ready.future.timeout(const Duration(seconds: 30));
    base = Uri.parse('http://127.0.0.1:$port');
  });

  tearDownAll(() async {
    final p = server;
    if (p == null) return;
    p.kill();
    await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
      Process.killPid(p.pid, ProcessSignal.sigkill);
      return -1;
    });
  });

  test('识别和找番走本机的摩多服务', () async {
    final client = MoBangumiClient(
      httpClient: http.Client(),
      version: '0.1.0',
      enabled: () => true,
      discoverEnabled: () => true,
      endpoint: () => MoBgmEndpoint.moduo(apiBases: [base]),
      minInterval: Duration.zero,
    );
    final repo = MoBangumiRepository(client, MoMemoryBangumiCache());
    final r = await MoRecognizer(repo).recognize(const MoRecGroup(groupDir: '葬送的芙莉莲', files: [
      MoRecFile(relPath: '葬送的芙莉莲/[Sub] Sousou no Frieren - 01 [1080p].mkv', title: 'Sousou no Frieren', episode: 1, kind: 'episode', searchTitles: ['葬送的芙莉莲']),
      MoRecFile(relPath: '葬送的芙莉莲/[Sub] Sousou no Frieren - 02 [1080p].mkv', title: 'Sousou no Frieren', episode: 2, kind: 'episode', searchTitles: ['葬送的芙莉莲']),
    ]));
    expect(r.state, MoRecState.auto);
    expect(r.subject?.id, 400602);
    expect(r.files.length, 2);
    expect((await repo.calendar()).value, isNotEmpty);
    final season = await repo.browse(year: 2026, month: 10, cat: 1);
    expect(season.value.items, isNotEmpty);
    final tagged = await repo.find('', tags: const ['百合'], sort: 'rank', limit: 50);
    expect(tagged.value.items, isNotEmpty);
    final found = await repo.find('孤独摇滚');
    expect(found.value.items.first.displayName, contains('孤独摇滚'));
    final item = (await repo.catalogSubject(400602)).value!;
    expect(item.mikanId, isNotNull, reason: '条目里带了蜜柑 id');
    final meta = await client.meta() as Map;
    expect(meta['data_version'], isNotEmpty);
  }, skip: skip ? '没设 MODUO_SERVER_EXE / MODUO_SERVER_DB，跳过' : false, timeout: const Timeout(Duration(minutes: 2)));
}

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}
