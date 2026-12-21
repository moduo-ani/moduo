import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_known_folders.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_windows/shared_preferences_windows.dart';

/// 摩多 ⑨A：MODUO_PROFILE 独立配置。最重要的一条：没设环境变量时什么都不变。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalProvider;
  late _FakePathProvider fake;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('moduo_profile_test_');
    originalProvider = PathProviderPlatform.instance;
    fake = _FakePathProvider(tempDir.path);
    PathProviderPlatform.instance = fake;
    MoProfile.debugReset();
  });

  tearDown(() {
    MoProfile.debugReset();
    PathProviderPlatform.instance = originalProvider;
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('parse', () {
    test('没设或空串 → 默认配置', () {
      expect(MoProfile.parse(null), isNull);
      expect(MoProfile.parse(''), isNull);
      expect(MoProfile.parse('   '), isNull);
    });

    test('合法的名字', () {
      expect(MoProfile.parse('test'), 'test');
      expect(MoProfile.parse('a-1'), 'a-1');
      expect(MoProfile.parse(' test2 '), 'test2');
      expect(MoProfile.parse('x' * 32), 'x' * 32);
    });

    test('不合法的名字抛异常', () {
      for (final bad in [
        'Test',
        '../x',
        r'a\b',
        'a/b',
        '-a',
        'a_b',
        'a.b',
        'a b',
        '测试',
        'x' * 33,
      ]) {
        expect(() => MoProfile.parse(bad), throwsA(isA<MoProfileException>()),
            reason: bad);
      }
    });
  });

  group('没设环境变量：和以前完全一样', () {
    test('install 不替换 path_provider、不改偏好文件位置', () async {
      await MoProfile.install(environment: const {}, isWindowsOverride: true);
      expect(MoProfile.isDefault, isTrue);
      expect(MoProfile.name, isNull);
      expect(identical(PathProviderPlatform.instance, fake), isTrue);
      expect(SharedPreferencesWindows.directoryOverride, isNull);
    });

    test('空串等同没设', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': ''}, isWindowsOverride: true);
      expect(MoProfile.isDefault, isTrue);
      expect(identical(PathProviderPlatform.instance, fake), isTrue);
      expect(SharedPreferencesWindows.directoryOverride, isNull);
    });

    test('名字、端口、标题都是原来的值', () async {
      await MoProfile.install(environment: const {}, isWindowsOverride: true);
      expect(MoProfile.documentsDirName, 'moduo');
      expect(MoProfile.instanceFileName('lock'), 'moduo_instance.lock');
      expect(MoProfile.instanceFileName('json'), 'moduo_instance.json');
      expect(MoProfile.instanceAppId, 'moduo');
      expect(MoProfile.windowTitle('摩多'), '摩多');
      expect(MoProfile.suffixed('Moduo'), 'Moduo');
      expect(MoProfile.defaultWebServerPort, 1280);
      expect(MoProfile.lanDiscoveryEnabled, isTrue);
      expect(MoProfile.remoteAccessLoopbackOnly, isFalse);
    });

    test('数据目录仍是 Documents/moduo，应用数据目录不变', () async {
      await MoProfile.install(environment: const {}, isWindowsOverride: true);
      final dir = await StorageService.getAppStorageDirectory();
      expect(p.normalize(dir.path),
          p.normalize(p.join(fake.documents, 'moduo')));
      final support = await getApplicationSupportDirectory();
      expect(p.normalize(support.path), p.normalize(fake.support));
    }, skip: !Platform.isWindows ? '只在 Windows 上走这条路径' : false);

    test('截图默认目录仍是 图片\\Moduo', () async {
      await MoProfile.install(environment: const {}, isWindowsOverride: true);
      final shots = moDefaultScreenshotDirectory();
      expect(shots, isNotNull);
      expect(p.basename(shots!), 'Moduo');
    }, skip: !Platform.isWindows ? '只在 Windows 上有' : false);
  });

  group('MODUO_PROFILE=test', () {
    test('应用数据和缓存目录换成兄弟目录，并且建好', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'test'},
          isWindowsOverride: true);
      expect(MoProfile.name, 'test');
      expect(PathProviderPlatform.instance, isA<MoProfilePathProvider>());

      final support = await getApplicationSupportDirectory();
      expect(p.normalize(support.path), p.normalize('${fake.support}-test'));
      expect(Directory(support.path).existsSync(), isTrue);
      expect(SharedPreferencesWindows.directoryOverride, support.path);

      final cache = await getApplicationCacheDirectory();
      expect(p.normalize(cache.path), p.normalize('${fake.cache}-test'));

      // 文档、临时目录不改（数据目录名由 StorageService 决定）。
      final docs = await getApplicationDocumentsDirectory();
      expect(p.normalize(docs.path), p.normalize(fake.documents));
      final tmp = await getTemporaryDirectory();
      expect(p.normalize(tmp.path), p.normalize(fake.temp));
    });

    test('名字都带上配置名', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'test'},
          isWindowsOverride: true);
      expect(MoProfile.documentsDirName, 'moduo-test');
      expect(MoProfile.instanceFileName('lock'), 'moduo_instance-test.lock');
      expect(MoProfile.instanceFileName('json'), 'moduo_instance-test.json');
      expect(MoProfile.instanceAppId, 'moduo-test');
      expect(MoProfile.windowTitle('摩多'), '摩多 [test]');
      expect(MoProfile.defaultWebServerPort, 1290);
      expect(MoProfile.lanDiscoveryEnabled, isFalse);
      expect(MoProfile.remoteAccessLoopbackOnly, isTrue);
    });

    test('不同配置的锁文件名互不相同', () {
      final names = <String>{};
      for (final profile in [null, 'test', 'test2', 'a']) {
        MoProfile.debugSetName(profile);
        names.add(MoProfile.instanceFileName('lock'));
        names.add(MoProfile.instanceFileName('json'));
      }
      expect(names, hasLength(8));
    });

    test('数据目录是 Documents/moduo-test', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'test'},
          isWindowsOverride: true);
      final dir = await StorageService.getAppStorageDirectory();
      expect(p.normalize(dir.path),
          p.normalize(p.join(fake.documents, 'moduo-test')));
      expect(dir.existsSync(), isTrue);
      expect(Directory(p.join(fake.documents, 'moduo')).existsSync(), isFalse);
      final logs = await StorageService.getCacheDirectory();
      expect(p.isWithin(dir.path, logs.path), isTrue);
    }, skip: !Platform.isWindows ? '只在 Windows 上走这条路径' : false);

    test('截图默认目录是 图片\\Moduo-test', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'test'},
          isWindowsOverride: true);
      expect(p.basename(moDefaultScreenshotDirectory()!), 'Moduo-test');
    }, skip: !Platform.isWindows ? '只在 Windows 上有' : false);

    test('不合法的值：抛异常，状态保持默认', () async {
      await expectLater(
        MoProfile.install(
            environment: const {'MODUO_PROFILE': '../evil'},
            isWindowsOverride: true),
        throwsA(isA<MoProfileException>()),
      );
      expect(MoProfile.isDefault, isTrue);
      expect(identical(PathProviderPlatform.instance, fake), isTrue);
      expect(SharedPreferencesWindows.directoryOverride, isNull);
    });

    test('非 Windows：拒绝（偏好存储没接）', () async {
      await expectLater(
        MoProfile.install(
            environment: const {'MODUO_PROFILE': 'test'},
            isWindowsOverride: false),
        throwsA(isA<MoProfileException>()),
      );
      expect(MoProfile.isDefault, isTrue);
      expect(identical(PathProviderPlatform.instance, fake), isTrue);
    });

    test('重复 install 无效', () async {
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'test'},
          isWindowsOverride: true);
      final installed = PathProviderPlatform.instance;
      await MoProfile.install(
          environment: const {'MODUO_PROFILE': 'other'},
          isWindowsOverride: true);
      expect(MoProfile.name, 'test');
      expect(identical(PathProviderPlatform.instance, installed), isTrue);
    });
  });

  group('偏好文件按配置分开', () {
    test('directoryOverride 下读写互不相通', () async {
      final dirA = p.join(tempDir.path, 'Moduo');
      final dirB = p.join(tempDir.path, 'Moduo-test');

      SharedPreferencesWindows.directoryOverride = dirA;
      final storeA = SharedPreferencesWindows();
      expect(await storeA.setValue('String', 'flutter.who', 'default'), isTrue);

      SharedPreferencesWindows.directoryOverride = dirB;
      final storeB = SharedPreferencesWindows();
      expect(await storeB.getAll(), isEmpty,
          reason: '测试配置看不到默认配置的键');
      expect(await storeB.setValue('String', 'flutter.who', 'test'), isTrue);

      final fileA = File(p.join(dirA, 'shared_preferences.json'));
      final fileB = File(p.join(dirB, 'shared_preferences.json'));
      expect(jsonDecode(await fileA.readAsString())['flutter.who'], 'default');
      expect(jsonDecode(await fileB.readAsString())['flutter.who'], 'test');

      SharedPreferencesWindows.directoryOverride = dirA;
      final reloadA = SharedPreferencesWindows();
      expect((await reloadA.getAll())['flutter.who'], 'default');
    });
  });
}

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(String root)
      : support = p.join(root, 'Roaming', 'moduo', 'Moduo'),
        cache = p.join(root, 'Local', 'moduo', 'Moduo'),
        documents = p.join(root, 'Documents'),
        temp = p.join(root, 'Temp') {
    for (final dir in [support, cache, documents, temp]) {
      Directory(dir).createSync(recursive: true);
    }
  }

  final String support;
  final String cache;
  final String documents;
  final String temp;

  @override
  Future<String?> getApplicationSupportPath() async => support;

  @override
  Future<String?> getApplicationCachePath() async => cache;

  @override
  Future<String?> getApplicationDocumentsPath() async => documents;

  @override
  Future<String?> getTemporaryPath() async => temp;
}
