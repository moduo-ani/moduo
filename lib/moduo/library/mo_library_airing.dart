import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_catalog.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/home/mo_home_catalog.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 概览的今日放送、每日放送页的文字。
abstract final class MoAiringText {
  static const today = '今日放送';
  static const more = '更多';
  static const back = '概览';
  static const none = '今天没有放送';
  static const weekEmpty = '这一周没有要放送的番';
  static const weekEmptyBody = '现在只算在看和想看的番';
  static const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static String weekday(DateTime d) => weekdays[d.weekday - 1];
  static String date(DateTime d) => '${d.month} 月 ${d.day} 日';

  /// 小节标题后面的灰字：「周四 · 11 月 19 日」。
  static String todayNote(DateTime d) => '${weekday(d)} · ${date(d)}';

  /// 页头的灰字：「11 月 19 日 – 25 日」，跨月时「11 月 29 日 – 12 月 5 日」。
  static String range(DateTime a, DateTime b) => a.month == b.month ? '${date(a)} – ${b.day} 日' : '${date(a)} – ${date(b)}';
  static String dayHead(int i, DateTime d) => i == 0 ? '今天 · ${weekday(d)}' : weekday(d);
  static String dayDate(DateTime d, int? n) => n == null ? date(d) : '${date(d)} · $n 部';
  static String ep(double n) => '第 ${n == n.roundToDouble() ? n.toInt() : n} 集';
}

/// 一天里的一部番（今日放送、每日放送页的一张卡）。
@immutable
class MoAiringCard {
  const MoAiringCard({required this.item, this.follow = 0, this.ep});

  /// 卡片画的条目：放送表里有就用放送表的（带海报地址、评分），追的番不在放送表里时用媒体库的名字造一个（海报走本机存的）。
  final MoBgmCatalogItem item;

  /// 在看、想看（`MoCollection.doing` / `wish`）；别的是 0，卡片上不出标。
  final int follow;

  /// 这一天放送的是第几集；不知道时 null（放送表不带集数，只有本机存了剧集的番才知道）。
  final double? ep;

  int get id => item.id;
}

/// 「热度」（条目的收藏人数，没有就用排名）。摩多服务的条目带收藏人数（`collects`）就先按它；官方来源没有，
/// 退回评分人数，一样多时看排名。有收藏人数的排在没有的前面。返回值越小越靠前。
int moAiringHeatCompare(MoBgmCatalogItem a, MoBgmCatalogItem b) {
  final ca = a.collects, cb = b.collects;
  if (ca != null && cb != null && ca != cb) return cb.compareTo(ca);
  if (ca != null && cb == null) return -1;
  if (ca == null && cb != null) return 1;
  final t = b.ratingTotal.compareTo(a.ratingTotal);
  if (t != 0) return t;
  final ra = a.rank, rb = b.rank;
  if (ra != null && rb != null && ra != rb) return ra.compareTo(rb);
  if (ra != null && rb == null) return -1;
  if (ra == null && rb != null) return 1;
  return a.id.compareTo(b.id);
}

/// 今日放送和每日放送里的顺序：在看 → 想看 → 别的番；每一档里按热度。
List<MoAiringCard> moAiringOrder(Iterable<MoAiringCard> cards) {
  int tier(MoAiringCard c) => switch (c.follow) { MoCollection.doing => 0, MoCollection.wish => 1, _ => 2 };
  return cards.toList()
    ..sort((a, b) {
      final t = tier(a).compareTo(tier(b));
      return t != 0 ? t : moAiringHeatCompare(a.item, b.item);
    });
}

bool moIsFollowing(int collection) => collection == MoCollection.doing || collection == MoCollection.wish;

