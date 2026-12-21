import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// 升级表结构之前留一份当下的库：[path] 的版本比 [version] 低时，在旁边存成 `<文件名>.v<旧版本>.bak`（以前留的换掉），
/// 返回旧版本号；不用升级、还没有这个库时返回 0。
///
/// - 升级本身在一个事务里做，没成就整个回滚，库还是升级前的样子。备份只给人手动找回用，不自动拷回去：退回旧版用过一阵再升
///   上来时，以前那份已经旧了，盖回去会丢东西。
/// - 用 `VACUUM INTO` 存，不直接拷文件：上次没正常退出时，库旁边还有没收尾的 `-journal`（主文件里是写了一半的）或者 `-wal`
///   （新写的还不在主文件里），只拷主文件是坏的或者少数据。为此这里照平常那样打开，不用只读：只读打开时收不了尾。
///   太旧的 SQLite 没有 `VACUUM INTO`，就关掉以后拷文件（打开时已经收过尾）。
/// - 先写临时名字再换上：写到一半断了，以前那份还在。
/// - 库读不出来（坏了、被占用）时返回 0，由接着打开的那一步报错；读得出来却留不下备份（磁盘满了）时把错误抛出去，先不升级。
Future<int> moBackupBeforeUpgrade(DatabaseFactory factory, String path, int version) async {
  if (path == inMemoryDatabasePath || !File(path).existsSync()) return 0;
  final int old;
  final Database db;
  try {
    db = await factory.openDatabase(path);
  } catch (_) {
    return 0;
  }
  var stored = false;
  File? tmp;
  try {
    // 不用 getVersion()：它只认 sqflite 自己的库对象，包了一层的（MoGuardedDatabase）会抛错。
    old = (await db.rawQuery('PRAGMA user_version')).first.values.first! as int;
    if (old <= 0 || old >= version) return 0;
    tmp = File('$path.v$old.bak.tmp');
    if (tmp.existsSync()) tmp.deleteSync();
    try {
      await db.execute('VACUUM INTO ?', [tmp.path]);
      stored = true;
    } on DatabaseException catch (e) {
      debugPrint('[MoSqlite] 备份改用拷文件：${e.getResultCode()}');
      if (tmp.existsSync()) tmp.deleteSync();
    }
  } on DatabaseException {
    return 0;
  } finally {
    await db.close();
  }
  if (!stored) File(path).copySync(tmp.path);
  tmp.renameSync('$path.v$old.bak');
  return old;
}
