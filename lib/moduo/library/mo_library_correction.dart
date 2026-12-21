import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 「这是哪部」对话框要显示的一个作品组。
class MoCorrectionTarget {
  const MoCorrectionTarget({
    required this.source,
    required this.groupDir,
    required this.files,
    required this.state,
    this.subjectId,
    this.title,
    this.candidates = const <({int id, String name, double score})>[],
    this.override,
    this.fileRelPath,
    this.reason,
  });

  /// 待确认、认不出的原因（摩多服务回的 `MoMatchReason`）；没有时 null。
  final String? reason;

  /// 待确认，而摩多服务说这可能不是番剧（改正表里标的）。对话框和待确认列表写「可能不是番剧」，由用户点。
  bool get maybeNotAnime => state == MoRecState.pending && reason == MoMatchReason.notAnime;

  /// 只指定这一个文件（文件夹看法里文件那一行的「指定」，6d）；null 是整个作品组。
  final String? fileRelPath;

  /// 同一个作品组里只改 [relPath] 这一个文件的目标。[subjectId]、[title]：预先选好的条目（番剧页「其他文件」的
  /// 「指定」预选这部番）。
  MoCorrectionTarget forFile(String relPath, {int? subjectId, String? title}) => MoCorrectionTarget(
        source: source,
        groupDir: groupDir,
        files: [for (final f in files) if (f.relPath == relPath) f],
        state: null,
        fileRelPath: relPath,
        subjectId: subjectId,
        title: title,
      );

  final MoSourceRef source;
  final String groupDir;
  final List<MoRecFile> files;

  /// 现在的状态；还没识别过时是 null。
  final MoRecState? state;
  final int? subjectId;

  /// 现在认成的番名。
  final String? title;

  /// 识别时存下的候选（待确认的就是从这里挑）。
  final List<({int id, String name, double score})> candidates;

  /// 现在的人工指定；没有时 null。
  final MoOverride? override;

  /// 文件夹名（作品组文件夹的最后一段）。
  /// 显示的名字：拆开的组（混着几部番的文件夹里的一部）写那一部的作品名；别的写文件夹名。
  String get folderName =>
      moGroupTitleOf(groupDir) ?? (groupDir.isEmpty ? MoSourceName.outline(source) : groupDir.split('/').last);
}

/// 改集数规则时的预览：前几个正片文件各对到哪一集。
class MoCorrectionPreview {
  const MoCorrectionPreview({required this.fileEpisode, this.match});
  final double fileEpisode;
  final MoRecFileMatch? match;
}

