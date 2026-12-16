import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart' show moOpenConnectionSettings;
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_tracker_supplement.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

/// 下载页的连接诊断侧栏、详情栏里的 Tracker 一段和「一直没有速度」的说明。
/// 只读：不改系统、路由器和 qBittorrent 的设置。
class MoDlDiagText {
  MoDlDiagText._();

  static const title = '连接诊断';
  static String tooltip(String? short) => short == null ? title : '$title：$short';
  // 版本号只写在设置 → 关于摩多。
  static String checked(String when, String version) => when;
  static const checkedNow = '刚刚检查';
  static String checkedAgo(int minutes) => '$minutes 分钟前检查';
  static const items = '检查项';
  static const howTo = '处理办法';
  static const recheck = '重新检查';
  static const trackers = 'Tracker';
  static String swarm(int seeds, int leeches) => '全网：做种 $seeds · 下载 $leeches';
  static String trackerSays(String msg) => 'Tracker 返回：$msg';
  static String showMore(int n) => '再显示 $n 个';
  static const supplement = '补充 Tracker';
  static const privateNo = '私有种子，不补充';
  static const unknownTip = '获取种子信息后才能补充';
  static String added(int n) => '已添加 $n 个 Tracker';
  static const nothingNew = '没有新增的 Tracker';
  static const emptyList = '还没有 Tracker 地址';
  static const goSettings = '去设置';
  static const failed = '补充失败：下载器没有回应';
  static const connSettings = '连接设置';
  static const noTrackers = '这个任务没有 Tracker';
}

Color _dotColor(BuildContext context, MoDiagDot d) => switch (d) {
      MoDiagDot.ok => context.mo.statusSuccess,
      MoDiagDot.warning => context.mo.statusWarning,
      MoDiagDot.neutral => context.mo.textTertiary,
    };

Widget _dot(BuildContext context, MoDiagDot d) => Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: _dotColor(context, d), shape: BoxShape.circle),
    );

/// 页头的「连接诊断」图标键：有需要用户知道的问题时右上角一个黄色小圆点。
class MoDiagIconButton extends StatelessWidget {
  const MoDiagIconButton({super.key, required this.downloads, required this.open, required this.onTap});
  final MoDownloads downloads;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final diag = downloads.networkDiagnosis();
    return Stack(clipBehavior: Clip.none, children: [
      MoIconButton(
        key: const ValueKey('mo-dl-diag'),
        icon: Icons.network_check_rounded,
        tooltip: MoDlDiagText.tooltip(diag.shortHeadline),
        selected: open,
        onTap: onTap,
      ),
      if (diag.hasProblem)
        Positioned(
          right: 5,
          top: 5,
          child: IgnorePointer(
            child: Container(
              key: const ValueKey('mo-dl-diag-dot'),
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: context.mo.statusWarning, shape: BoxShape.circle),
            ),
          ),
        ),
    ]);
  }
}

/// 一条黄色的说明（`banner.warning`）。[text] 里的「连接诊断」做成可以点的（[onDiagnosis]）。
class MoDiagBanner extends StatelessWidget {
  const MoDiagBanner({super.key, this.title, required this.text, this.onDiagnosis});
  final String? title;
  final String text;
  final VoidCallback? onDiagnosis;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final small = MoText.caption.copyWith(color: c.textSecondary);
    return Container(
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
            if (title != null) Text(title!, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            _linked(context, text, title == null ? MoText.bodySm.copyWith(color: c.textPrimary) : small),
          ]),
        ),
      ]),
    );
  }

  Widget _linked(BuildContext context, String s, TextStyle style) {
    const word = '「连接诊断」';
    final i = s.indexOf(word);
    if (onDiagnosis == null || i < 0) return Text(s, style: style);
    return Text.rich(
      TextSpan(style: style, children: [
        TextSpan(text: s.substring(0, i + 1)),
        TextSpan(
          text: '连接诊断',
          style: style.copyWith(color: context.mo.accentDefault, decoration: TextDecoration.underline),
          recognizer: TapGestureRecognizer()..onTap = onDiagnosis,
        ),
        TextSpan(text: s.substring(i + word.length - 1)),
      ]),
      key: const ValueKey('mo-dl-diag-link'),
    );
  }
}

/// 连接诊断侧栏（和任务详情同一个位置、同一个宽度）。打开时检查一次，之后点「重新检查」才再查。
class MoDiagPanel extends StatefulWidget {
  const MoDiagPanel({super.key, required this.downloads, required this.onClose, this.card = true});
  final MoDownloads downloads;
  final VoidCallback onClose;

  /// 自己画成一张圆角卡片；放在下载页任务详情那一栏里时不画，和任务详情一样贴边。
  final bool card;

  @override
  State<MoDiagPanel> createState() => _MoDiagPanelState();
}