/// 从今天起 [days] 天每天放送的番（第一格是今天），每格已经排好序（[moAiringOrder]）。
///
/// - 追的番（在看、想看）：本机存的剧集里那一天有正片放送，或者放送表里它排在那一天的星期。
/// - [calendar] 是放送表（联网开关开着时）；null 时只算追的番（开关没开不补、不发请求）。
/// - [episodesOf]：本机存着的剧集（追的番有；别的番多半没有，就不写集数）。
List<List<MoAiringCard>> moAiringDays({
  required DateTime now,
  required Iterable<MoSeriesEntry> entries,
  required Map<int, List<MoBgmEpisode>> episodesOf,
  List<MoBgmCatalogItem>? calendar,
  int days = 7,
  Duration? localOffset,
}) {
  final today = moAiringToday(now);
  final offset = localOffset ?? moDebugAirOffset ?? now.timeZoneOffset;
  // 放送表的星期按换算到本地以后的时间算（一天从早上 5 点算起）；没有放送时间的照放送表。
  int weekdayOf(MoBgmCatalogItem i) {
    final w = i.airWeekday;
    if (w == null) return 0;
    final t = i.airTime == null ? null : moLocalAirTime(i.airTime!, offset);
    return t == null ? w : (w - 1 + t.dayShift) % 7 + 1;
  }

  final followed = {for (final e in entries) if (moIsFollowing(e.collection)) e.subjectId: e};
  final byId = {for (final i in calendar ?? const <MoBgmCatalogItem>[]) i.id: i};
  // 每部追的番：哪一天放第几集（本地日期，键是 年*10000+月*100+日）。不为每一集建本地时间的 DateTime：
  // Windows 上本地时间换算很慢，追 45 部、每部十几集时这里要 14 毫秒，概览每次重建都算一遍（缺陷「播放卡顿」返回慢半拍）。
  final epOn = <int, Map<int, double>>{};
  for (final MapEntry(key: id, value: list) in episodesOf.entries) {
    for (final ep in list) {
      if (!ep.isMain) continue;
      final key = moAirDateKey(ep.airdate);
      if (key == null) continue;
      (epOn[id] ??= {})[key] ??= ep.ep ?? ep.sort;
    }
  }
  final out = <List<MoAiringCard>>[];
  for (var i = 0; i < days; i++) {
    final date = DateTime(today.year, today.month, today.day + i);
    final dateKey = date.year * 10000 + date.month * 100 + date.day;
    final cards = <int, MoAiringCard>{};
    for (final e in followed.values) {
      final ep = epOn[e.subjectId]?[dateKey];
      final cal = byId[e.subjectId];
      if (ep == null && (cal == null || weekdayOf(cal) != date.weekday)) continue;
      cards[e.subjectId] = MoAiringCard(
        item: cal ?? MoBgmCatalogItem(id: e.subjectId, name: e.originalName, nameCn: e.name),
        follow: e.collection,
        ep: ep,
      );
    }
    for (final item in calendar ?? const <MoBgmCatalogItem>[]) {
      if (weekdayOf(item) != date.weekday || cards.containsKey(item.id)) continue;
      cards[item.id] = MoAiringCard(item: item, ep: epOn[item.id]?[dateKey]);
    }
    out.add(moAiringOrder(cards.values));
  }
  return out;
}

/// 放送日期（Bangumi 的 airdate，「2026-11-21」）→ 年*10000+月*100+日；不是这个样子的照 [DateTime.tryParse] 取日期部分。
/// 空的、认不出的是 null。
int? moAirDateKey(String airdate) {
  final s = airdate.trim();
  if (s.length == 10 && s.codeUnitAt(4) == 0x2D && s.codeUnitAt(7) == 0x2D) {
    final y = int.tryParse(s.substring(0, 4)), m = int.tryParse(s.substring(5, 7)), d = int.tryParse(s.substring(8, 10));
    if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) return y * 10000 + m * 100 + d;
    return null;
  }
  final t = DateTime.tryParse(s);
  return t == null ? null : t.year * 10000 + t.month * 100 + t.day;
}

/// 「今天」：一天按本地早上 5 点算到第二天 5 点，零点到 5 点之间打开时还是前一天。
DateTime moAiringToday(DateTime now) {
  final d = DateTime(now.year, now.month, now.day);
  return now.hour < moAiringDayStartHour ? DateTime(d.year, d.month, d.day - 1) : d;
}

/// 放送日从本地几点算起。
const moAiringDayStartHour = 5;

/// 概览「今日放送」那一行卡片的第二行（每日放送页不写第二行）：
/// - 知道集数：「第 7 集」，有放送时间时「第 7 集 · 23:30」；
/// - 不知道集数：没有时间照首页每日放送的卡片写「7.8 分 · 12 集」；有时间时只留一段再接时间（第二行只放得下十一二个字）：
///   「7.8 分 · 23:30」，没有评分时「12 集 · 23:30」。
/// 时间换成本地时区，见 [moLocalAirTime]。
String moAiringMeta(MoAiringCard c, {Duration? localOffset}) {
  final ep = c.ep;
  final raw = c.item.airTime;
  final time = raw == null ? null : moLocalAirTime(raw, localOffset ?? moDebugAirOffset ?? DateTime.now().timeZoneOffset)?.text;
  if (ep != null) return time == null ? MoAiringText.ep(ep) : '${MoAiringText.ep(ep)} · $time';
  final item = c.item;
  if (time == null) return MoCatalogUi.cardMeta(item, MoDiscoverText.metaScoreEps(item.score, item.eps));
  final score = item.score;
  final lead = score != null && score > 0 ? '${score.toStringAsFixed(1)} 分' : (item.eps > 0 ? '${item.eps} 集' : '');
  return lead.isEmpty ? time : '$lead · $time';
}

