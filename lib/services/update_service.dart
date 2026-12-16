import 'package:flutter/foundation.dart';
import 'package:nipaplay/constants/settings_keys.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 底座的更新检查入口（关于页、「自动检查更新」开关在用）。
///
/// 摩多：底座原来查上游项目在 GitHub 上的发布，摩多不能用（以前靠 ModuoServices 的开关和地址拦截固定不联网）。
/// 现在交给摩多自己的 [MoUpdateCheck]：取签名清单、验签、比构建号。没有发布地址时不检查、不发请求。
class UpdateService {
  static const bool _defaultAutoCheckEnabled = true;

  static Future<bool> isAutoCheckEnabled() async {
    // 没有发布地址：自动检查一律关着（不发请求）
    if (!MoUpdateCheck.instance.configured) return false;
    final prefs = await SharedPreferences.getInstance();
    final latest = prefs.getBool(SettingsKeys.autoCheckUpdatesInBackground);
    if (latest != null) return latest;

    final legacy =
        prefs.getBool(SettingsKeys.legacyAutoCheckUpdatesOnAboutPage);
    if (legacy != null) {
      await prefs.setBool(SettingsKeys.autoCheckUpdatesInBackground, legacy);
      return legacy;
    }

    return _defaultAutoCheckEnabled;
  }

  static Future<void> setAutoCheckEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(SettingsKeys.autoCheckUpdatesInBackground, enabled);
    await prefs.remove(SettingsKeys.legacyAutoCheckUpdatesOnAboutPage);
    debugPrint('自动检测更新已${enabled ? "开启" : "关闭"}');
  }

  static Future<UpdateInfo> checkForUpdates() async {
    final r = await MoUpdateCheck.instance.check();
    final current = r.currentVersion.isNotEmpty ? r.currentVersion : (await PackageInfo.fromPlatform()).version;
    final m = r.manifest;
    return UpdateInfo(
      currentVersion: current,
      latestVersion: m?.version ?? current,
      hasUpdate: r.hasUpdate,
      releaseUrl: m?.downloadPage ?? '',
      releaseName: m?.version ?? '',
      releaseNotes: m?.notes ?? '',
      publishedAt: m?.publishedAt.toIso8601String() ?? '',
      error: switch (r.status) {
        MoUpdateStatus.notConfigured => '更新检查未启用',
        MoUpdateStatus.failed => '检查更新失败',
        _ => null,
      },
    );
  }
}

class UpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseUrl;
  final String releaseName;
  final String releaseNotes;
  final String publishedAt;
  final String? error;

  UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.hasUpdate,
    required this.releaseUrl,
    required this.releaseName,
    required this.releaseNotes,
    required this.publishedAt,
    this.error,
  });
}
