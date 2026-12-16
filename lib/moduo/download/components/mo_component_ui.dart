import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// 「版本」一组和「从本地文件导入」共用的文案（12.18 反吸血的「版本」一组；下载器照它，只换叫法）。
abstract final class MoComponentText {
  static const gVersion = '版本';
  static String upToDate(String when) => when.isEmpty ? '没有检查过' : '已是最新 · $when检查';
  static const checking = '正在检查…';
  static String available(String v, String? notes) => notes == null ? '有新版本 $v' : '有新版本 $v：$notes';
  static String updatingTo(String v) => '正在下载 $v';
  static const swapping = '正在换成新版本…';
  static String updateFailed(String v, String old) => '更新到 $v 没有成功，已换回 $old';
  static String checkFailed(String host) => host.isEmpty ? '检查失败' : '检查失败：连不上 $host';
  static const checkUpdate = '检查更新';
  static const releaseNotes = '更新说明';
  static const update = '更新';
  static const autoCheck = '自动检查更新';
  static const autoCheckDesc = '每天联网检查一次，只提示，不自动下载';
  static const cancel = '取消';
  static const retry = '重试';
  static const netSettings = '网络设置';
  static const importFile = '从文件导入…';

  static const importTitle = '从本地文件导入';
  static const importFileRow = '文件';
  static const importPick = '选择…';
  static const importNone = '没有选择';
  static const importChecking = '正在检查…';
  static String importVerified(String v) => '$v，摩多验证过';
  static String importUnverified(String v) => '这是 $v，摩多还没有验证过这个版本，可能用不了';
  static String importOlder(String old) => '比现在用的 $old 旧，换回旧版本可能启动不了';
  static const importUpdate = '导入并更新';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 「今天 14:02」「11 月 16 日 09:30」（检查更新的时间）。
String moComponentWhen(DateTime? t, DateTime now) {
  if (t == null) return '';
  final hm = '${_two(t.hour)}:${_two(t.minute)}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) return '今天 $hm ';
  return '${t.month} 月 ${t.day} 日 $hm ';
}

String _speed(double bps) {
  if (bps >= 1 << 20) return '${(bps / (1 << 20)).toStringAsFixed(1)} MB/s';
  if (bps >= 1 << 10) return '${(bps / (1 << 10)).round()} KB/s';
  return '${bps.round()} B/s';
}

void _openNetwork() => MoSettingsRouter.open(MoSettingsPageIds.network);

/// 转圈加一句（「正在校验和解压…」）。
class MoComponentBusy extends StatelessWidget {
  const MoComponentBusy(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textTertiary),
      ),
      const SizedBox(width: MoSpace.s3),
      Flexible(child: Text(label, style: MoText.bodySm.copyWith(color: c.textSecondary))),
    ]);
  }
}

/// 进度条（最宽 320）和「36 / 62 MB · 2.1 MB/s」。
class MoComponentProgressBar extends StatelessWidget {
  const MoComponentProgressBar(this.p, {super.key, this.barKey = const ValueKey('mo-al-progress')});
  final MoComponentProgress p;
  final Key barKey;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final f = p.total <= 0 ? 0.0 : (p.received / p.total).clamp(0.0, 1.0);
    final mb = '${(p.received / (1 << 20)).round()} / ${(p.total / (1 << 20)).round()} MB';
    return Row(children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: SizedBox(
          width: 320,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              key: barKey,
              value: f,
              minHeight: 4,
              color: c.accentDefault,
              backgroundColor: c.borderDefault,
            ),
          ),
        ),
      ),
      const SizedBox(width: MoSpace.s5),
      Flexible(
        child: Text(p.speed > 0 ? '$mb · ${_speed(p.speed)}' : mb,
            style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ),
    ]);
  }
}

/// 「版本」一组：组名、卡片（版本那一行、「自动检查更新」）、卡片下面一行灰字。
///
/// 版本那一行按 [MoComponentUpdates.updatePhase] 写：已是最新 / 正在检查 / 有新版本 / 下载中 / 正在换成新版本 /
/// 更新失败 / 检查失败。键的名字以 [keyPrefix] 开头（反吸血是 `mo-al`，下载器是 `mo-dlver`）。
class MoComponentVersionSection extends StatelessWidget {
  const MoComponentVersionSection({
    super.key,
    required this.updates,
    required this.keyPrefix,
    required this.title,
    required this.currentVersion,
    required this.note,
    required this.now,
    required this.onImport,
    required this.onUpdate,
    required this.onCancel,
    this.availableVersion,
    this.availableNotes,
    this.releasePage,
    this.updateEnabled = true,
  });

  final MoComponentUpdates updates;
  final String keyPrefix;

  /// 第一行的名字（「PeerBanHelper 9.5.5」「下载器 5.3.0」）。
  final String title;

