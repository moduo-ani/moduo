import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 外框用到的基础交互件：悬停、按下、键盘焦点三种状态，以及焦点环。
/// 规则：悬停只变底色，不放大；焦点环 2px、
/// 离控件 2px，只在键盘操作时出现。

@immutable
class MoInteraction {
  const MoInteraction({
    this.hovered = false,
    this.pressed = false,
    this.focused = false,
  });

  final bool hovered;
  final bool pressed;
  final bool focused;
}

typedef MoInteractionBuilder = Widget Function(
  BuildContext context,
  MoInteraction state,
);

/// 现在是不是在用键盘操作（像网页的 `:focus-visible`）：按下任意键算键盘操作，鼠标、触摸按下就不算。
/// 焦点环只在键盘操作时画：鼠标点过的控件留着焦点也不画（不然下拉框点完、选完以后青色描边久久不消失）。
abstract final class MoFocusVisible {
  static final ValueNotifier<bool> keyboard = ValueNotifier<bool>(false);
  static bool _pointerAttached = false;

  /// 挂上全局的键盘、指针监听。键盘那个每次先摘再挂（不会叠加；测试框架每条测试结束会清掉键盘的监听），
  /// 指针那个只挂一次。
  static void ensureAttached() {
    final keyboardEvents = HardwareKeyboard.instance;
    keyboardEvents.removeHandler(_onKey);
    keyboardEvents.addHandler(_onKey);
    if (_pointerAttached) return;
    _pointerAttached = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !keyboard.value) keyboard.value = true;
    return false;
  }

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent && keyboard.value) keyboard.value = false;
  }
}

/// 可点的区域：鼠标点击、键盘 Enter / 空格都会触发 [onTap]。
class MoPressable extends StatefulWidget {
  const MoPressable({
    super.key,
    required this.builder,
    this.onTap,
    this.tooltip,
    this.tooltipBeside = false,
    this.semanticLabel,
    this.selected = false,
    this.focusRadius = MoRadius.md,
    this.focusable = true,
    this.focusColor,
    this.autofocus = false,
    this.focusInset = false,
    this.focusNode,
  });

  final MoInteractionBuilder builder;

  /// 焦点环画在控件里面（入口栏、中栏的行：不往外扩，免得被列表的边裁掉）。
  final bool focusInset;

  /// 外面要拿着焦点的（中栏选中的那一行，`Esc` 把焦点送回来）。
  final FocusNode? focusNode;

  /// 出现时拿到键盘焦点（远程请求确认框的「拒绝」）。
  final bool autofocus;
  final VoidCallback? onTap;
  final String? tooltip;

  /// 提示出在右边、离它 8、上下居中，300 毫秒出现（入口栏）；默认照 Flutter 出在下面。
  final bool tooltipBeside;
  final String? semanticLabel;
  final bool selected;

  /// 焦点环跟随控件的圆角。
  final double focusRadius;

  /// 窗口按钮这类纯指针入口不参与键盘焦点（不能抢播放器的方向键）。
  final bool focusable;

  /// 焦点环颜色；播放层里固定用播放层的青色，不跟随应用主题。
  final Color? focusColor;

  @override
  State<MoPressable> createState() => _MoPressableState();
}

class _MoPressableState extends State<MoPressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onTap != null;

  @override
  void initState() {
    super.initState();
    MoFocusVisible.ensureAttached();
    MoFocusVisible.keyboard.addListener(_onInputModeChanged);
  }

  @override
  void dispose() {
    MoFocusVisible.keyboard.removeListener(_onInputModeChanged);
    super.dispose();
  }

  void _onInputModeChanged() {
    if (_focused && mounted) setState(() {});
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(covariant MoPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled && (_hovered || _pressed)) {
      _hovered = false;
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 焦点的样子（环、各控件自己画的焦点态）只在键盘操作时出现，见 [MoFocusVisible]。
    final focusVisible = _focused && MoFocusVisible.keyboard.value;
    final state = MoInteraction(
      hovered: _hovered && _enabled,
      pressed: _pressed && _enabled,
      focused: focusVisible,
    );
    Widget child = MoFocusRing(
      visible: focusVisible,
      radius: widget.focusRadius,
      color: widget.focusColor,
      inset: widget.focusInset,
      child: widget.builder(context, state),
    );
    child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _enabled ? (_) => _setPressed(true) : null,
      onTapUp: _enabled ? (_) => _setPressed(false) : null,
      onTapCancel: _enabled ? () => _setPressed(false) : null,
      onTap: widget.onTap,
      child: child,
    );
    child = FocusableActionDetector(
      enabled: _enabled,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor:
          _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (value) {
        if (_hovered != value) setState(() => _hovered = value);
      },
      onShowFocusHighlight: (value) {
        if (_focused != value) setState(() => _focused = value);
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: child,
    );
    if (!widget.focusable) {
      child = ExcludeFocus(child: child);
    }
    child = Semantics(
      button: true,
      enabled: _enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: child,
    );
    final tooltip = widget.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      child = widget.tooltipBeside
          ? Tooltip(
              message: tooltip,
              waitDuration: const Duration(milliseconds: 300),
              positionDelegate: moTooltipBeside,
              child: child,
            )
          : Tooltip(message: tooltip, child: child);
    }
    return child;
  }
}

