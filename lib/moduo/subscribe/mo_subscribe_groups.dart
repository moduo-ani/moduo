import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart' show moFormatEpisodeNumber;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_shows.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart' show moRuleStale;

// 订阅框「字幕组」那一列：一个组一行，勾上就是订。

abstract final class MoSubGroupText {
  static const mikan = '蜜柑计划';
  static String upTo(double n) => '更新到第 ${moFormatEpisodeNumber(n)} 集';
  static String noResolution(String r) => '没有 $r';
  static String feeds(int n) => '$n 个订阅源';

  static String stopped(String why) => '$why，自动下载已停';
  static String stoppedResume(String why) => '$why，自动下载已停，保存后继续';
  static String local(String names) => '$names${RegExp(r'[A-Za-z]$').hasMatch(names) ? ' ' : ''}的新集要由本机定时检查，现在关着';
  static const thisFeed = '这个订阅源';
  static const pastedFeed = '粘贴的订阅源';
}

/// 一个字幕组。
@immutable
class MoSubGroupRow {
  const MoSubGroupRow({
    required this.key,
    required this.name,
    required this.source,
    this.site = '',
    this.sub,
    this.group,
    this.removed = false,
    this.entries = const [],
  });

  final String key;
  final String name;

  /// 从哪里来：「蜜柑计划」「动漫花园」，粘贴的写订阅源的名字。
  final String source;

  /// `mikan`、`dmhy`、`acgrip`；粘贴的是空串。
  final String site;

  /// 已经订着它的那条。
  final MoSubscription? sub;

  /// 在「片源」里查到的。
  final MoVersionGroup? group;

  /// 订阅源删掉了。
  final bool removed;
  final List<MoFeedEntry> entries;

  bool get pasted => site.isEmpty;

  /// 没有组名、不分组的那一行「不限」。
  bool get any => name == MoSubShowText.anyGroup;

  MoSubGroupRow found(MoVersionGroup group, List<MoFeedEntry> more) {
    final seen = {for (final e in entries) e.item.keyHash};
    return MoSubGroupRow(
      key: key,
      // 以前从联名所在的那个组订的，挂到联名那张卡下以后写联名的名字。
      name: group.joint ? group.name : name,
      source: source,
      site: site,
      sub: sub,
      group: group,
      removed: removed,
      // 订阅源里的在前：同一条照订阅源里的记，自动下载认得出是它。
      entries: [...entries, for (final e in more) if (seen.add(e.item.keyHash)) e],
    );
  }

  /// 右边的灰字：「蜜柑计划 · 更新到第 8 集」；选了分辨率、这个组没有的写「没有 1080p」。
  String note(String? resolution) {
    if (removed) return '$source · ${MoSubShowText.feedRemoved}';
    if (entries.isEmpty) return source;
    var has = false;
    double? latest;
    for (final e in entries) {
      if (resolution != null && e.resolution?.toLowerCase() != resolution.toLowerCase()) continue;
      has = true;
      final n = e.release.episodeEnd ?? e.release.episode ?? moBatchRange(e.release, e.item.title)?.to;
      if (n != null && (latest == null || n > latest)) latest = n;
    }
    if (!has) return '$source · ${MoSubGroupText.noResolution(resolution!)}';
    return latest == null ? source : '$source · ${MoSubGroupText.upTo(latest)}';
  }
}

/// 联名那张卡在订阅框里的一行的键：它所在的蜜柑组的订阅源键加上联名。
String moJointRowKey(String siteKey, String name) => '$siteKey|${moGroupKeyOfName(name)}';

