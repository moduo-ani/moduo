// 可选的线上核对：对着正式的摩多服务把客户端用到的几种请求各走一遍（搜索、服务端认番和对集、条目和章节、海报三档、
// 每日放送、签名地址表）。默认跳过；只在设了 MODUO_ONLINE_API 时跑，请求之间照客户端的间隔，一共二十来个请求：
//
//   MODUO_ONLINE_API=https://api.moduo.tv flutter test --no-pub test/moduo_service_online_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moduo_match/matcher.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final api = Platform.environment['MODUO_ONLINE_API'] ?? '';
  final skip = api.isEmpty ? '没设 MODUO_ONLINE_API，跳过' : false;
  late Uri base;
  late MoBangumiClient client;
  late MoBangumiRepository repo;

  setUpAll(() {
    if (api.isEmpty) return;
    base = Uri.parse(api);
    client = MoBangumiClient(
      httpClient: http.Client(),
      version: '0.1.0',
      enabled: () => true,
      discoverEnabled: () => true,
      endpoint: () => MoBgmEndpoint.moduo(apiBases: [base], image: base, knownHosts: {base.host}),
    );
    repo = MoBangumiRepository(client, MoMemoryBangumiCache());
  });

  test('地址表：key id 是内置的那把，验得过；改一个字节验不过', () async {
    SharedPreferences.setMockInitialValues({});
    final meta = (await client.meta() as Map).cast<String, Object?>();
    expect(meta['data_version'], isNotEmpty);
    expect(meta['matcher_version'], isNotEmpty);
    final signed = (meta['endpoints'] as Map).cast<String, Object?>();
    expect(signed['key_id'], 'moduo-2026');
    final s = MoModuoService();
    await s.load();
    final payload = await s.verify(signed);
    expect(payload, isNotNull);
    expect(payload!['api'], contains(api));
    final bytes = base64.decode(signed['payload'] as String);
    final bad = [...bytes]..[bytes.length ~/ 2] ^= 1;
    expect(await s.verify({...signed, 'payload': base64.encode(bad)}), isNull);
    final sig = base64.decode(signed['signature'] as String);
    final badSig = [...sig]..[sig.length - 1] ^= 1;
    expect(await s.verify({...signed, 'signature': base64.encode(badSig)}), isNull);
    expect(await s.offer(signed), isTrue);
    expect(s.listVersion, payload['version']);
    // ignore: avoid_print
    print('meta: data_version=${meta['data_version']} matcher=${meta['matcher_version']} list=v${payload['version']} '
        'expires=${payload['expires_at']}');
  }, skip: skip);

  test('搜索', () async {
    final hits = await client.search('葬送的芙莉莲');
    expect(hits.map((s) => s.id), contains(400602));
    final found = await repo.find('孤独摇滚');
    expect(found.value.items.first.displayName, contains('孤独摇滚'));
    // ignore: avoid_print
    print('search: 芙莉莲 ${hits.length} 条；孤独摇滚 第一条 ${found.value.items.first.id}');
  }, skip: skip);

  test('服务端认番（/v1/match/batch）和对集', () async {
    MoRecFile f(String dir, String title, int ep, List<String> names) => MoRecFile(
        relPath: '$dir/[Sub] $title - ${ep.toString().padLeft(2, '0')} [1080p].mkv',
        title: title,
        episode: ep.toDouble(),
        kind: 'episode',
        searchTitles: names);
    final groups = [
      MoRecGroup(groupDir: '葬送的芙莉莲', files: [
        for (final e in [1, 2, 3]) f('葬送的芙莉莲', 'Sousou no Frieren', e, ['Sousou no Frieren', '葬送的芙莉莲']),
      ]),
      MoRecGroup(groupDir: 'Bocchi the Rock', files: [
        for (final e in [1, 2]) f('Bocchi the Rock', 'Bocchi the Rock!', e, ['Bocchi the Rock!', '孤独摇滚！']),
      ]),
      MoRecGroup(groupDir: '药屋少女的呢喃', files: [
        for (final e in [1, 2]) f('药屋少女的呢喃', 'Kusuriya no Hitorigoto', e, ['Kusuriya no Hitorigoto', '药屋少女的呢喃']),
      ]),
    ];
    final r = await client.match([for (final g in groups) MoMatchQuery.ofGroup(g).toJson()]);
    expect(r.version, isNotEmpty);
    final out = <String>[];
    for (final (i, g) in groups.indexed) {
      final x = r.results[i];
      expect(x['state'], 'auto', reason: g.groupDir);
      final chain = MoMatchChain.fromJson(x['chain'] as Map);
      final subject = chain.subjects[(x['subject_id'] as num).toInt()]!;
      final files = await MoMatcher(chain.catalog).mapEpisodes(subject, g.files);
      expect(files.length, g.files.length, reason: '${g.groupDir} 每个文件都对上了集');
      out.add('${g.groupDir}→${subject.id} ${subject.displayName}（${files.values.map((m) => m.episodeNumber).join(',')}）');
    }
    expect(r.results[0]['subject_id'], 400602);
    // ignore: avoid_print
    print('match ${r.version}: ${out.join('；')}');
  }, skip: skip);

  test('条目、章节和海报三档（s 200、m 400、l 800）', () async {
    final raw = (await client.subjectRaw(400602))!;
    expect(raw['name_cn'], '葬送的芙莉莲');
    final eps = await client.episodes(400602);
    expect(eps.length, greaterThanOrEqualTo(28));
    final images = (raw['images'] as Map).cast<String, String>();
    final widths = <String, int>{};
    for (final (k, size) in [('small', 's'), ('common', 'm'), ('large', 'l')]) {
      final url = Uri.parse(images[k]!);
      expect(url.host, base.host);
      expect(url.path, endsWith('/$size.jpg'));
      final bytes = Uint8List.fromList(await client.image(url));
      final w = _jpegWidth(bytes);
      expect(w, isNotNull, reason: '$size 是 JPEG');
      widths[size] = w!;
    }
    expect(widths['s']!, lessThanOrEqualTo(200));
    expect(widths['m']!, lessThanOrEqualTo(400));
    expect(widths['l']!, lessThanOrEqualTo(800));
    expect(widths['s']! < widths['m']! && widths['m']! < widths['l']!, isTrue);
    final chars = await client.peopleRaw(const MoBgmCharactersCall(400602));
    expect((chars as Map)['items'], isNotEmpty);
    // ignore: avoid_print
    print('subject 400602: ${eps.length} 集；海报宽 $widths；角色 ${(chars['items'] as List).length} 个');
  }, skip: skip);

  test('每日放送和分类浏览', () async {
    final cal = await client.calendar();
    expect(cal, isNotEmpty);
    final days = {for (final c in cal) c.airWeekday};
    expect(days.length, 7);
    expect(cal.where((c) => c.imageUrl != null).length, greaterThan(cal.length ~/ 2), reason: '多数带海报');
    final page = await repo.browse(year: 2026, month: 10, cat: 1);
    expect(page.value.items, isNotEmpty);
    // ignore: avoid_print
    print('calendar: ${cal.length} 部，${days.length} 天；2026-10 TV ${page.value.items.length} 部');
  }, skip: skip);
}

/// JPEG 的宽：找 SOF 段（C0–CF，除了 C4、C8、CC）。
int? _jpegWidth(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) return null;
    final m = b[i + 1];
    final len = (b[i + 2] << 8) | b[i + 3];
    if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) return (b[i + 7] << 8) | b[i + 8];
    i += 2 + len;
  }
  return null;
}