/// 截图测试用：换掉本机时区（截图集照中国大陆 UTC+8 画；测试机的时区不一定是这个）。
@visibleForTesting
Duration? moDebugAirOffset;

/// 放送时间（摩多服务给的日本时间 `HH:MM`，照电视表深夜档写过 24 点，星期是电视表的那一天）换成本地时区：
/// - 一天按本地早上 5 点算到第二天 5 点：零点到 5 点之间放的算前一天，时间写过 24 点（24:30）；
/// - [dayShift] 是换算以后比放送表的星期早几天（-1）、晚几天（+1），归列按它挪；中国大陆换算以后不会跨列。
/// 日本时间是 UTC+9；中国大陆 UTC+8 时减 1 小时（25:30 → 24:30，23:00 → 22:00）。格式不对时 null。
({String text, int dayShift})? moLocalAirTime(String jst, Duration localOffset) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(jst.trim());
  if (m == null) return null;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (min > 59 || h > 47) return null;
  // 电视表的一天从早上 5 点起：万一写成 01:00，也当是那一天的深夜（25:00）。
  if (h < moAiringDayStartHour) h += 24;
  final local = h * 60 + min - 9 * 60 + localOffset.inMinutes;
  const start = moAiringDayStartHour * 60, day = 24 * 60;
  final shift = ((local - start) / day).floor();
  final t = local - shift * day;
  String two(int v) => v.toString().padLeft(2, '0');
  return (text: '${two(t ~/ 60)}:${two(t % 60)}', dayShift: shift);
}

/// 今日放送、每日放送页共用的数据：追的番的剧集（本机存的）和放送表（联网开关开着时，和首页每日放送同一份、同一个缓存）。
class MoAiringSource {
  MoAiringSource({required this.discover, this.episodesOf});

  final MoDiscover discover;

  /// 测试用：换掉读本机剧集的地方。
  final Future<List<MoBgmEpisode>?> Function(int subjectId)? episodesOf;

  MoDiscoverSettings get settings => discover.settings;

  /// 追的番的剧集。只读本机，不发请求。
  Future<Map<int, List<MoBgmEpisode>>> episodes(Iterable<MoSeriesEntry> entries) async {
    final out = <int, List<MoBgmEpisode>>{};
    final read = episodesOf ?? _stored;
    for (final e in entries) {
      if (!moIsFollowing(e.collection)) continue;
      try {
        final list = await read(e.subjectId);
        if (list != null) out[e.subjectId] = list;
      } catch (_) {}
    }
    return out;
  }

  static Future<List<MoBgmEpisode>?> _stored(int subjectId) async => (await MoMetaStore.current?.episodes(subjectId))?.episodes;

  /// 开关是不是开着（没读过设置时先读一次）。
  Future<bool> enabled() async {
    if (!settings.loaded) {
      try {
        await settings.load();
      } catch (_) {}
    }
    return settings.enabled;
  }

  /// 放送表。开关没开时不调用（一个请求都不发），返回 null。
  Future<MoDiscoverResult?> calendar({bool refresh = false}) async {
    if (!await enabled()) return null;
    return discover.calendar(refresh: refresh);
  }
}

/// 放送卡（照目录卡片，没有播放键和进度）：概览「今日放送」那一行用。追的番左上角写「在看」「想看」，第二行
/// [moAiringMeta]。
class MoAiringCardView extends StatelessWidget {
  const MoAiringCardView({super.key, required this.card, required this.posters, required this.onTap});

  final MoAiringCard card;
  final MoDiscoverPosters posters;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MoDiscoverCard(
        key: ValueKey('mo-air-card-${card.id}'),
        item: card.item,
        meta: moAiringMeta(card),
        posters: posters,
        follow: moIsFollowing(card.follow) ? card.follow : 0,
        onTap: onTap,
      );
}

/// 小节标题行尾的「更多」：幽灵小键，字后面一个向右的小箭头，看得见的右边缘对齐内容的右边。
class MoSectionMore extends StatelessWidget {
  const MoSectionMore({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = MoButton(label: MoAiringText.more, trailingIcon: Icons.chevron_right_rounded, kind: MoButtonKind.ghost, small: true, onTap: onTap);
    return Transform.translate(offset: Offset(b.invisibleInset, 0), child: b);
  }
}

/// 整栏页面左上角的「← 概览」（写法照分类浏览页的「← 首页」）。
class MoBackToOverview extends StatelessWidget {
  const MoBackToOverview({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = MoButton(
      key: const ValueKey('mo-lib-back-overview'),
      label: MoAiringText.back,
      icon: Icons.arrow_back_rounded,
      kind: MoButtonKind.ghost,
      small: true,
      onTap: onTap,
    );
    return Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: Offset(-b.invisibleInset, 0), child: b));
  }
}

