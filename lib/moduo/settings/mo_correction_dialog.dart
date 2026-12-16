import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

/// 文案（人工改正）。
abstract final class MoCorrectionText {
  static const title = '指定番剧';
  static const listTitle = '待处理的文件夹';
  static const sectionPending = '待确认';
  static const sectionUnmatched = '未识别';
  static const listEmpty = '没有待处理的文件夹';
  static const confirm = '确认';
  static const change = '改…';
  static const assign = '指定…';
  static const candidates = '候选';
  static const maybeNotAnime = '可能不是番剧';
  static const noCandidates = '没有候选，可搜索';
  static const searchHint = '番名、Bangumi 条目 id 或链接';
  static const search = '搜索';
  static const searchOff = '识别未开启，无法搜索';
  static const goSettings = '去设置';
  static String get searchFailed => moWithName('搜索失败：连不上', MoNet.instance.sourceName);
  static const searchNone = '没有结果';
  static const episodes = '集数对应';
  static const modeAuto = '自动';
  static const modeEp = '文件集号即本季集号';
  static const modeSort = '文件集号接续前几季';
  static const modeCustom = '自定义';
  static const customFile = '文件第';
  static const customSeason = '集 对应本季第';
  static const customEnd = '集';
  static const notAnime = '不是番剧';
  static const revert = '恢复自动';
  static const cancel = '取消';
  static const save = '保存';
  static const close = '关闭';

  static String files(int n, String source) => '$n 个视频 · $source';

  /// 来源目录多选以后一起指定。
  static String batchHead(int items, int videos, String source) => '已选 $items 项 · $videos 个视频 · $source';
  static String batchSave(int videos) => '指定 $videos 个文件';
  static const batchNote = '集数按文件名里的集号对，对不上的只记番名';
  static String batchDone(int videos, String title) => '$videos 个文件已指定为「$title」';
  static const undo = '撤销';
  static String firstCandidate(String name) => '可能是 $name';
  static String nowAuto(String t) => '当前：$t（自动）';
  static String nowManual(String t) => '当前：$t（手动）';
  static const nowPending = '当前：待确认';
  static const nowUnmatched = '当前：未识别';
  static const nowIgnored = '当前：非番剧';
  static const nowNone = '当前：未识别';
  static String mismatch(int n) => '$n 集超出本季集数';
  static String previewLine(String file, String? target) =>
      target == null ? '第 $file 集 → 无对应' : '第 $file 集 → $target';
}

/// 来源写连接名；本机写「本机」。
String _sourceLabel(MoSourceRef s) => switch (s.kind) {
      MoSourceKind.local => '本机',
      MoSourceKind.webdav => s.label.isEmpty ? 'WebDAV' : s.label,
      MoSourceKind.smb => s.label.isEmpty ? 'SMB' : s.label,
    };

String _subjectMeta(MoBgmSubject s) => [
      if (s.year != null) '${s.year}',
      if (s.platform.isNotEmpty) s.platform,
      if (s.eps > 0) '${s.eps} 集',
    ].join(' · ');

/// 打开「这是哪部」。改了返回 true。识别关着时点「去设置」会关掉对话框、
/// 打开 设置 → 网络（识别的开关在那里；[onOpenSettings]；已经在设置里时不传，关掉就是回去）。
Future<bool> moShowCorrectionDialog(
  BuildContext context,
  MoCorrectionTarget target, {
  MoLibraryCorrection? correction,
  VoidCallback? onOpenSettings,
}) async {
  final result = await showInViewDialog<Object>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoCorrectionDialog(target: target, correction: correction ?? MoLibraryCorrection()),
  );
  if (result == MoCorrectionDialog.openSettings) {
    onOpenSettings?.call();
    return false;
  }
  return result == true;
}