/// 提示放在目标右边、离它 8、上下居中（入口栏）。
Offset moTooltipBeside(TooltipPositionContext c) =>
    Offset(c.target.dx + c.targetSize.width / 2 + MoSpace.s4, c.target.dy - c.tooltipSize.height / 2);

/// 键盘焦点环：2px `focus.ring`，离控件 2px，圆角跟随控件。
class MoFocusRing extends StatelessWidget {
  const MoFocusRing({
    super.key,
    required this.visible,
    required this.child,
    this.radius = MoRadius.md,
    this.color,
    this.inset = false,
  });

  final bool visible;
  final Widget child;
  final double radius;
  final Color? color;

  /// 画在控件里面（不往外扩）。
  final bool inset;

  @override
  Widget build(BuildContext context) {
    // 环出现、消失时子树的结构不变（一直是这个 Stack，环只是多一个、少一个 Positioned）。以前不显示时直接返回
    // child，焦点一变 child 就换了父节点、整棵子树重建：任务行里打开着的「更多」菜单，鼠标移到菜单项上时
    // 焦点挪过去，菜单就被关掉、点不到。passthrough：child 拿到的约束和没有环时一样。
    final width = MoSize.control.focusRingWidth;
    final outset = inset ? 0.0 : width + MoSize.control.focusRingOffset;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        child,
        if (visible)
          Positioned(
            left: -outset,
            top: -outset,
            right: -outset,
            bottom: -outset,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: color ?? context.mo.focusRing, width: width),
                  borderRadius: BorderRadius.circular(radius + outset),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 弹层（`MenuAnchor`）的焦点：MenuAnchor 自带的 `Esc` 只在焦点在弹层里时管用，用鼠标
/// 点开时焦点还在外面，按 `Esc` 关不掉。用法：打开弹层的键传 [button]，弹层内容用 [wrap] 包起来，
/// MenuAnchor 的 `onClose` 传 [onClose]。打开时焦点进弹层，`Esc` 关掉，焦点回到打开它的键。
class MoMenuFocus {
  final FocusNode button = FocusNode(debugLabel: 'MoMenuFocus.button');
  final FocusNode _menu = FocusNode(debugLabel: 'MoMenuFocus.menu', skipTraversal: true);
  bool _inMenu = false;

  Widget wrap(List<Widget> children) => Focus(
        focusNode: _menu,
        autofocus: true,
        onFocusChange: (v) {
          if (v) _inMenu = true;
        },
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  /// 弹层关掉时：焦点还在弹层里（按了 `Esc`、点了一项）就交回打开它的键；点到别处时那里会接着拿焦点。
  void onClose() {
    final back = _inMenu || _menu.hasFocus;
    _inMenu = false;
    if (back && button.context != null) button.requestFocus();
  }

  void dispose() {
    button.dispose();
    _menu.dispose();
  }
}

/// 只有图标的按钮（`.icon-btn`）。必须带 tooltip。
class MoIconButton extends StatelessWidget {
  const MoIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.small = false,
    this.selected = false,
    this.player = false,
    this.focusNode,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  /// 打开弹层的键要传：弹层关掉时焦点回到它（[MoMenuFocus]）。
  final FocusNode? focusNode;

  /// 小号 28（图标 16）；默认 32（图标 20）。
  final bool small;

  /// 按下保持的状态用 `state.selected` 底。
  final bool selected;

  /// 播放层里用 `MoPlayerColors`，不跟随应用主题。
  final bool player;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final size =
        small ? MoSize.control.iconButtonSm : MoSize.control.iconButtonMd;
    final iconSize = small ? MoSize.icon.sm : MoSize.icon.md;
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : MoOpacity.disabled,
      child: MoPressable(
        onTap: onTap,
        tooltip: tooltip,
        semanticLabel: tooltip,
        selected: selected,
        focusNode: focusNode,
        builder: (context, state) {
          final Color background;
          final Color foreground;
          if (player) {
            background = state.pressed
                ? MoPlayerColors.pressed
                : state.hovered
                    ? MoPlayerColors.hover
                    : selected
                        ? MoPlayerColors.selected
                        : Colors.transparent;
            foreground = MoPlayerColors.text;
          } else {
            background = state.pressed
                ? c.statePressed
                : selected
                    ? c.stateSelected
                    : state.hovered
                        ? c.stateHover
                        : Colors.transparent;
            foreground =
                state.hovered || selected ? c.textPrimary : c.textSecondary;
          }
          return AnimatedContainer(
            duration: MoMotion.instant,
            curve: MoMotion.standard,
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            child: Icon(icon, size: iconSize, color: foreground),
          );
        },
      ),
    );
  }
}

/// 标题条上的窗口拖动区：按住拖动窗口，双击最大化 / 还原。
///
/// 双击自己数（两次单击隔不到 [kDoubleTapTimeout]、离得不超过 [kDoubleTapSlop]），不用 `onDoubleTap`：
/// `DoubleTapGestureRecognizer` 会把手势竞技场占住 300 毫秒等第二下，拖动区和上面的按钮一起进竞技场时（播放层左上角
/// 「返回」实测就是这样），按钮的点击要等这 300 毫秒才生效。单击用的 `TapGestureRecognizer`
/// 不占着，按钮在前面先赢，拖动区这一下作废，所以双击按钮也不会最大化。
class MoWindowDragArea extends StatefulWidget {
  const MoWindowDragArea({super.key, required this.onStartDrag, this.onDoubleClick});

