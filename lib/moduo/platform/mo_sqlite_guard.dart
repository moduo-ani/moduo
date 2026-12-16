// 摩多所有 SQLite 库都从这里开。这是唯一 import sqflite_common 内部文件（src/）的地方，
// 别处不许碰 src/。sqflite_common 2.5.6、sqflite_common_ffi 2.3.7+1 在 pubspec 里钉死，升级前先跑
// test/moduo_sqlite_busy_test.dart 的两条回归测试。
//
// A 等待：每个连接开的时候设 busy_timeout（[moSqliteBusyTimeoutMs]），外部进程读着库时 COMMIT 等过去。
// B 卡死恢复：sqflite_common_ffi 2.3.7+1 在 COMMIT 撞 SQLITE_BUSY 以后，SQLite 的事务还开着（autocommit 仍是 false），
// 后台 isolate 记着的事务号（sqflite_ffi_impl.dart 的 _currentTransactionId）只在发现 autocommit 回到 true 时才清，
// 而 Dart 这边已经把事务当成结束了——之后这个连接上不带事务号的调用全排在 _noTransactionHandlerQueue 里永远不返回，
// 别的调用等 Dart 那把锁，每 10 秒打一条「database has been locked for 0:00:10」。
// 恢复：事务（含批量提交，它也走 transaction）因为 BUSY 失败以后，在同一个连接上用强制事务号执行 ROLLBACK：SQLite 回滚
// 没提交的事务、后台清掉事务号、排着队的调用放出来；原来的错误照常抛给调用方（事务体里常有内存计数，不在这里重做）。
// ROLLBACK 自己也失败：写一条错误日志（异常类型、错误码、哪个库），照样把原来的错误抛出去，不再做别的。
// ignore_for_file: implementation_imports

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common/src/database_mixin.dart' show SqfliteDatabaseMixin;
import 'package:sqflite_common/src/transaction.dart' show getForcedSqfliteTransaction;

/// 写库时碰上别人拿着锁，最多等多久（毫秒）。
const int moSqliteBusyTimeoutMs = 5000;

/// SQLite 的「库被锁住」：SQLITE_BUSY（5）、SQLITE_LOCKED（6）。
bool moSqliteIsBusy(Object e) {
  if (e is! DatabaseException) return false;
  final code = e.getResultCode();
  return code == 5 || code == 6 || (code == null && e.toString().contains('database is locked'));
}

/// 能整个重做的写库（扫描、监视把一个文件夹的列表写回库）用：撞上锁（等满 busy_timeout 还没等到）时重做一次，
/// 再撞上就把错误抛给调用方。[what] 只写进日志（不含路径）。别的写库不要用：事务体里有内存计数的，重做会算重。
Future<T> moSqliteRetryOnceIfBusy<T>(String what, Future<T> Function() write) async {
  try {
    return await write();
  } catch (e) {
    if (!moSqliteIsBusy(e)) rethrow;
    debugPrint('[MoSqlite] $what 撞上锁没写成，重做一次');
    return await write();
  }
}

/// 包一层的工厂：开出来的每个连接设 busy_timeout，事务撞 BUSY 后原地恢复。
class MoGuardedDatabaseFactory implements DatabaseFactory {
  MoGuardedDatabaseFactory(this.inner);

  final DatabaseFactory inner;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async {
    final o = options ?? OpenDatabaseOptions();
    final configure = o.onConfigure;
    final guarded = OpenDatabaseOptions(
      version: o.version,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA busy_timeout = $moSqliteBusyTimeoutMs');
        if (configure != null) await configure(db);
      },
      onCreate: o.onCreate,
      onUpgrade: o.onUpgrade,
      onDowngrade: o.onDowngrade,
      onOpen: o.onOpen,
      readOnly: o.readOnly,
      singleInstance: o.singleInstance,
    );
    final db = await inner.openDatabase(path, options: guarded);
    return MoGuardedDatabase._(db, p.basename(path));
  }

  @override
  Future<String> getDatabasesPath() => inner.getDatabasesPath();
  @override
  Future<void> setDatabasesPath(String path) => inner.setDatabasesPath(path);
  @override
  Future<void> deleteDatabase(String path) => inner.deleteDatabase(path);
  @override
  Future<bool> databaseExists(String path) => inner.databaseExists(path);
  @override
  Future<void> writeDatabaseBytes(String path, Uint8List bytes) => inner.writeDatabaseBytes(path, bytes);
  @override
  Future<Uint8List> readDatabaseBytes(String path) => inner.readDatabaseBytes(path);
}

