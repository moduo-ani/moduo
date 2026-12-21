import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/media/mo_chinese_variants.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';

/// 资源站搜索结果里的一条发布。纯 Dart。
///
/// 标题用 [MoReleaseName.parseFolderName] 解析，不用按文件名的 `parse`：发布标题不是路径，`某番 / Romaji - 07`
/// 里的 `/` 按文件名解析会被当成文件夹，把字幕组和中文名一起切掉（用两个站的样本量过：按文件名解析
/// 108 条里有 84 条认不出字幕组，按文件夹名解析全部认得出）。
class MoSiteRelease {
  MoSiteRelease({
    required this.site,
    required this.title,
    this.link,
    this.magnet,
    this.torrentUrl,
    this.infoHash,
    this.size,
    this.published,
    this.category,
  }) : release = MoReleaseName.parseFolderName(title);

  factory MoSiteRelease.fromItem(MoReleaseSite site, MoFeedItem i) => MoSiteRelease(
        site: site,
        title: i.title,
        link: i.link ?? i.guid,
        magnet: i.magnet,
        torrentUrl: i.torrentUrl,
        infoHash: i.infoHash,
        size: i.size,
        published: i.published,
        category: i.category,
      );

  final MoReleaseSite site;

  /// 站内分类（花园 RSS 的 `<category>`）；没有时 null。
  final String? category;

  /// 分类上是动画视频（[MoReleaseSite.videoCategory]）。
  bool get videoCategory => site.videoCategory(category);
  final String title;

  /// 站内的发布页（ACG.RIP `https://acg.rip/t/<id>`，花园 `/topics/view/…`）。
  final String? link;
  final String? magnet;
  final String? torrentUrl;

  /// 40 位小写十六进制；ACG.RIP 没有。
  final String? infoHash;
  final int? size;
  final DateTime? published;
  final MoReleaseName release;

  /// 交给下载的地址：种子地址优先（摩多自己取回、核对 infohash），没有时用磁链。
  String? get downloadUrl => torrentUrl ?? magnet;

  /// 同一条发布的键：有 infohash 用它，没有用归一后的标题（多站一键发布的标题是同一串）。
  String get key => infoHash != null ? 'btih:$infoHash' : 'title:${moReleaseTitleKey(title)}';

  /// 字幕组的键（[moGroupKey]）；标题开头没有字幕组时是空串。
  String get groupKey => moGroupKey(release.groups);

  /// 标题里 `/` 分开的几个作品名（`某暗部的少女共栖 / とある暗部の少女共棲 / Toaru Anbu no Item`）。
  List<String> get titleNames => moSplitTitleNames(release.title);

  Map<String, Object?> toJson() => {
        'title': title,
        if (link != null) 'link': link,
        if (magnet != null) 'magnet': magnet,
        if (torrentUrl != null) 'torrent': torrentUrl,
        if (infoHash != null) 'hash': infoHash,
        if (size != null) 'size': size,
        if (published != null) 'published': published!.toIso8601String(),
        if (category != null) 'category': category,
      };

  static MoSiteRelease fromJson(MoReleaseSite site, Map<String, Object?> j) => MoSiteRelease(
        site: site,
        title: j['title']! as String,
        link: j['link'] as String?,
        magnet: j['magnet'] as String?,
        torrentUrl: j['torrent'] as String?,
        infoHash: j['hash'] as String?,
        size: (j['size'] as num?)?.toInt(),
        published: j['published'] == null ? null : DateTime.tryParse(j['published']! as String),
        category: j['category'] as String?,
      );
}

/// 一次搜索的结果（一页）。[hasMore]：这一页满了，可能还有下一页（只有 ACG.RIP 翻页）。
class MoSiteSearchPage {
  const MoSiteSearchPage({required this.releases, this.hasMore = false});
  final List<MoSiteRelease> releases;
  final bool hasMore;
}

