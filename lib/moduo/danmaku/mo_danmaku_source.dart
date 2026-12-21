import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/net/mo_live_guard.dart';
import 'package:path/path.dart' as p;

/// 在线弹幕的取法。现在只有直连弹弹play 一种（[MoDirectDanmakuSource]）。
abstract class MoDanmakuSource {
  /// [wanted] 返回 false 就不用再取了（换了视频、关了开关）：还没发的请求不发，返回 [MoDanmakuFetchKind.dropped]。
  Future<MoDanmakuFetch> fetch(MoDanmakuQuery query, {bool Function()? wanted});
}

/// 要哪一集的弹幕：只有 Bangumi 的条目号和章节信息，没有文件名、路径、指纹。发出去的只有条目号，别的在本机对集用。
@immutable
class MoDanmakuQuery {
  const MoDanmakuQuery({
    required this.subjectId,
    required this.sort,
    this.ep,
    this.type = moBgmEpMain,
    this.mains = const [],
    this.airDate,
    this.titles = const [],
    this.chConvert = true,
    this.withRelated = true,
  });

  final int subjectId;
  final double sort;
  final double? ep;
  final int type;

  /// 这部番全部正片的编号（不知道时空着）。
  final List<MoEpNumbers> mains;
  final DateTime? airDate;

  /// 这一集在 Bangumi 上的集名（原名、中文名）。
  final List<String> titles;

  /// 转简体（`chConvert=1`），默认开，设置里能关。
  final bool chConvert;

  /// 第三方关联弹幕（`withRelated=true`，官方推荐开），默认开。
  final bool withRelated;
}

enum MoDanmakuFetchKind { loaded, notMatched, failed, dropped }

/// 没取到的原因：连不上（或太久没回、回的不是它的东西）、不认密钥（或电脑时间不准）、当天的次数用完、请求太频繁、那边出错、
/// 摩多自己出错。
enum MoDanmakuFailure { unreachable, denied, quota, busy, server, internal }

/// 取的结果。
@immutable
class MoDanmakuFetch {
  const MoDanmakuFetch.loaded(this.episode, this.comments, {this.fromCache = false})
      : kind = MoDanmakuFetchKind.loaded,
        failure = null;
  const MoDanmakuFetch.notMatched()
      : kind = MoDanmakuFetchKind.notMatched,
        episode = null,
        comments = const [],
        failure = null,
        fromCache = false;
  const MoDanmakuFetch.dropped()
      : kind = MoDanmakuFetchKind.dropped,
        episode = null,
        comments = const [],
        failure = null,
        fromCache = false;
  const MoDanmakuFetch.failed(this.failure)
      : kind = MoDanmakuFetchKind.failed,
        episode = null,
        comments = const [],
        fromCache = false;

  final MoDanmakuFetchKind kind;

  /// 对上的那一集（取到时）。
  final MoDandanEpisode? episode;

  /// 底座轨道格式的弹幕（[moParseDandanComments]）。
  final List<Map<String, dynamic>> comments;

  final MoDanmakuFailure? failure;
  final bool fromCache;
}

// ---------------------------------------------------------------- 密钥的两种来源

/// 构建时可以放进程序（弹弹play 文档给开源项目的办法之一）：`--dart-define=MODUO_DANDANPLAY_APP_ID=…`、
/// `--dart-define=MODUO_DANDANPLAY_APP_SECRET=…`。值不进仓库，也不写在脚本里；没给时是空的。
const String moDandanDefineAppId = String.fromEnvironment('MODUO_DANDANPLAY_APP_ID');
const String moDandanDefineAppSecret = String.fromEnvironment('MODUO_DANDANPLAY_APP_SECRET');

/// 直连用的密钥：先本机文件（用户自己填的），再程序自带的；都没有返回 null（没配置）。测试时不用自带的，除非明说这次
/// 就是要连真的（测试配置加 `MODUO_ALLOW_LIVE=1`，单元测试里不认）。
Future<MoDandanCredentials?> moResolveDandanCredentials({
  Future<MoDandanCredentials?> Function()? readFile,
  String defineAppId = moDandanDefineAppId,
  String defineAppSecret = moDandanDefineAppSecret,
  Map<String, String>? env,
}) async {
  final e = env ?? Platform.environment;
  final file = await (readFile ?? () => moReadDandanCredentials(path: moDandanCredentialsPath(env: e)))();
  if (file != null) return file;
  if (moDandanTesting(e) && (e['FLUTTER_TEST'] == 'true' || e[MoLiveGuard.allowVariable] != '1')) return null;
  return MoDandanCredentials.checked(defineAppId, defineAppSecret, builtIn: true);
}

