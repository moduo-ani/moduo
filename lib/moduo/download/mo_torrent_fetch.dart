import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';
import 'package:nipaplay/moduo/download/mo_path_names.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_socks.dart';

/// 种子文件里摩多要用的几项。
class MoTorrentInfo {
  const MoTorrentInfo({required this.infoHash, required this.name, required this.isPrivate});

  /// info 字典的 SHA-1（十六进制小写，v1 / 混合种子的 btih）。
  final String infoHash;

  /// 种子里写的名字；没有时空串。
  final String name;

  /// 私有种子（info 里 `private=1`）：只能用 tracker，不能用 DHT、PeX、LSD。
  final bool isPrivate;

  /// 解析种子文件；不是种子时抛 [FormatException]。
  static MoTorrentInfo parse(List<int> bytes) {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final dec = _Bencode(data);
    if (data.isEmpty || data[0] != 0x64 /* d */) throw const FormatException('不是种子文件');
    final root = dec.readDict(captureKey: 'info');
    if (dec.pos != data.length) throw const FormatException('种子文件后面有多余的内容');
    final info = root['info'];
    final span = dec.captured;
    if (info is! Map<String, Object?> || span == null) throw const FormatException('种子文件里没有 info');
    if (info['pieces'] is! Uint8List && info['file tree'] is! Map) throw const FormatException('种子文件里没有分块信息');
    final nameRaw = info['name.utf-8'] ?? info['name'];
    final name = nameRaw is Uint8List ? utf8.decode(nameRaw, allowMalformed: true) : '';
    return MoTorrentInfo(
      infoHash: sha1.convert(Uint8List.sublistView(data, span.$1, span.$2)).toString(),
      name: name,
      isPrivate: info['private'] == 1,
    );
  }
}

/// 很小的 bencode 解析器：只用来读种子文件。字符串一律给 [Uint8List]（种子里有二进制）。
class _Bencode {
  _Bencode(this.data);
  final Uint8List data;
  int pos = 0;
  int _depth = 0;

  /// 顶层字典里 [captureKey] 那个值的字节范围（算 infohash 用）。
  (int, int)? captured;

  int _byte() {
    if (pos >= data.length) throw const FormatException('种子文件不完整');
    return data[pos];
  }

  Object? read() {
    final b = _byte();
    if (b == 0x64) return readDict();
    if (b == 0x6C /* l */) return _readList();
    if (b == 0x69 /* i */) return _readInt();
    if (b >= 0x30 && b <= 0x39) return _readBytes();
    throw const FormatException('种子文件格式不对');
  }

  Map<String, Object?> readDict({String? captureKey}) {
    if (++_depth > 64) throw const FormatException('种子文件嵌套太深');
    pos++; // d
    final out = <String, Object?>{};
    while (_byte() != 0x65 /* e */) {
      final key = utf8.decode(_readBytes(), allowMalformed: true);
      final start = pos;
      out[key] = read();
      if (captureKey != null && key == captureKey) captured = (start, pos);
    }
    pos++;
    _depth--;
    return out;
  }

  List<Object?> _readList() {
    if (++_depth > 64) throw const FormatException('种子文件嵌套太深');
    pos++;
    final out = <Object?>[];
    while (_byte() != 0x65) {
      out.add(read());
    }
    pos++;
    _depth--;
    return out;
  }

  int _readInt() {
    pos++;
    final start = pos;
    while (_byte() != 0x65) {
      pos++;
    }
    final v = int.tryParse(ascii.decode(Uint8List.sublistView(data, start, pos), allowInvalid: true));
    if (v == null) throw const FormatException('种子文件里的数字不对');
    pos++;
    return v;
  }

  Uint8List _readBytes() {
    final start = pos;
    while (_byte() != 0x3A /* : */) {
      final b = _byte();
      if (b < 0x30 || b > 0x39 || pos - start > 10) throw const FormatException('种子文件格式不对');
      pos++;
    }
    final len = int.parse(ascii.decode(Uint8List.sublistView(data, start, pos)));
    pos++;
    if (pos + len > data.length) throw const FormatException('种子文件不完整');
    final out = Uint8List.sublistView(data, pos, pos + len);
    pos += len;
    return out;
  }
}

enum MoTorrentFetchErrorKind {
  /// 连不上（网络问题，或者需要代理）。
  unreachable,

  /// 代理出了问题（拒绝、用户名密码不对）。
  proxy,

  /// 对方回了错误（404、403 之类）。
  http,

  /// 下回来的不是种子文件（比如登录页、网页）。
  notTorrent,

