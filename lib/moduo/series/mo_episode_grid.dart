import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelectable;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart' show moMenuItemStyle, moMenuItemTheme;
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

// 番剧页上单集方块的排法：一排几块、分段、翻页、图例、方向键。「剧集」和「片源」共用。

/// 超过这么多集换小块、分段。
const int moEpDenseOver = 52;

/// 一段是连着的几集：按集号分，每排开头是 1、21、41……。SP 跟在最后一段后面。
class MoEpSegment {
  const MoEpSegment({required this.from, required this.to, required this.cells});

  /// 这一段按号该有的头尾；写出来按里面真有的（「1101–1150」）。
  final int from;
  final int to;
  final List<MoEpisodeCell> cells;

  String get label {
    final mains = [for (final c in cells) if (!c.special) c];
    if (mains.isEmpty) return '$from–$to';
    if (mains.length == 1) return mains.single.label;
    return '${mains.first.label}–${mains.last.label}';
  }

  /// 满了、算不出来的不写。
  String? get percent {
    final p = moEpPercent(cells);
    return p == null || p >= 100 ? null : '$p%';
  }
}

/// 把 [cells] 按集号分成 [size] 集一段；一集都没有的段不要。
List<MoEpSegment> moEpSegments(List<MoEpisodeCell> cells, int size) {
  final by = <int, List<MoEpisodeCell>>{};
  final specials = <MoEpisodeCell>[];
  for (final c in cells) {
    if (c.special) {
      specials.add(c);
    } else {
      final i = c.number <= 0 ? 0 : (c.number.ceil() - 1) ~/ size;
      (by[i] ??= []).add(c);
    }
  }
  final keys = by.keys.toList()..sort();
  if (keys.isEmpty) return specials.isEmpty ? const [] : [MoEpSegment(from: 1, to: size, cells: specials)];
  return [
    for (final k in keys) MoEpSegment(from: k * size + 1, to: (k + 1) * size, cells: [...by[k]!, if (k == keys.last) ...specials]),
  ];
}

// ==================================================================== 一块

/// 能选中的一块：左键按下就选中，按两下打开；停一会儿出那一句。
class MoEpTileButton extends StatelessWidget {
  const MoEpTileButton({
    super.key,
    required this.tile,
    required this.hint,
    required this.selected,
    required this.onSelect,
    this.onOpen,
  });

  final Widget Function(bool hovered) tile;
  final String hint;
  final bool selected;
  final void Function({required bool ctrl, required bool shift}) onSelect;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: hint,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 400),
        child: MoSelectable(
          selected: selected,
          semanticLabel: hint,
          semanticButton: true,
          onSelect: onSelect,
          onOpen: onOpen ?? () {},
          builder: (context, hovered) => MouseRegion(cursor: SystemMouseCursors.click, child: ExcludeSemantics(child: tile(hovered))),
        ),
      );
}

// ==================================================================== 方向键

/// 方块的方向键：四向移动，左右到头接上一排、下一排，`Home`、`End` 到头尾，回车打开。移到哪一块就选中哪一块。
/// 走到头尾再按，交给 [onEdge]（接着走到前一段、后一段）。
class MoEpGridKeys extends StatelessWidget {
  const MoEpGridKeys({
    super.key,
    required this.focusNode,
    required this.order,
    required this.current,
    required this.columns,
    required this.onMove,
    required this.onOpen,
    required this.child,
    this.onEdge,
  });

  final FocusNode focusNode;
  final List<String> order;
  final String? current;
  final int columns;
  final void Function(String key, {required bool shift}) onMove;
  final ValueChanged<String> onOpen;

