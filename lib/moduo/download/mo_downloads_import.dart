import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';

/// 一个任务下完之后入库到了哪一步。
enum MoImportState {
  /// 还没下完。
  notFinished,

  /// 正在扫描和识别。
  working,

  /// 已经扫进媒体库并识别过。
  imported,

  /// 能对应到摩多的目录，但那个目录不在扫描范围里：不读，提示用户去勾选。
  notInScope,

  /// qBittorrent 的这个路径还没对应到摩多的来源。
  unmapped,

  /// 扫描出错（来源连不上等）。
  failed,
}

class MoImportOutcome {
  const MoImportOutcome(this.state, {this.source, this.relPath, this.message = ''});
  final MoImportState state;
  final MoSourceRef? source;

  /// 摩多来源里的文件夹（下完的视频所在的那一个）。
  final String? relPath;
  final String message;
}

/// 下完入库：qBittorrent 的保存路径按「路径对应」换成摩多的来源和
/// 目录；目录在勾选的扫描范围里才增量扫**那一个文件夹**、识别**那一组**；不在的
/// 一个字节也不读（[MoLibraryScanner.scanFolder] 也会再挡一次）。
class MoDownloadsImport {
  MoDownloadsImport({
    MoDownloadsSettings? settings,
    MoLibraryScanner? scanner,
    Future<MoLibraryStore> Function()? store,
    MoLibraryRecognition? recognition,
  })  : settings = settings ?? MoDownloadsSettings(),
        _scanner = scanner,
        _storeOf = store ?? MoLibraryStore.instance,
        _recognition = recognition;

  final MoDownloadsSettings settings;
  final MoLibraryScanner? _scanner;
  final Future<MoLibraryStore> Function() _storeOf;
  final MoLibraryRecognition? _recognition;

  MoLibraryScanner get scanner => _scanner ?? MoLibraryScanner.instance;
  MoLibraryRecognition get recognition => _recognition ?? MoLibraryRecognition.instance;

  static const _videoExtensions = {
    'mkv', 'mp4', 'avi', 'ts', 'm2ts', 'webm', 'mov', 'flv', 'rmvb', 'wmv', 'm4v', 'iso',
  };

  /// 视频所在的文件夹（qBittorrent 那边的路径）：单文件任务是文件的上一级，
  /// 多文件任务是任务文件夹本身。
  static String folderOf(MoQbitTorrent t) {
    final content = (t.contentPath.isNotEmpty ? t.contentPath : t.savePath).replaceAll('\\', '/');
    final last = content.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
    final dot = last.lastIndexOf('.');
    final ext = dot < 0 ? '' : last.substring(dot + 1).toLowerCase();
    if (_videoExtensions.contains(ext)) {
      final cut = content.lastIndexOf('/');
      return cut <= 0 ? '/' : content.substring(0, cut);
    }
    return content;
  }

  /// 按路径对应找到摩多里的位置；对不上时 null。前缀最长的那条优先。
  static ({MoSourceRef source, String relPath})? locate(MoQbitTorrent t, List<MoPathMapping> mappings) {
    final folder = folderOf(t);
    final sorted = [...mappings]
      ..sort((a, b) => MoPathMapping.norm(b.qbitPrefix).length.compareTo(MoPathMapping.norm(a.qbitPrefix).length));
    for (final m in sorted) {
      final rel = m.map(folder);
      if (rel != null) return (source: m.source, relPath: rel);
    }
    return null;
  }

  /// 不读来源，只看能不能入库、为什么不能。
  ///
  /// [mappings]：要用的路径对应（下载器在本机时 [MoDownloads] 会加上每个本机来源目录的原样对应）；不给时读设置里的。
  Future<MoImportOutcome> check(MoQbitTorrent t, {List<MoPathMapping>? mappings}) async {
    if (!t.finished) return const MoImportOutcome(MoImportState.notFinished);
    final at = locate(t, mappings ?? await settings.mappings());
    if (at == null) return const MoImportOutcome(MoImportState.unmapped);
    final store = await _storeOf();
    final inScope = (await store.roots()).any((r) => r.source == at.source && r.covers(at.relPath));
    return MoImportOutcome(inScope ? MoImportState.working : MoImportState.notInScope,
        source: at.source, relPath: at.relPath);
  }

  /// 入库一个下完的任务。
  Future<MoImportOutcome> importFinished(MoQbitTorrent t, {List<MoPathMapping>? mappings}) async {
    final checked = await check(t, mappings: mappings);
    if (checked.state != MoImportState.working) return checked;
    final source = checked.source!;
    final rel = checked.relPath!;
    final result = await scanner.scanFolder(source, rel);
    if (result == null) {
      return MoImportOutcome(MoImportState.notInScope, source: source, relPath: rel);
    }
    if (result.errors.isNotEmpty) {
      return MoImportOutcome(MoImportState.failed, source: source, relPath: rel, message: result.errors.first);
    }
    try {
      final store = await _storeOf();
      final groups = await store.recognitionGroups();
      for (final g in groups) {
        if (g.source != source) continue;
        final dir = g.group.groupDir;
        if (moRelWithin(dir, rel) || moRelWithin(rel, dir)) {
          // 马上认这一组（不等扫描后的 30 秒）；照平常的规矩：已认出的番多一集在本机对集。
          await recognition.reprocessGroup(source, dir, force: false);
        }
      }
    } catch (e) {
      debugPrint('[MoDownloads] 下完识别出错: $e');
    }
    return MoImportOutcome(MoImportState.imported, source: source, relPath: rel);
  }
}
