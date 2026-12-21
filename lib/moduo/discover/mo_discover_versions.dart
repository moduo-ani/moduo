import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';

/// 版本表里的一集（同一版本里修正版号最高的那条）。
class MoVersionEpisode {
  const MoVersionEpisode({required this.row, required this.release, this.single = false});
  final MoMikanRow row;
  final MoReleaseName release;

  /// 单集条目（剧场版这些）里没有集数的发布：算第 1 集。
  final bool single;
  double? get episode => release.episode ?? _range?.from ?? (single && !release.isBatch ? 1 : null);
  double? get episodeEnd => release.episodeEnd ?? _range?.to;
  int get version => release.version ?? 1;

  /// 解析器只标了合集、没给集数时，从标题里的「[01-04 合集]」「01~12」补范围。
  ({double from, double to})? get _range => release.episode != null ? null : moBatchRange(release, row.title);
}

/// 版本表的一行：一个字幕组里的一种版本（分辨率 + 版本签名）。合集单独一行。
class MoVersionRow {
  const MoVersionRow({required this.groupId, required this.groupName, required this.resolution, required this.sig, required this.episodes, this.batch = false});
  final int groupId;
  final String groupName;
  final String? resolution;
  final MoVersionSig sig;

  /// 集号从大到小；合集行里是各个合集。
  final List<MoVersionEpisode> episodes;
  final bool batch;

  String get key => '$groupId|${batch ? 'batch' : ''}|${resolution ?? ''}|${sig.key}';

  /// 「更新到第 N 集」的 N（合集行为 null）。
  double? get latestEpisode {
    if (batch) return null;
    double? best;
    for (final e in episodes) {
      final n = e.episode;
      if (n != null && (best == null || n > best)) best = n;
    }
    return best;
  }

  DateTime? get updated {
    DateTime? best;
    for (final e in episodes) {
      final p = e.row.published;
      if (p != null && (best == null || p.isAfter(best))) best = p;
    }
    return best;
  }
}

/// 一个字幕组和它的几行版本。
class MoVersionGroup {
  const MoVersionGroup({required this.id, required this.name, required this.rows, this.hasMore = false, this.mikanSource});
  final int id;
  final String name;
  final List<MoVersionRow> rows;

  /// 番剧页只显示了这个组的一部分发布。
  final bool hasMore;

  /// 联名（`喵萌奶茶屋 & LoliHouse`）从蜜柑哪个组下面拆出来的：订阅、「显示更多」用那个组的。别的组是 null。
  final int? mikanSource;

  /// 发布来自哪几个站（`mikan`、`dmhy`、`acgrip`）。
  Set<String> get sources => {for (final r in rows) for (final e in r.episodes) e.row.site ?? 'mikan'};

  /// 订阅、「显示更多」用蜜柑哪个组：蜜柑的组是它自己，从蜜柑拆出来的联名是原来那个组；别的站的组没有。
  int? get mikanGroupId => id > 0 ? id : mikanSource;

  /// 从蜜柑的组里拆出来的联名（[mikanSource]）。
  bool get joint => mikanSource != null;

  /// 只在别的资源站上有的组（id 是负数，见 `moSiteGroupId`），和「合集和其他」：没有蜜柑的订阅源和「显示更多」。
  bool get siteOnly => mikanGroupId == null;

  /// 「合集和其他」那一组（[moMiscGroupId]）。
  bool get misc => id == moMiscGroupId;
}

/// 「合集和其他」那一组的 id：认得出是这部番、但进不了版本表的视频发布（没有集数的 BD 包、Vol 包，
/// 跨季全集），放在版本表最下面，只能手动下载，订阅不碰。
const moMiscGroupId = -0x7fffffff;

/// 条目只有一集（剧场版，或者总共 1 集）：没有集数的发布就是正片，不进「合集和其他」。
bool moSubjectSingle(MoBgmCatalogItem s) => s.platform.contains('剧场版') || s.eps == 1;

abstract final class MoVersionMiscText {
  static const name = '合集和其他';
  static const batch = '合集';
}

