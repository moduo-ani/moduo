import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_gate.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:path/path.dart' as p;

/// 远程请求要扩大访问面时，在这台电脑上问一句（[MoRemoteConfirmGate]）。样式是
/// 400 宽的确认框：
/// 「拒绝」「允许」都是次级按钮、焦点在「拒绝」，`Enter` 不会允许，`Esc` 等于拒绝；
/// 2 分钟没人点按拒绝处理。

/// 没人处理时多久按拒绝处理。
const Duration moRemoteConfirmTimeout = Duration(minutes: 2);

/// 要加的文件夹是整个盘或用户文件夹时的提醒；普通文件夹返回 null。
String? moRemoteFolderWarning(String folder, {String? userHome, p.Context? context}) {
  final ctx = context ?? p.context;
  final trimmed = folder.trim();
  if (trimmed.isEmpty) return null;
  final drive = RegExp(r'^([A-Za-z]):[\\/]?$').firstMatch(trimmed);
  if (drive != null) {
    return '这是整个 ${drive.group(1)!.toUpperCase()} 盘，其中所有文件都能被看到';
  }
  if (trimmed == '/' ) return '这是整个磁盘，其中所有文件都能被看到';
  final home = userHome ??
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'];
  if (home != null && home.isNotEmpty && ctx.equals(ctx.normalize(trimmed), ctx.normalize(home))) {
    return '这是整个用户文件夹，其中所有文件都能被看到';
  }
  return null;
}

({String title, String body, String? warning}) moRemoteConfirmText(
    MoPendingRemoteAction action) {
  final from = action.from;
  switch (action.kind) {
    case MoRemoteActionKind.folder:
      return (
        title: '允许添加媒体库文件夹？',
        body: '$from 的设备请求把「${action.subject}」加入这台电脑的媒体库。'
            '允许后，能连接这台电脑的设备都可浏览和播放其中的文件。',
        warning: moRemoteFolderWarning(action.subject),
      );
    case MoRemoteActionKind.webdav:
    case MoRemoteActionKind.smb:
      final kind = action.kind == MoRemoteActionKind.webdav ? 'WebDAV' : 'SMB';
      final target = action.service == null
          ? action.subject
          : '「${action.service}」（${action.subject}）';
      return (
        title: '允许添加 $kind 连接？',
        body: '$from 的设备请求让这台电脑连接 $target。'
            '允许后，其中的视频会出现在媒体库。',
        warning: null,
      );
    case MoRemoteActionKind.mediaServer:
      final service = _serviceName(action.service);
      final account = action.account == null ? '' : '用账号「${action.account}」';
      final server = action.subject.isEmpty ? '' : '（${action.subject}）';
      return (
        title: action.account == null
            ? '允许改 $service 的设置？'
            : '允许用这个账号登录 $service？',
        body: '$from 的设备请求让这台电脑$account登录 $service$server。'
            '允许后，原有的 $service 连接会被替换。',
        warning: null,
      );
  }
}

String _serviceName(String? id) {
  switch (id) {
    case 'jellyfin':
      return 'Jellyfin';
    case 'emby':
      return 'Emby';
    case 'dandanplay':
      return '弹弹play 远程访问';
    default:
      return '媒体服务器';
  }
}

/// 确认框的内容（测试也直接用）。
class MoRemoteConfirmDialog extends StatelessWidget {
  const MoRemoteConfirmDialog({super.key, required this.action});

  final MoPendingRemoteAction action;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final text = moRemoteConfirmText(action);
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      autofocus: false,
      title: text.title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text.body, style: MoText.body.copyWith(color: c.textSecondary)),
          if (text.warning != null) ...[
            const SizedBox(height: MoSpace.s4),
            Text(
              text.warning!,
              key: const ValueKey('mo-remote-confirm-warning'),
              style: MoText.body.copyWith(color: c.statusWarning),
            ),
          ],
        ],
      ),
      actions: [
        MoButton(
          key: const ValueKey('mo-remote-confirm-reject'),
          label: '拒绝',
          autofocus: true,
          onTap: () => Navigator.of(context).pop(false),
        ),
        MoButton(
          key: const ValueKey('mo-remote-confirm-allow'),
          label: '允许',
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// 弹确认框；返回 true 是「允许」。找不到界面、2 分钟没人点时返回 false。
Future<bool> moShowRemoteConfirmDialog(MoPendingRemoteAction action) async {
  final navigator = globals.navigatorKey.currentState;
  final context = navigator?.overlay?.context ?? navigator?.context;
  if (context == null || !context.mounted) return false;
  BuildContext? dialogContext;
  var timedOut = false;
  final timer = Timer(moRemoteConfirmTimeout, () {
    final ctx = dialogContext;
    if (ctx != null && ctx.mounted) {
      timedOut = true;
      Navigator.of(ctx).pop(false);
    }
  });
  final result = await showInViewDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: context.mo.scrimModal,
    builder: (ctx) {
      dialogContext = ctx;
      return MoRemoteConfirmDialog(action: action);
    },
  );
  timer.cancel();
  if (timedOut && context.mounted) {
    BlurSnackBar.show(context, '一个远程请求超时未处理，已拒绝');
  }
  return result ?? false;
}
