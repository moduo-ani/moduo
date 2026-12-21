import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/remote/mo_library_api.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_remote_host_tokens.dart';

/// 问另一台摩多没问成。
enum MoPeerFault {
  /// 连不上、超时、回的不是摩多的东西。
  offline,

  /// 访问令牌不对（401），或者错太多次被锁着（429）。
  badToken,

  /// 那台上没有这个文件夹、这个文件，或者不让看。
  notFound,
}

class MoPeerException implements Exception {
  const MoPeerException(this.fault, [this.detail = '']);
  final MoPeerFault fault;
  final String detail;

  @override
  String toString() => 'MoPeerException(${fault.name}${detail.isEmpty ? '' : ', $detail'})';
}

/// 一个扫描目录。
typedef MoPeerRoot = ({int id, String name, String locator, DateTime? lastScanAt, int videoCount});

/// 清单（`index`）。[files] 是对方给的原样，每项的键见 [MoLibraryApi]。
class MoPeerIndex {
  const MoPeerIndex({required this.roots, required this.files, required this.separator, this.etag});
  final List<MoPeerRoot> roots;
  final List<Map<String, Object?>> files;
  final String separator;
  final String? etag;
}

/// 另一台摩多的媒体库接口。局域网里的地址一律直连、不走代理；不跟随跳转，免得把令牌带到别处去。
class MoPeerClient {
  MoPeerClient({HttpClient Function()? httpClient, this.timeout = const Duration(seconds: 8)})
      : _newClient = httpClient ?? HttpClient.new;

  final HttpClient Function() _newClient;

  /// 一般请求多久没回就算连不上。清单大，另给时间。
  final Duration timeout;
  static const Duration connectTimeout = Duration(seconds: 5);
  static const Duration indexTimeout = Duration(seconds: 60);

  /// 回来的内容（解开压缩以后）最多多大。
  static const int maxBytes = 128 * 1024 * 1024;

  /// `/api/info`：不要令牌。[libraryApi] 是 0 时那台是旧版。
  Future<({int libraryApi, String version})> info(String baseUrl) async {
    final j = _object((await _send('GET', baseUrl, '/api/info')).body);
    if (j['app'] != 'Moduo' && j['app'] != 'NipaPlay') throw const MoPeerException(MoPeerFault.offline, 'not moduo');
    return (libraryApi: (j['libraryApi'] as num?)?.toInt() ?? 0, version: j['version'] as String? ?? '');
  }

  Future<({String deviceId, bool scanning, bool recognizing})> status(String baseUrl) async {
    final j = _object((await _send('GET', baseUrl, '/api/moduo/library/status')).body);
    final id = j['deviceId'] as String?;
    if (!MoDeviceId.isValid(id)) throw const MoPeerException(MoPeerFault.offline, 'bad device id');
    return (deviceId: id!, scanning: j['scanning'] == true, recognizing: j['recognizing'] == true);
  }

  /// 没变（[etag] 还对得上）时 null。
  Future<MoPeerIndex?> index(String baseUrl, {String? etag}) async {
    final r = await _send('GET', baseUrl, '/api/moduo/library/index',
        headers: {if (etag != null) 'if-none-match': etag}, timeout: indexTimeout);
    if (r.status == HttpStatus.notModified) return null;
    final j = _object(r.body);
    return MoPeerIndex(
      etag: r.etag,
      separator: j['separator'] == '/' ? '/' : r'\',
      roots: [
        for (final e in j['roots'] as List? ?? const [])
          if (e is Map && e['id'] is int && e['locator'] is String)
            (
              id: e['id'] as int,
              name: e['name'] as String? ?? '',
              locator: e['locator'] as String,
              lastScanAt: e['lastScanAt'] is int ? DateTime.fromMillisecondsSinceEpoch(e['lastScanAt'] as int) : null,
              videoCount: (e['videoCount'] as num?)?.toInt() ?? 0,
            ),
      ],
      files: [for (final e in j['files'] as List? ?? const []) if (e is Map) e.cast<String, Object?>()],
    );
  }

  /// 旧版没有清单：只有扫描目录的路径。
  Future<List<String>> legacyFolders(String baseUrl) async {
    final j = _object((await _send('GET', baseUrl, '/api/media/local/manage/folders')).body);
    final data = j['data'];
    return [
      if (data is Map)
        for (final f in data['folders'] as List? ?? const [])
          if (f is Map && f['path'] is String && (f['path'] as String).trim().isNotEmpty) f['path'] as String,
    ];
  }

  Future<void> rescan(String baseUrl) => _send('POST', baseUrl, '/api/moduo/library/rescan');

