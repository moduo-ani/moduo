import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_rss/fake_rss.dart';

// 不初始化 TestWidgetsFlutterBinding：它会让所有 HTTP 回 400，这里要真的连本地假订阅源。
void main() {
  sqfliteFfiInit();

  group('解析', () {
    const parser = MoFeedParser();

    test('RSS 2.0：磁链在 link、种子地址在 enclosure、命名空间里的 infoHash、大小和时间', () {
      final fake = FakeRss();
      final feed = parser.parse(fake.rss(FakeRss.sampleItems()));
      expect(feed.title, '示例订阅源');
      expect(feed.items, hasLength(7));
      final first = feed.items.first;
      expect(first.title, '[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁内封]');
      expect(first.magnet, startsWith('magnet:?xt=urn:btih:'));
      expect(first.torrentUrl, startsWith('https://rss.example.com/dl/'));
      expect(first.infoHash, hasLength(40));
      expect(first.infoHash, moBtihOf(first.magnet!));
      expect(first.size, 1288490188);
      expect(first.published, DateTime.utc(2026, 11, 14, 11));
      expect(first.downloadUrl, first.magnet);
      // 只有种子地址的那条：下载用种子地址。
      final v2 = feed.items.firstWhere((i) => i.title.contains('52v2'));
      expect(v2.magnet, isNull);
      expect(v2.downloadUrl, v2.torrentUrl);
    });

    test('Atom：enclosure 链接、ISO 时间；RSS 1.0 也认', () {
      final feed = parser.parse(FakeRss().atom(FakeRss.sampleItems()));
      expect(feed.items, hasLength(7));
      expect(feed.items.first.torrentUrl, contains('.torrent'));
      expect(feed.items.first.published, DateTime.utc(2026, 11, 14, 11));
      final rdf = parser.parse('''<?xml version="1.0"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/">
  <channel><title>R1</title></channel>
  <item><title>[A] Show - 01 [1080p]</title><link>magnet:?xt=urn:btih:ABCDEF0123456789ABCDEF0123456789ABCDEF01</link></item>
</rdf:RDF>''');
      expect(rdf.title, 'R1');
      expect(rdf.items.single.infoHash, 'abcdef0123456789abcdef0123456789abcdef01');
    });

    test('磁链放在 guid 里、大小写成「1.2 GiB」、没有 enclosure 类型也当种子地址', () {
      final feed = parser.parse('''<rss><channel><title>t</title>
<item><title>X - 01</title><guid>magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567</guid><size>1.5 GiB</size></item>
<item><title>Y - 02</title><enclosure url="https://example.com/a?id=1"/><link>https://example.com/view/1</link></item>
</channel></rss>''');
      expect(feed.items[0].magnet, isNotNull);
      expect(feed.items[0].size, 1610612736);
      expect(feed.items[1].torrentUrl, 'https://example.com/a?id=1');
      expect(feed.items[1].link, 'https://example.com/view/1');
    });

    test('时间：RFC 822 带时区 / GMT / 两位年份，ISO 8601；认不出时 null', () {
      expect(moParseFeedDate('Sat, 14 Nov 2026 20:00:00 +0800'), DateTime.utc(2026, 11, 14, 12));
      expect(moParseFeedDate('Sat, 14 Nov 2026 12:00:00 GMT'), DateTime.utc(2026, 11, 14, 12));
      expect(moParseFeedDate('14 Nov 26 12:00 -0500'), DateTime.utc(2026, 11, 14, 17));
      expect(moParseFeedDate('2026-11-14T12:00:00Z'), DateTime.utc(2026, 11, 14, 12));
      expect(moParseFeedDate('昨天'), isNull);
      expect(moParseHumanSize('700MB'), 734003200);
      expect(moParseHumanSize('1,024 KB'), 1048576);
      expect(moParseHumanSize('很大'), isNull);
    });

    test('不是 XML、不是订阅源：抛 MoFeedFormatException', () {
      expect(() => parser.parse('not xml at all <'), throwsA(isA<MoFeedFormatException>()));
      expect(() => parser.parse('<html><body/></html>'), throwsA(isA<MoFeedFormatException>()));
    });

    test('核实文档里的几种写法：base32 磁链、种子地址里的 hash、占位大小、带默认命名空间的 <torrent>、没转义的地址', () {
      final feed = parser.parse('''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel><title>t</title>
<item><title>[A] Show - 01 [1080p]</title><link>https://site-a.example.com/view/1</link>
  <enclosure url="magnet:?xt=urn:btih:MFRGGZDFMZTWQ2LKNNWG23TPOBYXE43U&amp;dn=&amp;tr=udp%3A%2F%2Ftracker.example.com" length="1" type="application/x-bittorrent"/>
  <pubDate>Sun, 15 Nov 2026 03:50:49 +0800</pubDate></item>
<item><guid isPermaLink="false">[B] Show - 02 [1080p]</guid><link>https://site-b.example.com/Home/Episode/0123456789abcdef0123456789abcdef01234567</link>
  <title>[B] Show - 02 [1080p]</title>
  <torrent xmlns="https://mikanani.me/0.1/"><link>https://site-b.example.com/Home/Episode/0123456789abcdef0123456789abcdef01234567</link>
    <contentLength>512648800</contentLength><pubDate>2026-11-15T03:50:00.725152</pubDate></torrent>
  <enclosure type="application/x-bittorrent" length="512648800" url="https://site-b.example.com/Download/20261115/0123456789abcdef0123456789abcdef01234567.torrent"/></item>
<item><title>[C] Show - 03</title><link>https://site-c.example.com/torrent/abc</link>
  <enclosure url="https://site-c.example.com/download/torrent/abc/[组] 标题 - 03 [1080p].torrent" length="0" type="application/x-bittorrent"/>
  <pubDate>坏掉的时间</pubDate></item>
<item><title>[D] Show - 04</title><enclosure url="http://bt.example.com/?r=down&amp;hash=FEDCBA9876543210FEDCBA9876543210FEDCBA98"/></item>
</channel></rss>''');
      final a = feed.items[0];
      expect(a.infoHash, '6162636465666768696a6b6c6d6e6f7071727374');
      expect(a.size, isNull);
      expect(a.magnet, isNotNull);
      final b = feed.items[1];
      expect(b.infoHash, '0123456789abcdef0123456789abcdef01234567');
      expect(b.size, 512648800);
      expect(b.published, DateTime.utc(2026, 11, 14, 19, 50, 0, 725, 152));
      expect(b.link, contains('/Home/Episode/'));
      final c = feed.items[2];
      expect(c.size, isNull);
      expect(c.published, isNull);
      expect(c.torrentUrl, contains('%5B%E7%BB%84%5D%20%E6%A0%87%E9%A2%98%20-%2003%20%5B1080p%5D.torrent'));
      expect(c.torrentUrl, isNot(contains(' ')));
      final d = feed.items[3];
      expect(d.infoHash, 'fedcba9876543210fedcba9876543210fedcba98');
      // hex 和 base32 两种写法的同一个种子去重键一样。
      expect(const MoFeedItem(title: 'x', infoHash: '6162636465666768696a6b6c6d6e6f7071727374').keyHash, a.keyHash);
      expect(moNormalizeInfoHash('MFRGGZDFMZTWQ2LKNNWG23TPOBYXE43U'), a.infoHash);
      expect(moNormalizeInfoHash('not a hash'), isNull);
    });

    test('去重键：有 infohash 用它，否则用 guid；只存哈希', () {
      const a = MoFeedItem(title: 'a', infoHash: 'abc', guid: 'g1');
      const b = MoFeedItem(title: 'b', infoHash: 'abc', guid: 'g2');
      const c = MoFeedItem(title: 'a', guid: 'g1', torrentUrl: 'https://example.com/x?key=secret');
      expect(a.keyHash, b.keyHash);
      expect(c.keyHash, isNot(a.keyHash));
      expect(c.keyHash, isNot(contains('secret')));
      expect(c.keyHash, hasLength(40));
    });
  });

  group('按作品分组', () {
    test('同一部作品不同字幕组归一组，组内按集号从大到小，认不出作品名的放最后', () {
      final items = const MoFeedParser().parse(FakeRss().rss(FakeRss.sampleItems())).items;
      final groups = moGroupFeedItems([...items, const MoFeedItem(title: '[]')]);
      expect(groups.first.title, 'Kusuriya no Hitorigoto');
      expect(groups.first.entries.map((e) => e.episode), [54, 54, 53, 52]);
      expect(groups.first.entries.map((e) => e.group).toSet(), {'Group', 'Other'});
      expect(groups.first.entries.first.resolution, '1080p');
      expect(groups[1].title, 'Frieren');
      expect(groups.where((g) => g.title == null), hasLength(lessThanOrEqualTo(1)));
      if (groups.last.title == null) expect(groups.indexOf(groups.last), groups.length - 1);
    });
  });

  group('拉取', () {
    late FakeRss fake;
    setUp(() async {
      fake = FakeRss(slowDelay: const Duration(seconds: 2));
      await fake.start();
    });
    tearDown(() => fake.close());

    test('只发这个地址；User-Agent 是 Moduo；ETag 对上了回 304', () async {
      final c = MoFeedClient();
      final first = await c.fetch(fake.url('/rss'));
      expect(first.notModified, isFalse);
      expect(first.etag, fake.etag);
      expect(fake.requests.single.headers['user-agent'], 'Moduo');
      final second = await c.fetch(fake.url('/rss'), etag: first.etag);
      expect(second.notModified, isTrue);
      expect(fake.requests.last.headers['if-none-match'], first.etag);
    });

    test('出错的种类：密钥不对 403、503、超时、太大、连不上、不是 http 地址', () async {
      final c = MoFeedClient(timeout: const Duration(milliseconds: 500));
      Future<MoFeedException> err(Future<void> f) async {
        try {
          await f;
        } on MoFeedException catch (e) {
          return e;
        }
        fail('应该出错');
      }

      expect((await err(c.fetch(fake.url('/rss', withKey: false)))).status, 403);
      expect((await err(c.fetch(fake.url('/error', withKey: false)))).status, 503);
      expect((await err(c.fetch(fake.url('/slow', withKey: false)))).kind, MoFeedErrorKind.timeout);
      expect((await err(c.fetch(fake.url('/big', withKey: false)))).kind, MoFeedErrorKind.tooLarge);
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      // Windows 上连一个没人听的端口要重试两秒左右才报拒绝，这一条用长一点的超时。
      expect((await err(MoFeedClient(timeout: const Duration(seconds: 10)).fetch(Uri.parse('http://127.0.0.1:$port/rss')))).kind,
          MoFeedErrorKind.unreachable);
      expect((await err(c.fetch(Uri.parse('ftp://example.com/rss')))).kind, MoFeedErrorKind.badUrl);
      // 异常的文字里没有地址。
      expect('${await err(c.fetch(fake.url('/rss', withKey: false)))}', isNot(contains('127.0.0.1')));
    });

    test('退避：30 分、1 小时、2 小时、4 小时，最长 6 小时', () {
      expect(MoFeedClient.backoff(0), Duration.zero);
      expect(MoFeedClient.backoff(1), const Duration(minutes: 30));
      expect(MoFeedClient.backoff(2), const Duration(hours: 1));
      expect(MoFeedClient.backoff(3), const Duration(hours: 2));
      expect(MoFeedClient.backoff(4), const Duration(hours: 4));
      expect(MoFeedClient.backoff(5), const Duration(hours: 6));
      expect(MoFeedClient.backoff(9), const Duration(hours: 6));
    });
  });

  group('订阅源', () {
    late FakeRss fake;
    late MoFeedStore store;
    late MoSecretStore secrets;
    late MoFeeds feeds;
    late DateTime now;
    final logs = <String>[];
    DebugPrintCallback? oldPrint;

    setUp(() async {
      fake = FakeRss(slowDelay: const Duration(seconds: 2));
      await fake.start();
      store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      secrets = MoSecretStore.memory();
      now = DateTime(2026, 11, 14, 12);
      feeds = MoFeeds(
        secrets: secrets,
        store: () async => store,
        client: MoFeedClient(timeout: const Duration(milliseconds: 800)),
        clock: () => now,
      );
      logs.clear();
      oldPrint = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    });
    tearDown(() async {
      debugPrint = oldPrint!;
      await store.db.close();
      await fake.close();
    });

    test('添加：拉到了才保存；地址只在凭据存储里，数据库只有主机名；重复的不加', () async {
      final url = fake.url('/rss').toString();
      final f = await feeds.add(url);
      expect(f.host, '127.0.0.1');
      expect(f.label, '示例订阅源');
      expect(f.itemCount, 7);
      expect(await secrets.read(f.secretKey), url);
      final rows = await store.db.query('feeds');
      expect(rows, hasLength(1));
      expect(rows.single.values.join('|'), isNot(contains(fake.key)));
      expect(rows.single.values.join('|'), isNot(contains('/rss')));
      expect(feeds.view(f.id)!.groups.first.title, 'Kusuriya no Hitorigoto');
      await expectLater(feeds.add(url), throwsA(isA<MoFeedDuplicate>()));

      // 拉不到、不是订阅源：都不保存。
      await expectLater(feeds.add(fake.url('/error', withKey: false).toString()),
          throwsA(isA<MoFeedException>().having((e) => e.status, 'status', 503)));
      await expectLater(feeds.add(fake.url('/html', withKey: false).toString()),
          throwsA(isA<MoFeedException>().having((e) => e.kind, 'kind', MoFeedErrorKind.notFeed)));
      await expectLater(feeds.add('not a url'), throwsA(isA<MoFeedException>()));
      expect(await store.feeds(), hasLength(1));
    });

    test('正在拉时又要拉：等正在拉的那一次，不另发请求', () async {
      final f = await feeds.add(fake.url('/rss').toString());
      final again = MoFeeds(secrets: secrets, store: () async => store, clock: () => now);
      await again.load();
      final before = fake.requests.length;
      await Future.wait([again.refresh(f.id), again.refresh(f.id).then((_) => expect(again.view(f.id)!.items, isNotNull))]);
      expect(fake.requests.length, before + 1);
    });

    test('刷新：没变时走 304 保留条目；出错时留着上次的条目，记下原因和次数；成功后清零', () async {
      final f = await feeds.add(fake.url('/rss').toString());
      now = now.add(const Duration(minutes: 5));
      await feeds.refresh(f.id);
      expect(fake.requests.last.headers['if-none-match'], fake.etag);
      expect(feeds.view(f.id)!.items, hasLength(7));

      fake.failWith = 503;
      // 最短间隔：拉成功后 5 分钟内点了也不拉。
      now = now.add(const Duration(minutes: 4));
      final before = fake.requests.length;
      await feeds.refresh(f.id);
      expect(fake.requests.length, before);
      expect(feeds.refreshAvailableAt(feeds.view(f.id)!.feed), DateTime(2026, 11, 14, 12, 10));
      now = now.add(const Duration(minutes: 1));
      await feeds.refresh(f.id);
      var v = feeds.view(f.id)!;
      expect(v.items, hasLength(7));
      expect(v.feed.lastError, 'http:503');
      expect(v.feed.failures, 1);
      expect(v.feed.lastOk, DateTime(2026, 11, 14, 12, 5));
      // 失败之后的「重试」不受间隔限制。
      await feeds.refresh(f.id);
      expect(feeds.view(f.id)!.feed.failures, 2);
      // 对方回 429：要等满间隔。
      fake.failWith = 429;
      await feeds.refresh(f.id);
      expect(feeds.view(f.id)!.feed.lastError, 'http:429');
      expect(feeds.refreshAvailableAt(feeds.view(f.id)!.feed), isNotNull);
      final n429 = fake.requests.length;
      await feeds.refresh(f.id);
      expect(fake.requests.length, n429);

      fake.failWith = null;
      fake.items = fake.items.take(3).toList();
      now = now.add(const Duration(minutes: 5));
      await feeds.refresh(f.id);
      v = feeds.view(f.id)!;
      expect(v.items, hasLength(3));
      expect(v.feed.failures, 0);
      expect(v.feed.lastError, isNull);
      expect(v.feed.itemCount, 3);
      // 重新打开（这次运行里没有条目）时不带条件请求。
      final again = MoFeeds(secrets: secrets, store: () async => store, clock: () => now);
      await again.load();
      await again.refresh(f.id);
      expect(fake.requests.last.headers['if-none-match'], isNull);
      expect(again.view(f.id)!.items, hasLength(3));
    });

    test('删除：打删除标记、删掉凭据存储里的地址', () async {
      final f = await feeds.add(fake.url('/atom').toString());
      await feeds.remove(f.id);
      expect(feeds.feeds, isEmpty);
      expect(await secrets.read(f.secretKey), isNull);
      final all = await store.feeds(includeDeleted: true);
      expect(all.single.deleted, isTrue);
      expect(await store.feeds(), isEmpty);
    });

    test('日志里没有地址和密钥', () async {
      final f = await feeds.add(fake.url('/rss').toString());
      fake.failWith = 500;
      now = now.add(const Duration(minutes: 6));
      await feeds.refresh(f.id);
      expect(logs.join('\n'), isNot(contains(fake.key)));
      expect(logs.join('\n'), isNot(contains('127.0.0.1')));
      expect(logs.join('\n'), contains(f.id));
    });

    test('对方要求等的（Retry-After）：自动拉取照着等，重新打开也照着等；手动刷新照旧，拉成了就不用等了', () async {
      final f = await feeds.add(fake.url('/rss').toString());
      final other = await feeds.add(fake.url('/atom').toString());
      MoFeed now_(MoFeeds m, MoFeed x) => m.view(x.id)!.feed;
      expect((feeds.canAutoFetch(now_(feeds, f)), feeds.serverHold(now_(feeds, f))), (true, null));
      now = now.add(const Duration(minutes: 6));
      fake
        ..failWith = 429
        ..retryAfter = '7200';
      await feeds.refresh(f.id);
      final until = now.add(const Duration(hours: 2));
      expect((feeds.canAutoFetch(now_(feeds, f)), feeds.serverHold(now_(feeds, f))), (false, until));
      expect(feeds.canAutoFetch(now_(feeds, other)), isFalse, reason: '同一个站的一起等');

      final again = MoFeeds(secrets: secrets, store: () async => store, clock: () => now);
      await again.load();
      expect(again.serverHold(now_(again, f))!.isAtSameMomentAs(until), isTrue);

      // 用户自己点的刷新照旧按 5 分钟；对方好了就不用再等。
      now = now.add(const Duration(minutes: 5));
      fake.failWith = null;
      await feeds.refresh(f.id);
      expect(now_(feeds, f).lastError, isNull);
      expect((feeds.canAutoFetch(now_(feeds, f)), feeds.canAutoFetch(now_(feeds, other))), (true, true));
      await again.load();
      expect(again.serverHold(now_(again, f)), isNull);

      fake
        ..failWith = 503
        ..retryAfter = '600';
      now = now.add(const Duration(minutes: 6));
      await feeds.refresh(f.id);
      expect(feeds.canAutoFetch(now_(feeds, f)), isFalse);
      now = now.add(const Duration(minutes: 10));
      expect(feeds.canAutoFetch(now_(feeds, f)), isTrue);
    });

    test('Retry-After：秒数或者时间；写得离谱的最多等一天', () {
      final at = DateTime.utc(2026, 11, 14, 12);
      Duration? of(String? s) => MoFeedClient.retryAfterOf(s, now: at);
      expect(of('120'), const Duration(minutes: 2));
      expect(of(' 3600 '), const Duration(hours: 1));
      expect(of('Sat, 14 Nov 2026 14:30:00 GMT'), const Duration(hours: 2, minutes: 30));
      expect(of('99999999999'), const Duration(days: 1));
      expect(of('Sat, 14 Nov 2099 14:30:00 GMT'), const Duration(days: 1));
      for (final s in [null, '', '0', '-5', '一会儿', 'Sat, 14 Nov 2026 11:00:00 GMT']) {
        expect(of(s), isNull, reason: '$s');
      }
    });
  });
}
