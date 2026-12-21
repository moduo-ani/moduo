import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_moduo_shape.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_migration.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 番剧资料存本机（`moduo_meta.db`）、旧缓存迁移、仓库的核对规则、读旧缓存的命名空间。
/// 不联网（MockClient）。
Map<String, Object?> _subjectJson(int id, {String nameCn = '药屋少女的呢喃', String date = '2025-01-10', int eps = 24, String? summary}) => {
      'id': id,
      'type': 2,
      'name': '薬屋のひとりごと',
      'name_cn': nameCn,
      'date': date,
      'platform': 'TV',
      'eps': eps,
      'infobox': [
        {'key': '中文名', 'value': nameCn},
        {'key': '别名', 'value': [{'v': 'Kusuriya no Hitorigoto'}]},
        {'key': '导演', 'value': '长沼范裕'},
        {'key': '音乐', 'value': '神前晓'},
      ],
      'images': {'common': 'https://lain.bgm.tv/pic/cover/c/$id.jpg', 'large': 'https://lain.bgm.tv/pic/cover/l/$id.jpg'},
      'rating': {'score': 8.1, 'rank': 300, 'total': 9000},
      'tags': [for (var i = 0; i < 15; i++) {'name': 'tag$i', 'count': 10 - i}],
      'summary': summary ?? '猫猫是一名药师。',
      'sites': {'mikan': '3141'},
    };

