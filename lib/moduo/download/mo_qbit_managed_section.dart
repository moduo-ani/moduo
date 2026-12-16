
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 下载器状态的几句话（界面里只说「下载器」）。设置页的状态行和横幅在 `mo_dl_settings_common.dart`。
abstract final class MoManagedText {
  /// 在运行但不回应、拒绝了登录、暂时拒绝连接：都写成这一句。
  static const unresponsive = '下载器没有回应';
  static const authFailed = unresponsive;
  static const banned = unresponsive;
  static const timeout = '启动失败：启动后没有响应';
  static const failed = '启动失败：程序没能运行起来';
  static const componentMissing = '下载器的文件不全，重新安装摩多可以恢复';
  static const blockedInTest = '测试配置下不自动启动';

  static String startResult(MoQbitStartResult r) => switch (r) {
        MoQbitStartResult.ready => '',
        MoQbitStartResult.componentMissing => componentMissing,
        MoQbitStartResult.timeout => timeout,
        MoQbitStartResult.failed => failed,
        MoQbitStartResult.blockedInTest => blockedInTest,
      };
}

/// 状态行第二行的颜色：绿点、灰点、黄点、红字。
enum MoDotTone { success, neutral, warning, danger, accent }

/// 圆点加一句状态。[MoDotTone.danger] 只写红字，不画点。
class MoDotState extends StatelessWidget {
  const MoDotState({super.key, required this.tone, required this.label, this.dot = true});
  final MoDotTone tone;
  final String label;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final color = switch (tone) {
      MoDotTone.success => c.statusSuccess,
      MoDotTone.neutral => c.textTertiary,
      MoDotTone.warning => c.statusWarning,
      MoDotTone.danger => c.statusDanger,
      // 青点（按时间限速「现在在时间段里」）。
      MoDotTone.accent => c.accentDefault,
    };
    final showDot = dot && tone != MoDotTone.danger;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (showDot) ...[
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: MoSpace.s3),
      ],
      Flexible(
        child: Text(label,
            style: MoText.bodySm.copyWith(
                color: tone == MoDotTone.danger
                    ? c.statusDanger
                    : (showDot ? c.textSecondary : c.textTertiary))),
      ),
    ]);
  }
}

/// 一行：标题，紧跟一行圆点状态，右边按钮（和 `MoSetRow` 同样的边距）。
class MoStateRow extends StatelessWidget {
  const MoStateRow({super.key, required this.title, required this.state, this.trailing, this.below});
  final String title;
  final Widget state;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6, vertical: MoSpace.s4),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: MoText.body.copyWith(color: c.textPrimary)),
                const SizedBox(height: MoSpace.s1),
                state,
              ]),
            ),
            // 行尾最后一个是幽灵键时往右挪它看不见的内边距（和 MoSetRow 一样）。
            if (trailing != null) ...[const SizedBox(width: MoSpace.s6), moFlushEnd(trailing!)],
          ]),
          if (below != null) ...[const SizedBox(height: MoSpace.s4), below!],
        ]),
      ),
    );
  }
}

/// 卡片下面的一段灰字。
class MoCardNote extends StatelessWidget {
  const MoCardNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(MoSpace.s2, MoSpace.s4, MoSpace.s2, 0),
        child: Text(text, style: MoText.caption.copyWith(color: context.mo.textTertiary)),
      );
}

/// 摩多专用那一份 qBittorrent 的卡片（状态、程序位置）和「启动和退出」。
