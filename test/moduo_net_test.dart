import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';
import 'package:nipaplay/moduo/net/mo_socks.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/fake_proxy/fake_proxy.dart';
import '../tool/fake_rss/fake_rss.dart';

// 不初始化 TestWidgetsFlutterBinding：它会让所有 HTTP 回 400，这里要真的连本地的假代理和假服务。

/// 模拟底座「允许自签名证书」：全局的 HttpOverrides 给每个 HttpClient 装上放行的回调。
class _AllowAllCerts extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)..badCertificateCallback = (_, __, ___) => true;
}

const _reg = r'''

HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings
    DisableCachingOfSSLPages    REG_DWORD    0x0
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    127.0.0.1:7890
    ProxyOverride    REG_SZ    localhost;127.*;10.*;192.168.*;<local>
    AutoConfigURL    REG_SZ    http://example.com/proxy.pac

''';

void main() {
  group('系统代理', () {
    test('读注册表输出：开关、地址、例外列表、自动配置脚本', () {
      final s = MoSystemProxy.parseReg(_reg);
      expect(s.enabled, isTrue);
      expect(s.server, '127.0.0.1:7890');
      expect(s.bypass, ['localhost', '127.*', '10.*', '192.168.*', '<local>']);
      expect(s.usesPac, isTrue);
      final r = s.routeFor(Uri.parse('https://api.bgm.tv/v0/subjects/1'))!;
      expect(r.kind, MoProxyKind.http);
      expect('${r.host}:${r.port}', '127.0.0.1:7890');
      // 例外：<local>（不带点的主机名）、通配符。
      expect(s.routeFor(Uri.parse('http://nas:8080/')), isNull);
      expect(s.routeFor(Uri.parse('http://10.0.0.5/')), isNull);
      expect(s.routeFor(Uri.parse('http://192.168.1.20:8080/')), isNull);
      // 关着时一律直连。
      expect(MoSystemProxy.parseReg(_reg.replaceFirst('0x1', '0x0')).routeFor(Uri.parse('https://api.bgm.tv/')), isNull);
      expect(MoSystemProxy.parseReg('').enabled, isFalse);
    });

    test('分协议的写法：http= / https= / socks=；只有 socks= 时走 SOCKS', () {
      const s1 = MoSystemProxy(enabled: true, server: 'http=127.0.0.1:8001;https=127.0.0.1:8002;socks=127.0.0.1:1080');
      expect(s1.routeFor(Uri.parse('http://a.example.com/'))!.port, 8001);
      expect(s1.routeFor(Uri.parse('https://a.example.com/'))!.port, 8002);
      const s2 = MoSystemProxy(enabled: true, server: 'socks=127.0.0.1:1080');
      final r = s2.routeFor(Uri.parse('https://a.example.com/'))!;
      expect(r.kind, MoProxyKind.socks5);
      expect(r.port, 1080);
    });
  });

  group('出口', () {
    late FakeRss rss;
    late FakeProxy proxy;
    late HttpServer tls;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      rss = FakeRss();
      await rss.start();
      final ctx = SecurityContext()
        ..useCertificateChain('test/fixtures/net/secure.example.test.crt')
        ..usePrivateKey('test/fixtures/net/secure.example.test.key');
      tls = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
      tls.listen((req) {
        // 假的 Bangumi 接口：/v0/subjects/1 回 JSON；/html/... 回网页（「地址可能不对」）。
        if (req.uri.path == '/v0/subjects/1') {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"id":1,"name":"x"}');
        } else if (req.uri.path.startsWith('/html/')) {
          req.response.statusCode = 404;
          req.response.headers.contentType = ContentType.html;
          req.response.write('<html></html>');
        } else {
          req.response.write('secure ok');
        }
        req.response.close();
      });
      proxy = FakeProxy(hostMap: {'rss.example.test': rss.port, 'secure.example.test': tls.port});
      await proxy.start();
    });
    tearDown(() async {
      await proxy.close();
      await rss.close();
      await tls.close(force: true);
    });

    MoNet net({String? user, String? pass}) => MoNet(
          secrets: MoSecretStore.memory(),
          readSystemRegistry: () async => '',
          context: SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificates('test/fixtures/net/secure.example.test.crt'),
        );

    Uri feed() => Uri.parse('http://rss.example.test:${rss.port}/rss?key=${rss.key}');

    test('不用代理时连不上（.test 解析不了）；手动 HTTP 代理能通，请求确实经过代理', () async {
      final n = net();
      await n.saveProxy(mode: MoProxyMode.none);
      final direct = MoFeedClient(client: n.client(), timeout: const Duration(seconds: 5));
      await expectLater(direct.fetch(feed()), throwsA(isA<MoFeedException>()));

      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
      final viaProxy = await MoFeedClient(client: n.client()).fetch(feed());
      expect(viaProxy.body, contains('示例订阅源'));
      expect(proxy.log, contains('http:rss.example.test:${rss.port}'));
    });

    test('手动 SOCKS5（带用户名密码）：能通；密码不对时报代理的错，不报成别的', () async {
      await proxy.close();
      proxy = FakeProxy(hostMap: {'rss.example.test': rss.port, 'secure.example.test': tls.port}, username: 'u', password: 'p@ss');
      await proxy.start();
      final n = net();
      await n.saveProxy(
          mode: MoProxyMode.manual, kind: MoProxyKind.socks5, host: '127.0.0.1', port: proxy.socksPort, username: 'u', password: 'p@ss');
      expect(n.hasPassword, isTrue);
      final ok = await MoFeedClient(client: n.client()).fetch(feed());
      expect(ok.body, contains('示例订阅源'));
      expect(proxy.log, contains('socks:rss.example.test:${rss.port}'));

      await n.saveProxy(mode: MoProxyMode.manual, password: 'wrong');
      try {
        await MoFeedClient(client: n.client(), timeout: const Duration(seconds: 5)).fetch(feed());
        fail('应该出错');
      } on MoFeedException catch (e) {
        expect(e.kind, MoFeedErrorKind.proxy);
      }
    });

    test('https：经 HTTP 代理的 CONNECT 隧道、经 SOCKS5，证书按目标主机名校验', () async {
      final n = net();
      final url = Uri.parse('https://secure.example.test:${tls.port}/');
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
      final c1 = n.client();
      expect((await c1.get(url)).body, 'secure ok');
      expect(proxy.log, contains('connect:secure.example.test:${tls.port}'));
      c1.close();

      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.socks5, port: proxy.socksPort);
      final c2 = n.client();
      expect((await c2.get(url)).body, 'secure ok');
      expect(proxy.log, contains('socks:secure.example.test:${tls.port}'));
      c2.close();
    });

    test('跟随系统代理：按注册表里的地址走；回环地址一律直连', () async {
      final n = MoNet(
        secrets: MoSecretStore.memory(),
        readSystemRegistry: () async => _reg.replaceFirst('127.0.0.1:7890', '127.0.0.1:${proxy.httpPort}'),
      );
      await n.load();
      expect(n.mode, MoProxyMode.system);
      expect(n.system.usesPac, isTrue);
      final r = await MoFeedClient(client: n.client()).fetch(feed());
      expect(r.body, contains('示例订阅源'));
      expect(proxy.log, contains('http:rss.example.test:${rss.port}'));
      expect(n.routeFor(Uri.parse('http://127.0.0.1:${rss.port}/rss')), isNull);
      expect(n.routeFor(Uri.parse('http://localhost/')), isNull);
    });

    test('测试连接：订阅源只连主机、写出走的代理；Bangumi 接口回 JSON 算通，回网页算地址不对', () async {
      final n = net();
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
      final probe = MoNetProbe(net: n, timeout: const Duration(seconds: 5));
      final f = await probe.feed(Uri.parse('http://rss.example.test:${rss.port}'));
      expect(f.outcome, MoProbeOutcome.ok);
      expect(f.host, 'rss.example.test');
      expect(f.via, '127.0.0.1:${proxy.httpPort}');
      expect(rss.requests.last.path, '/');

      await n.saveBangumiSource(source: MoBgmSource.custom, api: 'https://secure.example.test:${tls.port}', image: '');
      final api = await probe.bangumiApi();
      expect(api.outcome, MoProbeOutcome.ok);
      expect(proxy.log, contains('connect:secure.example.test:${tls.port}'));
      await n.saveBangumiSource(source: MoBgmSource.custom, api: 'https://secure.example.test:${tls.port}/html', image: '');
      final bad = await probe.bangumiApi();
      expect(bad.outcome, MoProbeOutcome.httpError);
      expect(bad.status, 404);
    });

    test('测试连接：不用代理时连不上，原因写「找不到这个主机」；手动代理没填全时不直连，报代理的问题', () async {
      final n = net();
      await n.saveProxy(mode: MoProxyMode.none);
      final probe = MoNetProbe(net: n, timeout: const Duration(seconds: 5));
      final r = await probe.feed(Uri.parse('http://rss.example.test:${rss.port}'));
      expect(r.outcome, MoProbeOutcome.unreachable);
      expect(r.reason, '找不到主机');
      expect(r.via, isNull);

      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '', port: 0);
      expect(n.blocks(Uri.parse('http://rss.example.test/')), isTrue);
      expect(n.blocks(Uri.parse('http://127.0.0.1:${rss.port}/')), isFalse);
      final blocked = await probe.feed(Uri.parse('http://rss.example.test:${rss.port}'));
      expect(blocked.outcome, MoProbeOutcome.proxy);
      try {
        await MoFeedClient(client: n.client(), timeout: const Duration(seconds: 5)).fetch(feed());
        fail('应该出错');
      } on MoFeedException catch (e) {
        expect(e.kind, MoFeedErrorKind.proxy);
      }
    });

    test('测试连接：HTTP 代理拒绝建隧道时写「代理连不上它」，SOCKS5 代理连不上目标也一样', () async {
      final n = net();
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
      final probe = MoNetProbe(net: n, timeout: const Duration(seconds: 5));
      await n.saveBangumiSource(source: MoBgmSource.custom, api: 'https://blocked.example.test', image: '');
      final r = await probe.bangumiApi();
      expect(r.outcome, MoProbeOutcome.unreachable);
      expect(r.reason, '网络出了问题'); // 不另写原因，结果里有「（经代理 …）」
      expect(r.via, '127.0.0.1:${proxy.httpPort}');
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.socks5, port: proxy.socksPort);
      final s = await probe.bangumiApi();
      expect(s.outcome, MoProbeOutcome.unreachable);
      expect(s.reason, '网络出了问题');
    });

    test('测试连接：代理自己连不上时单独分一类（代理软件没开）', () async {
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = free.port;
      await free.close();
      final n = net();
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: deadPort);
      final probe = MoNetProbe(net: n, timeout: const Duration(seconds: 5));
      final r = await probe.feed(Uri.parse('http://rss.example.test:${rss.port}'));
      expect(r.outcome, MoProbeOutcome.proxyDown);
      expect(r.via, '127.0.0.1:$deadPort');
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.socks5);
      expect((await probe.feed(Uri.parse('http://rss.example.test:${rss.port}'))).outcome, MoProbeOutcome.proxyDown);
    });

    test('改设置时版本号加一（Bangumi 客户端据此跳过冷却）', () async {
      final n = net();
      final before = n.revision;
      await n.saveProxy(mode: MoProxyMode.none);
      await n.saveBangumiSource(source: MoBgmSource.official);
      expect(n.revision, before + 2);
    });

    test('带令牌的 Bangumi 请求不跟随跳转：3xx 算失败，跳转的目标收不到请求（审查第 6 条）', () async {
      final hits = <String>[];
      final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      srv.listen((req) {
        hits.add('${req.uri.path} ${req.headers.value('authorization') == null ? '无令牌' : '带令牌'}');
        if (req.uri.path == '/v0/me') {
          req.response.statusCode = 302;
          req.response.headers.set('location', 'http://127.0.0.1:${srv.port}/elsewhere');
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"id":1,"username":"x"}');
        }
        req.response.close();
      });
      MoNet.debugInstance = net();
      addTearDown(() async {
        MoNet.debugInstance = null;
        await srv.close(force: true);
      });
      // 不传 client：走默认的 MoNet.instance.client(strictTls: true)，和正式运行一样。
      final c = MoBangumiUserClient(userAgent: 'ua', testBase: Uri.parse('http://127.0.0.1:${srv.port}'), minInterval: Duration.zero, delay: (_) async {});
      await expectLater(c.me('tok_x'), throwsA(isA<MoBgmUserError>().having((e) => (e.failure, e.status), 'failure', (MoBgmUserFailure.unavailable, 302))));
      expect(hits, ['/v0/me 带令牌'], reason: '跳转目标 /elsewhere 一次都没被请求');
      expect(MoBangumiUserEgress.build(const MoBgmMeCall(), token: 'tok_x', userAgent: 'ua').followRedirects, isFalse);
    });

    test('带令牌的 Bangumi 请求证书一律严格校验：全局放行自签名证书时，经 HTTP 代理的普通请求能通，带令牌的不通（审查第 7 条）', () async {
      // 不信任测试证书（和正式运行一样用系统的根证书），自签名证书只能靠全局的放行回调通过。
      final n = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '');
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
      MoNet.debugInstance = n;
      addTearDown(() => MoNet.debugInstance = null);
      final url = Uri.parse('https://secure.example.test:${tls.port}/v0/me');
      await HttpOverrides.runWithHttpOverrides(() async {
        // 普通客户端：放行回调生效，经 CONNECT 隧道能通（这就是之前带令牌的请求也会走的路）。
        final loose = n.client();
        expect((await loose.get(url)).body, 'secure ok');
        loose.close();
        // strictTls：同一条路、同一个全局设置，证书不认。
        final strict = n.client(strictTls: true);
        await expectLater(strict.get(url), throwsA(isA<HandshakeException>()));
        strict.close();
        // 带令牌的客户端默认就是 strictTls：令牌发不出去。
        final c = MoBangumiUserClient(userAgent: 'ua', testBase: Uri.parse('https://secure.example.test:${tls.port}'), minInterval: Duration.zero, delay: (_) async {});
        await expectLater(c.me('tok_x'), throwsA(isA<MoBgmUserError>().having((e) => e.failure, 'failure', MoBgmUserFailure.unavailable)));
        // SOCKS5 本来就严格：放行回调也不起作用。
        await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.socks5, port: proxy.socksPort);
        final socks = n.client();
        await expectLater(socks.get(url), throwsA(anything));
        socks.close();
      }, _AllowAllCerts());
      expect(proxy.log, contains('connect:secure.example.test:${tls.port}'));
    });

    test('密码只在凭据存储里，偏好设置里没有', () async {
      final n = net();
      await n.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: 'h', port: 1, username: 'u', password: 'secret-pw');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().map((k) => '${prefs.get(k)}').join('|'), isNot(contains('secret-pw')));
      expect(await n.secrets.read(MoNet.passwordSecret), 'secret-pw');
    });
  });

  group('番剧资料来源', () {
    test('自定义地址只接受 https；填得不对时退回官方', () async {
      SharedPreferences.setMockInitialValues({});
      expect(MoBgmEndpoint.parseCustom('http://bgm.example.com'), isNull);
      expect(MoBgmEndpoint.parseCustom('https://bgm.example.com/api/?x=1'), isNull);
      expect(MoBgmEndpoint.parseCustom('https://bgm.example.com/api/').toString(), 'https://bgm.example.com/api');
      final n = MoNet(
          secrets: MoSecretStore.memory(),
          readSystemRegistry: () async => '',
          moduo: MoModuoService(builtinApi: const [], publicKeys: const {}));
      expect(n.bangumiEndpoint.isOfficial, isTrue);
      await n.saveBangumiSource(source: MoBgmSource.custom, api: 'http://bad.example.com', image: '');
      expect(n.bangumiEndpoint.isOfficial, isTrue);
      await n.saveBangumiSource(source: MoBgmSource.custom, api: 'https://bgm.example.com', image: 'https://img.example.com');
      expect(n.bangumiEndpoint.api.host, 'bgm.example.com');
      expect(n.bangumiEndpoint.image!.host, 'img.example.com');
    });

    test('没选过来源的用摩多服务（内置地址）；选过官方的照旧；没有可用地址时按官方走', () async {
      MoNet make(MoModuoService m) => MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '', moduo: m);
      SharedPreferences.setMockInitialValues({});
      final n = make(MoModuoService());
      await n.load();
      expect(n.bgmSource, MoBgmSource.moduo);
      expect(n.moduoOffered, isTrue);
      expect(n.sourceIsModuo, isTrue);
      expect(n.sourceName, '摩多服务');
      expect(n.bangumiEndpoint.api, Uri.parse('https://api.moduo.tv'));
      expect(n.bangumiEndpoint.image, Uri.parse('https://api.moduo.tv'));
      expect(n.moduo.parse('http://127.0.0.1:18787'), Uri.parse('http://127.0.0.1:18787'), reason: '本机调试地址照旧能填');
      expect(n.moduo.parse('http://192.168.1.5:18787'), isNull);

      SharedPreferences.setMockInitialValues({MoNet.bgmSourceKey: 'official'});
      final o = make(MoModuoService());
      await o.load();
      expect(o.bgmSource, MoBgmSource.official);
      expect(o.bangumiEndpoint.isOfficial, isTrue);

      SharedPreferences.setMockInitialValues({});
      final e = make(MoModuoService(builtinApi: const [], publicKeys: const {}));
      await e.load();
      expect(e.bgmSource, MoBgmSource.moduo);
      expect(e.bangumiEndpoint.isOfficial, isTrue);
      expect(e.sourceName, 'Bangumi');
    });
  });

  test('SOCKS 的错误分类：代理连不上目标算网络问题', () {
    expect(const MoSocksException('x', code: 4).targetUnreachable, isTrue);
    expect(const MoSocksException('x').targetUnreachable, isFalse);
  });
}
