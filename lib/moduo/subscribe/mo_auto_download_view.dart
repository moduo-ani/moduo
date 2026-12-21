import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';

/// 设置里「订阅」那一页的 id（[MoSettingsRouter.open] 用）。
const String moSubscriptionSettingsId = 'subscriptions';

/// 文案。
abstract final class MoAutoText {
  // 「自动下载」卡片
  static const title = '自动下载';
  static String intervalText(int minutes) => minutes % 60 == 0 ? '${minutes ~/ 60} 小时' : '$minutes 分钟';
  static String onLine(int n, int intervalMinutes, String? next) => [
        '$n 个订阅',
        if (next != null) '下次检查 $next',
      ].join(' · ');
  static const onNone = '没有订阅打开自动下载';
  static const off = '已全部暂停';
  static const pauseAll = '全部暂停';
  static const resumeAll = '恢复';
  static const settings = '设置';
  static const colAuto = '自动下载';
  static const colNow = '状态';
  static const turnOn = '打开这条订阅的自动下载';
  static const turnOff = '关掉这条订阅的自动下载';

  // 停下的原因
  static String pausedReason(String? reason, int cap) {
    final other = MoAutoPause.otherWorkOf(reason);
    if (other != null) return '匹配到其他番剧（$other）';
    final ep = MoAutoPause.outOfRangeOf(reason);
    if (ep != null) return '匹配到超出集数的条目（第 $ep 集）';
    final n = MoAutoPause.tooManyCount(reason);
    if (n != null) return '一轮匹配 $n 条，规则可能太宽';
    return '已达累计上限（$cap 条）';
  }

  static String rowPaused(String? reason, int cap) => '自动下载已停：${pausedReason(reason, cap)}';
  static String bannerOne(String name, String? reason, int cap) => '「$name」已停止自动下载：${pausedReason(reason, cap)}';
  static String bannerMany(int n) => '$n 条订阅已停止自动下载';
  static const view = '查看';
  static String diskBanner(String free, int min) => '剩余空间 $free，低于 $min GB，自动下载已暂停';
  static const qbitBanner = '下载器没有回应，自动下载已暂停';
  static const qbitIdleBanner = '下载器没有在运行，自动下载已暂停';
  static const missingSuffix = '自动下载已暂停';
  static String toast(String name) => '「$name」已停止自动下载';

  // 列表第一行、第二行
  static String waiting(Duration left) => '等待选中的版本，还剩 ${_dur(left)}';
  static const waitingNoTime = '等待选中的版本';

  /// 详情状态格。
  static String waitShort(Duration left) => '等待 ${_dur(left)}';
  static String firstCame(String ep, String what) => '第 $ep 集先到的是$what';
  static String feedsDown(int minutes) => '订阅源连不上，${minutes <= 0 ? '马上' : '${_dur(Duration(minutes: minutes))}后'}重试';
  static String autoAdded(int n) => '自动添加 $n 条';

  // 详情
  static String detailSwitch(int added, int cap) => '自动下载 · 已添加 $added / $cap';
  static String detailCap(int cap) => '已达累计上限（$cap 条），自动下载已停';
  static String detailTooMany(int n) => '一轮匹配 $n 条（上限 5 条），未添加，自动下载已停';

  /// 匹配错了停下的：原因加「未添加，自动下载已停」。
  static String detailTooWide(String? reason, int cap) => '${pausedReason(reason, cap)}，未添加，自动下载已停';

  /// 积压：每轮上限没加完的，下一轮接着下。
  static String backlog(int n) => '还有 $n 集未下载';
  static const changeCap = '改上限';
  static const editRule = '编辑规则';
  static const reopen = '继续';
  static const feedsDownNote = '订阅源连不上，显示上次的结果';
  static String inWait(int n) => '$n 集等待中';
  static const diskUnchecked = '无法检查此位置的剩余空间';

