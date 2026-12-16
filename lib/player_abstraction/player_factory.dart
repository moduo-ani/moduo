import './abstract_player.dart';
import './video_player_adapter.dart'; // 导入新的适配器
import './media_kit_player_adapter.dart'; // 导入新的MediaKit适配器
import './erika_player_adapter.dart';
import './player_data_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart'; // 用于 debugPrint
import 'package:nipaplay/constants/settings_keys.dart';
import 'package:nipaplay/services/app_http_proxy.dart';
import 'package:nipaplay/utils/system_resource_monitor.dart'; // 导入系统资源监控器
import 'package:nipaplay/utils/globals.dart' as globals;
import 'dart:async'; // 导入dart:async库

// 内核设置按枚举名（[Enum.name]）持久化，枚举顺序可以随意增删调整。
enum PlayerKernelType {
  videoPlayer, // 添加 video_player 内核类型
  mediaKit, // 添加 media_kit 内核类型
  erika,
  // otherPlayer,
}

bool supportsPlayerHttpProxy(PlayerKernelType type) {
  return type == PlayerKernelType.mediaKit;
}

class PlayerFactory {
  /// 旧版按枚举序号存的内核设置（int）。只在迁移时读取，迁移后删除。
  static const String _legacyPlayerKernelTypeKey = 'player_kernel_type';

  /// 旧版枚举的序号顺序。序号 0 是已移除的 MDK 内核。
  static const List<String> _legacyKernelOrder = <String>[
    'mdk',
    'videoPlayer',
    'mediaKit',
    'erika',
  ];

  /// 当前按名字存的内核设置（String，取值为 [PlayerKernelType.name]）。
  static const String _playerKernelNameKey = 'player_kernel_name';
  static const String _precacheBufferSizeKey = 'player_precache_buffer_size_mb';
  static const String _macOSNativeVideoEnabledKey =
      'macos_native_video_enabled';
  /// 以前「由 mpv 接管播放（试验）」开关存的键：Windows 上现在总是由 mpv 接管，升级后删掉（[_dropOldWindowsOutputKeys]）。
  static const String _mpvOwnsPlaybackKey = 'mpv_owns_playback';
  static const String _androidAudioOutputKey = 'android_audio_output';
  static const String _erikaAndroidOutputModeKey = 'erika_android_output_mode';
  static const int defaultPrecacheBufferSizeMb = 32;
  static const int minPrecacheBufferSizeMb = 4;
  static const int maxPrecacheBufferSizeMb = 512;
  static PlayerKernelType? _cachedKernelType;
  static int _cachedPrecacheBufferSizeMb = defaultPrecacheBufferSizeMb;
  static bool _cachedMacOSNativeVideoEnabled = false;
  static bool? _mpvOwnsPlaybackAtStart;
  static String _cachedAndroidAudioOutput = 'opensles';
  static PlayerErikaAndroidOutputMode _cachedErikaAndroidOutputMode =
      PlayerErikaAndroidOutputMode.sdr;
  static String _cachedCustomPlayerUA = ''; // 自定义播放器 UA，空=用内核默认
  static String _cachedHttpProxy = '';
  static String? _oneTimeUA; // 一次性 UA（仅下一次播放有效，不持久化，用后即清）
  static bool _hasLoadedSettings = false;
  // 硬件解码总开关（VideoPlayerState 的 useHardwareDecoder 桥接，播放器
  // 构造时需知道——否则 _initializeHardwareDecoding 会无条件开硬解覆盖）。
  static bool _cachedUseHardwareDecoder = true;

  static bool getUseHardwareDecoder() => _cachedUseHardwareDecoder;

  static void setUseHardwareDecoder(bool enabled) {
    _cachedUseHardwareDecoder = enabled;
  }

  // 添加一个StreamController来广播内核切换事件
  static final StreamController<PlayerKernelType> _kernelChangeController =
      StreamController<PlayerKernelType>.broadcast();
  static Stream<PlayerKernelType> get onKernelChanged =>
      _kernelChangeController.stream;

