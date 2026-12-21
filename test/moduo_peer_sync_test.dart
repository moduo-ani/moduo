import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/models/playback_detail_context.dart';
import 'package:nipaplay/moduo/danmaku/mo_webdav_danmaku.dart';
import 'package:nipaplay/moduo/home/mo_home_library_index.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_recent.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_source_names.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/remote/mo_library_api.dart';
import 'package:nipaplay/moduo/remote/mo_peer_client.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_store.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/remote/mo_remote_host_tokens.dart';
import 'package:nipaplay/services/episode_navigation_service.dart';
import 'package:nipaplay/services/playback_source_service.dart';
import 'package:nipaplay/utils/media_source_utils.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';

const _token = 'peer-test-token';
const _peerId = '0123456789abcdef0123456789abcdef';
const _ownId = 'fedcba9876543210fedcba9876543210';

/// 「客厅电脑」：真的媒体库接口挂在本机回环上，自己的库、自己的扫描器、一个临时文件夹。
class _Peer {
  _Peer(this.dir);
  final Directory dir;
  late final String anime = p.join(dir.path, '番剧');
  late final MoSourceRef source = MoSourceRef(MoSourceKind.local, anime);
  late MoLibraryDb db;
  late MoLibraryStore store;
  late MoLibraryScanner scanner;
  late HttpServer server;
  late Handler api;

  /// 旧版：`/api/info` 里没有接口版本，没有媒体库接口。
  bool legacy = false;
  String deviceId = _peerId;
  String token = _token;
  final List<String> requests = [];

  /// 接下来几次问状态回 500。
  int failStatus = 0;

  late String url;

  Future<void> start() async {
    Directory(anime).createSync(recursive: true);
    db = await MoLibraryDb.openAt(p.join(dir.path, 'peer.db'), factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    await store.setRoots(source, {'': anime});
    scanner = MoLibraryScanner(store: () async => store);
    api = MoLibraryApi(
      store: () async => store,
      scanner: scanner,
      recognition: MoLibraryRecognition(store: () async => store),
      deviceId: () async => deviceId,
    ).router.call;
    server = await shelf_io.serve(_handle, InternetAddress.loopbackIPv4, 0);
    url = 'http://127.0.0.1:${server.port}';
  }

  Future<Response> _handle(Request r) async {
    final path = r.url.path;
    requests.add('${r.method} /$path');
    Response ok(Object body) => Response.ok(json.encode(body), headers: {'content-type': 'application/json'});
    if (path == 'api/info') return ok({'app': 'Moduo', if (!legacy) 'libraryApi': 1, if (!legacy) 'version': '1.0.0'});
    if (r.headers['authorization'] != 'Bearer $token') return Response(401);
    if (legacy) {
      if (path == 'api/media/local/manage/folders') {
        return ok({'success': true, 'data': {'folders': [{'path': anime, 'name': '番剧'}]}});
      }
      if (path == 'api/media/local/manage/browse') {
        final at = Directory(p.normalize(r.url.queryParameters['path']!));
        return ok({
          'success': true,
          'data': {
            'entries': [
              for (final e in at.listSync())
                {'name': p.basename(e.path), 'isDirectory': e is Directory, 'size': e is File ? e.lengthSync() : null},
            ],
          },
        });
      }
      return Response.notFound('');
    }
    const prefix = 'api/moduo/library/';
    if (path == '${prefix}status' && failStatus > 0) {
      failStatus--;
      return Response.internalServerError();
    }
    return path.startsWith(prefix) ? api(r.change(path: prefix)) : Response.notFound('');
  }

  void addFile(String rel, {int size = 1000}) => File(p.joinAll([anime, ...rel.split('/')]))
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(size, 0));

  Future<void> stop() async {
    await server.close(force: true);
    scanner.dispose();
    await db.close();
  }
}

/// 只记排了哪些、不真的等。
class _Timers {
  final List<(Duration, void Function())> armed = [];
  Timer call(Duration d, void Function() f) {
    armed.add((d, f));
    return Timer(const Duration(days: 1), () {})..cancel();
  }
}

