import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 播放层的基础件（`.p-*`）。
///
/// 播放层永远是深色：这里的每一个面、
/// 文字、按钮都只用 [MoPlayerColors]，不读应用主题。

/// 播放层按钮的三种尺寸：普通 40、小号 32（标题条、面板头）、播放键 48。
enum MoPButtonSize { normal, small, play }

/// 播放层的按钮（`.p-btn`）：40 × 40、图标 24、圆角 6、纯白图标；悬停
/// `player.hover`，按下 `player.pressed`，对应的菜单或面板开着时 `player.selected`。
/// 禁用时变灰、不隐藏、位置不动。
class MoPButton extends StatelessWidget {
  const MoPButton({
    super.key,
    this.icon,
    this.label,
    required this.tooltip,
    required this.onTap,
    this.size = MoPButtonSize.normal,
    this.expanded = false,
    this.labelColor,
    this.iconSize,
    this.foreground,
  }) : assert(icon != null || label != null);

  final IconData? icon;

  /// 文字按钮（倍速「1.0×」）。
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final MoPButtonSize size;

  /// 对应的菜单或面板开着。
  final bool expanded;

  /// 文字按钮的字色（倍速不是 1.0 时是青色）。
  final Color? labelColor;
  final double? iconSize;

  /// 图标颜色（标题条的窗口按钮是 72% 白）。
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final double box;
    final double glyph;
    switch (size) {
      case MoPButtonSize.normal:
        box = MoSize.player.buttonSize;
        glyph = MoSize.player.iconSize;
      case MoPButtonSize.small:
        box = 32;
        glyph = MoSize.icon.md;
      case MoPButtonSize.play:
        box = MoSize.player.playButtonSize;
        glyph = 36;
    }
    return MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: expanded,
      focusRadius: MoRadius.md,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        final background = !enabled
            ? Colors.transparent
            : state.pressed
                ? MoPlayerColors.pressed
                : state.hovered
                    ? MoPlayerColors.hover
                    : expanded
                        ? MoPlayerColors.selected
                        : Colors.transparent;
        final color = enabled
            ? (foreground ?? MoPlayerColors.text)
            : MoPlayerColors.textDisabled;
        final Widget content = label != null
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                child: Text(
                  label!,
                  maxLines: 1,
                  style: MoText.num(MoText.bodySm).copyWith(
                    color: enabled
                        ? (labelColor ?? MoPlayerColors.text)
                        : MoPlayerColors.textDisabled,
                  ),
                ),
              )
            : Icon(icon, size: iconSize ?? glyph, color: color);
        return AnimatedContainer(
          duration: MoMotion.instant,
          curve: MoMotion.standard,
          constraints: BoxConstraints(minWidth: box),
          height: box,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(MoRadius.md),
          ),
          child: content,
        );
      },
    );
  }
}

/// 播放层的开关（`.p-switch`）：36 × 20，开着是青色底、深色圆钮。
class MoPSwitch extends StatelessWidget {
  const MoPSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return MoPressable(
      onTap: enabled ? () => onChanged!(!value) : null,
      semanticLabel: semanticLabel,
      selected: value,
      focusRadius: MoRadius.full,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        return Opacity(
          opacity: enabled ? 1 : MoOpacity.disabled,
          child: AnimatedContainer(
            duration: MoMotion.fast,
            curve: MoMotion.standard,
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(3),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: value ? MoPlayerColors.accent : MoPlayerColors.track,
              borderRadius: BorderRadius.circular(MoRadius.full),
            ),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value ? MoPlayerColors.onAccent : MoPlayerColors.text,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 播放层的滑杆（`.player .slider`）：轨道 4 高、`player.track`，填充默认白色
/// （音量）或青色（面板里的调节项），滑钮 12 的白圆。
class MoPSlider extends StatefulWidget {
  const MoPSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.fillColor = MoPlayerColors.text,
    this.semanticLabel,
    this.keyboardStep = 0.05,
  });

  /// 0 到 1。
  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color fillColor;
  final String? semanticLabel;
  final double keyboardStep;

  @override
  State<MoPSlider> createState() => _MoPSliderState();
}

class _MoPSliderState extends State<MoPSlider> {
  bool _focused = false;
  double? _dragValue;

