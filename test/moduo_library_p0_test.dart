import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo_writer.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库索引：「找不到了」不马上删、整片消失保护、
/// WebDAV 解析失败报错、隐藏文件、扫描队列。全用假的列目录和本机临时文件夹，不连任何服务器。

/// 内存里的目录树；某一层可以设成抛错。
class _Lister extends MoLibraryLister {
  _Lister(this.source);

  @override
  final MoSourceRef source;
  final Map<String, List<MoListedEntry>> tree = {};
  final List<String> listed = [];
  final Set<String> failing = {};

  /// 列某一层之前先等它（返回 null 不等）。
  Future<void>? Function(String locator)? onList;

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => Duration.zero;

  void dir(String parent, String name) {
    final path = parent == '/' ? '/$name' : '$parent/$name';
    tree.putIfAbsent(parent, () => []).add(MoListedEntry(name: name, isDirectory: true, locator: path));
    tree.putIfAbsent(path, () => []);
  }

  void files(String parent, Iterable<String> names) {
    for (final n in names) {
      tree.putIfAbsent(parent, () => []).add(MoListedEntry(
          name: n, isDirectory: false, locator: '$parent/$n', size: 1, modified: DateTime(2026)));
    }
  }

  /// 小文件的内容（片库记录读 tvshow.nfo）。
  final Map<String, List<int>> contents = {};
  final List<String> reads = [];

  @override
  Future<Uint8List?> readSmall(String locator, {int maxBytes = 512 * 1024}) async {
    reads.add(locator);
    final c = contents[locator];
    return c == null ? null : Uint8List.fromList(c);
  }

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    listed.add(locator);
    final wait = onList?.call(locator);
    if (wait != null) await wait;
    if (failing.contains(locator)) throw const SocketException('Connection refused');
    return List.of(tree[locator] ?? const []);
  }
}

List<String> _eps(String show, int from, int to) => [
      for (var i = from; i <= to; i++) '[Group] $show - ${i.toString().padLeft(2, '0')} [1080p].mkv',
    ];