// ---------------------------------------------------------------- 缓存

/// 停着不发请求：什么时候开始停、停到什么时候；`quota` 是次数用完了，不然只是那边嫌太频繁。
typedef MoDandanStop = ({DateTime at, DateTime until, bool quota});

/// 本机缓存：剧集表（[moDandanSeriesTtl]）和每集的弹幕（[moDanmakuCacheTtl]），存在盘上，重启还在。存原样的返回或解析
/// 后的列表，带取回的时间，读的时候把放了多久一起给出去，还新不新鲜由取的那边定；不把弹幕当成库用，[keep] 没用过的、
/// 总共超过 [maxBytes] 时最久没用的都删掉，不批量、不预取。次数用完后停到什么时候也记在这里。
class MoDanmakuCache {
  MoDanmakuCache(this.dir, {DateTime Function()? clock, this.maxBytes = 200 * 1024 * 1024}) : _clock = clock ?? DateTime.now;

  final Directory dir;
  final DateTime Function() _clock;
  final int maxBytes;

  /// 比最长的缓存时长还久没用过的文件没有用了，存新的时候顺手删掉。
  static const Duration keep = Duration(days: 14);

  File _series(int subjectId) => File(p.join(dir.path, 'bgmtv_$subjectId.json'));
  File _comments(int episodeId, bool ch, bool related) =>
      File(p.join(dir.path, 'comment_${episodeId}_${ch ? 1 : 0}${related ? 'r' : ''}.json'));

  File get _stopped => File(p.join(dir.path, _stoppedName));
  static const _stoppedName = 'stopped.json';

  Future<({String body, Duration age})?> readSeries(int subjectId) async {
    final e = await _read(_series(subjectId));
    final body = e?.$2['body'];
    return body is String ? (body: body, age: _age(e!.$1)) : null;
  }

  /// [body] 是空的：弹弹play 上没有这部番，也记下来，不然每放一集都要白问一次。
  Future<void> writeSeries(int subjectId, String body) => _write(_series(subjectId), {'body': body});

  Future<({List<Map<String, dynamic>> comments, Duration age})?> readComments(int episodeId,
      {required bool ch, required bool related}) async {
    final e = await _read(_comments(episodeId, ch, related));
    final list = e?.$2['comments'];
    if (list is! List) return null;
    return (
      comments: [for (final c in list) if (c is Map) Map<String, dynamic>.from(c)],
      age: _age(e!.$1),
    );
  }

  Future<void> writeComments(int episodeId, List<Map<String, dynamic>> comments, {required bool ch, required bool related}) =>
      _write(_comments(episodeId, ch, related), {'comments': comments});

  /// 存的时间比现在还晚（那时电脑时间不准）：当成过期的。
  Duration _age(DateTime at) {
    final d = _clock().difference(at);
    return d < const Duration(minutes: -5) ? keep : d;
  }

  // 停到什么时候也在内存里记一份：磁盘满了、没有权限写不进去时，这次开着的期间照样停得住。
  static final Map<String, Map<String, MoDandanStop>> _stopsHere = {};

  Future<Map<String, MoDandanStop>> _stops() async {
    final saved = (await _read(_stopped))?.$2 ?? const <String, dynamic>{};
    return {
      for (final e in saved.entries)
        if (e.value case [final int at, final int until, final int quota])
          e.key: (
            at: DateTime.fromMillisecondsSinceEpoch(at),
            until: DateTime.fromMillisecondsSinceEpoch(until),
            quota: quota == 1
          ),
      ...?_stopsHere[dir.path],
    };
  }

  /// [what]（哪个 AppId 的哪种请求）停到什么时候；没停返回 null。比 32 天还远的不信（多半是那时电脑时间不准）。
  Future<MoDandanStop?> stopOf(String what) async {
    final s = await lastStop(what), now = _clock();
    return s != null && s.until.isAfter(now) && s.until.difference(now) < const Duration(days: 32) ? s : null;
  }

  /// [what] 上一次停到什么时候，已经过了的也给。
  Future<MoDandanStop?> lastStop(String what) async => (await _stops())[what];

