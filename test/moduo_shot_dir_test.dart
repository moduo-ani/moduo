import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'moduo_shot_dir.dart';

void main() {
  test('没设不存图；空的、盘符根目录、不存在的目录报错；已经有的目录照用', () {
    final tmp = Directory.systemTemp.createTempSync('shots');
    addTearDown(() => tmp.deleteSync(recursive: true));
    String? of(String? v) => moShotDir('X', env: {if (v != null) 'X': v});
    expect(of(null), isNull);
    expect(of(tmp.path), tmp.path);
    final roots = Platform.isWindows ? const ['C:\\', 'C:/', '/', '\\', 'C:/Windows/..'] : const ['/', '/tmp/..'];
    for (final bad in ['', ' ', ...roots, '${tmp.path}/none']) {
      expect(() => of(bad), throwsArgumentError, reason: '「$bad」');
    }
  });
}
