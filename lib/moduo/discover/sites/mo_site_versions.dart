import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';

/// 番剧页里一个资源站的结果。
enum MoSiteVersionsState {
  /// 有这部番的发布（[MoSiteVersionsResult.releases] 不空）。
  ok,

  /// 搜过了，没有这部番的发布。
  none,

  /// 连不上、限流、出错（[MoSiteVersionsResult.connectivity] 为 true 时带「网络设置」）。
  unavailable,

  /// 回来的不是 RSS。
  formatChanged,

  /// 找番的联网开关关着。
  disabled,

  /// 「版本来源」里关了这个站。
  off,
}

class MoSiteVersionsResult {
  const MoSiteVersionsResult(this.site, this.state,
      {this.releases = const [], this.misc = const [], this.keyword, this.fetchedAt, this.error, this.page = 1, this.hasMore = false});
  final MoReleaseSite site;
  final MoSiteVersionsState state;

  /// 筛过的（是这部番的），从新到旧。
  final List<MoSiteRelease> releases;

  /// 只进「合集和其他」的（[MoSubjectNames.matchesMisc]：没写季号的 BD 包、跨季全集）。
  final List<MoSiteRelease> misc;

  /// 最后用来搜的词。
  final String? keyword;
  final DateTime? fetchedAt;
  final Object? error;

  /// 取到第几页了（只有 ACG.RIP 翻页）。
  final int page;

  /// 最后一页是满的，可能还有更早的（番剧页上「更早的发布」）。
  final bool hasMore;

  bool get connectivity => error is MoSiteUnavailable && (error as MoSiteUnavailable).connectivity;

  /// 连上了，等太久没取完。
  bool get timedOut => error is MoSiteUnavailable && (error as MoSiteUnavailable).timedOut;

  /// 有内容但这次没拿到新的（过期缓存）。
  bool get stale => state == MoSiteVersionsState.ok && error != null;
}

/// 这部番拿去筛选的名字和集数范围。集数范围用 Bangumi 章节缓存里本篇的 sort（接着编号的续作是 13–24 这种）；
/// 没有缓存时第 1 季用总集数（见 [MoSubjectNames]）。
({List<String> names, (double, double)? range, int count, bool movie, bool single}) moSubjectFilterOf(
    MoBgmCatalogItem s, List<MoBgmEpisode>? chapters) {
  (double, double)? range;
  final main = [for (final e in chapters ?? const <MoBgmEpisode>[]) if (e.isMain) e.sort];
  if (main.isNotEmpty) {
    main.sort();
    range = (main.first, main.last);
  }
  return (
    names: [s.nameCn, s.name].where((n) => n.trim().isNotEmpty).toList(),
    range: range,
    count: s.eps,
    movie: s.platform.contains('剧场版'),
    single: moSubjectSingle(s),
  );
}

/// 筛选在后台 isolate 里做（一部番约 500 条，解析加判断约 0.1 秒）。
Future<({List<MoSiteRelease> main, List<MoSiteRelease> misc})> moFilterSiteReleases(MoReleaseSite site, List<MoSiteRelease> all,
    List<String> names, (double, double)? range, int count, {bool movie = false, bool single = false}) async {
  if (all.isEmpty) return (main: const <MoSiteRelease>[], misc: const <MoSiteRelease>[]);
  final args = (
    site: site.id,
    items: [for (final r in all) r.toJson()],
    names: names,
    range: range,
    count: count,
    movie: movie,
    single: single,
  );
  final keep = moSiteFilterInline ? _filterIndices(args) : await compute(_filterIndices, args);
  return (main: [for (final i in keep.main) all[i]], misc: [for (final i in keep.misc) all[i]]);
}

/// 测试里在当前 isolate 上筛（界面测试的假时钟等不到别的 isolate）。
@visibleForTesting
bool moSiteFilterInline = false;

({List<int> main, List<int> misc}) _filterIndices(
    ({String site, List<Map<String, Object?>> items, List<String> names, (double, double)? range, int count, bool movie, bool single}) a) {
  final site = MoReleaseSite.values.firstWhere((s) => s.id == a.site);
  final m = MoSubjectNames.of(a.names, episodes: a.range, episodeCount: a.count, movie: a.movie, single: a.single);
  final main = <int>[], misc = <int>[];
  for (var i = 0; i < a.items.length; i++) {
    final r = MoSiteRelease.fromJson(site, a.items[i]);
    if (m.matches(r)) {
      main.add(i);
    } else if (m.matchesMisc(r)) {
      misc.add(i);
    }
  }
  return (main: main, misc: misc);
}

