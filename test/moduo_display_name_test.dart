import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/media/mo_episode_order.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_subtitle_match.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';

const _real = r'D:\Anime';
const _kusuDir = '$_real\\2026年10月TV\\药屋少女的呢喃 第三季';
const _kusu49 =
    '$_kusuDir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv';
const _kusu50 =
    '$_kusuDir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv';
const _kusu51 =
    '$_kusuDir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 51 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv';
const _kusu53 =
    '$_kusuDir\\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 53 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv';
const _kusu53mp4 =
    '$_kusuDir\\[Hanamoe Sub][Kusuriya no Hitorigoto][53][1080p][JPSC].mp4';
const _liliaDir =
    '$_real\\BD\\[ACG-Studio] Nova／Starlit Liner Prisma Lilia [Ma10p_1080p]';
const _lilia01 =
    '$_liliaDir\\[ACG-Studio] Nova／Starlit Liner Prisma Lilia [01][Ma10p_1080p][x265_flac_aac].mkv';
const _lilia02 =
    '$_liliaDir\\[ACG-Studio] Nova／Starlit Liner Prisma Lilia [02][Ma10p_1080p][x265_flac_aac].mkv';
const _lilia03 =
    '$_liliaDir\\[ACG-Studio] Nova／Starlit Liner Prisma Lilia [03][Ma10p_1080p][x265_flac_aac].mkv';
const _liliaOva =
    '$_liliaDir\\[ACG-Studio] Nova／Starlit Liner Prisma Lilia [OVA][Ma10p_1080p][x265_flac].mkv';
const _eva01 = '$_real\\1995年TV\\10月-新世纪星舰战士\\01.mkv';
const _eva02 = '$_real\\1995年TV\\10月-新世纪星舰战士\\02.mkv';
const _kaguya =
    '$_real\\剧场版\\超时空辉夜姬！\\[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封].mkv';

