import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart';
import 'package:nipaplay/providers/dandanplay_remote_provider.dart';
import 'package:nipaplay/providers/emby_provider.dart';
import 'package:nipaplay/providers/jellyfin_provider.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库索引：网络来源分三层定时检查、连不上时拉长、每个来源的状态和间隔、
/// 用假的扫描器和假时钟。WebDAV 预先带账号在 moduo_library_p3_webdav_test.dart。

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
  void fire() {
    if (cancelled || fired) return;
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => 0;
}

/// 记下要扫什么；[fail] 时每一次都「连不上」。
class _RecScanner extends MoLibraryScanner {
  _RecScanner(MoLibraryStore store) : super(store: () async => store, listerFor: (_) async => null);
  final List<String> calls = [];
  bool fail = false;
  MoScanResult _r() => MoScanResult(progress: const MoScanProgress(), errors: fail ? const ['连不上'] : const [], finishedAt: DateTime(2026));
  @override
  Future<MoScanResult?> scanFolder(MoSourceRef source, String relPath, {MoScanPriority priority = MoScanPriority.download, int? depth}) async {
    calls.add('folder:${source.id}:$relPath:${priority.name}${depth == null ? '' : ':d$depth'}');
    return _r();
  }

  /// 一轮并成的一批：照样一个文件夹记一条（「接着列还没列过的」记 `unlisted:`），另记有几批。
  int batches = 0;
  @override
  Future<MoScanResult?> scanFolders(MoSourceRef source, List<MoFolderTarget> targets,
      {MoScanPriority priority = MoScanPriority.background, bool thenUnlisted = false}) async {
    batches++;
    for (final t in targets) {
      calls.add('folder:${source.id}:${t.relPath}:${priority.name}${t.depth == null ? '' : ':d${t.depth}'}');
    }
    if (thenUnlisted) calls.add('unlisted:${source.id}');
    return _r();
  }

  @override
  Future<MoScanResult?> scanQuietly({MoSourceRef? only, MoScanPriority priority = MoScanPriority.background}) async {
    calls.add('full:${only?.id}:${priority.name}');
    return _r();
  }
}

/// 后台那一档正在扫 [bg]（缺陷「扫描反复」）：界面上不算「扫描中」。
class _BgScanner extends MoLibraryScanner {
  _BgScanner(MoLibraryStore store, this.bg) : super(store: () async => store, listerFor: (_) async => null);
  final MoSourceRef bg;
  @override
  bool get isScanning => true;
  @override
  bool get isForegroundScanning => false;
  @override
  MoSourceRef? get backgroundSource => bg;
}