class _MoDiagPanelState extends State<MoDiagPanel> {
  bool _checking = false;
  MoNetDiagnosis? _diag;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final d = widget.downloads;
    await d.refresh();
    final prefs = await d.readNetPrefs();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _diag = d.networkDiagnosis(prefs: prefs);
    });
  }

  String _when() {
    final at = widget.downloads.lastDiagnosedAt;
    if (at == null) return MoDlDiagText.checkedNow;
    final m = widget.downloads.now().difference(at).inMinutes;
    return m < 1 ? MoDlDiagText.checkedNow : MoDlDiagText.checkedAgo(m);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final d = widget.downloads;
    final diag = _diag;
    return Container(
      key: const ValueKey('mo-dl-diag-panel'),
      decoration: widget.card
          ? BoxDecoration(
              color: c.surfaceRaised,
              border: Border.all(color: c.borderSubtle),
              borderRadius: BorderRadius.circular(MoRadius.lg),
            )
          : null,
      child: ListView(padding: const EdgeInsets.all(MoSpace.s6), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(MoDlDiagText.title, style: MoText.title.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
              const SizedBox(height: MoSpace.s1),
              Text(MoDlDiagText.checked(_when(), d.version?.display ?? ''),
                  style: MoText.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
          MoIconButton(
            key: const ValueKey('mo-dl-diag-close'),
            icon: Icons.close_rounded,
            tooltip: '关闭',
            small: true,
            onTap: widget.onClose,
          ),
        ]),
        const SizedBox(height: MoSpace.s6),
        if (diag == null)
          Row(children: [
            SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary)),
            const SizedBox(width: MoSpace.s4),
            Text('正在检查…', style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ])
        else ...[
          if (diag.headline != null)
            MoDiagBanner(key: const ValueKey('mo-dl-diag-headline'), text: diag.headline!)
          else
            Text(MoDiagText.allGood, key: const ValueKey('mo-dl-diag-ok'), style: MoText.body.copyWith(color: c.textPrimary)),
          Padding(
            padding: const EdgeInsets.only(top: MoSpace.s7, bottom: MoSpace.s3),
            child: Text(MoDlDiagText.items, style: MoText.caption.copyWith(color: c.textTertiary)),
          ),
          for (final item in diag.items) _item(context, item),
        ],
        const SizedBox(height: MoSpace.s6),
        Text(MoDiagText.footer, style: MoText.caption.copyWith(color: c.textTertiary)),
        const SizedBox(height: MoSpace.s5),
        Wrap(spacing: MoSpace.s4, runSpacing: MoSpace.s3, children: [
          MoButton(
            key: const ValueKey('mo-dl-diag-recheck'),
            label: MoDlDiagText.recheck,
            icon: Icons.refresh_rounded,
            onTap: _checking ? null : () => unawaited(_check()),
          ),
          // 原来的「打开 qBittorrent」换成「连接设置」（打开设置 → 连接，不滚）。
          MoButton(
            key: const ValueKey('mo-dl-diag-conn-settings'),
            label: MoDlDiagText.connSettings,
            kind: MoButtonKind.ghost,
            onTap: moOpenConnectionSettings,
          ),
        ]),
      ]),
    );
  }

  Widget _item(BuildContext context, MoDiagItem item) {
    final c = context.mo;
    return Container(
      key: ValueKey('mo-dl-diag-item-${item.id}'),
      padding: const EdgeInsets.symmetric(vertical: MoSpace.s4),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 7), child: _dot(context, item.dot)),
        const SizedBox(width: MoSpace.s4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            Text(item.result,
                style: MoText.caption.copyWith(
                    color: item.dot == MoDiagDot.warning ? c.textSecondary : c.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            if (item.advice.isNotEmpty) ...[
              const SizedBox(height: MoSpace.s3),
              Text(MoDlDiagText.howTo, style: MoText.caption.copyWith(color: c.textTertiary)),
              const SizedBox(height: MoSpace.s2),
              for (final (i, a) in item.advice.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: MoSpace.s2),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 18, child: Text('${i + 1}.', style: MoText.caption.copyWith(color: c.textSecondary))),
                    Expanded(child: Text(a, style: MoText.caption.copyWith(color: c.textSecondary))),
                    // 指到设置 → 连接的建议后面带一个幽灵小键，打开那一页并滚到对应的组。
                    if (MoDiagText.settingsAnchors[a] case final anchor?)
                      MoButton(
                        key: ValueKey('mo-dl-diag-goto-$anchor'),
                        label: MoDlDiagText.connSettings,
                        kind: MoButtonKind.ghost,
                        small: true,
                        onTap: () => moOpenConnectionSettings(anchor),
                      ),
                  ]),
                ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// 详情栏里的「Tracker」一段：标题右边「补充 Tracker」，下面每个 Tracker 一行（只写主机名）。
class MoTrackerSection extends StatefulWidget {
  const MoTrackerSection({
    super.key,
    required this.downloads,
    required this.torrent,
    required this.trackers,
    required this.onSupplemented,
    required this.onOpenSettings,
  });
  final MoDownloads downloads;
  final MoQbitTorrent torrent;

  /// null：还没取到。
  final List<MoQbitTracker>? trackers;
  final VoidCallback onSupplemented;
  final VoidCallback onOpenSettings;

  @override
  State<MoTrackerSection> createState() => _MoTrackerSectionState();
}

class _MoTrackerSectionState extends State<MoTrackerSection> {
  bool _expanded = false;
  bool _busy = false;
  MoTrackerEligibility? _eligibility;

  @override
  void initState() {
    super.initState();
    unawaited(_loadEligibility());
  }

  @override
  void didUpdateWidget(MoTrackerSection old) {
    super.didUpdateWidget(old);
    if (old.torrent.hash != widget.torrent.hash ||
        old.torrent.waitingMetadata != widget.torrent.waitingMetadata ||
        old.torrent.privateFlag != widget.torrent.privateFlag) {
      unawaited(_loadEligibility());
    }
  }

  Future<void> _loadEligibility() async {
    final e = await widget.downloads.trackerEligibility(widget.torrent);
    if (mounted) setState(() => _eligibility = e);
  }

  Future<void> _supplement() async {
    setState(() => _busy = true);
    final r = await widget.downloads.supplementTrackers(widget.torrent);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r.outcome) {
      case MoSupplementOutcome.added:
        BlurSnackBar.show(context, MoDlDiagText.added(r.count));
        widget.onSupplemented();
      case MoSupplementOutcome.nothingNew:
        BlurSnackBar.show(context, MoDlDiagText.nothingNew);
      case MoSupplementOutcome.emptyList:
        BlurSnackBar.show(context, MoDlDiagText.emptyList, actionText: MoDlDiagText.goSettings, onAction: widget.onOpenSettings);
      case MoSupplementOutcome.private:
      case MoSupplementOutcome.unknown:
        await _loadEligibility();
      case MoSupplementOutcome.failed:
        BlurSnackBar.show(context, MoDlDiagText.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final t = widget.torrent;
    final looksPrivate = _eligibility == MoTrackerEligibility.private || moLooksPrivate(t, widget.trackers);
    final unknown = !looksPrivate && (_eligibility == null || _eligibility == MoTrackerEligibility.unknown);
    final Widget action = looksPrivate
        ? Text(MoDlDiagText.privateNo, key: const ValueKey('mo-dl-trackers-private'), style: MoText.caption.copyWith(color: c.textTertiary))
        : Tooltip(
            message: unknown ? MoDlDiagText.unknownTip : '',
            child: MoButton(
              key: const ValueKey('mo-dl-trackers-supplement'),
              label: MoDlDiagText.supplement,
              icon: Icons.add_rounded,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: unknown || _busy ? null : () => unawaited(_supplement()),
            ),
          );
    final rows = moSortedTrackers(widget.trackers ?? const []);
    final stale = moTorrentStalled(t) && widget.downloads.stallOf(t, trackers: widget.trackers) != null;
    final shown = _expanded || rows.length <= 6 ? rows : rows.take(6).toList();
    final anyWorking = rows.any((r) => r.state == MoTrackerState.working);
    return Column(key: const ValueKey('mo-dl-trackers'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(top: MoSpace.s7, bottom: MoSpace.s3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Text(MoDlDiagText.trackers, style: MoText.caption.copyWith(color: c.textTertiary))),
          action,
        ]),
      ),
      if (anyWorking)
        Padding(
          padding: const EdgeInsets.only(bottom: MoSpace.s3),
          child: Text(MoDlDiagText.swarm(t.numComplete, t.numIncomplete),
              key: const ValueKey('mo-dl-trackers-swarm'),
              style: MoText.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      if (widget.trackers != null && rows.isEmpty)
        Text(MoDlDiagText.noTrackers, style: MoText.caption.copyWith(color: c.textTertiary)),
      for (final r in shown) _row(context, r, stale),
      if (!_expanded && rows.length > 6)
        Align(
          alignment: Alignment.centerLeft,
          child: MoButton(
            key: const ValueKey('mo-dl-trackers-more'),
            label: MoDlDiagText.showMore(rows.length - 6),
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => setState(() => _expanded = true),
          ),
        ),
    ]);
  }

  Widget _row(BuildContext context, MoQbitTracker r, bool stale) {
    final c = context.mo;
    final res = moTrackerResult(r, stale: stale);
    final says = r.state == MoTrackerState.trackerError && r.message.isNotEmpty;
    return Tooltip(
      message: moTrackerHostPort(r.url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 7), child: _dot(context, res.dot)),
          const SizedBox(width: MoSpace.s4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(moTrackerHost(r.url), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              if (says)
                Text(MoDlDiagText.trackerSays(r.message), style: MoText.caption.copyWith(color: c.textTertiary)),
            ]),
          ),
          const SizedBox(width: MoSpace.s4),
          Text(res.text, style: MoText.bodySm.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }
}
