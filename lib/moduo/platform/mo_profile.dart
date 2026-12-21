import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_windows/shared_preferences_windows.dart';

/// 摩多：开发和测试用的独立配置。
///
/// 设了环境变量 `MODUO_PROFILE=<名字>`（只允许 `[a-z0-9-]`，以字母或数字开头，
/// 最长 32 个字符）的实例和默认配置完全分开：
///
/// | 东西 | 默认配置 | `MODUO_PROFILE=test` |
/// |---|---|---|
/// | 数据目录（观看记录、日志、缓存、缩略图、下载） | `Documents\moduo\` | `Documents\moduo-test\` |
/// | 设置 `shared_preferences.json`、凭据 `moduo_secrets.json` 等 | `%APPDATA%\moduo\Moduo\` | `%APPDATA%\moduo\Moduo-test\` |
/// | 单实例锁和连接信息 | `%TEMP%\moduo_instance.lock/.json` | `%TEMP%\moduo_instance-test.lock/.json` |
/// | 截图默认目录 | `图片\Moduo` | `图片\Moduo-test` |
/// | 窗口标题 | `摩多` | `摩多 [test]` |
/// | 远程访问默认端口 | 1280 | 1290 |
/// | 远程访问绑定的地址 | 全部网卡 | 只绑回环（127.0.0.1） |
/// | 局域网发现应答（UDP 32223） | 随远程访问启动 | 不启动 |
///
/// **没设环境变量（或设成空串）时什么都不改**：不替换 path_provider，不碰偏好
/// 文件位置，所有名字和以前一样（`test/moduo_profile_test.dart` 守着）。
///
/// 值不合法时 [install] 抛 [MoProfileException]，`main()` 拒绝启动——宁可不开，
/// 也不能让一个本该隔离的测试实例落回默认配置去读写用户的数据。
///
/// 只支持 Windows；别的平台设了这个变量同样拒绝启动（那里的偏好存储没有接）。
class MoProfile {
  MoProfile._();

  static const String environmentVariable = 'MODUO_PROFILE';

  static final RegExp namePattern = RegExp(r'^[a-z0-9][a-z0-9-]{0,31}$');

  /// 默认配置的远程访问端口（和以前一样）。
  static const int defaultWebServerPortForDefaultProfile = 1280;

  /// 非默认配置的远程访问默认端口：和默认配置错开，两个实例都开远程访问时
  /// 不抢端口。用户在测试配置里改过端口的，以存的值为准。
  static const int defaultWebServerPortForNamedProfile = 1290;

  static String? _name;
  static bool _installed = false;

  /// 当前配置名；默认配置为 null。
  static String? get name => _name;

  static bool get isDefault => _name == null;

  /// 解析环境变量的值：空或没设 → null（默认配置）；不合法 → 抛异常。
  static String? parse(String? raw) {
    if (raw == null) return null;
    final value = raw.trim();
    if (value.isEmpty) return null;
    if (!namePattern.hasMatch(value)) {
      throw MoProfileException(
        '$environmentVariable 的值不合法：只允许小写字母、数字和连字符，'
        '以字母或数字开头，最长 32 个字符',
      );
    }
    return value;
  }

  /// 默认配置原样返回 [base]，否则返回 `<base>-<配置名>`。
  static String suffixed(String base) => _name == null ? base : '$base-$_name';

  /// `Documents` 下的数据目录名。
  static String get documentsDirName => suffixed('moduo');

  /// 单实例锁 / 连接信息文件名：`moduo_instance.lock` → `moduo_instance-test.lock`。
  static String instanceFileName(String extension) =>
      '${suffixed('moduo_instance')}.$extension';

  /// 单实例协议里的应用标识（不同配置互不应答）。
  static String get instanceAppId => suffixed('moduo');

  /// 窗口标题：非默认配置加上配置名，免得认错窗口。
  static String windowTitle(String base) =>
      _name == null ? base : '$base [$_name]';

  /// 远程访问端口的默认值（没存过端口时用）。
  static int get defaultWebServerPort => _name == null
      ? defaultWebServerPortForDefaultProfile
      : defaultWebServerPortForNamedProfile;