  final VoidCallback onStartDrag;
  final VoidCallback? onDoubleClick;

  @override
  State<MoWindowDragArea> createState() => _MoWindowDragAreaState();
}

class _MoWindowDragAreaState extends State<MoWindowDragArea> {
  final Stopwatch _clock = Stopwatch()..start();
  Duration? _lastAt;
  Offset? _lastWhere;

  void _onTapUp(TapUpDetails d) {
    final now = _clock.elapsed;
    final last = _lastAt;
    final where = _lastWhere;
    if (last != null && where != null && now - last <= kDoubleTapTimeout &&
        (d.globalPosition - where).distance <= kDoubleTapSlop) {
      _lastAt = null;
      _lastWhere = null;
      widget.onDoubleClick?.call();
      return;
    }
    _lastAt = now;
    _lastWhere = d.globalPosition;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => widget.onStartDrag(),
      onTapUp: widget.onDoubleClick == null ? null : _onTapUp,
    );
  }
}

/// 最小化、最大化、关闭（每个 46 × 40）。关闭键悬停是 Windows 标准的红。
class MoWindowButtons extends StatelessWidget {
  const MoWindowButtons({
    super.key,
    required this.isMaximized,
    required this.onMinimize,
    required this.onMaximizeRestore,
    required this.onClose,
    required this.minimizeLabel,
    required this.maximizeLabel,
    required this.restoreLabel,
    required this.closeLabel,
    this.player = false,
    this.pinned = false,
    this.onTogglePin,
    this.pinLabel = '',
    this.unpinLabel = '',
  });

  /// 窗口置顶键（摩多主界面的标题栏）：给了 [onTogglePin] 才有，在最小化左边，
  /// 和窗口键同一种；没置顶是空心图钉，置顶着是实心图钉，不靠颜色和底色。
  final bool pinned;
  final VoidCallback? onTogglePin;
  final String pinLabel;
  final String unpinLabel;

  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onMaximizeRestore;
  final VoidCallback onClose;
  final String minimizeLabel;
  final String maximizeLabel;
  final String restoreLabel;
  final String closeLabel;
  final bool player;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onTogglePin != null)
          _MoWindowButton(
            key: const ValueKey('mo-titlebar-pin'),
            icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            tooltip: pinned ? unpinLabel : pinLabel,
            onTap: onTogglePin!,
            player: player,
          ),
        _MoWindowButton(
          icon: Icons.remove_rounded,
          tooltip: minimizeLabel,
          onTap: onMinimize,
          player: player,
        ),
        _MoWindowButton(
          icon: isMaximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          // 沿用底座：「还原」图标转 180 度，让后面那个框落在右上。
          flipped: isMaximized,
          tooltip: isMaximized ? restoreLabel : maximizeLabel,
          onTap: onMaximizeRestore,
          player: player,
        ),
        _MoWindowButton(
          icon: Icons.close_rounded,
          tooltip: closeLabel,
          onTap: onClose,
          player: player,
          close: true,
        ),
      ],
    );
  }
}

