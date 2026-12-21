import 'dart:convert';

import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart' show MoReleaseName;

import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';

/// 追番（`follows` 表）：只记「在追哪部作品」，以 Bangumi 条目为键，账号阶段同步这张表。
/// 联网识别关着、媒体库里也认不得时 [subjectId]
/// 可以先空着，只有 [title]。
class MoFollow {
  const MoFollow({
    required this.id,
    this.subjectId,
    required this.title,
    this.status = 'watching',
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
  });

  final String id;
  final int? subjectId;
  final String title;

  /// `watching` / `paused` / `done`。
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool deleted;

  Map<String, Object?> toRow() => {
        'id': id,
        'subject_id': subjectId,
        'title': title,
        'status': status,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
      };

  static MoFollow fromRow(Map<String, Object?> r) => MoFollow(
        id: r['id']! as String,
        subjectId: r['subject_id'] as int?,
        title: (r['title'] as String?) ?? '',
        status: (r['status'] as String?) ?? 'watching',
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at']! as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at']! as int),
        deleted: r['deleted'] == 1,
      );

  MoFollow copyWith({int? subjectId, bool clearSubject = false, String? title, DateTime? updatedAt, bool? deleted}) =>
      MoFollow(
        id: id,
        subjectId: clearSubject ? null : (subjectId ?? this.subjectId),
        title: title ?? this.title,
        status: status,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deleted: deleted ?? this.deleted,
      );
}

/// 下载规则（`rules` 表）：只在这台电脑上，不同步（订阅源可能带密钥，各台电脑的盘也不同）。
class MoRule {
  const MoRule({
    required this.id,
    required this.followId,
    this.feedIds = const [],
    this.aliases = const [],
    this.groups = const [],
    this.resolutions = const [],
    this.subtitleLangs = const [],
    this.mustContain = const [],
    this.mustNot = const [],
    this.versionPrefs = MoVersionPrefs.none,
    this.strictVersions = false,
    this.savePath = '',
    this.auto = false,
    this.autoSince,
    this.totalCap = defaultTotalCap,
    this.addedCount = 0,
    this.pausedReason,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
    this.feedScoped = false,
    this.subjectScoped = false,
    this.feedGroups = false,
  });

  /// 累计上限默认 30（一季 12–13 集加版本和特别篇的余量）。
  static const defaultTotalCap = 30;

  final String id;
  final String followId;

  /// 从哪几个订阅源里找。
  final List<String> feedIds;

  /// 订阅源里这部作品的名字（解析出来的作品名，可以有几个）。
  final List<String> aliases;

  /// 只要这些字幕组；空表示不限。
  final List<String> groups;

  /// 只要这些分辨率；空表示不限。
  final List<String> resolutions;

  /// 字幕语言标签里至少有一个；空表示不限。
  final List<String> subtitleLangs;
  final List<String> mustContain;
  final List<String> mustNot;

  /// 版本偏好：编码、简繁、字幕封装；空着是不限。
  final MoVersionPrefs versionPrefs;

  /// 「只要选中的版本，没有就不下」：开着时不合偏好的一律不下；关着时偏好只在同一集
  /// 有几个版本时用来挑，自动下载遇到只有不合偏好的版本先等一段时间（[MoAutoSettings.preferWait]）。
  final bool strictVersions;

  /// qBittorrent 那台机器上的保存位置；空表示用 qBittorrent 的默认保存位置。
  final String savePath;

  /// 自动下载。
  final bool auto;
  final DateTime? autoSince;

  /// 累计上限，一部番一份：同一部番的几条订阅上写的是同一个数（见 `MoSubscriptions.limitOf`）。
  final int totalCap;

  /// 这一条自动添加了几个任务；和上限比的是同一部番的几条加起来的。
  final int addedCount;
  final String? pausedReason;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool deleted;

  /// 按订阅源认（从找番建的订阅）：订阅源本身就是「这部番 × 这个字幕组」，里面的条目都算这部番、
  /// 这个组，不比作品名和字幕组；集数、版本签名、合集、v2 照旧从标题里取。
  final bool feedScoped;

