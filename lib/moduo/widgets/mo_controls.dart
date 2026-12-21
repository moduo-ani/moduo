import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 通用的几个控件：按钮、
/// 快捷键标、骨架屏、虚线框。只用 `MoColors` 和 token，不出现裸色值
/// （海报上的白色播放键和半透明黑底是稿子里写死的，除外）。

/// [danger]：不能恢复的操作（「删除任务和文件」），`status.danger` 实底白字。
enum MoButtonKind { primary, secondary, ghost, danger }

/// `.btn`：高 32（小号 28），圆角 6，13 号字（小号 12），图标 16。
/// 主按钮是反色实底加粗，次按钮是 `surface.raised` 加描边，幽灵按钮没有底。
class MoButton extends StatelessWidget {
  const MoButton({
    super.key,
    required this.label,
    required this.onTap,
    this.kind = MoButtonKind.secondary,
    this.icon,
    this.shortcut,
    this.small = false,
    this.tooltip,
    this.autofocus = false,
    this.trailingIcon,
    this.expand = false,
    this.dot,
  });

  final String label;
  final VoidCallback? onTap;

  /// 字前面的状态点，代替图标。
  final Color? dot;
  final MoButtonKind kind;

  /// 占满给它的宽度，图标和字居中（下载页中栏的「添加下载」）。
  final bool expand;

  /// 字后面的小图标（「下载」后面向下的箭头，表示会展开）。
  final IconData? trailingIcon;

  /// 出现时拿到键盘焦点。
  final bool autofocus;
  final IconData? icon;

  /// 按钮里的快捷键标（「打开文件 Ctrl O」）。
  final String? shortcut;
  final bool small;
  final String? tooltip;

