import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 缺陷「扫描反复」：连本机 wsgidav（只听 127.0.0.1）数真的请求（服务器那头每个请求记一行）。要设
/// MODUO_TEST_SCAN_DAV（地址）、MODUO_TEST_SCAN_DAV_LOG（服务器的请求记录）、MODUO_TEST_SCAN_LOCAL（本机文件夹）才跑。
/// 不能和界面测试放一个文件（界面测试会把网络请求全换成假的）。
class _Timer implements Timer {
  _Timer(this.due, this.callback);
  final DateTime due;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => 0;
}

void main() {
  sqfliteFfiInit();
  final url = Platform.environment['MODUO_TEST_SCAN_DAV'];
  final log = Platform.environment['MODUO_TEST_SCAN_DAV_LOG'];
  final localDir = Platform.environment['MODUO_TEST_SCAN_LOCAL'];
  final skip = url == null || log == null || localDir == null ? '要本机 wsgidav' : null;

  test('启动后头 5 分钟、10 分钟、2 个半小时各发多少个请求（两百个番剧文件夹的 WebDAV 来源加一个本机文件夹）', () async {
    SharedPreferences.setMockInitialValues({});
    WebDAVService.instance.debugForgetAuthKinds();
    const dav = MoSourceRef(MoSourceKind.webdav, 'dav-1', label: 'NAS');
    final local = MoSourceRef(MoSourceKind.local, localDir!);
    final conn = WebDAVConnection(name: 'NAS', url: url!, username: 'moduo', password: 'test');
    var now = DateTime(2026, 11, 18, 23, 9);
    final timers = <_Timer>[];
    Timer timer(Duration d, void Function() f) {
      final t = _Timer(now.add(d), f);
      timers.add(t);
      return t;
    }

    final store = MoLibraryStore(await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate));
    final scanner = MoLibraryScanner(
      store: () async => store,
      listerFor: (s) async => s.kind == MoSourceKind.webdav ? MoWebDavLister(dav, conn) : MoLocalLister(local),
      clock: () => now,
      timer: timer,
      delay: (d) async => now = now.add(d),
      volumeSerial: (_) => null,
    );
    Future<void> settle() async {
      var idle = 0;
      for (var i = 0; i < 200000 && idle < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        idle = scanner.isScanning ? 0 : idle + 1;
      }
    }

    Future<void> advance(Duration d) async {
      final end = now.add(d);
      while (true) {
        final due = timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()..sort((a, b) => a.due.compareTo(b.due));
        if (due.isEmpty) break;
        final t = due.first;
        if (t.due.isAfter(now)) now = t.due;
        t.fired = true;
        t.callback();
        await settle();
      }
      if (end.isAfter(now)) now = end;
    }

    int count() => File(log!).readAsLinesSync().length;
    await store.setRoots(dav, {'': '/'});
    await store.setRoots(local, {'': localDir});
    final c0 = count();
    await scanner.scan();
    final built = count() - c0;
    final checks = MoRemoteChecks(store: () async => store, scanner: scanner, clock: () => now, timer: timer, watching: () => const {}, observeLifecycle: false);
    final c1 = count();
    await checks.attach();
    await advance(const Duration(seconds: 5));
    checks.didChangeAppLifecycleState(AppLifecycleState.resumed);
    checks.libraryOpened();
    await settle();
    await advance(const Duration(minutes: 5) - const Duration(seconds: 5));
    final first5 = count() - c1;
    await advance(const Duration(minutes: 5));
    final first10 = count() - c1;
    await advance(const Duration(hours: 2, minutes: 20));
    final h25 = count() - c1;
    // ignore: avoid_print
    print('[扫描反复·wsgidav] 建库 $built 个请求；之后放着不动：头 5 分钟 $first5 个，10 分钟 $first10 个，2.5 小时 $h25 个；任务 ${scanner.debugJobsRun} 个');
    expect(first5, lessThanOrEqualTo(5));
    checks.dispose();
    scanner.dispose();
    await store.database.close();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}