/// 人工改正：给「这是哪部」对话框用的读写。改完立刻按新的指定重新处理
/// 这一组；联网识别关着时能用缓存里的数据，没有缓存的等联网后。
class MoLibraryCorrection {
  MoLibraryCorrection({
    Future<MoLibraryStore> Function()? store,
    MoLibraryRecognition? recognition,
    Future<List<MoSourceRef>> Function()? sources,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _sourcesOf = sources ?? (() => MoLibrarySources.available()),
        recognition = recognition ?? MoLibraryRecognition.instance;

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<List<MoSourceRef>> Function() _sourcesOf;
  final MoLibraryRecognition recognition;
  Map<String, String>? _labels;

  /// 媒体库表里只存来源的 id；显示用连接的名字。
  Future<MoSourceRef> _labeled(MoSourceRef source) async {
    if (source.label.isNotEmpty || source.kind == MoSourceKind.local) return source;
    try {
      _labels ??= {for (final s in await _sourcesOf()) s.key: s.label};
    } catch (_) {
      _labels = const {};
    }
    final label = _labels![source.key] ?? '';
    return label.isEmpty ? source : MoSourceRef(source.kind, source.id, label: label);
  }

  bool get searchEnabled => recognition.settings.enabled;

  Future<MoBangumiRepository> _repository() async => recognition.repositoryFor(await _storeOf());

  /// 一个作品组现在的样子。
  Future<MoCorrectionTarget?> target(MoSourceRef source, String groupDir) async {
    final store = await _storeOf();
    final groups = await store.recognitionGroups();
    var g = groups
        .where((g) => g.source == source && g.group.groupDir == groupDir)
        .firstOrNull;
    if (g == null) {
      // 从文件夹页指定整个文件夹，而这个文件夹混着几部番、识别时拆开了（识别-混放文件夹分组）：几组合起来当这一个
      // 文件夹。指定以后整个文件夹有了人工指定，不再拆。
      final parts = [for (final x in groups) if (x.source == source && moGroupDirOf(x.group.groupDir) == groupDir) x];
      if (parts.isEmpty) return null;
      g = (source: source, group: MoRecGroup(groupDir: groupDir, files: [for (final x in parts) ...x.group.files]));
    }
    final detail = await store.groupDetail(source, groupDir);
    final override = (await store.overrides(source))
        .where((o) => o.scope == 'group' && o.relPath == groupDir)
        .firstOrNull;
    return MoCorrectionTarget(
      source: await _labeled(source),
      groupDir: groupDir,
      files: g.group.files,
      state: detail?.state,
      subjectId: detail?.subjectId,
      title: detail?.title ?? override?.subjectTitle,
      reason: detail?.reason,
      candidates: [
        for (final c in detail?.candidates ?? const <Map<String, Object?>>[])
          if (c['id'] is num)
            (
              id: (c['id'] as num).toInt(),
              name: (c['name'] as String?) ?? '',
              score: ((c['score'] as num?) ?? 0).toDouble(),
            ),
      ],
      override: override,
    );
  }

  /// 一个文件（单个文件指定用）：在哪个作品组就从哪组取，[subjectId]、[title] 是预先选好的条目（番剧页「其他文件」）。
  /// 文件不在库里时 null。
  Future<MoCorrectionTarget?> targetOfFile(MoSourceRef source, String relPath, {int? subjectId, String? title}) async {
    final store = await _storeOf();
    final groupDir = await store.groupKeyOfFile(source, relPath);
    if (groupDir == null) return null;
    final g = await target(source, groupDir);
    return g?.forFile(relPath, subjectId: subjectId, title: title);
  }

  /// 首页卡片（按播放路径）对应的作品组。
  Future<MoCorrectionTarget?> targetOfPlayablePath(String path) async {
    final store = await _storeOf();
    final g = await store.groupOfPlayablePath(path);
    if (g == null) return null;
    return target(g.source, g.groupDir);
  }

  /// 待确认的作品组。
  Future<List<MoCorrectionTarget>> pending() async {
    final store = await _storeOf();
    final out = <MoCorrectionTarget>[];
    for (final p in await store.pendingGroups()) {
      final t = await target(p.source, p.groupDir);
      if (t != null) out.add(t);
    }
    return out;
  }

  /// 没识别出来的作品组。
  Future<List<MoCorrectionTarget>> unmatched() async {
    final store = await _storeOf();
    final out = <MoCorrectionTarget>[];
    for (final p in await store.groupsInState(MoRecState.unmatched)) {
      final t = await target(p.source, p.groupDir);
      if (t != null) out.add(t);
    }
    return out;
  }

  /// 搜索框里填的是条目 id（纯数字）或条目链接时，取出 id；不是时 null。
  static int? subjectIdOf(String input) {
    final text = input.trim();
    if (RegExp(r'^\d{1,9}$').hasMatch(text)) return int.parse(text);
    final m = RegExp(r'(?:bgm\.tv|bangumi\.tv|chii\.in)/subject/(\d{1,9})', caseSensitive: false).firstMatch(text);
    return m == null ? null : int.parse(m[1]!);
  }

  /// 候选行的小海报：媒体库里下过的直接读；没有时联网识别开着才去 Bangumi 下
  /// （经过和识别同一个客户端：同意开关、限速、冷却）。拿不到时 null。
  Future<Uint8List?> posterOf(MoBgmSubject subject) async {
    // 成人向条目在开关关着时不显示海报。
    if (subject.nsfw && !MoNet.instance.showAdultNow) return null;
    try {
      final store = await _storeOf();
      final local = await store.poster(subject.id);
      final path = local?.path;
      if (path != null && await File(path).exists()) return await File(path).readAsBytes();
      final url = subject.imageUrl;
      if (url == null || url.isEmpty || !searchEnabled) return null;
      final repo = await _repository();
      return Uint8List.fromList(await repo.client.image(Uri.parse(url)));
    } catch (_) {
      return null;
    }
  }

  /// 自己输名字搜。联网识别关着时抛 [MoBangumiDisabled]（缓存里搜过的照样返回）。
  Future<List<MoBgmSubject>> search(String keyword) async {
    final repo = await _repository();
    return repo.search(keyword);
  }

  /// 条目详情（候选、按 id 填时用）。拿不到时 null。
  Future<MoBgmSubject?> subject(int id) async {
    final repo = await _repository();
    try {
      return await repo.subject(id);
    } on MoBangumiDisabled {
      return null;
    } on MoBangumiUnavailable {
      return null;
    }
  }

  /// 按给定的条目和集数规则，前几个正片文件各对到哪一集（缓存或联网）。
  Future<List<MoCorrectionPreview>> preview(
    MoCorrectionTarget target,
    MoBgmSubject subject, {
    int offset = 0,
    MoEpisodeMode mode = MoEpisodeMode.auto,
    int limit = 3,
  }) async {
    final repo = await _repository();
    final main = target.files.where((f) => f.isMain && f.episode != null).toList()
      ..sort((a, b) => a.episode!.compareTo(b.episode!));
    if (main.isEmpty) return const [];
    final matches = await MoRecognizer(repo)
        .mapEpisodes(subject, main.take(limit).toList(), offset: offset, mode: mode);
    return [
      for (final f in main.take(limit))
        MoCorrectionPreview(
          fileEpisode: f.episode!,
          match: (matches[f.relPath]?.episodeId == null) ? null : matches[f.relPath],
        ),
    ];
  }

  List<String> _names(MoCorrectionTarget t) => [
        for (final f in t.files) f.relPath.substring(f.relPath.lastIndexOf('/') + 1),
      ];

  /// 指定成某个条目（带集数规则）。
  Future<void> assign(
    MoCorrectionTarget target,
    MoBgmSubject subject, {
    int offset = 0,
    MoEpisodeMode mode = MoEpisodeMode.auto,
  }) async {
    final store = await _storeOf();
    final file = target.fileRelPath;
    await store.putOverride(
      target.source,
      MoOverride(
        relPath: file ?? target.groupDir,
        scope: file == null ? 'group' : 'file',
        subjectId: subject.id,
        subjectTitle: subject.displayName,
        episodeOffset: offset,
        episodeMode: mode,
        fileNames: _names(target),
      ),
    );
    await recognition.reprocessGroup(target.source, target.groupDir);
  }

  /// 几项一起指定到同一部（来源目录多选）：每一项照它自己的范围写人工指定（一个文件、整个作品组），集数按文件名里
  /// 解析出的集号对（自动对法、不偏移；对不上的只记番名，和单个文件指定一样）。每个作品组只重新处理一次；不在 [targets]
  /// 里的文件不动。返回撤销：把这几项的人工指定换回原来的样子（原来没有的删掉），再重新处理一次。
  Future<Future<void> Function()> assignMany(List<MoCorrectionTarget> targets, MoBgmSubject subject) async {
    final store = await _storeOf();
    final groups = <String, MoCorrectionTarget>{};
    final before = <String, ({MoSourceRef source, String relPath, MoOverride? old})>{};
    final existing = <String, List<MoOverride>>{};
    for (final t in targets) {
      final file = t.fileRelPath;
      final list = existing[t.source.key] ??= await store.overrides(t.source);
      final rel = file ?? t.groupDir;
      final scope = file == null ? 'group' : 'file';
      before['${t.source.key}|$rel'] ??=
          (source: t.source, relPath: rel, old: list.where((o) => o.relPath == rel && o.scope == scope).firstOrNull);
      await store.putOverride(
        t.source,
        MoOverride(
          relPath: file ?? t.groupDir,
          scope: file == null ? 'group' : 'file',
          subjectId: subject.id,
          subjectTitle: subject.displayName,
          fileNames: _names(t),
        ),
      );
      groups['${t.source.key}|${t.groupDir}'] = t;
    }
    Future<void> reprocessAll() async {
      for (final t in groups.values) {
        await recognition.reprocessGroup(t.source, t.groupDir);
      }
    }

    await reprocessAll();
    return () async {
      for (final b in before.values) {
        await store.deleteOverride(b.source, b.relPath);
        if (b.old != null) await store.putOverride(b.source, b.old!);
      }
      await reprocessAll();
    };
  }

  /// 标成「不是番剧」：不识别，当普通视频。
  Future<void> markNotAnime(MoCorrectionTarget target) async {
    final store = await _storeOf();
    final file = target.fileRelPath;
    await store.putOverride(
      target.source,
      MoOverride(relPath: file ?? target.groupDir, scope: file == null ? 'group' : 'file', ignored: true, fileNames: _names(target)),
    );
    await recognition.reprocessGroup(target.source, target.groupDir);
  }

  /// 撤销人工指定，回到自动识别（联网识别关着时只能用缓存里的搜索结果）。
  Future<void> revert(MoCorrectionTarget target) async {
    final store = await _storeOf();
    await store.deleteOverride(target.source, target.fileRelPath ?? target.groupDir);
    await recognition.reprocessGroup(target.source, target.groupDir);
  }
}
