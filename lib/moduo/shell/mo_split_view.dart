import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 中栏的尺寸。
abstract final class MoMiddleStyle {
  static const double width = 256;
  static const double widthCompact = 224;
  static const double rowHeight = 32;

  /// 带第二行小字的行（媒体库文件夹看法里同一部番的几行）。
  static const double rowHeightTwoLine = 44;
  static const double groupHeight = 28;

  /// 列表、头和脚左右的边距（行的底色离中栏两边 12）。
  static const double inset = 12;
}

/// 中栏宽度：窗口小于 1100 时 224，否则 256；窗口变窄不自动收起。
double moMiddleWidth(double windowWidth) => windowWidth < MoSize.layout.breakpointCompact ? MoMiddleStyle.widthCompact : MoMiddleStyle.width;

/// 右栏左右内边距：窗口小于 1100 时 20，否则 32。
double moRightPaddingX(double windowWidth) =>
    windowWidth < MoSize.layout.breakpointCompact ? MoSize.layout.contentPaddingCompactX : MoSize.layout.contentPaddingX;

/// 页面的左右留白：窗口小于 1100 时 20，否则 32。按窗口宽度算，分栏的右栏也一样。
double moContentPaddingX(BuildContext context) => moRightPaddingX(MediaQuery.sizeOf(context).width);

/// 外框给分栏的东西：三个焦点区（入口栏在外框里）、中栏搜索框（`Ctrl F`）。
class MoShellFocus extends InheritedWidget {
  const MoShellFocus({super.key, required this.middle, required this.right, required this.search, required super.child});

  /// 中栏、右栏各是一个焦点区（`F6` 在入口栏、中栏、右栏之间跳）。
  final FocusScopeNode middle;
  final FocusScopeNode right;

  /// 中栏有搜索框时登记在这里，`Ctrl F` 把焦点送进去。
  final ValueNotifier<FocusNode?> search;

  static MoShellFocus? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MoShellFocus>();

  @override
  bool updateShouldNotify(MoShellFocus oldWidget) => oldWidget.middle != middle || oldWidget.right != right || oldWidget.search != search;
}

/// 分栏：中栏靠左（右边一条 `border.subtle`），右栏占剩下的。只管布局和焦点区；中栏始终显示、
/// 不能收起。中栏、右栏各是一个焦点区（[MoShellFocus] 给的节点；没有外框时自己建）。
class MoSplitView extends StatefulWidget {
  const MoSplitView({super.key, required this.middle, required this.right});

  final Widget middle;
  final Widget right;

  @override
  State<MoSplitView> createState() => _MoSplitViewState();
}

class _MoSplitViewState extends State<MoSplitView> {
  FocusScopeNode? _ownMiddle;
  FocusScopeNode? _ownRight;

  @override
  void dispose() {
    _ownMiddle?.dispose();
    _ownRight?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final shell = MoShellFocus.maybeOf(context);
    final middleNode = shell?.middle ?? (_ownMiddle ??= FocusScopeNode(debugLabel: 'mo-middle'));
    final rightNode = shell?.right ?? (_ownRight ??= FocusScopeNode(debugLabel: 'mo-right'));
    final width = moMiddleWidth(MediaQuery.sizeOf(context).width);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('mo-split-middle'),
          width: width,
          decoration: BoxDecoration(border: Border(right: BorderSide(color: c.borderSubtle))),
          child: FocusScope(
            node: middleNode,
            child: FocusTraversalGroup(child: widget.middle),
          ),
        ),
        Expanded(
          // 焦点在右栏时 Esc 回到中栏（上次有焦点的那一行，一般就是选中的那一行）。
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.escape): () => moFocusRegion(middleNode),
            },
            child: FocusScope(
              node: rightNode,
              child: FocusTraversalGroup(child: widget.right),
            ),
          ),
        ),
      ],
    );
  }
}

/// 中栏：头（标题、最多一个图标键、工具行、搜索框）、自己滚动的列表、脚。
class MoMiddleColumn extends StatelessWidget {
  const MoMiddleColumn({
    super.key,
    required this.title,
    this.children = const <Widget>[],
    this.action,
    this.toolbar,
    this.search,
    this.footer = const <Widget>[],
    this.itemCount,
    this.itemBuilder,
    this.listController,
    this.bodySwitchKey,
    this.bodySwitchUp = true,
  });

