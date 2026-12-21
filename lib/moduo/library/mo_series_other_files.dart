import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';

/// 番剧页「其他文件」里的一个文件。
class MoOtherFile {
  const MoOtherFile({required this.file, this.waiting = false, this.otherTitle});
  final MoSubjectFile file;

  /// 标着「等章节」（只在「未对上集」里）。
  final bool waiting;

  /// 现在认成的别的番（只在「可能是这部番」里；未识别、待确认时 null）。
  final String? otherTitle;
}

/// 「其他文件」两组：每组最多 [MoOtherFiles.limit] 个，另记总数。
class MoOtherFiles {
  const MoOtherFiles({this.unmatched = const [], this.unmatchedTotal = 0, this.maybe = const [], this.maybeTotal = 0});
  static const empty = MoOtherFiles();
  static const limit = 50;

  /// 未对上集：归在这部番名下、没对上任何一集的视频。
  final List<MoOtherFile> unmatched;
  final int unmatchedTotal;

  /// 可能是这部番：没归在这部番名下、但解析出的作品名对得上的视频。
  final List<MoOtherFile> maybe;
  final int maybeTotal;

  int get total => unmatchedTotal + maybeTotal;
  bool get isEmpty => total == 0;
}

final _strip = RegExp(r'[\s\p{P}\p{S}]', unicode: true);

/// 作品名归一化：和混放文件夹分组（[moSplitMixedGroup]）同一套。
String moTitleKey(String s) => s.toLowerCase().replaceAll(_strip, '');

/// 两组名字有没有对得上的：相同，或者一个包含另一个（都至少 4 个字）。
bool moTitlesMatch(Set<String> a, Set<String> b) {
  for (final x in a) {
    for (final y in b) {
      if (x == y) return true;
      if (x.length >= 4 && y.length >= 4 && (x.contains(y) || y.contains(x))) return true;
    }
  }
  return false;
}

/// 正片、剧场版、解析不出类型的（OP/ED、PV、CM、菜单这类特典不算）。
bool moIsFeatureFile(MoRecFile f) => f.kind == 'episode' || f.kind == 'movie' || f.kind == null;