class _MoWindowButton extends StatelessWidget {
  const _MoWindowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.player,
    this.flipped = false,
    this.close = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool player;
  final bool flipped;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: tooltip,
      focusable: false,
      focusRadius: 0,
      builder: (context, state) {
        final active = state.hovered || state.pressed;
        Color background = Colors.transparent;
        Color foreground =
            player ? MoPlayerColors.textSecondary : c.textSecondary;
        if (close && active) {
          // 按下时还是这个红，底色降到 90% 不透明。
          background = state.pressed
              ? c.windowCloseHover.withValues(alpha: 0.9)
              : c.windowCloseHover;
          foreground = c.windowCloseHoverFg;
        } else if (state.pressed) {
          background = player ? MoPlayerColors.pressed : c.statePressed;
          foreground = player ? MoPlayerColors.text : c.textPrimary;
        } else if (state.hovered) {
          background = player ? MoPlayerColors.hover : c.stateHover;
          foreground = player ? MoPlayerColors.text : c.textPrimary;
        }
        Widget glyph = Icon(icon, size: MoSize.icon.sm, color: foreground);
        if (flipped) {
          glyph = Transform.rotate(angle: math.pi, child: glyph);
        }
        return AnimatedContainer(
          duration: MoMotion.instant,
          curve: MoMotion.standard,
          width: MoSize.layout.windowButtonWidth,
          height: MoSize.layout.titlebarHeight,
          color: background,
          alignment: Alignment.center,
          child: glyph,
        );
      },
    );
  }
}

/// 标题栏的品牌标：正式方案 20 像素的专用稿（画在 20 的像素格上，
/// 不是把 16 的那一份放大）。颜色用 `color.brand`，深浅主题下不变。
class MoBrandMark extends StatelessWidget {
  const MoBrandMark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(painter: _MoBrandMarkPainter()),
    );
  }
}

class _MoBrandMarkPainter extends CustomPainter {
  const _MoBrandMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 20, size.height / 20);
    // 后面一帧露出来的部分：
    // M9 1H16A3 3 0 0 1 19 4V11A3 3 0 0 1 16 14H15V9A4 4 0 0 0 11 5H6V4A3 3 0 0 1 9 1Z
    const r = Radius.circular(3);
    final back = Path()
      ..moveTo(9, 1)
      ..lineTo(16, 1)
      ..arcToPoint(const Offset(19, 4), radius: r)
      ..lineTo(19, 11)
      ..arcToPoint(const Offset(16, 14), radius: r)
      ..lineTo(15, 14)
      ..lineTo(15, 9)
      ..arcToPoint(
        const Offset(11, 5),
        radius: const Radius.circular(4),
        clockwise: false,
      )
      ..lineTo(6, 5)
      ..lineTo(6, 4)
      ..arcToPoint(const Offset(9, 1), radius: r)
      ..close();
    canvas.drawPath(back, Paint()..color = MoBrandColors.back);
    // 前面一帧：x1 y6 13×13，圆角 3。
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(1, 6, 13, 13), r),
      Paint()..color = MoBrandColors.front,
    );
    // 播放三角：M6 9V16L11.5 12.5Z
    final glyph = Path()
      ..moveTo(6, 9)
      ..lineTo(6, 16)
      ..lineTo(11.5, 12.5)
      ..close();
    canvas.drawPath(glyph, Paint()..color = MoBrandColors.glyph);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MoBrandMarkPainter oldDelegate) => false;
}

/// 一行字，放不下时省略，停上去写全（[tip] 给了时停上去写它）。
class MoOneLine extends StatelessWidget {
  const MoOneLine(this.text, {super.key, required this.style, this.tip});
  final String text;
  final TextStyle style;
  final String? tip;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final p = TextPainter(
          text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
          maxLines: 1,
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final over = p.width > box.maxWidth;
        p.dispose();
        final line = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
        return over ? Tooltip(message: tip ?? text, child: line) : line;
      });
}
