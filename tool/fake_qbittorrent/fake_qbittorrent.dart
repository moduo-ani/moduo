// 假的 qBittorrent WebUI（测试用）。只在本机 127.0.0.1 监听，不连任何
// 真的 qBittorrent。测试里直接 new；实机截图用 `tool/fake_qbittorrent_server.dart`
// 起一个带示例任务的。
//
// 覆盖：4.6（WebAPI 2.9，pause/resume）和 5.0（WebAPI 2.11，stop/start）两套接口名、
// 登录失败和封 IP、会话过期、Referer 检查、增量同步、加停删、分类标签、限速模式、
// 断线（close 再 restart 同一个端口）。5.2 起 `torrents/add` 回 JSON（[addReturnsJson]）。
// 连接诊断和补充 Tracker 用的接口：`server_state` 的连接状态和 DHT 节点数、
// `torrents/trackers`（4.6 / 5.0–5.1 / 5.2 三种状态码写法）、`app/preferences`（只读）、
// `torrents/properties` 的 `is_private`、`torrents/info` 的 `private`（5.0+）、`torrents/addTrackers`。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class FakeQbitRequest {
  FakeQbitRequest(this.method, this.path, this.hadCookie, this.fields);
  final String method;
  final String path;
  final bool hadCookie;
  final Map<String, String> fields;
  @override
  String toString() => '$method $path';
}

class FakeQbittorrent {
  FakeQbittorrent({
    this.appVersion = 'v5.0.2',
    this.apiVersion = '2.11.2',
    this.username = 'admin',
    this.password = 'secret-pass',
    this.banAfter = 5,
    this.cookieName = 'SID',
    this.defaultSavePath = '/downloads/',
    this.passwordCheck,
    this.onShutdown,
    this.addReturnsJson = false,
  });

  /// 5.2 的样子：`torrents/add` 回 JSON，全部失败 409，有地址要下时 202。
  factory FakeQbittorrent.v52({String username = 'admin', String password = 'secret-pass'}) => FakeQbittorrent(
      appVersion: 'v5.2.0', apiVersion: '2.14.0', username: username, password: password, addReturnsJson: true);

  /// `torrents/add` 回 JSON（5.2 起）。
  final bool addReturnsJson;

  /// 收到的种子文件（文件名、内容），测试检查用。
  final uploads = <({String filename, List<int> bytes})>[];

  /// 每次 `torrents/add` 的 `urls` 字段（没有时空串），测试检查用。
  final addedUrls = <String>[];

  // ------------------------------------------------------------------ 诊断用的状态

  /// `server_state.connection_status`：connected / firewalled / disconnected。
  String connectionStatus = 'connected';

  /// `log/main` 的内容（按顺序，编号就是下标）。时间是从 1970 起的秒（和真的一样）。
  final log = <({int time, String message})>[];

  /// `server_state.dht_nodes`。
  int dhtNodes = 312;

  /// 5.1 起的 `last_external_address_v4` / `_v6`（更早的版本不出这两个键）。
  String externalV4 = '';
  String externalV6 = '';

  /// `app/preferences`（只读；摩多不写，[preferenceWrites] 记下任何写的企图）。
  final Map<String, Object?> preferences = {
    'listen_port': 46563,
    'upnp': true,
    'random_port': false,
    'current_network_interface': '',
    'current_interface_address': '',
    'proxy_type': 'None',
    'proxy_ip': '',
    'proxy_port': 8080,
    'proxy_bittorrent': true,
    'proxy_peer_connections': false,
    'dht': true,
    'pex': true,
    'lsd': true,
    'add_trackers_enabled': false,
    'add_trackers': '',
  };
  final preferenceWrites = <Map<String, String>>[];

  /// 磁链加进来以后先停在「找元数据」（state=metaDL，私有标志拿不到）。
  bool magnetMetadataPending = false;