extension MoSeriesOtherFilesStore on MoLibraryStore {
  /// 番剧页「其他文件」：只读库，不联网。另一台摩多上的不列（指定要在那台上做）。[names] 是这部番的中文名、原名、别名。找不到了的文件不算。
  Future<MoOtherFiles> otherFilesOfSubject(int subjectId, Iterable<String> names) async {
    final keys = {for (final n in names) if (moTitleKey(n).isNotEmpty) moTitleKey(n)};
    final rows = await database.query('files',
        columns: ['source_kind', 'source_id', 'rel_path', 'dir_path', 'name', 'locator', 'size', 'parsed', 'subject_id', 'series_title', 'episode_id', 'episode_wait'],
        where: '$moPresentSql AND $moOwnedHereSql');
    // 作品组的结论：认出来的（自动、人工）记条目和番名；「不是番剧」的组整组不看。
    final groups = <String, ({int? subjectId, String? title, bool ignored})>{};
    final splitDirs = <String>{};
    for (final g in await database.query('groups', columns: ['source_kind', 'source_id', 'group_dir', 'state', 'subject_id', 'title'])) {
      final state = g['state'] as String?;
      final recognized = state == MoRecState.auto.name || state == MoRecState.manual.name;
      final key = '${g['source_kind']}|${g['source_id']}|${g['group_dir']}';
      groups[key] = (
        subjectId: recognized ? g['subject_id'] as int? : null,
        title: recognized ? g['title'] as String? : null,
        ignored: state == MoRecState.ignored.name,
      );
      final dir = g['group_dir']! as String;
      if (moGroupTitleOf(dir) != null) splitDirs.add('${g['source_kind']}|${g['source_id']}|${moGroupDirOf(dir)}');
    }
    final ignoredFiles = {
      for (final o in await database.query('overrides', columns: ['source_kind', 'source_id', 'rel_path'], where: "scope = 'file' AND ignored = 1"))
        '${o['source_kind']}|${o['source_id']}|${o['rel_path']}',
    };

    // 作品组文件夹、作品名归一化：同一个文件夹、同一个名字只算一次（几千个文件时省下大半时间）。
    final dirCache = <String, String>{};
    String groupDirOf(Object? dirPath) => dirCache.putIfAbsent(dirPath! as String, () => moRecognitionGroupDir(dirPath as String));
    final keyCache = <String, String>{};
    String titleKey(String t) => keyCache.putIfAbsent(t, () => moTitleKey(t));

    // 混着几部番、识别时拆开的文件夹：按同一套规则重拆一次，找到每个文件在哪一组（只拆用得着的文件夹）。
    final recFiles = <String, MoRecFile>{};
    final byDir = <String, List<MoRecFile>>{};
    for (final r in rows) {
      final file = moRecFileOf(r['rel_path']! as String, r['parsed'] as String?);
      final dirKey = '${r['source_kind']}|${r['source_id']}|${groupDirOf(r['dir_path'])}';
      recFiles['${r['source_kind']}|${r['source_id']}|${file.relPath}'] = file;
      if (splitDirs.contains(dirKey)) (byDir[dirKey] ??= []).add(file);
    }
    final splitGroupOf = <String, String>{};
    for (final e in byDir.entries) {
      final at = e.key.lastIndexOf('|');
      final prefix = e.key.substring(0, at + 1);
      if (groups.containsKey(e.key)) continue; // 整个文件夹人工指定过、不拆。
      for (final s in moSplitMixedGroup(e.key.substring(at + 1), e.value).entries) {
        for (final f in s.value) {
          splitGroupOf['$prefix${f.relPath}'] = '$prefix${s.key}';
        }
      }
    }

    final unmatched = <MoOtherFile>[];
    final maybe = <MoOtherFile>[];
    for (final r in rows) {
      final kind = MoSourceKind.tryParse(r['source_kind']! as String);
      if (kind == null) continue;
      final fileKey = '${r['source_kind']}|${r['source_id']}|${r['rel_path']}';
      final rec = recFiles[fileKey]!;
      if (!moIsFeatureFile(rec) || ignoredFiles.contains(fileKey)) continue;
      final groupKey = splitGroupOf[fileKey] ?? '${r['source_kind']}|${r['source_id']}|${groupDirOf(r['dir_path'])}';
      final group = groups[groupKey];
      final sid = r['subject_id'] as int?;
      MoSubjectFile file() => MoSubjectFile(
            source: MoSourceRef(kind, r['source_id']! as String),
            relPath: r['rel_path']! as String,
            dirPath: (r['dir_path'] as String?) ?? '',
            name: (r['name'] as String?) ?? '',
            locator: r['locator']! as String,
            playablePath: MoLibrarySources.playablePath(kind, r['source_id']! as String, r['locator']! as String),
            size: (r['size'] as int?) ?? 0,
          );
      final mine = sid == subjectId || (sid == null && group?.subjectId == subjectId);
      if (mine) {
        if (r['episode_id'] == null) unmatched.add(MoOtherFile(file: file(), waiting: r['episode_wait'] == 1));
        continue;
      }
      if (keys.isEmpty || (sid == null && group?.ignored == true)) continue;
      final fileNames = {
        for (final t in [if (rec.title != null) rec.title!, ...rec.searchTitles])
          if (titleKey(t).isNotEmpty) titleKey(t),
      };
      if (fileNames.isEmpty || !moTitlesMatch(fileNames, keys)) continue;
      final other = sid != null ? (r['series_title'] as String?) : group?.title;
      maybe.add(MoOtherFile(file: file(), otherTitle: (other == null || other.isEmpty) ? null : other));
    }
    int byPath(MoOtherFile a, MoOtherFile b) => a.file.relPath.compareTo(b.file.relPath);
    unmatched.sort(byPath);
    maybe.sort(byPath);
    return MoOtherFiles(
      unmatched: unmatched.take(MoOtherFiles.limit).toList(),
      unmatchedTotal: unmatched.length,
      maybe: maybe.take(MoOtherFiles.limit).toList(),
      maybeTotal: maybe.length,
    );
  }
}
