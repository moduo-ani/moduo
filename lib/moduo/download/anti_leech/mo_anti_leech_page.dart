import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_manifest.dart';
import 'package:nipaplay/moduo/download/components/mo_component_ui.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_common.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// 体积的写法（和下载页一样：62 MB）。
String moAlSize(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).round()} KB';
  return '$bytes B';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 「2 小时前」「3 天前」（订阅名单更新时间）。
String moAlAgo(DateTime? t, DateTime now) {
  if (t == null) return '';
  final d = now.difference(t);
  if (d.inMinutes < 1) return '刚刚';
  if (d.inHours < 1) return '${d.inMinutes} 分钟前';
  if (d.inDays < 1) return '${d.inHours} 小时前';
  return '${d.inDays} 天前';
}

/// 「今天 14:02」「11 月 16 日 09:30」（检查更新的时间，见 [moComponentWhen]）。
const moAlWhen = moComponentWhen;

/// 解封时间：「2 小时后」「明天 03:20」「11 月 20 日」；一年以后的（手动封的）写「—」。
String moAlUnbanAt(DateTime? t, DateTime now) {
  if (t == null || t.difference(now).inDays > 366) return '—';
  final d = t.difference(now);
  if (d.isNegative || d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)} 分钟后';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = day.difference(today).inDays;
  if (days == 0) return '${d.inHours} 小时后';
  if (days == 1) return '明天 ${_two(t.hour)}:${_two(t.minute)}';
  return '${t.month} 月 ${t.day} 日';
}

/// 封禁原因：它的检测项（模块类名）换成「封禁哪些」里那几行的名字；认不出的写「—」。
String moAlReason(String module) {
  final m = module.toLowerCase();
  if (m.contains('progresscheat')) return MoAlText.progressCheat;
  if (m.contains('clientname') || m.contains('peerid')) return MoAlText.clientList;
  if (m.contains('antivampire')) return MoAlText.behavior;
  if (m.contains('multidialing')) return MoAlText.multiDial;
  if (m.contains('autorangeban')) return MoAlText.rangeBan;
  if (m.contains('idleconnection')) return MoAlText.idle;
  if (m.contains('ipblackrulelist') || m.contains('rule')) return MoAlText.subRule;
  return '—';
}

String moAlStartReason(MoAlStartError? e) => switch (e) {
      MoAlStartError.files => MoAlText.errFiles,
      MoAlStartError.timeout => MoAlText.errTimeout,
      MoAlStartError.port => MoAlText.errPort,
      MoAlStartError.locked => MoAlText.errLocked,
      MoAlStartError.downloader => MoAlText.errDownloader,
      _ => MoAlText.errExited,
    };

void _openNetwork() => MoSettingsRouter.open(MoSettingsPageIds.network);

typedef _Busy = MoComponentBusy;
typedef _Progress = MoComponentProgressBar;

/// 黄色横幅（告警）：它报的原话，右边「知道了」。
class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.alert, required this.onDismiss});
  final MoPbhAlert alert;
  final VoidCallback onDismiss;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Padding(
      padding: const EdgeInsets.only(bottom: MoSpace.s4),
      child: Container(
        key: ValueKey('mo-al-alert-${alert.id}'),
        padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s3, MoSpace.s4, MoSpace.s3),
        decoration: BoxDecoration(color: c.statusWarningSubtle, borderRadius: BorderRadius.circular(MoRadius.md)),
        child: Row(children: [
          Icon(Icons.warning_amber_rounded, size: MoSize.icon.sm, color: c.statusWarning),
          const SizedBox(width: MoSpace.s4),
          Expanded(child: Text(alert.text, style: MoText.bodySm.copyWith(color: c.textPrimary))),
          MoButton(label: MoAlText.alertOk, kind: MoButtonKind.ghost, small: true, onTap: onDismiss),
        ]),
      ),
    );
  }
}

/// 设置 → 反吸血（12.18「反吸血页」）。封禁列表是这一页的下一层。
class MoAntiLeechSettingsPage extends StatefulWidget {
  const MoAntiLeechSettingsPage({super.key, this.antiLeech, this.downloads, this.now, this.initialBans = false});

  final MoAntiLeech? antiLeech;
  final MoDownloads? downloads;
  final DateTime Function()? now;

  /// 测试用：直接打开封禁列表。
  final bool initialBans;

  /// 下载页那一行提醒点进来、从没下载过：到了这一页直接出开启前的确认框。读一次就清掉。
  static bool pendingConfirm = false;

  /// 测试用：「从本地文件导入」选文件。
  static Future<List<String>> Function()? debugPickFiles;

