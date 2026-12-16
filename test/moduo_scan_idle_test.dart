import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 缺陷「扫描反复」：库建好以后放着不动，除了到点的定时任务，一个扫描任务都不该多。
/// 真的扫描器和库，假的 WebDAV（只数请求，不给文件夹修改时间，和真的一样）、假时钟。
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

/// 200 个番剧文件夹（每个 12 集，每 10 个有一个 SPs 子文件夹）、10 个电影文件夹。修改时间都是很早以前。
class _FakeDav extends MoLibraryLister {
  _FakeDav(this.source);
  @override
  final MoSourceRef source;
  final requests = <String>[];
  static final old = DateTime(2024, 1, 1);

  /// 列这些文件夹时出错（服务器上那个文件夹出了问题）。
  final broken = <String>{};

  @override
  String get rootLocator => '/';
  @override
  Duration get minInterval => const Duration(milliseconds: 300);

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    requests.add(locator);
    if (broken.contains(locator)) throw Exception('500 Internal Server Error');
    MoListedEntry d(String name) => MoListedEntry(name: name, isDirectory: true, locator: '$locator$name/', modified: old);
    MoListedEntry f(String name) => MoListedEntry(name: name, isDirectory: false, locator: '$locator$name', size: 1 << 30, modified: old);
    final parts = locator.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return [d('TV'), d('Movies')];
    if (parts.length == 1 && parts[0] == 'TV') return [for (var i = 0; i < 200; i++) d('Show $i')];
    if (parts.length == 1 && parts[0] == 'Movies') return [for (var i = 0; i < 10; i++) d('Film $i')];
    if (parts.length == 2 && parts[0] == 'TV') {
      final i = int.parse(parts[1].split(' ').last);
      return [
        for (var e = 1; e <= 12; e++) f('[Group] Show $i - ${e.toString().padLeft(2, '0')} [1080p].mkv'),
        if (i % 10 == 0) d('SPs'),
      ];
    }
    if (parts.length == 3) return [f('[Group] Show - SP01 [1080p].mkv'), f('[Group] Show - SP02 [1080p].mkv')];
    if (parts.length == 2) return [f('${parts[1]} (2020) [1080p].mkv')];
    return const [];
  }
}

