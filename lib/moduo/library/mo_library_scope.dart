import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/providers/service_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 设置里「扫描范围」一行：一个来源和它勾选的目录。
@immutable
class MoScopeSourceRow {
  const MoScopeSourceRow({
    required this.source,
    required this.roots,
    required this.videoCount,
    this.missing = false,
    this.suspect = false,
  });

  final MoSourceRef source;
  final List<MoScanRoot> roots;
  final int videoCount;

  /// 来源已经不在了（连接删了、本机文件夹从媒体库移除了），只剩勾选记录。
  final bool missing;

  /// 上次列表里有文件夹一下子少了一大片，先没当真，过一阵再列一次。
  final bool suspect;

  DateTime? get lastScanAt {
    DateTime? latest;
    for (final r in roots) {
      final t = r.lastScanAt;
      if (t != null && (latest == null || t.isAfter(latest))) latest = t;
    }
    return latest;
  }

  String? get lastError {
    for (final r in roots) {
      if (r.lastError != null) return r.lastError;
    }
    return null;
  }
}

/// 选目录对话框里的一个文件夹。
@immutable
class MoScopeFolder {
  const MoScopeFolder({required this.relPath, required this.name, required this.locator});
  final String relPath;
  final String name;
  final String locator;
}

/// 「扫描范围」的逻辑（界面在设置的媒体来源页）。读来源、读写勾选、触发扫描、
/// 选目录时逐层浏览。浏览只在用户点开某一层时读那一层，不会往下多读。
class MoLibraryScope extends ChangeNotifier {
  MoLibraryScope({
    Future<MoLibraryStore> Function()? store,
    Future<List<MoSourceRef>> Function()? sources,
    Future<MoLibraryLister?> Function(MoSourceRef source)? listerFor,
    MoLibraryScanner? scanner,
    Future<void> Function(String folder)? registerLocal,
    Future<void> Function(String folder)? unregisterLocal,
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _sourcesOf = sources ?? _defaultSources,
        _listerFor = listerFor ?? MoLibrarySources.listerFor,
        scanner = scanner ?? MoLibraryScanner.instance,
        _registerLocal = registerLocal ?? ((f) => ServiceProvider.scanService.addScannedFolder(f)),
        _unregisterLocal =
            unregisterLocal ?? ((f) => ServiceProvider.scanService.removeScannedFolder(f, clearHistory: false));

  /// 本机文件夹记在底座的媒体库文件夹列表里（来源从那里读）：加、去都经过这两个。
  final Future<void> Function(String folder) _registerLocal;
  final Future<void> Function(String folder) _unregisterLocal;

  /// 用户在摩多里选过扫描范围（加过、存过、移除过）。之后首页一律从摩多媒体库读，不再退回去读底座的文件夹列表，
  /// 免得取消勾选的文件夹又在首页出现。
  static const String usedKey = 'moduo_library_scope_used';

  /// 来源加了、移除了、勾选存了就加一（媒体库的文件管理听它重读）。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 记下用过（不等写完：写偏好不该挡住保存、加、移除）。
  static void markUsed() {
    revision.value++;
    unawaited(() async {
      try {
        await (await SharedPreferences.getInstance()).setBool(usedKey, true);
      } catch (_) {}
    }());
  }

  static Future<bool> used() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(usedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 本机：底座媒体库里已经加过的文件夹；WebDAV / SMB：已保存的连接。
  static Future<List<MoSourceRef>> _defaultSources() => MoLibrarySources.available(
        localFolders: ServiceProvider.scanService.scannedFolders,
      );

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<List<MoSourceRef>> Function() _sourcesOf;

  /// 测试用：迁移旧勾选的次数。
  @visibleForTesting
  int debugMigrations = 0;
  final Future<MoLibraryLister?> Function(MoSourceRef source) _listerFor;
  final MoLibraryScanner scanner;

  List<MoScopeSourceRow> _rows = const <MoScopeSourceRow>[];
  bool _loaded = false;

  List<MoScopeSourceRow> get rows => _rows;
  bool get loaded => _loaded;
  bool get hasRoots => _rows.any((r) => r.roots.isNotEmpty);

  /// 读来源和勾选（只读数据库和连接列表，不读来源里的目录）。
  Future<void> load() async {
    final store = await _storeOf();
    // 另一台摩多扫哪些文件夹在那台上改，这里不列。
    final sources = [for (final s in await _sourcesOf()) if (s.kind.ownedHere) s];
    await _ensureWholeConnections(store, sources);
    final roots = [for (final r in await store.roots()) if (r.source.kind.ownedHere) r];
    final suspects = {for (final d in await store.suspectDirs()) d.source};
    final rows = <MoScopeSourceRow>[];
    final seen = <MoSourceRef>{};
    for (final source in sources) {
      if (!seen.add(source)) continue;
      final mine = roots.where((r) => r.source == source).toList();
      rows.add(MoScopeSourceRow(
        source: source,
        roots: mine,
        videoCount: await _count(store, mine),
        suspect: suspects.contains(source),
      ));
    }
    // 勾选了、但来源已经不在了的。
    for (final root in roots) {
      if (seen.contains(root.source)) continue;
      seen.add(root.source);
      final mine = roots.where((r) => r.source == root.source).toList();
      rows.add(MoScopeSourceRow(
        source: root.source,
        roots: mine,
        videoCount: await _count(store, mine),
        missing: true,
      ));
    }
    _rows = rows;
    _loaded = true;
    notifyListeners();
  }

  /// WebDAV：整个连接就是扫描范围。还没有扫描目录的（新加的连接）记上连接根；以前勾过
  /// 目录的换成连接根，已经扫到的视频留着（都在连接根下面），上次扫描时间带过去。只写数据库，不读来源。
  Future<void> _ensureWholeConnections(MoLibraryStore store, List<MoSourceRef> sources) async {
    final roots = await store.roots();
    for (final source in sources) {
      if (!source.kind.wholeConnection) continue;
      final mine = roots.where((r) => r.source == source).toList();
      if (mine.length == 1 && mine.single.relPath.isEmpty) continue;
      final lister = await _listerFor(source);
      if (lister == null) continue;
      DateTime? lastScan;
      for (final r in mine) {
        final t = r.lastScanAt;
        if (t != null && (lastScan == null || t.isAfter(lastScan))) lastScan = t;
      }
      await store.setRoots(source, {'': lister.rootLocator});
      if (mine.isNotEmpty) debugMigrations++;
      if (lastScan != null) {
        final root = (await store.roots()).where((r) => r.source == source && r.relPath.isEmpty).firstOrNull;
        if (root != null) await store.markRootScanned(root.id, at: lastScan);
      }
    }
  }

  Future<int> _count(MoLibraryStore store, List<MoScanRoot> roots) async {
    var total = 0;
    for (final r in roots) {
      total += await store.videoCount(r);
    }
    return total;
  }

  /// 选目录对话框：列 [source] 里 [parent] 下面一层的文件夹（只列文件夹）。
  /// [parent] 为 null 时列来源根。
  Future<List<MoScopeFolder>> browse(MoSourceRef source, MoScopeFolder? parent) async {
    final lister = await _listerFor(source);
    if (lister == null) throw StateError('找不到这个来源');
    final locator = parent?.locator ?? lister.rootLocator;
    final entries = await lister.list(locator);
    final folders = [
      for (final e in entries)
        if (e.isDirectory)
          MoScopeFolder(
            relPath: moRelJoin(parent?.relPath ?? '', e.name),
            name: e.name,
            locator: e.locator,
          ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return folders;
  }

  /// 来源根（整个连接 / 整个文件夹）对应的选择项。
  Future<MoScopeFolder?> rootFolder(MoSourceRef source) async {
    final lister = await _listerFor(source);
    if (lister == null) return null;
    return MoScopeFolder(relPath: '', name: MoSourceName.outline(source), locator: lister.rootLocator);
  }

  /// 保存一个来源勾选的目录。去掉的目录连同已扫到的视频一起从库里删（不读来源）。
  Future<void> save(MoSourceRef source, List<MoScopeFolder> selected) async {
    final store = await _storeOf();
    await store.setRoots(source, {for (final f in selected) f.relPath: f.locator});
    markUsed();
    await load();
  }

  /// 加一个本机文件夹：记进来源列表，整个文件夹算进扫描范围，马上扫这一个来源（[scan] 为
  /// false 时不扫）。已经加过的照样把整个文件夹勾上。返回这个来源。
  Future<MoSourceRef> addLocalFolder(String folder, {bool scan = true}) async {
    final path = folder.trim();
    await _registerLocal(path);
    final source = MoSourceRef(MoSourceKind.local, path, label: p.basename(path));
    final store = await _storeOf();
    await store.setRoots(source, {'': path});
    markUsed();
    await load();
    if (scan) unawaited(scanner.scan(only: source));
    return source;
  }

  /// 移除一个本机文件夹：从来源列表里去掉，扫描范围和已扫到的记录马上删（用户亲手做的，
  /// 不走「找不到了」的 7 天）。不删观看记录，再加回来时进度还在。
  Future<void> removeLocalFolder(MoSourceRef source) async {
    if (source.kind != MoSourceKind.local) return;
    await _unregisterLocal(source.id);
    final store = await _storeOf();
    await store.forgetSource(source);
    markUsed();
    await load();
  }

  /// 来源不在了：删掉它的勾选和已扫到的视频。
  Future<void> forget(MoSourceRef source) async {
    final store = await _storeOf();
    await store.forgetSource(source);
    await load();
  }

  /// 现在有哪些来源（本机文件夹、已保存的 WebDAV / SMB 连接）。
  Future<List<MoSourceRef>> sources() => _sourcesOf();

  /// 立即扫描（扫描中再点拿到的是同一次）。扫完重读。[only] 给了时只扫这一个来源（WebDAV 那一行的「扫描」）。
  Future<MoScanResult> scanNow({MoSourceRef? only}) async {
    // 扫之前补上新加的连接的扫描目录（只写数据库）。
    final store = await _storeOf();
    await _ensureWholeConnections(store, await _sourcesOf());
    final result = await scanner.scan(only: only);
    await load();
    return result;
  }
}