  // 打开确认框
  static String enableTitle(String name) => '打开自动下载 · $name';
  static String enableNote(int perRule, int cap) => '之后的新集自动下载，每轮最多 $perRule 条，累计最多 $cap 条';
  static String enableAnd(int n) => '打开并下载 $n 集';
  static const globalOff = '自动下载已全部暂停，在「下载 → 订阅」恢复后生效';
  static const cancel = '取消';
  static const enable = '打开';

  // 提示条
  static String addedToast(int n) => '已自动添加 $n 个任务';
  static const goSee = '查看';

  // 设置
  static const pageTitle = '订阅';
  static const pageLead = '摩多运行时（含托盘）定时检查订阅源并添加新集';
  static const gAuto = '自动下载';
  static const pauseRow = '暂停全部自动下载';
  static const pauseRowDesc = '不再添加新集，已有的任务照常下载和做种';
  static const interval = '检查间隔';
  static const wait = '等待选中的版本';
  static const waitDesc = '先到的不是选中版本时的等待时间，超时下载先到的';
  static const noWait = '不等';
  static const gLimits = '数量上限';
  static const perRound = '每轮，全部订阅';
  static const perRoundDesc = '多出的留到下一轮';
  static const perRule = '每轮，每条订阅';
  // 两条规矩都写上：上限是这里填的数；另有固定的防误匹配，一轮匹配到 5 条以上时一条不加、停下这条。
  static const perRuleDesc = '多出的留到下一轮';
  static const totalCap = '每条订阅累计';
  static const totalCapDesc = '达到后停止该订阅，可在规则里单独设置';
  static const gDisk = '磁盘空间';
  static const minFree = '剩余空间下限';
  static const minFreeDesc = '按默认保存位置所在磁盘计算';
  static const footer = '这些限制只影响新任务，不暂停、不删除已有任务';
  static const unitItems = '条';
  static const unitGb = 'GB';
  static const badNumber = '请输入 1 以上的数字';

  // 规则编辑
  static const strict = '只下载选中的版本';
  static const strictDisabled = '需先选择一项';
  static String versionNote({required bool strict, required int waitMinutes}) {
    if (strict) return '分辨率不符的不下载';
    if (waitMinutes <= 0) return '分辨率不符的不下载；多个版本时按此选择';
    return '分辨率不符的不下载；多个版本时按此选择，最多等待 ${_dur(Duration(minutes: waitMinutes))}';
  }

  static const capField = '自动下载累计上限';

  // 记录
  static String skipText(String reason) => switch (reason) {
        MoAutoSkip.tooMany => '一轮匹配太多',
        MoAutoSkip.otherWork => '匹配到其他番剧',
        MoAutoSkip.outOfRange => '超出集数',
        MoAutoSkip.cap => '已达累计上限',
        MoAutoSkip.disk => '剩余空间不足',
        MoAutoSkip.qbit => '下载器没有回应',
        MoAutoSkip.qbitIdle => '下载器没有在运行',
        _ => reason,
      };
  static const recAddedAuto = '自动添加';

  static String _dur(Duration d) {
    final m = d.inMinutes < 1 ? 1 : d.inMinutes;
    final h = m ~/ 60, r = m % 60;
    if (h == 0) return '$r 分钟';
    if (r == 0) return '$h 小时';
    return '$h 小时 $r 分';
  }
}

String _hm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

// ==================================================================== 订阅页最上面

/// 订阅分页最上面：「自动下载」卡片（几个订阅、下次检查、「全部暂停」「恢复」），和下面的横幅（停下的订阅、空间不够、qBittorrent 的问题）。
class MoAutoCard extends StatefulWidget {
  const MoAutoCard({super.key, required this.auto, required this.subs, required this.downloads, this.onOpen, this.clock});
  final MoAutoDownloader auto;
  final MoSubscriptions subs;
  final MoDownloads downloads;
  final ValueChanged<String>? onOpen;
  final DateTime Function()? clock;

