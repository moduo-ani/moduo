import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「开机时自动启动摩多」（默认关，启动后缩在系统托盘）。
///
/// 正式配置写当前用户的开机启动项（`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`，不要管理员权限），
/// 命令行带 [launchArg]；带着它启动时窗口不显示，只在托盘里（runner 和 main 都认）。
/// 测试配置（`MODUO_PROFILE`）和测试里用 [MoPrefsAutostart]：只记在设置里，**不写注册表**。
abstract class MoAutostart {
  static const launchArg = '--autostart';

  /// 开机启动项的名字。
  static const valueName = 'Moduo';
  static const runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  static MoAutostart? _instance;
  static MoAutostart get instance =>
      _instance ??= (Platform.isWindows && MoProfile.isDefault) ? MoRegistryAutostart() : MoPrefsAutostart();
  @visibleForTesting
  static set debugInstance(MoAutostart? v) => _instance = v;

  /// 这次是开机自动启动的（窗口缩在托盘里）。
  static bool launchedAtLogin(List<String> args) => args.contains(launchArg);

  Future<bool> enabled();
  Future<void> setEnabled(bool on);
}

/// 写当前用户的开机启动项（`reg add`，不提权）。
class MoRegistryAutostart extends MoAutostart {
  MoRegistryAutostart({Future<ProcessResult> Function(List<String> args)? reg, String? exe})
      : _reg = reg ?? ((a) => Process.run('reg', a, stdoutEncoding: systemEncoding, stderrEncoding: systemEncoding)),
        _exe = exe ?? Platform.resolvedExecutable;

  final Future<ProcessResult> Function(List<String> args) _reg;
  final String _exe;

  String get command => '"$_exe" ${MoAutostart.launchArg}';

  @override
  Future<bool> enabled() async {
    try {
      final r = await _reg(['query', MoAutostart.runKey, '/v', MoAutostart.valueName]);
      if (r.exitCode != 0) return false;
      // 指的是这一份摩多才算（换了位置的旧条目不算）。
      return '${r.stdout}'.toLowerCase().contains(_exe.toLowerCase());
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setEnabled(bool on) async {
    if (on) {
      await _reg(['add', MoAutostart.runKey, '/v', MoAutostart.valueName, '/t', 'REG_SZ', '/d', command, '/f']);
    } else {
      await _reg(['delete', MoAutostart.runKey, '/v', MoAutostart.valueName, '/f']);
    }
  }
}

/// 只记在设置里（测试配置、测试）。
class MoPrefsAutostart extends MoAutostart {
  static const key = 'moduo_autostart_fake';

  @override
  Future<bool> enabled() async => (await SharedPreferences.getInstance()).getBool(key) ?? false;

  @override
  Future<void> setEnabled(bool on) async => (await SharedPreferences.getInstance()).setBool(key, on);
}