  /// 看不见的那一段：内边距加 1 的边。幽灵键放在行尾时整个键往右挪这么多，让字的右边缘落在基准线上。
  double get invisibleInset => (small ? MoSize.control.paddingSm : MoSize.control.paddingMd) + 1;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final enabled = onTap != null;
    final height = small ? MoSize.control.heightSm : MoSize.control.heightMd;
    final padding = small ? MoSize.control.paddingSm : MoSize.control.paddingMd;
    final textStyle = small ? MoText.caption : MoText.bodySm;
    // 图标一侧的内边距按图标的墨迹收进去：图标的笔画不占满 16 的方框，按方框算的话
    // 图标那一侧看起来总是更宽。带快捷键标时快捷键标的框贴着右内边距，不补偿。
    final left = padding - (icon == null ? 0 : moIconInkInset(icon!));
    final right = padding - (trailingIcon == null || shortcut != null ? 0 : moIconInkInset(trailingIcon!));
    return Opacity(
      opacity: enabled ? 1 : MoOpacity.disabled,
      child: MoPressable(
        onTap: onTap,
        tooltip: tooltip,
        semanticLabel: label,
        autofocus: autofocus,
        builder: (context, state) {
          Color background;
          Color border = Colors.transparent;
          Color foreground;
          FontWeight weight = MoFont.regular;
          double opacity = 1;
          switch (kind) {
            case MoButtonKind.primary:
              background = c.surfaceInverse;
              foreground = c.textInverse;
              weight = MoFont.bold;
              opacity = state.pressed ? 0.8 : (state.hovered ? 0.9 : 1);
            case MoButtonKind.secondary:
              background = state.pressed ? c.statePressed : c.surfaceRaised;
              border = state.hovered ? c.borderStrong : c.borderDefault;
              foreground = c.textPrimary;
            case MoButtonKind.danger:
              background = c.statusDanger;
              foreground = Colors.white;
              weight = MoFont.bold;
              opacity = state.pressed ? 0.8 : (state.hovered ? 0.9 : 1);
            case MoButtonKind.ghost:
              background = state.pressed
                  ? c.statePressed
                  : state.hovered
                      ? c.stateHover
                      : Colors.transparent;
              foreground = state.hovered ? c.textPrimary : c.textSecondary;
          }
          // 按下、松开的变化用 120ms 过渡（不然点一下像闪了一下）。以前 80ms、主按钮的透明度没有过渡，
          // 快速点击时底色一亮一暗，看着像闪烁。
          return AnimatedOpacity(
            opacity: opacity,
            duration: MoMotion.fast,
            curve: MoMotion.standard,
            child: AnimatedContainer(
              duration: MoMotion.fast,
              curve: MoMotion.standard,
              height: height,
              padding: EdgeInsets.only(left: left, right: right),
              decoration: BoxDecoration(
                color: background,
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: expand ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: MoSize.icon.sm, color: foreground),
                    const SizedBox(width: MoSpace.s3),
                  ],
                  if (dot != null) ...[
                    Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                    const SizedBox(width: MoSpace.s3),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: textStyle.copyWith(
                      color: foreground,
                      fontWeight: weight,
                    ),
                  ),
                  if (shortcut != null) ...[
                    const SizedBox(width: MoSpace.s3),
                    MoKbd(shortcut!),
                  ],
                  if (trailingIcon != null) ...[
                    const SizedBox(width: MoSpace.s2),
                    Icon(trailingIcon, size: MoSize.icon.sm, color: foreground),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 16 的图标方框里，墨迹离方框边空多少。表里没有的一律按 2。加号实测空 3
/// （按 2.5 取整成 2 时主按钮左右差 2），归到 3。
double moIconInkInset(IconData icon) => _moInkInsets[icon] ?? 2;

final Map<IconData, double> _moInkInsets = {
  for (final i in const [
    Icons.open_in_new, Icons.open_in_new_rounded, Icons.open_in_new_outlined,
    Icons.folder, Icons.folder_rounded, Icons.folder_outlined, Icons.folder_open, Icons.folder_open_rounded,
    Icons.folder_open_outlined,
    Icons.tune, Icons.tune_rounded, Icons.tune_outlined,
    Icons.view_sidebar, Icons.view_sidebar_rounded, Icons.view_sidebar_outlined,
  ])
    i: 1.0,
  for (final i in const [
    Icons.add, Icons.add_rounded,
    Icons.download, Icons.download_rounded, Icons.download_outlined,
    Icons.expand_more, Icons.expand_more_rounded, Icons.expand_less, Icons.expand_less_rounded,
    Icons.keyboard_arrow_down, Icons.keyboard_arrow_down_rounded,
    Icons.chevron_right, Icons.chevron_right_rounded,
  ])
    i: 3.0,
  // 播放的三角实测空 4.5～5（表里写 4），按 4 时左边仍宽 1.5。
  for (final i in const [Icons.play_arrow, Icons.play_arrow_rounded, Icons.play_arrow_outlined]) i: 5.0,
};

/// `.kbd`：高 18，描边，11 号字，`text.tertiary`。字用 `micro` 自己的行高 16 放进 18 的框里上下各 2，
/// 不再用 `height: 1`（那样字会偏下 1）。方向键画成 12 的图标（[MoKeyLabel]）。
class MoKbd extends StatelessWidget {
  const MoKbd(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderDefault),
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: Center(
        widthFactor: 1,
        child: MoKeyLabel(label, style: moMicroCentered.copyWith(color: c.textTertiary), liftLatin: true),
      ),
    );
  }
}

/// 按键的写法（「Ctrl ←」「空格」）：方向键不用字体里的箭头字符（字形矮、画得偏下），换成
/// 12 的图标，和字间距 3。
class MoKeyLabel extends StatelessWidget {
  const MoKeyLabel(this.label, {super.key, required this.style, this.liftLatin = false});

  final String label;
  final TextStyle style;

  /// 11 号小字（快捷键标里）：不含汉字的字往上提 1（[moLiftLatin]）；图标不动。
  final bool liftLatin;

  static const Map<String, IconData> _arrows = {
    '←': Icons.arrow_back_rounded,
    '→': Icons.arrow_forward_rounded,
    '↑': Icons.arrow_upward_rounded,
    '↓': Icons.arrow_downward_rounded,
  };

  @override
  Widget build(BuildContext context) {
    Widget text(String t) {
      final w = Text(t, maxLines: 1, softWrap: false, style: style);
      return liftLatin ? moLiftLatin(t, w) : w;
    }

    if (!_arrows.keys.any(label.contains)) return text(label);
    final parts = <Widget>[];
    final buffer = StringBuffer();
    void flush() {
      final t = buffer.toString().trim();
      buffer.clear();
      if (t.isEmpty) return;
      if (parts.isNotEmpty) parts.add(const SizedBox(width: 3));
      parts.add(text(t));
    }

    for (final ch in label.split('')) {
      final icon = _arrows[ch];
      if (icon == null) {
        buffer.write(ch);
        continue;
      }
      flush();
      if (parts.isNotEmpty) parts.add(const SizedBox(width: 3));
      parts.add(Icon(icon, size: 12, color: style.color));
    }
    flush();
    return Row(mainAxisSize: MainAxisSize.min, children: parts);
  }
}

/// `.tag`：小标签。高 20、圆角 4、11 号字、左右内边距 6。[outline] 是描边的样子（来源类型、
/// 「蜜柑计划收录」），实底的是规格标签（「简体内嵌」「1080」）。字用 `micro` 自己的行高 16 放进 20 的框，
/// 上下各 2（原来实底的是 22 高 12 号字，描边的字偏下 1）。
class MoTag extends StatelessWidget {
  const MoTag(this.label, {super.key, this.outline = false});

  final String label;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3),
      decoration: BoxDecoration(
        color: outline ? null : c.surfaceSunken,
        border: outline ? Border.all(color: c.borderDefault) : null,
        borderRadius: BorderRadius.circular(MoRadius.sm),
      ),
      child: Center(
        widthFactor: 1,
        child: moLiftLatin(
          label,
          Text(label, maxLines: 1, softWrap: false, style: moMicroCentered.copyWith(color: c.textSecondary)),
        ),
      ),
    );
  }
}

/// 不含汉字的小字（「1080」「HEVC」「Ctrl O」）往上提 1：Segoe UI 的数字和字母在 11 号、行高 16 时墨迹比行框
/// 中心低 1，汉字是正中的（量过）。整像素下没法挪半个像素（字会发虚），所以按有没有汉字分开。
Widget moLiftLatin(String label, Widget child) {
  if (RegExp(r'[\u3000-\u9fff\uff00-\uffef]').hasMatch(label)) return child;
  return Transform.translate(offset: const Offset(0, -1), child: child);
}

/// 放进定高小框（快捷键标 18、标签 20）里的 11 号字：用 `micro` 自己的行高 16，行距上下平分，字的墨迹才在框的
/// 正中（原来 `height: 1` 再居中，字偏下 1）。
final TextStyle moMicroCentered = MoText.micro.copyWith(leadingDistribution: TextLeadingDistribution.even);

/// 骨架屏（`.skeleton`）：`skeleton.base` 到 `skeleton.highlight` 的光带，
/// 1.4 秒走一遍。系统要求减少动画时不动。
class MoSkeleton extends StatefulWidget {
  const MoSkeleton({
    super.key,
    this.width,
    this.height,
    this.radius = MoRadius.sm,
    this.aspectRatio,
  });

