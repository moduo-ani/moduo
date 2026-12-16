import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// 番剧页资料头、「角色」页签、评分浮层、人物页、角色页的文字。
abstract final class MoPeopleText {
  static const director = '导演';
  static const studio = '制作公司';
  static const goBangumi = '去 Bangumi';
  static const tabCharacters = '角色';
  static const main = '主角';
  static const supporting = '配角';
  static const others = '其他';
  static const cv = 'CV';
  static String showAll(int n) => '显示全部 $n 个';
  static String showAllWorks(int n) => '显示全部 $n 部';
  static const showTop50 = '显示前 50 个';
  static const showTop50Works = '显示前 50 部';
  static const onlyTop50 = '只列出收藏最多的 50 个';
  static const onlyTop50Works = '只列出收藏最多的 50 部';
  static const collapse = '收起';
  static const back = '返回';
  static const roles = '配音的角色';
  static const works = '参与的动画';
  static const appearances = '出场的动画';
  static String season(String season) => '${season.substring(0, 4)} 年 ${int.parse(season.substring(5))} 月';
  static String year(int y) => '$y 年';
  static String ratingCount(int n) => '${moThousands(n)} 人评分';
  static String rank(int r) => 'Bangumi 排名 #$r';
  static String blood(String b) => '血型 $b';
  static String birthday(String b) => '生日 $b';
  static const loading = '正在取资料…';
  static const failed = '资料没取到';
  static const retry = '重试';

  /// 署名：「资料来自 Bangumi 番组计划 · CC BY-SA 3.0」，摩多服务时多一句「经摩多服务整理」。
  static const creditPrefix = '资料来自 ';
  static const creditSource = 'Bangumi 番组计划';
  static const creditModuo = '，经摩多服务整理';
  static const license = 'CC BY-SA 3.0';
  static const licenseUrl = 'https://creativecommons.org/licenses/by-sa/3.0/deed.zh-hans';

  /// 五种收藏的名字，先后照摩多「状态」下拉：想看、在看、看过、搁置、抛弃。
  static const collectionNames = ['想看', '在看', '看过', '搁置', '抛弃'];
}

/// 千位分隔：1286 → 1,286。
String moThousands(int n) {
  final s = '${n.abs()}';
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// 人数照应用里的写法：上万写「1.2 万」，不到一万写「1,204」。
String moCountLabel(int n) {
  if (n < 10000) return moThousands(n);
  final w = n / 10000;
  final t = w >= 100 ? w.round().toString() : w.toStringAsFixed(1);
  return '${t.endsWith('.0') ? t.substring(0, t.length - 2) : t} 万';
}

/// 名字最多写两个，用「、」隔开；多的写「等 5 人」（[unit] 是「人」或「家」，数是一共几个）。
({List<String> shown, String? more}) moNamesLine(List<String> names, String unit) {
  if (names.length <= 2) return (shown: names, more: null);
  return (shown: names.take(2).toList(), more: '等 ${names.length} $unit');
}

/// 资料里能点的字：平时和旁边的字同色，悬停变 `text.primary` 加 1px 下划线（离字 3），光标是手；Tab 能走到。
/// [onTap] 是 null 时就是普通的字。
class MoInlineLink extends StatelessWidget {
  const MoInlineLink(this.text, {super.key, required this.style, this.onTap, this.tooltip});
  final String text;
  final TextStyle style;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final tap = onTap;
    if (tap == null) {
      final plain = Text(text, style: style);
      return tooltip == null ? plain : Tooltip(message: tooltip!, child: plain);
    }
    return MoPressable(
      onTap: tap,
      semanticLabel: text,
      tooltip: tooltip,
      focusRadius: MoRadius.xs,
      builder: (context, state) {
        final on = state.hovered || state.focused;
        return Container(
          padding: const EdgeInsets.only(bottom: 2),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? c.textPrimary : Colors.transparent))),
          child: Text(text, style: style.copyWith(color: on ? c.textPrimary : style.color)),
        );
      },
    );
  }
}