  Future<void> stop(String what, MoDandanStop s) async {
    (_stopsHere[dir.path] ??= {})[what] = s;
    await _write(_stopped, {
      for (final MapEntry(:key, value: s) in (await _stops()).entries)
        key: [s.at.millisecondsSinceEpoch, s.until.millisecondsSinceEpoch, s.quota ? 1 : 0],
    });
  }

  /// 「清除弹幕缓存」：都删掉，只留下停到什么时候（次数是大家合用的，不能靠清缓存绕过去）。
  Future<void> clear() async {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      if (e is! File || p.basename(e.path) == _stoppedName) continue;
      try {
        await e.delete();
      } catch (_) {}
    }
  }

  Future<(DateTime, Map<String, dynamic>)?> _read(File f) async {
    try {
      if (!await f.exists()) return null;
      final data = jsonDecode(await f.readAsString());
      if (data is! Map || data['at'] is! int) return null;
      try {
        await f.setLastModified(_clock());   // 用过了：清理时按这个看最久没用的是哪些
      } catch (_) {}
      return (DateTime.fromMillisecondsSinceEpoch(data['at'] as int), Map<String, dynamic>.from(data));
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(File f, Map<String, dynamic> data) async {
    try {
      await dir.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({...data, 'at': _clock().millisecondsSinceEpoch}));
      await tmp.setLastModified(_clock());
      await tmp.rename(f.path);
      await _prune(f);
    } catch (e) {
      debugPrint('[MoDanmakuCache] 写缓存失败: ${e.runtimeType}');
    }
  }

  Future<void> _prune(File justWritten) async {
    final now = _clock();
    final left = <({File file, DateTime used, int bytes})>[];
    var total = 0;
    Future<bool> drop(File f) async {
      try {
        await f.delete();
        return true;
      } catch (_) {
        return false;
      }
    }

    await for (final e in dir.list()) {
      if (e is! File || p.basename(e.path) == _stoppedName) continue;
      final FileStat s;
      try {
        s = await e.stat();
      } catch (_) {
        continue;
      }
      if (s.type != FileSystemEntityType.file) continue;
      // 时间比现在还晚的（那时电脑时间不准）也删，不然一直轮不到它
      final idle = now.difference(s.modified);
      if ((idle >= keep || idle < const Duration(days: -1)) && !p.equals(e.path, justWritten.path) && await drop(e)) continue;
      total += s.size;
      left.add((file: e, used: s.modified, bytes: s.size));
    }
    if (total <= maxBytes) return;
    left.sort((a, b) => a.used.compareTo(b.used));
    for (final x in left) {
      if (total <= maxBytes) return;
      if (!p.equals(x.file.path, justWritten.path) && await drop(x.file)) total -= x.bytes;
    }
  }
}

// ---------------------------------------------------------------- 直连弹弹play

