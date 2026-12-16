import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/media/mo_chinese_variants.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';

/// 解析器补强。用例挑的是真实清单里有代表性的写法（名字做了替换或用
/// 公开的发布名），不是清单本身。
void main() {
  group('作品名去年份和噪声', () {
    test('末尾的年份取进年份字段，挨着的 SD / IMAX 去掉', () {
      final a = MoReleaseName.parse('[Raws] Gintama 2006 SD - 001 [x264].mkv');
      expect(a.title, 'Gintama');
      expect(a.year, 2006);
      expect(a.episode, 1);
      final b = MoReleaseName.parse(
          'Starfall 2014 IMAX BluRay 1080p AVC DTS-HD MA 5.1 x264-MgX [ETRX].mkv');
      expect(b.title, 'Starfall');
      expect(b.year, 2014);
      final c = MoReleaseName.parse('Girls Band Shout Hey Future 2025-[1080p][BDRIP][x265.OPUS].mkv');
      expect(c.title, 'Girls Band Shout Hey Future');
      expect(c.year, 2025);
    });

    test('作品名里本来就有的数字不动', () {
      expect(MoReleaseName.parse('Glass Runner 2049.1080p.WEB-DL.H264.AC3-EVX.mkv').title,
          'Glass Runner 2049');
      expect(MoReleaseName.parse('[Group] SD Gundam World - 03 [1080p].mkv').title,
          'SD Gundam World');
    });

    test('只用下划线分词的作品名换成空格', () {
      final r = MoReleaseName.parse('[POPGA][Mobile_Suit_Orbital_Hathor][HEVC][2160P][BDrip][01].mkv');
      expect(r.title, 'Mobile Suit Orbital Hathor');
    });
  });

  group('合进文件夹的信息', () {
    test('季数只写在文件夹名上', () {
      final w = MoWorkInfo.of(
          '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv',
          ['连载中.做种', '连载中', '2026年10月TV', '药屋少女的呢喃 第三季']);
      expect(w.release.season, isNull);
      expect(w.season, 3);
      expect(w.year, 2026);
      expect(w.release.episode, 49);
      expect(w.workTitle, '药屋少女的呢喃 第三季');
      expect(w.searchTitles, ['药屋少女的呢喃', 'Kusuriya no Hitorigoto']);
    });

    test('只写季数的文件夹（作品名里的 / 拆出来的）退回上一层', () {
      final w = MoWorkInfo.of('[Group] Ranma - 25 [1080p].mkv', ['2026年10月TV', '乱马1', '2 第三季']);
      expect(w.workTitle, '乱马1 第三季');
      expect(w.season, 3);
      expect(moIsSeasonOnlyFolder('2 第三季'), isTrue);
      expect(moIsSeasonOnlyFolder('药屋少女的呢喃 第三季'), isFalse);
      expect(moFolderWorkTitle(['动画', 'Show', 'Season 2']), 'Show Season 2');
    });

    test('特典文件夹里的文件按特典算', () {
      final w = MoWorkInfo.of('[Official MV] Song Title (Anime ver.) [WEB-DL 1080p].mkv',
          ['超时空辉夜姬！', '[Group] Chou Kaguya-hime! [WebRip 1080P]', 'Extras']);
      expect(w.kind, MoReleaseKind.extra);
      final sp = MoWorkInfo.of('01.mkv', ['Show', 'SPs']);
      expect(sp.kind, MoReleaseKind.sp);
      // 文件名自己有类型的照旧。
      final pv = MoWorkInfo.of('[Group][Show][PV01][1080P].mkv', ['Show', 'Extras']);
      expect(pv.kind, MoReleaseKind.pv);
    });

    test('作品名末尾的罗马数字当季数', () {
      final w = MoWorkInfo.of('[Group] Youjo Senki II - 03 [1080p].mkv', ['2026年07月TV', '幼女战记 第二季']);
      expect(w.season, 2);
      expect(moTrailingRomanSeason('Katainaka no Ossan, Kensei ni Naru II'), 2);
      expect(moTrailingRomanSeason('幼女战记 II'), isNull);
    });
  });

  group('搜索候选名', () {
    test('繁体转简体只用在搜索词里，界面上照旧显示原文', () {
      final w = MoWorkInfo.of('[Group] 與妳相戀到生命盡頭 - 01 [1080p].mkv',
          ['2026年07月TV', '与你相恋到生命尽头']);
      expect(w.workTitle, '與妳相戀到生命盡頭');
      expect(w.searchTitles, ['与你相恋到生命尽头']);
      expect(moToSimplifiedChinese('從前面來的神谷先生'), '从前面来的神谷先生');
      expect(moHasTraditionalChinese('药屋少女的呢喃'), isFalse);
    });

    test('作品文件夹下面又套了发布组文件夹：上一层的中文名排第一', () {
      final w = MoWorkInfo.of('[KiraHouse] Mae no Shoumen Kamiya-san - 01 [WebRip 1080p].mkv', [
        '2026年07月TV',
        '从前面来的神谷先生',
        '[KiraHouse] Mae no Shoumen Kamiya-san [01-12][WebRip 1080p HEVC-10bit AAC]',
      ]);
      expect(w.searchTitles.first, '从前面来的神谷先生');
      final scene = MoWorkInfo.of('Neonpunk.Edgewalkers.S02E01.1080p.NF.WEB-DL.mkv', [
        '2026年10月TV',
        '霓虹朋克：边缘行走者 2',
        'Neonpunk.Edgewalkers.S02.1080p.NF.WEB-DL.DUAL.DDP5.1.H.264-VARYX',
      ]);
      expect(scene.searchTitles.first, '霓虹朋克：边缘行走者 2');
      expect(scene.searchTitles, contains('Neonpunk Edgewalkers'));
      expect(scene.season, 2);
    });

    test('罗马音缩写排在中文名后面', () {
      final w = MoWorkInfo.of('[Group] Hyakkano - 25 [1080p].mkv',
          ['2026年07月TV', '超超超超超喜欢你的100个女朋友 第三季']);
      expect(w.searchTitles, ['超超超超超喜欢你的100个女朋友', 'Hyakkano']);
    });

    test('中英混排的名字另出一个纯中文的', () {
      expect(moCjkPartOfMixedTitle('THE WORLD IS DANCING 世界在起舞'), '世界在起舞');
      expect(moCjkPartOfMixedTitle('银魂 Gintama'), '银魂');
      expect(moCjkPartOfMixedTitle('FX 战士久留美'), isNull);
      expect(moCjkPartOfMixedTitle('铁旅！meet with 铁道少女'), isNull);
      expect(moSearchTitles(folderTitle: '银魂 Gintama TV&Movie'), ['银魂', '银魂 Gintama']);
    });

    test('去掉季数、年份和合集标记', () {
      expect(moSearchTitleOf('Re：从零开始的异世界生活 第四季 夺还篇'), 'Re：从零开始的异世界生活 夺还篇');
      expect(moSearchTitleOf('Show Second Season'), 'Show');
      expect(moSearchTitleOf('Super no Ura de Yani Suu Futari S01'), 'Super no Ura de Yani Suu Futari');
      expect(moSearchTitleOf('银魂 Gintama TV'), '银魂 Gintama');
    });
  });
}
