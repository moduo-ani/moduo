import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nipaplay/moduo/platform/mo_secret_store.dart';

/// 连接类密码（WebDAV、SMB）在偏好文件和 [MoSecretStore] 之间怎么搬。
///
/// 规则：
/// 1. 偏好文件里的连接记录不再带密码；密码按 `<namespace>.password.<连接 id>`
///    存进凭据存储。
/// 2. 加载时发现记录里还有明文密码（旧版本写的，或者上次加密失败留下的）：
///    先写进凭据存储，**写成功之后**调用方才重写偏好文件把明文去掉；写失败就
///    原样保留明文，下次启动再试。偏好文件里的明文比凭据存储里的值新，以明文为准。
/// 3. 保存时先写凭据存储；写失败的连接在偏好文件里继续保留明文（不丢密码）。
/// 4. 删除连接时删掉对应的密码。
///
/// 反复执行是安全的：第二次加载时记录里已经没有明文，只会从凭据存储读。
class MoConnectionSecretVault {
  MoConnectionSecretVault(this.namespace, {MoSecretStore? store})
      : _store = store;

  final String namespace;
  final MoSecretStore? _store;

  MoSecretStore get store => _store ?? MoSecretStore.instance;

  String keyFor(String connectionId) => '$namespace.password.$connectionId';

  /// [passwordsInPrefs]：连接 id → 偏好文件记录里读到的密码（没有就是空串）。
  Future<MoSecretHydration> hydrate(Map<String, String> passwordsInPrefs) async {
    final passwords = <String, String>{};
    final toMigrate = <String, String>{};
    for (final entry in passwordsInPrefs.entries) {
      if (entry.value.isNotEmpty) {
        toMigrate[entry.key] = entry.value;
        passwords[entry.key] = entry.value;
      }
    }

    var migrated = <String>{};
    var stillPlain = <String>{};
    if (!store.isAvailable) {
      // 这个平台还没有系统加密存储：保持原来的做法，密码留在偏好文件里。
      return MoSecretHydration(
        passwords: Map.fromEntries(passwordsInPrefs.entries),
        migratedIds: const {},
        plaintextIds: toMigrate.keys.toSet(),
      );
    }
    if (toMigrate.isNotEmpty) {
      try {
        await store.update({
          for (final entry in toMigrate.entries) keyFor(entry.key): entry.value,
        });
        migrated = toMigrate.keys.toSet();
      } catch (e) {
        stillPlain = toMigrate.keys.toSet();
        debugPrint('[MoCredentialVault] $namespace: ${toMigrate.length} 个密码'
            '暂时搬不进凭据存储，先保留原样（${e.runtimeType}）');
      }
    }

    for (final id in passwordsInPrefs.keys) {
      if (passwords.containsKey(id)) continue;
      passwords[id] = await store.read(keyFor(id)) ?? '';
    }

    if (migrated.isNotEmpty) {
      debugPrint('[MoCredentialVault] $namespace: 已把 ${migrated.length} 个'
          '明文密码搬进凭据存储');
    }
    return MoSecretHydration(
      passwords: passwords,
      migratedIds: migrated,
      plaintextIds: stillPlain,
    );
  }

  /// 保存前调用。返回写进凭据存储失败、需要在偏好文件里保留明文的连接 id。
  Future<Set<String>> persist(Map<String, String> passwordsById) async {
    final plainIds = passwordsById.entries
        .where((entry) => entry.value.isNotEmpty)
        .map((entry) => entry.key)
        .toSet();
    if (!store.isAvailable) return plainIds;
    final changes = <String, String?>{
      for (final entry in passwordsById.entries)
        keyFor(entry.key): entry.value.isEmpty ? null : entry.value,
    };
    try {
      await store.update(changes);
      return const <String>{};
    } catch (e) {
      debugPrint('[MoCredentialVault] $namespace: 写凭据存储失败，'
          '密码先留在偏好文件里（${e.runtimeType}）');
      return plainIds;
    }
  }

  /// 删除连接后调用。
  Future<void> forget(Iterable<String> connectionIds) async {
    final ids = connectionIds.toSet();
    if (ids.isEmpty || !store.isAvailable) return;
    try {
      await store.update({for (final id in ids) keyFor(id): null});
    } catch (e) {
      debugPrint('[MoCredentialVault] $namespace: 删除密码失败（${e.runtimeType}）');
    }
  }
}

class MoSecretHydration {
  const MoSecretHydration({
    required this.passwords,
    required this.migratedIds,
    required this.plaintextIds,
  });

  /// 连接 id → 密码（搬好的，或者从凭据存储读出来的；都没有是空串）。
  final Map<String, String> passwords;

  /// 这次从明文搬进凭据存储的连接：调用方要重写偏好文件去掉明文。
  final Set<String> migratedIds;

  /// 没搬成、偏好文件里要继续保留明文的连接。
  final Set<String> plaintextIds;

  bool get needsRewrite => migratedIds.isNotEmpty;
}

/// 单个偏好键里的凭据（多端同步的 WebDAV 密码、防剧透 AI 的 API Key）。
///
/// 读：偏好文件里还有旧的明文 → 搬进凭据存储，成功后删掉偏好键；搬不成就
/// 继续用明文。写：先写凭据存储，成功后删掉偏好键；失败就照旧写偏好键。
class MoPrefSecret {
  const MoPrefSecret({
    required this.prefsKey,
    required this.secretKey,
    MoSecretStore? store,
  }) : _store = store;

  final String prefsKey;
  final String secretKey;
  final MoSecretStore? _store;

  MoSecretStore get store => _store ?? MoSecretStore.instance;

  Future<String> read(SharedPreferences prefs) async {
    final legacy = prefs.getString(prefsKey);
    if (!store.isAvailable) return legacy ?? '';
    if (legacy != null && legacy.isNotEmpty) {
      try {
        await store.write(secretKey, legacy);
        await prefs.remove(prefsKey);
        debugPrint('[MoCredentialVault] 已把 $prefsKey 搬进凭据存储');
      } catch (e) {
        debugPrint('[MoCredentialVault] $prefsKey 暂时搬不进凭据存储，'
            '先保留原样（${e.runtimeType}）');
      }
      return legacy;
    }
    if (legacy != null) await prefs.remove(prefsKey);
    return await store.read(secretKey) ?? '';
  }

  Future<void> write(SharedPreferences prefs, String value) async {
    if (!store.isAvailable) {
      await prefs.setString(prefsKey, value);
      return;
    }
    if (value.isEmpty) {
      try {
        await store.delete(secretKey);
      } catch (_) {}
      await prefs.remove(prefsKey);
      return;
    }
    try {
      await store.write(secretKey, value);
      await prefs.remove(prefsKey);
    } catch (e) {
      debugPrint('[MoCredentialVault] $prefsKey 写不进凭据存储，'
          '先存在偏好文件里（${e.runtimeType}）');
      await prefs.setString(prefsKey, value);
    }
  }
}