/// 比较用的写法：繁体转简体、小写，去掉空白和标点（`·` `・` `:` `!` `-` 这些）。
String moSiteNorm(String s) => moToSimplifiedChinese(s)
    .toLowerCase()
    .replaceAll('×', 'x')
    .replaceAll(RegExp(r'[\s\p{P}\p{S}\p{Cf}]+', unicode: true), '');

/// 归一后的标题（判断两个站的是不是同一条发布）：繁简不转（简、繁是两个版本），只去掉空白差异、小写、
/// 全角括号换半角。
String moReleaseTitleKey(String title) => title
    .replaceAll('【', '[')
    .replaceAll('】', ']')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();

/// 同一个字幕组的别的写法（归一以后）→ 摩多显示的名字。只放确定的：文件名、英文站常用英文名，蜜柑上是中文名。
const moGroupAliases = {
  'nekomoekissaten': '喵萌奶茶屋',
  'ktxp': '极影字幕社',
  'dmg': '动漫国字幕组',
  'airota': '千夏字幕组',
  'kamigami': '诸神字幕组',
};

/// 一个组名归一后的键，别名换成同一个（`Nekomoe kissaten` 和 `喵萌奶茶屋` 一样）。
String moGroupNorm(String group) {
  final n = moSiteNorm(group);
  final alias = moGroupAliases[n];
  return alias == null ? n : moSiteNorm(alias);
}

/// 字幕组的键：每个组名归一（简繁、大小写、空白和标点、别名）后用 `&` 连起来。`[绿茶字幕组]`、`[綠茶字幕組]` 是同一个键，
/// `[Nekomoe kissaten&LoliHouse]`、`[喵萌奶茶屋&LoliHouse]` 也是。
String moGroupKey(List<String> groups) => [for (final g in groups) moGroupNorm(g)].where((g) => g.isNotEmpty).join('&');

/// 联名写法拆开：`喵萌奶茶屋 & LoliHouse` → `喵萌奶茶屋`、`LoliHouse`（和标题里认组的分隔一样：`&`、`＆`、`×`）。
List<String> moGroupParts(String name) => [for (final p in name.split(RegExp(r'[&＆×]'))) if (p.trim().isNotEmpty) p.trim()];

/// 一个组名（可能是联名）的键，和 [moGroupKey] 比。
String moGroupKeyOfName(String name) => moGroupKey(moGroupParts(name));

/// 联名的显示名：`喵萌奶茶屋 & LoliHouse`；别名换成摩多显示的名字。
String moJointName(List<String> groups) => [for (final g in groups) moGroupAliases[moSiteNorm(g)] ?? g.trim()].join(' & ');

/// 标题里认出来的组的显示名：一个组照写，联名写 [moJointName]；没有组时 null。
String? moGroupNameOf(List<String> groups) => groups.isEmpty ? null : (groups.length == 1 ? groups.single : moJointName(groups));

/// 标题里 `/` 分开的几个名字，去掉空的。
List<String> moSplitTitleNames(String? title) {
  if (title == null) return const [];
  return [
    for (final p in title.split(RegExp(r'\s*[/／]\s*')))
      if (p.trim().isNotEmpty) p.trim(),
  ];
}

/// 标题里可能是作品名的那几段：按 `/` `_` `|`、各种括号和「 - 」切开；中文名后面空一格直接接外文名的
/// （`间谍过家家 SPY×FAMILY`）在交界处再切一刀。每段单独解析，季号跟着这一段走。开头那对括号也留着（有的标题
/// 开头括号里就是番名、没有字幕组；字幕组名和番名撞上的可能可以不管）。
///
/// 用六部番的样本量过：只看解析器给的作品名，名字在 `【】` 里（`【我推的孩子】`）、用 `_` 连着
/// （`[葬送的芙莉莲_Sousou no Frieren]`）、别名放括号里（`药屋少女的呢喃（药师少女的独语）`）、季号写在另一个
/// 括号里（`[间谍过家家][Spy x Family S2]`）的都认不出。
List<({String name, int? season})> moTitleCandidates(String title) {
  final t = title.replaceAll(RegExp(r'★[^★]*★'), ' ');
  final out = <({String name, int? season})>[];
  final seen = <String>{};
  void add(String piece) {
    final p = piece.trim();
    if (p.isEmpty || !_hasLetter.hasMatch(p)) return;
    final parsed = MoReleaseName.parseFolderName(p);
    for (final n in {parsed.title ?? '', p}) {
      final k = moSiteNorm(n);
      if (k.isNotEmpty && seen.add('$k|${parsed.season}')) out.add((name: k, season: parsed.season));
    }
  }

  for (final piece in t.split(_pieceSep)) {
    add(piece);
    final m = _cjkThenLatin.firstMatch(piece.trim());
    if (m != null) {
      add(m[1]!);
      add(m[2]!);
    }
  }
  return out;
}

