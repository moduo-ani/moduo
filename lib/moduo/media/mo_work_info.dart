import 'package:nipaplay/moduo/media/mo_chinese_variants.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 纯 Dart（不引 Flutter），可以直接用 `dart` 跑清单回归。
///
/// 一个视频「是哪部作品的哪一集」能从文件名和文件夹名看出来的全部线索。
/// 纯 Dart，不联网。
///
/// 和 [MoReleaseName] 的区别：它只看文件名；这里再把文件夹的信息合进来——季数
/// 只写在文件夹名上的（`药屋少女的呢喃 第三季/… - 49.mkv`）、特典文件夹里的文件、
/// 分类文件夹给出的年份，以及识别时拿去搜的候选名。
class MoWorkInfo {
  const MoWorkInfo._({
    required this.release,
    this.season,
    this.kind,
    this.year,
    this.workTitle,
    this.searchTitles = const <String>[],
  });

  /// 文件名的解析结果。
  final MoReleaseName release;

  /// 季：文件名里的；没有时取文件夹名里的；再没有时看作品名末尾的罗马数字
  /// （`Youjo Senki II`）。
  final int? season;

  /// 类型：特典文件夹（`Extras`、`SPs`、`PV`…）里的文件按文件夹算。
  final MoReleaseKind? kind;

  /// 年份：分类文件夹或带日期前缀的文件夹给的（`2026年07月TV`、`2024年5月10日-三叶星`，
  /// 是放送时间）；没有时取文件名里的。
  final int? year;

  /// 界面上的作品名（和 [MoMediaDisplayName] 一样的规则，原文，不转简体）。
  final String? workTitle;

  /// 识别时拿去搜的候选名，最多 3 个：繁体转简体，去掉季数、年份和噪声；有中文
  /// 或日文的排在前面（Bangumi 搜中文名最准，罗马音缩写常常搜不到）。
  final List<String> searchTitles;

  /// [fileName] 是文件名，[folders] 是从上到下的各级文件夹名。
  static MoWorkInfo of(String fileName, List<String> folders) {
    final release = MoReleaseName.parse(fileName);
    final dirs = folders.where((f) => f.trim().isNotEmpty).toList();
    final display = MoMediaDisplayName.of(videoPath: [...dirs, fileName].join('/'));
    final work = _workFolder(dirs);
    final season = release.season ?? work?.season ?? moTrailingRomanSeason(release.title);
    return MoWorkInfo._(
      release: release,
      season: season,
      kind: _containerKind(dirs, release.kind),
      // 分类文件夹给的是放送时间，比作品名里的年份（重制版的开播年）更能说明是哪一季。
      year: _folderYear(dirs) ?? release.year,
      workTitle: display.work.isEmpty ? null : display.work,
      searchTitles: moSearchTitles(
        fileTitle: release.title,
        folderTitle: work?.title,
        outerFolderTitle: work?.outer,
      ),
    );
  }

  /// 往上找作品文件夹：跳过特典、字幕这类子文件夹和只是季的文件夹，到分类
  /// 文件夹就停。返回去掉日期前缀后的名字（发布组的文件夹取解析出的作品名）和
  /// 季数（作品文件夹自己的，或下面只写季的那一级的）。
  ///
  /// 作品文件夹是发布组的文件夹（`[KiraHouse] Mae no Shoumen Kamiya-san [01-12]`）
  /// 或场景组写法（`Neonpunk.Edgewalkers.S02.1080p.NF.WEB-DL`）时，再往上看一级，
  /// 那一级不是分类文件夹的话当作 [outer]（一般是用户自己起的中文名）。
  static ({String title, int? season, String? outer})? _workFolder(List<String> dirs) {
    int? season;
    var looked = 0;
    for (var i = dirs.length - 1; i >= 0 && looked < 4; i--, looked++) {
      final raw = dirs[i].trim();
      if (moIsCategoryFolder(raw)) return null;
      if (moIsContainerFolder(raw)) continue;
      if (moIsSeasonOnlyFolder(raw)) {
        season ??= MoReleaseName.parseFolderName(raw).season;
        continue;
      }
      final name = moStripFolderDatePrefix(raw);
      final parsed = MoReleaseName.parseFolderName(name);
      final release = _isReleaseFolderName(name);
      final title = release ? (parsed.title ?? '') : name;
      if (title.isEmpty) continue;
      String? outer;
      if (release) {
        // 往上跳过连着的几层发布组文件夹（`向河进发/[VCB] Kawa no Susume/[VCB] Yama no
        // Susume [Ma10p]`），取第一层用户自己起的名字。
        for (var k = i - 1; k >= 0 && k >= i - 3; k--) {
          final above = dirs[k].trim();
          if (above.isEmpty || moIsCategoryFolder(above)) break;
          if (moIsContainerFolder(above) || _isReleaseFolderName(above)) continue;
          outer = moStripFolderDatePrefix(above);
          break;
        }
      }
      return (title: title, season: season ?? parsed.season, outer: outer);
    }
    return null;
  }