void main() {
  group('文件夹取作品名', () {
    test('分类文件夹停下，日期前缀去掉', () {
      expect(moFolderWorkTitle(['dev', 'real', '1995年TV', '10月-新世纪星舰战士']),
          '新世纪星舰战士');
      expect(moFolderWorkTitle(['2013年剧场版', '2013年11月9日-倒转的星空']), '倒转的星空');
      expect(moFolderWorkTitle(['2026年10月TV', '药屋少女的呢喃 第三季']), '药屋少女的呢喃 第三季');
      expect(moFolderWorkTitle(['real', '2026年10月TV']), isNull);
      expect(moFolderWorkTitle(['2013年剧场版']), isNull);
      expect(moFolderWorkTitle(['连载中.做种']), isNull);
      expect(moFolderWorkTitle(['BD']), isNull);
      expect(moFolderWorkTitle([]), isNull);
    });

    test('发布组文件夹按文件名的办法解析', () {
      expect(
          moFolderWorkTitle(['BD', '[ACG-Studio] Nova／Starlit Liner Prisma Lilia [Ma10p_1080p]']),
          'Nova／Starlit Liner Prisma Lilia');
    });

    test('季文件夹写成「上一级 Season 2」，特典文件夹跳过', () {
      expect(moFolderWorkTitle(['动画', '三月的灯塔', 'Season 2']), '三月的灯塔 Season 2');
      expect(moFolderWorkTitle(['三月的灯塔', '第二季']), '三月的灯塔 第二季');
      expect(moFolderWorkTitle(['三月的灯塔', 'SPs']), '三月的灯塔');
      expect(moFolderWorkTitle(['三月的灯塔', 'S02', 'Extras']), '三月的灯塔 S02');
    });

    test('分类文件夹的判断', () {
      for (final name in [
        '2026年10月TV',
        '1995年TV',
        '2013年剧场版',
        '2026',
        '2026年',
        '2026年10月',
        '10月',
        '秋季新番',
        '剧场版',
        'TV',
        'BD',
        '连载中.做种',
        'D:',
      ]) {
        expect(moIsCategoryFolder(name), isTrue, reason: name);
      }
      for (final name in ['药屋少女的呢喃 第三季', '10月-新世纪星舰战士', '三月的灯塔', 'EVA']) {
        expect(moIsCategoryFolder(name), isFalse, reason: name);
      }
    });

    test('日期前缀', () {
      expect(moStripFolderDatePrefix('10月-新世纪星舰战士'), '新世纪星舰战士');
      expect(moStripFolderDatePrefix('2013年11月9日-倒转的星空'), '倒转的星空');
      expect(moStripFolderDatePrefix('2026-10-04 某番'), '某番');
      expect(moStripFolderDatePrefix('10月的某番'), '10月的某番');
      expect(moStripFolderDatePrefix('86 不存在的战区'), '86 不存在的战区');
    });

    test('路径里的各级文件夹', () {
      expect(moMediaDirectorySegments(_eva01),
          ['Anime', '1995年TV', '10月-新世纪星舰战士']);
      expect(moMediaDirectorySegments('webdav://conn-1/real/1995%E5%B9%B4TV/EVA/01.mkv'),
          ['real', '1995年TV', 'EVA']);
      expect(
          moMediaDirectorySegments(
              'http://127.0.0.1:33222/webdav/stream?conn=x&path=%2Fa%2Fb%2F01.mkv'),
          ['a', 'b']);
      expect(moMediaDirectorySegments('01.mkv'), isEmpty);
    });
  });

  group('显示名', () {
    test('药屋：文件名是罗马音、文件夹是中文时作品名用文件夹名', () {
      final n = MoMediaDisplayName.of(videoPath: _kusu49);
      expect(n.work, '药屋少女的呢喃 第三季');
      expect(n.episode, '第 49 集');
      expect(n.full, '药屋少女的呢喃 第三季 第 49 集');
      expect(n.groupAndSpec, 'Hanamoe Sub&KiraHouse · 1080p HEVC');
      expect(n.tooltip, moMediaFileName(_kusu49));
      expect(n.tooltip, endsWith('.mkv'));
      expect(n.recognized, isFalse);
      expect(n.sourceLabel, '本机');
    });

    test('EVA：文件名只有集数，作品名来自文件夹', () {
      final n = MoMediaDisplayName.of(videoPath: _eva01);
      expect(n.work, '新世纪星舰战士');
      expect(n.episode, '第 1 集');
      expect(MoMediaDisplayName.of(videoPath: _eva02).full, '新世纪星舰战士 第 2 集');
    });

    test('Illya OVA 写 OVA，剧场版只写作品名', () {
      expect(MoMediaDisplayName.of(videoPath: _liliaOva).full,
          'Nova／Starlit Liner Prisma Lilia OVA');
      final k = MoMediaDisplayName.of(videoPath: _kaguya);
      expect(k.work, '超时空辉夜姬 Chou Kaguya-hime!');
      expect(k.episode, isNull);
      expect(k.nextCardTitle, '超时空辉夜姬 Chou Kaguya-hime!');
    });

    test('都取不到时退回去掉扩展名的文件名，不另写集', () {
      final n = MoMediaDisplayName.of(videoPath: r'D:\01.mkv');
      expect(n.work, '01');
      expect(n.episode, isNull);
    });

    test('已识别的番剧照旧用番名和集名', () {
      final n = MoMediaDisplayName.of(
        videoPath: _kusu49,
        animeId: 123,
        animeTitle: '药屋少女的呢喃',
        episodeTitle: '第49话 测试',
      );
      expect(n.recognized, isTrue);
      expect(n.work, '药屋少女的呢喃');
      // 集一律写「第 N 集」
      expect(n.episodeLine, '第 49 集 测试');
    });

    test('没识别时不用旧记录里的番名（文件名或本机路径）', () {
      final n = MoMediaDisplayName.of(
        videoPath: _kusu50,
        animeTitle: r'D:\Anime\2026年10月TV\药屋少女的呢喃 第三季\[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p HEVC-10bit AAC ASSx2]',
        episodeTitle: 'xxx.mkv',
      );
      expect(n.work, '药屋少女的呢喃 第三季');
      expect(n.episode, '第 50 集');
    });

    test('Jellyfin / Emby 照旧用服务端给的名字', () {
      final n = MoMediaDisplayName.of(
        videoPath: 'jellyfin://abc',
        animeTitle: '某番',
        episodeTitle: '第3话',
      );
      expect(n.recognized, isTrue);
      expect(n.full, '某番 第 3 集');
    });

    test('WebDAV 地址同样解析', () {
      final n = MoMediaDisplayName.of(
          videoPath: 'webdav://c1/real/1995%E5%B9%B4TV/10%E6%9C%88-%E6%96%B0%E4%B8%96%E7%BA%AA%E6%98%9F%E8%88%B0%E6%88%98%E5%A3%AB/02.mkv');
      expect(n.full, '新世纪星舰战士 第 2 集');
      expect(n.sourceLabel, 'WebDAV');
    });

    test('名字里不出现路径（发给第三方的规则不受影响）', () {
      final n = MoMediaDisplayName.of(videoPath: _kusu49);
      expect(moLooksLikePath(n.work), isFalse);
      expect(moLooksLikePath(n.full), isFalse);
      expect(moSanitizeTitleForThirdParty(_kusu49), isNot(contains(r'\')));
    });
  });

  group('同一集两个版本', () {
    test('先比字幕组', () {
      final names = [
        MoMediaDisplayName.of(videoPath: _kusu51),
        MoMediaDisplayName.of(videoPath: _kusu53),
        MoMediaDisplayName.of(videoPath: _kusu53mp4),
      ];
      expect(moDisambiguators(names),
          ['', 'Hanamoe Sub&KiraHouse', 'Hanamoe Sub']);
    });

    test('字幕组一样时比规格，再比容器，最后比来源', () {
      String p(String name) => 'D:\\anime\\Show\\$name';
      expect(
          moDisambiguators([
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p].mkv')),
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [720p].mkv')),
          ]),
          ['1080p', '720p']);
      expect(
          moDisambiguators([
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p HEVC].mkv')),
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p AVC].mkv')),
          ]),
          ['HEVC', 'AVC']);
      expect(
          moDisambiguators([
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p].mkv')),
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p].mp4')),
          ]),
          ['MKV', 'MP4']);
      expect(
          moDisambiguators([
            MoMediaDisplayName.of(videoPath: p('[A] Show - 01 [1080p].mkv')),
            MoMediaDisplayName.of(videoPath: 'webdav://c/x/[A] Show - 01 [1080p].mkv'),
          ]),
          ['本机', 'WebDAV']);
    });
  });

  group('排序和下一集', () {
    String name(String path) => moMediaFileName(path);

    test('按集数排，正片在前，OVA 在后', () {
      final natural = [_lilia01, _lilia02, _lilia03, _liliaOva]..shuffle();
      expect(moSortEpisodes(natural, name).take(3), [_lilia01, _lilia02, _lilia03]);
      expect(moSortEpisodes([_liliaOva, _lilia03, _lilia01, _lilia02], name),
          [_lilia01, _lilia02, _lilia03, _liliaOva]);
    });

    test('同一集的几个版本排在一起，保持原来的先后', () {
      final sorted = moSortEpisodes(
          [_kusu53mp4, _kusu49, _kusu50, _kusu51, _kusu53], name);
      expect(sorted, [_kusu49, _kusu50, _kusu51, _kusu53mp4, _kusu53]);
    });

    test('解析不出的保持自然顺序，放在最后', () {
      const a = r'D:\x\abc.mkv';
      const b = r'D:\x\xyz memo.mkv';
      expect(moSortEpisodes([a, b], name), [a, b]);
      expect(moSortEpisodes([b, a], name), [b, a]);
      expect(moSortEpisodes([a, _eva02, _eva01], name), [_eva01, _eva02, a]);
    });

    test('下一集跳过同一集的其他版本，优先同一个字幕组', () {
      final list = [_kusu49, _kusu50, _kusu51, _kusu53, _kusu53mp4];
      expect(moNextEpisodeIndex(list, 0, name), 1);
      expect(moNextEpisodeIndex(list, 2, name), 3);
      // 当前是 53 的一个版本：下一集没有了（不去另一个 53）。
      expect(moNextEpisodeIndex(list, 3, name), isNull);
      expect(moNextEpisodeIndex(list, 4, name), isNull);
      // 51 看完时 53 有两个版本：选和 51 同一个字幕组的 mkv。
      final swapped = [_kusu49, _kusu50, _kusu51, _kusu53mp4, _kusu53];
      expect(moNextEpisodeIndex(swapped, 2, name), 4);
    });

    test('上一集同样跳过版本', () {
      final list = [_kusu49, _kusu50, _kusu51, _kusu53, _kusu53mp4];
      expect(moPreviousEpisodeIndex(list, 4, name), 2);
      expect(moPreviousEpisodeIndex(list, 3, name), 2);
      expect(moPreviousEpisodeIndex(list, 0, name), isNull);
    });

    test('解析不出的视频：下一集就是紧挨着的下一条', () {
      const list = [r'D:\x\a.mkv', r'D:\x\b.mkv'];
      expect(moNextEpisodeIndex(list, 0, name), 1);
    });
  });

  group('选集面板的行', () {
    test('序号写真实集数，名字写「第 N 集」，重复版本加区分词', () {
      final rows = moEpisodeRows(
          [_kusu49, _kusu50, _kusu51, _kusu53, _kusu53mp4], moTitleFromMediaPath);
      expect(rows.map((r) => r.number), ['49', '50', '51', '53', '53']);
      expect(rows.map((r) => r.name), [
        '第 49 集',
        '第 50 集',
        '第 51 集',
        '第 53 集 · Hanamoe Sub&KiraHouse',
        '第 53 集 · Hanamoe Sub',
      ]);
      expect(rows.first.tooltip, moMediaFileName(_kusu49));
    });

    test('OVA 排在后面，序号空着', () {
      final rows = moEpisodeRows(
          [_lilia01, _lilia02, _lilia03, _liliaOva].reversed.toList(), moTitleFromMediaPath);
      expect(rows.map((r) => r.number), ['01', '02', '03', '']);
      expect(rows.last.name, 'OVA');
    });

    test('解析不出时写去掉扩展名的文件名', () {
      final rows = moEpisodeRows([r'D:\x\abc memo.mkv'], moTitleFromMediaPath);
      expect(rows.single.name, 'abc memo');
      expect(rows.single.number, '');
    });

    test('Jellyfin 的列表照底座给的顺序和名字', () {
      final rows = moEpisodeRows(['jellyfin://2', 'jellyfin://1'], (p) => '名字$p');
      expect(rows.map((r) => r.path), ['jellyfin://2', 'jellyfin://1']);
      expect(rows.map((r) => r.number), ['01', '02']);
      expect(rows.first.name, '名字jellyfin://2');
    });
  });

  group('下一集提示卡', () {
    test('没识别的写「第 50 集」，没有集时写作品名', () {
      expect(moNextEpisodeCardTitle(path: _kusu50, title: 'whatever'), '第 50 集');
      expect(moNextEpisodeCardTitle(path: _eva02, title: '02'), '第 2 集');
      expect(moNextEpisodeCardTitle(path: _kaguya, title: 'x'), '超时空辉夜姬 Chou Kaguya-hime!');
      expect(moNextEpisodeCardTitle(path: _liliaOva, title: 'x'), 'OVA');
    });

    test('识别出的番剧照旧用集名', () {
      expect(moNextEpisodeCardTitle(path: _kusu50, title: '第50话 测试', animeId: 9),
          '第50话 测试');
      expect(moNextEpisodeCardTitle(path: 'emby://a/b', title: '第3话'), '第3话');
    });
  });

  group('外挂字幕补充匹配', () {
    const kaguyaVideo =
        '[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封].mkv';
    const kaguyaSub = '超时空辉夜姬.Pre-S&三明治摸鱼部.简体中文&日文.zh-Hans.ass';

    test('文件夹里只有一个视频：不同名的字幕也算', () {
      expect(
          moExtraSubtitleMatch(
            videoFileName: kaguyaVideo,
            subtitleFileName: kaguyaSub,
            folderVideoNames: const [kaguyaVideo],
          ),
          isTrue);
    });

    test('只有一个视频时，集数明显对不上的字幕不算', () {
      bool match(String sub) => moExtraSubtitleMatch(
            videoFileName: 'Show.01.mkv',
            subtitleFileName: sub,
            folderVideoNames: const ['Show.01.mkv'],
          );
      expect(match('Show.02.srt'), isFalse);
      expect(match('Show.01.eng.srt'), isTrue);
      expect(match('字幕.ass'), isTrue);
    });

    test('「10Bit」不再当成第 10 集', () {
      expect(moEpisodeNumberForSubtitleMatch(kaguyaVideo), isNull);
      expect(moEpisodeNumberForSubtitleMatch(moMediaFileName(_kusu49)), '49');
      expect(moEpisodeNumberForSubtitleMatch('01.mkv'), '1');
      expect(moEpisodeNumberForSubtitleMatch(moMediaFileName(_liliaOva)), isNull);
    });

    test('多集文件夹：集数只对上这一个视频、作品名不矛盾才算', () {
      final videos = [
        moMediaFileName(_kusu49),
        moMediaFileName(_kusu50),
        moMediaFileName(_kusu51),
      ];
      bool match(String video, String sub) => moExtraSubtitleMatch(
            videoFileName: video,
            subtitleFileName: sub,
            folderVideoNames: videos,
          );
      expect(match(videos[1], 'Kusuriya no Hitorigoto 50.chs.ass'), isTrue);
      expect(match(videos[1], '[字幕组] Kusuriya no Hitorigoto [50].sc.ass'), isTrue);
      expect(match(videos[0], 'Kusuriya no Hitorigoto 50.chs.ass'), isFalse);
      // 作品名对不上：拿不准就不算。
      expect(match(videos[1], 'Another Show - 50.chs.ass'), isFalse);
      // 字幕没写集数：不算。
      expect(match(videos[1], 'Kusuriya no Hitorigoto.chs.ass'), isFalse);
      // 作品名只写在文件夹上的字幕（只有集数）：不矛盾，算。
      expect(match(videos[1], '50.chs.ass'), isTrue);
    });

    test('同一集有两个视频版本时，按集数对不上唯一一个视频，不算', () {
      final videos = [moMediaFileName(_kusu53), moMediaFileName(_kusu53mp4)];
      expect(
          moExtraSubtitleMatch(
            videoFileName: videos.first,
            subtitleFileName: 'Kusuriya no Hitorigoto - 53.chs.ass',
            folderVideoNames: videos,
          ),
          isFalse);
    });

    test('EVA 那种只有集数的文件夹', () {
      const videos = ['01.mkv', '02.mkv'];
      expect(
          moExtraSubtitleMatch(
              videoFileName: '02.mkv',
              subtitleFileName: 'EVA 02.sc.ass',
              folderVideoNames: videos),
          isTrue);
      expect(
          moExtraSubtitleMatch(
              videoFileName: '01.mkv',
              subtitleFileName: 'EVA 02.sc.ass',
              folderVideoNames: videos),
          isFalse);
    });

    test('字幕子文件夹', () {
      for (final name in ['Subs', 'subtitles', '字幕', 'SC', 'Subs & Fonts']) {
        expect(moIsSubtitleSubfolder(name, kaguyaVideo), isTrue, reason: name);
      }
      expect(
          moIsSubtitleSubfolder(
              '[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封]',
              kaguyaVideo),
          isTrue);
      expect(moIsSubtitleSubfolder('Fonts', kaguyaVideo), isFalse);
      expect(moIsSubtitleSubfolder('SPs', kaguyaVideo), isFalse);
    });
  });

  group('文件夹名优先和区分词', () {
    test('文件夹名优先：发布组文件夹、分类文件夹、中文文件名都不算', () {
      // 发布组文件夹（带方括号）：照用文件名里的作品名。
      expect(MoMediaDisplayName.of(videoPath: _lilia01).work, 'Nova／Starlit Liner Prisma Lilia');
      // 文件夹是分类文件夹：取不到文件夹名，照用文件名。
      expect(
          MoMediaDisplayName.of(videoPath: r'D:\a\2026年10月TV\[G] Show - 01 [1080p].mkv').work,
          'Show');
      // 文件名本身就是中文：照用文件名。
      expect(
          MoMediaDisplayName.of(videoPath: r'D:\a\某番\[G] 另一个名字 - 01.mkv').work,
          '另一个名字');
      // 文件夹名全是拉丁字母：照用文件名。
      expect(
          MoMediaDisplayName.of(videoPath: r'D:\a\Kusuriya\[G] Kusuriya no Hitorigoto - 01.mkv').work,
          'Kusuriya no Hitorigoto');
      // 日文文件夹也算。
      expect(
          MoMediaDisplayName.of(videoPath: r'D:\a\薬屋のひとりごと\[G] Kusuriya no Hitorigoto - 01.mkv').work,
          '薬屋のひとりごと');
    });

    test('首页文件夹卡的标题用清洗后的名字', () {
      expect(moCleanFolderName('10月-新世纪星舰战士'), '新世纪星舰战士');
      expect(moCleanFolderName('2013年11月9日-倒转的星空'), '倒转的星空');
      expect(moCleanFolderName('[ACG-Studio] Nova／Starlit Liner Prisma Lilia [Ma10p_1080p]'),
          'Nova／Starlit Liner Prisma Lilia');
      expect(moCleanFolderName('药屋少女的呢喃 第三季'), '药屋少女的呢喃 第三季');
      expect(moCleanFolderName('2026年10月TV'), '2026年10月TV');
    });

    test('区分词的来源写连接名，没起名字才写类型', () {
      final saved = MoMediaDisplayName.connectionNameOf;
      addTearDown(() => MoMediaDisplayName.connectionNameOf = saved);
      MoMediaDisplayName.connectionNameOf = (path) => path.contains('nas') ? '客厅 NAS' : null;
      final names = [
        MoMediaDisplayName.of(videoPath: r'D:\anime\Show\[A] Show - 01 [1080p].mkv'),
        MoMediaDisplayName.of(videoPath: 'webdav://nas/x/[A] Show - 01 [1080p].mkv'),
        MoMediaDisplayName.of(videoPath: 'webdav://other/y/[A] Show - 01 [1080p].mkv'),
      ];
      expect(moDisambiguators(names), ['本机', '客厅 NAS', 'WebDAV']);
    });

    test('都一样时最后比文件夹名', () {
      final names = [
        MoMediaDisplayName.of(videoPath: r'D:\a\BD版\[A] Show - 01 [1080p].mkv'),
        MoMediaDisplayName.of(videoPath: r'D:\a\TV版\[A] Show - 01 [1080p].mkv'),
      ];
      // 两个文件夹名都有中文，作品名会取文件夹名，先换成拉丁字母的文件夹。
      final latin = [
        MoMediaDisplayName.of(videoPath: r'D:\a\Show BD\[A] Show - 01 [1080p].mkv'),
        MoMediaDisplayName.of(videoPath: r'D:\a\Show TV\[A] Show - 01 [1080p].mkv'),
      ];
      expect(moDisambiguators(latin), ['Show BD', 'Show TV']);
      expect(names.first.work, 'BD版');
      // 清洗后文件夹名还一样：不加。
      final same = [
        MoMediaDisplayName.of(videoPath: r'D:\a\10月-EVA\01.mkv'),
        MoMediaDisplayName.of(videoPath: r'D:\b\10月-EVA\01.mkv'),
      ];
      expect(moDisambiguators(same), ['', '']);
    });
  });
}
