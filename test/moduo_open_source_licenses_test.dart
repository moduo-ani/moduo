// 「开源许可」里补登的非 pub 组件：读 exe 旁边的许可证文件，文件不在的那一项不出；只有说明的照样出。
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_open_source_licenses.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('moduo-licenses-'));
  tearDown(() => dir.deleteSync(recursive: true));

  void put(String rel, String text) {
    final f = File([dir.path, ...rel.split('/')].join(Platform.pathSeparator));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  test('有文件的出、带上说明；文件都不在的跳过；只有说明的照样出', () async {
    put('licenses/texts/GPL-3.0.txt', 'GNU GENERAL PUBLIC LICENSE');
    put('uosc/LICENSE.LGPL', 'GNU LESSER GENERAL PUBLIC LICENSE');
    final entries = await moBundledLicenseEntries(dir.path).toList();
    final byName = {for (final e in entries) e.packages.first: e};
    expect(byName.keys, containsAll(['libmpv (mpv, FFmpeg)', 'uosc', 'Rust crates']));
    expect(byName.containsKey('qBittorrent'), isFalse);
    final mpv = byName['libmpv (mpv, FFmpeg)']!.paragraphs.map((p) => p.text).join('\n');
    expect(mpv, contains('bcde6b93c'));
    expect(mpv, contains('GNU GENERAL PUBLIC LICENSE'));
    expect(byName['Rust crates']!.paragraphs.map((p) => p.text).join(), contains('rust-crates.txt'));
  });

  test('列表里每一项的文件都在仓库的 licenses/ 或发版目录约定的位置', () {
    for (final l in moBundledLicenses) {
      for (final rel in l.files) {
        expect(rel.startsWith('licenses/') || rel.startsWith('qbittorrent-nox/licenses/') || rel.startsWith('uosc/'), isTrue,
            reason: rel);
        if (rel.startsWith('licenses/')) {
          expect(File(rel).existsSync(), isTrue, reason: '仓库里缺 $rel');
        }
      }
    }
  });

  test('只登记一次', () async {
    LicenseRegistry.reset();
    moRegisterBundledLicenses(baseDir: dir.path);
    moRegisterBundledLicenses(baseDir: dir.path);
    final all = await LicenseRegistry.licenses.toList();
    expect(all.where((e) => e.packages.contains('Rust crates')), hasLength(1));
  });
}
