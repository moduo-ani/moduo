import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 一条用例：只写要核对的字段；没写的字段不核对。写成 `null` 的字段要求是空。
class _Case {
  const _Case(
    this.name, {
    this.groups,
    this.title = _skip,
    this.season = _skip,
    this.episode = _skip,
    this.episodeEnd = _skip,
    this.version = _skip,
    this.kind = _skip,
    this.resolution = _skip,
    this.source = _skip,
    this.videoCodec = _skip,
    this.audio,
    this.bitDepth = _skip,
    this.subtitleTags,
    this.crc = _skip,
    this.year = _skip,
    this.extension = _skip,
    this.label = _skip,
  });

  final String name;
  final List<String>? groups;
  final Object? title;
  final Object? season;
  final Object? episode;
  final Object? episodeEnd;
  final Object? version;
  final Object? kind;
  final Object? resolution;
  final Object? source;
  final Object? videoCodec;
  final List<String>? audio;
  final Object? bitDepth;
  final List<String>? subtitleTags;
  final Object? crc;
  final Object? year;
  final Object? extension;
  final Object? label;
}

const Object _skip = _Skip();

class _Skip {
  const _Skip();
}

const _cases = <_Case>[
  // ---- 真实素材 ----
  _Case(
    '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv',
    groups: ['Hanamoe Sub', 'KiraHouse'],
    title: 'Kusuriya no Hitorigoto',
    season: null,
    episode: 49.0,
    version: null,
    kind: MoReleaseKind.episode,
    resolution: '1080p',
    source: 'WebRip',
    videoCodec: 'HEVC',
    audio: ['AAC'],
    bitDepth: 10,
    subtitleTags: ['ASSx2'],
    crc: null,
    extension: 'mkv',
    label: '第 49 集',
  ),
  _Case(
    '[Hanamoe Sub][Kusuriya no Hitorigoto][53][1080p][JPSC].mp4',
    groups: ['Hanamoe Sub'],
    title: 'Kusuriya no Hitorigoto',
    episode: 53.0,
    kind: MoReleaseKind.episode,
    resolution: '1080p',
    videoCodec: null,
    subtitleTags: ['JPSC'],
    extension: 'mp4',
    label: '第 53 集',
  ),
  _Case(
    '[ACG-Studio] Nova／Starlit Liner Prisma Lilia [01][Ma10p_1080p][x265_flac_aac].mkv',
    groups: ['ACG-Studio'],
    title: 'Nova／Starlit Liner Prisma Lilia',
    episode: 1.0,
    kind: MoReleaseKind.episode,
    resolution: '1080p',
    videoCodec: 'HEVC',
    audio: ['FLAC', 'AAC'],
    bitDepth: 10,
    label: '第 1 集',
  ),
  _Case(
    '[ACG-Studio] Nova／Starlit Liner Prisma Lilia [OVA][Ma10p_1080p][x265_flac].mkv',
    groups: ['ACG-Studio'],
    title: 'Nova／Starlit Liner Prisma Lilia',
    episode: null,
    kind: MoReleaseKind.ova,
    bitDepth: 10,
    audio: ['FLAC'],
    label: 'OVA',
  ),
  _Case(
    '[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封].mkv',
    groups: ['Pre-T', '饭团摸鱼部', 'Z-Raws'],
    title: '超时空辉夜姬 Chou Kaguya-hime!',
    episode: null,
    kind: null,
    resolution: '1080p',
    source: 'WebRip',
    videoCodec: 'HEVC',
    audio: ['EAC3', 'AAC'],
    bitDepth: 10,
    subtitleTags: ['简繁日内封'],
    label: null,
  ),
  _Case(
    '[Studio BlackTea] Chou Kaguya-hime [Movie v3][WebRip] [HEVC-10bit 1080p AAC ASSx2].mkv',
    groups: ['Studio BlackTea'],
    title: 'Chou Kaguya-hime',
    episode: null,
    version: 3,
    kind: MoReleaseKind.movie,
    source: 'WebRip',
    videoCodec: 'HEVC',
    bitDepth: 10,
    label: '剧场版',
  ),
  _Case(
    '[S2YURICON] Cosmic Princess Kaguya [v2][1080p][WebRip][AVC_EAC3][CHS_JP].mkv',
    groups: ['S2YURICON'],
    title: 'Cosmic Princess Kaguya',
    season: null,
    episode: null,
    version: 2,
    kind: null,
    resolution: '1080p',
    source: 'WebRip',
    videoCodec: 'AVC',
    audio: ['EAC3'],
    subtitleTags: ['CHS_JP'],
  ),
  _Case('01.mkv',
      groups: [], title: null, episode: 1.0, kind: MoReleaseKind.episode, label: '第 1 集'),
  _Case('02.mkv', title: null, episode: 2.0),
  // ---- 常见写法 ----
  _Case('Show.S01E02.1080p.WEB-DL.mkv',
      title: 'Show',
      season: 1,
      episode: 2.0,
      resolution: '1080p',
      source: 'Web-DL'),
  _Case('Show - S2 - 03', title: 'Show', season: 2, episode: 3.0, extension: null),
  _Case('作品名 第01话.mkv', title: '作品名', episode: 1.0, label: '第 1 集'),
  _Case('作品名 第12话.mp4', title: '作品名', episode: 12.0),
  _Case('作品名 第十二话.mp4', title: '作品名', episode: 12.0),
  _Case('作品名 EP01.mkv', title: '作品名', episode: 1.0),
  _Case('作品名 Ep.07.mkv', title: '作品名', episode: 7.0),
  _Case('[字幕组] 作品名 [12.5][SP].mkv',
      groups: ['字幕组'],
      title: '作品名',
      episode: 12.5,
      kind: MoReleaseKind.sp,
      label: 'SP 12.5'),
  _Case('Show - 01v2.mkv', title: 'Show', episode: 1.0, version: 2),
  _Case('[Group] Show - 01 [1080p][1A2B3C4D].mkv',
      groups: ['Group'], title: 'Show', episode: 1.0, crc: '1A2B3C4D'),
  _Case('[Group] Show - 05 (BD 1080p x264 FLAC) [ABCDEF12].mkv',
      title: 'Show', episode: 5.0, source: 'BD', videoCodec: 'AVC', crc: 'ABCDEF12'),
  _Case('超时空辉夜姬.mkv', groups: [], title: '超时空辉夜姬', episode: null, kind: null),
  _Case('Your Name (2016).mkv', title: 'Your Name', year: 2016, episode: null),
  _Case('[Group] Movie Title [1080p][x265][AAC2.0][2016][v2][1A2B3C4D].mkv',
      title: 'Movie Title', episode: null, kind: null, year: 2016, version: 2, crc: '1A2B3C4D'),
  // ---- 不能当成集数的数字 ----
  _Case('[Group] Title [10Bit].mkv', title: 'Title', episode: null, bitDepth: 10),
  _Case('[Group] Title [H.264 5.1].mkv', title: 'Title', episode: null, videoCodec: 'AVC'),
  _Case('[Group] Title [Ma10p_1080p].mkv', title: 'Title', episode: null),
  _Case('Title 1080p x265 10bit.mkv', title: 'Title', episode: null),
  // 末尾的年份取进年份字段，不再留在作品名里。
  _Case('Title.2016.1080p.BluRay.x264.mkv', title: 'Title', episode: null, source: 'BD'),
  _Case('Mob Psycho 100.mkv', title: 'Mob Psycho 100', episode: null),
  _Case('Kaiji 2.mkv', title: 'Kaiji 2', episode: null),
  _Case('[Group] Title [AAC2.0].mkv', title: 'Title', episode: null, audio: ['AAC']),
  _Case('[Group] Title [20131109].mkv', title: 'Title', episode: null, crc: null),
  // ---- 范围、小数、版本 ----
  _Case('[Group] Show [01-02][1080p].mkv', title: 'Show', episode: 1.0, episodeEnd: 2.0,
      label: '第 1-2 集'),
  _Case('[Group] Show - 12.5 [1080p].mkv', title: 'Show', episode: 12.5, label: '第 12.5 集'),
  _Case('[Group] Show [01v2][1080p].mkv', title: 'Show', episode: 1.0, version: 2),
  _Case('[Group] Show [24 END][1080p].mkv', title: 'Show', episode: 24.0),
  _Case('[Group] Show [24END].mkv', title: 'Show', episode: 24.0),
  _Case('[Group] Show [第05话].mkv', title: 'Show', episode: 5.0),
  _Case('12.5.mkv', title: null, episode: 12.5),
  _Case('01v2.mkv', title: null, episode: 1.0, version: 2),
  // ---- 季 ----
  _Case('[Group] Kusuriya no Hitorigoto 2nd Season - 05 [1080p].mkv',
      title: 'Kusuriya no Hitorigoto', season: 2, episode: 5.0),
  _Case('[Group] 药屋少女的呢喃 第三季 - 05 [1080p].mkv',
      title: '药屋少女的呢喃', season: 3, episode: 5.0),
  _Case('[Group] Show S2 - 05 [1080p].mkv', title: 'Show', season: 2, episode: 5.0),
  _Case('[Group] Show Season 2 - 05.mkv', title: 'Show', season: 2, episode: 5.0),
  _Case('[Group] 作品名 第2部分 - 03.mkv', title: '作品名', season: 2, episode: 3.0),
  _Case('[Group] Show Second Season - 03.mkv', title: 'Show', season: 2, episode: 3.0),
  // ---- 特典 ----
  _Case('[Lumen-Raws] 纸飞机航线 OVA 2 (BD 1080p).mkv',
      groups: ['Lumen-Raws'],
      title: '纸飞机航线',
      kind: MoReleaseKind.ova,
      episode: 2.0,
      source: 'BD',
      label: 'OVA 2'),
  _Case('NCOP_v2.mkv', title: null, kind: MoReleaseKind.ncop, version: 2, label: 'NCOP'),
  _Case('[ACG-Studio] Show [NCOP][Ma10p_1080p][x265_flac].mkv',
      title: 'Show', kind: MoReleaseKind.ncop, label: 'NCOP'),
  _Case('[ACG-Studio] Show [NCED2][Ma10p_1080p][x265_flac].mkv',
      title: 'Show', kind: MoReleaseKind.nced, episode: 2.0, label: 'NCED 2'),
  _Case('[ACG-Studio] Show [PV01][Ma10p_1080p].mkv',
      title: 'Show', kind: MoReleaseKind.pv, episode: 1.0, label: 'PV 1'),
  _Case('[ACG-Studio] Show [CM02][Ma10p_1080p].mkv',
      title: 'Show', kind: MoReleaseKind.cm, episode: 2.0),
  _Case('[ACG-Studio] Show [Menu01][Ma10p_1080p].mkv',
      title: 'Show', kind: MoReleaseKind.menu, episode: 1.0),
  _Case('[Group] Show [SP01][1080p].mkv', title: 'Show', kind: MoReleaseKind.sp, episode: 1.0),
  _Case('[Group] Show [OAD][1080p].mkv', title: 'Show', kind: MoReleaseKind.oad),
  _Case('[Group] Show OVA - 02 [1080p].mkv', title: 'Show', kind: MoReleaseKind.ova, episode: 2.0),
  _Case('[Group] 剧场版 紫罗兰永恒花园 [1080p].mkv',
      title: '紫罗兰永恒花园', kind: MoReleaseKind.movie, label: '剧场版'),
  _Case('[Group] Show [Preview01].mkv', title: 'Show', kind: MoReleaseKind.preview, episode: 1.0),
  // ---- 其他字幕组习惯 ----
  _Case('[ANi] Kusuriya no Hitorigoto - 49 [1080P][Baha][WEB-DL][AAC AVC][CHT].mp4',
      groups: ['ANi'],
      title: 'Kusuriya no Hitorigoto',
      episode: 49.0,
      source: 'Web-DL',
      videoCodec: 'AVC',
      subtitleTags: ['CHT']),
  _Case('【喵萌奶茶屋】★10月新番★[药屋少女的呢喃／Kusuriya no Hitorigoto][49][1080p][简日双语][招募翻译].mp4',
      groups: ['喵萌奶茶屋'],
      title: '药屋少女的呢喃／Kusuriya no Hitorigoto',
      episode: 49.0,
      resolution: '1080p'),
  _Case('[KiraHouse] Show - 03 [WebRip 1080p HEVC-10bit AAC SRTx2].mkv',
      title: 'Show', episode: 3.0, subtitleTags: ['SRTx2']),
  _Case('[Sakurato] Show [03][AVC-8bit 1080p AAC][CHS].mp4',
      title: 'Show', episode: 3.0, bitDepth: 8, videoCodec: 'AVC'),
  _Case('[Group] Show - 1080 [1080p].mkv', title: 'Show', episode: null),
  _Case('[DBD-Raws][Show][01][1080P][BDRip][HEVC-10bit][FLAC].mkv',
      groups: ['DBD-Raws'], title: 'Show', episode: 1.0, source: 'BD'),
  // 分类写在作品名前面的。
  _Case('[GM-Team][国漫][星屑邮局 第2季][Stardust Post Office 2nd Season][2026][05][HEVC][GB][4K].mp4',
      groups: ['GM-Team'], title: '星屑邮局 第2季', episode: 5.0, resolution: '2160p', videoCodec: 'HEVC'),
  _Case('[晨星字幕组][國漫][星屑郵局][12 END][1080p].mp4', groups: ['晨星字幕组'], title: '星屑郵局', episode: 12.0),
  _Case('[晨星字幕组][国漫之光][03][1080p].mp4', title: '国漫之光', episode: 3.0),
  _Case('[晨星字幕组] 国漫 - 03 [1080p].mp4', title: '国漫', episode: 3.0),
  _Case('[Group] Show - 01 [1920x1080].mkv', title: 'Show', episode: 1.0, resolution: '1080p'),
  _Case('[Group] Show - 01 [4K].mkv', title: 'Show', episode: 1.0, resolution: '2160p'),
  _Case('[Group] Show [S01E05][1080p].mkv', title: 'Show', season: 1, episode: 5.0),
  _Case('[Group] Show S01E05-E06.mkv', title: 'Show', season: 1, episode: 5.0, episodeEnd: 6.0),
  _Case('Show #03.mkv', title: 'Show', episode: 3.0),
  _Case('作品名 03.mkv', title: '作品名', episode: 3.0),
  _Case('作品名 12.mkv', title: '作品名', episode: 12.0),
  _Case('[Group] Spy x Family - 01 [1080p].mkv', title: 'Spy x Family', episode: 1.0,
      kind: MoReleaseKind.episode),
  _Case('[Group] 86 - Eighty Six - 05 [1080p].mkv', title: '86 - Eighty Six', episode: 5.0),
  _Case('[Group] Re Zero kara Hajimeru Isekai Seikatsu - 01 [1080p].mkv',
      title: 'Re Zero kara Hajimeru Isekai Seikatsu', episode: 1.0),
  _Case('[Group] Show - 05 [1080p] [DUAL-AUDIO].mkv', title: 'Show', episode: 5.0),
  _Case('Show.S03E10.Episode.Title.720p.WEBRip.x265.mkv',
      title: 'Show', season: 3, episode: 10.0, resolution: '720p', source: 'WebRip'),
  // ---- 字幕文件 ----
  _Case('超时空辉夜姬.Pre-T&饭团摸鱼部.简体中文&日文.zh-Hans.ass',
      episode: null, extension: 'ass'),
  _Case('[Group] Show - 05 [1080p].chs.ass', title: 'Show', episode: 5.0, extension: 'ass'),
  _Case('[Group] Show - 05 [1080p].sc.ass', title: 'Show', episode: 5.0),
  _Case('[Group] Show [05].zh-Hant.srt', title: 'Show', episode: 5.0, extension: 'srt'),
  _Case('Show 05.简体中文.ass', title: 'Show', episode: 5.0),
  // ---- 地址 ----
  _Case('webdav://conn/BD/%5BACG-Studio%5D%20Show%20%5B03%5D%5BMa10p_1080p%5D.mkv',
      title: 'Show', episode: 3.0),
  _Case(r'D:\Anime\1995年TV\10月-新世纪星舰战士\01.mkv', title: null, episode: 1.0),
];