/// 包一层的连接：除了 [transaction]、[batch] 的提交，全部原样转给里面那个。
class MoGuardedDatabase implements Database {
  MoGuardedDatabase._(this.inner, this.name);

  final Database inner;

  /// 库的文件名（日志里写哪个库），不含目录。
  final String name;

  /// 测试用：恢复过几次。
  @visibleForTesting
  int recoveries = 0;

  @override
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action, {bool? exclusive}) async {
    try {
      return await inner.transaction(action, exclusive: exclusive);
    } catch (e) {
      if (moSqliteIsBusy(e)) await _recover(e);
      rethrow;
    }
  }

  /// 事务因为 BUSY 失败以后：同一个连接上强制 ROLLBACK，让后台清掉事务号、放出排队的调用。
  Future<void> _recover(Object original) async {
    final code = original is DatabaseException ? original.getResultCode() : null;
    final db = inner;
    if (db is! SqfliteDatabaseMixin) {
      debugPrint('[MoSqlite] $name 事务撞上锁（错误码 $code），这个连接不是 sqflite 的，没法原地回滚');
      return;
    }
    try {
      await db.txnExecute<dynamic>(getForcedSqfliteTransaction(db), 'ROLLBACK', null);
      recoveries++;
      debugPrint('[MoSqlite] $name 事务撞上锁（错误码 $code），已原地回滚，连接照常可用；这次的写没有生效');
    } catch (e) {
      if (e.toString().contains('no transaction is active')) {
        // 事务在 sqflite 里已经回滚过（失败的是事务中间的语句，不是 COMMIT），本来就没卡住
        debugPrint('[MoSqlite] $name 事务撞上锁（错误码 $code），事务已经回滚过，连接没有卡住；这次的写没有生效');
      } else {
        final c2 = e is DatabaseException ? e.getResultCode() : null;
        debugPrint('[MoSqlite] 错误：$name 事务撞上锁（错误码 $code）以后原地回滚也失败了：${e.runtimeType}，错误码 $c2');
      }
    }
  }

  @override
  Batch batch() => _MoGuardedBatch(inner.batch(), this);

  // ---- 以下原样转发
  @override
  String get path => inner.path;
  @override
  Future<void> close() => inner.close();
  @override
  Future<T> readTransaction<T>(Future<T> Function(Transaction txn) action) => inner.readTransaction(action);
  @override
  bool get isOpen => inner.isOpen;
  @override
  Database get database => this;
  @override
  // ignore: deprecated_member_use
  Future<T> devInvokeMethod<T>(String method, [Object? arguments]) => inner.devInvokeMethod(method, arguments);
  @override
  // ignore: deprecated_member_use
  Future<T> devInvokeSqlMethod<T>(String method, String sql, [List<Object?>? arguments]) => inner.devInvokeSqlMethod(method, sql, arguments);
  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) => inner.execute(sql, arguments);
  @override
  Future<int> rawInsert(String sql, [List<Object?>? arguments]) => inner.rawInsert(sql, arguments);
  @override
  Future<int> insert(String table, Map<String, Object?> values, {String? nullColumnHack, ConflictAlgorithm? conflictAlgorithm}) =>
      inner.insert(table, values, nullColumnHack: nullColumnHack, conflictAlgorithm: conflictAlgorithm);
  @override
  Future<List<Map<String, Object?>>> query(String table,
          {bool? distinct,
          List<String>? columns,
          String? where,
          List<Object?>? whereArgs,
          String? groupBy,
          String? having,
          String? orderBy,
          int? limit,
          int? offset}) =>
      inner.query(table,
          distinct: distinct,
          columns: columns,
          where: where,
          whereArgs: whereArgs,
          groupBy: groupBy,
          having: having,
          orderBy: orderBy,
          limit: limit,
          offset: offset);
  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? arguments]) => inner.rawQuery(sql, arguments);
  @override
  Future<QueryCursor> rawQueryCursor(String sql, List<Object?>? arguments, {int? bufferSize}) =>
      inner.rawQueryCursor(sql, arguments, bufferSize: bufferSize);
  @override
  Future<QueryCursor> queryCursor(String table,
          {bool? distinct,
          List<String>? columns,
          String? where,
          List<Object?>? whereArgs,
          String? groupBy,
          String? having,
          String? orderBy,
          int? limit,
          int? offset,
          int? bufferSize}) =>
      inner.queryCursor(table,
          distinct: distinct,
          columns: columns,
          where: where,
          whereArgs: whereArgs,
          groupBy: groupBy,
          having: having,
          orderBy: orderBy,
          limit: limit,
          offset: offset,
          bufferSize: bufferSize);
  @override
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]) => inner.rawUpdate(sql, arguments);
  @override
  Future<int> update(String table, Map<String, Object?> values,
          {String? where, List<Object?>? whereArgs, ConflictAlgorithm? conflictAlgorithm}) =>
      inner.update(table, values, where: where, whereArgs: whereArgs, conflictAlgorithm: conflictAlgorithm);
  @override
  Future<int> rawDelete(String sql, [List<Object?>? arguments]) => inner.rawDelete(sql, arguments);
  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) => inner.delete(table, where: where, whereArgs: whereArgs);
}

