import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_credential_vault.dart';
import 'package:nipaplay/moduo/platform/mo_dpapi.dart';
import 'package:nipaplay/moduo/platform/mo_log_redactor.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/services/backup_category.dart';
import 'package:nipaplay/services/debug_log_service.dart';
import 'package:nipaplay/services/full_backup_service.dart';
import 'package:nipaplay/services/smb_service.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/auto_sync_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 摩多 ⑦c：凭据存储、迁移、导出不带密码、日志脱敏。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secret = 'S3cret-Pw_for-tests';
  const connId = '0b7e1f4e-1111-4222-8333-944455556666';

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('moduo_secret_test_');
  });

  tearDown(() {
    MoSecretStore.debugOverride = null;
    AutoSyncSettings.resetForTesting();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  MoSecretStore fileStore({MoSecretCodec codec = const MoReversibleTestCodec()}) =>
      MoSecretStore(
        codec: codec,
        locateFile: () async => File('${tempDir.path}/moduo_secrets.json'),
      );

  group('MoSecretStore', () {
    test('写入、读出、删除、按前缀列键', () async {
      final store = MoSecretStore.memory();
      await store.write('webdav.password.a', 'one');
      await store.update({'webdav.password.b': 'two', 'smb.password.c': 'x'});
      expect(await store.read('webdav.password.a'), 'one');
      expect(await store.read('webdav.password.b'), 'two');
      expect(
        (await store.keys(prefix: 'webdav.')).toSet(),
        {'webdav.password.a', 'webdav.password.b'},
      );
      await store.delete('webdav.password.a');
      expect(await store.read('webdav.password.a'), isNull);
      expect(await store.read('never.written'), isNull);
    });

    test('落盘后换一个实例（模拟重启）还能读出来，文件里没有明文', () async {
      final store = fileStore();
      await store.write('webdav.password.$connId', secret);

      final file = File('${tempDir.path}/moduo_secrets.json');
      expect(file.existsSync(), isTrue);
      final raw = file.readAsStringSync();
      expect(raw, isNot(contains(secret)));
      final decoded = json.decode(raw) as Map<String, dynamic>;
      expect(decoded['format'], 'moduo-secret-store');
      expect(decoded['version'], 1);
      expect(
        (decoded['entries'] as Map)['webdav.password.$connId'],
        startsWith('test:'),
      );
      expect(File('${file.path}.tmp').existsSync(), isFalse);

      final restarted = fileStore();
      expect(await restarted.read('webdav.password.$connId'), secret);
    });

    test('密文被挪到别的键下解不开（绑定键名），读返回 null', () async {
      final store = fileStore();
      await store.write('webdav.password.a', secret);
      final file = File('${tempDir.path}/moduo_secrets.json');
      final decoded = json.decode(file.readAsStringSync()) as Map<String, dynamic>;
      final entries = decoded['entries'] as Map<String, dynamic>;
      entries['webdav.password.b'] = entries['webdav.password.a'];
      file.writeAsStringSync(json.encode(decoded));

      final restarted = fileStore();
      expect(await restarted.read('webdav.password.a'), secret);
      expect(await restarted.read('webdav.password.b'), isNull);
    });

    test('文件坏了：另存一份，从空的开始，不覆盖原文件', () async {
      final file = File('${tempDir.path}/moduo_secrets.json');
      file.writeAsStringSync('{ not json');
      final store = fileStore();
      expect(await store.read('anything'), isNull);
      final aside = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('moduo_secrets.json.bad-'));
      expect(aside, hasLength(1));
      expect(aside.single.readAsStringSync(), '{ not json');
      await store.write('k', 'v');
      expect(await fileStore().read('k'), 'v');
    });

    test('加密失败时抛异常，内存状态不变', () async {
      final store = MoSecretStore.memory(codec: const _FailingCodec());
      await expectLater(
        store.write('k', 'v'),
        throwsA(isA<MoSecretStoreException>()),
      );
      expect(await store.read('k'), isNull);
    });

    test('不可用的存储：读返回 null，写抛异常', () async {
      final store = MoSecretStore.unavailable();
      expect(store.isAvailable, isFalse);
      expect(await store.read('k'), isNull);
      await expectLater(
        store.write('k', 'v'),
        throwsA(isA<MoSecretStoreException>()),
      );
    });

    test(
      'Windows DPAPI：能加解密、密文里没有明文、换键名解不开',
      () async {
        const codec = MoDpapiCodec();
        final sealed = codec.seal('webdav.password.a', secret);
        expect(sealed, startsWith('dpapi-v1:'));
        expect(sealed, isNot(contains(secret)));
        expect(
          utf8.decode(base64Decode(sealed.substring('dpapi-v1:'.length)),
              allowMalformed: true),
          isNot(contains(secret)),
        );
        expect(codec.open('webdav.password.a', sealed), secret);
        expect(
          () => codec.open('webdav.password.b', sealed),
          throwsA(isA<MoDpapiException>()),
        );

        final store = fileStore(codec: codec);
        await store.write('webdav.password.$connId', secret);
        expect(store.encryptsAtRest, isTrue);
        expect(await fileStore(codec: codec).read('webdav.password.$connId'),
            secret);
      },
      skip: Platform.isWindows ? false : 'DPAPI 只在 Windows 上有',
    );
  });

  group('MoConnectionSecretVault', () {
    test('明文搬进存储，第二次只从存储读（幂等）', () async {
      final store = MoSecretStore.memory();
      final vault = MoConnectionSecretVault('webdav', store: store);
      final first = await vault.hydrate({'a': secret, 'b': ''});
      expect(first.needsRewrite, isTrue);
      expect(first.migratedIds, {'a'});
      expect(first.passwords, {'a': secret, 'b': ''});
      expect(await store.read('webdav.password.a'), secret);

      final second = await vault.hydrate({'a': '', 'b': ''});
      expect(second.needsRewrite, isFalse);
      expect(second.passwords['a'], secret);
    });

    test('存储写不进去：保留明文，不丢密码', () async {
      final vault = MoConnectionSecretVault(
        'webdav',
        store: MoSecretStore.memory(codec: const _FailingCodec()),
      );
      final result = await vault.hydrate({'a': secret});
      expect(result.needsRewrite, isFalse);
      expect(result.plaintextIds, {'a'});
      expect(result.passwords['a'], secret);
      expect(await vault.persist({'a': secret}), {'a'});
    });

    test('保存空密码会删掉存储里的值；forget 删除', () async {
      final store = MoSecretStore.memory();
      final vault = MoConnectionSecretVault('smb', store: store);
      expect(await vault.persist({'a': secret, 'b': 'x'}), isEmpty);
      await vault.persist({'a': ''});
      expect(await store.read('smb.password.a'), isNull);
      await vault.forget(['b']);
      expect(await store.read('smb.password.b'), isNull);
    });
  });

  group('WebDAV 连接', () {
    Map<String, Object> legacyPrefs() => {
          'webdav_connections': json.encode([
            {
              'id': connId,
              'name': 'nas',
              'url': 'http://192.168.1.20:5244/dav/',
              'wanUrl': '',
              'username': 'moduo',
              'password': secret,
              'isConnected': true,
            },
          ]),
        };

    Future<String> savedConnectionsJson() async {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('webdav_connections')!;
    }

    test('toJson 不带密码，toRequestJson 带', () {
      final connection = WebDAVConnection(
        id: connId,
        name: 'nas',
        url: 'http://192.168.1.20/dav/',
        username: 'u',
        password: secret,
      );
      expect(connection.toJson().containsKey('password'), isFalse);
      expect(connection.toRequestJson()['password'], secret);
      expect(WebDAVConnection.fromJson(connection.toRequestJson()).password,
          secret);
    });

    test('启动时把旧的明文密码搬进存储，偏好文件里不再有密码；重启后仍可用', () async {
      SharedPreferences.setMockInitialValues(legacyPrefs());
      final store = fileStore();
      final vault = MoConnectionSecretVault('webdav', store: store);

      final service = WebDAVService.forTesting(secretVault: vault);
      await service.initialize();
      expect(service.connections.single.password, secret);
      expect(await savedConnectionsJson(), isNot(contains(secret)));
      expect(await savedConnectionsJson(), isNot(contains('password')));
      expect(await store.read('webdav.password.$connId'), secret);

      // 再初始化一次（幂等），再换一个服务实例（模拟重启）。
      await service.initialize();
      expect(service.connections.single.password, secret);
      store.debugForgetCache();
      final restarted = WebDAVService.forTesting(secretVault: vault);
      await restarted.initialize();
      expect(restarted.connections.single.password, secret);
      expect(restarted.connections.single.id, connId);
      expect(await savedConnectionsJson(), isNot(contains(secret)));
    });

    test('存储不可用时保留明文（迁移失败不丢连接、不丢密码）', () async {
      SharedPreferences.setMockInitialValues(legacyPrefs());
      final vault = MoConnectionSecretVault(
        'webdav',
        store: MoSecretStore.memory(codec: const _FailingCodec()),
      );
      final service = WebDAVService.forTesting(secretVault: vault);
      await service.initialize();
      expect(service.connections.single.password, secret);
      expect(await savedConnectionsJson(), contains(secret));
    });

    test('新加连接：偏好文件里没有密码；删除连接时一并删掉密码', () async {
      SharedPreferences.setMockInitialValues({});
      final store = MoSecretStore.memory();
      final service = WebDAVService.forTesting(
        connectionValidator: (connection) async => connection,
        secretVault: MoConnectionSecretVault('webdav', store: store),
      );
      await service.initialize();
      final ok = await service.upsertConnection(WebDAVConnection(
        id: connId,
        name: 'nas',
        url: 'http://127.0.0.1:18080/',
        username: 'moduo',
        password: secret,
      ));
      expect(ok, isTrue);
      expect(await savedConnectionsJson(), isNot(contains(secret)));
      expect(await store.read('webdav.password.$connId'), secret);

      await service.removeConnection('nas');
      expect(await store.read('webdav.password.$connId'), isNull);
    });

    test('外来记录不带密码时沿用本机同 id 同用户名的密码', () async {
      SharedPreferences.setMockInitialValues(legacyPrefs());
      final service = WebDAVService.forTesting(
        secretVault: MoConnectionSecretVault('webdav',
            store: MoSecretStore.memory()),
      );
      await service.initialize();
      final incoming = WebDAVConnection.fromJson(
        service.connections.single.toJson(),
      );
      expect(incoming.password, isEmpty);
      expect(service.withStoredPasswordIfMissing(incoming).password, secret);

      final otherUser = incoming.copyWith(username: 'someone-else');
      expect(service.withStoredPasswordIfMissing(otherUser).password, isEmpty);
    });

    test('备份和恢复：导出不带密码；恢复时沿用本机密码；本机没有的先列出来', () async {
      SharedPreferences.setMockInitialValues({
        ...legacyPrefs(),
        'incremental_sync_webdav_password': secret,
        'spoiler_ai_api_key': secret,
      });
      final store = MoSecretStore.memory();
      MoSecretStore.debugOverride = store;
      AutoSyncSettings.resetForTesting(secretStore: store);
      final validated = <WebDAVConnection>[];
      final service = WebDAVService.forTesting(
        connectionValidator: (connection) async {
          validated.add(connection);
          return connection.password.isEmpty ? null : connection;
        },
        secretVault: MoConnectionSecretVault('webdav', store: store),
      );
      await service.initialize();
      final backup = FullBackupService(webDavService: service);

      final data = await backup.collectBackupData(
        categories: {BackupCategory.preferences, BackupCategory.mediaLibraries},
      );
      final encoded = json.encode(data);
      expect(encoded, isNot(contains(secret)));

      final mediaLibraries = data['mediaLibraries'] as Map<String, dynamic>;
      final webdav = (mediaLibraries['webdavConnections'] as List).toList();
      webdav.add({
        'id': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        'name': 'from-other-device',
        'url': 'http://192.168.1.30/dav/',
        'wanUrl': '',
        'username': 'someone',
      });
      mediaLibraries['webdavConnections'] = webdav;

      await backup.restoreFromData(
        backupData: data,
        categories: {BackupCategory.mediaLibraries},
      );
      expect(
        validated.where((c) => c.id == connId).map((c) => c.password),
        everyElement(secret),
      );
      final restored = service.connections
          .firstWhere((c) => c.name == 'from-other-device');
      expect(restored.isConnected, isFalse);
      expect(service.connections.firstWhere((c) => c.id == connId).password,
          secret);
    });
  });

  group('SMB 连接', () {
    test('启动时搬走明文密码；toJson 不带密码', () async {
      SharedPreferences.setMockInitialValues({
        'smb_connections': json.encode([
          {
            'id': connId,
            'name': 'smb',
            'host': '192.168.1.40',
            'port': 445,
            'wanHost': '',
            'wanPort': 445,
            'username': 'moduo',
            'password': secret,
            'domain': '',
          },
        ]),
      });
      final store = MoSecretStore.memory();
      final service = SMBService.forTesting(
        secretVault: MoConnectionSecretVault('smb', store: store),
      );
      await service.initialize();
      expect(service.connections.single.password, secret);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('smb_connections'), isNot(contains(secret)));
      expect(await store.read('smb.password.$connId'), secret);
      expect(service.connections.single.toJson().containsKey('password'),
          isFalse);

      final restarted = SMBService.forTesting(
        secretVault: MoConnectionSecretVault('smb', store: store),
      );
      await restarted.initialize();
      expect(restarted.connections.single.password, secret);
    });
  });

  group('单个偏好键里的凭据', () {
    test('多端同步的 WebDAV 密码：旧明文搬走，新写入不进偏好文件', () async {
      SharedPreferences.setMockInitialValues({
        'incremental_sync_webdav_password': secret,
      });
      final store = MoSecretStore.memory();
      AutoSyncSettings.resetForTesting(secretStore: store);
      expect(await AutoSyncSettings.getPassword(), secret);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('incremental_sync_webdav_password'), isFalse);
      expect(await AutoSyncSettings.getPassword(), secret);

      await AutoSyncSettings.saveWebDavConfiguration(
        serverUrl: 'http://127.0.0.1:18080/',
        username: 'moduo',
        password: 'changed',
        remotePath: '/Moduo/sync',
        intervalMinutes: 30,
        categories: BackupCategory.values.toSet(),
        syncOnRecordChange: false,
      );
      expect(prefs.containsKey('incremental_sync_webdav_password'), isFalse);
      expect(await AutoSyncSettings.getPassword(), 'changed');
      expect(
        AutoSyncSettings.fullBackupPreferenceKeys,
        isNot(contains('incremental_sync_webdav_password')),
      );
    });

    test('存储不可用时照旧写偏好键', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final secretPref = MoPrefSecret(
        prefsKey: 'spoiler_ai_api_key',
        secretKey: 'spoiler_ai.api_key',
        store: MoSecretStore.unavailable(),
      );
      await secretPref.write(prefs, secret);
      expect(prefs.getString('spoiler_ai_api_key'), secret);
      expect(await secretPref.read(prefs), secret);
    });
  });

  group('日志脱敏', () {
    test('遮掉地址里的密码、认证头和凭据参数', () {
      expect(
        moRedactSecrets('GET http://moduo:$secret@127.0.0.1:18080/a.mkv'),
        'GET http://moduo:***@127.0.0.1:18080/a.mkv',
      );
      expect(
        moRedactSecrets('headers: {Authorization: Basic bW9kdW86dGVzdA==}'),
        isNot(contains('bW9kdW86dGVzdA==')),
      );
      expect(
        moRedactSecrets('url=https://emby/x?api_key=abc123&Static=true'),
        'url=https://emby/x?api_key=***&Static=true',
      );
      expect(moRedactSecrets('{"password": "$secret"}'),
          isNot(contains(secret)));
      expect(moRedactSecrets('tokenRequired: false'), 'tokenRequired: false');
      expect(moRedactSecrets('普通日志 192.168.1.2:5244'),
          '普通日志 192.168.1.2:5244');
    });

    test('DebugLogService 收进来的日志已脱敏', () {
      final service = DebugLogService.forTesting();
      service.addLog('打开 http://moduo:$secret@127.0.0.1:18080/x.mkv');
      expect(service.logEntries.last.message, isNot(contains(secret)));
      expect(service.exportLogs(), isNot(contains(secret)));
    });
  });
}

class _FailingCodec extends MoSecretCodec {
  const _FailingCodec();

  @override
  String get scheme => 'fail';

  @override
  bool get encrypts => true;

  @override
  String seal(String key, String plaintext) =>
      throw StateError('模拟加密失败');

  @override
  String open(String key, String sealed) => throw StateError('模拟解密失败');
}
