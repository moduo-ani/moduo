import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 本地假代理（测试和实机用）：HTTP 代理（绝对地址的 GET 和 CONNECT 隧道）和 SOCKS5，
/// 只听 127.0.0.1，不向外发任何请求。
///
/// [hostMap] 把假主机名（比如 `rss.example.test`）指到本机的端口，这样「直连连不上、走代理能通」
/// 能在本机测出来（`.test` 是保留域名，直连一定解析不了）。不在 [hostMap] 里的目标一律拒绝，
/// 所以它也不会被拿去连真实站点。
class FakeProxy {
  FakeProxy({this.hostMap = const {}, this.username, this.password});

  /// 假主机名 → 本机端口。
  final Map<String, int> hostMap;
  final String? username;
  final String? password;

  ServerSocket? _http;
  ServerSocket? _socks;
  int get httpPort => _http!.port;
  int get socksPort => _socks!.port;

  /// 经过代理的目标（`http:host:port` / `connect:host:port` / `socks:host:port`），测试检查用。
  final log = <String>[];

  /// 被拒绝的（认证不对、目标不在 [hostMap] 里）。
  final rejected = <String>[];

  Future<void> start({int httpPort = 0, int socksPort = 0}) async {
    _http = await ServerSocket.bind(InternetAddress.loopbackIPv4, httpPort);
    _socks = await ServerSocket.bind(InternetAddress.loopbackIPv4, socksPort);
    _http!.listen((s) => unawaited(_handleHttp(s)));
    _socks!.listen((s) => unawaited(_handleSocks(s)));
  }

  Future<void> close() async {
    await _http?.close();
    await _socks?.close();
  }

  int? _target(String host) => hostMap[host.toLowerCase()];

  // ------------------------------------------------------------------ HTTP

