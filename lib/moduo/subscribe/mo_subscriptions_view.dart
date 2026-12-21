import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

/// 文案。
/// 一条订阅的来源（订阅详情「规则」第二行、编辑规则里只读的「来源」一行）：
/// 蜜柑计划的写「蜜柑计划」，动漫花园、ACG.RIP 的写「动漫花园 · 关键词「…」」，粘贴的写「N 个订阅源」。
/// [removed]：它的订阅源都删掉了（删订阅源时订阅留着、不再更新），后面要接「订阅源已删除，不再更新」。
({String label, bool removed}) moRuleSource(MoRule r, [MoFeeds? feeds]) {
  final f = feeds ?? MoFeeds.instance;
  final all = [for (final id in r.feedIds) if (f.anyFeed(id) case final x?) x];
  final removed = r.feedIds.isNotEmpty && r.feedIds.every((id) => f.view(id) == null);
  MoFeed? site = all.where((x) => x.isSite).firstOrNull;
  if (r.feedScoped || site?.origin == 'site:mikan') return (label: MoSubText.siteFeeds, removed: removed);
  final rs = MoReleaseSite.byOrigin(site?.origin);
  if (r.subjectScoped || rs != null) {
    final name = rs?.label ?? MoSubText.feedsCount(r.feedIds.length);
    if (removed) return (label: name, removed: true);
    final kw = site?.siteKey?.split(':kw:').skip(1).firstOrNull;
    return (label: kw == null || kw.isEmpty ? name : MoSubText.siteKeyword(name, kw), removed: false);
  }
  return (label: MoSubText.feedsCount(r.feedIds.length), removed: removed);
}

/// 订阅源都删掉了、不再更新的订阅（下载页中栏行尾写「不再更新」）。
bool moRuleStale(MoRule r, [MoFeeds? feeds]) => moRuleSource(r, feeds).removed;

/// 来源那一行：前半句照常，订阅源删掉时后面接警示色的「订阅源已删除，不再更新」。
Widget moRuleSourceText(BuildContext context, MoRule r, {MoFeeds? feeds, TextStyle? style, Key? key}) {
  final c = context.mo;
  final s = moRuleSource(r, feeds);
  final base = style ?? MoText.bodySm.copyWith(color: c.textSecondary);
  return Text.rich(
    TextSpan(children: [
      TextSpan(text: s.label),
      if (s.removed) ...[
        const TextSpan(text: ' · '),
        TextSpan(text: MoSubText.feedRemoved, style: TextStyle(color: c.statusWarning)),
      ],
    ]),
    key: key,
    style: base,
  );
}

/// 按番剧认的订阅（别的资源站）的来源站名：看它的订阅源是哪个站的。
String moSiteNameOfRule(MoRule r) {
  for (final v in MoFeeds.instance.feeds) {
    if (r.feedIds.contains(v.feed.id)) {
      final site = MoReleaseSite.byOrigin(v.feed.origin);
      if (site != null) return site.label;
    }
  }
  return MoSubText.feedsCount(r.feedIds.length);
}

abstract final class MoSubText {
  static const tabSubs = '订阅';
  static const tabFeeds = '订阅源';
  static const tabRecords = '记录';
  static const emptyTitle = '还没有订阅';
  static const emptyBody = '在番剧页点「订阅」';
  static const goHome = '去首页找番';
  static const goFeeds = '去订阅源';
  static const any = '不限';

  // 订阅这部 / 编辑规则
  static const subscribe = '订阅这部';
  static const subscribed = '已订阅';
  static String dialogTitle(String name) => '订阅 $name';
  static const whichAnime = '番剧';
  static String subjectMeta(MoBgmSubject s) => [
        'Bangumi 条目',
        if ((s.date ?? '').length >= 7) '${s.date!.substring(0, 4)} 年 ${int.tryParse(s.date!.substring(5, 7)) ?? ''} 月',
        if (s.platform.isNotEmpty) s.platform,
        if (s.eps > 0) '${s.eps} 集',
      ].join(' · ');
  static const looking = '正在查 Bangumi…';
  static const lookingGroups = '正在查字幕组…';
  static const noGroups = '没有找到字幕组版本';
  static const goSources = '去片源';
  static const removedFeed = '已删除的订阅源';
  static const offlineUnknown = '未确认条目：识别未开启';
  static const notFound = '未查到条目，可手动选择';

