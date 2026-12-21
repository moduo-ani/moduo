// 文件名解析器：从一个视频（或字幕）的文件名里读出能读出来的字段。
//
// 纯 Dart，不联网、不依赖界面（番剧识别也用它）。
//
// 原则：每个字段取不到就是空，不猜。尤其是集数——拿不准时宁可不写，也不要
// 把 `10Bit`、`1080p`、`x265`、年份、CRC 里的数字当成集数。

import 'package:nipaplay/moduo/player/mo_media_title.dart';

/// 视频的类型。正片以外的都是「特典」一类，排在正片后面。
enum MoReleaseKind {
  episode('正片'),
  movie('剧场版'),
  ova('OVA'),
  oad('OAD'),
  sp('SP'),
  ncop('NCOP'),
  nced('NCED'),
  op('OP'),
  ed('ED'),
  pv('PV'),
  cm('CM'),
  menu('Menu'),
  preview('预告'),
  extra('特典');

  const MoReleaseKind(this.label);

  /// 界面上的写法（特典照标记写）。
  final String label;

  bool get isMain => this == MoReleaseKind.episode;
}

/// 一个文件名解析出来的全部字段。
class MoReleaseName {
  const MoReleaseName({
    required this.fileName,
    this.groups = const <String>[],
    this.title,
    this.season,
    this.seasonLabel,
    this.episode,
    this.episodeEnd,
    this.version,
    this.kind,
    this.resolution,
    this.releaseSource,
    this.videoCodec,
    this.audioCodecs = const <String>[],
    this.bitDepth,
    this.subtitleTags = const <String>[],
    this.crc,
    this.year,
    this.extension,
    this.container,
    this.batchMarked = false,
  });

  /// 解析的那个文件名（带扩展名，已解开百分号编码）。
  final String fileName;

  /// 字幕组 / 发布组，`&` 连起来的拆开。
  final List<String> groups;

  /// 作品名：去掉字幕组、集数、季、规格这些标记以后剩下的原样文字。
  final String? title;

  /// 季：`S2`、`2nd Season`、`第二季`、`第2部分`。
  final int? season;

  /// 季在文件名里的原样写法（「第三季」「S2」），显示作品名时接在后面。
  final String? seasonLabel;

  /// 集数：整数或 `12.5` 这样的小数。特典（`OVA 2`、`NCOP2`）的编号也放这里。
  final double? episode;

  /// `01-02` 这种范围的后一个数。
  final double? episodeEnd;

  /// `01v2`、`[v2]`、`Movie v3` 的版本号。
  final int? version;

  /// 类型。有集数而没有类型标记时是正片；什么都没有时是空。
  final MoReleaseKind? kind;

  /// 分辨率，统一写成 `1080p` 这样。
  final String? resolution;

  /// 来源：BD / WebRip / Web-DL / Web / DVD / TV。
  final String? releaseSource;

  /// 视频编码：HEVC / AVC / AV1 / VP9 …
  final String? videoCodec;

  /// 音频编码：AAC / FLAC / EAC3 / AC3 / DTS / TrueHD / Opus …
  final List<String> audioCodecs;

  /// 位深（8 / 10 / 12）。
  final int? bitDepth;

  /// 字幕语言和格式标记（原样）：`CHS`、`JPSC`、`简繁日内封`、`ASSx2` …
  final List<String> subtitleTags;

  /// 文件名里的 CRC32（8 位十六进制，大写）。
  final String? crc;

  /// 括号里的年份。
  final int? year;

  /// 扩展名（小写，不带点）。认不出的扩展名不算。
  final String? extension;

  /// 括号里写的容器（`MKV`、`MP4`）。
  final String? container;

  /// 标题里写了合集、全集、批量、Batch 一类的词（作者旧项目的经验）。
  final bool batchMarked;

  /// 是不是合集：写了合集一类的词，或者集数是一个范围（`01~11`、`[01-13Fin]`）。
  bool get isBatch => batchMarked || episodeEnd != null;

  /// 作品名加季的原样写法（「药屋少女的呢喃 第三季」）。
  String? get titleWithSeason {
    final t = title;
    if (t == null) return null;
    final label = seasonLabel;
    return label == null ? t : '$t $label';
  }

  /// 是正片（有集数且没有特典标记）。
  bool get isMainEpisode => kind == MoReleaseKind.episode;

  /// 「第 49 集」「第 12.5 集」「OVA 2」「NCOP」「剧场版」；解析不出就是 null。
  String? get episodeLabel {
    final k = kind;
    if (k == null) return null;
    final number = episode;
    if (k == MoReleaseKind.episode) {
      if (number == null) return null;
      final end = episodeEnd;
      final range = end == null
          ? moFormatEpisodeNumber(number)
          : '${moFormatEpisodeNumber(number)}-${moFormatEpisodeNumber(end)}';
      return '第 $range 集';
    }
    return number == null ? k.label : '${k.label} ${moFormatEpisodeNumber(number)}';
  }

  /// 「Hanamoe Sub&KiraHouse · 1080p HEVC」：字幕组和规格。
  String get groupAndSpec {
    final parts = <String>[
      if (groups.isNotEmpty) groups.join('&'),
      if (specLabel.isNotEmpty) specLabel,
    ];
    return parts.join(' · ');
  }

  /// 「1080p HEVC」：分辨率和视频编码。
  String get specLabel => <String>[
        if (resolution != null) resolution!,
        if (videoCodec != null) videoCodec!,
      ].join(' ');