final _pieceSep = RegExp(r'[/／|｜_\[\]【】()（）「」『』《》]|\s[-–—~～]\s');

final _hasLetter = RegExp(r'[A-Za-z぀-ヿ㐀-鿿]');

/// 中文（或日文）名后面空一格接外文名：前半段以中日文字结尾，后半段以拉丁字母开头。
final _cjkThenLatin = RegExp(r'^(.*[぀-ヿ㐀-鿿！!？?])\s+([A-Za-z].*)$');

/// 标题里写了剧场版、总集篇剧场版（只给剧场版条目，不进 TV 番的版本表）。
final _movieRe = RegExp(r'剧场版|劇場版|剧场总集|劇場總集|劇場総集|总集篇剧场|gekijou?ban|\bmovie\b', caseSensitive: false);

/// 批量发布标题里的集数范围（`[01-12 合集]` `29-38`），解析器只标了合集没给集数时用。
final _rangeRe = RegExp(r'(?:[\[【\s]|EP|ep)(\d{1,3})\s*[-~～]\s*(\d{1,3})(?=[\s\]】+(]|合集|全集|修正|TV|Fin|END|话|話|集)');

/// 正片带特典的一集：`[14+sp14]`。
final _plusSpRe = RegExp(r'[\[【](\d{1,3})\s*\+\s*sp\d*[\]】]', caseSensitive: false);

extension MoSiteReleaseMatch on MoSiteRelease {
  /// 标题里可能是作品名的几段（[moTitleCandidates]）。
  List<({String name, int? season})> get candidates => _candidates[this] ??= moTitleCandidates(title);

  /// 季号：解析器认出的；没有时取各段里第一个写了季号的。没写时 null。
  ///
  /// 只写了「第二部分」「Part 2」、没写季、期、Season、S2 的不算季号：那是同一季的下半（解析器把它当第 2 季，
  /// 样本里 `[間諜過家家 第二部分/SPY×FAMILY Part 2][22]` 是第一季第 22 集）。
  int? get season {
    final s = release.season ?? candidates.map((c) => c.season).whereType<int>().firstOrNull;
    if (s != null && _partRe.hasMatch(title) && !_seasonWordRe.hasMatch(title)) return null;
    return s;
  }

  /// 标题写了剧场版。
  bool get isMovie => release.kind == MoReleaseKind.movie || _movieRe.hasMatch(title);

  /// 集数（合集是范围）；认不出时 null。
  (double, double)? get episodes {
    final a = release.episode;
    if (a != null) return (a, release.episodeEnd ?? a);
    final sp = _plusSpRe.firstMatch(title);
    if (sp != null) {
      final n = double.parse(sp[1]!);
      return (n, n);
    }
    final m = _rangeRe.firstMatch(title);
    if (m == null) return null;
    final x = double.parse(m[1]!), y = double.parse(m[2]!);
    return y > x ? (x, y) : null;
  }
}

final _partRe = RegExp(r'第[一二三四五六七八九十\d]+部分|\bpart\s*\d', caseSensitive: false);
final _seasonWordRe = RegExp(r'[季期]|season|(?<![a-z0-9])s\d{1,2}(?![0-9])', caseSensitive: false);

