import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

/// 设置 → 下载器 / 速度 / 连接共用的文案。
abstract final class MoDlSetText {
  // 下载器没在好好运行时的横幅（四页标题下面同一条，和下载页同一套话）
  static const bannerNotRunning = '下载器没有在运行，改动会在它启动后生效';
  static const bannerStarting = '下载器正在启动…';
  static const bannerUpdating = '下载器正在更新…';
  static String bannerFailed(String reason) => '下载器启动失败：$reason';
  static const bannerUnresponsive = '下载器没有回应';
  static const bannerMissing = '下载器的文件不全，重新安装摩多可以恢复';
  static const start = '启动';
  static const retry = '重试';
  static const restart = '重新启动';

  // 「运行」一组的状态行
  static const status = '状态';
  static const running = '在运行';
  static const notRunning = '没有在运行';
  static const starting = '正在启动…';
  static const updating = '正在更新…';
  static const unresponsive = '没有回应';
  static const missing = '文件不全，无法启动';

  // 启动失败的原因（照实写）
  static const reasonTimeout = '启动后没有响应';
  static const reasonFailed = '程序没能运行起来';

  // 送不过去
  static const notApplied = '没有改成：下载器没有回应';

  // 输入框填得不对
  static const needPositiveOrEmpty = '填 1 以上的整数，或留空';
  static const needPort = '填 1024 到 65535';
  static const needTime = '填 00:00 到 23:59';
  static const blankIsUnlimited = '留空为不限';
}

/// 下载器现在的状态（横幅和「运行」一组的状态行）。
enum MoDlRunState { running, notRunning, starting, updating, failed, unresponsive, missing }

/// 从下载页的连接状态推出下载器的状态。
MoDlRunState moDlRunStateOf(MoDownloads d) {
  final m = d.managed;
  if (d.managedMissing || m.programMissing || m.lastStartResult == MoQbitStartResult.componentMissing) {
    return MoDlRunState.missing;
  }
  // 换版本时下载器会停一小会儿（单独更新）：转圈 ＋「正在更新…」，不给键。
  if (m.updating) return MoDlRunState.updating;
  if (m.starting) return MoDlRunState.starting;
  if (d.connection == MoDownloadsConnection.connected) return MoDlRunState.running;
  if (d.connection == MoDownloadsConnection.connecting) return MoDlRunState.starting;
  final last = m.lastStartResult;
  if (last == MoQbitStartResult.failed || last == MoQbitStartResult.timeout) return MoDlRunState.failed;
  if (d.connection == MoDownloadsConnection.authFailed || d.connection == MoDownloadsConnection.banned) {
    return MoDlRunState.unresponsive;
  }
  if (d.connection == MoDownloadsConnection.unreachable && !d.managedNotRunning) return MoDlRunState.unresponsive;
  return MoDlRunState.notRunning;
}

/// 启动失败的原因。
String moDlFailReason(MoDownloads d) =>
    d.managed.lastStartResult == MoQbitStartResult.failed ? MoDlSetText.reasonFailed : MoDlSetText.reasonTimeout;

/// 横幅和状态行上的键：启动、重试、重新启动。
Future<void> moDlRunAction(MoDownloads d, MoDlRunState s) async {
  switch (s) {
    case MoDlRunState.notRunning:
    case MoDlRunState.failed:
      await d.startManaged();
    case MoDlRunState.unresponsive:
    case MoDlRunState.running:
      await d.managed.restart();
      await d.load();
    case MoDlRunState.starting:
    case MoDlRunState.updating:
    case MoDlRunState.missing:
      break;
  }
}