void main() {
  sqfliteFfiInit();
  const nas = MoSourceRef(MoSourceKind.smb, 'conn-1', label: '客厅 NAS');
  final t0 = DateTime(2026, 11, 18, 12);

  late MoLibraryDb db;
  late MoLibraryStore store;

  setUp(() async {
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    store = MoLibraryStore(db);
  });

  tearDown(() async => db.close());

  Future<int> presentVideos() async => (await store.folderSummaries()).fold<int>(0, (n, f) => n + f.files);
  Future<List<Map<String, Object?>>> fileRows([String? dir]) =>
      db.db.query('files', where: dir == null ? null : 'dir_path = ?', whereArgs: dir == null ? null : [dir]);

  MoListedEntry d(String name, String parent) =>
      MoListedEntry(name: name, isDirectory: true, locator: parent == '' ? '/$name' : '/$parent/$name');
  List<MoListedEntry> vids(String dir, Iterable<String> names) => [
        for (final n in names)
          MoListedEntry(name: n, isDirectory: false, locator: '/$dir/$n', size: 1, modified: DateTime(2026)),
      ];

  group('库升级', () {
    test('从版本 4 升到 5：旧行的 missing_since 为空，升级前留一份备份', () async {
      final dir = Directory.systemTemp.createTempSync('moduo-p0-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}${Platform.pathSeparator}moduo_library.db';
      final old = await databaseFactoryFfiNoIsolate.openDatabase(path,
          options: OpenDatabaseOptions(version: 4, onCreate: (db, v) => MoLibraryDb.applyMigrations(db, 0, 4)));
      await old.insert('files', {
        'source_kind': 'smb',
        'source_id': 'conn-1',
        'rel_path': 'a/01.mkv',
        'dir_path': 'a',
        'name': '01.mkv',
        'locator': '/a/01.mkv',
        'first_seen': 1,
        'last_seen': 1,
        'parser_version': 0,
      });
      await old.insert('dirs', {'source_kind': 'smb', 'source_id': 'conn-1', 'rel_path': 'a', 'locator': '/a'});
      await old.close();

      final upgraded = await MoLibraryDb.openAt(path, factory: databaseFactoryFfiNoIsolate);
      addTearDown(upgraded.close);
      expect(await upgraded.db.getVersion(), MoLibraryDb.version);
      final f = (await upgraded.db.query('files')).single;
      expect(f['missing_since'], isNull);
      expect(f['missing_checks'], 0);
      final dd = (await upgraded.db.query('dirs')).single;
      expect(dd['missing_since'], isNull);
      expect(dd['suspect_since'], isNull);
      expect(File('$path.v4.bak').existsSync(), isTrue, reason: '升级前的备份');
    });
  });

  group('找不到了：先藏起来，不马上删', () {
    const show = '药屋';

    Future<void> seed() async {
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 1, entries: [d(show, '')], now: t0);
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 1, entries: vids(show, _eps('Kusuriya', 1, 3)), now: t0);
    }

    test('少了一集：记「找不到了」、界面上不显示；又回来了就恢复', () async {
      await seed();
      expect(await presentVideos(), 3);
      final change = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: vids(show, _eps('Kusuriya', 1, 2)), now: t0);
      expect(change.removed, 1);
      expect(change.suspect, isFalse);
      expect(await presentVideos(), 2);
      expect((await fileRows(show)).length, 3, reason: '行还在');
      expect((await store.dirFiles(nas, show)).length, 2);
      expect((await store.dir(nas, show))!.mtime, isNull, reason: '有找不到了的：下次一定重列，好记次数');
      final back = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 3, entries: vids(show, _eps('Kusuriya', 1, 3)), now: t0);
      expect(back.added, 1);
      expect(await presentVideos(), 3);
      expect((await fileRows(show)).every((r) => r['missing_since'] == null), isTrue);
    });

    test('真删：满 7 天而且来源又在线确认过两次；差一样都不删', () async {
      await seed();
      final two = vids(show, _eps('Kusuriya', 1, 2));
      Future<void> list(DateTime at) =>
          store.applyListing(source: nas, relPath: show, locator: '/$show', mtime: 9, entries: two, now: at);
      await list(t0); // 记上
      await list(t0.add(const Duration(days: 1))); // 第 1 次确认
      await list(t0.add(const Duration(days: 8))); // 第 2 次确认，已满 7 天 → 删
      expect((await fileRows(show)).length, 2);

      // 满了 7 天但只确认过一次：不删。
      await seed();
      await list(t0);
      await list(t0.add(const Duration(days: 8)));
      expect((await fileRows(show)).length, 3);

      // 确认够了两次但不满 7 天：不删。
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 1, entries: vids(show, _eps('Kusuriya', 1, 3)), now: t0);
      await list(t0);
      await list(t0.add(const Duration(hours: 1)));
      await list(t0.add(const Duration(hours: 2)));
      await list(t0.add(const Duration(hours: 3)));
      expect((await fileRows(show)).length, 3);
    });

    test('文件夹没了：连同下面的记成找不到了；回来时一起恢复', () async {
      await store.applyListing(
          source: nas, relPath: '', locator: '/', mtime: 1, entries: [d(show, ''), d('别的', '')], now: t0);
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 1, entries: [...vids(show, _eps('K', 1, 2)), d('SPs', show)], now: t0);
      await store.applyListing(
          source: nas, relPath: '$show/SPs', locator: '/$show/SPs', mtime: 1, entries: vids('$show/SPs', ['SP01.mkv']), now: t0);
      await store.applyListing(
          source: nas, relPath: '别的', locator: '/别的', mtime: 1, entries: vids('别的', _eps('B', 1, 1)), now: t0);
      expect(await presentVideos(), 4);
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 2, entries: [d('别的', '')], now: t0);
      expect(await presentVideos(), 1);
      expect((await store.dirRows()).map((r) => r.rel), isNot(contains(show)), reason: '文件管理里也不显示');
      expect((await store.childDirs(nas, '')).map((x) => x.relPath), ['别的'], reason: '扫描不往找不到了的文件夹里走');
      await store.applyListing(
          source: nas, relPath: '', locator: '/', mtime: 3, entries: [d(show, ''), d('别的', '')], now: t0);
      expect(await presentVideos(), 4);
      expect((await store.dir(nas, show))!.mtime, isNull, reason: '回来的文件夹这次就重列');
    });

    test('用户在摩多里取消勾选、移除来源：马上删，不等 7 天', () async {
      await store.setRoots(nas, {show: '/$show'});
      await seed();
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: vids(show, _eps('Kusuriya', 1, 2)), now: t0);
      await store.setRoots(nas, {});
      expect(await fileRows(), isEmpty);
      await store.setRoots(nas, {show: '/$show'});
      await seed();
      await store.forgetSource(nas);
      expect(await fileRows(), isEmpty);
    });
  });

  group('整片消失保护', () {
    const show = '药屋';

    Future<void> seed(int n) async {
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 1, entries: [d(show, '')], now: t0);
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 1, entries: vids(show, _eps('K', 1, n)), now: t0);
    }

    test('原来有视频的文件夹这次是空的：先不当真，照旧显示；10 分钟以后再列还是空才记找不到了', () async {
      await seed(3);
      final first = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: const [], now: t0);
      expect(first.suspect, isTrue);
      expect(first.removed, 0);
      expect(await presentVideos(), 3, reason: '不当真：界面上照旧');
      expect((await store.dir(nas, show))!.mtime, isNull, reason: '下次一定重列');
      expect((await store.suspectDirs()).single.relPath, show);

      final soon = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: const [], now: t0.add(const Duration(minutes: 3)));
      expect(soon.suspect, isTrue, reason: '不到 10 分钟还不算确认');
      expect(await presentVideos(), 3);

      final later = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: const [], now: t0.add(const Duration(minutes: 11)));
      expect(later.suspect, isFalse);
      expect(later.removed, 3);
      expect(await presentVideos(), 0);
      expect(await store.suspectDirs(), isEmpty);
      expect((await fileRows(show)).length, 3, reason: '确认以后也只是找不到了，没删');
    });

    test('中间又列到了东西：疑点清掉', () async {
      await seed(3);
      await store.applyListing(source: nas, relPath: show, locator: '/$show', mtime: 2, entries: const [], now: t0);
      await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 3, entries: vids(show, _eps('K', 1, 3)), now: t0);
      expect(await store.suspectDirs(), isEmpty);
    });

    test('一次要去掉 20 个以上的视频（列表不空）：也先不当真；20 个以内照常', () async {
      await seed(30);
      final big = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: vids(show, _eps('K', 1, 9)), now: t0);
      expect(big.suspect, isTrue);
      expect(await presentVideos(), 30);
      final small = await store.applyListing(
          source: nas, relPath: show, locator: '/$show', mtime: 2, entries: vids(show, _eps('K', 1, 10)), now: t0.add(const Duration(minutes: 1)));
      expect(small.suspect, isFalse, reason: '去掉 20 个：不超过 20');
      expect(await presentVideos(), 10);
      expect(MoLibraryMissingRules.massLossVideos, 20);
    });

    test('文件夹里的子文件夹整个不见了、下面视频多：算在一起', () async {
      await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 1, entries: [d('A', ''), d('B', '')], now: t0);
      await store.applyListing(source: nas, relPath: 'A', locator: '/A', mtime: 1, entries: vids('A', _eps('A', 1, 15)), now: t0);
      await store.applyListing(source: nas, relPath: 'B', locator: '/B', mtime: 1, entries: vids('B', _eps('B', 1, 15)), now: t0);
      // 根这次一个子文件夹都没列到（盘符被另一块空盘占了）。
      final change = await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 2, entries: const [], now: t0);
      expect(change.suspect, isTrue);
      expect(await presentVideos(), 30);
      expect((await store.childDirs(nas, '')).length, 2, reason: '不当真时子文件夹照旧');
    });
  });

  group('扫描器', () {
    late _Lister lister;
    late MoLibraryScanner scanner;
    var now = t0;

    setUp(() async {
      now = t0;
      lister = _Lister(nas)
        ..tree['/'] = []
        ..dir('/', '连载中')
        ..dir('/连载中', '药屋')
        ..files('/连载中/药屋', _eps('Kusuriya', 1, 3));
      scanner = MoLibraryScanner(
        store: () async => store,
        listerFor: (s) async => s == nas ? lister : null,
        delay: (_) async {},
        clock: () => now,
        timer: (d, f) => Timer(const Duration(days: 365), f),
      );
      await store.setRoots(nas, {'': '/'});
    });

    tearDown(() => scanner.dispose());

    test('片库记录：tvshow.nfo 不进文件表；第一次读一次内容，没变不再读，变了再读', () async {
      const nfo = '/连载中/药屋/tvshow.nfo';
      lister.tree['/连载中/药屋']!.add(const MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: nfo, size: 40));
      lister.contents[nfo] = utf8.encode('<tvshow><title>药屋</title><bangumiid>568244</bangumiid></tvshow>');
      await scanner.scan();
      expect(await presentVideos(), 3, reason: 'NFO 不算视频');
      expect(lister.reads, [nfo]);
      expect((await store.folderHint(nas, '连载中/药屋'))!.bangumiId, 568244);
      await scanner.scan();
      expect(lister.reads, [nfo], reason: '没变不再读');
      lister.tree['/连载中/药屋']!.removeWhere((e) => e.name == 'tvshow.nfo');
      lister.tree['/连载中/药屋']!.add(const MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: nfo, size: 41));
      lister.contents[nfo] = utf8.encode('<tvshow><bangumiid>1</bangumiid></tvshow>');
      await scanner.scan();
      expect(lister.reads, [nfo, nfo], reason: '大小变了再读');
      expect((await store.folderHint(nas, '连载中/药屋'))!.bangumiId, 1);
    });

    test('片库记录：摩多自己写的 tvshow.nfo（可选的写入）读到了也不当识别依据', () async {
      const nfo = '/连载中/药屋/tvshow.nfo';
      lister.tree['/连载中/药屋']!.add(const MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: nfo, size: 40));
      lister.contents[nfo] = utf8.encode(moTvShowNfoContent(bangumiId: 568244, title: '药屋'));
      await scanner.scan();
      expect(lister.reads, [nfo]);
      expect(await store.folderHint(nas, '连载中/药屋'), isNull);
      await scanner.scan();
      expect(lister.reads, [nfo], reason: '没变不再读');
    });

    test('列目录抛错（连不上）：什么都不删，只记错误', () async {
      await scanner.scan();
      expect(await presentVideos(), 3);
      lister.failing.add('/');
      final r = await scanner.scan();
      expect(r.errors, isNotEmpty);
      expect(await presentVideos(), 3);
      expect(await db.db.query('files', where: 'missing_since IS NOT NULL'), isEmpty);
      expect((await store.roots()).single.lastError, '连不上');
    });

    test('来源根这次是空的：不当真、照旧显示，设置里这个来源写「待复查」；10 分钟后的复查还是空才藏起来', () async {
      await scanner.scan();
      lister.tree['/'] = [];
      final r = await scanner.scan();
      expect(r.progress.removed, 0);
      expect(await presentVideos(), 3);
      final scope = MoLibraryScope(
          store: () async => store, sources: () async => [nas], listerFor: (s) async => lister, scanner: scanner);
      await scope.load();
      expect(scope.rows.single.suspect, isTrue);

      now = t0.add(const Duration(minutes: 11));
      await scanner.debugRecheckNow();
      while (scanner.isScanning || scanner.debugQueued > 0) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(await presentVideos(), 0);
      await scope.load();
      expect(scope.rows.single.suspect, isFalse);
    });

    test('文件管理打开文件夹（listDir）也有同样的保护', () async {
      await scanner.scan();
      final index = MoFolderIndex(
        store: () async => store,
        sources: () async => [nas],
        listerFor: (s) async => lister,
        reprocess: (s, g) async {},
        clock: () => now,
      );
      addTearDown(index.dispose);
      await index.refresh();
      lister.tree['/连载中/药屋'] = [];
      await index.listDir(nas, '连载中/药屋', force: true);
      expect(await presentVideos(), 3, reason: '一下子空了：先不当真');
      expect((await store.suspectDirs()).single.relPath, '连载中/药屋');
      // 少一集照常记找不到了。
      lister.files('/连载中/药屋', _eps('Kusuriya', 1, 2));
      await index.listDir(nas, '连载中/药屋', force: true);
      expect(await presentVideos(), 2);
    });

    test('队列：文件夹扫描进行中再点「立即扫描」，全量扫描不会被吞掉', () async {
      await scanner.scan();
      lister.listed.clear();
      final gate = Completer<void>();
      lister.onList = (loc) => loc == '/连载中/药屋' && !gate.isCompleted ? gate.future : null;
      final folder = scanner.scanFolder(nas, '连载中/药屋');
      await Future<void>.delayed(Duration.zero);
      final full = scanner.scan();
      expect(scanner.isScanning, isTrue);
      gate.complete();
      await folder;
      await full;
      expect(lister.listed, contains('/'), reason: '全量扫描真的跑了（列了来源根）');
      expect(scanner.isScanning, isFalse);
    });

    test('队列：同样的全量扫描合并成一个；扫全部时排着的单个来源并进来', () async {
      final gate = Completer<void>();
      lister.onList = (loc) => loc == '/' && !gate.isCompleted ? gate.future : null;
      final a = scanner.scan();
      final b = scanner.scan();
      gate.complete();
      final ra = await a;
      final rb = await b;
      expect(identical(ra, rb), isTrue);
      expect(lister.listed.where((l) => l == '/').length, 1);
    });

    test('后台复查：播放时不跑，停止播放 30 秒后接着跑；取消会一起取消排着的后台任务', () async {
      final timers = <(Duration, void Function())>[];
      final s = MoLibraryScanner(
        store: () async => store,
        listerFor: (src) async => lister,
        delay: (_) async {},
        clock: () => now,
        timer: (d, f) {
          timers.add((d, f));
          return Timer(const Duration(days: 365), () {});
        },
      );
      addTearDown(s.dispose);
      await s.scan();
      lister.tree['/'] = [];
      await s.scan(); // 根成了疑点
      s.setPlaybackActive(true);
      now = t0.add(const Duration(minutes: 11));
      lister.listed.clear();
      await s.debugRecheckNow();
      await Future<void>.delayed(Duration.zero);
      expect(s.isScanning, isFalse);
      expect(s.debugQueued, 1, reason: '播放时后台任务排着不跑');
      expect(lister.listed, isEmpty);
      s.setPlaybackActive(false);
      expect(s.backgroundPaused, isTrue, reason: '停止播放 30 秒内还不跑');
      final resume = timers.lastWhere((t) => t.$1 == MoLibraryScanner.resumeAfterPlayback);
      resume.$2();
      while (s.isScanning || s.debugQueued > 0) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(lister.listed, contains('/'));
    });

    test('队列：后台复查进行中来了下载入库，列完手上那个文件夹就先做入库，做完接着复查', () async {
      lister
        ..tree['/'] = []
        ..dir('/', 'A')
        ..dir('/', 'B')
        ..dir('/', 'C')
        ..files('/A', _eps('A', 1, 25))
        ..files('/B', _eps('B', 1, 1))
        ..files('/C', _eps('C', 1, 1));
      await scanner.scan();
      // A 整个不见了（25 个视频）：根成了疑点，但根的列表里还有 B、C。
      lister.tree['/']!.removeWhere((e) => e.name == 'A');
      await scanner.scan();
      expect((await store.suspectDirs()).single.relPath, '');
      now = t0.add(const Duration(minutes: 11));
      final order = <String>[];
      final gate = Completer<void>();
      lister.onList = (loc) {
        order.add(loc);
        return loc == '/' && !gate.isCompleted ? gate.future : null;
      };
      await scanner.debugRecheckNow();
      await Future<void>.delayed(Duration.zero);
      expect(scanner.isScanning, isTrue);
      final download = scanner.scanFolder(nas, 'C');
      gate.complete();
      await download;
      while (scanner.isScanning || scanner.debugQueued > 0) {
        await Future<void>.delayed(Duration.zero);
      }
      // 复查列完根 → 让入库先列 C → 复查接着列 B、C。
      expect(order, ['/', '/C', '/B', '/C']);
      expect(await presentVideos(), 2, reason: '复查确认以后 A 才藏起来');
    });
  });

  group('来源', () {
    test('本机：「.」开头的文件扫描时也不收（以前扫描收、打开文件夹时又删）', () async {
      final dir = Directory.systemTemp.createTempSync('moduo-p0-');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}${Platform.pathSeparator}01.mkv').writeAsBytesSync(const []);
      File('${dir.path}${Platform.pathSeparator}._01.mkv').writeAsBytesSync(const []);
      final local = MoLocalLister(MoSourceRef(MoSourceKind.local, dir.path));
      expect((await local.list(dir.path)).map((e) => e.name), ['01.mkv']);
      expect((await local.listAll(dir.path)).map((e) => e.name), ['01.mkv']);
    });

    test('WebDAV：回复不是目录列表（兼容模式下）时报错，不当成空文件夹', () async {
      // 本机临时起的假服务器（只听 127.0.0.1）：第一次 PROPFIND 回 405 让它走兼容模式，兼容模式拿到的是一张网页。
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var propfinds = 0;
      server.listen((req) async {
        if (req.method == 'PROPFIND') propfinds++;
        if (req.method == 'PROPFIND' && propfinds == 1) {
          req.response.statusCode = 405;
        } else {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.html
            ..write('<html><body><h1>请先登录</h1></body></html>');
        }
        await req.response.close();
      });
      final conn = WebDAVConnection(
          name: 't', url: 'http://127.0.0.1:${server.port}/dav', username: 'u', password: 'p');
      await expectLater(WebDAVService.instance.listDirectoryAll(conn, '/', forceRefresh: true), throwsA(anything));
      expect(propfinds, greaterThanOrEqualTo(2), reason: '真的走到了兼容模式');
    });
  });
}