  /// `torrents/properties` 给不给 `is_private`（测「读不到这个字段」）。
  bool propertiesHasPrivate = true;

  /// 上传的种子文件怎么算 hash（测试里换成真的 infohash；默认按文件名）。
  String Function(List<int> bytes)? hashOfUpload;

  /// 上传的种子文件对应的任务名（种子里 info.name）；没设或取不到时用上传的文件名。
  String? Function(List<int> bytes)? nameOfUpload;

  /// `torrents/addTrackers` 的记录（hash、加的地址）。
  final addedTrackers = <({String hash, List<String> urls})>[];

  /// 会改任务状态的请求（暂停、删除、重新校验……），保证做种的测试检查用。
  static const stateChangingPaths = {
    '/api/v2/torrents/stop',
    '/api/v2/torrents/pause',
    '/api/v2/torrents/delete',
    '/api/v2/torrents/recheck',
    '/api/v2/torrents/reannounce',
    '/api/v2/torrents/setLocation',
    '/api/v2/app/setPreferences',
  };

  List<int> get _appVer {
    final m = RegExp(r'(\d+)\.(\d+)').firstMatch(appVersion);
    return m == null ? const [5, 0] : [int.parse(m[1]!), int.parse(m[2]!)];
  }

  bool _atLeast(int major, int minor) {
    final v = _appVer;
    return v[0] > major || (v[0] == major && v[1] >= minor);
  }

  /// 换掉密码比较（假的 qbittorrent.exe 用 ini 里的 PBKDF2 哈希校验）。
  final bool Function(String password)? passwordCheck;

  /// `app/shutdown` 时调用（假的 qbittorrent.exe 收到就退出）。
  final void Function()? onShutdown;

  /// 4.6.7 的样子（WebAPI 2.9.3，暂停 / 继续）。
  factory FakeQbittorrent.v46({String username = 'admin', String password = 'secret-pass'}) =>
      FakeQbittorrent(appVersion: 'v4.6.7', apiVersion: '2.9.3', username: username, password: password);

  final String appVersion;
  final String apiVersion;
  final String username;
  final String password;
  final int banAfter;
  final String cookieName;
  /// 默认保存位置；`app/setPreferences` 里带 save_path 时跟着改（和真的一样）。
  String defaultSavePath;

  bool get _v5 {
    final p = apiVersion.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    return p[0] > 2 || (p[0] == 2 && p[1] >= 11);
  }

  HttpServer? _server;
  int _port = 0;
  final Set<String> _sessions = {};
  int _failures = 0;
  bool _banned = false;
  bool altSpeed = false;

  /// 剩余空间（`server_state.free_space_on_disk`），测试可以改小。
  int freeSpace = 500 * 1024 * 1024 * 1024;
  final Map<String, Map<String, Object?>> torrents = {};
  final Map<String, String> categories = {};
  final List<FakeQbitRequest> requests = [];
  final List<({String hash, bool deleteFiles})> deletions = [];

  int _rid = 0;

  /// 加了的任务过几次同步才看得到（真的下载器答应以后要过一会儿才登记上）。
  int addLag = 0;
  final Map<String, int> _hidden = {};
  Map<String, Map<String, Object?>> _lastSnapshot = {};
  Map<String, Object?> _lastServer = {};
  Timer? _ticker;

  Uri get uri => Uri.parse('http://127.0.0.1:$_port');
  int get port => _port;