/// 一个资源站这部番的结果：先用中文名搜，对不上任何一条时再用原名搜一次。
Future<MoSiteVersionsResult> moSiteVersions(
  MoSiteClient client,
  MoBgmCatalogItem subject, {
  List<MoBgmEpisode>? chapters,
  bool refresh = false,
}) async {
  final site = client.site;
  if (!MoReleaseSiteSettings.enabled(site)) return MoSiteVersionsResult(site, MoSiteVersionsState.off);
  final f = moSubjectFilterOf(subject, chapters);
  final words = <String>{
    for (final n in [subject.nameCn, subject.name])
      if (n.trim().isNotEmpty) moSiteKeyword(n),
  }.toList();
  if (words.isEmpty) return MoSiteVersionsResult(site, MoSiteVersionsState.none);
  MoSiteVersionsResult? last;
  for (final w in words) {
    try {
      final r = await client.search(w, refresh: refresh);
      final kept = await moFilterSiteReleases(site, r.value.releases, f.names, f.range, f.count, movie: f.movie, single: f.single);
      final any = kept.main.isNotEmpty || kept.misc.isNotEmpty;
      last = MoSiteVersionsResult(site, any ? MoSiteVersionsState.ok : MoSiteVersionsState.none,
          releases: kept.main, misc: kept.misc, keyword: w, fetchedAt: r.fetchedAt, error: r.error, hasMore: r.value.hasMore);
      if (any) return last;
    } on MoSiteUnavailable catch (e) {
      return last?.state == MoSiteVersionsState.ok ? last! : MoSiteVersionsResult(site, MoSiteVersionsState.unavailable, error: e, keyword: w);
    } on MoSiteFormatChanged catch (e) {
      debugPrint('[MoSiteVersions] ${site.id} 格式变了：$e');
      return MoSiteVersionsResult(site, MoSiteVersionsState.formatChanged, error: e, keyword: w);
    } on MoBangumiDisabled catch (e) {
      return MoSiteVersionsResult(site, MoSiteVersionsState.disabled, error: e);
    }
  }
  return last ?? MoSiteVersionsResult(site, MoSiteVersionsState.none);
}

/// 再取一页（ACG.RIP 的「更早的发布」）：用上次的关键词取下一页，筛过以后接在后面。出错照常抛出。
Future<MoSiteVersionsResult> moSiteVersionsMore(MoSiteClient client, MoBgmCatalogItem subject, MoSiteVersionsResult prev,
    {List<MoBgmEpisode>? chapters}) async {
  final kw = prev.keyword;
  if (kw == null || !prev.hasMore) return prev;
  final f = moSubjectFilterOf(subject, chapters);
  final page = prev.page + 1;
  final r = await client.search(kw, page: page);
  final kept = await moFilterSiteReleases(client.site, r.value.releases, f.names, f.range, f.count, movie: f.movie, single: f.single);
  final releases = [...prev.releases, ...kept.main], misc = [...prev.misc, ...kept.misc];
  return MoSiteVersionsResult(
    client.site,
    releases.isNotEmpty || misc.isNotEmpty ? MoSiteVersionsState.ok : MoSiteVersionsState.none,
    releases: releases,
    misc: misc,
    keyword: kw,
    fetchedAt: prev.fetchedAt,
    page: page,
    hasMore: r.value.hasMore,
  );
}

/// 合并的结果：版本表的各组，和并进蜜柑组里的别站发布（「显示更多」取回蜜柑的完整列表以后还要再并一次）。
class MoMergedVersions {
  const MoMergedVersions(this.groups, this.extraRows, [this.sitesOf = const {}]);
  final List<MoVersionGroup> groups;

  /// 每条发布（按 `infoHash`）在哪几个站出现过（`mikan`、`dmhy`、`acgrip`）：同一条在几个站都发了时只留一行，
  /// 来源都记在这里（组名下面那行来源、「其他发布」每行的来源用）。没记的就是它自己那个站。
  final Map<String, Set<String>> sitesOf;

  /// 一条发布的来源。
  Set<String> sitesOfRow(MoMikanRow r) => sitesOf[r.infoHash] ?? {r.site ?? 'mikan'};

  /// 蜜柑组 id → 并进去的别站发布。
  final Map<int, List<MoMikanRow>> extraRows;
}

