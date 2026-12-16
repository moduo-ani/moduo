import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_migration.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 量迁移耗时、出前后计数（报告用）。平时跳过：
///
/// - `MODUO_MIGRATION_DIR=<目录>`：目录里放 `moduo_library.db`、`subscriptions.db`、`watch_history.db` 的
///   **拷贝**（比如测试配置的），在拷贝上跑番剧资料迁移、订阅库升级、观看记录回填；
/// - `MODUO_MIGRATION_SYNTH=<部数>`：造一份这么多部番的旧缓存（每部识别和番剧页各一份、24 集），量迁移。
void main() {
  sqfliteFfiInit();
  final dir = Platform.environment['MODUO_MIGRATION_DIR'];
  final synth = int.tryParse(Platform.environment['MODUO_MIGRATION_SYNTH'] ?? '');

  test('拷贝上的真实库：番剧资料迁移、订阅库 v6、观看记录回填', () async {
    final lib = await MoLibraryDb.openAt('$dir/moduo_library.db', factory: databaseFactoryFfi);
    final meta = await MoMetaStore.openAt('$dir/moduo_meta.db', factory: databaseFactoryFfi);
    final discover = Directory('$dir/discover_posters');
    final m = MoMetaMigration(lib.db, meta, discoverPosterDir: discover);
    final report = await m.run();
    // ignore: avoid_print
    print('番剧资料迁移：$report');

    final subsPath = '$dir/subscriptions.db';
    final rawBefore = await databaseFactoryFfi.openDatabase(subsPath, options: OpenDatabaseOptions(readOnly: true));
    final vBefore = await rawBefore.getVersion();
    final followsBefore = (await rawBefore.rawQuery('SELECT COUNT(*) AS n FROM follows WHERE deleted = 0')).first['n'];
    final rulesBefore = (await rawBefore.rawQuery('SELECT COUNT(*) AS n FROM rules WHERE deleted = 0')).first['n'];
    await rawBefore.close();
    final sw = Stopwatch()..start();
    final store = await MoFeedStore.openAt(subsPath, factory: databaseFactoryFfi);
    sw.stop();
    // ignore: avoid_print
    print('订阅库：v$vBefore → v${await store.db.getVersion()}，追番 $followsBefore 条、规则 $rulesBefore 条，升级用了 ${sw.elapsedMilliseconds} 毫秒；'
        '备份 ${File('$subsPath.v$vBefore.bak').existsSync()}');

    final wh = await databaseFactoryFfi.openDatabase('$dir/watch_history.db', options: OpenDatabaseOptions(readOnly: true));
    final history = [
      for (final r in await wh.query('watch_history'))
        WatchHistoryItem(
          filePath: r['file_path']! as String,
          animeName: (r['anime_name'] as String?) ?? '',
          watchProgress: ((r['watch_progress'] as num?) ?? 0).toDouble(),
          lastPosition: (r['last_position'] as int?) ?? 0,
          duration: (r['duration'] as int?) ?? 0,
          lastWatchTime: DateTime.tryParse((r['last_watch_time'] as String?) ?? '') ?? DateTime(2000),
        ),
    ];
    await wh.close();
    final files = await MoLibraryStore(lib).recognizedFiles();
    final t = MoTracking(store: () async => store, episodesOf: (id) async => (await meta.episodes(id))?.episodes);
    final back = await t.backfillFromHistory(history: history, files: files);
    // ignore: avoid_print
    print('观看记录回填：$back');
    // ignore: avoid_print
    print('追番计数：${jsonEncode(await t.counts())}');
    await store.db.close();
    await meta.close();
    await lib.close();
  }, skip: dir == null ? '要 MODUO_MIGRATION_DIR' : null, timeout: const Timeout(Duration(minutes: 10)));

  test('造的大库：迁移耗时', () async {
    final tmp = await Directory.systemTemp.createTemp('moduo_synth');
    final lib = await MoLibraryDb.openAt('${tmp.path}/moduo_library.db', factory: databaseFactoryFfi);
    final meta = await MoMetaStore.openAt('${tmp.path}/moduo_meta.db', factory: databaseFactoryFfi);
    final n = synth!;
    await lib.db.transaction((txn) async {
      for (var id = 1; id <= n; id++) {
        final j = {
          'id': id,
          'name': 'Name $id',
          'name_cn': '番剧 $id',
          'date': '2024-0${1 + id % 9}-01',
          'platform': 'TV',
          'eps': 24,
          'infobox': [
            {'key': '别名', 'value': [{'v': 'Alias $id'}]},
          ],
          'images': {'common': 'https://lain.bgm.tv/pic/cover/c/$id.jpg', 'large': 'https://lain.bgm.tv/pic/cover/l/$id.jpg'},
          'rating': {'score': 7.5, 'rank': id, 'total': 1000},
          'tags': [for (var k = 0; k < 12; k++) {'name': 'tag$k'}],
          'summary': '简介' * 80,
        };
        final at = DateTime(2026, 10, 1).millisecondsSinceEpoch;
        await txn.insert('bgm_cache', {'kind': 'subject', 'key': '$id', 'json': jsonEncode(MoBgmSubject.fromJson(j).toJson()), 'fetched_at': at});
        await txn.insert('bgm_cache', {'kind': 'subject_full', 'key': '$id', 'json': jsonEncode(MoBgmCatalogItem.fromJson(j).toJson()), 'fetched_at': at});
        await txn.insert('bgm_cache', {
          'kind': 'episodes',
          'key': '$id',
          'json': jsonEncode([for (var e = 1; e <= 24; e++) MoBgmEpisode(id: id * 1000 + e, type: 0, sort: e.toDouble(), ep: e.toDouble(), name: 'ep $e', airdate: '2024-01-01').toJson()]),
          'fetched_at': at,
        });
      }
    });
    final report = await MoMetaMigration(lib.db, meta).run();
    // ignore: avoid_print
    print('造的 $n 部：$report');
    expect(report.metaAfter['subjects'], n);
    expect(report.metaAfter['episodes'], n * 24);
    await meta.close();
    await lib.close();
    await tmp.delete(recursive: true);
  }, skip: synth == null ? '要 MODUO_MIGRATION_SYNTH' : null, timeout: const Timeout(Duration(minutes: 10)));
}
