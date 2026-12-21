import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/download/mo_tracker_supplement.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';
import '../tool/fake_rss/fake_rss.dart';

/// 连接诊断（只读）和补充 Tracker（私有种子一律不补）。对着本机假 qBittorrent 测，
/// 不连任何真实的 Tracker 或列表地址。
void main() {
  group('读设置', () {
    test('代理：4.6 起字符串、更早的数字；对等连接走不走代理按 proxy_bittorrent / proxy_peer_connections', () {
      expect(MoQbitNetPrefs.parse({'proxy_type': 'None', 'proxy_bittorrent': true}).btViaProxy, isFalse);
      expect(MoQbitNetPrefs.parse({'proxy_type': 'SOCKS5', 'proxy_bittorrent': true}).btViaProxy, isTrue);
      expect(MoQbitNetPrefs.parse({'proxy_type': 'SOCKS5', 'proxy_bittorrent': false}).btViaProxy, isFalse);
      expect(MoQbitNetPrefs.parse({'proxy_type': -1}).btViaProxy, isFalse);
      expect(MoQbitNetPrefs.parse({'proxy_type': 2, 'proxy_peer_connections': true}).btViaProxy, isTrue);
      // 设了代理但读不到「对等连接走不走」：不知道，不显示猜的。
      expect(MoQbitNetPrefs.parse({'proxy_type': 'HTTP'}).btViaProxy, isNull);
      expect(MoQbitNetPrefs.parse({}).btViaProxy, isNull);
      expect(MoQbitNetPrefs.parse({'current_interface_address': '0.0.0.0'}).ipv4Only, isTrue);
      expect(MoQbitNetPrefs.parse({'current_interface_address': ''}).ipv4Only, isFalse);
      expect(MoQbitNetPrefs.parse({'upnp': false}).portForwarding, isFalse);
    });
  });

  group('整体诊断', () {
    final t0 = DateTime(2026, 11, 14, 12);
    const v50 = MoQbitVersion(app: 'v5.0.2', api: '2.11.2');
    const v51 = MoQbitVersion(app: 'v5.1.0', api: '2.11.4');

    MoDiagItem? item(MoNetDiagnosis d, String id) => d.items.where((x) => x.id == id).firstOrNull;

    test('firewalled：和「连入状态」同样的说法，灰点，给办法（端口号用 qBittorrent 报的）；不算问题，没有黄点', () {
      const s = MoQbitServerState(connection: 'firewalled', dhtNodes: 100);
      final prefs = MoQbitNetPrefs.parse({'listen_port': 51413, 'proxy_type': 'None', 'upnp': true});
      final early = moDiagnoseNetwork(server: s, version: v50, prefs: prefs, firewalledSince: t0, now: t0.add(const Duration(minutes: 3)));
      expect(item(early, 'reach')!.dot, MoDiagDot.neutral);
      expect(item(early, 'reach')!.result, '还没有人连入');
      expect(item(early, 'reach')!.advice.first, contains('51413'));
      expect(item(early, 'reach')!.advice.last, contains('无法解决'));
      // 12.18 加了一条防火墙的办法（第一次启动时 Windows 防火墙框里点了取消）。
      expect(item(early, 'reach')!.advice, contains(MoDiagText.firewall));
      expect(item(early, 'reach')!.advice.length, lessThanOrEqualTo(5));
      expect(early.headline, isNull);
      final late = moDiagnoseNetwork(server: s, version: v50, prefs: prefs, firewalledSince: t0, now: t0.add(const Duration(minutes: 11)));
      expect(item(late, 'reach')!.result, '外网连不进来');
      expect(item(late, 'reach')!.advice, isNotEmpty);
      expect(late.hasProblem, isFalse);
      expect(item(late, 'proxy')!.result, '未使用');
      expect(item(late, 'upnp')!.result, '已开启');
    });

    test('一句话结论按要紧程度取第一个：没有网络、端口没打开 > BT 走代理 > DHT 没起来', () {
      final all = moDiagnoseNetwork(
        server: const MoQbitServerState(connection: 'disconnected', dhtNodes: 0),
        version: v50,
        prefs: MoQbitNetPrefs.parse({'proxy_type': 'SOCKS5', 'proxy_bittorrent': true, 'upnp': false, 'dht': true}),
      );
      expect(all.headline, MoDiagText.headlineOffline);
      expect(item(all, 'dht')!.result, '0 个节点');
      expect(item(all, 'proxy')!.dot, MoDiagDot.warning);
      expect(item(all, 'upnp')!.dot, MoDiagDot.neutral);
      final proxy = moDiagnoseNetwork(
        server: const MoQbitServerState(connection: 'connected', dhtNodes: 0),
        version: v50,
        prefs: MoQbitNetPrefs.parse({'proxy_type': 'HTTP', 'proxy_bittorrent': true}),
      );
      expect(proxy.headline, MoDiagText.headlineProxy);
      final dht = moDiagnoseNetwork(server: const MoQbitServerState(connection: 'connected', dhtNodes: 0), version: v50);
      expect(dht.headline, MoDiagText.headlineDht);
      // 只有 Tracker 走代理：不算问题。
      final trackerOnly = moDiagnoseNetwork(
        server: const MoQbitServerState(connection: 'connected', dhtNodes: 10),
        version: v50,
        prefs: MoQbitNetPrefs.parse({'proxy_type': 'HTTP', 'proxy_bittorrent': false}),
      );
      expect(item(trackerOnly, 'proxy')!.result, '已使用，BT 连接不走代理');
      expect(trackerOnly.hasProblem, isFalse);
    });

    test('拿不到的项整项不出：IPv6 5.1 起才有；没读设置时没有端口映射和代理两项；DHT 关着是灰点', () {
      final d50 = moDiagnoseNetwork(server: const MoQbitServerState(connection: 'connected'), version: v50);
      expect(d50.items.map((x) => x.id), ['reach']);
      expect(d50.ipv6, isNull);
      final d51 = moDiagnoseNetwork(server: const MoQbitServerState(connection: 'connected', externalV6: '2001:db8::1'), version: v51);
      expect(item(d51, 'ipv6')!.result, '已启用');
      final none = moDiagnoseNetwork(server: const MoQbitServerState(connection: 'connected', externalV6: ''), version: v51);
      expect(item(none, 'ipv6')!.dot, MoDiagDot.neutral);
      expect(none.hasProblem, isFalse);
      final off = moDiagnoseNetwork(
          server: const MoQbitServerState(connection: 'connected', dhtNodes: 0), version: v50, prefs: MoQbitNetPrefs.parse({'dht': false}));
      expect(item(off, 'dht')!.result, '已关闭');
      expect(off.headline, isNull);
    });
  });

  group('任务为什么一直没有速度', () {
    final t0 = DateTime(2026, 11, 14, 12);
    final later = t0.add(const Duration(minutes: 11));
    const net = MoNetDiagnosis(reachability: MoReachability.connected, dhtNodes: 200);
    MoQbitTorrent t({String state = 'stalledDL', int complete = 10, int seeds = 0, List<String> tags = const []}) =>
        MoQbitTorrent(hash: 'h', name: 'n', state: state, numComplete: complete, numSeeds: seeds, tags: tags);
    MoQbitTracker tr(MoTrackerState s) => MoQbitTracker(url: 'udp://tracker.example.test:1337/announce?passkey=x', state: s);

    MoStallDiagnosis? diag(MoQbitTorrent x, {List<MoQbitTracker>? trackers, MoNetDiagnosis network = net, DateTime? now}) =>
        moDiagnoseTorrent(torrent: x, trackers: trackers, network: network, stalledSince: t0, now: now ?? later);

    test('不到 10 分钟不说；在动的、暂停的、做种的不说', () {
      expect(diag(t(), trackers: [tr(MoTrackerState.notWorking)], now: t0.add(const Duration(minutes: 9))), isNull);
      expect(diag(const MoQbitTorrent(hash: 'h', name: 'n', state: 'downloading', dlspeed: 100)), isNull);
      expect(diag(const MoQbitTorrent(hash: 'h', name: 'n', state: 'stoppedDL')), isNull);
      expect(diag(const MoQbitTorrent(hash: 'h', name: 'n', state: 'stalledUP', progress: 1)), isNull);
    });

    test('按顺序取第一个成立的原因', () {
      expect(diag(t(state: 'metaDL'))!.reason, MoStallReason.metadata);
      final both = diag(t(), trackers: [tr(MoTrackerState.notWorking)], network: const MoNetDiagnosis(reachability: MoReachability.connected, dhtNodes: 0))!;
      expect(both.reason, MoStallReason.dhtAndTrackers);
      final failed = diag(t(), trackers: [tr(MoTrackerState.notWorking), tr(MoTrackerState.unreachable), tr(MoTrackerState.notContacted)])!;
      expect(failed.reason, MoStallReason.trackersFailed);
      expect(failed.headline, '长时间无速度：Tracker 全部失败');
      expect(failed.detail, contains('「补充 Tracker」'));
      expect(diag(t(), trackers: [tr(MoTrackerState.trackerError), tr(MoTrackerState.notWorking)])!.reason, MoStallReason.trackersFailed);
      expect(diag(t(), trackers: [tr(MoTrackerState.trackerError), tr(MoTrackerState.trackerError)])!.reason, MoStallReason.trackerRejects);
      expect(diag(t(complete: 0), trackers: [tr(MoTrackerState.working)])!.reason, MoStallReason.noSeeds);
      final unreachable = diag(t(complete: 12, seeds: 0), trackers: [tr(MoTrackerState.working)])!;
      expect(unreachable.reason, MoStallReason.seedsUnreachable);
      expect(unreachable.detail, contains('全网做种 12 人'));
      expect(diag(t(complete: 12, seeds: 1), trackers: [tr(MoTrackerState.working)]), isNull);
    });

    test('私有种子不提「补充 Tracker」，换成到发布它的站上看看', () {
      final p = diag(t(tags: [MoQbitTorrent.privateTag]), trackers: [tr(MoTrackerState.notWorking)])!;
      expect(p.reason, MoStallReason.trackersFailed);
      expect(p.detail, isNot(contains('补充 Tracker')));
      expect(p.detail, contains('私有种子，只能用自带的 Tracker'));
      final viaDhtRow = diag(t(), trackers: [
        const MoQbitTracker(url: '** [DHT] **', state: MoTrackerState.disabled, message: 'This torrent is private'),
        tr(MoTrackerState.trackerError),
      ])!;
      expect(viaDhtRow.detail, contains('私有种子'));
    });

    test('Tracker 一行：只给主机名；正常的排前面；DHT 那几行不列', () {
      expect(moTrackerHost('udp://tracker.example.test:1337/announce?passkey=secret'), 'tracker.example.test');
      expect(moTrackerHostPort('udp://tracker.example.test:1337/announce?passkey=secret'), 'tracker.example.test:1337');
      expect(moTrackerHostPort('https://bt.example.test/announce?passkey=secret'), 'bt.example.test:443');
      final sorted = moSortedTrackers([
        const MoQbitTracker(url: '** [DHT] **', state: MoTrackerState.working),
        tr(MoTrackerState.notWorking),
        const MoQbitTracker(url: 'http://ok.example.test/announce', state: MoTrackerState.working, seeds: 31, leeches: 4),
      ]);
      expect(sorted.map((r) => moTrackerHost(r.url)), ['ok.example.test', 'tracker.example.test']);
      expect(moTrackerResult(sorted.first).text, '做种 31 · 下载 4');
      expect(moTrackerResult(tr(MoTrackerState.notContacted)).dot, MoDiagDot.neutral);
      expect(moTrackerResult(tr(MoTrackerState.notContacted), stale: true).text, '没联系上');
    });
  });

  group('对着假 qBittorrent', () {
    late FakeQbittorrent fake;
    late MoDownloads d;
    var now = DateTime(2026, 11, 14, 12);

    Future<void> setUpWith(FakeQbittorrent f, {bool supplement = false, String list = ''}) async {
      SharedPreferences.setMockInitialValues({
        MoTrackerSettings.enabledKey: supplement,
        MoTrackerSettings.listKey: list,
      });
      fake = f;
      fake.hashOfUpload = (b) => MoTorrentInfo.parse(b).infoHash;
      await fake.start();
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
      now = DateTime(2026, 11, 14, 12);
      d = MoDownloads(
        settings: settings,
        // 测试用手填地址的连接来源连假的 qBittorrent（界面上已没有这个入口）。
        source: MoManualQbitSource(settings),
        importer: MoDownloadsImport(settings: settings, store: () async => throw StateError('不该读媒体库')),
        clock: () => now,
      );
      await d.load();
    }

    tearDown(() async {
      d.dispose();
      await fake.close();
    });

    /// 诊断和补充 Tracker 都不能改任务状态或 qBittorrent 的设置（保证做种）。
    void expectNoStateChanges() {
      expect(fake.requests.where((r) => FakeQbittorrent.stateChangingPaths.contains(r.path)), isEmpty);
      expect(fake.preferenceWrites, isEmpty);
    }

    test('Tracker 状态码按版本归一：4.6 没有 5、6；5.0 有；5.2 用 updating', () async {
      for (final f in [FakeQbittorrent.v46(), FakeQbittorrent(), FakeQbittorrent.v52()]) {
        await setUpWith(f);
        final h = fake.addTorrent('A', trackers: [
          {'url': 'udp://a.example.test:1', 'status': 5, 'tier': 0, 'num_peers': 0, 'msg': 'torrent not registered'},
          {'url': 'udp://b.example.test:1', 'status': 3, 'tier': 1, 'num_peers': 0, 'msg': ''},
        ]);
        await d.refresh();
        final rows = (await d.trackersOf(d.torrents.firstWhere((t) => t.hash == h)))!;
        expect(rows.take(3).map((r) => r.specialName), ['DHT', 'PeX', 'LSD']);
        final a = rows.firstWhere((r) => r.url.contains('a.example'));
        final b = rows.firstWhere((r) => r.url.contains('b.example'));
        expect(a.state, f.appVersion.startsWith('v4') ? MoTrackerState.notWorking : MoTrackerState.trackerError, reason: f.appVersion);
        expect(a.message, 'torrent not registered');
        expect(b.state, MoTrackerState.updating, reason: f.appVersion);
        d.dispose();
        await fake.close();
      }
      await setUpWith(FakeQbittorrent());
    });

    test('整体诊断从同步状态和只读的设置来；一个设置都不写，任务一个都不动', () async {
      await setUpWith(FakeQbittorrent());
      fake
        ..connectionStatus = 'firewalled'
        ..dhtNodes = 0
        ..preferences['proxy_type'] = 'SOCKS5'
        ..preferences['proxy_bittorrent'] = true;
      fake.addTorrent('A', state: 'stalledDL', trackers: [
        {'url': 'udp://dead.example.test:1337/announce', 'status': 4, 'tier': 0, 'msg': 'timed out'},
      ]);
      await d.refresh();
      now = now.add(const Duration(minutes: 11));
      await d.refresh();
      final diag = d.networkDiagnosis(prefs: await d.readNetPrefs());
      expect(diag.reachability, MoReachability.firewalled);
      expect(diag.items.map((x) => x.id), containsAll(['reach', 'proxy', 'dht', 'upnp']));
      expect(diag.headline, MoDiagText.headlineProxy);
      final t = d.torrents.single;
      expect(d.stallOf(t, trackers: await d.trackersOf(t)), isNotNull);
      expectNoStateChanges();
    });

    test('补充 Tracker 默认关：加任务以后一个都不补', () async {
      await setUpWith(FakeQbittorrent(), list: 'udp://extra.example.test:6969/announce');
      await d.add(magnet: 'magnet:?xt=urn:btih:${'ab' * 20}&dn=A');
      await d.refresh();
      expect(fake.addedTrackers, isEmpty);
    });

    test('打开以后：摩多加的磁链补上，只加没有的，原有的不动', () async {
      await setUpWith(FakeQbittorrent(), supplement: true, list: '''
udp://extra.example.test:6969/announce
http://tracker.example.test/announce
# 注释
not a url
''');
      await d.add(magnet: 'magnet:?xt=urn:btih:${'ab' * 20}&dn=A');
      await d.refresh();
      expect(fake.addedTrackers.single.urls, ['udp://extra.example.test:6969/announce']);
      final urls = (fake.torrents['ab' * 20]!['_trackers'] as List).map((r) => (r as Map)['url']);
      expect(urls, containsAll(['http://tracker.example.test/announce', 'udp://extra.example.test:6969/announce']));
      expect(d.debugSupplementPending, isEmpty);
      expectNoStateChanges();
    });

    test('私有种子（摩多取回的种子文件带 private）：不排队、手动也不补', () async {
      await setUpWith(FakeQbittorrent(), supplement: true, list: 'udp://extra.example.test:6969/announce');
      final bytes = FakeRss.buildTorrent('Private Show - 01', isPrivate: true);
      await d.add(torrentFile: (name: 'Private Show - 01.torrent', bytes: bytes));
      await d.refresh();
      expect(fake.addedTrackers, isEmpty);
      expect(d.debugSupplementPending, isEmpty);
      final t = d.torrents.single;
      expect(t.isPrivateTorrent, isTrue);
      expect((await d.supplementTrackers(t)).outcome, MoSupplementOutcome.private);
      expect(fake.addedTrackers, isEmpty);
    });

    test('磁链、元数据还没到：不补；到了、不是私有的才补', () async {
      await setUpWith(FakeQbittorrent(), supplement: true, list: 'udp://extra.example.test:6969/announce');
      fake.magnetMetadataPending = true;
      await d.add(magnet: 'magnet:?xt=urn:btih:${'cd' * 20}&dn=B');
      await d.refresh();
      await d.refresh();
      expect(d.torrents.single.waitingMetadata, isTrue);
      expect(fake.addedTrackers, isEmpty);
      expect((await d.supplementTrackers(d.torrents.single)).outcome, MoSupplementOutcome.unknown);
      expect(fake.addedTrackers, isEmpty);
      // 手动点过以后不再自动排队；重新加一次再测元数据到了的情况。
      await d.add(magnet: 'magnet:?xt=urn:btih:${'ce' * 20}&dn=C');
      await d.refresh();
      fake.metadataArrived('ce' * 20);
      await d.refresh();
      expect(fake.addedTrackers.single.hash, 'ce' * 20);
    });

    test('磁链、元数据到了但是私有的：不补', () async {
      await setUpWith(FakeQbittorrent(), supplement: true, list: 'udp://extra.example.test:6969/announce');
      fake.magnetMetadataPending = true;
      await d.add(magnet: 'magnet:?xt=urn:btih:${'ef' * 20}&dn=D');
      await d.refresh();
      fake.metadataArrived('ef' * 20, isPrivate: true);
      await d.refresh();
      await d.refresh();
      expect(fake.addedTrackers, isEmpty);
      expect(d.debugSupplementPending, isEmpty);
    });

    test('读不到私有标志：5.0 的 private 是 null、4.6 的 properties 没给 is_private，都不补', () async {
      await setUpWith(FakeQbittorrent(), supplement: true, list: 'udp://extra.example.test:6969/announce');
      final h = fake.addTorrent('E', isPrivate: null, state: 'downloading');
      await d.refresh();
      expect((await d.supplementTrackers(d.torrents.firstWhere((t) => t.hash == h))).outcome, MoSupplementOutcome.unknown);
      d.dispose();
      await fake.close();

      await setUpWith(FakeQbittorrent.v46(), supplement: true, list: 'udp://extra.example.test:6969/announce');
      fake.propertiesHasPrivate = false;
      final h2 = fake.addTorrent('F');
      await d.refresh();
      final t2 = d.torrents.firstWhere((t) => t.hash == h2);
      expect(t2.privateFieldPresent, isFalse);
      expect((await d.supplementTrackers(t2)).outcome, MoSupplementOutcome.unknown);
      expect(fake.addedTrackers, isEmpty);
      // 4.6 给了 is_private=false：可以补。
      fake.propertiesHasPrivate = true;
      expect((await d.supplementTrackers(t2)).outcome, MoSupplementOutcome.added);
      expect((await d.supplementTrackers(t2)).outcome, MoSupplementOutcome.nothingNew);
    });

    test('手动补任何任务（不是摩多加的也行）；列表为空时不发请求', () async {
      await setUpWith(FakeQbittorrent());
      final h = fake.addTorrent('Other');
      await d.refresh();
      final t = d.torrents.firstWhere((x) => x.hash == h);
      expect((await d.supplementTrackers(t)).outcome, MoSupplementOutcome.emptyList);
      await d.trackerSettings.setListText('udp://extra.example.test:6969/announce\nudp://extra2.example.test:80/announce');
      final r = await d.supplementTrackers(t);
      expect(r.outcome, MoSupplementOutcome.added);
      expect(r.count, 2);
      expectNoStateChanges();
    });
  });

  group('列表', () {
    test('解析：一行一个、去重、只收 http/https/udp/wss', () {
      expect(moParseTrackerList('udp://a.test:1\n\nudp://a.test:1\nhttps://b.test/announce\nftp://c.test\n#x\nwss://d.test/ws\n'),
          ['udp://a.test:1', 'https://b.test/announce', 'wss://d.test/ws']);
    });

    test('磁链的 infohash：十六进制和 base32', () {
      expect(moMagnetInfoHash('magnet:?xt=urn:btih:${'AB' * 20}&dn=x'), 'ab' * 20);
      // base32 的「AAAA…」全 0。
      expect(moMagnetInfoHash('magnet:?xt=urn:btih:${'A' * 32}'), '00' * 20);
      expect(moMagnetInfoHash('magnet:?dn=x'), isNull);
    });

    test('从地址更新：本地假服务；对方回错误、不是列表时说清楚', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        if (req.uri.path == '/best.txt') {
          req.response.write('udp://a.example.test:1337/announce\n\nhttp://b.example.test/announce\n');
        } else if (req.uri.path == '/html') {
          req.response.write('<html>login</html>');
        } else {
          req.response.statusCode = 404;
        }
        req.response.close();
      });
      addTearDown(() => server.close(force: true));
      Uri u(String p) => Uri.parse('http://127.0.0.1:${server.port}$p');
      expect(await moFetchTrackerList(u('/best.txt'), client: http.Client.new),
          ['udp://a.example.test:1337/announce', 'http://b.example.test/announce']);
      await expectLater(moFetchTrackerList(u('/html'), client: http.Client.new), throwsA(isA<MoTrackerListFetchException>()));
      await expectLater(moFetchTrackerList(u('/missing'), client: http.Client.new),
          throwsA(isA<MoTrackerListFetchException>().having((e) => e.message, 'message', contains('404'))));
      expect(MoTrackerListPreset.all.length, inInclusiveRange(2, 3));
    });
  });
}
