import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart' show MoNewTag;
import 'package:nipaplay/moduo/library/mo_new_episode_dots.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart' show moContentPaddingX;
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';

/// 分组页的文字。
abstract final class MoGroupPageText {
  static String count(int n) => '$n 部';
  static String seenTo(int ep) => '看到第 $ep 集';
  static String total(int eps) => '共 $eps 集';
  static const done = '已看完';
}

/// 右栏 · 一个分组的全部：中栏点分组名进来。页头「在看  5 部」照概览的页头，
/// 下面海报格子照概览的海报卡（2:3，最窄 128、间距 20），一组的全部都列，
/// 不分页、没有「显示全部」；顺序和中栏这一组里的一样。点卡片打开番剧页。
class MoLibraryGroupPage extends StatelessWidget {
  const MoLibraryGroupPage({super.key, required this.group, required this.onOpen});

  final MoSeriesGroup group;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final px = moContentPaddingX(context);
    // 海报卡最窄 128、间距 20
    const min = 128.0;
    const gap = 20.0;
    return ListView(
      key: ValueKey('mo-lib-group-page-${group.key}'),
      padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Flexible(child: Text(group.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.titleLg.copyWith(color: c.textPrimary))),
          const SizedBox(width: MoSpace.s5),
          Text(MoGroupPageText.count(group.entries.length),
              key: const ValueKey('mo-lib-group-page-count'), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
        ]),
        const SizedBox(height: MoSpace.s7),
        LayoutBuilder(builder: (context, box) {
          final cols = ((box.maxWidth + gap) / (min + gap)).floor().clamp(1, 1000);
          final w = (box.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(spacing: gap, runSpacing: MoSpace.s7, children: [
            for (final e in group.entries) SizedBox(width: w, child: _MoGroupPoster(entry: e, onTap: () => onOpen(e.subjectId))),
          ]);
        }),
      ],
    );
  }
}

/// 一张海报卡：海报（没有时写番名的字卡），番名，「看到第 7 集 · 共 12 集」（没看过「共 12 集」，看完「已看完 · 共 12 集」），
/// 左上角「新 N」（订阅的新一集下完入了库，和中栏的红点同一个来源；N 是看到的那一集之后本机有的集数）。
class _MoGroupPoster extends StatelessWidget {
  const _MoGroupPoster({required this.entry, required this.onTap});
  final MoSeriesEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final done = entry.eps > 0 && entry.epStatus >= entry.eps;
    final meta = [
      if (done) MoGroupPageText.done else if (entry.epStatus > 0) MoGroupPageText.seenTo(entry.epStatus),
      if (entry.eps > 0) MoGroupPageText.total(entry.eps),
    ].join(' · ');
    final fresh = MoNewEpisodeDots.instance.has(entry.subjectId)
        ? entry.fileEpisodes.where((ep) => ep > entry.epStatus).length
        : 0;
    return MoPressable(
      key: ValueKey('mo-lib-group-card-${entry.subjectId}'),
      onTap: onTap,
      tooltip: entry.name,
      semanticLabel: entry.name,
      builder: (context, state) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MoRadius.md),
            child: Stack(fit: StackFit.expand, children: [
              Container(
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  border: Border.all(color: c.borderSubtle),
                  borderRadius: BorderRadius.circular(MoRadius.md),
                ),
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
                alignment: Alignment.center,
                child: Text(entry.name,
                    maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
              ),
              if (entry.posterPath != null)
                Image.file(File(entry.posterPath!), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              if (state.hovered) ColoredBox(color: Colors.black.withValues(alpha: 0.2)),
              if (fresh > 0)
                Positioned(left: MoSpace.s3, top: MoSpace.s3, child: MoNewTag(fresh, key: ValueKey('mo-lib-group-new-${entry.subjectId}'))),
            ]),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
        if (meta.isNotEmpty)
          Text(meta,
              key: ValueKey('mo-lib-group-meta-${entry.subjectId}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ]),
    );
  }
}
