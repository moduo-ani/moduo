import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';

/// 摩多：内置 Web 服务（远程访问）的访问令牌。
///
/// - 32 字节 `Random.secure()`，base64url 不带填充（43 个字符）。
/// - 存在凭据存储 [MoSecretStore]（Windows 上 DPAPI 加密），键 [secretKey]。
///   **不进偏好文件、不进备份和同步、不进日志**。
/// - 服务第一次启动时生成；设置页可以查看、复制、重新生成。重新生成后旧令牌
///   立即失效。
/// - 凭据存储不可用的平台（目前是非 Windows）只放在内存里，每次启动换一个。
class MoRemoteAccessToken {
  MoRemoteAccessToken({MoSecretStore? store, Random? random})
      : _storeOverride = store,
        _random = random ?? Random.secure();

  static const String secretKey = 'remote_access.token';

  /// 令牌字节数。
  static const int byteLength = 32;

  static MoRemoteAccessToken? _instance;
  static MoRemoteAccessToken get instance =>
      _instance ??= MoRemoteAccessToken();

  @visibleForTesting
  static set debugInstance(MoRemoteAccessToken? value) => _instance = value;

  final MoSecretStore? _storeOverride;
  final Random _random;
  String? _cached;
  Future<String>? _loading;

  MoSecretStore get _store => _storeOverride ?? MoSecretStore.instance;

  /// 当前令牌（还没加载时为 null，此时服务端拒绝所有受保护的请求）。
  String? get current => _cached;

  /// 读出令牌，没有就生成一个并保存。
  Future<String> ensure() {
    final cached = _cached;
    if (cached != null) return Future<String>.value(cached);
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<String> _load() async {
    final store = _store;
    if (store.isAvailable) {
      final saved = await store.read(secretKey);
      if (saved != null && isWellFormed(saved)) {
        return _cached = saved;
      }
    }
    final token = generate(_random);
    await _save(token);
    return _cached = token;
  }

  /// 换一个新令牌，旧令牌立即失效。
  Future<String> regenerate() async {
    final token = generate(_random);
    await _save(token);
    _cached = token;
    return token;
  }

  Future<void> _save(String token) async {
    final store = _store;
    if (!store.isAvailable) return;
    try {
      await store.write(secretKey, token);
    } catch (e) {
      // 写不进去就只在内存里用，下次启动会重新生成（远端要重新填）。
      debugPrint('[MoRemoteAccessToken] 保存访问令牌失败（${e.runtimeType}），本次只在内存中使用');
    }
  }

  static String generate(Random random) {
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static final RegExp _shape = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static bool isWellFormed(String value) => _shape.hasMatch(value);

  /// 定长时间比较：耗时只取决于 [expected] 的长度，不取决于在第几个字符不同。
  static bool constantTimeEquals(String provided, String expected) {
    final a = utf8.encode(provided);
    final b = utf8.encode(expected);
    var diff = a.length ^ b.length;
    for (var i = 0; i < b.length; i++) {
      final x = i < a.length ? a[i] : 0;
      diff |= x ^ b[i];
    }
    return diff == 0;
  }
}
