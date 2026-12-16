import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';
import 'package:nipaplay/moduo/people/mo_people_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 人物页、角色页：照番剧页的版式。最上面「← 从哪来」，资料头（168 × 224 的竖图位，暂时没有图），正文是
/// 「配音的角色」「参与的动画」（人物）或「出场的动画」（角色），最下面一行署名。
class MoPeoplePage extends StatefulWidget {
  const MoPeoplePage({
    super.key,
    required this.ref,
    this.discover,
    this.posters,
    this.seriesIndex,
    this.onBack,
    this.personOf,
    this.characterOf,
  });

  final MoPeopleRef ref;
  final MoDiscover? discover;
  final MoDiscoverPosters? posters;

  /// 列表里每部番在媒体库里的样子（有没有文件、追番状态）；默认 [MoSeriesIndex.instance]。
  final MoSeriesIndex? seriesIndex;

  /// 「←」：默认退回上一步。
  final VoidCallback? onBack;

  /// 测试用：换掉读资料的地方。
  final Future<MoPersonDetail?> Function(int id)? personOf;
  final Future<MoCharacterDetail?> Function(int id)? characterOf;

  @override
  State<MoPeoplePage> createState() => _MoPeoplePageState();
}

class _MoPeoplePageState extends State<MoPeoplePage> {
  MoPersonDetail? _person;
  MoCharacterDetail? _character;
  bool _loading = true;
  final Set<String> _all = {};