  @override
  State<MoAntiLeechSettingsPage> createState() => _MoAntiLeechSettingsPageState();
}

class _MoAntiLeechSettingsPageState extends State<MoAntiLeechSettingsPage> {
  MoAntiLeech get al => widget.antiLeech ?? MoAntiLeech.instance;
  MoDownloads get downloads => widget.downloads ?? MoDownloads.instance;
  DateTime get _now => (widget.now ?? DateTime.now)();
  late bool _bans = widget.initialBans;
  MoPbhManifest? _manifest;

  @override
  void initState() {
    super.initState();
    al.addListener(_changed);
    downloads.addListener(_changed);
    unawaited(() async {
      if (!al.loaded) await al.load();
      try {
        _manifest = await al.manifestForEnable();
      } catch (_) {}
      _changed();
      if (MoAntiLeechSettingsPage.pendingConfirm) {
        MoAntiLeechSettingsPage.pendingConfirm = false;
        if (mounted && !al.isDownloaded && al.phase == MoAlPhase.off) unawaited(_confirmEnable());
      }
    }());
  }

  @override
  void dispose() {
    al.removeListener(_changed);
    downloads.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final v = al.justUpdatedTo;
    if (v != null && mounted) {
      al.justUpdatedTo = null;
      BlurSnackBar.show(context, MoAlText.updated(v));
    }
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ 动作

  Future<void> _confirmEnable() async {
    final m = _manifest ?? await al.manifestForEnable();
    if (!mounted) return;
    final r = await moAlConfirmEnable(context, m);
    if (r == MoAlConfirmResult.download) {
      unawaited(al.downloadAndEnable());
    } else if (r == MoAlConfirmResult.import) {
      await _import(update: false);
    }
  }

  Future<void> _import({required bool update}) async {
    final c = await moAlImportDialog(context, al, update: update);
    if (c != null) unawaited(al.applyImport(c));
  }

  Future<void> _toggle(bool on) async {
    if (on) {
      if (!al.isDownloaded) return _confirmEnable();
      await al.enable();
    } else {
      await al.disable();
    }
  }

  Future<void> _delete() async {
    final size = al.diskBytes == null ? '' : moAlSize(al.diskBytes!);
    final ok = await moAlConfirmDanger(context,
        title: MoAlText.deleteTitle, body: MoAlText.deleteBody(size), confirmLabel: MoAlText.delete);
    if (ok) await al.deleteComponents();
  }

  void _set(MoPbhSettings s) => unawaited(al.updateSettings(s));

  // ------------------------------------------------------------------ 最上面那一行

  Widget _switch({required bool value, bool enabled = true}) => MoSwitch(
        key: const ValueKey('mo-al-switch'),
        value: value,
        semanticLabel: MoAlText.title,
        onChanged: enabled ? (v) => unawaited(_toggle(v)) : null,
      );

  Widget _topRow(BuildContext context) {
    final p = al.phase;
    Widget row(Widget state, {Widget? trailing, Widget? below}) =>
        MoStateRow(key: ValueKey('mo-al-top-${p.name}'), title: MoAlText.title, state: state, trailing: trailing, below: below);
    Widget danger(String s) => MoDotState(tone: MoDotTone.danger, label: s);
    if (al.stoppingVisible) return row(const _Busy(MoAlText.stopping));
    switch (p) {
      case MoAlPhase.downloading:
        final pr = al.progress;
        return row(
          Text(MoAlText.downloading(pr?.index ?? 1, pr?.count ?? 1), style: MoText.bodySm.copyWith(color: context.mo.textSecondary)),
          trailing: MoButton(
              key: const ValueKey('mo-al-cancel'), label: MoAlText.cancel, small: true, onTap: al.cancelDownload),
          below: pr == null ? null : _Progress(pr),
        );
      case MoAlPhase.verifying:
        return row(const _Busy(MoAlText.verifying));
      case MoAlPhase.starting:
        return row(const _Busy(MoAlText.starting));
      case MoAlPhase.applying:
        return row(const _Busy(MoAlText.applying), trailing: _switch(value: true, enabled: false));
      case MoAlPhase.updating:
        return row(const _Busy(MoAlText.updating), trailing: _switch(value: true, enabled: false));
      case MoAlPhase.stopping:
        return row(MoDotState(tone: MoDotTone.success, label: MoAlText.running(_mem())), trailing: _switch(value: false, enabled: false));
      case MoAlPhase.downloadFailed:
        return row(
          danger(MoAlText.downloadFailed(al.failHost)),
          trailing: MoSetControls(children: [
            const MoButton(label: MoAlText.netSettings, kind: MoButtonKind.ghost, small: true, onTap: _openNetwork),
            MoButton(
                label: MoAlText.importFile, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_import(update: false))),
            MoButton(
                key: const ValueKey('mo-al-retry'), label: MoAlText.retry, small: true, onTap: () => unawaited(al.downloadAndEnable())),
          ]),
        );
      case MoAlPhase.verifyFailed:
        return row(
          danger(al.failBlocked ? MoAlText.installBlocked : MoAlText.verifyFailed),
          trailing: MoSetControls(children: [
            MoButton(
                label: MoAlText.importFile, kind: MoButtonKind.ghost, small: true, onTap: () => unawaited(_import(update: false))),
            MoButton(
                key: const ValueKey('mo-al-redownload'),
                label: al.failBlocked ? MoAlText.retry : MoAlText.redownload,
                small: true,
                onTap: () => unawaited(al.failBlocked ? al.retryInstall() : al.downloadAndEnable())),
          ]),
        );
      case MoAlPhase.startFailed:
        return row(
          danger(MoAlText.startFailed(moAlStartReason(al.startError))),
          trailing: MoSetControls(children: [
            MoButton(key: const ValueKey('mo-al-retry'), label: MoAlText.retry, small: true, onTap: () => unawaited(al.retry())),
            _switch(value: true),
          ]),
        );
      case MoAlPhase.running:
        if (al.downloaderOk == false) {
          return row(
            danger(MoAlText.unreachable),
            trailing: MoSetControls(children: [
              MoButton(key: const ValueKey('mo-al-retry'), label: MoAlText.retry, small: true, onTap: () => unawaited(al.retry())),
              _switch(value: true),
            ]),
          );
        }
        return row(MoDotState(tone: MoDotTone.success, label: MoAlText.running(_mem())), trailing: _switch(value: true));
      case MoAlPhase.waitingDownloader:
        return row(const MoDotState(tone: MoDotTone.neutral, label: MoAlText.waiting), trailing: _switch(value: true));
      case MoAlPhase.blockedInTest:
        return row(
          const MoDotState(tone: MoDotTone.neutral, label: MoAlText.blockedInTest),
          trailing: MoSetControls(children: [
            MoButton(key: const ValueKey('mo-al-start'), label: MoAlText.start, small: true, onTap: () => unawaited(al.retry())),
            _switch(value: true),
          ]),
        );
      case MoAlPhase.off:
        return row(
          Text(al.isDownloaded ? MoAlText.offDownloaded : MoAlText.off,
              style: MoText.bodySm.copyWith(color: context.mo.textTertiary)),
          trailing: _switch(value: false),
        );
    }
  }

