import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';

import '../tool/fake_proxy/fake_proxy.dart';
import '../tool/fake_qbittorrent/fake_qbittorrent.dart';

/// qBittorrent WebUI 客户端，对着本机假服务测，不连真的 qBittorrent。
void main() {
  late FakeQbittorrent fake;

  MoQbitClient client({String user = 'admin', String pass = 'secret-pass'}) =>
      MoQbitClient(baseUrl: fake.uri, username: user, password: () async => pass);

  tearDown(() async => fake.close());

  test('连 WebUI 一律直连：底座给所有 HttpClient 装了代理时也不走', () async {
    fake = FakeQbittorrent();
    await fake.start();
    final proxy = FakeProxy();
    await proxy.start();
    addTearDown(proxy.close);
    // 模拟底座的 NipaHttpOverrides：系统代理开着，所有地址都送进代理。
    await HttpOverrides.runZoned(() async {
      final v = await client().connect();
      expect(v.display, '5.0.2');
    }, createHttpClient: (ctx) {
      final c = _PlainOverrides().createHttpClient(ctx);
      c.findProxy = (_) => 'PROXY 127.0.0.1:${proxy.httpPort}';
      return c;
    });
    expect(proxy.log, isEmpty);
    expect(proxy.rejected, isEmpty);
  });

  group('5.0（WebAPI 2.11）', () {
    setUp(() async {
      fake = FakeQbittorrent();
      await fake.start();
    });

    test('登录、读版本；会话只在内存里，每个请求带 Referer', () async {
      final c = client();
      final v = await c.connect();
      expect(v.display, '5.0.2');
      expect(v.usesStopStart, isTrue);
      expect(c.hasSession, isTrue);
      expect(fake.requests.where((r) => r.path != '/api/v2/auth/login').every((r) => r.hadCookie), isTrue);
    });

    test('加磁链：保存路径、分类、标签、先停着（5.0 叫 stopped）', () async {
      final c = client();
      await c.connect();
      await c.add(
        urls: ['magnet:?xt=urn:btih:${'ab' * 20}&dn=%5BGroup%5D%20Show%20-%2004%20%5B1080p%5D'],
        savePath: '/downloads/anime/',
        category: 'moduo',
        tags: ['moduo', 'bgm:568244', 'ep:4'],
        stopped: true,
        sequential: true,
      );
      final t = fake.torrents['ab' * 20]!;
      expect(t['name'], '[Group] Show - 04 [1080p]');
      expect(t['save_path'], '/downloads/anime/');
      expect(t['category'], 'moduo');
      expect(t['tags'], 'moduo, bgm:568244, ep:4');
      expect(t['state'], 'stoppedDL');
      expect(t['_sequential'], isTrue);
      final listed = (await c.torrents()).single;
      expect(listed.addedByModuo, isTrue);
      expect(listed.subjectId, 568244);
      expect(listed.episode, 4);
      expect(listed.status, MoQbitStatus.paused);
    });

    test('停 / 开始走 stop、start；删除默认留文件', () async {
      final h = fake.addTorrent('A', dlspeed: 1000);
      final c = client();
      await c.stop([h]);
      expect(fake.torrents[h]!['state'], 'stoppedDL');
      await c.start([h]);
      expect(fake.torrents[h]!['state'], 'downloading');
      await c.delete([h], deleteFiles: false);
      expect(fake.deletions.single.deleteFiles, isFalse);
      expect(fake.requests.map((r) => r.path), containsAll(['/api/v2/torrents/stop', '/api/v2/torrents/start']));
    });

    test('文件不见了的：直接开始没有用，先重新检查才会下', () async {
      final h = fake.addTorrent('A');
      fake.torrents[h]!.addAll({'state': 'missingFiles', 'progress': 0.0});
      final c = client();
      await c.start([h]);
      expect(fake.torrents[h]!['state'], 'missingFiles');
      await c.recheck([h]);
      await c.start([h]);
      expect(fake.torrents[h]!['state'], 'downloading');
    });

    test('种子文件也能加；坏的种子报 rejected', () async {
      final c = client();
      await c.add(torrent: (name: '[Group] Movie.torrent', bytes: [1, 2, 3]));
      expect(fake.torrents.values.single['name'], '[Group] Movie');
      await expectLater(
        c.add(urls: ['https://example.com/bad']),
        throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.rejected)),
      );
    });

    test('增量同步：第一次全量，之后只给变了的字段，删掉的单独列出', () async {
      final a = fake.addTorrent('A', progress: 0.2, dlspeed: 1000);
      final b = fake.addTorrent('B', progress: 1);
      final c = client();
      final state = MoQbitSyncState();
      state.apply(await c.syncMainData(state.rid));
      expect(state.torrents, hasLength(2));
      expect(state.server.dlSpeed, 1000);

      fake.torrents[a]!['progress'] = 0.5;
      fake.torrents.remove(b);
      final delta = await c.syncMainData(state.rid);
      expect(delta['full_update'], isNull);
      expect((delta['torrents'] as Map)[a], {'progress': 0.5});
      expect(delta['torrents_removed'], [b]);
      state.apply(delta);
      expect(state.torrents.single.progress, 0.5);
      expect(state.torrents.single.name, 'A');
    });

    test('剩余空间：读 server_state.free_space_on_disk，增量同步时没变就保留', () async {
      fake.addTorrent('A');
      fake.freeSpace = 12 * 1024 * 1024 * 1024;
      final c = client();
      final state = MoQbitSyncState();
      state.apply(await c.syncMainData(state.rid));
      expect(state.server.freeSpace, 12 * 1024 * 1024 * 1024);
      state.apply(await c.syncMainData(state.rid));
      expect(state.server.freeSpace, 12 * 1024 * 1024 * 1024);
      fake.freeSpace = 3 * 1024 * 1024 * 1024;
      state.apply(await c.syncMainData(state.rid));
      expect(state.server.freeSpace, 3 * 1024 * 1024 * 1024);
      expect(const MoQbitServerState().freeSpace, isNull);
    });

    test('分类、标签、限速模式、默认保存路径', () async {
      final h = fake.addTorrent('A');
      final c = client();
      await c.createCategory('moduo', savePath: '/downloads/moduo/');
      expect(await c.categories(), {'moduo': '/downloads/moduo/'});
      await c.addTags([h], ['moduo', 'ep:4']);
      expect(fake.torrents[h]!['tags'], 'moduo, ep:4');
      expect(await c.speedLimitsMode(), isFalse);
      await c.toggleSpeedLimitsMode();
      expect(await c.speedLimitsMode(), isTrue);
      expect(await c.defaultSavePath(), '/downloads/');
    });

    test('会话过期：重新登录一次再试，用户无感', () async {
      final c = client();
      await c.connect();
      fake.expireSessions();
      expect(await c.torrents(), isEmpty);
      expect(fake.requests.where((r) => r.path == '/api/v2/auth/login'), hasLength(2));
    });

    test('密码不对：报 authFailed，不自动重试；错太多次被封 IP 报 banned', () async {
      final c = client(pass: 'wrong');
      await expectLater(
        c.connect(),
        throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.authFailed)),
      );
      expect(fake.requests.where((r) => r.path == '/api/v2/auth/login'), hasLength(1));
      for (var i = 0; i < 4; i++) {
        await expectLater(c.connect(), throwsA(isA<MoQbitException>()));
      }
      await expectLater(
        client().connect(),
        throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.banned)),
      );
    });

    test('断线：连不上报 unreachable；同一个地址恢复后照常', () async {
      final c = client();
      await c.connect();
      await fake.close();
      await expectLater(
        c.torrents(),
        throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.unreachable)),
      );
      await fake.start();
      expect(await c.torrents(), isEmpty);
    });

    test('错误信息里没有密码和 Cookie', () async {
      final c = client(pass: 'p@ss-123');
      try {
        await c.connect();
      } on MoQbitException catch (e) {
        expect(e.toString(), isNot(contains('p@ss-123')));
      }
      final ok = client();
      await ok.connect();
      fake.expireSessions();
      await fake.close();
      try {
        await ok.torrents();
      } on MoQbitException catch (e) {
        expect(e.toString(), isNot(contains('SID')));
      }
    });
  });

  group('5.2 起登录回 204（自带的 5.3.0 nox 实测发现）', () {
    setUp(() async {
      fake = FakeQbittorrent(appVersion: 'v5.3.0', apiVersion: '2.16.2', username: 'admin', password: 'secret-pass');
      await fake.start();
    });

    test('成功回 204 没有正文也算登录上；密码不对回 401 报 authFailed', () async {
      final c = client();
      expect((await c.connect()).display, '5.3.0');
      expect(c.hasSession, isTrue);
      c.close();
      await expectLater(client(pass: 'wrong').connect(),
          throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.authFailed)));
    });
  });

  group('4.6（WebAPI 2.9）', () {
    setUp(() async {
      fake = FakeQbittorrent.v46();
      await fake.start();
    });

    test('停 / 开始走 pause、resume；加任务的「先停着」叫 paused', () async {
      final c = client();
      final v = await c.connect();
      expect(v.usesStopStart, isFalse);
      final h = fake.addTorrent('A', dlspeed: 1000);
      await c.stop([h]);
      expect(fake.torrents[h]!['state'], 'pausedDL');
      expect((await c.torrents()).firstWhere((t) => t.hash == h).status, MoQbitStatus.paused);
      await c.start([h]);
      expect(fake.torrents[h]!['state'], 'downloading');
      await c.add(urls: ['magnet:?xt=urn:btih:${'cd' * 20}&dn=B'], stopped: true);
      expect(fake.torrents['cd' * 20]!['state'], 'pausedDL');
      expect(fake.requests.map((r) => r.path), containsAll(['/api/v2/torrents/pause', '/api/v2/torrents/resume']));
    });
  });

  test('别的 Cookie 名字（5.x 可以按端口起名）也能认', () async {
    fake = FakeQbittorrent(cookieName: 'QBT_SID_8080');
    await fake.start();
    final c = client();
    await c.connect();
    expect(await c.torrents(), isEmpty);
  });

  test('状态归类：5.0 和 4.6 的名字都认', () {
    expect(moQbitStatusOf('stoppedUP', 1), MoQbitStatus.completed);
    expect(moQbitStatusOf('pausedUP', 1), MoQbitStatus.completed);
    expect(moQbitStatusOf('stalledUP', 1), MoQbitStatus.seeding);
    expect(moQbitStatusOf('queuedDL', 0.1), MoQbitStatus.queued);
    // 没下完文件就不见了是出错；以前下完过的不是。
    expect(moQbitStatusOf('missingFiles', 0), MoQbitStatus.error);
    expect(moQbitStatusOf('error', 0.4), MoQbitStatus.error);
    expect(moQbitStatusOf('missingFiles', 0, completed: true), MoQbitStatus.filesGone);
    // 文件删掉以后下载器把进度报成 0，完成时间还留着；没下完的完成时间是 -1。
    // 重新下载过的，一共收的比文件大：写现在有多少，不写一共收了多少。
    expect(MoQbitTorrent.fromJson('a', const {'name': 'a', 'state': 'downloading', 'progress': 0.25, 'size': 800, 'downloaded': 1000}).have, 200);
    MoQbitTorrent t(int completionOn) => MoQbitTorrent(hash: 'a', name: 'a', state: 'missingFiles', completionOn: completionOn);
    expect(t(1797638814).status, MoQbitStatus.filesGone);
    expect(t(-1).status, MoQbitStatus.error);
    expect(moQbitStatusOf('metaDL', 0), MoQbitStatus.downloading);
  });
}

class _PlainOverrides extends HttpOverrides {}