  final double? width;
  final double? height;
  final double radius;
  final double? aspectRatio;

  @override
  State<MoSkeleton> createState() => _MoSkeletonState();
}

class _MoSkeletonState extends State<MoSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce || TickerMode.valuesOf(context).enabled == false) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    Widget box = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        // 背景 200% 宽、从右往左移，和稿子的 shimmer 一致。
        final t = _controller.value;
        final shift = 2 - 4 * t;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + shift, 0),
              end: Alignment(1 + shift, 0),
              colors: [
                c.skeletonBase,
                c.skeletonHighlight,
                c.skeletonBase,
              ],
              stops: const [0.25, 0.5, 0.75],
              tileMode: TileMode.clamp,
            ),
          ),
        );
      },
    );
    if (widget.aspectRatio != null) {
      box = AspectRatio(aspectRatio: widget.aspectRatio!, child: box);
    }
    return SizedBox(width: widget.width, height: widget.height, child: box);
  }
}

/// 虚线圆角框（拖入文件的 `.drop-overlay`、`.drop-hint`）。
class MoDashedBorder extends StatelessWidget {
  const MoDashedBorder({
    super.key,
    required this.color,
    required this.child,
    this.radius = MoRadius.lg,
    this.strokeWidth = 1,
    this.dash = 6,
    this.gap = 4,
  });