  /// [down]：往后走出去的（下一段），不然是往前；[column]：上下键走出去的时候在第几列，左右键时 null。
  final void Function({required bool down, int? column})? onEdge;
  final Widget child;

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (order.isEmpty) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) return KeyEventResult.ignored;
    final at = current == null ? -1 : order.indexOf(current!);
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (at < 0) return KeyEventResult.ignored;
      onOpen(order[at]);
      return KeyEventResult.handled;
    }
    void go(int to) => onMove(order[to], shift: keys.isShiftPressed);
    if (k == LogicalKeyboardKey.home) {
      go(0);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.end) {
      go(order.length - 1);
      return KeyEventResult.handled;
    }
    final vertical = k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown;
    final delta = switch (k) {
      LogicalKeyboardKey.arrowRight => columns > 1 ? 1 : 0,
      LogicalKeyboardKey.arrowLeft => columns > 1 ? -1 : 0,
      LogicalKeyboardKey.arrowDown => columns,
      LogicalKeyboardKey.arrowUp => -columns,
      _ => null,
    };
    if (delta == null || delta == 0) return KeyEventResult.ignored;
    if (at < 0) {
      go(0);
      return KeyEventResult.handled;
    }
    final to = at + delta;
    if (to >= 0 && to < order.length) {
      go(to);
    } else if (vertical && delta > 0 && at ~/ columns < (order.length - 1) ~/ columns) {
      // 下面那一排短一些：停在它的最后一块。
      go(order.length - 1);
    } else if (onEdge != null) {
      onEdge!(down: delta > 0, column: vertical ? at % columns : null);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: focusNode, onKeyEvent: _key, child: child);
}

/// 走到另一段时停在哪一块：往后走停在头一排，往前走停在最后一排；上下键走的保持在同一列。
int moEpEnterAt(int length, int columns, {required bool down, int? column}) {
  if (length == 0) return 0;
  if (down) return (column ?? 0).clamp(0, length - 1);
  if (column == null) return length - 1;
  final head = (length - 1) ~/ columns * columns;
  return (head + column).clamp(0, length - 1);
}

// ==================================================================== 图例

abstract final class MoEpLegendText {
  static const unwatched = '未看';
  static const partial = '看到一半';
  static const watched = '看完';
  static const loading = '下载中';
  static const error = '出错';
}

/// 方块下面那一行：只列出现了的几种；全是看完的就没有（null）。先是和看有关的，隔开一点是没有文件、在下的。
List<({List<(MoEpLook, double, String)> items})>? moEpLegendOf(Iterable<MoEpisodeCell> cells) {
  final has = {for (final c in cells) c.state};
  if (has.isEmpty || (has.length == 1 && has.single == MoEpState.watched)) return null;
  final seen = [
    if (has.contains(MoEpState.unwatched)) (MoEpLook.have, 0.0, MoEpLegendText.unwatched),
    if (has.contains(MoEpState.partial)) (MoEpLook.have, 0.52, MoEpLegendText.partial),
    if (has.contains(MoEpState.watched)) (MoEpLook.have, 1.0, MoEpLegendText.watched),
    if (has.contains(MoEpState.gone)) (MoEpLook.gone, 1.0, MoEpText.gone),
  ];
  final rest = [
    if (has.contains(MoEpState.missing)) (MoEpLook.empty, 0.0, MoEpText.missing),
    if (has.contains(MoEpState.loading)) (MoEpLook.loading, 0.45, MoEpLegendText.loading),
    if (has.contains(MoEpState.error)) (MoEpLook.error, 0.0, MoEpLegendText.error),
    if (has.contains(MoEpState.pending)) (MoEpLook.pending, 0.0, MoEpText.pending),
  ];
  return [if (seen.isNotEmpty) (items: seen), if (rest.isNotEmpty) (items: rest)];
}

class MoEpLegend extends StatelessWidget {
  const MoEpLegend({super.key, required this.groups});
  final List<({List<(MoEpLook, double, String)> items})> groups;

  @override
  Widget build(BuildContext context) {
    final st = MoText.caption.copyWith(color: context.mo.textTertiary);
    Widget one((MoEpLook, double, String) x) => Row(mainAxisSize: MainAxisSize.min, children: [
          ExcludeSemantics(child: MoEpTile(label: '', look: x.$1, fill: x.$2, size: MoEpTileSize.legend)),
          const SizedBox(width: MoSpace.s3),
          Text(x.$3, style: st),
        ]);
    return Wrap(spacing: MoSpace.s6, runSpacing: MoSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final (i, g) in groups.indexed)
        for (final (j, x) in g.items.indexed)
          i > 0 && j == 0 ? Padding(padding: const EdgeInsets.only(left: MoSpace.s4), child: one(x)) : one(x),
    ]);
  }
}

// ==================================================================== 分段