/// 来源目录多选以后的「指定番剧」：选中的视频和作品文件夹一起指定到同一部，集数按各自文件名里的集号对。对话框照
/// 「这是哪部？」，去掉集数对法、「不是番剧」「恢复自动」；主按钮写「指定 N 个文件」，对话框本身就是确认。指定了返回结果（带撤销），
/// 没指定返回 null。
Future<MoBatchAssigned?> moShowBatchCorrectionDialog(
  BuildContext context,
  List<MoCorrectionTarget> targets, {
  required int selected,
  List<MoCorrectionTarget> hints = const [],
  MoLibraryCorrection? correction,
  VoidCallback? onOpenSettings,
}) async {
  final first = targets.first;
  final seen = <String>{};
  final candidates = <({int id, String name, double score})>[];
  // 候选：各项现在认成的、存下的候选；[hints] 是选中的文件所在的作品组（单个文件的目标里没有候选）。
  for (final t in [...targets, ...hints]) {
    for (final c in [if (t.subjectId != null) (id: t.subjectId!, name: t.title ?? '', score: 1.0), ...t.candidates]) {
      if (seen.add('${c.id}')) candidates.add(c);
    }
  }
  final files = <String, MoRecFile>{};
  for (final t in targets) {
    for (final f in t.files) {
      files['${t.source.key}|${f.relPath}'] = f;
    }
  }
  final subjects = {for (final t in targets) t.subjectId};
  final firstTitle = candidates.isEmpty ? null : candidates.first.name;
  final merged = MoCorrectionTarget(
    source: first.source,
    groupDir: first.groupDir,
    files: files.values.toList(),
    state: null,
    subjectId: subjects.length == 1 ? subjects.single : null,
    title: subjects.length == 1 ? (first.title ?? firstTitle) : null,
    candidates: candidates,
  );
  final result = await showInViewDialog<Object>(
    context: context,
    barrierColor: context.mo.scrimModal,
    builder: (_) => MoCorrectionDialog(
      target: merged,
      correction: correction ?? MoLibraryCorrection(),
      batch: targets,
      batchSelected: selected,
    ),
  );
  if (result == MoCorrectionDialog.openSettings) {
    onOpenSettings?.call();
    return null;
  }
  return result is MoBatchAssigned ? result : null;
}

/// 一起指定做完：指成了哪部、几个文件、怎么撤销。
class MoBatchAssigned {
  const MoBatchAssigned(this.title, this.files, this.undo);
  final String title;
  final int files;
  final Future<void> Function() undo;
}

/// 打开「待确认和没识别出来的」列表。「改…」「指定…」打开的「这是哪部？」替换
/// 列表，保存或取消之后回到列表。
Future<void> moShowPendingDialog(BuildContext context, {MoLibraryCorrection? correction}) async {
  final c = correction ?? MoLibraryCorrection();
  while (true) {
    if (!context.mounted) return;
    final next = await showInViewDialog<MoCorrectionTarget>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoPendingDialog(correction: c),
    );
    if (next == null || !context.mounted) return;
    final result = await showInViewDialog<Object>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (_) => MoCorrectionDialog(target: next, correction: c),
    );
    // 「去设置」：已经在设置的媒体来源里，关掉就是回去。
    if (result == MoCorrectionDialog.openSettings) return;
  }
}

enum _EpChoice { auto, ep, sort, custom }

/// 「这是哪部」对话框（560 宽）。
class MoCorrectionDialog extends StatefulWidget {
  const MoCorrectionDialog({super.key, required this.target, required this.correction, this.batch, this.batchSelected = 0});

  final MoCorrectionTarget target;
  final MoLibraryCorrection correction;

  /// 来源目录多选以后一起指定（[moShowBatchCorrectionDialog]）：每一项各写各的人工指定；[target] 是合起来给对话框看的。
  final List<MoCorrectionTarget>? batch;

  /// 选中了几项（对话框顶上那行）。
  final int batchSelected;

  /// 对话框因为「去设置」关掉时的返回值。
  static const Object openSettings = #moCorrectionOpenSettings;

  @override
  State<MoCorrectionDialog> createState() => _MoCorrectionDialogState();
}