void main() {
  group('MoReleaseName.parse 表驱动', () {
    for (final c in _cases) {
      test(c.name, () {
        final r = MoReleaseName.parse(c.name);
        final reason = r.toString();
        if (c.groups != null) expect(r.groups, c.groups, reason: reason);
        void check(Object? expected, Object? actual, String field) {
          if (identical(expected, _skip)) return;
          expect(actual, expected, reason: '$field · $reason');
        }

        check(c.title, r.title, 'title');
        check(c.season, r.season, 'season');
        check(c.episode, r.episode, 'episode');
        check(c.episodeEnd, r.episodeEnd, 'episodeEnd');
        check(c.version, r.version, 'version');
        check(c.kind, r.kind, 'kind');
        check(c.resolution, r.resolution, 'resolution');
        check(c.source, r.releaseSource, 'source');
        check(c.videoCodec, r.videoCodec, 'videoCodec');
        if (c.audio != null) expect(r.audioCodecs, c.audio, reason: reason);
        check(c.bitDepth, r.bitDepth, 'bitDepth');
        if (c.subtitleTags != null) {
          for (final tag in c.subtitleTags!) {
            expect(r.subtitleTags, contains(tag), reason: reason);
          }
        }
        check(c.crc, r.crc, 'crc');
        check(c.year, r.year, 'year');
        check(c.extension, r.extension, 'extension');
        check(c.label, r.episodeLabel, 'label');
      });
    }
  });

  test('集数写法', () {
    expect(moFormatEpisodeNumber(49), '49');
    expect(moFormatEpisodeNumber(12.5), '12.5');
    expect(moFormatEpisodeNumber(1.25), '1.25');
  });

  test('字幕组和规格', () {
    final r = MoReleaseName.parse(
        '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p HEVC-10bit AAC ASSx2].mkv');
    expect(r.groupAndSpec, 'Hanamoe Sub&KiraHouse · 1080p HEVC');
  });

  test('文件夹名按文件名同样的办法解析', () {
    final r = MoReleaseName.parseFolderName(
        '[ACG-Studio] Nova／Starlit Liner Prisma Lilia [Ma10p_1080p]');
    expect(r.title, 'Nova／Starlit Liner Prisma Lilia');
    expect(r.groups, ['ACG-Studio']);
    expect(r.extension, isNull);
  });

  test('同一个文件名只解析一次，路径不同、名字相同也算（首页重算要解析几百个文件名）', () {
    final a = MoReleaseName.parse(r'D:\anime\[Group] Show - 05 [1080p].mkv');
    final b = MoReleaseName.parse('/other/[Group] Show - 05 [1080p].mkv');
    expect(identical(a, b), isTrue);
    expect(a.episode, 5);
    expect(a.title, 'Show');
  });
}