/// 页脚署名：「资料来自 Bangumi 番组计划 · CC BY-SA 3.0」；「Bangumi 番组计划」指向 [url]（这部番、这个人物、这个角色在
/// Bangumi 的页面），许可证指向 CC 的页面。两处都是真正的链接，照旧用青色。
class MoCreditFooter extends StatelessWidget {
  const MoCreditFooter({super.key, required this.url, required this.moduo});
  final String url;
  final bool moduo;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final style = MoText.caption.copyWith(color: c.textTertiary);
    Widget link(String text, String to, String key) => MoPressable(
          key: ValueKey(key),
          onTap: () => unawaited(launchUrl(Uri.parse(to), mode: LaunchMode.externalApplication)),
          semanticLabel: text,
          builder: (context, state) =>
              Text(text, style: style.copyWith(color: c.accentText, decoration: state.hovered ? TextDecoration.underline : TextDecoration.none)),
        );
    return Wrap(key: const ValueKey('mo-disc-credit'), crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(MoPeopleText.creditPrefix, style: style),
      link(MoPeopleText.creditSource, url, 'mo-disc-credit-entry'),
      if (moduo) Text(MoPeopleText.creditModuo, style: style),
      Text(' · ', style: style),
      link(MoPeopleText.license, MoPeopleText.licenseUrl, 'mo-disc-credit-license'),
    ]);
  }
}

/// 「去 Bangumi」：次级按钮，字后面一个「在浏览器打开」的图标。
class MoGoBangumiButton extends StatelessWidget {
  const MoGoBangumiButton({super.key, required this.url});
  final String url;
  @override
  Widget build(BuildContext context) => MoButton(
        key: const ValueKey('mo-go-bangumi'),
        label: MoPeopleText.goBangumi,
        trailingIcon: Icons.open_in_new_rounded,
        onTap: () => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
      );
}

/// 头像位（这一轮没有图）：中性底，中间写名字的第一个字。
class MoInitialAvatar extends StatelessWidget {
  const MoInitialAvatar({super.key, required this.name, this.size = 40, this.fontSize = 14});
  final String name;
  final double size;
  final double fontSize;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final first = name.trim().isEmpty ? '' : name.trim().characters.first;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.surfaceOverlay, borderRadius: BorderRadius.circular(MoRadius.md)),
      child: Text(first, style: MoText.body.copyWith(fontSize: fontSize, color: c.textTertiary)),
    );
  }
}

/// 「CV 白石遥、高木诚 等」：只写原版配音，最多两个，名字能点（去人物页）。
class MoCvLine extends StatelessWidget {
  const MoCvLine({super.key, required this.actors, required this.style, this.onOpenActor, this.prefix});
  final List<MoActor> actors;
  final TextStyle style;
  final ValueChanged<MoActor>? onOpenActor;

  /// 前面加的身份（「客串 · 」），没有时 null。
  final String? prefix;

  @override
  Widget build(BuildContext context) {
    final shown = actors.take(2).toList();
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (prefix != null) Text(prefix!, style: style),
      Text('${MoPeopleText.cv} ', style: style),
      for (final (i, a) in shown.indexed) ...[
        if (i > 0) Text('、', style: style),
        MoInlineLink(a.displayName,
            key: ValueKey('mo-cv-${a.id}'), style: style, onTap: onOpenActor == null ? null : () => onOpenActor!(a)),
      ],
      if (actors.length > 2) Text(' 等', style: style),
    ]);
  }
}

/// 角色行（「角色」页签、人物页「配音的角色」）：高 56，左边 40 的头像位，名字，第二行。整行能点，第二行里的名字单独能点。
class MoCharacterRow extends StatelessWidget {
  const MoCharacterRow({super.key, required this.name, required this.second, required this.onTap, this.rowKey});
  final String name;