  /// 按番剧认（从番剧页订的动漫花园、ACG.RIP 的组，`feed_scoped` 存 2）：订阅源是这个站搜这部番的
  /// RSS，里面可能有续作、剧场版、别的作品，所以照番剧页版本表同一套筛选（作品名 [aliases]、季号、集数范围、剧场版，
  /// 见 `MoSubjectNames`）认是不是这部番，字幕组从标题认、要对上 [groups]。订阅能匹配到的 = 番剧页那个组里列出来的。
  final bool subjectScoped;

  /// 按订阅源认、再按标题里的组筛（`feed_scoped` 存 3）：从联名那张卡（`喵萌奶茶屋 & LoliHouse`）订的，订阅源是它所在的
  /// 蜜柑组的 RSS，里面还可能有这个组单独发的、和别的组联名的，只要标题里的组和 [groups] 一样的（[moGroupKey]）。
  /// 只在 [feedScoped] 时有意义。旧版本把 3 当成粘贴的订阅源。
  final bool feedGroups;

  /// 从找番建的订阅（蜜柑的，或者别的资源站的）。
  bool get siteRule => feedScoped || subjectScoped;

  static String _j(List<String> v) => jsonEncode(v);

  /// 版本偏好；还没存过、但以前选过「字幕语言」的，把它搬到「简繁」上。
  static MoVersionPrefs _prefsOf(Map<String, Object?> r) {
    final stored = MoVersionPrefs.fromJson(r['version_prefs']);
    if (!stored.isEmpty) return stored;
    final legacy = moScriptOfTags(_l(r['subtitle_langs']));
    return legacy == null ? stored : MoVersionPrefs(script: legacy);
  }
  static List<String> _l(Object? v) {
    if (v is! String || v.isEmpty) return const [];
    try {
      return [for (final x in jsonDecode(v) as List) '$x'];
    } catch (_) {
      return const [];
    }
  }

  Map<String, Object?> toRow() => {
        'id': id,
        'follow_id': followId,
        'feed_ids': _j(feedIds),
        'aliases': _j(aliases),
        'groups': _j(groups),
        'resolutions': _j(resolutions),
        'subtitle_langs': _j(subtitleLangs),
        'must_contain': _j(mustContain),
        'must_not': _j(mustNot),
        'version_prefs': versionPrefs.toJson(),
        'strict_versions': strictVersions ? 1 : 0,
        'save_path': savePath,
        'auto': auto ? 1 : 0,
        'auto_since': autoSince?.millisecondsSinceEpoch,
        'total_cap': totalCap,
        'added_count': addedCount,
        'paused_reason': pausedReason,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
        // 关着时不写（用默认值）：旧版本的表里没有这一列。
        if (feedScoped) 'feed_scoped': feedGroups ? 3 : 1 else if (subjectScoped) 'feed_scoped': 2,
      };