  String _mem() => al.memory == null ? '' : moAlSize(al.memory!);

  bool get _showNote =>
      !al.isDownloaded &&
      const {MoAlPhase.off, MoAlPhase.downloading, MoAlPhase.verifying, MoAlPhase.downloadFailed, MoAlPhase.verifyFailed}
          .contains(al.phase);

  String get _noteSize {
    final m = _manifest;
    if (m == null) return '118 MB';
    return moAlSize(m.pbh.size + m.jre.size);
  }

  bool get _active => al.enabled && al.isDownloaded && al.phase != MoAlPhase.off;

  // ------------------------------------------------------------------ 页面

  @override
  Widget build(BuildContext context) {
    if (_bans) {
      return MoAlBanList(antiLeech: al, now: widget.now, onBack: () => setState(() => _bans = false));
    }
    final s = al.settings;
    final busy = al.applying || al.phase == MoAlPhase.updating;
    final running = al.phase == MoAlPhase.running || al.phase == MoAlPhase.applying;
    final downloaderDown = _active && al.phase == MoAlPhase.waitingDownloader;
    Widget sw(String key, bool v, MoPbhSettings Function(bool) next, String label) => MoSwitch(
          key: ValueKey('mo-al-$key'),
          value: v,
          semanticLabel: label,
          onChanged: busy ? null : (x) => _set(next(x)),
        );
    return MoSetBody(
      title: MoAlText.title,
      lead: MoAlText.lead,
      children: [
        if (downloaderDown) MoDlRunBanner(downloads: downloads),
        if (al.phase == MoAlPhase.running)
          for (final a in al.alerts.take(2)) _AlertBanner(alert: a, onDismiss: () => unawaited(al.dismissAlert(a))),
        MoSetCard(children: [
          _topRow(context),
          if (running)
            MoSetRow(
              key: const ValueKey('mo-al-banlist'),
              title: MoAlText.banList,
              description: al.counts == null ? null : MoAlText.banCounts(al.counts!.banned, al.counts!.total),
              enabled: !al.applying,
              trailing: MoIconButton(
                key: const ValueKey('mo-al-banlist-open'),
                icon: Icons.chevron_right_rounded,
                tooltip: MoAlText.banList,
                small: true,
                onTap: al.applying ? null : () => setState(() => _bans = true),
              ),
            ),
          if (al.isDownloaded && !al.enabled && al.phase == MoAlPhase.off)
            MoSetRow(
              key: const ValueKey('mo-al-components'),
              title: MoAlText.components,
              description: MoAlText.componentsDesc(al.pbhVersion ?? '', al.diskBytes == null ? '' : moAlSize(al.diskBytes!)),
              trailing: MoButton(
                key: const ValueKey('mo-al-delete'),
                label: MoAlText.delete,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => unawaited(_delete()),
              ),
            ),
        ]),
        if (_showNote) MoCardNote(MoAlText.note(_noteSize)),
        if (_active) ...[
          const MoSetGroup(MoAlText.gWhat),
          MoSetCard(children: [
            MoSetRow(
                title: MoAlText.progressCheat,
                description: MoAlText.progressCheatDesc,
                trailing: sw('progress-cheat', s.progressCheat, (v) => s.copyWith(progressCheat: v), MoAlText.progressCheat)),
            MoSetRow(
                title: MoAlText.clientList,
                description: MoAlText.clientListDesc,
                trailing: sw('client-list', s.clientList, (v) => s.copyWith(clientList: v), MoAlText.clientList)),
            MoSetRow(
                title: MoAlText.behavior,
                description: MoAlText.behaviorDesc,
                trailing: sw('behavior', s.behavior, (v) => s.copyWith(behavior: v), MoAlText.behavior)),
            MoSetRow(
                title: MoAlText.multiDial,
                description: MoAlText.multiDialDesc,
                trailing: sw('multi-dial', s.multiDial, (v) => s.copyWith(multiDial: v), MoAlText.multiDial)),
            MoSetRow(
                title: MoAlText.rangeBan,
                description: MoAlText.rangeBanDesc,
                trailing: sw('range-ban', s.rangeBan, (v) => s.copyWith(rangeBan: v), MoAlText.rangeBan)),
            MoSetRow(title: MoAlText.idle, trailing: sw('idle', s.idle, (v) => s.copyWith(idle: v), MoAlText.idle)),
          ]),
          const MoSetGroup(MoAlText.gHow),
          MoSetCard(children: [
            MoSetRow(
              title: MoAlText.banDuration,
              description: MoAlText.banDurationDesc,
              trailing: IgnorePointer(
                ignoring: busy,
                child: Opacity(
                  opacity: busy ? 0.4 : 1,
                  child: MoSelect<int>(
                    key: const ValueKey('mo-al-ban-days'),
                    value: s.banDays,
                    semanticLabel: MoAlText.banDuration,
                    options: [for (final d in MoPbhSettings.banDayOptions) MoSelectOption(d, MoAlText.days(d))],
                    onChanged: (v) => _set(s.copyWith(banDays: v)),
                  ),
                ),
              ),
            ),
            MoSetRow(
                title: MoAlText.ignorePrivate,
                description: MoAlText.ignorePrivateDesc,
                trailing: sw('ignore-private', s.ignorePrivate, (v) => s.copyWith(ignorePrivate: v), MoAlText.ignorePrivate)),
          ]),
          const MoSetGroup(MoAlText.gNet),
          MoSetCard(children: [
            _subscriptionRow(context, s, busy),
            MoSetRow(title: MoAlText.geo, description: MoAlText.geoDesc, trailing: sw('geo', s.geo, (v) => s.copyWith(geo: v), MoAlText.geo)),
            MoSetRow(
              key: const ValueKey('mo-al-btn'),
              title: MoAlText.btn,
              description: s.btn ? MoAlText.btnOn : MoAlText.btnDesc,
              trailing: MoButton(
                key: const ValueKey('mo-al-btn-settings'),
                label: MoAlText.btnSettings,
                small: true,
                onTap: busy ? null : () => unawaited(moAlBtnDialog(context, al)),
              ),
            ),
          ]),
          const MoCardNote(MoAlText.netNote),
        ],
        if (al.isDownloaded)
          MoComponentVersionSection(
            updates: al,
            keyPrefix: 'mo-al',
            title: MoAlText.versionTitle(al.pbhVersion ?? ''),
            currentVersion: al.pbhVersion ?? '',
            note: MoAlText.versionNote,
            now: _now,
            availableVersion: al.latest?.pbh.version,
            availableNotes: al.latest?.pbh.notes,
            releasePage: al.latest?.pbh.releasePage,
            updateEnabled: al.phase != MoAlPhase.updating,
            onImport: () => unawaited(_import(update: true)),
            onCancel: al.cancelDownload,
            onUpdate: () => unawaited(() async {
                  if (al.latest == null) await al.checkUpdate();
                  await al.update();
                }()),
          ),
      ],
    );
  }

