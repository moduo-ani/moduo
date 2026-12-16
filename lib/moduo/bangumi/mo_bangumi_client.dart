import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_moduo_shape.dart';

/// 联网识别没打开：一个请求都没发。
class MoBangumiDisabled implements Exception {
  const MoBangumiDisabled();
  @override
  String toString() => 'MoBangumiDisabled';
}

/// 暂时连不上（网络错误、超时、限流、服务器出错之后的冷却期里）。
class MoBangumiUnavailable implements Exception {
  const MoBangumiUnavailable(this.reason, {this.connectivity = false, this.moduo = false});
  final String reason;

  /// 来源是摩多服务，所有地址都试过了（界面上可以提示换来源）。
  final bool moduo;

  /// 是连不上（网络问题或者需要代理），而不是 Bangumi 回了 429、5xx 或在冷却。界面上前者带
  /// 去网络设置的入口。
  final bool connectivity;
  @override
  String toString() => 'MoBangumiUnavailable: $reason';
}

/// Bangumi 返回了别的错误（4xx，不冷却）。
class MoBangumiHttpError implements Exception {
  const MoBangumiHttpError(this.status);
  final int status;
  @override
  String toString() => 'MoBangumiHttpError: $status';
}

/// `Moduo/<版本> (desktop; open-source anime player)`，不带任何个人信息。
String moBangumiUserAgent(String version) =>
    'Moduo/${version.trim().isEmpty ? '0' : version.trim()} (desktop; open-source anime player)';

/// Bangumi 公开接口的客户端。纯 Dart。
///
/// - 只用不需要登录的接口，不带令牌；请求都经过 [MoBangumiEgress.build]；
/// - [enabled] 返回 false 时直接抛 [MoBangumiDisabled]，不发请求；
/// - 串行，两次请求之间至少隔 [minInterval]；每次请求 [timeout] 超时；
/// - 失败不自动重试。网络错误、超时、429、5xx 之后进入冷却期（30 秒起，每多失败
///   一次翻倍，最长 30 分钟；429 带 `Retry-After` 时照它），冷却期里的请求直接抛
///   [MoBangumiUnavailable]，所以不会形成重试风暴。成功一次就清零。
class MoBangumiClient {
  MoBangumiClient({
    required http.Client httpClient,
    required String version,
    required bool Function() enabled,
    bool Function()? discoverEnabled,
    MoBgmEndpoint Function()? endpoint,
    int Function()? settingsRevision,
    this.onModuoGood,
    this.onModuoAllFailed,
    this.onAdult,
    this.moduoMetaDue,
    this.onModuoMeta,
    this.minInterval = const Duration(milliseconds: 1100),
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
  })  : _http = httpClient,
        _enabled = enabled,
        _discoverEnabled = discoverEnabled,
        _endpoint = endpoint,
        _revision = settingsRevision,
        userAgent = moBangumiUserAgent(version),
        _clock = clock ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed;

  final http.Client _http;
  final bool Function() _enabled;

  /// 摩多服务：这个地址连上了（下次先用它）。
  final void Function(Uri base)? onModuoGood;

  /// 摩多服务：所有地址都试过了，都不行。
  final void Function()? onModuoAllFailed;

  /// 返回里带 `nsfw: true` 的条目 id（开关关着时不显示它们的海报）。
  final void Function(Set<int> ids)? onAdult;

  void _noteAdult(Object? j) {
    final f = onAdult;
    if (f == null) return;
    final ids = <int>{};
    void one(Object? o) {
      if (o is Map && o['nsfw'] == true && o['id'] is num) ids.add((o['id'] as num).toInt());
    }

    one(j);
    if (j is Map && j['data'] is List) (j['data'] as List).forEach(one);
    if (j is List) {
      for (final d in j) {
        if (d is Map && d['items'] is List) (d['items'] as List).forEach(one);
      }
    }
    if (ids.isNotEmpty) f(ids);
  }

  /// 摩多服务：该不该顺手取一次 `/v1/meta`（地址表一天取一次）。
  final bool Function()? moduoMetaDue;

  /// 摩多服务：`/v1/meta` 里的 `endpoints`（签名地址表）。
  final Future<void> Function(Object? endpoints)? onModuoMeta;
  bool _metaFetching = false;

  /// 找番的联网开关。找番的三种请求只看它；条目详情和海报两个开关任一开着就能发；
  /// 识别用的搜索只看 [_enabled]。
  final bool Function()? _discoverEnabled;