/// 把蜜柑番剧页按「字幕组 × 版本签名」排成版本表。纯函数。
///
/// - 每条发布用解析器认出集号、分辨率、编码、简繁、字幕封装、修正版号；
/// - 同一组里分辨率和版本签名都相同的归一行；合集（带集数范围或标了合集）另起一行；
/// - 同一行里同一集只留修正版号最高的一条（同号时留较新的）；认不出集号的不进表；
/// - 组里先按分辨率从高到低、再按最近更新排，合集排最后；组按最近更新排。
///
/// [single]（剧场版、单集条目）时没有集数的发布算第 1 集；不然收进最下面的「合集和其他」，
/// [extraMisc] 是别的资源站只进这一组的发布（跨季全集这些）。
List<MoVersionGroup> moBuildVersions(MoMikanBangumi page, {bool single = false, List<MoMikanRow> extraMisc = const []}) {
  final groups = <MoVersionGroup>[];
  final misc = <String, MoVersionEpisode>{};
  // 联名：标题开头写了两个以上的组、和所在的组不是同一个的发布，单独一张卡（名字写「喵萌奶茶屋 & LoliHouse」），记着在蜜柑
  // 哪个组下面（订阅用那个组的 RSS）。同一条在几个组下面都有时只放一次。
  final joint = <String, ({String name, int? source, List<MoMikanRow> rows, Set<String> seen})>{};
  final sources = <({int id, String name, List<MoMikanRow> rows, bool hasMore, int? source})>[];
  for (final g in page.groups) {
    final own = moGroupKeyOfName(g.name);
    final kept = <MoMikanRow>[];
    for (final r in g.rows) {
      final names = moReleaseOfTitle(r.title).groups;
      final key = names.length > 1 ? moGroupKey(names) : '';
      if (key.isEmpty || key == own) {
        kept.add(r);
        continue;
      }
      final slot = joint.putIfAbsent(key, () => (name: moJointName(names), source: g.id > 0 ? g.id : null, rows: [], seen: {}));
      if (slot.seen.add(r.infoHash)) slot.rows.add(r);
    }
    sources.add((id: g.id, name: g.name, rows: kept, hasMore: g.hasMore, source: null));
  }
  for (final e in joint.entries) {
    final from = page.groups.where((g) => g.id == e.value.source).firstOrNull;
    sources.add((id: moSiteGroupId(e.key), name: e.value.name, rows: e.value.rows, hasMore: from?.hasMore ?? false, source: e.value.source));
  }
  for (final g in sources) {
    final byKey = <String, ({String? res, MoVersionSig sig, bool batch, Map<String, MoVersionEpisode> eps})>{};
    for (final r in g.rows) {
      final release = moReleaseOfTitle(r.title);
      final batch = release.isBatch;
      if (!batch && release.episode == null && !single) {
        misc.putIfAbsent(r.infoHash, () => MoVersionEpisode(row: r, release: release));
        continue;
      }
      final sig = MoVersionSig.of(release);
      final res = release.resolution;
      final k = '${batch ? 'batch' : ''}|${res ?? ''}|${sig.key}';
      final slot = byKey.putIfAbsent(k, () => (res: res, sig: sig, batch: batch, eps: <String, MoVersionEpisode>{}));
      final epKey = batch ? '${release.episode}-${release.episodeEnd}|${r.infoHash}' : '${release.episode ?? 1}';
      final cand = MoVersionEpisode(row: r, release: release, single: single);
      final old = slot.eps[epKey];
      if (old == null ||
          cand.version > old.version ||
          (cand.version == old.version && (cand.row.published?.isAfter(old.row.published ?? DateTime(0)) ?? false))) {
        slot.eps[epKey] = cand;
      }
    }
    final rows = [
      for (final s in byKey.values)
        MoVersionRow(
          groupId: g.id,
          groupName: g.name,
          resolution: s.res,
          sig: s.sig,
          batch: s.batch,
          episodes: s.eps.values.toList()..sort((a, b) => (b.episode ?? -1).compareTo(a.episode ?? -1)),
        ),
    ]..sort((a, b) {
        if (a.batch != b.batch) return a.batch ? 1 : -1;
        final r = _resRank(b.resolution).compareTo(_resRank(a.resolution));
        if (r != 0) return r;
        return (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0));
      });
    if (rows.isNotEmpty) groups.add(MoVersionGroup(id: g.id, name: g.name, rows: rows, hasMore: g.hasMore, mikanSource: g.source));
  }
  groups.sort((a, b) => (_groupUpdated(b) ?? DateTime(0)).compareTo(_groupUpdated(a) ?? DateTime(0)));
  for (final r in extraMisc) {
    misc.putIfAbsent(r.infoHash, () => MoVersionEpisode(row: r, release: moReleaseOfTitle(r.title)));
  }
  if (misc.isNotEmpty) {
    // 按分辨率分几行（都算合集行），行里从新到旧；整组放最后。
    final byRes = <String, List<MoVersionEpisode>>{};
    for (final e in misc.values) {
      byRes.putIfAbsent(e.release.resolution ?? '', () => []).add(e);
    }
    final rows = [
      for (final e in byRes.entries)
        MoVersionRow(
          groupId: moMiscGroupId,
          groupName: MoVersionMiscText.name,
          resolution: e.key.isEmpty ? null : e.key,
          sig: const MoVersionSig(),
          batch: true,
          episodes: e.value..sort((a, b) => (b.row.published ?? DateTime(0)).compareTo(a.row.published ?? DateTime(0))),
        ),
    ]..sort((a, b) => _resRank(b.resolution).compareTo(_resRank(a.resolution)));
    groups.add(MoVersionGroup(id: moMiscGroupId, name: MoVersionMiscText.name, rows: rows));
  }
  return groups;
}