  /// 第二行（没有时 null，只写一行名字）。
  final Widget? second;
  final VoidCallback onTap;
  final Key? rowKey;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      key: rowKey,
      onTap: onTap,
      semanticLabel: name,
      focusRadius: MoRadius.md,
      builder: (context, state) => Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
        decoration: BoxDecoration(color: state.hovered ? c.stateHover : Colors.transparent, borderRadius: BorderRadius.circular(MoRadius.md)),
        child: Row(children: [
          MoInitialAvatar(name: name),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              if (second != null) ...[const SizedBox(height: 2), second!],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// 两列（或三列）排的行，每列最窄 [minWidth]，最多 [maxCols] 列。
class MoColumnsWrap extends StatelessWidget {
  const MoColumnsWrap({super.key, required this.children, this.minWidth = 300, this.maxCols = 2, this.gap = MoSpace.s4});
  final List<Widget> children;
  final double minWidth;
  final int maxCols;
  final double gap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = ((box.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, maxCols);
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, children: [for (final r in children) SizedBox(width: w, child: r)]);
      });
}

/// 卡片的外框（照「关联」：`surface.raised`、1px `border.subtle`、圆角 8、内边距 4）。
class MoPeopleCard extends StatelessWidget {
  const MoPeopleCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      padding: const EdgeInsets.all(MoSpace.s2),
      decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// 组标题（12 号 `text.tertiary`，高 32）。
Widget moPeopleGroupTitle(BuildContext context, String title, {Key? key}) => Container(
      key: key,
      height: 32,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
      child: Text(title, style: MoText.caption.copyWith(color: context.mo.textTertiary)),
    );

Widget moPeopleDivider(BuildContext context) =>
    Padding(padding: const EdgeInsets.symmetric(vertical: MoSpace.s2), child: Divider(height: 1, thickness: 1, color: context.mo.borderSubtle));

/// 「显示全部 24 个」「收起」（幽灵小键，左边和组标题的字对齐）。
Widget moShowAllButton({required Key key, required String label, required bool open, required VoidCallback onTap}) => Padding(
      padding: const EdgeInsets.only(left: MoSpace.s4 - MoSpace.s4),
      child: SizedBox(
        height: 32,
        child: Align(
          alignment: Alignment.centerLeft,
          child: MoButton(
            key: key,
            label: label,
            trailingIcon: open ? Icons.expand_less_rounded : null,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: onTap,
          ),
        ),
      ),
    );

/// 番剧页的「角色」页签：一张卡片，分主角（全列）、配角（先列 6 个，多的「显示全部 N 个」原地展开）、其他（客串、
/// 闲角、旁白、声库并成一组，默认收起，每行第二行前面加身份）。每组两列，每列最窄 300。
class MoCharacterCard extends StatefulWidget {
  const MoCharacterCard({super.key, required this.characters, required this.onOpenCharacter, required this.onOpenActor});
  final List<MoCharacterEntry> characters;
  final ValueChanged<MoCharacterEntry> onOpenCharacter;
  final ValueChanged<MoActor> onOpenActor;

  static const pageSize = 6;

  @override
  State<MoCharacterCard> createState() => _MoCharacterCardState();
}

class _MoCharacterCardState extends State<MoCharacterCard> {
  final Set<String> _all = {};
  bool _otherOpen = false;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final main = [for (final x in widget.characters) if (x.relationType == MoCharRelation.main) x];
    final supporting = [for (final x in widget.characters) if (x.relationType == MoCharRelation.supporting) x];
    final others = [for (final x in widget.characters) if (x.relationType != MoCharRelation.main && x.relationType != MoCharRelation.supporting) x];
    final groups = [
      if (main.isNotEmpty) ('main', MoPeopleText.main, main),
      if (supporting.isNotEmpty) ('supporting', MoPeopleText.supporting, supporting),
      if (others.isNotEmpty) ('others', MoPeopleText.others, others),
    ];
    if (groups.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('mo-series-characters'),
      child: MoPeopleCard(children: [
        for (final (i, (key, title, items)) in groups.indexed) ...[
          if (i > 0) moPeopleDivider(context),
          if (key == 'others')
            MoPressable(
              key: const ValueKey('mo-chars-others-toggle'),
              onTap: () => setState(() => _otherOpen = !_otherOpen),
              semanticLabel: '$title ${items.length}',
              focusRadius: MoRadius.md,
              builder: (context, state) => Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
                decoration: BoxDecoration(color: state.hovered ? c.stateHover : Colors.transparent, borderRadius: BorderRadius.circular(MoRadius.md)),
                child: Row(children: [
                  Text(title, style: MoText.caption.copyWith(color: c.textSecondary)),
                  const SizedBox(width: MoSpace.s3),
                  Text('${items.length}', style: MoText.num(MoText.caption).copyWith(color: c.textSecondary)),
                  const Spacer(),
                  Icon(_otherOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: MoSize.icon.sm, color: c.textSecondary),
                ]),
              ),
            )
          else
            moPeopleGroupTitle(context, title, key: ValueKey('mo-chars-group-$key')),
          if (key != 'others' || _otherOpen) ..._rows(context, key, items, withRelation: key == 'others'),
        ],
      ]),
    );
  }

