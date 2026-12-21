import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 蜜柑暂时连不上（网络、超时、429、5xx，或者冷却中）。
class MoMikanUnavailable implements Exception {
  const MoMikanUnavailable(this.reason, {this.connectivity = false, this.status});
  final String reason;

  /// 连不上（网络问题或者需要代理），界面上带「网络设置」。
  final bool connectivity;
  final int? status;
  @override
  String toString() => 'MoMikanUnavailable: $reason';
}

/// 蜜柑计划的地址（设置 → 网络可改，官方主域、站方的大陆镜像或自填，只用 https）。
/// 改了以后番剧页、「显示更多」、搜索、种子地址和站点订阅源都跟着走（它们每次请求时读 [host]）。
abstract final class MoMikanSettings {
  static const hostKey = 'moduo_mikan_host';
  static const defaultHost = 'mikanani.me';

  /// 站方的大陆镜像。
  static const mirrorHost = 'mikanime.tv';
  static String _host = defaultHost;
  static String get host => _host;

  /// 设置页听它（改了地址时刷新）。
  static final ValueNotifier<String> changes = ValueNotifier(defaultHost);

  static final _hostRe = RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$');

  /// 「版本来源」里蜜柑计划的开关（设置 › 网络）：默认开。关着时番剧页不去蜜柑计划，订阅源也不拉。
  static const enabledKey = 'moduo_mikan_on';
  static bool _enabled = true;
  static bool get enabled => _enabled;

  static Future<void> setEnabled(bool on) async {
    final p = await SharedPreferences.getInstance();
    if (on) {
      await p.remove(enabledKey);
    } else {
      await p.setBool(enabledKey, false);
    }
    _enabled = on;
  }

  @visibleForTesting
  static set debugEnabled(bool v) => _enabled = v;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _enabled = p.getBool(enabledKey) ?? true;
    final v = p.getString(hostKey)?.trim().toLowerCase() ?? '';
    _host = _hostRe.hasMatch(v) && v.contains('.') ? v : defaultHost;
    changes.value = _host;
  }

  /// 用户填的地址变成主机名：可以只写主机名，也可以写 `https://主机/`；`http://` 和别的协议、带端口或路径以外
  /// 内容认不出的返回 null（界面写「要 https 开头的地址」）。
  static String? parse(String input) {
    var t = input.trim().toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('://')) {
      final u = Uri.tryParse(t);
      if (u == null || u.scheme != 'https' || u.host.isEmpty || u.hasPort || u.userInfo.isNotEmpty) return null;
      if (u.path.isNotEmpty && u.path != '/') return null;
      t = u.host;
    } else if (t.contains('/') || t.contains(':')) {
      return null;
    }
    return _hostRe.hasMatch(t) ? t : null;
  }

  /// 存地址（主机名）。认不出时不存，返回 false。
  static Future<bool> save(String hostOrUrl) async {
    final h = parse(hostOrUrl);
    if (h == null) return false;
    final p = await SharedPreferences.getInstance();
    if (h == defaultHost) {
      await p.remove(hostKey);
    } else {
      await p.setString(hostKey, h);
    }
    _host = h;
    changes.value = h;
    return true;
  }

  /// 测试钩子：测试配置（设了 MODUO_PROFILE）下 `MODUO_TEST_MIKAN_BASE=http://127.0.0.1:端口` 时，
  /// 蜜柑的所有请求（页面、搜索、种子、订阅的 RSS）都发到这里。正式配置里不认。
  static Uri? get testBase {
    if (kIsWeb) return null;
    final env = Platform.environment;
    final v = env['MODUO_TEST_MIKAN_BASE'] ?? '';
    if (v.isEmpty || (env['MODUO_PROFILE'] ?? '').isEmpty) return null;
    return Uri.tryParse(v.endsWith('/') ? v.substring(0, v.length - 1) : v);
  }

  @visibleForTesting
  static set debugHost(String v) {
    _host = v;
    changes.value = v;
  }
}

