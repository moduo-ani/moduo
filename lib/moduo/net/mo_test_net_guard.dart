import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/net/mo_live_guard.dart';

/// 测试时不连真的资源站：跑 `flutter test`（环境变量 `FLUTTER_TEST`）或者用测试
/// 配置（设了 `MODUO_PROFILE`）时，蜜柑、动漫花园、ACG.RIP 的客户端和订阅源闸门只许连本机和测试保留的域名，连真站
/// 一律当连不上，不发请求。要连就显式指到本机假站（`MODUO_TEST_*_BASE`）。不靠每个测试自己记得关。
///
/// flutter_test 的组件测试本来就把 `HttpClient` 换成了只回 400 的假的，但只管初始化了测试绑定的测试；这一道不分
/// 哪种测试都挡。测试配置下另有全局的 `MoLiveGuard`（挡所有 HTTP）；这一道和它一样认 `MODUO_ALLOW_LIVE=1`：
/// 用户自己拿临时测试配置试候选版本、要连真站时设它；自动测试一律不设。`flutter test` 里不认，照挡。
/// 正式配置（没有 `MODUO_PROFILE`）两道都不管。
abstract final class MoTestNetGuard {
  /// 测试里改（null 是照环境变量）。
  @visibleForTesting
  static bool? debugActive;

  static bool get active {
    final d = debugActive;
    if (d != null) return d;
    if (kIsWeb) return false;
    final e = Platform.environment;
    if (e['FLUTTER_TEST'] == 'true') return true;
    return (e['MODUO_PROFILE'] ?? '').isNotEmpty && e[MoLiveGuard.allowVariable] != '1';
  }

  /// 测试时许连的主机：本机，和测试保留的域名（RFC 2606 / 6761：`.test`、`.example`、`.invalid`、`.localhost`、
  /// `example.com` 这些）。
  static bool allows(String host) {
    final h = host.toLowerCase().trim();
    if (h == 'localhost' || h == '::1' || h == '[::1]' || h.startsWith('127.')) return true;
    for (final tld in const ['.test', '.example', '.invalid', '.localhost']) {
      if (h.endsWith(tld)) return true;
    }
    return h == 'example.com' || h.endsWith('.example.com') || h == 'example.org' || h.endsWith('.example.org');
  }

  /// 这一次该不该挡。
  static bool blocks(String host) => active && !allows(host);
}