DateTime? _groupUpdated(MoVersionGroup g) {
  DateTime? best;
  for (final r in g.rows) {
    final u = r.updated;
    if (u != null && (best == null || u.isAfter(best))) best = u;
  }
  return best;
}

int _resRank(String? res) {
  if (res == null) return 0;
  final m = RegExp(r'(\d{3,4})').firstMatch(res);
  if (m != null) return int.parse(m[1]!);
  final u = res.toUpperCase();
  return u.contains('4K') ? 2160 : (u.contains('2K') ? 1440 : 0);
}

/// 版本表的结果。
enum MoVersionsState {
  /// 有版本。
  ok,

  /// 蜜柑上没有这部番（对不上）。
  notOnMikan,

  /// 这部番在蜜柑上没有字幕组发布。
  noReleases,

  /// 连不上蜜柑（[MoVersionsResult.connectivity] 为 true 时带「网络设置」）。
  unavailable,

  /// 蜜柑的页面格式变了。
  formatChanged,

  /// 找番的联网开关关着。
  disabled,

  /// 「版本来源」里关了蜜柑计划（设置 › 网络）。
  off,
}

class MoVersionsResult {
  const MoVersionsResult(this.state,
      {this.mikanId, this.groups = const [], this.error, this.fetchedAt, this.manual = false, this.mappedMissing = false, this.page});
  final MoVersionsState state;
  final int? mikanId;

  /// 蜜柑番剧页原样（和别的资源站合并用）；没取到时 null。
  final MoMikanBangumi? page;

  /// 对照表（bangumi-data 或摩多服务）给的蜜柑 id，蜜柑上取不到。
  final bool mappedMissing;

  /// 对应是手动指定的（标题右边出「重新指定」）。
  final bool manual;
  final List<MoVersionGroup> groups;
  final Object? error;
  final DateTime? fetchedAt;
  bool get connectivity => error is MoMikanUnavailable && (error as MoMikanUnavailable).connectivity;

  /// 连上了，等太久没取完。
  bool get timedOut => error is MoMikanUnavailable && (error as MoMikanUnavailable).timedOut;

  /// 有内容但这次没拿到新的（过期缓存）。
  bool get stale => state == MoVersionsState.ok && error != null;
}

/// 一部番在几个站上的字幕组版本，合在一起的。「片源」画它，订阅框的字幕组一列也从它来。
class MoShowVersions {
  const MoShowVersions({this.mikan, this.sites = const {}, this.merged, this.full = const {}});

  /// 没取完时 null。
  final MoVersionsResult? mikan;

  /// 没有这一项是还在取。
  final Map<MoReleaseSite, MoSiteVersionsResult> sites;

  /// 蜜柑和别的站合起来的；别的站都没有时 null。
  final MoMergedVersions? merged;

  /// 蜜柑的番剧页只列了一部分的组，取回来的完整列表。
  final Map<int, MoVersionGroup> full;

  static MoShowVersions of(MoVersionsResult? mikan, Map<MoReleaseSite, MoSiteVersionsResult> sites,
      {required bool single, Map<int, MoVersionGroup> full = const {}}) {
    final ok = mikan != null && mikan.state == MoVersionsState.ok;
    final siteOk = [for (final v in sites.values) if (v.state == MoSiteVersionsState.ok) v];
    MoMergedVersions? merged;
    if (siteOk.isNotEmpty) {
      if (ok && mikan.page == null) {
        // 没有蜜柑原页（测试注入的结果）：蜜柑的组照旧，别站的另起。
        final m = moMergeVersions(null, siteOk, single: single);
        merged = MoMergedVersions([...mikan.groups.where((g) => !g.misc), ...m.groups], m.extraRows);
      } else {
        merged = moMergeVersions(ok ? mikan.page : null, siteOk, single: single);
      }
    }
    return MoShowVersions(mikan: mikan, sites: sites, merged: merged, full: full);
  }

  int? get mikanId => mikan?.mikanId;

  /// 几个站都有结果了。
  bool get done => mikan != null && sites.length == MoReleaseSite.values.length;

  List<MoVersionGroup> get all => merged?.groups ?? mikan?.groups ?? const [];

  /// 字幕组，「片源」里的顺序；不含「合集和其他」。
  List<MoVersionGroup> get groups => [for (final g in all) if (!g.misc) full[g.id] ?? g];
}

/// 番剧页「片源」的版本表、下载和从这里订阅。
class MoDiscoverVersions {
  MoDiscoverVersions({
    MoMikanClient? client,
    MoMikanMatcher? matcher,
    MoDownloads? downloads,
    MoSubscriptions? subs,
    MoFeeds? feeds,
    Map<MoReleaseSite, MoSiteClient>? siteClients,
  })  : _client = client,
        _siteClients = {...?siteClients},
        _matcher = matcher,
        _downloads = downloads,
        _subs = subs,
        _feeds = feeds;