  final Color color;
  final Widget child;
  final double radius;
  final double strokeWidth;
  final double dash;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(
        color: color,
        radius: radius,
        strokeWidth: strokeWidth,
        dash: dash,
        gap: gap,
      ),
      child: child,
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
    required this.dash,
    required this.gap,
  });

  final Color color;
  final double radius;
  final double strokeWidth;
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - strokeWidth,
          size.height - strokeWidth),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// 筛选片：高 28、圆角 6、有边；选中是反色实底（`surface.inverse` 底、
/// `text.inverse` 字）。[count] 跟在名字后面（选中时也用反色）。找番先用，媒体库的筛选以后也用它。
class MoFilterChip extends StatelessWidget {
  const MoFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.note,
    this.trailingIcon,
    this.marked = false,
    this.width,
    this.tooltip,
    this.semanticLabel,
  });

  final String label;
  final bool selected;

  /// [label] 用青字标出来（每日放送那排星期里的「今天」，11-首页）：平时 `accent.text`，选中时（反色实底）
  /// `accent.textOnInverse`。部数、边、底和别的片一样。
  final bool marked;

  final String? tooltip;

  /// 读屏念的；null 时念「名字 部数」。
  final String? semanticLabel;

  /// 定宽（一排宽度一致的筛选片），字居中；null 时按内容宽。
  final double? width;

  /// 字后面的小图标（番剧页「片源」里「第 10 集 ×」的叉）。
  final IconData? trailingIcon;

  /// null 时禁用（变淡、点不动）。
  final VoidCallback? onTap;
  final int? count;

  /// 跟在名字后面的小字，位置和样子同 [count]（「1–100 99%」的百分比）。
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final disabled = onTap == null && !selected;
    final small = note ?? (count == null ? null : '$count');
    return MoPressable(
      onTap: onTap,
      selected: selected,
      tooltip: tooltip,
      semanticLabel: semanticLabel ?? (small == null ? label : '$label $small'),
      focusRadius: MoRadius.md,
      // 给了 [semanticLabel] 时只念它，片里的字不再拼进去。
      builder: (context, state) => ExcludeSemantics(
        excluding: semanticLabel != null,
        child: Opacity(
          opacity: disabled ? 0.4 : 1,
          child: Container(
            height: 28,
            width: width,
            alignment: width == null ? null : Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: width == null ? MoSpace.s5 : 0),
            decoration: BoxDecoration(
              color: selected ? c.surfaceInverse : (state.hovered ? c.stateHover : Colors.transparent),
              border: Border.all(color: selected ? c.surfaceInverse : c.borderDefault),
              borderRadius: BorderRadius.circular(MoRadius.md),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label,
                  style: MoText.bodySm.copyWith(
                      color: selected ? (marked ? c.accentTextOnInverse : c.textInverse) : (marked ? c.accentText : c.textSecondary))),
              if (small != null) ...[
                const SizedBox(width: MoSpace.s3),
                Text(small,
                    style: MoText.num(MoText.caption).copyWith(color: selected ? c.textInverse.withValues(alpha: 0.7) : c.textTertiary)),
              ],
              if (trailingIcon != null) ...[
                const SizedBox(width: MoSpace.s2),
                Icon(trailingIcon, size: MoSize.icon.xs, color: selected ? c.textInverse : c.textSecondary),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
