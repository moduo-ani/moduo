import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_sqlite.dart';
import 'package:path/path.dart' as p;

void main() {
  test('随包的 sqlite3.dll 在 exe 旁边', () {
    final exe = p.join('C:', 'Apps', 'Moduo', 'Moduo.exe');
    expect(moSqliteBundledPath(exe), p.join('C:', 'Apps', 'Moduo', 'sqlite3.dll'));
  });

  test('退回时用系统 System32 里的 winsqlite3.dll（全路径）', () {
    final path = moSqliteSystemPath();
    expect(p.basename(path), 'winsqlite3.dll');
    expect(p.basename(p.dirname(path)), 'System32');
  });
}