  @override
  State<MoAutoCard> createState() => _MoAutoCardState();
}

class _MoAutoCardState extends State<MoAutoCard> {
  MoAutoDownloader get _a => widget.auto;
  MoAutoSettings get _set => widget.auto.settings;

  @override
  void initState() {
    super.initState();
    _a.addListener(_changed);
    _set.addListener(_changed);
    if (!_set.loaded) unawaited(_set.load());
  }

  @override
  void dispose() {
    _a.removeListener(_changed);
    _set.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final n = widget.subs.subscriptions.where((s) => s.rule.auto && !s.rule.deleted).length;
    final next = _a.nextCheckAt();
    final line = !_set.enabled
        ? MoAutoText.off
        : n == 0
            ? MoAutoText.onNone
            : MoAutoText.onLine(n, _set.interval.inMinutes, next == null ? null : _hm(next));
    final paused = [for (final s in widget.subs.subscriptions) if (!s.rule.auto && s.rule.pausedReason != null) s];
    final banners = <Widget>[];
    if (_set.enabled && n > 0) {
      if (widget.downloads.managedMissing) {
        banners.add(_banner(context, '${MoDlText.missingBanner}，${MoAutoText.missingSuffix}',
            key: 'mo-auto-banner-missing', warning: true));
      } else if (_a.block == MoAutoBlock.qbitIdle) {
        banners.add(_banner(context, MoAutoText.qbitIdleBanner, key: 'mo-auto-banner-qbit-idle'));
      } else if (_a.block == MoAutoBlock.qbit) {
        banners.add(_banner(context, MoAutoText.qbitBanner, key: 'mo-auto-banner-qbit'));
      } else if (_a.diskLow && _a.freeBytes != null) {
        banners.add(_banner(context, MoAutoText.diskBanner(MoDlText.bytes(_a.freeBytes!), _set.minFreeGb),
            key: 'mo-auto-banner-disk', warning: true));
      }
    }
    if (paused.length == 1) {
      final s = paused.single;
      banners.add(_banner(context, MoAutoText.bannerOne(s.follow.title, s.rule.pausedReason, s.rule.totalCap),
          key: 'mo-auto-banner-paused',
          warning: true,
          action: widget.onOpen == null
              ? null
              : MoButton(
                  key: const ValueKey('mo-auto-banner-view'),
                  label: MoAutoText.view,
                  small: true,
                  onTap: () => widget.onOpen!(s.id),
                )));
    } else if (paused.length > 1) {
      banners.add(_banner(context, MoAutoText.bannerMany(paused.length), key: 'mo-auto-banner-paused', warning: true));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        key: const ValueKey('mo-auto-card'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s5),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(MoAutoText.title, style: MoText.bodySm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
              const SizedBox(height: MoSpace.s1),
              Text(line,
                  key: const ValueKey('mo-auto-line'),
                  style: MoText.num(MoText.caption).copyWith(color: c.textSecondary)),
            ]),
          ),
          MoButton(
            key: const ValueKey('mo-auto-settings'),
            label: MoAutoText.settings,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => MoSettingsRouter.open(moSubscriptionSettingsId),
          ),
          const SizedBox(width: MoSpace.s5),
          MoButton(
            key: const ValueKey('mo-auto-master'),
            label: _set.enabled ? MoAutoText.pauseAll : MoAutoText.resumeAll,
            small: true,
            onTap: () => unawaited(_set.save(enabled: !_set.enabled)),
          ),
        ]),
      ),
      for (final b in banners) ...[const SizedBox(height: MoSpace.s5), b],
    ]);
  }

  Widget _banner(BuildContext context, String text, {required String key, bool warning = false, Widget? action}) {
    final c = context.mo;
    return Container(
      key: ValueKey(key),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
      decoration: BoxDecoration(
        color: warning ? c.statusWarningSubtle : c.surfaceRaised,
        border: warning ? null : Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, size: MoSize.icon.sm, color: warning ? c.statusWarning : c.textTertiary),
        const SizedBox(width: MoSpace.s4),
        Expanded(child: Text(text, style: MoText.bodySm.copyWith(color: c.textPrimary))),
        if (action != null) ...[const SizedBox(width: MoSpace.s5), action],
      ]),
    );
  }
}