  /// 查 Bangumi 时连不上：照常可以订阅，先不绑条目。
  static String get unreachable => moWithName('连不上', MoNet.instance.sourceName);
  static const change = '更换';
  static const pick = '选择';
  static const goSettings = '去设置';
  static const groups = '字幕组';
  static const resolution = '分辨率';
  static const saveTo = '保存到';
  static String willImport(String where) => '对应「$where」，下完入库';
  static const notInScope = '目录不在扫描范围内，下完不入库';
  static const unmapped = '保存路径未对应到来源，下完不入库';
  static const goPick = '去勾选';
  static const otherDisk = '无法检查此位置的剩余空间';
  static const more = '更多条件';
  static const fromFeeds = '订阅源';
  static const mustContain = '标题包含';
  static const mustContainHint = '空格分隔，需全部包含';
  static const mustNot = '标题排除';
  static const mustNotHint = '空格分隔，包含任一即排除';
  static const cancel = '取消';
  static const ok = '订阅';
  static const save = '保存';
  static const unsubscribe = '取消订阅';
  static String subscribedToast(String name) => '已订阅 $name';
  static const goSee = '查看';
  static String unsubTitle(String name) => '取消订阅 $name？';
  static const unsubBody = '将删除规则。已添加的任务和文件保留。';

  static String feedsCount(int n) => '$n 个订阅源';
  static String addedToast(int n) => '已添加 $n 个任务';
  static const goTasks = '查看任务';
  static const stWatched = '看过';
  // 和找番选集里一个说法：任务可能已经下完在做种。
  static const stBatch = '合集';

  /// 同组同集有几个版本、按偏好分不出。
  static const needsPick = '有多个版本，待选择';
  static const stDownloaded = '已下载过';
  static const recMissing = '添加失败：下载里没有这个任务';
  static const recStuck = '已添加，3 天无进度';

  /// 自动下载在等合偏好的版本。
  static const waitingPreferred = '等待选中的版本';

  // 从找番订阅
  static String autoNote(int perRule, int cap, {int? added}) =>
      '每轮最多 $perRule 条，累计最多 $cap 条${added == null ? '' : '，已添加 $added 条'}';
  static const autoGlobalOff = MoAutoText.globalOff;
  static const siteFeeds = '蜜柑计划';
  static String siteKeyword(String site, String keyword) => '$site · 关键词「$keyword」';
  static const feedRemoved = '订阅源已删除，不再更新';

  /// 同一部番的另一条订阅已经下了这一集。
  static const otherSubscription = '另一条订阅已下载本集';
  static const codec = '编码';
  static const script = '简繁';
  static const pack = '字幕封装';
  static const scriptBoth = '简繁都有';

  // 记录
  static const recAll = '全部';
  static const recAdded = '已添加';
  static const recSkipped = '已跳过';
  static const recSub = '订阅';
  static const recEmptyTitle = '还没有记录';
  static const recEmptyBody = '添加和跳过的条目记录在这里';
  static const recKeep = '保留 90 天';
  static const recAddedResult = '已添加';
  static String recSkippedResult(String why) => '跳过：$why';
  static const colTime = '时间';
  static const colSub = '订阅';
  static const colItem = '条目';
  static const colResult = '结果';
}

/// 版本偏好给人看的几项（「HEVC 10bit」「简繁都有」「内封」），不限的不写。
List<String> moVersionPrefsLabels(MoVersionPrefs p) => [
      if (p.codecLabel != null) p.codecLabel!,
      if (p.script != null) p.script == MoScript.both ? MoSubText.scriptBoth : p.script!.label,
      if (p.pack != null) p.pack!.label,
    ];

/// 「编码 HEVC 10bit，简繁 简繁都有，字幕封装 内封」（「以后都要」的提示条）。
String moVersionPrefsSummary(MoVersionPrefs p) => [
      if (p.codecLabel != null) '${MoSubText.codec} ${p.codecLabel}',
      if (p.script != null) '${MoSubText.script} ${p.script == MoScript.both ? MoSubText.scriptBoth : p.script!.label}',
      if (p.pack != null) '${MoSubText.pack} ${p.pack!.label}',
    ].join('，');

/// 跳过的原因（试运行、记录都用这一套写法）。
String moSkipText(MoSkipReason r, [String? detail]) => switch (r) {
      MoSkipReason.inLibrary => '媒体库已有本集',
      MoSkipReason.watched => MoSubText.stWatched,
      MoSkipReason.inQbit => '下载里已有',
      MoSkipReason.alreadyAdded => MoSubText.stDownloaded,
      MoSkipReason.otherVersion => '本集已有其他版本',
      MoSkipReason.v2 => '修正版，不重复下载',
      MoSkipReason.noLink => '没有下载地址',
      MoSkipReason.notMatching => '不匹配：${_detailText(detail)}',
      MoSkipReason.needsPick => MoSubText.needsPick,
      MoSkipReason.waitingPreferred => MoSubText.waitingPreferred,
      MoSkipReason.otherSubscription => MoSubText.otherSubscription,
    };

