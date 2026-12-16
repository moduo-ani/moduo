// 摩多自己的更新检查，换掉底座 UpdateService 查上游 GitHub 的那套。
// 这里只做：按网络设置的代理取签名清单 → 验签名 → 比构建号 → 有新版就告诉界面。下载和换文件见 mo_update_download.dart、
// mo_update_apply.dart。
//
// 发布地址还没有（仓库没公开、Releases 也没开）：[moUpdateManifestUrls] 空着。空着时一个请求也不发，界面也不显示检查失败。
// 测试配置（设了 MODUO_PROFILE）可以用 MODUO_TEST_UPDATE_URL 指一个只听 127.0.0.1 / localhost 的 http 地址（别的一律不认）。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/update/mo_minisign.dart';
import 'package:nipaplay/moduo/update/mo_update_keys.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 正式版取清单的地址（manifest.json 的完整地址；签名在同一地址后面加 .minisig），按顺序试。现在空着。
const List<String> moUpdateManifestUrls = [];

/// 内置钥匙和正式发布地址搭不搭：内置的是测试钥匙（[moUpdateKeyIsTest]）又填了正式发布地址时返回原因，没问题返回 null。
/// 测试钥匙签的清单只能在测试里用，换成正式钥匙之前不能填 [moUpdateManifestUrls]。
/// 发版脚本 `tool/release/build_release.py` 编之前查同一条，不过就不编；[MoUpdateCheck.check] 碰上也不发请求。
String? moUpdateReleaseKeyProblem({bool keyIsTest = moUpdateKeyIsTest, List<String> releaseUrls = moUpdateManifestUrls}) =>
    keyIsTest && releaseUrls.isNotEmpty ? '内置的更新公钥是测试钥匙，不能用在正式发布地址上' : null;

enum MoUpdateStatus {
  /// 没有发布地址：没检查、没发请求。界面不显示检查入口和结果。
  notConfigured,
  upToDate,
  available,

  /// 地址都试过了，取不到或者验不过（原因只进日志）。
  failed,
}

/// 检查失败的原因（界面分三种写）。
enum MoUpdateFailKind {
  /// 连不上（DNS、连接、超时、TLS）：「检查失败：连不上 主机名」。
  unreachable,

  /// 签名不对、清单格式不对：「检查失败：更新信息没有通过校验」。
  invalid,

  /// 服务器报错等：「检查失败」。
  other,
}

class MoUpdateResult {
  const MoUpdateResult(this.status,
      {this.manifest, this.currentVersion = '', this.currentBuild = 0, this.failKind, this.failHost = '', this.manifestUrl = ''});

  final MoUpdateStatus status;

  /// 验过签名的清单（[MoUpdateStatus.upToDate]、[MoUpdateStatus.available] 时有）。
  final MoUpdateManifest? manifest;

  /// 取到这份清单的地址（清单没写镜像时，文件从它旁边的 files/ 下）。
  final String manifestUrl;
  final String currentVersion;
  final int currentBuild;

  bool get hasUpdate => status == MoUpdateStatus.available;

  /// [MoUpdateStatus.failed] 时最后一个地址失败的原因和主机名。
  final MoUpdateFailKind? failKind;
  final String failHost;
}

class MoUpdateCheck {
  MoUpdateCheck({List<String>? urls, http.Client Function()? client, MoMinisignPublicKey? key, Future<(String, int)> Function()? current})
      : _urls = urls,
        _client = client,
        _key = key,
        _current = current;

  static MoUpdateCheck instance = MoUpdateCheck();

  final List<String>? _urls;
  final http.Client Function()? _client;
  final MoMinisignPublicKey? _key;
  final Future<(String, int)> Function()? _current;

  /// 这次要试的地址：测试配置下认 MODUO_TEST_UPDATE_URL（只认本机），否则是 [moUpdateManifestUrls]。
  List<String> get urls {
    if (_urls != null) return _urls;
    final test = moTestUpdateUrl(Platform.environment);
    return test == null ? moUpdateManifestUrls : [test];
  }

