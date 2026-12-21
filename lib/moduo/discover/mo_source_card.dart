import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_source_board.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart' show moGroupParts;
import 'package:nipaplay/moduo/media/mo_release_name.dart' show moFormatEpisodeNumber;
import 'package:nipaplay/moduo/series/mo_episode_grid.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 「片源」里的方块怎么排：照这一栏的宽度和集数算，各张卡片一样。
@immutable
class MoSourceLayout {
  const MoSourceLayout({required this.dense, required this.size, required this.columns, required this.page});

  /// [width] 是卡片的宽，[count] 是最长的一排有几集。
  factory MoSourceLayout.of(double width, int count) {
    final dense = count > moEpDenseOver;
    final size = dense ? MoEpTileSize.dense : MoEpTileSize.source;
    final room = width - 2 - _left - _right - (dense ? 0 : nameWidth);
    final most = dense ? (room >= MoEpTileSize.dense.rowWidth(20) ? 20 : 10) : 13;
    return MoSourceLayout(dense: dense, size: size, columns: size.fit(room, most), page: dense ? most : count);
  }

  /// 超过 52 集：小块，一排 20 块，翻页；组名挪到第一行。
  final bool dense;
  final MoEpTileSize size;

  /// 一排几块。
  final int columns;

  /// 一页几集。
  final int page;

  /// 组名那一栏的宽，连右边那条线。
  static const double nameWidth = 148;
  static const double _left = MoSpace.s6;
  static const double _right = MoSpace.s5;
  static const EdgeInsets row = EdgeInsets.fromLTRB(_left, MoSpace.s4, _right, MoSpace.s5);
  static const EdgeInsets strip = EdgeInsets.fromLTRB(_left, MoSpace.s4, _right, MoSpace.s4);
}

/// 一个字幕组一张卡片：组名和来源在左边一栏；长番时在第一行。
class MoSourceCard extends StatelessWidget {
  const MoSourceCard({super.key, required this.group, required this.sources, required this.layout, required this.rows});
  final MoVersionGroup group;
  final List<String> sources;
  final MoSourceLayout layout;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, r) in rows.indexed) ...[
        if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
        r,
      ],
    ]);
    const name = MoSourceLayout.nameWidth;
    return Container(
      margin: const EdgeInsets.only(top: MoSpace.s5),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoRadius.lg),
        child: layout.dense
            ? body
            : Stack(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: name,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(MoSpace.s6, 11, MoSpace.s5, 11),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        MoSourceGroupName(group.name),
                        const SizedBox(height: 1),
                        MoSourceSites(group: group, sources: sources),
                      ]),
                    ),
                  ),
                  Expanded(child: body),
                ]),
                Positioned(left: name - 1, top: 0, bottom: 0, width: 1, child: ColoredBox(color: c.borderSubtle)),
              ]),
      ),
    );
  }
}

/// 组名。联名（「喵萌奶茶屋 & LoliHouse」）一个组一行，「&」跟在前一个组后面，一行放不下就省略；[oneLine] 时写成一行。
/// 省略了的停上去写全名。
class MoSourceGroupName extends StatelessWidget {
  const MoSourceGroupName(this.name, {super.key, this.oneLine = false});
  final String name;
  final bool oneLine;

  @override
  Widget build(BuildContext context) {
    final style = MoText.titleSm.copyWith(color: context.mo.textPrimary, fontWeight: MoFont.bold, height: 24 / 15);
    if (oneLine) return MoOneLine(name, style: style);
    final parts = moGroupParts(name);
    if (parts.length < 2) return Text(name, style: style);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, p) in parts.indexed) MoOneLine(i < parts.length - 1 ? '$p &' : p, style: style, tip: name),
    ]);
  }
}

/// 组名下面一行灰字：这个组的发布来自哪几个站，站名之间空 8。
class MoSourceSites extends StatelessWidget {
  const MoSourceSites({super.key, required this.group, required this.sources});
  final MoVersionGroup group;
  final List<String> sources;

  @override
  Widget build(BuildContext context) => Wrap(key: ValueKey('mo-ver-src-${group.id}'), spacing: MoSpace.s4, children: [
        for (final s in sources) Text(s, style: MoText.caption.copyWith(color: context.mo.textTertiary, height: 18 / 12)),
      ]);
}

/// 一个版本一排：上面一行规格标签和键，下面是方块，规格一样的合集跟在最后；选中了就在下面出 [strip]。
class MoSourceRowView extends StatefulWidget {
  const MoSourceRowView({
    super.key,
    required this.row,
    required this.layout,
    required this.specs,
    required this.actions,
    required this.focusNode,
    required this.hintOf,
    required this.selected,
    required this.current,
    required this.onSelect,
    required this.onMove,
    required this.onEdge,
    this.head,
    this.strip,
  });

  final MoSourceRow row;
  final MoSourceLayout layout;
  final List<String> specs;
  final List<Widget> actions;
  final FocusNode focusNode;
  final String Function(MoSourceTile t) hintOf;
  final Set<String> selected;
  final String? current;
  final void Function(MoSourceTile t, {required bool ctrl, required bool shift}) onSelect;

  /// 方向键走到 [key]。
  final void Function(String key, {required bool shift}) onMove;

  /// 上下键走出这一排。
  final void Function({required bool down, int? column}) onEdge;

  /// 长番：组名和来源放在第一行最前面。
  final Widget? head;
  final Widget? strip;

  @override
  State<MoSourceRowView> createState() => _MoSourceRowViewState();
}