void main() {
  sqfliteFfiInit();
  const dav = MoSourceRef(MoSourceKind.webdav, 'dav-1', label: '书房 DAV');
  const smb = MoSourceRef(MoSourceKind.smb, 'smb-1', label: '客厅 NAS');
  const local = MoSourceRef(MoSourceKind.local, r'D:\Media');

  group('定时检查', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late _RecScanner scanner;
    late List<_FakeTimer> timers;
    late DateTime now;
    late Set<int> watching;
    late MoRemoteChecks checks;

    MoRemoteChecks make() => MoRemoteChecks(
          store: () async => store,
          scanner: scanner,
          clock: () => now,
          timer: (d, f) {
            final t = _FakeTimer(d, f);
            timers.add(t);
            return t;
          },
          watching: () => watching,
          observeLifecycle: false,
        );
    Iterable<_FakeTimer> live() => timers.where((t) => t.isActive);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      store = MoLibraryStore(db);
      scanner = _RecScanner(store);
      timers = [];
      now = DateTime(2026, 11, 18, 12);
      watching = {568244};
      checks = make();
    });

    tearDown(() async {
      checks.dispose();
      scanner.dispose();
      await db.close();
    });

    Future<void> seedDav() async {
      await store.setRoots(dav, {'': '/'});
      // 一部在看的番、一部旧番（不在看、早就进库了）。
      await store.applyListing(source: dav, relPath: '连载中/药屋', locator: '/连载中/药屋/', mtime: 1, entries: const [
        MoListedEntry(name: '[G] Kusuriya - 49.mkv', isDirectory: false, locator: '/连载中/药屋/49.mkv', size: 1),
      ], now: now.subtract(const Duration(days: 90)));
      await db.db.update('files', {'subject_id': 568244}, where: "dir_path = '连载中/药屋'");
      await store.applyListing(source: dav, relPath: '完结/旧番', locator: '/完结/旧番/', mtime: 1, entries: const [
        MoListedEntry(name: '[G] Old - 01.mkv', isDirectory: false, locator: '/完结/旧番/1.mkv', size: 1),
      ], now: now.subtract(const Duration(days: 90)));
      await db.db.update('dirs', {'listed_at': 1}, where: 'listed_at IS NULL');
    }

    test('没有网络来源：一个定时器都不排（只有本机来源也一样）', () async {
      await store.setRoots(local, {'': local.id});
      await checks.attach();
      expect(checks.hasTimers, isFalse);
      expect(checks.sources, isEmpty);
      checks.libraryOpened();
      await settle();
      expect(scanner.calls, isEmpty);
    });

    test('启动 1 分钟后补问第一、二层：在追的番的文件夹各扫一次，顶层两级扫一次（只往下一层），都在后台那一档', () async {
      await seedDav();
      await checks.attach();
      final startup = live().singleWhere((t) => t.duration == MoRemoteChecks.startupDelay);
      startup.fire();
      await settle();
      expect(scanner.calls, ['folder:dav-1:连载中/药屋:background', 'folder:dav-1::background:d1', 'unlisted:dav-1'], reason: '旧番不在第一层');
      expect(scanner.batches, 1, reason: '一轮并成一个任务');
    });

    test('之后按间隔：第一层每 30 分钟、第二层每 2 小时（可选）、第三层每天；SMB 没有第三层', () async {
      await seedDav();
      await store.setRoots(smb, {'番剧': '/share/番剧'});
      await checks.attach();
      // 启动补问先放掉（它和后面的定时检查无关）。
      live().singleWhere((t) => t.duration == MoRemoteChecks.startupDelay).cancel();
      final first = live().where((t) => t.duration == MoRemoteChecks.layer1Every).toList();
      expect(first, hasLength(2), reason: '两个来源各排一个，最近的是第一层的 30 分钟');
      now = now.add(MoRemoteChecks.layer1Every);
      for (final t in first) {
        t.fire();
      }
      await settle();
      expect(scanner.calls.where((c) => c.contains(':d1')), isEmpty, reason: '30 分钟时只到第一层');
      // 改成「只手动」：第二层不再定时（第一、三层照旧）。
      await checks.setEvery(dav, MoCheckEvery.manual);
      expect(checks.everyOf(dav), MoCheckEvery.manual);
      expect((await SharedPreferences.getInstance()).getString(MoRemoteChecks.everyKey), contains('manual'));
      // 一天后：WebDAV 做第三层（整个来源），SMB 不做。
      scanner.calls.clear();
      now = now.add(MoRemoteChecks.layer3Every);
      for (final t in live().toList()) {
        t.fire();
      }
      await settle();
      expect(scanner.calls, contains('full:dav-1:background'));
      expect(scanner.calls.where((c) => c.startsWith('full:smb-1')), isEmpty, reason: 'SMB 第三层只在用户点扫描时做');
    });

    test('连不上：按 5 分钟、15 分钟、1 小时、4 小时拉长，状态写原因；检查成一次就恢复；一律不删东西', () async {
      await seedDav();
      await checks.attach();
      scanner.fail = true;
      final waits = <Duration>[];
      live().singleWhere((t) => t.duration == MoRemoteChecks.startupDelay).fire();
      await settle();
      for (var i = 0; i < 5; i++) {
        final t = live().single;
        waits.add(t.duration);
        now = now.add(t.duration);
        t.fire();
        await settle();
      }
      expect(waits, [
        const Duration(minutes: 5),
        const Duration(minutes: 15),
        const Duration(hours: 1),
        const Duration(hours: 4),
        const Duration(hours: 4),
      ]);
      expect(checks.statusOf(dav)!.error, '连不上');
      expect((await db.db.query('files', where: 'missing_since IS NULL')).length, 2, reason: '不删东西');
      scanner.fail = false;
      final t = live().single;
      now = now.add(t.duration);
      t.fire();
      await settle();
      expect(checks.statusOf(dav)!.error, isNull);
      expect(checks.statusOf(dav)!.checkedAt, now);
      expect(live().single.duration, MoRemoteChecks.layer1Every, reason: '恢复正常的间隔');
    });

    test('打开媒体库、回到前台：补问第一、二层；离上次不到 10 分钟的不问；启动后 1 分钟以内的不问（等启动后那一次）', () async {
      await seedDav();
      await checks.attach();
      checks.libraryOpened();
      checks.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(scanner.calls, isEmpty, reason: '启动后 1 分钟以内');
      live().singleWhere((t) => t.duration == MoRemoteChecks.startupDelay).fire();
      await settle();
      final n = scanner.calls.length;
      expect(n, 3);
      now = now.add(const Duration(minutes: 1));
      checks.libraryOpened();
      await settle();
      expect(scanner.calls.length, n, reason: '刚问过');
      now = now.add(const Duration(minutes: 5));
      checks.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(scanner.calls.length, n, reason: '不到 10 分钟');
      now = now.add(const Duration(minutes: 6));
      checks.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(scanner.calls.length, n * 2);
    });

    test('定时到点时正好在补问：记下来，这一轮跑完再补上，不丢', () async {
      await seedDav();
      await checks.attach();
      final startup = live().singleWhere((t) => t.duration == MoRemoteChecks.startupDelay);
      now = now.add(MoRemoteChecks.layer3Every + const Duration(hours: 1));
      final periodic = live().singleWhere((t) => t != startup);
      startup.fire(); // 先开始跑第一、二层
      periodic.fire(); // 到点：第一、二、三层都到了
      await settle();
      expect(scanner.calls, contains('full:dav-1:background'), reason: '第三层补上了');
    });

    test('来源移除了：它的定时器停下；最后一个网络来源没了就一个都不剩', () async {
      await seedDav();
      await checks.attach();
      expect(checks.hasTimers, isTrue);
      await store.forgetSource(dav);
      MoLibraryScope.markUsed();
      await settle();
      expect(checks.sources, isEmpty);
      expect(checks.hasTimers, isFalse);
    });

    testWidgets('设置 › 媒体来源：网络来源下面一行「定时检查」，写上次检查的时间或没检查成的原因，右边选间隔', (tester) async {
      await tester.runAsync(seedDav);
      final scope = MoLibraryScope(
        store: () async => store,
        sources: () async => const [dav],
        listerFor: (_) async => null,
        scanner: MoLibraryScanner(store: () async => store),
      );
      await tester.runAsync(() async {
        await checks.attach();
      });
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope, checks: checks))),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('定时检查'), findsOneWidget);
      expect(find.text('尚未检查'), findsOneWidget);
      expect(find.text('每 2 小时'), findsOneWidget);
      scanner.fail = true;
      await tester.runAsync(() => checks.debugRun(dav, const {1}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-scope-check-error-webdav|dav-1')), findsOneWidget);
      expect(find.text('连不上'), findsWidgets);
    });

    testWidgets('后台在检查：「立即扫描」不变成「扫描中」、没有进度条，那个来源的一行写「后台检查中」', (tester) async {
      await tester.runAsync(seedDav);
      final scope = MoLibraryScope(
        store: () async => store,
        sources: () async => const [dav],
        listerFor: (_) async => null,
        scanner: _BgScanner(store, dav),
      );
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope, checks: checks))),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('立即扫描'), findsOneWidget);
      expect(find.text('扫描中'), findsNothing);
      expect(find.textContaining('正在扫描'), findsNothing);
      expect(find.textContaining('后台检查中'), findsOneWidget);
    });

    testWidgets('截图集出图的口子：测试能换掉「定时检查」的状态和来源行的「待复查」，不碰真的检查', (tester) async {
      await tester.runAsync(seedDav);
      final scope = MoLibraryScope(
        store: () async => store,
        sources: () async => const [dav],
        listerFor: (_) async => null,
        scanner: MoLibraryScanner(store: () async => store),
      );
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> show(MoRemoteCheckStatus status, {bool suspect = false}) async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: MoScanScopeSection(key: UniqueKey(), scope: scope, checks: checks, checkStatusOf: (_) => status, suspectOf: (_) => suspect),
            ),
          ),
        ));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }

      await show(MoRemoteCheckStatus(checkedAt: DateTime.now().subtract(const Duration(minutes: 5))));
      expect(find.textContaining('上次检查'), findsOneWidget);
      expect(find.textContaining('待复查'), findsNothing);
      await show(const MoRemoteCheckStatus(error: '没有权限（账号或密码不对）', failures: 2), suspect: true);
      expect(find.byKey(const ValueKey('mo-scope-check-error-webdav|dav-1')), findsOneWidget);
      expect(find.text('没有权限（账号或密码不对）'), findsOneWidget);
      expect(find.textContaining('待复查'), findsWidgets);
      expect(checks.statusOf(dav), isNull, reason: '真的检查状态没动');
    });

    testWidgets('媒体来源页把截图集出图的口子原样传给扫描范围；正式运行时不传', (tester) async {
      MoRemoteCheckStatus? statusOf(MoSourceRef s) => const MoRemoteCheckStatus(error: '连不上');
      bool suspectOf(MoSourceRef s) => true;
      final scope = MoLibraryScope(store: () async => store, sources: () async => const [dav], listerFor: (_) async => null);
      Future<MoScanScopeSection> pump(MoSourcesPage page) async {
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<JellyfinProvider>(create: (_) => JellyfinProvider()),
            ChangeNotifierProvider<EmbyProvider>(create: (_) => EmbyProvider()),
            ChangeNotifierProvider<DandanplayRemoteProvider>(create: (_) => DandanplayRemoteProvider()),
            ChangeNotifierProvider<SharedRemoteLibraryProvider>(create: (_) => SharedRemoteLibraryProvider()),
          ],
          child: MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: page)),
        ));
        await tester.pump();
        return tester.widget<MoScanScopeSection>(find.byType(MoScanScopeSection));
      }

      // 页面的参数原样到了扫描范围那一块。
      final section = await pump(MoSourcesPage(scope: scope, checkStatusOf: statusOf, suspectOf: suspectOf));
      expect(section.scope, same(scope));
      expect(section.checkStatusOf, same(statusOf));
      expect(section.suspectOf, same(suspectOf));
      // 正式运行时不传：扫描范围那一块照旧用自己的（真的扫描范围、真的定时检查状态）。
      final plain = await pump(const MoSourcesPage());
      expect(plain.scope, isNull);
      expect(plain.checkStatusOf, isNull);
      expect(plain.suspectOf, isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('json 状态能读回来（重开摩多以后设置里照样显示上次检查）', () async {
    SharedPreferences.setMockInitialValues({
      MoRemoteChecks.statusKey: jsonEncode({
        'webdav|dav-1': {'at': DateTime(2026, 11, 18, 11).millisecondsSinceEpoch, 'error': null},
      }),
      MoRemoteChecks.everyKey: jsonEncode({'webdav|dav-1': 'day'}),
    });
    final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);
    final store = MoLibraryStore(db);
    final c = MoRemoteChecks(store: () async => store, observeLifecycle: false, timer: (d, f) => Timer(const Duration(days: 365), f));
    addTearDown(c.dispose);
    await c.attach();
    expect(c.statusOf(dav)!.checkedAt, DateTime(2026, 11, 18, 11));
    expect(c.everyOf(dav), MoCheckEvery.day);
  });
}
