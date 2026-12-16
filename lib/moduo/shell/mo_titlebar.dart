import 'package:flutter/material.dart';
import 'package:nipaplay/l10n/l10n.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart' show MoWindowPin;
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 自绘标题栏，高 40，整条（按钮以外）都是窗口拖动区，双击最大化或还原。
/// 从左到右：品牌标和「摩多」、后退和前进、（全局搜索，这一步不做，
/// 按规范留白）、最小化 / 最大化 / 关闭。大屏幕模式的入口在设置的「外观」页
/// （标题栏只放导航和窗口控制）。
class MoTitlebar extends StatelessWidget {
  const MoTitlebar({
    super.key,
    required this.onBack,
    required this.onForward,
    required this.isMaximized,
    required this.onMinimize,
    required this.onMaximizeRestore,
    required this.onClose,
    required this.onStartDrag,
    this.trailing,
    this.onTogglePin,
  });

  /// 窗口置顶键：和播放层的置顶键同一个状态（[MoWindowPin.pinned]），给了才有。
  final VoidCallback? onTogglePin;

  /// 窗口按钮左边的东西（下载速度，有任务时才出现）。
  final Widget? trailing;

  /// 没有可后退的页面时传 null（按钮置灰）。
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onMaximizeRestore;
  final VoidCallback onClose;
  final VoidCallback onStartDrag;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // 自己一块语义：不包的话标题栏上的几个按钮直接挂在上层的语义节点下面，右边的下载速度每秒一变，
    // 它们就整组新建、换新 id（语义树里唯一一直在动的地方）；包起来以后由这一块自己管，只有变了的那个节点更新
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: SizedBox(
        height: MoSize.layout.titlebarHeight,
        child: Stack(
          children: [
            // 拖动区垫在最下面：按钮上的点击先被按钮接住，空白处才落到这里。
            Positioned.fill(
              child: MoWindowDragArea(onStartDrag: onStartDrag, onDoubleClick: onMaximizeRestore),
            ),
            Positioned.fill(
              child: Row(
                children: [
                  // 品牌标离窗口左边 18：中线对着入口栏图标的中线（56 / 2 − 20 / 2）。
                  const SizedBox(width: 18),
                  // MODUO_PROFILE 测试配置下带上配置名（默认配置不变）。
                  IgnorePointer(child: MoTitlebarBrand(MoProfile.windowTitle(l10n.appTitle))),
                  const SizedBox(width: MoSpace.s8),
                  MoIconButton(
                    icon: Icons.arrow_back_rounded,
                    small: true,
                    tooltip: '${l10n.moduoNavBack}  Alt ←',
                    onTap: onBack,
                  ),
                  const SizedBox(width: MoSpace.s1),
                  MoIconButton(
                    icon: Icons.arrow_forward_rounded,
                    small: true,
                    tooltip: '${l10n.moduoNavForward}  Alt →',
                    onTap: onForward,
                  ),
                  const Spacer(),
                  if (trailing != null) ...[trailing!, const SizedBox(width: MoSpace.s4)],
                  ValueListenableBuilder<bool>(
                    valueListenable: MoWindowPin.pinned,
                    builder: (context, pinned, _) => MoWindowButtons(
                      isMaximized: isMaximized,
                      onMinimize: onMinimize,
                      onMaximizeRestore: onMaximizeRestore,
                      onClose: onClose,
                      minimizeLabel: l10n.moduoWindowMinimize,
                      maximizeLabel: l10n.moduoWindowMaximize,
                      restoreLabel: l10n.moduoWindowRestore,
                      closeLabel: l10n.moduoWindowClose,
                      pinned: pinned,
                      onTogglePin: onTogglePin,
                      pinLabel: l10n.moduoTitlebarPin,
                      unpinLabel: l10n.moduoTitlebarUnpin,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 标题栏的品牌标加应用名。应用名的墨迹中心对品牌标的框中心（原来行高 22 时低 1）：行高 20
/// 再往上提 1（量过：Segoe UI 粗体 14 号在行高 20 里墨迹比中心低 1）。
class MoTitlebarBrand extends StatelessWidget {
  const MoTitlebarBrand(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MoBrandMark(),
        const SizedBox(width: MoSpace.s4),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            title,
            style: MoText.body.copyWith(
              fontWeight: MoFont.bold,
              letterSpacing: 1,
              color: c.textPrimary,
              height: 20 / 14,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ),
      ],
    );
  }
}