  bool _allowed(MoBgmCall call) {
    final discover = _discoverEnabled?.call() ?? false;
    return switch (call) {
      MoBgmCalendarCall() || MoBgmBrowseCall() || MoBgmFindCall() => discover,
      MoBgmSubjectCall() || MoBgmImageCall() || MoBgmMetaCall() || MoBgmChangesCall() => _enabled() || discover,
      // 从找番进的番剧页要列剧集：剧集和条目详情一样跟着找番走。
      MoBgmEpisodesCall() || MoBgmRelationsCall(page: true) => _enabled() || discover,
      // 番剧页的角色、导演和制作公司，人物页、角色页：和条目详情一样。常见制作公司是找番的。
      MoBgmCharactersCall() || MoBgmSubjectPersonsCall() || MoBgmPersonCall() || MoBgmCharacterCall() => _enabled() || discover,
      MoBgmStudiosCall() => discover,
      _ => _enabled(),
    };
  }

  /// 番剧资料来源（官方或自定义地址）；null 时用官方。
  final MoBgmEndpoint Function()? _endpoint;

  /// 联网设置（代理、番剧资料来源）的版本号：失败以后用户改过设置，就不等冷却，下一次直接试。
  final int Function()? _revision;
  int? _failRevision;
  final String userAgent;
  final Duration minInterval;
  final Duration timeout;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  static const Duration baseCooldown = Duration(seconds: 30);
  static const Duration maxCooldown = Duration(minutes: 30);

  Future<void> _queue = Future<void>.value();
  DateTime? _lastSent;
  int _failures = 0;
  DateTime? _coolingUntil;
  bool _lastFailConnectivity = false;

  /// 上一次失败是摩多服务的地址全部连不上（冷却里照这样说）。
  bool _lastFailModuo = false;
  int _sent = 0;

  /// 冷却到什么时候（null 表示可以发）。
  DateTime? get coolingUntil => _coolingUntil;
  int get consecutiveFailures => _failures;

  /// 一共真正发出去的请求数（测试和报告用）。
  int get requestsSent => _sent;

  bool get isEnabled => _enabled();

  /// 现在的番剧资料来源是摩多服务。
  bool get isModuo => _endpoint?.call().moduo ?? false;

  /// 存到本机的资料从哪来（`moduo_meta.db` 的 `source`）：`bangumi`（官方）、`custom`（自定义地址）、`moduo`。
  String get sourceName {
    final ep = _endpoint?.call();
    if (ep == null || ep.isOfficial) return 'bangumi';
    return ep.moduo ? 'moduo' : 'custom';
  }

  /// 摩多服务最近一次告诉我们的变更版本号（`/v1/changes`、`/v1/meta` 的 `change_version`）。
  int? get lastChangeVersion => _lastChangeVersion;
  int? _lastChangeVersion;
  DateTime? _changesUnsupportedUntil;

  /// 缓存的命名空间：摩多服务和 Bangumi 的缓存分开放，「显示成人向条目」开关前后也分开。
  String get cacheScope {
    final ep = _endpoint?.call();
    if (ep == null || !ep.moduo) return '';
    return ep.adult ? 'moduo+adult:' : 'moduo:';
  }