String _detailText(String? d) {
  if (d == null) return '规则';
  if (d == 'group') return '字幕组';
  if (d == 'resolution') return '分辨率';
  if (d == 'subtitle') return '字幕语言';
  if (d == 'codec') return '编码';
  if (d == 'bitDepth') return '位深';
  if (d == 'script') return '简繁';
  if (d == 'pack') return '字幕封装';
  if (d == 'batch') return MoSubText.stBatch;
  if (d == 'noEpisode') return '无法识别集号';
  if (d.startsWith('mustNot:')) return '标题有「${d.substring(8)}」';
  if (d.startsWith('mustContain:')) return '标题里没有「${d.substring(12)}」';
  return d;
}

/// 勾选框（只画，点在外面那一层处理）。
class MoCheckBox extends StatelessWidget {
  const MoCheckBox({super.key, required this.value});
  final bool value;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: value ? c.accentDefault : Colors.transparent,
        border: Border.all(color: value ? c.accentDefault : c.borderStrong, width: 1.5),
        borderRadius: BorderRadius.circular(MoRadius.xs),
      ),
      child: value ? Icon(Icons.check_rounded, size: 12, color: c.surfaceCanvas) : null,
    );
  }
}

/// 两个 qBittorrent 上的路径是不是在不同的盘上（Windows 看盘符，别的看第一段目录）。认不出时 false。
bool moDifferentDisk(String a, String b) {
  String? root(String p) {
    final t = p.trim().replaceAll(r'\', '/');
    if (t.isEmpty) return null;
    final drive = RegExp(r'^([A-Za-z]):/').firstMatch(t);
    if (drive != null) return drive.group(1)!.toUpperCase();
    if (!t.startsWith('/')) return null;
    final parts = t.split('/').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? '/' : parts.first;
  }

  final ra = root(a), rb = root(b);
  return ra != null && rb != null && ra != rb;
}

// ==================================================================== 记录

/// 下载页的「记录」分页：加了什么、跳过了什么和原因，按订阅筛。
/// 一条记录的结果（「已添加」「跳过：…」）。[short]：「没加进去：…」只写「没加进去」，全文放悬停提示。
String moRecordResult(MoSubscriptions subs, MoItemRecord r, {bool short = false}) {
  final String full;
  if (r.state == 'added') {
    full = switch (subs.addedStateOf(r)) {
      MoAddedState.missing => MoSubText.recMissing,
      MoAddedState.stuck => MoSubText.recStuck,
      _ => r.reason == 'auto' ? MoAutoText.recAddedAuto : MoSubText.recAddedResult,
    };
  } else {
    // 「另一条订阅已下载」记成 `otherSubscription:<规则 id>`。
    final name = (r.reason ?? '').split(':').first;
    final reason = MoSkipReason.values.where((v) => v.name == name).firstOrNull;
    full = MoSubText.recSkippedResult(reason == null ? MoAutoText.skipText(r.reason ?? '') : moSkipText(reason));
  }
  if (!short) return full;
  final i = full.indexOf('：');
  return r.state == 'added' && i > 0 ? full.substring(0, i) : full;
}

class MoRecordsPanel extends StatefulWidget {
  const MoRecordsPanel({super.key, required this.subs});
  final MoSubscriptions subs;

  @override
  State<MoRecordsPanel> createState() => _MoRecordsPanelState();
}

class _MoRecordsPanelState extends State<MoRecordsPanel> {
  /// 有自动下载、有被跳过的记录以后改成 true。
  static const _showStateChips = true;
  String? _state;
  String? _ruleId;
  List<MoItemRecord>? _records;

  @override
  void initState() {
    super.initState();
    widget.subs.addListener(_reload);
    if (!widget.subs.loaded) unawaited(widget.subs.load());
    unawaited(_reload());
  }

  @override
  void dispose() {
    widget.subs.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final r = await widget.subs.records(ruleId: _ruleId, state: _state);
    if (mounted) setState(() => _records = r);
  }

  String _resultShort(MoItemRecord r) => moRecordResult(widget.subs, r, short: true);
  String _result(MoItemRecord r) => moRecordResult(widget.subs, r);

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final subs = widget.subs.subscriptions;
    final names = {for (final s in subs) s.id: s.follow.title};
    // 从找番建的订阅用它订阅源的字幕组名（同一部番两条订阅分得出，标题里的写法常常认不准）。
    final siteGroups = {for (final s in subs) if (s.rule.siteRule && s.rule.groups.isNotEmpty) s.id: s.rule.groups.first};
    final records = _records;
    // 共用的筛选片（和找番、媒体库一样）。
    Widget chip(String label, String? state) => MoFilterChip(
          key: ValueKey('mo-rec-filter-${state ?? 'all'}'),
          label: label,
          selected: _state == state,
          onTap: () {
            setState(() => _state = state);
            unawaited(_reload());
          },
        );
    if (records != null && records.isEmpty && _state == null && _ruleId == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(MoSubText.recEmptyTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoSubText.recEmptyBody, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ]),
      );
    }
    final head = MoText.caption.copyWith(color: c.textTertiary);
    // 列宽：「条目」至少 160，「结果」按内容宽（最宽 220），窄了「订阅」也收窄；多出来的给「条目」。
    const resultStyle = MoText.bodySm;
    final resultWidth = [
      for (final r in records ?? const <MoItemRecord>[])
        (TextPainter(text: TextSpan(text: _resultShort(r), style: resultStyle), maxLines: 1, textDirection: TextDirection.ltr)..layout()).width,
      (TextPainter(text: TextSpan(text: MoSubText.colResult, style: head), maxLines: 1, textDirection: TextDirection.ltr)..layout()).width,
    ].fold<double>(0, (a, b) => a > b ? a : b).ceilToDouble().clamp(64.0, 220.0) + MoSpace.s4;
    return ListView(children: [
      Row(children: [
        // 「全部 / 加了的 / 跳过的」筛选片：有自动下载以后才有跳过的记录。
        if (_showStateChips) ...[
          chip(MoSubText.recAll, null),
          const SizedBox(width: MoSpace.s3),
          chip(MoSubText.recAdded, 'added'),
          const SizedBox(width: MoSpace.s3),
          chip(MoSubText.recSkipped, 'skipped'),
        ],
        const Spacer(),
        MoSelect<String?>(
          key: const ValueKey('mo-rec-sub'),
          value: _ruleId,
          semanticLabel: MoSubText.recSub,
          // 灰色字段名写在框里（「订阅 全部」）。
          prefix: MoSubText.recSub,
          options: [
            const MoSelectOption(null, MoSubText.recAll),
            for (final s in subs) MoSelectOption(s.id, s.follow.title),
          ],
          onChanged: (v) {
            setState(() => _ruleId = v);
            unawaited(_reload());
          },
        ),
      ]),
      const SizedBox(height: MoSpace.s4),
      Container(
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.lg),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, box) {
          final inner = box.maxWidth - 2 * MoSpace.s5;
          final subWidth = (inner - 132 - 160 - resultWidth).clamp(96.0, 200.0);
          return Column(children: [
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
            child: Row(children: [
              SizedBox(width: 132, child: Text(MoSubText.colTime, style: head)),
              SizedBox(width: subWidth, child: Text(MoSubText.colSub, style: head)),
              Expanded(child: Text(MoSubText.colItem, style: head)),
              SizedBox(width: resultWidth, child: Text(MoSubText.colResult, style: head)),
            ]),
          ),
          for (final r in records ?? const <MoItemRecord>[])
            Tooltip(
              message: r.title,
              waitDuration: const Duration(milliseconds: 600),
              child: Container(
                key: ValueKey('mo-rec-${r.feedId}-${r.keyHash}'),
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                child: Row(children: [
                  SizedBox(
                    width: 132,
                    child: Text(r.actedAt == null ? '' : MoFeedText.when(r.actedAt!, DateTime.now()),
                        style: MoText.bodySm.copyWith(color: c.textTertiary)),
                  ),
                  SizedBox(
                    width: subWidth,
                    child: Text(names[r.ruleId] ?? r.work ?? '',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                  ),
                  Expanded(
                    child: Text(
                      [
                        if (r.episode != null) MoDlText.episode(moFormatEpisodeNumber(r.episode!)),
                        [siteGroups[r.ruleId] ?? r.group, r.resolution].whereType<String>().join(' '),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.bodySm.copyWith(color: c.textPrimary),
                    ),
                  ),
                  SizedBox(
                    width: resultWidth,
                    child: Tooltip(
                      message: _result(r) == _resultShort(r) ? '' : _result(r),
                      child: Text(_resultShort(r),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(
                            color: r.state == 'added' &&
                                    const {MoAddedState.missing, MoAddedState.stuck}.contains(widget.subs.addedStateOf(r))
                                ? c.statusWarning
                                : r.state == 'added'
                                    ? c.textPrimary
                                    : c.textTertiary)),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        }),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(MoSpace.s2, MoSpace.s4, MoSpace.s2, 0),
        child: Text(MoSubText.recKeep, style: MoText.caption.copyWith(color: c.textTertiary)),
      ),
    ]);
  }
}
