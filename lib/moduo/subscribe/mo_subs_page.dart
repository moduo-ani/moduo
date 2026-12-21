import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart' show MoDiscoverPoster;
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart' show MoDlPoster, MoDlText;
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_shows.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_tiles.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_dialog.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/providers/watch_history_provider.dart';
import 'package:provider/provider.dart';

/// 「全部订阅」的几列：番剧、方块、百分比、开关。窄了先缩方块那一列（一排少放几块），再缩番剧那一列。
@immutable
class MoSubColumns {
  const MoSubColumns._({required this.title, required this.tiles, required this.columns, required this.rest});

  factory MoSubColumns.of(double width) {
    double left(double title, double rest) => width - pad - title - percent - rest;
    MoSubColumns made(double title, double tiles, double rest) =>
        MoSubColumns._(title: title, tiles: tiles, columns: _size.fit(tiles - _gap, 13), rest: rest);
    final most = _size.rowWidth(13) + _gap;
    if (left(_title, _rest) >= _size.rowWidth(8) + _gap) {
      final tiles = left(_title, _rest) < most ? left(_title, _rest) : most;
      return made(_title, tiles, left(_title, tiles));
    }
    final few = _size.rowWidth(5) + _gap;
    if (left(_title, _restNarrow) >= few) return made(_title, left(_title, _restNarrow), _restNarrow);
    final title = width - pad - percent - _restNarrow - few;
    return title >= 120 ? made(title, few, _restNarrow) : made(120, few, math.max(36, left(120, few)));
  }

  static const _size = MoEpTileSize.download;
  static const double pad = MoSpace.s5;
  static const double percent = 119;
  static const double _title = 260;

  /// 开关那一列至少多宽：标题行右边「自动下载」「设置」「全部暂停」正好放得下。
  static const double _rest = 184;
  static const double _restNarrow = 120;
  static const double _gap = 24;

  /// 海报和番名。
  final double title;
  final double tiles;

  /// 一排放几块。
  final int columns;
  final double rest;

  /// 开关从哪里开始。
  double get switchAt => pad + title + tiles + percent;

  /// 标题行右边那几样对得上开关那一列。
  bool get aligned => rest >= _rest;

  @override
  bool operator ==(Object other) => other is MoSubColumns && other.title == title && other.tiles == tiles && other.columns == columns && other.rest == rest;
  @override
  int get hashCode => Object.hash(title, tiles, columns, rest);
}

/// 下载页的「全部订阅」：一部番一行，点一行去番剧页。
class MoSubsPage extends StatefulWidget {
  const MoSubsPage({
    super.key,
    required this.subs,
    required this.downloads,
    required this.boards,
    required this.onOpen,
    required this.onGoFeeds,
    this.onGoTasks,
    this.auto,
    this.active = true,
    this.clock,
  });
  final MoSubscriptions subs;
  final MoDownloads downloads;
  final MoSubBoards boards;

  /// 点了一行。
  final ValueChanged<MoSubShow> onOpen;
  final VoidCallback onGoFeeds;

  /// 提示条的「查看任务」。
  final VoidCallback? onGoTasks;

  /// null 时用 [MoAutoDownloader.instance]。
  final MoAutoDownloader? auto;
  final bool active;
  final DateTime Function()? clock;

  @override
  State<MoSubsPage> createState() => _MoSubsPageState();
}

class _MoSubsPageState extends State<MoSubsPage> {
  MoAutoDownloader get _auto => widget.auto ?? MoAutoDownloader.instance;
  late final List<Listenable> _sources = [widget.subs, widget.subs.feeds, widget.downloads, widget.boards, _auto, _auto.settings];

  /// 画过的行：下载的进度一秒变一次，没变的行沿用同一个控件，不重建。
  final Map<String, (Object, Widget)> _rows = {};
  WatchHistoryProvider? _history;
  Timer? _historyDebounce;

  @override
  void initState() {
    super.initState();
    for (final l in _sources) {
      l.addListener(_changed);
    }
    if (!widget.subs.loaded) unawaited(widget.subs.load().catchError((Object _) {}));
    if (!widget.subs.feeds.loaded) unawaited(widget.subs.feeds.load().catchError((Object _) {}));
    if (!_auto.settings.loaded) unawaited(_auto.settings.load());
    widget.boards.setActive(widget.active);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WatchHistoryProvider? history;
    try {
      history = Provider.of<WatchHistoryProvider>(context, listen: false);
    } catch (_) {}
    if (identical(history, _history)) return;
    _history?.removeListener(_historyChanged);
    _history = history?..addListener(_historyChanged);
  }

  @override
  void didUpdateWidget(MoSubsPage old) {
    super.didUpdateWidget(old);
    widget.boards.setActive(widget.active);
  }