class _MoCorrectionDialogState extends State<MoCorrectionDialog> {
  final _search = TextEditingController();
  final _fileEp = TextEditingController();
  final _seasonEp = TextEditingController(text: '1');
  final List<MoBgmSubject> _choices = [];
  final Map<int, Uint8List?> _posters = {};
  int? _selected;
  bool _searching = false;
  String? _searchMessage;
  _EpChoice _choice = _EpChoice.auto;
  List<MoCorrectionPreview> _preview = const [];
  Timer? _previewTimer;
  bool _busy = false;

  MoCorrectionTarget get _t => widget.target;
  bool get _isBatch => widget.batch != null;
  bool get _hasEpisodes => !_isBatch && _t.files.any((f) => f.isMain && f.episode != null);
  bool get _ignored => _t.override?.ignored == true || _t.state == MoRecState.ignored;

  double? get _firstEpisode {
    final eps = [for (final f in _t.files) if (f.isMain && f.episode != null) f.episode!]..sort();
    return eps.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    final o = _t.override;
    final first = (_firstEpisode ?? 1).round();
    _fileEp.text = '$first';
    if (o != null && !o.ignored) {
      if (o.episodeOffset != 0) {
        _choice = _EpChoice.custom;
        _seasonEp.text = '${first + o.episodeOffset}';
      } else {
        _choice = switch (o.episodeMode) {
          MoEpisodeMode.ep => _EpChoice.ep,
          MoEpisodeMode.sort => _EpChoice.sort,
          MoEpisodeMode.auto => _EpChoice.auto,
        };
      }
    }
    // 现在认成的、存下的候选，先用名字占位，详情（年份、类型、集数、海报）再补上。
    final ids = <int>[
      if (o?.subjectId != null) o!.subjectId!,
      if (_t.subjectId != null) _t.subjectId!,
      for (final c in _t.candidates) c.id,
    ];
    final names = {for (final c in _t.candidates) c.id: c.name};
    for (final id in ids) {
      if (_choices.any((s) => s.id == id)) continue;
      _choices.add(MoBgmSubject(
          id: id, name: names[id] ?? (id == _t.subjectId ? (_t.title ?? '') : (o?.subjectTitle ?? ''))));
    }
    _selected = o?.subjectId ?? _t.subjectId ?? (_choices.isEmpty ? null : _choices.first.id);
    unawaited(_loadDetails());
    _schedulePreview();
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _search.dispose();
    _fileEp.dispose();
    _seasonEp.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    for (var i = 0; i < _choices.length; i++) {
      final s = await widget.correction.subject(_choices[i].id);
      if (!mounted) return;
      if (s != null) setState(() => _choices[i] = s);
      unawaited(_loadPoster(_choices[i]));
    }
  }

  Future<void> _loadPoster(MoBgmSubject s) async {
    if (_posters.containsKey(s.id)) return;
    _posters[s.id] = null;
    final bytes = await widget.correction.posterOf(s);
    if (mounted && bytes != null) setState(() => _posters[s.id] = bytes);
  }

  MoBgmSubject? get _selectedSubject {
    for (final s in _choices) {
      if (s.id == _selected) return s;
    }
    return null;
  }

  int _num(TextEditingController c) => (int.tryParse(c.text.trim()) ?? 0).clamp(0, 9999);

  /// 偏移由「文件的第 a 集是这一季的第 b 集」算出来，不让用户填正负数。
  int get _offset => _choice == _EpChoice.custom ? _num(_seasonEp) - _num(_fileEp) : 0;

  MoEpisodeMode get _mode => switch (_choice) {
        _EpChoice.auto => MoEpisodeMode.auto,
        _EpChoice.ep || _EpChoice.custom => MoEpisodeMode.ep,
        _EpChoice.sort => MoEpisodeMode.sort,
      };