  double _valueAt(Offset local, double width) {
    if (width <= 0) return widget.value;
    return (local.dx / width).clamp(0.0, 1.0);
  }

  void _emit(double v, {bool end = false}) {
    widget.onChanged?.call(v);
    if (end) widget.onChangeEnd?.call(v);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    double? next;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      next = widget.value - widget.keyboardStep;
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      next = widget.value + widget.keyboardStep;
    }
    if (next == null) return KeyEventResult.ignored;
    _emit(next.clamp(0.0, 1.0), end: true);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final value = (_dragValue ?? widget.value).clamp(0.0, 1.0);
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: '${(value * 100).round()}%',
      child: Focus(
        canRequestFocus: enabled,
        onKeyEvent: _onKey,
        onFocusChange: (f) {
          final keyboard = FocusManager.instance.highlightMode ==
              FocusHighlightMode.traditional;
          setState(() => _focused = f && keyboard);
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return MouseRegion(
              cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: enabled
                    ? (d) => _emit(_valueAt(d.localPosition, width), end: true)
                    : null,
                onHorizontalDragStart: enabled
                    ? (d) {
                        final v = _valueAt(d.localPosition, width);
                        setState(() => _dragValue = v);
                        _emit(v);
                      }
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (d) {
                        final v = _valueAt(d.localPosition, width);
                        setState(() => _dragValue = v);
                        _emit(v);
                      }
                    : null,
                onHorizontalDragEnd: enabled
                    ? (_) {
                        final v = _dragValue ?? widget.value;
                        setState(() => _dragValue = null);
                        widget.onChangeEnd?.call(v);
                      }
                    : null,
                child: SizedBox(
                  height: 20,
                  width: double.infinity,
                  child: MoFocusRing(
                    visible: _focused,
                    radius: MoRadius.full,
                    color: MoPlayerColors.accent,
                    child: CustomPaint(
                      painter: _MoPSliderPainter(
                        value: value,
                        fill: enabled
                            ? widget.fillColor
                            : MoPlayerColors.textDisabled,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MoPSliderPainter extends CustomPainter {
  const _MoPSliderPainter({required this.value, required this.fill});

  final double value;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    const trackHeight = 4.0;
    const knob = 12.0;
    final cy = size.height / 2;
    const r = Radius.circular(trackHeight / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(
          0, cy - trackHeight / 2, size.width, cy + trackHeight / 2, r),
      Paint()..color = MoPlayerColors.track,
    );
    final x = size.width * value;
    if (x > 0) {
      canvas.drawRRect(
        RRect.fromLTRBR(0, cy - trackHeight / 2, x, cy + trackHeight / 2, r),
        Paint()..color = fill,
      );
    }
    canvas.drawCircle(
        Offset(x, cy), knob / 2, Paint()..color = MoPlayerColors.thumb);
  }

  @override
  bool shouldRepaint(covariant _MoPSliderPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.fill != fill;
}

/// 播放层的浮面（`.p-panel`）：94% 不透明的深色实底、1px 描边、圆角 12、
/// 浮层阴影。不加模糊。
class MoPPanel extends StatelessWidget {
  const MoPPanel({
    super.key,
    required this.child,
    this.width,
    this.padding = EdgeInsets.zero,
    this.radius = MoRadius.xl,
    this.color = MoPlayerColors.panel,
  });

  final Widget child;
  final double? width;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // 浮在 mpv 画面上的播放面板里（[MoPPanelFill]）：铺满、不透明、没有阴影（阴影得画在画面上，摩多画不了）
    final fill = context.dependOnInheritedWidgetOfExactType<MoPPanelFill>() != null;
    return Container(
      width: width,
      constraints: fill ? const BoxConstraints.expand() : null,
      padding: padding,
      clipBehavior: Clip.antiAlias,
      // 铺满时只画底色、直角：mpv 窗口上的洞比卡片每边小 1px，那一圈边由 uosc 沿洞边画（带抗锯齿，盖住洞边的台阶）
      decoration: fill
          ? BoxDecoration(color: Color.alphaBlend(color, MoPlayerColors.canvas).withAlpha(0xFF))
          : BoxDecoration(
              color: color,
              border: Border.all(color: MoPlayerColors.panelBorder),
              borderRadius: BorderRadius.circular(radius),
              boxShadow: MoShadows.dark.overlay,
            ),
      child: DefaultTextStyle.merge(
        style: MoText.bodySm.copyWith(color: MoPlayerColors.text),
        child: child,
      ),
    );
  }
}

/// 播放面板浮在 mpv 画面上时：里面的 [MoPPanel] 铺满这一块、只画不透明的底色（#111415），
/// 不画边、不画阴影。mpv 窗口上挖的圆角洞比这一块每边小 1px，那一圈边由 uosc 画（ModuoPanelEdge.lua）。
class MoPPanelFill extends InheritedWidget {
  const MoPPanelFill({super.key, required super.child});

  @override
  bool updateShouldNotify(MoPPanelFill oldWidget) => false;
}

/// 菜单的标题行（`.p-menu-head`）：13 粗，右边可以放一句提示和一个开关。
class MoPMenuHead extends StatelessWidget {
  const MoPMenuHead({
    super.key,
    required this.title,
    this.aux,
    this.trailing,
  });

  final String title;
  final String? aux;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          MoSpace.s4, MoSpace.s3, MoSpace.s4, MoSpace.s4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoText.bodySm.copyWith(
                color: MoPlayerColors.text,
                fontWeight: MoFont.bold,
              ),
            ),
          ),
          if (aux != null) ...[
            const SizedBox(width: MoSpace.s3),
            Text(
              aux!,
              style:
                  MoText.caption.copyWith(color: MoPlayerColors.textTertiary),
            ),
          ],
          if (trailing != null) ...[
            const SizedBox(width: MoSpace.s3),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 菜单和面板里的一行（`.p-item`）：至少 36 高、圆角 6，13 号字；可选的前置
/// 图标（20，`player.textSecondary`）、第二行小字、右侧的值或控件。
/// [checked] 不为空时是单选项：选中的青色字加对勾。
class MoPItem extends StatelessWidget {
  const MoPItem({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.value,
    this.checked,
    this.onTap,
    this.chevron = false,
    this.titleLocale,
    this.danger = false,
    this.tooltip,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  /// 右侧的灰色值（「跟随字幕文件」「5 秒」）。
  final String? value;

  /// 不为空时前面留对勾的位置。
  final bool? checked;
  final VoidCallback? onTap;
  final bool chevron;
  final Locale? titleLocale;
  final bool danger;

  /// 悬停时的完整说明（外挂字幕的完整文件名）。
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final isChecked = checked ?? false;
    final titleColor =
        isChecked ? MoPlayerColors.accentText : MoPlayerColors.text;
    Widget row(MoInteraction state) {
      return AnimatedContainer(
        duration: MoMotion.instant,
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(
            horizontal: MoSpace.s4, vertical: MoSpace.s3),
        decoration: BoxDecoration(
          color: state.pressed
              ? MoPlayerColors.pressed
              : state.hovered
                  ? MoPlayerColors.hover
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(
          children: [
            if (checked != null) ...[
              SizedBox(
                width: MoSize.icon.md,
                child: isChecked
                    ? Icon(Icons.check_rounded,
                        size: MoSize.icon.md, color: MoPlayerColors.accentText)
                    : null,
              ),
              const SizedBox(width: MoSpace.s4),
            ] else if (icon != null) ...[
              Icon(icon,
                  size: MoSize.icon.md, color: MoPlayerColors.textSecondary),
              const SizedBox(width: MoSpace.s4),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    locale: titleLocale,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.bodySm.copyWith(color: titleColor),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.caption
                          .copyWith(color: MoPlayerColors.textTertiary),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: MoSpace.s4),
              Text(
                value!,
                style: MoText.num(MoText.bodySm)
                    .copyWith(color: MoPlayerColors.textSecondary),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: MoSpace.s4),
              trailing!,
            ],
            if (chevron) ...[
              const SizedBox(width: MoSpace.s2),
              Icon(Icons.chevron_right_rounded,
                  size: MoSize.icon.md, color: MoPlayerColors.textSecondary),
            ],
          ],
        ),
      );
    }

    if (onTap == null) return row(const MoInteraction());
    return MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: title,
      selected: isChecked,
      focusRadius: MoRadius.md,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) => row(state),
    );
  }
}

/// 分隔线（`.p-sep`）。
class MoPSep extends StatelessWidget {
  const MoPSep({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(
          horizontal: MoSpace.s4, vertical: MoSpace.s3),
      color: MoPlayerColors.panelDivider,
    );
  }
}

/// 分组标题（`.p-label`）：11 号、`player.textTertiary`、字距 1。
class MoPLabel extends StatelessWidget {
  const MoPLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          MoSpace.s4, MoSpace.s4, MoSpace.s4, MoSpace.s2),
      child: Text(
        text,
        style: MoText.micro.copyWith(
          color: MoPlayerColors.textTertiary,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

/// 加减步进（`.p-stepper`）：两个小按钮夹着一个值。
class MoPStepper extends StatelessWidget {
  const MoPStepper({
    super.key,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    required this.minusTooltip,
    required this.plusTooltip,
    this.onReset,
  });

  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final String minusTooltip;
  final String plusTooltip;

  /// 点中间的值：归零（弹幕延迟）。null 时中间的值点不动。
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MoPButton(
          icon: Icons.remove_rounded,
          tooltip: minusTooltip,
          onTap: onMinus,
          size: MoPButtonSize.small,
        ),
        const SizedBox(width: MoSpace.s2),
        _resettable(ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 52),
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: MoText.num(MoText.bodySm)
                .copyWith(color: MoPlayerColors.textSecondary),
          ),
        )),
        const SizedBox(width: MoSpace.s2),
        MoPButton(
          icon: Icons.add_rounded,
          tooltip: plusTooltip,
          onTap: onPlus,
          size: MoPButtonSize.small,
        ),
      ],
    );
  }
}

extension on MoPStepper {
  Widget _resettable(Widget child) {
    final reset = onReset;
    if (reset == null) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const ValueKey('mo-stepper-reset'),
        behavior: HitTestBehavior.opaque,
        onTap: reset,
        child: child,
      ),
    );
  }
}

/// 一排互斥的格子（`.p-speed-grid`）：倍速的 4 × 2、画面比例的五选一。
/// 当前项白底黑字。
class MoPChoiceGrid<T> extends StatelessWidget {
  const MoPChoiceGrid({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.labelOf,
    this.columns = 4,
    this.topPadding = 0,
  });

