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
  double? get episode => release.episode ?? _range?.$1 ?? (single && !release.isBatch ? 1 : null);
  double? get episodeEnd => release.episodeEnd ?? _range?.$2;
  int get version => release.version ?? 1;

  /// 解析器只标了合集、没给集数时，从标题里的「[01-04 合集]」「01~12」补范围。
  (double, double)? get _range {
    if (release.episode != null || !release.isBatch) return null;
    final m = _rangeRe.firstMatch(row.title);
    if (m == null) return null;
    final a = double.parse(m.group(1)!), b = double.parse(m.group(2)!);
    return b > a ? (a, b) : null;
  }

  static final _rangeRe = RegExp(r'[\[【\s](\d{1,3})\s*[-~～]\s*(\d{1,3})(?=[\s\]】]|合集|Fin|END)');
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
  const MoVersionGroup({required this.id, required this.name, required this.rows, this.hasMore = false});
  final int id;
  final String name;
  final List<MoVersionRow> rows;

  /// 番剧页只显示了这个组的一部分发布。
  final bool hasMore;

  /// 发布来自哪几个站（`mikan`、`dmhy`、`acgrip`）。
  Set<String> get sources => {for (final r in rows) for (final e in r.episodes) e.row.site ?? 'mikan'};

  /// 只在别的资源站上有的组（id 是负数，见 `moSiteGroupId`），和「合集和其他」：没有蜜柑的订阅源和「显示更多」。
  bool get siteOnly => id < 0;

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
  for (final g in page.groups) {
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
    if (rows.isNotEmpty) groups.add(MoVersionGroup(id: g.id, name: g.name, rows: rows, hasMore: g.hasMore));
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

  /// 有内容但这次没拿到新的（过期缓存）。
  bool get stale => state == MoVersionsState.ok && error != null;
}

/// 一集在本机的情况（照订阅的判断）。
enum MoEpisodeLocal { none, inLibrary, inQbit, downloaded }

/// 番剧页的版本表和选集下载。这一步不做订阅。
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

  /// 番剧的版本表。
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async {
    if (_client == null) await MoMikanSettings.load();
    if (!MoMikanSettings.enabled) return const MoVersionsResult(MoVersionsState.off);
    var manual = false;
    int? id;
    try {
      final m = await _matcherOf();
      final c = await _clientOf();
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
    return moSiteVersions(await siteClient(site), subject, chapters: chapters, refresh: refresh);
  }

  /// 一个资源站再取一页（ACG.RIP 的「更早的发布」）。
  Future<MoSiteVersionsResult> siteVersionsMore(MoBgmCatalogItem subject, MoSiteVersionsResult prev) async {
    final chapters = (await downloads.libraryChaptersOf(subject.id)).chapters;
    return moSiteVersionsMore(await siteClient(prev.site), subject, prev, chapters: chapters);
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

  /// 这个字幕组已经从找番订阅过了：返回那条订阅（同一个站点订阅源）；没有时 null。
  MoSubscription? subscriptionFor(int mikanId, int groupId) {
    final feed = feeds.bySiteKey(siteKeyOf(mikanId, groupId));
    if (feed == null) return null;
    return subs.subscriptions.where((s) => s.rule.feedIds.contains(feed.id)).firstOrNull;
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
      {MoVersionRow? row, MoRule? draft, bool auto = false}) async {
    assert(row != null || draft != null);
    if (!subs.loaded) await subs.load();
    final existing = subscriptionFor(mikanId, group.id);
    if (existing != null) return existing;
    final c = await _clientOf();
    final feed = await feeds.addSite(
      c.rssUrl(mikanId, group.id),
      origin: MoMikanFeedGate.origin,
      siteKey: siteKeyOf(mikanId, group.id),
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
    );
    if (auto) await subs.setAuto(sub, true);
    return subs.byId(sub.id) ?? sub;
  }

  /// 「搜索蜜柑计划」对话框：按名字搜番剧。
  Future<List<MoMikanSearchHit>> searchMikan(String keyword) async => (await _clientOf()).search(keyword.trim());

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

  /// qBittorrent 里现有的种子 hash（小写）：同一个种子的那一行不能勾。
  Set<String> qbitHashes() => {for (final t in downloads.torrents) t.hash.toLowerCase()};

  /// 一个组的全部发布（番剧页只显示了一部分时，展开集列表前调），重新排出这个组的几行。[extra] 是并进这个组的
  /// 别站发布，和蜜柑的完整列表再并一次（同一条留蜜柑的）。
  Future<MoVersionGroup?> expandGroup(int mikanId, MoVersionGroup group, {List<MoMikanRow> extra = const []}) async {
    final rows = await (await _clientOf()).expand(mikanId, group.id);
    final hashes = {for (final r in rows) r.infoHash};
    final titles = {for (final r in rows) r.title.trim().toLowerCase()};
    final more = [
      for (final r in extra)
        if (!hashes.contains(r.infoHash) && !titles.contains(r.title.trim().toLowerCase())) r,
    ];
    final built = moBuildVersions(
            MoMikanBangumi(id: mikanId, title: '', groups: [MoMikanGroup(id: group.id, name: group.name, rows: [...rows, ...more])]))
        .where((g) => !g.misc)
        .toList();
    return built.isEmpty ? null : MoVersionGroup(id: group.id, name: group.name, rows: built.first.rows);
  }

  /// 每集在本机的情况：媒体库已有（比章节）→ qBittorrent 里已有 → 已下载过（摩多加过、后来删了）。
  Future<Map<String, MoEpisodeLocal>> localStates(int subjectId, List<MoVersionEpisode> episodes) async {
    final numbers = await downloads.libraryEpisodesOf(subjectId);
    final chapters = await downloads.libraryChaptersOf(subjectId);
    final library = MoLibraryEpisodes(numbers: numbers, episodeIds: chapters.ids, chapters: chapters.chapters);
    final torrents = downloads.torrents;
    final hashes = {for (final t in torrents) t.hash.toLowerCase()};
    final qbitEps = {for (final t in torrents) if (t.subjectId == subjectId && t.episode != null) t.episode!};
    final added = <String>{};
    try {
      for (final r in await subs.records(state: 'added', limit: 5000)) {
        final h = r.infoHash;
        if (h != null) added.add(h.toLowerCase());
      }
    } catch (_) {}
    return {
      for (final e in episodes)
        e.row.infoHash: e.episode != null && library.has(e.episode!)
            ? MoEpisodeLocal.inLibrary
            : hashes.contains(e.row.infoHash) || (e.episode != null && qbitEps.contains(e.episode))
                ? MoEpisodeLocal.inQbit
                : added.contains(e.row.infoHash)
                    ? MoEpisodeLocal.downloaded
                    : MoEpisodeLocal.none,
    };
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