  @override
  void dispose() {
    for (final l in _sources) {
      l.removeListener(_changed);
    }
    _history?.removeListener(_historyChanged);
    _historyDebounce?.cancel();
    widget.boards.setActive(false);
    super.dispose();
  }

  /// 没露出来时不重建；露出来时外面那一页会重建到这里。
  void _changed() {
    if (mounted && widget.active) setState(() {});
  }

  /// 小球正在放、进度一直在写：隔 300 毫秒算一次，只查表。
  void _historyChanged() {
    _historyDebounce?.cancel();
    _historyDebounce = Timer(const Duration(milliseconds: 300), () {
      final h = _history;
      if (mounted && widget.active && h != null) widget.boards.setHistory(h.history);
    });
  }

  /// 订阅源还没读出来时，有没有删、会不会自己更新都还不知道，先不写。
  bool _removed(MoSubscription s) => widget.subs.feeds.loaded && moRuleStale(s.rule, widget.subs.feeds);
  bool _updates(MoSubscription s) => !widget.subs.feeds.loaded || moSubUpdates(s, widget.subs.feeds, _auto.settings);

  MoSubShow? _show(String key) => moSubShows(widget.subs.subscriptions).where((s) => s.key == key).firstOrNull;

  /// 关一下几个组都关，再开一下都开。
  Future<void> _toggle(String key, bool on) async {
    final show = _show(key);
    if (show == null) return;
    if (on) {
      // 到了累计上限停下的：光打开下一轮又会停，去订阅框里改上限。
      final limit = widget.subs.limitOf(show.subs.first);
      if (limit.added >= limit.cap) {
        await moOpenSubscription(context, show.subs.first.id,
            subs: widget.subs,
            downloads: widget.downloads,
            progress: moEpSummary(widget.boards.boardOf(show)?.aired ?? const []),
            onGoTasks: widget.onGoTasks);
        return;
      }
      await moEnableAuto(context, widget.subs, [for (final s in show.subs) if (!s.rule.auto && !_removed(s)) s], _auto, onTasks: widget.onGoTasks);
      return;
    }
    for (final s in show.subs) {
      if (s.rule.auto) await widget.subs.setAuto(s, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final shows = moSubShows(widget.subs.subscriptions);
    final empty = widget.subs.loaded && shows.isEmpty;
    final outage = _auto.outage;
    final note = !_auto.settings.enabled
        ? MoAutoText.pausedNote
        : outage == null
            ? null
            : MoAutoText.outageNote(stopped: outage.stopped, lasted: outage.lasted);
    final banner = moAutoBanner(context, _auto, widget.downloads, widget.subs);
    _rows.removeWhere((key, _) => !shows.any((s) => s.key == key));
    return LayoutBuilder(builder: (context, box) {
      final cols = MoSubColumns.of(box.maxWidth);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _header(context, shows.length, empty ? null : cols),
        if (note != null && !empty)
          Padding(
            padding: const EdgeInsets.only(top: MoSpace.s1),
            child: Text(note, key: const ValueKey('mo-sub-note'), style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ),
        const SizedBox(height: MoSpace.s5),
        Expanded(
          child: empty
              ? _empty(context)
              : ListView.builder(
                  key: const ValueKey('mo-sub-table'),
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                  itemCount: shows.length + (banner == null ? 0 : 1),
                  itemBuilder: (context, i) {
                    if (banner != null && i == 0) return Padding(padding: const EdgeInsets.only(bottom: MoSpace.s5), child: banner);
                    final n = banner == null ? i : i - 1;
                    return _row(shows[n], cols, first: n == 0, dim: !_auto.settings.enabled);
                  },
                ),
        ),
      ]);
    });
  }

  Widget _header(BuildContext context, int n, MoSubColumns? cols) {
    final c = context.mo;
    final label = Text(MoAutoText.title, key: const ValueKey('mo-sub-auto-label'), style: MoText.caption.copyWith(color: c.textTertiary));
    return SizedBox(
      height: 36,
      child: Stack(alignment: Alignment.centerLeft, children: [
        Row(children: [
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(MoDlText.allSubs, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
              if (n > 0) ...[
                const SizedBox(width: MoSpace.s5),
                Text('$n', key: const ValueKey('mo-dl-page-meta'), style: MoText.num(MoText.bodySm).copyWith(color: c.textSecondary)),
              ],
            ]),
          ),
          if (cols != null) ...[
            if (!cols.aligned) ...[label, const SizedBox(width: MoSpace.s5)],
            MoButton(
              key: const ValueKey('mo-auto-settings'),
              label: MoAutoText.settings,
              kind: MoButtonKind.ghost,
              small: true,
              onTap: () => MoSettingsRouter.open(moSubscriptionSettingsId),
            ),
            const SizedBox(width: MoSpace.s3),
            MoButton(
              key: const ValueKey('mo-auto-master'),
              label: _auto.settings.enabled ? MoAutoText.pauseAll : MoAutoText.resumeAll,
              small: true,
              onTap: () => unawaited(_auto.settings.save(enabled: !_auto.settings.enabled)),
            ),
          ],
        ]),
        if (cols != null && cols.aligned) Positioned(left: cols.switchAt, child: label),
      ]),
    );
  }

  Widget _row(MoSubShow show, MoSubColumns cols, {required bool first, required bool dim}) {
    final board = widget.boards.boardOf(show);
    final state = moSubShowState(show, removed: _removed, updates: _updates);
    final id = show.subjectId;
    final poster = id == null ? null : widget.downloads.posterOfSubject(id);
    final image = widget.boards.imageOf(show);
    final now = (widget.clock ?? DateTime.now)();
    final groups = show.groups.join('、');
    final look = (board, state, cols, first, dim, show.title, groups, poster, image, DateTime(now.year, now.month, now.day));
    final had = _rows[show.key];
    if (had != null && had.$1 == look) return had.$2;
    final made = _MoSubRow(
      key: ValueKey('mo-sub-item-${show.key}'),
      id: show.key,
      subjectId: id,
      title: show.title,
      groups: groups,
      board: board,
      state: state,
      columns: cols,
      first: first,
      dim: dim,
      poster: poster,
      image: image,
      now: now,
      onTap: () {
        final s = _show(show.key);
        if (s != null) widget.onOpen(s);
      },
      onToggle: (on) => unawaited(_toggle(show.key, on)),
    );
    _rows[show.key] = (look, made);
    return made;
  }

  Widget _empty(BuildContext context) {
    final c = context.mo;
    final feeds = widget.subs.feeds;
    final noFeeds = feeds.loaded && feeds.feeds.isEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.notifications_none_rounded, size: 40, color: c.textTertiary),
          const SizedBox(height: MoSpace.s6),
          Text(MoSubText.emptyTitle, style: MoText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: MoSpace.s3),
          Text(MoSubText.emptyBody, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: MoSpace.s7),
          // 主要入口是番剧页：主按钮去首页找番，订阅源退到次按钮。
          Wrap(alignment: WrapAlignment.center, spacing: MoSpace.s3, runSpacing: MoSpace.s3, children: [
            MoButton(
              key: const ValueKey('mo-sub-empty-home'),
              label: MoSubText.goHome,
              kind: MoButtonKind.primary,
              onTap: () => MoNav.maybeOf(context)?.go(const MoRoute.home()),
            ),
            MoButton(
              key: const ValueKey('mo-sub-empty-go'),
              label: noFeeds ? MoFeedText.addFeed : MoSubText.goFeeds,
              kind: MoButtonKind.secondary,
              onTap: noFeeds ? () => unawaited(moShowAddFeedDialog(context, feeds)) : widget.onGoFeeds,
            ),
          ]),
        ]),
      ),
    );
  }
}

