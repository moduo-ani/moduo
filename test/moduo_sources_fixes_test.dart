import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/home/mo_home_library_index.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A 默认下载目录、B 本机文件夹去不掉、C 设置里直接添加来源、
/// D 新加的本机文件夹在媒体库里看不到。本机文件夹都是测试自己在临时目录里建的（0 字节的视频），不碰真实文件夹。
void main() {
  sqfliteFfiInit();

  late MoLibraryDb db;
  late MoLibraryStore store;
  late Directory tmp;
  late List<String> registered;
  late MoLibraryScanner scanner;
  late MoLibraryScope scope;

  MoSourceRef local(String path) => MoSourceRef(MoSourceKind.local, path, label: p.basename(path));

  /// 一个放着普通视频（不是番剧命名）的文件夹。
  String folderWith(String name, List<String> videos, {String? sub}) {
    final dir = Directory(p.join(tmp.path, name))..createSync(recursive: true);
    final into = sub == null ? dir : (Directory(p.join(dir.path, sub))..createSync());
    for (final v in videos) {
      File(p.join(into.path, v)).writeAsBytesSync(const []);
    }
    return dir.path;
  }

  Future<void> settle() async {
    for (var i = 0; i < 200 && (scanner.isScanning || scanner.debugQueued > 0); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    store = MoLibraryStore(db);
    tmp = Directory.systemTemp.createTempSync('moduo-sources-');
    registered = [];
    scanner = MoLibraryScanner(store: () async => store, delay: (_) async {}, listerFor: (s) async => MoLocalLister(s));
    scope = MoLibraryScope(
      store: () async => store,
      sources: () async => [for (final f in registered) local(f)],
      listerFor: (s) async => MoLocalLister(s),
      scanner: scanner,
      registerLocal: (f) async {
        if (!registered.contains(f)) registered.add(f);
      },
      unregisterLocal: (f) async => registered.remove(f),
    );
  });

  tearDown(() async {
    MoHomeLibraryIndex.libraryStoreForTest = null;
    scanner.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  group('新加的 WebDAV 连接马上扫一次', () {
    test('比添加前多出来的 WebDAV 连接各扫一次；本机文件夹、原来就有的连接不扫', () async {
      const old = MoSourceRef(MoSourceKind.webdav, 'conn-old', label: 'old');
      const fresh = MoSourceRef(MoSourceKind.webdav, 'conn-new', label: 'NAS');
      var list = <MoSourceRef>[old, local('D:/x')];
      final rec = _RecordingScanner(store);
      addTearDown(rec.dispose);
      final s = MoLibraryScope(store: () async => store, sources: () async => list, scanner: rec, registerLocal: (_) async {});
      final before = await moWebdavKeys(s);
      expect(before, {old.key});
      list = [old, fresh, local('D:/x')];
      final added = await moScanAddedConnections(s, before);
      expect(added, [fresh]);
      for (var i = 0; i < 50 && rec.scanned.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(rec.scanned, [fresh]);
      expect(await moScanAddedConnections(s, await moWebdavKeys(s)), isEmpty, reason: '没有新加的就不扫');
    });
  });

  group('D：新加的本机文件夹', () {
    testWidgets('设置 › 媒体来源开着时别处加了文件夹：扫完以后那一行的视频数跟着变（以前只有这一页点扫描才重读）', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope))),
      ));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await scope.addLocalFolder(folderWith('录像', ['a.mp4', 'b.mkv']));
        await settle();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('2 个视频'), findsOneWidget);
    });

    test('加完不用再勾选、再点扫描：整个文件夹算进扫描范围、马上扫；文件管理和未识别里都有它们', () async {
      final a = folderWith('家庭录像', ['生日.mp4', '旅行 2024.mkv']);
      final b = folderWith('教程', ['第一课.mp4'], sub: '基础');
      await scope.addLocalFolder(a);
      await scope.addLocalFolder(b);
      await settle();
      expect(registered, [a, b], reason: '记进来源列表');
      final roots = await store.roots();
      expect(roots.map((r) => (r.source.id, r.relPath)), containsAll([(a, ''), (b, '')]));
      expect(scope.rows.where((r) => r.source.kind == MoSourceKind.local).every((r) => r.roots.isNotEmpty), isTrue);
      // 文件管理：两个来源、里面的视频（子文件夹里的也有）。
      final index = MoFolderIndex(store: () async => store, sources: () async => [local(a), local(b)]);
      addTearDown(index.dispose);
      await index.refresh();
      expect(index.trees.map((t) => t.source.id), containsAll([a, b]));
      expect(index.nodeOf(moFolderKey(local(a), ''))!.videos, 2);
      expect(index.nodeOf(moFolderKey(local(b), ''))!.videos, 1);
      // 未识别：没认出番剧的视频都算。
      expect(await store.unrecognizedVideoCount(), 3);
      expect(index.unrecognizedTotal, 3);
      // 一行都没被记成「找不到了」。
      expect(await db.db.query('files', where: 'missing_since IS NOT NULL'), isEmpty);
    });

    test('以前的做法（只记进来源列表、不进扫描范围）：媒体库里什么都没有（复现）', () async {
      final a = folderWith('家庭录像', ['生日.mp4']);
      registered.add(a); // 底座的「添加」只做了这一步
      await scope.load();
      expect(scope.rows.single.roots, isEmpty, reason: '设置里写「未选目录」');
      await scanner.scan();
      expect(await store.unrecognizedVideoCount(), 0, reason: '不在扫描范围里：扫描不读它');
    });
  });

  group('B：本机文件夹去掉', () {
    test('移除：从来源列表、扫描范围、已扫到的记录里马上去掉；首页也不再退回去读它', () async {
      final a = folderWith('家庭录像', ['生日.mp4', '旅行.mkv']);
      await scope.addLocalFolder(a);
      await settle();
      expect(await store.unrecognizedVideoCount(), 2);
      MoHomeLibraryIndex.libraryStoreForTest = () async => store;
      expect(await MoHomeLibraryIndex.fromLibrary(), isNotEmpty);

      await scope.removeLocalFolder(local(a));
      expect(registered, isEmpty);
      expect(await store.roots(), isEmpty);
      expect(await db.db.query('files'), isEmpty);
      expect(scope.rows, isEmpty, reason: '设置里不再列出');
      expect(await MoHomeLibraryIndex.fromLibrary(), isEmpty, reason: '用过扫描范围：首页从库里读（空的），不退回读来源列表');
    });

    test('只取消勾选（不移除）：首页也不再显示它的视频（以前会退回去读底座的文件夹列表）', () async {
      final a = folderWith('家庭录像', ['生日.mp4']);
      await scope.addLocalFolder(a);
      await settle();
      await scope.save(local(a), const []);
      MoHomeLibraryIndex.libraryStoreForTest = () async => store;
      expect(await MoHomeLibraryIndex.fromLibrary(), isEmpty);
      expect(registered, [a], reason: '来源还在，设置里写「未选目录」');
    });

    test('从没用过扫描范围的老用户：首页照旧读来源列表（不变）', () async {
      MoHomeLibraryIndex.libraryStoreForTest = () async => store;
      expect(await MoHomeLibraryIndex.fromLibrary(), isNull);
    });

    testWidgets('设置 › 媒体来源 › 选择目录：本机文件夹那一行有「移除」，点了马上去掉', (tester) async {
      final a = await tester.runAsync(() async {
        final dir = folderWith('家庭录像', ['生日.mp4']);
        await scope.addLocalFolder(dir, scan: false);
        return dir;
      });
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope))),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目录').first);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final remove = find.byKey(const ValueKey('mo-tree-remove-家庭录像'));
      expect(remove, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(remove);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(registered, isEmpty);
      expect(find.byKey(const ValueKey('mo-tree-remove-家庭录像')), findsNothing);
      expect(a, isNotNull);
    });
  });

  group('移除下载保存位置前先确认', () {
    testWidgets('下载的保存位置在这个文件夹里：先问一句，取消不动；确认才移除', (tester) async {
      final a = await tester.runAsync(() async {
        final dir = folderWith('anime', ['a.mkv']);
        await scope.addLocalFolder(dir, scan: false);
        return dir;
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MoDownloadsSettings.savePathKey, p.join(a!, '葬送的芙莉莲'));
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: SingleChildScrollView(child: MoScanScopeSection(scope: scope))),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目录').first);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final remove = find.byKey(const ValueKey('mo-tree-remove-anime'));
      Future<void> tapRemove() async {
        await tester.runAsync(() async {
          await tester.tap(remove);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
      }

      await tapRemove();
      expect(find.text('移除下载保存位置？'), findsOneWidget);
      expect(find.text('新下载的番存在这里，移除后不会再自动进媒体库。'), findsOneWidget);
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(registered, [a]);
      await tapRemove();
      await tester.runAsync(() async {
        await tester.tap(find.text('移除').last);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(registered, isEmpty);
    });
  });

  group('C：设置里直接添加来源', () {
    testWidgets('「添加来源」那一行的按钮直接打开添加来源的弹窗，不跳到媒体库', (tester) async {
      var opened = 0;
      var wentLibrary = 0;
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MoScanScopeSection(
              scope: scope,
              onGoLibrary: () => wentLibrary++,
              addSource: (c) async {
                opened++;
                return null;
              },
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('本机文件夹、WebDAV 或 SMB'), findsOneWidget);
      expect(find.text('去媒体库'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-scope-add-source')));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(wentLibrary, 0);
    });
  });

  group('A：默认下载目录', () {
    MoManagedQbit qbit({required String data, required String program, bool test = false}) => MoManagedQbit(
          dataDir: () async => Directory(data),
          programDir: () => program,
          testProfile: () => test,
        );

    test('Moduo.exe 所在目录下的 dkp\\anime（两层）：第一次用到时建好', () async {
      final data = p.join(tmp.path, 'data');
      final program = p.join(tmp.path, 'Moduo');
      Directory(program).createSync();
      final dir = await qbit(data: data, program: program).chooseDefaultSaveDir();
      expect(dir, p.join(program, 'dkp', 'anime'));
      expect(Directory(dir).existsSync(), isTrue);
      expect(Directory(dir).listSync(), isEmpty, reason: '试写的小文件删掉了');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(MoManagedQbit.defaultSaveDirKey), dir);
      expect(prefs.getString(MoManagedQbit.defaultSaveFallbackKey), isNull);
    });

    test('程序目录写不进去：退回原来的位置（数据目录下的 downloads），记下来让设置里看得出', () async {
      final data = p.join(tmp.path, 'data');
      // 「程序目录」其实是个文件：在它下面建不了文件夹。
      final program = p.join(tmp.path, 'not-a-dir');
      File(program).writeAsStringSync('x');
      final dir = await qbit(data: data, program: program).chooseDefaultSaveDir();
      expect(dir, p.join(data, 'downloads'));
      expect(Directory(dir).existsSync(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(MoManagedQbit.defaultSaveFallbackKey), p.join(program, 'dkp', 'anime'));
      expect(prefs.getString(MoManagedQbit.defaultSaveDirKey), dir);
    });

    test('测试配置（MODUO_PROFILE）：用配置自己的目录，不写程序目录', () async {
      final data = p.join(tmp.path, 'profile');
      final program = p.join(tmp.path, 'Moduo');
      Directory(program).createSync();
      final dir = await qbit(data: data, program: program, test: true).chooseDefaultSaveDir();
      expect(dir, p.join(data, 'dkp', 'anime'));
      expect(Directory(p.join(program, 'dkp', 'anime')).existsSync(), isFalse);
    });

    test('老用户改用 Anime：程序目录能写时提议（不建文件夹）；「改用」建好并记成默认；「不用」以后不再提议', () async {
      final data = p.join(tmp.path, 'data');
      final program = p.join(tmp.path, 'Moduo');
      Directory(program).createSync();
      final m = qbit(data: data, program: program);
      final offer = await m.animeDirOffer();
      expect(offer, p.join(program, 'dkp', 'anime'));
      expect(Directory(offer!).existsSync(), isFalse, reason: '提议时不建');
      expect(Directory(program).listSync().whereType<File>(), isEmpty, reason: '试写的小文件删掉了');
      final dir = await m.adoptAnimeDir();
      expect(dir, offer);
      expect(Directory(dir).existsSync(), isTrue);
      expect((await SharedPreferences.getInstance()).getString(MoManagedQbit.defaultSaveDirKey), dir);
      await m.declineAnimeDir();
      expect(await m.animeDirOffer(), isNull);
    });

    test('老用户改用 Anime：程序目录写不进去时不提议；测试配置下提议的是配置目录下的', () async {
      final program = p.join(tmp.path, 'not-a-dir');
      File(program).writeAsStringSync('x');
      expect(await qbit(data: p.join(tmp.path, 'data'), program: program).animeDirOffer(), isNull);
      final real = p.join(tmp.path, 'Moduo');
      Directory(real).createSync();
      final profile = p.join(tmp.path, 'profile');
      expect(await qbit(data: profile, program: real, test: true).animeDirOffer(), p.join(profile, 'dkp', 'anime'));
      expect(Directory(real).listSync(), isEmpty, reason: '测试配置不碰程序目录');
    });

    test('自动算进媒体库的扫描范围（不扫）；取消或移除以后不再自动加回来', () async {
      final anime = folderWith('Anime', const []);
      await moAddDefaultSaveDirToLibrary(anime, scope: scope);
      expect(registered, [anime]);
      expect((await store.roots()).single.relPath, '');
      expect(scanner.isScanning, isFalse, reason: '新建的空文件夹，不扫');
      await scope.removeLocalFolder(local(anime));
      await moAddDefaultSaveDirToLibrary(anime, scope: scope);
      expect(registered, isEmpty, reason: '只加一次');
    });
  });
}

class _RecordingScanner extends MoLibraryScanner {
  _RecordingScanner(MoLibraryStore store) : super(store: () async => store, delay: (_) async {});
  final scanned = <MoSourceRef?>[];
  @override
  Future<MoScanResult> scan({MoSourceRef? only}) async {
    scanned.add(only);
    return MoScanResult(progress: const MoScanProgress(), finishedAt: DateTime(2026));
  }
}