  static bool get isErikaKernelSupported {
    if (kIsWeb) return false;
    if (globals.isTelevision) return true;
    // Windows 上不带 Erika：构建里没有它的插件，存着 Erika 的设置启动时落回默认内核
    return defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android ||
        (defaultTargetPlatform == TargetPlatform.linux &&
            ErikaPlayerAdapter.linuxBuildEnabled);
  }

  /// video_player 在 Windows / Linux 上没有官方实现，原来由 fvp 注册；
  /// fvp 移除后这两个平台上不能再用 Video Player 内核。
  static bool get isVideoPlayerKernelSupported {
    if (kIsWeb) return true;
    return defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux;
  }

  static PlayerKernelType? _kernelTypeFromName(String? name) {
    // 已移除的 MDK 内核统一落到 Media Kit。
    if (name == 'mdk') return PlayerKernelType.mediaKit;
    for (final type in PlayerKernelType.values) {
      if (type.name == name) return type;
    }
    return null;
  }

  /// 读取已保存的内核设置。优先读按名字存的新键；没有的话读旧版按序号存的
  /// 键，并在 [migrate] 为 true 时改写成新键、删除旧键。
  static Future<PlayerKernelType?> _readStoredKernelType(
    SharedPreferences prefs, {
    required bool migrate,
  }) async {
    final storedName = prefs.getString(_playerKernelNameKey);
    if (storedName != null) {
      return _kernelTypeFromName(storedName);
    }
    final legacyValue = prefs.get(_legacyPlayerKernelTypeKey);
    if (legacyValue == null) return null;
    PlayerKernelType? migrated;
    if (legacyValue is int &&
        legacyValue >= 0 &&
        legacyValue < _legacyKernelOrder.length) {
      migrated = _kernelTypeFromName(_legacyKernelOrder[legacyValue]);
    }
    if (migrate) {
      if (migrated != null) {
        await prefs.setString(_playerKernelNameKey, migrated.name);
      }
      await prefs.remove(_legacyPlayerKernelTypeKey);
      debugPrint(
        '[PlayerFactory] 迁移旧内核设置: $legacyValue -> '
        '${migrated?.name ?? "(无效，使用默认)"}',
      );
    }
    return migrated;
  }

  // 初始化方法，在应用启动时调用
  static Future<void> initialize() async {
    if (kIsWeb) {
      _cachedKernelType = PlayerKernelType.videoPlayer;
      _cachedPrecacheBufferSizeMb = defaultPrecacheBufferSizeMb;
      _hasLoadedSettings = true;
      debugPrint('[PlayerFactory] Web平台，强制使用 Video Player 内核');
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final storedKernelType = await _readStoredKernelType(
        prefs,
        migrate: true,
      );
      final bufferSizeMb = prefs.getInt(_precacheBufferSizeKey);
      final macOSNativeVideoEnabled =
          prefs.getBool(_macOSNativeVideoEnabledKey) ?? false;
      final androidAudioOutput =
          prefs.getString(_androidAudioOutputKey) ?? 'opensles';
      final erikaAndroidOutputModeIndex = prefs.getInt(
        _erikaAndroidOutputModeKey,
      );

      if (storedKernelType != null &&
          _isKernelSupportedOnCurrentPlatform(storedKernelType)) {
        _cachedKernelType = storedKernelType;
      } else {
        _cachedKernelType = _defaultKernelType;
        debugPrint(
          '[PlayerFactory] 无有效内核设置，使用默认: '
          '${_defaultKernelType.name}',
        );
      }
      _cachedPrecacheBufferSizeMb = _clampPrecacheBufferSizeMb(
        bufferSizeMb ?? defaultPrecacheBufferSizeMb,
      );
      _cachedMacOSNativeVideoEnabled = _isWindows ? false : macOSNativeVideoEnabled;
      _mpvOwnsPlaybackAtStart ??= _defaultMpvOwns();
      _dropOldWindowsOutputKeys(prefs);
      MediaKitPlayerAdapter.setMpvOwnsPlayback(_mpvOwnsPlaybackAtStart!);
      _mpvOwnsCircle ??= prefs.getBool(_mpvOwnsCircleKey) ?? true;   // 默认开，设置里能关
      MediaKitPlayerAdapter.setMacOSNativeVideoPreference(
        _cachedMacOSNativeVideoEnabled || _mpvOwnsPlaybackAtStart!,
      );
      _cachedAndroidAudioOutput = androidAudioOutput;
      _cachedErikaAndroidOutputMode = _decodeErikaAndroidOutputMode(
        erikaAndroidOutputModeIndex,
      );
      _cachedCustomPlayerUA =
          prefs.getString(SettingsKeys.customPlayerUA) ?? '';
      _cachedHttpProxy =
          (prefs.getString(SettingsKeys.playerHttpProxy) ?? '').trim();
      AppHttpProxy.set(_cachedHttpProxy);

      _hasLoadedSettings = true;
    } catch (e) {
      debugPrint('[PlayerFactory] 初始化读取设置出错: $e');
      _cachedKernelType = _defaultKernelType;
      _cachedPrecacheBufferSizeMb = defaultPrecacheBufferSizeMb;
      _cachedMacOSNativeVideoEnabled = false;
      _cachedAndroidAudioOutput = 'opensles';
      _cachedErikaAndroidOutputMode = PlayerErikaAndroidOutputMode.sdr;
      _cachedCustomPlayerUA = '';
      _cachedHttpProxy = '';
      AppHttpProxy.clear();
      MediaKitPlayerAdapter.setMacOSNativeVideoPreference(false);
      _hasLoadedSettings = true;
    }
  }

