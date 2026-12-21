import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 页签栏（番剧页、设置 › 弹幕）：高 40、字 14、两个之间空 24，选中的下面 2 宽青条，整条下面一道细线。
/// Tab 只在当前页签停一次，左右方向键换页签。不吸顶。
class MoPageTabs<T> extends StatelessWidget {
  const MoPageTabs({super.key, required this.tabs, required this.current, required this.onChanged, required this.keyOf});

  final List<(T, String)> tabs;
  final T current;
  final ValueChanged<T> onChanged;

  /// 每个页签的 key（测试按它找）。
  final String Function(T tab) keyOf;

  void _step(int d) {
    final i = tabs.indexWhere((t) => t.$1 == current);
    final n = (i + d).clamp(0, tabs.length - 1);
    if (n != i) onChanged(tabs[n].$1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
      },
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
        child: Row(children: [
          for (final (i, (t, label)) in tabs.indexed) ...[
            if (i > 0) const SizedBox(width: MoSpace.s8),
            MoPressable(
              key: ValueKey(keyOf(t)),
              onTap: () => onChanged(t),
              selected: t == current,
              focusable: t == current,
              semanticLabel: label,
              focusRadius: MoRadius.sm,
              builder: (context, state) => SizedBox(
                height: 40,
                child: Stack(clipBehavior: Clip.none, children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(label,
                        style: MoText.body.copyWith(color: t == current || state.hovered ? c.textPrimary : c.textSecondary)),
                  ),
                  if (t == current)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: -1,
                      height: 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.accentDefault,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(MoRadius.xs)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
