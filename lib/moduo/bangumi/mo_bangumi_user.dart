import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';

/// 带用户令牌的 Bangumi 请求。
///
/// - **只发 Bangumi 官方**：主机只能是 [moBangumiTokenHosts] 里的；不管番剧资料来源设成什么（镜像、
///   自定义地址、摩多服务），这里都不看，令牌不会发到别处；
/// - 路径只有 [MoBgmUserCall] 这几种，别的拼不出来；
/// - 测试配置（`MODUO_PROFILE` 非空）下才可以用环境变量 `MODUO_BGM_USER_API` 把主机换成本机上的假
///   Bangumi，正式配置里这个变量不起作用；
/// - 日志只写方法、路径模板、状态码，不写请求头、请求体、用户名和返回内容；
/// - 不跟随跳转（3xx 算失败，令牌不会跟着跳到别的主机）；证书一律严格校验，不管「允许自签名证书」
///   怎么设（[MoNet.client] 的 `strictTls`）。
const Set<String> moBangumiTokenHosts = {'api.bgm.tv', 'bgm.tv'};

final Uri _api = Uri.parse('https://api.bgm.tv');
final Uri _web = Uri.parse('https://bgm.tv');

/// 一种带令牌的请求。
sealed class MoBgmUserCall {
  const MoBgmUserCall();

  /// 日志里写的路径（不带用户名、条目 id）。
  String get template;
}

/// 连上的是谁：`GET /v0/me`。
class MoBgmMeCall extends MoBgmUserCall {
  const MoBgmMeCall();
  @override
  String get template => 'GET /v0/me';
}

/// 令牌状态（到期时间）：`POST https://bgm.tv/oauth/token_status`，参数 `access_token` 放在请求体里。
class MoBgmTokenStatusCall extends MoBgmUserCall {
  const MoBgmTokenStatusCall();
  @override
  String get template => 'POST /oauth/token_status';
}

/// 动画收藏的一页：`GET /v0/users/{username}/collections?subject_type=2`。
class MoBgmCollectionsCall extends MoBgmUserCall {
  const MoBgmCollectionsCall(this.username, {this.offset = 0, this.limit = 50});
  final String username;
  final int offset;
  final int limit;
  @override
  String get template => 'GET /v0/users/:username/collections';
}

/// 一部番现在的收藏：`GET /v0/users/{username}/collections/{id}`（推之前核对 Bangumi 上改没改过）。
class MoBgmCollectionCall extends MoBgmUserCall {
  const MoBgmCollectionCall(this.username, this.subjectId);
  final String username;
  final int subjectId;
  @override
  String get template => 'GET /v0/users/:username/collections/:id';
}

/// 一部番的逐集状态：`GET /v0/users/-/collections/{id}/episodes?episode_type=0`。
class MoBgmCollectionEpisodesCall extends MoBgmUserCall {
  const MoBgmCollectionEpisodesCall(this.subjectId, {this.offset = 0, this.limit = 1000});
  final int subjectId;
  final int offset;
  final int limit;
  @override
  String get template => 'GET /v0/users/-/collections/:id/episodes';
}

/// 改收藏（状态、评分）：`POST /v0/users/-/collections/{id}`（没有就新建）。
class MoBgmPostCollectionCall extends MoBgmUserCall {
  const MoBgmPostCollectionCall(this.subjectId, {this.type, this.rate});
  final int subjectId;

  /// 1 想看、2 看过、3 在看、4 搁置、5 抛弃。
  final int? type;

  /// 0–10，0 清掉评分。
  final int? rate;
  @override
  String get template => 'POST /v0/users/-/collections/:id';
}

/// 批量标章节：`PATCH /v0/users/-/collections/{id}/episodes`。
class MoBgmPatchEpisodesCall extends MoBgmUserCall {
  const MoBgmPatchEpisodesCall(this.subjectId, this.episodeIds, {required this.type});
  final int subjectId;
  final List<int> episodeIds;

  /// 0 未收藏、2 看过、3 抛弃。
  final int type;
  @override
  String get template => 'PATCH /v0/users/-/collections/:id/episodes';
}

abstract final class MoBangumiUserEgress {
  static final RegExp _username = RegExp(r'^[A-Za-z0-9_\-]{1,32}$');

