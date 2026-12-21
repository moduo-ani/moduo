import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 动漫花园、ACG.RIP 的搜索 RSS（11-24 取的真实样本，test/fixtures/sites）。
String _fx(String name) => File('test/fixtures/sites/$name').readAsStringSync();

/// 收下请求后一直不回（连响应头都不回）的客户端：测超时管不管整个请求。
class _Hang extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Completer<http.StreamedResponse>().future;
}

MoSiteClient _parser(MoReleaseSite s) => MoSiteClient(s, host: () => 'x.test');

List<MoSiteRelease> _dmhy() => _parser(MoReleaseSite.dmhy).parseSearch(_fx('dmhy-rss-search.xml')).releases;
List<MoSiteRelease> _acg() => [
      ..._parser(MoReleaseSite.acgrip).parseSearch(_fx('acgrip-rss-search.xml')).releases,
      ..._parser(MoReleaseSite.acgrip).parseSearch(_fx('acgrip-rss-search-p2.xml')).releases,
    ];

void main() {
  group('样本解析', () {
    test('动漫花园：54 条，都有磁链和 infohash，没有种子地址；字幕组都认得出', () {
      final rs = _dmhy();
      expect(rs, hasLength(54));
      expect(rs.every((r) => r.magnet != null && r.infoHash != null && r.infoHash!.length == 40), isTrue);
      expect(rs.every((r) => r.torrentUrl == null), isTrue);
      expect(rs.every((r) => r.downloadUrl == r.magnet), isTrue);
      expect(rs.every((r) => r.release.groups.isNotEmpty), isTrue, reason: '按文件夹名解析，标题里的 / 不切');
      expect(rs.every((r) => r.release.episode != null), isTrue);
      expect(rs.first.published, DateTime.utc(2026, 11, 21, 1, 25, 53));
    });

    test('ACG.RIP：第 1 页 30 条（满页，有下一页），第 2 页 24 条；种子地址、大小，没有 infohash', () {
      final p1 = _parser(MoReleaseSite.acgrip).parseSearch(_fx('acgrip-rss-search.xml'));
      final p2 = _parser(MoReleaseSite.acgrip).parseSearch(_fx('acgrip-rss-search-p2.xml'));
      expect(p1.releases, hasLength(30));
      expect(p1.hasMore, isTrue);
      expect(p2.releases, hasLength(24));
      expect(p2.hasMore, isFalse);
      final r = p1.releases.first;
      expect(r.torrentUrl, 'https://acg.rip/t/368204.torrent');
      expect(r.downloadUrl, r.torrentUrl);
      expect(r.infoHash, isNull);
      expect(r.size, 1463168000);
      expect(r.link, 'https://acg.rip/t/368204');
      expect(r.release.groups, ['NEST']);
      expect(r.titleNames, ['某暗部的少女共栖', 'とある暗部の少女共棲', 'A Certain Dark Item']);
      expect(r.key, startsWith('title:'));
    });

    test('没有结果：两个站都回空列表', () {
      expect(_parser(MoReleaseSite.dmhy).parseSearch(_fx('dmhy-rss-none.xml')).releases, isEmpty);
      final acg = _parser(MoReleaseSite.acgrip).parseSearch(_fx('acgrip-rss-none.xml'));
      expect(acg.releases, isEmpty);
      expect(acg.hasMore, isFalse);
    });

    test('不是 RSS 时抛格式变了', () {
      expect(() => _parser(MoReleaseSite.dmhy).parseSearch('<html><body>blocked</body></html>'),
          throwsA(isA<MoSiteFormatChanged>()));
    });
  });

  group('哪些算这部番', () {
    test('中文名就够：两个站 108 条全对得上（繁体标题也算）', () {
      final names = MoSubjectNames.of(['某暗部的少女共栖']);
      final all = [..._dmhy(), ..._acg()];
      expect(all.where(names.matches), hasLength(all.length));
    });

    test('只给原名也对得上（标题里带日文名或罗马音的）', () {
      final names = MoSubjectNames.of(['とある暗部の少女共棲']);
      final hits = _acg().where(names.matches).toList();
      expect(hits, isNotEmpty);
      expect(hits.every((r) => r.title.contains('とある暗部の少女共棲')), isTrue);
    });

    test('季号要对上：第二季的番剧页不列第一季，第一季不列第二季', () {
      final s2 = MoSubjectNames.of(['某暗部的少女共栖 第二季']);
      expect(_dmhy().where(s2.matches), isEmpty);
      final s1 = MoSubjectNames.of(['葬送的芙莉莲']);
      final r2 = MoSiteRelease(site: MoReleaseSite.dmhy, title: '[LoliHouse] 葬送的芙莉莲 第二季 / Sousou no Frieren S2 - 03 [WebRip 1080p HEVC-10bit AAC]');
      final r1 = MoSiteRelease(site: MoReleaseSite.dmhy, title: '[LoliHouse] 葬送的芙莉莲 / Sousou no Frieren - 03 [WebRip 1080p HEVC-10bit AAC]');
      expect(s1.matches(r1), isTrue);
      expect(s1.matches(r2), isFalse);
      expect(MoSubjectNames.of(['葬送的芙莉莲 第二季']).matches(r2), isTrue);
    });

    test('别的作品不算（关键词碰巧是子串的）', () {
      final names = MoSubjectNames.of(['某暗部']);
      expect(_dmhy().where(names.matches), isEmpty);
    });
  });

  // 11-24 第二轮取样：6 部番（有续作、剧场版、繁体组多、名字写法多的），标题清单在 titles-*.tsv。数字是 11-24 量出来的，
  // 人工核过：带章节号范围时版本表里没有混进来的；没算进来的是跨季全集、发布组自己标错季号的、认不出集数的 BD 包和
  // 别的作品（舞台剧、原声、画集、剧场版）。
  group('六部番的样本（作品名、季号、剧场版、集数范围）', () {
    List<MoSiteRelease> load(String name) => [
          for (final l in File('test/fixtures/sites/titles-$name.tsv').readAsLinesSync())
            if (l.contains('\t'))
              MoSiteRelease(site: l.startsWith('acgrip') ? MoReleaseSite.acgrip : MoReleaseSite.dmhy, title: l.split('\t')[1]),
        ];
    int count(List<MoSiteRelease> rs, List<String> names, (double, double)? range, {int? episodeCount}) =>
        rs.where(MoSubjectNames.of(names, episodes: range, episodeCount: episodeCount).matches).length;

    test('带章节号范围：每季各算各的，没有一条同时算进两部', () {
      final cases = <String, List<(List<String>, (double, double)?, int)>>{
        'frieren': [
          (['葬送的芙莉莲', '葬送のフリーレン'], (1, 28), 188),
          (['葬送的芙莉莲 第二季', '葬送のフリーレン 第2期'], (29, 38), 321),
        ],
        'kusuriya': [
          (['药屋少女的呢喃', '薬屋のひとりごと'], (1, 24), 99),
          (['药屋少女的呢喃 第二季', '薬屋のひとりごと 第2期'], (25, 48), 326),
          (['药屋少女的呢喃 第三季', '薬屋のひとりごと 第3期'], (49, 72), 101),
        ],
        'spyfamily': [
          (['间谍过家家', 'SPY×FAMILY'], (1, 25), 152),
          (['间谍过家家 第二季', 'SPY×FAMILY Season 2'], (26, 37), 144),
          (['间谍过家家 第三季', 'SPY×FAMILY Season 3'], (38, 50), 210),
          (['剧场版 间谍过家家 代号：白', '劇場版 SPY×FAMILY CODE: White'], null, 11),
        ],
        'bocchi': [
          (['孤独摇滚！', 'ぼっち・ざ・ろっく！'], (1, 12), 213),
        ],
        'oshinoko': [
          (['我推的孩子', '【推しの子】'], (1, 11), 211),
          (['我推的孩子 第二季', '【推しの子】第2期'], (12, 24), 143),
          (['我推的孩子 第三季', '【推しの子】第3期'], (25, 35), 147),
        ],
      };
      for (final c in cases.entries) {
        final rs = load(c.key);
        final matchers = [for (final s in c.value) MoSubjectNames.of(s.$1, episodes: s.$2)];
        for (var i = 0; i < c.value.length; i++) {
          expect(rs.where(matchers[i].matches).length, c.value[i].$3, reason: '${c.key} ${c.value[i].$1.first}');
        }
        for (final r in rs) {
          expect(matchers.where((m) => m.matches(r)).length, lessThanOrEqualTo(1), reason: r.title);
        }
      }
    });

    test('只有总集数时：第一季照旧，后几季没写季号的接着编号的宁可漏掉，不混进别的季', () {
      final rs = load('frieren');
      expect(count(rs, ['葬送的芙莉莲', '葬送のフリーレン'], null, episodeCount: 28), 188);
      expect(count(rs, ['葬送的芙莉莲 第二季', '葬送のフリーレン 第2期'], null, episodeCount: 10), 236);
      // 什么都不给时第一季会把第二季接着编号的全算进来：这就是要集数范围的原因。
      expect(count(rs, ['葬送的芙莉莲'], null), greaterThan(280));
    });

    MoSiteRelease r(String title) => MoSiteRelease(site: MoReleaseSite.dmhy, title: title);

    test('名字的各种写法：【】里、用 _ 连着、括号里的别名、中文名空一格接外文名、零宽字符', () {
      final s1 = MoSubjectNames.of(['我推的孩子'], episodes: (1, 11));
      expect(s1.matches(r('[jibaketa合成][代理商粵語]【我推的孩子】/ Oshi no Ko - 01 [粵日雙語+內封繁體中文字幕]')), isTrue);
      final fr = MoSubjectNames.of(['葬送的芙莉莲'], episodes: (1, 28));
      expect(fr.matches(r('【悠哈璃羽字幕社】[葬送的芙莉莲_Sousou no Frieren][25v2][x264 1080p][CHT]')), isTrue);
      expect(fr.matches(r('[7³ACG​] ​葬送的芙莉莲/Sousou no Frieren S01 | 01-28 [简繁字幕] BDrip 1080p AV1 OPUS 2.0')), isTrue);
      final ku = MoSubjectNames.of(['药屋少女的呢喃 第二季'], episodes: (25, 48));
      expect(ku.matches(r('【豌豆字幕组】[药屋少女的呢喃（药师少女的独语）/ Kusuriya no Hitorigoto][25-48][简体][1080P][MP4]')), isTrue);
      final spy = MoSubjectNames.of(['间谍过家家', 'SPY×FAMILY'], episodes: (1, 25));
      expect(spy.matches(r('[织梦字幕组][间谍过家家 SPY×FAMILY][BD-RIP][下卷][13-25集][1080P][AVC][简日双语]')), isTrue);
      expect(MoSubjectNames.of(['药屋少女的呢喃'], episodes: (1, 24)).matches(r('【悠哈璃羽字幕社】[药屋少女的呢喃/药屋少女的独语_Kusuriya no Hitorigoto][14+sp14][1080p][CHS&JP]')), isTrue);
    });

    test('季号写在另一对括号里也认；只写「第二部分」不算季号', () {
      final s1 = MoSubjectNames.of(['间谍过家家'], episodes: (1, 25));
      final s2 = MoSubjectNames.of(['间谍过家家 第二季'], episodes: (26, 37));
      final a = r('[爱恋字幕社&猫恋汉化组][10月新番][间谍过家家][Spy x Family S2][01][1080P][MP4][GB][简中]');
      expect(s1.matches(a), isFalse);
      expect(s2.matches(a), isTrue);
      final part2 = r('【爪爪Studio】★10月新番[間諜過家家 第二部分/SPY×FAMILY Part 2][22][1080p][HEVC][BIG5][MP4][招募翻譯校對]');
      expect(s1.matches(part2), isTrue);
      expect(s2.matches(part2), isFalse);
    });

    test('接着编号、没写季号的：按章节号范围归季', () {
      final s1 = MoSubjectNames.of(['我推的孩子'], episodes: (1, 11));
      final s3 = MoSubjectNames.of(['我推的孩子 第三季'], episodes: (25, 35));
      final e35 = r('[Skymoon-Raws] 【我推的孩子】 / Oshi no Ko - 35 [ViuTV][WEB-DL][1080p][AVC AAC][CHT][SRT][MKV]');
      expect(s1.matches(e35), isFalse);
      expect(s3.matches(e35), isTrue);
    });

    test('发布组把季号标错的、跨季全集：哪一季都不算', () {
      final s1 = MoSubjectNames.of(['我推的孩子'], episodes: (1, 11));
      final s2 = MoSubjectNames.of(['我推的孩子 第二季'], episodes: (12, 24));
      final wrong = r('[7³ACG] 【我推的孩子】/Oshi no Ko S01 | 25-35 [简繁字幕] BDrip 1080p x265 OPUS 2.0');
      expect(s1.matches(wrong), isFalse);
      final all = r('【动漫国字幕组】★04月新番[【我推的孩子】][01-24(全集)][1080P][简体][MP4]');
      expect(s1.matches(all), isFalse);
      expect(s2.matches(all), isFalse);
    });

    test('剧场版只给剧场版条目', () {
      final tv = MoSubjectNames.of(['间谍过家家', 'SPY×FAMILY'], episodes: (1, 25));
      final movie = MoSubjectNames.of(['剧场版 间谍过家家 代号：白', '劇場版 SPY×FAMILY CODE: White']);
      final m1 = r('[ReinForce] 间谍过家家 剧场版/Spy x Family ~Code White~ (BDRip 1920x1080 x264 FLAC)');
      final m2 = r('【喵萌奶茶屋】★剧场版★[间谍过家家 / 间谍家家酒 / SPYxFAMILY Code: White][Movie][1080p][简日双语][招募翻译]');
      expect(tv.matches(m1), isFalse);
      expect(tv.matches(m2), isFalse);
      expect(movie.matches(m2), isTrue);
      expect(movie.movie, isTrue);
    });
  });

  group('按组归', () {
    test('两个站合起来：花园在前；同一条发布只留一条；简繁写法的组名归一组', () {
      final r = moGroupSiteReleases([..._dmhy(), ..._acg()], MoSubjectNames.of(['某暗部的少女共栖']));
      expect(r.unmatched, 0);
      final byKey = {for (final g in r.groups) g.key: g};
      expect(byKey.keys.toSet(), {'极影字幕毁片党', 'tsdm字幕组', 'lolihouse', '绿茶字幕组', '喵萌奶茶屋', 'nest'});
      // NEST 只在 ACG.RIP 上发了。
      expect(byKey['nest']!.sites, {MoReleaseSite.acgrip});
      expect(byKey['nest']!.name, 'NEST');
      // TSDM 只在花园上（ACG.RIP 样本里没有）。
      expect(byKey['tsdm字幕组']!.sites, {MoReleaseSite.dmhy});
      // 同一串标题只出现一次。
      final titles = [for (final g in r.groups) for (final x in g.releases) moReleaseTitleKey(x.title)];
      expect(titles.toSet(), hasLength(titles.length));
      // ACG.RIP 和花园重复的那些留的是花园的（有 infohash）。
      final ep7 = byKey['lolihouse']!.releases.firstWhere((x) => x.release.episode == 7);
      expect(ep7.site, MoReleaseSite.dmhy);
      expect(ep7.infoHash, isNotNull);
      // 组里从新到旧；组按最近一条发布排。
      for (final g in r.groups) {
        for (var i = 1; i < g.releases.length; i++) {
          expect(!(g.releases[i].published!.isAfter(g.releases[i - 1].published!)), isTrue);
        }
      }
      for (var i = 1; i < r.groups.length; i++) {
        expect(!(r.groups[i].releases.first.published!.isAfter(r.groups[i - 1].releases.first.published!)), isTrue);
      }
    });

    test('不给名字时不筛；没对上的条数记下来', () {
      expect(moGroupSiteReleases(_dmhy(), null).unmatched, 0);
      expect(moGroupSiteReleases(_dmhy(), MoSubjectNames.of(['别的番'])).unmatched, 54);
    });

    test('标题开头没有字幕组的归到空键那一组，名字为 null', () {
      final r = moGroupSiteReleases([
        MoSiteRelease(site: MoReleaseSite.acgrip, title: '某番 - 01 [1080p]', published: DateTime.utc(2026, 11, 1)),
      ], null);
      expect(r.groups.single.key, '');
      expect(r.groups.single.name, isNull);
    });

    test('联合组：A&B 算一组，名字写「A & B」', () {
      final r = MoSiteRelease(site: MoReleaseSite.dmhy, title: '[喵萌奶茶屋&LoliHouse] 某番 / Bou - 01 [WebRip 1080p]');
      expect(r.groupKey, '喵萌奶茶屋&lolihouse');
      expect(moGroupSiteReleases([r], null).groups.single.name, '喵萌奶茶屋 & LoliHouse');
    });
  });

  group('站点', () {
    test('搜索地址：关键词编码；ACG.RIP 搜动画分类，第 2 页起换路径；花园不翻页', () {
      expect(MoReleaseSite.dmhy.searchPath(' 某 番 '), '/topics/rss/rss.xml?keyword=%E6%9F%90+%E7%95%AA');
      expect(MoReleaseSite.acgrip.searchPath('x'), '/1.xml?term=x');
      expect(MoReleaseSite.acgrip.searchPath('x', page: 3), '/1/page/3.xml?term=x');
      expect(MoReleaseSite.dmhy.pageSize, isNull);
      expect(MoReleaseSite.acgrip.pageSize, 30);
    });

    test('订阅源的键和 origin', () {
      expect(MoReleaseSite.dmhy.siteKeyOf('  某暗部的少女共栖 '), 'dmhy:kw:某暗部的少女共栖');
      expect(MoReleaseSite.acgrip.origin, 'site:acgrip');
      expect(MoReleaseSite.byOrigin('site:dmhy'), MoReleaseSite.dmhy);
      expect(MoReleaseSite.byOrigin('site:mikan'), isNull);
    });

    test('地址设置：默认、自填、认不出的不存、和默认一样时删掉', () async {
      SharedPreferences.setMockInitialValues({});
      await MoReleaseSiteSettings.load();
      expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'share.dmhy.org');
      expect(await MoReleaseSiteSettings.save(MoReleaseSite.dmhy, 'https://dmhy.mirror.test/'), isTrue);
      expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'dmhy.mirror.test');
      expect(await MoReleaseSiteSettings.save(MoReleaseSite.dmhy, 'http://insecure.test'), isFalse);
      expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'dmhy.mirror.test');
      final p = await SharedPreferences.getInstance();
      expect(p.getString('moduo_dmhy_host'), 'dmhy.mirror.test');
      expect(await MoReleaseSiteSettings.save(MoReleaseSite.dmhy, 'share.dmhy.org'), isTrue);
      expect(p.getString('moduo_dmhy_host'), isNull);
      // 另一个站不受影响。
      expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.acgrip), 'acg.rip');
      await MoReleaseSiteSettings.load();
      expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'share.dmhy.org');
    });
  });

  group('客户端', () {
    late List<Uri> sent;
    late http.Response Function(http.Request) reply;
    late DateTime now;
    late MoMemoryBangumiCache cache;

    MoSiteClient client(MoReleaseSite s, {bool enabled = true}) => MoSiteClient(
          s,
          client: () => MockClient((r) async {
            sent.add(r.url);
            return reply(r);
          }),
          host: () => '${s.id}.example.test',
          cache: cache,
          enabled: () => enabled,
          clock: () => now,
          delay: (_) async {},
        );

    setUp(() {
      sent = [];
      now = DateTime(2026, 11, 24, 12);
      cache = MoMemoryBangumiCache();
      reply = (_) => http.Response.bytes(File('test/fixtures/sites/acgrip-rss-search.xml').readAsBytesSync(), 200);
    });

    test('搜索：https、主机照设置、路径和关键词；30 分钟内走缓存', () async {
      final c = client(MoReleaseSite.acgrip);
      final r = await c.search('某暗部的少女共栖');
      expect(r.value.releases, hasLength(30));
      expect(r.value.hasMore, isTrue);
      expect(sent.single.toString(), 'https://acgrip.example.test/1.xml?term=%E6%9F%90%E6%9A%97%E9%83%A8%E7%9A%84%E5%B0%91%E5%A5%B3%E5%85%B1%E6%A0%96');
      now = now.add(const Duration(minutes: 29));
      final again = await c.search(' 某暗部的少女共栖 ');
      expect(again.value.releases, hasLength(30));
      expect(again.value.releases.first.torrentUrl, 'https://acg.rip/t/368204.torrent');
      expect(sent, hasLength(1));
      now = now.add(const Duration(minutes: 2));
      await c.search('某暗部的少女共栖');
      expect(sent, hasLength(2));
    });

    test('第 2 页单独缓存', () async {
      final c = client(MoReleaseSite.acgrip);
      await c.search('x');
      await c.search('x', page: 2);
      await c.search('x', page: 2);
      expect(sent.map((u) => u.path), ['/1.xml', '/1/page/2.xml']);
    });

    test('5xx：冷却，冷却里不发；有过期缓存时返回缓存并带上错误', () async {
      final c = client(MoReleaseSite.acgrip);
      await c.search('x');
      now = now.add(const Duration(hours: 1));
      reply = (_) => http.Response('busy', 503);
      final r = await c.search('x');
      expect(r.value.releases, hasLength(30));
      expect(r.error, isA<MoSiteUnavailable>());
      expect(c.coolingUntil, now.add(const Duration(seconds: 30)));
      await expectLater(c.search('y'), throwsA(isA<MoSiteUnavailable>()));
      expect(sent, hasLength(2), reason: '冷却里不发');
      now = now.add(const Duration(seconds: 31));
      reply = (_) => http.Response.bytes(File('test/fixtures/sites/dmhy-rss-none.xml').readAsBytesSync(), 200);
      expect((await c.search('y')).value.releases, isEmpty);
      expect(c.coolingUntil, isNull);
    });

    test('用户亲手重试：自己定的冷却不拦，离上一次失败至少 3 秒；再失败冷却不变长；自动的照旧等', () async {
      final waits = <Duration>[];
      final c = MoSiteClient(MoReleaseSite.acgrip, client: () => MockClient((r) async => reply(r)), host: () => 'acg.example.test', clock: () => now, delay: (d) async { waits.add(d); now = now.add(d); });
      final good = reply;
      reply = (_) => http.Response('busy', 503);
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>()));
      expect(c.coolingUntil, now.add(const Duration(seconds: 30)));
      var n = c.requestsSent;
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>()));
      expect(c.requestsSent, n, reason: '没说是亲手点的，冷却里不发');

      waits.clear();
      c.retryByUser();
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>()));
      expect(c.requestsSent, n + 1);
      expect(waits, [const Duration(seconds: 3)], reason: '刚失败完就点，隔 3 秒再发');
      expect(c.coolingUntil, now.add(const Duration(seconds: 30)), reason: '亲手点的失败了，冷却不翻倍');

      now = now.add(const Duration(seconds: 10));
      waits.clear();
      reply = good;
      c.retryByUser();
      await c.search('x');
      expect(waits, isEmpty, reason: '已经隔够了，马上发');
      expect(c.coolingUntil, isNull);
      c.retryByUser();
      expect(c.coolingUntil, isNull, reason: '没在冷却，什么都不变');
    });

    test('对方说了等多久（503 带 Retry-After）：亲手重试也要等', () async {
      final c = client(MoReleaseSite.dmhy);
      reply = (_) => http.Response('', 503, headers: {'retry-after': '120'});
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>()));
      c.retryByUser();
      expect(c.coolingUntil, now.add(const Duration(seconds: 120)));
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>()));
      expect(sent, hasLength(1));
    });

    test('429 照 Retry-After 冷却', () async {
      final c = client(MoReleaseSite.dmhy);
      reply = (_) => http.Response('', 429, headers: {'retry-after': '120'});
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>().having((e) => e.status, 'status', 429)));
      expect(c.coolingUntil, now.add(const Duration(seconds: 120)));
    });

    test('网络错误算连不上', () async {
      final c = MoSiteClient(MoReleaseSite.dmhy,
          client: () => MockClient((_) async => throw const SocketException('refused')), host: () => 'h.test', delay: (_) async {});
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>().having((e) => e.connectivity, 'connectivity', isTrue)));
    });

    test('对方迟迟不回响应头：按时放弃，算连不上', () async {
      final c = MoSiteClient(MoReleaseSite.dmhy,
          client: () => _Hang(), host: () => 'h.test', delay: (_) async {}, timeout: const Duration(milliseconds: 50));
      await expectLater(c.search('x'), throwsA(isA<MoSiteUnavailable>().having((e) => e.connectivity, 'connectivity', isTrue)));
    });

    test('找番的联网开关关着：不发请求', () async {
      final c = client(MoReleaseSite.dmhy, enabled: false);
      await expectLater(c.search('x'), throwsA(isA<MoBangumiDisabled>()));
      expect(sent, isEmpty);
    });

    test('回来的不是 RSS：格式变了，不冷却', () async {
      final c = client(MoReleaseSite.dmhy);
      reply = (_) => http.Response.bytes(utf8.encode('<html>你被拦截了</html>'), 200);
      await expectLater(c.search('x'), throwsA(isA<MoSiteFormatChanged>()));
      expect(c.coolingUntil, isNull);
    });

    test('订阅源地址就是搜索 RSS', () {
      expect(client(MoReleaseSite.dmhy).rssUrl(' 某番 '), 'https://dmhy.example.test/topics/rss/rss.xml?keyword=%E6%9F%90%E7%95%AA');
    });

    test('闸门：只管自己站的订阅源；地址换成设置里的主机；失败按种类记冷却', () async {
      final c = client(MoReleaseSite.dmhy);
      final gate = MoSiteFeedGate(MoReleaseSite.dmhy, () async => c);
      MoFeed feed(String origin) => MoFeed(
            id: 'f1',
            host: 'share.dmhy.org',
            secretKey: 'k',
            createdAt: now,
            updatedAt: now,
            origin: origin,
          );
      expect(gate.handles(feed('site:dmhy')), isTrue);
      expect(gate.handles(feed('site:acgrip')), isFalse);
      expect(gate.handles(feed('site:mikan')), isFalse);
      final u = await gate.resolve(feed('site:dmhy'), Uri.parse('https://share.dmhy.org/topics/rss/rss.xml?keyword=x'));
      expect(u.toString(), 'https://dmhy.example.test/topics/rss/rss.xml?keyword=x');
      expect(await gate.run(feed('site:dmhy'), () async => 'ok'), 'ok');
      await expectLater(gate.run(feed('site:dmhy'), () async => throw const MoFeedException(MoFeedErrorKind.timeout)),
          throwsA(isA<MoFeedException>()));
      expect(gate.blockedUntil(feed('site:dmhy')), isNotNull);
      // 对方说了等多久：这个站别的请求也等那么久。
      now = now.add(const Duration(hours: 1));
      await expectLater(
          gate.run(feed('site:dmhy'), () async => throw const MoFeedException(MoFeedErrorKind.http, status: 429, retryAfter: Duration(minutes: 20))),
          throwsA(isA<MoFeedException>()));
      expect(gate.blockedUntil(feed('site:dmhy')), now.add(const Duration(minutes: 20)));
    });
  });
}
