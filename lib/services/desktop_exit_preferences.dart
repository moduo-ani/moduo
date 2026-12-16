import 'package:shared_preferences/shared_preferences.dart';

enum DesktopExitBehavior {
  askEveryTime,
  minimizeToTrayOrTaskbar,
  closePlayer,
}

class DesktopExitPreferences {
  DesktopExitPreferences._();

  static const String key = 'desktop_exit_action';

  static const String _minimizeValue = 'minimize';
  static const String _closeValue = 'close';

  static DesktopExitBehavior parse(String? rawValue) {
    switch (rawValue) {
      case _minimizeValue:
        return DesktopExitBehavior.minimizeToTrayOrTaskbar;
      case _closeValue:
        return DesktopExitBehavior.closePlayer;
      default:
        return DesktopExitBehavior.askEveryTime;
    }
  }

  static String? serialize(DesktopExitBehavior behavior) {
    switch (behavior) {
      case DesktopExitBehavior.askEveryTime:
        return null;
      case DesktopExitBehavior.minimizeToTrayOrTaskbar:
        return _minimizeValue;
      case DesktopExitBehavior.closePlayer:
        return _closeValue;
    }
  }

  static Future<DesktopExitBehavior> load() async {
    final prefs = await SharedPreferences.getInstance();
    return parse(prefs.getString(key));
  }

  static Future<void> save(DesktopExitBehavior behavior) async {
    final prefs = await SharedPreferences.getInstance();
    // 底座的旧设置页改了它：摩多的开关跟着走（「每次都问」落回默认开）。
    await prefs.remove(keepRunningKey);
    final raw = serialize(behavior);
    if (raw == null) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, raw);
  }

  /// 摩多的「关闭窗口后继续在后台运行」：开着时关窗口收到托盘，关着时关窗口就退出。
  /// 默认开。以前在「关闭窗口时」选过「直接退出」的，升级后是关。
  static const String keepRunningKey = 'moduo_keep_running_in_background';

  static Future<bool> keepRunningInBackground() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(keepRunningKey) ?? (parse(prefs.getString(key)) != DesktopExitBehavior.closePlayer);
  }

  static Future<void> setKeepRunningInBackground(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keepRunningKey, value);
    await prefs.setString(key, value ? _minimizeValue : _closeValue);
    // 用户自己动过开关：第一次关窗口时不再问。
    await prefs.setBool(closeAskedKey, true);
  }

  /// 第一次关窗口时问过了（或者用户自己动过开关、以前在「关闭窗口时」选过）。
  static const String closeAskedKey = 'moduo_close_window_asked';

  static Future<bool> closeAsked() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getBool(closeAskedKey) ?? false) || prefs.containsKey(keepRunningKey) || prefs.containsKey(key);
  }
}

