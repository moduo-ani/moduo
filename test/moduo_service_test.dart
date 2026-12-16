// 摩多服务：地址表验签和回退、出口拼的 /v1 请求、返回换成 Bangumi 的样子、
// 缓存分开、蜜柑 id 先用条目里的 sites。假 /v1 在进程内（MockClient），返回是从本机服务端录下来的样本。
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fx = 'test/fixtures/moduo_service';
String _read(String f) => File('$_fx/$f').readAsStringSync();
final _seed = base64.decode(_read('test-only-ed25519.seed').trim());
final _pub = _read('test-only-ed25519.pub').trim();

Future<Map<String, Object?>> _sign(Map<String, Object?> payload, {String keyId = 'test-only'}) async {
  final bytes = utf8.encode(jsonEncode(payload));
  final kp = await Ed25519().newKeyPairFromSeed(_seed);
  final sig = await Ed25519().sign(bytes, keyPair: kp);
  return {'key_id': keyId, 'payload': base64.encode(bytes), 'signature': base64.encode(sig.bytes)};
}

Map<String, Object?> _payload({int version = 1, String expires = '2027-05-15T00:00:00Z', List<String>? api, List<String>? images}) => {
      'version': version,
      'issued_at': '2026-11-15T00:00:00Z',
      'expires_at': expires,
      'api': api ?? ['https://api.example.com', 'https://api2.example.net'],
      'images': images ?? ['https://img.example.com'],
    };

final _now = DateTime.utc(2026, 11, 15, 12);

MoModuoService _service({List<String> builtin = const [], bool plain = false}) =>
    MoModuoService(builtinApi: builtin, publicKeys: {'test-only': _pub}, allowPlainLoopback: plain, clock: () => _now);

/// 假 /v1：按路径回放样本；[down] 里的主机连不上。
MockClient _fakeV1({Set<String> down = const {}, List<http.Request>? seen, int status = 200}) => MockClient((r) async {
      seen?.add(r);
      return _v1(r, down: down, status: status);
    });

Future<http.Response> _v1(http.Request r, {Set<String> down = const {}, int status = 200}) async {
      if (down.contains(r.url.host)) throw const SocketException('连不上');
      if (status != 200) return http.Response('{}', status, headers: {'retry-after': '7'});
      final p = r.url.path;
      String body;
      if (p.endsWith('/v1/search')) {
        body = _read('search.json');
      } else if (p.endsWith('/v1/subjects/400602/episodes')) {
        body = _read('episodes-400602.json');
      } else if (p.endsWith('/v1/subjects/400602')) {
        body = _read('subject-400602.json');
      } else if (p.endsWith('/v1/calendar')) {
        body = _read('calendar.json');
      } else if (p.endsWith('/v1/browse')) {
        body = _read('browse-2026-10-tv.json');
      } else if (p.endsWith('/v1/meta')) {
        body = _read('meta.json');
      } else if (p.startsWith('/p/')) {
        return http.Response.bytes([1, 2, 3], 200, headers: {'content-type': 'image/jpeg'});
      } else {
        return http.Response('{"error":{"code":"not_found","message":"x"}}', 404);
      }
      return http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
}