final _candidates = Expando<List<({String name, int? season})>>();

/// 一部番的几个名字（中文名、原名，再加别处知道的作品名）和它是第几季、集数范围，用来判断搜索结果里哪些是这部番。
/// 番剧页的版本表和从番剧页建的订阅用的是这同一套（订阅能匹配到的 = 番剧页那个组里列出来的）。
///
/// 规则（[matches]）：
/// - 标题里切出来的某一段（[moTitleCandidates]）去掉季号后和某个名字一样（繁简、大小写、空白和标点不算）；
/// - 标题写了剧场版的，只算剧场版条目（名字里有剧场版字样的）；
/// - 标题写了季号的，要和这部番的季号一样（名字里没写算第 1 季）；剧场版条目不看季号；知道集数范围时，集数还要在
///   范围里，或者在「本季从 1 起编」的范围里（`第二部分` 被认成第 2 季、发布组自己把季号标错的，靠这条挡住）；
/// - 标题没写季号的：知道这部番的集数范围（[episodes]，Bangumi 的章节号，接着编号的续作是 13–24 这种）时，集数要在
///   范围里，认不出集数的不算；不知道范围时只算第 1 季。
///
/// 集数范围很要紧：样本里不给范围时，第一季的番剧页会把后几季接着编号、标题里又没写季号的发布全算进来（芙莉莲第一季
/// 多出 105 条，药屋第一季多出 343 条）。所以没有章节号时，第 1 季退一步用总集数当范围（[episodeCount]，1 到它）。
class MoSubjectNames {
  MoSubjectNames._(this._names, this.season, this.movie, this.single, this.episodes);

  /// [episodes] 是 Bangumi 章节号的范围（本篇第一集和最后一集的 sort）；没有时第 1 季用 1 到 [episodeCount]。
  /// [movie]：条目是剧场版（Bangumi 的放送类型，剧场版的中文名常常不带「剧场版」字样）；名字里有剧场版字样的也算。
  /// [single]：只有一集的条目（剧场版也是），没有集数的发布就是正片。
  factory MoSubjectNames.of(Iterable<String> names,
      {(double, double)? episodes, int? episodeCount, bool movie = false, bool single = false}) {
    final keys = <String>{};
    int? season;
    var isMovie = movie;
    for (final n in names) {
      final t = n.trim();
      if (t.isEmpty) continue;
      if (_movieRe.hasMatch(t)) isMovie = true;
      for (final c in moTitleCandidates(t)) {
        keys.add(c.name);
        if (c.season != null && (season == null || c.season! > season)) season = c.season;
      }
      // 剧场版的名字也留一份去掉「剧场版」字样的（`剧场版 间谍过家家 代号：白` 和标题里的 `间谍过家家 代号：白`）。
      final bare = t.replaceAll(_movieRe, ' ').trim();
      if (bare != t) {
        for (final c in moTitleCandidates(bare)) {
          keys.add(c.name);
        }
      }
    }
    final s = season ?? 1;
    final count = episodeCount ?? 0;
    return MoSubjectNames._(keys, s, isMovie, single || isMovie, episodes ?? (s == 1 && count > 0 ? (1, count.toDouble()) : null));
  }

  final Set<String> _names;

  /// 第几季（名字里写的，没写是 1）。
  final int season;

  /// 是剧场版条目。
  final bool movie;

  /// 只有一集（剧场版、单集的 OVA 这些）：没有集数的发布就是正片。
  final bool single;

  /// 集数范围（含两端）；不知道时 null。
  final (double, double)? episodes;

  bool get isEmpty => _names.isEmpty;

  bool _named(MoSiteRelease r) => r.videoCategory && r.candidates.any((c) => _names.contains(c.name));

