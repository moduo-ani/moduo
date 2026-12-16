import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';

/// 跑测试、测试配置下，蜜柑、动漫花园、ACG.RIP 的客户端和取种子默认不连真站，
/// 只有指到本机假站（或测试保留的域名）才发请求。不靠每个测试自己记得关。
void main() {
  late int calls;
  http.Client mock() => MockClient((_) async {
        calls++;
        return http.Response('<rss version="2.0"><channel><title>t</title></channel></rss>', 200);
      });

  setUp(() => calls = 0);
  tearDown(() => MoTestNetGuard.debugActive = null);

  test('跑 flutter test 时默认就开着（环境变量 FLUTTER_TEST）', () {
    expect(MoTestNetGuard.active, isTrue);
  });

  test('许连的：本机和测试保留的域名；真站都不许', () {
    for (final h in ['127.0.0.1', 'localhost', '::1', 'x.test', 'mikan.example.test', 'acgrip.example.test', 'example.com', 'a.invalid']) {
      expect(MoTestNetGuard.allows(h), isTrue, reason: h);
    }
    for (final h in ['share.dmhy.org', 'acg.rip', 'mikanani.me', 'mikanime.tv', 'api.bgm.tv', 'test.com', 'mytest']) {
      expect(MoTestNetGuard.allows(h), isFalse, reason: h);
    }
  });

  test('资源站客户端：主机是真站时搜索不发请求，当连不上', () async {
    for (final s in MoReleaseSite.values) {
      final c = MoSiteClient(s, client: mock, host: () => s.defaultHost, delay: (_) async {});
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>().having((e) => e.connectivity, 'connectivity', isTrue)));
      // 订阅源走的队列也挡。
      await expectLater(c.slot(() async => 'fetched'), throwsA(isA<MoSiteUnavailable>()));
    }
    expect(calls, 0);
  });

  test('蜜柑客户端：主机是真站时不发请求（番剧页和订阅源的队列都挡）', () async {
    final c = MoMikanClient(client: mock, host: () => 'mikanani.me', delay: (_) async {});
    await expectLater(c.bangumi(1), throwsA(isA<MoMikanUnavailable>()));
    await expectLater(c.slot(() async => 'fetched'), throwsA(isA<MoMikanUnavailable>()));
    expect(calls, 0);
  });

  test('取种子：真站的种子地址不发请求', () async {
    final f = MoTorrentFetcher(client: mock);
    await expectLater(f.fetch(Uri.parse('https://acg.rip/t/368204.torrent')),
        throwsA(isA<MoTorrentFetchException>().having((e) => e.kind, 'kind', MoTorrentFetchErrorKind.unreachable)));
    expect(calls, 0);
  });

  test('测试域名照常发；关掉保险时真站的主机也会发出去（说明挡住它的是这一道）', () async {
    final ok = MoSiteClient(MoReleaseSite.dmhy, client: mock, host: () => 'dmhy.test', delay: (_) async {});
    await ok.search('x');
    expect(calls, 1);
    MoTestNetGuard.debugActive = false;
    final real = MoSiteClient(MoReleaseSite.dmhy, client: mock, host: () => 'share.dmhy.org', delay: (_) async {});
    await real.search('y');
    expect(calls, 2, reason: '这里是假的 HTTP，没有真的连出去');
  });
}
