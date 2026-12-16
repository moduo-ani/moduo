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
/// - 串行，两次请求至少隔 [minInterval]；超时 20 秒；回来的内容超过 8 MB 不要；
/// - 网络错误、超时、429、5xx 之后冷却（30 秒起翻倍，最长 30 分钟，429 照 `Retry-After`），冷却里不发；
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
    this.timeout = const Duration(seconds: 20),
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

  /// 测试用：真正发出去的请求数。
  @visibleForTesting
  int requestsSent = 0;

  DateTime? get coolingUntil => _coolingUntil;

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
    final last = _lastSent;
    if (last != null) {
      final wait = minInterval - _clock().difference(last);
      if (wait > Duration.zero) await _delay(wait);
    }
    _lastSent = _clock();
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
      _fail(connectivity: true);
      throw const MoMikanUnavailable('超时', connectivity: true);
    } catch (e) {
      final conn = moIsConnectivityError(e);
      _fail(connectivity: conn);
      debugPrint('[MoMikanClient] 网络错误 ${e.runtimeType}: $e');
      // 界面上只写「网络错误」（类名和原话只进日志，界面上写中文）
      throw MoMikanUnavailable('网络错误', connectivity: conn);
    }
    if (r.statusCode == 404) {
      _ok();
      throw const MoMikanNotFound();
    }
    if (r.statusCode == 429 || r.statusCode >= 500) {
      _fail(connectivity: false, retryAfter: int.tryParse(r.headers['retry-after'] ?? ''));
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

  void _fail({required bool connectivity, int? retryAfter}) {
    _failures++;
    _lastConnectivity = connectivity;
    var wait = const Duration(seconds: 30) * math.pow(2, math.min(_failures - 1, 10)).toInt();
    if (wait > const Duration(minutes: 30)) wait = const Duration(minutes: 30);
    if (retryAfter != null && retryAfter > 0) {
      final asked = Duration(seconds: retryAfter);
      wait = asked > const Duration(minutes: 30) ? const Duration(minutes: 30) : asked;
    }
    _coolingUntil = _clock().add(wait);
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

  /// 一个字幕组的全部发布（「显示更多」，30 分钟缓存）。
  Future<List<MoMikanRow>> expand(int bangumiId, int groupId) async => (await _cached<List<MoMikanRow>>(
        'mikan_expand',
        '$bangumiId|$groupId',
        pageTtl,
        () async => MoMikanParser.expandTable(await _get('/Home/ExpandEpisodeTable?bangumiId=$bangumiId&subtitleGroupId=$groupId&take=65')),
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
        final last = _lastSent;
        if (last != null) {
          final wait = minInterval - _clock().difference(last);
          if (wait > Duration.zero) await _delay(wait);
        }
        _lastSent = _clock();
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
  void markFailed({required bool connectivity, int? retryAfter}) => _fail(connectivity: connectivity, retryAfter: retryAfter);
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
          c.markFailed(connectivity: true);
        case MoFeedErrorKind.http when e.status == 429 || (e.status ?? 0) >= 500:
          c.markFailed(connectivity: false);
        default:
          c.markOk();
      }
      rethrow;
    }
  }
}

/// bangumi-data 的精简快照（随应用打包）：Bangumi 条目 id → 蜜柑番剧 id。
class MoBangumiData {
  MoBangumiData(this._map, {this.generated = ''});

  // 署名（CC BY 4.0）在设置 → 关于摩多的「数据来源」一组。
  static const asset = 'assets/moduo/bangumi_data_mikan.json';

  final Map<int, int> _map;
  final String generated;
  int get length => _map.length;

  int? mikanOf(int bgmId) => _map[bgmId];

  /// 对照表里有的 Bangumi 条目。
  Set<int> get subjects => _map.keys.toSet();

  static MoBangumiData parse(String text) {
    final j = jsonDecode(text) as Map<String, Object?>;
    final m = (j['mikan'] as Map).cast<String, Object?>();
    return MoBangumiData({
      for (final e in m.entries)
        if (int.tryParse(e.key) != null && e.value is List && (e.value as List).isNotEmpty)
          int.parse(e.key): ((e.value as List).first as num).toInt(),
    }, generated: (j['generated'] as String?) ?? '');
  }

  static MoBangumiData? _loaded;
  static Future<MoBangumiData> load() async => _loaded ??= parse(await rootBundle.loadString(asset));
  @visibleForTesting
  static set debugLoaded(MoBangumiData? v) => _loaded = v;
}

/// Bangumi 条目 → 蜜柑番剧 id：先查 bangumi-data，查不到再用蜜柑搜索加番剧页里的
/// bgm.tv 链接反查。结果存进缓存：找到的长期有效，没找到的 6 小时后再试。一次反查最多打开 5 个候选页。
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

  /// 找到时返回蜜柑番剧 id；找不到返回 null。网络问题照常抛出（界面写连不上）。
  Future<int?> mikanIdFor(int bgmId, {required String nameCn, required String name}) async {
    final manual = await manualFor(bgmId);
    if (manual != null) return manual;
    try {
      final fromService = await service?.call(bgmId);
      if (fromService != null) return fromService;
    } catch (_) {
      // 摩多服务连不上：照旧用节选表和搜索。
    }
    final fromData = (await data()).mikanOf(bgmId);
    if (fromData != null) return fromData;
    final hit = await cache?.read('mikan_map', '$bgmId');
    if (hit != null) {
      final j = jsonDecode(hit.json) as Map<String, Object?>;
      final id = (j['mikan'] as num?)?.toInt();
      if (id != null) return id;
      if (_clock().difference(hit.fetchedAt) < negativeTtl) return null;
    }
    var opened = 0;
    final tried = <int>{};
    for (final q in queries(nameCn, name)) {
      final hits = await client.search(q);
      for (final h in hits) {
        if (!tried.add(h.id)) continue;
        if (opened >= maxCandidates) break;
        opened++;
        try {
          final page = (await client.bangumi(h.id)).value;
          if (page.bgmId == bgmId) {
            await cache?.write('mikan_map', '$bgmId', jsonEncode({'mikan': h.id}), _clock());
            return h.id;
          }
        } on MoMikanNotFound {
          continue;
        }
      }
      if (opened >= maxCandidates) break;
    }
    await cache?.write('mikan_map', '$bgmId', jsonEncode({'mikan': null}), _clock());
    return null;
  }
}