  bool get configured => urls.isNotEmpty;

  /// 现在装的版本和构建号（pubspec 的 X.Y.Z+N）。
  Future<(String, int)> currentBuild() => _current?.call() ?? _installed();

  Future<MoUpdateResult> check() async {
    final list = urls;
    if (list.isEmpty) {
      debugPrint('[MoUpdate] 没有发布地址，不检查（不发请求）');
      return const MoUpdateResult(MoUpdateStatus.notConfigured);
    }
    // 用内置钥匙查正式发布地址时，内置的不能是测试钥匙（测试配置的本机地址、测试里传进来的地址和钥匙不受影响）。
    if (_key == null && identical(list, moUpdateManifestUrls)) {
      final problem = moUpdateReleaseKeyProblem(releaseUrls: list);
      if (problem != null) {
        debugPrint('[MoUpdate] 不检查：$problem');
        return const MoUpdateResult(MoUpdateStatus.notConfigured);
      }
    }
    final (version, build) = await currentBuild();
    final key = _key ?? moUpdatePublicKey;
    var failKind = MoUpdateFailKind.other;
    var failHost = '';
    for (final url in list) {
      final uri = Uri.tryParse(url);
      if (uri == null) continue;
      final client = _client?.call() ?? MoNet.instance.client(strictTls: true);
      try {
        debugPrint('[MoUpdate] 取清单 ${uri.host}');
        final m = await _get(client, uri);
        final s = await _get(client, uri.replace(path: '${uri.path}.minisig'));
        final manifest = await MoUpdateManifest.verifyAndParse(m, String.fromCharCodes(s), key);
        final newer = manifest.build > build;
        debugPrint('[MoUpdate] 清单 ${manifest.version}（构建 ${manifest.build}），现在 $version（构建 $build）：${newer ? '有新版本' : '已是最新'}');
        return MoUpdateResult(newer ? MoUpdateStatus.available : MoUpdateStatus.upToDate,
            manifest: manifest, currentVersion: version, currentBuild: build, manifestUrl: url);
      } on MoMinisignException catch (e) {
        debugPrint('[MoUpdate] ${uri.host} 的清单没验过：${e.message}');
        (failKind, failHost) = (MoUpdateFailKind.invalid, uri.host);
      } on HttpException catch (e) {
        debugPrint('[MoUpdate] ${uri.host} 取不到清单：${e.message}');
        (failKind, failHost) = (MoUpdateFailKind.other, uri.host);
      } catch (e) {
        debugPrint('[MoUpdate] ${uri.host} 取不到清单：${e.runtimeType}');
        // 连接、DNS、超时、TLS（SocketException、TimeoutException、HandshakeException、package:http 的 ClientException）
        (failKind, failHost) = (MoUpdateFailKind.unreachable, uri.host);
      } finally {
        client.close();
      }
    }
    return MoUpdateResult(MoUpdateStatus.failed, currentVersion: version, currentBuild: build, failKind: failKind, failHost: failHost);
  }

  static Future<List<int>> _get(http.Client client, Uri uri) async {
    final r = await client.get(uri).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}', uri: uri);
    if (r.bodyBytes.length > 4 * 1024 * 1024) throw const HttpException('清单太大');
    return r.bodyBytes;
  }

  static Future<(String, int)> _installed() async {
    final info = await PackageInfo.fromPlatform();
    return (info.version, int.tryParse(info.buildNumber) ?? 0);
  }
}

/// 测试配置（MODUO_PROFILE 不空）下的 MODUO_TEST_UPDATE_URL，只认 http://127.0.0.1 或 http://localhost；别的返回 null。
@visibleForTesting
String? moTestUpdateUrl(Map<String, String> env) {
  if ((env['MODUO_PROFILE'] ?? '').isEmpty) return null;
  final raw = env['MODUO_TEST_UPDATE_URL'];
  final uri = raw == null ? null : Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'http' || (uri.host != '127.0.0.1' && uri.host != 'localhost')) return null;
  return raw;
}
