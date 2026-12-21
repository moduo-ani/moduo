import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite_backup.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// 订阅库、媒体库升级表结构之前留的备份：每次都是当下的；上次没正常退出、旁边还有日志文件时也不少、不坏；升级没成时
/// 库还是升级前的样子。两种打开方式都查：测试常用的原始工厂，和应用里用的包了一层的。
void main() {
  sqfliteFfiInit();

  late Directory tmp;
  late String path;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moduo_db_backup');
    path = '${tmp.path}/data.db';
  });
  tearDown(() => tmp.delete(recursive: true));

  /// 不经过我们的代码看一个库。
  T look<T>(String file, T Function(s3.Database db) read) {
    final db = s3.sqlite3.open(file, mode: s3.OpenMode.readOnly);
    try {
      return read(db);
    } finally {
      db.dispose();
    }
  }

  int versionOf(String file) => look(file, (db) => db.userVersion);
  String checkOf(String file) => look(file, (db) => db.select('PRAGMA integrity_check').first.values.first! as String);
  List<String> tables(String file) => look(file, (db) => [for (final r in db.select('SELECT type, name, sql FROM sqlite_master ORDER BY name')) '${r.values}']);

  final cases = <({String name, int version, Future<Database> Function(DatabaseFactory f) open, Future<void> Function(Database, int, int) migrate})>[
    (
      name: '订阅库',
      version: MoFeedStore.version,
      open: (f) async => (await MoFeedStore.openAt(path, factory: f)).db,
      migrate: MoFeedStore.applyMigrations,
    ),
    (
      name: '媒体库',
      version: MoLibraryDb.version,
      open: (f) async => (await MoLibraryDb.openAt(path, factory: f)).db,
      migrate: MoLibraryDb.applyMigrations,
    ),
  ];

  for (final c in cases) {
    final before = c.version - 1;

    /// 旧版本的库，加一张只有测试用的表放数据。
    Future<void> makeOld({List<int> rows = const [1, 2, 3]}) async {
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: before, onCreate: (db, v) => c.migrate(db, 0, before)));
      await db.execute('CREATE TABLE IF NOT EXISTS mine(id INTEGER PRIMARY KEY, body TEXT)');
      for (final r in rows) {
        await db.insert('mine', {'id': r, 'body': 'x' * 2000});
      }
      await db.close();
    }

    List<int> ids(String file) => look(file, (db) => [for (final r in db.select('SELECT id FROM mine ORDER BY id')) r['id'] as int]);

    group(c.name, () {
      for (final (how, factory) in [('原始工厂', databaseFactoryFfi), ('应用里用的', moDatabaseFactory)]) {
        test('升级前留一份当下的，以前留的换掉（$how）', () async {
          await makeOld();
          File('$path.v$before.bak').writeAsStringSync('很久以前留的');
          await (await c.open(factory)).close();
          expect(versionOf(path), c.version);
          expect(versionOf('$path.v$before.bak'), before);
          expect(ids('$path.v$before.bak'), [1, 2, 3]);
          expect(File('$path.v$before.bak.tmp').existsSync(), isFalse);
          // 不用升级时不动备份。
          final at = File('$path.v$before.bak').lastModifiedSync();
          await (await c.open(factory)).close();
          expect(File('$path.v$before.bak').lastModifiedSync(), at);
        });

        test('写到一半被强行结束，旁边有 -journal：备份是没写坏的那份（$how）', () async {
          final live = '${tmp.path}/live.db';
          await makeOld(rows: [for (var i = 1; i <= 50; i++) i]);
          File(path).renameSync(live);
          final db = s3.sqlite3.open(live);
          db.execute('PRAGMA cache_size = 1');
          db.execute('BEGIN');
          db.execute("UPDATE mine SET body = 'half' WHERE id <= 40");
          db.execute('DELETE FROM mine WHERE id > 40');
          // 这时像断电那样把两个文件留下来。
          File(live).copySync(path);
          File('$live-journal').copySync('$path-journal');
          db.execute('ROLLBACK');
          db.dispose();
          // 只拷主文件：里面是写了一半的。
          final naive = '${tmp.path}/naive.db';
          File(path).copySync(naive);
          String body(String f) => look(f, (db) => '${db.select('SELECT COUNT(*) AS n, MAX(LENGTH(body)) AS l, MIN(LENGTH(body)) AS s FROM mine').first.values}');
          var naiveOk = false;
          try {
            naiveOk = body(naive) == '[50, 2000, 2000]';
          } on s3.SqliteException {
            // 坏得读不出来。
          }
          expect(naiveOk, isFalse, reason: '这个测试要真的造出写了一半的主文件');

          await (await c.open(factory)).close();
          final bak = '$path.v$before.bak';
          expect(checkOf(bak), 'ok');
          expect(body(bak), '[50, 2000, 2000]');
          expect(body(path), '[50, 2000, 2000]');
          expect(versionOf(path), c.version);
        });

        test('旁边有 -wal，新写的还不在主文件里：备份里也有（$how）', () async {
          final live = '${tmp.path}/live.db';
          await makeOld();
          File(path).renameSync(live);
          final db = s3.sqlite3.open(live);
          db.execute('PRAGMA journal_mode = WAL');
          db.execute('PRAGMA wal_autocheckpoint = 0');
          db.execute("INSERT INTO mine VALUES(4, 'late')");
          File(live).copySync(path);
          File('$live-wal').copySync('$path-wal');
          db.dispose();
          final naive = '${tmp.path}/naive.db';
          File(path).copySync(naive);
          final only = s3.sqlite3.open(naive);
          expect([for (final r in only.select('SELECT id FROM mine')) r['id']], [1, 2, 3], reason: '只拷主文件会少第 4 条');
          only.dispose();

          await (await c.open(factory)).close();
          final bak = s3.sqlite3.open('$path.v$before.bak');
          expect([for (final r in bak.select('SELECT id FROM mine ORDER BY id')) r['id']], [1, 2, 3, 4]);
          bak.dispose();
        });

        test('升级没成：整个回滚，数据、表结构、版本号都是升级前的，备份也在（$how）', () async {
          // 一份坏的旧库：版本号对，表都没有，升级改表时出错。
          final db = await databaseFactoryFfi.openDatabase(path);
          await db.execute('CREATE TABLE mine(id INTEGER PRIMARY KEY, body TEXT)');
          await db.insert('mine', {'id': 7});
          await db.setVersion(1);
          await db.close();
          final was = tables(path);
          await expectLater(c.open(factory), throwsA(anything));
          expect(versionOf(path), 1);
          expect(tables(path), was);
          expect(ids(path), [7]);
          expect(ids('$path.v1.bak'), [7]);
        });
      }
    });
  }

  test('库读不出来时不留备份，也不动它', () async {
    File(path).writeAsStringSync('这不是一个库' * 200);
    final before = File(path).readAsBytesSync();
    expect(await moBackupBeforeUpgrade(moDatabaseFactory, path, 9), 0);
    expect(File(path).readAsBytesSync(), before);
    expect(tmp.listSync(), hasLength(1));
  });
}