  @override
  String toString() => 'MoReleaseName(${<String>[
        'groups=$groups',
        'title=$title',
        if (season != null) 'season=$season($seasonLabel)',
        if (episode != null) 'episode=$episode',
        if (episodeEnd != null) 'episodeEnd=$episodeEnd',
        if (version != null) 'v$version',
        if (kind != null) 'kind=${kind!.name}',
        if (resolution != null) resolution!,
        if (releaseSource != null) releaseSource!,
        if (videoCodec != null) videoCodec!,
        if (audioCodecs.isNotEmpty) 'audio=$audioCodecs',
        if (bitDepth != null) '${bitDepth}bit',
        if (subtitleTags.isNotEmpty) 'subs=$subtitleTags',
        if (crc != null) 'crc=$crc',
        if (year != null) 'year=$year',
        if (extension != null) 'ext=$extension',
        if (container != null) 'container=$container',
      ].join(', ')})';

  // ==================================================================
  // 解析
  // ==================================================================

  /// 解析一个路径、地址或文件名的最后一段。结果只看文件名，记住最近用过的 [_cacheSize] 个（首页每次重算要解析
  /// 几百个文件名，一个 0.1 毫秒上下，占了重算的一大半）。返回的对象不要改（大家共用同一个）。
  static MoReleaseName parse(String pathOrName) {
    final fileName = moMediaFileName(pathOrName);
    final hit = _cache.remove(fileName);
    if (hit != null) {
      _cache[fileName] = hit;
      return hit;
    }
    final parsed = _parse(fileName);
    _cache[fileName] = parsed;
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return parsed;
  }

  static const int _cacheSize = 8192;
  static final Map<String, MoReleaseName> _cache = <String, MoReleaseName>{};

  /// 先理一理再解析，补两种写法：夹在作品名中间的「【】」去掉括号留下字（「用【循环利息】强制收回」）；几个译名用竖线
  /// 隔开、每个后面都带集数的，把集数都去掉（「罗梅莉亚战记 12|ロメリア戦记 12❘…」，原来只去得掉最后一个）。
  static MoReleaseName _parse(String fileName, {bool isFolder = false}) {
    final name = fileName.replaceAllMapped(_innerBracket, (m) => _innerTag.hasMatch(m[1]!) ? m[0]! : m[1]!);
    final r = _Parser(name, original: fileName, isFolder: isFolder).run();
    final e = r.episode;
    if (e == null || e != e.roundToDouble() || r.isBatch || !(r.title ?? '').contains(_aliasBar)) return r;
    final cut = name.replaceAll(RegExp('(?<=\\S)\\s+0*${e.toInt()}(?=\\s*[|｜❘¦])'), '');
    if (cut == name) return r;
    final again = _Parser(cut, original: fileName, isFolder: isFolder).run();
    return again.episode == e ? again : r;
  }

  /// 解析一个文件夹名（发布组的文件夹和文件名几乎一样，按同样的办法解析，
  /// 只是不去扩展名）。
  static MoReleaseName parseFolderName(String folderName) =>
      _parse(folderName, isFolder: true);
}