  static MoRule fromRow(Map<String, Object?> r) => MoRule(
        id: r['id']! as String,
        followId: r['follow_id']! as String,
        feedIds: _l(r['feed_ids']),
        aliases: _l(r['aliases']),
        groups: _l(r['groups']),
        resolutions: _l(r['resolutions']),
        subtitleLangs: _l(r['subtitle_langs']),
        mustContain: _l(r['must_contain']),
        mustNot: _l(r['must_not']),
        versionPrefs: _prefsOf(r),
        strictVersions: r['strict_versions'] == 1,
        savePath: (r['save_path'] as String?) ?? '',
        auto: r['auto'] == 1,
        autoSince: r['auto_since'] is int ? DateTime.fromMillisecondsSinceEpoch(r['auto_since']! as int) : null,
        totalCap: (r['total_cap'] as int?) ?? defaultTotalCap,
        addedCount: (r['added_count'] as int?) ?? 0,
        pausedReason: r['paused_reason'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at']! as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at']! as int),
        deleted: r['deleted'] == 1,
        feedScoped: r['feed_scoped'] == 1 || r['feed_scoped'] == 3,
        subjectScoped: r['feed_scoped'] == 2,
        feedGroups: r['feed_scoped'] == 3,
      );

  MoRule copyWith({
    List<String>? feedIds,
    List<String>? aliases,
    List<String>? groups,
    List<String>? resolutions,
    List<String>? subtitleLangs,
    List<String>? mustContain,
    List<String>? mustNot,
    MoVersionPrefs? versionPrefs,
    bool? strictVersions,
    String? savePath,
    bool? auto,
    DateTime? autoSince,
    int? totalCap,
    int? addedCount,
    String? pausedReason,
    bool clearPausedReason = false,
    DateTime? updatedAt,
    bool? deleted,
  }) =>
      MoRule(
        id: id,
        followId: followId,
        feedIds: feedIds ?? this.feedIds,
        aliases: aliases ?? this.aliases,
        groups: groups ?? this.groups,
        resolutions: resolutions ?? this.resolutions,
        subtitleLangs: subtitleLangs ?? this.subtitleLangs,
        mustContain: mustContain ?? this.mustContain,
        mustNot: mustNot ?? this.mustNot,
        versionPrefs: versionPrefs ?? this.versionPrefs,
        strictVersions: strictVersions ?? this.strictVersions,
        savePath: savePath ?? this.savePath,
        auto: auto ?? this.auto,
        autoSince: autoSince ?? this.autoSince,
        totalCap: totalCap ?? this.totalCap,
        addedCount: addedCount ?? this.addedCount,
        pausedReason: clearPausedReason ? null : pausedReason ?? this.pausedReason,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deleted: deleted ?? this.deleted,
        feedScoped: feedScoped,
        subjectScoped: subjectScoped,
        feedGroups: feedGroups,
      );
}

/// 界面上的一条订阅：追番 + 这台电脑上的一条下载规则。
class MoSubscription {
  const MoSubscription({required this.follow, required this.rule});
  final MoFollow follow;
  final MoRule rule;
  String get id => rule.id;
}

/// 记录（`items` 表的一行）：只存哈希和解析结果，不存地址（地址可能带密钥）。
class MoItemRecord {
  const MoItemRecord({
    required this.feedId,
    required this.keyHash,
    required this.title,
    this.published,
    this.size,
    this.infoHash,
    this.work,
    this.episode,
    this.episodeEnd,
    this.group,
    this.resolution,
    this.version,
    this.ruleId,
    required this.state,
    this.reason,
    required this.seenAt,
    this.actedAt,
    this.confirmedAt,
  });

  final String feedId;
  final String keyHash;
  final String title;
  final DateTime? published;
  final int? size;
  final String? infoHash;
  final String? work;
  final double? episode;
  final double? episodeEnd;
  final String? group;
  final String? resolution;
  final int? version;
  final String? ruleId;

  /// `added`（加了）/ `skipped`（跳过了）。
  final String state;

  /// 加的方式（`manual`，自动下载加 `auto`）或跳过的原因（[MoSkipReason] 的名字）。
  final String? reason;
  final DateTime seenAt;
  final DateTime? actedAt;

  /// 第一次在 qBittorrent 里按 infohash 看到这个任务的时间（加完核实用）。看到过、
  /// 后来没了，是用户自己删的，照旧算下过；一直没看到，是「交给了 qBittorrent 但里面没有」。
  final DateTime? confirmedAt;

  static MoItemRecord fromEntry(MoFeedEntry e, String feedId,
          {required String state, String? reason, String? ruleId, required DateTime now, String? infoHash}) =>
      MoItemRecord(
        feedId: feedId,
        keyHash: e.item.keyHash,
        title: e.item.title,
        published: e.item.published,
        size: e.item.size,
        infoHash: infoHash ?? e.item.infoHash,
        work: e.release.title,
        episode: e.episode,
        episodeEnd: e.release.episodeEnd,
        group: e.group,
        resolution: e.resolution,
        version: e.release.version,
        ruleId: ruleId,
        state: state,
        reason: reason,
        seenAt: now,
        actedAt: now,
      );