  /// 版本表里的（订阅也只认这些）。认不出集数的也可能算进来（写了这一季的季号、或者单集条目），版本表再按有没有
  /// 集数分：没有的进「合集和其他」，订阅不下认不出集数的。
  bool matches(MoSiteRelease r) {
    if (!_named(r)) return false;
    if (r.isMovie && !movie) return false;
    if (movie) return true;
    final rs = r.season;
    final range = episodes;
    final eps = r.episodes;
    bool within((double, double) x) => eps!.$1 >= x.$1 - 0.01 && eps.$2 <= x.$2 + 0.01;
    if (rs != null) {
      if (rs != season) return false;
      if (range == null || eps == null) return true;
      return within(range) || within((1, range.$2 - range.$1 + 1));
    }
    if (range == null) return season == 1;
    if (eps == null) return single;
    return within(range);
  }

  /// 只进「合集和其他」的（认得出是这部番的视频发布，番剧页上都要找得到、能手动下载）：
  /// - 没写季号、认不出集数的（BD 包、Vol 包）：只给第 1 季（没写季号的一般是第一季）；
  /// - 跨季全集：没写季号，集数范围和这一季有重叠、但不全在这一季里（`[01-24(全集)]` 第一季、第二季都列）。
  /// 写了别的季号的、发布组把季号标错的（集数对不上）不算。剧场版、单集条目没有这一组。
  bool matchesMisc(MoSiteRelease r) {
    if (single || !_named(r) || r.isMovie || matches(r)) return false;
    if (r.season != null) return false;
    final eps = r.episodes;
    if (eps == null) return season == 1;
    final range = episodes;
    if (range == null) return false;
    return eps.$1 <= range.$2 + 0.01 && eps.$2 >= range.$1 - 0.01;
  }
}

/// 一个站（或几个站合起来）里的一个字幕组和它的发布。
class MoSiteGroup {
  const MoSiteGroup({required this.key, required this.name, required this.releases});

  /// [moGroupKey]；标题开头没有字幕组的那些在 `''` 这一组。
  final String key;

  /// 给人看的组名：这个组最近一条发布标题里的写法（联名写「A & B」，见 [moGroupNameOf]）；没有组名时 null。
  final String? name;

  /// 从新到旧。
  final List<MoSiteRelease> releases;

  Set<MoReleaseSite> get sites => {for (final r in releases) r.site};
}

/// 筛选和按组归（纯函数）。
///
/// - 只留 [names] 对得上的（作品名加季号，见 [MoSubjectNames]）；[names] 为空时不筛；
/// - 同一条发布（[MoSiteRelease.key]）只留一条：先出现的那条，所以把更想要的站放在前面；
/// - 按 [MoSiteRelease.groupKey] 归组，组里从新到旧；组按最近一条发布排。
///
/// 返回各组，和没对上的条数（排查用）。
({List<MoSiteGroup> groups, int unmatched}) moGroupSiteReleases(Iterable<MoSiteRelease> releases, MoSubjectNames? names) {
  final seen = <String>{};
  final byGroup = <String, List<MoSiteRelease>>{};
  var unmatched = 0;
  for (final r in releases) {
    if (names != null && !names.isEmpty && !names.matches(r)) {
      unmatched++;
      continue;
    }
    if (!seen.add(r.key)) continue;
    // 花园的 infohash 和 ACG.RIP 的标题都要记：后面的站可能只认得其中一种。
    seen.add('title:${moReleaseTitleKey(r.title)}');
    byGroup.putIfAbsent(r.groupKey, () => []).add(r);
  }
  final groups = [
    for (final e in byGroup.entries)
      () {
        final list = [...e.value]..sort(_newerFirst);
        final named = list.where((r) => r.release.groups.isNotEmpty).firstOrNull;
        return MoSiteGroup(key: e.key, name: named == null ? null : moGroupNameOf(named.release.groups), releases: list);
      }(),
  ]..sort((a, b) => _newerFirst(a.releases.first, b.releases.first));
  return (groups: groups, unmatched: unmatched);
}

int _newerFirst(MoSiteRelease a, MoSiteRelease b) =>
    (b.published ?? DateTime(0)).compareTo(a.published ?? DateTime(0));
