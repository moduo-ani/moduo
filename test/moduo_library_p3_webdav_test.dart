import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库索引：WebDAV 预先带账号。不能和界面测试放一个文件（界面测试会把
/// 网络请求全换成假的）。服务都在本机：进程里的假服务器；本机 wsgidav（只听 127.0.0.1）那几条要设
/// MODUO_TEST_WEBDAV_BASIC / MODUO_TEST_WEBDAV_DIGEST 才跑。
void main() {
  sqfliteFfiInit();

  group('WebDAV 预先带账号（本机进程里的假服务器）', () {
    late HttpServer server;
    late List<String> auths;
    late String scheme;

    setUp(() async {
      WebDAVService.instance.debugForgetAuthKinds();
      auths = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final a = req.headers.value('authorization');
        auths.add(a == null ? 'none' : a.split(' ').first.toLowerCase());
        final ok = scheme == 'basic' ? a != null && a.startsWith('Basic ') : a != null && a.startsWith('Digest ');
        if (!ok) {
          req.response.statusCode = 401;
          req.response.headers.set('www-authenticate',
              scheme == 'basic' ? 'Basic realm="t"' : 'Digest realm="t", nonce="abc", qop="auth", algorithm=MD5');
          await req.response.close();
          return;
        }
        req.response.statusCode = 207;
        req.response.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
        req.response.write('<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>'
            '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
            '<d:response><d:href>/a.mkv</d:href><d:propstat><d:prop><d:displayname>a.mkv</d:displayname><d:getcontentlength>1</d:getcontentlength>'
            '<d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>');
        await req.response.close();
      });
    });

    tearDown(() async => server.close(force: true));

    WebDAVConnection conn() => WebDAVConnection(name: 't', url: 'http://127.0.0.1:${server.port}/', username: 'moduo', password: 'test');

    test('服务器要 Basic：第一次列目录两个请求（先不带被拒、再带），记下来；以后一个请求、直接带', () async {
      scheme = 'basic';
      await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      expect(auths, ['none', 'basic']);
      expect(WebDAVService.instance.debugAuthKindOf(conn()), 'basic');
      auths.clear();
      await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      expect(auths, ['basic'], reason: '预先带上：一个请求');
    });

    test('服务器用 Digest：一次都不发 Basic', () async {
      scheme = 'digest';
      try {
        await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      } catch (_) {}
      try {
        await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      } catch (_) {}
      expect(auths, isNotEmpty);
      expect(auths, isNot(contains('basic')));
      expect(WebDAVService.instance.debugAuthKindOf(conn()), isNot('basic'));
    });

    test('预先带了 Basic，服务器换成了 Digest：忘掉、不带账号重来，不再发 Basic', () async {
      scheme = 'basic';
      await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      scheme = 'digest';
      auths.clear();
      try {
        await WebDAVService.instance.listDirectoryAll(conn(), '/', forceRefresh: true);
      } catch (_) {}
      expect(auths.first, 'basic', reason: '这一次是预先带的');
      expect(auths.skip(1), isNot(contains('basic')), reason: '被拒以后不再发 Basic');
      expect(WebDAVService.instance.debugAuthKindOf(conn()), isNot('basic'));
    });
  });

  final basicUrl = Platform.environment['MODUO_TEST_WEBDAV_BASIC'];
  final digestUrl = Platform.environment['MODUO_TEST_WEBDAV_DIGEST'];

  group('本机 wsgidav', () {
    late HttpServer proxy;
    late List<({String method, String auth, DateTime at})> seen;

    Future<String> startProxy(String target) async {
      seen = [];
      final client = HttpClient();
      final up = Uri.parse(target);
      proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      proxy.listen((req) async {
        final a = req.headers.value('authorization');
        seen.add((method: req.method, auth: a == null ? 'none' : a.split(' ').first.toLowerCase(), at: DateTime.now()));
        final out = await client.openUrl(req.method, up.replace(path: req.uri.path, query: req.uri.hasQuery ? req.uri.query : null));
        req.headers.forEach((k, v) {
          if (k.toLowerCase() != 'host') {
            for (final x in v) {
              out.headers.add(k, x);
            }
          }
        });
        out.add(await req.fold<List<int>>(<int>[], (b, d) => b..addAll(d)));
        final res = await out.close();
        req.response.statusCode = res.statusCode;
        res.headers.forEach((k, v) {
          if (k.toLowerCase() != 'transfer-encoding' && k.toLowerCase() != 'content-length') {
            for (final x in v) {
              req.response.headers.add(k, x);
            }
          }
        });
        await req.response.addStream(res);
        await req.response.close();
      });
      addTearDown(() async {
        await proxy.close(force: true);
        client.close(force: true);
      });
      return 'http://127.0.0.1:${proxy.port}/';
    }

    test('Basic：第一次两个请求，之后每列一个文件夹一个请求；顶层两级照最小间隔一个个列，连不上时不删东西', () async {
      WebDAVService.instance.debugForgetAuthKinds();
      final url = await startProxy(basicUrl!);
      final c = WebDAVConnection(id: 'dav-w', name: 'w', url: url, username: 'moduo', password: 'test');
      await WebDAVService.instance.listDirectoryAll(c, '/', forceRefresh: true);
      expect(seen.where((s) => s.method == 'PROPFIND').map((s) => s.auth).toList(), ['none', 'basic']);
      SharedPreferences.setMockInitialValues({});
      final db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);
      final store = MoLibraryStore(db);
      const src = MoSourceRef(MoSourceKind.webdav, 'dav-w');
      final scanner = MoLibraryScanner(store: () async => store, listerFor: (s) async => MoWebDavLister(s, c));
      addTearDown(scanner.dispose);
      await store.setRoots(src, {'': '/'});
      seen.clear();
      final r = await scanner.scanFolder(src, '', priority: MoScanPriority.background, depth: 1);
      expect(r!.errors, isEmpty);
      final props = seen.where((s) => s.method == 'PROPFIND').toList();
      expect(props, isNotEmpty);
      expect(props.every((s) => s.auth == 'basic'), isTrue, reason: '预先带上：每列一个文件夹一个请求');
      for (var i = 1; i < props.length; i++) {
        expect(props[i].at.difference(props[i - 1].at).inMilliseconds, greaterThanOrEqualTo(280), reason: '两次列目录至少隔 300 毫秒');
      }
      final indexed = (await db.db.query('dirs')).length;
      expect(indexed, greaterThan(1));
      // 连不上（服务关了）：不删东西。
      await proxy.close(force: true);
      final down = await scanner.scanFolder(src, '', priority: MoScanPriority.background, depth: 1);
      expect(down!.errors, isNotEmpty);
      expect((await db.db.query('dirs')).length, indexed);
      expect(await db.db.query('files', where: 'missing_since IS NOT NULL'), isEmpty);
    }, skip: basicUrl == null ? '没设 MODUO_TEST_WEBDAV_BASIC（本机 wsgidav），跳过' : false);

    test('Digest：列目录照常，一次都不发 Basic', () async {
      WebDAVService.instance.debugForgetAuthKinds();
      final url = await startProxy(digestUrl!);
      final c = WebDAVConnection(name: 'd', url: url, username: 'moduo', password: 'test');
      final files = await WebDAVService.instance.listDirectoryAll(c, '/', forceRefresh: true);
      await WebDAVService.instance.listDirectoryAll(c, '/', forceRefresh: true);
      expect(files, isNotEmpty);
      expect(seen.map((s) => s.auth), isNot(contains('basic')));
      expect(seen.map((s) => s.auth), contains('digest'));
    }, skip: digestUrl == null ? '没设 MODUO_TEST_WEBDAV_DIGEST（本机 wsgidav），跳过' : false);
  });
}