  /// 列表区（工具行、搜索框、列表）整块换内容时的动画：[bodySwitchKey] 变了，新的一块从下往上滑进来
  /// （[bodySwitchUp] 为 false 时从上往下），旧的一块往同一个方向滑走、淡出；页头和脚不动（媒体库进出文件管理）。
  /// 时长：进来 `slow`，离开快一档；系统开了「减少动态效果」时没有动画。不给就和原来一样。
  final Object? bodySwitchKey;
  final bool bodySwitchUp;

  /// 懒加载的列表（媒体库几百部番）：给了 [itemBuilder] 时不用 [children]。
  final int? itemCount;
  final IndexedWidgetBuilder? itemBuilder;
  final ScrollController? listController;

  final String title;

  /// 标题右边最多一个图标键。
  final Widget? action;
  final Widget? toolbar;

  /// 搜索框（用 [MoMiddleSearch]，`Ctrl F` 能找到它）。
  final Widget? search;

  /// 列表：[MoMiddleGroup]、[MoMiddleRow]。
  final List<Widget> children;

  /// 脚：一两行固定的入口（[MoMiddleRow]）。
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const inset = MoMiddleStyle.inset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(inset + MoSpace.s4, MoSpace.s7, inset, MoSpace.s4),
          child: SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.title.copyWith(color: c.textPrimary)),
                ),
                if (action != null) action!,
              ],
            ),
          ),
        ),
        if (bodySwitchKey == null) ..._body()
        else
          Expanded(
            child: ClipRect(
              child: _MoBodySwitcher(
                switchKey: bodySwitchKey!,
                up: bodySwitchUp,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body()),
              ),
            ),
          ),
        if (footer.isNotEmpty)
          DecoratedBox(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(inset, MoSpace.s4, inset, MoSpace.s4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: footer),
            ),
          ),
      ],
    );
  }

  /// 工具行、搜索框、列表（列表占满剩下的高度）。
  List<Widget> _body() {
    const inset = MoMiddleStyle.inset;
    return [
      if (toolbar != null) Padding(padding: const EdgeInsets.fromLTRB(inset, 0, inset, MoSpace.s4), child: toolbar),
      if (search != null) Padding(padding: const EdgeInsets.fromLTRB(inset, 0, inset, MoSpace.s4), child: search),
      Expanded(
        child: Shortcuts(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
            SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
          },
          child: itemBuilder != null
              ? ListView.builder(
                  controller: listController,
                  primary: listController == null ? false : null,
                  padding: const EdgeInsets.fromLTRB(inset, 0, inset, MoSpace.s6),
                  itemCount: itemCount ?? 0,
                  itemBuilder: itemBuilder!,
                )
              : ListView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(inset, 0, inset, MoSpace.s6),
                  children: children,
                ),
        ),
      ),
    ];
  }
}

/// [MoMiddleColumn.bodySwitchKey] 的动画：新的一块从下面（或上面）滑进来，旧的往同一个方向滑走、淡出。
class _MoBodySwitcher extends StatelessWidget {
  const _MoBodySwitcher({required this.switchKey, required this.up, required this.child});

  final Object switchKey;
  final bool up;
  final Widget child;

  /// 滑动的距离：列表区高度的几分之几。
  static const double _shift = 0.12;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final current = ValueKey<Object>(switchKey);
    return AnimatedSwitcher(
      duration: still ? Duration.zero : MoMotion.slow,
      reverseDuration: still ? Duration.zero : MoMotion.base,
      switchInCurve: MoMotion.enter,
      switchOutCurve: MoMotion.exit,
      layoutBuilder: (cur, previous) => Stack(fit: StackFit.expand, children: [...previous, if (cur != null) cur]),
      transitionBuilder: (child, animation) {
        // 新的从 +shift（下面）滑到 0；旧的动画倒着走，从 0 滑到 -shift（上面）。往回切时方向反过来。
        final incoming = child.key == current;
        final dy = (up ? _shift : -_shift) * (incoming ? 1 : -1);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: Tween<Offset>(begin: Offset(0, dy), end: Offset.zero).animate(animation), child: child),
        );
      },
      child: KeyedSubtree(key: current, child: child),
    );
  }
}

/// 组头的样子：高 28，左边展开 / 收起的小箭头，12 号粗体组名，后面 12 号 `text.tertiary` 的数量。
/// 组名和箭头用 `accent.text`；
/// 悬停 `state.hover` 底、字变 `accent.hover`，按下 `state.pressed` 底、字变 `accent.pressed`。
class _MoGroupHeaderBody extends StatelessWidget {
  const _MoGroupHeaderBody({required this.label, required this.count, required this.collapsed, required this.state});