  /// 现在用的版本（「已换回 9.5.5」）。
  final String currentVersion;

  /// 卡片下面那一行灰字。
  final String note;
  final DateTime now;

  /// 有新版本时：版本、冒号后面那一句、「更新说明」打开的页面。
  final String? availableVersion;
  final String? availableNotes;
  final Uri? releasePage;

  final VoidCallback onImport;
  final VoidCallback onUpdate;
  final VoidCallback onCancel;

  /// 「更新」键能不能点（反吸血正在换版本时不能）。
  final bool updateEnabled;

  @override
  Widget build(BuildContext context) {
    final u = updates;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const MoSetGroup(MoComponentText.gVersion),
      MoSetCard(children: [
        _versionRow(context),
        MoSetRow(
          title: MoComponentText.autoCheck,
          description: MoComponentText.autoCheckDesc,
          trailing: MoSwitch(
            key: ValueKey('$keyPrefix-auto-check'),
            value: u.autoCheck,
            semanticLabel: MoComponentText.autoCheck,
            onChanged: (v) => unawaited(u.setAutoCheck(v)),
          ),
        ),
      ]),
      MoCardNote(note),
    ]);
  }

  Widget _versionRow(BuildContext context) {
    final u = updates;
    final c = context.mo;
    final ghostImport = MoButton(
        key: ValueKey('$keyPrefix-import-file'), label: MoComponentText.importFile, kind: MoButtonKind.ghost, small: true, onTap: onImport);
    final key = ValueKey('$keyPrefix-version-${u.updatePhase.name}');
    switch (u.updatePhase) {
      case MoComponentUpdatePhase.checking:
        return MoStateRow(key: key, title: title, state: const MoComponentBusy(MoComponentText.checking));
      case MoComponentUpdatePhase.available:
        return MoStateRow(
          key: key,
          title: title,
          state: Text(MoComponentText.available(availableVersion ?? '', availableNotes),
              style: MoText.bodySm.copyWith(color: c.textSecondary)),
          trailing: MoSetControls(children: [
            if (releasePage != null)
              MoButton(
                label: MoComponentText.releaseNotes,
                kind: MoButtonKind.ghost,
                small: true,
                trailingIcon: Icons.north_east_rounded,
                onTap: () => unawaited(launchUrl(releasePage!, mode: LaunchMode.externalApplication)),
              ),
            MoButton(
                key: ValueKey('$keyPrefix-update'),
                label: MoComponentText.update,
                kind: MoButtonKind.primary,
                small: true,
                onTap: updateEnabled ? onUpdate : null),
          ]),
        );
      case MoComponentUpdatePhase.downloading:
        return MoStateRow(
          key: key,
          title: title,
          state: Text(MoComponentText.updatingTo(availableVersion ?? ''), style: MoText.bodySm.copyWith(color: c.textSecondary)),
          trailing: MoButton(label: MoComponentText.cancel, small: true, onTap: onCancel),
          below: u.progress == null ? null : MoComponentProgressBar(u.progress!, barKey: ValueKey('$keyPrefix-progress')),
        );
      case MoComponentUpdatePhase.installing:
        return MoStateRow(key: key, title: title, state: const MoComponentBusy(MoComponentText.swapping));
      case MoComponentUpdatePhase.failed:
        return MoStateRow(
          key: key,
          title: title,
          state: MoDotState(tone: MoDotTone.warning, label: MoComponentText.updateFailed(u.updateFailedVersion, currentVersion)),
          trailing: MoSetControls(children: [
            ghostImport,
            MoButton(key: ValueKey('$keyPrefix-update-retry'), label: MoComponentText.retry, small: true, onTap: onUpdate),
          ]),
        );
      case MoComponentUpdatePhase.checkFailed:
        return MoStateRow(
          key: key,
          title: title,
          state: MoDotState(tone: MoDotTone.danger, label: MoComponentText.checkFailed(u.checkFailHost)),
          trailing: MoSetControls(children: [
            const MoButton(label: MoComponentText.netSettings, kind: MoButtonKind.ghost, small: true, onTap: _openNetwork),
            MoButton(label: MoComponentText.checkUpdate, small: true, onTap: () => unawaited(u.checkUpdate())),
          ]),
        );
      case MoComponentUpdatePhase.idle:
        return MoStateRow(
          key: key,
          title: title,
          state: Text(MoComponentText.upToDate(moComponentWhen(u.lastCheck, now)), style: MoText.bodySm.copyWith(color: c.textTertiary)),
          trailing: MoSetControls(children: [
            ghostImport,
            MoButton(
                key: ValueKey('$keyPrefix-check'), label: MoComponentText.checkUpdate, small: true, onTap: () => unawaited(u.checkUpdate())),
          ]),
        );
    }
  }
}