  // 同步加载设置
  static void _loadSettingsSync() {
    try {
      // 这里没有真正同步，仅使用默认值，确保后续异步加载会更新缓存值
      _cachedKernelType = _defaultKernelType;
      _cachedPrecacheBufferSizeMb = defaultPrecacheBufferSizeMb;
      _cachedMacOSNativeVideoEnabled = false;
      _cachedAndroidAudioOutput = 'opensles';
      _cachedErikaAndroidOutputMode = PlayerErikaAndroidOutputMode.sdr;
      _cachedCustomPlayerUA = '';
      _cachedHttpProxy = '';
      AppHttpProxy.clear();
      _mpvOwnsPlaybackAtStart ??= _defaultMpvOwns();
      MediaKitPlayerAdapter.setMpvOwnsPlayback(_mpvOwnsPlaybackAtStart!);
      MediaKitPlayerAdapter.setMacOSNativeVideoPreference(
        _cachedMacOSNativeVideoEnabled || _mpvOwnsPlaybackAtStart!,
      );
      _hasLoadedSettings = true;

      // 异步加载正确设置并更新缓存
      SharedPreferences.getInstance().then((prefs) async {
        final storedKernelType = await _readStoredKernelType(
          prefs,
          migrate: false,
        );
        final bufferSizeMb = prefs.getInt(_precacheBufferSizeKey);
        final macOSNativeVideoEnabled =
            prefs.getBool(_macOSNativeVideoEnabledKey) ?? false;
        final androidAudioOutput =
            prefs.getString(_androidAudioOutputKey) ?? 'opensles';
        final erikaAndroidOutputModeIndex = prefs.getInt(
          _erikaAndroidOutputModeKey,
        );
        if (storedKernelType != null &&
            _isKernelSupportedOnCurrentPlatform(storedKernelType)) {
          _cachedKernelType = storedKernelType;
          debugPrint(
            '[PlayerFactory] 异步更新内核设置: ${_cachedKernelType.toString()}',
          );
        }
        if (bufferSizeMb != null) {
          _cachedPrecacheBufferSizeMb = _clampPrecacheBufferSizeMb(
            bufferSizeMb,
          );
        }
        _cachedMacOSNativeVideoEnabled = _isWindows ? false : macOSNativeVideoEnabled;
        _mpvOwnsPlaybackAtStart ??= _defaultMpvOwns();
        _dropOldWindowsOutputKeys(prefs);
        MediaKitPlayerAdapter.setMpvOwnsPlayback(_mpvOwnsPlaybackAtStart!);
        _mpvOwnsCircle ??= prefs.getBool(_mpvOwnsCircleKey) ?? true;   // 默认开，设置里能关
        MediaKitPlayerAdapter.setMacOSNativeVideoPreference(
          _cachedMacOSNativeVideoEnabled || _mpvOwnsPlaybackAtStart!,
        );
        _cachedAndroidAudioOutput = androidAudioOutput;
        _cachedErikaAndroidOutputMode = _decodeErikaAndroidOutputMode(
          erikaAndroidOutputModeIndex,
        );
        _cachedCustomPlayerUA =
            prefs.getString(SettingsKeys.customPlayerUA) ?? '';
        _cachedHttpProxy =
            (prefs.getString(SettingsKeys.playerHttpProxy) ?? '').trim();
        AppHttpProxy.set(_cachedHttpProxy);
      });

      debugPrint(
        '[PlayerFactory] 同步设置临时默认值: '
        '${_defaultKernelType.name}',
      );
    } catch (e) {
      debugPrint('[PlayerFactory] 同步加载设置出错: $e');
      _cachedKernelType = _defaultKernelType;
      _cachedPrecacheBufferSizeMb = defaultPrecacheBufferSizeMb;
      _cachedAndroidAudioOutput = 'opensles';
      _cachedErikaAndroidOutputMode = PlayerErikaAndroidOutputMode.sdr;
    }
  }

