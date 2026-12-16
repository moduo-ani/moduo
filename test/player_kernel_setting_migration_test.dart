import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The kernel setting used to be stored as an enum index under
// 'player_kernel_type' with the order [mdk, videoPlayer, mediaKit, erika].
// It is now stored by name under 'player_kernel_name'.
const _legacyKey = 'player_kernel_type';
const _nameKey = 'player_kernel_name';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  Future<SharedPreferences> initializeWith(
    Map<String, Object> values, {
    TargetPlatform platform = TargetPlatform.windows,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    SharedPreferences.setMockInitialValues(values);
    await PlayerFactory.initialize();
    return SharedPreferences.getInstance();
  }

  test('fresh Windows and Android installs default to Media Kit', () async {
    for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
      final prefs = await initializeWith({}, platform: platform);
      expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit,
          reason: platform.name);
      expect(prefs.getString(_nameKey), isNull);
    }
  });

  test('a saved MDK setting migrates to Media Kit', () async {
    final prefs = await initializeWith({_legacyKey: 0});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
    expect(prefs.getString(_nameKey), 'mediaKit');
    expect(prefs.containsKey(_legacyKey), isFalse);
  });

  test('saved non-MDK settings keep their kernel', () async {
    var prefs = await initializeWith({_legacyKey: 2});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
    expect(prefs.getString(_nameKey), 'mediaKit');

    prefs = await initializeWith(
      {_legacyKey: 3},
      platform: TargetPlatform.android,
    );
    expect(PlayerFactory.getKernelType(), PlayerKernelType.erika);
    expect(prefs.getString(_nameKey), 'erika');
    expect(prefs.containsKey(_legacyKey), isFalse);

    prefs = await initializeWith(
      {_legacyKey: 1},
      platform: TargetPlatform.android,
    );
    expect(PlayerFactory.getKernelType(), PlayerKernelType.videoPlayer);
    expect(prefs.getString(_nameKey), 'videoPlayer');
  });

  test('Video Player falls back to Media Kit on Windows and Linux', () async {
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(PlayerFactory.isVideoPlayerKernelSupported, isFalse);
    }

    var prefs = await initializeWith({_legacyKey: 1});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
    // The stored choice is kept, so it still applies if synced elsewhere.
    expect(prefs.getString(_nameKey), 'videoPlayer');

    prefs = await initializeWith({_nameKey: 'videoPlayer'});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);

    // Selecting it is refused on these platforms.
    prefs = await initializeWith({});
    await PlayerFactory.saveKernelType(PlayerKernelType.videoPlayer);
    expect(prefs.getString(_nameKey), isNull);
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
  });

  test('invalid legacy values fall back to the default and are dropped',
      () async {
    final prefs = await initializeWith({_legacyKey: 99});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
    expect(prefs.containsKey(_legacyKey), isFalse);
    expect(prefs.getString(_nameKey), isNull);
  });

  test('the name key wins over a stale legacy index', () async {
    final prefs = await initializeWith(
      {_nameKey: 'erika', _legacyKey: 1},
      platform: TargetPlatform.android,
    );
    expect(PlayerFactory.getKernelType(), PlayerKernelType.erika);
    expect(prefs.getString(_nameKey), 'erika');
  });

  // Windows 上不带 Erika：存着 Erika 的设置（新的按名字存、旧的按序号存）启动时落回默认内核，不报错
  test('a saved Erika setting falls back to Media Kit on Windows', () async {
    expect(PlayerFactory.isErikaKernelSupported, isTrue); // 测试默认平台是 Android
    await initializeWith({_nameKey: 'erika'});
    expect(PlayerFactory.isErikaKernelSupported, isFalse);
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);

    final prefs = await initializeWith({_legacyKey: 3});
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
    expect(prefs.containsKey(_legacyKey), isFalse);
  });

  test('saving a kernel stores its name and removes the legacy key', () async {
    final prefs = await initializeWith({_legacyKey: 3});
    await PlayerFactory.saveKernelType(PlayerKernelType.mediaKit);
    expect(prefs.getString(_nameKey), 'mediaKit');
    expect(prefs.containsKey(_legacyKey), isFalse);
    expect(PlayerFactory.getKernelType(), PlayerKernelType.mediaKit);
  });
}