/// 导入对话框里那一行结果：圆点颜色、一句话、给键用的名字、能不能导入。
class MoImportVerdict {
  const MoImportVerdict({required this.tone, required this.text, required this.name, required this.usable});
  final MoDotTone tone;
  final String text;
  final String name;
  final bool usable;
}

/// 「从本地文件导入」（宽 480）：正文、「文件」一行和「选择…」、选了以后的结果、「取消」和主按钮。返回 [check] 的
/// 结果；取消时 null。键的名字以 [keyPrefix] 开头（`<prefix>-import`、`-import-pick`、`-import-ok`、`-import-<结果>`）。
Future<T?> moComponentImportDialog<T>(
  BuildContext context, {
  required String keyPrefix,
  required String body,
  required String okLabel,
  required Future<T> Function(List<String> files) check,
  required MoImportVerdict Function(T result) verdict,
  required Future<List<String>> Function()? debugPickFiles,
  List<String>? initial,
}) =>
    showInViewDialog<T>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (context) => _ImportDialog<T>(
        keyPrefix: keyPrefix,
        body: body,
        okLabel: okLabel,
        check: check,
        verdict: verdict,
        debugPickFiles: debugPickFiles,
        initial: initial,
      ),
    );

class _ImportDialog<T> extends StatefulWidget {
  const _ImportDialog({
    required this.keyPrefix,
    required this.body,
    required this.okLabel,
    required this.check,
    required this.verdict,
    required this.debugPickFiles,
    this.initial,
  });
  final String keyPrefix;
  final String body;
  final String okLabel;
  final Future<T> Function(List<String>) check;
  final MoImportVerdict Function(T) verdict;
  final Future<List<String>> Function()? debugPickFiles;
  final List<String>? initial;
  @override
  State<_ImportDialog<T>> createState() => _ImportDialogState<T>();
}

class _ImportDialogState<T> extends State<_ImportDialog<T>> {
  List<String> _files = const [];
  T? _check;
  bool _checking = false;

  String get _p => widget.keyPrefix;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) unawaited(_use(widget.initial!));
  }

  Future<void> _pick() async {
    List<String> files;
    final debug = widget.debugPickFiles;
    if (debug != null) {
      files = await debug();
    } else {
      final picked = await openFiles(acceptedTypeGroups: const [XTypeGroup(label: 'zip', extensions: ['zip'])]);
      files = [for (final f in picked) f.path];
    }
    if (files.isEmpty) return;
    await _use(files);
  }

  Future<void> _use(List<String> files) async {
    setState(() {
      _files = files;
      _checking = true;
      _check = null;
    });
    final c = await widget.check(files);
    if (!mounted) return;
    setState(() {
      _check = c;
      _checking = false;
    });
  }

  MoImportVerdict? get _verdict {
    final c = _check;
    return c == null ? null : widget.verdict(c);
  }

  Widget _result(BuildContext context) {
    if (_checking) return const MoComponentBusy(MoComponentText.importChecking);
    final v = _verdict;
    if (v == null) return const SizedBox.shrink();
    return MoDotState(key: ValueKey('$_p-import-${v.name}'), tone: v.tone, label: v.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final usable = _verdict?.usable ?? false;
    final names = _files.map((f) => f.split(RegExp(r'[\\/]')).last).join('、');
    void ok() => Navigator.of(context).pop(_check);
    return MoDialogFrame(
      key: ValueKey('$_p-import'),
      width: 480,
      title: MoComponentText.importTitle,
      onSubmit: usable ? ok : null,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.body, style: MoText.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: MoSpace.s6),
        Row(children: [
          SizedBox(width: 48, child: Text(MoComponentText.importFileRow, style: MoText.bodySm.copyWith(color: c.textSecondary))),
          Expanded(
            // 选了两个时只写文件名、顿号隔开，悬停写完整路径。
            child: Tooltip(
              key: ValueKey('$_p-import-files'),
              message: _files.join('\n'),
              child: Text(_files.isEmpty ? MoComponentText.importNone : names,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.bodySm.copyWith(color: _files.isEmpty ? c.textTertiary : c.textPrimary)),
            ),
          ),
          const SizedBox(width: MoSpace.s4),
          MoButton(key: ValueKey('$_p-import-pick'), label: MoComponentText.importPick, small: true, onTap: () => unawaited(_pick())),
        ]),
        const SizedBox(height: MoSpace.s4),
        Padding(padding: const EdgeInsets.only(left: 48), child: _result(context)),
      ]),
      actions: [
        MoButton(label: MoComponentText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop()),
        MoButton(
          key: ValueKey('$_p-import-ok'),
          label: widget.okLabel,
          kind: MoButtonKind.primary,
          onTap: usable ? ok : null,
        ),
      ],
    );
  }
}