  final List<T> options;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final String Function(T) labelOf;
  final int columns;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    const gap = MoSpace.s3;
    return Padding(
      padding:
          EdgeInsets.fromLTRB(MoSpace.s4, topPadding, MoSpace.s4, MoSpace.s4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cell = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final option in options)
                SizedBox(
                  width: cell.floorToDouble(),
                  child: _MoPChoice(
                    label: labelOf(option),
                    checked: option == selected,
                    onTap:
                        onSelected == null ? null : () => onSelected!(option),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MoPChoice extends StatelessWidget {
  const _MoPChoice({
    required this.label,
    required this.checked,
    required this.onTap,
  });

  final String label;
  final bool checked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return MoPressable(
      onTap: onTap,
      semanticLabel: label,
      selected: checked,
      focusRadius: MoRadius.md,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        return AnimatedContainer(
          duration: MoMotion.instant,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: checked
                ? MoPlayerColors.text
                : state.hovered || state.pressed
                    ? MoPlayerColors.pressed
                    : MoPlayerColors.hover,
            borderRadius: BorderRadius.circular(MoRadius.md),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MoText.num(MoText.bodySm).copyWith(
              color: checked ? const Color(0xFF111111) : MoPlayerColors.text,
              fontWeight: checked ? MoFont.bold : MoFont.regular,
            ),
          ),
        );
      },
    );
  }
}

/// 名字、滑杆、值一行（`.p-slider-row`）：名字 64 宽，值 48 宽右对齐，
/// 填充是青色。
class MoPSliderRow extends StatelessWidget {
  const MoPSliderRow({
    super.key,
    required this.name,
    required this.value,
    required this.display,
    required this.onChanged,
    this.onChangeEnd,
  });