MoBgmEndpoint _ep(List<String> bases, {bool adult = false, String? image}) => MoBgmEndpoint.moduo(
      apiBases: [for (final b in bases) Uri.parse(b)],
      image: image == null ? null : Uri.parse(image),
      knownHosts: {for (final b in bases) Uri.parse(b).host, if (image != null) Uri.parse(image).host},
      adult: adult,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('地址', () {
    test('正式版只收 https；调试版和测试配置也收本机的 http；别的 http 一律不收', () {
      final release = _service();
      expect(release.parse('https://api.example.com/'), Uri.parse('https://api.example.com'));
      expect(release.parse('http://127.0.0.1:18731'), isNull);
      final debug = _service(plain: true);
      expect(debug.parse('http://127.0.0.1:18731'), Uri.parse('http://127.0.0.1:18731'));
      expect(debug.parse('http://localhost:8080/'), Uri.parse('http://localhost:8080'));
      expect(debug.parse('http://192.168.1.5:8080'), isNull);
      expect(debug.parse('https://a.example.com/?x=1'), isNull);
      expect(debug.parse('https://user:pw@a.example.com'), isNull);
    });

    test('没有内置地址、没有地址表时不可用（设置里不出现，来源照旧按官方走）', () async {
      final s = _service();
      await s.load();
      expect(s.available, isFalse);
      final net = MoNet(moduo: s)..bgmSource = MoBgmSource.moduo;
      expect(net.bangumiEndpoint.moduo, isFalse);
      expect(net.bangumiEndpoint.isOfficial, isTrue);
    });

    test('地址表：验签过、版本更新、没过期才换上；改一个字、不认得的 key、旧版本、过期的都不要；重启后还在', () async {
      final s = _service(builtin: ['https://builtin.example.org']);
      await s.load();
      expect(s.apiBases(), [Uri.parse('https://builtin.example.org')]);
      expect(await s.offer(await _sign(_payload(version: 2))), isTrue);
      expect(s.listVersion, 2);
      expect(s.apiBases(), [Uri.parse('https://api.example.com'), Uri.parse('https://api2.example.net'), Uri.parse('https://builtin.example.org')]);
      expect(s.imageBase(), Uri.parse('https://img.example.com'));
      final good = await _sign(_payload(version: 3, api: ['https://api3.example.com']));
      final tampered = {...good, 'payload': base64.encode(utf8.encode(jsonEncode(_payload(version: 3, api: ['https://evil.example']))))};
      expect(await s.offer(tampered), isFalse);
      expect(await s.offer(await _sign(_payload(version: 3), keyId: 'other')), isFalse);
      expect(await s.offer(await _sign(_payload(version: 1))), isFalse, reason: '版本只升不降');
      expect(await s.offer(await _sign(_payload(version: 4, expires: '2026-01-01T00:00:00Z'))), isFalse, reason: '过期的');
      expect(await s.offer(await _sign(_payload(version: 5, api: ['http://plain.example.com']))), isFalse, reason: '地址表里只认 https');
      expect(s.listVersion, 2);
      final again = _service(builtin: ['https://builtin.example.org']);
      await again.load();
      expect(again.listVersion, 2);
    });

    test('内置地址和公钥：验得过正式的地址表（moduo-2026），改一个字节就验不过', () async {
      final signed = (jsonDecode(_read('endpoints-moduo-2026.json')) as Map).cast<String, Object?>();
      final s = MoModuoService(clock: () => DateTime.utc(2026, 12, 16));
      await s.load();
      expect(s.builtinApi, ['https://api.moduo.tv']);
      expect(s.apiBases(), [Uri.parse('https://api.moduo.tv')]);
      expect(s.available, isTrue);
      final payload = await s.verify(signed);
      expect(payload?['version'], 1);
      expect(payload?['api'], ['https://api.moduo.tv']);
      final bytes = base64.decode(signed['payload'] as String);
      final sig = base64.decode(signed['signature'] as String);
      for (final i in [0, bytes.length ~/ 2, bytes.length - 1]) {
        final b = [...bytes]..[i] ^= 1;
        expect(await s.verify({...signed, 'payload': base64.encode(b)}), isNull, reason: '改了内容第 $i 个字节');
      }
      final badSig = [...sig]..[0] ^= 1;
      expect(await s.verify({...signed, 'signature': base64.encode(badSig)}), isNull, reason: '改了签名');
      expect(await s.verify({...signed, 'key_id': 'moduo-2025'}), isNull, reason: '不认得的 key id');
      expect(await s.offer(signed), isTrue);
      expect(s.listVersion, 1);
      expect(s.imageBase(), Uri.parse('https://api.moduo.tv'));
      final late = MoModuoService(clock: () => DateTime.utc(2027, 12, 16));
      await late.load();
      expect(late.listVersion, 0, reason: '过期的地址表不用');
      expect(late.apiBases(), [Uri.parse('https://api.moduo.tv')], reason: '照旧有内置地址');
    });

    test('连上过的地址下次先试；手填了地址时只用它', () async {
      final s = _service(plain: true);
      await s.load();
      await s.offer(await _sign(_payload()));
      await s.markGood(Uri.parse('https://api2.example.net'));
      expect(s.apiBases().first, Uri.parse('https://api2.example.net'));
      await s.saveOverride('http://127.0.0.1:18731');
      expect(s.apiBases(), [Uri.parse('http://127.0.0.1:18731')]);
      expect(s.imageBase(), Uri.parse('http://127.0.0.1:18731'));
    });
  });

  group('出口', () {
    test('搜索用 POST、搜索词只在请求体里，带年份范围和 nsfw；像路径、像文件名的照样拒绝', () {
      final r = MoBangumiEgress.build(const MoBgmSearchCall('葬送的芙莉莲', limit: 5, yearFrom: 2023, yearTo: 2024),
          userAgent: 'Moduo/0.1.0', endpoint: _ep(['https://api.example.com']));
      expect(r.method, 'POST');
      expect(r.url.toString(), 'https://api.example.com/v1/search');
      expect(jsonDecode(r.body), {'q': '葬送的芙莉莲', 'limit': 5, 'year_from': 2023, 'year_to': 2024, 'nsfw': 0});
      expect(r.headers['User-Agent'], 'Moduo/0.1.0');
      expect(r.headers.containsKey('Cookie'), isFalse);
      for (final bad in [r'D:\anime\a.mkv', 'a.mkv', '/home/x', 'https://x.example']) {
        expect(() => MoBangumiEgress.build(MoBgmSearchCall(bad), userAgent: 'u', endpoint: _ep(['https://api.example.com'])),
            throwsA(isA<MoBangumiEgressRejected>()), reason: bad);
      }
      final adult = MoBangumiEgress.build(const MoBgmSearchCall('x'), userAgent: 'u', endpoint: _ep(['https://api.example.com'], adult: true));
      expect((jsonDecode(adult.body) as Map)['nsfw'], 1);
    });

    test('条目、章节（全部类型）、关联、每日放送、按月浏览、按标签浏览、元信息的地址', () {
      String url(MoBgmCall c, {bool adult = false}) =>
          MoBangumiEgress.build(c, userAgent: 'u', endpoint: _ep(['http://127.0.0.1:18731'], adult: adult)).url.toString();
      expect(url(const MoBgmSubjectCall(400602)), 'http://127.0.0.1:18731/v1/subjects/400602');
      expect(url(const MoBgmRelationsCall(400602)), 'http://127.0.0.1:18731/v1/subjects/400602');
      expect(url(const MoBgmEpisodesCall(400602)), 'http://127.0.0.1:18731/v1/subjects/400602/episodes?type=all');
      expect(url(const MoBgmCalendarCall(), adult: true), 'http://127.0.0.1:18731/v1/calendar?nsfw=1');
      expect(url(const MoBgmBrowseCall(year: 2026, month: 12, cat: 1, sort: 'date', offset: 50)),
          'http://127.0.0.1:18731/v1/browse?from=2026-12-01&before=2027-01-01&platform=TV&sort=date&limit=50&offset=50&nsfw=0');
      expect(url(const MoBgmBrowseCall(year: 2025, cat: 3)),
          'http://127.0.0.1:18731/v1/browse?from=2025-01-01&before=2026-01-01&platform=${Uri.encodeQueryComponent('剧场版')}&sort=rank&limit=50&offset=0&nsfw=0');
      final tag = Uri.parse(url(const MoBgmFindCall('', tags: ['百合', '校园'], metaTags: ['TV'], airFrom: '2026-01-01', airBefore: '2026-04-01', sort: 'rank', limit: 50)));
      expect(tag.path, '/v1/browse');
      expect(tag.queryParametersAll['tag'], ['百合', '校园']);
      expect(tag.queryParameters['platform'], 'TV');
      expect(tag.queryParameters['from'], '2026-01-01');
      expect(url(const MoBgmMetaCall()), 'http://127.0.0.1:18731/v1/meta');
      expect(() => MoBangumiEgress.build(const MoBgmMetaCall(), userAgent: 'u'), throwsA(isA<MoBangumiEgressRejected>()), reason: 'Bangumi 那边没有');
    });

    test('海报：认得的摩多主机、海报路径才放行，换成现在的图片地址；以前缓存的 Bangumi 图床地址照旧', () {
      final ep = _ep(['https://api.example.com', 'https://api2.example.net'], image: 'https://img.example.com');
      Uri img(String u) => MoBangumiEgress.build(MoBgmImageCall(Uri.parse(u)), userAgent: 'u', endpoint: ep).url;
      expect(img('https://api2.example.net/p/400602/0123456789ab/m.jpg'), Uri.parse('https://img.example.com/p/400602/0123456789ab/m.jpg'));
      expect(img('https://lain.bgm.tv/r/400/pic/cover/l/a.jpg'), Uri.parse('https://lain.bgm.tv/r/400/pic/cover/l/a.jpg'));
      for (final bad in [
        'https://evil.example/p/400602/0123456789ab/m.jpg',
        'https://img.example.com/v1/meta',
        'https://img.example.com/p/400602/0123456789ab/m.jpg?x=1',
        'https://img.example.com/p/../etc/m.jpg',
      ]) {
        expect(() => img(bad), throwsA(isA<MoBangumiEgressRejected>()), reason: bad);
      }
    });
  });

  group('客户端', () {
    MoBangumiClient client(http.Client http, MoBgmEndpoint Function() ep, {List<Uri>? good, Future<void> Function(Object?)? meta, bool metaDue = false}) =>
        MoBangumiClient(
          httpClient: http,
          version: '0.1.0',
          enabled: () => true,
          discoverEnabled: () => true,
          endpoint: ep,
          delay: (_) async {},
          onModuoGood: (b) => good?.add(b),
          moduoMetaDue: () => metaDue,
          onModuoMeta: meta,
        );

    test('第一个地址连不上换下一个，并记住能用的；全部连不上算连不上、冷却，界面能知道是摩多服务', () async {
      final seen = <http.Request>[];
      final good = <Uri>[];
      final c = client(_fakeV1(down: {'api.example.com'}, seen: seen), () => _ep(['https://api.example.com', 'https://api2.example.net']), good: good);
      final s = await c.subject(400602);
      expect(s!.displayName, '葬送的芙莉莲');
      expect([for (final r in seen) r.url.host], ['api.example.com', 'api2.example.net']);
      expect(good, [Uri.parse('https://api2.example.net')]);

      final dead = client(_fakeV1(down: {'api.example.com', 'api2.example.net'}), () => _ep(['https://api.example.com', 'https://api2.example.net']));
      await expectLater(dead.subject(400602), throwsA(isA<MoBangumiUnavailable>().having((e) => e.moduo, 'moduo', isTrue).having((e) => e.connectivity, 'connectivity', isTrue)));
      expect(dead.coolingUntil, isNotNull);
      await expectLater(dead.subject(400602), throwsA(isA<MoBangumiUnavailable>()), reason: '冷却里不再发');
    });

    test('429 不换地址，照 Retry-After 冷却', () async {
      final seen = <http.Request>[];
      final c = client(_fakeV1(seen: seen, status: 429), () => _ep(['https://api.example.com', 'https://api2.example.net']));
      await expectLater(c.subject(400602), throwsA(isA<MoBangumiUnavailable>()));
      expect(seen, hasLength(1));
    });

    test('返回换成 Bangumi 的样子：搜索、条目（别名、海报三档、评分人数）、全部章节、关联「续集」、每日放送、按月浏览、蜜柑 id', () async {
      final c = client(_fakeV1(), () => _ep(['http://127.0.0.1:18731']));
      final hits = await c.search('葬送的芙莉莲');
      expect(hits.first.id, 400602);
      final s = (await c.subject(400602))!;
      expect(s.aliases, isNotEmpty);
      expect(s.imageUrl, matches(RegExp(r'^http://127\.0\.0\.1:18731/p/400602/[0-9a-f]{12}/m\.jpg$')));
      final eps = await c.episodes(400602);
      expect(eps.where((e) => e.isMain).first.ep, 1);
      expect({for (final e in eps) e.type}.length, greaterThan(1), reason: '全部类型');
      final rels = await c.relations(400602);
      expect(rels.firstWhere((r) => r.id == 515759).isSequel, isTrue);
      final cal = await c.calendar();
      expect(cal, isNotEmpty);
      expect(cal.every((i) => i.airWeekday != null), isTrue);
      final page = await c.browse(year: 2026, month: 10, cat: 1);
      expect(page.items, isNotEmpty);
      expect(page.total, greaterThanOrEqualTo(page.items.length));
      final item = (await c.catalogSubject(400602))!;
      expect(item.ratingTotal, greaterThan(1000));
      expect(item.largeImageUrl, endsWith('/l.jpg'));
      final mikan = (jsonDecode(_read('subject-400602.json')) as Map)['sites']['mikan'];
      expect(item.mikanId, int.parse('$mikan'));
      expect(MoBgmCatalogItem.fromJson(item.toJson()).mikanId, item.mikanId, reason: '存进缓存再读出来也在');
    });

    test('地址表一天取一次、跟着成功的请求顺手取；验签由 MoModuoService 做', () async {
      final got = <Object?>[];
      final c = client(_fakeV1(), () => _ep(['http://127.0.0.1:18731']), meta: (e) async => got.add(e), metaDue: true);
      await c.subject(400602);
      await Future<void>.delayed(Duration.zero);
      await c.meta();
      expect(got, [null], reason: '样本里的服务端还没配地址表');
    });

    test('缓存分开：Bangumi 的缓存不给摩多服务用，「显示成人向条目」开关前后也分开', () async {
      var ep = MoBgmEndpoint.official;
      var calls = 0;
      final mock = MockClient((r) async {
        calls++;
        if (r.url.host == 'api.bgm.tv') {
          return http.Response.bytes(utf8.encode(jsonEncode({'id': 400602, 'name': 'x', 'name_cn': '官方的'})), 200, headers: {'content-type': 'application/json'});
        }
        return _v1(r);
      });
      final repo = MoBangumiRepository(client(mock, () => ep), MoMemoryBangumiCache());
      expect((await repo.subject(400602))!.nameCn, '官方的');
      ep = _ep(['http://127.0.0.1:18731']);
      expect((await repo.subject(400602))!.nameCn, '葬送的芙莉莲');
      ep = _ep(['http://127.0.0.1:18731'], adult: true);
      await repo.subject(400602);
      expect(calls, 3);
      await repo.subject(400602);
      expect(calls, 3, reason: '同一个命名空间里走缓存');
    });
  });

  test('成人向海报：开关关着（或来源不是摩多服务）时媒体库、订阅这些地方拿不到海报；开着且是摩多服务才有', () async {
    final m = _service(plain: true);
    await m.load();
    final net = MoNet(moduo: m);
    MoNet.debugInstance = net;
    addTearDown(() => MoNet.debugInstance = null);
    await m.noteAdult([5]);
    final names = MoLibraryNames()..debugSet(const [], posters: {5: 'a.jpg', 6: 'b.jpg'});
    expect(names.posterOf(5), isNull);
    expect(names.posterOf(6), 'b.jpg');
    await m.setShowAdult(true);
    expect(names.posterOf(5), isNull, reason: '来源还是官方，开关不起作用');
    net.bgmSource = MoBgmSource.moduo;
    await m.saveOverride('http://127.0.0.1:18731');
    expect(net.showAdultNow, isTrue);
    expect(names.posterOf(5), 'a.jpg');
    final again = _service(plain: true);
    await again.load();
    expect(again.isAdult(5), isTrue, reason: '见过的成人向条目记下来了');
  });
}