void main() {
  sqfliteFfiInit();
  const dav = MoSourceRef(MoSourceKind.webdav, 'dav-1', label: 'NAS');

  late MoLibraryStore store;
  late _FakeDav lister;
  late MoLibraryScanner scanner;
  late MoRemoteChecks checks;
  late DateTime now;
  late List<_Timer> timers;
  late int bursts;
  late int resets;
  late int foregroundSeen;
  late Set<MoSourceRef?> backgroundSeen;

  Timer timer(Duration d, void Function() f) {
    final t = _Timer(now.add(d), f);
    timers.add(t);
    return t;
  }

  /// 等扫描器、定时检查手上的活做完（库是真的，要让事件循环走一会儿）。
  Future<void> settle() async {
    var idle = 0;
    for (var i = 0; i < 20000 && idle < 30; i++) {
      await Future<void>.delayed(Duration.zero);
      idle = scanner.isScanning ? 0 : idle + 1;
    }
  }

  /// 假时钟往前走 [d]：到点的定时器按先后触发，每触发一个等手上的活做完。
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 11, 18, 23, 9);
    timers = [];
    final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    store = MoLibraryStore(db);
    lister = _FakeDav(dav);
    scanner = MoLibraryScanner(
      store: () async => store,
      listerFor: (_) async => lister,
      clock: () => now,
      timer: timer,
      // 两次列目录之间的间隔：假时钟往前走（扫描本身也花时间）。
      delay: (d) async => now = now.add(d),
      volumeSerial: (_) => null,
    );
    await store.setRoots(dav, {'': '/'});
    // 用户第一次扫描：整个来源建库。
    await scanner.scan();
    bursts = 0;
    resets = 0;
    foregroundSeen = 0;
    backgroundSeen = {};
    var was = false;
    var lastRead = 0;
    scanner.addListener(() {
      if (scanner.isForegroundScanning) foregroundSeen++;
      if (scanner.backgroundSource != null) backgroundSeen.add(scanner.backgroundSource);
      if (scanner.isScanning && !was) bursts++;
      was = scanner.isScanning;
      if (scanner.progress.dirsRead < lastRead) resets++;
      lastRead = scanner.progress.dirsRead;
    });
    lister.requests.clear();
    scanner.debugJobsRun = 0;
    checks = MoRemoteChecks(store: () async => store, scanner: scanner, clock: () => now, timer: timer, watching: () => const {}, observeLifecycle: false);
  });

  tearDown(() async {
    checks.dispose();
    scanner.dispose();
    await store.database.close();
  });

  Future<void> startup() async {
    await checks.attach();
    await advance(const Duration(seconds: 5));
    // 启动时 Windows 窗口拿到焦点会发一次 resumed，媒体库页也会来问。
    checks.didChangeAppLifecycleState(AppLifecycleState.resumed);
    checks.libraryOpened();
    await settle();
  }

  test('放着不动 10 分钟：只有启动后那一次检查，一个任务（以前 422 个任务、426 个请求）', () async {
    await startup();
    expect(scanner.debugJobsRun, 0, reason: '启动后 1 分钟以内不问');
    await advance(const Duration(minutes: 10));
    // ignore: avoid_print
    print('[扫描反复] 10 分钟：请求 ${lister.requests.length} 个，任务 ${scanner.debugJobsRun} 个，扫描开始 $bursts 次');
    expect(scanner.debugJobsRun, 1);
    expect(bursts, 1);
    // 顶层两级：根、TV、Movies 三个文件夹；建库那一回的文件不算「新集」，第一层是空的。
    expect(lister.requests, unorderedEquals(['/', '/TV/', '/Movies/']));
    expect(foregroundSeen, 0, reason: '后台检查不占进度条');
    expect(backgroundSeen, {dav}, reason: '设置里那个来源写「后台检查中」');
  });

  test('放着不动 2 个半小时：除了到点的定时任务，一个扫描任务都不多', () async {
    await startup();
    await advance(const Duration(hours: 2, minutes: 30));
    // 启动后那一次 + 2 小时到点的顶层两级；30 分钟一次的第一层没有要问的文件夹，不排任务。
    expect(scanner.debugJobsRun, 2);
    expect(lister.requests, hasLength(6));
    expect(foregroundSeen, 0);
  });

  test('用户点的扫描照样显示进度', () async {
    await startup();
    final f = scanner.scan(only: dav);
    expect(scanner.isForegroundScanning, isTrue);
    await f;
    await settle();
    expect(foregroundSeen, greaterThan(0));
  });

  test('有一个文件夹列不出来：这一轮停下、按间隔拉长再试，不会一遍遍重来', () async {
    // 一个还没列过的文件夹（比如上次扫到一半关了摩多），列它就出错。
    await store.database.update('dirs', {'listed_at': null, 'mtime': null}, where: "rel_path = 'TV/Show 30/SPs'");
    lister.broken.add('/TV/Show 30/SPs/');
    await startup();
    await advance(const Duration(minutes: 30));
    // 1 分钟时一次（出错），5 分钟后一次，再 15 分钟后一次。
    expect(scanner.debugJobsRun, 3);
    expect(lister.requests.where((r) => r == '/TV/Show 30/SPs/'), hasLength(3));
    expect(checks.statusOf(dav)!.error, isNotNull);
  });

  test('第一层「在追的番」：建库那一回见到的不算新集；来源报的修改时间在 30 天里的、建库一天以后才见到的算；最多 40 个', () async {
    final since = now.subtract(const Duration(days: 30));
    expect(await store.watchedFolders(dav, const {}, since), isEmpty, reason: '建库时全部见到的文件都不算');
    await store.database.update('files', {'mtime': now.subtract(const Duration(days: 2)).millisecondsSinceEpoch}, where: "dir_path = 'TV/Show 7'");
    await store.database.update('files', {'mtime': null, 'first_seen': now.add(const Duration(days: 2)).millisecondsSinceEpoch}, where: "dir_path = 'TV/Show 9'");
    expect(await store.watchedFolders(dav, const {}, since), ['TV/Show 9', 'TV/Show 7'], reason: '新的在前');
    await store.database.update('files', {'mtime': now.millisecondsSinceEpoch}, where: "dir_path LIKE 'TV/Show 1%'");
    expect(await store.watchedFolders(dav, const {}, since, limit: 40), hasLength(40));
  });
}
