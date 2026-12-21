import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart' show MoMenuButton, MoMenuButtonItem;
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

// 番剧页「剧集」里选中那一集的内容：集数、集名、状态，它的文件和能做的事。

abstract final class MoEpisodePanelText {
  static const play = '播放';
  static const locate = '打开位置';
  static const folder = '来源目录';
  static const assign = '指定';
  static const reidentify = '重新识别';
  static const wholeFolder = '整个文件夹';
  static const copyPath = '复制路径';
  static const find = '找片源';
  static const view = '查看';
  static const markWatched = '标为看过';
  static const markUnwatched = '标为未看';
  static const more = '更多';
}

/// 文件所在的文件夹，接在来源名后面写：没起名的来源名里已经带着文件夹（「本机 · Anime」），直接接上去。
String moEpisodeFilePlace(MoSubjectFile f) {
  final name = MoSourceName.of(f.source);
  final dir = f.dirPath.replaceAll('/', r'\');
  if (dir.isEmpty) return name;
  return name.startsWith('${MoSourceName.short(f.source)} · ') ? '$name\\$dir' : '$name · $dir';
}

String moEpisodeFileSize(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).round()} MB';
  return '${(b / 1024).round()} KB';
}

/// 「1080p 简繁外挂 HEVC 10bit」；文件名里一样都没写时是空串。
String moEpisodeFileSpec(String fileName) {
  final r = MoReleaseName.parse(fileName);
  final s = MoVersionSig.of(r);
  final subs = '${s.script?.label ?? ''}${s.pack?.label ?? ''}';
  return [if (r.resolution != null) r.resolution!, if (subs.isNotEmpty) subs, if (s.codecLabel != null) s.codecLabel!].join(' ');
}

/// 一个文件那一行灰字：「本机 · Anime\星屑邮局 · 1.4 GB · 1080p 简繁外挂」。
String moEpisodeFileMeta(MoSubjectFile f) {
  final spec = moEpisodeFileSpec(f.name);
  return [moEpisodeFilePlace(f), moEpisodeFileSize(f.size), if (spec.isNotEmpty) spec].join(' · ');
}

/// 一个文件，和它能做的事；做不了的是 null。
class MoEpisodeFileItem {
  const MoEpisodeFileItem(
      {required this.file, this.current = false, this.down = false, this.onPlay, this.onLocate, this.onFolder, this.canLocate = false, this.menu = const []});
  final MoSubjectFile file;

  /// 有几个文件时，「播放」会播的那个。
  final bool current;

  /// 它所在的来源现在连不上。
  final bool down;
  final VoidCallback? onPlay;

  /// 只有本机的文件有这个键。
  final bool canLocate;
  final VoidCallback? onLocate;
  final VoidCallback? onFolder;

  /// 「…」里的；空的不出这个键。
  final List<MoMenuButtonItem> menu;
}

class MoEpisodePanel extends StatelessWidget {
  const MoEpisodePanel({super.key, required this.cell, required this.now, required this.files, this.onFind, this.onView, this.onMark});

  final MoEpisodeCell cell;
  final DateTime now;
  final List<MoEpisodeFileItem> files;
  final VoidCallback? onFind;
  final VoidCallback? onView;

  /// 标为看过、标为未看；章节里没有的集标不了，是 null。
  final ValueChanged<bool>? onMark;