/// 订着的一条是哪几个组：从番剧页订的一条一个组；粘贴的一条可以有几个，没选组的（不限）列出订阅源里有的，全算勾着。
/// [off] 是这个订阅源里这部番还有的别的组，没订。
({List<MoSubGroupRow> on, List<MoSubGroupRow> off}) moSubRowsOf(MoSubscription s, MoSubscriptions subs) {
  final r = s.rule;
  final feeds = subs.feeds;
  final feed = [for (final id in r.feedIds) feeds.anyFeed(id)].nonNulls.firstOrNull;
  final removed = feeds.loaded && moRuleStale(r, feeds);
  final entries = [for (final e in subs.entriesForRule(r)) e.entry];
  if (r.feedScoped) {
    final name = r.groups.isNotEmpty ? r.groups.join('、') : (feed?.siteName ?? '');
    final key = feed?.siteKey ?? 'sub:${s.id}';
    return (
      on: [
        MoSubGroupRow(
          // 联名那张卡订的和它所在的组共用一个订阅源：键里带上联名。
          key: r.feedGroups ? moJointRowKey(key, name) : key,
          name: name.isEmpty ? MoSubShowText.anyGroup : name,
          source: MoSubGroupText.mikan,
          site: 'mikan',
          sub: s,
          removed: removed,
          entries: entries,
        ),
      ],
      off: const [],
    );
  }
  if (r.subjectScoped) {
    final site = MoReleaseSite.byOrigin(feed?.origin) ?? MoReleaseSite.dmhy;
    final mine = moRelevantEntries(r, entries, null);
    MoSubGroupRow row(String name, List<MoFeedEntry> list) =>
        MoSubGroupRow(key: '${site.id}:${moSiteNorm(name)}', name: name, source: site.label, site: site.id, sub: s, removed: removed, entries: list);
    return (
      on: [
        if (r.groups.isEmpty) row(MoSubShowText.anyGroup, mine),
        for (final name in {for (final g in r.groups) moSiteNorm(g): g}.values)
          row(name, [for (final e in mine) if (moSiteNorm(e.release.groups.join('&')) == moSiteNorm(name)) e]),
      ],
      off: const [],
    );
  }
  final rows = moPastedRows(subs, r.aliases, r.feedIds.toSet(), sub: s, groups: r.groups, removed: removed);
  final names = {for (final g in r.groups) moNormalizeWork(g)};
  // 规则里写了联名里的一个组的，联名也算进去（以前就这样，见 `moRuleGroupMatches`），那一行也勾着。
  bool on(MoSubGroupRow x) {
    if (names.isEmpty || names.contains(moNormalizeWork(x.name))) return true;
    final parts = moGroupParts(x.name);
    return parts.length > 1 && parts.any((p) => names.contains(moNormalizeWork(p)));
  }
  return (on: [for (final x in rows) if (on(x)) x], off: [for (final x in rows) if (!on(x)) x]);
}

/// 粘贴的订阅源里这部作品有哪几个组，条目多的在前；[groups] 是规则里写着的，订阅源里没有也列。都没写组名时只有「不限」一行。
List<MoSubGroupRow> moPastedRows(MoSubscriptions subs, List<String> aliases, Set<String> feedIds,
    {MoSubscription? sub, List<String> groups = const [], bool removed = false}) {
  final entries = moWorkEntries(subs, aliases);
  final by = <String, List<MoFeedEntry>>{for (final g in groups) g: []};
  for (final (:entry, :feedId) in entries) {
    // 联名单独一行（「喵萌奶茶屋 & LoliHouse」），不挂在第一个组下面。
    final g = entry.groupName;
    if (g == null) continue;
    final name = by.keys.where((k) => moNormalizeWork(k) == moNormalizeWork(g)).firstOrNull ?? g;
    final list = by[name] ??= [];
    if (feedIds.contains(feedId)) list.add(entry);
  }
  final titles = moFeedTitles([for (final v in subs.feeds.feeds) v.feed]);
  final source = feedIds.length == 1 ? (titles[feedIds.single] ?? MoSubGroupText.feeds(1)) : MoSubGroupText.feeds(feedIds.length);
  MoSubGroupRow row(String name, List<MoFeedEntry> list) =>
      MoSubGroupRow(key: 'feed:${sub?.id ?? ''}:$name', name: name, source: source, sub: sub, removed: removed, entries: list);
  if (by.isEmpty) return [row(MoSubShowText.anyGroup, [for (final (:entry, :feedId) in entries) if (feedIds.contains(feedId)) entry])];
  final names = by.keys.toList();
  final order = {for (final (i, n) in names.indexed) n: i};
  names.sort((a, b) {
    final d = by[b]!.length - by[a]!.length;
    return d != 0 ? d : order[a]! - order[b]!;
  });
  return [for (final n in names) row(n, by[n]!)];
}

