import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';

// 标签只有一个组件 `MoTag`（描边的是它的 outline 参数），在 mo_controls.dart；这里转出，用设置控件的地方不用改。
export 'package:nipaplay/moduo/widgets/mo_controls.dart' show MoTag, MoKeyLabel;

/// 设置页用的控件。只用 `MoColors` 和 token。

// ======================================================================
// 页面结构
// ======================================================================

/// `.set-body`：一页设置的内容，最宽 760（加左右内边距），标题 22 粗，下面一句
/// 灰色说明，再往下是卡片和分组。
class MoSetBody extends StatelessWidget {
  const MoSetBody({
    super.key,
    required this.title,
    this.lead,
    required this.children,
    this.action,
  });

  final String title;
  final String? lead;
  final List<Widget> children;

  /// 标题右边的键（设置 → 连接的「连接诊断」）。
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const layout = MoSize.layout;
    return SingleChildScrollView(
      primary: false,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: layout.readingMaxWidth + moContentPaddingX(context) * 2,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(moContentPaddingX(context),
                layout.contentPaddingTop, moContentPaddingX(context), MoSpace.s11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      title,
                      style: MoText.titleLg.copyWith(
                        color: c.textPrimary,
                        fontWeight: MoFont.bold,
                      ),
                    ),
                  ),
                  if (action != null) moFlushEnd(action!),
                ]),
                if (lead != null && lead!.isNotEmpty) ...[
                  const SizedBox(height: MoSpace.s2),
                  Text(lead!, style: MoText.bodySm.copyWith(color: c.textSecondary)),
                  const SizedBox(height: MoSpace.s7),
                ] else
                  // 没有页面说明时，标题到第一组 16。
                  const SizedBox(height: MoSpace.s6),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.set-group`：卡片上方的分组名（13，`text.secondary`），上 24 下 8。
class MoSetGroup extends StatelessWidget {
  const MoSetGroup(this.title, {super.key, this.first = false, this.trailing, this.description});

  final String title;

  /// 页里的第一个分组（紧跟说明文字）不留上边距。
  final bool first;

  /// 标题那一行行尾的东西（弹幕「显示」组的「恢复默认」幽灵键）。
  final Widget? trailing;

  /// 标题下面一句说明（弹幕「屏蔽词」组）。
  final String? description;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      this.title,
      style: MoText.bodySm.copyWith(color: context.mo.textSecondary),
    );
    final desc = description;
    if (trailing == null && desc == null) {
      return Padding(
        padding: EdgeInsets.only(top: first ? 0 : MoSpace.s8, bottom: MoSpace.s4),
        child: title,
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : MoSpace.s8, bottom: MoSpace.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: title),
            // 幽灵键往右挪看不见的内边距，字的右边缘对齐卡片右边缘。
            if (trailing != null) Transform.translate(offset: Offset(moGhostEndInset(trailing!), 0), child: trailing!),
          ]),
          if (desc != null)
            Padding(
              padding: const EdgeInsets.only(top: MoSpace.s2),
              child: Text(desc, style: MoText.caption.copyWith(color: context.mo.textTertiary)),
            ),
        ],
      ),
    );
  }
}

/// `.set-card`：`surface.raised` 底、`border.subtle` 边、圆角 8；行之间一条分隔线。
class MoSetCard extends StatelessWidget {
  const MoSetCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
      rows.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoRadius.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
  }
}

/// `.set-row`：最小高 56；左边名字（14）和一句说明（12，`text.tertiary`），右边控件。
/// [below] 放在这一行下面（比如冲突提示、展开的输入框）。[stack] 时控件放在名字下面。
class MoSetRow extends StatelessWidget {
  const MoSetRow({
    super.key,
    required this.title,
    this.description,
    this.trailing,
    this.below,
    this.stack = false,
    this.enabled = true,
    this.descriptionColor,
  });

  final String title;
  final String? description;
  final Widget? trailing;
  final Widget? below;
  final bool stack;

  /// 置灰：整行 40% 不透明、点不了。
  final bool enabled;
  final Color? descriptionColor;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: MoText.body.copyWith(color: c.textPrimary)),
        if (description != null && description!.isNotEmpty)
          Text(
            description!,
            style: MoText.caption.copyWith(color: descriptionColor ?? c.textTertiary),
          ),
      ],
    );
    Widget content;
    if (stack) {
      content = Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: MoSpace.s6, vertical: MoSpace.s6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            text,
            if (trailing != null) ...[const SizedBox(height: MoSpace.s5), trailing!],
            if (below != null) ...[const SizedBox(height: MoSpace.s4), below!],
          ],
        ),
      );
    } else {
      content = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: MoSpace.s6, vertical: MoSpace.s4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: text),
                  if (trailing != null) ...[
                    const SizedBox(width: MoSpace.s6),
                    moFlushEnd(trailing!),
                  ],
                ],
              ),
              if (below != null) ...[const SizedBox(height: MoSpace.s4), below!],
            ],
          ),
        ),
      );
    }
    if (enabled) return content;
    return IgnorePointer(
      child: Opacity(opacity: MoOpacity.disabled, child: content),
    );
  }
}

/// 行尾最后一个是幽灵键时，往右挪它看不见的内边距（小号 9、中号 13），让看得见的右边缘（字）落在
/// 基准线上，和开关、下拉、有框的键对齐。别的控件原样返回。
double moGhostEndInset(Widget w) {
  if (w is MoButton && w.kind == MoButtonKind.ghost) return w.invisibleInset;
  // 行尾的图标键（路径对应那一行最后的「×」）：没选中时没有底色，看得见的是图标的墨迹。
  if (w is MoIconButton && !w.selected) {
    final box = w.small ? MoSize.control.iconButtonSm : MoSize.control.iconButtonMd;
    final glyph = w.small ? MoSize.icon.sm : MoSize.icon.md;
    return (box - glyph) / 2 + moIconInkInset(w.icon) * glyph / 16;
  }
  if (w is MoSetControls && w.children.isNotEmpty) return moGhostEndInset(w.children.last);
  return 0;
}

Widget moFlushEnd(Widget trailing) {
  final dx = moGhostEndInset(trailing);
  if (dx == 0) return trailing;
  return Transform.translate(offset: Offset(dx, 0), child: trailing);
}

/// 没有框、四周带着看不见的内边距的键：幽灵键，和没选中的图标键（「×」）。
bool _isGhost(Widget w) => (w is MoButton && w.kind == MoButtonKind.ghost) || (w is MoIconButton && !w.selected);

/// 一行里并排的几个控件（`.ctl`）。间距 8；相邻两个幽灵键（或幽灵键和图标键）之间不另加，它们各自看不见的
/// 内边距就是间距，字到字 18。
class MoSetControls extends StatelessWidget {
  const MoSetControls({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && !(_isGhost(children[i - 1]) && _isGhost(children[i]))) {
        out.add(const SizedBox(width: MoSpace.s4));
      }
      out.add(children[i]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: out);
  }
}

// ======================================================================
// 控件
// ======================================================================

/// `.switch`：36 × 20，开是青色。即时生效。
class MoSwitch extends StatelessWidget {
  const MoSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final enabled = onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : MoOpacity.disabled,
      child: Semantics(
        toggled: value,
        child: MoPressable(
          onTap: enabled ? () => onChanged!(!value) : null,
          semanticLabel: semanticLabel,
          focusRadius: MoRadius.full,
          builder: (context, state) => AnimatedContainer(
            duration: MoMotion.fast,
            curve: MoMotion.standard,
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(3),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: value ? c.accentDefault : c.borderStrong,
              borderRadius: BorderRadius.circular(MoRadius.full),
            ),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: value ? c.textOnAccent : c.surfaceCanvas,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 下拉里的一项：值、名字，可以带一句说明（底座那些大段的技术说明收进这里）。
class MoSelectOption<T> {
  const MoSelectOption(this.value, this.label, {this.description, this.groupTitle});

  final T value;
  final String label;
  final String? description;

  /// 这一项上面先写一个小标题（分类浏览「制作公司」的「常见」）；null 不写。
  final String? groupTitle;
}

/// `.select`：`surface.raised` 底的下拉按钮，右边向下箭头；点开是菜单，当前项
/// 前面一个青色对勾。
class MoSelect<T> extends StatefulWidget {
  const MoSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.semanticLabel,
    this.prefix,
    this.controller,
    this.menuMinWidth,
  });

  /// 外面要关它时传（媒体库收起中栏时把开着的菜单一起关掉）。
  final MenuController? controller;

  /// 菜单至少这么宽（媒体库的分组下拉：和下拉一样宽，在正下方左对齐）。
  final double? menuMinWidth;

  final T value;
  final List<MoSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String? semanticLabel;

  /// 写在下拉框里、值前面的灰字（「排序 按排名」，和「标签 不限」一个样子）。
  final String? prefix;

  @override
  State<MoSelect<T>> createState() => _MoSelectState<T>();
}

class _MoSelectState<T> extends State<MoSelect<T>> {
  // 点开时焦点进菜单，Esc 关掉、焦点回到下拉。
  final MoMenuFocus _focus = MoMenuFocus();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final options = widget.options;
    final value = widget.value;
    final onChanged = widget.onChanged;
    final menuMinWidth = widget.menuMinWidth;
    final prefix = widget.prefix;
    MoSelectOption<T>? current;
    for (final o in options) {
      if (o.value == value) current = o;
    }
    final enabled = onChanged != null;
    return MenuAnchor(
      controller: widget.controller,
      onClose: _focus.onClose,
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        minimumSize: menuMinWidth == null ? null : WidgetStatePropertyAll(Size(menuMinWidth, 0)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MoRadius.lg),
          side: BorderSide(color: c.borderDefault),
        )),
      ),
      alignmentOffset: const Offset(0, MoSpace.s2),
      menuChildren: [
        _focus.wrap([
          for (final o in options) ...[
            if (o.groupTitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(MoSpace.s4, MoSpace.s3, MoSpace.s4, MoSpace.s1),
                child: Text(o.groupTitle!, style: MoText.caption.copyWith(color: c.textTertiary)),
              ),
            _MoMenuItem(
              label: o.label,
              description: o.description,
              selected: o.value == value,
              onTap: () => onChanged?.call(o.value),
            ),
          ],
        ]),
      ],
      builder: (context, controller, _) => Opacity(
        opacity: enabled ? 1 : MoOpacity.disabled,
        child: MoPressable(
          focusNode: _focus.button,
          onTap: enabled
              ? () => controller.isOpen ? controller.close() : controller.open()
              : null,
          semanticLabel: widget.semanticLabel ?? current?.label,
          builder: (context, state) => AnimatedContainer(
            duration: MoMotion.instant,
            height: MoSize.control.heightMd,
            padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s4),
            decoration: BoxDecoration(
              color: controller.isOpen ? c.stateSelected : c.surfaceRaised,
              border: Border.all(
                color: state.hovered || controller.isOpen
                    ? c.borderStrong
                    : c.borderDefault,
              ),
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            // 被拉满宽度时（对话框里通栏的下拉）箭头靠右边缘；平时紧跟在字后面。
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // 给定宽度放不下时字截成省略号（版本来源那一行下拉定宽 216）。
                Flexible(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (prefix != null)
                      Text('$prefix ', style: MoText.bodySm.copyWith(color: c.textTertiary)),
                    Flexible(
                      child: Text(current?.label ?? '',
                          maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false,
                          style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    ),
                  ]),
                ),
                const SizedBox(width: MoSpace.s4),
                Icon(Icons.expand_more_rounded,
                    size: MoSize.icon.sm, color: c.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 菜单项的样子：项高 32、左右内边距 8、圆角 4，悬停 `state.hover`。按钮的密度用标准的：
/// 桌面默认是紧凑密度，会把 32 压成 24。
ButtonStyle moMenuItemStyle(BuildContext context, {double minWidth = 0}) {
  final c = context.mo;
  return ButtonStyle(
    visualDensity: VisualDensity.standard,
    // 点击区域不补到 48（移动平台的默认），项高就是 32。
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: WidgetStatePropertyAll(Size(minWidth, 32)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.sm))),
    backgroundColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)
            ? c.stateHover
            : Colors.transparent),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}

/// 菜单项里对勾和字的间距 8：`MenuItemButton` 按主题的横向密度算这一段（12 + 横向密度 × 2）。
Widget moMenuItemTheme(BuildContext context, Widget child) => Theme(
      data: Theme.of(context).copyWith(visualDensity: const VisualDensity(horizontal: -2, vertical: 0)),
      child: child,
    );

class _MoMenuItem extends StatelessWidget {
  const _MoMenuItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.description,
  });

  final String label;
  final String? description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
      child: moMenuItemTheme(context, MenuItemButton(
        onPressed: onTap,
        style: moMenuItemStyle(context, minWidth: 200),
        leadingIcon: SizedBox(
          width: MoSize.icon.sm,
          child: selected
              ? Icon(Icons.check_rounded, size: MoSize.icon.sm, color: c.accentDefault)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: MoText.bodySm.copyWith(color: c.textPrimary)),
            if (description != null && description!.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(description!,
                    style: MoText.caption.copyWith(color: c.textTertiary)),
              ),
          ],
        ),
      )),
    );
  }
}

/// `.seg`：分段控件，选中的一段是浮起的 `surface.overlay` 底。
class MoSegmented<T> extends StatelessWidget {
  const MoSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.expand = false,
  });

  final T value;
  final List<MoSelectOption<T>> options;
  final ValueChanged<T>? onChanged;

  /// 占满给的宽度，各段平分（媒体库的「番剧 | 文件夹」）。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            if (expand) Expanded(child: _segment(context, i)) else _segment(context, i),
          ],
        ],
      ),
    );
  }

  Widget _segment(BuildContext context, int i) {
    final c = context.mo;
    return MoPressable(
              key: ValueKey('mo-segment-${options[i].value}'),
              onTap: onChanged == null ? null : () => onChanged!(options[i].value),
              semanticLabel: options[i].label,
              selected: options[i].value == value,
              builder: (context, state) {
                final selected = options[i].value == value;
                return Container(
                  height: 26,
                  constraints: const BoxConstraints(minWidth: 28),
                  padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? c.surfaceOverlay : Colors.transparent,
                    borderRadius: BorderRadius.circular(MoRadius.sm),
                    border: selected ? Border.all(color: c.borderSubtle) : null,
                    boxShadow: selected ? context.moShadows.raised : null,
                  ),
                  child: Text(
                    options[i].label,
                    style: MoText.caption.copyWith(
                      color: selected || state.hovered
                          ? c.textPrimary
                          : c.textSecondary,
                    ),
                  ),
                );
              },
            );
  }
}

/// 设置行里的滑杆：160 宽，轨道 4、已填充部分青色、滑块 14；右边显示当前值。
/// 松手才回调 [onChangeEnd]（底座有些设置每改一次就要重设内核属性）。
class MoSetSlider extends StatefulWidget {
  const MoSetSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChangeEnd,
    this.onChanging,
    this.divisions,
    this.semanticLabel,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double value) format;
  final ValueChanged<double>? onChangeEnd;

  /// 拖着时每动一下（预览跟着动）；松手给空。
  final ValueChanged<double?>? onChanging;
  final String? semanticLabel;

  @override
  State<MoSetSlider> createState() => _MoSetSliderState();
}

class _MoSetSliderState extends State<MoSetSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final value = (_dragging ?? widget.value).clamp(widget.min, widget.max).toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 160,
          height: 20,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 4,
              activeTrackColor: c.accentDefault,
              inactiveTrackColor: c.borderDefault,
              thumbColor: c.surfaceInverse,
              overlayColor: Colors.transparent,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: SliderComponentShape.noOverlay,
              trackShape: const RoundedRectSliderTrackShape(),
              showValueIndicator: ShowValueIndicator.never,
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Slider(
              value: value,
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              label: widget.semanticLabel,
              onChanged: widget.onChangeEnd == null
                  ? null
                  : (v) {
                      setState(() => _dragging = v);
                      widget.onChanging?.call(v);
                    },
              onChangeEnd: widget.onChangeEnd == null
                  ? null
                  : (v) {
                      setState(() => _dragging = null);
                      widget.onChangeEnd!(v);
                      widget.onChanging?.call(null);
                    },
            ),
          ),
        ),
        const SizedBox(width: MoSpace.s4),
        SizedBox(
          width: 44,
          child: Text(
            widget.format(value),
            textAlign: TextAlign.right,
            style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// `.input`：高 32、圆角 6、`surface.sunken` 底；聚焦时边变青并加粗，出错时边变红。
class MoTextInput extends StatefulWidget {
  const MoTextInput({
    super.key,
    required this.controller,
    this.hint,
    this.icon,
    this.obscure = false,
    this.error = false,
    this.width,
    this.onSubmitted,
    this.onChanged,
    this.trailing,
    this.autofocus = false,
    this.readOnly = false,
    this.mono = false,
    this.unit,
    this.focusNode,
  });

  final TextEditingController controller;

  /// 外面要拿着焦点时传（中栏的搜索框，`Ctrl F`）；不传时自己建一个。
  final FocusNode? focusNode;
  final String? hint;
  final IconData? icon;
  final bool obscure;
  final bool error;
  final double? width;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? trailing;
  final bool autofocus;
  final bool readOnly;

  /// 数字输入框的单位（「条」「GB」），写在框里靠右，12 号 `text.tertiary`，离框右边 8。
  /// 有单位的框宽统一 [moNumberFieldWidth]。
  final String? unit;

  /// 等宽字体（令牌这类）。
  final bool mono;

  @override
  State<MoTextInput> createState() => _MoTextInputState();
}

class _MoTextInputState extends State<MoTextInput> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
  }

  @override
  void didUpdateWidget(MoTextInput old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_changed);
      _focus.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final focused = _focus.hasFocus;
    final borderColor = widget.error
        ? c.statusDanger
        : focused
            ? c.accentDefault
            : c.borderDefault;
    final textStyle = widget.mono
        ? MoText.bodySm.copyWith(
            color: c.textPrimary,
            fontFamily: MoFont.monoStack.first,
            fontFamilyFallback: MoFont.monoStack,
          )
        : MoText.bodySm.copyWith(color: c.textPrimary);
    return Container(
      width: widget.width,
      height: MoSize.control.heightMd,
      padding: EdgeInsets.only(left: MoSpace.s5, right: widget.unit != null ? MoSpace.s4 : MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        border: Border.all(color: borderColor, width: focused || widget.error ? 2 : 1),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(
        children: [
          if (widget.icon != null) ...[
            Icon(widget.icon, size: MoSize.icon.sm, color: c.textTertiary),
            const SizedBox(width: MoSpace.s4),
          ],
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              readOnly: widget.readOnly,
              obscureText: widget.obscure,
              onSubmitted: widget.onSubmitted,
              onChanged: widget.onChanged,
              style: textStyle,
              cursorColor: c.accentDefault,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: MoText.bodySm.copyWith(color: c.textTertiary),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: MoSpace.s3),
            widget.trailing!,
          ],
          if (widget.unit != null) ...[
            const SizedBox(width: MoSpace.s3),
            Text(widget.unit!, style: MoText.caption.copyWith(color: c.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// 带单位的数字输入框的宽。
const double moNumberFieldWidth = 96;

/// 连接状态：小圆点加一行字（`.conn-state`）。
class MoConnState extends StatelessWidget {
  const MoConnState({super.key, required this.ok, required this.label});

  final bool ok;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            // 连不上用黄色，和侧栏、媒体库里离线来源的画法一致。
            color: ok ? c.statusSuccess : c.statusWarning,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: MoSpace.s3),
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: MoText.bodySm.copyWith(color: c.textSecondary)),
        ),
      ],
    );
  }
}

// ======================================================================
// 对话框
// ======================================================================

/// 400 宽的确认对话框：标题写成一个问题，正文说后果，取消在左、
/// 主操作在右。`Esc` 取消，`Enter` 主操作（[danger] 时不响应 `Enter`）。
Future<bool> moConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool danger = false,
  bool focusCancel = false,
}) async {
  final result = await showInViewDialog<bool>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (context) => MoDialogFrame(
      width: MoSize.layout.dialogWidthSm,
      title: title,
      // [focusCancel]：打开时焦点在「取消」上（年龄确认）。
      autofocus: !focusCancel,
      onSubmit: danger ? null : () => Navigator.of(context).pop(true),
      body: Text(body, style: MoText.body.copyWith(color: context.mo.textSecondary)),
      actions: [
        MoButton(
          key: const ValueKey('mo-confirm-cancel'),
          label: cancelLabel,
          kind: MoButtonKind.ghost,
          autofocus: focusCancel,
          onTap: () => Navigator.of(context).pop(false),
        ),
        MoButton(
          key: const ValueKey('mo-confirm-ok'),
          label: confirmLabel,
          kind: MoButtonKind.primary,
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 对话框的外框：`surface.overlay` 底、圆角 12、标题 18 粗、正文、右下角按钮。
class MoDialogFrame extends StatelessWidget {
  const MoDialogFrame({
    super.key,
    required this.width,
    required this.title,
    required this.body,
    required this.actions,
    this.onSubmit,
    this.autofocus = true,
    this.showClose = false,
    this.titleOneLine = false,
    this.subtitle,
    this.bodyScrolls = false,
  });

  /// [body] 自己会滚（里面有一段照给的高度收放）：只给它剩下的高度。别的正文放不下时由外框来滚。
  final bool bodyScrolls;

  /// 标题下面紧跟着的一行小字。
  final String? subtitle;

  /// 标题只写一行，写不下时末尾省略。
  final bool titleOneLine;

  /// 标题右边放关闭键（tooltip「关闭  Esc」）。
  final bool showClose;

  /// 打开时焦点放在对话框本身；里面有按钮要拿焦点时（远程请求确认框的「拒绝」）
  /// 设成 false。
  final bool autofocus;

  final double width;
  final String title;
  final Widget body;
  final List<Widget> actions;

  /// `Enter` 做什么；null 时不响应。
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
      if (onSubmit != null)
        const SingleActivator(LogicalKeyboardKey.enter): onSubmit!,
    };
    final buttons = <Widget>[];
    for (var i = 0; i < actions.length; i++) {
      if (i > 0) buttons.add(const SizedBox(width: MoSpace.s4));
      buttons.add(actions[i]);
    }
    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: autofocus,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(MoSpace.s8),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: Container(
              decoration: BoxDecoration(
                color: c.surfaceOverlay,
                border: Border.all(color: c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.xl),
                boxShadow: context.moShadows.dialog,
              ),
              padding: const EdgeInsets.fromLTRB(
                  MoSpace.s8, MoSpace.s7, MoSpace.s8, MoSpace.s7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: titleOneLine ? 1 : null,
                        overflow: titleOneLine ? TextOverflow.ellipsis : null,
                        style: MoText.title.copyWith(
                            color: c.textPrimary, fontWeight: MoFont.bold),
                      ),
                    ),
                    if (showClose)
                      MoIconButton(
                        key: const ValueKey('mo-dialog-close'),
                        icon: Icons.close_rounded,
                        tooltip: '关闭  Esc',
                        small: true,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                  ]),
                  if (subtitle case final s?)
                    Padding(
                      padding: const EdgeInsets.only(top: MoSpace.s1),
                      child: Text(s, key: const ValueKey('mo-dialog-subtitle'), style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
                    ),
                  const SizedBox(height: MoSpace.s5),
                  // 窗口矮了让正文滚，标题和下面一排键一直在框里：画到框外的键点不中，点上去等于点空白处，框会关掉。
                  Flexible(child: bodyScrolls ? body : _MoDialogBody(child: body)),
                  const SizedBox(height: MoSpace.s8),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 对话框的正文：放得下时照原样，放不下时滚。
class _MoDialogBody extends StatefulWidget {
  const _MoDialogBody({required this.child});
  final Widget child;

  @override
  State<_MoDialogBody> createState() => _MoDialogBodyState();
}

class _MoDialogBodyState extends State<_MoDialogBody> {
  final _scroll = ScrollController();
  bool _scrolls = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _check() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final scrolls = _scroll.position.maxScrollExtent > 0;
      if (scrolls != _scrolls) setState(() => _scrolls = scrolls);
    });
  }

  @override
  Widget build(BuildContext context) {
    _check();
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        _check();
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        // 放得下时不裁：输入框、按钮的焦点框画在自己的边外面。
        clipBehavior: _scrolls ? Clip.hardEdge : Clip.none,
        child: widget.child,
      ),
    );
  }
}