void main() {
  late Directory temp;
  late _Peer peer;
  late MoLibraryDb db;
  late MoLibraryStore store;
  late MoPeerSync sync;
  late _Timers timers;
  late DateTime now;
  var reloads = 0;

  setUpAll(() {
    sqfliteFfiInit();
    HttpOverrides.global = null;
  });

  MoPeerSync newSync() => MoPeerSync(
        client: MoPeerClient(timeout: const Duration(seconds: 3)),
        store: () async => store,
        ownId: () async => _ownId,
        onLibraryChanged: (_) async => reloads++,
        timer: timers.call,
        clock: () => now,
        delay: (_) => Future<void>.delayed(const Duration(milliseconds: 5)),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('moduo_peer_test_');
    peer = _Peer(temp);
    await peer.start();
    peer
      ..addFile('星屑邮局/星屑邮局 - 01.mkv')
      ..addFile('星屑邮局/星屑邮局 - 02.mkv', size: 2000)
      ..addFile('未知/abc.mkv');
    await peer.scanner.scan();
    for (final ep in [1, 2]) {
      await peer.store.writeFileMatch(peer.source, '星屑邮局/星屑邮局 - 0$ep.mkv',
          subjectId: 7, subjectTitle: '星屑邮局', episodeNumber: ep.toDouble(), episodeId: 70 + ep, episodeSort: ep.toDouble());
    }
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    timers = _Timers();
    now = DateTime(2026, 12, 18, 12);
    reloads = 0;
    MoRemoteHostTokens.debugInstance = MoRemoteHostTokens(store: MoSecretStore.memory())..bind(peer.url, _token);
    sync = newSync()..install();
    MoPeerSync.debugInstance = sync;
  });
  tearDown(() async {
    sync.dispose();
    MoPeerSync.debugInstance = null;
    MoPeerPaths.debugClear();
    MoLibrarySources.peerSources = null;
    MoLibrarySources.peerListerFor = null;
    MoWebDavDanmaku.peerFetch = null;
    MoHomeLibraryIndex.libraryStoreForTest = null;
    MoRemoteHostTokens.debugInstance = null;
    await peer.stop();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  MoPeerHost host({String id = 'h1', String name = '客厅电脑', String? url}) => (id: id, name: name, baseUrl: url ?? peer.url);
  Future<void> add([List<MoPeerHost>? hosts]) async {
    final list = hosts ?? [host()];
    await sync.setHosts(list);
    for (final h in list) {
      await sync.sync(h.id);
    }
  }

  const source = MoSourceRef(MoSourceKind.moduo, _peerId);
  String pathOf(String name) => 'moduo://$_peerId/${p.join(peer.anime, '星屑邮局', name).replaceAll(r'\', '/')}';

  group('路径', () {
    test('换算：盘符、网络共享、带特殊字符的名字', () {
      MoPeerPaths.replaceAll({'abc': (baseUrl: 'http://127.0.0.1:1280', name: '客厅电脑')});
      for (final (absolute, path) in [
        (r'D:\番剧\[组] 01 #1 100%.mkv', 'moduo://abc/D:/番剧/[组] 01 #1 100%.mkv'),
        (r'\\NAS\anime\01.mkv', 'moduo://abc///NAS/anime/01.mkv'),
      ]) {
        expect(MoPeerPaths.build('abc', MoPeerPaths.locatorOf(absolute)), path);
        final url = Uri.parse(MoPeerPaths.streamUrlOf(path)!);
        expect(url.path, '/api/media/local/manage/stream');
        expect(url.queryParameters['path'], absolute);
        expect(p.windows.normalize(url.queryParameters['path']!), absolute, reason: '那台收到以后会先规范化');
      }
      expect(MoPeerPaths.build('abc', MoPeerPaths.locatorOf('/home/番剧/01.mkv', separator: '/')), 'moduo://abc//home/番剧/01.mkv');
      expect(MediaSourceUtils.resolveRemotePathToUrl('moduo://abc/D:/a.mkv'), startsWith('http://127.0.0.1:1280/'));
      expect(MediaSourceUtils.resolveRemotePathToUrl('moduo://gone/D:/a.mkv'), isNull, reason: '那台已经删了');
      expect(MoPeerPaths.parse('moduo://abc'), isNull);
      expect(MoPeerPaths.parse('webdav://abc/x'), isNull);
    });
  });

  test('加一台：清单记进本机的库，番和集照那台认的，不算未识别', () async {
    await add();
    final x = sync.peers.single;
    expect((x.state, x.sourceId, x.legacy, x.folders, x.videos), (MoPeerState.online, _peerId, false, 1, 3));
    expect(x.source!.address, startsWith('127.0.0.1:'));
    final rows = {for (final r in await store.recognizedFiles()) r.playablePath: r};
    expect(rows.keys, {pathOf('星屑邮局 - 01.mkv'), pathOf('星屑邮局 - 02.mkv')});
    final one = rows[pathOf('星屑邮局 - 01.mkv')]!;
    expect((one.subjectId, one.seriesTitle, one.episodeNumber, one.episodeId), (7, '星屑邮局', 1, 71));
    expect(await store.unrecognizedVideoCount(), 0);
    expect(await store.unrecognizedVideos(), isEmpty);
    expect(reloads, 1);
    final root = (await store.roots()).single;
    expect((root.source, root.relPath), (source, '番剧'));
    expect(root.lastScanAt, isNotNull);
    expect(await store.videoCount(root), 3);
    // 订阅、识别、最近入库、设置里的扫描范围。
    expect([await store.fileEpisodeIdsOfSubject(7), await store.fileEpisodesOfSubject(7)], [isEmpty, isEmpty], reason: '默认只看这台的');
    expect([await store.fileEpisodeIdsOfSubject(7, peers: true), await store.fileEpisodesOfSubject(7, peers: true)], [{71, 72}, {1.0, 2.0}]);
    expect(await store.recognitionGroups(), isEmpty);
    expect((await moRecentFiles(store)).map((f) => f.subjectId), [7, 7]);
    final scope = MoLibraryScope(store: () async => store, sources: () => MoLibrarySources.available());
    await scope.load();
    expect(scope.rows, isEmpty);
    // 取流地址。
    final url = Uri.parse(MediaSourceUtils.resolveRemotePathToUrl(one.playablePath)!);
    expect((url.port, p.normalize(url.queryParameters['path']!)), (peer.server.port, p.join(peer.anime, '星屑邮局', '星屑邮局 - 01.mkv')));
  });

  test('本机扫描不碰它：不列、不当成不见了', () async {
    await add();
    peer.requests.clear();
    final scanner = MoLibraryScanner(store: () async => store);
    addTearDown(scanner.dispose);
    final r = await scanner.scan();
    expect(r.errors, isEmpty);
    expect(r.progress.dirsRead, 0);
    expect(await scanner.scanFolder(source, '番剧'), isNull);
    expect(peer.requests, isEmpty);
    expect(await store.recognizedFiles(), hasLength(2));
  });

  test('没变时什么都不写；改了、多了、少了跟着变', () async {
    await add();
    await sync.sync('h1');
    expect(reloads, 1);
    await peer.store.writeFileMatch(peer.source, '未知/abc.mkv', subjectId: 9, subjectTitle: '潮汐图书馆', episodeNumber: 1);
    await sync.sync('h1');
    expect(reloads, 2);
    expect((await store.recognizedFiles()).map((r) => r.subjectId).toSet(), {7, 9});
    // 那台上删了一个文件夹（它自己判断过、从清单里去掉了）。
    await peer.store.database.delete('files', where: "dir_path = '未知'");
    await sync.sync('h1');
    expect(reloads, 3);
    expect((await store.recognizedFiles()).map((r) => r.subjectId).toSet(), {7});
    expect((await store.dirRows()).map((d) => d.rel), unorderedEquals(['番剧', '番剧/星屑邮局']));
  });

  test('连不上：记下的留着，播放路径知道放不了，越试越慢；连上了恢复', () async {
    await add();
    final port = peer.server.port;
    await peer.server.close(force: true);
    final waits = <Duration>[];
    for (var i = 0; i < 6; i++) {
      timers.armed.clear();
      await sync.sync('h1');
      waits.add(timers.armed.single.$1);
    }
    expect(waits, [...MoPeerSync.offlineEvery, MoPeerSync.onlineEvery]);
    expect(sync.peers.single.state, MoPeerState.offline);
    expect(sync.unreachablePath(pathOf('星屑邮局 - 01.mkv')), isTrue);
    expect(sync.unreachablePath(r'D:\a.mkv'), isFalse);
    expect(await store.recognizedFiles(), hasLength(2));
    peer.server = await shelf_io.serve(peer._handle, InternetAddress.loopbackIPv4, port);
    timers.armed.clear();
    await sync.sync('h1');
    expect(sync.peers.single.state, MoPeerState.online);
    expect(sync.unreachablePath(pathOf('星屑邮局 - 01.mkv')), isFalse);
    expect(timers.armed.single.$1, MoPeerSync.onlineEvery);
  });

  test('令牌不对：不自己再试；改了令牌马上再问', () async {
    MoRemoteHostTokens.instance.bind(peer.url, 'wrong');
    await add();
    expect(sync.peers.single.state, MoPeerState.badToken);
    expect(timers.armed, isEmpty);
    MoRemoteHostTokens.instance.bind(peer.url, _token);
    await sync.sync('h1', fresh: true);
    expect(sync.peers.single.state, MoPeerState.online);
  });

  test('加的是这台电脑自己：不当来源', () async {
    peer.deviceId = _ownId;
    await add();
    expect(sync.peers.single.state, MoPeerState.self);
    expect(await store.roots(), isEmpty);
    expect(await MoLibrarySources.available(), isEmpty);
  });

  test('删掉一台：清单整份去掉；同一台加了两遍时还留着', () async {
    await add([host(), host(id: 'h2', name: '客厅电脑 2')]);
    expect((await MoLibrarySources.available()).single, source);
    expect(await store.recognizedFiles(), hasLength(2));
    await sync.setHosts([host(id: 'h2', name: '客厅电脑 2')]);
    expect(await store.recognizedFiles(), hasLength(2));
    await sync.setHosts(const []);
    expect(await store.recognizedFiles(), isEmpty);
    expect(await store.roots(), isEmpty);
    expect(await store.dirRows(), isEmpty);
    expect((await SharedPreferences.getInstance()).getString(MoPeerSync.prefsKey), isNull);
  });

  test('订阅：那台有的集算已有，连不上也算；没下完的不算，下完才算；删掉那台就不算了', () async {
    final feedStore = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    addTearDown(feedStore.db.close);
    final downloads = MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), store: () async => store);
    addTearDown(downloads.dispose);
    final feeds = MoFeeds(secrets: MoSecretStore.memory(), store: () async => feedStore);
    final subs = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => feedStore);
    final rule = MoRule(
        id: 'r', followId: 'f', feedIds: const ['a'], aliases: const ['星屑邮局'], feedScoped: true, createdAt: DateTime(2026), updatedAt: DateTime(2026));
    final entries = [
      for (var i = 1; i <= 4; i++)
        MoFeedEntry(
            item: MoFeedItem(title: '[组] 星屑邮局 - 0$i [1080p]', guid: '$i', torrentUrl: 'https://rss.example.test/$i.torrent', published: DateTime(2026, 12, i)),
            release: moReleaseOfTitle('[组] 星屑邮局 - 0$i [1080p]')),
    ];
    Future<String> todo() async {
      final aired = MoAired.of(subs.checkEntries(rule, entries, await subs.contextFor(subjectId: 7)));
      return '要下 ${[for (final e in aired.entries) e.episode!.toInt()].join(' ')}，已有 ${aired.have}';
    }

    expect(await todo(), '要下 1 2 3 4，已有 0', reason: '还没加那台');
    await add();
    expect(await todo(), '要下 3 4，已有 2');

    // 那台正在下第 3 集：下载器给没下完的文件加了后缀，下完才去掉。
    Future<void> rescan() async {
      await Future<void>.delayed(const Duration(milliseconds: 1100)); // 文件夹的修改时间只精确到秒
      await peer.scanner.scan();
      await peer.store.database.update('files', {'subject_id': 7, 'series_title': '星屑邮局'}, where: "dir_path = '星屑邮局'");
      await sync.sync('h1');
    }

    peer.addFile('星屑邮局/星屑邮局 - 03.mkv.!qB');
    await rescan();
    expect(await todo(), '要下 3 4，已有 2');
    File(p.join(peer.anime, '星屑邮局', '星屑邮局 - 03.mkv.!qB')).renameSync(p.join(peer.anime, '星屑邮局', '星屑邮局 - 03.mkv'));
    await rescan();
    expect(await todo(), '要下 4，已有 3');

    await peer.server.close(force: true);
    await sync.sync('h1');
    expect(sync.peers.single.state, MoPeerState.offline);
    expect(await todo(), '要下 4，已有 3');
    await sync.setHosts(const []);
    expect(await todo(), '要下 1 2 3 4，已有 0');
  });

  test('重启：编号、名字先用记着的，连上以前路径就能换成地址', () async {
    await add();
    sync.dispose();
    await peer.server.close(force: true);
    sync = newSync()..install();
    await sync.setHosts([host(name: '书房电脑')]);
    expect(sync.peers.single.sourceId, _peerId);
    expect(MoPeerPaths.nameOf(pathOf('x.mkv')), '书房电脑');
    expect(MoPeerPaths.streamUrlOf(pathOf('x.mkv')), isNotNull);
    await sync.sync('h1');
    expect(await store.recognizedFiles(), hasLength(2));
  });

  test('让它重新扫描：扫描时有状态，扫完新文件进来', () async {
    await add();
    final states = <bool>[];
    sync.addListener(() => states.add(sync.peers.single.scanning));
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // 文件夹的修改时间只精确到秒
    peer.addFile('星屑邮局/星屑邮局 - 03.mkv');
    expect(await sync.rescan('h1'), isTrue);
    expect(sync.peers.single.scanning, isTrue);
    expect(await sync.rescan('h1'), isFalse, reason: '已经在扫了');
    for (var i = 0; i < 400 && sync.peers.single.scanning; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await sync.sync('h1');
    expect(sync.peers.single.scanning, isFalse);
    expect(sync.peers.single.videos, 4);
    expect(states, containsAllInOrder([true, false]));
  });

  test('等它扫描时断了一下：接着看，扫到的照样进来；真连不上时按离线的间隔再试', () async {
    await add();
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    peer.addFile('星屑邮局/星屑邮局 - 03.mkv');
    peer.failStatus = 1;
    expect(await sync.rescan('h1'), isTrue);
    for (var i = 0; i < 400 && sync.peers.single.videos != 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect((sync.peers.single.videos, sync.peers.single.state), (4, MoPeerState.online));

    for (var i = 0; i < 400 && sync.peers.single.scanning; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    timers.armed.clear();
    expect(await sync.rescan('h1'), isTrue);
    await peer.server.close(force: true);
    for (var i = 0; i < 400 && sync.peers.single.state != MoPeerState.offline; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await sync.sync('h1');
    expect(sync.peers.single.state, MoPeerState.offline);
    expect(timers.armed.last.$1, isIn(MoPeerSync.offlineEvery.take(3)));
  });

  test('打开文件夹：现列那台的这一层，字幕列出来，新文件先当没认出来的；不送去识别', () async {
    await add();
    var reprocessed = 0;
    final index = MoFolderIndex(
        store: () async => store, sources: () => MoLibrarySources.available(), reprocess: (_, __) async => reprocessed++);
    addTearDown(index.dispose);
    await index.refresh();
    expect(index.trees.single.name, '客厅电脑');
    expect(index.unrecognizedTotal, 0, reason: '只数本机能处理的');
    peer
      ..addFile('星屑邮局/星屑邮局 - 03.mkv')
      ..addFile('星屑邮局/星屑邮局 - 01.ass', size: 3)
      ..addFile('星屑邮局/说明.txt', size: 3)
      ..addFile('星屑邮局/特典/PV.mkv');
    expect(await index.listDir(source, '番剧/星屑邮局'), isTrue);
    final files = await store.dirFiles(source, '番剧/星屑邮局');
    expect(files.map((f) => (f.name, f.subjectId)), [('星屑邮局 - 01.mkv', 7), ('星屑邮局 - 02.mkv', 7), ('星屑邮局 - 03.mkv', null)]);
    expect(index.extrasOf(moFolderKey(source, '番剧/星屑邮局')).map((e) => e.name), ['星屑邮局 - 01.ass']);
    expect(index.nodeOf(moFolderKey(source, '番剧/星屑邮局'))!.children.map((c) => c.name), ['特典']);
    expect(reprocessed, 1, reason: '识别那边自己会跳过（MoLibraryRecognition.reprocessGroup）');
    // 删了的跟着没。
    File(p.join(peer.anime, '星屑邮局', '星屑邮局 - 02.mkv')).deleteSync();
    await index.listDir(source, '番剧/星屑邮局', force: true);
    expect((await store.dirFiles(source, '番剧/星屑邮局')).map((f) => f.name), ['星屑邮局 - 01.mkv', '星屑邮局 - 03.mkv']);
    // 连不上。
    expect(index.unreachable(source), isFalse);
    await peer.server.close(force: true);
    await sync.sync('h1');
    expect(index.unreachable(source), isTrue);
  });

  testWidgets('上一集、下一集、播放列表查清单', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    moInstallConnectionNames();
    addTearDown(() => MoMediaDisplayName.connectionNameOf = null);
    await tester.runAsync(() async {
      await add();
      MoHomeLibraryIndex.libraryStoreForTest = () async => store;
      final one = pathOf('星屑邮局 - 01.mkv'), two = pathOf('星屑邮局 - 02.mkv');
      final go = EpisodeNavigationService.instance;
      final next = await go.getNextEpisode(currentFilePath: one);
      expect((next.success, next.filePath), (true, two));
      expect((await go.getPreviousEpisode(currentFilePath: two)).filePath, one);
      expect((await go.getNextEpisode(currentFilePath: two)).success, isFalse);
      if (!context.mounted) return;
      final detail = await PlaybackSourceService.resolve(context, PlayableItem(videoPath: one, title: '星屑邮局'));
      expect((detail.sourceKind, detail.sourceLabel), (PlaybackSourceKind.sharedRemoteDirectory, '客厅电脑'));
      final episodes = await detail.episodeLoader();
      expect(episodes.map((e) => e.videoPath), [one, two]);
      expect(episodes.last.actualPlayUrl, MoPeerPaths.streamUrlOf(two));
    });
  });

  test('同文件夹的其他集、同名弹幕', () async {
    await add();
    MoHomeLibraryIndex.libraryStoreForTest = () async => store;
    expect(await MoHomeLibraryIndex.siblingsOf(pathOf('星屑邮局 - 01.mkv')), [pathOf('星屑邮局 - 01.mkv'), pathOf('星屑邮局 - 02.mkv')]);
    File(p.join(peer.anime, '星屑邮局', '星屑邮局 - 01.xml')).writeAsStringSync('<i/>');
    final hit = await MoWebDavDanmaku.fetchSibling(MoWebDavDanmaku.webDavPathOf(pathOf('星屑邮局 - 01.mkv'))!);
    expect(utf8.decode(hit!.$2), '<i/>');
    expect(await MoWebDavDanmaku.fetchSibling(pathOf('星屑邮局 - 02.mkv')), isNull);
  });

  group('旧版的摩多', () {
    test('只有文件夹能浏览；升级以后换成清单，旧编号的路径照样能放', () async {
      peer.legacy = true;
      await add();
      final x = sync.peers.single;
      expect((x.state, x.legacy, x.folders, x.sourceId), (MoPeerState.online, true, 1, 'host-h1'));
      expect(await store.recognizedFiles(), isEmpty);
      final old = x.source!;
      final index = MoFolderIndex(store: () async => store, sources: () => MoLibrarySources.available());
      addTearDown(index.dispose);
      await index.refresh();
      await index.listDir(old, '番剧');
      expect(index.nodeOf(moFolderKey(old, '番剧'))!.children.map((c) => c.name), unorderedEquals(['未知', '星屑邮局']));
      await index.listDir(old, '番剧/星屑邮局');
      expect(await store.dirFiles(old, '番剧/星屑邮局'), hasLength(2));
      expect(await sync.rescan('h1'), isFalse);
      // 再问一次，列过的还在。
      await sync.sync('h1');
      expect(await store.dirFiles(old, '番剧/星屑邮局'), hasLength(2));

      peer.legacy = false;
      await sync.sync('h1');
      expect(sync.peers.single.sourceId, _peerId);
      expect((await store.roots()).map((r) => r.source), [source]);
      expect(await store.recognizedFiles(), hasLength(2));
      expect(MoPeerPaths.streamUrlOf('moduo://host-h1/D:/a.mkv'), isNotNull);
    });
  });

  test('那台把扫描目录换成另一个盘上同名的：文件夹记的位置跟着换', () async {
    Future<void> apply(String drive) => store.applyPeerIndex(
          source,
          MoPeerIndex(separator: r'\', roots: [
            (id: 1, name: 'Anime', locator: '$drive:\\Anime', lastScanAt: null, videoCount: 1),
          ], files: const [
            {'root': 1, 'rel': '某番/01.mkv'},
          ]),
        );
    await apply('D');
    await apply('E');
    final rows = await store.database.query('dirs', columns: ['rel_path', 'locator'], orderBy: 'rel_path');
    expect([for (final r in rows) (r['rel_path'], r['locator'])], [('Anime', '/E:/Anime'), ('Anime/某番', '/E:/Anime/某番')]);
  });

  test('旧版的那台去掉了扫描目录：列过的文件夹、文件一起去掉', () async {
    final old = MoSourceRef(MoSourceKind.moduo, 'host-h1');
    await store.applyPeerFolders(old, [r'D:\番剧', r'D:\电影']);
    await store.applyPeerListing(old, '番剧', [
      const MoListedEntry(name: '01.mkv', locator: '/D:/番剧/01.mkv', isDirectory: false),
    ]);
    await store.applyPeerFolders(old, [r'D:\电影']);
    expect([for (final r in await store.database.query('dirs')) r['rel_path']], ['电影']);
    expect(await store.database.query('files'), isEmpty);
  });

  test('清单里不像样的行不收：跳出扫描目录的、不是视频的；同名的扫描目录分开', () async {
    final changed = await store.applyPeerIndex(
      source,
      const MoPeerIndex(separator: r'\', roots: [
        (id: 1, name: '番剧', locator: r'D:\番剧', lastScanAt: null, videoCount: 1),
        (id: 2, name: '番剧', locator: r'E:\番剧', lastScanAt: null, videoCount: 1),
      ], files: [
        {'root': 1, 'rel': '../x.mkv'},
        {'root': 1, 'rel': 'a//b.mkv'},
        {'root': 1, 'rel': 'setup.exe'},
        {'root': 9, 'rel': 'c.mkv'},
        {'root': 1, 'rel': 'd.mkv'},
        {'root': 2, 'rel': 'd.mkv'},
      ]),
    );
    expect(changed, isTrue);
    final rows = await store.database.query('files', columns: ['rel_path', 'locator'], orderBy: 'rel_path');
    expect([for (final r in rows) (r['rel_path'], r['locator'])], [('番剧 (2)/d.mkv', '/E:/番剧/d.mkv'), ('番剧/d.mkv', '/D:/番剧/d.mkv')]);
  });
}
