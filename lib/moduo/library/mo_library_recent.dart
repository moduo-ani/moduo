import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart' show MoMenuButton, MoMenuButtonItem;
import 'package:nipaplay/moduo/library/mo_library_folders.dart' show moFolderKey;
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart' show moRecognitionGroupDir;
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';

/// 最近入库页的文字。
abstract final class MoRecentText {
  static const title = '最近入库';
  static String summary(int subjects, int files) => '近 30 天入库 $subjects 部 · $files 个文件';
  static const today = '今天';
  static const yesterday = '昨天';
  static String items(int n) => '$n 项';
  static const unrecognized = '未识别';
  static String files(int n) => '$n 个文件';
  static const assign = '指定';
  static const play = '播放';
  static const more = '更多';
  static const openSeries = '打开番剧页';
  static const showInSources = '在来源目录里看';
  static const loading = '正在加载…';
  static const empty = '还没有入库的番剧';
  static const emptyBody = '添加来源以后，扫描到的番剧按入库的时间列在这里';
  static const addSource = '添加来源';
  static const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 组名：「今天」「昨天」「11 月 17 日 周二」，往年的带年份。
  static String day(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return MoRecentText.today;
    if (diff == 1) return MoRecentText.yesterday;
    final md = '${d.month} 月 ${d.day} 日 ${weekdays[d.weekday - 1]}';
    return d.year == now.year ? md : '${d.year} 年 $md';
  }

}

/// 库里的一个视频（最近入库用）：还在的（「找不到了」的不列），带第一次进库的时间。
@immutable
class MoRecentFile {
  const MoRecentFile({
    required this.source,
    required this.relPath,
    required this.dirPath,
    required this.name,
    required this.playablePath,
    required this.firstSeen,
    this.subjectId,
    this.episode,
    this.seriesTitle,
  });

  final MoSourceRef source;
  final String relPath;
  final String dirPath;
  final String name;
  final String playablePath;

  /// 第一次进库的时间（毫秒）。
  final int firstSeen;
  final int? subjectId;

  /// 这一集是第几集（对上剧集的用剧集的集号，没对上的用文件名里的）。
  final double? episode;
  final String? seriesTitle;
}

/// 读库里还在的视频，第一次进库的从新到旧。只读本机数据库。另一台摩多上没认出来的不列（要在那台上指定）。
Future<List<MoRecentFile>> moRecentFiles(MoLibraryStore store) async {
  final rows = await store.database.query('files',
      columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'first_seen', 'subject_id', 'episode_number', 'episode', 'series_title'],
      where: '$moPresentSql AND ($moOwnedHereSql OR subject_id IS NOT NULL)',
      orderBy: 'first_seen DESC');
  return [
    for (final r in rows)
      if (MoSourceKind.tryParse(r['source_kind']! as String) case final kind?)
        MoRecentFile(
          source: MoSourceRef(kind, r['source_id']! as String),
          relPath: r['rel_path']! as String,
          dirPath: (r['dir_path'] as String?) ?? '',
          name: (r['name'] as String?) ?? '',
          playablePath: MoLibrarySources.playablePath(kind, r['source_id']! as String, r['locator']! as String),
          firstSeen: (r['first_seen'] as int?) ?? 0,
          subjectId: r['subject_id'] as int?,
          episode: ((r['episode_number'] ?? r['episode']) as num?)?.toDouble(),
          seriesTitle: r['series_title'] as String?,
        ),
  ];
}

/// 一张卡：一部番当天入库的几集，或者一个没认出来的文件夹当天入库的文件。
@immutable
class MoRecentCard {
  const MoRecentCard({required this.day, required this.files, this.subjectId, this.source, this.groupDir});

  /// 入库的那一天（本地日期）。
  final DateTime day;

  /// 按入库时间从新到旧。
  final List<MoRecentFile> files;
  final int? subjectId;

  /// 没认出来的：哪个来源的哪个作品文件夹。
  final MoSourceRef? source;
  final String? groupDir;

