import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/fake_proxy/fake_proxy.dart';
import '../tool/fake_qbittorrent/fake_qbittorrent.dart';
import '../tool/fake_rss/fake_rss.dart';

// 摩多自己抓种子。不初始化 TestWidgetsFlutterBinding（它让所有 HTTP 回 400），
// 这里连本地的假订阅源、假代理和假 qBittorrent，不连真实站点。
void main() {
  group('种子文件解析', () {
    test('infohash 是 info 字典原样字节的 SHA-1；名字、私有标记', () {
      final bytes = FakeRss.buildTorrent('[Group] Show - 01 [1080p]', isPrivate: true);
      final info = MoTorrentInfo.parse(bytes);
      expect(info.name, '[Group] Show - 01 [1080p]');
      expect(info.isPrivate, isTrue);
      final rawInfo = FakeRss.bencode({
        'length': 1288490188,
        'name': '[Group] Show - 01 [1080p]',
        'piece length': 1048576,
        'pieces': List<int>.filled(20, 7),
        'private': 1,
      });
      expect(info.infoHash, sha1.convert(rawInfo).toString());
      expect(MoTorrentInfo.parse(FakeRss.buildTorrent('A')).isPrivate, isFalse);
    });

    test('不是种子的一律拒绝：网页、空、截断、没有 info、后面有多余内容', () {
      final good = FakeRss.buildTorrent('A');
      for (final bad in <List<int>>[
        utf8.encode('<!DOCTYPE html><html></html>'),
        const [],
        good.sublist(0, good.length - 3),
        FakeRss.bencode({'announce': 'x'}),
        [...good, 0x30],
        utf8.encode('d4:infoi1ee'),
      ]) {
        expect(() => MoTorrentInfo.parse(bad), throwsFormatException, reason: '${bad.length}');
      }
    });
  });

  group('抓种子', () {
    late FakeRss rss;
    late FakeProxy proxy;
    late MoNet net;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      rss = FakeRss();
      await rss.start();
      rss.torrentBase = 'http://dl.example.test:${rss.port}';
      proxy = FakeProxy(hostMap: {'dl.example.test': rss.port});
      await proxy.start();
      net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '');
      await net.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
    });
    tearDown(() async {
      await proxy.close();
      await rss.close();
    });

    Uri url(String path, {bool key = true}) =>
        Uri.parse('http://dl.example.test:${rss.port}$path${key ? '?key=${rss.key}' : ''}');
    MoTorrentFetcher fetcher({int maxBytes = 10 * 1024 * 1024}) =>
        MoTorrentFetcher(client: net.client, maxBytes: maxBytes, timeout: const Duration(seconds: 5));

    test('经代理下下来，文件名按种子里的名字起', () async {
      final item = rss.items.first;
      final got = await fetcher().fetch(url('/dl/${item.hash}.torrent'));
      expect(got.info.name, item.title);
      expect(got.name, '[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁内封].torrent');
      expect(proxy.log, contains('http:dl.example.test:${rss.port}'));
    });

    test('出错分得清：连不上、对方回错误、不是种子、太大', () async {
      Future<MoTorrentFetchErrorKind> kindOf(Future<Object?> f) async {
        try {
          await f;
        } on MoTorrentFetchException catch (e) {
          return e.kind;
        }
        fail('应该出错');
      }

      final hash = rss.items.first.hash;
      expect(await kindOf(fetcher().fetch(url('/dl/$hash.torrent', key: false))), MoTorrentFetchErrorKind.http);
      expect(await kindOf(fetcher().fetch(url('/dl-html'))), MoTorrentFetchErrorKind.notTorrent);
      expect(await kindOf(fetcher().fetch(url('/dl-big'))), MoTorrentFetchErrorKind.tooLarge);
      expect(await kindOf(fetcher(maxBytes: 64).fetch(url('/dl/$hash.torrent'))), MoTorrentFetchErrorKind.tooLarge);
      await net.saveProxy(mode: MoProxyMode.none);
      final e = await kindOf(fetcher().fetch(url('/dl/$hash.torrent')));
      expect(e, MoTorrentFetchErrorKind.unreachable);
      expect(MoTorrentFetchException(e).connectivity, isTrue);
    });

    test('错误里不带地址（地址里可能有密钥）', () async {
      try {
        await fetcher().fetch(url('/dl-html'));
      } on MoTorrentFetchException catch (e) {
        expect('$e', isNot(contains(rss.key)));
        expect('$e', isNot(contains('example.test')));
      }
    });
  });

  group('加任务：摩多抓种子再以文件交给 qBittorrent', () {
    late FakeRss rss;
    late FakeProxy proxy;
    late MoNet net;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      rss = FakeRss();
      await rss.start();
      rss.torrentBase = 'http://dl.example.test:${rss.port}';
      proxy = FakeProxy(hostMap: {'dl.example.test': rss.port});
      await proxy.start();
      net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '');
      await net.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.http, host: '127.0.0.1', port: proxy.httpPort);
    });
    tearDown(() async {
      await proxy.close();
      await rss.close();
    });

    Future<(MoDownloads, FakeQbittorrent)> setUpQbit(FakeQbittorrent fake) async {
      await fake.start();
      final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
      await settings.saveConnection(url: fake.uri.toString(), username: 'admin', password: 'secret-pass');
      final d = MoDownloads(
        settings: settings,
        // 测试用手填地址的连接来源连假的 qBittorrent（界面上已没有这个入口）。
        source: MoManualQbitSource(settings),
        importer: MoDownloadsImport(settings: settings, store: () async => throw StateError('不该读媒体库')),
      )..torrentFetcher = MoTorrentFetcher(client: net.client, timeout: const Duration(seconds: 5));
      await d.load();
      return (d, fake);
    }

    for (final (label, make) in [
      ('5.0（回文字）', () => FakeQbittorrent()),
      ('5.2（回 JSON）', () => FakeQbittorrent.v52()),
    ]) {
      test('$label：私有种子带 private 标签；地址和密钥没交给 qBittorrent', () async {
        rss.privateTorrents = true;
        final (d, fake) = await setUpQbit(make());
        addTearDown(() async {
          d.dispose();
          await fake.close();
        });
        final item = rss.items.first;
        const guess = MoDownloadGuess(subject: MoBgmSubject(id: 568244, name: '药屋少女的呢喃'), episode: 54);
        await d.add(magnet: '${rss.torrentBase}/dl/${item.hash}.torrent?key=${rss.key}', guess: guess);
        expect(fake.uploads.single.filename, '${item.title}.torrent');
        expect(MoTorrentInfo.parse(fake.uploads.single.bytes).isPrivate, isTrue);
        expect(fake.addedUrls.single, isEmpty);
        expect(fake.requests.map((r) => '$r ${r.fields}').join('\n'), isNot(contains(rss.key)));
        final t = d.torrents.single;
        expect(t.isPrivateTorrent, isTrue);
        expect(t.tags, containsAll(['moduo', 'bgm:568244', 'ep:54', MoQbitTorrent.privateTag]));
      });
    }

    test('公开种子不带 private；磁链照旧交给 qBittorrent', () async {
      final (d, fake) = await setUpQbit(FakeQbittorrent.v52());
      addTearDown(() async {
        d.dispose();
        await fake.close();
      });
      await d.add(magnet: '${rss.torrentBase}/dl/${rss.items.first.hash}.torrent?key=${rss.key}');
      expect(d.torrents.single.isPrivateTorrent, isFalse);
      await d.add(magnet: 'magnet:?xt=urn:btih:${'ab' * 20}&dn=B');
      expect(fake.addedUrls.last, startsWith('magnet:'));
      expect(d.torrents, hasLength(2));
    });

    test('种子下不下来：抛连不上，不交给 qBittorrent 去试', () async {
      final (d, fake) = await setUpQbit(FakeQbittorrent());
      addTearDown(() async {
        d.dispose();
        await fake.close();
      });
      await net.saveProxy(mode: MoProxyMode.none);
      await expectLater(d.add(magnet: '${rss.torrentBase}/dl/${rss.items.first.hash}.torrent?key=${rss.key}'),
          throwsA(isA<MoTorrentFetchException>().having((e) => e.connectivity, 'connectivity', isTrue)));
      expect(fake.requests.where((r) => r.path == '/api/v2/torrents/add'), isEmpty);
    });
  });

  test('torrents/add 的回复：4.6 / 5.0 的文字和 5.2 的 JSON', () {
    expect(MoQbitClient.addAccepted(200, 'Ok.'), isTrue);
    expect(MoQbitClient.addAccepted(200, 'Fails.'), isFalse);
    expect(MoQbitClient.addAccepted(200, '{"success_count":1,"failure_count":0,"pending_count":0}'), isTrue);
    expect(MoQbitClient.addAccepted(202, '{"success_count":0,"failure_count":0,"pending_count":1}'), isTrue);
    expect(MoQbitClient.addAccepted(200, '{"success_count":0,"failure_count":2,"pending_count":0}'), isFalse);
    expect(MoQbitClient.addAccepted(200, ''), isTrue);
  });
}