  /// 测试配置下的假 Bangumi（`MODUO_BGM_USER_API`，只认 http/https）；正式配置里永远是 null。
  static Uri? testBase({Map<String, String>? environment, String? profile}) {
    final p = profile ?? MoProfile.name;
    if (p == null) return null;
    final raw = (environment ?? Platform.environment)['MODUO_BGM_USER_API'];
    final u = raw == null ? null : Uri.tryParse(raw.trim());
    if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty) return null;
    return u;
  }

  /// 主机能不能带令牌：白名单里的，或者测试配置下的假 Bangumi。
  static bool hostAllowed(String host, {Uri? testBase}) => moBangumiTokenHosts.contains(host) || (testBase != null && host == testBase.host);

  static Uri _at(Uri base, String path, [Map<String, String>? query, Uri? testBase]) {
    final b = testBase ?? base;
    return Uri(scheme: b.scheme, host: b.host, port: b.hasPort ? b.port : null, path: path, queryParameters: query);
  }

  static void _id(int id) {
    if (id <= 0) throw const MoBangumiEgressRejected('条目 id 不对');
  }

  /// 拼请求。不合规时抛 [MoBangumiEgressRejected]，一个字节都不发。
  static http.Request build(MoBgmUserCall call, {required String token, required String userAgent, Uri? testBase}) {
    if (token.trim().isEmpty || token.contains(RegExp(r'[\s\x00-\x1f]'))) throw const MoBangumiEgressRejected('令牌是空的或带了空白');
    final headers = {'User-Agent': userAgent, 'Accept': 'application/json'};
    final auth = {'Authorization': 'Bearer $token'};
    http.Request r;
    switch (call) {
      case MoBgmMeCall():
        r = http.Request('GET', _at(_api, '/v0/me', null, testBase))..headers.addAll({...headers, ...auth});
      case MoBgmTokenStatusCall():
        // 令牌放在请求体里（不进地址，免得出现在任何访问日志里）。
        r = http.Request('POST', _at(_web, '/oauth/token_status', null, testBase))
          ..headers.addAll(headers)
          ..bodyFields = {'access_token': token};
      case MoBgmCollectionsCall(:final username, :final offset, :final limit):
        if (!_username.hasMatch(username)) throw const MoBangumiEgressRejected('用户名不对');
        r = http.Request(
            'GET',
            _at(_api, '/v0/users/$username/collections',
                {'subject_type': '2', 'limit': '${limit.clamp(1, 50)}', 'offset': '${offset < 0 ? 0 : offset}'}, testBase))
          ..headers.addAll({...headers, ...auth});
      case MoBgmCollectionCall(:final username, :final subjectId):
        if (!_username.hasMatch(username)) throw const MoBangumiEgressRejected('用户名不对');
        _id(subjectId);
        r = http.Request('GET', _at(_api, '/v0/users/$username/collections/$subjectId', null, testBase))..headers.addAll({...headers, ...auth});
      case MoBgmCollectionEpisodesCall(:final subjectId, :final offset, :final limit):
        _id(subjectId);
        r = http.Request(
            'GET',
            _at(_api, '/v0/users/-/collections/$subjectId/episodes',
                {'episode_type': '0', 'limit': '${limit.clamp(1, 1000)}', 'offset': '${offset < 0 ? 0 : offset}'}, testBase))
          ..headers.addAll({...headers, ...auth});
      case MoBgmPostCollectionCall(:final subjectId, :final type, :final rate):
        _id(subjectId);
        if (type != null && (type < 1 || type > 5)) throw const MoBangumiEgressRejected('收藏状态不对');
        if (rate != null && (rate < 0 || rate > 10)) throw const MoBangumiEgressRejected('评分不对');
        if (type == null && rate == null) throw const MoBangumiEgressRejected('没有要改的');
        r = http.Request('POST', _at(_api, '/v0/users/-/collections/$subjectId', null, testBase))
          ..headers.addAll({...headers, ...auth, 'Content-Type': 'application/json'})
          ..body = jsonEncode({if (type != null) 'type': type, if (rate != null) 'rate': rate});
      case MoBgmPatchEpisodesCall(:final subjectId, :final episodeIds, :final type):
        _id(subjectId);
        if (episodeIds.isEmpty || episodeIds.length > 100) throw const MoBangumiEgressRejected('一次 1–100 集');
        for (final e in episodeIds) {
          _id(e);
        }
        if (type != 0 && type != 2 && type != 3) throw const MoBangumiEgressRejected('章节状态不对');
        r = http.Request('PATCH', _at(_api, '/v0/users/-/collections/$subjectId/episodes', null, testBase))
          ..headers.addAll({...headers, ...auth, 'Content-Type': 'application/json'})
          ..body = jsonEncode({'episode_id': episodeIds, 'type': type});
    }
    if (!hostAllowed(r.url.host, testBase: testBase)) throw const MoBangumiEgressRejected('带令牌的请求只发 Bangumi 官方');
    if (testBase == null && r.url.scheme != 'https') throw const MoBangumiEgressRejected('只走 https');
    // 不跟随跳转：跳转的目标不一定是 Bangumi 官方，令牌不能跟过去。
    r.followRedirects = false;
    return r;
  }
}

