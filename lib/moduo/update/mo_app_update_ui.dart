// 设置 → 关于摩多「版本」那一行和「自动更新」、更新说明对话框、「重启并更新」的确认框。
// 样子照反吸血、下载器的「版本」一组（MoStateRow、MoComponentBusy、MoComponentProgressBar、MoDotState），不另做。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/components/mo_component.dart' show MoComponentProgress;
import 'package:nipaplay/moduo/download/components/mo_component_ui.dart' show MoComponentBusy, MoComponentProgressBar, moComponentWhen;
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart' show MoStateRow, MoDotState, MoDotTone;
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart' show MoUpdateFailKind;
import 'package:nipaplay/moduo/update/mo_update_download.dart' show MoUpdateDownloadFail;
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

void _openDownload(MoUpdateManifest m) {
  final uri = Uri.tryParse(m.downloadPage);
  if (uri != null && m.downloadPage.isNotEmpty) unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
}

/// 「重启并更新」（行里的、提示条上的、更新说明对话框里的都走这里）：正在放片时先确认（宽 400），没在放片时直接做。
Future<void> moRestartAndUpdate(BuildContext context, MoAppUpdates u) async {
  var playing = false;
  try {
    playing = Provider.of<VideoPlayerState>(context, listen: false).status == PlayerStatus.playing;
  } catch (_) {}
  if (playing) {
    final c = context.mo;
    final ok = await showInViewDialog<bool>(
      context: context,
      barrierColor: c.scrimModal,
      builder: (context) => MoDialogFrame(
        key: const ValueKey('mo-update-restart-confirm'),
        width: 400,
        title: MoUpdateText.confirmTitle,
        body: Text(MoUpdateText.confirmBody, style: MoText.bodySm.copyWith(color: c.textSecondary)),
        actions: [
          const Spacer(),
          MoButton(label: MoUpdateText.cancel, kind: MoButtonKind.ghost, onTap: () => Navigator.of(context).pop(false)),
          MoButton(
            key: const ValueKey('mo-update-restart-confirm-ok'),
            label: MoUpdateText.restartUpdate,
            kind: MoButtonKind.primary,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await u.restartAndUpdate();
}

/// 「版本」那一行（没有发布地址时只写「摩多 0.1.0 · Windows」），有地址时下面再跟「自动更新」。
List<Widget> moAppVersionRows(BuildContext context, {required MoAppUpdates updates, required String version, required String platform, DateTime? now}) {
  final c = context.mo;
  final u = updates;
  final title = MoUpdateText.title(version, platform);
  if (!u.configured) {
    return [MoSetRow(key: const ValueKey('mo-about-version'), title: title)];
  }
  final check = MoButton(
      key: const ValueKey('mo-about-check-update'), label: MoUpdateText.checkUpdate, small: true, onTap: () => unawaited(u.checkNow()));
  final key = ValueKey('mo-about-version-${u.phase.name}');
  final m = u.available;
  final v = m?.version ?? '';
  Widget? notes() => m == null || m.notes.trim().isEmpty
      ? null
      : MoButton(
          key: const ValueKey('mo-about-update-notes'),
          label: MoUpdateText.releaseNotes,
          kind: MoButtonKind.ghost,
          small: true,
          onTap: () => unawaited(moShowUpdateNotes(context, m, updates: u)),
        );
  Widget? downloadPage() => m == null || m.downloadPage.isEmpty
      ? null
      : MoButton(
          key: const ValueKey('mo-about-update-page'),
          label: MoUpdateText.downloadPage,
          kind: MoButtonKind.ghost,
          small: true,
          icon: Icons.open_in_new_rounded,
          onTap: () => _openDownload(m),
        );
  final retry = MoButton(
      key: const ValueKey('mo-about-update-retry'), label: MoUpdateText.retry, small: true, onTap: () => unawaited(u.download()));
  Widget controls(List<Widget?> children) => MoSetControls(children: [for (final w in children) if (w != null) w]);
  Text secondary(String s) => Text(s, style: MoText.bodySm.copyWith(color: c.textSecondary));

  final Widget row;
  switch (u.phase) {
    case MoAppUpdatePhase.checking:
      row = MoStateRow(key: key, title: title, state: const MoComponentBusy(MoUpdateText.checking));
    case MoAppUpdatePhase.available:
      // 能在摩多里下（自动更新关着、取消过的）：主按钮「下载」不带箭头；不能的（没有 moduo-update.exe）：打开下载页
      final inApp = u.canDownload;
      row = MoStateRow(
        key: key,
        title: title,
        state: secondary(MoUpdateText.available(v)),
        trailing: controls([
          notes(),
          MoButton(
            key: const ValueKey('mo-about-update-download'),
            label: MoUpdateText.download,
            kind: MoButtonKind.primary,
            small: true,
            icon: inApp ? null : Icons.open_in_new_rounded,
            onTap: inApp ? () => unawaited(u.download()) : (m!.downloadPage.isEmpty ? null : () => _openDownload(m)),
          ),
        ]),
      );
    case MoAppUpdatePhase.downloading:
      row = MoStateRow(
        key: key,
        title: title,
        state: secondary(MoUpdateText.downloading(v)),
        trailing: controls([
          notes(),
          MoButton(key: const ValueKey('mo-about-update-cancel'), label: MoUpdateText.cancel, small: true, onTap: u.cancelDownload),
        ]),
        below: u.downloadTotal <= 0
            ? null
            : MoComponentProgressBar(
                MoComponentProgress(index: 1, count: 1, received: u.downloadDone, total: u.downloadTotal, speed: u.downloadSpeed),
                barKey: const ValueKey('mo-about-update-progress')),
      );
    case MoAppUpdatePhase.verifying:
      row = MoStateRow(key: key, title: title, state: MoComponentBusy(MoUpdateText.verifying(v)));
    case MoAppUpdatePhase.ready:
      row = MoStateRow(
        key: key,
        title: title,
        state: secondary(u.applyOnExit ? MoUpdateText.readyOnExit(v) : MoUpdateText.ready(v)),
        trailing: controls([
          notes(),
          if (!u.applyOnExit)
            MoButton(
              key: const ValueKey('mo-about-update-on-exit'),
              label: MoUpdateText.updateOnExit,
              small: true,
              onTap: () => unawaited(u.setApplyOnExit(true)),
            ),
          MoButton(
            key: const ValueKey('mo-about-update-restart'),
            label: MoUpdateText.restartUpdate,
            // 选了退出时更新：「重启并更新」降成次级，能改主意
            kind: u.applyOnExit ? MoButtonKind.secondary : MoButtonKind.primary,
            small: true,
            onTap: () => unawaited(moRestartAndUpdate(context, u)),
          ),
        ]),
      );
    case MoAppUpdatePhase.downloadFailed:
      final unreachable = u.downloadFail == MoUpdateDownloadFail.unreachable && u.downloadFailHost.isNotEmpty;
      row = MoStateRow(
        key: key,
        title: title,
        state: MoDotState(
          tone: MoDotTone.danger,
          dot: false,
          label: switch (u.downloadFail) {
            MoUpdateDownloadFail.unreachable when unreachable => MoUpdateText.downloadFailUnreachable(v, u.downloadFailHost),
            MoUpdateDownloadFail.invalid => MoUpdateText.downloadFailInvalid(v),
            MoUpdateDownloadFail.disk => MoUpdateText.downloadFailDisk(v),
            _ => MoUpdateText.downloadFailOther(v),
          },
        ),
        trailing: controls([
          if (unreachable)
            MoButton(
                label: MoUpdateText.netSettings,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => MoSettingsRouter.open(MoSettingsPageIds.network))
          else
            downloadPage(),
          retry,
        ]),
      );
    case MoAppUpdatePhase.applyFailed:
      final r = u.lastApply;
      row = MoStateRow(
        key: key,
        title: title,
        state: MoDotState(
          tone: MoDotTone.warning,
          label: r == null
              ? MoUpdateText.applyFailed(v)
              : r.rolledBack
                  ? MoUpdateText.applyRolledBack(r.toVersion, r.fromVersion)
                  : MoUpdateText.applyFailed(r.toVersion),
        ),
        trailing: controls([downloadPage(), retry]),
      );
    case MoAppUpdatePhase.failed:
      final unreachable = u.failKind == MoUpdateFailKind.unreachable && u.failHost.isNotEmpty;
      row = MoStateRow(
        key: key,
        title: title,
        state: MoDotState(
          tone: MoDotTone.danger,
          label: unreachable
              ? MoUpdateText.failUnreachable(u.failHost)
              : u.failKind == MoUpdateFailKind.invalid
                  ? MoUpdateText.failInvalid
                  : MoUpdateText.failOther,
        ),
        trailing: MoSetControls(children: [
          if (unreachable)
            MoButton(
                label: MoUpdateText.netSettings,
                kind: MoButtonKind.ghost,
                small: true,
                onTap: () => MoSettingsRouter.open(MoSettingsPageIds.network)),
          check,
        ]),
      );
    case MoAppUpdatePhase.idle:
      final when = moComponentWhen(u.lastCheck, now ?? DateTime.now());
      row = MoStateRow(
        key: key,
        title: title,
        state: Text(when.isEmpty ? MoUpdateText.neverChecked : MoUpdateText.upToDate(when),
            style: MoText.bodySm.copyWith(color: c.textTertiary)),
        trailing: check,
      );
  }
  return [
    row,
    MoSetRow(
      title: MoUpdateText.autoCheck,
      description: MoUpdateText.autoCheckDesc,
      trailing: MoSwitch(
        key: const ValueKey('mo-about-auto-check'),
        value: u.autoCheck,
        semanticLabel: MoUpdateText.autoCheck,
        onChanged: (v) => unawaited(u.setAutoCheck(v)),
      ),
    ),
  ];
}

/// 更新说明对话框：宽 480；标题「摩多 0.2.0」；有发布日期时上面一行灰字；正文按原文分段、不渲染格式，超过 360 高滚动。
/// 底部主按钮跟着状态：有新版本时「下载」；下载中、校验中只有「关闭」；已准备好、选了退出时更新时「重启并更新」。
/// 不给 [updates]（「已更新到 0.2.0」提示条上点开的）只有「关闭」。
Future<void> moShowUpdateNotes(BuildContext context, MoUpdateManifest m, {MoAppUpdates? updates}) {
  final c = context.mo;
  final published = m.publishedAt.millisecondsSinceEpoch > 0 ? m.publishedAt.toLocal() : null;
  final u = updates;
  final phase = u?.available?.build == m.build ? u!.phase : null;
  return showInViewDialog<void>(
    context: context,
    barrierColor: c.scrimModal,
    builder: (dialogContext) {
      Widget? primary;
      if (phase == MoAppUpdatePhase.available) {
        final inApp = u!.canDownload;
        primary = MoButton(
          key: const ValueKey('mo-update-notes-download'),
          label: MoUpdateText.download,
          kind: MoButtonKind.primary,
          icon: inApp ? null : Icons.open_in_new_rounded,
          onTap: inApp
              ? () {
                  Navigator.of(dialogContext).pop();
                  unawaited(u.download());
                }
              : m.downloadPage.isEmpty
                  ? null
                  : () {
                      _openDownload(m);
                      Navigator.of(dialogContext).pop();
                    },
        );
      } else if (phase == MoAppUpdatePhase.ready) {
        primary = MoButton(
          key: const ValueKey('mo-update-notes-restart'),
          label: MoUpdateText.restartUpdate,
          kind: MoButtonKind.primary,
          onTap: () {
            Navigator.of(dialogContext).pop();
            unawaited(moRestartAndUpdate(context, u!));
          },
        );
      }
      return MoDialogFrame(
        key: const ValueKey('mo-update-notes'),
        width: 480,
        title: MoUpdateText.notesTitle(m.version),
        body: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (published != null) ...[
            Text(MoUpdateText.published(published), style: MoText.caption.copyWith(color: c.textTertiary)),
            const SizedBox(height: MoSpace.s4),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final p in moUpdateNoteParagraphs(m.notes))
                  Padding(
                    padding: const EdgeInsets.only(bottom: MoSpace.s3),
                    child: Text(p, style: MoText.bodySm.copyWith(color: c.textPrimary)),
                  ),
              ]),
            ),
          ),
        ]),
        actions: [
          const Spacer(),
          MoButton(
              label: MoUpdateText.close,
              kind: primary == null ? MoButtonKind.secondary : MoButtonKind.ghost,
              onTap: () => Navigator.of(dialogContext).pop()),
          if (primary != null) primary,
        ],
      );
    },
  );
}