  Widget _subscriptionRow(BuildContext context, MoPbhSettings s, bool busy) {
    final on = s.subscription;
    final rule = al.subRule;
    final ago = moAlAgo(rule?.lastUpdate, _now);
    final failed = on && al.subFailed;
    final toggle = MoSwitch(
      key: const ValueKey('mo-al-subscription'),
      value: on,
      semanticLabel: MoAlText.subscription,
      onChanged: busy ? null : (v) => _set(s.copyWith(subscription: v)),
    );
    final running = al.phase == MoAlPhase.running;
    return MoSetRow(
      key: ValueKey('mo-al-sub-${failed ? 'failed' : on ? 'on' : 'off'}'),
      title: MoAlText.subscription,
      description: !on
          ? MoAlText.subscriptionOff
          : failed
              ? MoAlText.subscriptionFailed(ago)
              : MoAlText.subscriptionOn(ago, rule?.count ?? 0),
      descriptionColor: failed ? context.mo.statusDanger : null,
      trailing: MoSetControls(children: [
        if (failed) ...[
          const MoButton(label: MoAlText.netSettings, kind: MoButtonKind.ghost, small: true, onTap: _openNetwork),
          MoButton(
              key: const ValueKey('mo-al-sub-retry'),
              label: MoAlText.retry,
              small: true,
              onTap: running && !al.subUpdating ? () => unawaited(al.updateSubscription()) : null),
        ] else if (on)
          MoButton(
              key: const ValueKey('mo-al-sub-update'),
              label: MoAlText.updateNow,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: running && !al.subUpdating ? () => unawaited(al.updateSubscription()) : null),
        toggle,
      ]),
    );
  }
}

