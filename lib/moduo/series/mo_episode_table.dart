import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelectClaim, MoSelectable;
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart' show MoMenuButtonItem, moMoreButton;
import 'package:nipaplay/moduo/series/mo_episode_panel.dart' show MoEpisodePanelText;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 番剧页「章节」里的那张表：章节、标题、放送日期（左列够宽时）、看完情况、行尾的键。
///
/// 选中和上面的方块是同一个：点一行就是选中那一块，反过来也一样。
class MoEpisodeTable extends StatelessWidget {
  const MoEpisodeTable({
    super.key,
    required this.cells,
    required this.now,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onPlay,
    required this.onFind,
    required this.onView,
    required this.onMark,
    required this.isDown,
    this.revealed,
  });

  final List<MoEpisodeCell> cells;
  final DateTime now;

  /// 选中的那一集（[MoEpisodeCell.key]）。
  final String? selected;

  /// 用方向键移到的那一行：滚到看得见。
  final String? revealed;
  final ValueChanged<MoEpisodeCell> onSelect;

  /// 双击。
  final ValueChanged<MoEpisodeCell> onOpen;
  final ValueChanged<MoEpisodeCell> onPlay;
  final ValueChanged<MoEpisodeCell> onFind;
  final ValueChanged<MoEpisodeCell> onView;
  final void Function(MoEpisodeCell cell, bool watched) onMark;

  /// 这一集的文件所在的来源现在连不上。
  final bool Function(MoEpisodeCell cell) isDown;

  static const colEp = '章节';
  static const colTitle = '标题';
  static const colAir = '放送日期';
  static const colState = '看完情况';
  static String play(String label) => label.startsWith('SP') ? '播放 $label' : '播放 第 $label 集';

  static const double _numWidth = 32;
  static const double _airWidth = 112;
  static const double _stateWidth = 96;
  static const double _actionWidth = 84;