  List<Widget> _rows(BuildContext context, String key, List<MoCharacterEntry> items, {required bool withRelation}) {
    final c = context.mo;
    final page = key == 'main' ? items.length : MoCharacterCard.pageSize;
    final all = _all.contains(key);
    final shown = all || items.length <= page ? items : items.take(page).toList();
    final style = MoText.caption.copyWith(color: c.textTertiary);
    Widget? second(MoCharacterEntry x) {
      final actors = x.originalActors;
      final prefix = withRelation && x.relationName != null ? '${x.relationName} · ' : null;
      if (actors.isNotEmpty) return MoCvLine(actors: actors, style: style, onOpenActor: widget.onOpenActor, prefix: prefix);
      final role = x.role != null && x.role != 1 ? x.roleName : null;
      final text = [if (withRelation && x.relationName != null) x.relationName!, if (role != null) role].join(' · ');
      return text.isEmpty ? null : Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }

    return [
      MoColumnsWrap(children: [
        for (final x in shown)
          MoCharacterRow(
            rowKey: ValueKey('mo-char-row-${x.id}'),
            name: x.displayName,
            second: second(x),
            onTap: () => widget.onOpenCharacter(x),
          ),
      ]),
      if (items.length > page)
        moShowAllButton(
          key: ValueKey('mo-chars-$key-all'),
          label: all ? MoPeopleText.collapse : MoPeopleText.showAll(items.length),
          open: all,
          onTap: () => setState(() => all ? _all.remove(key) : _all.add(key)),
        ),
    ];
  }
}

/// 评分浮层的内容：宽 292；评分、人数、排名；1–10 分的柱子；五种收藏人数。
class MoRatingPanel extends StatelessWidget {
  const MoRatingPanel({super.key, required this.score, required this.total, this.rank, this.counts, this.collection});
  final double score;
  final int total;
  final int? rank;
  final List<int>? counts;
  final MoCollectionCounts? collection;

  static const width = 292.0;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final counts = this.counts;
    final most = counts == null || counts.isEmpty ? 0 : counts.reduce((a, b) => a > b ? a : b);
    final col = collection;
    return Container(
      key: const ValueKey('mo-rating-panel'),
      width: width,
      padding: const EdgeInsets.all(MoSpace.s6),
      decoration: BoxDecoration(color: c.surfaceOverlay, border: Border.all(color: c.borderDefault), borderRadius: BorderRadius.circular(MoRadius.lg)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text(score.toStringAsFixed(1), style: MoText.num(MoText.display).copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(MoPeopleText.ratingCount(total), style: MoText.num(MoText.caption).copyWith(color: c.textSecondary)),
              if (rank != null) Text(MoPeopleText.rank(rank!), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ]),
          ),
        ]),
        if (counts != null && most > 0) ...[
          const SizedBox(height: MoSpace.s6),
          SizedBox(
            height: 64,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final (i, n) in counts.indexed) ...[
                if (i > 0) const SizedBox(width: MoSpace.s3),
                Expanded(
                  child: Container(
                    key: ValueKey('mo-rating-bar-${i + 1}'),
                    height: n == 0 ? 2 : (64 * n / most).clamp(2, 64).toDouble(),
                    decoration: BoxDecoration(
                      color: n == most ? c.textTertiary : c.borderStrong,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(MoRadius.xs)),
                    ),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: MoSpace.s3),
          Row(children: [
            for (var s = 1; s <= 10; s++) ...[
              if (s > 1) const SizedBox(width: MoSpace.s3),
              Expanded(child: Text('$s', textAlign: TextAlign.center, style: MoText.num(MoText.micro).copyWith(color: c.textTertiary))),
            ],
          ]),
        ],
        if (col != null) ...[
          const SizedBox(height: MoSpace.s5),
          Divider(height: 1, thickness: 1, color: c.borderSubtle),
          const SizedBox(height: MoSpace.s5),
          Row(children: [
            for (final (i, n) in [col.wish, col.doing, col.collect, col.onHold, col.dropped].indexed)
              Expanded(
                child: Column(key: ValueKey('mo-rating-collection-$i'), children: [
                  Text(moCountLabel(n), style: MoText.num(MoText.bodySm).copyWith(color: c.textPrimary)),
                  const SizedBox(height: 2),
                  Text(MoPeopleText.collectionNames[i], style: MoText.caption.copyWith(color: c.textTertiary)),
                ]),
              ),
          ]),
        ],
      ]),
    );
  }
}