  static MoDiscoverVersions? _instance;
  static MoDiscoverVersions get instance => _instance ??= MoDiscoverVersions();
  @visibleForTesting
  static set debugInstance(MoDiscoverVersions? v) => _instance = v;

  MoMikanClient? _client;
  MoMikanMatcher? _matcher;
  final MoDownloads? _downloads;
  final MoSubscriptions? _subs;
  final MoFeeds? _feeds;

  MoDownloads get downloads => _downloads ?? MoDownloads.instance;
  MoSubscriptions get subs => _subs ?? MoSubscriptions.instance;
  MoFeeds get feeds => _feeds ?? MoFeeds.instance;

  /// 蜜柑客户端（站点订阅源的闸门 [MoMikanFeedGate] 和番剧页共用这一个：同一条队列和冷却）。
  Future<MoMikanClient> mikanClient() => _clientOf();

  Future<MoMikanClient> _clientOf() async {
    final c = _client;
    if (c != null) return c;
    await MoMikanSettings.load();
    await _ensureDiscoverLoaded();
    final store = await MoLibraryStore.instance();
    final rec = MoLibraryRecognition.instance.repositoryFor(store);
    final repo = await rec;
    return _client = MoMikanClient(
      cache: MoDbBangumiCache(store.database),
      enabled: () => MoDiscoverSettings.instance.enabled,
      userAgent: repo.client.userAgent,
    );
  }

  /// 找番的开关没读过时算关着：订阅源在启动时就会用到客户端，先读一次。
  static Future<void> _ensureDiscoverLoaded() async {
    if (!MoDiscoverSettings.instance.loaded) await MoDiscoverSettings.instance.load();
  }

  Future<MoMikanMatcher> _matcherOf() async {
    final m = _matcher;
    if (m != null) return m;
    final c = await _clientOf();
    final store = await MoLibraryStore.instance();
    final repo = await MoLibraryRecognition.instance.repositoryFor(store);
    return _matcher = MoMikanMatcher(
      client: c,
      data: MoBangumiData.load,
      cache: MoDbBangumiCache(store.database),
      // 摩多服务：条目里带蜜柑 id，先用它。
      service: (id) async {
        if (!MoNet.instance.bangumiEndpoint.moduo) return null;
        return (await repo.catalogSubject(id)).value?.mikanId;
      },
    );
  }

  /// 番剧的版本表。[refresh]：用户点了「刷新」或「重试」，不用缓存，也不受冷却限制（[MoMikanClient.retryByUser]）。
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async {
    if (_client == null) await MoMikanSettings.load();
    if (!MoMikanSettings.enabled) return const MoVersionsResult(MoVersionsState.off);
    var manual = false;
    int? id;
    try {
      final m = await _matcherOf();
      final c = await _clientOf();
      if (refresh) c.retryByUser();
      var match = await m.match(subject.id, nameCn: subject.nameCn, name: subject.name);
      manual = match.from == MoMikanFrom.manual;
      ({MoMikanBangumi value, DateTime fetchedAt, Object? error})? page;
      if (match.from == MoMikanFrom.table) {
        // 对照表会指错：取到页以后和页里的 bgm.tv 链接比一次，不对、或者蜜柑上没有这一页，就改用搜索。
        final tableId = match.id!;
        var onPage = '404';
        try {
          final p = await c.bangumi(tableId, refresh: refresh);
          if (await m.isPageOf(subject.id, tableId, p.value, date: subject.date)) page = p;
          onPage = '${p.value.bgmId}';
        } on MoMikanNotFound {
          // 下面按对不上处理。
        }
        if (page == null) {
          debugPrint('[MoMikan] 对照表对不上：条目 ${subject.id}，表里的蜜柑 id $tableId，页上的条目 $onPage');
          match = await m.reject(subject.id, tableId, nameCn: subject.nameCn, name: subject.name);
        }
      }
      id = match.id;
      if (id == null) return MoVersionsResult(MoVersionsState.notOnMikan, mappedMissing: match.tableRejected);
      final r = page ?? await c.bangumi(id, refresh: refresh);
      final groups = moBuildVersions(r.value, single: moSubjectSingle(subject));
      return MoVersionsResult(groups.isEmpty ? MoVersionsState.noReleases : MoVersionsState.ok,
          mikanId: id, groups: groups, error: r.error, fetchedAt: r.fetchedAt, manual: manual, page: r.value);
    } on MoMikanNotFound {
      return MoVersionsResult(MoVersionsState.notOnMikan, manual: manual, mappedMissing: !manual && id != null);
    } on MoMikanFormatChanged catch (e) {
      debugPrint('[MoDiscoverVersions] 蜜柑页面格式变了：$e');
      return MoVersionsResult(MoVersionsState.formatChanged, error: e);
    } on MoMikanUnavailable catch (e) {
      return MoVersionsResult(MoVersionsState.unavailable, error: e);
    } on MoBangumiDisabled catch (e) {
      return MoVersionsResult(MoVersionsState.disabled, error: e);
    }
  }