  Future<T> _run<T>(MoBgmCall call, T Function(http.Response r) parse) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await _send(call, parse));
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<T> _send<T>(MoBgmCall call, T Function(http.Response r) parse) async {
    if (!_allowed(call)) throw const MoBangumiDisabled();
    final cooling = _coolingUntil;
    if (cooling != null && _clock().isBefore(cooling) && (_revision == null || _revision() == _failRevision)) {
      // 冷却是上一次失败引起的：照上一次的分类说（连不上的仍然算连不上）。
      throw MoBangumiUnavailable('冷却中', connectivity: _lastFailConnectivity, moduo: _lastFailModuo);
    }
    final ep = _endpoint?.call();
    if (ep != null && ep.moduo) return _sendModuo(call, ep, parse);
    // 先拼请求：出口拒绝的连排队等待都不用。
    final request = MoBangumiEgress.build(call, userAgent: userAgent, endpoint: ep);
    final last = _lastSent;
    if (last != null) {
      final wait = minInterval - _clock().difference(last);
      if (wait > Duration.zero) await _delay(wait);
    }
    _lastSent = _clock();
    http.Response response;
    try {
      _sent++;
      // 只记方法、主机和路径（不记查询和请求体：搜索词在那里），排查和数请求用。
      debugPrint('[MoBangumi] ${request.method} ${request.url.host}${request.url.path}');
      response = await http.Response.fromStream(await _http.send(request)).timeout(timeout);
    } on TimeoutException {
      _fail();
      _lastFailConnectivity = true;
      throw const MoBangumiUnavailable('超时', connectivity: true);
    } catch (e) {
      if (e is MoBangumiEgressRejected) rethrow;
      _fail();
      _lastFailConnectivity = moIsConnectivityError(e);
      debugPrint('[MoBangumiClient] 网络错误 ${e.runtimeType}: $e');
      // 界面上只写「网络错误」（类名和原话只进日志，界面上写中文）
      throw MoBangumiUnavailable('网络错误', connectivity: _lastFailConnectivity);
    }
    final status = response.statusCode;
    if (status == 429 || status >= 500) {
      _fail(retryAfter: int.tryParse(response.headers['retry-after'] ?? ''));
      _lastFailConnectivity = false;
      throw MoBangumiUnavailable('HTTP $status');
    }
    if (status == 404) {
      _ok();
      throw const MoBangumiHttpError(404);
    }
    if (status < 200 || status >= 300) {
      _ok();
      throw MoBangumiHttpError(status);
    }
    _ok();
    return parse(response);
  }

  void _ok() {
    _failures = 0;
    _coolingUntil = null;
  }

  /// 摩多服务：按地址的先后试，连不上或 5xx 就换下一个；连上的记下来。全部不行才冷却。
  Future<T> _sendModuo<T>(MoBgmCall call, MoBgmEndpoint ep, T Function(http.Response r) parse) async {
    // 先拼一次：出口拒绝的一个地址都不试。
    MoBangumiEgress.build(call, userAgent: userAgent, endpoint: ep);
    final bases = ep.apiBases.isEmpty ? [ep.api] : ep.apiBases;
    var connectivity = false;
    int? retryAfter;
    String reason = '';
    for (final base in bases) {
      final target = ep.withApi(base);
      final request = MoBangumiEgress.build(call, userAgent: userAgent, endpoint: target);
      final last = _lastSent;
      if (last != null) {
        final wait = minInterval - _clock().difference(last);
        if (wait > Duration.zero) await _delay(wait);
      }
      _lastSent = _clock();
      http.Response response;
      try {
        _sent++;
        debugPrint('[MoBangumi] ${request.method} ${request.url.host}${request.url.path}');
        response = await http.Response.fromStream(await _http.send(request)).timeout(timeout);
      } on TimeoutException {
        connectivity = true;
        reason = '超时';
        continue;
      } catch (e) {
        if (e is MoBangumiEgressRejected) rethrow;
        connectivity = connectivity || moIsConnectivityError(e);
        debugPrint('[MoBangumiClient] 网络错误 ${e.runtimeType}: $e');
        reason = '网络错误';
        continue;
      }
      final status = response.statusCode;
      if (status == 429) {
        // 限流是这个服务整体的，不换地址。
        _fail(retryAfter: int.tryParse(response.headers['retry-after'] ?? ''));
        _lastFailConnectivity = false;
        _lastFailModuo = false;
        throw const MoBangumiUnavailable('HTTP 429');
      }
      if (status >= 500) {
        retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
        reason = 'HTTP $status';
        continue;
      }
      _ok();
      onModuoGood?.call(base);
      _maybeMeta(call);
      if (status == 404) throw const MoBangumiHttpError(404);
      if (status < 200 || status >= 300) throw MoBangumiHttpError(status);
      if (call is MoBgmImageCall) return parse(response);
      final shaped = moModuoToBangumi(call, jsonDecode(utf8.decode(response.bodyBytes)), ep.image);
      return parse(http.Response.bytes(utf8.encode(jsonEncode(shaped)), 200, headers: response.headers));
    }
    _fail(retryAfter: retryAfter);
    _lastFailConnectivity = connectivity;
    _lastFailModuo = true;
    onModuoAllFailed?.call();
    throw MoBangumiUnavailable(reason, connectivity: connectivity, moduo: true);
  }

  void _maybeMeta(MoBgmCall call) {
    if (call is MoBgmMetaCall || _metaFetching || onModuoMeta == null || !(moduoMetaDue?.call() ?? false)) return;
    _metaFetching = true;
    unawaited(meta().then((j) => onModuoMeta!(j is Map ? j['endpoints'] : null)).catchError((Object _) {}).whenComplete(() {
      _metaFetching = false;
    }));
  }

  /// 摩多服务的元信息（数据版本、署名、签名地址表）。
  Future<Object?> meta() => _run(const MoBgmMetaCall(), (r) {
        final j = _json(r);
        if (j is Map && j['change_version'] is int) _lastChangeVersion = j['change_version'] as int;
        return j;
      });

  /// 摩多服务认番（`/v1/match/batch`，服务端刮削）：[groups] 是 `MoMatchQuery.toJson`，最多 20 组。回认番规则的版本和
  /// 每组的结果（顺序对应）。服务端没有这个接口时抛 `MoBangumiHttpError(404)`，调用方退回本机认。和识别用的搜索一样只看
  /// 联网识别的开关。
  Future<({String version, List<Map<String, Object?>> results})> match(List<Map<String, Object?>> groups) =>
      _run(MoBgmMatchCall(groups), (r) {
        final j = _json(r);
        final results = j is Map ? j['results'] : null;
        if (j is! Map || results is! List || results.length != groups.length) throw const MoBangumiHttpError(0);
        return (
          version: '${j['matcher_version'] ?? ''}',
          results: [for (final x in results) (x as Map).cast<String, Object?>()],
        );
      });

  /// 摩多服务：[subjectIds] 里从 [since] 之后变了的（`changed` 为 null 表示「全部按变了处理」）。
  /// 来源不是摩多服务、服务不提供（404，一天内不再问）、连不上时返回 null，调用方按时间规则走。
  Future<({int version, Set<int>? changed})?> changes(List<int> subjectIds, {required int since}) async {
    if (!isModuo) return null;
    final until = _changesUnsupportedUntil;
    if (until != null && _clock().isBefore(until)) return null;
    try {
      return await _run(MoBgmChangesCall(subjectIds, since: since), (r) {
        final j = _json(r);
        if (j is! Map || j['version'] is! int) throw const MoBangumiHttpError(0);
        final version = j['version'] as int;
        _lastChangeVersion = version;
        final changed = j['changed'];
        return (
          version: version,
          changed: changed is List ? {for (final v in changed) if (v is num) v.toInt()} : null,
        );
      });
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) _changesUnsupportedUntil = _clock().add(const Duration(days: 1));
      return null;
    } on MoBangumiUnavailable {
      return null;
    } on MoBangumiDisabled {
      return null;
    } on MoBangumiEgressRejected {
      return null;
    }
  }

  void _fail({int? retryAfter}) {
    _failures++;
    _lastFailModuo = false;
    var wait = baseCooldown * math.pow(2, math.min(_failures - 1, 10)).toInt();
    if (wait > maxCooldown) wait = maxCooldown;
    if (retryAfter != null && retryAfter > 0) {
      final asked = Duration(seconds: retryAfter);
      wait = asked > maxCooldown ? maxCooldown : asked;
    }
    _coolingUntil = _clock().add(wait);
    _failRevision = _revision?.call();
  }

  Object? _json(http.Response r) {
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    _noteAdult(j);
    return j;
  }

  /// 搜番（动画）。
  Future<List<MoBgmSubject>> search(String keyword, {int limit = 10, int? yearFrom, int? yearTo}) =>
      _run(MoBgmSearchCall(keyword, limit: limit, yearFrom: yearFrom, yearTo: yearTo), (r) {
        final j = _json(r);
        final data = j is Map ? j['data'] : null;
        if (data is! List) return const <MoBgmSubject>[];
        return [
          for (final item in data)
            if (item is Map<String, Object?>) MoBgmSubject.fromJson(item),
        ];
      });

  /// 条目详情；不存在时返回 null。
  Future<MoBgmSubject?> subject(int id) async {
    try {
      return await _run(MoBgmSubjectCall(id),
          (r) => MoBgmSubject.fromJson((_json(r) as Map).cast<String, Object?>()));
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// 条目详情的原样 JSON（`/v0` 的形状，摩多服务的已经换过形状）；不存在时 null。识别和找番的番剧页
  /// 都从这一份读（`moduo_meta.db`），一部番只发一次请求。
  Future<Map<String, Object?>?> subjectRaw(int id) async {
    try {
      return await _run(MoBgmSubjectCall(id), (r) => (_json(r) as Map).cast<String, Object?>());
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// 条目的全部章节（分页取完，最多 1000 条）。
  Future<List<MoBgmEpisode>> episodes(int subjectId) async {
    final all = <MoBgmEpisode>[];
    for (var offset = 0; offset < 1000; offset += 200) {
      final page = await _run(MoBgmEpisodesCall(subjectId, offset: offset), (r) {
        final j = _json(r);
        final data = j is Map ? j['data'] : null;
        final total = j is Map ? (j['total'] as num?)?.toInt() ?? 0 : 0;
        return (
          items: data is List
              ? [
                  for (final item in data)
                    if (item is Map<String, Object?>) MoBgmEpisode.fromJson(item),
                ]
              : const <MoBgmEpisode>[],
          total: total,
        );
      });
      all.addAll(page.items);
      if (page.items.length < 200 || all.length >= page.total) break;
    }
    return all;
  }

  /// 关联条目。
  Future<List<MoBgmRelation>> relations(int subjectId) => _run(MoBgmRelationsCall(subjectId), (r) {
        final j = _json(r);
        if (j is! List) return const <MoBgmRelation>[];
        return [
          for (final item in j)
            if (item is Map<String, Object?>) MoBgmRelation.fromJson(item),
        ];
      });

  /// 番剧页「关联」（官方来源）：`/v0/subjects/{id}/subjects` 里的动画条目，原样的名字、关系和海报（没有作品类型
  /// 和日期）。来源是摩多服务时不用它：关联跟着条目一起来（`mo_related`）。条目不存在（404）时是空的。
  Future<List<MoRelatedItem>> related(int subjectId) async {
    try {
      return await _run(MoBgmRelationsCall(subjectId, page: true), (r) {
        final j = _json(r);
        if (j is! List) return const <MoRelatedItem>[];
        return [
          for (final item in j)
            if (item is Map && item['id'] is num && item['type'] == 2) MoRelatedItem.fromJson(item.cast<String, Object?>()),
        ];
      });
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) return const [];
      rethrow;
    }
  }

  /// 下载海报图片。
  Future<List<int>> image(Uri url) => _run(MoBgmImageCall(url), (r) => r.bodyBytes);

  /// 找番的番剧页：条目详情（含简介、标签、评分）；不存在时 null。和 [subject] 是同一个请求。
  Future<MoBgmCatalogItem?> catalogSubject(int id) async {
    try {
      return await _run(MoBgmSubjectCall(id),
          (r) => MoBgmCatalogItem.fromJson((_json(r) as Map).cast<String, Object?>()));
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// 找番：本周每日放送（按星期分好的条目，周一到周日）。
  Future<List<MoBgmCatalogItem>> calendar() => _run(const MoBgmCalendarCall(), (r) {
        final j = _json(r);
        final out = <MoBgmCatalogItem>[];
        if (j is! List) return out;
        for (final day in j) {
          if (day is! Map) continue;
          final weekday = day['weekday'];
          final id = weekday is Map ? weekday['id'] : null;
          final items = day['items'];
          if (items is! List) continue;
          for (final item in items) {
            if (item is! Map || item['id'] is! num) continue;
            final m = item.cast<String, Object?>();
            if (m['air_weekday'] == null && id is num) m['air_weekday'] = id;
            out.add(MoBgmCatalogItem.fromJson(m));
          }
        }
        return out;
      });

  /// 找番：按年月浏览动画。[season]、[studio]、[sourceType] 只有摩多服务认得。
  Future<MoBgmCatalogPage> browse(
          {int? year,
          int? month,
          int? cat,
          String sort = 'rank',
          int offset = 0,
          String? season,
          String? studio,
          String? sourceType,
          List<String> tags = const []}) =>
      _run(
          MoBgmBrowseCall(
              year: year,
              month: month,
              cat: cat,
              sort: sort,
              offset: offset,
              season: season,
              studio: studio,
              sourceType: sourceType,
              tags: tags),
          (r) => MoBgmCatalogPage.fromJson(_json(r)));

  /// 角色、人物、常见制作公司这几种的原样 JSON（摩多服务的已经换过形状）；不存在（404）时 null。
  Future<Object?> peopleRaw(MoBgmCall call) async {
    try {
      return await _run(call, _json);
    } on MoBangumiHttpError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// 找番：搜索。
  Future<MoBgmCatalogPage> find(String keyword,
          {String sort = 'match', int offset = 0, int limit = 20, List<String> tags = const [], List<String> metaTags = const [], String? airFrom, String? airBefore}) =>
      _run(
          MoBgmFindCall(keyword,
              sort: sort, offset: offset, limit: limit, tags: tags, metaTags: metaTags, airFrom: airFrom, airBefore: airBefore),
          (r) => MoBgmCatalogPage.fromJson(_json(r)));
}
