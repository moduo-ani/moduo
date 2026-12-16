import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 旧缓存搬进 `moduo_meta.db`：
///
/// - `moduo_library.db` 的 `bgm_cache` 里 `subject`、`subject_full`、`episodes` 三种行（不带前缀的、
///   `moduo:`、`moduo+adult:` 三个命名空间）合成一部番一行、一份剧集；
/// - 媒体库的 `posters` 表记进新的海报表（尺寸 `common`，文件不动）；
/// - 找番按网址存的海报目录删掉（用到时按条目重取）。
///
/// 能重复跑：合并按取到的时间，新的盖旧的、完整的不被残缺的盖掉。中途断了能接着跑：每处理一批
/// 记一次游标（`kv` 的 `migrate.bgm_cache.cursor`），全部做完记 `migrate.bgm_cache = done`。
/// 旧表的行不删（留一个版本，出问题还能退回旧的读法）。
class MoMetaMigration {
  MoMetaMigration(this.library, this.meta, {this.discoverPosterDir, this.posterDir, this.batch = 400});

  final Database library;
  final MoMetaStore meta;

  /// 找番旧的海报目录（`<数据目录>/cache/discover_posters`）；null 时不管。
  final Directory? discoverPosterDir;

  /// 新的海报目录（`<数据目录>/posters`）：找番的旧海报对得上条目的搬到这里。null 时全部删掉。
  final Directory? posterDir;
  final int batch;

  static const doneKey = 'migrate.bgm_cache';
  static const cursorKey = 'migrate.bgm_cache.cursor';
  static const kinds = ['subject', 'subject_full', 'episodes'];
  static const scopes = ['', 'moduo:', 'moduo+adult:'];

  static Future<void>? _running;

  /// 正在迁移（外框超过 1 秒时提示「正在整理番剧资料…」）。
  static final ValueNotifier<bool> running = ValueNotifier<bool>(false);

  /// 做过就不再做；同一时间只跑一次。
  static Future<MoMetaMigrationReport?> ensure(Database library, MoMetaStore meta, {Directory? discoverPosterDir, Directory? posterDir}) async {
    if (await meta.getValue(doneKey) == 'done') return null;
    final existing = _running;
    if (existing != null) {
      await existing;
      return null;
    }
    final m = MoMetaMigration(library, meta, discoverPosterDir: discoverPosterDir, posterDir: posterDir);
    final future = m.run();
    _running = future;
    MoMetaMigration.running.value = true;
    try {
      return await future;
    } finally {
      _running = null;
      MoMetaMigration.running.value = false;
    }
  }

  /// 迁移前（旧库）的计数。
  Future<Map<String, int>> legacyCounts() async {
    Future<int> n(String sql, [List<Object?> args = const []]) async =>
        ((await library.rawQuery(sql, args)).first.values.first as int?) ?? 0;
    final kindList = [for (final s in scopes) for (final k in kinds) '$s$k'];
    final marks = List.filled(kindList.length, '?').join(',');
    final out = <String, int>{};
    for (final k in kinds) {
      out['bgm_cache.$k'] = await n('SELECT COUNT(*) FROM bgm_cache WHERE kind IN (${List.filled(scopes.length, '?').join(',')})',
          [for (final s in scopes) '$s$k']);
    }
    out['bgm_cache.distinct_subjects'] = await n(
        "SELECT COUNT(DISTINCT key) FROM bgm_cache WHERE kind IN ($marks) AND kind NOT LIKE '%episodes'", kindList);
    out['bgm_cache.episode_rows'] = await _legacyEpisodeRows();
    out['library.posters'] = await n('SELECT COUNT(*) FROM posters WHERE path IS NOT NULL');
    final dir = discoverPosterDir;
    out['discover_posters.files'] = dir != null && dir.existsSync() ? dir.listSync().whereType<File>().length : 0;
    return out;
  }