http.Response _res(String body, int status) =>
    http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  sqfliteFfiInit();

  // 资料库用临时文件：两个库都开 inMemoryDatabasePath 时 ffi 给的是同一个。
  late MoMetaStore meta;
  late Directory metaDir;
  setUp(() async {
    metaDir = await Directory.systemTemp.createTemp('moduo_meta_db');
    meta = await MoMetaStore.openAt('${metaDir.path}/moduo_meta.db', factory: databaseFactoryFfi);
  });
  tearDown(() async {
    await meta.close();
    await metaDir.delete(recursive: true);
  });

  group('资料库', () {
    test('完整条目一部一行：识别要的（别名）和番剧页要的（简介、标签）都在；infobox 只留别名和番剧页资料用的几项，标签最多 12 个', () async {
      await meta.putSubject(1, _subjectJson(1), source: 'bangumi', at: DateTime(2026, 11, 1));
      final r = (await meta.subject(1))!;
      expect((r.basic, r.detail, r.missing, r.source), (true, true, false, 'bangumi'));
      expect(r.subject!.aliases, containsAll(['药屋少女的呢喃', 'Kusuriya no Hitorigoto']));
      expect(r.catalog!.summary, '猫猫是一名药师。');
      expect(r.catalog!.tags, hasLength(12));
      expect(r.catalog!.largeImageUrl, endsWith('/l/1.jpg'));
      expect((r.json!['infobox'] as List).map((i) => (i as Map)['key']), ['中文名', '别名', '导演']);
      expect(r.catalog!.facts.directors.map((c) => c.name), ['长沼范裕'], reason: '官方来源读本机也有导演');
    });

    test('番剧页资料跟着条目存：摩多服务的季度、原作、导演、制作公司，收藏人数、评分分布、meta_tags 都留着', () async {
      final raw = moModuoSubject({
        'id': 5,
        'name': 'Sousou no Frieren',
        'name_cn': '葬送的芙莉莲',
        'date': '2023-09-29',
        'platform': 'TV',
        'eps': 28,
        'meta_tags': ['TV', '漫画改'],
        'rating': {'score': 8.5, 'total': 9000, 'rank': 20},
        'rating_count': {for (var s = 1; s <= 10; s++) '$s': s},
        'collection': {'wish': 1, 'doing': 2, 'collect': 3, 'on_hold': 4, 'dropped': 5},
        'season': '2023-10',
        'source_type': 'manga',
        'directors': [{'id': 31113, 'name': '斎藤圭一郎', 'name_cn': '斋藤圭一郎'}],
        'studios': [{'id': 603, 'name': 'MADHOUSE', 'name_cn': 'MADHOUSE'}],
      }, null);
      final fresh = MoBgmCatalogItem.fromJson({...raw, 'id': 5}).facts;
      await meta.putSubject(5, raw, source: 'moduo', at: DateTime(2026, 11, 1));
      final cached = (await meta.subject(5))!.catalog!.facts;
      expect(cached.toJson(), fresh.toJson());
      expect((cached.season, cached.sourceType), ('2023-10', 'manga'));
      expect(cached.directors.map((c) => (c.id, c.displayName)), [(31113, '斋藤圭一郎')]);
      expect(cached.studios.map((c) => c.id), [603]);
      expect(cached.collection?.toJson(), fresh.collection?.toJson());
      expect(cached.ratingCount, fresh.ratingCount);
      expect(cached.isEmpty, isFalse);
    });

    test('列表里带的残缺条目：本机没有才写，盖不掉完整条目', () async {
      await meta.putSubject(1, _subjectJson(1), source: 'bangumi', at: DateTime(2026, 11, 1));
      final partial = MoBgmCatalogItem.fromJson({'id': 1, 'name': 'x', 'name_cn': '列表里的名字'});
      final other = MoBgmCatalogItem.fromJson({'id': 2, 'name': 'y', 'name_cn': '另一部'});
      await meta.putPartial([partial, other], source: 'bangumi', at: DateTime(2026, 11, 2));
      expect((await meta.subject(1))!.catalog!.nameCn, '药屋少女的呢喃');
      final two = (await meta.subject(2))!;
      expect((two.basic, two.detail, two.catalog!.nameCn), (false, false, '另一部'));
    });

    test('一次问几部番的本篇有几集、最后一集哪天放送：SP 不算，没存章节的不在里面', () async {
      await meta.putEpisodes(1, const [
        MoBgmEpisode(id: 11, type: 0, sort: 13, ep: 1, airdate: '2026-07-05'),
        MoBgmEpisode(id: 12, type: 0, sort: 14, ep: 2, airdate: '2026-07-12'),
        MoBgmEpisode(id: 19, type: 1, sort: 99, airdate: '2027-01-01'),
      ], source: 'bangumi', at: DateTime(2026, 11, 1));
      await meta.putEpisodes(2, const [MoBgmEpisode(id: 21, type: 0, sort: 1, ep: 1)], source: 'bangumi', at: DateTime(2026, 11, 1));
      await meta.putEpisodes(3, const [
        MoBgmEpisode(id: 31, type: 0, sort: 1, ep: 1, airdate: '2026-07-05'),
        MoBgmEpisode(id: 32, type: 0, sort: 2, ep: 2, airdate: '待定'),
      ], source: 'bangumi', at: DateTime(2026, 11, 1));
      expect(await meta.chapterEnds([1, 2, 3, 4]), {
        1: (count: 2, lastDated: DateTime(2026, 7, 12), lastHasDate: true),
        2: (count: 1, lastDated: null, lastHasDate: false),
        3: (count: 2, lastDated: DateTime(2026, 7, 5), lastHasDate: false),
      });
      expect(await meta.chapterEnds(const []), isEmpty);
    });

    test('剧集整份换掉；没有的条目是 null', () async {
      expect(await meta.episodes(1), isNull);
      await meta.putEpisodes(1, [const MoBgmEpisode(id: 11, type: 0, sort: 1, ep: 1), const MoBgmEpisode(id: 12, type: 0, sort: 2, ep: 2)],
          source: 'bangumi', at: DateTime(2026, 11, 1));
      await meta.putEpisodes(1, [const MoBgmEpisode(id: 13, type: 0, sort: 1, ep: 1)], source: 'bangumi', at: DateTime(2026, 11, 2));
      expect((await meta.episodes(1))!.episodes.map((e) => e.id), [13]);
    });
  });

  group('旧缓存迁移', () {
    late MoLibraryDb lib;
    late Directory tmp;

    setUp(() async {
      lib = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      tmp = await Directory.systemTemp.createTemp('moduo_meta');
    });
    tearDown(() async {
      await lib.close();
      await tmp.delete(recursive: true);
    });

    Future<void> legacy(String kind, String key, Object? json, DateTime at) => lib.db.insert(
        'bgm_cache', {'kind': kind, 'key': key, 'json': jsonEncode(json), 'fetched_at': at.millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);

    test('三个命名空间的条目和剧集合成一部一行；海报记进新表；找番按网址存的删掉；做过就跳过', () async {
      final recognition = MoBgmSubject.fromJson(_subjectJson(1)).toJson();
      final full = MoBgmCatalogItem.fromJson(_subjectJson(1)).toJson();
      await legacy('subject', '1', recognition, DateTime(2026, 10, 1));
      await legacy('subject_full', '1', full, DateTime(2026, 10, 5));
      await legacy('moduo:subject', '2', MoBgmSubject.fromJson(_subjectJson(2, nameCn: '服务来的')).toJson(), DateTime(2026, 10, 1));
      await legacy('moduo+adult:subject_full', '3', MoBgmCatalogItem.fromJson(_subjectJson(3)).toJson(), DateTime(2026, 10, 1));
      await legacy('subject', '4', null, DateTime(2026, 10, 1));
      await legacy('episodes', '1', [const MoBgmEpisode(id: 11, type: 0, sort: 1, ep: 1).toJson()], DateTime(2026, 10, 1));
      await legacy('moduo:episodes', '1', [const MoBgmEpisode(id: 11, type: 0, sort: 1, ep: 1).toJson(), const MoBgmEpisode(id: 12, type: 0, sort: 2, ep: 2).toJson()],
          DateTime(2026, 10, 9));
      await legacy('search', 'x', [], DateTime(2026, 10, 1));
      await lib.db.insert('posters', {'subject_id': 1, 'url': 'https://lain.bgm.tv/pic/cover/c/1.jpg', 'path': '${tmp.path}/1.jpg', 'fetched_at': 1});
      final discover = Directory('${tmp.path}/discover_posters')..createSync();
      File('${discover.path}/abc.img').writeAsStringSync('x');
      // 找番按网址存的：番剧页那份的大图，文件名是网址的 SHA-1。
      File('${discover.path}/${sha1.convert(utf8.encode('https://lain.bgm.tv/pic/cover/l/1.jpg'))}.img').writeAsStringSync('large');
      final posterDir = Directory('${tmp.path}/posters');

      final m = MoMetaMigration(lib.db, meta, discoverPosterDir: discover, posterDir: posterDir);
      final before = await m.legacyCounts();
      expect(before['bgm_cache.subject'], 3);
      expect(before['bgm_cache.subject_full'], 2);
      expect(before['discover_posters.files'], 2);
      final report = await m.run();
      expect(report.processed, 7);
      final one = (await meta.subject(1))!;
      expect((one.basic, one.detail), (true, true), reason: '识别那份的别名和番剧页那份的简介合在一起');
      expect(one.subject!.aliases, contains('Kusuriya no Hitorigoto'));
      expect(one.catalog!.summary, '猫猫是一名药师。');
      expect(one.fetchedAt, DateTime(2026, 10, 5));
      expect((await meta.subject(2))!.source, 'moduo');
      expect((await meta.subject(3))!.detail, isTrue);
      expect((await meta.subject(4))!.missing, isTrue);
      expect((await meta.episodes(1))!.episodes.map((e) => e.id), [11, 12], reason: '取新的那份');
      expect((await meta.poster(1, 'common'))!.path, '${tmp.path}/1.jpg');
      expect(discover.existsSync(), isFalse);
      expect((report.discoverPostersAdopted, report.discoverFilesRemoved), (1, 1));
      final large = (await meta.poster(1, 'large'))!;
      expect((large.url, File(large.path!).readAsStringSync()), ('https://lain.bgm.tv/pic/cover/l/1.jpg', 'large'));
      expect(large.path, startsWith(posterDir.path));
      expect(report.metaAfter['subjects'], 4);
      expect(await lib.db.query('bgm_cache'), hasLength(8), reason: '旧表的行留着');

      expect(await MoMetaMigration.ensure(lib.db, meta), isNull, reason: '做过就跳过');
    });

    test('能重复跑、断了接着跑：游标之后新出现的才处理', () async {
      await legacy('subject', '1', MoBgmSubject.fromJson(_subjectJson(1)).toJson(), DateTime(2026, 10, 1));
      await legacy('subject', '2', MoBgmSubject.fromJson(_subjectJson(2)).toJson(), DateTime(2026, 10, 1));
      final first = await MoMetaMigration(lib.db, meta, batch: 1).run();
      expect(first.processed, 2);
      // 假装上次在最后一批之后、记「完成」之前断了：游标还在，完成标记没有。
      await meta.db.delete('kv', where: 'key = ?', whereArgs: [MoMetaMigration.doneKey]);
      await legacy('subject', '3', MoBgmSubject.fromJson(_subjectJson(3)).toJson(), DateTime(2026, 10, 1));
      final again = await MoMetaMigration(lib.db, meta).run();
      expect(again.processed, 1);
      expect(again.metaAfter['subjects'], 3);
      // 整个重跑（清掉游标）也不出错、不多出行。
      await meta.db.delete('kv');
      final rerun = await MoMetaMigration(lib.db, meta).run();
      expect(rerun.processed, 3);
      expect(rerun.metaAfter['subjects'], 3);
    });
  });

  group('仓库：本机优先，按规则核对', () {
    late DateTime now;
    late List<String> paths;
    var subjectBody = _subjectJson(1);
    var changes = <String, Object?>{'version': 7, 'changed': <int>[]};
    var changesStatus = 200;
    var offline = false;

    setUp(() {
      now = DateTime(2026, 11, 15);
      paths = [];
      subjectBody = _subjectJson(1, date: '2020-01-10');
      changes = {'version': 7, 'changed': <int>[]};
      changesStatus = 200;
      offline = false;
    });

    MockClient http0() => MockClient((r) async {
          paths.add('${r.method} ${r.url.path}');
          if (offline) throw http.ClientException('down');
          if (r.url.path.endsWith('/changes')) return _res(jsonEncode(changes), changesStatus);
          if (r.url.path.contains('/episodes')) {
            return _res(jsonEncode({'data': [{'id': 11, 'type': 0, 'sort': 1, 'ep': 1, 'airdate': '2020-01-10'}], 'total': 1}), 200);
          }
          if (r.url.path.endsWith('/v1/subjects/1')) {
            final j = Map<String, Object?>.of(subjectBody)..remove('infobox');
            return _res(jsonEncode({...j, 'aliases': ['Kusuriya no Hitorigoto'], 'poster': 'p/1/abcdefabcdef'}), 200);
          }
          return _res(jsonEncode(subjectBody), 200);
        });

    MoBangumiRepository repo({bool moduo = false}) => MoBangumiRepository(
          MoBangumiClient(
            httpClient: http0(),
            version: '0.1.0',
            enabled: () => true,
            endpoint: moduo ? () => MoBgmEndpoint.moduo(apiBases: [Uri.parse('https://moduo.test')]) : null,
            delay: (_) async {},
            clock: () => now,
          ),
          MoMemoryBangumiCache(),
          meta: meta,
          clock: () => now,
        );

    test('升级前存下的条目（没有 mo_trim）：番剧页重取一次补上资料，之后照常不请求；识别那条路不重取', () async {
      final r = repo();
      await r.subject(1);
      expect(paths, ['GET /v0/subjects/1']);
      // 照旧版本的样子改回去：没有 mo_trim，资料表只有别名和中文名。
      final row = (await meta.subject(1))!;
      final old = Map<String, Object?>.of(row.json!)
        ..remove('mo_trim')
        ..['infobox'] = [for (final i in row.json!['infobox'] as List) if ((i as Map)['key'] != '导演') i];
      await meta.db.rawUpdate('UPDATE subjects SET json = ? WHERE subject_id = 1', [jsonEncode(old)]);
      expect((await meta.subject(1))!.catalog!.facts.directors, isEmpty);
      await r.subject(1);
      expect(paths, hasLength(1), reason: '识别读本机，不为资料重取');
      final got = await r.catalogSubject(1);
      expect(got.value!.facts.directors.map((c) => c.name), ['长沼范裕']);
      expect(paths, ['GET /v0/subjects/1', 'GET /v0/subjects/1']);
      await r.catalogSubject(1);
      expect(paths, hasLength(2), reason: '补上以后照常按 90 天核对');
    });

    test('识别和番剧页共用一次请求；完结的 90 天内不再请求，过了才重取；连不上时用本机的', () async {
      final r = repo();
      expect((await r.subject(1))!.aliases, contains('Kusuriya no Hitorigoto'));
      expect((await r.catalogSubject(1)).value!.summary, '猫猫是一名药师。');
      expect(paths, ['GET /v0/subjects/1']);
      now = now.add(const Duration(days: 89));
      await r.subject(1);
      expect(paths, hasLength(1));
      now = now.add(const Duration(days: 2));
      offline = true;
      final stale = await r.catalogSubject(1);
      expect((stale.stale, stale.value!.nameCn), (true, '药屋少女的呢喃'));
      expect((await r.subject(1))!.nameCn, '药屋少女的呢喃', reason: '取不到不清空');
      offline = false;
      now = now.add(const Duration(minutes: 1)); // 连不上之后的冷却
      subjectBody = _subjectJson(1, date: '2020-01-10', nameCn: '新名字');
      expect((await r.subject(1))!.nameCn, '新名字');
    });

    test('在播的 1 天核对一次；点刷新立即取', () async {
      subjectBody = _subjectJson(1, date: '2026-10-05');
      final r = repo();
      await r.subject(1);
      now = now.add(const Duration(hours: 23));
      await r.subject(1);
      expect(paths, hasLength(1));
      now = now.add(const Duration(hours: 2));
      await r.subject(1);
      expect(paths, hasLength(2));
      await r.catalogSubject(1, refresh: true);
      expect(paths, hasLength(3));
    });

    test('剧集存本机；完结的 90 天内不再请求', () async {
      final r = repo();
      expect(await r.episodes(1), hasLength(1));
      now = now.add(const Duration(days: 30));
      await r.episodes(1);
      expect(paths, ['GET /v0/episodes']);
    });

    test('摩多服务：过了一天问 /v1/changes，没变只记核对时间，变了才重取；服务不提供时按时间规则', () async {
      final r = repo(moduo: true);
      changes = {'version': 7, 'changed': <int>[]};
      // 先拿到一个版本号（取条目时记下的是最近一次知道的版本）。
      await r.client.changes([1], since: 0);
      await r.subject(1);
      expect((await meta.subject(1))!.changeVersion, 7);
      paths.clear();
      now = now.add(const Duration(days: 2));
      changes = {'version': 8, 'changed': <int>[]};
      await r.subject(1);
      expect(paths, ['POST /v1/changes']);
      expect((await meta.subject(1))!.changeVersion, 8);
      paths.clear();
      now = now.add(const Duration(days: 2));
      changes = {'version': 9, 'changed': [1]};
      await r.subject(1);
      expect(paths, ['POST /v1/changes', 'GET /v1/subjects/1']);
      paths.clear();
      now = now.add(const Duration(days: 2));
      changesStatus = 404;
      await r.subject(1);
      expect(paths, ['POST /v1/changes'], reason: '服务不提供：完结的照 90 天的规则，不重取');
      paths.clear();
      now = now.add(const Duration(hours: 12));
      await r.subject(1);
      expect(paths, isEmpty, reason: '404 之后一天内不再问');
    });

    test('一批里该重取的：摩多服务一次问一批，没变的记下核对时间', () async {
      final r = repo(moduo: true);
      await r.client.changes([1], since: 0);
      await r.subject(1);
      now = now.add(const Duration(days: 2));
      paths.clear();
      changes = {'version': 8, 'changed': <int>[]};
      expect(await r.staleSubjects([1, 2]), {2});
      expect(paths, ['POST /v1/changes']);
    });

    test('找番的列表把条目（残缺的）也存一份', () async {
      final r = MoBangumiRepository(
        MoBangumiClient(
          httpClient: MockClient((req) async => _res(
              jsonEncode([
                {'weekday': {'id': 1}, 'items': [{'id': 5, 'name': 'a', 'name_cn': '周一的番'}]},
              ]),
              200)),
          version: '0.1.0',
          enabled: () => true,
          discoverEnabled: () => true,
          delay: (_) async {},
        ),
        MoMemoryBangumiCache(),
        meta: meta,
      );
      await r.calendar();
      expect((await meta.subject(5))!.catalog!.nameCn, '周一的番');
    });
  });

  group('媒体库读资料', () {
    late MoLibraryStore store;
    setUp(() async {
      store = MoLibraryStore(await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi));
    });
    tearDown(() => store.database.close());

    test('有资料库时读它：条目、剧集、集数、海报', () async {
      store.meta = meta;
      await meta.putSubject(1, _subjectJson(1, eps: 0), source: 'moduo', at: DateTime(2026, 11, 1));
      await meta.putEpisodes(1, [const MoBgmEpisode(id: 11, type: 0, sort: 1), const MoBgmEpisode(id: 12, type: 1, sort: 1)],
          source: 'moduo', at: DateTime(2026, 11, 1));
      await store.writePoster(1, url: 'u', path: 'p', now: DateTime(2026, 11, 1));
      expect((await store.cachedSubject(1))!.nameCn, '药屋少女的呢喃');
      expect(await store.cachedEpisodes(1), hasLength(2));
      expect(await store.subjectEpisodeTotals([1]), {1: 1});
      expect(await store.posterPaths(), {1: 'p'});
      expect((await meta.poster(1, 'common'))!.url, 'u');
    });

    test('海报先用 common；只有别的尺寸时用那一张（番剧页下的是 large）', () async {
      store.meta = meta;
      await meta.putPoster(1, 'large', url: 'l1', path: 'p1-large', fetchedAt: DateTime(2026, 11, 1));
      await meta.putPoster(1, 'common', url: 'c1', path: 'p1-common', fetchedAt: DateTime(2026, 11, 1));
      await meta.putPoster(2, 'large', url: 'l2', path: 'p2-large', fetchedAt: DateTime(2026, 11, 1));
      await meta.putPoster(3, 'common', url: 'c3', failedAt: DateTime(2026, 11, 1));
      expect(await store.posterPaths(), {1: 'p1-common', 2: 'p2-large'});
    });

    test('没有资料库时读旧缓存：摩多服务命名空间下的也读得到（以前读不到）', () async {
      await store.database.insert('bgm_cache', {
        'kind': 'moduo:subject',
        'key': '1',
        'json': jsonEncode(MoBgmSubject.fromJson(_subjectJson(1)).toJson()),
        'fetched_at': 1,
      });
      await store.database.insert('bgm_cache', {
        'kind': 'moduo:episodes',
        'key': '1',
        'json': jsonEncode([const MoBgmEpisode(id: 11, type: 0, sort: 1).toJson()]),
        'fetched_at': 1,
      });
      expect((await store.cachedSubject(1))!.nameCn, '药屋少女的呢喃');
      expect(await store.cachedEpisodes(1), hasLength(1));
      expect(await store.subjectEpisodeTotals([1]), {1: 24});
    });
  });
}