  final String label;
  final int? count;
  final bool collapsed;
  final MoInteraction state;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final fg = state.pressed ? c.accentPressed : (state.hovered ? c.accentHover : c.accentText);
    return Container(
      height: MoMiddleStyle.groupHeight,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s2),
      decoration: BoxDecoration(
        color: state.pressed ? c.statePressed : (state.hovered ? c.stateHover : Colors.transparent),
        borderRadius: BorderRadius.circular(MoRadius.md),
      ),
      child: Row(
        children: [
          Icon(collapsed ? Icons.chevron_right_rounded : Icons.expand_more_rounded, size: MoSize.icon.xs, color: fg),
          const SizedBox(width: MoSpace.s2),
          Text(label, style: MoText.caption.copyWith(color: fg, fontWeight: MoFont.bold)),
          if (count != null) ...[
            const SizedBox(width: MoSpace.s2),
            Text('$count', style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// 能点名字打开的组头：整行一块，和中栏别的行同宽，高 28、圆角 6。
/// - 箭头 16，占行左 8～24（和「概览」「来源目录」的图标同一格），行左 0～32、整行高点了收起、展开；光标在这一块上
///   只有箭头变色（常态 `accent.text`，悬停 `text.primary`，按下 `text.secondary`），整行不出底；提示「展开」「收起」。
/// - 分组名从行左 32 起，12 号粗体 `accent.text`，隔 4 写数量；行的其余部分点了打开这一组，悬停整行 `state.hover`、
///   按下 `state.pressed`，字的颜色不变。
/// - 打开着的组：整行 `state.selected` 底，分组名 `text.primary` 粗体；箭头照旧。
class _MoGroupHeaderSplit extends StatelessWidget {
  const _MoGroupHeaderSplit(
      {required this.label,
      required this.count,
      required this.collapsed,
      required this.selected,
      required this.onCollapse,
      required this.onOpen});

  final String label;
  final int? count;
  final bool collapsed;
  final bool selected;
  final ValueChanged<bool> onCollapse;
  final VoidCallback onOpen;

  /// 箭头那一块（点了收起、展开）的宽度，分组名从这里起。
  static const double toggleWidth = 32;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return SizedBox(
      height: MoMiddleStyle.groupHeight,
      child: Stack(children: [
        Positioned.fill(
          child: MoPressable(
            key: ValueKey('mo-middle-group-$label'),
            onTap: onOpen,
            semanticLabel: label,
            selected: selected,
            focusInset: true,
            builder: (context, state) => AnimatedContainer(
              key: ValueKey('mo-middle-group-row-$label'),
              duration: MoMotion.instant,
              padding: const EdgeInsets.only(left: toggleWidth, right: MoSpace.s4),
              decoration: BoxDecoration(
                color: selected
                    ? c.stateSelected
                    : (state.pressed ? c.statePressed : (state.hovered ? c.stateHover : Colors.transparent)),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Row(children: [
                Flexible(
                  child: Text(label,
                      key: ValueKey('mo-middle-group-label-$label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.caption.copyWith(color: selected ? c.textPrimary : c.accentText, fontWeight: MoFont.bold)),
                ),
                if (count != null) ...[
                  const SizedBox(width: MoSpace.s2),
                  Text('$count', style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                ],
              ]),
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: toggleWidth,
          // 键盘：焦点在分组行上时 ← → 收起、展开，这一块不另占 Tab 位（所以不用 MoPressable：不能拿焦点时它不报悬停）
          child: _MoGroupToggle(
            key: ValueKey('mo-middle-group-toggle-$label'),
            label: label,
            collapsed: collapsed,
            onTap: () => onCollapse(!collapsed),
          ),
        ),
      ]),
    );
  }
}

/// 分组行最左边箭头那一块（行左 0～32、整行高）：点了收起、展开；光标在上面只有箭头变色（常态 `accent.text`，
/// 悬停 `text.primary`，按下 `text.secondary`，80 毫秒），没有底；提示「展开」「收起」。
class _MoGroupToggle extends StatefulWidget {
  const _MoGroupToggle({super.key, required this.label, required this.collapsed, required this.onTap});

  final String label;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  State<_MoGroupToggle> createState() => _MoGroupToggleState();
}

class _MoGroupToggleState extends State<_MoGroupToggle> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final color = _pressed ? c.textSecondary : (_hovered ? c.textPrimary : c.accentText);
    return Semantics(
      button: true,
      label: widget.collapsed ? '展开${widget.label}' : '收起${widget.label}',
      child: Tooltip(
        message: widget.collapsed ? '展开' : '收起',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: Container(
              padding: const EdgeInsets.only(left: MoSpace.s4),
              alignment: Alignment.centerLeft,
              child: TweenAnimationBuilder<Color?>(
                duration: MoMotion.instant,
                tween: ColorTween(end: color),
                builder: (context, color, _) => Icon(widget.collapsed ? Icons.chevron_right_rounded : Icons.expand_more_rounded,
                    key: ValueKey('mo-middle-group-arrow-${widget.label}'), size: MoSize.icon.sm, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 中栏的组头（收起状态由外面管，懒加载的列表用）：样子见 [_MoGroupHeaderBody]；
/// 焦点在组头时 `←` `→` 收起、展开。
class MoMiddleGroupHeader extends StatelessWidget {
  const MoMiddleGroupHeader(
      {super.key, required this.label, required this.collapsed, required this.onCollapse, this.count, this.onOpen, this.selected = false});

  final String label;
  final int? count;
  final bool collapsed;
  final ValueChanged<bool> onCollapse;

  /// 点分组名打开这一组：给了它，组头拆成两块——最前面 24 × 24 的折叠键只管
  /// 收起、展开，后面分组名加数量一整块点了打开；没给时照旧整块点了收起、展开（设置页那些）。
  final VoidCallback? onOpen;

  /// 这一组正打开着（分组名那一块用选中的底、主色粗体）。
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s4),
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.arrowLeft): _CollapseIntent(true),
          SingleActivator(LogicalKeyboardKey.arrowRight): _CollapseIntent(false),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _CollapseIntent: CallbackAction<_CollapseIntent>(onInvoke: (i) {
              onCollapse(i.collapse);
              return null;
            }),
          },
          child: onOpen == null
              ? MoPressable(
                  key: ValueKey('mo-middle-group-$label'),
                  onTap: () => onCollapse(!collapsed),
                  semanticLabel: label,
                  focusInset: true,
                  builder: (context, state) => _MoGroupHeaderBody(label: label, count: count, collapsed: collapsed, state: state),
                )
              : _MoGroupHeaderSplit(
                  label: label, count: count, collapsed: collapsed, selected: selected, onCollapse: onCollapse, onOpen: onOpen!),
        ),
      ),
    );
  }
}

/// 中栏的一组：组头样子见 [_MoGroupHeaderBody]，可以跟数量。
/// 焦点在组头时 `←` `→` 收起、展开。
class MoMiddleGroup extends StatefulWidget {
  const MoMiddleGroup({super.key, required this.label, required this.children, this.count, this.initiallyCollapsed = false});

  final String label;
  final int? count;
  final bool initiallyCollapsed;
  final List<Widget> children;

  @override
  State<MoMiddleGroup> createState() => _MoMiddleGroupState();
}

class _MoMiddleGroupState extends State<MoMiddleGroup> {
  late bool _collapsed = widget.initiallyCollapsed;

  void _set(bool collapsed) {
    if (_collapsed != collapsed) setState(() => _collapsed = collapsed);
  }

  @override
  Widget build(BuildContext context) {
    final header = Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowLeft): _CollapseIntent(true),
        SingleActivator(LogicalKeyboardKey.arrowRight): _CollapseIntent(false),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _CollapseIntent: CallbackAction<_CollapseIntent>(onInvoke: (i) {
            _set(i.collapse);
            return null;
          }),
        },
        child: MoPressable(
          key: ValueKey('mo-middle-group-${widget.label}'),
          onTap: () => _set(!_collapsed),
          semanticLabel: widget.label,
          focusInset: true,
          builder: (context, state) => _MoGroupHeaderBody(label: widget.label, count: widget.count, collapsed: _collapsed, state: state),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: MoSpace.s4),
        header,
        if (!_collapsed) ...widget.children,
      ],
    );
  }
}

class _CollapseIntent extends Intent {
  const _CollapseIntent(this.collapse);
  final bool collapse;
}

/// 中栏的一行：高 32，圆角 6，13 号字，左右内边距 8。悬停 `state.hover`；选中 `state.selected`
/// 底、字加粗（行尾的标签和灰字不加粗）。行尾可以有一个标签或一段 11 号的灰字。焦点环画在行里面。
/// 给了 [subtitle] 时行高 44，名字下面一行 11 号 `text.tertiary` 的小字，选中时只有名字加粗。
class MoMiddleRow extends StatelessWidget {
  const MoMiddleRow({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.trailing,
    this.trailingText,
    this.dimmed = false,
    this.tooltip,
    this.semanticLabel,
    this.focusNode,
    this.subtitle,
    this.indent = 0,
    this.leading,
    this.bold = false,
  });

  final String label;

  /// 往右缩进（媒体库文件管理的大纲：一层 12）。
  final double indent;

  /// 图标前面的一样东西（大纲里展开收起的箭头，没有子文件夹时是同宽的空白）。
  final Widget? leading;

  /// 名字加粗（文件管理提上来以后标题下面那一行）。
  final bool bold;

  /// 名字下面的第二行小字（只占一行，放不下在末尾省略）。
  final String? subtitle;
  final VoidCallback? onTap;
  final bool selected;

  /// 行首图标（设置分类用；要拿掉时调用方不传）。
  final IconData? icon;

  /// 行尾的标签。
  final Widget? trailing;

  /// 行尾 11 号的灰字（有 [trailing] 时不显示）。
  final String? trailingText;

  /// 名字用 `text.tertiary`（比如本机没有文件、只是在追的番）。
  final bool dimmed;
  final String? tooltip;

  /// 读屏念的；不给就念 [label]。
  final String? semanticLabel;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final enabled = onTap != null;
    final right = MoShellFocus.maybeOf(context)?.right;
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s1),
      // Enter：选中这一行，焦点进右栏。鼠标点不挪焦点。
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          if (enabled)
            const SingleActivator(LogicalKeyboardKey.enter): () {
              onTap!.call();
              if (right != null) WidgetsBinding.instance.addPostFrameCallback((_) => moFocusRegion(right));
            },
        },
        child: MoPressable(
        onTap: onTap,
        selected: selected,
        semanticLabel: semanticLabel ?? label,
        tooltip: tooltip,
        focusInset: true,
        focusNode: focusNode,
        builder: (context, state) {
          // 常态 `text.primary`；淡的行（只在追的番）`text.tertiary`，选中时 `text.secondary` 加粗；图标 `text.secondary`。
          final fg = !enabled
              ? c.textDisabled
              : dimmed
                  ? (selected ? c.textSecondary : c.textTertiary)
                  : c.textPrimary;
          final iconColor = enabled ? c.textSecondary : c.textDisabled;
          final name = Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MoText.bodySm.copyWith(color: fg, fontWeight: selected || bold ? MoFont.bold : null),
          );
          return Container(
            height: subtitle == null ? MoMiddleStyle.rowHeight : MoMiddleStyle.rowHeightTwoLine,
            padding: EdgeInsets.only(left: (leading != null ? MoSpace.s2 : MoSpace.s4) + indent, right: MoSpace.s4),
            decoration: BoxDecoration(
              color: selected
                  ? c.stateSelected
                  : state.pressed
                      ? c.statePressed
                      : state.hovered
                          ? c.stateHover
                          : Colors.transparent,
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: MoSpace.s2)],
                if (icon != null) ...[
                  Icon(icon, size: MoSize.icon.sm, color: iconColor),
                  SizedBox(width: leading != null ? MoSpace.s2 : MoSpace.s4),
                ],
                Expanded(
                  child: subtitle == null
                      ? name
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            name,
                            Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.micro.copyWith(color: c.textTertiary)),
                          ],
                        ),
                ),
                if (trailing != null)
                  trailing!
                else if (trailingText != null)
                  // 11 号字在 32 高的行里墨迹比中心低 1（对齐测试量过），往上提 1。
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(trailingText!, style: MoText.micro.copyWith(color: c.textTertiary)),
                  ),
              ],
            ),
          );
        },
      ),
      ),
    );
  }
}

