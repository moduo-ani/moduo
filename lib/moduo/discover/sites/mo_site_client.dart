import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';

/// 资源站暂时连不上（网络、超时、429、5xx、别的 HTTP 错误，或者冷却中）。
class MoSiteUnavailable implements Exception {
  const MoSiteUnavailable(this.site, this.reason, {this.connectivity = false, this.status});
  final MoReleaseSite site;
  final String reason;

  /// 连不上（网络问题或者需要代理），界面上带「网络设置」。
  final bool connectivity;
  final int? status;
  @override
  String toString() => 'MoSiteUnavailable(${site.id}: $reason)';
}

/// 回来的不是 RSS（站点改版，或者被拦截页顶替了）。
class MoSiteFormatChanged implements Exception {
  const MoSiteFormatChanged(this.site, this.detail);
  final MoReleaseSite site;
  final String detail;
  @override
  String toString() => 'MoSiteFormatChanged(${site.id}: $detail)';
}

/// 一个资源站的客户端，做法照蜜柑的客户端：
///
/// - 全部走 [MoNet]（代理照设置）；地址是 [MoReleaseSiteSettings.hostOf]，只用 https；
/// - 串行，两次请求至少隔 [minInterval]；超时 60 秒；回来的内容超过 8 MB 不要；
/// - 网络错误、超时、429、5xx 之后冷却（30 秒起翻倍，最长 30 分钟，429 照 `Retry-After`），冷却里不发；用户亲手重试时
///   见 [retryByUser]；
/// - 搜索结果缓存在 `bgm_cache` 30 分钟，取不到时用过期的缓存；
/// - 找番的联网开关关着时不发请求（抛 [MoBangumiDisabled]）；站点订阅源走 [slot]，不看这个开关。
class MoSiteClient {
  MoSiteClient(
    this.site, {
    http.Client Function()? client,
    String Function()? host,
    MoBangumiCache? cache,
    bool Function()? enabled,
    String userAgent = 'Moduo/0 (desktop; open-source anime player)',
    this.minInterval = const Duration(seconds: 2),
    this.timeout = const Duration(seconds: 60),
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
  })  : _clientOf = client,
        _hostOf = host,
        _cache = cache,
        _enabled = enabled,
        _userAgent = userAgent,
        _clock = clock ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed;

  final MoReleaseSite site;
  final http.Client Function()? _clientOf;
  final String Function()? _hostOf;
  final MoBangumiCache? _cache;
  final bool Function()? _enabled;
  final String _userAgent;
  final Duration minInterval;
  final Duration timeout;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  static const searchTtl = Duration(minutes: 30);
  static const maxBytes = 8 * 1024 * 1024;

  String get host => _hostOf?.call() ?? MoReleaseSiteSettings.hostOf(site);

  /// 请求的前缀：平常是 `https://<主机>`；测试钩子时是它。
  String get base => MoReleaseSiteSettings.testBase(site)?.toString() ?? 'https://$host';

  Future<void> _queue = Future<void>.value();
  DateTime? _lastSent;
  int _failures = 0;
  DateTime? _coolingUntil;
  bool _lastConnectivity = false;

  /// 这次冷却是对方要求的（429、`Retry-After`）：用户亲手重试也要等。
  bool _askedToWait = false;
  DateTime? _failedAt;

  /// 用户亲手重试的那一次最早什么时候发。
  DateTime? _notBefore;

  /// 用户亲手重试，离上一次失败至少隔这么久。
  static const retryGap = Duration(seconds: 3);

  /// 测试用：真正发出去的请求数。
  @visibleForTesting
  int requestsSent = 0;

  DateTime? get coolingUntil => _coolingUntil;

  /// 等够两次请求之间的间隔。
  Future<void> _pace() async {
    final now = _clock();
    final last = _lastSent, notBefore = _notBefore;
    _notBefore = null;
    var wait = last == null ? Duration.zero : minInterval - now.difference(last);
    if (notBefore != null) {
      final more = notBefore.difference(now);
      if (more > wait) wait = more < retryGap ? more : retryGap;
    }
    if (wait > Duration.zero) await _delay(wait);
    _lastSent = _clock();
  }

  /// 用户亲手点了「重试」「刷新」「搜索」：自己定的冷却不再拦，离上一次失败至少隔 [retryGap] 再发；对方要求的（429、
  /// `Retry-After`）照旧等。这一次再失败，冷却不因此变长。
  void retryByUser() {
    final until = _coolingUntil;
    if (until == null || _askedToWait || !_clock().isBefore(until)) return;
    _coolingUntil = null;
    _notBefore = _failedAt?.add(retryGap);
    if (_failures > 0) _failures--;
  }

