import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 「关联」卡片的文字。
abstract final class MoRelatedText {
  static const title = '关联';
  static const main = '正篇';
  static const prequels = '前传';
  static const sequels = '后续';
  static const movies = '剧场版';
  static const extras = '番外';
  static const others = '其他';

  /// 显示分组（[MoRelatedItem.group]）的组名。组名里不出现「主线」。
  static String group(String g) => switch (g) {
        moGroupMain => main,
        moGroupPrequel => prequels,
        moGroupSequel => sequels,
        moGroupMovie => movies,
        moGroupExtra => extras,
        _ => others,
      };
  static String showAll(int n) => '显示全部 $n 部';
  static const collapse = '收起';
}

/// 番剧页的「关联」卡片：照来源给的显示分组摆，先后固定是正篇、前传、后续、剧场版、番外、其他
/// （[moRelatedGroupOrder]），没有内容的组不出；组里照给的顺序（开播先后）。每组先显示 5 部（窄窗口 6 部），多的「显示全部
/// N 部」原地展开；「其他」默认收起，每次进页面都是收起的。整张卡片没有内容时不出现。这里不再归类，关系名照 Bangumi。
class MoRelatedCard extends StatefulWidget {
  const MoRelatedCard({
    super.key,
    required this.items,
    required this.posters,
    required this.entryOf,
    required this.onOpen,
    this.compact = false,
  });

  /// 排好的一串，每项带显示分组（[MoBangumiRepository.related]）。
  final List<MoRelatedItem> items;
  final MoDiscoverPosters posters;

  /// 媒体库里的这部番（有没有文件、追番状态）；不在媒体库时 null。
  final MoSeriesEntry? Function(int subjectId) entryOf;
  final ValueChanged<MoRelatedItem> onOpen;

  /// 窄窗口的「关联」页签：卡片占满整列，行按 280 起一列排，每组先显示 6 部。
  final bool compact;

  static const pageSize = 5;
  static const pageSizeCompact = 6;

  @override
  State<MoRelatedCard> createState() => _MoRelatedCardState();
}

class _MoRelatedCardState extends State<MoRelatedCard> {
  final Set<String> _all = {};
  bool _otherOpen = false;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final byGroup = <String, List<MoRelatedItem>>{};
    for (final i in widget.items) {
      if (moRelatedGroupOrder.contains(i.group)) (byGroup[i.group] ??= []).add(i);
    }
    final groups = [
      for (final g in moRelatedGroupOrder)
        if (byGroup[g] case final items? when items.isNotEmpty) (g, MoRelatedText.group(g), items),
    ];
    if (groups.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('mo-related'),
      padding: const EdgeInsets.all(MoSpace.s2),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, (key, title, items)) in groups.indexed) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
              child: Divider(height: 1, thickness: 1, color: c.borderSubtle),
            ),
          _group(context, key, title, items),
        ],
      ]),
    );
  }

  Widget _group(BuildContext context, String key, String title, List<MoRelatedItem> items) {
    final c = context.mo;
    final other = key == moGroupOther;
    // 「番外」「其他」两组的第二行前面写 Bangumi 的关系名。
    final withRelation = key == moGroupExtra || key == moGroupOther;
    final open = !other || _otherOpen;
    final page = widget.compact ? MoRelatedCard.pageSizeCompact : MoRelatedCard.pageSize;
    final all = _all.contains(key);
    final shown = all || items.length <= page ? items : items.take(page).toList();
    final header = other
        ? MoPressable(
            key: const ValueKey('mo-related-others-toggle'),
            onTap: () => setState(() => _otherOpen = !_otherOpen),
            semanticLabel: '${MoRelatedText.others} ${items.length}',
            focusRadius: MoRadius.md,
            builder: (context, state) => Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
              decoration: BoxDecoration(color: state.hovered ? c.stateHover : Colors.transparent, borderRadius: BorderRadius.circular(MoRadius.md)),
              child: Row(children: [
                Text(MoRelatedText.others, style: MoText.caption.copyWith(color: c.textSecondary)),
                const SizedBox(width: MoSpace.s3),
                Text('${items.length}', style: MoText.num(MoText.caption).copyWith(color: c.textSecondary)),
                const Spacer(),
                Icon(_otherOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textSecondary),
              ]),
            ),
          )
        : Container(
            height: 32,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
            child: Text(title, style: MoText.caption.copyWith(color: c.textTertiary)),
          );
    final rows = [for (final it in shown) _row(context, it, withRelation: withRelation)];
    return Column(key: ValueKey('mo-related-$key'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header,
      if (open) ...[
        if (widget.compact)
          LayoutBuilder(builder: (context, box) {
            const gap = MoSpace.s4;
            final cols = ((box.maxWidth + gap) / (280 + gap)).floor().clamp(1, 8);
            final w = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, children: [for (final r in rows) SizedBox(width: w, child: r)]);
          })
        else
          ...rows,
        if (items.length > page)
          Padding(
            // 「显示全部」和标题的左边对齐。
            padding: EdgeInsets.only(left: MoSpace.s4 + 32 + MoSpace.s5 - MoSize.control.paddingSm - 1),
            child: SizedBox(
              height: 32,
              child: Align(
                alignment: Alignment.centerLeft,
                child: MoButton(
                  key: ValueKey('mo-related-$key-all'),
                  label: all ? MoRelatedText.collapse : MoRelatedText.showAll(items.length),
                  // 「收起」带向上的箭头。
                  trailingIcon: all ? Icons.expand_less_rounded : null,
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => setState(() => all ? _all.remove(key) : _all.add(key)),
                ),
              ),
            ),
          ),
      ],
    ]);
  }

  /// 一行一部（最矮 56）：小海报、标题（最多两行，本机有文件的亮、没有的暗）、「TV · 2024 · 12 集」（「番外」「其他」前面加
  /// 关系名「续集 · OVA · 2025」）；媒体库里有标记的行尾写追番状态。整行可以点。
  Widget _row(BuildContext context, MoRelatedItem it, {required bool withRelation}) {
    final c = context.mo;
    final entry = widget.entryOf(it.id);
    final hasFiles = entry?.hasFiles ?? false;
    final collection = entry?.collection ?? MoCollection.none;
    final meta = [
      if (withRelation && it.relation.isNotEmpty) it.relation,
      if (it.platform.isNotEmpty) it.platform,
      if (it.year != null) '${it.year}',
      if (it.eps > 1) '${it.eps} 集',
    ].join(' · ');
    final name = it.displayName;
    return MoPressable(
      key: ValueKey('mo-related-row-${it.id}'),
      onTap: () => widget.onOpen(it),
      tooltip: name,
      semanticLabel: name,
      focusRadius: MoRadius.md,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
        decoration: BoxDecoration(color: state.hovered ? c.stateHover : Colors.transparent, borderRadius: BorderRadius.circular(MoRadius.md)),
        child: Row(children: [
          SizedBox(
            width: 32,
            height: 45,
            child: MoDiscoverPoster(url: it.imageUrl, title: name, posters: widget.posters, subjectId: it.id, radius: MoRadius.sm, showTitle: false),
          ),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(name,
                  key: ValueKey('mo-related-title-${it.id}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.bodySm.copyWith(color: hasFiles ? c.textPrimary : c.textTertiary)),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
              ],
            ]),
          ),
          if (collection != MoCollection.none) ...[
            const SizedBox(width: MoSpace.s5),
            IntrinsicWidth(child: MoTag(moCollectionLabel(collection), key: ValueKey('mo-related-tag-${it.id}'))),
          ],
        ]),
      ),
    );
  }
}