  Future<Uri> start({int port = 0}) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port == 0 ? _port : port);
    _port = _server!.port;
    _server!.listen(_handle);
    return uri;
  }

  /// 断线：关掉监听（之后 [start] 会用同一个端口重新起来）。
  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }

  /// 让所有会话过期（下一次请求回 403）。
  void expireSessions() => _sessions.clear();

  /// 下载中的任务每秒往前走一点（实机截图用）。
  void autoProgress({Duration every = const Duration(seconds: 1), double step = 0.01}) {
    _ticker?.cancel();
    _ticker = Timer.periodic(every, (_) {
      for (final t in torrents.values) {
        final state = t['state'];
        if (state == 'downloading' || state == 'forcedDL') {
          final p = min(1.0, (t['progress'] as double) + step);
          t['progress'] = p;
          t['downloaded'] = ((t['size'] as int) * p).round();
          final speed = t['dlspeed'] as int;
          t['eta'] = speed <= 0 ? 8640000 : (((t['size'] as int) * (1 - p)) / speed).round();
          if (p >= 1) setFinished(t['hash'] as String);
        }
      }
    });
  }

  void stopTicker() => _ticker?.cancel();

  String addTorrent(
    String name, {
    String? hash,
    double progress = 0,
    String? state,
    int size = 1288490188,
    String? savePath,
    String category = '',
    List<String> tags = const [],
    int dlspeed = 0,
    int upspeed = 0,
    int? addedOn,
    List<({String name, int size})>? files,
    bool? isPrivate = false,
    List<Map<String, Object?>>? trackers,
  }) {
    final h = hash ?? _hashOf(name);
    // 保存位置不带结尾的分隔符时也是一个文件夹（和真的一样）
    final rawPath = savePath ?? defaultSavePath;
    final path = rawPath.isEmpty || rawPath.endsWith('/') || rawPath.endsWith(r'\') ? rawPath : '$rawPath/';
    final added = addedOn ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // 单文件任务：名字本身带视频扩展名时就是文件名（和真的一样），不再多加 .mkv
    final fileList = files ?? [(name: RegExp(r'\.(mkv|mp4)$', caseSensitive: false).hasMatch(name) ? name : '$name.mkv', size: size)];
    torrents[h] = {
      'hash': h,
      'name': name,
      'state': state ?? (progress >= 1 ? 'stalledUP' : 'downloading'),
      'progress': progress,
      'size': size,
      'downloaded': (size * progress).round(),
      'uploaded': progress >= 1 ? (size * 0.31).round() : 0,
      'dlspeed': dlspeed,
      'upspeed': upspeed,
      'eta': progress >= 1 || dlspeed == 0 ? 8640000 : ((size * (1 - progress)) / dlspeed).round(),
      'save_path': rawPath,
      // 单文件任务的 content_path 是文件本身，多文件的是任务文件夹（和真的一样）。
      'content_path': fileList.length == 1 ? '$path${fileList.single.name}' : '$path$name',
      'category': category,
      'tags': tags.join(', '),
      'added_on': added,
      'completion_on': progress >= 1 ? added + 600 : 0,
      'ratio': progress >= 1 ? 0.31 : 0.0,
      'num_seeds': 12,
      'num_leechs': 3,
      'num_complete': 48,
      'num_incomplete': 9,
      // 第一个正常工作的 Tracker；全部失败时为空串（和真的一样）。
      'tracker': 'http://tracker.example.test/announce',
      // 5.0 起才有；没有元数据时为 null。
      if (_atLeast(5, 0)) 'private': isPrivate,
      '_files': fileList,
      '_private': isPrivate,
      '_trackers': trackers != null
          ? [for (final r in trackers) Map<String, Object?>.of(r)]
          : <Map<String, Object?>>[
            {'url': 'http://tracker.example.test/announce', 'status': 2, 'tier': 0, 'num_peers': 57, 'num_seeds': 48, 'num_leeches': 9, 'num_downloaded': 310, 'msg': ''},
          ],
    };
    return h;
  }

  /// 磁链的元数据到了：状态变成下载中，私有标志拿得到了。
  void metadataArrived(String hash, {bool isPrivate = false}) {
    final t = torrents[hash]!;
    t['state'] = 'downloading';
    t['_private'] = isPrivate;
    if (_atLeast(5, 0)) t['private'] = isPrivate;
  }

  /// 把任务改成下完（做种中）。
  /// 任务下完时调用（假的 qbittorrent.exe 用它在保存位置放一个样片，实跑能看到下完入库）。
  void Function(Map<String, Object?> torrent)? onFinished;

  void setFinished(String hash, {String state = 'stalledUP'}) {
    final t = torrents[hash]!;
    t['progress'] = 1.0;
    t['downloaded'] = t['size'];
    t['state'] = state;
    t['dlspeed'] = 0;
    t['eta'] = 8640000;
    t['completion_on'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // 下完以后做种：给一点上传和分享率，截图里能看到（保证做种的显示）。
    t['uploaded'] = ((t['size'] as int) * 0.82).round();
    t['ratio'] = 0.82;
    t['upspeed'] = 61440;
    onFinished?.call(t);
  }

  static String _hashOf(String name) {
    var h = 0;
    for (final c in name.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h.toRadixString(16).padLeft(8, '0') * 5;
  }

  // ------------------------------------------------------------------

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final path = req.uri.path;
      final body = await _readBody(req);
      final fields = <String, String>{...req.uri.queryParameters, ...body.fields};
      final cookie = req.headers.value('cookie') ?? '';
      final sid = RegExp('$cookieName=([^;]+)').firstMatch(cookie)?[1];
      requests.add(FakeQbitRequest(req.method, path, sid != null, {
        for (final e in fields.entries)
          if (e.key != 'password') e.key: e.value,
      }));

      // 跨站检查：带了 Referer / Origin 就要和 Host 一致（qBittorrent 的做法）。
      final host = req.headers.value('host') ?? '';
      for (final h in ['referer', 'origin']) {
        final v = req.headers.value(h);
        if (v != null && Uri.tryParse(v)?.authority != host) {
          return _send(res, 401, 'Unauthorized');
        }
      }

      if (path == '/api/v2/auth/login') {
        if (_banned) return _send(res, 403, 'Your IP address has been banned after too many failed authentication attempts.');
        final passOk = passwordCheck?.call(fields['password'] ?? '') ?? fields['password'] == password;
        if (fields['username'] == username && passOk) {
          _failures = 0;
          final token = List.generate(32, (_) => Random().nextInt(16).toRadixString(16)).join();
          _sessions.add(token);
          res.headers.add('set-cookie', '$cookieName=$token; HttpOnly; SameSite=Strict; path=/');
          // 5.2 起成功回 204 没有正文、失败回 401（authcontroller.cpp）；之前是 200「Ok.」「Fails.」。
          return _atLeast(5, 2) ? _send(res, 204, '') : _send(res, 200, 'Ok.');
        }
        _failures++;
        if (_failures >= banAfter) _banned = true;
        return _atLeast(5, 2) ? _send(res, 401, 'Unauthorized') : _send(res, 200, 'Fails.');
      }
      if (_banned) return _send(res, 403, 'Forbidden');
      if (sid == null || !_sessions.contains(sid)) return _send(res, 403, 'Forbidden');

      switch (path) {
        case '/api/v2/app/shutdown':
          await _send(res, 200, '');
          onShutdown?.call();
          return;
        case '/api/v2/auth/logout':
          _sessions.remove(sid);
          return _send(res, 200, '');
        case '/api/v2/app/version':
          return _send(res, 200, appVersion);
        case '/api/v2/app/webapiVersion':
          return _send(res, 200, apiVersion);
        case '/api/v2/app/defaultSavePath':
          return _send(res, 200, defaultSavePath);
        case '/api/v2/log/main':
          final after = int.tryParse(fields['last_known_id'] ?? '') ?? -1;
          return _json(res, [
            for (var i = after + 1; i < log.length; i++) {'id': i, 'timestamp': log[i].time, 'type': 1, 'message': log[i].message},
          ]);
        case '/api/v2/sync/maindata':
          return _json(res, _sync(int.tryParse(fields['rid'] ?? '0') ?? 0));
        case '/api/v2/torrents/info':
          return _json(res, [
            for (final t in torrents.values)
              if ((fields['category'] == null || t['category'] == fields['category']) &&
                  (fields['tag'] == null || (t['tags'] as String).split(', ').contains(fields['tag'])))
                _public(t),
          ]);
        case '/api/v2/torrents/trackers':
          final t = torrents[fields['hash']];
          if (t == null) return _send(res, 404, 'Not Found');
          return _json(res, _trackersOf(t));
        case '/api/v2/torrents/properties':
          final t = torrents[fields['hash']];
          if (t == null) return _send(res, 404, 'Not Found');
          return _json(res, {
            'save_path': t['save_path'],
            'total_size': t['size'],
            'seeds': t['num_seeds'],
            'seeds_total': t['num_complete'],
            'peers': t['num_leechs'],
            'peers_total': t['num_incomplete'],
            // 4.6 起有；没有元数据时 qBittorrent 给 false，所以要配合状态看。
            if (propertiesHasPrivate) 'is_private': t['_private'] ?? false,
          });
        case '/api/v2/torrents/addTrackers':
          final t = torrents[fields['hash']];
          if (t == null) return _send(res, 404, 'Not Found');
          final urls = (fields['urls'] ?? '').split('\n').map((u) => u.trim()).where((u) => u.isNotEmpty).toList();
          addedTrackers.add((hash: fields['hash']!, urls: urls));
          final list = t['_trackers'] as List<Map<String, Object?>>;
          final have = {for (final r in list) r['url']};
          final tier = list.isEmpty ? 0 : (list.map((r) => r['tier'] as int).reduce(max) + 1);
          for (final u in urls) {
            if (have.add(u)) {
              list.add({'url': u, 'status': 1, 'tier': tier, 'num_peers': -1, 'num_seeds': -1, 'num_leeches': -1, 'num_downloaded': -1, 'msg': ''});
            }
          }
          return _send(res, 200, '');
        case '/api/v2/app/preferences':
          return _json(res, preferences);
        case '/api/v2/app/setPreferences':
          preferenceWrites.add(Map.of(fields));
          try {
            final save = (jsonDecode(fields['json'] ?? '{}') as Map)['save_path'];
            if (save is String && save.isNotEmpty) {
              defaultSavePath = save.endsWith('/') || save.endsWith(r'\') ? save : '$save/';
            }
          } catch (_) {}
          return _send(res, 200, '');
        case '/api/v2/torrents/files':
          final t = torrents[fields['hash']];
          if (t == null) return _send(res, 404, 'Not Found');
          return _json(res, [
            for (final f in t['_files'] as List<({String name, int size})>)
              {'name': f.name, 'size': f.size, 'progress': t['progress']},
          ]);
        case '/api/v2/torrents/categories':
          return _json(res, {for (final e in categories.entries) e.key: {'name': e.key, 'savePath': e.value}});
        case '/api/v2/torrents/createCategory':
          categories[fields['category'] ?? ''] = fields['savePath'] ?? '';
          return _send(res, 200, '');
        case '/api/v2/torrents/add':
          return _add(res, body, fields);
        case '/api/v2/torrents/delete':
          for (final h in _targets(fields)) {
            torrents.remove(h);
            deletions.add((hash: h, deleteFiles: fields['deleteFiles'] == 'true'));
          }
          return _send(res, 200, '');
        case '/api/v2/torrents/addTags':
        case '/api/v2/torrents/removeTags':
          final add = path.endsWith('addTags');
          final tags = (fields['tags'] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty);
          for (final h in _targets(fields)) {
            final t = torrents[h]!;
            final cur = (t['tags'] as String).split(', ').where((s) => s.isNotEmpty).toList();
            for (final tag in tags) {
              add ? (cur.contains(tag) ? null : cur.add(tag)) : cur.remove(tag);
            }
            t['tags'] = cur.join(', ');
          }
          return _send(res, 200, '');
        case '/api/v2/torrents/setLocation':
          for (final h in _targets(fields)) {
            torrents[h]!['save_path'] = fields['location'];
          }
          return _send(res, 200, '');
        case '/api/v2/torrents/recheck':
          // 文件不见了的：查完是一块都没有，没停着的接着下。
          for (final h in _targets(fields)) {
            final t = torrents[h]!;
            if (t['state'] != 'missingFiles') continue;
            t['progress'] = 0.0;
            t['state'] = 'stalledDL';
          }
          return _send(res, 200, '');
        case '/api/v2/transfer/speedLimitsMode':
          return _send(res, 200, altSpeed ? '1' : '0');
        case '/api/v2/transfer/toggleSpeedLimitsMode':
          altSpeed = !altSpeed;
          return _send(res, 200, '');
      }
      // 停 / 开始：接口名按版本，用错了的回 404（和真的一样）。
      final stopName = _v5 ? '/api/v2/torrents/stop' : '/api/v2/torrents/pause';
      final startName = _v5 ? '/api/v2/torrents/start' : '/api/v2/torrents/resume';
      if (path == stopName || path == startName) {
        final stopping = path == stopName;
        for (final h in _targets(fields)) {
          final t = torrents[h]!;
          // 和真的一样：文件不见了的没查过就开始，又回到不见了。
          if (!stopping && t['state'] == 'missingFiles') continue;
          final done = (t['progress'] as double) >= 1;
          final word = _v5 ? 'stopped' : 'paused';
          t['state'] = stopping ? (done ? '${word}UP' : '${word}DL') : (done ? 'stalledUP' : 'downloading');
          if (stopping) t['dlspeed'] = 0;
        }
        return _send(res, 200, '');
      }
      return _send(res, 404, 'Not Found');
    } catch (e) {
      return _send(res, 500, '$e');
    }
  }

  Iterable<String> _targets(Map<String, String> fields) {
    final hashes = fields['hashes'] ?? '';
    return hashes == 'all' ? torrents.keys.toList() : hashes.split('|').where(torrents.containsKey).toList();
  }

  Map<String, Object?> _public(Map<String, Object?> t) => {
        for (final e in t.entries)
          if (!e.key.startsWith('_')) e.key: e.value,
      };

  Map<String, Object?> _serverState() => {
        'dl_info_speed': torrents.values.fold<int>(0, (a, t) => a + (t['dlspeed'] as int)),
        'up_info_speed': torrents.values.fold<int>(0, (a, t) => a + (t['upspeed'] as int)),
        'use_alt_speed_limits': altSpeed,
        'connection_status': connectionStatus,
        'dht_nodes': dhtNodes,
        'total_peer_connections': torrents.values.fold<int>(0, (a, t) => a + (t['num_seeds'] as int) + (t['num_leechs'] as int)),
        if (_atLeast(5, 1)) 'last_external_address_v4': externalV4,
        if (_atLeast(5, 1)) 'last_external_address_v6': externalV6,
        'free_space_on_disk': freeSpace,
      };

  /// `torrents/trackers` 按版本的写法：前三行固定是 DHT / PeX / LSD；4.6 没有 5、6；
  /// 5.2 起没有 3（改用 `updating`），另有 `endpoints`。
  List<Map<String, Object?>> _trackersOf(Map<String, Object?> t) {
    final priv = t['_private'] == true;
    Map<String, Object?> fixed(String name) => {
          'url': '** [$name] **',
          'status': priv ? 0 : 2,
          'tier': -1,
          'num_peers': priv ? 0 : 5,
          'num_seeds': -1,
          'num_leeches': -1,
          'num_downloaded': -1,
          'msg': priv ? 'This torrent is private' : '',
        };
    final rows = <Map<String, Object?>>[fixed('DHT'), fixed('PeX'), fixed('LSD')];
    for (final r in t['_trackers'] as List<Map<String, Object?>>) {
      final row = Map<String, Object?>.of(r);
      var status = row['status'] as int;
      if (!_atLeast(5, 0) && status > 4) status = 4;
      if (_atLeast(5, 2)) {
        row['updating'] = status == 3;
        if (status == 3) status = 1;
        row['endpoints'] = [
          {'name': '0.0.0.0:${preferences['listen_port']}', 'status': status, 'msg': row['msg']},
        ];
      }
      row['status'] = status;
      rows.add(row);
    }
    return rows;
  }

  Map<String, Object?> _sync(int rid) {
    final now = {
      for (final e in torrents.entries)
        if (!_hidden.containsKey(e.key)) e.key: _public(e.value),
    };
    _hidden.updateAll((_, n) => n - 1);
    _hidden.removeWhere((_, n) => n <= 0);
    final server = _serverState();
    final Map<String, Object?> out;
    if (rid == 0 || rid != _rid) {
      out = {'rid': _rid + 1, 'full_update': true, 'torrents': now, 'server_state': server};
    } else {
      final changed = <String, Object?>{};
      now.forEach((h, t) {
        final before = _lastSnapshot[h];
        if (before == null) {
          changed[h] = t;
        } else {
          final diff = {for (final e in t.entries) if (before[e.key] != e.value) e.key: e.value};
          if (diff.isNotEmpty) changed[h] = diff;
        }
      });
      final removed = [for (final h in _lastSnapshot.keys) if (!now.containsKey(h)) h];
      final serverDiff = {for (final e in server.entries) if (_lastServer[e.key] != e.value) e.key: e.value};
      out = {
        'rid': _rid + 1,
        if (changed.isNotEmpty) 'torrents': changed,
        if (removed.isNotEmpty) 'torrents_removed': removed,
        if (serverDiff.isNotEmpty) 'server_state': serverDiff,
      };
    }
    _rid++;
    _lastSnapshot = {for (final e in now.entries) e.key: Map.of(e.value)};
    _lastServer = Map.of(server);
    return out;
  }

  /// 磁链的名字和 infohash，和真的一样：btih 是 32 位 base32 的也转成 40 位十六进制；`dn=` 没有或者是空的
  /// （动漫花园的就是空的），拿到元数据以前任务名就是 infohash。
  static ({String name, String? hash}) _magnetName(String u) {
    final hex = RegExp(r'btih:([0-9a-fA-F]{40})').firstMatch(u)?[1];
    final b32 = hex != null ? null : RegExp(r'btih:([a-zA-Z2-7]{32})(?![0-9a-zA-Z])').firstMatch(u)?[1];
    final hash = hex?.toLowerCase() ?? (b32 == null ? null : _base32Hex(b32));
    final dn = Uri.splitQueryString(u.substring(u.indexOf('?') + 1))['dn'] ?? '';
    return (name: dn.isNotEmpty ? dn : (hash ?? 'magnet'), hash: hash);
  }

  static String? _base32Hex(String s) {
    const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0, value = 0;
    final out = StringBuffer();
    for (final ch in s.toUpperCase().split('')) {
      final v = abc.indexOf(ch);
      if (v < 0) return null;
      value = (value << 5) | v;
      bits += 5;
      while (bits >= 8) {
        bits -= 8;
        out.write(((value >> bits) & 0xff).toRadixString(16).padLeft(2, '0'));
      }
    }
    return out.length == 40 ? out.toString() : null;
  }

  Future<void> _add(HttpResponse res, _Body body, Map<String, String> fields) {
    final urls = (fields['urls'] ?? '').split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final stoppedKey = _v5 ? 'stopped' : 'paused';
    final stopped = fields[stoppedKey] == 'true';
    final tags = (fields['tags'] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final names = <({String name, String? hash})>[
      for (final u in urls)
        if (u.startsWith('magnet:'))
          _magnetName(u)
        else
          (name: u.split('/').last, hash: null),
      for (final f in body.files)
        (name: nameOfUpload?.call(f.bytes) ?? f.filename.replaceAll('.torrent', ''), hash: hashOfUpload?.call(f.bytes)),
    ];
    uploads.addAll(body.files);
    addedUrls.add(fields['urls'] ?? '');
    if (names.isEmpty || names.any((n) => n.name == 'bad')) {
      if (addReturnsJson) {
        return _jsonStatus(res, 409, {'success_count': 0, 'failure_count': names.length, 'pending_count': 0});
      }
      return _send(res, _v5 ? 415 : 200, 'Fails.');
    }
    final privateFiles = {
      for (final f in body.files)
        f.filename.replaceAll('.torrent', ''): latin1.decode(f.bytes, allowInvalid: true).contains('7:privatei1e'),
    };
    for (final n in names) {
      final magnet = n.hash != null && !privateFiles.containsKey(n.name); // 带 btih 的磁链
      final pending = magnet && magnetMetadataPending;
      final h = addTorrent(
        n.name,
        hash: n.hash,
        savePath: fields['savepath'],
        category: fields['category'] ?? '',
        tags: tags,
        state: pending ? 'metaDL' : (stopped ? (_v5 ? 'stoppedDL' : 'pausedDL') : 'downloading'),
        dlspeed: stopped || pending ? 0 : 2202009,
        isPrivate: pending ? null : (privateFiles[n.name] ?? false),
      );
      torrents[h]!['_sequential'] = fields['sequentialDownload'] == 'true';
      if (addLag > 0) _hidden[h] = addLag;
    }
    if (addReturnsJson) {
      final pending = urls.where((u) => !u.startsWith('magnet:')).length;
      return _jsonStatus(res, pending > 0 ? 202 : 200, {
        'success_count': names.length - pending,
        'failure_count': 0,
        'pending_count': pending,
      });
    }
    return _send(res, 200, 'Ok.');
  }

  Future<void> _jsonStatus(HttpResponse res, int status, Object? data) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }

  Future<void> _send(HttpResponse res, int status, String text) async {
    res.statusCode = status;
    res.headers.contentType = ContentType('text', 'plain', charset: 'utf-8');
    res.write(text);
    await res.close();
  }

  Future<void> _json(HttpResponse res, Object? data) async {
    res.statusCode = 200;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }

  static Future<_Body> _readBody(HttpRequest req) async {
    final bytes = await req.fold<List<int>>([], (a, b) => a..addAll(b));
    final type = req.headers.contentType;
    if (bytes.isEmpty || type == null) return _Body(const {}, const []);
    if (type.mimeType == 'application/x-www-form-urlencoded') {
      return _Body(Uri.splitQueryString(utf8.decode(bytes)), const []);
    }
    if (type.mimeType == 'multipart/form-data') {
      final boundary = type.parameters['boundary']!;
      final text = latin1.decode(bytes);
      final fields = <String, String>{};
      final files = <({String filename, List<int> bytes})>[];
      for (final part in text.split('--$boundary')) {
        final split = part.indexOf('\r\n\r\n');
        if (split < 0) continue;
        final head = part.substring(0, split);
        var content = part.substring(split + 4);
        if (content.endsWith('\r\n')) content = content.substring(0, content.length - 2);
        final name = RegExp(r'name="([^"]*)"').firstMatch(head)?[1];
        final filename = RegExp(r'filename="([^"]*)"').firstMatch(head)?[1];
        if (name == null) continue;
        if (filename != null) {
          files.add((filename: utf8.decode(latin1.encode(filename)), bytes: latin1.encode(content)));
        } else {
          fields[name] = utf8.decode(latin1.encode(content));
        }
      }
      return _Body(fields, files);
    }
    return _Body(const {}, const []);
  }
}

class _Body {
  _Body(this.fields, this.files);
  final Map<String, String> fields;
  final List<({String filename, List<int> bytes})> files;
}
