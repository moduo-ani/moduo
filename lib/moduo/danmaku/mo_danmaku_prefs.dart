import 'package:nipaplay/constants/settings_keys.dart';
import 'package:nipaplay/models/danmaku_auto_load_strategy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 弹幕的摩多设置。
///
/// 「自动加载同名弹幕文件」就是底座的「跳过弹幕匹配」反过来：底座起播时先看这个键，
/// 跳过时整个弹幕流程都不走（摩多在 Windows 上本来就只找同名文件，见
/// `ModuoServices.onlineDanmakuAllowed`）。
abstract final class MoDanmakuPrefs {
  /// 底座内置的敏感词过滤插件（设置 › 弹幕「屏蔽敏感词」开关的就是它；底座默认开着）。
  static const String sensitiveFilterPluginId = 'builtin.cn_sensitive_danmaku_filter';

  static Future<bool> autoLoadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final settings = resolveDanmakuAutoLoadSettings(
      persistedStrategy: prefs.getString(SettingsKeys.danmakuAutoLoadStrategy),
      persistedSkipMatching: prefs.getBool(SettingsKeys.skipDanmakuMatching),
      legacyAutoMatchOnPlay: prefs.getBool(SettingsKeys.autoMatchDanmakuOnPlay),
    );
    return !settings.skipMatching;
  }

  static Future<void> setAutoLoadLocal(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(SettingsKeys.skipDanmakuMatching, !value);
  }
}
