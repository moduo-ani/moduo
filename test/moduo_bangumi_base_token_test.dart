import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/services/backup_category.dart';
import 'package:nipaplay/services/bangumi_api_service.dart';
import 'package:nipaplay/services/full_backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 审查第 8 条：底座的 Bangumi 服务不碰令牌；备份不带、恢复丢掉令牌和连接信息。
const _token = 'tok_BASE_0123456789abcdef';

Map<String, Object> _legacy() => {
      'bangumi_access_token': _token,
      'bangumi_user_info': jsonEncode({'id': 7, 'username': 'acheng'}),
      'bangumi_logged_in': true,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('底座 BangumiApiService：不读偏好里的令牌、不算登录；保存令牌的入口不再写明文；要令牌的接口不发', () async {
    SharedPreferences.setMockInitialValues(_legacy());
    await BangumiApiService.initialize();
    expect(BangumiApiService.isLoggedIn, isFalse);
    expect(BangumiApiService.accessToken, isNull);
    expect(BangumiApiService.userInfo, isNull);
    SharedPreferences.setMockInitialValues({});
    final r = await BangumiApiService.saveAccessToken(_token);
    expect(r['success'], isFalse);
    final prefs = await SharedPreferences.getInstance();
    for (final k in MoBangumiAccount.legacyKeys) {
      expect(prefs.containsKey(k), isFalse, reason: k);
    }
    final c = await BangumiApiService.getUserCollection(1, username: 'acheng');
    expect(c['success'], isFalse);
  });

  test('备份：偏好和账号里都没有令牌、底座的三个键和摩多的连接信息；凭据存储里的东西不进备份', () async {
    SharedPreferences.setMockInitialValues({
      ..._legacy(),
      MoBangumiAccount.prefsKey: jsonEncode({'user': {'id': 7, 'username': 'acheng'}}),
      'some_setting': 3,
    });
    final store = MoSecretStore.memory();
    await store.write(MoBangumiAccount.tokenKey, _token);
    MoSecretStore.debugOverride = store;
    addTearDown(() => MoSecretStore.debugOverride = null);
    final data = await FullBackupService().collectBackupData(categories: {BackupCategory.preferences, BackupCategory.accounts});
    final encoded = json.encode(data);
    expect(encoded, isNot(contains(_token)));
    for (final k in FullBackupService.neverRestoredKeys) {
      expect(encoded, isNot(contains(k)), reason: k);
    }
    expect((data['accounts'] as Map).containsKey('bangumi'), isFalse);
    expect(encoded, contains('some_setting'));
  });

  test('恢复：旧备份里带的令牌（设置里的键、账号里的 accessToken）丢掉，不写进偏好', () async {
    SharedPreferences.setMockInitialValues({});
    final old = {
      'version': 2,
      'preferences': {
        'settings': {
          'bangumi_access_token': _token,
          'bangumi_logged_in': true,
          MoBangumiAccount.prefsKey: '{"user":{"id":7}}',
          'some_setting': 3,
        },
      },
      'accounts': {
        'bangumi': {'isLoggedIn': true, 'accessToken': _token, 'userInfo': {'id': 7}},
      },
    };
    await FullBackupService().restoreFromData(backupData: old, categories: {BackupCategory.preferences, BackupCategory.accounts});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('some_setting'), 3);
    for (final k in FullBackupService.neverRestoredKeys) {
      expect(prefs.containsKey(k), isFalse, reason: k);
    }
    expect(jsonEncode({for (final k in prefs.getKeys()) k: prefs.get(k)}), isNot(contains(_token)));
  });
}