  /// 一个文件那么高：没有文件时也留这么高，换着点的时候下面不跳。
  static const double _fileHeight = MoSpace.s2 + 20 + 28;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final st = MoText.num(MoText.caption);
    final state = MoEpText.stateOf(cell);
    final d = cell.airdate;
    final mark = onMark;
    final several = files.length > 1;
    return Container(
      key: const ValueKey('mo-series-panel'),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      padding: const EdgeInsets.fromLTRB(MoSpace.s6, MoSpace.s5, MoSpace.s4, MoSpace.s5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 28,
          child: Row(children: [
            Expanded(
              child: Semantics(
                container: true,
                child: Row(children: [
                  Text(MoEpText.episode(cell.label),
                      key: const ValueKey('mo-series-panel-ep'), style: MoText.bodySm.copyWith(color: c.textPrimary, fontWeight: MoFont.bold)),
                  if (cell.title.isNotEmpty) ...[
                    const SizedBox(width: MoSpace.s5),
                    Flexible(
                      child: Text(cell.title,
                          key: const ValueKey('mo-series-panel-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MoText.bodySm.copyWith(color: c.textPrimary)),
                    ),
                  ],
                  if (d != null) ...[
                    const SizedBox(width: MoSpace.s5),
                    Text(MoEpText.airs(d, now: now), key: const ValueKey('mo-series-panel-air'), maxLines: 1, style: st.copyWith(color: c.textTertiary)),
                  ],
                ]),
              ),
            ),
            if (state.isNotEmpty) ...[
              const SizedBox(width: MoSpace.s5),
              Text(state,
                  key: const ValueKey('mo-series-panel-state'),
                  style: st.copyWith(color: cell.state == MoEpState.error ? c.statusDanger : c.textSecondary)),
            ],
            const SizedBox(width: MoSpace.s4),
            if (mark != null)
              _more('mo-series-panel-more', [
                MoMenuButtonItem(cell.watched ? MoEpisodePanelText.markUnwatched : MoEpisodePanelText.markWatched, () => mark(!cell.watched),
                    key: 'mo-series-panel-mark'),
              ])
            else
              SizedBox(width: MoSize.control.iconButtonSm),
          ]),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _fileHeight),
          child: files.isNotEmpty
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, f) in files.indexed) _file(context, f, i, several: several),
                ])
              : Align(alignment: Alignment.topLeft, child: _noFile()),
        ),
      ]),
    );
  }

  static Widget _more(String key, List<MoMenuButtonItem> items) => MoMenuButton(
        key: ValueKey(key),
        items: items,
        tooltip: MoEpisodePanelText.more,
        builder: (context, open, onTap) =>
            MoIconButton(icon: Icons.more_horiz_rounded, small: true, tooltip: MoEpisodePanelText.more, selected: open, onTap: onTap),
      );

  /// 没有文件时的那一个键：在下载、出错的去看任务；别的去找片源；还没放送的没有。
  Widget _noFile() {
    final (String, String, VoidCallback?)? key = switch (cell.state) {
      MoEpState.loading || MoEpState.error => ('mo-series-panel-view', MoEpisodePanelText.view, onView),
      MoEpState.pending when !cell.aired => null,
      _ => ('mo-series-panel-find', MoEpisodePanelText.find, onFind),
    };
    if (key == null || key.$3 == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: MoSpace.s2),
      child: MoButton(key: ValueKey(key.$1), label: key.$2, small: true, onTap: key.$3),
    );
  }

  /// 两行：完整的文件名，放不下换行写全；下面左边灰字，右边是键。
  Widget _file(BuildContext context, MoEpisodeFileItem it, int i, {required bool several}) {
    final c = context.mo;
    final f = it.file;
    final id = f.relPath;
    Widget key(String name, String label, VoidCallback? onTap) =>
        MoButton(key: ValueKey('mo-series-file-$name-$id'), label: label, kind: MoButtonKind.ghost, small: true, onTap: onTap);
    final meta = moEpisodeFileMeta(f);
    final name = Text(f.name,
        key: ValueKey('mo-series-file-$id'),
        style: MoText.bodySm.copyWith(color: it.down ? c.textTertiary : c.textPrimary));
    return Padding(
      padding: EdgeInsets.only(top: i == 0 ? MoSpace.s2 : MoSpace.s4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (several)
          SizedBox(
            width: 24,
            child: it.current
                ? Padding(
                    padding: const EdgeInsets.only(top: 2, right: MoSpace.s4),
                    child: Icon(Icons.check_rounded, key: ValueKey('mo-series-file-current-$id'), size: MoSize.icon.sm, color: c.accentDefault))
                : null,
          ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.only(right: MoSpace.s4), child: name),
            SizedBox(
              height: 28,
              child: Row(children: [
                Expanded(
                  child: Tooltip(
                    message: meta,
                    excludeFromSemantics: true,
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text(meta,
                        key: ValueKey('mo-series-file-meta-$id'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoText.num(MoText.caption).copyWith(color: c.textTertiary)),
                  ),
                ),
                const SizedBox(width: MoSpace.s5),
                key('play', MoEpisodePanelText.play, it.onPlay),
                if (it.canLocate) key('locate', MoEpisodePanelText.locate, it.onLocate),
                key('folder', MoEpisodePanelText.folder, it.onFolder),
                const SizedBox(width: MoSpace.s1),
                if (it.menu.isNotEmpty) _more('mo-series-file-more-$id', it.menu) else SizedBox(width: MoSize.control.iconButtonSm),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
