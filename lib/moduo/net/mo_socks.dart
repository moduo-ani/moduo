import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// SOCKS5 出错（代理拒绝、认证失败、代理连不上目标）。消息里不带用户名和密码。
class MoSocksException implements Exception {
  const MoSocksException(this.message, {this.code});
  final String message;

  /// 代理回的 REP 字段（1 一般失败、2 规则不允许、3 网络不可达、4 主机不可达、5 拒绝连接、
  /// 6 TTL 过期、7 不支持的命令、8 不支持的地址类型）；握手阶段的错误为 null。
  final int? code;

  /// 是不是「代理连不上目标」那一类（网络问题），而不是代理本身的问题（认证、协议）。
  bool get targetUnreachable => code != null && code! >= 3 && code! <= 6;

  @override
  String toString() => 'MoSocksException: $message${code == null ? '' : ' ($code)'}';
}

/// 选了「手动填写」但主机或端口没填全：不直连，按代理的问题报。
class MoProxyNotReady extends MoSocksException {
  const MoProxyNotReady() : super('手动代理的主机和端口没填全');
}

/// 经 SOCKS5 代理连 [targetHost]:[targetPort]，给 `HttpClient.connectionFactory` 用。
///
/// 主机名原样交给代理解析（ATYP 3），不在本机查 DNS，可以避开本地的 DNS 污染。[secure] 时在
/// 握手之后套 TLS（证书按 [targetHost] 校验），返回 `SecureSocket`；否则返回一个包好的普通
/// socket（握手的字节已经读掉）。dart:io 本身不支持 SOCKS。
Future<ConnectionTask<Socket>> moSocksConnect({
  required String proxyHost,
  required int proxyPort,
  required String targetHost,
  required int targetPort,
  String? username,
  String? password,
  bool secure = false,
  SecurityContext? context,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final task = await Socket.startConnect(proxyHost, proxyPort);
  final future = task.socket.then((socket) async {
    try {
      final reader = _MoByteReader(socket);
      await _handshake(socket, reader, targetHost, targetPort, username, password).timeout(timeout);
      if (secure) {
        reader.detach();
        return await SecureSocket.secure(socket, host: targetHost, context: context);
      }
      return _MoSocksSocket(socket, reader.takeRest()) as Socket;
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  });
  return ConnectionTask.fromSocket(future, task.cancel);
}

Future<void> _handshake(
    Socket socket, _MoByteReader reader, String host, int port, String? username, String? password) async {
  final auth = username != null && username.isNotEmpty;
  socket.add(auth ? const [5, 2, 0, 2] : const [5, 1, 0]);
  final hello = await reader.read(2);
  if (hello[0] != 5) throw const MoSocksException('不是 SOCKS5 代理');
  final method = hello[1];
  if (method == 0xFF) throw const MoSocksException('代理不接受这种认证方式（可能要用户名和密码）');
  if (method == 2) {
    if (!auth) throw const MoSocksException('代理要用户名和密码');
    final u = utf8.encode(username);
    final p = utf8.encode(password ?? '');
    if (u.length > 255 || p.length > 255) throw const MoSocksException('用户名或密码太长');
    socket.add([1, u.length, ...u, p.length, ...p]);
    final r = await reader.read(2);
    if (r[1] != 0) throw const MoSocksException('代理的用户名或密码不对');
  } else if (method != 0) {
    throw const MoSocksException('代理要的认证方式不认识');
  }
  final ip = InternetAddress.tryParse(host);
  final List<int> address;
  if (ip != null && ip.type == InternetAddressType.IPv4) {
    address = [1, ...ip.rawAddress];
  } else if (ip != null && ip.type == InternetAddressType.IPv6) {
    address = [4, ...ip.rawAddress];
  } else {
    final h = utf8.encode(host);
    if (h.length > 255) throw const MoSocksException('主机名太长');
    address = [3, h.length, ...h];
  }
  socket.add([5, 1, 0, ...address, port >> 8, port & 0xFF]);
  final head = await reader.read(4);
  if (head[0] != 5) throw const MoSocksException('代理的回复不对');
  if (head[1] != 0) throw MoSocksException('代理连不上目标', code: head[1]);
  switch (head[3]) {
    case 1:
      await reader.read(4 + 2);
    case 4:
      await reader.read(16 + 2);
    case 3:
      final len = (await reader.read(1))[0];
      await reader.read(len + 2);
    default:
      throw const MoSocksException('代理的回复不对');
  }
}

/// 从 socket 里按字节数读握手回复；握手之后剩下的数据交给包好的 socket。
class _MoByteReader {
  _MoByteReader(Socket socket) {
    _sub = socket.listen(_onData, onError: _onError, onDone: _onDone);
  }

  late final StreamSubscription<Uint8List> _sub;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  Completer<void>? _waiting;
  Object? _error;
  bool _done = false;
  StreamController<Uint8List>? _rest;

  void _onData(Uint8List data) {
    final rest = _rest;
    if (rest != null) {
      rest.add(data);
      return;
    }
    _buffer.add(data);
    _waiting?.complete();
    _waiting = null;
  }

  void _onError(Object e, StackTrace st) {
    final rest = _rest;
    if (rest != null) {
      rest.addError(e, st);
      return;
    }
    _error = e;
    _waiting?.complete();
    _waiting = null;
  }

  void _onDone() {
    final rest = _rest;
    if (rest != null) {
      unawaited(rest.close());
      return;
    }
    _done = true;
    _waiting?.complete();
    _waiting = null;
  }

  Future<Uint8List> read(int n) async {
    while (_buffer.length < n) {
      if (_error != null) throw _error!;
      if (_done) throw const MoSocksException('代理断开了连接');
      _waiting = Completer<void>();
      await _waiting!.future;
    }
    final all = _buffer.takeBytes();
    final out = Uint8List.sublistView(all, 0, n);
    if (all.length > n) _buffer.add(Uint8List.sublistView(all, n));
    return Uint8List.fromList(out);
  }

  /// 要套 TLS 了：不再读（`SecureSocket.secure` 会把底层 socket 拿走）。
  void detach() => _sub.pause();

  /// 握手之后的数据流（包好的 socket 用）。
  Stream<Uint8List> takeRest() {
    final c = StreamController<Uint8List>(
      onPause: _sub.pause,
      onResume: _sub.resume,
      onCancel: _sub.cancel,
    );
    _rest = c;
    final left = _buffer.takeBytes();
    if (left.isNotEmpty) c.add(left);
    if (_done) unawaited(c.close());
    return c.stream;
  }
}

/// 握手之后的普通 socket：读的是握手剩下的流，写直接转给底层 socket。
class _MoSocksSocket extends Stream<Uint8List> implements Socket {
  _MoSocksSocket(this._inner, this._stream);
  final Socket _inner;
  final Stream<Uint8List> _stream;

  @override
  StreamSubscription<Uint8List> listen(void Function(Uint8List event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;
  @override
  void add(List<int> data) => _inner.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);
  @override
  Future addStream(Stream<List<int>> stream) => _inner.addStream(stream);
  @override
  Future close() => _inner.close();
  @override
  Future get done => _inner.done;
  @override
  Future flush() => _inner.flush();
  @override
  void write(Object? object) => _inner.write(object);
  @override
  void writeAll(Iterable objects, [String separator = '']) => _inner.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _inner.writeln(object);
  @override
  InternetAddress get address => _inner.address;
  @override
  int get port => _inner.port;
  @override
  InternetAddress get remoteAddress => _inner.remoteAddress;
  @override
  int get remotePort => _inner.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) => _inner.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _inner.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _inner.setRawOption(option);
  @override
  void destroy() => _inner.destroy();
}