  /// 现列一层。[locator] 见 [MoPeerPaths.locatorOf]。
  Future<List<MoListedEntry>> browse(String baseUrl, String locator, {required bool legacy}) async {
    final r = await _send('GET', baseUrl, legacy ? '/api/media/local/manage/browse' : '/api/moduo/library/browse',
        query: {'path': MoPeerPaths.absoluteOf(locator)});
    final j = _object(r.body);
    final data = legacy ? j['data'] : j;
    final list = data is Map ? data['entries'] : null;
    final parent = locator.endsWith('/') ? locator : '$locator/';
    final out = <MoListedEntry>[];
    for (final e in list as List? ?? const []) {
      final name = e is Map ? e['name'] : null;
      if (e is! Map || name is! String || !MoLibraryApi.plainName(name)) continue;
      final folder = e[legacy ? 'isDirectory' : 'dir'] == true;
      // 旧版连回收站这类也列出来，照本机的规矩去掉。
      if (folder ? moIsIgnoredFolderName(name) : moIsHiddenFileName(name)) continue;
      out.add(MoListedEntry(
        name: name,
        isDirectory: folder,
        locator: '$parent$name',
        size: folder ? null : (e['size'] as num?)?.toInt(),
        modified: _time(e),
      ));
    }
    return out;
  }

  static DateTime? _time(Map<Object?, Object?> e) {
    if (e['mtime'] case final int ms) return DateTime.fromMillisecondsSinceEpoch(ms);
    final iso = e['modifiedTime'];
    return iso is String ? DateTime.tryParse(iso) : null;
  }

  /// 视频旁边的一个文件；没有时 null。
  Future<List<int>?> sidecar(String baseUrl, String videoPath, String name) async {
    try {
      return (await _send('GET', baseUrl, '/api/moduo/library/sidecar', query: {'path': videoPath, 'name': name})).body;
    } on MoPeerException catch (e) {
      if (e.fault == MoPeerFault.notFound) return null;
      rethrow;
    }
  }

  static Map<String, dynamic> _object(List<int> body) {
    try {
      return json.decode(utf8.decode(body)) as Map<String, dynamic>;
    } catch (_) {
      throw const MoPeerException(MoPeerFault.offline, 'bad json');
    }
  }

  Future<({int status, List<int> body, String? etag})> _send(String method, String baseUrl, String path,
      {Map<String, String>? query, Map<String, String> headers = const {}, Duration? timeout}) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final client = _newClient()..connectionTimeout = connectTimeout;
    if (isLanHost(uri.host)) client.findProxy = (_) => 'DIRECT';
    try {
      return await () async {
        final req = await client.openUrl(method, uri);
        req
          ..followRedirects = false
          ..headers.set(HttpHeaders.userAgentHeader, 'Moduo')
          ..headers.set(HttpHeaders.acceptHeader, 'application/json');
        headers.forEach(req.headers.set);
        MoRemoteHostTokens.instance.headersFor(uri).forEach(req.headers.set);
        final res = await req.close();
        final body = <int>[];
        await for (final chunk in res) {
          body.addAll(chunk);
          if (body.length > maxBytes) throw const MoPeerException(MoPeerFault.offline, 'too large');
        }
        return switch (res.statusCode) {
          200 || HttpStatus.notModified => (status: res.statusCode, body: body, etag: res.headers.value('etag')),
          401 || 429 => throw MoPeerException(MoPeerFault.badToken, '${res.statusCode}'),
          400 || 403 || 404 => throw MoPeerException(MoPeerFault.notFound, '${res.statusCode}'),
          _ => throw MoPeerException(MoPeerFault.offline, '${res.statusCode}'),
        };
      }()
          .timeout(timeout ?? this.timeout);
    } on MoPeerException {
      rethrow;
    } catch (e) {
      // 超时、连不上、对方断开、地址写得不对。
      throw MoPeerException(MoPeerFault.offline, '${e.runtimeType}');
    } finally {
      client.close(force: true);
    }
  }

  /// 局域网、本机的地址（不走代理）。
  static bool isLanHost(String host) {
    if (host == 'localhost' || host.endsWith('.local')) return true;
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return !host.contains('.'); // 电脑名
    if (ip.isLoopback || ip.isLinkLocal) return true;
    final b = ip.rawAddress;
    if (ip.type == InternetAddressType.IPv6) return (b[0] & 0xfe) == 0xfc;
    return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168) ||
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
  }
}

/// 列另一台摩多上的文件夹（来源目录打开文件夹时用；扫描不用它，那台的文件由那台自己扫）。
class MoPeerLister extends MoLibraryLister {
  MoPeerLister(this.source, {required this.baseUrl, required this.legacy, MoPeerClient? client})
      : _client = client ?? MoPeerClient();

  @override
  final MoSourceRef source;
  final String baseUrl;
  final bool legacy;
  final MoPeerClient _client;

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => Duration.zero;

  @override
  Future<List<MoListedEntry>> list(String locator) async =>
      [for (final e in await listAll(locator)) if (e.isDirectory || moIsLibraryVideoName(e.name)) e];

  @override
  Future<List<MoListedEntry>> listAll(String locator) =>
      _client.browse(baseUrl, locator, legacy: legacy);
}