  // ------------------------------------------------------------------ 别的资源站

  /// 资源站客户端。测试注入了蜜柑客户端、却没注入某个站的客户端时，那个站按关着算（老测试不会去连）。
  final Map<MoReleaseSite, MoSiteClient> _siteClients;

  /// 资源站的客户端（番剧页和那个站的订阅源闸门共用：同一条队列和冷却）。
  Future<MoSiteClient> siteClient(MoReleaseSite site) async {
    final c = _siteClients[site];
    if (c != null) return c;
    await MoReleaseSiteSettings.load();
    await _ensureDiscoverLoaded();
    final store = await MoLibraryStore.instance();
    final repo = await MoLibraryRecognition.instance.repositoryFor(store);
    return _siteClients[site] ??= MoSiteClient(
      site,
      cache: MoDbBangumiCache(store.database),
      enabled: () => MoDiscoverSettings.instance.enabled,
      userAgent: repo.client.userAgent,
    );
  }

  @visibleForTesting
  void debugSetSiteClient(MoReleaseSite site, MoSiteClient c) => _siteClients[site] = c;

  /// 这部番在一个资源站上的发布（筛过的）。集数范围用 Bangumi 章节缓存（番剧页打开时就取过），没有时用总集数。
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async {
    if (!MoReleaseSiteSettings.enabled(site)) return MoSiteVersionsResult(site, MoSiteVersionsState.off);
    if (_client != null && !_siteClients.containsKey(site)) return MoSiteVersionsResult(site, MoSiteVersionsState.off);
    final chapters = (await downloads.libraryChaptersOf(subject.id)).chapters;
    final c = await siteClient(site);
    if (refresh) c.retryByUser();
    return moSiteVersions(c, subject, chapters: chapters, refresh: refresh);
  }

  /// 一个资源站再取一页（ACG.RIP 的「更早的发布」）。
  Future<MoSiteVersionsResult> siteVersionsMore(MoBgmCatalogItem subject, MoSiteVersionsResult prev) async {
    final chapters = (await downloads.libraryChaptersOf(subject.id)).chapters;
    return moSiteVersionsMore((await siteClient(prev.site))..retryByUser(), subject, prev, chapters: chapters);
  }

  /// 只在别的资源站上有的组用哪个站订：花园优先（有 infohash），其次 ACG.RIP；那个站这次的结果里要有关键词。
  static MoReleaseSite? siteToSubscribe(MoVersionGroup g, Map<MoReleaseSite, MoSiteVersionsResult> sites) {
    if (!g.siteOnly || g.misc) return null;
    for (final s in MoReleaseSite.values) {
      final r = sites[s];
      if (g.sources.contains(s.id) && r != null && r.keyword != null && r.state == MoSiteVersionsState.ok) return s;
    }
    return null;
  }

  /// 这个组已经订着的那条；粘贴的订阅源不算，它认不出是不是同一个组。
  ///
  /// 蜜柑的按「这部番 × 这个组」认。别的站的按组名认，不管当时是从哪个站、用哪个关键词订的：在动漫花园订了以后，蜜柑上也
  /// 有了这个组的，还是它。
  ///
  /// 联名那张卡（[MoVersionGroup.joint]）：从它订的（同一个蜜柑组的订阅源、按联名筛的）；没有的话，以前从它所在的那个组
  /// 订的（不筛组）在那个组拆空了、[all] 里没有它的时候也算这张卡的。[all] 是现在显示的几个组。
  MoSubscription? subscriptionOf(int subjectId, MoVersionGroup g, int? mikanId, {List<MoVersionGroup> all = const []}) {
    if (g.misc) return null;
    final source = g.mikanGroupId;
    if (source != null && mikanId != null) {
      final key = siteKeyOf(mikanId, source);
      final onFeed = [for (final s in subs.subscriptions) if (s.rule.feedIds.any((id) => feeds.anyFeed(id)?.siteKey == key)) s];
      final plain = onFeed.where((s) => !s.rule.feedGroups).firstOrNull;
      if (!g.joint) {
        if (plain != null) return plain;
      } else {
        final hit = jointSubscriptionFor(mikanId, g);
        if (hit != null) return hit;
        if (plain != null && !all.any((x) => x.id == source)) return plain;
      }
    }
    final name = moSiteNorm(g.name);
    if (name.isEmpty) return null;
    return subs.subscriptions
        .where((s) => s.follow.subjectId == subjectId && s.rule.subjectScoped && s.rule.groups.any((x) => moSiteNorm(x) == name))
        .firstOrNull;
  }

