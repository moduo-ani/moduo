import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_library_watcher.dart';
import 'package:nipaplay/moduo/platform/mo_volume_info.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库索引：本机监视、等写完、只扫变动的文件夹、排除、网络盘和可移动盘的
/// 退路、启动补扫、播放时暂停、卷序列号。变动流、时钟、盘的种类大多是假的；有一条用真的系统监视，在临时文件夹里。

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

/// 只记下要扫什么，不真的扫。
class _RecScanner extends MoLibraryScanner {
  _RecScanner(MoLibraryStore store) : super(store: () async => store, listerFor: (_) async => null);
  final List<String> calls = [];
  @override
  Future<MoScanResult?> scanFolder(MoSourceRef source, String relPath,
      {MoScanPriority priority = MoScanPriority.download, int? depth}) async {
    calls.add('folder:$relPath:${priority.name}');
    return null;
  }

  @override
  Future<MoScanResult?> scanQuietly({MoSourceRef? only, MoScanPriority priority = MoScanPriority.background}) async {
    calls.add('quiet:${only?.id}:${priority.name}');
    return null;
  }
}

void main() {
  sqfliteFfiInit();
  final base = Platform.isWindows ? r'D:\Media' : '/media';
  final local = MoSourceRef(MoSourceKind.local, base, label: 'Media');
  String at(String rel) => p.joinAll([base, ...rel.split('/')]);

  group('要扫哪个文件夹', () {
    final root = MoScanRoot(id: 1, source: local, relPath: '', locator: base);
    final sub = MoScanRoot(id: 2, source: local, relPath: '连载中', locator: at('连载中'));

    test('视频的变动扫它所在的文件夹；文件夹的增、删、改名扫上一级', () {
      expect(MoLibraryWatcher.relDirOf(root, at('连载中/药屋/01.mkv'), isDirectory: false), '连载中/药屋');
      expect(MoLibraryWatcher.relDirOf(root, at('01.mkv'), isDirectory: false), '');
      expect(MoLibraryWatcher.relDirOf(root, at('连载中/新番'), isDirectory: true), '连载中');
      // 删掉的东西事件里分不清：没有扩展名的按文件夹算。
      expect(MoLibraryWatcher.relDirOf(root, at('连载中/旧番'), isDirectory: false), '连载中');
    });

    test('不理会：不是视频的文件、没下完的 .!qB、隐藏文件、「.」开头和系统文件夹里的、排除的目录、扫描目录以外的', () {
      expect(MoLibraryWatcher.relDirOf(root, at('药屋/01.ass'), isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(root, at('药屋/01.mkv.!qB'), isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(root, at('药屋/._01.mkv'), isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(root, at('.cache/01.mkv'), isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(root, at(r'$RECYCLE.BIN/01.mkv'), isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(root, at('moduo/posters/1.mkv'), isDirectory: false, excluded: [at('moduo').replaceAll('\\', '/').toLowerCase()]),
          isNull);
      expect(MoLibraryWatcher.relDirOf(root, Platform.isWindows ? r'E:\Other\01.mkv' : '/other/01.mkv', isDirectory: false), isNull);
      expect(MoLibraryWatcher.relDirOf(sub, at('番剧/01.mkv'), isDirectory: false), isNull, reason: '没勾的目录不理');
    });

    test('勾的是子文件夹：它自己被改名、删掉时扫它自己', () {
      expect(MoLibraryWatcher.relDirOf(sub, at('连载中/药屋/01.mkv'), isDirectory: false), '连载中/药屋');
      expect(MoLibraryWatcher.relDirOf(sub, at('连载中'), isDirectory: true), '连载中');
    });
  });

  group('监视', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late _RecScanner scanner;
    late List<_FakeTimer> timers;
    late Map<String, StreamController<FileSystemEvent>> streams;
    late Set<String> missing;
    late Map<String, MoDriveKind> kinds;
    late Map<String, Map<String, (int, int)>> snapshots;
    late DateTime now;
    late MoLibraryWatcher watcher;

    MoLibraryWatcher make() => MoLibraryWatcher(
          store: () async => store,
          scanner: scanner,
          watch: (path) => (streams[path] = StreamController<FileSystemEvent>()).stream,
          driveKind: (path) => kinds[path] ?? MoDriveKind.fixed,
          exists: (path) => !missing.contains(path),
          excluded: () async => [at('moduo-data')],
          timer: (d, f) {
            final t = _FakeTimer(d, f);
            timers.add(t);
            return t;
          },
          clock: () => now,
          snapshot: (dir) async => snapshots[dir] ?? const {},
        );

    Iterable<_FakeTimer> live(Duration d) => timers.where((t) => t.isActive && t.duration == d);
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      store = MoLibraryStore(db);
      scanner = _RecScanner(store);
      timers = [];
      streams = {};
      missing = {};
      kinds = {};
      snapshots = {};
      now = DateTime(2026, 11, 18, 12);
      await store.setRoots(local, {'': base});
      watcher = make();
    });

    tearDown(() async {
      watcher.dispose();
      scanner.dispose();
      await db.close();
    });

    test('一个文件夹最后一次变动之后等 10 秒；看两次大小和修改时间一样才算写完；只扫那个文件夹（监视那一档）', () async {
      await watcher.start();
      expect(watcher.modes[base], MoWatchMode.watching);
      final dir = at('药屋');
      snapshots[dir] = {'01.mkv': (100, 1)};
      streams[base]!.add(FileSystemCreateEvent(at('药屋/01.mkv'), false));
      streams[base]!.add(FileSystemModifyEvent(at('药屋/01.mkv'), false, true));
      await settle();
      expect(live(MoLibraryWatcher.quietFor), hasLength(1), reason: '同一个文件夹的几次变动并成一次');
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      expect(scanner.calls, isEmpty, reason: '第一次只记下大小');
      // 还在写：大小变了，再等。
      snapshots[dir] = {'01.mkv': (200, 2)};
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      expect(scanner.calls, isEmpty);
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      expect(scanner.calls, ['folder:药屋:watch']);
    });

    test('一直在写：最多等 10 分钟就扫', () async {
      await watcher.start();
      final dir = at('大文件');
      streams[base]!.add(FileSystemCreateEvent(at('大文件/01.mkv'), false));
      await settle();
      for (var i = 0; i < 3; i++) {
        snapshots[dir] = {'01.mkv': (i, i)};
        live(MoLibraryWatcher.quietFor).single.fire();
        await settle();
      }
      expect(scanner.calls, isEmpty);
      now = now.add(MoLibraryWatcher.maxWait);
      snapshots[dir] = {'01.mkv': (99, 99)};
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      expect(scanner.calls, ['folder:大文件:watch']);
    });

    test('不理会的变动不排任何东西（摩多的数据目录、字幕、.!qB）', () async {
      await watcher.start();
      streams[base]!
        ..add(FileSystemModifyEvent(at('moduo-data/moduo_library.db'), false, true))
        ..add(FileSystemCreateEvent(at('药屋/01.ass'), false))
        ..add(FileSystemCreateEvent(at('药屋/02.mkv.!qB'), false));
      await settle();
      expect(live(MoLibraryWatcher.quietFor), isEmpty);
    });

    test('文件夹被删了：扫还在的最近一级上级', () async {
      await watcher.start();
      missing.add(at('连载中/旧番'));
      streams[base]!.add(FileSystemDeleteEvent(at('连载中/旧番/01.mkv'), false));
      await settle();
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      live(MoLibraryWatcher.quietFor).single.fire();
      await settle();
      expect(scanner.calls, ['folder:连载中:watch']);
    });

    test('网络映射盘、UNC：不监视，每 10 分钟做一次增量扫描', () async {
      kinds[base] = MoDriveKind.remote;
      await watcher.start();
      expect(watcher.modes[base], MoWatchMode.polling);
      expect(streams, isEmpty, reason: '没挂监视');
      live(MoLibraryWatcher.pollEvery).single.fire();
      await settle();
      expect(scanner.calls, ['quiet:$base:background']);
      expect(live(MoLibraryWatcher.pollEvery), hasLength(1), reason: '接着定时查');
    });

    test('监视出错：补一次增量扫描，退回定时查；到点后试着重新监视', () async {
      await watcher.start();
      streams[base]!.addError(const FileSystemException('buffer overflow'));
      await settle();
      expect(scanner.calls, ['quiet:$base:background']);
      expect(watcher.modes[base], MoWatchMode.polling);
      live(MoLibraryWatcher.pollEvery).single.fire();
      await settle();
      expect(watcher.modes[base], MoWatchMode.watching);
    });

    test('可移动盘拔了：每 30 秒看一下根在不在（只看在不在）；回来了补一次增量扫描、接着监视', () async {
      await watcher.start();
      missing.add(base);
      await streams[base]!.close();
      await settle();
      expect(watcher.modes[base], MoWatchMode.offline);
      expect(scanner.calls, isEmpty, reason: '不在的时候不扫');
      live(MoLibraryWatcher.offlineEvery).single.fire();
      await settle();
      expect(watcher.modes[base], MoWatchMode.offline);
      missing.remove(base);
      live(MoLibraryWatcher.offlineEvery).single.fire();
      await settle();
      expect(scanner.calls, ['quiet:$base:background']);
      expect(watcher.modes[base], MoWatchMode.watching);
    });

    test('来源变了（加了、移除了）：马上对一遍', () async {
      await watcher.attach();
      final other = Platform.isWindows ? r'E:\Anime' : '/anime';
      await store.setRoots(MoSourceRef(MoSourceKind.local, other), {'': other});
      MoLibraryScope.markUsed();
      await settle();
      expect(watcher.modes.keys.toSet(), {base, other});
      await store.forgetSource(MoSourceRef(MoSourceKind.local, other));
      MoLibraryScope.markUsed();
      await settle();
      expect(watcher.modes.keys.toSet(), {base});
    });

    test('启动补扫：默认开，1 分钟后在后台把本机扫描目录补扫一遍；关了不排', () async {
      await watcher.attach();
      live(MoLibraryWatcher.startupDelay).single.fire();
      await settle();
      expect(scanner.calls, ['quiet:$base:background']);
      watcher.dispose();
      SharedPreferences.setMockInitialValues({MoLibraryWatcher.startupKey: false, MoLibraryWatcher.watchKey: false});
      timers.clear();
      watcher = make();
      await watcher.attach();
      expect(live(MoLibraryWatcher.startupDelay), isEmpty);
      expect(watcher.running, isFalse, reason: '监视关着');
    });
  });

  group('真的系统监视（临时文件夹）', () {
    test('新放进一个视频：收到通知，等写完以后只扫那个文件夹', () async {
      SharedPreferences.setMockInitialValues({});
      final tmp = Directory.systemTemp.createTempSync('moduo-p1-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      Directory(p.join(tmp.path, '药屋')).createSync();
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      final src = MoSourceRef(MoSourceKind.local, tmp.path);
      await store.setRoots(src, {'': tmp.path});
      final scanner = _RecScanner(store);
      addTearDown(scanner.dispose);
      final timers = <_FakeTimer>[];
      final w = MoLibraryWatcher(
        store: () async => store,
        scanner: scanner,
        driveKind: (_) => MoDriveKind.fixed,
        timer: (d, f) {
          final t = _FakeTimer(d, f);
          timers.add(t);
          return t;
        },
      );
      addTearDown(w.dispose);
      await w.start();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      File(p.join(tmp.path, '药屋', '[G] Show - 01.mkv')).writeAsBytesSync(List.filled(10, 1));
      File(p.join(tmp.path, '药屋', 'Show - 01.ass')).writeAsStringSync('x');
      for (var i = 0; i < 100 && !timers.any((t) => t.isActive && t.duration == MoLibraryWatcher.quietFor); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      Future<void> fireQuiet() async {
        final t = timers.where((t) => t.isActive && t.duration == MoLibraryWatcher.quietFor).toList();
        expect(t, isNotEmpty);
        for (final x in t) {
          x.fire();
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      await fireQuiet();
      await fireQuiet();
      expect(scanner.calls, ['folder:药屋:watch']);
    });
  });

  group('扫描器', () {
    test('换了一块盘（卷序列号变了）：当连不上，不扫，记录一条都不动；移除再加回来就认新的那块', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      final tmp = Directory.systemTemp.createTempSync('moduo-p1-vol-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File(p.join(tmp.path, '01.mkv')).writeAsBytesSync(const [1]);
      final src = MoSourceRef(MoSourceKind.local, tmp.path);
      var serial = 111;
      final scanner = MoLibraryScanner(
          store: () async => store, delay: (_) async {}, listerFor: (s) async => MoLocalLister(s), volumeSerial: (_) => serial);
      addTearDown(scanner.dispose);
      await store.setRoots(src, {'': tmp.path});
      await scanner.scan();
      expect((await db.db.query('files')).length, 1);
      expect(await store.rootVolumeSerial((await store.roots()).single.id), 111, reason: '第一次扫时记上');
      // 换了一块空盘，盘符一样。
      File(p.join(tmp.path, '01.mkv')).deleteSync();
      serial = 222;
      final r = await scanner.scan();
      expect(r.errors.single, contains(moOtherVolumeText));
      expect((await db.db.query('files', where: 'missing_since IS NULL')).length, 1, reason: '没当成找不到了');
      expect((await store.roots()).single.lastError, moOtherVolumeText);
      // 用户认这块新盘：移除再加回来。
      await store.forgetSource(src);
      await store.setRoots(src, {'': tmp.path});
      final r2 = await scanner.scan();
      expect(r2.errors, isEmpty);
      expect(await store.rootVolumeSerial((await store.roots()).single.id), 222);
    });

    test('库升到第 7 版：扫描目录多一列卷序列号', () async {
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);
      expect(MoLibraryDb.version, greaterThanOrEqualTo(7));
      final cols = (await db.db.rawQuery('PRAGMA table_info(scan_roots)')).map((r) => r['name']);
      expect(cols, contains('volume_serial'));
    });

    test('播放时监视那一档也不跑，停止播放 30 秒后接着跑；用户点的照常', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      final tmp = Directory.systemTemp.createTempSync('moduo-p1-play-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      Directory(p.join(tmp.path, 'a')).createSync();
      final src = MoSourceRef(MoSourceKind.local, tmp.path);
      final timers = <_FakeTimer>[];
      final scanner = MoLibraryScanner(
        store: () async => store,
        delay: (_) async {},
        listerFor: (s) async => MoLocalLister(s),
        volumeSerial: (_) => null,
        timer: (d, f) {
          final t = _FakeTimer(d, f);
          timers.add(t);
          return t;
        },
      );
      addTearDown(scanner.dispose);
      await store.setRoots(src, {'': tmp.path});
      scanner.setPlaybackActive(true);
      final watched = scanner.scanFolder(src, 'a', priority: MoScanPriority.watch);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(scanner.isScanning, isFalse);
      expect(scanner.debugQueued, 1);
      expect(await scanner.scan(), isNotNull, reason: '用户点的照常');
      scanner.setPlaybackActive(false);
      timers.lastWhere((t) => t.duration == MoLibraryScanner.resumeAfterPlayback).fire();
      expect(await watched, isNotNull);
    });
  });

  group('设置 › 媒体来源', () {
    testWidgets('「自动扫描」两个开关默认开；关掉监视就停', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = (await tester.runAsync(() => MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate)))!;
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      final scope = MoLibraryScope(store: () async => store, sources: () async => const [], scanner: MoLibraryScanner(store: () async => store));
      final w = _SpyWatcher();
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope, watcher: w))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('自动扫描'), findsOneWidget);
      expect(find.text('监视本机文件夹的变动'), findsOneWidget);
      expect(find.text('有变动时自动更新媒体库'), findsOneWidget);
      expect(find.text('启动时扫描一次'), findsOneWidget);
      expect(find.text('本机和 SMB 只读取勾选的目录'), findsNothing, reason: '这一句在媒体来源页的顶上，不在这一块');
      await tester.tap(find.byKey(const ValueKey('mo-scope-watch')));
      await tester.pumpAndSettle();
      expect(w.stopped, 1);
      expect((await SharedPreferences.getInstance()).getBool(MoLibraryWatcher.watchKey), isFalse);
    });
  });
}

class _SpyWatcher extends MoLibraryWatcher {
  int stopped = 0;
  int started = 0;
  @override
  Future<void> stop() async => stopped++;
  @override
  Future<void> start() async => started++;
}