/// 概览「今日放送」的「更多」进去的那一页：
/// 媒体库右栏，左上角「← 概览」，下面是首页的每日放送（[MoHomeDaily] 的 `page`，同一个组件）。
/// 联网时数据是首页那一份放送表、同一个缓存。开关没开时不出「开启」卡片：照概览的今日放送只列在看和想看的番
/// （本机存的剧集，不发请求），一周都没有时空状态没有按钮。离开再回来回到今天（页面重建）。
class MoLibraryDailyPage extends StatefulWidget {
  const MoLibraryDailyPage({
    super.key,
    required this.discover,
    required this.posters,
    required this.index,
    required this.entries,
    required this.now,
    required this.source,
    required this.onOpen,
    required this.onBack,
    this.onNetworkSettings,
  });

  final MoDiscover discover;
  final MoDiscoverPosters posters;
  final MoSeriesIndex index;
  final List<MoSeriesEntry> entries;
  final DateTime now;
  final MoAiringSource source;
  final ValueChanged<MoBgmCatalogItem> onOpen;
  final VoidCallback onBack;
  final VoidCallback? onNetworkSettings;

  @override
  State<MoLibraryDailyPage> createState() => _MoLibraryDailyPageState();
}

class _MoLibraryDailyPageState extends State<MoLibraryDailyPage> {
  MoDiscoverSettings get _settings => widget.discover.settings;

  /// 开关没开时：在看和想看的番按星期分好（星期几 → 排好的番）；null 是还没读完。
  Map<int, List<MoBgmCatalogItem>>? _local;

  /// 开关没开时卡片的第二行（星期几 → 番 → [moAiringMeta]：「第 7 集」，有放送时间时「第 7 集 · 23:30」）。
  Map<int, Map<int, String>> _localMeta = const {};
  int _localGen = 0;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_changed);
    if (!_settings.loaded) {
      unawaited(_settings.load().catchError((_) {}));
    } else if (!_settings.enabled) {
      unawaited(_loadLocal());
    }
  }

  @override
  void didUpdateWidget(MoLibraryDailyPage old) {
    super.didUpdateWidget(old);
    if (!identical(old.entries, widget.entries) && _settings.loaded && !_settings.enabled) unawaited(_loadLocal());
  }

  @override
  void dispose() {
    _settings.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_settings.loaded && !_settings.enabled && _local == null) unawaited(_loadLocal());
  }

  Future<void> _loadLocal() async {
    final gen = ++_localGen;
    final entries = widget.entries;
    final episodes = await widget.source.episodes(entries);
    if (!mounted || gen != _localGen) return;
    final days = moAiringDays(now: widget.now, entries: entries, episodesOf: episodes);
    final today = moAiringToday(widget.now);
    int weekdayOf(int i) => DateTime(today.year, today.month, today.day + i).weekday;
    setState(() {
      _local = {for (var i = 0; i < days.length; i++) weekdayOf(i): [for (final c in days[i]) c.item]};
      _localMeta = {
        for (var i = 0; i < days.length; i++) weekdayOf(i): {for (final c in days[i]) c.id: moAiringMeta(c)},
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (!s.loaded) return const SizedBox.shrink(key: ValueKey('mo-air-page'));
    final offline = !s.enabled;
    return MoHomeDaily(
      key: ValueKey('mo-air-daily-$offline'),
      discover: widget.discover,
      posters: widget.posters,
      seriesIndex: widget.index,
      onOpen: widget.onOpen,
      onNetworkSettings: widget.onNetworkSettings,
      page: true,
      leading: MoBackToOverview(onTap: widget.onBack),
      offline: offline,
      local: offline ? _local : null,
      localMeta: (w, i) => _localMeta[w]?[i.id],
      emptyWeek: const MoPageEmpty(
        key: ValueKey('mo-air-week-empty'),
        icon: Icons.event_outlined,
        title: MoAiringText.weekEmpty,
        body: MoAiringText.weekEmptyBody,
      ),
    );
  }
}

/// 整栏页面里的空状态（照稿子的 `.empty`）：48 的图标（`text.disabled`）、标题（title-sm 粗体）、一行说明、键。
class MoPageEmpty extends StatelessWidget {
  const MoPageEmpty({super.key, required this.icon, required this.title, this.body, this.action, this.top = MoSpace.s11});
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;
  final double top;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: MoSpace.s11),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: MoSize.icon.empty, color: c.textDisabled),
        const SizedBox(height: MoSpace.s4 + MoSpace.s2),
        Text(title, textAlign: TextAlign.center, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        if (body != null) ...[
          const SizedBox(height: MoSpace.s2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(body!, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ),
        ],
        if (action != null) ...[const SizedBox(height: MoSpace.s6 + MoSpace.s2), action!],
      ]),
    );
  }
}
