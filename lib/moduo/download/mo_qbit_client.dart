import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_inbound.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';

/// 连 qBittorrent 出错的种类。
enum MoQbitErrorKind {
  /// 连不上（地址不对、机器没开、超时）。
  unreachable,

  /// 用户名或密码不对。
  authFailed,

  /// 失败太多次，qBittorrent 暂时封了这台电脑的 IP。
  banned,

  /// qBittorrent 拒绝了这次操作（参数不对、种子文件坏了）。
  rejected,

  /// 版本太老（WebAPI 2.9 以前）。
  tooOld,
}

class MoQbitException implements Exception {
  const MoQbitException(this.kind, [this.detail = '']);
  final MoQbitErrorKind kind;

  /// 给日志看的细节；不含密码和 Cookie。
  final String detail;

  @override
  String toString() => 'MoQbitException(${kind.name}${detail.isEmpty ? '' : ': $detail'})';
}

/// qBittorrent WebUI API v2 客户端。
///
/// - 登录拿到的会话 Cookie 只放在内存里；密码每次登录时从 [password] 取，不缓存。
/// - 每个请求带 `Referer`（qBittorrent 的跨站检查要求和 Host 一致）。
/// - 会话过期（403）时重新登录一次再试；登录失败不自动重试，免得被封 IP。
/// - 5.0（WebAPI 2.11）起暂停 / 继续叫停止 / 开始，按版本选接口名。
/// - 日志和异常里不出现密码和 Cookie。
class MoQbitClient {
  MoQbitClient({
    required Uri baseUrl,
    required this.username,
    required this.password,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 10),
  })  : baseUrl = _normalize(baseUrl),
        _http = httpClient ?? directClient();

  /// 连 WebUI 用的客户端：**一律直连，不走任何代理**。底座的 `NipaHttpOverrides`
  /// 会给每个 `HttpClient` 装上系统代理或播放器代理，局域网里的 WebUI 被送进代理就可能连不上
  /// 或者绕远路；摩多自己的代理设置（`MoNet`）也不管 qBittorrent。自签名证书的信任规则照旧。
  static http.Client directClient() {
    final c = HttpClient()..findProxy = (_) => 'DIRECT';
    return IOClient(c);
  }

  final Uri baseUrl;
  final String username;
  final Future<String> Function() password;
  final Duration timeout;
  final http.Client _http;

  /// 会话 Cookie（`SID=…`，5.x 可能是别的名字），只在内存里。
  String? _cookie;
  MoQbitVersion? _version;
  Future<void>? _loggingIn;

  MoQbitVersion? get version => _version;
  bool get hasSession => _cookie != null;

  static Uri _normalize(Uri u) {
    var path = u.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return u.replace(path: path, query: null, fragment: null);
  }

  /// 地址是不是明文 http（设置里要加一行提示）。
  bool get plaintext => baseUrl.scheme == 'http';

  Uri _api(String path, [Map<String, String>? query]) =>
      baseUrl.replace(path: '${baseUrl.path}/api/v2/$path', queryParameters: query);

  Map<String, String> get _headers => {
        'Referer': '${baseUrl.origin}/',
        if (_cookie != null) 'Cookie': _cookie!,
      };

  // ------------------------------------------------------------------
  // 会话
  // ------------------------------------------------------------------

  /// 登录并读版本。成功返回版本；失败抛 [MoQbitException]。
  Future<MoQbitVersion> connect() async {
    await login();
    final app = (await _send('GET', 'app/version')).body.trim();
    final api = (await _send('GET', 'app/webapiVersion')).body.trim();
    final v = MoQbitVersion(app: app, api: api);
    if (v.tooOld) throw MoQbitException(MoQbitErrorKind.tooOld, app);
    _version = v;
    return v;
  }

  /// 登录。用户名空着时不登录（qBittorrent 设了本机 / 白名单跳过认证）。
  Future<void> login() {
    final pending = _loggingIn ??= _login();
    return pending.whenComplete(() {
      if (identical(_loggingIn, pending)) _loggingIn = null;
    });
  }

  Future<void> _login() async {
    _cookie = null;
    if (username.isEmpty) return;
    final http.Response r;
    try {
      r = await _http
          .post(_api('auth/login'),
              headers: {'Referer': '${baseUrl.origin}/', 'Origin': baseUrl.origin},
              body: {'username': username, 'password': await password()})
          .timeout(timeout);
    } on TimeoutException {
      throw const MoQbitException(MoQbitErrorKind.unreachable, 'timeout');
    } on SocketException catch (e) {
      throw MoQbitException(MoQbitErrorKind.unreachable, e.osError?.message ?? 'socket');
    } on http.ClientException catch (e) {
      throw MoQbitException(MoQbitErrorKind.unreachable, e.message);
    } on HandshakeException {
      throw const MoQbitException(MoQbitErrorKind.unreachable, 'tls');
    }
    if (r.statusCode == 403) throw const MoQbitException(MoQbitErrorKind.banned);
    if (r.statusCode == 401 || r.body.trim() == 'Fails.') {
      throw const MoQbitException(MoQbitErrorKind.authFailed);
    }
    // 5.2 起登录成功回 204、没有正文（失败回 401）；之前回 200「Ok.」。两种都认（实测 5.3.0 nox 时发现）。
    if (r.statusCode != 200 && r.statusCode != 204) {
      throw MoQbitException(MoQbitErrorKind.rejected, 'login ${r.statusCode}');
    }
    final cookie = _sessionCookie(r.headers['set-cookie']);
    if (cookie == null) throw const MoQbitException(MoQbitErrorKind.authFailed, 'no session');
    _cookie = cookie;
  }

  /// 从 `Set-Cookie` 里取出会话 Cookie（`name=value`），属性丢掉。
  static String? _sessionCookie(String? header) {
    if (header == null || header.isEmpty) return null;
    // 多个 Cookie 被 http 包用逗号接在一起；Expires 里也有逗号，按「, 名字=」切。
    final parts = header.split(RegExp(r',(?=\s*[A-Za-z0-9_\-]+=)'));
    final pairs = <String>[];
    for (final p in parts) {
      final first = p.split(';').first.trim();
      if (first.contains('=') && !first.endsWith('=')) pairs.add(first);
    }
    return pairs.isEmpty ? null : pairs.join('; ');
  }

  Future<void> logout() async {
    if (_cookie == null) return;
    try {
      await _http.post(_api('auth/logout'), headers: _headers).timeout(timeout);
    } catch (_) {}
    _cookie = null;
  }

  void close() => _http.close();

  // ------------------------------------------------------------------
  // 请求
  // ------------------------------------------------------------------

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, String>? form,
    http.MultipartRequest Function(Uri uri)? multipart,
    bool retried = false,
  }) async {
    final uri = _api(path, query);
    final http.Response r;
    try {
      if (multipart != null) {
        final req = multipart(uri)..headers.addAll(_headers);
        r = await http.Response.fromStream(await _http.send(req).timeout(timeout));
      } else if (method == 'GET') {
        r = await _http.get(uri, headers: _headers).timeout(timeout);
      } else {
        r = await _http.post(uri, headers: _headers, body: form ?? const <String, String>{}).timeout(timeout);
      }
    } on TimeoutException {
      throw const MoQbitException(MoQbitErrorKind.unreachable, 'timeout');
    } on SocketException catch (e) {
      throw MoQbitException(MoQbitErrorKind.unreachable, e.osError?.message ?? 'socket');
    } on http.ClientException catch (e) {
      throw MoQbitException(MoQbitErrorKind.unreachable, e.message);
    } on HandshakeException {
      throw const MoQbitException(MoQbitErrorKind.unreachable, 'tls');
    }
    if (r.statusCode == 403) {
      // 会话过期或没登录：重新登录一次。
      if (retried) throw const MoQbitException(MoQbitErrorKind.authFailed, 'forbidden');
      await login();
      return _send(method, path, query: query, form: form, multipart: multipart, retried: true);
    }
    if (r.statusCode >= 400) {
      throw MoQbitException(MoQbitErrorKind.rejected, '$path ${r.statusCode}');
    }
    return r;
  }

  Object? _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));

  Future<MoQbitVersion> _ensureVersion() async => _version ?? await connect();

  // ------------------------------------------------------------------
  // 读
  // ------------------------------------------------------------------

  /// 增量同步：[rid] 是上一次返回的；第一次传 0 拿全量。
  Future<Map<String, Object?>> syncMainData(int rid) async {
    final r = await _send('GET', 'sync/maindata', query: {'rid': '$rid'});
    return (_json(r) as Map).cast<String, Object?>();
  }

  Future<List<MoQbitTorrent>> torrents({String? category, String? tag}) async {
    final r = await _send('GET', 'torrents/info', query: {
      if (category != null) 'category': category,
      if (tag != null) 'tag': tag,
    });
    return [
      for (final t in (_json(r) as List).cast<Map>())
        MoQbitTorrent.fromJson((t['hash'] as String?) ?? '', t.cast<String, Object?>()),
    ];
  }

  Future<List<MoQbitFile>> files(String hash) async {
    final r = await _send('GET', 'torrents/files', query: {'hash': hash});
    return [
      for (final f in (_json(r) as List).cast<Map>())
        MoQbitFile(
          name: (f['name'] as String?) ?? '',
          size: (f['size'] as num?)?.toInt() ?? 0,
          progress: (f['progress'] as num?)?.toDouble() ?? 0,
        ),
    ];
  }

  /// qBittorrent 的默认保存路径（它那台机器上的路径）。
  Future<String> defaultSavePath() async => (await _send('GET', 'app/defaultSavePath')).body.trim();

  /// 分类：名字 → 保存路径。
  Future<Map<String, String>> categories() async {
    final r = await _send('GET', 'torrents/categories');
    final m = (_json(r) as Map).cast<String, Object?>();
    return {
      for (final e in m.entries)
        e.key: e.value is Map ? (((e.value as Map)['savePath'] as String?) ?? '') : '',
    };
  }

  /// qBittorrent 的设置（诊断用，只读）。
  Future<Map<String, Object?>> preferences() async {
    final j = _json(await _send('GET', 'app/preferences'));
    return j is Map ? j.cast<String, Object?>() : const {};
  }

  /// 下载器列出来的网卡（`app/networkInterfaceList`，文档没写、5.3.0 源码和实测都有）：`(name, value)`，
  /// 界面显示 name、存 value。
  Future<List<({String name, String value})>> networkInterfaces() async {
    final j = _json(await _send('GET', 'app/networkInterfaceList'));
    if (j is! List) return const [];
    return [
      for (final e in j)
        if (e is Map && e['value'] is String) (name: '${e['name'] ?? e['value']}', value: e['value'] as String),
    ];
  }

  /// 一块网卡的地址（`app/networkInterfaceAddressList?iface=`；iface 为空时是全部地址）。
  Future<List<String>> interfaceAddresses(String iface) async {
    final j = _json(await _send('GET', 'app/networkInterfaceAddressList', query: {'iface': iface}));
    return j is List ? [for (final a in j) if (a is String) a] : const [];
  }

  /// 改下载器的设置：摩多专用那一份的补漏，和设置 → 下载器 / 速度 / 连接（`MoQbitPrefs`）。
  /// 诊断、下载页不调。
  Future<void> setPreferences(Map<String, Object?> values) =>
      _send('POST', 'app/setPreferences', form: {'json': jsonEncode(values)});

  /// 一个任务的 Tracker（前三行是 DHT / PeX / LSD）。
  Future<List<MoQbitTracker>> trackers(String hash) async {
    final j = _json(await _send('GET', 'torrents/trackers', query: {'hash': hash}));
    if (j is! List) return const [];
    return [for (final r in j) if (r is Map) MoQbitTracker.fromJson(r.cast<String, Object?>())];
  }

  /// 一个任务的属性（4.6 起有 `is_private`）。
  Future<Map<String, Object?>> properties(String hash) async {
    final j = _json(await _send('GET', 'torrents/properties', query: {'hash': hash}));
    return j is Map ? j.cast<String, Object?>() : const {};
  }

  /// 下载器的日志里 [lastKnownId] 之后的（-1 是全部；它最多留两万条，只在内存里，重启后从头编号）。
  Future<List<MoQbitLogEntry>> logAfter(int lastKnownId) async {
    final j = _json(await _send('GET', 'log/main', query: {'last_known_id': '$lastKnownId'}));
    if (j is! List) return const [];
    return [for (final r in j) if (r is Map) MoQbitLogEntry.fromJson(r.cast<String, Object?>())];
  }

  /// 给一个任务**追加** Tracker（不删原有的）。私有种子要由调用方先排除。
  Future<void> addTrackers(String hash, List<String> urls) async {
    if (urls.isEmpty) return;
    await _send('POST', 'torrents/addTrackers', form: {'hash': hash, 'urls': urls.join('\n')});
  }

  /// 限速模式开着没有。
  Future<bool> speedLimitsMode() async => (await _send('GET', 'transfer/speedLimitsMode')).body.trim() == '1';

  // ------------------------------------------------------------------
  // 写
  // ------------------------------------------------------------------

  /// 加任务：[urls] 是磁链或 http 种子地址（每行一个），或者给 [torrent] 文件内容。
  Future<void> add({
    List<String> urls = const [],
    ({String name, List<int> bytes})? torrent,
    String? savePath,
    String? category,
    List<String> tags = const [],
    bool stopped = false,
    bool sequential = false,
  }) async {
    if (urls.isEmpty && torrent == null) {
      throw const MoQbitException(MoQbitErrorKind.rejected, 'nothing to add');
    }
    final v = await _ensureVersion();
    final r = await _send('POST', 'torrents/add', multipart: (uri) {
      final req = http.MultipartRequest('POST', uri);
      if (urls.isNotEmpty) req.fields['urls'] = urls.join('\n');
      if (savePath != null && savePath.isNotEmpty) req.fields['savepath'] = savePath;
      if (category != null && category.isNotEmpty) req.fields['category'] = category;
      if (tags.isNotEmpty) req.fields['tags'] = tags.join(',');
      if (stopped) req.fields[v.usesStopStart ? 'stopped' : 'paused'] = 'true';
      if (sequential) {
        req.fields['sequentialDownload'] = 'true';
        req.fields['firstLastPiecePrio'] = 'true';
      }
      if (torrent != null) {
        req.files.add(http.MultipartFile.fromBytes('torrents', torrent.bytes, filename: torrent.name));
      }
      return req;
    });
    if (!addAccepted(r.statusCode, r.body)) throw const MoQbitException(MoQbitErrorKind.rejected, 'add');
  }

  /// `torrents/add` 的回复算不算加上了。4.6 / 5.0 回文字（`Ok.` / `Fails.`）；
  /// 5.2 起回 JSON（`success_count`、`failure_count`、`pending_count`），全部失败时 409
  /// （[_send] 已经按 4xx 抛了），还在下种子时 202。
  static bool addAccepted(int status, String body) {
    final text = body.trim();
    if (text == 'Fails.') return false;
    if (text.startsWith('{')) {
      try {
        final j = jsonDecode(text);
        if (j is Map) {
          int n(String k) => (j[k] as num?)?.toInt() ?? 0;
          if (n('failure_count') > 0 && n('success_count') == 0 && n('pending_count') == 0) return false;
        }
      } on FormatException {
        // 不是 JSON：按状态码算。
      }
    }
    return status >= 200 && status < 300;
  }

  String _hashes(List<String> hashes) => hashes.join('|');

  Future<void> stop(List<String> hashes) async {
    final v = await _ensureVersion();
    await _send('POST', v.usesStopStart ? 'torrents/stop' : 'torrents/pause', form: {'hashes': _hashes(hashes)});
  }

  Future<void> start(List<String> hashes) async {
    final v = await _ensureVersion();
    await _send('POST', v.usesStopStart ? 'torrents/start' : 'torrents/resume', form: {'hashes': _hashes(hashes)});
  }

  /// 重新检查硬盘上的文件，缺的算没下。文件不见了的任务（`missingFiles`）只有先查过才能再下：直接 [start] 时它拿存着的进度去对，
  /// 对不上，又退回 `missingFiles`。
  Future<void> recheck(List<String> hashes) => _send('POST', 'torrents/recheck', form: {'hashes': _hashes(hashes)});

  /// 删除任务；[deleteFiles] 为 true 时连 qBittorrent 那台机器上的文件一起删。
  Future<void> delete(List<String> hashes, {required bool deleteFiles}) =>
      _send('POST', 'torrents/delete', form: {'hashes': _hashes(hashes), 'deleteFiles': '$deleteFiles'});

  Future<void> addTags(List<String> hashes, List<String> tags) =>
      _send('POST', 'torrents/addTags', form: {'hashes': _hashes(hashes), 'tags': tags.join(',')});

  Future<void> removeTags(List<String> hashes, List<String> tags) =>
      _send('POST', 'torrents/removeTags', form: {'hashes': _hashes(hashes), 'tags': tags.join(',')});

  Future<void> createCategory(String name, {String savePath = ''}) =>
      _send('POST', 'torrents/createCategory', form: {'category': name, 'savePath': savePath});

  Future<void> setLocation(List<String> hashes, String location) =>
      _send('POST', 'torrents/setLocation', form: {'hashes': _hashes(hashes), 'location': location});

  /// 让 qBittorrent 退出（托管模式「一起退出」，比结束进程稳：它会正常保存）。
  Future<void> shutdownApp() => _send('POST', 'app/shutdown');

  /// 生成一个新的 API Key（qBittorrent 5.3 起只有一个），给反吸血用；摩多自己照旧用账号密码。
  Future<String> rotateApiKey() async {
    final j = _json(await _send('POST', 'app/rotateAPIKey'));
    final key = j is Map ? '${j['apiKey'] ?? ''}' : '';
    if (!key.startsWith('qbt_')) throw const MoQbitException(MoQbitErrorKind.rejected, 'rotateAPIKey');
    return key;
  }

  /// 切换限速模式（qBittorrent 的备用速度）。
  Future<void> toggleSpeedLimitsMode() => _send('POST', 'transfer/toggleSpeedLimitsMode');
}
