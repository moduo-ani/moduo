import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 入口栏的尺寸：宽 56，一项 40 见方、圆角 8，正中一个 24 的图标，项与项空 4，
/// 上下内边距各 8。「下载」上不再画任务数（数量写在悬停提示里）。
abstract final class MoRailStyle {
  static const double width = 56;
  static const double item = 40;
  static const double gap = 4;
  static const double padV = 8;
  static const double iconSize = 24;
}

/// 入口栏的一项：只画图标，不写字；名字只做悬停提示和读屏名称。
@immutable
class MoRailItem {
  const MoRailItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
    this.tooltip,
  });

  final String id;

  /// 读屏名称（不画出来）。
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;

  /// 悬停提示（名字、任务数、快捷键由调用方拼好）。
  final String? tooltip;
}

/// 「下载」的悬停提示：有任务在下载时写数量。
String moRailDownloadsTooltip(String label, int active, String shortcut) =>
    active > 0 ? '$label · $active 个任务正在下载  $shortcut' : '$label  $shortcut';

/// 入口栏：宽 56，固定，不能收起。上面是各入口；最下面依次是个人中心、设置（退出播放后的小窗
/// 是窗口里的圆形悬浮件，见 `mo_mini_player.dart`，不放在入口栏里）。各项只有图标。当前项只用 `state.selected` 底、实心图标和 `text.primary`，
/// 不加别的标记。
/// 焦点在入口栏时 `↑` `↓` 换入口、`Enter` 进去。
class MoRail extends StatelessWidget {
  const MoRail({
    super.key,
    required this.items,
    required this.settings,
    required this.semanticLabel,
    this.account,
  });

  final List<MoRailItem> items;
  final MoRailItem settings;

  /// 个人中心；没有这一页时 null。
  final MoRailItem? account;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
          SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
        },
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Padding(
            // 左右不留内边距：一项 40 在 56 里居中（左右各 8）。
            padding: const EdgeInsets.symmetric(vertical: MoRailStyle.padV),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (i > 0) const SizedBox(height: MoRailStyle.gap),
                          _MoRailButton(item: items[i], order: i.toDouble()),
                        ],
                      ],
                    ),
                  ),
                ),
                if (account != null) ...[
                  _MoRailButton(item: account!, order: items.length + 1.0),
                  const SizedBox(height: MoRailStyle.gap),
                ],
                _MoRailButton(item: settings, order: items.length + 2.0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MoRailButton extends StatelessWidget {
  const _MoRailButton({required this.item, required this.order});

  final MoRailItem item;
  final double order;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: MoPressable(
        key: ValueKey('mo-rail-${item.id}'),
        onTap: item.onTap,
        selected: item.selected,
        semanticLabel: item.label,
        tooltip: item.tooltip,
        tooltipBeside: true,
        focusRadius: MoRadius.lg,
        focusInset: true,
        builder: (context, state) {
          final bg = item.selected
              ? c.stateSelected
              : state.pressed
                  ? c.statePressed
                  : state.hovered
                      ? c.stateHover
                      : Colors.transparent;
          final fg = item.selected ? c.textPrimary : (state.hovered ? c.textPrimary : c.textSecondary);
          return AnimatedContainer(
            duration: MoMotion.instant,
            curve: MoMotion.standard,
            width: MoRailStyle.item,
            height: MoRailStyle.item,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(MoRadius.lg)),
            child: Icon(item.selected ? item.activeIcon : item.icon, size: MoRailStyle.iconSize, color: fg),
          );
        },
      ),
    );
  }
}