  /// 是否随远程访问一起启动局域网发现应答（UDP 32223）。测试配置不启动：
  /// 端口是 `reuseAddress` 绑定的，两个实例都应答会让别的设备扫到两台「同一台」。
  static bool get lanDiscoveryEnabled => _name == null;

  /// 远程访问是不是只绑回环。测试配置只给本机连，别的设备连不进来。
  static bool get remoteAccessLoopbackOnly => _name != null;

  /// 读环境变量并生效。必须在任何代码碰 path_provider / SharedPreferences
  /// 之前调用（`main()` 第一件事）。重复调用无效。
  static Future<void> install({
    Map<String, String>? environment,
    @visibleForTesting bool? isWindowsOverride,
  }) async {
    if (_installed) return;
    if (kIsWeb) {
      _installed = true;
      return;
    }
    final env = environment ?? Platform.environment;
    final profile = parse(env[environmentVariable]);
    if (profile == null) {
      _installed = true;
      return;
    }
    final isWindows = isWindowsOverride ?? Platform.isWindows;
    if (!isWindows) {
      throw MoProfileException('$environmentVariable 目前只支持 Windows');
    }

    final provider = MoProfilePathProvider(PathProviderPlatform.instance, profile);
    final support = await provider.getApplicationSupportPath();
    if (support == null || support.isEmpty) {
      throw MoProfileException('拿不到 $environmentVariable 配置的应用数据目录');
    }
    PathProviderPlatform.instance = provider;
    SharedPreferencesWindows.directoryOverride = support;
    _name = profile;
    _installed = true;
    debugPrint('[MoProfile] 使用独立配置 "$profile"：设置和凭据在 $support');
  }

  @visibleForTesting
  static void debugReset() {
    _name = null;
    _installed = false;
    SharedPreferencesWindows.directoryOverride = null;
  }

  /// 只设名字、不碰 path_provider 和偏好位置（给只测名字的单元测试用）。
  @visibleForTesting
  static void debugSetName(String? profile) {
    _name = parse(profile);
    _installed = true;
  }
}

class MoProfileException implements Exception {
  MoProfileException(this.message);

  final String message;

  @override
  String toString() => 'MoProfileException: $message';
}

/// 把「应用数据目录」和「应用缓存目录」换成带配置名的兄弟目录
/// （`...\moduo\Moduo` → `...\moduo\Moduo-test`），其余原样转给原来的实现。
/// 「文档」「临时」「下载」不改：文档下的数据目录名由 `StorageService` 按
/// [MoProfile.documentsDirName] 决定，临时目录里的文件都带随机名。
class MoProfilePathProvider extends PathProviderPlatform {
  MoProfilePathProvider(this._inner, this.profile);

  final PathProviderPlatform _inner;
  final String profile;

  PathProviderPlatform get inner => _inner;

  String? _suffix(String? base) {
    if (base == null || base.isEmpty) return base;
    var trimmed = base;
    while (trimmed.length > 1 &&
        (trimmed.endsWith(r'\') || trimmed.endsWith('/'))) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final result = '$trimmed-$profile';
    try {
      // 和 path_provider_windows 一样：返回之前确保目录存在。
      Directory(result).createSync(recursive: true);
    } catch (e) {
      debugPrint('[MoProfile] 创建目录失败: $result ($e)');
    }
    return result;
  }

  @override
  Future<String?> getApplicationSupportPath() async =>
      _suffix(await _inner.getApplicationSupportPath());

  @override
  Future<String?> getApplicationCachePath() async =>
      _suffix(await _inner.getApplicationCachePath());

  @override
  Future<String?> getTemporaryPath() => _inner.getTemporaryPath();

  @override
  Future<String?> getLibraryPath() => _inner.getLibraryPath();

  @override
  Future<String?> getApplicationDocumentsPath() =>
      _inner.getApplicationDocumentsPath();

  @override
  Future<String?> getExternalStoragePath() => _inner.getExternalStoragePath();

  @override
  Future<List<String>?> getExternalCachePaths() =>
      _inner.getExternalCachePaths();

  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) =>
      _inner.getExternalStoragePaths(type: type);

  @override
  Future<String?> getDownloadsPath() => _inner.getDownloadsPath();
}
