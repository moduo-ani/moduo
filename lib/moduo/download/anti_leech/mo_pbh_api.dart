import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 摩多在它那边放的保留地址（TEST-NET-1 文档地址）：启动完成后、每次单个解封后补封一次，让它把封禁表整个
/// 重写到下载器里（两个上游缺陷，实测报告 §5.3）。列表和计数里都不显示它。
const moPbhSentinel = '192.0.2.254';

class MoPbhApiException implements Exception {
  const MoPbhApiException(this.status, this.message);

  /// HTTP 状态码；连不上时 0。
  final int status;
  final String message;
  @override
  String toString() => 'MoPbhApiException($status, $message)';
}

/// 一条封禁。
class MoPbhBan {
  const MoPbhBan({
    required this.address,
    this.client = '',
    this.rule = '',
    this.module = '',
    this.description = '',
    this.banAt,
    this.unbanAt,
    this.geo = '',
  });

  final String address;

  /// 对方报的客户端名称；没报时空串（界面写「没有报名称」）。
  final String client;
  final String rule;

  /// 哪个检测项封的（它的模块类名，界面换成「封禁哪些」里那几行的名字）。
  final String module;
  final String description;
  final DateTime? banAt;
  final DateTime? unbanAt;

  /// 归属地（开了「显示地址的归属地」才有）。
  final String geo;

  static DateTime? _time(Object? v) =>
      v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;

  factory MoPbhBan.fromJson(Map<String, Object?> j) {
    final meta = (j['banMetadata'] as Map?)?.cast<String, Object?>() ?? const {};
    final peer = (meta['peer'] as Map?)?.cast<String, Object?>() ?? const {};
    final geo = (j['ipGeoData'] as Map?)?.cast<String, Object?>();
    String geoText = '';
    if (geo != null) {
      final country = ((geo['country'] as Map?)?['name'] ?? '').toString();
      final city = ((geo['city'] as Map?)?['name'] ?? '').toString();
      geoText = [country, city].where((s) => s.isNotEmpty).toSet().join(' ');
    }
    return MoPbhBan(
      address: '${j['address'] ?? ''}',
      client: '${peer['clientName'] ?? ''}'.trim(),
      rule: '${meta['rule'] ?? ''}',
      module: '${meta['context'] ?? ''}',
      description: '${meta['description'] ?? ''}',
      banAt: _time(meta['banAt']),
      unbanAt: _time(meta['unbanAt']),
      geo: geoText,
    );
  }
}

/// 封禁列表的一页。
class MoPbhBanPage {
  const MoPbhBanPage({required this.page, required this.size, required this.total, required this.items});
  final int page;
  final int size;
  final int total;
  final List<MoPbhBan> items;
}

/// 封禁计数（已经减掉哨兵）。
class MoPbhCounts {
  const MoPbhCounts({required this.banned, required this.total});

  /// 现在封着几个地址。
  final int banned;

  /// 累计封过几次。
  final int total;
}

/// 订阅规则（只用 all-in-one 那一条）。
class MoPbhSubRule {
  const MoPbhSubRule({required this.id, required this.enabled, this.lastUpdate, this.count = 0});
  final String id;
  final bool enabled;
  final DateTime? lastUpdate;
  final int count;
}

/// 它的告警。
class MoPbhAlert {
  const MoPbhAlert({required this.id, required this.text});
  final String id;
  final String text;
}

/// 它的接口（实测报告 §5.1）。只连 127.0.0.1，不走代理；每个请求带令牌和 User-Agent。返回的 JSON 容错地读：
/// 缺字段当没有，不抛。
class MoPbhApi {
  MoPbhApi({required this.port, required this.token, HttpClient Function()? client, this.timeout = const Duration(seconds: 8)})
      : _client = (client ?? _direct)();

  final int port;
  final String token;
  final Duration timeout;
  final HttpClient _client;