/// 一部番：海报、番名和字幕组、方块、百分比、开关。
class _MoSubRow extends StatelessWidget {
  const _MoSubRow({
    super.key,
    required this.id,
    required this.subjectId,
    required this.title,
    required this.groups,
    required this.board,
    required this.state,
    required this.columns,
    required this.first,
    required this.dim,
    required this.poster,
    required this.image,
    required this.now,
    required this.onTap,
    required this.onToggle,
  });
  final String id;
  final int? subjectId;
  final String title;
  final String groups;
  final MoEpisodeBoard? board;
  final MoSubShowState state;
  final MoSubColumns columns;
  final bool first;

  /// 全部暂停着：开关变淡。
  final bool dim;
  final String? poster;
  final String? image;
  final DateTime now;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  static const double height = 63;

  /// 没有方块时，放方块的地方写什么。
  String get _instead {
    final b = board;
    if (subjectId == null) return MoSubShowText.unknownShow;
    if (b == null) return '';
    if (b.mains.isEmpty) return MoSubShowText.noEpisodes;
    return b.aired.isEmpty ? MoSubShowText.notAired : '';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final line = BorderSide(color: c.borderSubtle);
    final cells = board?.aired ?? const <MoEpisodeCell>[];
    final percent = moEpPercent(cells);
    final summary = moEpSummary(cells);
    return MoPressable(
      key: ValueKey('mo-sub-row-$id'),
      onTap: onTap,
      focusInset: true,
      semanticLabel: [title, groups, if (summary.isNotEmpty) summary else if (_instead.isNotEmpty) _instead, if (percent != null) '$percent%', if (state.text.isNotEmpty) state.text]
          .join('，'),
      builder: (context, press) => Container(
        height: height + (first ? 2 : 1),
        decoration: BoxDecoration(
          color: press.hovered ? c.stateHover : null,
          border: Border(top: first ? line : BorderSide.none, bottom: line),
        ),
        child: Row(children: [
          const SizedBox(width: MoSubColumns.pad),
          _poster(context),
          const SizedBox(width: MoSpace.s5),
          SizedBox(width: columns.title - 36 - MoSpace.s5, child: Padding(padding: const EdgeInsets.only(right: MoSpace.s5), child: _name(context))),
          SizedBox(width: columns.tiles, child: Align(alignment: Alignment.centerLeft, child: _tiles(context, cells))),
          SizedBox(
            width: MoSubColumns.percent,
            child: percent == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: summary,
                      excludeFromSemantics: true,
                      child: SizedBox(
                        width: 36,
                        child: Text('$percent%',
                            key: ValueKey('mo-sub-percent-$id'),
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            softWrap: false,
                            style: MoText.num(MoText.bodySm).copyWith(color: percent == 100 ? c.textTertiary : c.textPrimary)),
                      ),
                    ),
                  ),
          ),
          SizedBox(width: columns.rest, child: _switch(context)),
        ]),
      ),
    );
  }

  Widget _poster(BuildContext context) {
    final c = context.mo;
    if (subjectId == null) {
      return Container(
        width: 36,
        height: 54,
        decoration: BoxDecoration(color: c.stateSelected, borderRadius: BorderRadius.circular(MoRadius.xs)),
        child: Icon(Icons.rss_feed_rounded, size: MoSize.icon.sm, color: c.textTertiary),
      );
    }
    if (poster == null && image != null) {
      return SizedBox(
        width: 36,
        height: 54,
        child: MoDiscoverPoster(url: image, title: title, posters: MoDiscoverPosters.instance, subjectId: subjectId, radius: MoRadius.xs, showTitle: false),
      );
    }
    return MoDlPoster(path: poster, recognized: true, width: 36);
  }

  Widget _name(BuildContext context) {
    final c = context.mo;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
      _OneLine(title, style: MoText.bodySm.copyWith(color: c.textPrimary)),
      _OneLine(groups, style: MoText.caption.copyWith(color: c.textTertiary, height: 18 / 12)),
    ]);
  }

  Widget _tiles(BuildContext context, List<MoEpisodeCell> cells) {
    final instead = _instead;
    if (instead.isNotEmpty) {
      return Text(instead, key: ValueKey('mo-sub-instead-$id'), style: MoText.bodySm.copyWith(color: context.mo.textTertiary));
    }
    if (cells.isEmpty) return const SizedBox.shrink();
    const size = MoEpTileSize.download;
    final rows = moSubTiles(cells,
        columns: columns.columns, now: now, widthOf: (t) => t.wide ? MoEpTile.wideWidth(context, t.label, size, t.look) : size.width);
    Widget line(List<MoSubTile> list) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, t) in list.indexed) ...[
            if (i > 0) SizedBox(width: size.gap),
            Tooltip(
              message: t.hint,
              excludeFromSemantics: true,
              waitDuration: const Duration(milliseconds: 400),
              child: MoEpTile(label: t.label, look: t.look, size: size, fill: t.fill, live: t.live, wide: t.wide),
            ),
          ],
        ]);
    return ExcludeSemantics(
      child: Column(key: ValueKey('mo-sub-tiles-$id'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        line(rows.top),
        if (rows.bottom.isNotEmpty) ...[SizedBox(height: size.gap), line(rows.bottom)],
      ]),
    );
  }

  Widget _switch(BuildContext context) {
    final c = context.mo;
    final enabled = state.on || state.canTurnOn;
    Widget text = Row(mainAxisSize: MainAxisSize.min, children: [
      if (state.warning) ...[
        Container(width: 6, height: 6, decoration: BoxDecoration(color: c.statusWarning, shape: BoxShape.circle)),
        const SizedBox(width: MoSpace.s3),
      ],
      Flexible(
        child: Text(state.text,
            key: ValueKey('mo-sub-state-$id'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MoText.num(MoText.bodySm).copyWith(color: state.warning ? c.textPrimary : c.textTertiary)),
      ),
    ]);
    if (state.tip.isNotEmpty) text = Tooltip(message: state.tip, child: text);
    return Row(children: [
      Opacity(
        opacity: dim ? 0.45 : 1,
        child: MoSwitch(
          key: ValueKey('mo-sub-auto-$id'),
          value: state.on,
          semanticLabel: MoAutoText.title,
          onChanged: enabled ? onToggle : null,
        ),
      ),
      if (state.text.isNotEmpty) ...[const SizedBox(width: MoSpace.s5), Flexible(child: text)],
    ]);
  }
}

/// 一行字，放不下时省略，停上去写全。
class _OneLine extends StatelessWidget {
  const _OneLine(this.text, {required this.style});
  final String text;
  final TextStyle style;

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
        return over ? Tooltip(message: text, child: line) : line;
      });
}