/// 集数的写法：整数不带小数点，不补零（`49`、`12.5`）。
String moFormatEpisodeNumber(double number) {
  if (number == number.roundToDouble()) return number.round().toString();
  var text = number.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

// ======================================================================
// 扩展名
// ======================================================================

const Set<String> moVideoExtensions = <String>{
  'mp4', 'mkv', 'avi', 'mov', 'flv', 'wmv', 'webm', 'm4v', 'ts', 'm2ts', //
  'mts', 'mpg', 'mpeg', 'rmvb', 'rm', '3gp', 'ogv', 'iso', 'vob', 'f4v',
};

const Set<String> moSubtitleExtensions = <String>{
  'ass', 'ssa', 'srt', 'sub', 'sup', 'idx', 'vtt', 'smi', 'lrc',
};

const Set<String> _audioExtensions = <String>{
  'mka', 'flac', 'aac', 'mp3', 'ac3', 'eac3', 'dts', 'opus', 'm4a', 'wav',
};

// ======================================================================
// 正则（大小写不敏感；「边界」用前后不是字母数字来判断，`_`、`-` 都算分隔）
// ======================================================================

const String _b0 = r'(?<![A-Za-z0-9])';
const String _b1 = r'(?![A-Za-z0-9])';

RegExp _ci(String pattern) => RegExp(pattern, caseSensitive: false);

const String _cjkChars = r'\u3040-\u30ff\u3400-\u9fff';

/// 夹在作品名中间的「【】」：前后都紧挨着汉字或假名，里面也是字。
final RegExp _innerBracket = RegExp('(?<=[$_cjkChars])【([$_cjkChars]{1,20})】(?=[$_cjkChars])');

/// 里面是这些的是标记，不是作品名的一部分。
final RegExp _innerTag = RegExp(
    r'[简簡繁][体體中日]?|字幕|双语|雙語|内嵌|內嵌|内封|內封|外挂|外掛|合集|全集|全.+[话話集]|第.+[话話集季期部]|新番|月番|招募|招新|检索|檢索|[无無]修|国漫|國漫|完结|完結|先行|特典|剧场版|劇場版');

/// 几个译名之间的竖线。
final RegExp _aliasBar = RegExp(r'[|｜❘¦]');

final RegExp _crcPattern = RegExp(r'^[0-9A-Fa-f]{8}$');
final RegExp _yearOnly = RegExp(r'^(19[3-9]\d|20[0-4]\d)$');
final RegExp _dateLike = RegExp(
    r'^(19|20)\d{2}[-./年]?\d{1,2}[-./月]?(\d{1,2}日?)?$|^(19|20)\d{2}\s*年(\s*\d{1,2}\s*月)?(新番)?$');

/// 规格类标记：(正则, 种类, 规范写法)。种类决定写进哪个字段。
enum _SpecField {
  batch,
  resolution,
  bitDepth,
  videoCodec,
  audio,
  source,
  container,
  subtitle,
  noise,
}

class _Spec {
  const _Spec(this.pattern, this.field, [this.value]);
  final RegExp pattern;
  final _SpecField field;

  /// 规范写法；null 时用匹配到的原文（或由字段自己决定）。
  final String? value;
}

/// 括号里外都认的规格标记。顺序有关系：长的写法放前面。
final List<_Spec> _specs = <_Spec>[
  // 分辨率
  _Spec(_ci('$_b0(\\d{3,4})\\s?[x×*]\\s?(\\d{3,4})$_b1'), _SpecField.resolution),
  _Spec(_ci('$_b0(2160|1440|1080|900|810|720|576|540|480|360|240)[pi]$_b1'),
      _SpecField.resolution),
  _Spec(_ci('${_b0}4K(?:2160p)?$_b1'), _SpecField.resolution, '2160p'),
  // 位深
  _Spec(_ci('${_b0}yuv4[24][024]p(10|12)$_b1'), _SpecField.bitDepth),
  _Spec(_ci('${_b0}Ma444-?(10|12)p$_b1'), _SpecField.bitDepth),
  _Spec(_ci('$_b0(?:Ma|Hi)(10|12)p?$_b1'), _SpecField.bitDepth),
  _Spec(_ci('${_b0}Main\\s?(10|12)$_b1'), _SpecField.bitDepth),
  _Spec(_ci('$_b0(8|10|12)[\\s-]?bits?$_b1'), _SpecField.bitDepth),
  _Spec(_ci('${_b0}Hi444(?:PP)?$_b1'), _SpecField.noise),
  // 视频编码
  _Spec(_ci('$_b0(?:x\\.?265|h\\.?265|HEVC)$_b1'), _SpecField.videoCodec, 'HEVC'),
  _Spec(_ci('$_b0(?:x\\.?264|h\\.?264|AVC)$_b1'), _SpecField.videoCodec, 'AVC'),
  _Spec(_ci('${_b0}AV1$_b1'), _SpecField.videoCodec, 'AV1'),
  _Spec(_ci('${_b0}VP9$_b1'), _SpecField.videoCodec, 'VP9'),
  _Spec(_ci('$_b0(?:XviD|DivX)$_b1'), _SpecField.videoCodec),
  _Spec(_ci('${_b0}MPEG-?2$_b1'), _SpecField.videoCodec, 'MPEG-2'),
  // 音频
  _Spec(_ci('$_b0(?:E-?AC-?3|DDP|DD\\+)(?:\\s?[257]\\.[01])?(?:x\\d)?$_b1'),
      _SpecField.audio, 'EAC3'),
  _Spec(_ci('$_b0(?:AC-?3|DD)(?:\\s?[257]\\.[01])?(?:x\\d)?$_b1'),
      _SpecField.audio, 'AC3'),
  _Spec(_ci('${_b0}AAC(?:\\s?[257]\\.[01])?(?:x\\d)?$_b1'), _SpecField.audio, 'AAC'),
  _Spec(_ci('${_b0}FLAC(?:\\s?[257]\\.[01])?(?:x\\d)?$_b1'), _SpecField.audio, 'FLAC'),
  _Spec(_ci('${_b0}TrueHD(?:\\s?[257]\\.[01])?(?:\\s?Atmos)?$_b1'), _SpecField.audio,
      'TrueHD'),
  _Spec(_ci('${_b0}DTS(?:-?HD)?(?:[\\s-]?MA)?(?:\\s?[257]\\.[01])?(?:x\\d)?$_b1'),
      _SpecField.audio, 'DTS'),
  _Spec(_ci('${_b0}Opus(?:x\\d)?$_b1'), _SpecField.audio, 'Opus'),
  _Spec(_ci('${_b0}MP3$_b1'), _SpecField.audio, 'MP3'),
  _Spec(_ci('${_b0}L?PCM$_b1'), _SpecField.audio, 'PCM'),
  _Spec(_ci('${_b0}Atmos$_b1'), _SpecField.noise),
  _Spec(_ci('$_b0[257]\\.[01](?:ch)?$_b1'), _SpecField.noise),
  _Spec(_ci('$_b0\\d(?:Audios?|Audio Tracks?)$_b1'), _SpecField.noise),
  _Spec(_ci('${_b0}Dual[\\s-]?Audio$_b1'), _SpecField.noise),
  // 来源
  _Spec(_ci('$_b0(?:BD(?:Rip|MV|Remux|ISO|BOX)?|Blu-?Ray(?:Rip)?)$_b1'),
      _SpecField.source, 'BD'),
  _Spec(_ci('${_b0}WEB-?Rip$_b1'), _SpecField.source, 'WebRip'),
  _Spec(_ci('${_b0}WEB-?DL$_b1'), _SpecField.source, 'Web-DL'),
  _Spec(_ci('${_b0}DVD(?:Rip|ISO|9|5)?$_b1'), _SpecField.source, 'DVD'),
  _Spec(_ci('$_b0(?:HDTV(?:Rip)?|TV-?Rip)$_b1'), _SpecField.source, 'TV'),
  // 字幕标记
  _Spec(
      _ci('$_b0(?:CHS|CHT|SC|TC|GB)[_&\\-+](?:JPN?|JA)$_b1|$_b0(?:JPN?)[_&\\-+](?:CHS|CHT|SC|TC)$_b1'),
      _SpecField.subtitle),
  _Spec(_ci('$_b0(?:JPSC|JPTC|SCJP|TCJP|CHSJPN?|CHTJPN?)$_b1'), _SpecField.subtitle),
  _Spec(_ci('$_b0(?:CHS|CHT|BIG5|GB)$_b1'), _SpecField.subtitle),
  _Spec(_ci('${_b0}ASS(?:x\\d)?$_b1|${_b0}SRT(?:x\\d)?$_b1|${_b0}PGS(?:x\\d)?$_b1'),
      _SpecField.subtitle),
  _Spec(_ci('${_b0}Multi-?Subs?$_b1'), _SpecField.subtitle),
  // 前后挨着别的汉字时不认：「S级开外挂魔术师」里的「外挂」是作品名（旧项目的经验）。
  _Spec(
      RegExp(
          r'(?<![\u4e00-\u9fff])(?:(?:内封|内嵌|外挂|內封|內嵌)(?:中字|中文字幕|中文|字幕|双语|雙語)+|(?:中字|中文字幕)(?:内封|内嵌|外挂|內封|內嵌)|(?:简繁日|简繁|简日|繁日|简体|繁体|繁體|简中|繁中|中日|中文|日文|简|繁)(?:双语|雙語|中文)?(?:内封|内嵌|外挂|內封|內嵌|字幕|版)+|简繁日|简日双语|繁日双语|中日双语|简繁双语|简体中文|繁體中文|繁体中文|简中|繁中|简日|繁日|简繁|中文字幕|中字|内封字幕|内封|内嵌|外挂字幕|外挂|双语字幕|双语|雙語)(?![\u4e00-\u9fff])'),
      _SpecField.subtitle),
  // 杂项（括号里外都当噪声）
  _Spec(_ci('$_b0(?:HDR(?:10\\+?)?|SDR|DoVi|HLG)$_b1'), _SpecField.noise),
  _Spec(_ci('$_b0\\d{2,3}fps$_b1'), _SpecField.noise),
  // 软件版本号（`v1.0`）不是修正版号。
  _Spec(_ci('${_b0}v\\d{1,2}\\.\\d{1,2}$_b1'), _SpecField.noise),
  _Spec(_ci('$_b0(?:VFR|CFR|REPACK|PROPER|Remux|Uncensored|Uncen|Hardsub|Softsub)$_b1'),
      _SpecField.noise),
  _Spec(RegExp(r'合集|合輯|全集|全話|全话|批量'), _SpecField.batch),
  _Spec(RegExp(r'无修正?|无删减|修正版|先行版|\d{1,2}月新番|[春夏秋冬]季?新番|新番|招募[^\s\]]*|字幕组招募'),
      _SpecField.noise),
];

/// 只在括号里才认的标记（括号外这些字母可能是作品名的一部分）。
final List<_Spec> _bracketOnlySpecs = <_Spec>[
  _Spec(_ci('${_b0}TV$_b1'), _SpecField.source, 'TV'),
  _Spec(_ci('${_b0}WEB$_b1'), _SpecField.source, 'Web'),
  _Spec(_ci('$_b0(?:SC|TC|JPN?|JA|ENG?|CHI|ZHO?|Chinese|English|Japanese)$_b1'),
      _SpecField.subtitle),
  _Spec(_ci('$_b0(MKV|MP4|AVI|TS|M2TS|WMV|FLV)$_b1'), _SpecField.container),
  _Spec(
      _ci('$_b0(?:Baha|Bilibili|B-Global|CR|Crunchyroll|ABEMA|Netflix|NF|AMZN|ADN|HIDIVE|Disney\\+?|IQIYI|Viu|AT-X|BS11|KKTV|Tencent|YouKu|Hulu|U-NEXT|DMM|Lemino|FOD|Prime)$_b1'),
      _SpecField.noise),
  _Spec(_ci('$_b0(?:END|FIN|Final)$_b1|完结?'), _SpecField.noise),
  _Spec(_ci('$_b0(?:rev\\d?|v\\d{1,2})$_b1'), _SpecField.noise),
  _Spec(_ci('$_b0(?:Batch|Complete)$_b1'), _SpecField.batch),
  _Spec(_ci('$_b0(?:Raws?|Dub|Sub|Subbed|Dubbed|Fixed)$_b1'),
      _SpecField.noise),
  // 分类：`[GM-Team][国漫][作品名]`。整个括号就是它才算，作品名里有这两个字的不动。
  _Spec(RegExp(r'^\s*(?:国漫|國漫|国创|國創|日漫|美漫|国产(?:动画|动漫)|國產(?:動畫|動漫)|动画|動畫|动漫|動漫)\s*$'), _SpecField.noise),
];

/// 类型标记：(正则, 类型)。数字和版本号在 [_kindTail] 里统一处理。
final List<(RegExp, MoReleaseKind)> _kindWords = <(RegExp, MoReleaseKind)>[
  (_ci(r'NC[\s_-]?OP|Creditless[\s_-]?OP|ノンクレジットOP|无字幕OP'), MoReleaseKind.ncop),
  (_ci(r'NC[\s_-]?ED|Creditless[\s_-]?ED|ノンクレジットED|无字幕ED'), MoReleaseKind.nced),
  (_ci(r'OVA'), MoReleaseKind.ova),
  (_ci(r'OAD'), MoReleaseKind.oad),
  (_ci(r'SPs|SP|Specials?'), MoReleaseKind.sp),
  (RegExp(r'特别篇|特別篇|特别版|番外篇?|总集篇|総集編|总集编|特[別别]编集版?|特[別别]編集版?'), MoReleaseKind.sp),
  (_ci(r'The[\s_-]Movie|Movie|Gekijouban|Gekijoban'), MoReleaseKind.movie),
  (RegExp(r'剧场版|劇場版|映画'), MoReleaseKind.movie),
  (_ci(r'Menu'), MoReleaseKind.menu),
  (_ci(r'PV|Teaser|Trailer|SPOT'), MoReleaseKind.pv),
  (_ci(r'CM'), MoReleaseKind.cm),
  (_ci(r'Preview|Yokoku|予告|预告'), MoReleaseKind.preview),
  (_ci(r'OP'), MoReleaseKind.op),
  (_ci(r'ED'), MoReleaseKind.ed),
  (RegExp(r'映像特典|特典'), MoReleaseKind.extra),
  (_ci(r'Extras?|Bonus|Making|Interview|IV'), MoReleaseKind.extra),
];

/// 类型标记后面可以跟的编号和版本号：`OVA 2`、`NCOP2`、`NCOP_v2`、`Movie v3`。
const String _kindTail =
    r'(?:[\s_-]*(\d{1,3}(?:\.\d{1,2})?))?(?:[\s_-]*v(\d{1,2}))?';

/// 中文数字（一到九百九十九）。
int? _chineseNumber(String text) {
  const digits = <String, int>{
    '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, //
    '五': 5, '六': 6, '七': 7, '八': 8, '九': 9,
  };
  final arabic = int.tryParse(text);
  if (arabic != null) return arabic;
  if (text.isEmpty) return null;
  var total = 0;
  var current = 0;
  for (final ch in text.split('')) {
    if (digits.containsKey(ch)) {
      current = digits[ch]!;
    } else if (ch == '十') {
      total += (current == 0 ? 1 : current) * 10;
      current = 0;
    } else if (ch == '百') {
      total += (current == 0 ? 1 : current) * 100;
      current = 0;
    } else {
      return null;
    }
  }
  return total + current;
}

const String _cnNum = r'[0-9一二三四五六七八九十百零〇两]+';

final List<(RegExp, int Function(Match))> _seasonPatterns =
    <(RegExp, int Function(Match))>[
  (_ci('${_b0}S(?:eason)?[\\s._-]?(\\d{1,2})$_b1'), (m) => int.parse(m[1]!)),
  (
    _ci('$_b0(\\d{1,2})(?:st|nd|rd|th)[\\s._-]?Season$_b1'),
    (m) => int.parse(m[1]!)
  ),
  (
    _ci('$_b0(First|Second|Third|Fourth|Fifth|Sixth)[\\s._-]Season$_b1'),
    (m) => const <String, int>{
          'first': 1,
          'second': 2,
          'third': 3,
          'fourth': 4,
          'fifth': 5,
          'sixth': 6,
        }[m[1]!.toLowerCase()]!
  ),
  (RegExp('第\\s*($_cnNum)\\s*[季期]'), (m) => _chineseNumber(m[1]!) ?? -1),
  (RegExp('第\\s*($_cnNum)\\s*部分'), (m) => _chineseNumber(m[1]!) ?? -1),
];

/// 集数：(正则, 从匹配里取 集数 / 范围尾 / 版本 / 季)。
class _EpisodeHit {
  const _EpisodeHit({
    required this.episode,
    this.end,
    this.version,
    this.season,
  });
  final double episode;
  final double? end;
  final int? version;
  final int? season;
}

double? _num(String? text) => text == null ? null : double.tryParse(text);
int? _int(String? text) => text == null ? null : int.tryParse(text);

/// 集数的正文写法（不在括号里时），按优先级。
final List<(RegExp, _EpisodeHit? Function(Match))> _episodePatterns =
    <(RegExp, _EpisodeHit? Function(Match))>[
  // S01E02、S01E02-E03、S01E02v2
  (
    _ci('${_b0}S(\\d{1,2})[\\s._-]?E(\\d{1,4}(?:\\.\\d)?)(?:\\s*[-~]\\s*E?(\\d{1,4}))?(?:v(\\d{1,2}))?$_b1'),
    (m) => _EpisodeHit(
          season: int.parse(m[1]!),
          episode: double.parse(m[2]!),
          end: _num(m[3]),
          version: _int(m[4]),
        ),
  ),
  // 第01话、第12.5集、第1-2话、第十二话
  (
    RegExp(
        '第\\s*($_cnNum(?:\\.\\d)?)\\s*(?:[-~～]\\s*($_cnNum))?\\s*[话話集回]\\s*(?:v(\\d{1,2}))?'),
    (m) {
      final first = double.tryParse(m[1]!) ?? _chineseNumber(m[1]!)?.toDouble();
      if (first == null) return null;
      final end = m[2] == null
          ? null
          : (double.tryParse(m[2]!) ?? _chineseNumber(m[2]!)?.toDouble());
      return _EpisodeHit(episode: first, end: end, version: _int(m[3]));
    },
  ),
  // EP01、Ep.01、E01、#01
  (
    _ci('$_b0(?:EP?\\.?|#)\\s?(\\d{1,4}(?:\\.\\d)?)(?:\\s*[-~]\\s*(\\d{1,4}))?(?:v(\\d{1,2}))?$_b1'),
    (m) => _EpisodeHit(
          episode: double.parse(m[1]!),
          end: _num(m[2]),
          version: _int(m[3]),
        ),
  ),
  // 「Show 01~11」：波浪号范围
  (
    RegExp(r'(?:^|\s)(\d{1,4})\s*[~～]\s*(\d{1,4})(?=\s|$)'),
    (m) => _EpisodeHit(episode: double.parse(m[1]!), end: double.parse(m[2]!)),
  ),
  // 「 - 01」「 - 01v2」「 - 01-02」「 - 12.5」「 - 01 END」
  (
    _ci('(?:^|\\s)[-–—~]\\s*(\\d{1,4}(?:\\.\\d{1,2})?)(?:\\s*[-~]\\s*(\\d{1,4}))?(?:\\s*v(\\d{1,2}))?(?:\\s*(?:END|FIN|完))?(?=\\s|\$)'),
    (m) => _EpisodeHit(
          episode: double.parse(m[1]!),
          end: _num(m[2]),
          version: _int(m[3]),
        ),
  ),
];

/// 整段只是集数时的写法：`53`、`12.5`、`01v2`、`01-02`、`01END`、`第01话`、`EP01`。
final RegExp _episodeOnly = _ci(
    '^(?:第\\s*)?(?:EP?\\.?\\s?|#)?(\\d{1,4}(?:\\.\\d{1,2})?)(?:\\s*[-~～]\\s*(\\d{1,4}(?:\\.\\d)?))?\\s*(?:[话話集回])?\\s*(?:v(\\d{1,2}))?\\s*(?:END|FIN|完)?\$');

/// 这些数字单独出现时是分辨率，不是集数。
const Set<int> _resolutionNumbers = <int>{480, 540, 576, 720, 1080, 1440, 2160};

bool _plausibleEpisode(double value, String raw) {
  final intValue = value.round();
  if (value == intValue.toDouble()) {
    if (_resolutionNumbers.contains(intValue)) return false;
    if (raw.length == 4 && intValue >= 1930 && intValue <= 2049) return false;
  }
  return value >= 0 && value < 10000;
}

// ======================================================================
// 解析器
// ======================================================================

class _Segment {
  _Segment(this.text, {required this.bracketed, this.leading = false});
  final String text;
  final bool bracketed;

  /// 整个名字最开头的那个方括号。
  final bool leading;
}

class _Parser {
  _Parser(this.fileName, {this.isFolder = false, String? original}) : original = original ?? fileName;

  final String fileName;

  /// 理过以前的文件名，结果里写这个。
  final String original;
  final bool isFolder;

  final List<String> groups = <String>[];
  String? title;
  int? season;
  String? seasonLabel;
  double? episode;
  double? episodeEnd;
  int? version;
  MoReleaseKind? kind;
  String? resolution;
  String? releaseSource;
  String? videoCodec;
  final List<String> audioCodecs = <String>[];
  int? bitDepth;
  final List<String> subtitleTags = <String>[];
  String? crc;
  int? year;
  String? extension;
  String? container;
  bool batchMarked = false;

  final List<String> _titleBrackets = <String>[];

  /// 音频编码第一次出现的位置（按名字里的先后排）。
  final Map<String, int> _audioAt = <String, int>{};
  int _segmentOrder = 0;

  MoReleaseName run() {
    var stem = fileName.trim();
    if (!isFolder) {
      final dot = stem.lastIndexOf('.');
      if (dot > 0) {
        final ext = stem.substring(dot + 1).toLowerCase();
        if (moVideoExtensions.contains(ext) ||
            moSubtitleExtensions.contains(ext) ||
            _audioExtensions.contains(ext)) {
          extension = ext;
          stem = stem.substring(0, dot);
          if (moSubtitleExtensions.contains(ext)) {
            stem = _stripSubtitleLanguageSuffix(stem);
          }
        }
      }
    }
    _parseStem(stem);
    if (kind == null && episode != null) kind = MoReleaseKind.episode;
    audioCodecs.addAll((_audioAt.keys.toList()
          ..sort((a, b) => _audioAt[a]!.compareTo(_audioAt[b]!))));
    return MoReleaseName(
      fileName: original,
      groups: List<String>.unmodifiable(groups),
      title: title,
      season: season,
      seasonLabel: season == null ? null : seasonLabel,
      episode: episode,
      episodeEnd: episodeEnd,
      version: version,
      kind: kind,
      resolution: resolution,
      releaseSource: releaseSource,
      videoCodec: videoCodec,
      audioCodecs: List<String>.unmodifiable(audioCodecs),
      bitDepth: bitDepth,
      subtitleTags: List<String>.unmodifiable(subtitleTags),
      crc: crc,
      year: year,
      extension: extension,
      container: container,
      batchMarked: batchMarked,
    );
  }

  /// 字幕文件名末尾的语言段（`.chs`、`.zh-Hans`、`.简体中文&日文`）去掉，记进
  /// [subtitleTags]。
  String _stripSubtitleLanguageSuffix(String stem) {
    var value = stem;
    for (var i = 0; i < 3; i++) {
      final dot = value.lastIndexOf('.');
      if (dot <= 0) break;
      final segment = value.substring(dot + 1);
      if (!moIsSubtitleLanguageSegment(segment)) break;
      subtitleTags.insert(0, segment);
      value = value.substring(0, dot);
    }
    return value;
  }

  void _parseStem(String raw) {
    var text = raw
        .replaceAll('【', '[')
        .replaceAll('】', ']')
        .replaceAll('［', '[')
        .replaceAll('］', ']')
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('\u3000', ' ')
        .replaceAll(RegExp(r'★[^★]*★'), ' ')
        .trim();
    text = _preclean(text);
    final segments = _split(text);
    // 括号外没有空格时，`.` 和 `_` 是分隔符（`Show.S01E02.1080p.WEB-DL`）。
    final free = segments.where((s) => !s.bracketed).map((s) => s.text).join(' ');
    final sceneStyle = !free.trim().contains(' ') &&
        (free.contains('.') || free.contains('_'));
    final processed = <_Segment>[
      for (final s in segments)
        if (s.bracketed)
          s
        else
          _Segment(sceneStyle ? _sceneToSpaces(s.text) : s.text, bracketed: false),
    ];

    // 开头的方括号是字幕组，除非它本身就是集数、规格这类标记。
    var startIndex = 0;
    if (processed.isNotEmpty && processed.first.leading) {
      final content = processed.first.text.trim();
      if (!_isTagBracket(content)) {
        groups.addAll(_splitGroups(content));
        startIndex = 1;
      }
    }

    final freeTexts = <String>[];
    for (final s in processed.skip(startIndex)) {
      _segmentOrder++;
      if (s.bracketed) {
        _handleBracket(s.text.trim());
      } else {
        freeTexts.add(s.text);
      }
    }
    _segmentOrder = 0;
    final freeTitle = _handleFreeText(freeTexts);
    if (freeTitle != null) {
      title = _finishTitle(freeTitle);
    } else if (_titleBrackets.isNotEmpty) {
      title = _finishTitle(_cleanTitle(_titleBrackets.first));
    }
    // 只有发布组标记（比如 `[Scene]` 文件夹）时不要把字幕组当作品名。
  }

  /// 作者旧项目踩过的坑：
  /// - 全角数字换成半角（Python 的 `\d` 认全角，Dart 不认）；
  /// - 累计集数去掉：「总第77」「第总69」「总第67~77」「总77」，连同前面的「 - 」；
  /// - 紧跟在集数后面的括注累计去掉：`[12(84)]`、`- 11 (84)`（年份不动）；
  /// - 季数、剧场版的范围（`Season 1-4`、`第1-4季`、`MOVIE 1-3`）记成合集，不当集数。
  String _preclean(String input) {
    var text = input.replaceAllMapped(RegExp('[\uFF10-\uFF19]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFF10 + 0x30));
    text = text.replaceAll(
        RegExp(r'(?:\s*[-–—]\s*)?第?总第?\s*\d{1,4}(?:\s*[~～\-]\s*\d{1,4})?'), ' ');
    text = text.replaceAll(RegExp(r'(?<=\d)\s*\(\s*(?!(?:19|20)\d{2}\s*\))\d{1,4}\s*\)'), ' ');
    text = text.replaceAllMapped(
        // 连字符两边没空格（`S1-4`、`Season 1-4`），或者后半段也写了 S（`S1 - S4`）；`S2 - 03` 是第 2 季第 3 集。
        _ci(r'(?<![A-Za-z0-9])(?:Season|S)\s?\d{1,2}(?:[-~～]\d{1,2}|\s*[-~～]\s*(?:Season|S)\s?\d{1,2})(?![A-Za-z0-9])'), (m) {
      batchMarked = true;
      return ' ';
    });
    text = text.replaceAllMapped(RegExp('第\\s*$_cnNum\\s*[-~～]\\s*$_cnNum\\s*[季期部]'), (m) {
      batchMarked = true;
      return ' ';
    });
    text = text.replaceAllMapped(_ci(r'(?<![A-Za-z0-9])(Movies?|剧场版|劇場版)\s?\d{1,2}\s*[-~～]\s*\d{1,2}(?![A-Za-z0-9])'), (m) {
      batchMarked = true;
      kind ??= MoReleaseKind.movie;
      return ' ${m[1]} ';
    });
    return text.replaceAll(RegExp(r'\[\s*-?\s*\]'), ' ');
  }

  /// 把名字切成方括号、圆括号和括号外的文字。
  List<_Segment> _split(String text) {
    final result = <_Segment>[];
    final buffer = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final ch = text[i];
      final close = ch == '[' ? ']' : ch == '(' ? ')' : null;
      if (close != null) {
        final end = text.indexOf(close, i + 1);
        if (end > i) {
          if (buffer.isNotEmpty) {
            result.add(_Segment(buffer.toString(), bracketed: false));
            buffer.clear();
          }
          final leading = ch == '[' && result.isEmpty && text.substring(0, i).trim().isEmpty;
          result.add(_Segment(text.substring(i + 1, end),
              bracketed: true, leading: leading));
          i = end + 1;
          continue;
        }
      }
      buffer.write(ch);
      i++;
    }
    if (buffer.isNotEmpty) {
      result.add(_Segment(buffer.toString(), bracketed: false));
    }
    return result
        .where((s) => s.bracketed ? s.text.trim().isNotEmpty : s.text.trim().isNotEmpty)
        .toList();
  }

  /// `Show.S01E02.1080p.WEB-DL` → `Show S01E02 1080p WEB-DL`。数字之间的点
  /// （`5.1`、`12.5`）和 `H.264` 的点保留。
  String _sceneToSpaces(String text) {
    var value = text.replaceAll('_', ' ');
    value = value.replaceAllMapped(
        RegExp(r'(?<!\d)\.|\.(?!\d)'), (m) => ' ');
    // `H 264` 合回去（上面把 `H.264` 的点也换掉了）。
    value = value.replaceAllMapped(
        _ci(r'(?<![A-Za-z0-9])H (26[45])(?![0-9])'), (m) => 'H.${m[1]}');
    return value;
  }

  List<String> _splitGroups(String content) => content
      .split(RegExp(r'\s*[&＆×]\s*'))
      .map((g) => g.trim())
      .where((g) => g.isNotEmpty)
      .toList();

  /// 这一段括号只是标记（集数、规格、年份、CRC、类型），不是字幕组或作品名。
  bool _isTagBracket(String content) {
    if (content.isEmpty) return true;
    if (_crcPattern.hasMatch(content)) return true;
    if (_yearOnly.hasMatch(content) || _dateLike.hasMatch(content)) return true;
    if (_matchEpisodeOnly(content) != null) return true;
    if (_matchKindOnly(content) != null) return true;
    if (_matchSeasonOnly(content) != null) return true;
    return _specRemainder(content, inBracket: true, apply: false).isEmpty;
  }

  void _handleBracket(String content) {
    if (content.isEmpty) return;
    if (_crcPattern.hasMatch(content) && _isCrc(content)) {
      crc ??= content.toUpperCase();
      return;
    }
    if (_yearOnly.hasMatch(content)) {
      year ??= int.parse(content);
      return;
    }
    if (_dateLike.hasMatch(content)) return;
    final serial = _episodePatterns.first.$1.firstMatch(content);
    if (serial != null && serial.start == 0 && serial.end == content.length) {
      final h = _episodePatterns.first.$2(serial)!;
      if (episode == null) {
        episode = h.episode;
        episodeEnd = h.end;
      }
      version ??= h.version;
      season ??= h.season;
      seasonLabel ??= 'S${h.season}';
      return;
    }
    final ep = _matchEpisodeOnly(content);
    if (ep != null) {
      if (episode == null) {
        episode = ep.episode;
        episodeEnd = ep.end;
      }
      version ??= ep.version;
      return;
    }
    final kindHit = _matchKindOnly(content);
    if (kindHit != null) {
      kind ??= kindHit.$1;
      if (kindHit.$2 != null && episode == null) episode = kindHit.$2;
      version ??= kindHit.$3;
      return;
    }
    final seasonHit = _matchSeasonOnly(content);
    if (seasonHit != null) {
      season ??= seasonHit;
      seasonLabel ??= content;
      return;
    }
    final versionOnly = RegExp(r'^v(\d{1,2})$', caseSensitive: false).firstMatch(content);
    if (versionOnly != null) {
      version ??= int.parse(versionOnly[1]!);
      return;
    }
    final remainder = _specRemainder(content, inBracket: true, apply: true);
    if (remainder.isEmpty) return;
    // 括号里既有规格又有别的字（`Movie v3`、`01 1080p` 这类组合）再看一次。
    final mixedEpisode = _matchEpisodeOnly(remainder);
    if (mixedEpisode != null) {
      if (episode == null) {
        episode = mixedEpisode.episode;
        episodeEnd = mixedEpisode.end;
      }
      version ??= mixedEpisode.version;
      return;
    }
    final mixedKind = _matchKindOnly(remainder);
    if (mixedKind != null) {
      kind ??= mixedKind.$1;
      if (mixedKind.$2 != null && episode == null) episode = mixedKind.$2;
      version ??= mixedKind.$3;
      return;
    }
    if (_looksLikeTitle(remainder)) _titleBrackets.add(content);
  }

  bool _isCrc(String content) {
    // 全是数字的 8 位更像日期（20131109）。
    if (RegExp(r'^\d{8}$').hasMatch(content)) {
      return !RegExp(r'^(19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])$')
          .hasMatch(content);
    }
    return true;
  }

  bool _looksLikeTitle(String text) =>
      RegExp(r'[A-Za-z\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]').hasMatch(text);

  _EpisodeHit? _matchEpisodeOnly(String content) {
    final m = _episodeOnly.firstMatch(content.trim());
    if (m == null) return null;
    final value = double.parse(m[1]!);
    if (!_plausibleEpisode(value, m[1]!)) return null;
    return _EpisodeHit(episode: value, end: _num(m[2]), version: _int(m[3]));
  }

  (MoReleaseKind, double?, int?)? _matchKindOnly(String content) {
    final text = content.trim();
    for (final (pattern, k) in _kindWords) {
      final m = RegExp('^(?:${pattern.pattern})$_kindTail\$',
              caseSensitive: false)
          .firstMatch(text);
      if (m != null) {
        final groupCount = m.groupCount;
        return (k, _num(m[groupCount - 1]), _int(m[groupCount]));
      }
    }
    return null;
  }

  int? _matchSeasonOnly(String content) {
    final text = content.trim();
    for (final (pattern, value) in _seasonPatterns) {
      final m = pattern.firstMatch(text);
      if (m != null && m.start == 0 && m.end == text.length) {
        final v = value(m);
        return v > 0 ? v : null;
      }
    }
    return null;
  }

  /// 把 [text] 里的规格标记取出来（[apply] 时写进字段），返回剩下的字。
  String _specRemainder(String text, {required bool inBracket, required bool apply}) {
    var rest = text;
    final specs = inBracket ? <_Spec>[..._specs, ..._bracketOnlySpecs] : _specs;
    for (final spec in specs) {
      rest = rest.replaceAllMapped(spec.pattern, (m) {
        if (apply) _applySpec(spec, m);
        return ' ';
      });
    }
    return rest.replaceAll(RegExp(r'[\s_\-&+,.\/|·~]+'), ' ').trim();
  }

  void _applySpec(_Spec spec, Match m) {
    final raw = m[0]!;
    switch (spec.field) {
      case _SpecField.resolution:
        if (resolution != null) return;
        if (spec.value != null) {
          resolution = spec.value;
        } else if (m.groupCount >= 2 && m[2] != null) {
          resolution = '${m[2]}p';
        } else {
          final p = raw.toLowerCase();
          resolution = p.endsWith('i') ? p : '${m[1]}p';
        }
      case _SpecField.bitDepth:
        bitDepth ??= int.tryParse(m[1] ?? '');
      case _SpecField.videoCodec:
        videoCodec ??= spec.value ?? raw;
      case _SpecField.audio:
        final value = spec.value ?? raw;
        final at = _segmentOrder * 100000 + m.start;
        final known = _audioAt[value];
        if (known == null || at < known) _audioAt[value] = at;
      case _SpecField.source:
        releaseSource ??= spec.value ?? raw;
      case _SpecField.container:
        container ??= raw.toUpperCase();
      case _SpecField.subtitle:
        if (!subtitleTags.contains(raw)) subtitleTags.add(raw);
      case _SpecField.batch:
        batchMarked = true;
      case _SpecField.noise:
        final v = RegExp(r'^v(\d{1,2})$', caseSensitive: false).firstMatch(raw);
        if (v != null) version ??= int.parse(v[1]!);
    }
  }

  /// 处理括号外的文字，返回作品名（取不到时 null）。
  String? _handleFreeText(List<String> texts) {
    if (texts.isEmpty) return null;
    // 用 \u0001 标出被取走的标记的位置，最后按它切开，取第一块当作品名。
    const cut = '\u0001';
    var text = texts.join(' $cut ');

    // 1. 年份（括号外只认 `Show 2016` 这种挨着规格的写法时太容易错，不取）。
    // 2. 规格
    for (final spec in _specs) {
      text = text.replaceAllMapped(spec.pattern, (m) {
        _applySpec(spec, m);
        return ' $cut ';
      });
    }
    // 3. 集数（SxxExx、第N话、EPN、 - N）
    for (final (pattern, hit) in _episodePatterns) {
      text = text.replaceFirstMapped(pattern, (m) {
        final h = hit(m);
        if (h == null) return m[0]!;
        if (!_plausibleEpisode(h.episode, m[1]!)) return ' $cut ';
        if (episode == null) {
          episode = h.episode;
          episodeEnd = h.end;
        }
        version ??= h.version;
        if (h.season != null) {
          season ??= h.season;
          seasonLabel ??= 'S${h.season}';
        }
        return ' $cut ';
      });
    }
    // 4. 类型标记（OVA 2、NCOP、剧场版、SP）
    for (final (pattern, k) in _kindWords) {
      final strict = k == MoReleaseKind.op ||
          k == MoReleaseKind.ed ||
          k == MoReleaseKind.extra ||
          k == MoReleaseKind.menu;
      final cjk = RegExp(r'[\u4e00-\u9fff\u3040-\u30ff]').hasMatch(pattern.pattern);
      final full = cjk
          ? RegExp('(?:${pattern.pattern})$_kindTail')
          : RegExp('$_b0(?:${pattern.pattern})$_kindTail$_b1', caseSensitive: false);
      text = text.replaceFirstMapped(full, (m) {
        final number = _num(m[m.groupCount - 1]);
        // OP / ED / Menu / Extra 这些词太短，括号外只在带编号或单独成段时才认。
        if (strict && number == null && !_standalone(text, m)) return m[0]!;
        // 英文的 Movie 在最前面时多半是作品名的一部分（`Movie Title`）。
        if (k == MoReleaseKind.movie &&
            !cjk &&
            !_looksLikeTitle(text.substring(0, m.start).split(cut).last)) {
          return m[0]!;
        }
        kind ??= k;
        if (number != null && episode == null) episode = number;
        version ??= _int(m[m.groupCount]);
        return ' $cut ';
      });
    }
    // 5. 季
    for (final (pattern, value) in _seasonPatterns) {
      text = text.replaceFirstMapped(pattern, (m) {
        final v = value(m);
        if (v <= 0) return m[0]!;
        season ??= v;
        seasonLabel ??= m[0]!.trim();
        return ' $cut ';
      });
    }
    // 6. 单独的版本号
    text = text.replaceAllMapped(_ci('${_b0}v(\\d{1,2})(?!\\.\\d)$_b1'), (m) {
      version ??= int.parse(m[1]!);
      return ' $cut ';
    });
    // 7. CRC 写在括号外的少见，不取。

    final chunks = text
        .split(cut)
        .map(_cleanTitle)
        .where((c) => c.isNotEmpty)
        .toList();
    if (chunks.isEmpty) return null;

    // 8. 整块只是集数（`01`、`01v2`、`12.5`、`01-02`）。
    if (episode == null) {
      for (var i = 0; i < chunks.length; i++) {
        final only = _matchEpisodeOnly(chunks[i]);
        if (only != null) {
          episode = only.episode;
          episodeEnd = only.end;
          version ??= only.version;
          chunks.removeAt(i);
          break;
        }
      }
    }
    if (chunks.isEmpty) return null;

    var first = chunks.first;
    // 9. 作品名末尾挨着的集数：`作品名 01`、`Show 12`。三位以上不带前导零的数
    // （`Mob Psycho 100`）和一位数（`Kaiji 2`）可能是作品名的一部分，不取。
    if (episode == null) {
      final m = RegExp(r'^(.*\S)\s+(\d{2,4}(?:\.\d)?)(?:v(\d{1,2}))?$').firstMatch(first);
      if (m != null) {
        final raw = m[2]!;
        final value = double.parse(raw);
        final ok = raw.contains('.') ||
            raw.startsWith('0') ||
            (raw.length == 2);
        if (ok && _plausibleEpisode(value, raw)) {
          episode = value;
          version ??= _int(m[3]);
          first = _cleanTitle(m[1]!);
        }
      }
    }
    if (first.isEmpty || !_looksLikeTitle(first)) return null;
    return first;
  }

  /// 作品名最后再收拾一遍：
  /// - 只用下划线分词的（`Mobile_Suit_Orbital_Hathor`）换成空格；
  /// - 末尾的年份取进 [year]（`银魂 Gintama 2006 SD`、`Starfall 2014 IMAX`）。
  ///   只认到明年为止的年份，免得把 `Glass Runner 2049` 这种作品名里的数字切掉；
  ///   年份前面得还有字；
  /// - 末尾和年份挨着的 `SD`、`HD`、`IMAX`、`Remastered` 去掉（只去末尾的，
  ///   `SD Gundam` 这种开头的不动）。
  String _finishTitle(String value) {
    var text = value;
    if (!text.contains(' ') && text.contains('_')) {
      text = _cleanTitle(text.replaceAll('_', ' '));
    }
    final noise = RegExp(r'\s+(?:SD|HD|FHD|UHD|IMAX|Remaster(?:ed)?)$',
        caseSensitive: false);
    final trailingYear = RegExp(r'^(.*\S)\s+\(?((?:19[3-9]|20[0-9])\d)\)?$');
    final maxYear = DateTime.now().year + 1;
    var tookYear = false;
    for (var i = 0; i < 3; i++) {
      final stripped = text.replaceFirst(noise, '');
      final m = trailingYear.firstMatch(stripped);
      if (m != null) {
        final y = int.parse(m[2]!);
        if (y <= maxYear && _looksLikeTitle(m[1]!)) {
          year ??= y;
          tookYear = true;
          text = _cleanTitle(m[1]!);
          continue;
        }
      }
      // 年份前面挨着的规格词（`Title IMAX 2014`）。
      if (tookYear && stripped != text) {
        text = _cleanTitle(stripped);
        continue;
      }
      break;
    }
    return text.isEmpty ? value : text;
  }

  bool _standalone(String text, Match m) {
    final before = text.substring(0, m.start).trimRight();
    final after = text.substring(m.end).trimLeft();
    bool edge(String s) => s.isEmpty || s.endsWith('\u0001') || s.endsWith('-');
    bool edgeAfter(String s) => s.isEmpty || s.startsWith('\u0001');
    return edge(before) && edgeAfter(after);
  }

  /// 作品名两头的分隔符、多余空格去掉。
  String _cleanTitle(String text) {
    var value = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final edges = RegExp(r'^[\s\-–—_.~|:：·,，/&+]+|[\s\-–—_.~|:：·,，/&+]+$');
    var previous = '';
    while (previous != value) {
      previous = value;
      value = value.replaceAll(edges, '').trim();
      // 落单的括号
      if (value.endsWith('(') || value.endsWith('[')) {
        value = value.substring(0, value.length - 1);
      }
      if (value.startsWith(')') || value.startsWith(']')) {
        value = value.substring(1);
      }
    }
    return value;
  }
}

/// 字幕文件名末尾的一段是不是语言标记（`chs`、`zh-Hans`、`简体中文&日文`、`SC`）。
bool moIsSubtitleLanguageSegment(String segment) {
  final s = segment.trim().toLowerCase();
  if (s.isEmpty || s.length > 16) return false;
  const tags = <String>{
    'chs', 'cht', 'sc', 'tc', 'gb', 'big5', 'jp', 'ja', 'jpn', 'en', 'eng', //
    'zh', 'zho', 'chi', 'cn', 'tw', 'hk', 'hans', 'hant', 'zh-hans', 'zh-hant',
    'zh-cn', 'zh-tw', 'zh-hk', 'zh-sg', 'zh-mo', 'chs_jp', 'cht_jp', 'chs&jp',
    'cht&jp', 'sc_jp', 'tc_jp', 'sc&jp', 'tc&jp', 'jpsc', 'jptc', 'scjp', 'tcjp',
    'chsjp', 'chtjp', 'chs-jp', 'cht-jp', 'default', 'forced', 'sdh', 'signs',
    'english', 'japanese', 'chinese', 'simplified', 'traditional',
  };
  if (tags.contains(s)) return true;
  return RegExp(r'简|繁|中文|日文|日语|日本語|英文|双语|雙語').hasMatch(s);
}