// ======================================================================
// 封禁列表
// ======================================================================

/// 封禁列表（反吸血的下一层）：搜索、全部解封、一页 50 行、单个解封。
class MoAlBanList extends StatefulWidget {
  const MoAlBanList({super.key, required this.antiLeech, required this.onBack, this.now, this.pageSize = 50});
  final MoAntiLeech antiLeech;
  final VoidCallback onBack;
  final DateTime Function()? now;
  final int pageSize;

  @override
  State<MoAlBanList> createState() => _MoAlBanListState();
}

class _MoAlBanListState extends State<MoAlBanList> {
  final _search = TextEditingController();
  int _page = 1;
  MoPbhBanPage? _data;
  bool _loading = true;
  Timer? _debounce;

  MoAntiLeech get al => widget.antiLeech;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await al.bans(page: _page, pageSize: widget.pageSize, search: _search.text.trim());
    if (!mounted) return;
    setState(() {
      _data = d;
      _loading = false;
    });
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _page = 1;
      unawaited(_load());
    });
  }

  Future<void> _unban(MoPbhBan b) async {
    await al.unban(b.address);
    await _load();
  }

  Future<void> _unbanAll() async {
    final n = _data?.total ?? 0;
    final ok = await moConfirm(context,
        title: MoAlText.unbanAllTitle, body: MoAlText.unbanAllBody(n), confirmLabel: MoAlText.unbanAll);
    if (!ok) return;
    await al.unbanAll();
    _page = 1;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final narrow = MediaQuery.sizeOf(context).width < 1100;
    final d = _data;
    final searching = _search.text.trim().isNotEmpty;
    final empty = !_loading && (d == null || d.items.isEmpty);
    final showTools = !(empty && !searching);
    final pages = d == null ? 1 : ((d.total + widget.pageSize - 1) ~/ widget.pageSize).clamp(1, 1 << 30);
    final now = (widget.now ?? DateTime.now)();
    final cols = narrow ? const [3, 3, 2, 1] : const [3, 3, 3, 2, 1];
    Widget cell(int flex, Widget child) => Expanded(flex: flex, child: child);
    TextStyle head = MoText.caption.copyWith(color: c.textTertiary);
    return SingleChildScrollView(
      primary: false,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MoSize.layout.readingMaxWidth + moContentPaddingX(context) * 2),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                moContentPaddingX(context), MoSize.layout.contentPaddingTop, moContentPaddingX(context), MoSpace.s11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: const Offset(-8, 0),
                  child: MoButton(
                    key: const ValueKey('mo-al-bans-back'),
                    label: MoAlText.back,
                    icon: Icons.arrow_back_rounded,
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: widget.onBack,
                  ),
                ),
              ),
              const SizedBox(height: MoSpace.s3),
              Row(children: [
                Expanded(
                  child: Text(MoAlText.banList, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                ),
                if (showTools) ...[
                  MoTextInput(
                    key: const ValueKey('mo-al-bans-search'),
                    controller: _search,
                    hint: MoAlText.search,
                    icon: Icons.search_rounded,
                    width: narrow ? 140 : 200,
                    onChanged: _onSearch,
                  ),
                  const SizedBox(width: MoSpace.s4),
                  MoButton(
                    key: const ValueKey('mo-al-unban-all'),
                    label: MoAlText.unbanAll,
                    small: true,
                    onTap: empty ? null : () => unawaited(_unbanAll()),
                  ),
                ],
              ]),
              const SizedBox(height: MoSpace.s6),
              if (_loading)
                const SizedBox(height: 120)
              else if (empty)
                Container(
                  key: const ValueKey('mo-al-bans-empty'),
                  padding: const EdgeInsets.symmetric(vertical: MoSpace.s10),
                  decoration: BoxDecoration(
                    color: c.surfaceRaised,
                    border: Border.all(color: c.borderSubtle),
                    borderRadius: BorderRadius.circular(MoRadius.lg),
                  ),
                  alignment: Alignment.center,
                  child: Text(searching ? MoAlText.noMatch : MoAlText.empty, style: MoText.bodySm.copyWith(color: c.textTertiary)),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: c.surfaceRaised,
                    border: Border.all(color: c.borderSubtle),
                    borderRadius: BorderRadius.circular(MoRadius.lg),
                  ),
                  child: Column(children: [
                    Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                      child: Row(children: [
                        cell(cols[0], Text(MoAlText.colAddress, style: head)),
                        cell(cols[1], Text(MoAlText.colClient, style: head)),
                        if (!narrow) cell(cols[2], Text(MoAlText.colReason, style: head)),
                        cell(cols[narrow ? 2 : 3], Text(MoAlText.colUnban, style: head)),
                        cell(cols.last, const SizedBox()),
                      ]),
                    ),
                    for (final (i, b) in d!.items.indexed)
                      Container(
                        key: ValueKey('mo-al-ban-${b.address}'),
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s2),
                        decoration: BoxDecoration(
                            border: i == d.items.length - 1 ? null : Border(bottom: BorderSide(color: c.borderSubtle))),
                        child: Row(children: [
                          cell(
                            cols[0],
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(b.address, style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary)),
                              if (al.settings.geo && b.geo.isNotEmpty)
                                Text(b.geo, style: MoText.caption.copyWith(color: c.textTertiary)),
                            ]),
                          ),
                          cell(
                              cols[1],
                              Text(b.client.isEmpty ? MoAlText.noClient : b.client,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: MoText.bodySm.copyWith(color: b.client.isEmpty ? c.textTertiary : c.textSecondary))),
                          if (!narrow)
                            cell(cols[2], Text(moAlReason(b.module), style: MoText.bodySm.copyWith(color: c.textSecondary))),
                          cell(cols[narrow ? 2 : 3],
                              Text(moAlUnbanAt(b.unbanAt, now), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary))),
                          cell(
                            cols.last,
                            Align(
                              alignment: Alignment.centerRight,
                              child: moFlushEnd(MoButton(
                                key: ValueKey('mo-al-unban-${b.address}'),
                                label: MoAlText.unban,
                                kind: MoButtonKind.ghost,
                                small: true,
                                onTap: () => unawaited(_unban(b)),
                              )),
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
              if (!empty && pages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: MoSpace.s4),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text(MoAlText.pager(_page, pages, d!.total), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                    const SizedBox(width: MoSpace.s3),
                    MoIconButton(
                      key: const ValueKey('mo-al-bans-prev'),
                      icon: Icons.arrow_back_rounded,
                      tooltip: MoAlText.prev,
                      small: true,
                      onTap: _page > 1
                          ? () {
                              _page--;
                              unawaited(_load());
                            }
                          : null,
                    ),
                    MoIconButton(
                      key: const ValueKey('mo-al-bans-next'),
                      icon: Icons.arrow_forward_rounded,
                      tooltip: MoAlText.next,
                      small: true,
                      onTap: _page < pages
                          ? () {
                              _page++;
                              unawaited(_load());
                            }
                          : null,
                    ),
                  ]),
                ),
              if (!empty) const MoCardNote(MoAlText.autoUnban),
            ]),
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// 对话框
// ======================================================================