  Map<String, Object?> toRow() => {
        'feed_id': feedId,
        'key_hash': keyHash,
        'title': title,
        'published': published?.millisecondsSinceEpoch,
        'size': size,
        'info_hash': infoHash,
        'work': work,
        'episode': episode,
        'episode_end': episodeEnd,
        'grp': group,
        'resolution': resolution,
        'version': version,
        'rule_id': ruleId,
        'state': state,
        'reason': reason,
        'seen_at': seenAt.millisecondsSinceEpoch,
        'acted_at': actedAt?.millisecondsSinceEpoch,
        'confirmed_at': confirmedAt?.millisecondsSinceEpoch,
      };

  static DateTime? _t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;

  static MoItemRecord fromRow(Map<String, Object?> r) => MoItemRecord(
        feedId: r['feed_id']! as String,
        keyHash: r['key_hash']! as String,
        title: r['title']! as String,
        published: _t(r['published']),
        size: r['size'] as int?,
        infoHash: r['info_hash'] as String?,
        work: r['work'] as String?,
        episode: (r['episode'] as num?)?.toDouble(),
        episodeEnd: (r['episode_end'] as num?)?.toDouble(),
        group: r['grp'] as String?,
        resolution: r['resolution'] as String?,
        version: r['version'] as int?,
        ruleId: r['rule_id'] as String?,
        state: r['state']! as String,
        reason: r['reason'] as String?,
        seenAt: _t(r['seen_at'])!,
        actedAt: _t(r['acted_at']),
        confirmedAt: _t(r['confirmed_at']),
      );
}

/// 加了任务的记录现在怎么样（加完核实，按 infohash 对 qBittorrent 的任务）。
enum MoAddedState {
  /// 刚加，还在等 qBittorrent 的列表里出现。
  pending,

  /// qBittorrent 里有这个任务。
  inQbit,

  /// 加进去很久了还没动（[moStuckAfter] 以上，没下完、没有速度）。
  stuck,

  /// 交给了 qBittorrent，但里面一直没有（[moMissingAfter] 以后还查不到，也从没看到过）。
  missing,

  /// 以前在 qBittorrent 里看到过，现在没了：用户自己删的，照旧算下过。
  removed,

  /// 核实不了（没有 infohash、连不上 qBittorrent、不是加了任务的记录）。
  unknown,
}

/// 加了多久还查不到算「里面没有」。
const moMissingAfter = Duration(minutes: 10);

/// 加了多久还没动算「很久没动」。
const moStuckAfter = Duration(days: 3);

MoAddedState moAddedStateOf(
  MoItemRecord r, {
  required Map<String, MoQbitTorrent> byHash,
  required bool connected,
  required DateTime now,
}) {
  final hash = r.infoHash?.toLowerCase();
  if (r.state != 'added' || hash == null || hash.isEmpty) return MoAddedState.unknown;
  final at = r.actedAt ?? r.seenAt;
  final t = byHash[hash];
  if (t != null) {
    final stalled = !t.finished &&
        t.status == MoQbitStatus.downloading &&
        t.dlspeed == 0 &&
        (t.state == 'stalledDL' || t.waitingMetadata);
    return stalled && now.difference(at) >= moStuckAfter ? MoAddedState.stuck : MoAddedState.inQbit;
  }
  if (r.confirmedAt != null) return MoAddedState.removed;
  if (!connected) return MoAddedState.unknown;
  return now.difference(at) >= moMissingAfter ? MoAddedState.missing : MoAddedState.pending;
}

/// 试运行里一条为什么会跳过。
enum MoSkipReason {
  /// 不合规则（字幕组、分辨率、字幕语言、关键词；合集；认不出集号）。
  notMatching,

  /// 媒体库里已经有这一集。
  inLibrary,

  /// 追番记录里这一集看过了。
  watched,

  /// qBittorrent 里已经有这个种子。
  inQbit,

  /// 摩多以前加过这一条（任务可能已经删了）。
  alreadyAdded,