/// 直连弹弹play 开放平台（签名模式）：先取剧集表（`/api/v2/bangumi/bgmtv/{条目号}`）、按集号对上，再取弹幕
/// （`/api/v2/comment/{episodeId}`）。取弹幕会 302 跳到加速服务：跳到同一主机时重新签名，跳到别的主机时不带签名头。
/// 发出去的只有路径里的条目号、episodeId 和 `withRelated`、`chConvert` 两个参数。
///
/// 次数是所有装了摩多的电脑合用的，所以省着用：每放一集最多一次剧集表、一次弹幕；同一部番的剧集表存着，下一集不再取；
/// 同一份正在取时合用那一次，不再要的（换了视频、关了开关）后面的不发；没取到不自动重试；次数用完就停到重置，这段时间
/// 一次都不发。取不到新的时，旧的缓存还在就先用旧的。
class MoDirectDanmakuSource implements MoDanmakuSource {
  MoDirectDanmakuSource({
    required this.credentials,
    required this.cache,
    required http.Client Function() client,
    Uri? base,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 15),
  })  : _client = client,
        base = base ?? defaultBase(),
        _clock = clock ?? DateTime.now;

  final MoDandanCredentials credentials;
  final MoDanmakuCache cache;
  final http.Client Function() _client;
  final Uri base;
  final DateTime Function() _clock;

  static final Uri officialBase = Uri.parse('https://api.dandanplay.net');

  /// 测试时可以用环境变量 `MODUO_TEST_DANDANPLAY_BASE` 换成本机的假弹弹play（测试配置下本来只放行回环）；正式配置不看它。
  static Uri defaultBase({Map<String, String>? env}) {
    final e = env ?? Platform.environment;
    final v = moDandanTesting(e) ? (e['MODUO_TEST_DANDANPLAY_BASE'] ?? '').trim() : '';
    final u = v.isEmpty ? null : Uri.tryParse(v);
    return u != null && u.hasScheme && u.host.isNotEmpty ? u : officialBase;
  }

  /// 连上、收头、收正文、跳转各自最多等这么久。
  final Duration timeout;

  @override
  Future<MoDanmakuFetch> fetch(MoDanmakuQuery q, {bool Function()? wanted}) async {
    bool dropped() => wanted != null && !wanted();
    final (ep, failure) = await _findEpisode(q, dropped);
    if (dropped()) return const MoDanmakuFetch.dropped();
    if (failure != null) return MoDanmakuFetch.failed(failure);
    if (ep == null) return const MoDanmakuFetch.notMatched();
    final saved = await cache.readComments(ep.episodeId, ch: q.chConvert, related: q.withRelated);
    if (saved != null && saved.age < moDanmakuCacheTtl(airDate: ep.airDate ?? q.airDate, now: _clock())) {
      return MoDanmakuFetch.loaded(ep, saved.comments, fromCache: true);
    }
    if (dropped()) return const MoDanmakuFetch.dropped();
    final uri = base.replace(path: '/api/v2/comment/${ep.episodeId}', queryParameters: {
      'withRelated': q.withRelated ? 'true' : 'false',
      'chConvert': q.chConvert ? '1' : '0',
    });
    final r = await _shared(uri, () => _askComments(uri, ep.episodeId, q));
    if (r.comments != null) return MoDanmakuFetch.loaded(ep, r.comments!);
    if (saved != null) return MoDanmakuFetch.loaded(ep, saved.comments, fromCache: true);
    return r.failure == null ? const MoDanmakuFetch.notMatched() : MoDanmakuFetch.failed(r.failure!);
  }

  /// 弹弹play 上是哪一集；没有这部番、没对上是 null。存着的表里有这一集就不取；没有（在播的番新出的、当时还没收录的）
  /// 而且表放了 [moDandanRecheck] 以上，才重取一次。
  Future<(MoDandanEpisode?, MoDanmakuFailure?)> _findEpisode(MoDanmakuQuery q, bool Function() dropped) async {
    MoDandanEpisode? match(String body) {
      final series = moParseDandanBgmtv(body);
      return series == null
          ? null
          : moMatchDandanEpisode(
              sort: q.sort, ep: q.ep, type: q.type, episodes: series.episodes, mains: q.mains, airDate: q.airDate, titles: q.titles);
    }

    final saved = await cache.readSeries(q.subjectId);
    final old = saved == null ? null : match(saved.body);
    if (saved != null && saved.age < (old == null ? moDandanRecheck : moDandanSeriesTtl)) return (old, null);
    // 弹幕的次数用完了的话，对上了也取不到，这次剧集表也不用问
    final stopped = await cache.stopOf(_commentQuota);
    if (stopped != null) return (old, old == null ? _failureOf(stopped) : null);
    if (dropped()) return (null, null);
    final uri = base.replace(path: '/api/v2/bangumi/bgmtv/${q.subjectId}');
    final r = await _shared(uri, () => _askTable(uri, q.subjectId));
    if (r.failure != null) return (old, old == null ? r.failure : null);
    return (r.body == null ? null : match(r.body!), null);
  }

  // 正在取的，按地址；同一份再要一次时合用。
  static final Map<String, Future<Object?>> _running = {};

  Future<T> _shared<T extends Object?>(Uri uri, Future<T> Function() run) {
    final key = '${cache.dir.path}|$uri';
    final running = _running[key];
    if (running is Future<T>) return running;
    final f = run().whenComplete(() {
      _running.remove(key);
    });
    _running[key] = f;
    return f;
  }

  Future<({String? body, MoDanmakuFailure? failure})> _askTable(Uri uri, int subjectId) async {
    final r = await _ask(_seriesQuota, uri, (body) => _fault(body, (d) => d.containsKey('bangumi')));
    if (r.failure == null) await cache.writeSeries(subjectId, r.body ?? '');
    return r;
  }

  Future<({List<Map<String, dynamic>>? comments, MoDanmakuFailure? failure})> _askComments(Uri uri, int episodeId, MoDanmakuQuery q) async {
    List<Map<String, dynamic>>? comments;
    final r = await _ask(_commentQuota, uri, (body) {
      comments = moParseDandanComments(body);
      return comments != null ? null : _fault(body, (_) => false);
    });
    if (comments != null) await cache.writeComments(episodeId, comments!, ch: q.chConvert, related: q.withRelated);
    return (comments: comments, failure: r.failure);
  }

  /// 回了 200，正文却不是要的：连 JSON 都不是（上网要先登录的页、只收到半截）算连不上；是 JSON 但不对算那边出错。
  static MoDanmakuFailure? _fault(String body, bool Function(Map<Object?, Object?> data) ok) {
    try {
      final d = jsonDecode(body);
      return d is Map && ok(d) ? null : MoDanmakuFailure.server;
    } catch (_) {
      return MoDanmakuFailure.unreachable;
    }
  }

  static MoDanmakuFailure _failureOf(MoDandanStop s) => s.quota ? MoDanmakuFailure.quota : MoDanmakuFailure.busy;

  // 两种请求的次数是分开算的
  String get _seriesQuota => '${credentials.appId} series';
  String get _commentQuota => '${credentials.appId} comments';

  /// 发一次。`body`：取到的正文；`failure`：没取到的原因；两个都没有：那边没有这一条。[fault] 看正文是不是要的。次数用完、
  /// 太频繁就记下停到什么时候，停着的时候不发。
  Future<({String? body, MoDanmakuFailure? failure})> _ask(String quota, Uri uri, MoDanmakuFailure? Function(String body) fault) async {
    final stopped = await cache.stopOf(quota);
    if (stopped != null) return (body: null, failure: _failureOf(stopped));
    final what = quota == _seriesQuota ? '剧集表' : '弹幕';
    final _Reply r;
    final client = _client();
    try {
      r = await _get(client, uri);
    } catch (e) {
      debugPrint('[MoDanmaku] $what没取到: ${e.runtimeType}');
      return (body: null, failure: MoDanmakuFailure.unreachable);
    } finally {
      client.close();
    }
    final said = moReadDandanReply(r.status, r.body, errorHeader: r.headers['x-error-message'], away: r.away);
    var reply = (body: said.body, failure: said.failure);
    if (reply.body != null) {
      if (fault(reply.body!) case final f?) reply = (body: null, failure: f);
    }
    if (reply.failure == MoDanmakuFailure.quota || reply.failure == MoDanmakuFailure.busy) {
      final s = moDandanStopAfter(_clock(),
          quota: reply.failure == MoDanmakuFailure.quota,
          monthly: said.monthly,
          retryAfter: r.headers['retry-after'],
          before: await cache.lastStop(quota));
      await cache.stop(quota, s);
      reply = (body: null, failure: _failureOf(s));
    }
    debugPrint('[MoDanmaku] $what：${r.status}${reply.body != null ? '' : ' ${reply.failure?.name ?? '没有这一条'}'}'
        '${r.hops == 0 ? '' : '，跳转 ${r.hops} 次${r.away ? '（别的主机）' : ''}'}');
    return reply;
  }

  /// GET，自己跟随跳转（最多 3 次）：同一主机重新签名，别的主机不带签名头。
  Future<_Reply> _get(http.Client client, Uri uri) async {
    var current = uri;
    for (var hop = 0; hop < 4; hop++) {
      final req = http.Request('GET', current)
        ..followRedirects = false
        ..headers['Accept'] = 'application/json';
      final away = current.host != base.host || current.port != base.port;
      if (!away) {
        req.headers.addAll(moDandanSignedHeaders(credentials, current.path, now: _clock()));
      }
      final res = await client.send(req).timeout(timeout);
      if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
        final loc = res.headers['location'];
        await res.stream.drain<void>().timeout(timeout);
        if (loc == null || hop == 3) return (status: res.statusCode, body: '', headers: res.headers, hops: hop, away: away);
        current = current.resolve(loc);
        continue;
      }
      final body = await res.stream.bytesToString().timeout(timeout);
      return (status: res.statusCode, body: body, headers: res.headers, hops: hop, away: away);
    }
    throw StateError('跳转太多');
  }
}

