import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognition_ask.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

abstract final class MoUnrecognizedText {
  static const title = '未识别的文件';
  static const none = '没有未识别的文件';
  static String count(int n) => '$n 个文件';
  static String onlyFirst(int shown, int total) => '$total 个文件，先列出 $shown 个';
}

/// 右栏 ·「未识别的文件」：点「N 个未识别」进来。一行一个没对上番剧的视频，下面灰字写在哪个来源、
/// 哪个文件夹，行尾「指定」（单个文件的指定，和文件夹页里的一样）；点这一行进它所在的文件夹。
class MoUnrecognizedPage extends StatefulWidget {
  const MoUnrecognizedPage({super.key, required this.index, required this.onOpenFolder, this.correction, this.load, this.onChanged, this.recognition});

  /// 问一次要不要开识别用的设置（测试注入）。
  final MoRecognitionSettings? recognition;

  final MoFolderIndex index;
  final ValueChanged<String?> onOpenFolder;
  final MoLibraryCorrection? correction;

  /// 测试注入：读未识别的视频。
  final Future<List<MoFolderFile>> Function()? load;

  /// 指定以后（媒体库重读）。
  final VoidCallback? onChanged;

  @override
  State<MoUnrecognizedPage> createState() => _MoUnrecognizedPageState();
}

class _MoUnrecognizedPageState extends State<MoUnrecognizedPage> {
  List<MoFolderFile>? _files;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    widget.index.addListener(_reload);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.index.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final n = ++_loads;
    List<MoFolderFile> files;
    try {
      files = await (widget.load ?? () async => (await MoLibraryStore.instance()).unrecognizedVideos())();
    } catch (_) {
      files = const [];
    }
    if (mounted && n == _loads) setState(() => _files = files);
  }

  MoLibraryCorrection get _correction => widget.correction ?? MoLibraryCorrection();

  Future<void> _assign(MoFolderFile f) async {
    final group = await _correction.target(f.source, moRecognitionGroupDir(f.dirPath));
    if (group == null || !mounted) return;
    final changed = await moShowCorrectionDialog(
      context,
      group.forFile(f.relPath),
      correction: _correction,
      onOpenSettings: () => MoSettingsRouter.open(UnifiedSettingEntryIds.network),
    );
    if (!changed) return;
    await widget.index.refresh();
    await _load();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final px = moContentPaddingX(context);
    final files = _files;
    final total = widget.index.unrecognizedTotal;
    final meta = files == null
        ? ''
        : (total > files.length ? MoUnrecognizedText.onlyFirst(files.length, total) : MoUnrecognizedText.count(files.length));
    return ListView(
      key: const ValueKey('mo-unrecognized-page'),
      padding: EdgeInsets.fromLTRB(px, MoSize.layout.contentPaddingTop, px, MoSpace.s11),
      children: [
        MoFolderBar(
          segments: [
            ...moFolderSegments(null, onOpen: widget.onOpenFolder).map((s) => MoAddressSegment(s.label, icon: s.icon, onTap: () => widget.onOpenFolder(null))),
            const MoAddressSegment(MoUnrecognizedText.title),
          ],
          onUp: () => widget.onOpenFolder(null),
          actions: const [],
        ),
        const SizedBox(height: MoSpace.s3),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: MoSize.control.heightMd),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(meta, key: const ValueKey('mo-unrecognized-meta'), style: MoText.num(MoText.bodySm).copyWith(color: c.textTertiary)),
          ),
        ),
        const SizedBox(height: MoSpace.s4),
        // 识别关着：最上面一条「识别未开启」加「开启」（识别默认开，这一条给自己关掉的人）。
        MoRecognitionOffNotice(
          key: const ValueKey('mo-unrecognized-recognition-off'),
          unrecognized: files == null ? 0 : (total > files.length ? total : files.length),
          settings: widget.recognition,
          padding: const EdgeInsets.only(bottom: MoSpace.s5),
        ),
        if (files != null && files.isEmpty)
          Padding(
            key: const ValueKey('mo-unrecognized-none'),
            padding: const EdgeInsets.only(top: MoSpace.s11),
            child: Center(child: Text(MoUnrecognizedText.none, style: MoText.bodySm.copyWith(color: c.textSecondary))),
          )
        else if (files != null)
          Container(
            decoration: BoxDecoration(color: c.surfaceRaised, border: Border.all(color: c.borderSubtle), borderRadius: BorderRadius.circular(MoRadius.lg)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (i, f) in files.indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
                _row(context, f),
              ],
            ]),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, MoFolderFile f) {
    final c = context.mo;
    final node = widget.index.nodeOf(moFolderKey(f.source, f.dirPath));
    final where = [MoSourceName.of(f.source), if (f.dirPath.isNotEmpty) f.dirPath].join(' · ');
    return MoPressable(
      key: ValueKey('mo-unrecognized-${f.source.key}|${f.relPath}'),
      onTap: node == null ? null : () => widget.onOpenFolder(node.key),
      semanticLabel: '${f.name}，$where',
      builder: (context, state) => Container(
        height: 52,
        color: state.hovered ? c.stateHover : null,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s6),
        child: Row(children: [
          Icon(Icons.movie_outlined, size: MoSize.icon.sm, color: c.textSecondary),
          const SizedBox(width: MoSpace.s5),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: c.textPrimary)),
              const SizedBox(height: 2),
              Text(where, maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.caption.copyWith(color: c.textTertiary)),
            ]),
          ),
          const SizedBox(width: MoSpace.s5),
          MoButton(
            key: ValueKey('mo-unrecognized-assign-${f.source.key}|${f.relPath}'),
            label: MoFolderText.assignOne,
            kind: MoButtonKind.ghost,
            small: true,
            onTap: () => unawaited(_assign(f)),
          ),
        ]),
      ),
    );
  }
}