/// 带令牌的请求失败的几种。
enum MoBgmUserFailure {
  /// 401：令牌无效或到期。
  unauthorized,

  /// 403：权限不够、账号被封。
  forbidden,

  /// 404：条目不存在、没收藏、私密。
  notFound,

  /// 400：参数不对（比如条目还没收藏就标章节）。
  badRequest,

  /// 429 或冷却中。
  rateLimited,

  /// 连不上（网络、超时、5xx）。
  unavailable,
}

class MoBgmUserError implements Exception {
  const MoBgmUserError(this.failure, {this.status, this.connectivity = false});
  final MoBgmUserFailure failure;
  final int? status;

  /// 是网络连不上（界面带「网络设置」），而不是 Bangumi 回了 5xx。
  final bool connectivity;

  /// 不写返回内容（可能有用户信息）。
  @override
  String toString() => 'MoBgmUserError(${failure.name}${status == null ? '' : ', HTTP $status'})';
}

/// 连上的 Bangumi 用户（不算机密）。
@immutable
class MoBgmUser {
  const MoBgmUser({required this.id, required this.username, this.nickname = '', this.avatar});
  final int id;
  final String username;
  final String nickname;
  final String? avatar;

  String get displayName => nickname.trim().isNotEmpty ? nickname.trim() : username;

  static MoBgmUser? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    final avatar = j['avatar'];
    return MoBgmUser(
      id: (j['id'] as num).toInt(),
      username: (j['username'] as String?) ?? '${j['id']}',
      nickname: (j['nickname'] as String?) ?? '',
      avatar: avatar is Map ? (avatar['large'] ?? avatar['medium'] ?? avatar['small']) as String? : (avatar is String ? avatar : null),
    );
  }

  Map<String, Object?> toJson() => {'id': id, 'username': username, 'nickname': nickname, if (avatar != null) 'avatar': avatar};
}

/// Bangumi 上的一条动画收藏。
@immutable
class MoBgmRemoteCollection {
  const MoBgmRemoteCollection({required this.subjectId, required this.type, this.rate = 0, this.updatedAt, this.name = '', this.nameCn = '', this.eps = 0});
  final int subjectId;
  final int type;
  final int rate;
  final DateTime? updatedAt;
  final String name;
  final String nameCn;
  final int eps;

  String get displayName => nameCn.trim().isNotEmpty ? nameCn.trim() : name.trim();