  bool get recognized => subjectId != null;
  int get latest => files.first.firstSeen;
  String get key => recognized ? '$subjectId@${day.toIso8601String().substring(0, 10)}' : '${source!.key}|$groupDir@${day.toIso8601String().substring(0, 10)}';

  /// 这一批里最早的一集（悬停的播放键播它）：集号最小的，没有集号时最早进库的。
  MoRecentFile get first {
    final withEp = files.where((f) => f.episode != null).toList();
    if (withEp.isNotEmpty) return withEp.reduce((a, b) => b.episode! < a.episode! ? b : a);
    return files.reduce((a, b) => b.firstSeen < a.firstSeen ? b : a);
  }

  /// 播放键放哪个文件：[first] 那一集有几个来源时，先放这台自己的，再是连得上的（[down] 说放不了的不要）。
  MoRecentFile playable(bool Function(MoRecentFile f) down) {
    final same = first.episode == null ? [first] : files.where((f) => f.episode == first.episode).toList();
    return same.where((f) => f.source.kind.ownedHere).firstOrNull ?? same.where((f) => !down(f)).firstOrNull ?? first;
  }

  /// 作品文件夹的名字（没认出来的卡片上写它；认出来的没有番名时也用它）。
  String get folderName {
    final d = groupDir ?? moRecognitionGroupDir(files.first.dirPath);
    final i = d.lastIndexOf('/');
    return d.isEmpty ? MoSourceName.of(source ?? files.first.source) : d.substring(i + 1);
  }
}

DateTime _dayOf(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(t.year, t.month, t.day);
}

/// 把视频合成卡片：按入库那一天分，一部番当天的几集一张；没认出来的按作品文件夹一张。
/// 天从新到旧，同一天里按卡片最新入库的那个文件从新到旧。
List<MoRecentCard> moRecentCards(List<MoRecentFile> files) {
  final groups = <String, ({DateTime day, int? subjectId, MoSourceRef? source, String? dir, List<MoRecentFile> files})>{};
  for (final f in files) {
    final day = _dayOf(f.firstSeen);
    final sid = f.subjectId;
    final dir = sid == null ? moRecognitionGroupDir(f.dirPath) : null;
    final key = sid != null ? 's$sid@$day' : 'u${f.source.key}|$dir@$day';
    groups.putIfAbsent(key, () => (day: day, subjectId: sid, source: sid == null ? f.source : null, dir: dir, files: <MoRecentFile>[])).files.add(f);
  }
  final cards = [
    for (final g in groups.values)
      MoRecentCard(
        day: g.day,
        subjectId: g.subjectId,
        source: g.source,
        groupDir: g.dir,
        files: g.files..sort((a, b) => b.firstSeen.compareTo(a.firstSeen)),
      ),
  ];
  cards.sort((a, b) {
    final d = b.day.compareTo(a.day);
    return d != 0 ? d : b.latest.compareTo(a.latest);
  });
  return cards;
}

/// 「第 9 集」「第 4、5 集」「第 1–12 集」：连着三集以上写成一段，别的用顿号隔开。没有集号时 null。
String? moRecentEpisodes(Iterable<double?> eps) {
  final list = {for (final e in eps) if (e != null) e}.toList()..sort();
  if (list.isEmpty) return null;
  String n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
  final parts = <String>[];
  var i = 0;
  while (i < list.length) {
    var j = i;
    while (j + 1 < list.length && list[j + 1] == list[j] + 1) {
      j++;
    }
    if (j - i >= 2) {
      parts.add('${n(list[i])}–${n(list[j])}');
    } else {
      for (var k = i; k <= j; k++) {
        parts.add(n(list[k]));
      }
    }
    i = j + 1;
  }
  return '第 ${parts.join('、')} 集';
}