  /// 这个组能不能订：蜜柑的组要对上了蜜柑；别的站的组要知道用哪个站。
  static bool canSubscribe(MoVersionGroup g, MoShowVersions v) =>
      !g.misc && (g.siteOnly ? siteToSubscribe(g, v.sites) != null : v.mikanId != null);

  /// 订这个组。
  Future<MoSubscription> subscribeGroup(MoBgmCatalogItem subject, MoShowVersions v, MoVersionGroup g, MoRule draft, {bool auto = false}) {
    final site = siteToSubscribe(g, v.sites);
    return site == null
        ? subscribe(subject, v.mikanId!, g, draft: draft, auto: auto, all: v.groups)
        : subscribeSite(subject, v.sites[site]!, g, draft: draft, auto: auto);
  }

  /// 订着的几条里订阅源删掉了的，照原来的站和组再建一个，接着更新。自己粘贴的地址已经没了，建不回来，原样返回。
  Future<List<String>> reviveFeeds(MoRule rule) async {
    final out = <String>[];
    for (final id in rule.feedIds) {
      final feed = feeds.isRemoved(id) ? feeds.anyFeed(id) : null;
      final url = feed?.siteKey == null ? null : await _urlOfSiteKey(feed!.siteKey!);
      out.add(url == null ? id : (await feeds.addSite(url, origin: feed!.origin, siteKey: feed.siteKey!, siteName: feed.siteName)).id);
    }
    return out;
  }

  Future<String?> _urlOfSiteKey(String key) async {
    final mikan = RegExp(r'^mikan:(\d+):(\d+)$').firstMatch(key);
    if (mikan != null) return (await _clientOf()).rssUrl(int.parse(mikan[1]!), int.parse(mikan[2]!));
    for (final s in MoReleaseSite.values) {
      final keyword = key.startsWith('${s.id}:kw:') ? key.substring('${s.id}:kw:'.length) : '';
      if (keyword.isNotEmpty) return (await siteClient(s)).rssUrl(keyword);
    }
    return null;
  }

  /// 别的资源站的这个组已经从番剧页订阅过了：那条订阅（同一个站点订阅源、同一个字幕组）；没有时 null。
  MoSubscription? siteSubscriptionFor(MoReleaseSite site, String keyword, String groupName) {
    final feed = feeds.bySiteKey(site.siteKeyOf(keyword));
    if (feed == null) return null;
    final g = moSiteNorm(groupName);
    return subs.subscriptions
        .where((s) => s.rule.subjectScoped && s.rule.feedIds.contains(feed.id) && s.rule.groups.any((x) => moSiteNorm(x) == g))
        .firstOrNull;
  }

  /// 从番剧页订阅别的资源站上的一个组：建站点订阅源（这个站搜这部番的 RSS，`origin` 是
  /// `site:<站>`，同一部番、同一个站的几条订阅共用一个）、追番和规则。规则按番剧认（`feed_scoped` 存 2）：作品名是
  /// 条目的中文名和原名，照番剧页版本表同一套筛选，字幕组从标题认。其余照蜜柑的订阅：默认保存位置、累计上限 30、
  /// [auto] 时打开自动下载（只下之后发布的）。同一个组已经订过就返回那条。
  Future<MoSubscription> subscribeSite(MoBgmCatalogItem subject, MoSiteVersionsResult site, MoVersionGroup group,
      {MoVersionRow? row, MoRule? draft, bool auto = false}) async {
    assert(row != null || draft != null);
    final keyword = site.keyword!;
    if (!subs.loaded) await subs.load();
    final existing = siteSubscriptionFor(site.site, keyword, group.name);
    if (existing != null) return existing;
    final c = await siteClient(site.site);
    final feed = await feeds.addSite(
      c.rssUrl(keyword),
      origin: site.site.origin,
      siteKey: site.site.siteKeyOf(keyword),
      siteName: '${subject.displayName} · ${site.site.label}',
    );
    final d = draft;
    final sub = await subs.create(
      title: subject.displayName,
      subjectId: subject.id,
      feedIds: [feed.id],
      aliases: [for (final n in [subject.nameCn, subject.name]) if (n.trim().isNotEmpty) n.trim()],
      groups: [group.name],
      resolutions: d != null ? d.resolutions : (row!.resolution == null ? const [] : [row.resolution!]),
      versionPrefs: d != null ? d.versionPrefs : MoVersionPrefs.fromSig(row!.sig),
      strictVersions: d?.strictVersions ?? false,
      savePath: d?.savePath ?? '',
      mustContain: d?.mustContain ?? const [],
      mustNot: d?.mustNot ?? const [],
      totalCap: d?.totalCap ?? MoRule.defaultTotalCap,
      subjectScoped: true,
    );
    if (auto) await subs.setAuto(sub, true);
    return subs.byId(sub.id) ?? sub;
  }

  /// 站点订阅源的键：蜜柑的「这部番 × 这个字幕组」。
  static String siteKeyOf(int mikanId, int groupId) => 'mikan:$mikanId:$groupId';

