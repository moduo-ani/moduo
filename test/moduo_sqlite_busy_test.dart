// 库加等待和卡死恢复：外部进程读着摩多的库、拿着共享锁时，摩多写库要等过去；等不过去时不能把
// 连接卡死。外部进程用 python 自带的 sqlite3 模拟（BEGIN、读一行拿到共享锁、睡一会儿、COMMIT）。
//
// 升级 sqflite_common / sqflite_common_ffi 前先跑这个文件：
// - 「回归①」记着上游的行为（COMMIT 撞 BUSY 后不处理就卡死）。它要是红了，说明上游修了，可以考虑拿掉
//   lib/moduo/platform/mo_sqlite_guard.dart 的绕路；
// - 「回归②」是绕路本身（原地强制 ROLLBACK 后排队的调用放出来、读写照常）。它红了，绕路失效，不能升级。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite_guard.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 外部进程拿着 [path] 的共享锁 [seconds] 秒；返回时已经拿到锁。
Future<Process> holdSharedLock(String path, double seconds) async {
  final p = await Process.start('python', [
    '-c',
    "import sqlite3,time,sys; c=sqlite3.connect(sys.argv[1], isolation_level=None); c.execute('BEGIN'); "
        "c.execute('SELECT count(*) FROM files').fetchall(); print('held', flush=True); time.sleep(float(sys.argv[2])); "
        "c.execute('COMMIT'); print('released', flush=True)",
    path,
    '$seconds',
  ]);
  final held = Completer<void>();
  p.stdout.transform(const SystemEncoding().decoder).listen((s) {
    if (s.contains('held') && !held.isCompleted) held.complete();
  });
  p.stderr.drain<void>();
  await held.future.timeout(const Duration(seconds: 20));
  return p;
}

class _Lister extends MoLibraryLister {
  _Lister(this.source, this.tree);
  @override
  final MoSourceRef source;
  final Map<String, List<MoListedEntry>> tree;
  @override
  String get rootLocator => '/';
  @override
  Duration get minInterval => Duration.zero;
  @override
  Future<List<MoListedEntry>> list(String locator) async => List.of(tree[locator] ?? const []);
}

