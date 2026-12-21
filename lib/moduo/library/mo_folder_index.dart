import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart' show moNaturalCompare;
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite_guard.dart' show moSqliteRetryOnceIfBusy;
import 'package:nipaplay/moduo/remote/mo_peer_store.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/library/mo_source_name.dart';

/// 一个来源在文件夹看法里的样子（「全部来源」那一页、组头）。
@immutable
class MoFolderSource {
  const MoFolderSource({required this.source, this.roots = const [], this.lastScanAt});
  final MoSourceRef source;

  /// 勾选的扫描目录。
  final List<MoScanRoot> roots;
  final DateTime? lastScanAt;
}

/// 文件管理里的一个目录：大纲的一行、右栏打开的那一个。树由索引里的目录（`dirs` 表）搭起来，
/// 扫描目录上面的几层（比如扫描目录是 `anime/连载中`，那么 `anime`）也有一个节点，只为地址栏能点（[virtual]）。
class MoDirNode {
  MoDirNode({required this.source, required this.rel, this.virtual = false});
  final MoSourceRef source;

  /// 来源里的相对路径；来源本身是空串。
  final String rel;

  /// 扫描目录上面的一层（索引里没有，不能在后台重列）。
  bool virtual;
  MoDirNode? parent;
  final List<MoDirNode> children = [];

  /// 直接放在这里的视频。
  int directVideos = 0;
  int directRecognized = 0;
  int directBytes = 0;

  /// 目录自己的修改时间（详细信息的「修改日期」）；来源给不出时 null。
  DateTime? modified;

  /// 连同子目录。
  int videos = 0;
  int unrecognized = 0;
  int bytes = 0;

  /// 这一层是一个扫描目录。
  bool isRoot = false;

  String get key => moFolderKey(source, rel);
  bool get isSource => rel.isEmpty;

  /// 文件夹自己的名字；来源本身写来源的名字。
  String get name => rel.isEmpty ? MoSourceName.of(source) : rel.substring(rel.lastIndexOf('/') + 1);

  /// 从来源到这一层（含来源和自己）。
  List<MoDirNode> get chain {
    final out = <MoDirNode>[];
    for (MoDirNode? n = this; n != null; n = n.parent) {
      out.insert(0, n);
    }
    return out;
  }
}


/// 文件夹看法的数据：作品文件夹的汇总（[MoLibraryFolders.folderSummaries]，一条查询）、
/// 来源和扫描目录、哪些来源现在连不上。打开一个文件夹时在后台把它重新列一次（[relist]），有变化写回索引、
/// 接着识别那一组，不打扰用户。
class MoFolderIndex extends ChangeNotifier {
  MoFolderIndex({
    Future<MoLibraryStore> Function()? store,
    Future<List<MoSourceRef>> Function()? sources,
    Future<MoLibraryLister?> Function(MoSourceRef source)? listerFor,
    Future<void> Function(MoSourceRef source, String groupDir)? reprocess,
    Future<void> Function(MoSourceRef source, String groupDir)? reprocessChanged,
    DateTime Function()? clock,
    this.relistEvery = const Duration(minutes: 5),
  })  : _storeOf = store ?? MoLibraryStore.instance,
        _sourcesOf = sources ?? (() => MoLibrarySources.available()),
        _listerFor = listerFor ?? MoLibrarySources.listerFor,
        _reprocess = reprocess ?? ((s, g) => MoLibraryRecognition.instance.reprocessGroup(s, g)),
        // 打开文件夹时列到了变化：照平常的规矩认（已认出的番多一集在本机对集）。测试只给了
        // [reprocess] 时两处都用它。
        _reprocessChanged = reprocessChanged ??
            reprocess ??
            ((s, g) => MoLibraryRecognition.instance.reprocessGroup(s, g, force: false)),
        _clock = clock ?? DateTime.now;

  static MoFolderIndex? _instance;
  static MoFolderIndex get instance => _instance ??= MoFolderIndex();
  @visibleForTesting
  static set debugInstance(MoFolderIndex? v) => _instance = v;