/// 六段以内的分段：一排筛选片，名字后面灰字写这一段的百分比，满了不写。
class MoEpSegmentChips extends StatelessWidget {
  const MoEpSegmentChips({super.key, required this.segments, required this.index, required this.onPick});
  final List<MoEpSegment> segments;
  final int index;
  final ValueChanged<int> onPick;

  /// 多于这么多段换成下拉。
  static const int max = 6;

  @override
  Widget build(BuildContext context) => Wrap(spacing: MoSpace.s4, runSpacing: MoSpace.s3, children: [
        for (final (i, s) in segments.indexed)
          MoFilterChip(
            key: ValueKey('mo-ep-segment-$i'),
            label: s.label,
            note: s.percent,
            selected: i == index,
            onTap: () => onPick(i),
          ),
      ]);
}

/// 段多的时候：下拉加左右箭头「‹ 1101–1150 ›」。点开下拉，每一段右边写着各自的 [hints]。
class MoEpPager extends StatefulWidget {
  const MoEpPager({super.key, required this.labels, required this.index, required this.onPick, this.hints = const []});
  final List<String> labels;
  final List<String?> hints;
  final int index;
  final ValueChanged<int> onPick;

  static const previous = '前一段';
  static const next = '后一段';

  @override
  State<MoEpPager> createState() => _MoEpPagerState();
}

class _MoEpPagerState extends State<MoEpPager> {
  final MoMenuFocus _focus = MoMenuFocus();
  final GlobalKey _current = GlobalKey();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final w = widget;
    const width = 168.0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      MoIconButton(
          key: const ValueKey('mo-ep-pager-prev'),
          icon: Icons.chevron_left_rounded,
          small: true,
          tooltip: MoEpPager.previous,
          onTap: w.index > 0 ? () => w.onPick(w.index - 1) : null),
      const SizedBox(width: MoSpace.s1),
      MenuAnchor(
        onClose: () {
          _focus.onClose();
          if (mounted) setState(() {});
        },
        onOpen: () {
          setState(() {});
          // 段很多时打开就看得到现在这一段。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final ctx = _current.currentContext;
            if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5);
          });
        },
        alignmentOffset: const Offset(0, MoSpace.s2),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(0),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(MoSpace.s2)),
          maximumSize: const WidgetStatePropertyAll(Size(double.infinity, 320)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault))),
        ),
        menuChildren: [
          _focus.wrap([
            for (final (i, label) in w.labels.indexed)
              KeyedSubtree(
                key: i == w.index ? _current : null,
                child: moMenuItemTheme(
                  context,
                  MenuItemButton(
                    key: ValueKey('mo-ep-pager-$i'),
                    onPressed: () => w.onPick(i),
                    style: moMenuItemStyle(context, minWidth: width - MoSpace.s2 * 2 - 2),
                    leadingIcon: SizedBox(
                        width: MoSize.icon.sm, child: i == w.index ? Icon(Icons.check_rounded, size: MoSize.icon.sm, color: c.accentDefault) : null),
                    trailingIcon: i >= w.hints.length || w.hints[i] == null
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(left: MoSpace.s6),
                            child: Text(w.hints[i]!, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary))),
                    child: Text(label, style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary)),
                  ),
                ),
              ),
          ]),
        ],
        builder: (context, controller, _) => MoPressable(
          key: const ValueKey('mo-ep-pager'),
          focusNode: _focus.button,
          semanticLabel: w.labels[w.index],
          onTap: () => controller.isOpen ? controller.close() : controller.open(),
          builder: (context, state) => ExcludeSemantics(
            child: Container(
              height: 28,
              padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s3),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                border: Border.all(color: state.hovered || controller.isOpen ? c.borderStrong : c.borderDefault),
                borderRadius: BorderRadius.circular(MoRadius.md),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(w.labels[w.index], style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary)),
                const SizedBox(width: MoSpace.s3),
                Icon(Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textSecondary),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(width: MoSpace.s1),
      MoIconButton(
          key: const ValueKey('mo-ep-pager-next'),
          icon: Icons.chevron_right_rounded,
          small: true,
          tooltip: MoEpPager.next,
          onTap: w.index + 1 < w.labels.length ? () => w.onPick(w.index + 1) : null),
    ]);
  }
}