/// 四页标题下面的横幅（12.18「下载器没在好好运行时」）。正常时什么也不画。
class MoDlRunBanner extends StatelessWidget {
  const MoDlRunBanner({super.key, required this.downloads});
  final MoDownloads downloads;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final s = moDlRunStateOf(downloads);
    if (s == MoDlRunState.running) return const SizedBox.shrink();
    final danger = s == MoDlRunState.failed || s == MoDlRunState.unresponsive || s == MoDlRunState.missing;
    final (String text, String? action) = switch (s) {
      MoDlRunState.notRunning => (MoDlSetText.bannerNotRunning, MoDlSetText.start),
      MoDlRunState.starting => (MoDlSetText.bannerStarting, null),
      MoDlRunState.updating => (MoDlSetText.bannerUpdating, null),
      MoDlRunState.failed => (MoDlSetText.bannerFailed(moDlFailReason(downloads)), MoDlSetText.retry),
      MoDlRunState.unresponsive => (MoDlSetText.bannerUnresponsive, MoDlSetText.restart),
      MoDlRunState.missing => (MoDlSetText.bannerMissing, null),
      MoDlRunState.running => ('', null),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: MoSpace.s6),
      child: Container(
        key: ValueKey('mo-dlset-banner-${s.name}'),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        decoration: BoxDecoration(
          color: danger ? c.statusDangerSubtle : c.surfaceRaised,
          border: danger ? null : Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(children: [
          if (s == MoDlRunState.starting || s == MoDlRunState.updating)
            SizedBox(
              width: MoSize.icon.sm,
              height: MoSize.icon.sm,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.textTertiary),
            )
          else
            Icon(danger ? Icons.error_outline_rounded : Icons.info_outline_rounded,
                size: MoSize.icon.sm, color: danger ? c.statusDanger : c.textTertiary),
          const SizedBox(width: MoSpace.s4),
          Expanded(child: Text(text, style: MoText.bodySm.copyWith(color: c.textPrimary))),
          if (action != null) ...[
            const SizedBox(width: MoSpace.s5),
            MoButton(
              key: ValueKey('mo-dlset-banner-action-${s.name}'),
              label: action,
              small: true,
              onTap: () => unawaited(moDlRunAction(downloads, s)),
            ),
          ],
        ]),
      ),
    );
  }
}

/// 设置页里改下载器设置的公共做法：记下、在运行就送过去、送不过去退回原值并出「没有改成」带「重试」。
mixin MoDlPrefsApply<T extends StatefulWidget> on State<T> {
  MoDownloads get downloads;
  MoQbitPrefs get qbitPrefs;
  MoManagedQbit get managed => downloads.managed;

  bool get downloaderRunning => downloads.connection == MoDownloadsConnection.connected;

  Future<MoQbitPrefResult> applyPrefs(Map<String, Object?> changes, {String? proxyPassword}) async {
    final client = downloaderRunning ? await managed.connectedClient() : null;
    final MoQbitPrefResult r;
    try {
      // 在运行却连不上：当作送不过去。
      if (downloaderRunning && client == null) {
        r = MoQbitPrefResult.failed;
      } else {
        r = await qbitPrefs.set(changes, client: client, proxyPassword: proxyPassword);
      }
    } finally {
      client?.close();
    }
    if (r == MoQbitPrefResult.failed && mounted) {
      BlurSnackBar.show(
        context,
        MoDlSetText.notApplied,
        actionText: MoDlSetText.retry,
        onAction: () => unawaited(applyPrefs(changes, proxyPassword: proxyPassword)),
      );
    }
    if (mounted) setState(() {});
    return r;
  }
}

/// 设置行里的数字输入框（12.18「改了什么时候生效」）：按 Enter 或焦点离开时生效，Esc 退回原值；
/// 填得不对时红框、这一行下面一行红字，不送出去也不记。
class MoPrefNumberRow extends StatefulWidget {
  const MoPrefNumberRow({
    super.key,
    required this.fieldKey,
    required this.title,
    this.description,
    required this.value,
    required this.onCommit,
    this.unit,
    this.blankMeansUnlimited = false,
    this.min = 1,
    this.max,
    this.errorText = MoDlSetText.needPositiveOrEmpty,
    this.leading,
    this.focusNode,
    this.enabled = true,
    this.indent = false,
  });

  final String fieldKey;
  final String title;
  final String? description;

  /// 现在的值；不限（留空）时 null。
  final int? value;

  /// 生效：填的数，留空（不限）时 null。
  final ValueChanged<int?> onCommit;
  final String? unit;
  final bool blankMeansUnlimited;
  final int min;
  final int? max;
  final String errorText;

  /// 输入框左边的东西（监听端口的「随机」）。
  final Widget? leading;
  final FocusNode? focusNode;
  final bool enabled;

  /// 缩进一级（上一行开着才有的子行）。
  final bool indent;

  @override
  State<MoPrefNumberRow> createState() => _MoPrefNumberRowState();
}

class _MoPrefNumberRowState extends State<MoPrefNumberRow> {
  late final TextEditingController _ctl = TextEditingController(text: _show(widget.value));
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  bool _bad = false;

  /// 刚送出去、还没回到 [MoPrefNumberRow.value] 的值（Enter 以后焦点也会离开，不送第二次）。
  (int?,)? _sent;