  /// 同一集已经有别的版本（先到先下，不动已有的任务和文件）。
  otherVersion,

  /// v2 修正版：默认不自动下，只标出来。
  v2,

  /// 没有磁链也没有种子地址。
  noLink,

  /// 以前同一集有几个版本、分不出时停下来等用户挑；现在下先出的，只有以前的记录里还有。
  needsPick,

  /// 自动下载：到的这条不合版本偏好，等合偏好的版本来（[MoRuleCheck.waitUntil]）。
  waitingPreferred,

  /// 同一部番的另一条订阅已经下了这一集（同一部番去重）；[MoRuleCheck.detail] 是那条订阅的规则 id。
  otherSubscription,
}

/// 试运行里的一条：会加，或者跳过和原因。
class MoRuleCheck {
  const MoRuleCheck({required this.entry, this.skip, this.detail, this.waitUntil, this.firstOut});
  final MoFeedEntry entry;
  final MoSkipReason? skip;

  /// 不合规则时具体是哪一项（`group` / `resolution` / `subtitle` / `codec` / `bitDepth` / `script` /
  /// `pack` / `mustContain:词` / `mustNot:词` / `batch` / `noEpisode`）。
  final String? detail;

  /// 「在等偏好版本」时等到什么时候。
  final DateTime? waitUntil;

  /// 这一集最早那一版的发布时间（要下的是修正版时，和 [entry] 自己的不一样）。
  final DateTime? firstOut;

  /// 这一集是什么时候出的。自动下载按它判断是不是打开以后出的：打开以前就出了的旧集，不因为补了修正版又去下。
  DateTime? get outAt => firstOut ?? entry.item.published;
  bool get willAdd => skip == null;

  /// 别的都合规则，只因为是合集不自动加；用户可以自己勾上整包下。
  bool get isBatch => skip == MoSkipReason.notMatching && detail == 'batch';
}

/// 媒体库里这部番已有的集（比章节），和追番记录里看过的集。
///
/// 订阅源里的集号先用条目的章节缓存换成章节（等于 `ep` 的那一章，没有再找等于 `sort` 的），再和库里
/// 文件对上的章节（`files.episode_id`）比；这样「第二季接着编号的 - 25」和「从 1 编号的 - 01」能对上。
/// 没有章节缓存、库里文件没有章节、或者集号对不上任何一章时，退回原来的数字比较。显示照旧写文件里的数。
class MoLibraryEpisodes {
  const MoLibraryEpisodes({this.numbers = const {}, this.episodeIds = const {}, this.chapters, this.watchedIds = const {}, this.peers});

  /// 库里文件名里的集号。
  final Set<double> numbers;

  /// 库里文件对上的章节 id。
  final Set<int> episodeIds;
  final List<MoBgmEpisode>? chapters;

  /// 看过的章节 id。
  final Set<int> watchedIds;

  /// 另一台摩多上有的。和这台的分开比：一边的文件没对上章节时，不影响另一边。
  final MoLibraryEpisodes? peers;

  static const empty = MoLibraryEpisodes();

  /// 这一集看过没有。没有章节缓存、集号对不上任何一章时当没看过：第二季接着编号的番不能拿数字直接比。
  bool watched(double n) {
    final ch = chapters;
    return ch != null && watchedIds.isNotEmpty && watchedIds.contains(moChapterOf(ch, n));
  }

  bool has(double n) => _has(n) || (peers?.has(n) ?? false);

  bool _has(double n) {
    final ch = chapters;
    if (ch != null && episodeIds.isNotEmpty) {
      final id = moChapterOf(ch, n);
      if (id != null) return episodeIds.contains(id);
    }
    return numbers.contains(n);
  }
}

/// 集号对哪一章：先找本篇里 `ep` 等于它的，没有再找 `sort` 等于它的；都没有时 null。
int? moChapterOf(List<MoBgmEpisode> chapters, double n) {
  final main = [for (final e in chapters) if (e.isMain) e];
  for (final e in main) {
    if (e.ep == n) return e.id;
  }
  for (final e in main) {
    if (e.sort == n) return e.id;
  }
  return null;
}