  /// 放送日期：今年「10 月 4 日」，往年带年份。
  static String airDate(DateTime d, DateTime now) => '${d.year == now.year ? '' : '${d.year} 年 '}${d.month} 月 ${d.day} 日';

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return LayoutBuilder(builder: (context, box) {
      final showAir = box.maxWidth >= 760;
      return Container(
        key: const ValueKey('mo-series-chapters'),
        decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          _header(context, showAir),
          for (final (i, x) in cells.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
            MoRevealOnce(active: revealed == x.key, child: _row(context, x, showAir: showAir)),
          ],
        ]),
      );
    });
  }

  Widget _header(BuildContext context, bool showAir) {
    final c = context.mo;
    final st = MoText.caption.copyWith(color: c.textTertiary);
    // 列标题一格自己一个无障碍节点（读屏一格一格读，不和整张卡片并成一句）。
    Widget head(String t) => Semantics(container: true, child: Text(t, maxLines: 1, softWrap: false, style: st));
    return Container(
      key: const ValueKey('mo-series-ep-header'),
      height: 32,
      padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Row(children: [
        SizedBox(key: const ValueKey('mo-series-col-ep'), width: _numWidth, child: head(colEp)),
        const SizedBox(width: MoSpace.s5),
        Expanded(key: const ValueKey('mo-series-col-title'), child: head(colTitle)),
        if (showAir) ...[
          const SizedBox(width: MoSpace.s5),
          SizedBox(key: const ValueKey('mo-series-col-air'), width: _airWidth, child: head(colAir)),
        ],
        const SizedBox(width: MoSpace.s5),
        SizedBox(key: const ValueKey('mo-series-col-state'), width: _stateWidth, child: head(colState)),
        const SizedBox(width: MoSpace.s5 + _actionWidth),
      ]),
    );
  }

  Widget _state(BuildContext context, MoEpisodeCell x, {required bool showAir}) {
    final c = context.mo;
    final st = MoText.num(MoText.caption);
    final text = MoEpText.stateOf(x);
    switch (x.state) {
      case MoEpState.watched || MoEpState.gone:
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_rounded, size: MoSize.icon.xs, color: c.textTertiary),
          const SizedBox(width: MoSpace.s2),
          Text(text, style: st.copyWith(color: c.textTertiary)),
        ]);
      case MoEpState.unwatched:
        if (!x.isNew) return const SizedBox.shrink();
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: c.accentDefault, shape: BoxShape.circle)),
          const SizedBox(width: MoSpace.s2),
          Text(text, style: st.copyWith(color: c.accentText)),
        ]);
      case MoEpState.pending:
        // 日期有自己的一列时，这里照旧写状态。
        return Text(!x.aired && !showAir && x.airdate != null ? airDate(x.airdate!, now) : text, style: st.copyWith(color: c.textTertiary));
      default:
        return Text(text,
            style: st.copyWith(
                color: switch (x.state) {
              MoEpState.error => c.statusDanger,
              MoEpState.missing => c.textTertiary,
              _ => c.textSecondary,
            }));
    }
  }

  Widget _row(BuildContext context, MoEpisodeCell x, {required bool showAir}) {
    final c = context.mo;
    final id = x.label;
    final has = x.state.hasFile;
    final down = x.files.isNotEmpty && isDown(x);
    final partial = x.state == MoEpState.partial;
    final soon = x.state == MoEpState.pending && !x.aired;
    final nameColor = !has || down ? c.textTertiary : (x.state == MoEpState.watched ? c.textSecondary : c.textPrimary);
    final Widget? action = switch (x.state) {
      MoEpState.watched || MoEpState.partial || MoEpState.unwatched => MoIconButton(
          icon: Icons.play_arrow_rounded, tooltip: play(id), small: true, onTap: down || x.files.isEmpty ? null : () => onPlay(x)),
      MoEpState.loading || MoEpState.error => _key('view', id, MoEpisodePanelText.view, () => onView(x)),
      MoEpState.pending when !x.aired => null,
      _ => _key('find', id, MoEpisodePanelText.find, () => onFind(x)),
    };
    final isSelected = selected == x.key;
    return MoSelectable(
      key: ValueKey('mo-series-ep-$id'),
      selected: isSelected,
      onSelect: ({required ctrl, required shift}) => onSelect(x),
      onOpen: () => onOpen(x),
      semanticLabel: MoEpText.hint(x, now: now),
      semanticButton: true,
      builder: (context, hovered) => Opacity(
        opacity: soon ? 0.6 : 1,
        child: Container(
          height: 40,
          color: isSelected ? c.stateSelected : (!partial && hovered ? c.stateHover : Colors.transparent),
          // 撑满 40 高，一行里的字和行尾的键都上下居中。
          child: Stack(fit: StackFit.expand, children: [
            if (partial)
              Positioned.fill(
                child: FractionallySizedBox(
                  key: ValueKey('mo-series-ep-progress-$id'),
                  alignment: Alignment.centerLeft,
                  widthFactor: x.seen,
                  child: ColoredBox(color: c.episodeSeen.withValues(alpha: 0.4)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s4),
              child: Row(children: [
                // 集号、标题、放送日期、看完情况按基线对齐。
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    ExcludeSemantics(
                      child: SizedBox(
                        key: ValueKey('mo-series-ep-num-$id'),
                        width: _numWidth,
                        child: Text(x.special ? id : id.padLeft(2, '0'),
                            maxLines: 1, softWrap: false, style: MoText.num(MoText.bodySm).copyWith(color: partial ? c.textSecondary : c.textTertiary)),
                      ),
                    ),
                    const SizedBox(width: MoSpace.s5),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(x.title.isEmpty ? MoEpText.episode(id) : x.title,
                            key: ValueKey('mo-series-ep-title-$id'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MoText.bodySm.copyWith(color: nameColor)),
                      ),
                    ),
                    if (showAir) ...[
                      const SizedBox(width: MoSpace.s5),
                      SizedBox(
                        width: _airWidth,
                        child: ExcludeSemantics(
                          child: Text(x.airdate == null ? '' : airDate(x.airdate!, now),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                        ),
                      ),
                    ],
                    const SizedBox(width: MoSpace.s5),
                    SizedBox(
                      key: ValueKey('mo-series-ep-state-$id'),
                      width: _stateWidth,
                      // heightFactor 1：这一格只和自己的内容一样高。不加的话它撑满整行，看完情况是空的时候没有基线，同一行的文字就贴到顶上去了。
                      child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: ExcludeSemantics(child: _state(context, x, showAir: showAir))),
                    ),
                  ]),
                ),
                const SizedBox(width: MoSpace.s5),
                SizedBox(
                  width: _actionWidth,
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    // 行里的键按下不改选中（MoSelectClaim）。
                    if (action != null) Flexible(child: MoSelectClaim(child: action)),
                    const SizedBox(width: MoSpace.s1),
                    // 放送了的（或者已经有文件的）才有「…」。
                    SizedBox(
                      width: 28,
                      child: x.chapterId == null || soon
                          ? null
                          : MoSelectClaim(
                              child: moMoreButton([
                                MoMenuButtonItem(x.watched ? MoEpisodePanelText.markUnwatched : MoEpisodePanelText.markWatched, () => onMark(x, !x.watched),
                                    key: 'mo-series-ep-mark-$id'),
                              ], key: ValueKey('mo-series-ep-more-$id')),
                            ),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static Widget _key(String name, String id, String label, VoidCallback onTap) =>
      MoButton(key: ValueKey('mo-series-ep-$name-$id'), label: label, kind: MoButtonKind.ghost, small: true, onTap: onTap);
}

/// [active] 变成 true 的那一下把自己滚到看得见（方向键移到屏幕外面的那一项）。
class MoRevealOnce extends StatefulWidget {
  const MoRevealOnce({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<MoRevealOnce> createState() => _MoRevealOnceState();
}

class _MoRevealOnceState extends State<MoRevealOnce> {
  @override
  void didUpdateWidget(MoRevealOnce old) {
    super.didUpdateWidget(old);
    if (!widget.active || old.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 已经看得见时两句都不动。
      Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
