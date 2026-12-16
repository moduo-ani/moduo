import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo_writer.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 片库记录第三步「写」：可选的 tvshow.nfo 写入。临时文件夹里放假的片子（几个字节的空文件）。
void main() {
  sqfliteFfiInit();
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moduo_nfo_');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  /// 文件夹里每个文件的名字、大小、修改时间（写入前后比一比，确认别的文件一个没动）。
  Future<Map<String, (int, DateTime)>> snapshot(Directory d) async => {
        for (final f in d.listSync(recursive: true).whereType<File>())
          if (p.basename(f.path) != moTvShowNfoName) p.relative(f.path, from: d.path): (f.lengthSync(), f.lastModifiedSync()),
      };

  group('内容', () {
    test('Kodi 格式：Bangumi 号两种写法都有、带摩多那一行；读回来对得上', () {
      final text = moTvShowNfoContent(bangumiId: 568244, title: '药屋少女的呢喃 第三季', originalTitle: '薬屋のひとりごと 第3期', date: '2026-10-03');
      expect(text, contains('<bangumiid>568244</bangumiid>'));
      expect(text, contains('<uniqueid type="bangumi" default="true">568244</uniqueid>'));
      expect(text, contains('<year>2026</year>'));
      expect(text, contains('<premiered>2026-10-03</premiered>'));
      expect(text, isNot(contains('tmdb')), reason: '不知道 TMDB 号时不写');
      expect(moIsModuoNfo(text.codeUnits), isTrue);
      final back = moParseTvShowNfo(text)!;
      expect(back.bangumiId, 568244);
      expect(back.title, '药屋少女的呢喃 第三季');
      expect(back.originalTitle, '薬屋のひとりごと 第3期');
    });

    test('知道 TMDB 号时两种写法都带上；标题里的 & < > 转义；原名和标题一样时不重复写', () {
      final text = moTvShowNfoContent(bangumiId: 1, title: 'A & <B>', originalTitle: 'A & <B>', tmdbId: 680);
      expect(text, contains('<title>A &amp; &lt;B&gt;</title>'));
      expect(text, isNot(contains('<originaltitle>')));
      expect(text, contains('<tmdbid>680</tmdbid>'));
      expect(text, contains('<uniqueid type="tmdb">680</uniqueid>'));
      expect(moParseTvShowNfo(text)!.tmdbId, 680);
    });

    test('别的程序写的认不出是摩多写的', () {
      expect(moIsModuoNfo('<tvshow><bangumiid>1</bangumiid></tvshow>'.codeUnits), isFalse);
    });
  });

  group('写文件', () {
    test('新写：只多一个 tvshow.nfo，别的文件不动，不留临时文件', () async {
      final show = Directory(p.join(tmp.path, '番剧 A'))..createSync();
      File(p.join(show.path, '[Sub] A - 01.mkv')).writeAsStringSync('x');
      Directory(p.join(show.path, 'SPs')).createSync();
      File(p.join(show.path, 'SPs', 'a.mkv')).writeAsStringSync('yy');
      final before = await snapshot(show);
      final text = moTvShowNfoContent(bangumiId: 7, title: 'A');
      final r = await moWriteTvShowNfo(show.path, text);
      expect(r.outcome, MoNfoWriteOutcome.written);
      expect(File(p.join(show.path, moTvShowNfoName)).readAsStringSync(), text);
      expect(await snapshot(show), before);
      expect(show.listSync().map((e) => p.basename(e.path)).toSet(), {'[Sub] A - 01.mkv', 'SPs', moTvShowNfoName});
    });

    test('已有别的程序写的 NFO：不动（内容、修改时间都不变）', () async {
      final show = Directory(p.join(tmp.path, 'B'))..createSync();
      final nfo = File(p.join(show.path, moTvShowNfoName))..writeAsStringSync('<tvshow><title>mine</title></tvshow>');
      final t0 = nfo.lastModifiedSync();
      final r = await moWriteTvShowNfo(show.path, moTvShowNfoContent(bangumiId: 7, title: 'B'));
      expect(r.outcome, MoNfoWriteOutcome.foreign);
      expect(nfo.readAsStringSync(), '<tvshow><title>mine</title></tvshow>');
      expect(nfo.lastModifiedSync(), t0);
    });

    test('摩多写的：内容一样不写，识别结果变了就更新', () async {
      final show = Directory(p.join(tmp.path, 'C'))..createSync();
      final first = moTvShowNfoContent(bangumiId: 7, title: 'C');
      expect((await moWriteTvShowNfo(show.path, first)).outcome, MoNfoWriteOutcome.written);
      expect((await moWriteTvShowNfo(show.path, first)).outcome, MoNfoWriteOutcome.unchanged);
      final second = moTvShowNfoContent(bangumiId: 8, title: 'C2');
      expect((await moWriteTvShowNfo(show.path, second)).outcome, MoNfoWriteOutcome.written);
      expect(moParseTvShowNfo(File(p.join(show.path, moTvShowNfoName)).readAsStringSync())!.bangumiId, 8);
    });

    test('写不成：记成失败、不抛异常、临时文件删掉；文件夹不在了算 noFolder', () async {
      final show = Directory(p.join(tmp.path, 'D'))..createSync();
      // tvshow.nfo 是个文件夹：改名盖不上去
      Directory(p.join(show.path, moTvShowNfoName)).createSync();
      final r = await moWriteTvShowNfo(show.path, moTvShowNfoContent(bangumiId: 7));
      expect(r.outcome, MoNfoWriteOutcome.failed);
      expect(r.error, isNotNull);
      expect(show.listSync().map((e) => p.basename(e.path)).toList(), [moTvShowNfoName]);
      expect((await moWriteTvShowNfo(p.join(tmp.path, 'gone'), 'x')).outcome, MoNfoWriteOutcome.noFolder);
    });
  });

  group('MoNfoWriter', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late MoSourceRef lib;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoLibraryStore(db);
      lib = MoSourceRef(MoSourceKind.local, tmp.path);
    });

    tearDown(() async => db.db.close());

    Future<void> group(String dir, String state, int? subject, {MoSourceRef? source}) async {
      final s = source ?? lib;
      await db.db.insert('groups', {
        'source_kind': s.kind.name,
        'source_id': s.id,
        'group_dir': dir,
        'state': state,
        'subject_id': subject,
        'title': 'T$subject',
      });
    }

    Directory folder(String rel) => Directory(p.joinAll([tmp.path, ...rel.split('/')]))..createSync(recursive: true);
    File nfo(String rel) => File(p.joinAll([tmp.path, ...rel.split('/'), moTvShowNfoName]));

    test('默认关：什么都不写；打开后只给认出的组写，记下结果；关掉后已写的留着', () async {
      folder('A');
      folder('B');
      folder('C');
      folder('D');
      folder('mix');
      await group('A', 'auto', 11);
      await group('B', 'manual', 12);
      await group('C', 'pending', 13);
      await group('D', 'ignored', null);
      await group('mix//2', 'auto', 15);   // 一个文件夹混放几部番拆开的组
      await group('', 'auto', 16);         // 片库最上面那一层
      final w = MoNfoWriter(store: () async => store);
      await w.run();
      expect(nfo('A').existsSync(), isFalse, reason: '默认关');

      await w.setEnabled(lib, true);
      expect(moParseTvShowNfo(nfo('A').readAsStringSync())!.bangumiId, 11);
      expect(moParseTvShowNfo(nfo('B').readAsStringSync())!.bangumiId, 12);
      expect(nfo('C').existsSync(), isFalse, reason: '待确认的不写');
      expect(nfo('D').existsSync(), isFalse, reason: '不是番剧的不写');
      expect(nfo('mix').existsSync(), isFalse, reason: '混放的文件夹不写');
      expect(File(p.join(tmp.path, moTvShowNfoName)).existsSync(), isFalse, reason: '片库最上面那一层不写');
      final st = w.statusOf(lib)!;
      expect((st.written, st.foreign, st.failed), (2, 0, 0));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(MoNfoWriter.enabledKey), [lib.key]);
      expect(prefs.getString(MoNfoWriter.statusKey), contains('"written":2'));

      await w.setEnabled(lib, false);
      expect(nfo('A').existsSync(), isTrue, reason: '关掉后已写的留着');
      expect(w.isEnabled(lib), isFalse);
    });

    test('别的程序的 NFO 不动、计数；没写成的记下，下次再试', () async {
      folder('A');
      final b = folder('B');
      File(p.join(b.path, moTvShowNfoName)).writeAsStringSync('<tvshow><bangumiid>99</bangumiid></tvshow>');
      final c = folder('C');
      Directory(p.join(c.path, moTvShowNfoName)).createSync();   // 写不成
      await group('A', 'auto', 11);
      await group('B', 'auto', 12);
      await group('C', 'auto', 13);
      final w = MoNfoWriter(store: () async => store);
      await w.setEnabled(lib, true);
      var st = w.statusOf(lib)!;
      expect((st.written, st.foreign, st.failed), (1, 1, 1));
      expect(moParseTvShowNfo(File(p.join(b.path, moTvShowNfoName)).readAsStringSync())!.bangumiId, 99);

      Directory(p.join(c.path, moTvShowNfoName)).deleteSync();
      await w.run();
      st = w.statusOf(lib)!;
      expect((st.written, st.foreign, st.failed), (2, 1, 0), reason: '下一遍补上');
    });

    test('网络来源不能打开', () async {
      final w = MoNfoWriter(store: () async => store);
      const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1');
      await w.setEnabled(nas, true);
      expect(w.isEnabled(nas), isFalse);
      expect(MoNfoWriter.supports(nas), isFalse);
    });

    test('重新读设置：开关和上一遍的结果都还在', () async {
      folder('A');
      await group('A', 'auto', 11);
      final w = MoNfoWriter(store: () async => store);
      await w.setEnabled(lib, true);
      final again = MoNfoWriter(store: () async => store);
      await again.load();
      expect(again.isEnabled(lib), isTrue);
      expect(again.statusOf(lib)!.written, 1);
    });
  });
}