/// 蜜柑的番剧页和别的资源站的结果并成一张版本表（纯函数）。
///
/// - 别站的发布和蜜柑的 infohash 一样、或者标题一样（归一后），算同一条，留蜜柑的；几个站之间也一样，按 [sites]
///   的顺序留先出现的（花园在 ACG.RIP 前面：花园有 infohash）；
/// - 别站发布的字幕组（从标题认）和蜜柑的某个组名一样（繁简、大小写、空白和标点不算）就并进那个组，不然另起一组；
///   另起的组 id 是负数（蜜柑的组 id 都是正数），订阅和「显示更多」只认正数的；
/// - 然后照蜜柑原来的规则排成版本表（[moBuildVersions]）。
MoMergedVersions moMergeVersions(MoMikanBangumi? page, Iterable<MoSiteVersionsResult> sites, {bool single = false}) {
  final mikanGroups = page?.groups ?? const <MoMikanGroup>[];
  // 见过的发布：键（btih / 标题）→ 留下来的那一行的 infoHash。
  final seen = <String, String>{};
  final sitesOf = <String, Set<String>>{};
  for (final g in mikanGroups) {
    for (final r in g.rows) {
      seen['btih:${r.infoHash}'] = r.infoHash;
      seen['title:${moReleaseTitleKey(r.title)}'] = r.infoHash;
      sitesOf.putIfAbsent(r.infoHash, () => {'mikan'});
    }
  }
  // 蜜柑的组名和标题里写的不一定一样（蜜柑「Nesuto个人发布」、标题 `[NEST]`；蜜柑「极影字幕社」、标题
  // `【极影字幕·毁片党】`），所以这个组在蜜柑上的发布标题里写的组名也算。
  final byName = <String, int>{};
  for (var i = 0; i < mikanGroups.length; i++) {
    byName.putIfAbsent(moSiteNorm(mikanGroups[i].name), () => i);
    for (final r in mikanGroups[i].rows) {
      final k = moGroupKey(MoReleaseName.parseFolderName(r.title).groups);
      if (k.isNotEmpty) byName.putIfAbsent(k, () => i);
    }
  }
  final extraIntoMikan = <int, List<MoMikanRow>>{};
  final own = <String, ({String? name, List<MoMikanRow> rows})>{};
  final miscRows = <MoMikanRow>[];
  final ordered = [...sites]..sort((a, b) => a.site.index.compareTo(b.site.index));
  /// 同一条只留一次（蜜柑的、先出现的站的）；第一次见到时返回这一行。
  MoMikanRow? take(MoSiteRelease r) {
    final tk = 'title:${moReleaseTitleKey(r.title)}';
    final hit = (r.infoHash != null ? seen['btih:${r.infoHash}'] : null) ?? seen[tk];
    if (hit != null) {
      sitesOf.putIfAbsent(hit, () => {}).add(r.site.id);
      return null;
    }
    final id = r.infoHash ?? '${r.site.id}:${_fnv(moReleaseTitleKey(r.title))}';
    if (r.infoHash != null) seen['btih:${r.infoHash}'] = id;
    seen[tk] = id;
    sitesOf[id] = {r.site.id};
    return MoMikanRow(
      title: r.title,
      infoHash: id,
      magnet: r.magnet,
      torrentPath: r.torrentUrl,
      size: r.size,
      published: r.published,
      site: r.site.id,
    );
  }

  for (final s in ordered) {
    if (s.state != MoSiteVersionsState.ok) continue;
    for (final r in s.releases) {
      final row = take(r);
      if (row == null) continue;
      final mi = byName[r.groupKey];
      if (r.groupKey.isNotEmpty && mi != null) {
        extraIntoMikan.putIfAbsent(mikanGroups[mi].id, () => []).add(row);
      } else {
        final slot = own.putIfAbsent(r.groupKey, () => (name: moGroupNameOf(r.release.groups), rows: []));
        slot.rows.add(row);
      }
    }
  }
  for (final s in ordered) {
    if (s.state != MoSiteVersionsState.ok) continue;
    for (final r in s.misc) {
      final row = take(r);
      if (row != null) miscRows.add(row);
    }
  }
  final all = <MoMikanGroup>[
    for (final g in mikanGroups)
      MoMikanGroup(id: g.id, name: g.name, rows: [...g.rows, ...?extraIntoMikan[g.id]], hasMore: g.hasMore, updated: g.updated),
    for (final e in own.entries)
      MoMikanGroup(id: moSiteGroupId(e.key), name: e.value.name ?? MoSiteVersionsText.noGroup, rows: e.value.rows),
  ];
  return MoMergedVersions(
      moBuildVersions(MoMikanBangumi(id: page?.id ?? 0, title: page?.title ?? '', groups: all), single: single, extraMisc: miscRows),
      extraIntoMikan,
      sitesOf);
}

/// 只在别的资源站上有的组的 id（负数，按组名的键定，同一个组每次一样）。
int moSiteGroupId(String groupKey) => -1 - (_fnv(groupKey) & 0x3fffffff);

int _fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

abstract final class MoSiteVersionsText {
  /// 标题开头没写字幕组的那些发布归在一组，组名写这个。
  static const noGroup = '未标字幕组';
}
