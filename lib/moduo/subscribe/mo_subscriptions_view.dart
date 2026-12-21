import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';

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
  static const emptyBody = '在番剧页的「片源」里订阅字幕组';
  static const goHome = '去首页找番';
  static const goFeeds = '去订阅源';
  static const colWork = '番剧';
  static const colGroup = '字幕组和规格';
  static const colNow = MoAutoText.colNow;
  static const view = '查看';
  static const confirmed = 'Bangumi 条目已确认';
  static const notConfirmed = '未确认 Bangumi 条目';
  static const anyGroup = '不限字幕组';
  static const any = '不限';
  static String notYet(int n) => '$n 集未下载';
  static const allDone = '已全部下载';
  static const notInFeed = '订阅源里暂无条目';
  static String matchedLine(int n, String? latestEp, String? when) =>
      ['匹配 $n 条', if (latestEp != null) '最新 $latestEp', if (when != null) when].join(' · ');

  // 订阅这部 / 编辑规则
  static const subscribe = '订阅这部';
  static const subscribed = '已订阅';
  static String dialogTitle(String name) => '订阅 $name';
  static String editTitle(String name) => '编辑规则 · $name';
  static const whichAnime = '番剧';
  static String subjectMeta(MoBgmSubject s) => [
        'Bangumi 条目',
        if ((s.date ?? '').length >= 7) '${s.date!.substring(0, 4)} 年 ${int.tryParse(s.date!.substring(5, 7)) ?? ''} 月',
        if (s.platform.isNotEmpty) s.platform,
        if (s.eps > 0) '${s.eps} 集',
      ].join(' · ');
  static const looking = '正在查 Bangumi…';
  static String subjectFull(MoBgmSubject s) =>
      subjectMeta(s).replaceFirst('Bangumi 条目', 'Bangumi 条目：${s.displayName}');
  static const offlineUnknown = '未确认条目：识别未开启';
  static const notFound = '未查到条目，可手动选择';

  /// 查 Bangumi 时连不上：照常可以订阅，先不绑条目。
  static String get unreachable => moWithName('连不上', MoNet.instance.sourceName);
  static const change = '更换';
  static const pick = '选择';
  static const goSettings = '去设置';
  static const groups = '字幕组';
  static const groupsHint = '可多选，不选即不限';
  static String groupLine(int n, String? ep, String? when) =>
      ['$n 条', if (ep != null) '最新 $ep', if (when != null) when].join(' · ');
  static const resolution = '分辨率';
  static const subtitleLang = '字幕语言';
  static const saveTo = '保存到';
  static String willImport(String where) => '对应「$where」，下完入库';
  static const notInScope = '目录不在扫描范围内，下完不入库';
  static const unmapped = '保存路径未对应到来源，下完不入库';
  static const goPick = '去勾选';
  static const otherDisk = MoAutoText.diskUnchecked;
  static const more = '更多条件';
  static const fromFeeds = '订阅源';
  static const mustContain = '标题包含';
  static const mustContainHint = '空格分隔，需全部包含';
  static const mustNot = '标题排除';
  static const mustNotHint = '空格分隔，包含任一即排除';
  static String editNote(int matched, int notYet) => '匹配 $matched 条，其中 $notYet 集未下载';
  static const cancel = '取消';
  static const ok = '订阅';
  static const save = '保存';
  static const unsubscribe = '取消订阅';
  static String subscribedToast(String name) => '已订阅 $name';
  static const goSee = '查看';
  static String unsubTitle(String name) => '取消订阅 $name？';
  static const unsubBody = '将删除规则。已添加的任务和文件保留。';

  // 详情
  static const editRule = '编辑规则';
  static const dryRun = '试运行';
  static String feedsCount(int n) => '$n 个订阅源';
  static String saveFact(String path, String target) => '保存到 ${path.isEmpty ? '默认位置' : path} · $target';
  static const importOk = '下完入库';
  static const importNo = '下完不入库';
  static String matchedTitle(int n, int notYet, [int pick = 0]) =>
      '匹配的条目 · $n 条 · $notYet 集未下载${pick > 0 ? ' · ${pickEpisodes(pick)}' : ''}';
  static const selectNotYet = '选中未下载的';
  static String downloadSelected(int n) => '下载选中的 $n 条';
  static String addedToast(int n) => '已添加 $n 个任务';
  static const goTasks = '查看任务';
  static const matchedNote = '只列订阅源里现有的条目';
  static const stNotYet = '未下载';
  static const stInLibrary = '媒体库已有';
  // 和找番选集里一个说法：任务可能已经下完在做种。
  static const stInQbit = '下载里已有';
  static const stV2 = '修正版，本集已有';
  static const stOther = '本集已有其他版本';
  static const stBatch = '合集';

  /// 同组同集有几个版本、按偏好分不出。
  static const needsPick = '有多个版本，待选择';
  static String needsPickN(int n) => '有 $n 个版本，待选择';
  static String pickEpisodes(int n) => '$n 集待选择';
  static String rowPick(int n) => '$n 集有多个版本，待选择';
  static String rowMissing(int n) => '$n 个任务添加失败';
  static String pickBanner(List<String> eps, int versions) => eps.length == 1
      ? '第 ${eps.single} 集有 $versions 个版本，未下载'
      : '第 ${eps.join('、')} 集各有 $versions 个版本，未下载';
  static String pickBannerMixed(List<String> eps) => '第 ${eps.join('、')} 集有多个版本，未下载';
  static const pickBannerHint = '勾选只下这一集；「以后都要」会写入规则';
  static String preferAlways(String label) => '以后都要 $label';
  static String rulePrefsChanged(String what) => '规则已改：$what';
  static const undo = '撤销';
  static const stMissing = '添加失败，可重下';
  static const stStuck = '下载中，3 天无进度';
  static const stStuckTip = '在「任务」里查看原因';
  static const stDownloaded = '已下载过';
  static const recMissing = '添加失败：下载里没有这个任务';
  static const recStuck = '已添加，3 天无进度';
  static const recordNote = '已下载过的集不会重复下载，可勾选重下';
  static String pickSection(int n) => '待选择版本 · $n 集';

  /// 自动下载在等合偏好的版本。
  static const waitingPreferred = '等待选中的版本';

  // 从找番订阅
  static String autoNote(int minutes, int perRule, int cap) => '每 ${MoAutoText.intervalText(minutes)}检查，每轮最多 $perRule 条，累计最多 $cap 条';
  static const autoGlobalOff = MoAutoText.globalOff;
  static String otherSubsNote(int n) => '这部番已有 $n 条订阅，同一集只下载一份';
  static const source = '来源';
  static String siteSource(String group) => '蜜柑计划 · $group';
  static const siteFeeds = '蜜柑计划';
  static String siteKeyword(String site, String keyword) => '$site · 关键词「$keyword」';
  static const feedRemoved = '订阅源已删除，不再更新';
  /// 去全应用唯一的番剧详情页。
  static const openInDiscover = '番剧页';
  static const stOtherSubscription = '另一条订阅已下载';

  /// 同一部番的另一条订阅已经下了这一集。
  static const otherSubscription = '另一条订阅已下载本集';
  static String versionsN(int n) => '有 $n 个版本';
  static const codec = '编码';
  static const script = '简繁';
  static const pack = '字幕封装';
  static const scriptBoth = '简繁都有';
  static const noMatched = '订阅源里暂无匹配的条目';

  // 试运行
  static String dryRunTitle(String name) => '试运行 · $name';
  static const dryRunLead = '按当前规则预览，不会添加任务';
  static String willDownload(int n) => '将下载 $n 条';
  static String willSkip(int n) => '将跳过 $n 条';
  static const nothingToDownload = '没有要下载的条目';
  static const notFetched = '订阅源未拉取，先在「订阅源」里刷新';
  static const close = '关闭';

  // 记录
  static const recAll = '全部';
  static const recAdded = '已添加';
  static const recSkipped = '已跳过';
  static const recSub = '订阅';
  static const recEmptyTitle = '还没有记录';
  static const recEmptyBody = '添加和跳过的条目记录在这里';
  static const recKeep = '保留 90 天';
  static const recAddedResult = '已添加';
  static const rules = '规则';
  static const recentRecords = '最近记录';
  static const noRecords = '还没有记录';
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

String? _ep(MoReleaseName r) => MoFeedText.episode(r);

/// 一条订阅在列表上要的数：还没下、合规则的条数、最新一集和时间。
class MoSubSummary {
  const MoSubSummary({required this.checks, this.states = const {}});
  final List<MoRuleCheck> checks;

  /// 摩多加过的每一条现在怎么样（加完核实）。
  final Map<String, MoAddedState> states;

  /// 合规则的（不合规则、没下载地址的不算）。
  List<MoRuleCheck> get matched =>
      [for (final c in checks) if (c.skip != MoSkipReason.notMatching && c.skip != MoSkipReason.noLink) c];
  int get notYet => checks.where((c) => c.willAdd).length;

  /// 合集：列在匹配的条目下面，不算进条数，要下自己勾。
  List<MoRuleCheck> get batches => [for (final c in checks) if (c.isBatch && c.entry.item.downloadUrl != null) c];

  /// 分不出版本、要你挑的集（从小到大）。
  List<double> get pickEpisodes =>
      ({for (final c in checks) if (c.skip == MoSkipReason.needsPick && c.entry.episode != null) c.entry.episode!}.toList()..sort());

  /// 交给了 qBittorrent 但里面没有的。
  int get missing => states.values.where((s) => s == MoAddedState.missing).length;

  /// 要你挑的版本，出现得多的在前（「以后都要 …」的键用）。
  List<MoVersionSig> get pickVersions {
    final count = <String, int>{};
    final byKey = <String, MoVersionSig>{};
    for (final c in checks) {
      if (c.skip != MoSkipReason.needsPick) continue;
      for (final v in {for (final x in c.versions) x.key: x}.values) {
        byKey[v.key] = v;
      }
      final s = MoVersionSig.of(c.entry.release);
      count[s.key] = (count[s.key] ?? 0) + 1;
      byKey.putIfAbsent(s.key, () => s);
    }
    final keys = byKey.keys.toList()..sort((a, b) => (count[b] ?? 0).compareTo(count[a] ?? 0));
    return [for (final k in keys) byKey[k]!];
  }
}

/// 下载页的「订阅」分页：订阅列表，点一行换成详情。
class MoSubscriptionsPanel extends StatefulWidget {
  const MoSubscriptionsPanel({
    super.key,
    required this.subs,
    required this.downloads,
    required this.onGoFeeds,
    this.openId,
    this.onOpenChanged,
    this.clock,
    this.auto,
    this.onOpenInDiscover,
  });
  final MoSubscriptions subs;
  final MoDownloads downloads;
  final VoidCallback onGoFeeds;