  /// 从联名那张卡订的那条：它所在的蜜柑组的订阅源、按这个联名筛的规则；没有时 null。
  MoSubscription? jointSubscriptionFor(int mikanId, MoVersionGroup g) {
    final source = g.mikanSource;
    final feed = source == null ? null : feeds.bySiteKey(siteKeyOf(mikanId, source));
    if (feed == null) return null;
    final mine = moGroupKeyOfName(g.name);
    return subs.subscriptions
        .where((s) => s.rule.feedIds.contains(feed.id) && s.rule.feedGroups && s.rule.groups.any((x) => moGroupKeyOfName(x) == mine))
        .firstOrNull;
  }

  /// 这个字幕组已经从找番订阅过了：返回那条订阅（同一个站点订阅源，不算从联名那张卡订的）；没有时 null。
  MoSubscription? subscriptionFor(int mikanId, int groupId) {
    final feed = feeds.bySiteKey(siteKeyOf(mikanId, groupId));
    if (feed == null) return null;
    return subs.subscriptions.where((s) => s.rule.feedIds.contains(feed.id) && !s.rule.feedGroups).firstOrNull;
  }

  /// 同一部番已有的订阅（粘贴的订阅源建的也算；两者并存，不提示删除）。
  List<MoSubscription> subscriptionsOf(int subjectId) => [for (final s in subs.subscriptions) if (s.follow.subjectId == subjectId) s];

  /// 从番剧页订阅：建站点订阅源（蜜柑「这部番 × 这个字幕组」的 RSS，`origin` 是 `site:mikan`）、
  /// 追番（Bangumi 条目）和规则（按订阅源认；字幕组、分辨率、版本偏好照点的那一行）。规则的其余部分照普通订阅：
  /// 默认保存位置、累计上限 30；[auto] 时打开自动下载（只下之后发布的）。同一个组已经订过就返回那条。
  ///
  /// [draft] 是确认框里的规则草稿（分辨率、版本偏好、只要选中的版本、保存位置、标题包含 / 排除、累计上限）；
  /// 没有时照 [row] 填。
  Future<MoSubscription> subscribe(MoBgmCatalogItem subject, int mikanId, MoVersionGroup group,
      {MoVersionRow? row, MoRule? draft, bool auto = false, List<MoVersionGroup>? all}) async {
    assert(row != null || draft != null);
    if (!subs.loaded) await subs.load();
    // 联名用它所在的那个蜜柑组的订阅源（和那个组共用），规则按联名筛。[all] 是番剧页上的几个组：以前从联名所在的组订过、
    // 那个组拆空了的，就是那一条（见 [subscriptionOf]）。
    final source = group.mikanGroupId ?? group.id;
    final existing = group.joint
        ? (all == null ? jointSubscriptionFor(mikanId, group) : subscriptionOf(subject.id, group, mikanId, all: all))
        : subscriptionFor(mikanId, group.id);
    if (existing != null) return existing;
    final c = await _clientOf();
    final feed = await feeds.addSite(
      c.rssUrl(mikanId, source),
      origin: MoMikanFeedGate.origin,
      siteKey: siteKeyOf(mikanId, source),
      siteName: group.name,
    );
    // 别名只给人看和「这部已订阅」用（按订阅源认的规则不比作品名）。
    final aliases = <String>{
      for (final r in group.rows)
        for (final e in r.episodes)
          if ((e.release.title ?? '').trim().isNotEmpty) e.release.title!.trim(),
    };
    final d = draft;
    final sub = await subs.create(
      title: subject.displayName,
      subjectId: subject.id,
      feedIds: [feed.id],
      aliases: aliases.isEmpty ? [subject.displayName] : aliases.toList(),
      groups: [group.name],
      resolutions: d != null ? d.resolutions : (row!.resolution == null ? const [] : [row.resolution!]),
      versionPrefs: d != null ? d.versionPrefs : MoVersionPrefs.fromSig(row!.sig),
      strictVersions: d?.strictVersions ?? false,
      savePath: d?.savePath ?? '',
      mustContain: d?.mustContain ?? const [],
      mustNot: d?.mustNot ?? const [],
      totalCap: d?.totalCap ?? MoRule.defaultTotalCap,
      feedScoped: true,
      feedGroups: group.joint,
    );
    if (auto) await subs.setAuto(sub, true);
    return subs.byId(sub.id) ?? sub;
  }

  /// 「搜索蜜柑计划」对话框：按名字搜番剧。
  Future<List<MoMikanSearchHit>> searchMikan(String keyword) async => ((await _clientOf())..retryByUser()).search(keyword.trim());

  /// 记住手动选的那部（「用这部」）。
  Future<void> pin(int bgmId, int mikanId) async => (await _matcherOf()).pin(bgmId, mikanId);

