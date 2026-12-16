import 'dart:convert';

import 'package:moduo_match/matcher.dart' show MoMatchCatalog, MoMatchChain;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/people/mo_people_models.dart';

/// Bangumi 数据的本地缓存。键是（种类，键）：`search`/规范化的搜索词、
/// `subject`/id、`episodes`/id、`relations`/id。存的是 JSON 文本。纯 Dart。来源是摩多服务时种类前面
/// 加 `moduo:`（或 `moduo+adult:`），和 Bangumi 的缓存分开（`MoBangumiClient.cacheScope`）。
abstract class MoBangumiCache {
  Future<({String json, DateTime fetchedAt})?> read(String kind, String key);
  Future<void> write(String kind, String key, String json, DateTime fetchedAt);
}

/// 内存里的缓存（测试和离线脚本用）。
class MoMemoryBangumiCache implements MoBangumiCache {
  final Map<String, ({String json, DateTime fetchedAt})> entries = {};

  @override
  Future<({String json, DateTime fetchedAt})?> read(String kind, String key) async =>
      entries['$kind|$key'];

  @override
  Future<void> write(String kind, String key, String json, DateTime fetchedAt) async {
    entries['$kind|$key'] = (json: json, fetchedAt: fetchedAt);
  }
}

/// 带缓存的 Bangumi 数据。
///
/// - 先看缓存，没过期直接用，不发请求；
/// - 过期了才去请求；请求失败（离线、冷却、联网识别关着）时用过期的缓存；
///   连过期的也没有才把错误抛出去；
/// - 过期时间：搜索 7 天，条目和关联 30 天，章节在放送中的 1 天、其余 30 天。
///
/// 给了 [meta]（`moduo_meta.db`）时，条目和剧集存在那里、不按到期丢弃，规则见
/// [metaAiringTtl] 一节；搜索、关联和找番的列表照旧放在 [cache] 里按时间过期。
class MoBangumiRepository implements MoMatchCatalog {
  MoBangumiRepository(this.client, this.cache, {this.meta, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final MoBangumiClient client;
  final MoBangumiCache cache;

  /// 番剧资料存本机的库；null 时照旧用 [cache]（测试和离线脚本）。
  final MoMetaStore? meta;
  final DateTime Function() _clock;

  // ------------------------------------------------------------------ 存本机的条目和剧集（[meta]）
  //
  // 本机的一直保留；过了核对时间才去核对，核对不到照样用本机的：
  // - 直连 Bangumi 或自定义地址：在播的 1 天、完结的 90 天核对一次（重取）；
  // - 摩多服务：1 天问一次 `/v1/changes`，没变就只记一下核对时间，变了才重取；服务不提供时照上一条。

  /// 在播的多久核对一次。
  static const Duration metaAiringTtl = Duration(days: 1);

  /// 完结的多久核对一次。
  static const Duration metaFinishedTtl = Duration(days: 90);

  /// 摩多服务多久问一次变了没有。
  static const Duration metaModuoCheck = Duration(days: 1);

  /// 首播在最近这么久里的算在播（剧集还没取到时用）。
  static const Duration recentPremiere = Duration(days: 92);

  /// 这部番算不算在播：有剧集时看剧集（[isAiring]），没有时看首播日期。
  bool _airing(String? date, List<MoBgmEpisode>? episodes) {
    final now = _clock();
    if (episodes != null && episodes.isNotEmpty) return isAiring(episodes, now);
    final d = date == null ? null : DateTime.tryParse(date);
    if (d == null) return false;
    return d.isAfter(now.subtract(recentPremiere));
  }

  /// 本机这一份还用不用核对。摩多服务没变时顺手记下核对时间，算作新的。
  Future<bool> _metaFresh({
    required int id,
    required DateTime checkedAt,
    required int? changeVersion,
    required bool airing,
    required bool episodes,
  }) async {
    final m = meta!;
    final age = _clock().difference(checkedAt);
    if (client.isModuo) {
      if (age < metaModuoCheck) return true;
      if (changeVersion != null) {
        final r = await client.changes([id], since: changeVersion);
        if (r != null) {
          if (r.changed != null && !r.changed!.contains(id)) {
            final now = _clock();
            if (episodes) {
              await m.touchEpisodes(id, now, changeVersion: r.version);
            } else {
              await m.touchSubject(id, now, changeVersion: r.version);
            }
            return true;
          }
          return false;
        }
      }
    }
    return age < (airing ? metaAiringTtl : metaFinishedTtl);
  }

  /// 取一部番的完整条目并存进 [meta]（识别和番剧页共用这一次请求）。
  Future<Map<String, Object?>?> _fetchSubjectToMeta(int id) async {
    final raw = await client.subjectRaw(id);
    await meta!.putSubject(id, raw,
        source: client.sourceName, at: _clock(), changeVersion: client.isModuo ? client.lastChangeVersion : null);
    return raw;
  }

  Future<MoBgmSubject?> _metaSubject(int id) async {
    final m = meta!;
    final row = await m.subject(id);
    final usable = row != null && (row.basic || row.missing);
    if (usable) {
      final eps = await m.episodes(id);
      final fresh = await _metaFresh(
          id: id, checkedAt: row.checkedAt, changeVersion: row.changeVersion, airing: _airing(row.subject?.date, eps?.episodes), episodes: false);
      if (fresh) return row.missing ? null : row.subject;
    }
    try {
      final raw = await _fetchSubjectToMeta(id);
      return raw == null ? null : MoBgmSubject.fromJson({...raw, 'id': id});
    } on MoBangumiDisabled {
      if (usable) return row.missing ? null : row.subject;
      rethrow;
    } on MoBangumiUnavailable {
      if (usable) return row.missing ? null : row.subject;
      rethrow;
    }
  }

  Future<MoBgmCatalogResult<MoBgmCatalogItem?>> _metaCatalogSubject(int id, {required bool refresh}) async {
    final m = meta!;
    final row = await m.subject(id);
    final usable = row != null && (row.detail || row.missing);
    if (usable && !refresh) {
      final eps = await m.episodes(id);
      final fresh = await _metaFresh(
          id: id, checkedAt: row.checkedAt, changeVersion: row.changeVersion, airing: _airing(row.catalog?.date, eps?.episodes), episodes: false);
      // 旧版本存的条目缺番剧页资料（导演、制作公司、收藏人数）：重取一次，取不到照旧用它。
      final old = !row.missing && ((row.json?['mo_trim'] as num?) ?? 0) < moTrimVersion;
      if (fresh && !old) return MoBgmCatalogResult(row.missing ? null : row.catalog, fetchedAt: row.fetchedAt);
    }
    try {
      final raw = await _fetchSubjectToMeta(id);
      return MoBgmCatalogResult(raw == null ? null : MoBgmCatalogItem.fromJson({...raw, 'id': id}), fetchedAt: _clock());
    } on MoBangumiDisabled catch (e) {
      if (usable) return MoBgmCatalogResult(row.missing ? null : row.catalog, fetchedAt: row.fetchedAt, error: e);
      rethrow;
    } on MoBangumiUnavailable catch (e) {
      if (usable) return MoBgmCatalogResult(row.missing ? null : row.catalog, fetchedAt: row.fetchedAt, error: e);
      rethrow;
    }
  }

  Future<List<MoBgmEpisode>> _metaEpisodes(int subjectId) async {
    final m = meta!;
    final stored = await m.episodes(subjectId);
    if (stored != null) {
      final fresh = await _metaFresh(
          id: subjectId,
          checkedAt: stored.checkedAt,
          changeVersion: stored.changeVersion,
          airing: stored.episodes.isEmpty || _airing(null, stored.episodes),
          episodes: true);
      if (fresh) return stored.episodes;
    }
    try {
      final list = await client.episodes(subjectId);
      await m.putEpisodes(subjectId, list,
          source: client.sourceName, at: _clock(), changeVersion: client.isModuo ? client.lastChangeVersion : null);
      return list;
    } on MoBangumiDisabled {
      if (stored != null) return stored.episodes;
      rethrow;
    } on MoBangumiUnavailable {
      if (stored != null) return stored.episodes;
      rethrow;
    }
  }

  /// 一批番里该重取的（以后媒体库一次核对一批用）：摩多服务时一次问 `/v1/changes`，没变的记下核对
  /// 时间；别的来源按时间规则挑出过了核对时间的。本机没有的都算该取。只挑，不重取。
  Future<Set<int>> staleSubjects(Iterable<int> ids) async {
    final m = meta;
    final list = ids.toSet().toList();
    if (m == null || list.isEmpty) return list.toSet();
    final rows = await m.subjects(list);
    final out = <int>{
      for (final id in list)
        if (rows[id] == null || !(rows[id]!.basic || rows[id]!.missing)) id,
    };
    final now = _clock();
    final known = [for (final id in list) if (!out.contains(id)) rows[id]!];
    if (client.isModuo) {
      final due = [for (final r in known) if (now.difference(r.checkedAt) >= metaModuoCheck) r];
      final bySince = <int?, List<MoMetaSubject>>{};
      for (final r in due) {
        (bySince[r.changeVersion] ??= []).add(r);
      }
      for (final e in bySince.entries) {
        final since = e.key;
        if (since == null) {
          out.addAll(e.value.map((r) => r.id));
          continue;
        }
        for (var i = 0; i < e.value.length; i += 500) {
          final chunk = e.value.sublist(i, i + 500 > e.value.length ? e.value.length : i + 500);
          final r = await client.changes([for (final s in chunk) s.id], since: since);
          if (r == null) {
            // 问不到：退回时间规则。
            for (final s in chunk) {
              if (now.difference(s.checkedAt) >= (_airing(s.subject?.date, null) ? metaAiringTtl : metaFinishedTtl)) out.add(s.id);
            }
            continue;
          }
          for (final s in chunk) {
            if (r.changed == null || r.changed!.contains(s.id)) {
              out.add(s.id);
            } else {
              await m.touchSubject(s.id, now, changeVersion: r.version);
              await m.touchEpisodes(s.id, now, changeVersion: r.version);
            }
          }
        }
      }
      return out;
    }
    for (final r in known) {
      final eps = await m.episodes(r.id);
      if (now.difference(r.checkedAt) >= (_airing(r.subject?.date, eps?.episodes) ? metaAiringTtl : metaFinishedTtl)) out.add(r.id);
    }
    return out;
  }

  static const Duration searchTtl = Duration(days: 7);
  static const Duration subjectTtl = Duration(days: 30);
  static const Duration airingEpisodesTtl = Duration(days: 1);
  static const Duration finishedEpisodesTtl = Duration(days: 30);

  static String normalizeKeyword(String keyword) =>
      keyword.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  /// 同一个请求正在路上时，后来的直接等它（首页和媒体库同时要每日放送时只发一次）。
  final Map<String, Future<Object?>> _inflight = {};

  Future<T> _once<T>(String id, Future<T> Function() run) {
    final going = _inflight[id];
    if (going != null) return going.then((v) => v as T);
    final f = run();
    _inflight[id] = f;
    // 回调里不能把删掉的那个 Future 返回出去（whenComplete 会等它，失败时变成没人接的错误）。
    f.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      _inflight.remove(id);
    });
    return f;
  }