  /// 发布组的文件夹（带方括号）或场景组写法（没有空格、用点分隔）。
  static bool _isReleaseFolderName(String name) {
    if (name.contains('[') || name.contains('【')) return true;
    if (!name.contains(' ') && RegExp(r'[A-Za-z]\.[A-Za-z0-9]').hasMatch(name)) return true;
    // 带空格的场景组写法（`Glass Runner 2049.1080p.WEB-DL.H264.AC3-EVX`）：名字里
    // 有分辨率、编码或片源这类规格。
    final parsed = MoReleaseName.parseFolderName(name);
    return parsed.resolution != null || parsed.videoCodec != null || parsed.releaseSource != null;
  }

  static MoReleaseKind? _containerKind(List<String> dirs, MoReleaseKind? fileKind) {
    if (fileKind != null && fileKind != MoReleaseKind.episode) return fileKind;
    // 最近的两级里有特典文件夹就按它算（`Extras/MV/…`）。
    for (var i = dirs.length - 1; i >= 0 && i >= dirs.length - 2; i--) {
      final kind = moContainerFolderKind(dirs[i]);
      if (kind != null) return kind;
    }
    return fileKind;
  }

  static int? _folderYear(List<String> dirs) {
    final year = RegExp(r'^((?:19|20)\d{2})\s*年');
    for (var i = dirs.length - 1; i >= 0; i--) {
      final m = year.firstMatch(dirs[i].trim());
      if (m != null) return int.parse(m[1]!);
    }
    return null;
  }
}

/// 特典这类子文件夹对应的类型；不是这类文件夹时返回 null。
MoReleaseKind? moContainerFolderKind(String name) {
  final n = name.trim().toLowerCase();
  if (RegExp(r'^(sps?|specials?)$').hasMatch(n)) return MoReleaseKind.sp;
  if (RegExp(r'^ovas?$').hasMatch(n)) return MoReleaseKind.ova;
  if (RegExp(r'^oads?$').hasMatch(n)) return MoReleaseKind.oad;
  if (RegExp(r'^(nc|ncop)$').hasMatch(n)) return MoReleaseKind.ncop;
  if (n == 'nced') return MoReleaseKind.nced;
  if (RegExp(r'^menus?$').hasMatch(n)) return MoReleaseKind.menu;
  if (RegExp(r'^(pvs?|trailers?)$').hasMatch(n)) return MoReleaseKind.pv;
  if (RegExp(r'^cms?$').hasMatch(n)) return MoReleaseKind.cm;
  if (RegExp(r'^(extras?|bonus|特典|映像特典|cds?|scans?|sample|samples)$').hasMatch(n)) {
    return MoReleaseKind.extra;
  }
  return null;
}

/// 拉丁字母作品名末尾的罗马数字当季数（`Youjo Senki II` → 2）。
int? moTrailingRomanSeason(String? title) {
  if (title == null) return null;
  final m = RegExp(r'^[\x00-\x7F]*\S\s+(II|III|IV|V|VI)$').firstMatch(title.trim());
  if (m == null) return null;
  return const {'II': 2, 'III': 3, 'IV': 4, 'V': 5, 'VI': 6}[m[1]!];
}