  Future<int> _legacyEpisodeRows() async {
    var total = 0;
    final rows = await library.query('bgm_cache', columns: ['json'], where: "kind IN ('episodes', 'moduo:episodes', 'moduo+adult:episodes')");
    for (final r in rows) {
      try {
        final j = jsonDecode(r['json']! as String);
        if (j is List) total += j.length;
      } catch (_) {}
    }
    return total;
  }

  Future<MoMetaMigrationReport> run() async {
    final sw = Stopwatch()..start();
    final before = await legacyCounts();
    final metaBefore = await meta.counts();
    final kindList = [for (final s in scopes) for (final k in kinds) '$s$k'];
    final marks = List.filled(kindList.length, '?').join(',');
    var cursor = await meta.getValue(cursorKey);
    var processed = 0;
    var skipped = 0;
    while (true) {
      final where = StringBuffer('kind IN ($marks)');
      final args = <Object?>[...kindList];
      final c = cursor;
      if (c != null) {
        final i = c.indexOf('\u0000');
        where.write(' AND (kind > ? OR (kind = ? AND key > ?))');
        final k = c.substring(0, i), key = c.substring(i + 1);
        args.addAll([k, k, key]);
      }
      final rows = await library.query('bgm_cache',
          columns: ['kind', 'key', 'json', 'fetched_at'], where: '$where', whereArgs: args, orderBy: 'kind, key', limit: batch);
      if (rows.isEmpty) break;
      await meta.db.transaction((txn) async {
        for (final r in rows) {
          final kind = r['kind']! as String;
          final key = r['key']! as String;
          final id = int.tryParse(key);
          final scope = scopes.lastWhere((s) => s.isNotEmpty && kind.startsWith(s), orElse: () => '');
          final bare = kind.substring(scope.length);
          final source = scope.isEmpty ? 'bangumi' : 'moduo';
          final at = DateTime.fromMillisecondsSinceEpoch(r['fetched_at']! as int);
          if (id == null || id <= 0) {
            skipped++;
            continue;
          }
          try {
            final j = jsonDecode(r['json']! as String);
            switch (bare) {
              case 'subject':
                await meta.mergeLegacy(id, j is Map ? j.cast<String, Object?>() : null,
                    basic: true, detail: false, source: source, fetchedAt: at, txn: txn);
              case 'subject_full':
                await meta.mergeLegacy(id, j is Map ? j.cast<String, Object?>() : null,
                    basic: false, detail: true, source: source, fetchedAt: at, txn: txn);
              case 'episodes':
                if (j is! List) break;
                final old = await txn.query('episode_sets', columns: ['fetched_at'], where: 'subject_id = ?', whereArgs: [id]);
                if (old.isNotEmpty && (old.first['fetched_at']! as int) >= at.millisecondsSinceEpoch) break;
                await meta.putEpisodes(
                  id,
                  [for (final e in j) if (e is Map && e['id'] is num) MoBgmEpisode.fromJson(e.cast<String, Object?>())],
                  source: source,
                  at: at,
                  txn: txn,
                );
            }
            processed++;
          } catch (e) {
            skipped++;
            debugPrint('[MoMetaMigration] 跳过一条旧缓存（$bare）：${e.runtimeType}');
          }
        }
        final last = rows.last;
        cursor = '${last['kind']}\u0000${last['key']}';
        await txn.insert('kv', {'key': cursorKey, 'value': cursor}, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      if (rows.length < batch) break;
    }

    // 媒体库的海报：记进新表（文件路径照旧）；新表里已经有的不动。
    var posters = 0;
    for (final r in await library.query('posters')) {
      final id = r['subject_id']! as int;
      if (await meta.poster(id, 'common') != null) continue;
      await meta.putPoster(
        id,
        'common',
        url: r['url'] as String?,
        path: r['path'] as String?,
        fetchedAt: r['fetched_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['fetched_at']! as int),
        failedAt: r['failed_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['failed_at']! as int),
      );
      posters++;
    }

    // 找番按网址存的海报（文件名是网址的 SHA-1）：从资料库和找番的列表缓存里认出每个网址是哪部番、哪个
    // 尺寸，对得上的搬进新的海报表（离线时照样有图），对不上的删掉，用到时按条目重取。
    var removedFiles = 0;
    var adopted = 0;
    final dir = discoverPosterDir;
    final into = posterDir;
    if (dir != null && dir.existsSync()) {
      try {
        final byName = <String, ({int id, String size, String url})>{};
        void note(int id, String size, String? url) {
          if (url == null || url.isEmpty) return;
          byName.putIfAbsent('${sha1.convert(utf8.encode(url))}.img', () => (id: id, size: size, url: url));
        }

        for (final r in await meta.db.query('subjects', columns: ['subject_id', 'json'], where: 'json IS NOT NULL')) {
          final item = MoBgmCatalogItem.fromJson({...(jsonDecode(r['json']! as String) as Map).cast<String, Object?>(), 'id': r['subject_id']});
          note(item.id, 'common', item.imageUrl);
          note(item.id, 'large', item.largeImageUrl);
        }
        final lists = [for (final s in scopes) for (final k in const ['calendar', 'browse', 'find']) '$s$k'];
        for (final r in await library.query('bgm_cache',
            columns: ['json'], where: 'kind IN (${List.filled(lists.length, '?').join(',')})', whereArgs: lists)) {
          try {
            final j = jsonDecode(r['json']! as String);
            final items = j is List ? j : (j is Map && j['data'] is List ? j['data'] as List : const []);
            for (final i in items) {
              if (i is! Map || i['id'] is! num) continue;
              final item = MoBgmCatalogItem.fromJson(i.cast<String, Object?>());
              note(item.id, 'common', item.imageUrl);
              note(item.id, 'large', item.largeImageUrl);
            }
          } catch (_) {}
        }
        if (into != null && !into.existsSync()) into.createSync(recursive: true);
        for (final f in dir.listSync().whereType<File>()) {
          final hit = byName[p.basename(f.path)];
          if (hit != null && into != null && await meta.poster(hit.id, hit.size) == null) {
            final ext = p.extension(Uri.tryParse(hit.url)?.path ?? '');
            final target = File(p.join(into.path, '${hit.id}-${hit.size}${ext.isEmpty ? '.jpg' : ext}'));
            f.copySync(target.path);
            await meta.putPoster(hit.id, hit.size, url: hit.url, path: target.path, fetchedAt: f.lastModifiedSync());
            adopted++;
          } else {
            removedFiles++;
          }
        }
        dir.deleteSync(recursive: true);
      } catch (e) {
        debugPrint('[MoMetaMigration] 搬找番旧海报失败：${e.runtimeType}');
      }
    }

    await meta.setValue(doneKey, 'done');
    sw.stop();
    final report = MoMetaMigrationReport(
      legacyBefore: before,
      metaBefore: metaBefore,
      metaAfter: await meta.counts(),
      processed: processed,
      skipped: skipped,
      postersMoved: posters,
      discoverPostersAdopted: adopted,
      discoverFilesRemoved: removedFiles,
      elapsed: sw.elapsed,
    );
    debugPrint('[MoMetaMigration] $report');
    return report;
  }
}

class MoMetaMigrationReport {
  const MoMetaMigrationReport({
    required this.legacyBefore,
    required this.metaBefore,
    required this.metaAfter,
    required this.processed,
    required this.skipped,
    required this.postersMoved,
    required this.discoverPostersAdopted,
    required this.discoverFilesRemoved,
    required this.elapsed,
  });

  final Map<String, int> legacyBefore;
  final Map<String, int> metaBefore;
  final Map<String, int> metaAfter;
  final int processed;
  final int skipped;
  final int postersMoved;
  final int discoverPostersAdopted;
  final int discoverFilesRemoved;
  final Duration elapsed;

  @override
  String toString() => '旧缓存 $legacyBefore → 资料库 $metaAfter（迁移前 $metaBefore）；处理 $processed 条、跳过 $skipped 条，'
      '媒体库海报 $postersMoved 张，找番旧海报搬过来 $discoverPostersAdopted 张、删掉对不上的 $discoverFilesRemoved 个，用了 ${elapsed.inMilliseconds} 毫秒';
}
