import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 连接 Bangumi 的结果。[otherAccount]：令牌属于另一个 Bangumi 账号，要用户确认换账号
/// （`connect(allowSwitch: true)`）。
enum MoConnectResult { ok, invalidToken, unavailable, failed, otherAccount }

/// Bangumi 账号：粘贴个人访问令牌连接。
///
/// - **令牌只进凭据存储**（`MoSecretStore`，DPAPI 加密，键 [tokenKey]）；不进偏好、数据库、日志、异常
///   消息。偏好里只存连上的是谁和到期日（[prefsKey]），这些不算机密；
/// - 底座以前把令牌明文存在偏好里（`bangumi_access_token` 等三个键）：[load] 时搬进凭据存储并删掉明文，
///   以后每次启动都再查一次；
/// - 到期日：先用 Bangumi 查令牌状态的接口；拿不到时用连接时用户选的有效期；再没有就只靠收到 401
///   （[markUnauthorized]）提示到期；
/// - 断开：删掉令牌和连接信息，本机的追番记录留着；
/// - 换成另一个账号的令牌要用户确认（[MoConnectResult.otherAccount]），确认后等于断开再连；
/// - [generation]：连上、换令牌、断开时加一，同步据此作废正在跑的那一轮。
class MoBangumiAccount extends ChangeNotifier {
  MoBangumiAccount({
    MoSecretStore? secrets,
    Future<SharedPreferences> Function()? prefs,
    MoBangumiUserClient? client,
    DateTime Function()? clock,
  })  : _secrets = secrets,
        _prefs = prefs ?? SharedPreferences.getInstance,
        _clientOverride = client,
        _clock = clock ?? DateTime.now;

  static MoBangumiAccount? _instance;
  static MoBangumiAccount get instance => _instance ??= MoBangumiAccount();
  @visibleForTesting
  static set debugInstance(MoBangumiAccount? v) => _instance = v;

  static const tokenKey = 'bangumi.token';
  static const prefsKey = 'moduo_bangumi_account';

  /// 底座明文存令牌的三个键。
  static const legacyKeys = ['bangumi_access_token', 'bangumi_user_info', 'bangumi_logged_in'];

  final MoSecretStore? _secrets;
  final Future<SharedPreferences> Function() _prefs;
  final MoBangumiUserClient? _clientOverride;
  final DateTime Function() _clock;
  MoBangumiUserClient? _client;

  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;

  /// 带令牌的客户端（同步也用这一个：同一条队列和冷却）。
  Future<MoBangumiUserClient> client() async {
    final o = _clientOverride;
    if (o != null) return o;
    final c = _client;
    if (c != null) return c;
    var version = '0';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    // User-Agent 和识别那边的同一个（先不带主页，等有了公开仓库再加）。
    return _client = MoBangumiUserClient(userAgent: moBangumiUserAgent(version), testBase: MoBangumiUserEgress.testBase());
  }

  bool _loaded = false;
  MoBgmUser? _user;
  DateTime? _expiresAt;
  String? _expirySource;
  DateTime? _connectedAt;
  bool _unauthorized = false;
  bool _needsCheck = false;

  bool get loaded => _loaded;

  int _generation = 0;
  MoBgmUser? _otherUser;

  /// 上一次 [connect] 返回 [MoConnectResult.otherAccount] 时，令牌属于的那个账号（对话框里写名字用）。
  MoBgmUser? get otherUser => _otherUser;

  /// 令牌或账号变了一次（连上、换令牌、断开）就加一。
  int get generation => _generation;

  /// 连着（有令牌、知道是谁）。令牌到期了也算连着，只是同步不上。
  bool get connected => _user != null;
  MoBgmUser? get user => _user;

  /// 令牌到期日；不知道时 null。
  DateTime? get expiresAt => _expiresAt;

  /// 到期日从哪来：`status`（查令牌状态的接口）、`user`（连接时选的有效期）。
  String? get expirySource => _expirySource;
  DateTime? get connectedAt => _connectedAt;

  /// 收到过 401：令牌到期或失效。
  bool get unauthorized => _unauthorized;

  /// 令牌已到期（到了到期日，或者收到过 401）。
  bool get expired {
    final e = _expiresAt;
    return _unauthorized || (e != null && !_clock().isBefore(e));
  }

  /// 还剩几天到期（不知道时 null；已到期是 0）。
  int? get daysLeft {
    final e = _expiresAt;
    if (e == null) return null;
    final d = e.difference(_clock());
    if (d.isNegative) return 0;
    return (d.inHours / 24).ceil();
  }