final List<RegExp> _seasonWords = <RegExp>[
  RegExp(r'第\s*[0-9一二三四五六七八九十两]+\s*(季|期|部分|部|クール|篇)'),
  RegExp(r'(?<![A-Za-z0-9])Season\s*\d{1,2}(?![A-Za-z0-9])', caseSensitive: false),
  RegExp(r'(?<![A-Za-z0-9])\d{1,2}(st|nd|rd|th)\s*Season(?![A-Za-z0-9])', caseSensitive: false),
  RegExp(r'(?<![A-Za-z0-9])(First|Second|Third|Fourth|Fifth|Sixth)\s+Season(?![A-Za-z0-9])',
      caseSensitive: false),
  RegExp(r'(?<![A-Za-z0-9])S\d{1,2}(?![A-Za-z0-9])'),
  RegExp(r'\s+(II|III|IV|V|VI)$'),
];

/// 一个名字整理成搜索词：繁转简、去掉季数和末尾年份、下划线换空格、合并空格、
/// 去掉两头的符号。
String moSearchTitleOf(String name) {
  var text = moToSimplifiedChinese(name).replaceAll('_', ' ');
  for (final pattern in _seasonWords) {
    text = text.replaceAll(pattern, ' ');
  }
  text = text.replaceAll(RegExp(r'\s+(?:19|20)\d{2}$'), ' ');
  // 发布组文件夹名里的 `TV&Movie` 这类合集标记。
  text = text.replaceAll(
      RegExp(r'(\s+(?:TV|Movies?|OVA|BD|TV\s*&\s*Movies?))+$', caseSensitive: false), ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final edges = RegExp(r'^[\s\-–—_.~～〜|:：·,，/&+！!？?]+|[\s\-–—_.~～〜|:：·,，/&+]+$');
  return text.replaceAll(edges, '').trim();
}

/// 中英混排的名字里，开头或末尾那段拉丁字母（至少两个词或六个字母）去掉以后
/// 剩下的中文部分；不是这种写法时返回 null（`FX 战士久留美`、`铁旅！meet with
/// 铁道少女` 这种拉丁字母是名字一部分的不拆）。
String? moCjkPartOfMixedTitle(String title) {
  if (!moHasCjk(title)) return null;
  final latin = RegExp(r"^([A-Za-z0-9][A-Za-z0-9'’.,:!?&\- ]*[A-Za-z0-9!?.])\s+|\s+([A-Za-z0-9][A-Za-z0-9'’.,:!?&\- ]*[A-Za-z0-9!?.])$");
  var text = title;
  var changed = false;
  for (var i = 0; i < 2; i++) {
    final m = latin.firstMatch(text);
    if (m == null) break;
    final segment = (m[1] ?? m[2])!;
    final letters = segment.replaceAll(RegExp(r'[^A-Za-z]'), '').length;
    final words = segment.trim().split(RegExp(r'\s+')).length;
    if (letters < 6 && words < 2) break;
    text = text.replaceRange(m.start, m.end, ' ').trim();
    changed = true;
  }
  text = text.replaceAll(RegExp(r'^[\s～〜~\-–—:：]+|[\s～〜~\-–—:：]+$'), '').trim();
  if (!changed || !moHasCjk(text)) return null;
  return text;
}

/// 识别时的候选搜索词（见 [MoWorkInfo.searchTitles]）。
List<String> moSearchTitles({String? fileTitle, String? folderTitle, String? outerFolderTitle}) {
  final raw = <String>[
    if (outerFolderTitle != null) outerFolderTitle,
    if (folderTitle != null) folderTitle,
    if (fileTitle != null) fileTitle,
  ];
  final cleaned = <String>[];
  final seen = <String>{};
  void add(String value) {
    if (value.runes.length < 2) return;
    if (seen.add(value.toLowerCase())) cleaned.add(value);
  }
  for (final name in raw) {
    final value = moSearchTitleOf(name);
    // 中英混排的（`银魂 Gintama`、`THE WORLD IS DANCING 世界在起舞`）先单出一个
    // 纯中文的：混排的整串常常搜偏。
    final cjkPart = moCjkPartOfMixedTitle(value);
    if (cjkPart != null) add(cjkPart);
    add(value);
  }
  // 有中文或日文的排前面，其余保持先文件夹、后文件名的顺序。
  final cjk = cleaned.where(moHasCjk).toList();
  final latin = cleaned.where((t) => !moHasCjk(t)).toList();
  return [...cjk, ...latin].take(3).toList();
}