/// 按番剧认的规则的筛选（[MoRule.subjectScoped]）：名字是规则的别名（建订阅时存的中文名、原名），集数范围用章节
/// 缓存里本篇的 sort，没有章节时第 1 季退到 1 到本篇集数（和番剧页一样，见 `MoSubjectNames`）。
MoSubjectNames moSubjectNamesOfRule(MoRule rule, List<MoBgmEpisode>? chapters) {
  final main = [for (final e in chapters ?? const <MoBgmEpisode>[]) if (e.isMain) e.sort]..sort();
  return MoSubjectNames.of(rule.aliases, episodes: main.isEmpty ? null : (main.first, main.last));
}

/// 订阅源条目当成资源站的发布（筛选用；花园的分类在 `category` 里）。
MoSiteRelease moSiteReleaseOfEntry(MoFeedEntry e) =>
    MoSiteRelease(site: MoReleaseSite.dmhy, title: e.item.title, category: e.item.category, published: e.item.published);

/// 作品名归一（比对别名用）。
String moNormalizeWork(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// 订阅源里属于这条规则那部番的条目（不看字幕组和规格）。
///
/// 按订阅源认的：订阅源里的条目都算（订阅源本身就是这部番 × 这个字幕组，标题里的作品名常常不一致）。
/// 按番剧认的（别的资源站）：和番剧页版本表同一套筛选。
List<MoFeedEntry> moRelevantEntries(MoRule rule, List<MoFeedEntry> entries, List<MoBgmEpisode>? chapters) {
  if (rule.feedScoped) return [...entries];
  if (rule.subjectScoped) {
    final subject = moSubjectNamesOfRule(rule, chapters);
    return [for (final e in entries) if (subject.matches(moSiteReleaseOfEntry(e))) e];
  }
  final aliases = {for (final a in rule.aliases) moNormalizeWork(a)};
  return [for (final e in entries) if (e.titleKeys.any(aliases.contains)) e];
}

/// 条目是不是规则要的字幕组发的；规则没选组时都算。
bool moRuleGroupMatches(MoRule rule, MoReleaseName r) {
  if (rule.groups.isEmpty) return true;
  final key = moGroupKey(r.groups);
  if (rule.subjectScoped) {
    // 组名从标题认：`[喵萌奶茶屋&LoliHouse]` 和规则里的「喵萌奶茶屋 & LoliHouse」一样（繁简、大小写、标点、别名不算）。
    final mine = moSiteNorm(r.groups.join('&'));
    return mine.isNotEmpty && rule.groups.any((w) => moSiteNorm(w) == mine || (key.isNotEmpty && moGroupKeyOfName(w) == key));
  }
  // 从联名那张卡订的：标题里的组要整个对上（这个组单独发的、和别的组联名的都不要）。
  if (rule.feedScoped) return !rule.feedGroups || (key.isNotEmpty && rule.groups.any((w) => moGroupKeyOfName(w) == key));
  // 粘贴的：联名里有一个组对上就算（以前就这样）；规则里写的是联名（「喵萌奶茶屋 & LoliHouse」）的，整个对上也算。
  return r.groups.any((g) => rule.groups.any((w) => moNormalizeWork(w) == moNormalizeWork(g))) ||
      (r.groups.length > 1 && rule.groups.any((w) => moGroupKeyOfName(w) == key));
}

/// 用规则检查订阅源里的条目（试运行）。只看作品名在 [MoRule.aliases] 里的条目，别的作品不列。
///
/// 顺序：不合规则 → 没有链接 → qBittorrent 里已有这个种子 → 摩多加过这一条 → 媒体库已有这一集
/// → 同一集已有别的版本（qBittorrent 里同条目同一集、摩多加过同一集，或这一批里更早发布的）→ 这一集看过了。
/// 同一集只留一条：有合版本偏好的就在里面挑，再挑最早发布的（先到先下）；别的写「同一集已有别的版本」，是 v2 的写「v2」。都还没下、
/// 同一个版本又出了修正版的，直接要修正版号最高的那条。
/// 集号用文件里的数。结果按集号从大到小、同一集按发布时间从新到旧排。
List<MoRuleCheck> moEvaluateRule(
  MoRule rule,
  List<MoFeedEntry> entries, {
  Set<String> qbitHashes = const {},
  Set<double> qbitEpisodes = const {},
  Set<double> libraryEpisodes = const {},
  MoLibraryEpisodes? library,
  Set<double> addedEpisodes = const {},
  Set<String> addedKeys = const {},
  Map<double, String> otherEpisodes = const {},
  DateTime? autoNow,
  Duration preferWait = const Duration(hours: 2),
}) {
  final relevant = moRelevantEntries(rule, entries, library?.chapters);
  bool inLibrary(double ep) => library?.has(ep) ?? libraryEpisodes.contains(ep);
  final out = <MoRuleCheck>[];
  final candidates = <MoFeedEntry>[];
  for (final e in relevant) {
    final detail = _mismatch(rule, e);
    if (detail != null) {
      out.add(MoRuleCheck(entry: e, skip: MoSkipReason.notMatching, detail: detail));
      continue;
    }
    if (e.item.downloadUrl == null) {
      out.add(MoRuleCheck(entry: e, skip: MoSkipReason.noLink));
      continue;
    }
    if (e.item.infoHash != null && qbitHashes.contains(e.item.infoHash)) {
      out.add(MoRuleCheck(entry: e, skip: MoSkipReason.inQbit));
      continue;
    }
    if (addedKeys.contains(e.item.keyHash)) {
      out.add(MoRuleCheck(entry: e, skip: MoSkipReason.alreadyAdded));
      continue;
    }
    candidates.add(e);
  }
  // 先到先下：按发布时间从早到晚，同一集第一条会加。
  candidates.sort((a, b) {
    final pa = a.item.published, pb = b.item.published;
    if (pa != null && pb != null) return pa.compareTo(pb);
    if (pa != null) return -1;
    if (pb != null) return 1;
    return 0;
  });
  // 按集分组（集的先后按这一集最早那条的发布时间）。
  final byEp = <double, List<MoFeedEntry>>{};
  for (final e in candidates) {
    (byEp[e.release.episode!] ??= []).add(e);
  }
  for (final MapEntry(key: ep, value: list) in byEp.entries) {
    final other = otherEpisodes[ep];
    final exists = inLibrary(ep) || qbitEpisodes.contains(ep) || addedEpisodes.contains(ep) || other != null;
    if (exists) {
      for (final e in list) {
        final isV2 = (e.release.version ?? 1) >= 2;
        if (inLibrary(ep) && !isV2) {
          out.add(MoRuleCheck(entry: e, skip: MoSkipReason.inLibrary));
        } else if (isV2) {
          out.add(MoRuleCheck(entry: e, skip: MoSkipReason.v2));
        } else if (other != null && !addedEpisodes.contains(ep)) {
          // 同一部番的另一条订阅下过这一集（它加的任务也会让 qbitEpisodes 里有这一集，这里先说明是谁下的）。
          out.add(MoRuleCheck(entry: e, skip: MoSkipReason.otherSubscription, detail: other));
        } else {
          out.add(MoRuleCheck(entry: e, skip: MoSkipReason.otherVersion));
        }
      }
      continue;
    }
    if (library?.watched(ep) ?? false) {
      out.addAll([for (final e in list) MoRuleCheck(entry: e, skip: MoSkipReason.watched)]);
      continue;
    }
    // 先出的那个字幕组里有合版本偏好的，就只在合偏好的里挑；一个都没有才看全部（偏好只在同一集
    // 有几个版本时用来挑）。还有几个的，要先出的那个。
    final prefs = rule.versionPrefs;
    bool preferred(MoFeedEntry e) => prefs.isEmpty || prefs.conflict(MoVersionSig.of(e.release)) == null;
    final group = _groupKey(list.first);
    final all = [for (final e in list) if (_groupKey(e) == group) e];
    final good = [for (final e in all) if (preferred(e)) e];
    final items = good.isNotEmpty ? good : all;
    final chosen = _latestRevision(items);
    final firstOut = items.first.item.published;
    // 自动下载：挑中的不合偏好（这一集还没有合偏好的版本），从这一集第一条发布起先等一段时间；合偏好的
    // 一到就下，不等。手动和试运行不等（[autoNow] 为 null）。
    DateTime? waitUntil;
    if (autoNow != null && !preferred(chosen)) {
      DateTime? first;
      for (final e in list) {
        final p = e.item.published;
        if (p != null && (first == null || p.isBefore(first))) first = p;
      }
      final until = (first ?? autoNow).add(preferWait);
      if (autoNow.isBefore(until)) waitUntil = until;
    }
    for (final e in list) {
      final isV2 = (e.release.version ?? 1) >= 2;
      if (identical(e, chosen) && waitUntil != null) {
        out.add(MoRuleCheck(entry: e, skip: MoSkipReason.waitingPreferred, waitUntil: waitUntil, firstOut: firstOut));
      } else if (identical(e, chosen)) {
        out.add(MoRuleCheck(entry: e, firstOut: firstOut));
      } else {
        out.add(MoRuleCheck(entry: e, skip: isV2 ? MoSkipReason.v2 : MoSkipReason.otherVersion));
      }
    }
  }
  out.sort((a, b) {
    final ea = a.entry.episode, eb = b.entry.episode;
    if (ea != null && eb != null && ea != eb) return eb.compareTo(ea);
    if (ea != null && eb == null) return -1;
    if (ea == null && eb != null) return 1;
    final pa = a.entry.item.published, pb = b.entry.item.published;
    if (pa != null && pb != null) return pb.compareTo(pa);
    return 0;
  });
  return out;
}

/// [items]（从早到晚）里最早那条的最高修正版。分辨率不同、版本对不上的不算同一个版本的修正版。
MoFeedEntry _latestRevision(List<MoFeedEntry> items) {
  final first = items.first;
  final sig = MoVersionSig.of(first.release);
  var best = first;
  for (final e in items.skip(1)) {
    if (e.resolution != first.resolution || MoVersionSig.of(e.release).conflicts(sig)) continue;
    if ((e.release.version ?? 1) > (best.release.version ?? 1)) best = e;
  }
  return best;
}

String? _mismatch(MoRule rule, MoFeedEntry e) {
  final r = e.release;
  final title = e.item.title.toLowerCase();
  if (!moRuleGroupMatches(rule, r)) return 'group';
  if (rule.resolutions.isNotEmpty &&
      (r.resolution == null || !rule.resolutions.any((w) => w.toLowerCase() == r.resolution!.toLowerCase()))) {
    return 'resolution';
  }
  // 「字幕语言」并进了版本偏好里的「简繁」，不再当硬条件。
  if (rule.strictVersions) {
    final versionConflict = rule.versionPrefs.conflict(MoVersionSig.of(r));
    if (versionConflict != null) return versionConflict;
  }
  // 含排除词比缺必须包含的词更能说明问题，先查。
  for (final w in rule.mustNot) {
    if (w.trim().isNotEmpty && title.contains(w.trim().toLowerCase())) return 'mustNot:${w.trim()}';
  }
  for (final w in rule.mustContain) {
    if (w.trim().isNotEmpty && !title.contains(w.trim().toLowerCase())) return 'mustContain:${w.trim()}';
  }
  if (e.isBatch) return 'batch';
  if (r.episode == null) return 'noEpisode';
  return null;
}

String _groupKey(MoFeedEntry e) => [for (final g in e.release.groups) moNormalizeWork(g)].join('&');

/// 一条记录是不是来自这个订阅源条目（界面上「已加」的判断用）。
bool moRecordMatches(MoItemRecord r, MoFeedItem item) => r.keyHash == item.keyHash;