/// 这部作品在各订阅源里的条目；几个订阅源里都有的同一条只算一次。
List<({MoFeedEntry entry, String feedId})> moWorkEntries(MoSubscriptions subs, List<String> aliases) {
  final want = {for (final a in aliases) moNormalizeWork(a)};
  final seen = <String>{};
  return [
    for (final v in subs.feeds.feeds)
      for (final g in v.groups)
        for (final e in g.entries)
          // 老订阅的别名是按旧的解析结果存的：几种写法有一个对得上就算。
          if (e.titleKeys.any(want.contains) && seen.add(e.item.keyHash)) (entry: e, feedId: v.feed.id),
  ];
}

/// 这个组发过几集，合集展开算。页上只列了最近几条的，当它前面的都发过。
int _fullness(MoVersionGroup g) {
  final eps = <double>{};
  for (final r in g.rows) {
    for (final e in r.episodes) {
      final a = e.episode, b = e.episodeEnd;
      if (a == null) continue;
      if (b == null || b <= a || b - a > 2000) {
        eps.add(a);
      } else {
        for (var n = a; n <= b; n++) {
          eps.add(n);
        }
      }
    }
  }
  final last = eps.fold(0.0, (a, b) => b > a ? b : a).floor();
  return g.hasMore && last > eps.length ? last : eps.length;
}

/// 新订阅默认勾的那个组：发得最全的；一样全的，排在前面的。
MoVersionGroup? moFullestGroup(List<MoVersionGroup> groups) {
  MoVersionGroup? best;
  var most = -1;
  for (final g in groups) {
    final n = _fullness(g);
    if (n > most) {
      best = g;
      most = n;
    }
  }
  return best;
}

/// 这个组集数最多的那一种规格；一样多的，排在前面的（分辨率高的）。
MoVersionRow? moFullestRow(MoVersionGroup g) {
  final rows = [for (final r in g.rows) if (!r.batch) r];
  MoVersionRow? best;
  for (final r in rows.isEmpty ? g.rows : rows) {
    if (best == null || r.episodes.length > best.episodes.length) best = r;
  }
  return best;
}

/// 订阅框最上面那一条黄底：哪几个组停了、为什么。
///
/// 全停了、原因又一样的只写原因；别的一个组一行，前面写组名。还有组在跑的写「保存后继续」。
List<String> moSubStopLines(List<MoSubscription> subs, MoFeeds feeds, {required int cap}) {
  String? why(MoSubscription s) {
    if (feeds.loaded && moRuleStale(s.rule, feeds)) return MoSubShowText.feedRemoved;
    if (s.rule.auto || s.rule.pausedReason == null) return null;
    return MoAutoText.pausedReason(s.rule.pausedReason, cap);
  }

  final stopped = [for (final s in subs) if (why(s) case final w?) (s, w)];
  if (stopped.isEmpty) return const [];
  if (stopped.length == subs.length && {for (final (_, w) in stopped) w}.length == 1) return [MoSubGroupText.stopped(stopped.first.$2)];
  final running = subs.any((s) => s.rule.auto);
  return [
    for (final (s, w) in stopped)
      // 粘贴的地址删掉了就没有了，保存也接不上。
      '${MoSubShow.groupOf(s)}：${running && (w != MoSubShowText.feedRemoved || s.rule.siteRule) ? MoSubGroupText.stoppedResume(w) : MoSubGroupText.stopped(w)}',
  ];
}