/// 开启前确认框的结果。
enum MoAlConfirmResult { download, import }

/// 开启前的确认框（宽 480）：两行要下载的东西（名字和版本、主机、大小）。
Future<MoAlConfirmResult?> moAlConfirmEnable(BuildContext context, MoPbhManifest m) {
  final c = context.mo;
  Widget line(String name, String host, int size, {bool last = false}) => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle))),
        child: Row(children: [
          Expanded(child: Text(name, style: MoText.bodySm.copyWith(color: c.textPrimary))),
          Text(host, style: MoText.caption.copyWith(color: c.textTertiary)),
          const SizedBox(width: MoSpace.s7),
          SizedBox(
            width: 48,
            child: Text(moAlSize(size),
                textAlign: TextAlign.right, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ),
        ]),
      );
  return showInViewDialog<MoAlConfirmResult>(
    context: context,
    barrierColor: c.scrimModal,
    builder: (context) => MoDialogFrame(
      key: const ValueKey('mo-al-confirm'),
      width: 480,
      title: MoAlText.confirmTitle,
      showClose: true,
      onSubmit: () => Navigator.of(context).pop(MoAlConfirmResult.download),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(MoAlText.confirmBody, style: MoText.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: MoSpace.s5),
        Container(
          decoration: BoxDecoration(border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
          child: Column(children: [
            line(MoAlText.confirmPbh(m.pbh.version), m.pbh.host, m.pbh.size),
            line(MoAlText.confirmJre(m.jre.version), m.jre.host, m.jre.size, last: true),
          ]),
        ),
        const SizedBox(height: MoSpace.s5),
        Text(MoAlText.confirmFoot, style: MoText.body.copyWith(color: c.textSecondary)),
      ]),
      actions: [
        MoButton(
          key: const ValueKey('mo-al-confirm-import'),
          label: MoAlText.confirmImport,
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(MoAlConfirmResult.import),
        ),
        const Spacer(),
        MoButton(label: MoAlText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-al-confirm-ok'),
          label: MoAlText.confirmOk,
          kind: MoButtonKind.primary,
          onTap: () => Navigator.of(context).pop(MoAlConfirmResult.download),
        ),
      ],
    ),
  );
}