  Future<T> _cached<T>({
    required String kind,
    required String key,
    required Duration Function(T value) ttl,
    required T Function(Object? json) decode,
    required Object? Function(T value) encode,
    required Future<T> Function() fetch,
  }) async {
    final hit = await cache.read(client.cacheScope + kind, key);
    T? stale;
    if (hit != null) {
      try {
        final value = decode(jsonDecode(hit.json));
        if (_clock().difference(hit.fetchedAt) < ttl(value)) return value;
        stale = value;
      } catch (_) {
        stale = null;
      }
    }
    try {
      final value = await _once('cached|$kind|$key', fetch);
      await cache.write(client.cacheScope + kind, key, jsonEncode(encode(value)), _clock());
      return value;
    } on MoBangumiDisabled {
      if (stale != null) return stale;
      rethrow;
    } on MoBangumiUnavailable {
      if (stale != null) return stale;
      rethrow;
    }
  }

  /// 搜番。[yearFrom]、[yearTo] 给了时只搜这几年开播的（分类文件夹给出了年份时）。
  @override
  Future<List<MoBgmSubject>> search(String keyword, {int? yearFrom, int? yearTo}) =>
      _cached<List<MoBgmSubject>>(
        kind: 'search',
        key: yearFrom == null && yearTo == null
            ? normalizeKeyword(keyword)
            : '${normalizeKeyword(keyword)}|${yearFrom ?? ''}-${yearTo ?? ''}',
        ttl: (_) => searchTtl,
        decode: (j) => [
          for (final item in (j as List)) MoBgmSubject.fromJson((item as Map).cast<String, Object?>()),
        ],
        encode: (v) => [for (final s in v) s.toJson()],
        fetch: () => client.search(keyword, yearFrom: yearFrom, yearTo: yearTo),
      );