  final Future<MoLibraryStore> Function() _storeOf;
  final Future<List<MoSourceRef>> Function() _sourcesOf;
  final Future<MoLibraryLister?> Function(MoSourceRef source) _listerFor;
  final Future<void> Function(MoSourceRef source, String groupDir) _reprocess;
  final Future<void> Function(MoSourceRef source, String groupDir) _reprocessChanged;
  final DateTime Function() _clock;

  /// 同一个目录多久以内不再后台重列（文件管理打开一个目录时）。
  final Duration relistEvery;


  List<MoFolderSummary> _folders = const [];
  Map<String, MoFolderSource> _sources = const {};
  final Set<String> _unreachable = {};
  bool _loaded = false;
  bool _attached = false;
  Timer? _debounce;

  /// 文件名（小写）→ 所在作品文件夹的键：搜索时第一次用到才读。
  Map<String, List<String>>? _fileNames;

  /// 目录树（文件管理）：来源的键 → 来源那一层的节点。
  Map<String, MoDirNode> _trees = const {};
  Map<String, MoDirNode> _nodes = const {};
  List<MoDirRow> _dirRows = const [];

  /// 来源那一层的节点（先后见 [moCompareSources]）。
  List<MoDirNode> get trees => _trees.values.toList()..sort((a, b) => moCompareSources(a.source, b.source));

  /// 按键（`kind|id|rel`）找目录。
  MoDirNode? nodeOf(String key) => _nodes[key];

  /// 没对上番剧的视频一共几个（未识别只有这一个算法）。
  int get unrecognizedTotal => _trees.values.fold(0, (n, t) => t.source.kind.ownedHere ? n + t.unrecognized : n);

  /// 后台现列一个目录时看到的、索引里没有的文件（字幕、压缩包等；视频和子目录写回索引）。键是目录的键。
  final Map<String, List<MoListedEntry>> _extras = {};
  final Map<String, DateTime> _listedAt = {};
  final Set<String> _listing = {};

  /// 这个目录里索引以外的文件（打开过、列成过的才有）。
  /// 这个目录里视频以外列出来的文件。筛选在这一层：不管是现列来的还是别处放进来的，
  /// 都只留和播放有关的（字幕、外挂音轨、弹幕），四种看法、「N 个文件」的数都用这一份。
  List<MoListedEntry> extrasOf(String key) => [
        for (final e in _extras[key] ?? const <MoListedEntry>[])
          if (moIsPlaybackSideFileName(e.name)) e
      ];

  /// 正在后台现列这个目录。
  bool listing(String key) => _listing.contains(key);

  List<MoFolderSummary> get folders => _folders;
  bool get loaded => _loaded;

  /// 来源（按键），名字和地址从连接列表补上。
  Map<String, MoFolderSource> get sources => _sources;

  MoSourceRef sourceOf(MoSourceRef s) => _sources[s.key]?.source ?? s;

  /// 这个来源现在连不上（上次扫描出错，或者这次后台重列失败）。
  bool unreachable(MoSourceRef s) =>
      s.kind == MoSourceKind.moduo ? (MoPeerSync.instance.peerOf(s)?.unreachable ?? _unreachable.contains(s.key)) : _unreachable.contains(s.key);

  MoFolderSummary? folderOf(String key) => _folders.where((f) => f.key == key).firstOrNull;

  /// 这部番所在的作品文件夹（按来源、路径排；切到文件夹看法时选第一个）。
  List<MoFolderSummary> foldersOfSubject(int subjectId) =>
      [for (final f in _folders) if (f.subjects.containsKey(subjectId)) f]..sort(moCompareFolders);


  void attach() {
    if (_attached) return;
    _attached = true;
    MoLibraryNames.instance.addListener(_schedule);
    MoLibraryScanner.instance.addListener(_scanChanged);
    // 来源加了、移除了：马上重读，不等扫描。
    MoLibraryScope.revision.addListener(_schedule);
    MoPeerSync.instance.addListener(_peersChanged);
    unawaited(refresh());
  }