/// 打开评分浮层：浮在 [anchor] 的下面（左边对齐，右边放不下时右边缘对齐），点别处或按 `Esc` 关掉。
Future<void> moShowRatingPopover(BuildContext context, {required Rect? anchor, required MoRatingPanel panel}) {
  return showInViewDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    useSafeArea: false,
    builder: (ctx) {
      final screen = MediaQuery.sizeOf(ctx);
      final a = anchor;
      double? left = a?.left;
      if (a != null && a.left + MoRatingPanel.width > screen.width - MoSpace.s5) {
        left = (a.right - MoRatingPanel.width).clamp(MoSpace.s5, screen.width - MoRatingPanel.width);
      }
      final top = a == null ? null : a.bottom + MoSpace.s3;
      final body = GestureDetector(onTap: () {}, child: Material(color: Colors.transparent, child: panel));
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(ctx).pop()},
        child: Focus(
          autofocus: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(ctx).pop(),
            child: Stack(children: [
              if (left == null || top == null) Center(child: body) else Positioned(left: left, top: top, child: body),
            ]),
          ),
        ),
      );
    },
  );
}

/// 返回键上写的名字：太长末尾省略。
String moBackLabelOf(String name) => name.characters.length > 16 ? '${name.characters.take(15)}…' : name;

/// 打开人物页或角色页：在媒体库右栏里的留在右栏（中栏一行都不高亮），别处在首页这个入口里开。返回键写 [back]（从哪来）。
void moOpenPeople(BuildContext context, MoPeopleKind kind, int id, {String name = '', required String back}) {
  final nav = MoNav.maybeOf(context);
  if (nav == null) return;
  final ref = MoPeopleRef(kind, id, name: name, back: moBackLabelOf(back));
  if (nav.current is MoLibraryRoute) {
    nav.go(MoRoute.library(people: ref));
  } else {
    nav.go(MoRoute.people(ref));
  }
}

/// 人物页、角色页里点一部番：在媒体库右栏里的开在右栏，别处开番剧页（返回写这个人物、角色的名字）。
void moOpenSubjectFromPeople(BuildContext context, MoSubjectRef s, {required String back}) {
  final nav = MoNav.maybeOf(context);
  if (nav == null) return;
  final item = MoBgmCatalogItem(id: s.id, name: s.name, nameCn: s.nameCn, imageUrl: s.imageUrl);
  if (nav.current is MoLibraryRoute) {
    nav.go(MoRoute.library(subjectId: s.id, item: item));
  } else {
    nav.go(MoRoute.subject(item, back: moBackLabelOf(back)));
  }
}

/// 追番状态的标签（人物页、角色页的作品行行尾；没有标记时 null）。
String? moFollowLabel(int collection) => collection == MoCollection.none ? null : moCollectionLabel(collection);