  /// 太大了，不像种子文件。
  tooLarge,
}

/// 抓种子出错。**消息里不带地址**（种子地址可能带用户在资源站的密钥）。
class MoTorrentFetchException implements Exception {
  const MoTorrentFetchException(this.kind, {this.status});
  final MoTorrentFetchErrorKind kind;
  final int? status;

  bool get connectivity => kind == MoTorrentFetchErrorKind.unreachable;

  @override
  String toString() => 'MoTorrentFetchException(${kind.name}${status == null ? '' : ' $status'})';
}

/// 抓回来的种子：文件名按种子里的名字起，不用地址里的。
typedef MoFetchedTorrent = ({String name, Uint8List bytes, MoTorrentInfo info});

/// 摩多自己下种子文件：走摩多的联网出口（代理），有大小上限，下完确认是种子，
/// 再以文件交给 qBittorrent。这样种子地址里的密钥不交给 qBittorrent，qBittorrent 也不用
/// 自己去连资源站。
class MoTorrentFetcher {
  MoTorrentFetcher({
    http.Client Function()? client,
    this.maxBytes = 10 * 1024 * 1024,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client;

  final http.Client Function()? _client;
  final int maxBytes;
  final Duration timeout;

  /// 是不是该由摩多来抓的地址（http / https）。
  static bool isTorrentUrl(String text) {
    final t = text.trim().toLowerCase();
    return t.startsWith('http://') || t.startsWith('https://');
  }

  Future<MoFetchedTorrent> fetch(Uri url) async {
    // 测试时不连真站（MoTestNetGuard）：种子地址可能是蜜柑、ACG.RIP 的真域名。
    if (MoTestNetGuard.blocks(url.host)) {
      debugPrint('[MoTorrentFetcher] 测试环境不连真站：${url.host}');
      throw const MoTorrentFetchException(MoTorrentFetchErrorKind.unreachable);
    }
    final client = _client?.call() ?? MoNet.instance.client();
    try {
      final req = http.Request('GET', url)
        ..followRedirects = true
        ..maxRedirects = 5
        ..headers['Accept'] = 'application/x-bittorrent, */*;q=0.5';
      final http.StreamedResponse res;
      // 只记主机（路径里可能有私有站的密钥）。
      debugPrint('[MoTorrentFetcher] 取种子 ${url.host}');
      try {
        res = await client.send(req).timeout(timeout);
      } catch (e) {
        throw _classify(e);
      }
      if (res.statusCode == 407) throw const MoTorrentFetchException(MoTorrentFetchErrorKind.proxy, status: 407);
      if (res.statusCode >= 400) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        throw MoTorrentFetchException(MoTorrentFetchErrorKind.http, status: res.statusCode);
      }
      final declared = res.contentLength;
      if (declared != null && declared > maxBytes) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        throw const MoTorrentFetchException(MoTorrentFetchErrorKind.tooLarge);
      }
      final buf = BytesBuilder(copy: false);
      try {
        await for (final chunk in res.stream.timeout(timeout)) {
          buf.add(chunk);
          if (buf.length > maxBytes) throw const MoTorrentFetchException(MoTorrentFetchErrorKind.tooLarge);
        }
      } on MoTorrentFetchException {
        rethrow;
      } catch (e) {
        throw _classify(e);
      }
      final bytes = buf.takeBytes();
      final MoTorrentInfo info;
      try {
        info = MoTorrentInfo.parse(bytes);
      } on FormatException {
        throw const MoTorrentFetchException(MoTorrentFetchErrorKind.notTorrent);
      }
      return (name: '${_safeName(info.name)}.torrent', bytes: bytes, info: info);
    } finally {
      client.close();
    }
  }

  static MoTorrentFetchException _classify(Object e) {
    if (e is MoTorrentFetchException) return e;
    if (e is MoSocksException) {
      return MoTorrentFetchException(e.targetUnreachable ? MoTorrentFetchErrorKind.unreachable : MoTorrentFetchErrorKind.proxy);
    }
    if (e is HttpException && e.message.contains('407')) return const MoTorrentFetchException(MoTorrentFetchErrorKind.proxy);
    if (moIsConnectivityError(e)) return const MoTorrentFetchException(MoTorrentFetchErrorKind.unreachable);
    debugPrint('[MoTorrentFetcher] 下种子失败: ${e.runtimeType}');
    return const MoTorrentFetchException(MoTorrentFetchErrorKind.unreachable);
  }

  static String _safeName(String name) => moSafeFolderName(name, fallback: 'torrent');
}