  /// 这个组的发布写成订阅源条目的样子（算已出哪几集、订阅时一起下载用）。下载地址照选集的：有种子文件用种子文件。
  Future<List<MoFeedEntry>> feedEntriesOf(MoVersionGroup group) async {
    final c = await _clientOf();
    return [
      for (final r in group.rows)
        for (final e in r.episodes)
          MoFeedEntry(
            item: MoFeedItem(
              title: e.row.title,
              magnet: e.row.torrentPath == null ? e.row.magnet : null,
              torrentUrl: e.row.torrentPath == null ? null : c.torrentUrl(e.row.torrentPath!),
              // 没有 infohash 的站是 `<站>:` 开头的代替键。
              infoHash: e.row.infoHash.contains(':') ? null : e.row.infoHash,
              size: e.row.size,
              published: e.row.published,
            ),
            release: e.release,
          ),
    ];
  }

  /// 实际连的蜜柑主机名（错误提示里写它）。
  String get host => _client?.host ?? MoMikanSettings.host;

  /// 限流或出错以后还要等几分钟；至少 1。
  int retryMinutes() {
    final until = _client?.coolingUntil;
    if (until == null) return 1;
    final m = (until.difference(DateTime.now()).inSeconds / 60).ceil();
    return m < 1 ? 1 : m;
  }

  /// 一个组的全部发布（番剧页只显示了一部分时），重新排出这个组的几行。完整列表可能是几天前存的，[page] 是番剧页上现取的
  /// 那几条，按种子合起来；[extra] 是并进这个组的别站发布，再并一次（同一条留蜜柑的）。[refresh]：用户点了「刷新」。
  Future<MoVersionGroup?> expandGroup(int mikanId, MoVersionGroup group,
      {List<MoMikanRow> page = const [], List<MoMikanRow> extra = const [], bool refresh = false}) async {
    // 联名的取它所在的那个蜜柑组，排好以后只留联名那张卡。
    final source = group.mikanGroupId ?? group.id;
    final stored = await (await _clientOf())
        .expand(mikanId, source, maxAge: refresh ? MoMikanClient.expandRefreshAfter : MoMikanClient.expandTtl);
    final fresh = {for (final r in page) r.infoHash};
    final rows = [...page, for (final r in stored) if (!fresh.contains(r.infoHash)) r];
    final hashes = {for (final r in rows) r.infoHash};
    final titles = {for (final r in rows) r.title.trim().toLowerCase()};
    final more = [
      for (final r in extra)
        if (!hashes.contains(r.infoHash) && !titles.contains(r.title.trim().toLowerCase())) r,
    ];
    final built = moBuildVersions(MoMikanBangumi(
            id: mikanId, title: '', groups: [MoMikanGroup(id: source, name: group.joint ? '' : group.name, rows: [...rows, ...more])]))
        .where((g) => g.id == group.id)
        .firstOrNull;
    // 取满了就是还有更早的。
    return built == null
        ? null
        : MoVersionGroup(
            id: group.id, name: group.name, rows: built.rows, hasMore: stored.length >= MoMikanClient.expandTake, mikanSource: group.mikanSource);
  }

  /// [v] 里的一个组，取回它的完整列表；不用取、或者没有时 null。
  Future<MoVersionGroup?> fullGroup(MoShowVersions v, MoVersionGroup g, {bool refresh = false}) async {
    final id = v.mikanId;
    final source = g.mikanGroupId;
    if (id == null || source == null) return null;
    return expandGroup(id, g,
        page: v.mikan?.page?.groups.where((x) => x.id == source).firstOrNull?.rows ?? const [],
        extra: v.merged?.extraRows[source] ?? const [],
        refresh: refresh);
  }

  /// 下载选中的集：每集一个任务，走下载页的添加（种子文件摩多自己取回并核对 infohash，`bgm:`、`ep:` 标签，
  /// 默认保存位置）。不带分享率、做种时间、限速参数。返回加成功的 hash 和加失败的（hash → 原因）。
  Future<({Set<String> added, Map<String, Object> failed})> download(MoBgmCatalogItem subject, List<MoVersionEpisode> picked) async {
    final c = await _clientOf();
    final ok = <String>{};
    final failed = <String, Object>{};
    for (final e in picked) {
      final url = e.row.torrentPath != null ? c.torrentUrl(e.row.torrentPath!) : e.row.magnet;
      if (url == null) {
        failed[e.row.infoHash] = StateError('没有种子地址');
        continue;
      }
      try {
        await downloads.add(
          magnet: url,
          guess: MoDownloadGuess(subject: MoBgmSubject(id: subject.id, name: subject.displayName), episode: e.episode),
        );
        ok.add(e.row.infoHash);
      } catch (err) {
        debugPrint('[MoDiscoverVersions] 添加失败：$err');
        failed[e.row.infoHash] = err;
      }
    }
    return (added: ok, failed: failed);
  }
}
