import 'package:nipaplay/moduo/home/mo_home_model.dart' show moNaturalCompare;
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/remote/mo_peer_client.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:sqflite/sqflite.dart';

/// 另一台摩多的清单写进本机的媒体库：来源种类是 [MoSourceKind.moduo]，识别结果照那台的填。
///
/// 相对路径第一层是扫描目录的名字（两个同名时后面加「 (2)」），下面照那台的。清单里没有的文件直接删：暂时找不到、整片
/// 消失这些，那台自己已经判断过了。
extension MoPeerStore on MoLibraryStore {
  /// 扫描目录在本机的相对路径：id → 名字。
  static Map<int, String> rootNames(List<MoPeerRoot> roots) {
    final out = <int, String>{};
    final used = <String>{};
    for (final r in [...roots]..sort((a, b) => a.id.compareTo(b.id))) {
      final cleaned = r.name.replaceAll(RegExp(r'[\\/]+'), ' ').trim();
      final base = cleaned.isEmpty ? '${r.id}' : cleaned;
      var name = base;
      for (var i = 2; !used.add(name.toLowerCase()); i++) {
        name = '$base ($i)';
      }
      out[r.id] = name;
    }
    return out;
  }

  /// 写一份清单。返回文件有没有变化（多了、少了、认成的番或集变了）。
  Future<bool> applyPeerIndex(MoSourceRef source, MoPeerIndex index, {DateTime? now}) async {
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final names = rootNames(index.roots);
    final locators = {for (final r in index.roots) r.id: MoPeerPaths.locatorOf(r.locator, separator: index.separator)};
    await _writeRoots(source, {
      for (final r in index.roots) names[r.id]!: (locator: locators[r.id]!, lastScanAt: r.lastScanAt?.millisecondsSinceEpoch),
    }, stamp);

    final files = <String, Map<String, Object?>>{};
    final dirs = <String, String>{for (final r in index.roots) names[r.id]!: locators[r.id]!};
    for (final f in index.files) {
      final root = names[f['root']];
      final rel = f['rel'];
      if (root == null || rel is! String || rel.isEmpty || rel.split('/').any((s) => s.isEmpty || s == '.' || s == '..')) continue;
      final name = rel.substring(rel.lastIndexOf('/') + 1);
      if (!moIsLibraryVideoName(name)) continue;
      final base = locators[f['root']]!;
      final path = '$root/$rel';
      int? whole(String k) => (f[k] as num?)?.toInt();
      double? real(String k) => (f[k] as num?)?.toDouble();
      final subject = whole('subjectId');
      files[path] = {
        'dir_path': moRelParent(path),
        'name': name,
        'locator': _join(base, rel),
        'size': whole('size'),
        'mtime': whole('mtime'),
        'first_seen': switch (whole('firstSeen')) { final int t when t < stamp => t, _ => stamp },
        'subject_id': subject,
        'series_title': subject == null ? null : f['seriesTitle'] as String?,
        'episode_id': subject == null ? null : whole('episodeId'),
        'episode_number': subject == null ? null : real('episodeNumber'),
        'episode_sort': subject == null ? null : real('episodeSort'),
        'episode_title': subject == null ? null : f['episodeTitle'] as String?,
      };
      for (var d = moRelParent(path); !dirs.containsKey(d); d = moRelParent(d)) {
        dirs[d] = _join(base, d.substring(root.length + 1));
      }
    }

    const mine = 'source_kind = ? AND source_id = ?';
    final args = [source.kind.name, source.id];
    var changed = false;
    await database.transaction((txn) async {
      final columns = files.isEmpty ? const <String>[] : files.values.first.keys.toList();
      final old = {
        for (final r in await txn.query('files',
            columns: ['rel_path', 'parser_version', 'missing_since', if (columns.isEmpty) 'dir_path' else ...columns],
            where: mine,
            whereArgs: args))
          r['rel_path']! as String: r,
      };
      final batch = txn.batch();
      for (final e in files.entries) {
        final was = old[e.key];
        if (was == null) {
          changed = true;
          batch.insert('files', {
            'source_kind': source.kind.name,
            'source_id': source.id,
            'rel_path': e.key,
            'last_seen': stamp,
            ...e.value,
            ...parsedColumns(source, e.key, e.value['name']! as String),
          });
          continue;
        }
        final same = was['missing_since'] == null && columns.every((c) => was[c] == e.value[c]);
        if (same) continue;
        changed = true;
        batch.update('files', {...e.value, 'missing_since': null, 'missing_checks': 0, 'last_seen': stamp},
            where: '$mine AND rel_path = ?', whereArgs: [...args, e.key]);
      }
      final goneDirs = <String>{};
      for (final e in old.entries) {
        if (files.containsKey(e.key)) continue;
        changed = true;
        batch.delete('files', where: '$mine AND rel_path = ?', whereArgs: [...args, e.key]);
        for (var d = e.value['dir_path']! as String; d.isNotEmpty; d = moRelParent(d)) {
          if (!dirs.containsKey(d)) goneDirs.add(d);
        }
      }
      // 原来放着视频、现在没有了的文件夹去掉。打开文件夹时列到的空文件夹不在清单里，留着，下次打开上一层时再对。
      for (final d in goneDirs) {
        batch.delete('dirs', where: '$mine AND rel_path = ?', whereArgs: [...args, d]);
      }
      final known = {for (final r in await txn.query('dirs', columns: ['rel_path'], where: mine, whereArgs: args)) r['rel_path']};
      for (final d in dirs.entries) {
        if (known.contains(d.key)) continue;
        batch.insert('dirs', _dirRow(source, d.key, d.value));
      }
      await batch.commit(noResult: true);
    });
    return changed;
  }