void main() {
  sqfliteFfiInit();
  const src = MoSourceRef(MoSourceKind.local, r'D:\lib');
  MoListedEntry v(String n) => MoListedEntry(name: n, isDirectory: false, locator: '/$n', size: 1);

  late Directory dir;
  late String path;
  late List<String> logs;
  DebugPrintCallback? savedPrint;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mo-busy-');
    path = '${dir.path}${Platform.pathSeparator}moduo_library.db';
    logs = [];
    savedPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
  });
  tearDown(() {
    debugPrint = savedPrint!;
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<List<String>> names(MoLibraryDb db) async =>
      [for (final r in await db.db.rawQuery('SELECT name FROM files WHERE missing_since IS NULL ORDER BY name')) r['name']! as String];

  test('A：摩多的工厂开的连接都设了 busy_timeout 5000', () async {
    final db = await MoLibraryDb.openAt(path, factory: moDatabaseFactoryFfi);
    expect(db.db, isA<MoGuardedDatabase>());
    expect((await db.db.rawQuery('PRAGMA busy_timeout')).first.values.first, moSqliteBusyTimeoutMs);
    await db.close();
  });

  test('A：外部进程持共享锁 2 秒时扫描写库，等过去、结果对、没有「database has been locked」的警告', () async {
    final db = await MoLibraryDb.openAt(path, factory: moDatabaseFactoryFfi);
    final store = MoLibraryStore(db);
    await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv')]);
    final prints = <String>[];
    final holder = await holdSharedLock(path, 2);
    final t = Stopwatch()..start();
    await runZoned(
      () => store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv'), v('a - 02.mkv')]),
      zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) => prints.add(line)),
    );
    final waited = t.elapsedMilliseconds;
    expect(await holder.exitCode, 0);
    expect(waited, greaterThan(1000), reason: 'COMMIT 等外部放锁，不是立刻失败');
    expect(await names(db), ['a - 01.mkv', 'a - 02.mkv']);
    expect(prints.where((l) => l.contains('has been locked')), isEmpty);
    expect((db.db as MoGuardedDatabase).recoveries, 0, reason: '等过去了，用不着恢复');
    await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 03.mkv')]);
    expect(await names(db), ['a - 03.mkv']);
    await db.close();
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('回归①（上游行为）：不包一层、不设等待时 COMMIT 撞 BUSY，sqflite_common_ffi 2.3.7+1 把连接卡死', () async {
    final db = await MoLibraryDb.openAt(path, factory: databaseFactoryFfi);
    final store = MoLibraryStore(db);
    await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv')]);
    await db.db.rawQuery('PRAGMA busy_timeout = 0');
    final holder = await holdSharedLock(path, 1.5);
    Object? error;
    try {
      await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv'), v('a - 02.mkv')]);
    } catch (e) {
      error = e;
    }
    expect(error, isA<DatabaseException>());
    expect((error! as DatabaseException).getResultCode(), 5, reason: 'SQLITE_BUSY');
    await holder.exitCode;
    var returned = false;
    unawaited(db.db.rawQuery('SELECT 1').then((_) => returned = true, onError: (_) => returned = true));
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(returned, isFalse, reason: '外部早放锁了，这个连接上的读照样不返回：排在没收掉的事务后面（上游修了这条就会红）');
    await db.db.close();
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('回归②（绕路）：包了一层的连接 COMMIT 撞 BUSY，调用方拿到错误；原地回滚，排着队的读放出来，之后读写照常', () async {
    final db = await MoLibraryDb.openAt(path, factory: moDatabaseFactoryFfi);
    final store = MoLibraryStore(db);
    await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv')]);
    await db.db.rawQuery('PRAGMA busy_timeout = 0'); // 让它马上撞上，测试不用等 5 秒
    final holder = await holdSharedLock(path, 1.5);
    final write = store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv'), v('a - 02.mkv')]);
    final queued = db.db.rawQuery('SELECT count(*) AS n FROM files WHERE missing_since IS NULL'); // 排在写后面
    Object? error;
    try {
      await write;
    } catch (e) {
      error = e;
    }
    expect(moSqliteIsBusy(error!), isTrue, reason: '失败的那次写，调用方拿到明确的错误');
    expect((db.db as MoGuardedDatabase).recoveries, 1);
    expect((await queued.timeout(const Duration(seconds: 5))).first['n'], 1, reason: '排着队的读放出来了；失败的写回滚了');
    expect(logs.any((l) => l.contains('moduo_library.db') && l.contains('已原地回滚')), isTrue);
    await holder.exitCode;
    await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv'), v('a - 03.mkv')])
        .timeout(const Duration(seconds: 5));
    expect(await names(db), ['a - 01.mkv', 'a - 03.mkv']);
    await db.close();
  }, timeout: const Timeout(Duration(seconds: 60)));

  group('扫描', () {
    Future<(MoLibraryDb, MoLibraryScanner)> setUpScanner() async {
      final db = await MoLibraryDb.openAt(path, factory: moDatabaseFactoryFfi);
      final store = MoLibraryStore(db);
      await store.setRoots(src, {'': '/'});
      await store.applyListing(source: src, relPath: '', locator: '/', mtime: null, entries: [v('a - 01.mkv')]);
      final lister = _Lister(src, {
        '/': [v('a - 01.mkv'), v('a - 02.mkv')],
      });
      final scanner = MoLibraryScanner(store: () async => store, listerFor: (s) async => lister, delay: (_) async {});
      return (db, scanner);
    }

    test('撞上锁、等不过去：扫描那一层重做一次，第二次写成', () async {
      final (db, scanner) = await setUpScanner();
      await db.db.rawQuery('PRAGMA busy_timeout = 400');
      final holder = await holdSharedLock(path, 0.7); // 第一次等 0.4 秒没等到；重做时再等，外部 0.7 秒放锁
      final r = await scanner.scanFolder(src, '', priority: MoScanPriority.download);
      await holder.exitCode;
      expect(r?.errors ?? const [], isEmpty);
      expect(logs.any((l) => l.contains('撞上锁没写成，重做一次')), isTrue);
      expect(await names(db), ['a - 01.mkv', 'a - 02.mkv']);
      await db.close();
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('C：重做也没写成：记成错误，日志写哪一步、第几个文件夹、异常类型、SQLite 错误码，不写路径；之后照常', () async {
      final (db, scanner) = await setUpScanner();
      await db.db.rawQuery('PRAGMA busy_timeout = 200');
      final holder = await holdSharedLock(path, 2);
      final r = await scanner.scanFolder(src, '', priority: MoScanPriority.download);
      expect(r!.errors, hasLength(1));
      final line = logs.firstWhere((l) => l.startsWith('[MoLibraryScanner] 出错'));
      expect(line, contains('第 1 个文件夹'));
      expect(line, contains('SQLite 错误码 5'));
      expect(line, isNot(contains(r'D:\lib')));
      expect(line, isNot(contains('a - 0')));
      await holder.exitCode;
      final again = await scanner.scanFolder(src, '', priority: MoScanPriority.download);
      expect(again?.errors ?? const [], isEmpty, reason: '连接没卡住，外部放锁以后照常');
      expect(await names(db), ['a - 01.mkv', 'a - 02.mkv']);
      await db.close();
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