/// 连接上开的批量：提交（commit 自己开事务）撞 BUSY 时同样原地恢复；别的原样转发。
class _MoGuardedBatch implements Batch {
  _MoGuardedBatch(this.inner, this.db);

  final Batch inner;
  final MoGuardedDatabase db;

  @override
  Future<List<Object?>> commit({bool? exclusive, bool? noResult, bool? continueOnError}) async {
    try {
      return await inner.commit(exclusive: exclusive, noResult: noResult, continueOnError: continueOnError);
    } catch (e) {
      if (moSqliteIsBusy(e)) await db._recover(e);
      rethrow;
    }
  }

  @override
  Future<List<Object?>> apply({bool? noResult, bool? continueOnError}) => inner.apply(noResult: noResult, continueOnError: continueOnError);
  @override
  void rawInsert(String sql, [List<Object?>? arguments]) => inner.rawInsert(sql, arguments);
  @override
  void insert(String table, Map<String, Object?> values, {String? nullColumnHack, ConflictAlgorithm? conflictAlgorithm}) =>
      inner.insert(table, values, nullColumnHack: nullColumnHack, conflictAlgorithm: conflictAlgorithm);
  @override
  void rawUpdate(String sql, [List<Object?>? arguments]) => inner.rawUpdate(sql, arguments);
  @override
  void update(String table, Map<String, Object?> values, {String? where, List<Object?>? whereArgs, ConflictAlgorithm? conflictAlgorithm}) =>
      inner.update(table, values, where: where, whereArgs: whereArgs, conflictAlgorithm: conflictAlgorithm);
  @override
  void rawDelete(String sql, [List<Object?>? arguments]) => inner.rawDelete(sql, arguments);
  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) => inner.delete(table, where: where, whereArgs: whereArgs);
  @override
  void execute(String sql, [List<Object?>? arguments]) => inner.execute(sql, arguments);
  @override
  void query(String table,
          {bool? distinct,
          List<String>? columns,
          String? where,
          List<Object?>? whereArgs,
          String? groupBy,
          String? having,
          String? orderBy,
          int? limit,
          int? offset}) =>
      inner.query(table,
          distinct: distinct,
          columns: columns,
          where: where,
          whereArgs: whereArgs,
          groupBy: groupBy,
          having: having,
          orderBy: orderBy,
          limit: limit,
          offset: offset);
  @override
  void rawQuery(String sql, [List<Object?>? arguments]) => inner.rawQuery(sql, arguments);
  @override
  int get length => inner.length;
}