  /// 到期前 14 天起提醒。
  bool get expiringSoon {
    final d = daysLeft;
    return !expired && d != null && d <= 14;
  }

  /// 从底座明文搬过来的令牌，还没向 Bangumi 核对过是谁。
  bool get needsCheck => _needsCheck;

  /// 读连接信息；顺手把底座明文存的令牌搬进凭据存储、删掉明文。
  Future<void> load() async {
    await migrateLegacy();
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(prefsKey);
      final j = raw == null ? null : jsonDecode(raw);
      if (j is Map) {
        _user = MoBgmUser.fromJson(j['user']);
        _expiresAt = j['expires_at'] is int ? DateTime.fromMillisecondsSinceEpoch(j['expires_at'] as int) : null;
        _expirySource = j['expiry_source'] as String?;
        _connectedAt = j['connected_at'] is int ? DateTime.fromMillisecondsSinceEpoch(j['connected_at'] as int) : null;
        _unauthorized = j['unauthorized'] == true;
        _needsCheck = j['needs_check'] == true;
      }
      // 有连接信息却没有令牌（凭据存储被清了）：算没连。
      if (_user != null && (await secrets.read(tokenKey)) == null) {
        _generation++;
        _clear();
        await prefs.remove(prefsKey);
      }
    } catch (e) {
      debugPrint('[MoBangumiAccount] 读连接信息失败：${e.runtimeType}');
    }
    _loaded = true;
    notifyListeners();
  }

  /// 底座明文存的令牌搬进凭据存储，然后删掉偏好里的三个键。凭据存储里已经有令牌时只删明文。
  /// 凭据存储不可用、写入出错时也删明文：宁可让用户重新粘贴，也不留明文。
  /// 返回这次搬没搬（测试和报告用）。
  Future<bool> migrateLegacy() async {
    SharedPreferences prefs;
    try {
      prefs = await _prefs();
    } catch (e) {
      debugPrint('[MoBangumiAccount] 读偏好失败：${e.runtimeType}');
      return false;
    }
    if (!legacyKeys.any(prefs.containsKey)) return false;
    var moved = false;
    try {
      final legacy = prefs.getString(legacyKeys.first);
      if (legacy != null && legacy.trim().isNotEmpty && secrets.isAvailable && (await secrets.read(tokenKey)) == null) {
        await secrets.write(tokenKey, legacy.trim());
        moved = true;
        // 连上的是谁：底座存过就先用它，之后向 Bangumi 核对一次。
        Object? info;
        try {
          info = jsonDecode(prefs.getString(legacyKeys[1]) ?? '');
        } catch (_) {}
        final user = MoBgmUser.fromJson(info) ?? const MoBgmUser(id: 0, username: '');
        await prefs.setString(prefsKey, jsonEncode({'user': user.toJson(), 'connected_at': _clock().millisecondsSinceEpoch, 'needs_check': true}));
        _generation++;
      }
    } catch (e) {
      moved = false;
      debugPrint('[MoBangumiAccount] 底座的令牌没能搬进凭据存储（${e.runtimeType}），明文照样删掉，需要重新粘贴');
    }
    for (final k in legacyKeys) {
      try {
        await prefs.remove(k);
      } catch (e) {
        debugPrint('[MoBangumiAccount] 删明文令牌的键失败：${e.runtimeType}');
      }
    }
    debugPrint('[MoBangumiAccount] 底座明文存的 Bangumi 令牌：${moved ? '已搬进凭据存储' : '没有搬'}，明文已删');
    return moved;
  }

  Future<String?> token() async => secrets.isAvailable ? secrets.read(tokenKey) : null;

  /// 连接：向 Bangumi 核对令牌和用户，再试查令牌状态拿到期日；拿不到用 [validityDays]。成功才存令牌。
  /// 已经连着另一个账号时返回 [MoConnectResult.otherAccount]、什么都不存，除非 [allowSwitch]。
  Future<MoConnectResult> connect(String rawToken, {int? validityDays, bool allowSwitch = false}) async {
    final token = rawToken.trim();
    if (token.isEmpty) return MoConnectResult.invalidToken;
    final c = await client();
    c.resetCooldown();
    MoBgmUser user;
    try {
      user = await c.me(token);
    } on MoBgmUserError catch (e) {
      debugPrint('[MoBangumiAccount] 连接失败：${e.failure.name}');
      return switch (e.failure) {
        MoBgmUserFailure.unauthorized || MoBgmUserFailure.forbidden => MoConnectResult.invalidToken,
        MoBgmUserFailure.unavailable || MoBgmUserFailure.rateLimited => MoConnectResult.unavailable,
        _ => MoConnectResult.failed,
      };
    } catch (e) {
      debugPrint('[MoBangumiAccount] 连接失败：${e.runtimeType}');
      return MoConnectResult.failed;
    }
    final prev = _user;
    if (!allowSwitch && prev != null && prev.id != 0 && prev.id != user.id) {
      debugPrint('[MoBangumiAccount] 令牌属于另一个 Bangumi 账号，等用户确认');
      _otherUser = user;
      return MoConnectResult.otherAccount;
    }
    final fromStatus = await c.tokenExpiry(token);
    final now = _clock();
    if (!secrets.isAvailable) return MoConnectResult.failed;
    try {
      await secrets.write(tokenKey, token);
    } catch (e) {
      debugPrint('[MoBangumiAccount] 令牌没能存进凭据存储：${e.runtimeType}');
      return MoConnectResult.failed;
    }
    _generation++;
    _otherUser = null;
    _user = user;
    _connectedAt = now;
    _unauthorized = false;
    _needsCheck = false;
    if (fromStatus != null) {
      _expiresAt = fromStatus;
      _expirySource = 'status';
    } else if (validityDays != null && validityDays > 0) {
      _expiresAt = now.add(Duration(days: validityDays));
      _expirySource = 'user';
    } else {
      _expiresAt = null;
      _expirySource = null;
    }
    await _save();
    debugPrint('[MoBangumiAccount] 已连接（到期日：${_expirySource == 'status' ? '查令牌状态拿到的' : _expirySource == 'user' ? '用户选的有效期' : '不知道'}）');
    notifyListeners();
    return MoConnectResult.ok;
  }

  /// 搬过来的令牌、或者启动时：向 Bangumi 核对一次是谁。连不上就下次再说。
  Future<void> check() async {
    final token = await this.token();
    if (token == null || _user == null) return;
    final gen = _generation;
    try {
      final u = await (await client()).me(token);
      // 核对期间断开、换了令牌：这个结果不算数。
      if (gen != _generation || _user == null) return;
      _user = u;
      _needsCheck = false;
      _unauthorized = false;
      await _save();
      notifyListeners();
    } on MoBgmUserError catch (e) {
      if (e.failure == MoBgmUserFailure.unauthorized && gen == _generation) await markUnauthorized();
    } catch (_) {}
  }

  /// 收到 401：令牌到期或失效。连接信息留着，界面提示更换令牌。
  Future<void> markUnauthorized() async {
    if (_unauthorized) return;
    _unauthorized = true;
    await _save();
    notifyListeners();
  }

  /// 断开：删令牌和连接信息。本机的追番记录不动（由调用方清同步状态）。凭据存储删令牌出错时其余照样
  /// 清，返回 false（界面告诉用户令牌没删掉）。
  Future<bool> disconnect() async {
    _generation++;
    var deleted = true;
    try {
      if (secrets.isAvailable) await secrets.delete(tokenKey);
    } catch (e) {
      deleted = false;
      debugPrint('[MoBangumiAccount] 断开时令牌没能从凭据存储删掉：${e.runtimeType}');
    }
    _clear();
    try {
      await (await _prefs()).remove(prefsKey);
    } catch (_) {}
    debugPrint('[MoBangumiAccount] 已断开${deleted ? '，令牌已删' : '，令牌没删掉'}');
    notifyListeners();
    return deleted;
  }

  void _clear() {
    _user = null;
    _expiresAt = null;
    _expirySource = null;
    _connectedAt = null;
    _unauthorized = false;
    _needsCheck = false;
  }

  Future<void> _save() async {
    final u = _user;
    if (u == null) return;
    final prefs = await _prefs();
    await prefs.setString(
        prefsKey,
        jsonEncode({
          'user': u.toJson(),
          if (_expiresAt != null) 'expires_at': _expiresAt!.millisecondsSinceEpoch,
          if (_expirySource != null) 'expiry_source': _expirySource,
          if (_connectedAt != null) 'connected_at': _connectedAt!.millisecondsSinceEpoch,
          if (_unauthorized) 'unauthorized': true,
          if (_needsCheck) 'needs_check': true,
        }));
  }

  @visibleForTesting
  void debugSet({MoBgmUser? user, DateTime? expiresAt, bool unauthorized = false}) {
    _user = user;
    _expiresAt = expiresAt;
    _unauthorized = unauthorized;
    _loaded = true;
    notifyListeners();
  }
}