  String _show(int? v) => v == null ? '' : '$v';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant MoPrefNumberRow old) {
    super.didUpdateWidget(old);
    // 别处改了（送不过去退回、「随机」）：没在输入时跟着变。
    if (old.value != widget.value) _sent = null;
    if (!_focus.hasFocus && old.value != widget.value) {
      _ctl.text = _show(widget.value);
      _bad = false;
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    if (widget.focusNode == null) _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) _commit();
  }

  /// 不合格时 null；合格时 (值)；留空时 (null)。
  (int?,)? _parse(String t) {
    final s = t.trim();
    if (s.isEmpty) return widget.blankMeansUnlimited ? (null,) : null;
    final v = int.tryParse(s);
    if (v == null || v < widget.min || (widget.max != null && v > widget.max!)) return null;
    return (v,);
  }

  void _commit() {
    final p = _parse(_ctl.text);
    if (p == null) return;
    if (p.$1 == widget.value || p == _sent) return;
    _sent = p;
    widget.onCommit(p.$1);
  }

  void _revert() {
    _ctl.text = _show(widget.value);
    setState(() => _bad = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final field = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          _revert();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MoTextInput(
        key: ValueKey('mo-dlset-${widget.fieldKey}'),
        controller: _ctl,
        focusNode: _focus,
        width: moNumberFieldWidth,
        unit: widget.unit,
        error: _bad,
        readOnly: !widget.enabled,
        onChanged: (t) => setState(() => _bad = _parse(t) == null),
        onSubmitted: (_) => _commit(),
      ),
    );
    final row = MoSetRow(
      title: widget.title,
      description: widget.description,
      enabled: widget.enabled,
      trailing: widget.leading == null ? field : MoSetControls(children: [widget.leading!, field]),
      below: _bad
          ? Text(widget.errorText,
              key: ValueKey('mo-dlset-${widget.fieldKey}-bad'), style: MoText.caption.copyWith(color: c.statusDanger))
          : null,
    );
    return widget.indent ? moIndented(row) : row;
  }
}

/// 缩进一级的子行（12.18：上一行开着才有的行）。
Widget moIndented(Widget row) => Padding(padding: const EdgeInsets.only(left: MoSpace.s8), child: row);

/// 「运行」一组的状态行。
class MoDlStatusRow extends StatelessWidget {
  const MoDlStatusRow({super.key, required this.downloads});
  final MoDownloads downloads;

  @override
  Widget build(BuildContext context) {
    final s = moDlRunStateOf(downloads);
    final (MoDotTone tone, String label, String? action) = switch (s) {
      MoDlRunState.running => (MoDotTone.success, MoDlSetText.running, MoDlSetText.restart),
      MoDlRunState.notRunning => (MoDotTone.neutral, MoDlSetText.notRunning, MoDlSetText.start),
      MoDlRunState.starting => (MoDotTone.neutral, MoDlSetText.starting, null),
      MoDlRunState.updating => (MoDotTone.neutral, MoDlSetText.updating, null),
      MoDlRunState.failed => (MoDotTone.danger, MoDlSetText.bannerFailed(moDlFailReason(downloads)), MoDlSetText.retry),
      MoDlRunState.unresponsive => (MoDotTone.danger, MoDlSetText.unresponsive, MoDlSetText.restart),
      MoDlRunState.missing => (MoDotTone.danger, MoDlSetText.missing, null),
    };
    return MoStateRow(
      key: const ValueKey('mo-qbit-status'),
      title: MoDlSetText.status,
      state: MoDotState(key: ValueKey('mo-dlset-status-${s.name}'), tone: tone, label: label),
      trailing: action == null
          ? null
          : MoButton(
              key: ValueKey('mo-dlset-status-action-${s.name}'),
              label: action,
              kind: s == MoDlRunState.running ? MoButtonKind.ghost : MoButtonKind.secondary,
              small: true,
              onTap: () => unawaited(moDlRunAction(downloads, s)),
            ),
    );
  }
}

/// 设置 → 连接打开时要滚到的组（从连接诊断的「连接设置」来）。打开一次就清掉。
abstract final class MoDlSettingsAnchor {
  static const port = 'port';
  static const discovery = 'discovery';
  static const proxy = 'proxy';

  static String? pending;

  static String? take() {
    final a = pending;
    pending = null;
    return a;
  }
}

/// 打开设置 → 连接；[anchor] 给了就滚到那一组（连接诊断的「连接设置」）。
void moOpenConnectionSettings([String? anchor]) {
  MoDlSettingsAnchor.pending = anchor;
  MoSettingsRouter.open(MoSettingsPageIds.connection);
}