class _MoSourceRowViewState extends State<MoSourceRowView> {
  /// 画过的方块。下载的进度一秒变一次，一页几百块里变的只有一两块：样子没变的沿用同一个控件，不重建。
  final Map<String, (Object, Widget)> _tiles = {};

  void _select(String key, {required bool ctrl, required bool shift}) {
    for (final t in widget.row.all) {
      if (t.key == key) return widget.onSelect(t, ctrl: ctrl, shift: shift);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MoSourceRowView(:row, :layout, :specs, :actions, :focusNode, :hintOf, :selected, :current, :onMove, :onEdge, :head, :strip) = widget;
    final c = context.mo;
    final size = layout.size;
    Widget draw(MoSourceTile t, {required String hint, required bool on, required bool focused}) {
      final wide = t.batch || t.label.length > 4;
      if (t.state == MoSourceState.none) {
        return Tooltip(
          message: hint,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 400),
          child: Semantics(
            label: hint,
            child: ExcludeSemantics(child: MoEpTile(label: t.label, look: t.look, size: size, wide: wide)),
          ),
        );
      }
      return MoEpTileButton(
        key: ValueKey('mo-ver-tile-${row.key}-${t.key}'),
        hint: hint,
        selected: on,
        onSelect: ({required ctrl, required shift}) => _select(t.key, ctrl: ctrl, shift: shift),
        tile: (hovered) => MoEpTile(
          label: t.label,
          look: t.look,
          size: size,
          fill: t.fill,
          live: t.live,
          wide: wide,
          ring: on,
          focused: focused,
          hovered: hovered && !on,
        ),
      );
    }

    Widget tile(MoSourceTile t) {
      final hint = hintOf(t);
      final on = selected.contains(t.key);
      final focused = on && t.key == current && focusNode.hasFocus && MoFocusVisible.keyboard.value;
      final look = (t.label, t.look, t.fill, t.live, hint, on, focused, size);
      final had = _tiles[t.key];
      if (had != null && had.$1 == look) return had.$2;
      final made = draw(t, hint: hint, on: on, focused: focused);
      _tiles[t.key] = (look, made);
      return made;
    }

    Widget line(Iterable<MoSourceTile> list) => Wrap(spacing: size.gap, runSpacing: size.gap, children: [for (final t in list) tile(t)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: MoSourceLayout.row,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 28),
            child: Row(children: [
              Expanded(
                child: head == null
                    ? Wrap(spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [for (final t in specs) IntrinsicWidth(child: MoTag(t))])
                    : Row(children: [
                        Flexible(child: head),
                        const SizedBox(width: MoSpace.s4),
                        for (final t in specs) Padding(padding: const EdgeInsets.only(right: MoSpace.s3), child: MoTag(t)),
                      ]),
              ),
              for (final a in actions) ...[const SizedBox(width: MoSpace.s4), a],
            ]),
          ),
          const SizedBox(height: MoSpace.s3),
          MoEpGridKeys(
            focusNode: focusNode,
            order: [for (final t in row.all) t.key],
            current: current,
            columns: layout.columns,
            onMove: onMove,
            onOpen: (_) {},
            onEdge: onEdge,
            child: SizedBox(
              width: size.rowWidth(layout.columns),
              child: ListenableBuilder(
                listenable: Listenable.merge([focusNode, MoFocusVisible.keyboard]),
                // 长番的合集不跟着翻页，放在下一排。
                builder: (context, _) => layout.dense && row.tiles.isNotEmpty && row.batches.isNotEmpty
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [line(row.tiles), SizedBox(height: size.gap), line(row.batches)])
                    : line(row.all),
              ),
            ),
          ),
        ]),
      ),
      if (strip != null)
        Container(
          key: const ValueKey('mo-ver-pick'),
          decoration: BoxDecoration(color: c.surfaceSunken, border: Border(top: BorderSide(color: c.borderSubtle))),
          padding: MoSourceLayout.strip,
          child: strip,
        ),
    ]);
  }
}

/// 选中以后下面那一条：标题一行，灰字一行，右边是键。
class MoSourceStrip extends StatelessWidget {
  const MoSourceStrip({super.key, this.title, this.version, required this.meta, required this.action});
  final String? title;

  /// 修正版号（「v2」）。
  final int? version;
  final Widget meta;
  final List<Widget> action;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (title != null) Text(title!, key: const ValueKey('mo-ver-pick-title'), style: MoText.bodySm.copyWith(color: c.textPrimary)),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Row(children: [
          if (version != null && version! > 1) ...[MoTag('v$version'), const SizedBox(width: MoSpace.s3)],
          Expanded(child: meta),
          for (final a in action) ...[const SizedBox(width: MoSpace.s4), a],
        ]),
      ),
    ]);
  }
}

/// 一页的名字：「1131–1150」。
String moSourcePageLabel(List<double> numbers) => numbers.isEmpty
    ? ''
    : numbers.length == 1
        ? moFormatEpisodeNumber(numbers.single)
        : '${moFormatEpisodeNumber(numbers.first)}–${moFormatEpisodeNumber(numbers.last)}';

/// 集号分页：每页 [size] 集，从最后往前分，最新的 [size] 集总在同一页里。
List<List<double>> moSourcePages(List<double> numbers, int size) {
  final head = numbers.length % size;
  return [
    if (head > 0 || numbers.isEmpty) numbers.sublist(0, head),
    for (var i = head; i < numbers.length; i += size) numbers.sublist(i, i + size),
  ];
}