  /// 排进串行队列：冷却里不发（抛 [MoSiteUnavailable]），和上一次至少隔 [minInterval]。
  Future<T> _enqueue<T>(Future<T> Function() run) {
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final cooling = _coolingUntil;
        if (cooling != null && _clock().isBefore(cooling)) {
          throw MoSiteUnavailable(site, '冷却中', connectivity: _lastConnectivity);
        }
        await _pace();
        requestsSent++;
        c.complete(await run());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<String> _get(String pathAndQuery) {
    if (!(_enabled?.call() ?? true)) return Future.error(const MoBangumiDisabled());
    return _enqueue(() => _send(pathAndQuery));
  }

  /// 测试时不连真站（[MoTestNetGuard]）：要发的主机不是本机或测试域名就当连不上。
  void _guard(String host) {
    if (MoTestNetGuard.blocks(host)) {
      debugPrint('[MoSite] 测试环境不连真站：${site.id} $host');
      throw MoSiteUnavailable(site, '测试环境不连真站', connectivity: true);
    }
  }

  Future<String> _send(String pathAndQuery) async {
    final uri = Uri.parse('$base$pathAndQuery');
    _guard(uri.host);
    final req = http.Request('GET', uri)
      ..headers.addAll({'User-Agent': _userAgent, 'Accept': 'application/rss+xml,application/xml,text/xml,*/*'});
    http.Response r;
    try {
      // 只记主机和路径（不记查询：搜索词在那里）。
      debugPrint('[MoSite] GET ${uri.host}${uri.path}');
      final client = _clientOf?.call() ?? MoNet.instance.client();
      // 超时管整个请求：以前只包了读响应体，对方迟迟不回响应头时要等到底层自己放弃。
      r = await client.send(req).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      _fail('超时，${timeout.inSeconds} 秒没有取完', connectivity: true);
      throw MoSiteUnavailable(site, '超时', connectivity: true);
    } catch (e) {
      final conn = moIsConnectivityError(e);
      _fail('网络错误 ${e.runtimeType}: $e', connectivity: conn);
      throw MoSiteUnavailable(site, '网络错误', connectivity: conn);
    }
    if (r.statusCode == 429 || r.statusCode >= 500) {
      _fail('HTTP ${r.statusCode}',
          connectivity: false,
          retryAfter: MoFeedClient.retryAfterOf(r.headers['retry-after'], now: _clock())?.inSeconds,
          tooMany: r.statusCode == 429);
      throw MoSiteUnavailable(site, 'HTTP ${r.statusCode}', status: r.statusCode);
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      _ok();
      throw MoSiteUnavailable(site, 'HTTP ${r.statusCode}', status: r.statusCode);
    }
    if (r.bodyBytes.length > maxBytes) {
      _ok();
      throw MoSiteFormatChanged(site, '内容太大');
    }
    _ok();
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  void _ok() {
    _failures = 0;
    _coolingUntil = null;
  }

  /// [why] 只进日志。
  void _fail(String why, {required bool connectivity, int? retryAfter, bool tooMany = false}) {
    _failures++;
    _lastConnectivity = connectivity;
    _failedAt = _clock();
    _askedToWait = tooMany || (retryAfter != null && retryAfter > 0);
    var wait = const Duration(seconds: 30) * math.pow(2, math.min(_failures - 1, 10)).toInt();
    if (wait > const Duration(minutes: 30)) wait = const Duration(minutes: 30);
    if (retryAfter != null && retryAfter > 0) {
      final asked = Duration(seconds: retryAfter);
      wait = asked > const Duration(minutes: 30) ? const Duration(minutes: 30) : asked;
    }
    _coolingUntil = _clock().add(wait);
    debugPrint('[MoSite] ${site.id} 没取到：$why；${wait.inSeconds} 秒内不再自动请求');
  }

  /// 搜索 RSS 解析成发布。不是 RSS 时抛 [MoSiteFormatChanged]。
  MoSiteSearchPage parseSearch(String body) {
    final MoParsedFeed feed;
    try {
      feed = const MoFeedParser().parse(body);
    } on MoFeedFormatException catch (e) {
      throw MoSiteFormatChanged(site, '不是 RSS：$e');
    }
    final size = site.pageSize;
    return MoSiteSearchPage(
      releases: [for (final i in feed.items) MoSiteRelease.fromItem(site, i)],
      hasMore: size != null && feed.items.length >= size,
    );
  }

  /// 搜索（一页，30 分钟缓存）。取不到但有过期缓存时返回缓存，[error] 带上这次的错误。
  Future<({MoSiteSearchPage value, DateTime fetchedAt, Object? error})> search(String keyword,
      {int page = 1, bool refresh = false}) async {
    final kw = moSiteKeyword(keyword);
    final cache = _cache;
    final key = '$host|$page|$kw';
    final kind = '${site.id}_search';
    final hit = cache == null ? null : await cache.read(kind, key);
    ({MoSiteSearchPage value, DateTime at})? stale;
    if (hit != null) {
      try {
        final j = (jsonDecode(hit.json) as Map).cast<String, Object?>();
        final v = MoSiteSearchPage(
          releases: [for (final r in (j['releases']! as List)) MoSiteRelease.fromJson(site, (r as Map).cast<String, Object?>())],
          hasMore: j['more'] == true,
        );
        if (!refresh && _clock().difference(hit.fetchedAt) < searchTtl) return (value: v, fetchedAt: hit.fetchedAt, error: null);
        stale = (value: v, at: hit.fetchedAt);
      } catch (_) {}
    }
    try {
      final v = parseSearch(await _get(site.searchPath(kw, page: page)));
      final now = _clock();
      await cache?.write(kind, key, jsonEncode({'releases': [for (final r in v.releases) r.toJson()], 'more': v.hasMore}), now);
      return (value: v, fetchedAt: now, error: null);
    } on MoSiteUnavailable catch (e) {
      if (stale != null) return (value: stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    } on MoBangumiDisabled catch (e) {
      if (stale != null) return (value: stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    }
  }

  /// 「这个站 × 这个关键词」的搜索 RSS 地址（站点订阅源用）。
  String rssUrl(String keyword) => '$base${site.searchPath(moSiteKeyword(keyword))}';

  /// 让站点订阅源的拉取也排进这条串行队列（不看找番的联网开关：订阅是用户自己建的）。发完由调用方按结果调
  /// [markOk] / [markFailed]。
  Future<T> slot<T>(Future<T> Function() run) => _enqueue(() {
        _guard(Uri.parse(base).host);
        debugPrint('[MoSite] 订阅源 ${site.id} $host');
        return run();
      });

  void markOk() => _ok();
  void markFailed(String why, {required bool connectivity, int? retryAfter, bool tooMany = false}) =>
      _fail(why, connectivity: connectivity, retryAfter: retryAfter, tooMany: tooMany);
}

/// 资源站站点订阅源的拉取闸门：走 [MoSiteClient] 的串行队列、间隔和冷却，地址里的主机换成设置里的；订阅源自己的
/// 「每个至少 30 分钟」照旧。
class MoSiteFeedGate implements MoFeedSiteGate {
  MoSiteFeedGate(this.site, this._client);
  final MoReleaseSite site;
  final Future<MoSiteClient> Function() _client;
  MoSiteClient? _resolved;

  @override
  bool handles(MoFeed feed) => feed.origin == site.origin;

  @override
  String toString() => 'MoSiteFeedGate(${site.id})';

  @override
  Future<Uri> resolve(MoFeed feed, Uri stored) async {
    final c = _resolved ??= await _client();
    final test = MoReleaseSiteSettings.testBase(site);
    if (test != null) return stored.replace(scheme: test.scheme, host: test.host, port: test.port);
    return stored.replace(scheme: 'https', host: c.host, port: 443);
  }

  /// 「版本来源」里关了这个站：订阅源也不拉（设置 › 网络的说明「关掉的站不再请求」）。
  static final _never = DateTime(9999);

  @override
  DateTime? blockedUntil(MoFeed feed) => MoReleaseSiteSettings.enabled(site) ? _resolved?.coolingUntil : _never;

  @override
  Future<T> run<T>(MoFeed feed, Future<T> Function() fetch) async {
    if (!MoReleaseSiteSettings.enabled(site)) throw const MoFeedException(MoFeedErrorKind.unreachable);
    final c = _resolved ??= await _client();
    try {
      final r = await c.slot(fetch);
      c.markOk();
      return r;
    } on MoSiteUnavailable {
      throw const MoFeedException(MoFeedErrorKind.unreachable);
    } on MoFeedException catch (e) {
      switch (e.kind) {
        case MoFeedErrorKind.unreachable || MoFeedErrorKind.timeout || MoFeedErrorKind.hostNotFound || MoFeedErrorKind.proxy:
          c.markFailed('订阅源 ${e.kind.name}', connectivity: true);
        case MoFeedErrorKind.http when e.status == 429 || (e.status ?? 0) >= 500:
          c.markFailed('订阅源 HTTP ${e.status}', connectivity: false, retryAfter: e.retryAfter?.inSeconds, tooMany: e.status == 429);
        default:
          c.markOk();
      }
      rethrow;
    }
  }
}