/// 整页页头的搜索框登记处（首页、找番那一页）：`Ctrl F` 把焦点放进登记在这里的输入框。
class MoPageSearchScope extends InheritedWidget {
  const MoPageSearchScope({super.key, required this.search, required super.child});

  final ValueNotifier<FocusNode?> search;

  static ValueNotifier<FocusNode?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MoPageSearchScope>()?.search;

  @override
  bool updateShouldNotify(MoPageSearchScope oldWidget) => oldWidget.search != search;
}

/// 把 [focusNode] 登记到最近的 [MoPageSearchScope]（没有就不登记），拿掉时注销。
class MoPageSearchRegistration extends StatefulWidget {
  const MoPageSearchRegistration({super.key, required this.focusNode, required this.child});

  final FocusNode focusNode;
  final Widget child;

  @override
  State<MoPageSearchRegistration> createState() => _MoPageSearchRegistrationState();
}

class _MoPageSearchRegistrationState extends State<MoPageSearchRegistration> {
  ValueNotifier<FocusNode?>? _registry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = MoPageSearchScope.maybeOf(context);
    if (r != _registry) {
      if (_registry?.value == widget.focusNode) _registry!.value = null;
      _registry = r;
    }
    r?.value = widget.focusNode;
  }

  @override
  void didUpdateWidget(MoPageSearchRegistration old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      if (_registry?.value == old.focusNode) _registry!.value = widget.focusNode;
    }
  }

  @override
  void dispose() {
    if (_registry?.value == widget.focusNode) _registry!.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 中栏的搜索框：登记到 [MoShellFocus.search]，`Ctrl F` 把焦点送进来；`Esc` 清空。
class MoMiddleSearch extends StatefulWidget {
  const MoMiddleSearch({super.key, required this.hint, required this.onChanged, this.trailing});
  final String hint;
  final ValueChanged<String> onChanged;

  /// 搜索框最右边的一样东西（媒体库的筛选键，媒体库第二版）；有字时清空键在它左边。
  final Widget? trailing;

  @override
  State<MoMiddleSearch> createState() => _MoMiddleSearchState();
}

class _MoMiddleSearchState extends State<MoMiddleSearch> {
  final _focus = FocusNode(debugLabel: 'mo-middle-search');
  final _text = TextEditingController();
  ValueNotifier<FocusNode?>? _registry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = MoShellFocus.maybeOf(context)?.search;
    if (r != _registry) {
      if (_registry?.value == _focus) _registry!.value = null;
      _registry = r;
      r?.value = _focus;
    }
  }

  @override
  void dispose() {
    if (_registry?.value == _focus) _registry!.value = null;
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _clear,
      },
      child: MoTextInput(
        controller: _text,
        focusNode: _focus,
        hint: widget.hint,
        icon: Icons.search_rounded,
        onChanged: (v) {
          widget.onChanged(v);
          setState(() {});
        },
        // 有字时右边一个「×」清空；有 [trailing] 时清空键在它左边。
        trailing: _withTrailing(_text.text.isEmpty
            ? null
            : MoPressable(
                key: const ValueKey('mo-middle-search-clear'),
                onTap: _clear,
                tooltip: '清空  Esc',
                semanticLabel: '清空',
                focusRadius: MoRadius.sm,
                builder: (context, state) => SizedBox(
                  width: 20,
                  height: 20,
                  child: Icon(Icons.close_rounded, size: MoSize.icon.xs, color: state.hovered ? context.mo.textPrimary : context.mo.textTertiary),
                ),
              )),
      ),
    );
  }

  Widget? _withTrailing(Widget? clear) {
    final extra = widget.trailing;
    if (extra == null) return clear;
    return Row(mainAxisSize: MainAxisSize.min, children: [if (clear != null) ...[clear, const SizedBox(width: MoSpace.s2)], extra]);
  }
}

/// 以前存的「中栏收起没有」（`moduo_middle_collapsed_<入口>`）。现在中栏始终显示，
/// 启动时把这些键删掉；返回删了几个。
const String moMiddleCollapsedKeyPrefix = 'moduo_middle_collapsed_';

Future<int> moClearMiddleCollapsedPrefs() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(moMiddleCollapsedKeyPrefix)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
    return keys.length;
  } catch (e) {
    debugPrint('[MoShell] 清中栏收起的旧设置失败: ${e.runtimeType}');
    return 0;
  }
}

/// 把焦点送进一个焦点区：回到它上次有焦点的那一项，没有就是第一项（`F6`）。
void moFocusRegion(FocusScopeNode scope) {
  final target = ReadingOrderTraversalPolicy().findFirstFocus(scope);
  if (target != null) {
    target.requestFocus();
  } else {
    scope.requestFocus();
  }
}
