import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 番剧页「关联」的数据（番剧页-关联方案 R3）：摩多服务跟着条目存、不多发请求；官方来源打开番剧页时多一个请求、
/// 30 天缓存、受联网开关管；旧版摩多服务不显示。不联网（MockClient）。

http.Response _res(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// 摩多服务的条目：第二季，前面第一季、后面剧场版和第三季，挂一部番外篇和一部成人向的续集。
Map<String, Object?> _v1Subject({bool withSeries = true, String s3Name = 'S3'}) {
  Map<String, Object?> line(int id, String name, String platform, String date, {bool nsfw = false}) => {
        'id': id, 'name': name, 'name_cn': '$name（中）', 'platform': platform, 'date': date, 'eps': 12,
        'poster': 'p/$id/0123456789ab', 'nsfw': nsfw,
      };
  Map<String, Object?> rel(int id, int type, String relation, String name, String platform, String date, {bool nsfw = false}) =>
      {...line(id, name, platform, date, nsfw: nsfw), 'relation_type': type, 'relation': relation};
  return {
    'id': 2,
    'name': 'S2',
    'name_cn': 'S2（中）',
    'date': '2017-04-01',
    'platform': 'TV',
    'eps': 12,
    'aliases': <String>[],
    'summary': '第二季。',
    'tags': <Object>[],
    'poster': null,
    'nsfw': false,
    'relations': [
      rel(1, 2, '前传', 'S1', 'TV', '2015-04-01'),
      rel(3, 3, '续集', 'Movie', '剧场版', '2018-08-01'),
      rel(5, 6, '番外篇', 'OVA', 'OVA', '2016-01-01'),
      rel(6, 3, '续集', 'Adult', 'OVA', '2019-01-01', nsfw: true),
      rel(8, 7, '角色出演', 'Cameo', 'TV', '2012-01-01'),
    ],
    if (withSeries)
      'series': [
        line(1, 'S1', 'TV', '2015-04-01'),
        line(2, 'S2', 'TV', '2017-04-01'),
        line(3, 'Movie', '剧场版', '2018-08-01'),
        line(6, 'Adult', 'OVA', '2019-01-01', nsfw: true),
        line(4, s3Name, 'TV', '2020-10-01'),
      ],
    'sites': <String, Object?>{},
  };
}

/// 官方 `/v0/subjects/2/subjects`：书、游戏也在里面，没有作品类型和日期。
List<Map<String, Object?>> _v0Related() => [
      {'id': 1, 'type': 2, 'name': 'S1', 'name_cn': '第一季', 'relation': '前传', 'images': {'common': 'https://lain.bgm.tv/c/1.jpg'}},
      {'id': 3, 'type': 2, 'name': 'Movie', 'name_cn': '剧场版', 'relation': '续集', 'images': {'common': 'https://lain.bgm.tv/c/3.jpg'}},
      {'id': 4, 'type': 2, 'name': 'S3', 'name_cn': '第三季', 'relation': '续集', 'images': <String, Object?>{}},
      {'id': 5, 'type': 2, 'name': 'OVA', 'name_cn': '', 'relation': '番外篇', 'images': null},
      {'id': 6, 'type': 2, 'name': 'Adult', 'name_cn': '', 'relation': '续集'},
      {'id': 90, 'type': 1, 'name': 'Novel', 'name_cn': '小说', 'relation': '原作'},
      {'id': 91, 'type': 4, 'name': 'Game', 'name_cn': '游戏', 'relation': '衍生'},
    ];

Map<String, Object?> _v0Subject(int id, {String platform = 'TV', String date = '2017-04-01', bool nsfw = false}) => {
      'id': id, 'type': 2, 'name': 'X$id', 'name_cn': '', 'date': date, 'platform': platform, 'eps': 12, 'summary': '', 'nsfw': nsfw,
    };

List<int> _ids(List<MoRelatedItem> l) => [for (final i in l) i.id];

/// 排好的一串按显示分组取（六个组）。
extension on List<MoRelatedItem> {
  List<MoRelatedItem> of(String g) => [for (final i in this) if (i.group == g) i];
  List<MoRelatedItem> get mains => of(moGroupMain);
  List<MoRelatedItem> get prequels => of(moGroupPrequel);
  List<MoRelatedItem> get sequels => of(moGroupSequel);
  List<MoRelatedItem> get movies => of(moGroupMovie);
  List<MoRelatedItem> get extras => of(moGroupExtra);
  List<MoRelatedItem> get others => of(moGroupOther);
}

/// 新版摩多服务的条目：多了排好的 `related` 和 `main_story`。药屋少女的呢喃这种形态：从 OVA 页进来，
/// Bangumi 上 OVA 记的是「续集」，摩多把它所属的电视动画两季排进「正篇」，另一部也记成「续集」的 OVA 排进「番外」，带着关系名。
Map<String, Object?> _v1Layout() {
  Map<String, Object?> it(int id, String name, String platform, String date, String? relation, String group, {int eps = 12, bool nsfw = false}) => {
        'id': id, 'name': name, 'name_cn': name, 'platform': platform, 'date': date, 'eps': eps, 'poster': null, 'nsfw': nsfw,
        'relation': relation, 'group': group,
      };
  return {
    ..._v1Subject(),
    'id': 2,
    'platform': 'OVA',
    'main_story': false,
    'related': [
      it(1, '药屋少女的呢喃', 'TV', '2023-10-21', '前传', 'main', eps: 24),
      it(4, '药屋少女的呢喃 第2期', 'TV', '2025-01-10', null, 'main', eps: 24),
      it(7, '药屋少女的呢喃 OVA 2', 'OVA', '2025-07-01', '续集', 'extra', eps: 1),
      it(6, 'Adult', 'OVA', '2019-01-01', '续集', 'extra', nsfw: true),
      it(9, '总集篇', 'TV', '2024-12-01', '总集篇', 'other', eps: 1),
    ],
  };
}

void main() {
  sqfliteFfiInit();

  late MoMetaStore meta;
  late Directory metaDir;
  late DateTime now;
  late List<String> paths;
  late bool offline;
  late Object v1Body;
  late Object v0Related;
  late int relatedStatus;
  late bool matchOn;
  late bool discoverOn;

  setUp(() async {
    metaDir = await Directory.systemTemp.createTemp('moduo_related');
    meta = await MoMetaStore.openAt('${metaDir.path}/moduo_meta.db', factory: databaseFactoryFfi);
    now = DateTime(2026, 11, 19);
    paths = [];
    offline = false;
    v1Body = _v1Subject();
    v0Related = _v0Related();
    relatedStatus = 200;
    matchOn = true;
    discoverOn = true;
  });
  tearDown(() async {
    await meta.close();
    await metaDir.delete(recursive: true);
  });

  MockClient http0() => MockClient((r) async {
        paths.add('${r.method} ${r.url.path}');
        if (offline) throw http.ClientException('down');
        final p = r.url.path;
        if (p == '/v1/subjects/2') return _res(v1Body);
        if (p == '/v0/subjects/2/subjects') return _res(v0Related, relatedStatus);
        if (p == '/v0/subjects/2') return _res(_v0Subject(2));
        return _res({'title': 'Not Found'}, 404);
      });

  MoBangumiRepository repo({bool moduo = false}) => MoBangumiRepository(
        MoBangumiClient(
          httpClient: http0(),
          version: '0.1.0',
          enabled: () => matchOn,
          discoverEnabled: () => discoverOn,
          endpoint: moduo ? () => MoBgmEndpoint.moduo(apiBases: [Uri.parse('https://moduo.test')], image: Uri.parse('https://img.moduo.test')) : null,
          delay: (_) async {},
          clock: () => now,
        ),
        MoMemoryBangumiCache(),
        meta: meta,
        clock: () => now,
      );

  group('摩多服务', () {
    test('关联跟着条目来：番剧页取条目那一个请求以外，读关联不发请求；整条线、剧场版、其他都归好', () async {
      final r = repo(moduo: true);
      expect((await r.catalogSubject(2)).value!.nameCn, 'S2（中）');
      expect(paths, ['GET /v1/subjects/2']);
      final g = (await r.related(2))!;
      expect(paths, ['GET /v1/subjects/2'], reason: '读关联不多发请求');
      expect(_ids(g.prequels), [1]);
      expect(_ids(g.sequels), [4]);
      expect(_ids(g.movies), [3]);
      expect(_ids(g.others), [5]);
      expect(g.movies.single.imageUrl, 'https://img.moduo.test/p/3/0123456789ab/m.jpg');
      expect((g.sequels.single.displayName, g.sequels.single.platform, g.sequels.single.year, g.sequels.single.eps), ('S3（中）', 'TV', 2020, 12));
      // 识别读的条目照旧。
      expect((await r.subject(2))!.nameCn, 'S2（中）');
      expect(paths, hasLength(1));
    });

    test('新版服务端排好的分组照着摆、不再归类（药屋少女的呢喃：从 OVA 页进来先是正篇，记成续集的 OVA 在番外、带关系名）', () async {
      v1Body = _v1Layout();
      final r = repo(moduo: true);
      await r.catalogSubject(2);
      final g = (await r.related(2))!;
      expect(paths, ['GET /v1/subjects/2'], reason: '读关联不多发请求');
      expect([for (final i in g) (i.id, i.group)], [(1, 'main'), (4, 'main'), (7, 'extra'), (9, 'other')], reason: '成人向的关着不列');
      expect(g.extras.single.relation, '续集');
      expect(g.mains.last.relation, '', reason: '线上不是直接关联的没有关系名');
      expect(_ids((await r.related(2, includeNsfw: true))!.extras), [7, 6]);
    });

    test('成人向跟着设置：关着不列，开着列', () async {
      final r = repo(moduo: true);
      await r.catalogSubject(2);
      expect(_ids((await r.related(2))!.sequels), [4]);
      expect(_ids((await r.related(2, includeNsfw: true))!.sequels), [6, 4]);
    });

    test('旧版摩多服务（条目里没有 series）：不显示；本机还没有这部：不显示，也不发请求。有 series 没有 related 的：照旧的四组', () async {
      final r = repo(moduo: true);
      expect(await r.related(2), isNull);
      expect(paths, isEmpty);
      v1Body = _v1Subject(withSeries: false);
      await r.catalogSubject(2);
      expect(await r.related(2), isNull);
      expect(paths, ['GET /v1/subjects/2']);
    });

    test('跟着条目更新：条目重取以后关联也是新的', () async {
      final r = repo(moduo: true);
      await r.catalogSubject(2);
      expect((await r.related(2))!.sequels.single.name, 'S3');
      v1Body = _v1Subject(s3Name: 'S3 改');
      await r.catalogSubject(2, refresh: true);
      expect((await r.related(2))!.sequels.single.name, 'S3 改');
      final row = (await meta.subject(2))!;
      expect((row.json!['mo_related'] as Map).keys, containsAll(['relations', 'series']));
    });
  });

  group('官方来源', () {
    test('打开番剧页多一个请求；30 天内重开不再请求，过了重取；不是动画的不列', () async {
      final r = repo();
      await r.catalogSubject(2);
      expect(paths, ['GET /v0/subjects/2']);
      final g = (await r.related(2))!;
      expect(paths, ['GET /v0/subjects/2', 'GET /v0/subjects/2/subjects']);
      expect(_ids(g.prequels), [1]);
      // 本机没有 3、4 的资料：不知道 3 是剧场版，按关系名放进后续。
      expect(_ids(g.sequels), [3, 4, 6]);
      expect(g.movies, isEmpty);
      // 番外篇归「番外」。
      expect(_ids(g.extras), [5]);
      expect(g.prequels.single.imageUrl, 'https://lain.bgm.tv/c/1.jpg');
      now = now.add(const Duration(days: 29));
      await r.related(2);
      expect(paths, hasLength(2));
      now = now.add(const Duration(days: 2));
      await r.related(2);
      expect(paths, hasLength(3));
      expect(paths.last, 'GET /v0/subjects/2/subjects');
    });

    test('本机有资料的补上作品类型、日期、成人向：剧场版认得出，成人向按设置滤；补资料不发请求', () async {
      await meta.putSubject(3, _v0Subject(3, platform: '剧场版', date: '2018-08-01'), source: 'bangumi', at: now);
      await meta.putSubject(4, _v0Subject(4, date: '2020-10-01'), source: 'bangumi', at: now);
      await meta.putSubject(6, _v0Subject(6, platform: 'OVA', date: '2019-01-01', nsfw: true), source: 'bangumi', at: now);
      final r = repo();
      final g = (await r.related(2))!;
      expect(paths, ['GET /v0/subjects/2/subjects']);
      expect(_ids(g.movies), [3]);
      expect(_ids(g.sequels), [4]);
      expect(g.sequels.single.date, '2020-10-01');
      // 本机资料说 6 是 OVA：Bangumi 记的是「续集」，排进「番外」，关系名照旧。
      final adult = (await r.related(2, includeNsfw: true))!;
      expect(_ids(adult.extras), [6, 5], reason: '5 是番外篇（没有日期的排最后）');
      expect(adult.extras.first.relation, '续集');
      expect(_ids(adult.sequels), [4]);
    });

    test('从正篇页进来（官方来源）：本机知道类型的续集 OVA 排「番外」带关系名，类型不知道的前传、续集按关系名放', () async {
      v0Related = [
        {'id': 1, 'type': 2, 'name': 'S1', 'name_cn': '药屋少女的呢喃', 'relation': '前传'},
        {'id': 4, 'type': 2, 'name': 'S2', 'name_cn': '药屋少女的呢喃 第2期', 'relation': '续集'},
        {'id': 7, 'type': 2, 'name': 'OVA', 'name_cn': '药屋少女的呢喃 OVA', 'relation': '续集'},
      ];
      await meta.putSubject(7, _v0Subject(7, platform: 'OVA', date: '2025-07-01'), source: 'bangumi', at: now);
      final g = (await repo().related(2))!;
      expect(_ids(g.prequels), [1]);
      expect(_ids(g.sequels), [4]);
      expect(_ids(g.extras), [7]);
      expect(g.extras.single.relation, '续集');
      expect(g.prequels.single.platform, '', reason: '类型不知道就不写，不猜');
      expect(g.mains, isEmpty, reason: '官方来源只有相邻一步：当前这部没记「主线故事」「全集」时不出「正篇」');
    });

    test('联网开关：识别和找番都关着时不发、不显示；任一开着就能取（和番剧页的条目详情一样）', () async {
      matchOn = false;
      discoverOn = false;
      expect(await repo().related(2), isNull);
      expect(paths, isEmpty);
      discoverOn = true;
      expect(await repo().related(2), isNotNull);
      expect(paths, ['GET /v0/subjects/2/subjects']);
      matchOn = true;
      discoverOn = false;
      paths.clear();
      expect(await repo().related(2), isNotNull);
      expect(paths, ['GET /v0/subjects/2/subjects']);
    });

    test('识别沿续集找集数用的那个请求，开关规则不变：只看识别的开关', () async {
      matchOn = false;
      discoverOn = true;
      await expectLater(repo().relations(2), throwsA(isA<MoBangumiDisabled>()));
      expect(paths, isEmpty);
    });

    test('连不上：有过期的缓存用缓存，没有就不显示；条目不存在（404）时是空的', () async {
      final r = repo();
      await r.related(2);
      now = now.add(const Duration(days: 31));
      offline = true;
      expect(_ids((await r.related(2))!.prequels), [1]);
      expect(await repo().related(2), isNull);
      offline = false;
      now = now.add(const Duration(hours: 1));
      relatedStatus = 404;
      final empty = await repo().related(2);
      expect(empty!.isEmpty, isTrue);
    });
  });

  test('摩多服务和官方的请求种类没变多：摩多服务读关联 0 个请求，官方只多 /v0/subjects/{id}/subjects', () async {
    final m = repo(moduo: true);
    await m.catalogSubject(2);
    await m.related(2);
    expect(paths, ['GET /v1/subjects/2']);
    // 换成官方来源（本机库里已经有这部的条目，番剧页不用重取）：只多关联那一个。
    paths.clear();
    final o = repo();
    await o.catalogSubject(2);
    await o.related(2);
    await o.related(2);
    expect(paths, ['GET /v0/subjects/2/subjects']);
  });
}