  /// 旧版的摩多没有清单：只记下扫描目录，来源目录照样能浏览（打开一层列一层，见 [applyPeerListing]）。
  Future<void> applyPeerFolders(MoSourceRef source, List<String> folders, {DateTime? now}) async {
    final separator = folders.any((f) => f.contains(r'\') || RegExp(r'^[A-Za-z]:').hasMatch(f)) ? r'\' : '/';
    final names = rootNames([
      for (final (i, f) in folders.indexed) (id: i, name: _baseName(f), locator: f, lastScanAt: null, videoCount: 0),
    ]);
    final roots = {for (final (i, f) in folders.indexed) names[i]!: MoPeerPaths.locatorOf(f, separator: separator)};
    await _writeRoots(source, {for (final e in roots.entries) e.key: (locator: e.value, lastScanAt: null)},
        (now ?? DateTime.now()).millisecondsSinceEpoch, dropFiles: true);
    await database.transaction((txn) async {
      for (final e in roots.entries) {
        await txn.insert('dirs', _dirRow(source, e.key, e.value), conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// 打开那台上的一个文件夹、现列了一层：照列到的改这一层（多的加上、没了的连下面一起去掉）。已经认出来的不动。
  Future<bool> applyPeerListing(MoSourceRef source, String rel, List<MoListedEntry> entries, {DateTime? now}) async {
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    const mine = 'source_kind = ? AND source_id = ?';
    final args = [source.kind.name, source.id];
    final folders = {for (final e in entries) if (e.isDirectory) moRelJoin(rel, e.name): e};
    final videos = {for (final e in entries) if (!e.isDirectory && moIsLibraryVideoName(e.name)) moRelJoin(rel, e.name): e};
    var changed = false;
    await database.transaction((txn) async {
      final oldDirs = {
        for (final r in await txn.query('dirs', columns: ['rel_path'], where: '$mine AND parent_path = ?', whereArgs: [...args, rel]))
          r['rel_path']! as String,
      };
      final oldFiles = {
        for (final r in await txn.query('files', columns: ['rel_path'], where: '$mine AND dir_path = ?', whereArgs: [...args, rel]))
          r['rel_path']! as String,
      };
      for (final d in oldDirs.difference(folders.keys.toSet())) {
        changed = true;
        final under = [...args, d, d.length + 1, '$d/'];
        await txn.delete('dirs', where: '$mine AND (rel_path = ? OR substr(rel_path, 1, ?) = ?)', whereArgs: under);
        await txn.delete('files', where: '$mine AND (dir_path = ? OR substr(dir_path, 1, ?) = ?)', whereArgs: under);
      }
      for (final f in oldFiles.difference(videos.keys.toSet())) {
        changed = true;
        await txn.delete('files', where: '$mine AND rel_path = ?', whereArgs: [...args, f]);
      }
      for (final e in folders.entries) {
        if (!oldDirs.contains(e.key)) {
          changed = true;
          await txn.insert('dirs', _dirRow(source, e.key, e.value.locator), conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        // 「修改日期」一栏：列到了才有。
        await txn.update('dirs', {'mtime': e.value.modified?.millisecondsSinceEpoch},
            where: '$mine AND rel_path = ?', whereArgs: [...args, e.key]);
      }
      for (final e in videos.entries) {
        if (oldFiles.contains(e.key)) continue;
        changed = true;
        await txn.insert('files', {
          'source_kind': source.kind.name,
          'source_id': source.id,
          'rel_path': e.key,
          'dir_path': rel,
          'name': e.value.name,
          'locator': e.value.locator,
          'size': e.value.size,
          'mtime': e.value.modified?.millisecondsSinceEpoch,
          'first_seen': stamp,
          'last_seen': stamp,
          ...parsedColumns(source, e.key, e.value.name),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
    return changed;
  }

  static Map<String, Object?> _dirRow(MoSourceRef source, String rel, String locator) => {
        'source_kind': source.kind.name,
        'source_id': source.id,
        'rel_path': rel,
        'parent_path': moRelParent(rel),
        'locator': locator,
      };

  static String _baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]+')).where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }

  static String _join(String base, String rel) => base.endsWith('/') ? '$base$rel' : '$base/$rel';

  /// 扫描目录：有的改，没有的加，多出来的去掉。去掉的、名字一样但已经是另一个文件夹的，下面记着的文件夹都不作数；
  /// 文件有清单时由 [applyPeerIndex] 对，旧版没有清单，在这里一起去掉（[dropFiles]）。
  Future<void> _writeRoots(MoSourceRef source, Map<String, ({String locator, int? lastScanAt})> roots, int stamp, {bool dropFiles = false}) async {
    const mine = 'source_kind = ? AND source_id = ?';
    final args = [source.kind.name, source.id];
    await database.transaction((txn) async {
      for (final r in await txn.query('scan_roots', columns: ['id', 'rel_path', 'locator'], where: mine, whereArgs: args)) {
        final rel = r['rel_path']! as String;
        final kept = roots[rel];
        if (kept != null && kept.locator == r['locator']) continue;
        if (kept == null) await txn.delete('scan_roots', where: 'id = ?', whereArgs: [r['id']]);
        for (final table in ['dirs', if (dropFiles) 'files']) {
          await txn.delete(table, where: '$mine AND (rel_path = ? OR substr(rel_path, 1, ?) = ?)',
              whereArgs: [...args, rel, rel.length + 1, '$rel/']);
        }
      }
      for (final e in roots.entries) {
        final values = {'locator': e.value.locator, 'last_scan_at': e.value.lastScanAt, 'last_error': null};
        final n = await txn.update('scan_roots', values, where: '$mine AND rel_path = ?', whereArgs: [...args, e.key]);
        if (n == 0) {
          await txn.insert('scan_roots', {
            'source_kind': source.kind.name,
            'source_id': source.id,
            'rel_path': e.key,
            'created_at': stamp,
            ...values,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
  }

  /// 库里记着的另外几台的编号。
  Future<Set<String>> peerSourceIds() async => {
        for (final t in const ['scan_roots', 'files'])
          for (final r in await database
              .rawQuery('SELECT DISTINCT source_id FROM $t WHERE source_kind = ?', [MoSourceKind.moduo.name]))
            r['source_id']! as String,
      };

  /// 同一个文件夹里的全部视频（播放路径，自然排序），不联网。「下一集」用。
  Future<List<String>> peerSiblings(String playablePath) async {
    final at = MoPeerPaths.parse(playablePath);
    if (at == null) return const [];
    const mine = 'source_kind = ? AND source_id = ?';
    final args = [MoSourceKind.moduo.name, at.sourceId];
    final hit = await database.query('files',
        columns: ['dir_path'], where: '$mine AND locator = ? COLLATE NOCASE', whereArgs: [...args, at.locator], limit: 1);
    if (hit.isEmpty) return const [];
    final rows = await database.query('files',
        columns: ['name', 'locator'],
        where: '$mine AND dir_path = ? AND $moPresentSql',
        whereArgs: [...args, hit.first['dir_path']]);
    final list = [for (final r in rows) (name: r['name']! as String, path: MoPeerPaths.build(at.sourceId, r['locator']! as String))]
      ..sort((a, b) => moNaturalCompare(a.name, b.name));
    return [for (final e in list) e.path];
  }
}