// ==================================================================== 打开一条订阅的自动下载

/// 打开一条订阅的自动下载。已出的几集里有本机没有的，先问要不要一起下；没有就直接打开。返回开没开。
/// 关掉不走这里。
Future<bool> moEnableAuto(BuildContext context, MoSubscriptions subs, MoSubscription s, MoAutoDownloader auto, {VoidCallback? onTasks}) async {
  // 问之前可能要先拉一次订阅源，这时又点了一下：只算一次。
  if (!_enabling.add(s.id)) return false;
  try {
    return await _enableAuto(context, subs, s, auto, onTasks);
  } finally {
    _enabling.remove(s.id);
  }
}

final Set<String> _enabling = {};

Future<bool> _enableAuto(BuildContext context, MoSubscriptions subs, MoSubscription s, MoAutoDownloader auto, VoidCallback? onTasks) async {
  // 这次运行里还没拉过这条订阅的订阅源：先拉一次，不然不知道出到第几集。拉不到不耽误打开。
  final feeds = [for (final id in s.rule.feedIds) if (subs.feeds.view(id) case final v? when v.items == null) id];
  if (feeds.isNotEmpty) {
    try {
      await Future.wait([for (final id in feeds) subs.feeds.refresh(id)]).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }
  final aired = subs.entriesOf(s).isEmpty ? const MoAired() : MoAired.of(await subs.dryRun(s));
  if (!context.mounted) return false;
  var download = false;
  if (!aired.isEmpty) {
    final defaultPath = await subs.downloads.defaultSavePath();
    if (!context.mounted) return false;
    final picked = await showInViewDialog<bool>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoEnableAutoDialog(
        sub: s,
        aired: aired,
        usable: moUsableBytes(subs.downloads,
            savePath: s.rule.savePath, defaultPath: defaultPath, minFreeBytes: auto.settings.minFreeBytes),
        settings: auto.settings,
      ),
    );
    if (picked == null) return false;
    download = picked;
  }
  await subs.setAuto(subs.byId(s.id) ?? s, true);
  if (download && context.mounted) {
    unawaited(moDownloadAired(context, subs, subs.byId(s.id) ?? s, aired.entries, done: MoSubText.addedToast, onTasks: onTasks));
  }
  return true;
}

/// 「打开自动下载」的确认框。关掉（取消）返回 null；打开返回要不要下载已出的几集。
class MoEnableAutoDialog extends StatefulWidget {
  const MoEnableAutoDialog({super.key, required this.sub, required this.aired, required this.settings, this.usable});
  final MoSubscription sub;
  final MoAired aired;
  final int? usable;
  final MoAutoSettings settings;

  @override
  State<MoEnableAutoDialog> createState() => _MoEnableAutoDialogState();
}

class _MoEnableAutoDialogState extends State<MoEnableAutoDialog> {
  late bool _download = widget.aired.count <= MoAired.checkedUpTo;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final a = widget.aired;
    final on = _download && a.count > 0 && a.fits(widget.usable);
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      title: MoAutoText.enableTitle(widget.sub.follow.title),
      titleOneLine: true,
      showClose: true,
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoPickCard(children: [
          MoAiredTile(
            key: const ValueKey('mo-auto-enable-aired'),
            aired: a,
            value: on,
            usable: widget.usable,
            pickNote: MoAiredText.pickAfterOpen,
            onChanged: (v) => setState(() => _download = v),
          ),
        ]),
        const SizedBox(height: MoSpace.s5),
        Text(MoAutoText.enableNote(widget.settings.perRule, widget.sub.rule.totalCap),
            style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
        if (!widget.settings.enabled) ...[
          const SizedBox(height: MoSpace.s3),
          const MoAutoPausedNote(MoAutoText.globalOff, key: ValueKey('mo-auto-global-off')),
        ],
      ]),
      actions: [
        MoButton(
          key: const ValueKey('mo-auto-enable-cancel'),
          label: MoAutoText.cancel,
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(),
        ),
        MoButton(
          key: const ValueKey('mo-auto-enable-ok'),
          label: on ? MoAutoText.enableAnd(a.count) : MoAutoText.enable,
          kind: MoButtonKind.primary,
          onTap: () => Navigator.of(context).pop(on),
        ),
      ],
    );
  }
}