  void _schedulePreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 250), () => unawaited(_runPreview()));
  }

  Future<void> _runPreview() async {
    final s = _selectedSubject;
    if (s == null || !_hasEpisodes) {
      if (mounted) setState(() => _preview = const []);
      return;
    }
    try {
      // 全部正片都算一遍：前两行给人看，其余用来数对不上的集。
      final p = await widget.correction.preview(_t, s, offset: _offset, mode: _mode, limit: 9999);
      if (mounted) setState(() => _preview = p);
    } catch (_) {
      if (mounted) setState(() => _preview = const []);
    }
  }

  void _put(MoBgmSubject s) {
    _choices.removeWhere((c) => c.id == s.id);
    _choices.insert(0, s);
    unawaited(_loadPoster(s));
  }

  Future<void> _doSearch() async {
    final keyword = _search.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _searching = true;
      _searchMessage = null;
    });
    try {
      // 纯数字或条目链接：那个条目排第一行；纯数字也照番名搜一次（「86」这种）。
      final id = MoLibraryCorrection.subjectIdOf(keyword);
      final isLink = id != null && !RegExp(r'^\d+$').hasMatch(keyword);
      final results = isLink ? <MoBgmSubject>[] : await widget.correction.search(keyword);
      final byId = id == null ? null : await widget.correction.subject(id);
      if (!mounted) return;
      setState(() {
        for (final s in results.reversed) {
          _put(s);
        }
        if (byId != null) _put(byId);
        final top = byId ?? results.firstOrNull;
        if (top != null) _selected = top.id;
        _searchMessage = top == null ? MoCorrectionText.searchNone : null;
      });
      _schedulePreview();
    } on MoBangumiDisabled {
      if (mounted) setState(() => _searchMessage = MoCorrectionText.searchOff);
    } catch (_) {
      if (mounted) setState(() => _searchMessage = MoCorrectionText.searchFailed);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        BlurSnackBar.show(context, '没能保存：$e');
      }
    }
  }

  /// 一起指定：对话框本身就是确认，不另弹；关掉以后出提示条，带「撤销」。
  Future<void> _saveBatch(MoBgmSubject subject) async {
    setState(() => _busy = true);
    try {
      final undo = await widget.correction.assignMany(widget.batch!, subject);
      if (!mounted) return;
      Navigator.of(context).pop(MoBatchAssigned(subject.displayName, _t.files.length, undo));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        BlurSnackBar.show(context, '没能保存：$e');
      }
    }
  }

  String _nowLine() {
    final o = _t.override;
    if (o != null && o.ignored) return MoCorrectionText.nowIgnored;
    final title = _t.title ?? o?.subjectTitle ?? '';
    return switch (_t.state) {
      MoRecState.auto => MoCorrectionText.nowAuto(title),
      MoRecState.manual => MoCorrectionText.nowManual(title),
      MoRecState.pending => MoCorrectionText.nowPending,
      MoRecState.unmatched => MoCorrectionText.nowUnmatched,
      MoRecState.ignored => MoCorrectionText.nowIgnored,
      _ => MoCorrectionText.nowNone,
    };
  }

  Widget _numberInput(String key, TextEditingController controller) => MoTextInput(
        key: ValueKey(key),
        controller: controller,
        width: 64,
        onChanged: (_) => _schedulePreview(),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final online = widget.correction.searchEnabled;
    final label = MoText.caption.copyWith(color: c.textTertiary);
    final heading = MoText.bodySm.copyWith(color: c.textSecondary);
    final subject = _selectedSubject;
    final mismatches = _preview.where((p) => p.match == null).length;
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoCorrectionText.title,
      showClose: true,
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 580),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  _isBatch
                      ? MoCorrectionText.batchHead(widget.batchSelected, _t.files.length, _sourceLabel(_t.source))
                      : '${_t.folderName} · ${MoCorrectionText.files(_t.files.length, _sourceLabel(_t.source))}',
                  key: const ValueKey('mo-correction-head'),
                  style: MoText.bodySm.copyWith(color: c.textSecondary)),
              if (!_isBatch) ...[
                const SizedBox(height: MoSpace.s3),
                Text(_nowLine(), key: const ValueKey('mo-correction-now'), style: label),
              ],
              const SizedBox(height: MoSpace.s6),
              // 摩多服务说这组可能不是番剧（待确认的原因）：候选上方一行灰字，「不是番剧」照旧由用户点。
              if (_t.maybeNotAnime) ...[
                Text(MoCorrectionText.maybeNotAnime, key: const ValueKey('mo-correction-maybe-not-anime'), style: label),
                const SizedBox(height: MoSpace.s3),
              ],
              Text(MoCorrectionText.candidates, style: heading),
              const SizedBox(height: MoSpace.s3),
              Container(
                constraints: const BoxConstraints(maxHeight: 232),
                decoration: BoxDecoration(
                  color: c.surfaceSunken,
                  border: Border.all(color: c.borderDefault),
                  borderRadius: BorderRadius.circular(MoRadius.md),
                ),
                child: _choices.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(MoSpace.s5),
                        child: Text(MoCorrectionText.noCandidates, style: label),
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: MoSpace.s2),
                        children: [
                          for (final s in _choices)
                            _CandidateRow(
                              key: ValueKey('mo-correction-candidate-${s.id}'),
                              subject: s,
                              poster: _posters[s.id],
                              selected: s.id == _selected,
                              onTap: () {
                                setState(() => _selected = s.id);
                                _schedulePreview();
                              },
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: MoSpace.s5),
              Row(children: [
                Expanded(
                  child: MoTextInput(
                    key: const ValueKey('mo-correction-search'),
                    controller: _search,
                    hint: MoCorrectionText.searchHint,
                    icon: Icons.search_rounded,
                    readOnly: !online,
                    onSubmitted: online ? (_) => unawaited(_doSearch()) : null,
                  ),
                ),
                const SizedBox(width: MoSpace.s4),
                MoButton(
                  label: MoCorrectionText.search,
                  small: true,
                  onTap: online && !_searching ? () => unawaited(_doSearch()) : null,
                ),
              ]),
              if (!online || _searchMessage != null) ...[
                const SizedBox(height: MoSpace.s3),
                Row(children: [
                  Flexible(
                    child: Text(_searchMessage ?? MoCorrectionText.searchOff,
                        key: const ValueKey('mo-correction-search-note'), style: label),
                  ),
                  if (!online) ...[
                    const SizedBox(width: MoSpace.s3),
                    MoButton(
                      key: const ValueKey('mo-correction-go-settings'),
                      label: MoCorrectionText.goSettings,
                      kind: MoButtonKind.ghost,
                      small: true,
                      onTap: () => Navigator.of(context).pop(MoCorrectionDialog.openSettings),
                    ),
                  ],
                ]),
              ],
              // 集数一组只在选了条目时出现。
              if (_hasEpisodes && subject != null) ...[
                const SizedBox(height: MoSpace.s6),
                Text(MoCorrectionText.episodes, style: heading),
                const SizedBox(height: MoSpace.s3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: MoSelect<_EpChoice>(
                    key: const ValueKey('mo-correction-mode'),
                    value: _choice,
                    semanticLabel: MoCorrectionText.episodes,
                    options: const [
                      MoSelectOption(_EpChoice.auto, MoCorrectionText.modeAuto),
                      MoSelectOption(_EpChoice.ep, MoCorrectionText.modeEp),
                      MoSelectOption(_EpChoice.sort, MoCorrectionText.modeSort),
                      MoSelectOption(_EpChoice.custom, MoCorrectionText.modeCustom),
                    ],
                    onChanged: (v) {
                      setState(() => _choice = v);
                      _schedulePreview();
                    },
                  ),
                ),
                if (_choice == _EpChoice.custom) ...[
                  const SizedBox(height: MoSpace.s3),
                  Row(children: [
                    Text(MoCorrectionText.customFile, style: heading),
                    const SizedBox(width: MoSpace.s3),
                    _numberInput('mo-correction-file-ep', _fileEp),
                    const SizedBox(width: MoSpace.s3),
                    Text(MoCorrectionText.customSeason, style: heading),
                    const SizedBox(width: MoSpace.s3),
                    _numberInput('mo-correction-season-ep', _seasonEp),
                    const SizedBox(width: MoSpace.s3),
                    Text(MoCorrectionText.customEnd, style: heading),
                  ]),
                ],
                if (_preview.isNotEmpty) ...[
                  const SizedBox(height: MoSpace.s3),
                  for (final p in _preview.take(2))
                    Text(
                      MoCorrectionText.previewLine(
                        moFormatEpisodeNumber(p.fileEpisode),
                        p.match == null
                            ? null
                            : [
                                if (p.match!.episodeNumber != null)
                                  '第 ${moFormatEpisodeNumber(p.match!.episodeNumber!)} 集',
                                if (p.match!.episodeTitle.isNotEmpty) p.match!.episodeTitle,
                              ].join(' · '),
                      ),
                      style: label,
                    ),
                  if (mismatches > 0)
                    Text(MoCorrectionText.mismatch(mismatches),
                        key: const ValueKey('mo-correction-mismatch'),
                        style: MoText.caption.copyWith(color: c.statusWarning)),
                ],
              ],
              // 一起指定：主按钮上面一行灰字说集数怎么对。
              if (_isBatch && subject != null) ...[
                const SizedBox(height: MoSpace.s6),
                Text(MoCorrectionText.batchNote, key: const ValueKey('mo-correction-batch-note'), style: label),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!_ignored && !_isBatch)
          MoButton(
            key: const ValueKey('mo-correction-not-anime'),
            label: MoCorrectionText.notAnime,
            kind: MoButtonKind.ghost,
            onTap: _busy ? null : () => unawaited(_act(() => widget.correction.markNotAnime(_t))),
          ),
        if (_t.override != null && !_isBatch)
          MoButton(
            key: const ValueKey('mo-correction-revert'),
            label: MoCorrectionText.revert,
            kind: MoButtonKind.ghost,
            onTap: _busy ? null : () => unawaited(_act(() => widget.correction.revert(_t))),
          ),
        const Spacer(),
        MoButton(
          label: MoCorrectionText.cancel,
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(false),
        ),
        MoButton(
          key: const ValueKey('mo-correction-save'),
          label: _isBatch ? MoCorrectionText.batchSave(_t.files.length) : MoCorrectionText.save,
          kind: MoButtonKind.primary,
          onTap: _busy || subject == null
              ? null
              : _isBatch
                  ? () => unawaited(_saveBatch(subject))
                  : () => unawaited(_act(() => widget.correction.assign(_t, subject, offset: _offset, mode: _mode))),
        ),
      ],
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    super.key,
    required this.subject,
    required this.poster,
    required this.selected,
    required this.onTap,
  });

  final MoBgmSubject subject;
  final Uint8List? poster;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final meta = _subjectMeta(subject);
    final original = subject.nameCn.isNotEmpty && subject.name.isNotEmpty ? subject.name : '';
    return MoPressable(
      onTap: onTap,
      semanticLabel: subject.displayName,
      builder: (context, state) => Container(
        color: state.hovered ? c.surfaceRaised : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5, vertical: MoSpace.s3),
        child: Row(children: [
          Icon(
            selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
            size: 16,
            color: selected ? c.accentDefault : c.textTertiary,
          ),
          const SizedBox(width: MoSpace.s4),
          // 32×48 小海报，圆角 2；没到时是空块，不转圈。
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              width: 32,
              height: 48,
              child: poster == null
                  ? ColoredBox(color: c.surfaceRaised)
                  : Image.memory(poster!, fit: BoxFit.cover, gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => ColoredBox(color: c.surfaceRaised)),
            ),
          ),
          const SizedBox(width: MoSpace.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(subject.displayName.isEmpty ? '条目 ${subject.id}' : subject.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.bodySm.copyWith(color: c.textPrimary)),
                if (original.isNotEmpty || meta.isNotEmpty)
                  Text([if (original.isNotEmpty) original, if (meta.isNotEmpty) meta].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.caption.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// 「待确认和没识别出来的」列表（560 宽）。点「改…」「指定…」时带着那一组关掉，
/// 由 [moShowPendingDialog] 换成「这是哪部？」。
class MoPendingDialog extends StatefulWidget {
  const MoPendingDialog({super.key, required this.correction});

  final MoLibraryCorrection correction;

  @override
  State<MoPendingDialog> createState() => _MoPendingDialogState();
}

class _MoPendingDialogState extends State<MoPendingDialog> {
  List<MoCorrectionTarget>? _pending;
  List<MoCorrectionTarget>? _unmatched;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final pending = await widget.correction.pending();
    final unmatched = await widget.correction.unmatched();
    if (mounted) {
      setState(() {
        _pending = pending;
        _unmatched = unmatched;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _confirm(MoCorrectionTarget t) => _run(() async {
        final first = t.candidates.firstOrNull;
        if (first == null) return;
        final subject = await widget.correction.subject(first.id) ?? MoBgmSubject(id: first.id, name: first.name);
        await widget.correction.assign(t, subject);
      });

  Widget _row(BuildContext context, MoCorrectionTarget t, {required bool pending}) {
    final c = context.mo;
    return Padding(
      key: ValueKey('mo-pending-${t.groupDir}'),
      padding: const EdgeInsets.symmetric(vertical: MoSpace.s3),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t.folderName,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              Text(
                [
                  MoCorrectionText.files(t.files.length, _sourceLabel(t.source)),
                  if (pending && t.maybeNotAnime)
                    MoCorrectionText.maybeNotAnime
                  else if (pending && t.candidates.isNotEmpty)
                    MoCorrectionText.firstCandidate(t.candidates.first.name),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoText.caption.copyWith(color: c.textTertiary),
              ),
            ],
          ),
        ),
        const SizedBox(width: MoSpace.s5),
        if (pending) ...[
          if (t.candidates.isNotEmpty)
            MoButton(
              key: ValueKey('mo-pending-confirm-${t.groupDir}'),
              label: MoCorrectionText.confirm,
              small: true,
              onTap: _busy ? null : () => unawaited(_confirm(t)),
            ),
          const SizedBox(width: MoSpace.s3),
          MoButton(
            key: ValueKey('mo-pending-change-${t.groupDir}'),
            label: MoCorrectionText.change,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: _busy ? null : () => Navigator.of(context).pop(t),
          ),
        ] else ...[
          MoButton(
            key: ValueKey('mo-unmatched-not-anime-${t.groupDir}'),
            label: MoCorrectionText.notAnime,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: _busy ? null : () => unawaited(_run(() => widget.correction.markNotAnime(t))),
          ),
          const SizedBox(width: MoSpace.s3),
          MoButton(
            key: ValueKey('mo-unmatched-assign-${t.groupDir}'),
            label: MoCorrectionText.assign,
            small: true,
            onTap: _busy ? null : () => Navigator.of(context).pop(t),
          ),
        ],
      ]),
    );
  }

  Widget _section(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(top: MoSpace.s3, bottom: MoSpace.s2),
        child: Text(title, style: MoText.caption.copyWith(color: context.mo.textSecondary)),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final pending = _pending;
    final unmatched = _unmatched;
    final loaded = pending != null && unmatched != null;
    final empty = loaded && pending.isEmpty && unmatched.isEmpty;
    return MoDialogFrame(
      width: MoSize.layout.dialogWidthMd,
      title: MoCorrectionText.listTitle,
      showClose: true,
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 440),
        child: !loaded
            ? const SizedBox(height: 48)
            : empty
                ? Text(MoCorrectionText.listEmpty, style: MoText.bodySm.copyWith(color: c.textTertiary))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      // 是 0 的那段不出。
                      if (pending.isNotEmpty) ...[
                        _section(context, MoCorrectionText.sectionPending),
                        for (final t in pending) _row(context, t, pending: true),
                      ],
                      if (unmatched.isNotEmpty) ...[
                        _section(context, MoCorrectionText.sectionUnmatched),
                        for (final t in unmatched) _row(context, t, pending: false),
                      ],
                    ],
                  ),
      ),
      actions: [
        MoButton(
          label: MoCorrectionText.close,
          kind: MoButtonKind.ghost,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