  static MoBgmRemoteCollection? fromJson(Object? j) {
    if (j is! Map || j['subject_id'] is! num || j['type'] is! num) return null;
    final s = j['subject'];
    return MoBgmRemoteCollection(
      subjectId: (j['subject_id'] as num).toInt(),
      type: (j['type'] as num).toInt(),
      rate: (j['rate'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.tryParse('${j['updated_at'] ?? ''}'),
      name: s is Map ? (s['name'] as String?) ?? '' : '',
      nameCn: s is Map ? (s['name_cn'] as String?) ?? '' : '',
      eps: s is Map ? (s['eps'] as num?)?.toInt() ?? 0 : 0,
    );
  }
}

/// Bangumi 上一集的状态。
@immutable
class MoBgmRemoteEpisode {
  const MoBgmRemoteEpisode({required this.episodeId, required this.type, this.ep, this.sort = 0});
  final int episodeId;

  /// 0 未收藏、1 想看、2 看过、3 抛弃。
  final int type;
  final double? ep;
  final double sort;
}

/// 带令牌的 Bangumi 客户端。串行、两次请求至少隔 [minInterval]；429、5xx、连不上之后冷却（30 秒起翻倍，
/// 最长 30 分钟，429 照 `Retry-After`），冷却里直接抛 [MoBgmUserFailure.rateLimited] / `unavailable`。
class MoBangumiUserClient {
  MoBangumiUserClient({
    http.Client Function()? client,
    required this.userAgent,
    Uri? testBase,
    this.minInterval = const Duration(milliseconds: 1100),
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
    void Function(String line)? log,
  })  : _client = client,
        _testBase = testBase,
        _clock = clock ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed,
        _log = log ?? ((l) => debugPrint('[MoBangumiUser] $l'));

  final http.Client Function()? _client;
  final Uri? _testBase;
  final String userAgent;
  final Duration minInterval;
  final Duration timeout;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;
  final void Function(String) _log;

  Future<void> _queue = Future<void>.value();
  DateTime? _lastSent;
  int _failures = 0;
  DateTime? _coolingUntil;
  MoBgmUserFailure _coolingFailure = MoBgmUserFailure.unavailable;
  bool _coolingConnectivity = false;
  int _sent = 0;

  /// 一共真正发出去的请求数（测试用）。
  int get requestsSent => _sent;
  DateTime? get coolingUntil => _coolingUntil;

  Future<T> _run<T>(MoBgmUserCall call, String token, T Function(http.Response r) parse) {
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        c.complete(await _send(call, token, parse));
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<T> _send<T>(MoBgmUserCall call, String token, T Function(http.Response r) parse) async {
    final cooling = _coolingUntil;
    if (cooling != null && _clock().isBefore(cooling)) {
      throw MoBgmUserError(_coolingFailure, connectivity: _coolingConnectivity);
    }
    final request = MoBangumiUserEgress.build(call, token: token, userAgent: userAgent, testBase: _testBase);
    final last = _lastSent;
    if (last != null) {
      final wait = minInterval - _clock().difference(last);
      if (wait > Duration.zero) await _delay(wait);
    }
    _lastSent = _clock();
    http.Response response;
    try {
      _sent++;
      // 默认的客户端严格校验证书：「允许自签名证书」只给媒体服务器用，带令牌的请求不认。
      response = await http.Response.fromStream(await (_client?.call() ?? MoNet.instance.client(strictTls: true)).send(request)).timeout(timeout);
    } on TimeoutException {
      _fail(MoBgmUserFailure.unavailable, connectivity: true);
      _log('${call.template} 超时');
      throw const MoBgmUserError(MoBgmUserFailure.unavailable, connectivity: true);
    } catch (e) {
      if (e is MoBangumiEgressRejected) rethrow;
      final connectivity = moIsConnectivityError(e);
      _fail(MoBgmUserFailure.unavailable, connectivity: connectivity);
      _log('${call.template} 网络错误 ${e.runtimeType}');
      throw MoBgmUserError(MoBgmUserFailure.unavailable, connectivity: connectivity);
    }
    final status = response.statusCode;
    _log('${call.template} $status');
    if (status == 429) {
      _fail(MoBgmUserFailure.rateLimited, retryAfter: int.tryParse(response.headers['retry-after'] ?? ''));
      throw MoBgmUserError(MoBgmUserFailure.rateLimited, status: status);
    }
    if (status >= 300 && status < 400) {
      // 不跟随跳转（可能是被劫持到了登录页、别的主机）：算连不上，令牌不跟过去。
      _fail(MoBgmUserFailure.unavailable);
      throw MoBgmUserError(MoBgmUserFailure.unavailable, status: status);
    }
    if (status >= 500) {
      _fail(MoBgmUserFailure.unavailable, retryAfter: int.tryParse(response.headers['retry-after'] ?? ''));
      throw MoBgmUserError(MoBgmUserFailure.unavailable, status: status);
    }
    _failures = 0;
    _coolingUntil = null;
    if (status == 401) throw MoBgmUserError(MoBgmUserFailure.unauthorized, status: status);
    if (status == 403) throw MoBgmUserError(MoBgmUserFailure.forbidden, status: status);
    if (status == 404) throw MoBgmUserError(MoBgmUserFailure.notFound, status: status);
    if (status < 200 || status >= 300) throw MoBgmUserError(MoBgmUserFailure.badRequest, status: status);
    return parse(response);
  }

  void _fail(MoBgmUserFailure f, {int? retryAfter, bool connectivity = false}) {
    _failures++;
    var wait = const Duration(seconds: 30) * math.pow(2, math.min(_failures - 1, 10)).toInt();
    if (wait > const Duration(minutes: 30)) wait = const Duration(minutes: 30);
    if (retryAfter != null && retryAfter > 0) {
      final asked = Duration(seconds: retryAfter);
      wait = asked > const Duration(minutes: 30) ? const Duration(minutes: 30) : asked;
    }
    _coolingUntil = _clock().add(wait);
    _coolingFailure = f;
    _coolingConnectivity = connectivity;
  }

  /// 换了令牌或联网设置：不等冷却，下次直接试。
  void resetCooldown() {
    _failures = 0;
    _coolingUntil = null;
  }

  static Object? _json(http.Response r) => r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));

  /// 连上的是谁。令牌不对抛 [MoBgmUserFailure.unauthorized]。
  Future<MoBgmUser> me(String token) => _run(const MoBgmMeCall(), token, (r) {
        final u = MoBgmUser.fromJson(_json(r));
        if (u == null) throw const MoBgmUserError(MoBgmUserFailure.badRequest);
        return u;
      });

  /// 令牌什么时候到期。接口不提供、返回里没有、出错时都是 null（日志只记拿到没拿到，不记令牌和返回内容）。
  Future<DateTime?> tokenExpiry(String token) async {
    try {
      final at = await _run(const MoBgmTokenStatusCall(), token, (r) {
        final j = _json(r);
        if (j is! Map) return null;
        final v = j['expires'] ?? j['expires_at'] ?? j['expired_at'];
        if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000);
        if (v is String) return DateTime.tryParse(v) ?? (int.tryParse(v) == null ? null : DateTime.fromMillisecondsSinceEpoch(int.parse(v) * 1000));
        return null;
      });
      _log(at == null ? '令牌状态：没拿到到期日（返回里没有）' : '令牌状态：拿到了到期日');
      return at;
    } on MoBgmUserError catch (e) {
      _log('令牌状态：没拿到到期日（${e.failure.name}${e.status == null ? '' : ' ${e.status}'}）');
      if (e.failure == MoBgmUserFailure.rateLimited || e.failure == MoBgmUserFailure.unavailable) {
        // 这一个请求失败不该让后面的同步也冷却。
        resetCooldown();
      }
      return null;
    } catch (e) {
      _log('令牌状态：没拿到到期日（${e.runtimeType}）');
      return null;
    }
  }