// ==================================================================== 设置 · 订阅

/// 设置 → 下载 → 订阅。
class MoSubscriptionSettingsPage extends StatefulWidget {
  const MoSubscriptionSettingsPage({super.key, this.settings});
  final MoAutoSettings? settings;

  @override
  State<MoSubscriptionSettingsPage> createState() => _MoSubscriptionSettingsPageState();
}

class _MoSubscriptionSettingsPageState extends State<MoSubscriptionSettingsPage> {
  MoAutoSettings get _s => widget.settings ?? MoAutoDownloader.instance.settings;
  final _perRound = TextEditingController();
  final _perRule = TextEditingController();
  final _cap = TextEditingController();
  final _free = TextEditingController();
  final Set<String> _bad = {};

  @override
  void initState() {
    super.initState();
    _s.addListener(_changed);
    _fill();
    if (!_s.loaded) unawaited(_s.load().then((_) => _fill()));
  }

  void _fill() {
    if (!mounted) return;
    setState(() {
      _perRound.text = '${_s.perRound}';
      _perRule.text = '${_s.perRule}';
      _cap.text = '${_s.defaultTotalCap}';
      _free.text = '${_s.minFreeGb}';
      _bad.clear();
    });
  }

  @override
  void dispose() {
    // 离开这一页时，填好了还没确认的数照样存下。
    for (final f in _fields.values) {
      _commit(f.ctl, f.save);
    }
    _s.removeListener(_changed);
    _perRound.dispose();
    _perRule.dispose();
    _cap.dispose();
    _free.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// 数字输入框：填 0 或者不是数时红框、下面红字，设置里留着原来的值。
  final Map<String, ({TextEditingController ctl, Future<void> Function(int) save})> _fields = {};

  /// 有效的数才存（失去焦点、按回车、离开这一页时）；填错的不存，设置里留着原来的值。
  void _commit(TextEditingController ctl, Future<void> Function(int) save) {
    final v = int.tryParse(ctl.text.trim());
    if (v != null && v >= 1) unawaited(save(v));
  }

  Widget _number(String key, TextEditingController ctl, String unit, Future<void> Function(int) save) {
    final c = context.mo;
    final bad = _bad.contains(key);
    _fields[key] = (ctl: ctl, save: save);
    return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        // 输入时只看对不对（红框），失去焦点或按回车才存：填 15 不会先存 1。
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) _commit(ctl, save);
          },
          child: MoTextInput(
            key: ValueKey('mo-auto-set-$key'),
            controller: ctl,
            // 单位写在框里，框的右边缘落在行尾的基准线上。
            width: moNumberFieldWidth,
            unit: unit,
            error: bad,
            onChanged: (t) {
              final v = int.tryParse(t.trim());
              setState(() => v == null || v < 1 ? _bad.add(key) : _bad.remove(key));
            },
            onSubmitted: (_) => _commit(ctl, save),
          ),
        ),
      ]),
      if (bad)
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s1),
          child: Text(MoAutoText.badNumber,
              key: ValueKey('mo-auto-set-$key-bad'), style: MoText.caption.copyWith(color: c.statusDanger)),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoSetBody(
      title: MoAutoText.pageTitle,
      lead: MoAutoText.pageLead,
      children: [
        const MoSetGroup(MoAutoText.gAuto, first: true),
        MoSetCard(children: [
          MoSetRow(
            title: MoAutoText.pauseRow,
            description: MoAutoText.pauseRowDesc,
            trailing: MoSwitch(
              key: const ValueKey('mo-auto-set-paused'),
              value: !_s.enabled,
              semanticLabel: MoAutoText.pauseRow,
              onChanged: (v) => unawaited(_s.save(enabled: !v)),
            ),
          ),
          MoSetRow(
            title: MoAutoText.interval,
            trailing: MoSelect<int>(
              key: const ValueKey('mo-auto-set-interval'),
              value: const [30, 60, 120, 360].contains(_s.interval.inMinutes) ? _s.interval.inMinutes : 30,
              options: [for (final m in const [30, 60, 120, 360]) MoSelectOption(m, MoAutoText.intervalText(m))],
              onChanged: (v) => unawaited(_s.save(intervalMinutes: v)),
            ),
          ),
          MoSetRow(
            title: MoAutoText.wait,
            description: MoAutoText.waitDesc,
            trailing: MoSelect<int>(
              key: const ValueKey('mo-auto-set-wait'),
              value: const [0, 60, 120, 360, 720].contains(_s.preferWaitMinutes) ? _s.preferWaitMinutes : 120,
              options: [
                for (final m in const [0, 60, 120, 360, 720])
                  MoSelectOption(m, m == 0 ? MoAutoText.noWait : MoAutoText.intervalText(m)),
              ],
              onChanged: (v) => unawaited(_s.save(preferWaitMinutes: v)),
            ),
          ),
        ]),
        const MoSetGroup(MoAutoText.gLimits),
        MoSetCard(children: [
          MoSetRow(
            title: MoAutoText.perRound,
            description: MoAutoText.perRoundDesc,
            trailing: _number('per-round', _perRound, MoAutoText.unitItems, (v) => _s.save(perRound: v)),
          ),
          MoSetRow(
            title: MoAutoText.perRule,
            description: MoAutoText.perRuleDesc,
            trailing: _number('per-rule', _perRule, MoAutoText.unitItems, (v) => _s.save(perRule: v)),
          ),
          MoSetRow(
            title: MoAutoText.totalCap,
            description: MoAutoText.totalCapDesc,
            trailing: _number('cap', _cap, MoAutoText.unitItems, (v) => _s.save(defaultTotalCap: v)),
          ),
        ]),
        const MoSetGroup(MoAutoText.gDisk),
        MoSetCard(children: [
          MoSetRow(
            title: MoAutoText.minFree,
            description: MoAutoText.minFreeDesc,
            trailing: _number('free', _free, MoAutoText.unitGb, (v) => _s.save(minFreeGb: v)),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: MoSpace.s6),
          child: Text(MoAutoText.footer, key: const ValueKey('mo-auto-set-footer'), style: MoText.caption.copyWith(color: c.textTertiary)),
        ),
      ],
    );
  }
}

/// 外框收到「自动加了 N 个任务」时用（一轮一条，带「去看」）。
String moAutoAddedToast(int n) => MoAutoText.addedToast(n);

/// 订阅源那一行在自动下载时多写一句「N 分钟后再试」（连不上时）。
String? moFeedRetryText(MoAutoDownloader auto, MoFeedView v, DateTime now) {
  final f = v.feed;
  if (!auto.active || f.lastError == null || f.failures == 0 || f.lastFetch == null) return null;
  final used = auto.subs.subscriptions.any((s) => s.rule.auto && !s.rule.deleted && s.rule.feedIds.contains(f.id));
  if (!used) return null;
  final at = f.lastFetch!.add(MoFeedClient.backoff(f.failures));
  final m = at.difference(now).inMinutes;
  return m <= 0 ? '马上再试' : '${MoAutoText._dur(Duration(minutes: m))}后再试';
}