/// 卡片上写的字幕组：这一批只有一个字幕组时写它；不止一个、或者文件名里没有时 null（只写集数）。
String? moRecentReleaseGroup(MoRecentCard card) {
  final groups = <String>{};
  for (final f in card.files) {
    final g = MoReleaseName.parse(f.name).groups;
    if (g.isEmpty) return null;
    groups.add(g.join('&'));
    if (groups.length > 1) return null;
  }
  return groups.isEmpty ? null : groups.single;
}

/// 页头的「近 30 天入库 N 部 · N 个文件」：部数是认出来的番（按条目去重），文件数含没认出来的。
({int subjects, int files}) moRecentSummary(List<MoRecentFile> files, DateTime now) {
  final cut = now.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
  final recent = files.where((f) => f.firstSeen >= cut);
  return (subjects: {for (final f in recent) if (f.subjectId != null) f.subjectId}.length, files: recent.length);
}

/// 最近入库页：右栏整栏。按入库的那一天分组（日期在上面），每组一片海报卡（大图标，最窄 128、列间距 20），
/// 一次 50 张，滚到底接着加载。没认出来的文件夹也列，悬停出「指定」。
class MoLibraryRecentPage extends StatefulWidget {
  const MoLibraryRecentPage({
    super.key,
    required this.entries,
    required this.index,
    required this.now,
    required this.onOpenSeries,
    required this.onOpenFolder,
    required this.onBack,
    required this.onAddSource,
    this.files,
    this.correction,
  });

  /// 媒体库的番（变了就重读，番名和海报从 [index] 取）。
  final List<MoSeriesEntry> entries;
  final MoSeriesIndex index;
  final DateTime now;
  final ValueChanged<int> onOpenSeries;

  /// 到来源目录里的那个文件夹（`moFolderKey`）。
  final ValueChanged<String> onOpenFolder;
  final VoidCallback onBack;
  final VoidCallback onAddSource;

  /// 测试用：换掉读库的地方。
  final Future<List<MoRecentFile>> Function()? files;
  final MoLibraryCorrection? correction;

  /// 截图测试用：外框里建的这一页换不了参数时，从这里读。
  @visibleForTesting
  static Future<List<MoRecentFile>> Function()? debugFiles;

  static const pageSize = 50;

  @override
  State<MoLibraryRecentPage> createState() => _MoLibraryRecentPageState();
}

