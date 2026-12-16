import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';

/// 「合集和其他」和剧场版、单集条目的版本表（认得出是这部番的视频发布，番剧页上都要
/// 找得到、能手动下载；订阅不碰这一组；音乐、画集、漫画这些不能带进来）。
MoSiteRelease _r(String title, {MoReleaseSite site = MoReleaseSite.dmhy, String? category, DateTime? at}) =>
    MoSiteRelease(site: site, title: title, category: category, published: at ?? DateTime.utc(2026, 11, 1));

List<MoSiteRelease> _load(String name) => [
      for (final l in File('test/fixtures/sites/titles-$name.tsv').readAsLinesSync())
        if (l.contains('\t')) _r(l.split('\t')[1], site: l.startsWith('acgrip') ? MoReleaseSite.acgrip : MoReleaseSite.dmhy),
    ];

MoMikanRow _row(String title, String hash, {int day = 1}) =>
    MoMikanRow(title: title, infoHash: hash, published: DateTime.utc(2026, 11, day), torrentPath: '/Download/$hash.torrent');

void main() {
  group('只进「合集和其他」的', () {
    final s1 = MoSubjectNames.of(['我推的孩子'], episodes: (1, 11));
    final s2 = MoSubjectNames.of(['我推的孩子 第二季'], episodes: (12, 24));

    test('没写季号、认不出集数的包：只给第一季', () {
      final bd = _r('[ReinForce] 我推的孩子/Oshi no Ko (BDRip 1920x1080 x264 FLAC)');
      expect(s1.matches(bd), isFalse);
      expect(s1.matchesMisc(bd), isTrue);
      expect(s2.matchesMisc(bd), isFalse);
    });

    test('跨季全集：涉及的每一季都列', () {
      final all = _r('【动漫国字幕组】★04月新番[【我推的孩子】][01-24(全集)][1080P][简体][MP4]');
      expect(s1.matchesMisc(all), isTrue);
      expect(s2.matchesMisc(all), isTrue);
      expect(MoSubjectNames.of(['我推的孩子 第三季'], episodes: (25, 35)).matchesMisc(all), isFalse);
    });

    test('不收：版本表里已经有的、写了别的季号的、发布组标错季号的、剧场版、别的作品', () {
      expect(s1.matchesMisc(_r('[LoliHouse] 【我推的孩子】 / Oshi no Ko - 03 [WebRip 1080p]')), isFalse);
      expect(s1.matchesMisc(_r('[H-Enc] 【我推的孩子】 第三季 / Oshi no Ko 3rd Season (BDRip 1080p HEVC FLAC)')), isFalse);
      expect(s1.matchesMisc(_r('[7³ACG] 【我推的孩子】/Oshi no Ko S01 | 25-35 [简繁字幕] BDrip 1080p x265 OPUS 2.0')), isFalse);
      final tv = MoSubjectNames.of(['孤独摇滚！'], episodes: (1, 12));
      expect(tv.matchesMisc(_r('[北宇治字幕组] 剧场总集篇 孤独摇滚！Re: / Re:Re: / Bocchi the Rock! - Recap [Movie][BDRip][1080p]')), isFalse);
      expect(tv.matchesMisc(_r('【舞台剧/悠哈璃羽下北泽项目部】[LIVE STAGE Bocchi the Rock 孤独摇滚舞台剧 2024][PartI + Part II + Sps + DVD][x264 1080p]')),
          isFalse);
    });

    test('花园的分类不是动画的（音乐、漫画）：版本表和这一组都不收；没有分类字段的照名字筛', () {
      final s3 = MoSubjectNames.of(['药屋少女的呢喃 第三季'], episodes: (49, 72));
      const music = '[Hi-Res][261002]TVアニメ『薬屋のひとりごと 第3期』ED「AIYOU」／Eve[96kHz/24bit][FLAC]药屋少女的呢喃 第三季';
      expect(s3.matches(_r(music)), isTrue, reason: '没有分类时名字和季号对得上');
      expect(s3.matches(_r(music, category: '音樂')), isFalse);
      expect(s3.matchesMisc(_r(music, category: '音樂')), isFalse);
      final manga = _r('(一般コミック)[はまじあき] 孤独摇滚/ Bocchi the Rock/ぼっち・ざ・ろっく！ (まんがタイムKRコミックス) 第1巻-第5巻', category: '漫畫');
      expect(MoSubjectNames.of(['孤独摇滚！'], episodes: (1, 12)).matchesMisc(manga), isFalse);
      expect(MoSubjectNames.of(['孤独摇滚！'], episodes: (1, 12)).matches(_r('[桜都字幕组] 孤独摇滚！ / Bocchi the Rock! [01][1080p]', category: '動畫')), isTrue);
      expect(MoReleaseSite.dmhy.videoCategory('季度全集'), isTrue);
      expect(MoReleaseSite.acgrip.videoCategory('随便什么'), isTrue, reason: 'ACG.RIP 搜的就是动画分类');
    });

    test('六部番的样本：第一季的这一组里有 BD 包和跨季全集，没有一条同时进版本表；剧场版的标题一条都不进', () {
      for (final c in [
        ('oshinoko', ['我推的孩子', '【推しの子】'], (1.0, 11.0)),
        ('frieren', ['葬送的芙莉莲', '葬送のフリーレン'], (1.0, 28.0)),
        ('spyfamily', ['间谍过家家', 'SPY×FAMILY'], (1.0, 25.0)),
      ]) {
        final m = MoSubjectNames.of(c.$2, episodes: c.$3);
        final rs = _load(c.$1);
        final misc = rs.where(m.matchesMisc).toList();
        expect(misc, isNotEmpty, reason: c.$1);
        expect(misc.where(m.matches), isEmpty);
        expect(misc.where((r) => r.isMovie), isEmpty);
      }
    });
  });

  group('剧场版、单集条目', () {
    test('剧场版条目（放送类型）：中文名不带「剧场版」也认标题里写了剧场版的；没有集数的算正片', () {
      final m = MoSubjectNames.of(['间谍过家家 代号：白', '劇場版 SPY×FAMILY CODE: White'], movie: true);
      final r = _r('[漫猫字幕组&猫恋汉化组] 间谍过家家 代号：白/SPY×FAMILY CODE: White (MOVIE BDRIP 1080p AVC AAC MP4 2023 简中)');
      expect(m.matches(r), isTrue);
      expect(m.matchesMisc(r), isFalse);
    });

    test('单集的 OVA：没有集数的发布算正片', () {
      final m = MoSubjectNames.of(['某番 OVA'], single: true, episodeCount: 1);
      expect(m.matches(_r('[某组] 某番 OVA [BDRip 1080p]')), isTrue);
    });

    test('版本表：剧场版里没有集数的发布按组、分辨率列成版本（算第 1 集），没有「合集和其他」', () {
      final page = MoMikanBangumi(id: 1, title: '', groups: [
        MoMikanGroup(id: 7, name: '甲组', rows: [
          _row('[甲组] 某剧场版 [BDRip 1080p HEVC]', 'a' * 40, day: 2),
          _row('[甲组] 某剧场版 [BDRip 720p AVC]', 'b' * 40),
        ]),
      ]);
      final g = moBuildVersions(page, single: true);
      expect(g, hasLength(1));
      expect(g.single.misc, isFalse);
      expect(g.single.rows.map((r) => r.resolution).toSet(), {'1080p', '720p'});
      expect(g.single.rows.every((r) => r.latestEpisode == 1), isTrue);
    });

    test('moSubjectSingle：放送类型是剧场版、或者总共 1 集', () {
      expect(moSubjectSingle(const MoBgmCatalogItem(id: 1, name: 'x', nameCn: 'x', eps: 1)), isTrue);
      expect(moSubjectSingle(const MoBgmCatalogItem(id: 1, name: 'x', nameCn: 'x', eps: 0, platform: '剧场版')), isTrue);
      expect(moSubjectSingle(const MoBgmCatalogItem(id: 1, name: 'x', nameCn: 'x', eps: 12, platform: 'TV')), isFalse);
    });
  });

  group('「合集和其他」这一组', () {
    test('TV 条目：蜜柑上没有集数的发布不再丢掉，收进最下面这一组（合集行，按分辨率分，从新到旧）', () {
      final page = MoMikanBangumi(id: 1, title: '', groups: [
        MoMikanGroup(id: 7, name: '甲组', rows: [
          _row('[甲组] 某番 / Bou - 01 [WebRip 1080p]', '1' * 40, day: 5),
          _row('[甲组] 某番 / Bou [BDRip 1080p HEVC]', '2' * 40, day: 3),
          _row('[甲组] 某番 / Bou Vol.2 [BDRip 1080p HEVC]', '3' * 40, day: 4),
          _row('[甲组] 某番 / Bou [BDRip 720p]', '4' * 40, day: 2),
        ]),
      ]);
      final g = moBuildVersions(page);
      expect(g.map((x) => x.misc), [false, true]);
      final misc = g.last;
      expect(misc.id, moMiscGroupId);
      expect(misc.name, '合集和其他');
      expect(misc.siteOnly, isTrue, reason: '没有订阅、没有显示更多');
      expect(misc.rows.map((r) => r.resolution), ['1080p', '720p']);
      expect(misc.rows.every((r) => r.batch), isTrue);
      expect(misc.rows.first.episodes.map((e) => e.row.infoHash), ['3' * 40, '2' * 40]);
      expect(g.first.rows.single.episodes.single.row.infoHash, '1' * 40);
    });

    test('合并：别站只进这一组的发布并进来，和蜜柑、版本表里的同一条只留一次', () {
      final page = MoMikanBangumi(id: 1, title: '', groups: [
        MoMikanGroup(id: 7, name: '甲组', rows: [_row('[甲组] 某番 / Bou [BDRip 1080p HEVC]', '2' * 40)]),
      ]);
      final dup = _r('[甲组] 某番 / Bou [BDRip 1080p HEVC]');
      final all = _r('[乙组] 某番 [01-24 合集][1080p]', site: MoReleaseSite.acgrip);
      final m = moMergeVersions(page, [MoSiteVersionsResult(MoReleaseSite.acgrip, MoSiteVersionsState.ok, misc: [dup, all])]);
      final misc = m.groups.singleWhere((g) => g.misc);
      final titles = [for (final r in misc.rows) for (final e in r.episodes) e.row.title];
      expect(titles, hasLength(2));
      expect(misc.sources, {'mikan', 'acgrip'});
    });
  });
}
