import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;

/// 找番的海报。目录一页几十张，不走 Bangumi 客户端那条 1.1 秒的串行队列：
///
/// - 同时最多 [maxConcurrent] 张，其余排队；
/// - 存在 `<数据目录>/cache/discover_posters/`，文件名是地址的 SHA-1，下次直接读；
/// - 地址只能是 Bangumi 图床（经过 [MoBangumiEgress] 检查，自定义图片地址照样生效）；
/// - 找番的联网开关关着时只读已经存下的，不下载；
/// - 失败的地址 10 分钟内不再试。
///
/// 知道是哪部番时（[file] 的 `subjectId`），海报和媒体库的放在同一套里（番剧资料库的
/// `posters` 表，文件在 `<数据目录>/posters/<条目>-<尺寸>.<扩展名>`）：地址没变就一直用本机文件，
/// 地址变了（换了封面）才重取。番剧资料库没打开时（测试）照旧按地址存。
class MoDiscoverPosters {
  MoDiscoverPosters({
    Future<Directory> Function()? dir,
    MoMetaStore? Function()? meta,
    Future<Directory> Function()? posterDir,
    http.Client Function()? client,
    bool Function()? enabled,
    MoBgmEndpoint Function()? endpoint,
    String userAgent = 'Moduo/0 (desktop; open-source anime player)',
    this.maxConcurrent = 4,
    DateTime Function()? clock,
  })  : _dirOf = dir,
        _metaOf = meta,
        _posterDirOf = posterDir,
        _clientOf = client,
        _enabled = enabled,
        _endpoint = endpoint,
        _userAgent = userAgent,
        _clock = clock ?? DateTime.now;

  static MoDiscoverPosters? _instance;
  static MoDiscoverPosters get instance => _instance ??= MoDiscoverPosters();
  @visibleForTesting
  static set debugInstance(MoDiscoverPosters? v) => _instance = v;

  final Future<Directory> Function()? _dirOf;
  final MoMetaStore? Function()? _metaOf;
  final Future<Directory> Function()? _posterDirOf;
  final http.Client Function()? _clientOf;
  final bool Function()? _enabled;
  final MoBgmEndpoint Function()? _endpoint;
  final String _userAgent;
  final int maxConcurrent;
  final DateTime Function() _clock;

  final Map<String, Future<File?>> _pending = {};
  final Map<String, DateTime> _failedAt = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _active = 0;

  /// 测试用：一共真正发出去的请求数。
  @visibleForTesting
  int requests = 0;

  Directory? _dir;

  Future<Directory> _directory() async {
    final d = _dir;
    if (d != null) return d;
    final f = _dirOf;
    final dir = f != null ? await f() : Directory(p.join((await StorageService.getAppStorageDirectory()).path, 'cache', 'discover_posters'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return _dir = dir;
  }

  static String _name(String url) => '${sha1.convert(utf8.encode(url))}.img';

  Directory? _posterDir;

  Future<Directory> _posters() async {
    final d = _posterDir;
    if (d != null) return d;
    final f = _posterDirOf;
    final dir = f != null ? await f() : Directory(p.join((await StorageService.getAppStorageDirectory()).path, 'posters'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return _posterDir = dir;
  }

  /// 海报的本地文件；拿不到（关着、失败、地址不对）时 null。[subjectId] 给了时按（条目、[size]）存。
  Future<File?> file(String url, {int? subjectId, String size = 'common'}) {
    final key = subjectId == null ? url : '$subjectId|$size|$url';
    return _pending[key] ??= () async {
      final f = await _load(url, subjectId: subjectId, size: size);
      // 这个尺寸取不到（关着、连不上、地址取不了）：用本机存过的别的尺寸（比如媒体库下好的那张），不联网。
      return f ?? (subjectId == null ? null : await stored(subjectId));
    }()
        .whenComplete(() {
      _pending.remove(key);
    });
  }

  /// 本机已经存过的这部番的海报（任何尺寸，大的优先），不联网、不看地址。条目资料里没有海报地址时用（服务端刮削：
  /// 本机跑的摩多服务多半没有封面，以前从 Bangumi 取过的海报照旧能显示）。番剧资料库没打开时 null。
  Future<File?> stored(int subjectId) async {
    final meta = _metaOf != null ? _metaOf() : MoMetaStore.current;
    if (meta == null) return null;
    for (final size in const ['large', 'common', 'medium', 'small']) {
      final row = await meta.poster(subjectId, size);
      final path = row?.path;
      if (path == null) continue;
      final f = File(path);
      if (f.existsSync() && f.lengthSync() > 0) return f;
    }
    return null;
  }

  Future<File?> _load(String url, {int? subjectId, String size = 'common'}) async {
    final meta = subjectId == null ? null : (_metaOf != null ? _metaOf() : MoMetaStore.current);
    File f;
    File? stale;
    if (meta != null) {
      final row = await meta.poster(subjectId!, size);
      final have = row?.path == null ? null : File(row!.path!);
      // 地址没变、文件还在：一直用它（海报地址里带着图的指纹，换了封面地址就变）。
      if (have != null && row!.url == url && have.existsSync() && have.lengthSync() > 0) return have;
      // 地址变了但还有旧图：取不到新的时先用旧的。
      if (have != null && have.existsSync() && have.lengthSync() > 0) stale = have;
      final dir = await _posters();
      final ext = p.extension(Uri.tryParse(url)?.path ?? '');
      f = File(p.join(dir.path, '$subjectId-$size${ext.isEmpty ? '.jpg' : ext}'));
    } else {
      final dir = await _directory();
      f = File(p.join(dir.path, _name(url)));
      if (f.existsSync() && f.lengthSync() > 0) return f;
    }
    if (!(_enabled?.call() ?? MoDiscoverSettings.instance.enabled)) return stale;
    final failed = _failedAt[url];
    if (failed != null && _clock().difference(failed) < const Duration(minutes: 10)) return stale;
    var uri = Uri.tryParse(url);
    if (uri == null) return stale;
    // 每日放送接口给的海报地址是 http://lain.bgm.tv/…，出口只放行 https：图床的
    // http 换成 https，别的主机照旧由出口拦下。
    if (uri.scheme == 'http' && MoBangumiEgress.imageHosts.contains(uri.host)) uri = uri.replace(scheme: 'https');
    await _acquire();
    try {
      final request = MoBangumiEgress.build(MoBgmImageCall(uri), userAgent: _userAgent, endpoint: _endpoint?.call() ?? MoNet.instance.bangumiEndpoint);
      final client = _clientOf?.call() ?? MoNet.instance.client();
      requests++;
      final response = await http.Response.fromStream(await client.send(request)).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) throw HttpException('HTTP ${response.statusCode}');
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(response.bodyBytes, flush: true);
      await tmp.rename(f.path);
      if (meta != null) await meta.putPoster(subjectId!, size, url: url, path: f.path, fetchedAt: _clock());
      return f;
    } on MoBangumiEgressRejected {
      return stale;
    } catch (e) {
      _failedAt[url] = _clock();
      debugPrint('[MoDiscoverPosters] 取海报失败: ${e.runtimeType}');
      return stale;
    } finally {
      _release();
    }
  }

  Future<void> _acquire() async {
    if (_active < maxConcurrent) {
      _active++;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _active--;
    }
  }
}