  /// 从找番建的订阅的「在找番里打开」：去找番的番剧页。
  final ValueChanged<MoSubscription>? onOpenInDiscover;

  /// 自动下载；null 时用 [MoAutoDownloader.instance]。
  final MoAutoDownloader? auto;

  /// 外面要求打开的详情（订阅源分页的「已订阅」）。
  final String? openId;
  final ValueChanged<String?>? onOpenChanged;
  final DateTime Function()? clock;

  @override
  State<MoSubscriptionsPanel> createState() => _MoSubscriptionsPanelState();
}

class _MoSubscriptionsPanelState extends State<MoSubscriptionsPanel> {
  String? _open;
  final Map<String, MoSubSummary> _summary = {};
  final Set<String> _picked = {};
  bool _initPicked = false;

  /// 「以后都要 …」之后重算时，把变成「还没下」的也勾上。
  bool _pickNewAfterRecompute = false;
  bool _busy = false;
  int _gen = 0;

  MoSubscriptions get _s => widget.subs;
  MoAutoDownloader get _auto => widget.auto ?? MoAutoDownloader.instance;
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _open = widget.openId;
    _s.addListener(_changed);
    _s.feeds.addListener(_changed);
    widget.downloads.addListener(_changed);
    _auto.addListener(_changed);
    _auto.settings.addListener(_changed);
    if (!_s.loaded) unawaited(_s.load());
    unawaited(_recompute());
  }

  @override
  void didUpdateWidget(MoSubscriptionsPanel old) {
    super.didUpdateWidget(old);
    if (widget.openId != old.openId && widget.openId != null) _setOpen(widget.openId);
  }

  @override
  void dispose() {
    _s.removeListener(_changed);
    _s.feeds.removeListener(_changed);
    widget.downloads.removeListener(_changed);
    _auto.removeListener(_changed);
    _auto.settings.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    unawaited(_recompute());
  }

  void _setOpen(String? id) {
    setState(() {
      _open = id;
      _picked.clear();
      _initPicked = false;
      // 进来时默认勾上「还没下」的。
      final sum = id == null ? null : _summary[id];
      if (sum != null) {
        if (!_noDefaultPick(id!)) _picked.addAll([for (final c in sum.checks) if (c.willAdd) c.entry.item.keyHash]);
        _initPicked = true;
      }
    });
    widget.onOpenChanged?.call(id);
    if (id != null && !_initPicked) unawaited(_recompute());
  }

  Future<void> _recompute() async {
    final gen = ++_gen;
    final out = <String, MoSubSummary>{};
    for (final sub in _s.subscriptions) {
      // 开着自动下载的订阅写出「在等你选的版本」。
      final r = await _s.evaluate(sub, autoNow: sub.rule.auto ? _now : null, preferWait: _auto.settings.preferWait);
      out[sub.id] = MoSubSummary(checks: r.checks, states: r.states);
    }
    if (!mounted || gen != _gen) return;
    setState(() {
      _summary
        ..clear()
        ..addAll(out);
      final open = _open == null ? null : out[_open];
      if (open != null && !_initPicked) {
        _picked
          ..clear()
          ..addAll([if (!_noDefaultPick(_open!)) for (final c in open.checks) if (c.willAdd) c.entry.item.keyHash]);
        _initPicked = true;
      } else if (open != null && _pickNewAfterRecompute) {
        _picked.addAll([for (final c in open.checks) if (c.willAdd) c.entry.item.keyHash]);
        _pickNewAfterRecompute = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final open = _open == null ? null : _s.byId(_open!);
    if (open != null) return _detail(context, open);
    final subs = _s.subscriptions;
    if (_s.loaded && subs.isEmpty) return _empty(context);
    final c = context.mo;
    final head = MoText.caption.copyWith(color: c.textTertiary);
    return ListView(children: [
      MoAutoCard(auto: _auto, subs: _s, downloads: widget.downloads, onOpen: _setOpen, clock: widget.clock),
      const SizedBox(height: MoSpace.s6),
      LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final compact = w < 760;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: Row(children: [
              SizedBox(width: w * 0.30, child: Text(MoSubText.colWork, style: head)),
              if (!compact) SizedBox(width: w * 0.22, child: Text(MoSubText.colGroup, style: head)),
              Expanded(child: Text(MoSubText.colNow, style: head)),
              SizedBox(width: 88, child: Text(MoAutoText.colAuto, style: head)),
              const SizedBox(width: 72),
            ]),
          ),
          for (final s in subs) _row(context, s, w, compact),
        ]);
      }),
    ]);
  }

  /// 因为「一轮匹配太多」停下的订阅：进详情时条目不默认勾（免得一下全加了）。
  bool _noDefaultPick(String id) => MoAutoPause.isTooWide(_s.byId(id)?.rule.pausedReason);

  /// 打开（先确认）/ 关掉（不用确认）一条订阅的自动下载。
  Future<void> _toggleAuto(MoSubscription s, bool on) async {
    if (on) {
      await moEnableAuto(context, _s, s, _auto);
    } else {
      await _s.setAuto(s, false);
    }
  }

  Widget _autoSwitch(MoSubscription s) => Tooltip(
        message: s.rule.auto ? MoAutoText.turnOff : MoAutoText.turnOn,
        child: MoSwitch(
          key: ValueKey('mo-sub-auto-${s.id}'),
          value: s.rule.auto,
          semanticLabel: s.rule.auto ? MoAutoText.turnOff : MoAutoText.turnOn,
          onChanged: (v) => unawaited(_toggleAuto(s, v)),
        ),
      );

  /// 这条订阅最早的一个「在等你选的版本」（集号、等到什么时候、先来的是什么版本）。
  MoRuleCheck? _waitingOf(MoSubSummary? sum) {
    MoRuleCheck? best;
    for (final ch in sum?.checks ?? const <MoRuleCheck>[]) {
      if (ch.skip != MoSkipReason.waitingPreferred || ch.waitUntil == null) continue;
      if (best == null || ch.waitUntil!.isBefore(best.waitUntil!)) best = ch;
    }
    return best;
  }

  String _versionWord(MoRuleCheck ch) {
    final v = MoVersionSig.of(ch.entry.release);
    if (v.script != null) return v.script == MoScript.both ? MoSubText.scriptBoth : v.script!.label;
    return v.label.isEmpty ? MoSubText.any : v.label;
  }

  Widget _empty(BuildContext context) {
    final c = context.mo;
    final noFeeds = _s.feeds.loaded && _s.feeds.feeds.isEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.notifications_none_rounded, size: 40, color: c.textTertiary),
          const SizedBox(height: MoSpace.s6),
          Text(MoSubText.emptyTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoSubText.emptyBody, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s7),
          // 主要入口是番剧页的「片源」：主按钮去首页找番，订阅源退到次按钮。
          Wrap(alignment: WrapAlignment.center, spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
            MoButton(
              key: const ValueKey('mo-sub-empty-home'),
              label: MoSubText.goHome,
              kind: MoButtonKind.primary,
              onTap: () => MoNav.maybeOf(context)?.go(const MoRoute.home()),
            ),
            MoButton(
              key: const ValueKey('mo-sub-empty-go'),
              label: noFeeds ? MoFeedText.addFeed : MoSubText.goFeeds,
              kind: MoButtonKind.secondary,
              onTap: noFeeds ? () => unawaited(moShowAddFeedDialog(context, _s.feeds)) : widget.onGoFeeds,
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _workCell(BuildContext context, MoSubscription s, {double size = 36}) {
    final c = context.mo;
    final id = s.follow.subjectId;
    return Row(children: [
      if (id != null)
        MoDlPoster(path: widget.downloads.posterOfSubject(id), recognized: true, width: size)
      else
        Container(
          width: size,
          height: size * 1.5,
          decoration: BoxDecoration(color: c.stateSelected, borderRadius: BorderRadius.circular(MoRadius.xs)),
          child: Icon(Icons.rss_feed_rounded, size: MoSize.icon.sm, color: c.textTertiary),
        ),
      const SizedBox(width: MoSpace.s5),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(s.follow.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
          Text(id != null ? MoSubText.confirmed : MoSubText.notConfirmed,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
        ]),
      ),
    ]);
  }

  String _groupsText(MoRule r) => r.groups.isEmpty ? MoSubText.anyGroup : r.groups.join('、');
  String _specText(MoRule r) => [
        r.resolutions.isEmpty ? MoSubText.any : r.resolutions.join('、'),
        ...moVersionPrefsLabels(r.versionPrefs),
      ].join(' · ');

  Widget _row(BuildContext context, MoSubscription s, double w, bool compact) {
    final c = context.mo;
    final sum = _summary[s.id];
    final matched = sum?.matched ?? const [];
    final notYet = sum?.notYet ?? 0;
    final picks = sum?.pickEpisodes.length ?? 0;
    final missing = sum?.missing ?? 0;
    final latest = matched.isEmpty ? null : matched.first.entry;
    // 顺序：停下了 → 要你挑 → 没加进去 → 在等你选的版本 → 订阅源连不上 → N 条还没下 → 都下了。
    final paused = !s.rule.auto && s.rule.pausedReason != null;
    final waiting = s.rule.auto ? _waitingOf(sum) : null;
    final feedsDown = _auto.active && s.rule.auto ? _auto.feedsDownRetryAt(s) : null;
    // 积压：上一轮因为每轮上限没加完的新集，下一轮接着下。
    final left = _auto.settings.enabled && s.rule.auto ? (_auto.status[s.id]?.left ?? 0) : 0;
    final warn = paused || picks > 0 || missing > 0;
    // 总开关关着时青点改成灰点（第 5 节最后一条）。
    final live = _auto.settings.enabled || !s.rule.auto;
    final firstLine = sum == null
        ? '…'
        : paused
            ? MoAutoText.rowPaused(s.rule.pausedReason, s.rule.totalCap)
            : picks > 0
                ? MoSubText.rowPick(picks)
                : missing > 0
                    ? MoSubText.rowMissing(missing)
                    : waiting != null
                        ? MoAutoText.waiting(waiting.waitUntil!.difference(_now))
                        : feedsDown != null
                            ? MoAutoText.feedsDown(feedsDown.difference(_now).inMinutes)
                            : left > 0
                                ? MoAutoText.backlog(left)
                                : (matched.isEmpty ? MoSubText.notInFeed : (notYet > 0 ? MoSubText.notYet(notYet) : MoSubText.allDone));
    final dot = warn
        ? c.statusWarning
        : waiting != null || (feedsDown == null && notYet > 0)
            ? (live ? c.accentDefault : c.textTertiary)
            : feedsDown != null
                ? c.textTertiary
                : null;
    final secondLine = [
      if (waiting != null && waiting.entry.episode != null)
        MoAutoText.firstCame(moFormatEpisodeNumber(waiting.entry.episode!), _versionWord(waiting)),
      if (waiting == null && (warn || feedsDown != null) && notYet > 0) MoSubText.notYet(notYet),
      if (s.rule.addedCount > 0) MoAutoText.autoAdded(s.rule.addedCount),
      if (waiting == null && matched.isNotEmpty)
        if (s.rule.addedCount > 0 || warn)
          [
            if (latest != null && _ep(latest.release) != null) '最新 ${_ep(latest.release)}',
            if (latest?.item.published != null) MoFeedText.when(latest!.item.published!, _now),
          ].join(' · ')
        else
          MoSubText.matchedLine(matched.length, latest == null ? null : _ep(latest.release),
              latest?.item.published == null ? null : MoFeedText.when(latest!.item.published!, _now)),
    ].where((x) => x.isNotEmpty).join(' · ');
    return MoPressable(
      key: ValueKey('mo-sub-row-${s.id}'),
      onTap: () => _setOpen(s.id),
      semanticLabel: s.follow.title,
      builder: (context, state) => Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        decoration: BoxDecoration(
          color: state.hovered ? c.stateHover : Colors.transparent,
          border: Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(children: [
          SizedBox(width: w * 0.30 - MoSpace.s5, child: _workCell(context, s)),
          const SizedBox(width: MoSpace.s5),
          if (!compact)
            SizedBox(
              width: w * 0.22 - MoSpace.s5,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(_groupsText(s.rule), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                Text(_specText(s.rule), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
              ]),
            ),
          if (!compact) const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                if (dot != null) ...[
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                  const SizedBox(width: MoSpace.s3),
                ],
                Flexible(
                  child: Text(
                    firstLine,
                    key: ValueKey('mo-sub-now-${s.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.bodySm.copyWith(color: c.textPrimary),
                  ),
                ),
              ]),
              if (secondLine.isNotEmpty)
                Text(
                  secondLine,
                  key: ValueKey('mo-sub-l2-${s.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.num(MoText.caption).copyWith(color: c.textTertiary),
                ),
            ]),
          ),
          SizedBox(width: 88, child: Align(alignment: Alignment.centerLeft, child: _autoSwitch(s))),
          SizedBox(
            width: 72,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoButton(label: MoSubText.view, kind: MoButtonKind.ghost, small: true, onTap: () => _setOpen(s.id)),
            ),
          ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------------ 详情

  /// 状态和要不要黄字（要你挑、没加进去、3 天没动、下过了）。
  (String, bool) _status(MoRuleCheck ch, Map<String, MoAddedState> states) {
    final st = states[ch.entry.item.keyHash];
    return switch (ch.skip) {
      null when st == MoAddedState.missing => (MoSubText.stMissing, true),
      null => (MoSubText.stNotYet, false),
      MoSkipReason.notMatching => switch (st) {
          null => (MoSubText.stBatch, false),
          MoAddedState.missing => (MoSubText.stMissing, true),
          MoAddedState.stuck => (MoSubText.stStuck, true),
          MoAddedState.removed => (MoSubText.stDownloaded, false),
          _ => (MoSubText.stInQbit, false),
        },
      MoSkipReason.inLibrary => (MoSubText.stInLibrary, false),
      MoSkipReason.inQbit when st == MoAddedState.stuck => (MoSubText.stStuck, true),
      MoSkipReason.inQbit => (MoSubText.stInQbit, false),
      MoSkipReason.alreadyAdded when st == MoAddedState.stuck => (MoSubText.stStuck, true),
      MoSkipReason.alreadyAdded when st == MoAddedState.removed => (MoSubText.stDownloaded, false),
      MoSkipReason.alreadyAdded => (MoSubText.stInQbit, false),
      MoSkipReason.v2 => (MoSubText.stV2, false),
      MoSkipReason.needsPick => (MoSubText.needsPickN(ch.versions.length), true),
      MoSkipReason.waitingPreferred when ch.waitUntil != null => (MoAutoText.waitShort(ch.waitUntil!.difference(_now)), false),
      MoSkipReason.waitingPreferred => (MoSubText.waitingPreferred, false),
      MoSkipReason.otherSubscription => (MoSubText.stOtherSubscription, false),
      _ => (MoSubText.stOther, false),
    };
  }

  /// 详情头部下面：被防护停下时的黄色说明。
  Widget _pausedNote(BuildContext context, MoSubscription s) {
    final c = context.mo;
    final n = MoAutoPause.tooManyCount(s.rule.pausedReason);
    final wide = MoAutoPause.isTooWide(s.rule.pausedReason);
    return Container(
      key: const ValueKey('mo-sub-paused-note'),
      margin: const EdgeInsets.only(top: MoSpace.s7),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: c.statusWarning),
        const SizedBox(width: MoSpace.s4),
        Expanded(
          child: Text(
              n != null
                  ? MoAutoText.detailTooMany(n)
                  : wide
                      ? MoAutoText.detailTooWide(s.rule.pausedReason, s.rule.totalCap)
                      : MoAutoText.detailCap(s.rule.totalCap),
              style: MoText.bodySm.copyWith(color: c.textPrimary)),
        ),
        const SizedBox(width: MoSpace.s5),
        MoButton(
          key: const ValueKey('mo-sub-paused-edit'),
          label: wide ? MoAutoText.editRule : MoAutoText.changeCap,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => unawaited(moShowSubscribeDialog(context, _s, widget.downloads, existing: s)),
        ),
        const SizedBox(width: MoSpace.s3),
        MoButton(
          key: const ValueKey('mo-sub-paused-reopen'),
          label: MoAutoText.reopen,
          small: true,
          onTap: () => unawaited(_toggleAuto(s, true)),
        ),
      ]),
    );
  }

  /// 「以后都要 …」：写进规则，提示条带「撤销」。
  Future<void> _preferVersion(MoSubscription s, MoVersionSig v) async {
    _pickNewAfterRecompute = true;
    final before = await _s.preferVersion(s, v);
    if (!mounted) return;
    BlurSnackBar.show(
      context,
      MoSubText.rulePrefsChanged(moVersionPrefsSummary(MoVersionPrefs.fromSig(v))),
      actionText: MoSubText.undo,
      onAction: () {
        final now = _s.byId(s.id);
        if (now != null) unawaited(_s.setVersionPrefs(now, before));
      },
    );
  }

  Widget _pickBanner(BuildContext context, MoSubscription s, MoSubSummary sum) {
    final c = context.mo;
    final eps = [for (final e in sum.pickEpisodes) moFormatEpisodeNumber(e)];
    final counts = {
      for (final ch in sum.checks)
        if (ch.skip == MoSkipReason.needsPick) ch.entry.episode: ch.versions.length,
    }.values.toSet();
    final versions = sum.pickVersions.take(3).toList();
    return Container(
      key: const ValueKey('mo-sub-pick-banner'),
      margin: const EdgeInsets.only(bottom: MoSpace.s5),
      padding: const EdgeInsets.all(MoSpace.s5),
      decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: c.statusWarning),
        ),
        const SizedBox(width: MoSpace.s4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(counts.length == 1 ? MoSubText.pickBanner(eps, counts.single) : MoSubText.pickBannerMixed(eps),
                style: MoText.bodySm.copyWith(color: c.textPrimary)),
            const SizedBox(height: MoSpace.s1),
            Text(MoSubText.pickBannerHint, style: MoText.caption.copyWith(color: c.textSecondary)),
          ]),
        ),
        const SizedBox(width: MoSpace.s5),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (i, v) in versions.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : MoSpace.s3),
              child: MoButton(
                key: ValueKey('mo-sub-prefer-$i'),
                label: MoSubText.preferAlways(v.label.isEmpty ? MoSubText.any : v.label),
                kind: i == 0 ? MoButtonKind.secondary : MoButtonKind.ghost,
                small: true,
                onTap: () => unawaited(_preferVersion(s, v)),
              ),
            ),
        ]),
      ]),
    );
  }

  Future<void> _download(MoSubscription s, List<MoFeedEntry> picked) async {
    setState(() => _busy = true);
    int n;
    try {
      n = await _s.download(s, picked);
    } catch (e) {
      // 写订阅库失败（比如外部进程占着库超过 busy_timeout）：记日志，不弹东西，按钮放回来，下次照常
      debugPrint('[MoSubscriptions] 下载选中没做完：${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _picked.clear();
    });
    if (n > 0) BlurSnackBar.show(context, MoSubText.addedToast(n));
    if (n < picked.length) moShowFetchFailure(context, _s);
  }

  Widget _detail(BuildContext context, MoSubscription s) {
    final c = context.mo;
    final sum = _summary[s.id];
    final matched = sum?.matched ?? const <MoRuleCheck>[];
    final notYet = sum?.notYet ?? 0;
    final connected = widget.downloads.connection == MoDownloadsConnection.connected;
    final batches = sum?.batches ?? const <MoRuleCheck>[];
    final pickedEntries = [for (final ch in [...matched, ...batches]) if (_picked.contains(ch.entry.item.keyHash)) ch.entry];
    final waits = {for (final ch in matched) if (ch.skip == MoSkipReason.waitingPreferred) ch.entry.episode}.length;
    final feedsDown = s.rule.feedIds.isNotEmpty &&
        s.rule.feedIds.every((id) {
          final f = _s.feeds.view(id)?.feed;
          return f != null && f.lastError != null && f.failures > 0;
        });
    // 窗口 1100 及以上：左边「匹配到的集」，右边「规则」「最近记录」；窄了右边排到下面。
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final side = _side(context, s);
    return ListView(key: ValueKey('mo-sub-detail-${s.id}'), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 96,
          child: s.follow.subjectId != null
              ? MoDlPoster(
                  path: widget.downloads.posterOfSubject(s.follow.subjectId!), recognized: true, width: 96, radius: MoRadius.md)
              : Container(
                  height: 144,
                  decoration: BoxDecoration(color: c.stateSelected, borderRadius: BorderRadius.circular(MoRadius.md)),
                  child: Icon(Icons.rss_feed_rounded, color: c.textTertiary),
                ),
        ),
        const SizedBox(width: MoSpace.s7),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.follow.title, style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
            const SizedBox(height: MoSpace.s2),
            _MoSubjectLine(follow: s.follow, downloads: widget.downloads),
            const SizedBox(height: MoSpace.s5),
            MoSetControls(children: [
              MoButton(
                key: const ValueKey('mo-sub-edit'),
                label: MoSubText.editRule,
                icon: Icons.tune_rounded,
                onTap: () => unawaited(moShowSubscribeDialog(context, _s, widget.downloads, existing: s)),
              ),
              MoButton(
                key: const ValueKey('mo-sub-dryrun'),
                label: MoSubText.dryRun,
                icon: Icons.fact_check_outlined,
                kind: MoButtonKind.ghost,
                onTap: () => unawaited(moShowDryRun(context, _s, s)),
              ),
              if (s.rule.siteRule && s.follow.subjectId != null && widget.onOpenInDiscover != null)
                MoButton(
                  key: const ValueKey('mo-sub-open-discover'),
                  label: MoSubText.openInDiscover,
                  icon: Icons.explore_outlined,
                  kind: MoButtonKind.ghost,
                  onTap: () => widget.onOpenInDiscover!(s),
                ),
              MoIconButton(
                key: const ValueKey('mo-sub-more'),
                icon: Icons.more_horiz_rounded,
                tooltip: MoSubText.unsubscribe,
                onTap: () async {
                  if (await moConfirmUnsubscribe(context, _s, s) && mounted) _setOpen(null);
                },
              ),
              Padding(
                padding: const EdgeInsets.only(left: MoSpace.s6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(MoAutoText.detailSwitch(s.rule.addedCount, s.rule.totalCap),
                      key: const ValueKey('mo-sub-auto-count'),
                      style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
                  const SizedBox(width: MoSpace.s4),
                  _autoSwitch(s),
                ]),
              ),
            ]),
          ]),
        ),
      ]),
      if (!s.rule.auto && s.rule.pausedReason != null) _pausedNote(context, s),
      const SizedBox(height: MoSpace.s9),
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _matchedSection(context, s, sum, matched, notYet, connected, pickedEntries, waits, feedsDown)),
          const SizedBox(width: MoSpace.s9),
          SizedBox(width: 280, child: side),
        ])
      else ...[
        _matchedSection(context, s, sum, matched, notYet, connected, pickedEntries, waits, feedsDown),
        const SizedBox(height: MoSpace.s9),
        side,
      ],
    ]);
  }

  /// 「匹配到的集」：标题行（勾选未下载的、下载选中的）、要你挑的横幅、条目框、说明。
  Widget _matchedSection(BuildContext context, MoSubscription s, MoSubSummary? sum, List<MoRuleCheck> matched, int notYet,
      bool connected, List<MoFeedEntry> pickedEntries, int waits, bool feedsDown) {
    final c = context.mo;
    final rows = [...matched, ...?sum?.batches];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: MoSpace.s4),
        child: Row(children: [
          Expanded(
            child: Text(
                [
                  MoSubText.matchedTitle(matched.length, notYet, sum?.pickEpisodes.length ?? 0),
                  if (waits > 0) MoAutoText.inWait(waits),
                ].join(' · '),
                key: const ValueKey('mo-sub-matched-title'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ),
          MoButton(
            key: const ValueKey('mo-sub-pick-notyet'),
            label: MoSubText.selectNotYet,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => setState(() {
              _picked
                ..clear()
                ..addAll([for (final ch in matched) if (ch.willAdd) ch.entry.item.keyHash]);
            }),
          ),
          if (connected) ...[
            const SizedBox(width: MoSpace.s4),
            MoButton(
              key: const ValueKey('mo-sub-download'),
              label: MoSubText.downloadSelected(pickedEntries.length),
              icon: Icons.download_rounded,
              small: true,
              onTap: pickedEntries.isEmpty || _busy ? null : () => unawaited(_download(s, pickedEntries)),
            ),
          ],
        ]),
      ),
      if (sum != null && sum.pickEpisodes.isNotEmpty) _pickBanner(context, s, sum),
      if (feedsDown)
        Padding(
          padding: const EdgeInsets.only(bottom: MoSpace.s3),
          child: Text(MoAutoText.feedsDownNote,
              key: const ValueKey('mo-sub-feeds-down'), style: MoText.caption.copyWith(color: c.textTertiary)),
        ),
      Container(
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.lg),
        ),
        clipBehavior: Clip.antiAlias,
        child: rows.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(MoSpace.s6),
                child: Text(MoSubText.noMatched, style: MoText.bodySm.copyWith(color: c.textTertiary)),
              )
            // 窄了不写发布时间（右边有「规则」「最近记录」时这一栏只有 400 多宽）。
            : LayoutBuilder(
                builder: (context, box) => Column(children: [
                  for (var i = 0; i < rows.length; i++)
                    _matchRow(context, s, rows[i], sum?.states ?? const {}, first: i == 0, compact: box.maxWidth < 640),
                ]),
              ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(MoSpace.s2, MoSpace.s4, MoSpace.s2, 0),
        child: Text('${MoSubText.matchedNote}。${MoSubText.recordNote}。', style: MoText.caption.copyWith(color: c.textTertiary)),
      ),
    ]);
  }

  /// 右边（窄了在下面）：「规则」和「最近记录」。
  Widget _side(BuildContext context, MoSubscription s) {
    final c = context.mo;
    Widget title(String t) => Padding(
          padding: const EdgeInsets.only(bottom: MoSpace.s4),
          child: Text(t, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        );
    return Column(key: const ValueKey('mo-sub-side'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      title(MoSubText.rules),
      _MoRuleFacts(rule: s.rule, downloads: widget.downloads, feeds: _s.feeds),
      const SizedBox(height: MoSpace.s8),
      title(MoSubText.recentRecords),
      _MoRecentRecords(key: ValueKey('mo-sub-recent-${s.id}'), subs: _s, sub: s),
    ]);
  }

  Widget _matchRow(BuildContext context, MoSubscription sub, MoRuleCheck ch, Map<String, MoAddedState> states,
      {required bool first, bool compact = false}) {
    final c = context.mo;
    final e = ch.entry;
    final r = e.release;
    final key = e.item.keyHash;
    final picked = _picked.contains(key);
    final dim = MoText.bodySm.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
    // 编码把位深写全（「AVC 8bit」），和「要你挑」的说明、规则里的写法一样。
    final codec = MoVersionSig.of(r).codecLabel;
    final tags = [if (r.resolution != null) r.resolution!, if (codec != null) codec, ...r.subtitleTags];
    return Tooltip(
      message: e.item.title,
      waitDuration: const Duration(milliseconds: 600),
      child: MoPressable(
        key: ValueKey('mo-sub-match-$key'),
        onTap: () => setState(() => picked ? _picked.remove(key) : _picked.add(key)),
        semanticLabel: e.item.title,
        builder: (context, state) => Container(
          height: 40,
          padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s5),
          decoration: BoxDecoration(
            color: state.hovered ? c.stateHover : Colors.transparent,
            border: first ? null : Border(top: BorderSide(color: c.borderSubtle)),
          ),
          child: Row(children: [
            MoCheckBox(value: picked),
            const SizedBox(width: MoSpace.s5),
            // 合集只写认得出的一段集号。
            SizedBox(
                width: 96,
                child: Text((e.isBatch && r.episodeEnd == null ? null : _ep(r)) ?? '', style: MoText.bodySm.copyWith(color: c.textPrimary))),
            // 这一格写字幕组名：从找番建的订阅，订阅源本身就是这个组，用它的组名（标题里的写法常常
            // 认不准）；别的订阅用解析出来的。完整标题只在悬停提示里。规格标签放不下就裁掉，不压到后面的大小上。
            Expanded(
              child: Flex(direction: Axis.horizontal, clipBehavior: Clip.hardEdge, children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(sub.rule.siteRule && sub.rule.groups.isNotEmpty ? sub.rule.groups.first : e.group ?? '—',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                ),
                for (final t in tags) ...[const SizedBox(width: MoSpace.s2), MoTag(t)],
              ]),
            ),
            const SizedBox(width: MoSpace.s4),
            SizedBox(width: 88, child: Text(e.item.size == null ? '—' : MoDlText.bytes(e.item.size!), style: dim)),
            if (!compact)
              SizedBox(width: 148, child: Text(e.item.published == null ? '' : MoFeedText.when(e.item.published!, _now), style: dim)),
            SizedBox(
              width: 140,
              child: Tooltip(
                message: states[key] == MoAddedState.stuck ? MoSubText.stStuckTip : '',
                child: Text(_status(ch, states).$1,
                    key: ValueKey('mo-sub-status-$key'),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.bodySm.copyWith(
                        color: _status(ch, states).$2
                            ? c.statusWarning
                            : ch.willAdd
                                ? c.textPrimary
                                : c.textTertiary)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 一条订阅最近的 5 条记录：哪一集、结果、时间。订阅有变化时重读。
class _MoRecentRecords extends StatefulWidget {
  const _MoRecentRecords({super.key, required this.subs, required this.sub});
  final MoSubscriptions subs;
  final MoSubscription sub;

  @override
  State<_MoRecentRecords> createState() => _MoRecentRecordsState();
}

class _MoRecentRecordsState extends State<_MoRecentRecords> {
  List<MoItemRecord>? _records;

  @override
  void initState() {
    super.initState();
    widget.subs.addListener(_reload);
    unawaited(_reload());
  }

  @override
  void dispose() {
    widget.subs.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final r = await widget.subs.records(ruleId: widget.sub.id, limit: 5);
      if (mounted) setState(() => _records = r);
    } catch (_) {
      if (mounted) setState(() => _records = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final records = _records;
    if (records == null) return const SizedBox(height: 20);
    if (records.isEmpty) return Text(MoSubText.noRecords, style: MoText.bodySm.copyWith(color: c.textTertiary));
    final now = DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final r in records)
        Tooltip(
          message: r.title,
          waitDuration: const Duration(milliseconds: 600),
          child: Padding(
            key: ValueKey('mo-sub-recent-${r.feedId}-${r.keyHash}'),
            padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 64,
                child: Text(r.episode == null ? '—' : MoDlText.episode(moFormatEpisodeNumber(r.episode!)),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              ),
              Expanded(
                child: Text(moRecordResult(widget.subs, r, short: true),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.bodySm.copyWith(color: r.state == 'added' ? c.textSecondary : c.textTertiary)),
              ),
              const SizedBox(width: MoSpace.s4),
              Text(r.actedAt == null ? '' : MoFeedText.when(r.actedAt!, now),
                  style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ]),
          ),
        ),
    ]);
  }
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

/// 详情头部的规则摘要：字幕组、分辨率、字幕语言、几个订阅源、保存到哪和会不会入库。
class _MoRuleFacts extends StatefulWidget {
  const _MoRuleFacts({required this.rule, required this.downloads, this.feeds});
  final MoRule rule;
  final MoDownloads downloads;

  /// 订阅源（来源那一行要知道订阅源还在不在）；null 时用全局的。
  final MoFeeds? feeds;

  @override
  State<_MoRuleFacts> createState() => _MoRuleFactsState();
}

class _MoRuleFactsState extends State<_MoRuleFacts> {
  String? _target;
  bool _inScope = true;
  bool _otherDisk = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_MoRuleFacts old) {
    super.didUpdateWidget(old);
    if (old.rule.savePath != widget.rule.savePath) unawaited(_load());
  }

  Future<void> _load() async {
    final def = await widget.downloads.defaultSavePath();
    final path = widget.rule.savePath.isEmpty ? def : widget.rule.savePath;
    final t = await widget.downloads.saveTargetOf(path);
    if (mounted) {
      setState(() {
        _target = t.state == 'inScope' ? MoSubText.importOk : MoSubText.importNo;
        _inScope = t.state == 'inScope';
        _otherDisk = widget.rule.savePath.isNotEmpty && moDifferentDisk(widget.rule.savePath, def);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final r = widget.rule;
    // 「规则」三行：字幕组和规格；来源；保存到。
    final facts = [
      r.groups.isEmpty ? MoSubText.anyGroup : r.groups.join('、'),
      r.resolutions.isEmpty ? '分辨率${MoSubText.any}' : r.resolutions.join('、'),
      ...moVersionPrefsLabels(r.versionPrefs),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: MoSpace.s5, runSpacing: MoSpace.s2, children: [
        for (final f in facts) Text(f, style: MoText.bodySm.copyWith(color: c.textPrimary)),
      ]),
      const SizedBox(height: MoSpace.s2),
      moRuleSourceText(context, r, feeds: widget.feeds, key: const ValueKey('mo-sub-source-fact')),
      const SizedBox(height: MoSpace.s2),
      Wrap(spacing: MoSpace.s6, runSpacing: MoSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        // 「下完不会入库」前面加黄点。
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (_target != null && !_inScope) ...[
            Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
            const SizedBox(width: MoSpace.s3),
          ],
          Text(MoSubText.saveFact(r.savePath, _target ?? '…'),
              key: const ValueKey('mo-sub-save-fact'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ]),
        if (_otherDisk)
          Text(MoAutoText.diskUnchecked,
              key: const ValueKey('mo-sub-disk-unchecked'), style: MoText.bodySm.copyWith(color: c.textTertiary)),
      ]),
    ]);
  }
}

/// 详情头部第二行：条目本身「Bangumi 条目：番名 · 2026 年 10 月 · TV · 12 集」。只读本地缓存。
class _MoSubjectLine extends StatefulWidget {
  const _MoSubjectLine({required this.follow, required this.downloads});
  final MoFollow follow;
  final MoDownloads downloads;

  @override
  State<_MoSubjectLine> createState() => _MoSubjectLineState();
}

class _MoSubjectLineState extends State<_MoSubjectLine> {
  MoBgmSubject? _subject;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_MoSubjectLine old) {
    super.didUpdateWidget(old);
    if (old.follow.subjectId != widget.follow.subjectId) unawaited(_load());
  }

  Future<void> _load() async {
    final id = widget.follow.subjectId;
    final s = id == null ? null : await widget.downloads.cachedSubject(id);
    if (mounted) setState(() => _subject = s);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.follow;
    final s = _subject;
    final text = f.subjectId == null
        ? MoSubText.notConfirmed
        : s == null
            ? MoSubText.confirmed
            : MoSubText.subjectFull(s);
    return Text(text, key: const ValueKey('mo-sub-subject-line'), style: MoText.caption.copyWith(color: context.mo.textTertiary));
  }
}

// ==================================================================== 对话框

/// 取消订阅（要确认）。返回取消了没有。
Future<bool> moConfirmUnsubscribe(BuildContext context, MoSubscriptions subs, MoSubscription s) async {
  final ok = await moConfirm(
    context,
    title: MoSubText.unsubTitle(s.follow.title),
    body: MoSubText.unsubBody,
    confirmLabel: MoSubText.unsubscribe,
    danger: true,
  );
  if (ok) await subs.remove(s.id);
  return ok;
}

/// 「订阅这部」（[work] 是订阅源分页里那一组）或「编辑规则」（[existing]）。返回订阅（取消了时 null）。
Future<MoSubscription?> moShowSubscribeDialog(
  BuildContext context,
  MoSubscriptions subs,
  MoDownloads downloads, {
  MoFeedGroup? work,
  MoSubscription? existing,
  VoidCallback? onGoSee,
  VoidCallback? onGoTasks,
}) async {
  final r = await showInViewDialog<MoSubscribeResult>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoSubscribeDialog(subs: subs, downloads: downloads, work: work, existing: existing),
  );
  if (r != null && existing == null && context.mounted) {
    final name = r.sub.follow.title;
    BlurSnackBar.show(context, MoSubText.subscribedToast(name), actionText: MoSubText.goSee, onAction: onGoSee);
    unawaited(moDownloadAired(context, subs, r.sub, r.aired, done: (n) => MoAiredText.subscribedToast(name, n), onTasks: onGoTasks));
  }
  return r?.sub;
}

/// 订阅框的结果：建好（或改好）的订阅，和要一起下载的已出的几集（关掉对话框以后再下，不让人等）。
typedef MoSubscribeResult = ({MoSubscription sub, List<MoFeedEntry> aired});

/// 从找番的番剧页订阅要的东西：番剧、字幕组、点的那一行的规格（先填进版本偏好）。
/// 番剧、字幕组、订阅源都是定的，框里没有「更换」、字幕组多选和订阅源勾选。
class MoSiteSubscribe {
  const MoSiteSubscribe({
    required this.subjectId,
    required this.title,
    this.poster,
    required this.groupName,
    required this.sourceLine,
    this.entries = const [],
    this.loadAll,
    this.resolution,
    this.sig = const MoVersionSig(),
    this.otherSubs = 0,
    required this.create,
  });
  final int subjectId;
  final String title;
  final Widget? poster;
  final String groupName;

  /// 第二行灰字「蜜柑计划 · 更新到第 9 集」。
  final String sourceLine;

  /// 这个字幕组的发布（下拉里列出现过的写法、算已出哪几集用）。
  final List<MoFeedEntry> entries;

  /// 页上只显示了一部分发布时，取全部。取不到时照 [entries]。
  final Future<List<MoFeedEntry>> Function()? loadAll;
  final String? resolution;
  final MoVersionSig sig;

  /// 这部番已有几条订阅（「这部番已有 N 条订阅，同一集只下载一份」）。
  final int otherSubs;

  /// 用框里的规则草稿建订阅；[auto] 时打开自动下载。
  final Future<MoSubscription> Function(MoRule draft, {required bool auto}) create;
}

class MoSubscribeDialog extends StatefulWidget {
  const MoSubscribeDialog({super.key, required this.subs, required this.downloads, this.work, this.existing, this.site})
      : assert(work != null || existing != null || site != null);
  final MoSubscriptions subs;
  final MoDownloads downloads;
  final MoFeedGroup? work;
  final MoSubscription? existing;
  final MoSiteSubscribe? site;

  @override
  State<MoSubscribeDialog> createState() => _MoSubscribeDialogState();
}

class _MoSubscribeDialogState extends State<MoSubscribeDialog> {
  MoBgmSubject? _subject;
  bool _looking = false;

  /// 查 Bangumi 时连不上（带「网络设置」）。
  bool _unreachable = false;
  bool _offline = false;
  late String _workTitle;
  late List<String> _aliases;
  final Set<String> _groups = {};
  String? _resolution;

  /// 版本偏好：编码（「HEVC 10bit」这种合成一项）、简繁、字幕封装。
  String? _codec;
  MoScript? _script;
  MoSubPack? _pack;

  /// 「只要选中的版本，没有就不下」。
  bool _strict = false;
  final _cap = TextEditingController();
  bool _capBad = false;
  final _savePath = TextEditingController();
  final _mustContain = TextEditingController();
  final _mustNot = TextEditingController();
  final Set<String> _feedIds = {};
  bool _more = false;
  ({String state, MoSourceRef? source, String relPath})? _target;
  bool _otherDisk = false;
  String _defaultPath = '';
  Timer? _debounce;
  MoEvalContext? _ctx;
  bool _saving = false;
  bool _scrolls = false;
  final _scroll = ScrollController();

  /// 放不下、要滚的时候底部按钮上面出分隔线。每帧之后看一次。
  void _checkScrolls() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final scrolls = _scroll.position.maxScrollExtent > 0;
      if (scrolls != _scrolls) setState(() => _scrolls = scrolls);
    });
  }

  MoSubscriptions get _s => widget.subs;
  bool get _editing => widget.existing != null;

  /// 从找番新订阅。
  bool get _siteNew => widget.site != null;

  /// 按订阅源认的规则（从找番建的）：没有字幕组多选和订阅源勾选，番剧不能换。
  bool get _siteRule => _siteNew || (widget.existing?.rule.siteRule ?? false);

  /// 编辑动漫花园、ACG.RIP 的订阅：字幕组一栏能改（订阅源、关键词照旧只读）。
  bool get _groupsEditableSite => !_siteNew && (widget.existing?.rule.subjectScoped ?? false);

  /// 按番剧认的订阅源里这部番的条目（字幕组候选）。
  List<({MoFeedEntry entry, String feedId})> get _subjectEntries {
    final rule = widget.existing!.rule;
    final m = moSubjectNamesOfRule(rule, null);
    return [for (final e in _s.entriesForRule(rule)) if (m.matches(moSiteReleaseOfEntry(e.entry))) e];
  }

  /// 「自动下载之后的新集」（新订阅时有，编辑规则时没有），默认勾上。
  bool _auto = true;

  /// 「下载已出的 N 集」勾没勾；null：还没点过，照集数定（换了版本集数会变）。点过以后不再替用户改。
  bool? _airedChoice;
  late List<MoFeedEntry> _siteEntries = widget.site?.entries ?? const [];

  /// 按框里现在填的算；本机有什么还没读出来时是空的。
  MoAired get _airedNow {
    final ctx = _ctx;
    if (_editing || ctx == null) return const MoAired();
    return MoAired.of(_siteNew ? _s.checkEntries(_draft, _siteEntries, ctx) : _s.check(_draft, ctx));
  }

  int? get _usable => moUsableBytes(widget.downloads,
      savePath: _savePath.text.trim(), defaultPath: _defaultPath, minFreeBytes: MoAutoDownloader.instance.settings.minFreeBytes);

  bool _airedOn(MoAired a) => a.count > 0 && a.fits(_usable) && (_airedChoice ?? a.count <= MoAired.checkedUpTo);

  /// 这部作品在各订阅源里的条目（含订阅源 id）。
  List<({MoFeedEntry entry, String feedId})> get _workEntries {
    final want = {for (final a in _aliases) moNormalizeWork(a)};
    final seen = <String>{};
    final out = <({MoFeedEntry entry, String feedId})>[];
    for (final v in _s.feeds.feeds) {
      for (final g in v.groups) {
        for (final e in g.entries) {
          // 老订阅的别名是按旧的解析结果存的：几种写法有一个对得上就算。
          if (!e.titleKeys.any(want.contains)) continue;
          if (seen.add(e.item.keyHash)) out.add((entry: e, feedId: v.feed.id));
        }
      }
    }
    return out;
  }

  /// 有这部作品的订阅源（不去重：同一个种子在几个订阅源里都有时，几个都算）。
  Set<String> get _feedsWithWork {
    final want = {for (final a in _aliases) moNormalizeWork(a)};
    return {
      for (final v in _s.feeds.feeds)
        if (v.groups.any((g) => g.title != null && want.contains(moNormalizeWork(g.title!)))) v.feed.id,
    };
  }

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _workTitle = ex.follow.title;
      _aliases = ex.rule.aliases;
      _groups.addAll(ex.rule.groups);
      _resolution = ex.rule.resolutions.isEmpty ? null : ex.rule.resolutions.first;
      final prefs = ex.rule.versionPrefs;
      _codec = prefs.codecLabel;
      // 旧规则里的「字幕语言」搬到「简繁」上。
      _script = prefs.script ?? moScriptOfTags(ex.rule.subtitleLangs);
      _pack = prefs.pack;
      _strict = ex.rule.strictVersions;
      _cap.text = '${ex.rule.totalCap}';
      _savePath.text = ex.rule.savePath;
      _mustContain.text = ex.rule.mustContain.join(' ');
      _mustNot.text = ex.rule.mustNot.join(' ');
      _feedIds.addAll(ex.rule.feedIds);
      _more = true;
      if (ex.follow.subjectId != null) {
        _subject = MoBgmSubject(id: ex.follow.subjectId!, name: ex.follow.title);
        // 详情（年份、类型、集数）从 Bangumi 缓存里拿，不联网。
        unawaited(widget.downloads.cachedSubject(ex.follow.subjectId!).then((s) {
          if (s != null && mounted) setState(() => _subject = s);
        }));
      }
    } else if (widget.site != null) {
      final site = widget.site!;
      if (site.loadAll case final load?) {
        // 这时正在搭界面，取的那边要刷新版本表，等搭完再去。
        unawaited(Future.microtask(load).then((all) {
          if (mounted && all.isNotEmpty) setState(() => _siteEntries = all);
        }));
      }
      _workTitle = site.title;
      _aliases = const [];
      _resolution = site.resolution;
      _codec = site.sig.codecLabel;
      _script = site.sig.script;
      _pack = site.sig.pack;
    } else {
      final w = widget.work!;
      _workTitle = w.title ?? '';
      _aliases = [if (w.title != null) w.title!];
      final entries = _workEntries;
      _feedIds.addAll(_feedsWithWork);
      // 默认勾上条目最多的那个字幕组，分辨率用它的。
      final counts = <String, int>{};
      for (final e in entries) {
        final g = e.entry.group;
        if (g != null) counts[g] = (counts[g] ?? 0) + 1;
      }
      if (counts.isNotEmpty) {
        final top = (counts.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
        _groups.add(top);
        final res = <String, int>{};
        for (final e in entries) {
          if (e.entry.group == top && e.entry.resolution != null) res[e.entry.resolution!] = (res[e.entry.resolution!] ?? 0) + 1;
        }
        if (res.isNotEmpty) _resolution = (res.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
      }
      unawaited(_findSubject(entries.isEmpty ? _workTitle : entries.first.entry.item.title));
    }
    unawaited(_initPath());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _savePath.dispose();
    _mustContain.dispose();
    _mustNot.dispose();
    super.dispose();
  }

  Future<void> _findSubject(String title) async {
    setState(() => _looking = true);
    // 媒体库里认得就不联网；不认得、联网识别开着才查（只发作品名，照媒体库识别的规矩）。
    final g = await widget.downloads.guess(title);
    final online = g == null ? await widget.downloads.onlineRecognitionEnabled() : true;
    if (!mounted) return;
    setState(() {
      _looking = false;
      _subject = g?.subject;
      _offline = g == null && !online;
      _unreachable = g == null && online && widget.downloads.lastGuessUnreachable;
      if (g != null) _workTitle = g.subject.displayName;
    });
    await _loadContext();
  }

  Future<void> _pickSubject() async {
    final g = await showInViewDialog<MoDownloadGuess>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoPickSubjectDialog(
        downloads: widget.downloads,
        initial: _subject == null ? null : MoDownloadGuess(subject: _subject!),
      ),
    );
    if (g != null && mounted) {
      setState(() {
        _subject = g.subject;
        _workTitle = g.subject.displayName;
        _offline = false;
      });
      await _loadContext();
    }
  }

  int? get _subjectId => _siteNew ? widget.site!.subjectId : _subject?.id ?? widget.existing?.follow.subjectId;

  /// 这部番本机有哪几集、下载里有什么。换了番剧要重读。
  Future<void> _loadContext() async {
    final id = _subjectId;
    final ctx = await _s.contextFor(subjectId: id, ruleId: widget.existing?.id);
    if (mounted && _subjectId == id) setState(() => _ctx = ctx);
  }

  Future<void> _initPath() async {
    _defaultPath = await widget.downloads.defaultSavePath();
    // 规则没写保存位置时用的是 qBittorrent 的默认保存位置，框里照样写出来。
    if (_editing && _savePath.text.trim().isEmpty) _savePath.text = _defaultPath;
    if (!_editing) {
      final saved = await widget.downloads.settings.savePath();
      _savePath.text = saved.isNotEmpty ? saved : _defaultPath;
    }
    await _loadContext();
    await _checkPath();
  }

  void _onPathChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_checkPath()));
    setState(() {});
  }

  Future<void> _checkPath() async {
    final path = _savePath.text.trim().isEmpty ? _defaultPath : _savePath.text.trim();
    final t = await widget.downloads.saveTargetOf(path);
    if (!mounted) return;
    setState(() {
      _target = t;
      _otherDisk = moDifferentDisk(path, _defaultPath);
    });
  }

  List<String> _words(String s) => [for (final w in s.split(RegExp(r'\s+'))) if (w.trim().isNotEmpty) w.trim()];

  MoRule get _draft {
    final now = DateTime.now();
    // 从番剧页订阅的条目就是这部番、这个字幕组的，不再比作品名和组名。
    final base = widget.existing?.rule ?? MoRule(id: 'draft', followId: 'draft', feedScoped: _siteNew, createdAt: now, updatedAt: now);
    return base.copyWith(
      feedIds: _feedIds.toList(),
      aliases: _aliases,
      groups: _groups.toList(),
      resolutions: [if (_resolution != null) _resolution!],
      // 「字幕语言」并进了「简繁」：存规则时清掉旧的一项。
      subtitleLangs: const [],
      versionPrefs: MoVersionPrefs(
        codec: MoVersionPrefs.parseCodecLabel(_codec).codec,
        bitDepth: MoVersionPrefs.parseCodecLabel(_codec).bitDepth,
        script: _script,
        pack: _pack,
      ),
      mustContain: _words(_mustContain.text),
      mustNot: _words(_mustNot.text),
      savePath: _savePath.text.trim() == _defaultPath ? '' : _savePath.text.trim(),
      strictVersions: _strict && _hasPrefs,
      totalCap: _capValue ?? (_siteNew ? MoAutoDownloader.instance.settings.defaultTotalCap : base.totalCap),
    );
  }

  bool get _hasPrefs => _codec != null || _script != null || _pack != null;
  int? get _capValue {
    final v = int.tryParse(_cap.text.trim());
    return v == null || v < 1 ? null : v;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _saveNow();
    } catch (e) {
      // 写订阅库失败（比如外部进程占着库超过 busy_timeout）：记日志，不弹东西；「保存」放回来，对话框留着，可以再点
      debugPrint('[MoSubscriptions] 订阅没保存成：${e.runtimeType}');
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveNow() async {
    final d = _draft;
    final a = _airedNow;
    final aired = _airedOn(a) ? a.entries : const <MoFeedEntry>[];
    MoSubscription result;
    if (_siteNew) {
      result = await widget.site!.create(d, auto: _auto);
    } else if (_editing) {
      final ex = widget.existing!;
      await _s.updateRule(d);
      if (_subject?.id != ex.follow.subjectId || _workTitle != ex.follow.title) {
        await _s.updateFollow(ex.follow.copyWith(subjectId: _subject?.id, clearSubject: _subject == null, title: _workTitle));
      }
      result = _s.byId(ex.id)!;
    } else {
      result = await _s.create(
        title: _workTitle,
        subjectId: _subject?.id,
        feedIds: d.feedIds,
        aliases: d.aliases,
        groups: d.groups,
        resolutions: d.resolutions,
        subtitleLangs: d.subtitleLangs,
        versionPrefs: d.versionPrefs,
        mustContain: d.mustContain,
        mustNot: d.mustNot,
        savePath: d.savePath,
        totalCap: _capValue ?? MoAutoDownloader.instance.settings.defaultTotalCap,
        strictVersions: d.strictVersions,
      );
      if (_auto) {
        await _s.setAuto(result, true);
        result = _s.byId(result.id) ?? result;
      }
    }
    if (mounted) Navigator.of(context).pop<MoSubscribeResult>((sub: result, aired: aired));
  }

  Future<void> _unsubscribe() async {
    final ex = widget.existing!;
    if (await moConfirmUnsubscribe(context, _s, ex) && mounted) Navigator.of(context).pop();
  }

  Widget _section(BuildContext context, String title, {String? hint}) {
    final c = context.mo;
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s6, bottom: MoSpace.s3),
      child: Row(children: [
        Text(title, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        if (hint != null) ...[
          const SizedBox(width: MoSpace.s4),
          Flexible(child: Text(hint, style: MoText.caption.copyWith(color: c.textTertiary))),
        ],
      ]),
    );
  }

  Widget _subjectBlock(BuildContext context) {
    final c = context.mo;
    final s = _subject;
    Widget body;
    Widget? action;
    if (_looking) {
      body = Row(children: [
        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
        const SizedBox(width: MoSpace.s4),
        Text(MoSubText.looking, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      ]);
    } else if (s != null) {
      body = Row(children: [
        MoDlPoster(path: widget.downloads.posterOfSubject(s.id), recognized: true),
        const SizedBox(width: MoSpace.s5),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            Text(MoSubText.subjectMeta(s), style: MoText.caption.copyWith(color: c.textTertiary)),
          ]),
        ),
      ]);
      // 从找番建的订阅，番剧是定的。
      action = _siteRule
          ? null
          : MoButton(label: MoSubText.change, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_pickSubject()));
    } else {
      body = Text(
          _offline
              ? MoSubText.offlineUnknown
              : _unreachable
                  ? MoSubText.unreachable
                  : MoSubText.notFound,
          key: const ValueKey('mo-sub-subject-text'),
          style: MoText.bodySm.copyWith(color: c.textSecondary));
      action = _unreachable
          ? MoSetControls(children: [
              const MoNetSettingsButton(),
              MoButton(label: MoSubText.pick, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_pickSubject())),
            ])
          : _offline
          ? MoButton(
              label: MoSubText.goSettings,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => MoSettingsRouter.open(UnifiedSettingEntryIds.remoteMediaLibrary),
            )
          : MoButton(label: MoSubText.pick, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_pickSubject()));
    }
    return Container(
      key: const ValueKey('mo-sub-subject'),
      padding: const EdgeInsets.all(MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [Expanded(child: body), if (action != null) action]),
    );
  }

  /// 从找番订阅时上面那块：小海报、字幕组名、「蜜柑计划 · 更新到第 9 集」，只读。
  Widget _siteBlock(BuildContext context) {
    final c = context.mo;
    final site = widget.site!;
    return Container(
      key: const ValueKey('mo-sub-site'),
      padding: const EdgeInsets.all(MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [
        if (site.poster != null) ...[SizedBox(width: 36, height: 54, child: site.poster), const SizedBox(width: MoSpace.s5)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(site.groupName, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            Text(site.sourceLine, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ]),
        ),
      ]),
    );
  }

  /// 「编辑规则」里从找番建的订阅：只读的一行「来源　蜜柑计划 · 晨星字幕组」。
  Widget _siteSourceLine(BuildContext context) {
    final c = context.mo;
    final ex = widget.existing!;
    final name = [
      for (final id in ex.rule.feedIds)
        if (_s.feeds.view(id)?.feed case final f? when f.isSite) f.siteName,
    ].firstOrNull;
    return Padding(
      key: const ValueKey('mo-sub-site-source'),
      padding: const EdgeInsets.only(top: MoSpace.s6),
      child: Row(children: [
        Text(MoSubText.source, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(width: MoSpace.s5),
        Flexible(
          child: ex.rule.subjectScoped || moRuleSource(ex.rule, _s.feeds).removed
              ? moRuleSourceText(context, ex.rule, feeds: _s.feeds, style: MoText.bodySm.copyWith(color: c.textPrimary))
              : Text(MoSubText.siteSource(name ?? (ex.rule.groups.isEmpty ? '' : ex.rule.groups.first)),
                  style: MoText.bodySm.copyWith(color: c.textPrimary)),
        ),
      ]),
    );
  }

  /// 新订阅时最下面的两个勾选：下载已出的、自动下载之后的。总开关暂停着时写一句，不替用户动总开关。
  Widget _pickCard(BuildContext context, MoAired aired, bool airedOn) {
    final st = MoAutoDownloader.instance.settings;
    return Padding(
      key: const ValueKey('mo-sub-picks'),
      padding: const EdgeInsets.only(top: MoSpace.s6),
      child: MoPickCard(children: [
        if (!aired.isEmpty)
          MoAiredTile(
            key: const ValueKey('mo-sub-aired'),
            aired: aired,
            value: airedOn,
            usable: _usable,
            pickNote: MoAiredText.pickLater,
            onChanged: (v) => setState(() => _airedChoice = v),
          ),
        MoPickTile(
          key: const ValueKey('mo-sub-auto'),
          value: _auto,
          title: MoAiredText.autoTitle,
          note: MoSubText.autoNote(st.interval.inMinutes, st.perRule, _capValue ?? st.defaultTotalCap),
          onChanged: (v) => setState(() => _auto = v),
          extras: [if (_auto && !st.enabled) const MoAutoPausedNote(MoSubText.autoGlobalOff, key: ValueKey('mo-sub-auto-global-off'))],
        ),
      ]),
    );
  }

  Widget _groupList(BuildContext context, List<({MoFeedEntry entry, String feedId})> entries) {
    final c = context.mo;
    final byGroup = <String, List<MoFeedEntry>>{};
    for (final e in entries) {
      final g = e.entry.group;
      if (g != null) (byGroup[g] ??= []).add(e.entry);
    }
    for (final g in _groups) {
      byGroup.putIfAbsent(g, () => []);
    }
    final names = byGroup.keys.toList()..sort((a, b) => byGroup[b]!.length - byGroup[a]!.length);
    return Container(
      decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (var i = 0; i < names.length; i++)
          Builder(builder: (context) {
            final g = names[i];
            final list = byGroup[g]!..sort((a, b) => (b.episode ?? 0).compareTo(a.episode ?? 0));
            final latest = list.isEmpty ? null : list.first;
            final tags = <String>{for (final e in list) ...[if (e.resolution != null) e.resolution!, ...e.release.subtitleTags]};
            final on = _groups.contains(g);
            return MoPressable(
              key: ValueKey('mo-sub-group-$g'),
              onTap: () => setState(() => on ? _groups.remove(g) : _groups.add(g)),
              semanticLabel: g,
              builder: (context, state) => Container(
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s4),
                decoration: BoxDecoration(
                  color: state.hovered ? c.stateHover : Colors.transparent,
                  border: i == 0 ? null : Border(top: BorderSide(color: c.borderSubtle)),
                ),
                child: Row(children: [
                  MoCheckBox(value: on),
                  const SizedBox(width: MoSpace.s5),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                      Text(
                        MoSubText.groupLine(list.length, latest == null ? null : _ep(latest.release),
                            latest?.item.published == null ? null : MoFeedText.when(latest!.item.published!, DateTime.now())),
                        style: MoText.caption.copyWith(color: c.textTertiary),
                      ),
                    ]),
                  ),
                  for (final t in tags.take(3)) ...[const SizedBox(width: MoSpace.s2), MoTag(t)],
                ]),
              ),
            );
          }),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    // 动漫花园、ACG.RIP 的订阅（按番剧认）：字幕组能改（组名是从标题认的，可能认错或改名），
    // 候选是它订阅源里这部番的条目（照番剧页同一套筛选）。
    final entries = _groupsEditableSite
        ? _subjectEntries
        : _siteRule
            ? const <({MoFeedEntry entry, String feedId})>[]
            : _workEntries;
    // 下拉里的写法：从找番订阅时用这个组的发布；编辑从找番建的订阅时用它的订阅源里的条目。
    final releases = _siteNew
        ? [for (final e in _siteEntries) e.release]
        : _siteRule
            ? [for (final e in _s.entriesForRule(widget.existing!.rule)) e.entry.release]
            : [for (final e in entries) e.entry.release];
    final resolutions = <String>{for (final r in releases) if (r.resolution != null) r.resolution!, if (_resolution != null) _resolution!}.toList()
      ..sort();
    // 选项只列「不限」加订阅源里这部番实际出现过的写法，出现得多的在前；规则里存着的照样列。
    List<T> byCount<T>(Iterable<T?> values, T? keep) {
      final count = <T, int>{};
      for (final v in values) {
        if (v != null) count[v] = (count[v] ?? 0) + 1;
      }
      if (keep != null) count.putIfAbsent(keep, () => 0);
      return count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
    }

    final sigs = [for (final r in releases) MoVersionSig.of(r)];
    final codecs = byCount<String>(sigs.map((v) => v.codecLabel), _codec);
    final scripts = byCount<MoScript>(sigs.map((v) => v.script), _script);
    final packs = byCount<MoSubPack>(sigs.map((v) => v.pack), _pack);
    final feedsWithWork = {..._feedsWithWork, ..._feedIds};
    final titles = moFeedTitles([for (final v in _s.feeds.feeds) v.feed]);
    String? note;
    if (_siteNew && widget.site!.otherSubs > 0) note = MoSubText.otherSubsNote(widget.site!.otherSubs);
    if (_editing && _ctx != null) {
      final checks = _s.check(_draft, _ctx!);
      final sum = MoSubSummary(checks: checks);
      note = MoSubText.editNote(sum.matched.length, sum.notYet);
    }
    final t = _target;
    final aired = _airedNow;
    final airedOn = _airedOn(aired);
    _checkScrolls();
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: _editing ? MoSubText.editTitle(_workTitle) : MoSubText.dialogTitle(_workTitle),
      showClose: true,
      autofocus: false,
      body: ConstrainedBox(
        // 对话框到窗口高减上下留白；还放不下时滚动，底部按钮上面出一条分隔线。
        constraints: BoxConstraints(maxHeight: (MediaQuery.sizeOf(context).height - 260).clamp(280.0, 1200.0)),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            _checkScrolls();
            return false;
          },
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Flexible(
          child: SingleChildScrollView(
          controller: _scroll,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_siteNew) ...[
              const SizedBox(height: MoSpace.s3),
              _siteBlock(context),
            ] else ...[
              _section(context, MoSubText.whichAnime),
              _subjectBlock(context),
            ],
            if (_siteRule && !_siteNew) _siteSourceLine(context),
            if (!_siteRule || _groupsEditableSite) ...[
              _section(context, MoSubText.groups, hint: MoSubText.groupsHint),
              _groupList(context, entries),
            ],
            const SizedBox(height: MoSpace.s5),
            Row(children: [
              Expanded(
                child: MoField(
                  label: MoSubText.resolution,
                  child: MoSelect<String?>(
                    key: const ValueKey('mo-sub-resolution'),
                    value: _resolution,
                    semanticLabel: MoSubText.resolution,
                    options: [const MoSelectOption(null, MoSubText.any), for (final r in resolutions) MoSelectOption(r, r)],
                    onChanged: (v) => setState(() => _resolution = v),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s5),
              Expanded(
                child: MoField(
                  label: MoSubText.codec,
                  child: MoSelect<String?>(
                    key: const ValueKey('mo-sub-codec'),
                    value: _codec,
                    semanticLabel: MoSubText.codec,
                    options: [const MoSelectOption(null, MoSubText.any), for (final v in codecs) MoSelectOption(v, v)],
                    onChanged: (v) => setState(() => _codec = v),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: MoSpace.s5),
            Row(children: [
              Expanded(
                child: MoField(
                  label: MoSubText.script,
                  child: MoSelect<MoScript?>(
                    key: const ValueKey('mo-sub-script'),
                    value: _script,
                    semanticLabel: MoSubText.script,
                    options: [
                      const MoSelectOption(null, MoSubText.any),
                      for (final v in scripts) MoSelectOption(v, v == MoScript.both ? MoSubText.scriptBoth : v.label),
                    ],
                    onChanged: (v) => setState(() => _script = v),
                  ),
                ),
              ),
              const SizedBox(width: MoSpace.s5),
              Expanded(
                child: MoField(
                  label: MoSubText.pack,
                  child: MoSelect<MoSubPack?>(
                    key: const ValueKey('mo-sub-pack'),
                    value: _pack,
                    semanticLabel: MoSubText.pack,
                    options: [const MoSelectOption(null, MoSubText.any), for (final v in packs) MoSelectOption(v, v.label)],
                    onChanged: (v) => setState(() => _pack = v),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: MoSpace.s3),
            Text(
                MoAutoText.versionNote(
                    strict: _strict && _hasPrefs, waitMinutes: MoAutoDownloader.instance.settings.preferWaitMinutes),
                key: const ValueKey('mo-sub-version-note'),
                style: MoText.caption.copyWith(color: context.mo.textTertiary)),
            const SizedBox(height: MoSpace.s3),
            Tooltip(
              message: _hasPrefs ? '' : MoAutoText.strictDisabled,
              child: MoPressable(
                key: const ValueKey('mo-sub-strict'),
                onTap: _hasPrefs ? () => setState(() => _strict = !_strict) : null,
                semanticLabel: MoAutoText.strict,
                builder: (context, state) => Opacity(
                  opacity: _hasPrefs ? 1 : 0.45,
                  child: Row(children: [
                    MoCheckBox(value: _strict && _hasPrefs),
                    const SizedBox(width: MoSpace.s4),
                    Text(MoAutoText.strict, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                  ]),
                ),
              ),
            ),
            _section(context, MoSubText.saveTo),
            MoTextInput(key: const ValueKey('mo-sub-path'), controller: _savePath, onChanged: (_) => _onPathChanged()),
            const SizedBox(height: MoSpace.s3),
            if (t != null)
              Row(children: [
                Expanded(
                  child: Text(
                    t.state == 'inScope'
                        ? MoSubText.willImport(
                            '${MoSourceName.of(t.source!)}${t.relPath.isEmpty ? '' : ' · ${t.relPath}'}')
                        : t.state == 'notInScope'
                            ? MoSubText.notInScope
                            : MoSubText.unmapped,
                    key: const ValueKey('mo-sub-target'),
                    style: MoText.caption.copyWith(color: t.state == 'inScope' ? c.textTertiary : c.statusWarning),
                  ),
                ),
                if (t.state != 'inScope')
                  MoButton(
                    label: t.state == 'notInScope' ? MoSubText.goPick : MoSubText.goSettings,
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: () => MoSettingsRouter.open(
                        t.state == 'notInScope' ? UnifiedSettingEntryIds.remoteMediaLibrary : UnifiedSettingEntryIds.downloader),
                  ),
              ]),
            if (_otherDisk) ...[
              const SizedBox(height: MoSpace.s2),
              Text(MoSubText.otherDisk, key: const ValueKey('mo-sub-other-disk'), style: MoText.caption.copyWith(color: c.textTertiary)),
            ],
            if (!_editing) _pickCard(context, aired, airedOn),
            const SizedBox(height: MoSpace.s5),
            // 从找番订阅时「更多条件」是左下角的幽灵键。
            if (!_siteNew)
            MoPressable(
              key: const ValueKey('mo-sub-more-toggle'),
              onTap: () => setState(() => _more = !_more),
              semanticLabel: MoSubText.more,
              builder: (context, state) => Row(children: [
                Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textSecondary),
                const SizedBox(width: MoSpace.s2),
                Text(MoSubText.more, style: MoText.bodySm.copyWith(color: state.hovered ? c.textPrimary : c.textSecondary)),
              ]),
            ),
            if (_more) ...[
              if (!_siteRule) _section(context, MoSubText.fromFeeds),
              if (!_siteRule)
              for (final id in feedsWithWork)
                MoPressable(
                  key: ValueKey('mo-sub-feed-$id'),
                  onTap: () => setState(() => _feedIds.contains(id) ? _feedIds.remove(id) : _feedIds.add(id)),
                  semanticLabel: titles[id] ?? id,
                  builder: (context, state) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                    child: Row(children: [
                      MoCheckBox(value: _feedIds.contains(id)),
                      const SizedBox(width: MoSpace.s4),
                      Text(titles[id] ?? id, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    ]),
                  ),
                ),
              const SizedBox(height: MoSpace.s4),
              Row(children: [
                Expanded(
                  child: MoField(
                    label: MoSubText.mustContain,
                    hint: MoSubText.mustContainHint,
                    child: MoTextInput(key: const ValueKey('mo-sub-must'), controller: _mustContain, onChanged: (_) => setState(() {})),
                  ),
                ),
                const SizedBox(width: MoSpace.s5),
                Expanded(
                  child: MoField(
                    label: MoSubText.mustNot,
                    hint: MoSubText.mustNotHint,
                    child: MoTextInput(key: const ValueKey('mo-sub-mustnot'), controller: _mustNot, onChanged: (_) => setState(() {})),
                  ),
                ),
              ]),
              if (!_siteNew) const SizedBox(height: MoSpace.s5),
              if (!_siteNew)
              Row(children: [
                Text(MoAutoText.capField, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                const SizedBox(width: MoSpace.s5),
                MoTextInput(
                  key: const ValueKey('mo-sub-cap'),
                  controller: _cap,
                  width: moNumberFieldWidth,
                  unit: MoAutoText.unitItems,
                  error: _capBad,
                  onChanged: (_) => setState(() => _capBad = _capValue == null),
                ),
                if (_capBad) ...[
                  const SizedBox(width: MoSpace.s5),
                  Text(MoAutoText.badNumber, style: MoText.caption.copyWith(color: c.statusDanger)),
                ],
              ]),
            ],
            if (note != null) ...[
              const SizedBox(height: MoSpace.s6),
              Text(note, key: const ValueKey('mo-sub-note'), style: MoText.caption.copyWith(color: c.textTertiary)),
            ],
          ]),
          ),
          ),
          if (_scrolls) Divider(key: const ValueKey('mo-sub-scroll-divider'), height: 1, thickness: 1, color: c.borderSubtle),
          ]),
        ),
      ),
      actions: [
        if (_editing) ...[
          // 左下角红字的「取消订阅」。
          MoPressable(
            key: const ValueKey('mo-sub-unsubscribe'),
            onTap: () => unawaited(_unsubscribe()),
            semanticLabel: MoSubText.unsubscribe,
            builder: (context, state) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
              child: Text(MoSubText.unsubscribe,
                  style: MoText.body.copyWith(
                      color: context.mo.statusDanger, decoration: state.hovered ? TextDecoration.underline : null)),
            ),
          ),
          const Spacer(),
        ],
        if (_siteNew) ...[
          MoButton(
            key: const ValueKey('mo-sub-more-toggle'),
            label: MoSubText.more,
            kind: MoButtonKind.ghost,
            trailingIcon: _more ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            onTap: () => setState(() => _more = !_more),
          ),
          const Spacer(),
        ],
        MoButton(label: MoSubText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-sub-save'),
          label: _editing ? MoSubText.save : airedOn ? MoAiredText.subscribe(aired.count) : MoSubText.ok,
          kind: MoButtonKind.primary,
          onTap: _saving || (!_siteRule && _feedIds.isEmpty) ? null : () => unawaited(_save()),
        ),
      ],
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

/// 试运行对话框（只给人看，不加任何任务）。
Future<void> moShowDryRun(BuildContext context, MoSubscriptions subs, MoSubscription s) async {
  final checks = await subs.dryRun(s);
  if (!context.mounted) return;
  final notFetched = s.rule.feedIds.any((id) => subs.feeds.view(id)?.items == null);
  await showInViewDialog<void>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoDryRunDialog(title: s.follow.title, checks: checks, notFetched: notFetched),
  );
}

class MoDryRunDialog extends StatelessWidget {
  const MoDryRunDialog({super.key, required this.title, required this.checks, this.notFetched = false});
  final String title;
  final List<MoRuleCheck> checks;
  final bool notFetched;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final add = checks.where((ch) => ch.willAdd).toList();
    final picks = checks.where((ch) => ch.skip == MoSkipReason.needsPick).toList();
    final pickEps = {for (final ch in picks) ch.entry.episode}.length;
    final skip = checks.where((ch) => !ch.willAdd && ch.skip != MoSkipReason.needsPick).toList();
    Widget row(MoRuleCheck ch, {required bool withReason}) {
      final e = ch.entry;
      final v = MoVersionSig.of(e.release).label;
      final spec = [e.group ?? e.item.title, if (e.resolution != null) e.resolution!, if (ch.skip == MoSkipReason.needsPick && v.isNotEmpty) v]
          .join(' ');
      return Tooltip(
        message: e.item.title,
        waitDuration: const Duration(milliseconds: 600),
        child: Container(
          height: 36,
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
          child: Row(children: [
            SizedBox(width: 88, child: Text(_ep(e.release) ?? '', style: MoText.bodySm.copyWith(color: c.textPrimary))),
            Expanded(child: Text(spec, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary))),
            if (withReason)
              SizedBox(
                width: 200,
                child: Text(ch.skip == MoSkipReason.needsPick ? MoSubText.versionsN(ch.versions.length) : moSkipText(ch.skip!, ch.detail),
                    maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: MoText.bodySm.copyWith(color: c.textTertiary)),
              ),
          ]),
        ),
      );
    }

    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoSubText.dryRunTitle(title),
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (notFetched) ...[
              Text(MoSubText.notFetched, key: const ValueKey('mo-dry-not-fetched'), style: MoText.bodySm.copyWith(color: c.statusWarning)),
              const SizedBox(height: MoSpace.s4),
            ],
            Text(MoSubText.dryRunLead, style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s6),
            Text(MoSubText.willDownload(add.length),
                key: const ValueKey('mo-dry-add'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s3),
            if (add.isEmpty)
              Text(MoSubText.nothingToDownload, style: MoText.bodySm.copyWith(color: c.textTertiary))
            else
              for (final ch in add) row(ch, withReason: false),
            if (picks.isNotEmpty) ...[
              const SizedBox(height: MoSpace.s6),
              Text(MoSubText.pickSection(pickEps),
                  key: const ValueKey('mo-dry-pick'), style: MoText.bodySm.copyWith(color: c.statusWarning)),
              const SizedBox(height: MoSpace.s3),
              for (final ch in picks) row(ch, withReason: true),
            ],
            const SizedBox(height: MoSpace.s6),
            Text(MoSubText.willSkip(skip.length),
                key: const ValueKey('mo-dry-skip'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: MoSpace.s3),
            for (final ch in skip) row(ch, withReason: true),
          ]),
        ),
      ),
      actions: [
        MoButton(
          key: const ValueKey('mo-dry-close'),
          label: MoSubText.close,
          kind: MoButtonKind.secondary,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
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