/// 一次请求最后的回答：[hops] 跳转了几次，[away] 最后是不是别的主机回的。
typedef _Reply = ({int status, String body, Map<String, String> headers, int hops, bool away});

/// 看懂弹弹play 的一次回复。出错有两种样子：状态码（原因在 `X-Error-Message` 头里），或者 200 而正文写着
/// `success: false`（原因在 `errorMessage`）。次数用完回什么，文档没有写，所以 402 和原因里明说次数、配额用完的都算
/// （`monthly`：说的是每月的）；429、只说太频繁的先当成太频繁。[away]：跳转到加速服务以后它回的，它的错和密钥、次数都没有
/// 关系。
({String? body, MoDanmakuFailure? failure, bool monthly}) moReadDandanReply(int status, String body,
    {String? errorHeader, bool away = false}) {
  ({String? body, MoDanmakuFailure? failure, bool monthly}) no(MoDanmakuFailure? f, {bool monthly = false}) =>
      (body: null, failure: f, monthly: monthly);
  var refused = false;
  var reason = errorHeader ?? '';
  // 拒绝的回复很短；几千条弹幕的正文不在这里多解析一遍
  if (body.length < 4096) {
    try {
      final data = jsonDecode(body);
      if (data is Map && data['success'] == false) {
        refused = true;
        reason = '$reason ${data['errorMessage'] ?? ''}';
      }
    } catch (_) {}
  }
  if (status == 200 && !refused) return (body: body, failure: null, monthly: false);
  if (away) return no(status == 404 ? null : MoDanmakuFailure.server);
  if (status == 402 || _quotaWords.hasMatch(reason)) {
    return no(MoDanmakuFailure.quota, monthly: _monthWords.hasMatch(reason));
  }
  if (status == 429 || _busyWords.hasMatch(reason)) return no(MoDanmakuFailure.busy);
  return switch (status) {
    401 || 403 => no(MoDanmakuFailure.denied),
    404 => no(null),
    200 when _noneWords.hasMatch(reason) => no(null),
    _ => no(MoDanmakuFailure.server),
  };
}

