import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';

/// 内存里的目录树；记下读过哪些目录，用来证明没勾的目录一次都没读。
class _Tree extends MoLibraryLister {
  _Tree(this.source);
  @override
  final MoSourceRef source;
  final Map<String, List<MoListedEntry>> tree = {'/': []};
  final List<String> listed = [];

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => Duration.zero;

  void dir(String path) {
    tree.putIfAbsent(path, () => []);
    final parent = path.substring(0, path.lastIndexOf('/'));
    final p = parent.isEmpty ? '/' : parent;
    tree.putIfAbsent(p, () => []);
    if (!tree[p]!.any((e) => e.locator == path)) {
      tree[p]!.add(MoListedEntry(name: path.split('/').last, isDirectory: true, locator: path, modified: DateTime(2026)));
    }
  }

  void file(String path) {
    final parent = path.substring(0, path.lastIndexOf('/'));
    tree[parent]!.add(MoListedEntry(name: path.split('/').last, isDirectory: false, locator: path, size: 100, modified: DateTime(2026)));
  }

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    listed.add(locator);
    return List.of(tree[locator] ?? (throw StateError('PathNotFoundException: $locator')));
  }

  @override
  Future<DateTime?> statDirectory(String locator) async => null;
}

void main() {
  sqfliteFfiInit();
  // 不初始化测试绑定：它会把所有 HTTP 请求都换成 400，连不上本机的假服务。

  const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');

  group('路径对应', () {
    test('前缀对上才换；Windows 路径不分大小写、反斜杠也认', () {
      const m = MoPathMapping(qbitPrefix: '/downloads/连载中.做种/', source: nas, relPath: '连载中.做种');
      expect(m.map('/downloads/连载中.做种/[Group] Show'), '连载中.做种/[Group] Show');
      expect(m.map('/downloads/连载中.做种'), '连载中.做种');
      expect(m.map('/downloads/番剧/老番'), isNull);
      expect(m.map('/downloads/连载中.做种2/x'), isNull);
      const w = MoPathMapping(qbitPrefix: r'D:\Downloads', source: nas, relPath: '');
      expect(w.map(r'd:\downloads\Anime\Show'), 'Anime/Show');
    });

    test('斜杠方向、连着的斜杠、大小写都不影响（Windows 和网络路径）；后半段保留原来的大小写', () {
      const fwd = MoPathMapping(qbitPrefix: 'C:/Users/me/dkp/anime/', source: nas, relPath: 'anime');
      expect(fwd.map(r'C:\Users\me\dkp\anime\葬送的芙莉莲'), 'anime/葬送的芙莉莲');
      expect(fwd.map(r'c:\users\ME\DKP\Anime\Show A\\'), 'anime/Show A');
      expect(fwd.map('C://Users//me/dkp/anime/Show'), 'anime/Show');
      expect(fwd.map(r'C:\Users\me\dkp\anime2\Show'), isNull);
      const back = MoPathMapping(qbitPrefix: r'C:\Users\me\dkp\anime', source: nas, relPath: '');
      expect(back.map('C:/Users/me/dkp/anime/Show'), 'Show');
      const unc = MoPathMapping(qbitPrefix: r'\\NAS\Share\Anime', source: nas, relPath: 'a');
      expect(unc.map('//nas/share/anime/New Show'), 'a/New Show');
      expect(unc.map(r'\\Nas\SHARE\Anime'), 'a');
      // 不是 Windows 路径的照旧分大小写。
      const posix = MoPathMapping(qbitPrefix: '/downloads/Anime', source: nas, relPath: '');
      expect(posix.map('/downloads/anime/x'), isNull);
      expect(posix.map('/downloads//Anime/x'), 'x');
    });

    test('任务的视频文件夹：单文件取上一级，多文件就是任务文件夹；前缀最长的那条优先', () {
      const single = MoQbitTorrent(hash: 'a', name: 'x', state: 'stalledUP', progress: 1,
          savePath: '/downloads/连载中.做种/', contentPath: '/downloads/连载中.做种/新番/[G] Show - 04.mkv');
      const multi = MoQbitTorrent(hash: 'b', name: 'y', state: 'stalledUP', progress: 1,
          savePath: '/downloads/', contentPath: '/downloads/连载中.做种/[G] Show S01');
      expect(MoDownloadsImport.folderOf(single), '/downloads/连载中.做种/新番');
      expect(MoDownloadsImport.folderOf(multi), '/downloads/连载中.做种/[G] Show S01');
      final at = MoDownloadsImport.locate(single, const [
        MoPathMapping(qbitPrefix: '/downloads', source: nas, relPath: 'all'),
        MoPathMapping(qbitPrefix: '/downloads/连载中.做种', source: nas, relPath: '连载中.做种'),
      ]);
      expect(at!.relPath, '连载中.做种/新番');
    });
  });

  group('下完入库', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late _Tree tree;
    late MoLibraryScanner scanner;
    late MoDownloadsSettings settings;
    late MoDownloadsImport importer;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoLibraryStore(db);
      tree = _Tree(nas)
        ..dir('/连载中.做种')
        ..dir('/连载中.做种/旧番')
        ..file('/连载中.做种/旧番/[G] Old - 01.mkv')
        ..dir('/番剧')
        ..dir('/番剧/老番')
        ..file('/番剧/老番/01.mkv');
      scanner = MoLibraryScanner(store: () async => store, listerFor: (s) async => s == nas ? tree : null, delay: (_) async {});
      settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      final dir = await Directory.systemTemp.createTemp('mo_dl_posters');
      addTearDown(() => dir.delete(recursive: true));
      importer = MoDownloadsImport(
        settings: settings,
        scanner: scanner,
        store: () async => store,
        recognition: MoLibraryRecognition(
          store: () async => store,
          settings: MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: true),
          names: MoLibraryNames(),
          posterDir: () async => dir,
        ),
      );
      await store.setRoots(nas, {'连载中.做种': '/连载中.做种'});
      await scanner.scan();
      tree.listed.clear();
    });

    tearDown(() async => db.close());

    MoQbitTorrent done(String content) =>
        MoQbitTorrent(hash: 'h', name: 'n', state: 'stalledUP', progress: 1, contentPath: content, completionOn: 1);

    test('没有路径对应：不入库，一个目录也不读', () async {
      final r = await importer.importFinished(done('/downloads/连载中.做种/新番/[G] Show - 04.mkv'));
      expect(r.state, MoImportState.unmapped);
      expect(tree.listed, isEmpty);
    });

    test('对应到的目录不在扫描范围：不读，提示去勾选', () async {
      await settings.setMappings(const [MoPathMapping(qbitPrefix: '/downloads', source: nas, relPath: '')]);
      tree
        ..dir('/番剧/新番')
        ..file('/番剧/新番/[G] Show - 04.mkv');
      final r = await importer.importFinished(done('/downloads/番剧/新番/[G] Show - 04.mkv'));
      expect(r.state, MoImportState.notInScope);
      expect(r.relPath, '番剧/新番');
      expect(tree.listed, isEmpty);
      // 扫描器自己也挡：直接让它扫没勾的目录，返回 null，不读。
      expect(await scanner.scanFolder(nas, '番剧'), isNull);
      expect(tree.listed, isEmpty);
    });

    test('加任务时按种子名认番：媒体库里有同名认出来的文件就直接用，集号就是文件里的数（不换算），不联网', () async {
      tree
        ..dir('/连载中.做种/药屋')
        ..file('/连载中.做种/药屋/[G] Kusuriya no Hitorigoto - 49 [1080p].mkv')
        ..file('/连载中.做种/药屋/[G] Kusuriya no Hitorigoto - 50 [1080p].mkv');
      await scanner.scan();
      await store.database.rawUpdate(
          "UPDATE files SET subject_id = 568244, episode_number = CAST(json_extract(parsed, '\$.episode') AS REAL) - 48 WHERE rel_path LIKE '%Kusuriya%'");
      final d = MoDownloads(settings: settings, recognition: importer.recognition, store: () async => store);
      final g = await d.guess('[Other] Kusuriya no Hitorigoto - 54 [1080p]');
      expect(g!.subject.id, 568244);
      expect(g.episode, 54);
      expect(g.tags, ['moduo', 'bgm:568244', 'ep:54']);
      expect(await d.guess('[Other] Something Else - 01'), isNull);
    });

    test('在扫描范围里：只扫那一个文件夹（新文件夹没记着时只列一下上一级），文件进库', () async {
      await settings.setMappings(const [MoPathMapping(qbitPrefix: '/downloads/连载中.做种', source: nas, relPath: '连载中.做种')]);
      tree
        ..dir('/连载中.做种/新番')
        ..file('/连载中.做种/新番/[G] Kusuriya no Hitorigoto - 04 [1080p].mkv');
      final r = await importer.importFinished(done('/downloads/连载中.做种/新番/[G] Kusuriya no Hitorigoto - 04 [1080p].mkv'));
      expect(r.state, MoImportState.imported);
      expect(tree.listed, ['/连载中.做种', '/连载中.做种/新番']);
      expect(tree.listed.any((l) => l.startsWith('/番剧')), isFalse);
      final groups = await store.recognitionGroups();
      expect(groups.map((g) => g.group.groupDir), contains('连载中.做种/新番'));
    });
  });

  group('下载器在本机：本机来源目录原样对上', () {
    late MoLibraryDb db;
    late MoLibraryStore store;
    late FakeQbittorrent fake;
    late MoDownloadsSettings settings;
    const local = MoSourceRef(MoSourceKind.local, r'D:\anime');

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoLibraryStore(db);
      await store.setRoots(local, {'': r'D:\anime'});
      await store.setRoots(nas, {'连载中.做种': '/连载中.做种'});
      fake = FakeQbittorrent();
      await fake.start();
      settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
    });

    tearDown(() async {
      await fake.close();
      await db.close();
    });

    test('只有本机来源出原样对应，带上文件夹名；网络来源不出', () async {
      final m = moLocalRootMappings(await store.roots());
      expect(m.map((x) => (x.qbitPrefix, x.source, x.relPath, x.source.label)), [(r'D:\anime', local, '', 'anime')]);
    });

    test('保存位置在本机来源目录里：不用设置里加对应就能对上、在范围里；设置里的对应一条没多', () async {
      final d = MoDownloads(
        settings: settings,
        source: MoManualQbitSource(settings),
        store: () async => store,
        importer: _CheckOnlyImporter(settings, () async => store),
      );
      addTearDown(d.dispose);
      fake.addTorrent('[G] Show - 02', progress: 1, state: 'stalledUP', savePath: r'D:\anime\Show\');
      await d.load();
      await d.refresh();
      expect(d.mapPath(r'D:\Anime\Show\[G] Show - 02.mkv')?.source, local);
      expect(d.mapPath(r'D:\Anime\Show\[G] Show - 02.mkv')?.relPath, 'Show/[G] Show - 02.mkv');
      expect(d.mapPath(r'E:\other\x.mkv'), isNull);
      MoImportOutcome? got;
      for (var i = 0; i < 50; i++) {
        got = d.importOf(d.torrents.single);
        if (got.state != MoImportState.working) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(got!.state, MoImportState.working, reason: '能对上、在扫描范围里（只判断的假入库停在这一步）');
      expect(got.relPath, 'Show');
      expect((await settings.mappings()).where((m) => m.source == local), isEmpty);
    });
  });

  group('同步和频率', () {
    late FakeQbittorrent fake;
    late MoDownloads downloads;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      fake = FakeQbittorrent();
      await fake.start();
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
      downloads = MoDownloads(
        settings: settings,
        // 测试用手填地址的连接来源连假的 qBittorrent（界面上已没有这个入口）。
        source: MoManualQbitSource(settings),
        importer: MoDownloadsImport(settings: settings, store: () async => throw StateError('不该读媒体库')),
      );
    });

    tearDown(() async {
      downloads.dispose();
      await fake.close();
    });

    test('任务下完入了库：报一次「入库了」（订阅那边据此冒红点）；没下完的不报，以前入过的不再报', () async {
      final got = <String>[];
      final d2 = MoDownloads(
        settings: downloads.settings,
        source: MoManualQbitSource(downloads.settings),
        importer: _ImportedImporter(downloads.settings),
      );
      addTearDown(d2.dispose);
      d2.onImported = (t) => got.add(t.name);
      final done = fake.addTorrent('下完的', progress: 1, state: 'stalledUP');
      fake.addTorrent('还在下的', progress: 0.4, state: 'downloading');
      await d2.load();
      await d2.refresh();
      for (var i = 0; i < 20 && got.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(got, ['下完的']);
      await d2.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(got, ['下完的'], reason: '同一个任务只报一次');
      expect(done, isNotEmpty);
    });

    test('文件不见了的重新下载：先检查再开始，从头下；完成时间没变，下完照样再入一次库', () async {
      final got = <String>[];
      final d2 = MoDownloads(
        settings: downloads.settings,
        source: MoManualQbitSource(downloads.settings),
        importer: _ImportedImporter(downloads.settings),
      );
      addTearDown(d2.dispose);
      d2.onImported = (t) => got.add(t.name);
      Future<void> wait(bool Function() ok) async {
        for (var i = 0; i < 50 && !ok(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      final h = fake.addTorrent('A', progress: 1, state: 'stalledUP');
      fake.torrents[h]!['completion_on'] = 1700000000;
      await d2.load();
      await d2.refresh();
      await wait(() => got.isNotEmpty);
      expect(got, ['A']);
      fake.torrents[h]!.addAll({'state': 'missingFiles', 'progress': 0.0});
      await d2.refresh();
      expect(d2.torrents.single.status, MoQbitStatus.filesGone);
      final before = fake.requests.length;
      await d2.start(d2.torrents.single);
      expect([for (final r in fake.requests.skip(before)) if (r.path.contains('/torrents/')) r.path.split('/').last], ['recheck', 'start']);
      expect(d2.torrents.single.status, MoQbitStatus.downloading);
      expect(await downloads.settings.handled(), isEmpty);
      // 检查到 100% 不是下完了：这时候入库会记上一笔，真下完反而跳过。
      fake.torrents[h]!.addAll({'state': 'checkingUP', 'progress': 1.0});
      await d2.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(got, ['A']);
      expect(await downloads.settings.handled(), isEmpty);
      fake.torrents[h]!.addAll({'state': 'stalledUP', 'progress': 1.0});
      await d2.refresh();
      await wait(() => got.length > 1);
      expect(got, ['A', 'A']);
      expect(await downloads.settings.handled(), ['$h|1700000000']);
      // 停着的、出错的照旧只发开始。
      fake.torrents[h]!.addAll({'state': 'stoppedUP'});
      await d2.refresh();
      final again = fake.requests.length;
      await d2.start(d2.torrents.single);
      expect([for (final r in fake.requests.skip(again)) r.path.split('/').last], isNot(contains('recheck')));
    });

    test('入库时还没人接（启动时下载器第一次同步比订阅挂上早）：先记着，挂上时补报', () async {
      final d2 = MoDownloads(
        settings: downloads.settings,
        source: MoManualQbitSource(downloads.settings),
        importer: _ImportedImporter(downloads.settings),
      );
      addTearDown(d2.dispose);
      fake.addTorrent('启动前下完的', progress: 1, state: 'stalledUP');
      await d2.load();
      await d2.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final got = <String>[];
      d2.onImported = (t) => got.add(t.name);
      expect(got, ['启动前下完的']);
      d2.onImported = (t) => got.add('又一次 ${t.name}');
      expect(got, ['启动前下完的'], reason: '补报过的不再报');
    });

    test('密码只在凭据存储里，偏好文件里没有', () async {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains('secret-pass')), reason: k);
      }
      expect(await downloads.settings.password(), 'secret-pass');
    });

    test('连上以后：页面开着 2 秒一次；关着且没有摩多加的未完成任务就不查；有就查（下载器在本机 10 秒，远程 60 秒），下完了又不查', () async {
      fake.addTorrent('别人加的', dlspeed: 100);
      await downloads.load();
      expect(downloads.connection, MoDownloadsConnection.connected);
      expect(downloads.version!.display, '5.0.2');
      expect(downloads.torrents.single.name, '别人加的');
      expect(downloads.debugNextInterval, isNull);
      downloads.setVisible(true);
      expect(downloads.debugNextInterval, MoDownloads.visibleInterval);
      downloads.setVisible(false);
      expect(downloads.debugNextInterval, isNull);
      final mine = fake.addTorrent('摩多加的', tags: ['moduo'], dlspeed: 100);
      await downloads.refresh();
      downloads.setVisible(true);
      downloads.setVisible(false);
      // 假下载器在 127.0.0.1：算本机。
      expect(downloads.isLocal, isTrue);
      expect(downloads.debugNextInterval, MoDownloads.activeLocalInterval);
      // 检查到 100% 不是下完了，接着查。
      fake.torrents[mine]!.addAll({'state': 'checkingUP', 'progress': 1.0});
      await downloads.refresh();
      downloads.setVisible(true);
      downloads.setVisible(false);
      expect(downloads.debugNextInterval, MoDownloads.activeLocalInterval);
      // 下完了又不查（这组的媒体库不让读，只把任务删掉看间隔）。
      fake.torrents.remove(mine);
      await downloads.refresh();
      downloads.setVisible(true);
      downloads.setVisible(false);
      expect(downloads.debugNextInterval, isNull);
    });

    test('加完下载器过一会儿才登记上：没看到就一秒问一次，看到了照旧；一直没有的两分钟后不再问', () async {
      var now = DateTime(2026, 12, 18, 12);
      final d = MoDownloads(settings: downloads.settings, source: MoManualQbitSource(downloads.settings), clock: () => now);
      addTearDown(d.dispose);
      fake.addLag = 2;
      await d.load();
      expect(d.debugNextInterval, isNull);
      final hash = 'ab' * 20;
      await d.add(magnet: 'magnet:?xt=urn:btih:$hash&dn=Show%20-%2004');
      expect(d.torrents, isEmpty);
      expect(d.debugNextInterval, MoDownloads.awaitInterval);
      for (var i = 0; i < 200 && d.torrents.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(d.torrents.single.hash, hash);
      expect(d.debugNextInterval, MoDownloads.activeLocalInterval);
      fake.torrents.remove(hash);
      await d.refresh();
      // 加的时候答应了，其实没有。
      fake.addLag = 1000;
      await d.add(magnet: 'magnet:?xt=urn:btih:${'cd' * 20}&dn=Show%20-%2005');
      expect(d.debugNextInterval, MoDownloads.awaitInterval);
      now = now.add(MoDownloads.awaitGiveUp);
      await d.refresh();
      d.setVisible(true);
      d.setVisible(false);
      expect(d.debugNextInterval, isNull);
    });

    test('番剧页开着、那部番有没下完的：和下载页开着时一样勤；都离开了才慢下来', () async {
      fake.addTorrent('别人加的', dlspeed: 100);
      await downloads.load();
      expect(downloads.debugNextInterval, isNull);
      final a = Object(), b = Object();
      downloads.watch(a, true);
      downloads.watch(b, true);
      downloads.watch(a, true);
      expect(downloads.debugNextInterval, MoDownloads.visibleInterval);
      downloads.watch(a, false);
      expect(downloads.debugNextInterval, MoDownloads.visibleInterval);
      downloads.watch(b, false);
      expect(downloads.debugNextInterval, isNull);
    });

    test('密码不对：不自动再试', () async {
      await downloads.settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'wrong');
      await downloads.load();
      expect(downloads.connection, MoDownloadsConnection.authFailed);
      downloads.setVisible(true);
      expect(downloads.debugNextInterval, isNull);
      expect(fake.requests.where((r) => r.path == '/api/v2/auth/login'), hasLength(1));
    });

    test('断线：显示连不上，页面开着时 10 秒后再试；恢复后照常', () async {
      await downloads.load();
      await fake.close();
      await downloads.refresh();
      expect(downloads.connection, MoDownloadsConnection.unreachable);
      downloads.setVisible(true);
      expect(downloads.debugNextInterval, MoDownloads.retryInterval);
      await fake.start();
      await downloads.load();
      expect(downloads.connection, MoDownloadsConnection.connected);
    });

    test('加任务：带 moduo 标签、放进分类（没有就先建）、认出来的带 bgm 和 ep', () async {
      await downloads.load();
      const guess = MoDownloadGuess(subject: _subject, episode: 4);
      await downloads.add(magnet: 'magnet:?xt=urn:btih:${'ef' * 20}&dn=Show%20-%2004', guess: guess);
      final t = fake.torrents['ef' * 20]!;
      expect(t['tags'], 'moduo, bgm:568244, ep:4');
      expect(t['category'], 'moduo');
      expect(fake.categories.keys, ['moduo']);
      expect(downloads.torrents.single.subjectId, 568244);
    });

    test('是不是真的在下：有速度就算，停了 5 秒以上才不算；连不上时都不算', () async {
      var t0 = DateTime(2026, 12, 1, 8);
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
      final d = MoDownloads(settings: settings, source: MoManualQbitSource(settings), clock: () => t0);
      addTearDown(d.dispose);
      final h = fake.addTorrent('A', dlspeed: 100);
      final q = fake.addTorrent('B', state: 'queuedDL');
      await d.load();
      MoQbitTorrent of(String hash) => d.torrents.firstWhere((t) => t.hash == hash);
      expect(d.moving(of(h)), isTrue);
      expect(d.moving(of(q)), isFalse);
      var told = 0;
      d.addListener(() => told++);
      fake.torrents[h]!['dlspeed'] = 0;
      t0 = t0.add(const Duration(seconds: 4));
      await d.refresh();
      expect(d.moving(of(h)), isTrue);
      told = 0;
      t0 = t0.add(const Duration(seconds: 2));
      await d.refresh();
      expect(d.moving(of(h)), isFalse);
      expect(told, greaterThan(0), reason: '停了要告诉界面，微光才停得下来');
      fake.torrents[h]!['dlspeed'] = 100;
      await d.refresh();
      expect(d.moving(of(h)), isTrue);
      await fake.close();
      await d.refresh();
      expect(d.moving(of(h)), isFalse);
      await fake.start();
    });

    test('删除：默认留文件；连文件删要显式传', () async {
      await downloads.load();
      fake.addTorrent('A');
      await downloads.refresh();
      await downloads.delete(downloads.torrents.single, deleteFiles: false);
      expect(fake.deletions.single.deleteFiles, isFalse);
    });

    test('磁链显示名', () {
      expect(MoDownloads.magnetName('magnet:?xt=urn:btih:abc&dn=%5BG%5D%20Show%20-%2004'), '[G] Show - 04');
      expect(MoDownloads.magnetName('https://example.com/a.torrent'), isNull);
    });
  });

  test('连接从哪来是一个接口：现在是用户填的；本机地址写「本机」、不算明文提醒', () async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeQbittorrent();
    await fake.start();
    addTearDown(fake.close);
    final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
    final source = MoManualQbitSource(settings);
    expect(source.kind, 'manual');
    expect(source.editable, isTrue);
    expect(await source.endpoint(), isNull);
    await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
    final e = (await source.endpoint())!;
    expect(e.isLocal, isTrue);
    expect(await e.password(), 'secret-pass');
    final d = MoDownloads(settings: settings, source: source);
    addTearDown(d.dispose);
    await d.load();
    expect(d.connection, MoDownloadsConnection.connected);
    expect(d.host, '本机');
    expect(d.plaintext, isFalse);
    expect(moIsLocalHost('192.168.1.20'), isFalse);
  });

  test('qBittorrent 在本机：保存路径自动加一条「原样对应」，只加一次，用户删了不再加', () async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeQbittorrent(defaultSavePath: r'D:\Downloads\');
    await fake.start();
    addTearDown(fake.close);
    final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
    await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
    final d = MoDownloads(settings: settings, source: MoManualQbitSource(settings), store: () async => throw StateError('no library'));
    addTearDown(d.dispose);
    await d.load();
    final m = (await settings.mappings()).single;
    expect(m.qbitPrefix, r'D:\Downloads\');
    expect(m.source.kind, MoSourceKind.local);
    expect(m.source.id, 'D:/Downloads');
    expect(d.mappings, hasLength(1));
    await settings.setMappings(const []);
    await d.load();
    expect(await settings.mappings(), isEmpty);
  });

  test('原样对应：在已有的本机来源里面就对到那个来源和相对路径', () {
    const media = MoSourceRef(MoSourceKind.local, 'D:/Media', label: 'Media');
    final inside = moLocalIdentityMapping(r'd:\media\Anime\', const [media]);
    expect(inside.source, media);
    expect(inside.relPath, 'Anime');
    expect(moLocalIdentityMapping('D:/Media', const [media]).relPath, '');
    final outside = moLocalIdentityMapping(r'E:\Torrents', const [media]);
    expect(outside.source.id, 'E:/Torrents');
    expect(outside.source.label, 'Torrents');
  });

  test('测试连接不保存', () async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeQbittorrent();
    await fake.start();
    addTearDown(fake.close);
    final d = MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
    final v = await d.test(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
    expect(v.display, '5.0.2');
    expect(await d.settings.url(), isEmpty);
    await expectLater(d.test(url: fake.uri.toString(), username: 'admin', password: 'x'),
        throwsA(isA<MoQbitException>().having((e) => e.kind, 'kind', MoQbitErrorKind.authFailed)));
  });
}

const _subject = MoBgmSubject(id: 568244, name: '薬屋のひとりごと 第3期', nameCn: '药屋少女的呢喃 第三季', platform: 'TV', eps: 12);

/// 入库一律成功（只测「入库了」有没有报出去，不读媒体库）。
class _ImportedImporter extends MoDownloadsImport {
  _ImportedImporter(MoDownloadsSettings settings) : super(settings: settings, store: () async => throw StateError('不该读媒体库'));
  @override
  Future<MoImportOutcome> importFinished(MoQbitTorrent t, {List<MoPathMapping>? mappings}) async =>
      const MoImportOutcome(MoImportState.imported);
}

/// 只判断、不扫：看 [MoDownloads] 交过来的路径对应能不能对上、在不在范围里。
class _CheckOnlyImporter extends MoDownloadsImport {
  _CheckOnlyImporter(MoDownloadsSettings settings, Future<MoLibraryStore> Function() store) : super(settings: settings, store: store);
  @override
  Future<MoImportOutcome> importFinished(MoQbitTorrent t, {List<MoPathMapping>? mappings}) => check(t, mappings: mappings);
}