/// 红色主按钮的确认框（「删除反吸血组件？」）。
Future<bool> moAlConfirmDanger(BuildContext context, {required String title, required String body, required String confirmLabel}) async {
  final r = await showInViewDialog<bool>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (context) => MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      title: title,
      body: Text(body, style: MoText.body.copyWith(color: context.mo.textSecondary)),
      actions: [
        MoButton(label: MoAlText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop(false)),
        MoButton(
          key: const ValueKey('mo-al-danger-ok'),
          label: confirmLabel,
          kind: MoButtonKind.danger,
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// 「从本地文件导入」（宽 480，见 [moComponentImportDialog]）。返回要导入的结果；取消时 null。
Future<MoAlImportCheck?> moAlImportDialog(BuildContext context, MoAntiLeech al, {required bool update, List<String>? initial}) =>
    moComponentImportDialog<MoAlImportCheck>(
      context,
      keyPrefix: 'mo-al',
      body: MoAlText.importBody,
      okLabel: update ? MoAlText.importUpdate : MoAlText.importOk,
      check: al.checkImport,
      debugPickFiles: MoAntiLeechSettingsPage.debugPickFiles,
      initial: initial,
      verdict: (c) {
        final (MoDotTone tone, String text) = switch (c.kind) {
          MoAlImportKind.verified => (MoDotTone.success, MoAlText.importVerified(c.version)),
          MoAlImportKind.unverified => (MoDotTone.warning, MoAlText.importUnverified(c.version)),
          MoAlImportKind.older => (MoDotTone.danger, MoAlText.importOlder(al.pbhVersion ?? '')),
          MoAlImportKind.notPbh => (MoDotTone.danger, MoAlText.importNotPbh),
          MoAlImportKind.missingJre => (MoDotTone.danger, MoAlText.importMissingJre),
          MoAlImportKind.missingPbh => (MoDotTone.danger, MoAlText.importMissingPbh),
        };
        return MoImportVerdict(tone: tone, text: text, name: c.kind.name, usable: c.usable);
      },
    );

/// BTN 情报网络的对话框（宽 480）：App ID、App Secret（遮住）；开着时主按钮「保存」、左下「关闭 BTN」。
Future<void> moAlBtnDialog(BuildContext context, MoAntiLeech al) async {
  final secret = await al.secrets.read(MoAntiLeech.btnSecret) ?? '';
  if (!context.mounted) return;
  await showInViewDialog<void>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (context) => _BtnDialog(al: al, secret: secret),
  );
}

class _BtnDialog extends StatefulWidget {
  const _BtnDialog({required this.al, required this.secret});
  final MoAntiLeech al;
  final String secret;
  @override
  State<_BtnDialog> createState() => _BtnDialogState();
}

class _BtnDialogState extends State<_BtnDialog> {
  late final _id = TextEditingController(text: widget.al.settings.btnAppId);
  late final _secret = TextEditingController(text: widget.secret);

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  bool get _ready => _id.text.trim().isNotEmpty && _secret.text.trim().isNotEmpty;

  void _save() {
    if (!_ready) return;
    unawaited(widget.al.updateSettings(widget.al.settings.copyWith(btn: true, btnAppId: _id.text.trim()),
        btnAppSecret: _secret.text.trim()));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final on = widget.al.settings.btn;
    Widget field(String label, TextEditingController ctl, {bool obscure = false, String key = ''}) => Padding(
          padding: const EdgeInsets.only(top: MoSpace.s4),
          child: Row(children: [
            SizedBox(width: 96, child: Text(label, style: MoText.bodySm.copyWith(color: c.textSecondary))),
            Expanded(
              child: MoTextInput(
                key: ValueKey(key),
                controller: ctl,
                obscure: obscure,
                mono: true,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
        );
    return MoDialogFrame(
      key: const ValueKey('mo-al-btn-dialog'),
      width: 480,
      title: MoAlText.btnTitle,
      onSubmit: _ready ? _save : null,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(MoAlText.btnBody, style: MoText.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: MoSpace.s2),
        field(MoAlText.btnAppId, _id, key: 'mo-al-btn-id'),
        field(MoAlText.btnSecret, _secret, obscure: true, key: 'mo-al-btn-secret'),
      ]),
      actions: [
        if (on)
          MoButton(
            key: const ValueKey('mo-al-btn-off'),
            label: MoAlText.btnOff,
            kind: MoButtonKind.ghost,
            onTap: () {
              unawaited(widget.al.updateSettings(widget.al.settings.copyWith(btn: false)));
              Navigator.of(context).pop();
            },
          )
        else
          MoButton(
            label: MoAlText.btnTerms,
            kind: MoButtonKind.ghost,
            trailingIcon: Icons.north_east_rounded,
            onTap: () => unawaited(launchUrl(Uri.parse('https://sparkle.pbh-btn.com'), mode: LaunchMode.externalApplication)),
          ),
        const Spacer(),
        MoButton(label: MoAlText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: const ValueKey('mo-al-btn-ok'),
          label: on ? MoAlText.btnSave : MoAlText.btnEnable,
          kind: MoButtonKind.primary,
          onTap: _ready ? _save : null,
        ),
      ],
    );
  }
}

// ======================================================================
// 下载页中栏脚的提醒
// ======================================================================

/// 下载页中栏最下面那一行（行高 32）：黄点「反吸血没有开启」，行尾「开启」；启动失败时「反吸血启动失败」「查看」。
/// 整行点了去设置 → 反吸血；从没下载过的，到了那一页直接出开启前的确认框。没有关闭键。
class MoAlReminderRow extends StatelessWidget {
  const MoAlReminderRow({super.key, required this.antiLeech});
  final MoAntiLeech antiLeech;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final failed = antiLeech.reminderFailed;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('mo-al-reminder'),
        borderRadius: BorderRadius.circular(MoRadius.md),
        hoverColor: c.stateHover,
        onTap: () {
          if (!antiLeech.isDownloaded) MoAntiLeechSettingsPage.pendingConfirm = true;
          MoSettingsRouter.open(MoSettingsPageIds.antiLeech);
        },
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
            child: Row(children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
              const SizedBox(width: MoSpace.s4),
              Expanded(
                child: Text(failed ? MoAlText.reminderFailed : MoAlText.reminderOff,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              ),
              Text(failed ? MoAlText.reminderView : MoAlText.reminderEnable,
                  style: MoText.caption.copyWith(color: c.textSecondary)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 下载页有没有任务（在下载或在做种）：中栏脚那一行用。
bool moAlHasTasks(MoDownloads d) => d.torrents.isNotEmpty;

/// 测试和别处用：下载器在不在运行（[MoManagedQbit.lastStartResult]）。
bool moAlDownloaderReady(MoManagedQbit m) => m.lastStartResult == MoQbitStartResult.ready;