  /// 全部动画收藏（每页 50 条，翻完）。[guard] 在每一页之前调（同步作废了就抛出来，不再翻）。
  Future<List<MoBgmRemoteCollection>> collections(String token, String username, {void Function()? guard}) async {
    final out = <MoBgmRemoteCollection>[];
    for (var offset = 0; offset < 20000; offset += 50) {
      guard?.call();
      final page = await _run(MoBgmCollectionsCall(username, offset: offset), token, (r) {
        final j = _json(r);
        final data = j is Map ? j['data'] : null;
        final total = j is Map ? (j['total'] as num?)?.toInt() ?? 0 : 0;
        return (items: [for (final d in (data is List ? data : const [])) if (MoBgmRemoteCollection.fromJson(d) case final c?) c], total: total);
      });
      out.addAll(page.items);
      if (page.items.length < 50 || out.length >= page.total) break;
    }
    return out;
  }

  /// 一部番现在的收藏；没收藏（404）时 null。
  Future<MoBgmRemoteCollection?> collection(String token, String username, int subjectId) async {
    try {
      return await _run(MoBgmCollectionCall(username, subjectId), token, (r) => MoBgmRemoteCollection.fromJson(_json(r)));
    } on MoBgmUserError catch (e) {
      if (e.failure == MoBgmUserFailure.notFound) return null;
      rethrow;
    }
  }

  /// 一部番的本篇逐集状态。这部番还没收藏时 Bangumi 回 404：返回空的。
  Future<List<MoBgmRemoteEpisode>> collectionEpisodes(String token, int subjectId) async {
    try {
      return await _run(MoBgmCollectionEpisodesCall(subjectId), token, (r) {
        final j = _json(r);
        final data = j is Map ? j['data'] : null;
        return [
          for (final d in (data is List ? data : const []))
            if (d is Map && d['episode'] is Map && (d['episode'] as Map)['id'] is num)
              MoBgmRemoteEpisode(
                episodeId: ((d['episode'] as Map)['id'] as num).toInt(),
                type: (d['type'] as num?)?.toInt() ?? 0,
                ep: ((d['episode'] as Map)['ep'] as num?)?.toDouble(),
                sort: ((d['episode'] as Map)['sort'] as num?)?.toDouble() ?? 0,
              ),
        ];
      });
    } on MoBgmUserError catch (e) {
      if (e.failure == MoBgmUserFailure.notFound) return const [];
      rethrow;
    }
  }

  Future<void> postCollection(String token, int subjectId, {int? type, int? rate}) =>
      _run(MoBgmPostCollectionCall(subjectId, type: type, rate: rate), token, (_) {});

  /// 批量标章节，每次最多 100 集。
  Future<void> patchEpisodes(String token, int subjectId, List<int> episodeIds, {required int type, void Function()? guard}) async {
    for (var i = 0; i < episodeIds.length; i += 100) {
      guard?.call();
      final chunk = episodeIds.sublist(i, math.min(i + 100, episodeIds.length));
      await _run(MoBgmPatchEpisodesCall(subjectId, chunk, type: type), token, (_) {});
    }
  }
}
