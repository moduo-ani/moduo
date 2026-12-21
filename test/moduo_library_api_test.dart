import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/remote/mo_library_api.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_token.dart';
import 'package:nipaplay/services/full_backup_service.dart';
import 'package:nipaplay/services/web_server_service.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 给别的摩多用的媒体库接口：临时文件夹加内存里的库，只走本机回环。
void main() {
  late Directory tempDir;
  late String anime;
  late MoSourceRef source;
  late MoLibraryDb db;
  late MoLibraryStore store;
  late MoLibraryScanner scanner;
  late MoLibraryApi api;
  const device = '0123456789abcdef0123456789abcdef';

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    MoDeviceId.debugReset();
    tempDir = Directory.systemTemp.createTempSync('moduo_library_api_test_');
    anime = p.join(tempDir.path, '番剧');
    Directory(p.join(anime, '星屑邮局')).createSync(recursive: true);
    for (final (name, size) in [('星屑邮局 - 01.mkv', 1000), ('星屑邮局 - 02.mkv', 2000)]) {
      File(p.join(anime, '星屑邮局', name)).writeAsBytesSync(List.filled(size, 0));
    }
    source = MoSourceRef(MoSourceKind.local, anime);
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    await store.setRoots(source, {'': anime});
    scanner = MoLibraryScanner(store: () async => store);
    api = MoLibraryApi(
      store: () async => store,
      scanner: scanner,
      recognition: MoLibraryRecognition(store: () async => store),
      deviceId: () async => device,
    );
  });
  tearDown(() async {
    scanner.dispose();
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Response> call(String path, {String method = 'GET', Map<String, String>? headers}) async =>
      api.router.call(Request(method, Uri.parse('http://127.0.0.1/').resolve(path), headers: headers));
  Future<Map<String, dynamic>> body(Response r) async => json.decode(await r.readAsString()) as Map<String, dynamic>;

  Future<void> scan() async => scanner.scan();

  test('清单：扫描目录和每个视频，认出来的带番和集；本机以外的来源不给', () async {
    await scan();
    await store.writeFileMatch(source, '星屑邮局/星屑邮局 - 01.mkv',
        subjectId: 7, subjectTitle: '星屑邮局', episodeNumber: 1, episodeId: 70, episodeSort: 1, episodeTitle: '来信');
    const nas = MoSourceRef(MoSourceKind.webdav, 'nas');
    await store.setRoots(nas, {'': '/'});
    await store.applyListing(source: nas, relPath: '', locator: '/', mtime: 1, entries: const [
      MoListedEntry(name: 'x.mkv', locator: '/x.mkv', isDirectory: false, size: 1),
    ]);
    final r = await call('index');
    expect(r.statusCode, 200);
    final b = await body(r);
    expect((b['libraryApi'], b['deviceId'], b['separator']), (MoLibraryApi.version, device, Platform.pathSeparator));
    final root = (b['roots'] as List).single as Map<String, dynamic>;
    expect((root['name'], root['locator'], root['videoCount']), ('番剧', anime, 2));
    expect(root['lastScanAt'], isA<int>());
    final files = (b['files'] as List).cast<Map<String, dynamic>>();
    expect(files.map((f) => f['rel']), ['星屑邮局/星屑邮局 - 01.mkv', '星屑邮局/星屑邮局 - 02.mkv']);
    expect(files.first, {
      'root': root['id'], 'rel': '星屑邮局/星屑邮局 - 01.mkv', 'size': 1000, 'mtime': files.first['mtime'], 'firstSeen': files.first['firstSeen'], //
      'subjectId': 7, 'seriesTitle': '星屑邮局', 'episodeId': 70, 'episodeNumber': 1, 'episodeSort': 1, 'episodeTitle': '来信',
    });
    expect(files.first['firstSeen'], isA<int>());
    expect(files.last.containsKey('subjectId'), isFalse);
    expect(files.last['size'], 2000);
  });

  test('只扫一个子文件夹时，相对路径从扫描目录算起', () async {
    await store.setRoots(source, {'星屑邮局': p.join(anime, '星屑邮局')});
    await scan();
    final b = await body(await call('index'));
    expect(((b['roots'] as List).single as Map)['name'], '星屑邮局');
    expect([for (final f in b['files'] as List) (f as Map)['rel']], ['星屑邮局 - 01.mkv', '星屑邮局 - 02.mkv']);
  });

  test('没变时回 304，内容变了换一个 ETag；对方支持就压缩', () async {
    await scan();
    final first = await call('index');
    final etag = first.headers['etag']!;
    final plain = await first.read().expand((c) => c).toList();
    expect(first.headers['content-encoding'], isNull);
    final same = await call('index', headers: {'if-none-match': etag});
    expect((same.statusCode, await same.readAsString()), (304, ''));
    final zipped = await call('index', headers: {'accept-encoding': 'gzip, deflate'});
    expect(zipped.headers['content-encoding'], 'gzip');
    expect(gzip.decode(await zipped.read().expand((c) => c).toList()), plain);
    await store.writeFileMatch(source, '星屑邮局/星屑邮局 - 02.mkv', subjectId: 7, subjectTitle: '星屑邮局');
    final changed = await call('index', headers: {'if-none-match': etag});
    expect(changed.statusCode, 200);
    expect(changed.headers['etag'], isNot(etag));
  });

  test('重新扫描：马上返回，扫完清单里有新文件；状态跟着变', () async {
    await scan();
    // 文件夹的修改时间只精确到秒，同一秒里加的文件看不出变化。
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    File(p.join(anime, '星屑邮局', '星屑邮局 - 03.mkv')).writeAsBytesSync([1]);
    expect((await body(await call('status')))['scanning'], isFalse);
    expect(await body(await call('rescan', method: 'POST')), {'success': true, 'started': true});
    expect(await body(await call('status')), {'success': true, 'deviceId': device, 'scanning': true, 'recognizing': false});
    await scan();
    expect(((await body(await call('index')))['files'] as List), hasLength(3));
    expect((await body(await call('status')))['scanning'], isFalse);
    // 没有本机文件夹：什么都不扫。
    await store.setRoots(source, {});
    expect((await body(await call('rescan', method: 'POST')))['started'], isFalse);
    expect((await call('rescan')).statusCode, 404, reason: '只认 POST');
  });

  group('旁挂文件', () {
    String q(String path, String name) => 'sidecar?path=${Uri.encodeQueryComponent(path)}&name=${Uri.encodeQueryComponent(name)}';
    late String video;
    setUp(() {
      video = p.join(anime, '星屑邮局', '星屑邮局 - 01.mkv');
      File(p.join(anime, '星屑邮局', '星屑邮局 - 01.xml')).writeAsStringSync('<i/>');
      File(p.join(anime, '星屑邮局', 'secret.txt')).writeAsStringSync('x');
      File(p.join(anime, 'up.xml')).writeAsStringSync('x');
      File(p.join(tempDir.path, 'outside.xml')).writeAsStringSync('x');
      File(p.join(tempDir.path, 'outside.mkv')).writeAsStringSync('x');
    });

    test('同一文件夹里的弹幕、字幕给，没有的回 404', () async {
      final ok = await call(q(video, '星屑邮局 - 01.xml'));
      expect((ok.statusCode, await ok.readAsString(), ok.headers['content-length']), (200, '<i/>', '4'));
      expect((await call(q(video, '星屑邮局 - 01.ass'))).statusCode, 404);
    });

    test('别的类型、别的文件夹、媒体库外面的都不给', () async {
      expect((await call(q(video, 'secret.txt'))).statusCode, 403);
      expect((await call(q(video, '星屑邮局 - 01.mkv'))).statusCode, 403);
      for (final name in [r'..\up.xml', '../up.xml', '..', '', r'C:\x.xml', 'a.xml:b.xml', 'a\u0000.xml']) {
        expect((await call(q(video, name))).statusCode, 400, reason: name);
      }
      expect((await call(q(p.join(tempDir.path, 'outside.mkv'), 'outside.xml'))).statusCode, 403);
      expect((await call(q(p.join(anime, '..', 'outside.mkv'), 'outside.xml'))).statusCode, 403);
      expect((await call(q('outside.mkv', 'outside.xml'))).statusCode, 403, reason: '相对路径');
      expect((await call('sidecar?name=a.xml')).statusCode, 400);
    });

    test('文件夹联接指到媒体库外面时不给', () async {
      final target = Directory(p.join(tempDir.path, '别处'))..createSync();
      File(p.join(target.path, 'v.mkv')).writeAsStringSync('x');
      File(p.join(target.path, 'v.xml')).writeAsStringSync('x');
      final link = p.join(anime, '联接');
      final made = await Process.run('cmd', ['/c', 'mklink', '/J', link, target.path]);
      expect(made.exitCode, 0);
      addTearDown(() => Link(link).deleteSync());
      expect((await call(q(p.join(link, 'v.mkv'), 'v.xml'))).statusCode, 403);
    }, testOn: 'windows');
  });

  test('设备编号：生成一次记住，坏的重新生成；不进备份', () async {
    final id = await MoDeviceId.get();
    expect(MoDeviceId.isValid(id), isTrue);
    MoDeviceId.debugReset();
    expect(await MoDeviceId.get(), id);
    expect(FullBackupService.neverRestoredKeys, contains(MoDeviceId.key));
    SharedPreferences.setMockInitialValues({MoDeviceId.key: '../x'});
    MoDeviceId.debugReset();
    expect(MoDeviceId.isValid(await MoDeviceId.get()), isTrue);
  });

  group('真的起一次服务', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService.debugAppStorageDirectoryOverride = tempDir;
      final secrets = MoSecretStore.memory();
      MoRemoteAccessToken.debugInstance = MoRemoteAccessToken(store: secrets);
      MoProfile.debugSetName('test');
      MoLibraryStore.debugSetInstance(store);
    });
    tearDown(() {
      StorageService.debugAppStorageDirectoryOverride = null;
      MoRemoteAccessToken.debugInstance = null;
      MoLibraryStore.debugSetInstance(null);
      MoProfile.debugReset();
    });

    test('info 不要令牌，写着版本；媒体库接口要令牌', () async {
      await scan();
      final server = WebServerService();
      expect(await server.startServer(port: 0), isTrue, reason: server.lastStartErrorMessage);
      addTearDown(server.stopServer);
      final url = Uri.parse((await server.getAccessUrls()).single);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      Future<(int, String)> get(String path, {String? bearer}) async {
        final req = await client.getUrl(url.resolve(path));
        if (bearer != null) req.headers.set('authorization', 'Bearer $bearer');
        final res = await req.close();
        return (res.statusCode, await utf8.decodeStream(res));
      }

      final (code, text) = await get('/api/info');
      final info = json.decode(text) as Map<String, dynamic>;
      expect((code, info['libraryApi'], info['app']), (200, MoLibraryApi.version, 'Moduo'));
      expect(info.containsKey('version'), isTrue);
      expect(text, isNot(contains('deviceId')), reason: '不带令牌的请求拿不到设备编号');
      for (final path in ['status', 'index', 'sidecar?path=x&name=y.xml']) {
        expect((await get('/api/moduo/library/$path')).$1, 401, reason: path);
      }
      final real = MoRemoteAccessToken.instance.current!;
      final (ok, index) = await get('/api/moduo/library/index', bearer: real);
      expect(ok, 200);
      expect(((json.decode(index) as Map)['files'] as List), hasLength(2));
      expect((await get('/api/moduo/library/status', bearer: real)).$1, 200);
      // 停下并写完日志，临时文件夹才删得掉。
      await server.stopServer();
      await server.accessLog.flush();
    });
  });
}
