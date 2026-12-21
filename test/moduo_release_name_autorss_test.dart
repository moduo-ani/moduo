import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 作者旧项目攒下的标题写法。
void main() {
  MoReleaseName p(String s) => MoReleaseName.parse(s);

  group('累计集数和季内集数', () {
    test('「总第77」「第总69」「(84)」去掉，取季内集数', () {
      expect(p('[GroupX] 药屋少女的呢喃 第三季 [11 - 总第77][1080p][简繁内封].mp4').episode, 11);
      final r = p('[GroupX] 药屋少女的呢喃 03 - 第总69 [1080p][简日双语].mp4');
      expect(r.episode, 3);
      expect(r.title, '药屋少女的呢喃');
      expect(p('[GroupX] 药屋少女的呢喃 [12(84)][1080p][简日双语].mp4').episode, 12);
      expect(p('[GroupX] 药屋少女的呢喃 - 11 (84) [1080p].mp4').episode, 11);
      final range = p('[GroupX] 药屋少女的呢喃 总第67~77 [1080p].mp4');
      expect(range.episode, isNull);
      expect(range.title, '药屋少女的呢喃');
    });

    test('括号里的年份不当累计集数', () {
      final r = p('[GroupX] Show (2019) - 05 [1080p].mkv');
      expect(r.episode, 5);
      expect(r.year, 2019);
    });

    test('S01E11 取 E 后面的集数', () {
      final r = p('[Nesuto] Kusuriya no Hitorigoto S01E11 [1080p][CHS].mkv');
      expect(r.season, 1);
      expect(r.episode, 11);
    });

    test('全角数字照样认（Python 的 \\d 认全角，Dart 不认）', () {
      expect(p('[GroupX] Show - １２ [1080p].mp4').episode, 12);
    });

    test('S2 - 03 是第 2 季第 3 集，不是季数范围', () {
      final r = p('[GroupX] Show S2 - 03 [1080p].mkv');
      expect(r.season, 2);
      expect(r.episode, 3);
      expect(r.isBatch, isFalse);
    });
  });

  group('作品名里的括号和竖线', () {
    // 发布标题走的是 parseFolderName：里面的「/」不是路径。
    MoReleaseName p(String s) => MoReleaseName.parseFolderName(s);

    test('夹在作品名中间的「【】」不截断作品名；标记还是标记', () {
      final r = p('[GroupX]  用【循环利息】强制收回借出的魔力 - 12 [1080P][WEB-DL][AAC AVC][CHT][MP4]');
      expect((r.title, r.episode, r.groups.single), ('用循环利息强制收回借出的魔力', 12, 'GroupX'));
      expect(r.fileName, contains('【循环利息】'));
      expect(p('[GroupY] 用【循环利息】强制收回借出的魔力 / Revo - 12 (1920x1080 AVC AAC MP4)').title, '用循环利息强制收回借出的魔力 / Revo');
      expect(p('[GroupX] 某番【简体内嵌】第二版 - 03 [1080p]').title, isNot(contains('简体内嵌')));
      final whole = p('[GroupX] 【我推的孩子】第三季 - 03 [1080P]');
      expect((whole.title, whole.season, whole.episode), ('我推的孩子', 3, 3));
    });

    test('几个译名用竖线隔开、每个后面都有集数：都去掉；名字里本来的数字留着', () {
      MoReleaseName r(int e) => p('[搬运][GroupX] 罗梅莉亚战记 $e|ロメリア戦记 $e❘Romelia War Chronicle $e(1080P 繁简中字 多国字幕)');
      expect((r(12).title, r(12).episode), ('罗梅莉亚战记|ロメリア戦记❘Romelia War Chronicle', 12));
      expect(r(11).title, r(12).title);
      expect(p('[搬运][GroupX]苍き伝承 ウェルシュ＆シェダー 08|Aoki Denshou: Welsh & Shedar 08(1080P 无字幕)').title,
          '苍き伝承 ウェルシュ＆シェダー|Aoki Denshou: Welsh & Shedar');
      expect(p('[GroupX] 路人超能100|Mob Psycho 100 - 05 [1080p]').title, contains('100|'));
    });

    test('文件名一样认', () {
      final r = MoReleaseName.parse('D:/Anime/[GroupX] 用【循环利息】强制收回借出的魔力 - 12 [1080P].mkv');
      expect((r.title, r.episode, r.fileName), ('用循环利息强制收回借出的魔力', 12, '[GroupX] 用【循环利息】强制收回借出的魔力 - 12 [1080P].mkv'));
    });
  });

  group('合集', () {
    test('范围和合集一类的词', () {
      for (final s in [
        '[GroupX] Show 01~11 [1080p].mp4',
        '[GroupX] Show [01-13Fin][1080p].mp4',
        '[GroupX] Show 合集 [1080p].mp4',
        '[GroupX] Show 全集 [1080p][简繁内封]',
        '[GroupX] Show [Batch][1080p]',
        '[GroupX] Show 批量 [1080p]',
      ]) {
        expect(p(s).isBatch, isTrue, reason: s);
      }
      final r = p('[GroupX] Show 01~11 [1080p].mp4');
      expect((r.episode, r.episodeEnd), (1, 11));
      expect(r.title, 'Show');
    });

    test('单集不算合集；「Fin版」也不算', () {
      expect(p('[GroupX] Show - 12 [1080p].mp4').isBatch, isFalse);
      expect(p('[GroupX] Show - 12 Fin版 [1080p].mp4').isBatch, isFalse);
    });

    test('季数、剧场版的范围不当集数：Season 1-4、第1-4季、MOVIE 1-3', () {
      for (final s in ['[GroupX] Show Season 1-4 [BDRip 1080p]', '[GroupX] Show 第1-4季 [1080p]', '[GroupX] Show MOVIE 1-3 [1080p]']) {
        final r = p(s);
        expect(r.episode, isNull, reason: s);
        expect(r.isBatch, isTrue, reason: s);
        expect(r.title, 'Show', reason: s);
      }
      expect(p('[GroupX] Show MOVIE 1-3 [1080p]').kind, MoReleaseKind.movie);
    });
  });

  group('修正版号', () {
    test('09v2、[12v3]、- 05 v2、[v2]、[16v2]', () {
      expect((p('[GroupX] Show 09v2 [1080p].mp4').episode, p('[GroupX] Show 09v2 [1080p].mp4').version), (9, 2));
      expect(p('[GroupX] Show [12v3][1080p].mp4').version, 3);
      expect(p('[GroupX] Show - 05 v2 [1080p].mp4').version, 2);
      expect(p('[GroupX] Show - 05 [v2][1080p].mp4').version, 2);
      final r = p('[GroupX] Show [16v2][1080p].mp4');
      expect((r.episode, r.version), (16, 2));
    });

    test('v1.0 这种软件版本号不算，也不留在作品名里', () {
      final r = p('[GroupX] Show v1.0 - 03 [1080p].mp4');
      expect(r.version, isNull);
      expect(r.episode, 3);
      expect(r.title, 'Show');
    });
  });

  group('字幕组和字幕标记', () {
    test('作品名里的「外挂」不是外挂字幕', () {
      final r = p('[GroupX] S级开外挂魔术师 - 05 [1080p][简体内嵌].mp4');
      expect(r.title, 'S级开外挂魔术师');
      expect(r.subtitleTags, ['简体内嵌']);
    });

    test('括号里的和单独写的照样认；「内嵌中字」连写也认', () {
      expect(p('[GroupX] Show - 05 [1080p][外挂字幕].mkv').subtitleTags, ['外挂字幕']);
      expect(p('[GroupX] Show - 05 [1080p][简繁外挂].mkv').subtitleTags, ['简繁外挂']);
      expect(p('4K内嵌中字.mp4').subtitleTags, ['内嵌中字']);
    });

    test('联合发布按 & ＆ × 拆成几个字幕组', () {
      expect(p('[喵萌奶茶屋&LoliHouse] 药屋少女的呢喃 - 49 [WebRip 1080p HEVC-10bit AAC][简繁内封字幕].mkv').groups,
          ['喵萌奶茶屋', 'LoliHouse']);
      expect(p('[A＆B×C] Show - 02 [1080p].mp4').groups, ['A', 'B', 'C']);
    });

    test('编码和位深', () {
      final hevc = p('[GroupX] Show - 12 [1080p][HEVC 10bit][CHT].mkv');
      expect((hevc.videoCodec, hevc.bitDepth), ('HEVC', 10));
      final avc = p('[GroupX] Show - 12 [1080p][AVC 8bit][简体内嵌].mp4');
      expect((avc.videoCodec, avc.bitDepth), ('AVC', 8));
    });
  });

  test('「特別编集版」一类的总集篇算 SP', () {
    final r = p('[GroupX] 鬼灭之刃 游郭篇 特別编集版 [1080p].mp4');
    expect(r.kind, MoReleaseKind.sp);
    expect(r.title, '鬼灭之刃 游郭篇');
  });

  group('旧项目也没解决的（预期失败，记下来）', () {
    test('全程绝对编号（第二季接着写 - 84）换算不了季内集数', () {
      // 不知道这一季从哪一集开始，只能写文件里的数；对齐留给 Bangumi 章节。
      expect(p('[GroupX] Show S2 - 84 [1080p].mp4').episode, 9);
    }, skip: '已知：绝对编号换算不了季内集数');

    test('作品名本身是方括号里的数字（[86]）', () {
      final r = p('[GroupX] [86] - 03 [1080p].mp4');
      expect(r.episode, 3);
    }, skip: '已知：方括号里的数字先被当成集数');
  });
}