  static HttpClient _direct() => HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 3);

  void close() => _client.close(force: true);

  Future<Object?> _call(String method, String path, {Object? body}) async {
    final uri = Uri.parse('http://127.0.0.1:$port$path');
    try {
      final req = await _client.openUrl(method, uri).timeout(timeout);
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..set(HttpHeaders.userAgentHeader, 'moduo')
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.acceptLanguageHeader, 'zh-CN');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      final isJson = res.headers.contentType?.subType.contains('json') ?? false;
      Object? j;
      if (isJson) {
        try {
          j = jsonDecode(text);
        } catch (_) {}
      }
      if (res.statusCode >= 400 || j is! Map) {
        final msg = j is Map ? '${j['message'] ?? ''}' : '';
        throw MoPbhApiException(res.statusCode, msg.isEmpty ? 'HTTP ${res.statusCode}' : msg);
      }
      if (j['success'] == false) throw MoPbhApiException(res.statusCode, '${j['message'] ?? ''}');
      return j['data'];
    } on MoPbhApiException {
      rethrow;
    } on TimeoutException {
      throw const MoPbhApiException(0, 'timeout');
    } on SocketException catch (e) {
      throw MoPbhApiException(0, e.osError?.message ?? 'socket');
    } on HttpException catch (e) {
      throw MoPbhApiException(0, e.message);
    }
  }

  static Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
  static List<Object?> _list(Object? v) => v is List ? v : const [];
  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// 运行状态：版本、数据目录（核对是不是摩多起的那一个）。
  Future<({String version, String dataDir})> status() async {
    final d = _map(await _call('GET', '/api/general/status'));
    final p = _map(d['peerbanhelper']);
    return (version: '${p['version'] ?? ''}', dataDir: '${p['data_dir'] ?? ''}');
  }

  /// 摩多用到的几个接口都回 JSON 才算能用（status 比模块注册早约 1 秒，实测报告 §4.1）。
  Future<bool> ready() async {
    try {
      await status();
      await _call('GET', '/api/downloaders');
      await _call('GET', '/api/bans?page=1&pageSize=1');
      await _call('GET', '/api/statistic/counter');
      await _call('GET', '/api/alerts');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<String>> downloaderIds() async =>
      [for (final d in _list(await _call('GET', '/api/downloaders'))) '${_map(d)['id'] ?? ''}'];

  /// 下载器状态：`HEALTHY`、`ERROR` 等，和它报的原话。
  Future<({String status, String message})> downloaderStatus(String id) async {
    final d = _map(await _call('GET', '/api/downloaders/${Uri.encodeComponent(id)}/status'));
    final msg = d['lastStatusMessage'];
    return (status: '${d['lastStatus'] ?? ''}', message: msg is String ? msg : (msg == null ? '' : jsonEncode(msg)));
  }

  /// 计数。「现在封着」是 `bannedIpCounter`（哨兵在列表里就减一）；「累计封过」用封禁历史的条数（存在它的库里，
  /// 重启不丢；`peerBanCounter` 只算这次运行，实测重启后归零），减掉摩多补封哨兵的次数 [sentinelBans]。
  Future<MoPbhCounts> counts({required bool sentinelBanned, int sentinelBans = 0}) async {
    final d = _map(await _call('GET', '/api/statistic/counter'));
    final logs = _map(await _call('GET', '/api/bans/logs?page=1&pageSize=1'));
    final banned = _int(d['bannedIpCounter']) - (sentinelBanned ? 1 : 0);
    final total = _int(logs['total']) - sentinelBans;
    return MoPbhCounts(banned: banned < 0 ? 0 : banned, total: total < 0 ? 0 : total);
  }

  /// 封禁列表的一页（按封禁时间倒序）。哨兵不在结果里，[MoPbhBanPage.total] 也减掉了它。
  Future<MoPbhBanPage> bans({int page = 1, int pageSize = 50, String search = ''}) async {
    final q = 'page=$page&pageSize=$pageSize${search.isEmpty ? '' : '&search=${Uri.encodeQueryComponent(search)}'}';
    final d = _map(await _call('GET', '/api/bans?$q'));
    final all = [for (final r in _list(d['results'])) MoPbhBan.fromJson(_map(r))];
    final items = [for (final b in all) if (b.address != moPbhSentinel) b];
    final total = _int(d['total']) - (all.length - items.length);
    return MoPbhBanPage(page: _int(d['page']), size: _int(d['size']), total: total < 0 ? 0 : total, items: items);
  }

  /// 哨兵在不在列表里。
  Future<bool> sentinelBanned() async {
    final d = _map(await _call('GET', '/api/bans?page=1&pageSize=5&search=${Uri.encodeQueryComponent(moPbhSentinel)}'));
    return _list(d['results']).any((r) => _map(r)['address'] == moPbhSentinel);
  }

  Future<int> ban(List<String> addresses) async => _int(_map(await _call('PUT', '/api/bans', body: addresses))['count']);

  Future<int> unban(List<String> addresses) async => _int(_map(await _call('DELETE', '/api/bans', body: addresses))['count']);

  /// 全部解封（`["*"]`）。
  Future<int> unbanAll() => unban(const ['*']);

  /// 订阅规则 all-in-one。
  Future<MoPbhSubRule?> subRule([String id = 'all-in-one']) async {
    for (final r in _list(await _call('GET', '/api/sub/rules'))) {
      final m = _map(r);
      if ('${m['ruleId']}' != id) continue;
      final t = m['lastUpdate'];
      return MoPbhSubRule(
        id: id,
        enabled: m['enabled'] == true,
        lastUpdate: t is num && t > 0 ? DateTime.fromMillisecondsSinceEpoch(t.toInt()) : null,
        count: _int(m['entCount']),
      );
    }
    return null;
  }

  /// 订阅规则立即更新：联网成功才返回，失败抛（它回 500）。
  Future<void> updateSubRule([String id = 'all-in-one']) => _call('POST', '/api/sub/rule/${Uri.encodeComponent(id)}/update');

  Future<List<MoPbhAlert>> alerts() async => [
        for (final a in _list(await _call('GET', '/api/alerts')))
          if (_map(a) case final m)
            MoPbhAlert(
              id: '${m['id'] ?? m['identifier'] ?? m['title'] ?? ''}',
              text: [m['title'], m['content'] ?? m['description']].where((s) => s != null && '$s'.isNotEmpty).join('：'),
            ),
      ];

  /// 这个检测项现在有没有在运行（自检时核对配置生效了）。
  Future<bool> moduleAvailable(String module) async =>
      (await _call('GET', '/api/general/checkModuleAvailable?module=${Uri.encodeQueryComponent(module)}')) == true;
}