  // 获取当前内核设置
  static PlayerKernelType getKernelType() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedKernelType ?? _defaultKernelType;
  }

  static PlayerKernelType get _defaultKernelType =>
      !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.linux &&
              ErikaPlayerAdapter.linuxBuildEnabled
          ? PlayerKernelType.erika
          : PlayerKernelType.mediaKit;

  static bool _isKernelSupportedOnCurrentPlatform(PlayerKernelType type) {
    if (kIsWeb) return type == PlayerKernelType.videoPlayer;
    if (type == PlayerKernelType.erika) return isErikaKernelSupported;
    if (type == PlayerKernelType.videoPlayer) {
      return isVideoPlayerKernelSupported;
    }
    return true;
  }

  /// 获取自定义播放器 User-Agent（空字符串 = 用内核默认 UA）。
  static String getCustomPlayerUA() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedCustomPlayerUA;
  }

  /// 设置一次性 User-Agent（仅下一次打开视频时生效，不持久化，用后即清）。
  /// 优先级高于 [getCustomPlayerUA] 的持久 UA。空字符串清除一次性 UA。
  static void setOneTimeUA(String ua) {
    final resolved = ua.trim();
    _oneTimeUA = resolved.isEmpty ? null : resolved;
  }

  /// 消费一次性 UA：返回并清除。未设置返回 null（调用方回退到持久 UA）。
  static String? consumeOneTimeUA() {
    final v = _oneTimeUA;
    _oneTimeUA = null;
    return v;
  }

  /// 获取一次性 UA（不消费，供 UI 预填）。未设置返回 null。
  static String? getOneTimeUA() => _oneTimeUA;

  static void applyUserAgentForNextOpen(void Function(String) setUserAgent) {
    setUserAgent(consumeOneTimeUA() ?? getCustomPlayerUA());
  }

  static int _clampPrecacheBufferSizeMb(int value) {
    return value
        .clamp(minPrecacheBufferSizeMb, maxPrecacheBufferSizeMb)
        .toInt();
  }

  static int getPrecacheBufferSizeMb() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedPrecacheBufferSizeMb;
  }

  static bool getMacOSNativeVideoEnabled() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedMacOSNativeVideoEnabled;
  }

  /// 这次运行是不是由 mpv 接管播放（mpv 开自己的窗口，做成摩多窗口的子窗口，画面、控制条、键鼠都归它）。Windows 上
  /// 总是（只有这一条路），只在标准内核（Media Kit）下起作用。其他平台不变。
  static bool get mpvOwnsPlayback => _mpvOwnsPlaybackAtStart ??= _defaultMpvOwns();

  static bool get _isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static bool _defaultMpvOwns() => _isWindows;

  /// 以前 Windows 上那两个试验开关（「原生视频输出」「由 mpv 接管播放」）存的值：不管原来开没开，现在都是 mpv 接管，
  /// 删掉免得以后误读。macOS 的原生视频开关不动。
  static void _dropOldWindowsOutputKeys(SharedPreferences prefs) {
    if (!_isWindows) return;
    for (final key in const [_mpvOwnsPlaybackKey, _macOSNativeVideoEnabledKey]) {
      if (prefs.containsKey(key)) unawaited(prefs.remove(key));
    }
  }

  /// 由 mpv 接管播放时，返回和展开放圆形过渡（试验，默认关，改了马上生效）。
  static const String _mpvOwnsCircleKey = 'mpv_owns_circle';
  static bool? _mpvOwnsCircle;
  static bool get mpvOwnsCircle {
    if (!_hasLoadedSettings) _loadSettingsSync();
    return _mpvOwnsCircle ?? true;
  }

  static Future<void> saveMpvOwnsCircle(bool enabled) async {
    _mpvOwnsCircle = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_mpvOwnsCircleKey, enabled);
    } catch (e) {
      debugPrint('[PlayerFactory] 保存圆形过渡设置出错: $e');
    }
  }

  static int getPrecacheBufferSizeBytes() {
    return getPrecacheBufferSizeMb() * 1024 * 1024;
  }

  static Future<void> savePrecacheBufferSizeMb(int value) async {
    final resolved = _clampPrecacheBufferSizeMb(value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_precacheBufferSizeKey, resolved);
      _cachedPrecacheBufferSizeMb = resolved;
    } catch (e) {
      debugPrint('[PlayerFactory] 保存预缓存大小设置出错: $e');
    }
  }

  /// [hotSwap]：改完马上热切换内核（底座原来的做法）。摩多在 Windows 上传 false：热切换接不上原生视频窗口，
  /// 改成重启以后生效。
  static Future<void> saveMacOSNativeVideoEnabled(bool enabled, {bool hotSwap = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_macOSNativeVideoEnabledKey, enabled);
      final previous = _cachedMacOSNativeVideoEnabled;
      _cachedMacOSNativeVideoEnabled = enabled;
      // 不热切换时（Windows）这次运行里的播放器保持原样，下次启动读设置再生效。
      if (hotSwap) MediaKitPlayerAdapter.setMacOSNativeVideoPreference(enabled);
      if (hotSwap &&
          previous != enabled &&
          (_cachedKernelType ?? getKernelType()) == PlayerKernelType.mediaKit) {
        _kernelChangeController.add(PlayerKernelType.mediaKit);
      }
    } catch (e) {
      debugPrint('[PlayerFactory] 保存 macOS 原生视频设置出错: $e');
    }
  }

  static String getAndroidAudioOutput() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedAndroidAudioOutput;
  }

  static Future<void> saveAndroidAudioOutput(String output) async {
    final resolved = (output == 'audiotrack') ? 'audiotrack' : 'opensles';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_androidAudioOutputKey, resolved);
      _cachedAndroidAudioOutput = resolved;
    } catch (e) {
      debugPrint('[PlayerFactory] 保存 Android 音频后端设置出错: $e');
    }
  }

  static PlayerErikaAndroidOutputMode getErikaAndroidOutputMode() {
    if (!_hasLoadedSettings) {
      _loadSettingsSync();
    }
    return _cachedErikaAndroidOutputMode;
  }

  static Future<void> saveErikaAndroidOutputMode(
    PlayerErikaAndroidOutputMode mode,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_erikaAndroidOutputModeKey, mode.index);
      final previous = _cachedErikaAndroidOutputMode;
      _cachedErikaAndroidOutputMode = mode;
      if (previous != mode &&
          (_cachedKernelType ?? getKernelType()) == PlayerKernelType.erika) {
        _kernelChangeController.add(PlayerKernelType.erika);
      }
    } catch (e) {
      debugPrint(
        '[PlayerFactory] Failed to save Erika Android output mode: $e',
      );
    }
  }

  static PlayerErikaAndroidOutputMode _decodeErikaAndroidOutputMode(
    int? index,
  ) {
    if (index != null &&
        index >= 0 &&
        index < PlayerErikaAndroidOutputMode.values.length) {
      return PlayerErikaAndroidOutputMode.values[index];
    }
    return PlayerErikaAndroidOutputMode.sdr;
  }

  /// 保存自定义播放器 User-Agent。空字符串表示用内核默认 UA。
  /// 即时生效于"下一次打开视频"（当前正在播放的视频不会重新请求）。
  static Future<void> saveCustomPlayerUA(String ua) async {
    final resolved = ua.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(SettingsKeys.customPlayerUA, resolved);
      _cachedCustomPlayerUA = resolved;
      debugPrint(
        '[PlayerFactory] 已保存自定义播放器 UA: '
        '${resolved.isEmpty ? "(空=默认)" : resolved}',
      );
    } catch (e) {
      debugPrint('[PlayerFactory] 保存自定义播放器 UA 出错: $e');
    }
  }

  static String getHttpProxy() {
    if (!_hasLoadedSettings) _loadSettingsSync();
    return _cachedHttpProxy;
  }

  static Future<void> saveHttpProxy(String proxy) async {
    final resolved = AppHttpProxy.validate(proxy)?.toString() ?? '';
    final changed = resolved != _cachedHttpProxy;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(SettingsKeys.playerHttpProxy, resolved);
    _cachedHttpProxy = resolved;
    AppHttpProxy.set(resolved);
    final kernelType = _cachedKernelType ?? _defaultKernelType;
    if (changed && !kIsWeb && supportsPlayerHttpProxy(kernelType)) {
      _kernelChangeController.add(kernelType);
    }
  }

  // 创建播放器实例
  AbstractPlayer createPlayer({PlayerKernelType? kernelType}) {
    // 如果是Web平台，强制使用VideoPlayer
    if (kIsWeb) {
      debugPrint('[PlayerFactory] Web 强制创建 Video Player 播放器');
      return VideoPlayerAdapter();
    }

    // 如果没有指定内核类型，从缓存或设置中读取
    kernelType ??= getKernelType();
    if (!_isKernelSupportedOnCurrentPlatform(kernelType)) {
      debugPrint(
        '[PlayerFactory] ${kernelType.name} 不支持当前平台，回退到 '
        '${_defaultKernelType.name}',
      );
      kernelType = _defaultKernelType;
    }
    switch (kernelType) {
      case PlayerKernelType.videoPlayer:
        debugPrint('[PlayerFactory] 创建 Video Player 播放器');
        return VideoPlayerAdapter();
      case PlayerKernelType.mediaKit:
        return MediaKitPlayerAdapter(
          bufferSize: getPrecacheBufferSizeBytes(),
          androidAudioOutput: getAndroidAudioOutput(),
          httpProxy: getHttpProxy(),
        );
      case PlayerKernelType.erika:
        debugPrint('[PlayerFactory] 创建 Erika 播放器');
        return ErikaPlayerAdapter(
          androidOutputMode: getErikaAndroidOutputMode(),
        );
      // case PlayerKernelType.otherPlayer:
      //   // return OtherPlayerAdapter(ThirdPartyPlayerApi());
      //   throw UnimplementedError('Other player types not yet supported.');
    }
  }

  // 保存内核设置
  static Future<void> saveKernelType(PlayerKernelType type) async {
    if (kIsWeb) {
      debugPrint('[PlayerFactory] Web 不支持更改播放器内核');
      return;
    }
    if (!_isKernelSupportedOnCurrentPlatform(type)) {
      debugPrint('[PlayerFactory] ${type.name} 不支持当前平台，忽略内核切换');
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playerKernelNameKey, type.name);
      await prefs.remove(_legacyPlayerKernelTypeKey);
      _cachedKernelType = type;
      debugPrint('[PlayerFactory] 保存内核设置: ${type.toString()}');

      // 更新系统资源监视器的播放器内核类型
      String kernelTypeName;
      switch (type) {
        case PlayerKernelType.videoPlayer:
          kernelTypeName = "Video Player";
          break;
        case PlayerKernelType.mediaKit:
          kernelTypeName = "Libmpv";
          break;
        case PlayerKernelType.erika:
          kernelTypeName = "Erika";
          break;
      }

      // 设置显示名称
      SystemResourceMonitor().setPlayerKernelType(kernelTypeName);

      // 确保完整更新监视器显示 - 调用更新方法
      SystemResourceMonitor().updatePlayerKernelType();

      // 广播内核切换事件
      _kernelChangeController.add(type);
    } catch (e) {
      debugPrint('[PlayerFactory] 保存内核设置出错: $e');
    }
  }
}