  MoDiscover get _d => widget.discover ?? MoDiscover.instance;
  MoDiscoverPosters get _posters => widget.posters ?? MoDiscoverPosters.instance;
  MoSeriesIndex get _index => widget.seriesIndex ?? MoSeriesIndex.instance;
  bool get _isPerson => widget.ref.kind == MoPeopleKind.person;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final id = widget.ref.id;
    if (_isPerson) {
      final f = widget.personOf;
      final p = f != null ? await f(id) : await _d.person(id);
      if (!mounted) return;
      setState(() {
        _person = p;
        _loading = false;
      });
    } else {
      final f = widget.characterOf;
      final c = f != null ? await f(id) : await _d.character(id);
      if (!mounted) return;
      setState(() {
        _character = c;
        _loading = false;
      });
    }
  }

  void _back() {
    final cb = widget.onBack;
    if (cb != null) return cb();
    final nav = MoNav.maybeOf(context);
    if (nav != null && nav.canGoBack) nav.back();
  }

  String get _name => _person?.displayName ?? _character?.displayName ?? widget.ref.name;

  bool _hide(MoSubjectRef s) => s.nsfw && !MoNet.instance.showAdultNow;

  @override
  Widget build(BuildContext context) {
    const layout = MoSize.layout;
    final p = _person, ch = _character;
    final failed = !_loading && p == null && ch == null;
    return ListView(
      key: ValueKey('mo-people-page-${widget.ref}'),
      padding: EdgeInsets.fromLTRB(moContentPaddingX(context), layout.contentPaddingTop, moContentPaddingX(context),
          math.max(MoSpace.s11, MediaQuery.paddingOf(context).bottom)),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: MoButton(
            key: const ValueKey('mo-people-back'),
            label: widget.ref.back ?? MoPeopleText.back,
            icon: Icons.arrow_back_rounded,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: _back,
          ),
        ),
        const SizedBox(height: MoSpace.s5),
        _header(context, failed),
        if (p != null) ..._personBody(context, p),
        if (ch != null) ..._characterBody(context, ch),
        if (p != null || ch != null) ...[
          const SizedBox(height: MoSpace.s9),
          MoCreditFooter(url: p?.sourceUrl ?? ch!.sourceUrl, moduo: MoNet.instance.sourceIsModuo),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, bool failed) {
    final c = context.mo;
    final p = _person, ch = _character;
    final name = _name;
    final original = (p?.name ?? ch?.name ?? '').trim();
    final facts = <String>[
      if (p != null) ...[
        if (p.careerNames.isNotEmpty) p.careerNames.join('、'),
        if (p.gender != null) p.gender!,
        if (p.birthday.label != null) p.birthday.label!,
        if (p.bloodType != null) MoPeopleText.blood(p.bloodType!),
        if (p.height != null) '身高 ${p.height}',
      ],
      if (ch != null) ...[
        if (ch.role != null && ch.role != 1 && ch.roleName != null) ch.roleName!,
        if (ch.gender != null) ch.gender!,
        if (ch.birthday.label != null) MoPeopleText.birthday(ch.birthday.label!),
        if (ch.bloodType != null) MoPeopleText.blood(ch.bloodType!),
        if (ch.height != null) '身高 ${ch.height}',
      ],
    ];
    final summary = (p?.summary ?? ch?.summary ?? '').trim();
    final cv = ch?.mainActors ?? const <MoActor>[];
    const posterWidth = 168.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        key: const ValueKey('mo-people-portrait'),
        width: posterWidth,
        height: 224,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
        child: Text(name, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textSecondary)),
      ),
      const SizedBox(width: MoSpace.s8),
      Expanded(
        child: IntrinsicHeight(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 224),
            child: Column(key: const ValueKey('mo-people-hero'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, key: const ValueKey('mo-people-name'), style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold, fontSize: 22)),
              if (_loading) ...[
                const SizedBox(height: MoSpace.s3),
                Text(MoPeopleText.loading, style: MoText.bodySm.copyWith(color: c.textTertiary)),
              ] else if (failed) ...[
                const SizedBox(height: MoSpace.s3),
                Wrap(key: const ValueKey('mo-people-failed'), crossAxisAlignment: WrapCrossAlignment.center, spacing: MoSpace.s4, children: [
                  Text(MoPeopleText.failed, style: MoText.bodySm.copyWith(color: c.textSecondary)),
                  MoButton(label: MoPeopleText.retry, small: true, onTap: () => unawaited(_load())),
                ]),
              ] else ...[
                if (original.isNotEmpty && original != name)
                  Padding(padding: const EdgeInsets.only(top: MoSpace.s1), child: Text(original, style: MoText.bodySm.copyWith(color: c.textTertiary))),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: MoSpace.s4),
                  Wrap(key: const ValueKey('mo-people-facts'), spacing: MoSpace.s5, runSpacing: MoSpace.s2, children: [
                    for (final f in facts) Text(f, style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
                  ]),
                ],
                if (cv.isNotEmpty) ...[
                  const SizedBox(height: MoSpace.s2),
                  Row(key: const ValueKey('mo-people-cv'), children: [
                    Text('${MoPeopleText.cv} ', style: MoText.bodySm.copyWith(color: c.textTertiary)),
                    Flexible(
                      child: Wrap(children: [
                        for (final (i, a) in cv.take(2).indexed) ...[
                          if (i > 0) Text('、', style: MoText.bodySm.copyWith(color: c.textSecondary)),
                          MoInlineLink(a.displayName,
                              key: ValueKey('mo-people-cv-${a.id}'),
                              style: MoText.bodySm.copyWith(color: c.textSecondary),
                              onTap: () => moOpenPeople(context, MoPeopleKind.person, a.id, name: a.displayName, back: name)),
                        ],
                        if (cv.length > 2) Text(' 等', style: MoText.bodySm.copyWith(color: c.textSecondary)),
                      ]),
                    ),
                  ]),
                ],
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: MoSpace.s5),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MoSize.layout.readingMaxWidth),
                    child: Text(summary,
                        key: const ValueKey('mo-people-summary'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.bodySm.copyWith(color: c.textSecondary, height: 1.6)),
                  ),
                ],
              ],
              const SizedBox(height: MoSpace.s6),
              const Spacer(),
              if (!_loading && !failed) MoGoBangumiButton(url: _person?.sourceUrl ?? _character!.sourceUrl),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _sectionTitle(BuildContext context, String title, int total, String key) {
    final c = context.mo;
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s9, bottom: MoSpace.s5),
      child: Row(key: ValueKey('mo-people-section-$key'), crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(title, style: MoText.titleSm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        const SizedBox(width: MoSpace.s4),
        Text('$total', style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ]),
    );
  }

  /// 「显示全部」：总数不超过 50 时写「显示全部 N 个」；超过 50 时接口只给收藏最多的 50 条，写「显示前 50 个」，展开后下面一行灰字。
  List<Widget> _more(BuildContext context, String key, int listed, int total, int page, {required bool works}) {
    if (listed <= page) return const [];
    final open = _all.contains(key);
    final capped = total > listed;
    final label = open
        ? MoPeopleText.collapse
        : capped
            ? (works ? MoPeopleText.showTop50Works : MoPeopleText.showTop50)
            : (works ? MoPeopleText.showAllWorks(listed) : MoPeopleText.showAll(listed));
    return [
      moShowAllButton(key: ValueKey('mo-people-$key-all'), label: label, open: open, onTap: () => setState(() => open ? _all.remove(key) : _all.add(key))),
      if (open && capped)
        Padding(
          padding: const EdgeInsets.fromLTRB(MoSpace.s4, 0, MoSpace.s4, MoSpace.s3),
          child: Text(works ? MoPeopleText.onlyTop50Works : MoPeopleText.onlyTop50,
              key: ValueKey('mo-people-$key-capped'), style: MoText.caption.copyWith(color: context.mo.textTertiary)),
        ),
    ];
  }

  List<Widget> _personBody(BuildContext context, MoPersonDetail p) {
    final roles = [for (final r in p.roles) if (!_hide(r.subject)) r];
    final works = [for (final w in p.works) if (!_hide(w.subject)) w];
    final rolesSection = roles.isEmpty ? const <Widget>[] : _rolesSection(context, p, roles);
    final worksSection = works.isEmpty
        ? const <Widget>[]
        : [
            _sectionTitle(context, MoPeopleText.works, math.max(p.worksTotal, works.length), 'works'),
            MoPeopleCard(children: [
              MoColumnsWrap(minWidth: 280, maxCols: 3, children: [
                for (final w in (_all.contains('works') ? works : works.take(12)))
                  _workRow(context, w.subject, [
                    if (w.positions.isNotEmpty) w.positions.length > 2 ? '${w.positions.take(2).join('、')} 等' : w.positions.join('、'),
                  ]),
              ]),
              ..._more(context, 'works', works.length, p.worksTotal, 12, works: true),
            ]),
          ];
    // 是声优、而且有配音的角色时「配音的角色」在前；别的情况「参与的动画」在前。
    return p.seiyu && roles.isNotEmpty ? [...rolesSection, ...worksSection] : [...worksSection, ...rolesSection];
  }

  List<Widget> _rolesSection(BuildContext context, MoPersonDetail p, List<MoPersonRole> roles) {
    final c = context.mo;
    final style = MoText.caption.copyWith(color: c.textTertiary);
    return [
      _sectionTitle(context, MoPeopleText.roles, math.max(p.rolesTotal, roles.length), 'roles'),
      MoPeopleCard(children: [
        MoColumnsWrap(minWidth: 280, maxCols: 3, children: [
          for (final r in (_all.contains('roles') ? roles : roles.take(9)))
            MoCharacterRow(
              rowKey: ValueKey('mo-people-role-${r.characterId}-${r.subject.id}'),
              name: r.characterDisplayName,
              second: Wrap(children: [
                MoInlineLink(r.subject.displayName,
                    key: ValueKey('mo-people-role-subject-${r.characterId}-${r.subject.id}'),
                    style: style,
                    onTap: () => moOpenSubjectFromPeople(context, r.subject, back: _name)),
                if (r.relationName != null) Text(' · ${r.relationName}', style: style),
              ]),
              onTap: () => moOpenPeople(context, MoPeopleKind.character, r.characterId, name: r.characterDisplayName, back: _name),
            ),
        ]),
        ..._more(context, 'roles', roles.length, p.rolesTotal, 9, works: false),
      ]),
    ];
  }

  List<Widget> _characterBody(BuildContext context, MoCharacterDetail ch) {
    final list = [for (final s in ch.subjects) if (!_hide(s.subject)) s];
    if (list.isEmpty) return const [];
    final mainIds = {for (final a in ch.mainActors) a.id};
    return [
      _sectionTitle(context, MoPeopleText.appearances, math.max(ch.subjectsTotal, list.length), 'appearances'),
      MoPeopleCard(children: [
        MoColumnsWrap(minWidth: 280, maxCols: 3, children: [
          for (final s in (_all.contains('appearances') ? list : list.take(12)))
            () {
              final own = moOriginalActors(s.actors);
              final differs = own.isNotEmpty && !own.every((a) => mainIds.contains(a.id));
              return _workRow(context, s.subject, [
                if (s.relationName != null) s.relationName!,
              ], tail: differs ? '${MoPeopleText.cv} ${own.take(2).map((a) => a.displayName).join('、')}${own.length > 2 ? ' 等' : ''}' : null);
            }(),
        ]),
        ..._more(context, 'appearances', list.length, ch.subjectsTotal, 12, works: true),
      ]),
    ];
  }

  /// 一部番一行（照「关联」卡片）：小海报、名字最多两行（本机有文件的亮、没有的暗）、第二行「[lead] · TV · 2026 · 12 集」，
  /// 行尾追番状态。
  Widget _workRow(BuildContext context, MoSubjectRef s, List<String> lead, {String? tail}) {
    final c = context.mo;
    final entry = _index.entryOf(s.id);
    final hasFiles = entry?.hasFiles ?? false;
    final follow = moFollowLabel(entry?.collection ?? MoCollection.none);
    final meta = [
      ...lead,
      if (s.platform.isNotEmpty) s.platform,
      if (s.year != null) '${s.year}',
      if ((s.eps ?? 0) > 1) '${s.eps} 集',
      if (tail != null) tail,
    ].join(' · ');
    final name = s.displayName;
    return MoPressable(
      key: ValueKey('mo-people-work-${s.id}'),
      onTap: () => moOpenSubjectFromPeople(context, s, back: _name),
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
            child: MoDiscoverPoster(url: s.imageUrl, title: name, posters: _posters, subjectId: s.id, radius: MoRadius.sm, showTitle: false),
          ),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: hasFiles ? c.textPrimary : c.textTertiary)),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
              ],
            ]),
          ),
          if (follow != null) ...[
            const SizedBox(width: MoSpace.s5),
            IntrinsicWidth(child: MoTag(follow)),
          ],
        ]),
      ),
    );
  }
}