/// 蜜柑计划的客户端。
///
/// - 全部走 [MoNet]（代理照设置）；地址是 [MoMikanSettings.host]，只用 https；
/// - 串行，两次请求至少隔 [minInterval]；超时 60 秒（站点慢的时候一页要二三十秒）；回来的内容超过 8 MB 不要；
/// - 网络错误、超时、429、5xx 之后冷却（30 秒起翻倍，最长 30 分钟，429 照 `Retry-After`），冷却里不发；用户亲手重试时
///   见 [retryByUser]；
/// - 缓存在 `bgm_cache`：番剧页和「显示更多」30 分钟，搜索 6 小时；取不到时用过期的缓存；
/// - 找番的联网开关关着时不发请求（抛 [MoBangumiDisabled]）。
class MoMikanClient {
  MoMikanClient({
    http.Client Function()? client,
    String Function()? host,
    MoBangumiCache? cache,
    bool Function()? enabled,
    String userAgent = 'Moduo/0 (desktop; open-source anime player)',
    this.minInterval = const Duration(seconds: 1),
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

  final http.Client Function()? _clientOf;
  final String Function()? _hostOf;
  final MoBangumiCache? _cache;
  final bool Function()? _enabled;
  final String _userAgent;
  final Duration minInterval;
  final Duration timeout;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  static const pageTtl = Duration(minutes: 30);

  /// 一个字幕组的完整列表：只用来补早的集，早的集不会变；新的一集从番剧页来。手动刷新时满 [expandRefreshAfter] 的才重取。
  static const expandTtl = Duration(days: 7);
  static const expandRefreshAfter = Duration(days: 1);
  static const expandTake = 65;
  static const searchTtl = Duration(hours: 6);
  static const maxBytes = 8 * 1024 * 1024;

  String get host => _hostOf?.call() ?? MoMikanSettings.host;

  /// 请求的前缀：平常是 `https://<主机>`；测试钩子 [MoMikanSettings.testBase] 时是它。
  String get _base => MoMikanSettings.testBase?.toString() ?? 'https://$host';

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

  Future<String> _get(String pathAndQuery) {
    final c = Completer<String>();
    _queue = _queue.then((_) async {
      try {
        c.complete(await _send(pathAndQuery));
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<String> _send(String pathAndQuery) async {
    if (!(_enabled?.call() ?? true)) throw const MoBangumiDisabled();
    final cooling = _coolingUntil;
    if (cooling != null && _clock().isBefore(cooling)) {
      throw MoMikanUnavailable('冷却中', connectivity: _lastConnectivity);
    }
    await _pace();
    final uri = Uri.parse('$_base$pathAndQuery');
    // 测试时不连真站（MoTestNetGuard）。
    if (MoTestNetGuard.blocks(uri.host)) {
      debugPrint('[MoMikan] 测试环境不连真站：${uri.host}');
      throw const MoMikanUnavailable('测试环境不连真站', connectivity: true);
    }
    final req = http.Request('GET', uri)..headers.addAll({'User-Agent': _userAgent, 'Accept': 'text/html,application/xhtml+xml,*/*'});
    http.Response r;
    try {
      requestsSent++;
      // 只记主机和路径（不记查询：搜索词在那里），排查和数请求用。
      debugPrint('[MoMikan] GET ${uri.host}${uri.path}');
      final client = _clientOf?.call() ?? MoNet.instance.client();
      // 超时管整个请求：以前只包了读响应体，对方迟迟不回响应头时要等到底层自己放弃。
      r = await client.send(req).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      _fail('超时，${timeout.inSeconds} 秒没有取完', connectivity: true);
      throw const MoMikanUnavailable('超时', connectivity: true);
    } catch (e) {
      final conn = moIsConnectivityError(e);
      _fail('网络错误 ${e.runtimeType}: $e', connectivity: conn);
      // 界面上只写「网络错误」（类名和原话只进日志，界面上写中文）
      throw MoMikanUnavailable('网络错误', connectivity: conn);
    }
    if (r.statusCode == 404) {
      _ok();
      throw const MoMikanNotFound();
    }
    if (r.statusCode == 429 || r.statusCode >= 500) {
      _fail('HTTP ${r.statusCode}',
          connectivity: false,
          retryAfter: MoFeedClient.retryAfterOf(r.headers['retry-after'], now: _clock())?.inSeconds,
          tooMany: r.statusCode == 429);
      throw MoMikanUnavailable('HTTP ${r.statusCode}', status: r.statusCode);
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      _ok();
      throw MoMikanUnavailable('HTTP ${r.statusCode}', status: r.statusCode);
    }
    if (r.bodyBytes.length > maxBytes) {
      _ok();
      throw const MoMikanFormatChanged('any', '内容太大');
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
    debugPrint('[MoMikan] 没取到：$why；${wait.inSeconds} 秒内不再自动请求');
  }

  Future<({T value, DateTime fetchedAt, Object? error})> _cached<T>(String kind, String key, Duration ttl,
      Future<T> Function() fetch, Object? Function(T) encode, T Function(Object?) decode, {bool refresh = false}) async {
    final cache = _cache;
    final hit = cache == null ? null : await cache.read(kind, '$host|$key');
    ({T value, DateTime at})? stale;
    if (hit != null) {
      try {
        final v = decode(jsonDecode(hit.json));
        if (!refresh && _clock().difference(hit.fetchedAt) < ttl) return (value: v, fetchedAt: hit.fetchedAt, error: null);
        stale = (value: v, at: hit.fetchedAt);
      } catch (_) {}
    }
    try {
      final v = await fetch();
      final now = _clock();
      await cache?.write(kind, '$host|$key', jsonEncode(encode(v)), now);
      return (value: v, fetchedAt: now, error: null);
    } on MoMikanUnavailable catch (e) {
      if (stale != null) return (value: stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    } on MoBangumiDisabled catch (e) {
      if (stale != null) return (value: stale.value, fetchedAt: stale.at, error: e);
      rethrow;
    }
  }

  /// 番剧页（30 分钟缓存）。
  Future<({MoMikanBangumi value, DateTime fetchedAt, Object? error})> bangumi(int id, {bool refresh = false}) =>
      _cached<MoMikanBangumi>('mikan_page', '$id', pageTtl, () async => MoMikanParser.bangumiPage(id, await _get('/Home/Bangumi/$id')),
          (v) => v.toJson(), (j) => MoMikanBangumi.fromJson((j! as Map).cast<String, Object?>()), refresh: refresh);

  /// 一个字幕组的全部发布（「显示更多」，最多 [expandTake] 条），存着的不到 [maxAge] 就用存着的。
  Future<List<MoMikanRow>> expand(int bangumiId, int groupId, {Duration maxAge = expandTtl}) async => (await _cached<List<MoMikanRow>>(
        'mikan_expand',
        '$bangumiId|$groupId',
        maxAge,
        () async => MoMikanParser.expandTable(await _get('/Home/ExpandEpisodeTable?bangumiId=$bangumiId&subtitleGroupId=$groupId&take=$expandTake')),
        (v) => [for (final r in v) r.toJson()],
        (j) => [for (final r in (j! as List)) MoMikanRow.fromJson((r as Map).cast<String, Object?>())],
      ))
          .value;

  /// 搜番剧（6 小时缓存）。
  Future<List<MoMikanSearchHit>> search(String keyword) async => (await _cached<List<MoMikanSearchHit>>(
        'mikan_search',
        keyword.trim(),
        searchTtl,
        () async => MoMikanParser.search(await _get('/Home/Search?searchstr=${Uri.encodeQueryComponent(keyword.trim())}')),
        (v) => [for (final h in v) {'id': h.id, 'title': h.title}],
        (j) => [for (final h in (j! as List)) MoMikanSearchHit(((h as Map)['id'] as num).toInt(), h['title'] as String)],
      ))
          .value;

  /// 种子文件的完整地址（交给 `MoDownloads.add`，摩多自己取回并核对 infohash）。
  /// 别的资源站的发布本来就是完整地址，原样返回。
  String torrentUrl(String path) => path.startsWith('http://') || path.startsWith('https://') ? path : '$_base$path';

  /// 「这部番 × 这个字幕组」的 RSS 地址（站点订阅源用）。
  String rssUrl(int bangumiId, int groupId) => '$_base/RSS/Bangumi?bangumiId=$bangumiId&subgroupid=$groupId';

  /// 让别的请求（站点订阅源的 RSS）也排进这条串行队列：两次请求至少隔 [minInterval]，冷却里不发
  /// （抛 [MoMikanUnavailable]）。不看找番的联网开关：订阅是用户自己建的，和粘贴的订阅源一样照常拉。
  /// 发完由调用方按结果调 [markOk] / [markFailed]。
  Future<T> slot<T>(Future<T> Function() run) {
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final cooling = _coolingUntil;
        if (cooling != null && _clock().isBefore(cooling)) {
          throw MoMikanUnavailable('冷却中', connectivity: _lastConnectivity);
        }
        await _pace();
        final h = Uri.parse(_base).host;
        if (MoTestNetGuard.blocks(h)) {
          debugPrint('[MoMikan] 测试环境不连真站：$h');
          throw const MoMikanUnavailable('测试环境不连真站', connectivity: true);
        }
        requestsSent++;
        debugPrint('[MoMikan] 订阅源 $host');
        c.complete(await run());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  void markOk() => _ok();
  void markFailed(String why, {required bool connectivity, int? retryAfter, bool tooMany = false}) =>
      _fail(why, connectivity: connectivity, retryAfter: retryAfter, tooMany: tooMany);
}

/// 蜜柑站点订阅源的拉取闸门：走 [MoMikanClient] 的串行队列、间隔和冷却，地址里的主机换成设置里的；
/// 订阅源自己的「每个至少 30 分钟」照旧（两样里更保守的那个说了算）。
class MoMikanFeedGate implements MoFeedSiteGate {
  MoMikanFeedGate(this._client);
  final Future<MoMikanClient> Function() _client;
  MoMikanClient? _resolved;

  static const origin = 'site:mikan';

  @override
  bool handles(MoFeed feed) => feed.origin == origin;

  @override
  Future<Uri> resolve(MoFeed feed, Uri stored) async {
    final c = _resolved ??= await _client();
    final test = MoMikanSettings.testBase;
    if (test != null) return stored.replace(scheme: test.scheme, host: test.host, port: test.port);
    return stored.replace(host: c.host);
  }

  /// 「版本来源」里关了蜜柑计划：订阅源也不拉。
  static final _never = DateTime(9999);

  @override
  DateTime? blockedUntil(MoFeed feed) => MoMikanSettings.enabled ? _resolved?.coolingUntil : _never;

  @override
  Future<T> run<T>(MoFeed feed, Future<T> Function() fetch) async {
    if (!MoMikanSettings.enabled) throw const MoFeedException(MoFeedErrorKind.unreachable);
    final c = _resolved ??= await _client();
    try {
      final r = await c.slot(fetch);
      c.markOk();
      return r;
    } on MoMikanUnavailable {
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

/// bangumi-data 的精简快照（随应用打包）：Bangumi 条目 id → 蜜柑番剧 id。
class MoBangumiData {
  MoBangumiData(this._map, {this.generated = '', Map<int, String> starts = const {}}) : _starts = starts;

  // 署名（CC BY 4.0）在设置 → 关于摩多的「数据来源」一组。
  static const asset = 'assets/moduo/bangumi_data_mikan.json';

  final Map<int, int> _map;

  /// 开播日期（`2026-10-03`）。
  final Map<int, String> _starts;
  final String generated;
  int get length => _map.length;

  int? mikanOf(int bgmId) => _map[bgmId];

  DateTime? startOf(int bgmId) => DateTime.tryParse(_starts[bgmId] ?? '');

  /// 对照表里有的 Bangumi 条目。
  Set<int> get subjects => _map.keys.toSet();

  static MoBangumiData parse(String text) {
    final j = jsonDecode(text) as Map<String, Object?>;
    final m = (j['mikan'] as Map).cast<String, Object?>();
    return MoBangumiData({
      for (final e in m.entries)
        if (int.tryParse(e.key) != null && e.value is List && (e.value as List).isNotEmpty)
          int.parse(e.key): ((e.value as List).first as num).toInt(),
    }, starts: {
      for (final e in m.entries)
        if (int.tryParse(e.key) != null && e.value is List && (e.value as List).length > 1)
          int.parse(e.key): '${(e.value as List)[1]}',
    }, generated: (j['generated'] as String?) ?? '');
  }

  static MoBangumiData? _loaded;
  static Future<MoBangumiData> load() async => _loaded ??= parse(await rootBundle.loadString(asset));
  @visibleForTesting
  static set debugLoaded(MoBangumiData? v) => _loaded = v;
}

/// 蜜柑番剧 id 是怎么来的。
enum MoMikanFrom {
  /// 用户在「搜索蜜柑计划」里选的：不核对。
  manual,

  /// 对照表（摩多服务的条目，或者随应用的节选）：表可能指错，取到番剧页以后要核对（[MoMikanMatcher.isPageOf]）。
  table,

  /// 搜出来的：已经按页里的 bgm.tv 链接核对过。
  search,
}

/// 一个 Bangumi 条目在蜜柑上是哪部。
class MoMikanMatch {
  const MoMikanMatch(this.id, this.from, {this.tableRejected = false});

  /// null：蜜柑上没有。
  final int? id;
  final MoMikanFrom from;

  /// 对照表给的那一页不是这部番，或者蜜柑上取不到，所以改用搜索。
  final bool tableRejected;
}

/// Bangumi 条目 → 蜜柑番剧 id：先查 bangumi-data，查不到再用蜜柑搜索加番剧页里的
/// bgm.tv 链接反查。结果存进缓存：找到的长期有效，没找到的 6 小时后再试。一次反查最多打开 5 个候选页。
///
/// 对照表给的 id 由调用方取页后用 [isPageOf] 核对，不对就 [reject]：改走搜索，并记住这个 id 判错了
/// （[rejectedTtl] 内不再取那一页；表换了 id 马上用新的）。
class MoMikanMatcher {
  MoMikanMatcher({required this.client, required this.data, this.cache, this.service, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final MoMikanClient client;
  final Future<MoBangumiData> Function() data;

  /// 番剧资料来源是摩多服务时：条目里的 `sites.mikan`。排在随应用的节选表前面；
  /// 拿不到（不是摩多服务、连不上、条目里没有）时 null。
  final Future<int?> Function(int bgmId)? service;
  final MoBangumiCache? cache;
  final DateTime Function() _clock;

  static const maxCandidates = 5;
  static const negativeTtl = Duration(hours: 6);

  /// 对照表的一个 id 判错以后记多久。到期重新核对一次，免得蜜柑改好了链接还记着旧的。
  static const rejectedTtl = Duration(days: 7);

  /// 两个条目共用一个蜜柑页时，开播日期最多差多少天（同一季分成两个条目）。差得更多的多半是表把
  /// 第二季指到了第一季的页。
  static const sharedPageMaxDays = 183;

  /// 搜索词：中文名、原名，各自的前 8、6、5、4 个字（蜜柑搜索是连续子串，尾巴不同就搜不到）。
  static List<String> queries(String nameCn, String name) {
    final out = <String>[];
    void add(String s) {
      final t = s.trim();
      if (t.length >= 2 && !out.contains(t)) out.add(t);
    }

    for (final n in [nameCn, name]) {
      add(n);
    }
    for (final n in [nameCn, name]) {
      final runes = n.trim().runes.toList();
      for (final k in const [8, 6, 5, 4]) {
        if (runes.length > k) add(String.fromCharCodes(runes.take(k)));
      }
    }
    return out;
  }

  /// 手动指定的对应（「搜索蜜柑计划」里选的那部）；没有时 null。
  Future<int?> manualFor(int bgmId) async {
    final hit = await cache?.read('mikan_map', '$bgmId');
    if (hit == null) return null;
    final j = jsonDecode(hit.json) as Map<String, Object?>;
    return j['manual'] == true ? (j['mikan'] as num?)?.toInt() : null;
  }

  /// 记住手动指定的对应。手动的不过期，排在 bangumi-data 前面。
  Future<void> pin(int bgmId, int mikanId) async =>
      cache?.write('mikan_map', '$bgmId', jsonEncode({'mikan': mikanId, 'manual': true}), _clock());

  /// 摩多服务的条目里写的蜜柑 id；拿不到时 null（照旧用节选表和搜索）。
  Future<int?> _serviceIdOf(int bgmId) async {
    try {
      return await service?.call(bgmId);
    } catch (_) {
      return null;
    }
  }

  /// 这个条目在蜜柑上是哪部：手动指定的、对照表、存下来的、搜索，按这个顺序。网络问题照常抛出（界面写连不上）。
  Future<MoMikanMatch> match(int bgmId, {required String nameCn, required String name}) async {
    final manual = await manualFor(bgmId);
    if (manual != null) return MoMikanMatch(manual, MoMikanFrom.manual);
    final table = await _serviceIdOf(bgmId) ?? (await data()).mikanOf(bgmId);
    final hit = await cache?.read('mikan_map', '$bgmId');
    final saved = hit == null ? const <String, Object?>{} : jsonDecode(hit.json) as Map<String, Object?>;
    var rejected = false;
    if (table != null) {
      final at = saved['not'] == table ? (saved['not_at'] as num?)?.toInt() : null;
      rejected = at != null && _clock().difference(DateTime.fromMillisecondsSinceEpoch(at)) < rejectedTtl;
      if (!rejected) return MoMikanMatch(table, MoMikanFrom.table);
    }
    if (hit != null) {
      final id = (saved['mikan'] as num?)?.toInt();
      if (id != null || _clock().difference(hit.fetchedAt) < negativeTtl) {
        return MoMikanMatch(id, MoMikanFrom.search, tableRejected: rejected);
      }
    }
    final not = rejected ? (id: table!, at: (saved['not_at']! as num).toInt()) : null;
    return MoMikanMatch(await _search(bgmId, nameCn, name, not: not), MoMikanFrom.search, tableRejected: rejected);
  }

  /// 对照表给的 [tableId] 那一页是不是这个条目的。页上没有 bgm.tv 链接时没法核对，照表的用。
  ///
  /// 链接是别的条目时，只有一种情况还算对：一季在 Bangumi 上分成了两个条目，蜜柑上是同一页。看表里那个条目
  /// 是不是也指向这一页，而且两个条目的开播日期差得不远（[date] 是这个条目自己的，表里没有时用）。
  Future<bool> isPageOf(int bgmId, int tableId, MoMikanBangumi page, {String? date}) async {
    final linked = page.bgmId;
    if (linked == null || linked == bgmId) return true;
    final d = await data();
    if ((d.mikanOf(linked) ?? await _serviceIdOf(linked)) != tableId) return false;
    final a = d.startOf(bgmId) ?? DateTime.tryParse(date ?? ''), b = d.startOf(linked);
    return a == null || b == null || a.difference(b).inDays.abs() <= sharedPageMaxDays;
  }

  /// 对照表给的 [tableId] 不对（或者蜜柑上没有）：改用搜索，搜索时跳过这一页。
  Future<MoMikanMatch> reject(int bgmId, int tableId, {required String nameCn, required String name}) async {
    final id = await _search(bgmId, nameCn, name, not: (id: tableId, at: _clock().millisecondsSinceEpoch));
    return MoMikanMatch(id, MoMikanFrom.search, tableRejected: true);
  }

  /// 搜蜜柑，逐个打开候选页核对，结果存进缓存。[not] 是对照表里判错的 id 和判错的时间，跳过它并一起存下。
  Future<int?> _search(int bgmId, String nameCn, String name, {({int id, int at})? not}) async {
    Future<void> save(int? id) async => cache?.write('mikan_map', '$bgmId',
        jsonEncode({'mikan': id, if (not != null) ...{'not': not.id, 'not_at': not.at}}), _clock());
    var opened = 0;
    final tried = <int>{if (not != null) not.id};
    for (final q in queries(nameCn, name)) {
      final hits = await client.search(q);
      for (final h in hits) {
        if (!tried.add(h.id)) continue;
        if (opened >= maxCandidates) break;
        opened++;
        try {
          final page = (await client.bangumi(h.id)).value;
          if (page.bgmId == bgmId) {
            await save(h.id);
            return h.id;
          }
        } on MoMikanNotFound {
          continue;
        }
      }
      if (opened >= maxCandidates) break;
    }
    await save(null);
    return null;
  }
}