// 只认明说次数、配额用完的：时间差太多、没有权限也回 403，说明里常有「超出」「限制」，不能算
final RegExp _quotaWords = RegExp(
    r'quota|(daily|monthly) limit|limit (was |is |has been )?(reached|exceeded)|配额|额度|限额|次数.{0,6}(用完|用尽|耗尽|超|达到|不足|上限)|达到?上限',
    caseSensitive: false);
// 200 里写着不成功：明说没有这一条才算没有（会记下来，半天不再问），签名、参数不对这类不算
final RegExp _noneWords = RegExp(r'不存在|没有(找到|这|该|对应|相关)|未找到|找不到|未收录|not.?found|not exist', caseSensitive: false);
final RegExp _busyWords = RegExp(r'rate.?limit|too many|频繁|次数过多', caseSensitive: false);
final RegExp _monthWords = RegExp(r'month|[每本当]月|月度', caseSensitive: false);

/// 不让发了以后停到什么时候：回复里有 `Retry-After`（秒数或日期）就照它。没有时，次数用完（[quota]）停到重置：每天的是下一个
/// UTC 零点（北京时间早上 8 点），每月的（[monthly]）是下个月 1 日的 UTC 零点；太频繁的先停 10 分钟，同一天里再碰上
/// （[before] 是上一次停的）才停到重置。刚过零点就说每天的用完了，多半是电脑时间快了几分钟，也先停 10 分钟，不然又停一整天。
MoDandanStop moDandanStopAfter(DateTime now,
    {required bool quota, bool monthly = false, String? retryAfter, MoDandanStop? before}) {
  final utc = now.toUtc();
  final reset = monthly ? DateTime.utc(utc.year, utc.month + 1) : DateTime.utc(utc.year, utc.month, utc.day + 1);
  final v = retryAfter?.trim() ?? '';
  final seconds = int.tryParse(v);
  DateTime? told;
  if (seconds != null) {
    if (seconds > 0) told = now.add(Duration(seconds: seconds));
  } else if (v.isNotEmpty) {
    try {
      final at = HttpDate.parse(v);
      if (at.isAfter(now)) told = at;
    } catch (_) {}
  }
  if (told != null) return (at: now, until: told, quota: quota || !told.isBefore(reset));
  const pause = Duration(minutes: 10);
  final today = DateTime.utc(utc.year, utc.month, utc.day);
  final again = before != null && !before.at.isBefore(today);   // 今天停过了
  final early = quota && !monthly && !again && utc.difference(today) < pause;
  return !early && (quota || (again && !before.quota))
      ? (at: now, until: reset, quota: true)
      : (at: now, until: now.add(pause), quota: quota);
}
