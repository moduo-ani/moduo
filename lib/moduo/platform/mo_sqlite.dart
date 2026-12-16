import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite_guard.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

export 'package:nipaplay/moduo/platform/mo_sqlite_guard.dart' show moSqliteBusyTimeoutMs, moSqliteIsBusy, MoGuardedDatabase;

/// 桌面上 SQLite 的加载。
///
/// Windows 上只用 Moduo.exe 旁边随包带的 sqlite3.dll（windows/CMakeLists.txt 从 sqflite_common_ffi 包里拷）。
/// sqflite_common_ffi 自己的 windowsInit 会从当前目录往上找 `.dart_tool`：开发构建在仓库里，用的是 pub 缓存那份；
/// 发版构建找不到，退到系统的 winsqlite3.dll，版本跟着 Windows 走。两边不是同一版，而且会跟着当前目录去加载别处的 DLL。
/// exe 旁边没有这份时，打一行日志说明，改用系统的 winsqlite3.dll（写全路径），不去别的目录找。
/// `flutter test` 下（flutter_tester 旁边没有）照旧用 sqflite_common_ffi 的 windowsInit，和包里那份是同一版。
///
/// 用法：代替 `sqfliteFfiInit()` 调 [moSqliteFfiInit]，打开数据库用 [moDatabaseFactoryFfi]
/// （它的后台 isolate 里也走同样的加载）。
void moSqliteFfiInit() {
  if (!Platform.isWindows || _isFlutterTest) {
    sqfliteFfiInit();
    return;
  }
  moSqliteOpenOverride();
  // 和 windowsInit 一样，先在主 isolate 里打开一次
  s3.sqlite3.openInMemory().dispose();
  debugPrint('[SQLite] ${moSqliteLoadedFrom ?? '?'}（${s3.sqlite3.version.libVersion}）');
}

DatabaseFactory? _rawFactory;
DatabaseFactory? _factory;

/// 桌面上 sqflite 的原始工厂：Windows（非测试）上后台 isolate 也先调 [moSqliteOpenOverride]。全局 `databaseFactory` 设成
/// 它（sqflite 只认它自己的工厂类型），给底座和第三方代码用；摩多自己的库不要从这里开，用 [moDatabaseFactory]。
DatabaseFactory get moDatabaseFactoryFfiRaw {
  if (!Platform.isWindows || _isFlutterTest) return databaseFactoryFfi;
  return _rawFactory ??= createDatabaseFactoryFfi(ffiInit: moSqliteOpenOverride);
}

/// 桌面上摩多的库用的工厂：[moDatabaseFactoryFfiRaw] 外面包一层 [MoGuardedDatabaseFactory]——每个连接设
/// busy_timeout，事务撞 SQLITE_BUSY 卡死时原地恢复。
DatabaseFactory get moDatabaseFactoryFfi => _factory ??= MoGuardedDatabaseFactory(moDatabaseFactoryFfiRaw);

/// 摩多自己的库（片库、番剧资料、订阅、观看记录）开连接一律用这个：桌面上是 [moDatabaseFactoryFfi]；别的平台包住
/// sqflite 的全局工厂。
DatabaseFactory get moDatabaseFactory => Platform.isWindows || Platform.isLinux || Platform.isMacOS
    ? moDatabaseFactoryFfi
    : (_mobileFactory ??= MoGuardedDatabaseFactory(databaseFactory));
DatabaseFactory? _mobileFactory;

/// 这个 isolate 里实际加载的那份（调过 [moSqliteFfiInit] 后才有）。
String? moSqliteLoadedFrom;

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

/// 顶层函数：createDatabaseFactoryFfi 会在 sqflite 的后台 isolate 里调它。
void moSqliteOpenOverride() {
  open.overrideFor(OperatingSystem.windows, moSqliteOpenWindows);
}

@visibleForTesting
String moSqliteBundledPath([String? exe]) =>
    p.join(p.dirname(exe ?? Platform.resolvedExecutable), 'sqlite3.dll');

@visibleForTesting
String moSqliteSystemPath() =>
    p.join(Platform.environment['SystemRoot'] ?? r'C:\Windows', 'System32', 'winsqlite3.dll');

DynamicLibrary moSqliteOpenWindows() {
  final bundled = moSqliteBundledPath();
  if (File(bundled).existsSync()) {
    moSqliteLoadedFrom = bundled;
    return DynamicLibrary.open(bundled);
  }
  final system = moSqliteSystemPath();
  debugPrint('[SQLite] Moduo.exe 旁边没有 sqlite3.dll（$bundled），改用系统的 $system');
  moSqliteLoadedFrom = system;
  return DynamicLibrary.open(system);
}