class _MoLibraryRecentPageState extends State<MoLibraryRecentPage> {
  final _scroll = ScrollController();
  List<MoRecentFile>? _files;
  List<MoRecentCard> _cards = const [];
  int _shown = MoLibraryRecentPage.pageSize;
  bool _loadingMore = false;
  final Map<String, String?> _groupLabel = {};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeMore);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(MoLibraryRecentPage old) {
    super.didUpdateWidget(old);
    if (!identical(old.entries, widget.entries)) unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<MoRecentFile> files = const [];
    try {
      final f = widget.files ?? MoLibraryRecentPage.debugFiles;
      files = f != null ? await f() : await moRecentFiles(await MoLibraryStore.instance());
    } catch (e) {
      debugPrint('[MoLibraryRecentPage] 读库失败: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() {
      _files = files;
      _cards = moRecentCards(files);
      _groupLabel.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeMore());
  }

  /// 滚到底（或者一屏放得下）时接着加 50 张。
  void _maybeMore() {
    if (!mounted || _loadingMore || _shown >= _cards.length || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.maxScrollExtent - p.pixels > 400) return;
    setState(() => _loadingMore = true);
    unawaited(Future<void>.delayed(const Duration(milliseconds: 16)).then((_) {
      if (!mounted) return;
      setState(() {
        _shown += MoLibraryRecentPage.pageSize;
        _loadingMore = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeMore());
    }));
  }

  Future<void> _assign(MoRecentCard card) async {
    final c = widget.correction ?? MoLibraryCorrection();
    final target = await c.target(card.source!, card.groupDir!);
    if (target == null || !mounted) return;
    final changed = await moShowCorrectionDialog(
      context,
      target,
      correction: c,
      onOpenSettings: () => MoSettingsRouter.open(UnifiedSettingEntryIds.network),
    );
    if (!changed) return;
    await widget.index.refresh();
  }

  String _meta(MoRecentCard card) {
    if (!card.recognized) return '${MoRecentText.files(card.files.length)} · ${MoSourceName.short(card.source!)}';
    final eps = moRecentEpisodes(card.files.map((f) => f.episode)) ?? MoRecentText.files(card.files.length);
    final group = _groupLabel.putIfAbsent(card.key, () => moRecentReleaseGroup(card));
    return group == null ? eps : '$eps · $group';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final files = _files;
    final px = moContentPaddingX(context);
    final summary = files == null ? null : moRecentSummary(files, widget.now);
    final head = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MoBackToOverview(onTap: widget.onBack),
      const SizedBox(height: MoSpace.s3),
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Text(MoRecentText.title, style: MoText.titleLg.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
        if (summary != null && _cards.isNotEmpty) ...[
          const SizedBox(width: MoSpace.s5),
          Flexible(
            child: Text(MoRecentText.summary(summary.subjects, summary.files),
                key: const ValueKey('mo-recent-summary'), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
          ),
        ],
      ]),
    ]);
    if (files != null && _cards.isEmpty) {
      return Padding(
        key: const ValueKey('mo-recent-page'),
        padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head,
          MoPageEmpty(
            key: const ValueKey('mo-recent-empty'),
            icon: Icons.video_library_outlined,
            title: MoRecentText.empty,
            body: MoRecentText.emptyBody,
            action: MoButton(key: const ValueKey('mo-recent-add'), label: MoRecentText.addSource, kind: MoButtonKind.primary, onTap: widget.onAddSource),
          ),
        ]),
      );
    }
    final shown = _cards.take(_shown).toList();
    // 按天切开（天的「N 项」数的是那一天全部的卡片，不只是已经显示的）。
    final perDay = <DateTime, int>{};
    for (final card in _cards) {
      perDay[card.day] = (perDay[card.day] ?? 0) + 1;
    }
    final days = <DateTime, List<MoRecentCard>>{};
    for (final card in shown) {
      (days[card.day] ??= []).add(card);
    }
    return ListView(
      key: const ValueKey('mo-recent-page'),
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
      children: [
        head,
        for (final MapEntry(key: day, value: cards) in days.entries) ...[
          Padding(
            key: ValueKey('mo-recent-day-${day.toIso8601String().substring(0, 10)}'),
            padding: const EdgeInsets.only(top: MoSpace.s6, bottom: MoSpace.s3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(MoRecentText.day(day, widget.now), style: MoText.bodySm.copyWith(color: c.textSecondary, fontWeight: MoFont.bold)),
              const SizedBox(width: MoSpace.s4),
              Text(MoRecentText.items(perDay[day] ?? cards.length), style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
            ]),
          ),
          LayoutBuilder(builder: (context, box) {
            const minW = 128.0;
            final gap = MoSize.layout.posterGapX;
            final cols = ((box.maxWidth + gap) / (minW + gap)).floor().clamp(1, 99);
            final w = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: MoSpace.s7, children: [
              for (final card in cards) SizedBox(width: w, child: _card(context, card)),
            ]);
          }),
        ],
        if (_shown < _cards.length)
          Padding(
            key: const ValueKey('mo-recent-loading'),
            padding: const EdgeInsets.only(top: MoSpace.s8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: MoSpace.s4),
              Text(MoRecentText.loading, style: MoText.bodySm.copyWith(color: c.textTertiary)),
            ]),
          ),
      ],
    );
  }

  Widget _card(BuildContext context, MoRecentCard card) {
    final c = context.mo;
    final entry = card.recognized ? widget.index.entryOf(card.subjectId!) : null;
    final title = card.recognized ? (entry?.name ?? card.files.first.seriesTitle ?? card.folderName) : card.folderName;
    final folder = moFolderKey(card.source ?? card.files.first.source, card.groupDir ?? moRecognitionGroupDir(card.first.dirPath));
    return MoPressable(
      key: ValueKey('mo-recent-card-${card.key}'),
      onTap: () => card.recognized ? widget.onOpenSeries(card.subjectId!) : widget.onOpenFolder(folder),
      tooltip: title,
      semanticLabel: title,
      builder: (context, state) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MoRadius.md),
            child: Stack(fit: StackFit.expand, children: [
              if (card.recognized) ...[
                Container(
                  decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.md)),
                  padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
                  alignment: Alignment.center,
                  child: Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: MoText.bodySm.copyWith(color: c.textSecondary)),
                ),
                if (entry?.posterPath case final p?)
                  Image.file(File(p), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ] else
                Container(
                  color: c.surfaceSunken,
                  alignment: Alignment.center,
                  child: Icon(Icons.folder_outlined, size: 32, color: c.textTertiary),
                ),
              if (!card.recognized)
                Positioned(
                  left: MoSpace.s3,
                  top: MoSpace.s3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: MoSpace.s3, vertical: 1),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(MoRadius.xs)),
                    child: Text(MoRecentText.unrecognized, style: MoText.caption.copyWith(color: Colors.white)),
                  ),
                ),
              if (state.hovered) ...[
                IgnorePointer(child: ColoredBox(color: c.scrimPoster)),
                if (card.recognized)
                  Center(
                    child: MoPressable(
                      key: ValueKey('mo-recent-play-${card.key}'),
                      onTap: () => unawaited(moPlayVideoPath(card.playable((f) => MoPeerSync.instance.unreachablePath(f.playablePath)).playablePath)),
                      tooltip: MoRecentText.play,
                      semanticLabel: MoRecentText.play,
                      focusRadius: 22,
                      builder: (context, s) => Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: Icon(Icons.play_arrow_rounded, size: MoSize.icon.lg, color: const Color(0xFF111111)),
                      ),
                    ),
                  )
                else
                  // 「指定」在框的正中间，就是认出来的卡片出播放键的位置。
                  Center(
                    child: MoButton(
                      key: ValueKey('mo-recent-assign-${card.key}'),
                      label: MoRecentText.assign,
                      small: true,
                      onTap: () => unawaited(_assign(card)),
                    ),
                  ),
              ],
              // 「更多」一直建着（菜单开着时鼠标移到菜单上，卡片不再悬停，键也不能拆掉）；不悬停、菜单没开时看不见。
              if (card.recognized)
                Positioned(
                  right: MoSpace.s3,
                  top: MoSpace.s3,
                  child: MoMenuButton(
                    tooltip: MoRecentText.more,
                    items: [
                      MoMenuButtonItem(MoRecentText.openSeries, () => widget.onOpenSeries(card.subjectId!), key: 'mo-recent-open-series'),
                      MoMenuButtonItem(MoRecentText.showInSources, () => widget.onOpenFolder(folder), key: 'mo-recent-show-folder'),
                    ],
                    builder: (context, open, onTap) => IgnorePointer(
                      ignoring: !(state.hovered || open),
                      child: Opacity(
                        opacity: state.hovered || open ? 1 : 0,
                        // 海报上的「更多」：半透明黑底、白色图标（稿子的 `.poster-more`）。
                        child: MoPressable(
                          key: ValueKey('mo-recent-more-${card.key}'),
                          onTap: onTap,
                          tooltip: MoRecentText.more,
                          semanticLabel: MoRecentText.more,
                          focusRadius: MoRadius.sm,
                          builder: (context, s) => Container(
                            width: MoSize.control.iconButtonSm,
                            height: MoSize.control.iconButtonSm,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: s.hovered || open ? 0.65 : 0.45),
                              borderRadius: BorderRadius.circular(MoRadius.sm),
                            ),
                            child: Icon(Icons.more_horiz_rounded, size: MoSize.icon.sm, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
        Text(_meta(card), maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
      ]),
    );
  }
}