  final String name;

  /// 0 到 1。
  final double value;
  final String display;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: MoSpace.s4, vertical: MoSpace.s3),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  MoText.bodySm.copyWith(color: MoPlayerColors.textSecondary),
            ),
          ),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: MoPSlider(
              value: value,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
              fillColor: MoPlayerColors.accent,
              semanticLabel: name,
            ),
          ),
          const SizedBox(width: MoSpace.s5),
          SizedBox(
            width: 48,
            child: Text(
              display,
              textAlign: TextAlign.right,
              maxLines: 1,
              style:
                  MoText.num(MoText.bodySm).copyWith(color: MoPlayerColors.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// 侧面板的页签（`.p-side-tabs`）：高 36、间距 20，选中的白字加 2px 青色横条，
/// 禁用的置灰。
class MoPTabs extends StatelessWidget {
  const MoPTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.disabled = const <int>{},
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final Set<int> disabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MoPlayerColors.panelDivider)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: MoSpace.s7),
            _MoPTab(
              label: labels[i],
              selected: i == selected,
              onTap: disabled.contains(i) ? null : () => onSelected(i),
            ),
          ],
        ],
      ),
    );
  }
}

class _MoPTab extends StatelessWidget {
  const _MoPTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return MoPressable(
      onTap: onTap,
      semanticLabel: label,
      selected: selected,
      focusRadius: MoRadius.sm,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        final color = !enabled
            ? MoPlayerColors.textDisabled
            : selected || state.hovered
                ? MoPlayerColors.text
                : MoPlayerColors.textSecondary;
        return SizedBox(
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Text(label, style: MoText.bodySm.copyWith(color: color)),
              if (selected)
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SizedBox(
                    height: 2,
                    child: ColoredBox(color: MoPlayerColors.accent),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 按键提示（`.kbd`，播放层配色）。
class MoPKeyHint extends StatelessWidget {
  const MoPKeyHint(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.3)),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: Text(
        label,
        style: MoText.micro.copyWith(
          color: MoPlayerColors.textSecondary,
          height: 1,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// 播放层的主题：播放层里没有改造的 Material 件（对话框、tooltip）也按深色画；
/// tooltip 用播放层的深色面。
ThemeData moPlayerLayerTheme() {
  final dark = MoTheme.build(Brightness.dark);
  return dark.copyWith(
    tooltipTheme: dark.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: MoPlayerColors.panel,
        border: Border.all(color: MoPlayerColors.panelBorder),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      textStyle: MoText.caption.copyWith(color: MoPlayerColors.text),
    ),
  );
}

/// 播放层里自己画外观的可点区域：[builder] 拿到「悬停或按下」。
class MoPressableSurface extends StatelessWidget {
  const MoPressableSurface({
    super.key,
    required this.onTap,
    required this.builder,
    this.semanticLabel,
    this.radius = MoRadius.lg,
  });

  final VoidCallback? onTap;
  final Widget Function(bool hovered) builder;
  final String? semanticLabel;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return MoPressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      focusRadius: radius,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) => builder(state.hovered || state.pressed),
    );
  }
}
