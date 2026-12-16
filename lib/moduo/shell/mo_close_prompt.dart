import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

/// 第一次关窗口时问一次（12.18「运行方式和托盘」）。
abstract final class MoClosePromptText {
  static const title = '关闭窗口后继续在后台运行？';
  static const body = '摩多会缩到系统托盘，下载和做种不中断。以后可以在设置里更改。';
  static const keep = '继续运行';
  static const quit = '退出摩多';
}

/// 问「关闭窗口后继续在后台运行？」：继续运行 true，退出摩多 false，关掉对话框（Esc、点外面）null。
Future<bool?> moAskKeepRunning(BuildContext context) => showInViewDialog<bool>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (context) => MoDialogFrame(
        width: MoSize.layout.dialogWidthSm,
        title: MoClosePromptText.title,
        onSubmit: () => Navigator.of(context).pop(true),
        body: Text(MoClosePromptText.body, style: MoText.body.copyWith(color: context.mo.textSecondary)),
        actions: [
          MoButton(
            key: const ValueKey('mo-close-prompt-quit'),
            label: MoClosePromptText.quit,
            kind: MoButtonKind.ghost,
            onTap: () => Navigator.of(context).pop(false),
          ),
          MoButton(
            key: const ValueKey('mo-close-prompt-keep'),
            label: MoClosePromptText.keep,
            kind: MoButtonKind.primary,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