  @override
  Future<MoBgmSubject?> subject(int id) => meta != null ? _metaSubject(id) : _cached<MoBgmSubject?>(
        kind: 'subject',
        key: '$id',
        ttl: (_) => subjectTtl,
        decode: (j) => j == null ? null : MoBgmSubject.fromJson((j as Map).cast<String, Object?>()),
        encode: (v) => v?.toJson(),
        fetch: () => client.subject(id),
      );

  @override
  Future<List<MoBgmEpisode>> episodes(int subjectId) => meta != null ? _metaEpisodes(subjectId) : _cached<List<MoBgmEpisode>>(
        kind: 'episodes',
        key: '$subjectId',
        ttl: (v) => isAiring(v, _clock()) ? airingEpisodesTtl : finishedEpisodesTtl,
        decode: (j) => [
          for (final item in (j as List)) MoBgmEpisode.fromJson((item as Map).cast<String, Object?>()),
        ],
        encode: (v) => [for (final e in v) e.toJson()],
        fetch: () => client.episodes(subjectId),
      );

  /// 只读本机存着的条目（`moduo_meta.db`，没有时读缓存），不管新不新鲜，一个请求都不发；本机没有时
  /// null。启动时补集号这类不能等网络的地方用。
  Future<MoBgmSubject?> localSubject(int id) async {
    final m = meta;
    if (m != null) {
      final row = await m.subject(id);
      return row == null || row.missing ? null : row.subject;
    }
    final hit = await cache.read('${client.cacheScope}subject', '$id');
    if (hit == null) return null;
    try {
      final j = jsonDecode(hit.json);
      return j == null ? null : MoBgmSubject.fromJson((j as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  /// 只读本机存着的剧集，规矩同 [localSubject]；本机没有时 null。
  Future<List<MoBgmEpisode>?> localEpisodes(int subjectId) async {
    final m = meta;
    if (m != null) return (await m.episodes(subjectId))?.episodes;
    final hit = await cache.read('${client.cacheScope}episodes', '$subjectId');
    if (hit == null) return null;
    try {
      return [for (final item in (jsonDecode(hit.json) as List)) MoBgmEpisode.fromJson((item as Map).cast<String, Object?>())];
    } catch (_) {
      return null;
    }
  }

  /// 摩多服务认番时回来的续集链（条目、章节、关联）存一份到本机，只补本机还没有的（以后多一集时在
  /// 本机对集用）。有番剧资料库时条目不写（残缺的条目不盖进去；认出来以后取海报那一步会取完整条目）。不发请求。
  Future<void> rememberChain(MoMatchChain chain) async {
    final now = _clock();
    final m = meta;
    if (m == null) {
      for (final s in chain.subjects.values) {
        if (await localSubject(s.id) != null) continue;
        await cache.write('${client.cacheScope}subject', '${s.id}', jsonEncode(s.toJson()), now);
      }
    }
    for (final e in chain.episodes.entries) {
      if (await localEpisodes(e.key) != null) continue;
      if (m != null) {
        await m.putEpisodes(e.key, e.value, source: client.sourceName, at: now);
      } else {
        await cache.write('${client.cacheScope}episodes', '${e.key}', jsonEncode([for (final x in e.value) x.toJson()]), now);
      }
    }
    for (final e in chain.relations.entries) {
      if (await localRelations(e.key) != null) continue;
      await cache.write('${client.cacheScope}relations', '${e.key}', jsonEncode([for (final x in e.value) x.toJson()]), now);
    }
  }

  /// 只读本机存着的关联（续集），规矩同 [localSubject]；本机没有时 null（多一集时在本机对集）。
  Future<List<MoBgmRelation>?> localRelations(int subjectId) async {
    final hit = await cache.read('${client.cacheScope}relations', '$subjectId');
    if (hit == null) return null;
    try {
      return [for (final item in (jsonDecode(hit.json) as List)) MoBgmRelation.fromJson((item as Map).cast<String, Object?>())];
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MoBgmRelation>> relations(int subjectId) => _cached<List<MoBgmRelation>>(
        kind: 'relations',
        key: '$subjectId',
        ttl: (_) => subjectTtl,
        decode: (j) => [
          for (final item in (j as List)) MoBgmRelation.fromJson((item as Map).cast<String, Object?>()),
        ],
        encode: (v) => [for (final r in v) r.toJson()],
        fetch: () => client.relations(subjectId),
      );

  // ------------------------------------------------------------------ 番剧页「关联」

  /// 官方来源的关联多久重取一次。
  static const Duration relatedTtl = Duration(days: 30);

  /// 番剧页「关联」：排好的一串，每项带显示分组（[MoRelatedItem.group]：正篇、前传、后续、剧场版、番外、其他，先后照
  /// [moRelatedGroupOrder]）；关系名照 Bangumi 原样。null 表示这个来源现在给不了，界面不出这张卡片；空的也不出。
  /// [includeNsfw] 跟着「显示成人向条目」设置。番剧页取完条目（[catalogSubject]）以后再调。
  ///
  /// - 摩多服务：关联跟着条目存在 `moduo_meta.db` 里（`mo_related`），一个请求都不发。服务端排好的 `layout`（每项带
  ///   分组）照着用，不再归类。没有 `layout` 的旧版服务端退回旧的四组归法（前传、后续、
  ///   剧场版、其他），没有 `series` 的更旧版本、本机还没有这部的完整资料时 null。
  /// - 官方或自定义地址：`/v0/subjects/{id}/subjects`，30 天缓存（`related`）；只有相邻的一步，没有整条线和分组，用共用包的
  ///   [moRelatedLayoutFromRelations] 在本机归组。作品类型、日期、集数、成人向用本机已有的资料补，本机没有的不另外请求
  ///   （这时按关系名放）。取不到又没有缓存时 null。
  Future<List<MoRelatedItem>?> related(int subjectId, {bool includeNsfw = false}) async {
    if (client.isModuo) {
      final m = meta;
      if (m == null) return null;
      final row = await m.subject(subjectId);
      final j = row?.json?['mo_related'];
      if (row == null || row.missing || j is! Map || j['series'] is! List) return null;
      List<MoRelatedItem> items(Object? list) => [
            for (final i in (list as List? ?? const []))
              if (i is Map && i['id'] is num) MoRelatedItem.fromJson(i.cast<String, Object?>()),
          ];
      final layout = j['layout'];
      if (layout is List) {
        return [
          for (final i in items(layout))
            if (i.id != subjectId && i.group.isNotEmpty && (includeNsfw || !i.nsfw)) i,
        ];
      }
      return moRelatedFromGroups(
          moRelatedGroups(subjectId: subjectId, relations: items(j['relations']), series: items(j['series']), includeNsfw: includeNsfw));
    }
    final List<MoRelatedItem> raw;
    try {
      raw = await _cached<List<MoRelatedItem>>(
        kind: 'related',
        key: '$subjectId',
        ttl: (_) => relatedTtl,
        decode: (j) => [for (final i in (j as List)) MoRelatedItem.fromJson((i as Map).cast<String, Object?>())],
        encode: (v) => [for (final i in v) i.toJson()],
        fetch: () => client.related(subjectId),
      );
    } on MoBangumiDisabled {
      return null;
    } on MoBangumiUnavailable {
      return null;
    } on MoBangumiHttpError {
      return null;
    }
    final local = <int, MoBgmSubject>{};
    final m = meta;
    if (m != null) {
      for (final e in (await m.subjects(raw.map((r) => r.id))).entries) {
        final s = e.value.missing ? null : e.value.subject;
        if (s != null) local[e.key] = s;
      }
    } else {
      for (final r in raw) {
        final s = await localSubject(r.id);
        if (s != null) local[r.id] = s;
      }
    }
    final items = [
      for (final r in raw)
        if (local[r.id] case final s?) r.withLocal(platform: s.platform, date: s.date, eps: s.eps, nsfw: s.nsfw) else r,
    ];
    // 对方作品类型不知道时，前传、续集按关系名进「前传」「后续」，这条规则在共用包里（服务端 5f562f9）。
    return moRelatedLayoutFromRelations(subjectId: subjectId, relations: items, includeNsfw: includeNsfw);
  }

  /// 旧的四组（没有 `layout` 的旧版服务端）换成同样的显示形状：前传、后续、剧场版、其他。
  static List<MoRelatedItem> moRelatedFromGroups(MoRelatedGroups g) => [
        for (final i in g.prequels) i.withGroup(moGroupPrequel),
        for (final i in g.sequels) i.withGroup(moGroupSequel),
        for (final i in g.movies) i.withGroup(moGroupMovie),
        for (final i in g.others) i.withGroup(moGroupOther),
      ];

  // ------------------------------------------------------------------ 角色、人物

  /// 角色、人物、导演和制作公司多久重取一次。
  static const Duration peopleTtl = Duration(days: 30);

  /// 番剧页「角色」页签：主角、配角、其他（同组照接口的先后）。30 天缓存，连不上时用旧的。取不到又没有缓存时 null（不出这个
  /// 页签）；条目没有角色时是空的。
  Future<List<MoCharacterEntry>?> characters(int subjectId) => _people<List<MoCharacterEntry>>(
        kind: 'characters',
        key: '$subjectId',
        decode: MoCharacterEntry.listFromJson,
        encode: (v) => [for (final c in v) c.toJson()],
        fetch: () async => MoCharacterEntry.listFromJson(await client.peopleRaw(MoBgmCharactersCall(subjectId))),
      );

  /// 官方来源番剧页的导演、制作公司（带人物 id，`/v0/subjects/{id}/persons`）；摩多服务不用（null）。
  Future<List<({int id, String name, int? type, String relation})>?> subjectPersons(int subjectId) async {
    if (client.isModuo) return null;
    return _people<List<({int id, String name, int? type, String relation})>>(
      kind: 'subject_persons',
      key: '$subjectId',
      decode: (j) => [for (final p in (j is List ? j : const [])) if (moSubjectPersonOf(p) case final p?) p],
      encode: (v) => [for (final p in v) {'id': p.id, 'name': p.name, 'type': p.type, 'relation': p.relation}],
      fetch: () async {
        final raw = await client.peopleRaw(MoBgmSubjectPersonsCall(subjectId));
        return [for (final p in (raw is List ? raw : const [])) if (moSubjectPersonOf(p) case final p?) p];
      },
    );
  }

  /// 人物页。摩多服务一个请求；官方三个（资料、参与的条目、配音的角色），参与的番缺的作品类型、日期、话数用本机的资料补。
  /// 没有这个人或取不到时 null。
  Future<MoPersonDetail?> person(int id) async {
    final raw = await _people<Map<String, Object?>?>(
      kind: 'person',
      key: '$id',
      decode: (j) => j is Map ? j.cast<String, Object?>() : null,
      encode: (v) => v,
      fetch: () async {
        if (client.isModuo) {
          final j = await client.peopleRaw(MoBgmPersonCall(id));
          return j is Map ? {'moduo': j} : null;
        }
        final detail = await client.peopleRaw(MoBgmPersonCall(id));
        if (detail is! Map) return null;
        return {
          'detail': detail,
          'subjects': await client.peopleRaw(MoBgmPersonCall(id, part: MoBgmPeoplePart.subjects)),
          'characters': await client.peopleRaw(MoBgmPersonCall(id, part: MoBgmPeoplePart.characters)),
        };
      },
    );
    final p = raw == null ? null : _personOf(raw);
    if (p == null || raw!['moduo'] != null) return p;
    final local = await _localRefs([for (final w in p.works) w.subject.id]);
    return MoPersonDetail(
      id: p.id,
      name: p.name,
      nameCn: p.nameCn,
      type: p.type,
      careerNames: p.careerNames,
      gender: p.gender,
      birthday: p.birthday,
      bloodType: p.bloodType,
      height: p.height,
      summary: p.summary,
      works: [for (final w in p.works) MoPersonWork(subject: _fill(w.subject, local), positions: w.positions)],
      worksTotal: p.worksTotal,
      roles: p.roles,
      rolesTotal: p.rolesTotal,
      seiyu: p.seiyu,
    );
  }

  static MoPersonDetail? _personOf(Map<String, Object?> raw) {
    final m = raw['moduo'];
    if (m is Map) return MoPersonDetail.fromModuo(m.cast<String, Object?>());
    final d = raw['detail'];
    if (d is Map) return MoPersonDetail.fromOfficial(d.cast<String, Object?>(), raw['subjects'], raw['characters']);
    return null;
  }

  static MoCharacterDetail? _characterOf(Map<String, Object?> raw) {
    final m = raw['moduo'];
    if (m is Map) return MoCharacterDetail.fromModuo(m.cast<String, Object?>());
    final d = raw['detail'];
    if (d is Map) return MoCharacterDetail.fromOfficial(d.cast<String, Object?>(), raw['subjects'], raw['persons']);
    return null;
  }

  /// 角色页。摩多服务一个请求；官方三个（资料、出场的条目、各条目的声优）。
  Future<MoCharacterDetail?> character(int id) async {
    final raw = await _people<Map<String, Object?>?>(
      kind: 'character',
      key: '$id',
      decode: (j) => j is Map ? j.cast<String, Object?>() : null,
      encode: (v) => v,
      fetch: () async {
        if (client.isModuo) {
          final j = await client.peopleRaw(MoBgmCharacterCall(id));
          return j is Map ? {'moduo': j} : null;
        }
        final detail = await client.peopleRaw(MoBgmCharacterCall(id));
        if (detail is! Map) return null;
        return {
          'detail': detail,
          'subjects': await client.peopleRaw(MoBgmCharacterCall(id, part: MoBgmPeoplePart.subjects)),
          'persons': await client.peopleRaw(MoBgmCharacterCall(id, part: MoBgmPeoplePart.persons)),
        };
      },
    );
    final c = raw == null ? null : _characterOf(raw);
    if (c == null || raw!['moduo'] != null) return c;
    final local = await _localRefs([for (final s in c.subjects) s.subject.id]);
    return MoCharacterDetail(
      id: c.id,
      name: c.name,
      nameCn: c.nameCn,
      role: c.role,
      gender: c.gender,
      birthday: c.birthday,
      bloodType: c.bloodType,
      height: c.height,
      weight: c.weight,
      summary: c.summary,
      subjects: [for (final s in c.subjects) MoCharacterAppearance(subject: _fill(s.subject, local), relationType: s.relationType, actors: s.actors)],
      subjectsTotal: c.subjectsTotal,
    );
  }

  /// 分类浏览的常见制作公司（摩多服务 `/v1/studios`）；来源不是摩多服务时 null。1 天缓存，连不上用旧的。
  Future<List<MoCredit>?> studios() async {
    if (!client.isModuo) return null;
    return _people<List<MoCredit>>(
      kind: 'studios',
      key: 'common',
      ttl: const Duration(days: 1),
      decode: (j) => [for (final s in ((j is Map ? j['items'] : j) as List? ?? const [])) if (MoCredit.fromJson(s) case final c?) c],
      encode: (v) => [for (final c in v) c.toJson()],
      fetch: () async {
        final j = await client.peopleRaw(const MoBgmStudiosCall());
        return [for (final s in ((j is Map ? j['items'] : null) as List? ?? const [])) if (MoCredit.fromJson(s) case final c?) c];
      },
    );
  }

  /// [_cached] 加上：开关关着、连不上、服务端没有这个接口（很旧的版本回 404）时 null，不把错误抛给界面。
  Future<T?> _people<T>({
    required String kind,
    required String key,
    required T Function(Object? json) decode,
    required Object? Function(T value) encode,
    required Future<T> Function() fetch,
    Duration ttl = peopleTtl,
  }) async {
    try {
      return await _cached<T>(kind: kind, key: key, ttl: (_) => ttl, decode: decode, encode: encode, fetch: fetch);
    } on MoBangumiDisabled {
      return null;
    } on MoBangumiUnavailable {
      return null;
    } on MoBangumiHttpError {
      return null;
    } on MoBangumiEgressRejected {
      return null;
    }
  }

  Future<Map<int, MoBgmSubject>> _localRefs(List<int> ids) async {
    final out = <int, MoBgmSubject>{};
    final m = meta;
    if (m == null || ids.isEmpty) return out;
    try {
      for (final e in (await m.subjects(ids)).entries) {
        final s = e.value.missing ? null : e.value.subject;
        if (s != null) out[e.key] = s;
      }
    } catch (_) {}
    return out;
  }

  static MoSubjectRef _fill(MoSubjectRef r, Map<int, MoBgmSubject> local) {
    final s = local[r.id];
    return s == null ? r : r.withLocal(platform: s.platform, date: s.date, eps: s.eps, nsfw: s.nsfw);
  }

  // ------------------------------------------------------------------ 找番

  static const Duration calendarTtl = Duration(hours: 6);
  static const Duration recentBrowseTtl = Duration(days: 1);
  static const Duration oldBrowseTtl = Duration(days: 30);
  static const Duration findTtl = Duration(days: 7);

  /// 和 [_cached] 一样先看缓存，但把「这次拿的是过期缓存、为什么」告诉界面（连不上时照常显示
  /// 缓存，上面出横幅）。[refresh] 为 true 时不管过没过期都先去请求（「刷新」）。
  Future<MoBgmCatalogResult<T>> _catalog<T>({
    required String kind,
    required String key,
    required Duration ttl,
    required T Function(Object? json) decode,
    required Object? Function(T value) encode,
    required Future<T> Function() fetch,
    bool refresh = false,
    Iterable<MoBgmCatalogItem> Function(T value)? items,
  }) async {
    final hit = await cache.read(client.cacheScope + kind, key);
    ({T value, DateTime at})? stale;
    if (hit != null) {
      try {
        final value = decode(jsonDecode(hit.json));
        if (!refresh && _clock().difference(hit.fetchedAt) < ttl) {
          return MoBgmCatalogResult(value, fetchedAt: hit.fetchedAt);
        }
        stale = (value: value, at: hit.fetchedAt);
      } catch (_) {
        stale = null;
      }
    }
    try {
      final value = await _once('catalog|$kind|$key', fetch);
      final now = _clock();
      await cache.write(client.cacheScope + kind, key, jsonEncode(encode(value)), now);
      // 列表里带的条目（残缺的）也存一份：本机还没有这部时，以后至少有名字和海报地址。
      final m = meta;
      if (m != null && items != null) {
        try {
          await m.putPartial(items(value), source: client.sourceName, at: now);
        } catch (_) {}
      }
      return MoBgmCatalogResult(value, fetchedAt: now);
    } on MoBangumiDisabled catch (e) {
      if (stale != null) return MoBgmCatalogResult(stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    } on MoBangumiUnavailable catch (e) {
      if (stale != null) return MoBgmCatalogResult(stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    }
  }

  /// 本周每日放送。6 小时内用缓存。
  Future<MoBgmCatalogResult<List<MoBgmCatalogItem>>> calendar({bool refresh = false}) => _catalog(
        kind: 'calendar',
        key: 'week',
        ttl: calendarTtl,
        refresh: refresh,
        decode: (j) => [for (final item in (j as List)) MoBgmCatalogItem.fromJson((item as Map).cast<String, Object?>())],
        encode: (v) => [for (final i in v) i.toJson()],
        fetch: client.calendar,
        items: (v) => v,
      );

  /// 按年月浏览。最近四个月的 1 天内用缓存，更早的 30 天。
  Future<MoBgmCatalogResult<MoBgmCatalogPage>> browse({
    int? year,
    int? month,
    int? cat,
    String sort = 'rank',
    int offset = 0,
    bool refresh = false,
    String? season,
    String? studio,
    String? sourceType,
    List<String> tags = const [],
  }) {
    final now = _clock();
    final sy = season == null ? null : int.tryParse(season.substring(0, 4));
    final sm = season == null ? null : int.tryParse(season.substring(5)) ?? 1;
    final ageMonths = (year ?? sy) == null ? 0 : (now.year - (year ?? sy)!) * 12 + (now.month - (month ?? (sm == null ? 12 : sm + 2)));
    final extra = season == null && studio == null && sourceType == null && tags.isEmpty
        ? ''
        : '|${season ?? ''}|${studio ?? ''}|${sourceType ?? ''}|${tags.join(',')}';
    return _catalog(
      kind: 'browse',
      key: '${year ?? ''}-${month ?? ''}|${cat ?? ''}|$sort|$offset$extra',
      ttl: ageMonths <= 3 ? recentBrowseTtl : oldBrowseTtl,
      refresh: refresh,
      decode: MoBgmCatalogPage.fromJson,
      encode: (v) => v.toJson(),
      fetch: () => client.browse(
          year: year, month: month, cat: cat, sort: sort, offset: offset, season: season, studio: studio, sourceType: sourceType, tags: tags),
      items: (v) => v.items,
    );
  }

  /// 番剧页的资料。7 天内用缓存（和识别用的 `subject` 缓存分开存，字段更全）。
  Future<MoBgmCatalogResult<MoBgmCatalogItem?>> catalogSubject(int id, {bool refresh = false}) => meta != null
      ? _metaCatalogSubject(id, refresh: refresh)
      : _catalog(
        kind: 'subject_full',
        key: '$id',
        ttl: findTtl,
        refresh: refresh,
        decode: (j) => j == null ? null : MoBgmCatalogItem.fromJson((j as Map).cast<String, Object?>()),
        encode: (v) => v?.toJson(),
        fetch: () => client.catalogSubject(id),
      );

  /// 找番里的搜索。7 天内用缓存。
  Future<MoBgmCatalogResult<MoBgmCatalogPage>> find(String keyword,
          {String sort = 'match',
          int offset = 0,
          int limit = 20,
          List<String> tags = const [],
          List<String> metaTags = const [],
          String? airFrom,
          String? airBefore,
          bool refresh = false}) =>
      _catalog(
        kind: 'find',
        key: [normalizeKeyword(keyword), sort, offset, limit, tags.join(','), metaTags.join(','), airFrom ?? '', airBefore ?? ''].join('|'),
        ttl: findTtl,
        refresh: refresh,
        decode: MoBgmCatalogPage.fromJson,
        encode: (v) => v.toJson(),
        fetch: () => client.find(keyword,
            sort: sort, offset: offset, limit: limit, tags: tags, metaTags: metaTags, airFrom: airFrom, airBefore: airBefore),
        items: (v) => v.items,
      );

  /// 还在放送：有本篇的播出日期是空的、在将来，或者在最近 30 天里。
  static bool isAiring(List<MoBgmEpisode> episodes, DateTime now) {
    for (final e in episodes) {
      if (!e.isMain) continue;
      if (e.airdate.isEmpty) return true;
      final d = DateTime.tryParse(e.airdate);
      if (d == null) return true;
      if (d.isAfter(now.subtract(const Duration(days: 30)))) return true;
    }
    return false;
  }
}

/// 找番目录的一次结果。[error] 不为 null 时这是过期的缓存（这次没拿到新的，原因在 [error]）。
class MoBgmCatalogResult<T> {
  const MoBgmCatalogResult(this.value, {required this.fetchedAt, this.error});
  final T value;
  final DateTime fetchedAt;
  final Object? error;
  bool get stale => error != null;
}