  Future<void> _handleHttp(Socket client) async {
    final reader = _Reader(client);
    try {
      final head = await reader.readUntil(utf8.encode('\r\n\r\n'));
      final text = latin1.decode(head);
      final lines = text.split('\r\n');
      final parts = lines.first.split(' ');
      if (parts.length < 3) throw const FormatException('bad request line');
      if (username != null) {
        final want = 'Basic ${base64.encode(utf8.encode('$username:${password ?? ''}'))}';
        final got = lines.firstWhere((l) => l.toLowerCase().startsWith('proxy-authorization:'), orElse: () => '');
        if (got.substring(got.indexOf(':') + 1).trim() != want) {
          rejected.add('auth');
          client.add(latin1.encode('HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm="fake"\r\nContent-Length: 0\r\n\r\n'));
          await client.flush();
          client.destroy();
          return;
        }
      }
      if (parts[0] == 'CONNECT') {
        final hp = parts[1];
        final host = hp.substring(0, hp.lastIndexOf(':'));
        final port = _target(host);
        if (port == null) {
          rejected.add('connect:$hp');
          client.add(latin1.encode('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n'));
          await client.flush();
          client.destroy();
          return;
        }
        log.add('connect:$hp');
        final upstream = await Socket.connect(InternetAddress.loopbackIPv4, port);
        client.add(latin1.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
        _pipe(client, reader.rest(), upstream);
        return;
      }
      // 绝对地址的 GET：改写成 origin-form 转给目标。
      final uri = Uri.parse(parts[1]);
      final port = _target(uri.host);
      if (port == null) {
        rejected.add('http:${uri.host}:${uri.port}');
        client.add(latin1.encode('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n'));
        await client.flush();
        client.destroy();
        return;
      }
      log.add('http:${uri.host}:${uri.port}');
      final upstream = await Socket.connect(InternetAddress.loopbackIPv4, port);
      final rewritten = [
        '${parts[0]} ${uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path} ${parts[2]}',
        for (final l in lines.skip(1))
          if (l.isNotEmpty && !l.toLowerCase().startsWith('proxy-')) l,
        '',
        '',
      ].join('\r\n');
      upstream.add(latin1.encode(rewritten));
      _pipe(client, reader.rest(), upstream);
    } catch (_) {
      client.destroy();
    }
  }

  // ------------------------------------------------------------------ SOCKS5

  Future<void> _handleSocks(Socket client) async {
    final reader = _Reader(client);
    try {
      final hello = await reader.read(2);
      if (hello[0] != 5) throw const FormatException('not socks5');
      final methods = await reader.read(hello[1]);
      final needAuth = username != null;
      if (needAuth && !methods.contains(2)) {
        rejected.add('auth');
        client.add([5, 0xFF]);
        await client.flush();
        client.destroy();
        return;
      }
      client.add([5, needAuth ? 2 : 0]);
      if (needAuth) {
        final v = await reader.read(2);
        final u = utf8.decode(await reader.read(v[1]));
        final pl = (await reader.read(1))[0];
        final p = utf8.decode(await reader.read(pl));
        if (u != username || p != (password ?? '')) {
          rejected.add('auth');
          client.add([1, 1]);
          await client.flush();
          client.destroy();
          return;
        }
        client.add([1, 0]);
      }
      final req = await reader.read(4);
      String host;
      switch (req[3]) {
        case 1:
          host = InternetAddress.fromRawAddress(await reader.read(4)).address;
        case 4:
          host = InternetAddress.fromRawAddress(await reader.read(16)).address;
        case 3:
          host = utf8.decode(await reader.read((await reader.read(1))[0]));
        default:
          throw const FormatException('bad atyp');
      }
      final pb = await reader.read(2);
      final p = (pb[0] << 8) | pb[1];
      final port = _target(host);
      if (port == null) {
        rejected.add('socks:$host:$p');
        client.add([5, 4, 0, 1, 0, 0, 0, 0, 0, 0]);
        await client.flush();
        client.destroy();
        return;
      }
      log.add('socks:$host:$p');
      final upstream = await Socket.connect(InternetAddress.loopbackIPv4, port);
      client.add([5, 0, 0, 1, 127, 0, 0, 1, port >> 8, port & 0xFF]);
      _pipe(client, reader.rest(), upstream);
    } catch (_) {
      client.destroy();
    }
  }

  void _pipe(Socket client, Stream<Uint8List> clientRest, Socket upstream) {
    // 一头先断开（比如摩多读到大小上限就不读了）时，往另一头写会报错：接住，不算测试失败。
    unawaited(client.done.then((_) {}, onError: (_) => upstream.destroy()));
    unawaited(upstream.done.then((_) {}, onError: (_) => client.destroy()));
    clientRest.listen(upstream.add, onDone: () => upstream.destroy(), onError: (_) => upstream.destroy());
    upstream.listen(client.add, onDone: () => client.destroy(), onError: (_) => client.destroy());
  }
}

class _Reader {
  _Reader(Socket s) {
    _sub = s.listen((d) {
      if (_rest != null) {
        _rest!.add(d);
      } else {
        _buf.add(d);
        _wait?.complete();
        _wait = null;
      }
    }, onDone: () {
      _done = true;
      _rest?.close();
      _wait?.complete();
      _wait = null;
    }, onError: (Object e) {
      _done = true;
      _wait?.complete();
      _wait = null;
    });
  }

  late final StreamSubscription<Uint8List> _sub;
  final _buf = BytesBuilder(copy: false);
  Completer<void>? _wait;
  bool _done = false;
  StreamController<Uint8List>? _rest;

  Future<void> _more() async {
    if (_done) throw const SocketException('closed');
    _wait = Completer<void>();
    await _wait!.future;
  }

  Future<Uint8List> read(int n) async {
    while (_buf.length < n) {
      await _more();
    }
    final all = _buf.takeBytes();
    if (all.length > n) _buf.add(Uint8List.sublistView(all, n));
    return Uint8List.fromList(Uint8List.sublistView(all, 0, n));
  }

  Future<Uint8List> readUntil(List<int> marker) async {
    while (true) {
      final all = _buf.toBytes();
      for (var i = 0; i + marker.length <= all.length; i++) {
        var ok = true;
        for (var j = 0; j < marker.length; j++) {
          if (all[i + j] != marker[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          _buf.clear();
          if (all.length > i + marker.length) _buf.add(Uint8List.sublistView(all, i + marker.length));
          return Uint8List.sublistView(all, 0, i + marker.length);
        }
      }
      if (all.length > 64 * 1024) throw const FormatException('head too long');
      await _more();
    }
  }

  Stream<Uint8List> rest() {
    final c = StreamController<Uint8List>(onCancel: _sub.cancel);
    _rest = c;
    final left = _buf.takeBytes();
    if (left.isNotEmpty) c.add(left);
    if (_done) c.close();
    return c.stream;
  }
}