  /// 另一台摩多连上、连不上：大纲、卡片上的字跟着变；加了、改了名字、去掉了一台：重读。
  Map<String, String> _peerNames = const {};
  void _peersChanged() {
    final names = {
      for (final p in MoPeerSync.instance.peers)
        if (p.source case final s?) s.key: s.label,
    };
    if (!mapEquals(names, _peerNames)) {
      _peerNames = names;
      _schedule();
    }
    notifyListeners();
  }

  bool _wasScanning = false;
  void _scanChanged() {
    final scanning = MoLibraryScanner.instance.isScanning;
    if (_wasScanning && !scanning) _schedule();
    _wasScanning = scanning;
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(refresh()));
  }

  bool _frozen = false;

  /// 测试用：直接给数据，以后不再读数据库（[refresh] 不动）。
  /// [dirs] 不给时由 [folders] 的作品文件夹搭（视频算在作品文件夹那一层）；扫描目录不给时每个来源一个、在来源根上。
  @visibleForTesting
  void debugSet({
    required List<MoFolderSummary> folders,
    List<MoFolderSource> sources = const [],
    Set<String> unreachable = const {},
    List<MoDirRow>? dirs,
    Map<String, List<MoListedEntry>> extras = const {},
  }) {
    _frozen = true;
    _extras
      ..clear()
      ..addAll(extras);
    _folders = [...folders]..sort(moCompareFolders);
    _sources = {
      for (final s in sources) s.source.key: s,
      for (final f in folders) if (!sources.any((s) => s.source.key == f.source.key)) f.source.key: MoFolderSource(source: f.source),
    };
    _unreachable
      ..clear()
      ..addAll(unreachable);
    _dirRows = dirs ??
        [
          for (final f in folders)
            MoDirRow(source: f.source, rel: f.groupDir, videos: f.files, recognized: f.recognized, bytes: f.bytes),
        ];
    _buildTrees();
    _loaded = true;
    notifyListeners();
  }

  /// 由 [_dirRows] 和扫描目录搭目录树、往上加总视频数。
  void _buildTrees() {
    final nodes = <String, MoDirNode>{};
    final trees = <String, MoDirNode>{};
    MoDirNode node(MoSourceRef s, String rel, {bool virtual = false}) {
      final key = moFolderKey(s, rel);
      final hit = nodes[key];
      if (hit != null) return hit;
      final n = MoDirNode(source: _sources[s.key]?.source ?? s, rel: rel, virtual: virtual);
      nodes[key] = n;
      if (rel.isEmpty) {
        trees[s.key] = n;
      } else {
        final i = rel.lastIndexOf('/');
        final parent = node(s, i < 0 ? '' : rel.substring(0, i), virtual: true);
        n.parent = parent;
        parent.children.add(n);
      }
      return n;
    }

    for (final s in _sources.values) {
      node(s.source, '', virtual: true);
      for (final r in s.roots) {
        node(s.source, r.relPath)
          ..isRoot = true
          ..virtual = false;
      }
    }
    for (final d in _dirRows) {
      final n = node(d.source, d.rel);
      n.directVideos = d.videos;
      n.directRecognized = d.recognized;
      n.directBytes = d.bytes;
      n.modified = d.modified;
    }
    // 先建的父节点标成了虚的；索引里有、或者是扫描目录的，不是虚的。
    for (final d in _dirRows) {
      nodes[moFolderKey(d.source, d.rel)]!.virtual = false;
    }
    void sum(MoDirNode n) {
      n.children.sort((a, b) => moNaturalCompare(a.name, b.name));
      for (final c in n.children) {
        sum(c);
      }
      n.videos = n.directVideos + n.children.fold(0, (s, c) => s + c.videos);
      n.unrecognized = (n.directVideos - n.directRecognized) + n.children.fold(0, (s, c) => s + c.unrecognized);
      n.bytes = n.directBytes + n.children.fold(0, (s, c) => s + c.bytes);
    }

    for (final t in trees.values) {
      sum(t);
    }
    _trees = trees;
    _nodes = nodes;
  }

  /// 重读汇总、来源和扫描目录（只读数据库和连接列表）。
  Future<void> refresh() async {
    if (_frozen) return;
    try {
      final store = await _storeOf();
      final folders = await store.folderSummaries();
      final roots = await store.roots();
      var labeled = const <MoSourceRef>[];
      try {
        labeled = await _sourcesOf();
      } catch (_) {}
      final byKey = {for (final s in labeled) s.key: s};
      final sources = <String, MoFolderSource>{};
      for (final r in roots) {
        final s = byKey[r.source.key] ?? r.source;
        final prev = sources[s.key];
        final last = [prev?.lastScanAt, r.lastScanAt].whereType<DateTime>().fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
        sources[s.key] = MoFolderSource(source: s, roots: [...?prev?.roots, r], lastScanAt: last);
        if (r.lastError != null && r.lastError!.isNotEmpty) _unreachable.add(s.key);
      }
      for (final f in folders) {
        sources.putIfAbsent(f.source.key, () => MoFolderSource(source: byKey[f.source.key] ?? f.source));
      }
      // 加过的另一台摩多，还没连上过也列出来。
      for (final s in labeled) {
        if (s.kind == MoSourceKind.moduo) sources.putIfAbsent(s.key, () => MoFolderSource(source: s));
      }
      _folders = [
        for (final f in folders)
          MoFolderSummary(
              source: sources[f.source.key]!.source,
              groupDir: f.groupDir,
              files: f.files,
              recognized: f.recognized,
              bytes: f.bytes,
              subjects: f.subjects),
      ]..sort(moCompareFolders);
      _sources = sources;
      _dirRows = await store.dirRows();
      _buildTrees();
      _fileNames = null;
      _loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('[MoFolderIndex] 读文件夹失败: ${e.runtimeType}');
      if (!_loaded) {
        _loaded = true;
        notifyListeners();
      }
    }
  }

  /// 搜索：番名、文件夹名、文件名（文件名匹配上的，列出它所在的文件夹）。返回匹配的文件夹键。
  Future<Set<String>> search(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return {for (final f in _folders) f.key};
    final names = _frozen ? const <String, List<String>>{} : (_fileNames ??= await _loadFileNames());
    return {
      for (final f in _folders)
        if (f.folderName.toLowerCase().contains(q) || f.subjects.values.any((s) => s.title.toLowerCase().contains(q))) f.key,
      for (final e in names.entries)
        if (e.key.contains(q)) ...e.value,
    };
  }

  Future<Map<String, List<String>>> _loadFileNames() async {
    final out = <String, List<String>>{};
    try {
      final store = await _storeOf();
      final rows = await store.database.query('files', columns: ['source_kind', 'source_id', 'dir_path', 'name'], where: moPresentSql);
      final groupOf = <String, String>{};
      for (final r in rows) {
        final kind = MoSourceKind.tryParse(r['source_kind']! as String);
        if (kind == null) continue;
        final dir = (r['dir_path'] as String?) ?? '';
        final key = moFolderKey(MoSourceRef(kind, r['source_id']! as String), groupOf[dir] ??= moRecognitionGroupDir(dir));
        (out[((r['name'] as String?) ?? '').toLowerCase()] ??= []).add(key);
      }
    } catch (_) {}
    return out;
  }

  /// 文件管理打开一个目录时：在后台现列这一层的全部东西（[MoLibraryLister.listAll]）。视频和子目录
  /// 写回索引（有变化时接着识别这一组），别的文件记在 [extrasOf] 里给右栏列出来；不送去识别。[relistEvery] 以内
  /// 不重复，[force]（「重试」「重新扫描」）不看间隔。连不上时只把来源记成连不上。返回索引有没有变化。
  Future<bool> listDir(MoSourceRef source, String rel, {bool force = false}) async {
    if (_frozen) return false;
    final key = moFolderKey(source, rel);
    final node = _nodes[key];
    if (node == null || node.virtual) return false;
    final last = _listedAt[key];
    final now = _clock();
    if (_listing.contains(key)) return false;
    if (!force && last != null && now.difference(last) < relistEvery) return false;
    _listedAt[key] = now;
    _listing.add(key);
    notifyListeners();
    var changed = false;
    try {
      final store = await _storeOf();
      final dir = await store.dir(source, rel);
      final roots = (await store.roots()).where((r) => r.source.key == source.key && r.covers(rel)).toList();
      final locator = dir?.locator ?? (roots.where((r) => r.relPath == rel).firstOrNull?.locator);
      if (locator == null) return false;
      final lister = await _listerFor(source);
      if (lister == null) throw StateError('来源不在了');
      final entries = await lister.listAll(locator);
      // 视频以外只列和播放有关的（字幕、外挂音轨、弹幕），别的不列、不算进「N 个文件」
      _extras[key] = [
        for (final e in entries)
          if (!e.isDirectory && !moIsLibraryVideoName(e.name) && moIsPlaybackSideFileName(e.name)) e
      ];
      // 撞上锁（外部进程读着库超过 busy_timeout）重做一次
      if (source.kind.ownedHere) {
        final change = await moSqliteRetryOnceIfBusy(
            '文件夹页写库', () => store.applyListing(source: source, relPath: rel, locator: locator, mtime: null, entries: entries, now: now));
        changed = change.added + change.removed + change.updated > 0;
      } else {
        changed = await moSqliteRetryOnceIfBusy('文件夹页写库', () => store.applyPeerListing(source, rel, entries, now: now));
      }
      if (_unreachable.remove(source.key)) notifyListeners();
      if (changed) {
        try {
          await _reprocessChanged(source, moRecognitionGroupDir(rel));
        } catch (_) {}
      }
      // 子目录也可能变了（applyListing 已经写回）：重读树。
      await refresh();
    } catch (e) {
      debugPrint('[MoFolderIndex] 列目录失败: ${e.runtimeType}');
      _unreachable.add(source.key);
    } finally {
      _listing.remove(key);
      notifyListeners();
    }
    return changed;
  }

  /// 「重新识别该文件夹内容」：这个目录和它下面的每个作品组都强制重新识别一次（人工指定的照旧按指定），
  /// 然后重读树。返回这几组一共几个文件。
  Future<int> reidentify(MoSourceRef source, String rel) => reidentifyMany(source, folders: [rel]);


  /// 来源目录里选中的几项一起重新识别：[folders] 里每个目录和它下面的每个作品组，[groups] 里每个作品组（选中的视频
  /// 所在的那一组；拆开的组几部都算）。每组只认一次，人工指定的照旧按指定。返回这几组一共几个文件。
  Future<int> reidentifyMany(MoSourceRef source, {Iterable<String> folders = const [], Iterable<String> groups = const []}) async {
    final dirs = folders.toList();
    final exact = groups.toSet();
    bool under(String g) => dirs.any((rel) => rel.isEmpty || g == rel || g.startsWith('$rel/'));
    final picked = <String>{
      for (final f in _folders)
        if (f.source.key == source.key && (under(f.groupDir) || exact.contains(moGroupDirOf(f.groupDir)))) f.groupDir,
    };
    final groups2 = picked;
    final files = _folders.where((f) => f.source.key == source.key && picked.contains(f.groupDir)).fold<int>(0, (n, f) => n + f.files);
    for (final g in groups2) {
      try {
        await _reprocess(source, g);
      } catch (e) {
        debugPrint('[MoFolderIndex] 重新识别失败: ${e.runtimeType}');
      }
    }
    await refresh();
    return files;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_attached) {
      MoLibraryNames.instance.removeListener(_schedule);
      MoLibraryScanner.instance.removeListener(_scanChanged);
      MoLibraryScope.revision.removeListener(_schedule);
      MoPeerSync.instance.removeListener(_peersChanged);
    }
    super.dispose();
  }
}

/// 中栏的顺序：按来源、再按所在目录、再按文件夹名。
int moCompareFolders(MoFolderSummary a, MoFolderSummary b) {
  final s = moCompareSources(a.source, b.source);
  if (s != 0) return s;
  final p = a.parentDir.compareTo(b.parentDir);
  if (p != 0) return p;
  return a.folderName.compareTo(b.folderName);
}
