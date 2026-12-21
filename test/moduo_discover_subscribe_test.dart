import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 从番剧页订阅（站点订阅源、按订阅源认、同一部番去重）。只用页面样本和假服务。
String _f(String name) => File('test/fixtures/mikan/$name').readAsStringSync();

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  bool online = true;
  List<MoQbitTorrent> list = const [];
  @override
  MoDownloadsConnection get connection => online ? MoDownloadsConnection.connected : MoDownloadsConnection.unreachable;
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => const {};
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
}

List<MoFeedEntry> _entries(String rss) => [for (final g in moGroupFeedItems(const MoFeedParser().parse(rss).items)) ...g.entries];

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 11, 15, 12);

  group('按订阅源认', () {
    test('站点订阅源里的条目都算：不比作品名和字幕组；集数、简繁照旧从标题里取，按版本偏好挑', () {
      final entries = _entries(_f('rss-4061-382.xml'));
      final rule = MoRule(
        id: 'r',
        followId: 'f',
        aliases: const ['完全不一样的名字'],
        groups: const ['别的组'],
        versionPrefs: const MoVersionPrefs(script: MoScript.chs),
        feedScoped: true,
        createdAt: now,
        updatedAt: now,
      );
      final checks = moEvaluateRule(rule, entries);
      final adds = [for (final c in checks) if (c.willAdd) c.entry];
      expect(adds, isNotEmpty);
      expect(adds.map((e) => e.episode).toSet().length, adds.length, reason: '每集只加一条');
      expect(adds.every((e) => e.item.title.contains('简日')), isTrue, reason: '同一集有简、繁两个版本，按偏好挑简体');
      expect(checks.where((c) => c.skip == MoSkipReason.notMatching && c.detail == 'group'), isEmpty);

      // 同一条规则不按订阅源认：作品名对不上，一条都不看。
      final plain = MoRule(id: 'r', followId: 'f', aliases: const ['完全不一样的名字'], createdAt: now, updatedAt: now);
      expect(moEvaluateRule(plain, entries), isEmpty);
    });

    test('规则和订阅源的新字段存得进去、读得回来；粘贴的订阅源和普通规则不写新列', () {
      final rule = MoRule(id: 'r', followId: 'f', feedScoped: true, createdAt: now, updatedAt: now);
      expect(MoRule.fromRow(rule.toRow()).feedScoped, isTrue);
      expect(MoRule(id: 'r', followId: 'f', createdAt: now, updatedAt: now).toRow().containsKey('feed_scoped'), isFalse);
      final feed = MoFeed(
          id: 'x', host: 'h', secretKey: 'k', origin: 'site:mikan', siteKey: 'mikan:1:2', siteName: '喵萌奶茶屋', createdAt: now, updatedAt: now);
      final back = MoFeed.fromRow(feed.toRow());
      expect((back.siteKey, back.siteName, back.isSite), ('mikan:1:2', '喵萌奶茶屋', true));
      final pasted = MoFeed(id: 'y', host: 'h', secretKey: 'k', createdAt: now, updatedAt: now).toRow();
      expect(pasted.containsKey('site_key') || pasted.containsKey('site_name'), isFalse);
    });
  });

  group('同一部番去重（判断）', () {
    MoFeedEntry e(String title, {int minutes = 0}) {
      final it = MoFeedItem(title: title, magnet: 'magnet:?xt=urn:btih:${(title.hashCode.abs().toString() * 8).substring(0, 40)}',
          published: now.subtract(Duration(minutes: minutes)));
      return MoFeedEntry(item: it, release: _entries('<rss><channel><item><title>$title</title></item></channel></rss>').single.release);
    }

    final rule = MoRule(id: 'b', followId: 'f', aliases: const ['Kusuriya no Hitorigoto'], createdAt: now, updatedAt: now);

    test('另一条订阅下过这一集：「另一条订阅已下载」，写明是哪一条；v2、媒体库已有、自己下过照旧', () {
      final list = [
        e('[B] Kusuriya no Hitorigoto - 05 [1080p]'),
        e('[B] Kusuriya no Hitorigoto - 05v2 [1080p]'),
        e('[B] Kusuriya no Hitorigoto - 04 [1080p]'),
        e('[B] Kusuriya no Hitorigoto - 03 [1080p]'),
        e('[B] Kusuriya no Hitorigoto - 06 [1080p]'),
      ];
      final checks = moEvaluateRule(rule, list,
          otherEpisodes: {5.0: 'a', 4.0: 'a', 3.0: 'a'}, addedEpisodes: {4.0}, libraryEpisodes: {3.0});
      String? why(String t) => checks.firstWhere((c) => c.entry.item.title.contains(t)).skip?.name;
      expect(why('- 05 '), 'otherSubscription');
      expect(checks.firstWhere((c) => c.entry.item.title.contains('- 05 ')).detail, 'a');
      expect(why('05v2'), 'v2');
      expect(why('- 04 '), 'otherVersion', reason: '自己也下过：照旧写已有其他版本');
      expect(why('- 03 '), 'inLibrary');
      expect(why('- 06 '), isNull, reason: '别的集照常下');
    });
  });

  group('数据库', () {
    test('从 4 升到 5：订阅源加 site_key、site_name，规则加 feed_scoped；旧数据不动，旧订阅源都算粘贴的', () async {
      final dir = await Directory.systemTemp.createTemp('mo_sub_mig5');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/subscriptions.db';
      final v4 = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: 4, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 4)));
      final cols = {for (final r in await v4.rawQuery('PRAGMA table_info(feeds)')) r['name']};
      expect(cols, isNot(contains('site_key')));
      await v4.insert('feeds', MoFeed(id: 'old', host: 'rss.example.test', secretKey: 'k', label: '旧的', createdAt: now, updatedAt: now).toRow());
      await v4.insert('rules', {'id': 'r1', 'follow_id': 'f1', 'feed_ids': '["old"]', 'aliases': '["A"]', 'groups': '["G"]', 'created_at': 0, 'updated_at': 0});
      await v4.close();
      final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
      final feed = (await store.feeds()).single;
      expect((feed.id, feed.label, feed.siteKey, feed.siteName, feed.isSite), ('old', '旧的', null, '', false));
      final rule = MoRule.fromRow((await store.db.query('rules')).single);
      expect(rule.feedScoped, isFalse);
      expect(rule.groups, ['G']);
      expect(rule.feedIds, ['old']);
      await store.db.close();
    });
  });

  test('数据库从 7 升到 8：一部番订了两条的，上限加起来；到了自己那条上限停下的接着下；别的都不动', () async {
    final dir = await Directory.systemTemp.createTemp('mo_sub_mig8');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/subscriptions.db';
    final v7 = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 7, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 7)));
    Future<void> follow(String id, int? subject) => v7.insert('follows', {'id': id, 'subject_id': subject, 'title': id, 'created_at': 0, 'updated_at': 0});
    Future<void> rule(String id, String follow, {int cap = 30, int added = 0, bool auto = true, String? paused, bool deleted = false, int at = 0}) => v7.insert('rules', {
          'id': id,
          'follow_id': follow,
          'total_cap': cap,
          'added_count': added,
          'auto': auto ? 1 : 0,
          'auto_since': 5,
          'paused_reason': paused,
          'created_at': at,
          'updated_at': 0,
          'deleted': deleted ? 1 : 0,
        });
    for (final (id, s) in [('a', 1), ('b', 2), ('c', 3), ('d', null), ('e', 4)]) {
      await follow(id, s);
    }
    // 20 + 15 条：不加上限的话一更新就超过 30。取消了的不算。
    await rule('a1', 'a', added: 20, at: 1);
    await rule('a2', 'a', added: 15, at: 2);
    await rule('a3', 'a', cap: 99, added: 9, deleted: true, at: 3);
    // 一条到了上限停下、一条自己关了、一条匹配错了停下。
    await rule('b1', 'b', added: 30, auto: false, paused: 'cap', at: 1);
    await rule('b2', 'b', cap: 12, added: 2, auto: false, at: 2);
    await rule('b3', 'b', added: 1, auto: false, paused: 'otherWork:潮汐图书馆', at: 3);
    // 两条都到了：还是停着。只订了一条的、没认出是哪部番的：照旧。
    await rule('c1', 'c', cap: 5, added: 5, auto: false, paused: 'cap', at: 1);
    await rule('c2', 'c', cap: 5, added: 5, auto: false, paused: 'cap', at: 2);
    await rule('d1', 'd', cap: 5, added: 5, auto: false, paused: 'cap');
    await rule('e1', 'e', cap: 7, added: 7, auto: false, paused: 'cap');
    await v7.close();

    final before = DateTime.now().millisecondsSinceEpoch;
    final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    final rows = {for (final r in await store.db.query('rules')) r['id']! as String: r};
    (Object?, Object?, Object?, Object?) look(String id) => (rows[id]!['total_cap'], rows[id]!['added_count'], rows[id]!['auto'], rows[id]!['paused_reason']);
    expect(look('a1'), (60, 20, 1, null));
    expect(look('a2'), (60, 15, 1, null));
    expect(look('a3'), (99, 9, 1, null));
    expect(look('b1'), (72, 30, 1, null));
    expect(rows['b1']!['auto_since'] as int, greaterThanOrEqualTo(before), reason: '停着的时候出的不自动补');
    expect(look('b2'), (72, 2, 0, null));
    expect(look('b3'), (72, 1, 0, 'otherWork:潮汐图书馆'));
    expect(look('c1'), (10, 5, 0, 'cap'));
    expect(look('d1'), (5, 5, 0, 'cap'));
    expect(look('e1'), (7, 7, 0, 'cap'));
    expect((rows['a1']!['auto_since'], rows['a2']!['auto_since']), (5, 5));
    expect(File('$path.v7.bak').existsSync(), isTrue);
    await store.db.close();

    // 退回旧版用过一阵（旧版把版本号写回自己的），再升上来：上限不再加一遍。
    final old = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 6, onDowngrade: (_, __, ___) async {}));
    expect(await old.getVersion(), 6);
    await old.close();
    final again = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    expect(await again.db.getVersion(), MoFeedStore.version);
    expect({for (final r in await again.db.query('rules')) r['id']: r['total_cap']}, {for (final r in rows.values) r['id']: r['total_cap']});
    await again.db.close();
  });

  test('新建的库退回旧版再升上来：订了两个组的，上限也不会翻倍', () async {
    final dir = await Directory.systemTemp.createTemp('mo_sub_mig8b');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/subscriptions.db';
    final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    await store.db.insert('follows', {'id': 'a', 'subject_id': 1, 'title': 'a', 'created_at': 0, 'updated_at': 0});
    for (final id in ['a1', 'a2']) {
      await store.db.insert('rules', {'id': id, 'follow_id': 'a', 'total_cap': 30, 'created_at': 0, 'updated_at': 0});
    }
    await store.db.setVersion(6);
    await store.db.close();
    final again = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    expect([for (final r in await again.db.query('rules')) r['total_cap']], [30, 30]);
    await again.db.close();
  });

  group('站点订阅源和蜜柑的闸门', () {
    late Directory dir;
    late MoFeedStore store;
    late List<Uri> requests;
    late int status;
    late String body;
    late MoMikanClient mikan;
    late MoFeeds feeds;
    var t = now;

    setUp(() async {
      t = now;
      dir = await Directory.systemTemp.createTemp('mo_site_feed');
      store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
      requests = [];
      status = 200;
      body = _f('rss-4061-382.xml');
      final client = MockClient((r) async {
        requests.add(r.url);
        if (status != 200) return http.Response('', status);
        return http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'application/xml'});
      });
      mikan = MoMikanClient(client: () => client, host: () => 'mikan.example.test', clock: () => t, delay: (_) async {});
      feeds = MoFeeds(
        secrets: MoSecretStore.memory(),
        store: () async => store,
        client: MoFeedClient(client: client),
        clock: () => t,
        siteGate: MoMikanFeedGate(() async => mikan),
      );
      await feeds.load();
    });

    tearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });

    test('建站点订阅源：经过蜜柑的队列，地址换成设置里的域名；来源和字幕组名记下来，同一个组不重复建', () async {
      final f = await feeds.addSite('https://old.example.test/RSS/Bangumi?bangumiId=4061&subgroupid=382',
          origin: MoMikanFeedGate.origin, siteKey: 'mikan:4061:382', siteName: '喵萌奶茶屋');
      expect(requests.single.host, 'mikan.example.test');
      expect(mikan.requestsSent, 1);
      expect((f.origin, f.siteKey, f.siteName, f.isSite), ('site:mikan', 'mikan:4061:382', '喵萌奶茶屋', true));
      expect(feeds.view(f.id)!.items, isNotEmpty);
      final again = await feeds.addSite('https://mikan.example.test/RSS/Bangumi?bangumiId=4061&subgroupid=382',
          origin: MoMikanFeedGate.origin, siteKey: 'mikan:4061:382', siteName: '喵萌奶茶屋');
      expect(again.id, f.id);
      expect(requests, hasLength(1));
      expect(feeds.bySiteKey('mikan:4061:382')!.id, f.id);
      // 数据库里没有地址。
      expect(jsonEncode((await store.db.query('feeds')).single), isNot(contains('RSS/Bangumi')));
    });

    test('蜜柑回 503：进冷却；冷却里不拉、不算失败，手动刷新写到冷却结束；自动拉取也等', () async {
      final f = await feeds.addSite('https://mikan.example.test/RSS/Bangumi?bangumiId=4061&subgroupid=382',
          origin: MoMikanFeedGate.origin, siteKey: 'mikan:4061:382', siteName: '喵萌奶茶屋');
      t = t.add(const Duration(minutes: 31));
      status = 503;
      await feeds.refresh(f.id);
      expect(requests, hasLength(2));
      final failed = feeds.view(f.id)!.feed;
      expect((failed.failures, failed.lastError), (1, 'http:503'));
      expect(mikan.coolingUntil, isNotNull);
      status = 200;
      t = t.add(const Duration(seconds: 10));
      await feeds.refresh(f.id);
      expect(requests, hasLength(2), reason: '冷却里不发');
      expect(feeds.view(f.id)!.feed.failures, 1, reason: '冷却不算一次失败');
      expect(feeds.canAutoFetch(feeds.view(f.id)!.feed), isFalse);
      expect(feeds.refreshAvailableAt(feeds.view(f.id)!.feed), mikan.coolingUntil);
    });

    Future<MoFeed> site([String key = '4061:382']) => feeds.addSite('https://mikan.example.test/RSS/Bangumi?bangumiId=4061&subgroupid=382',
        origin: MoMikanFeedGate.origin, siteKey: 'mikan:$key', siteName: '喵萌奶茶屋');
    MoFeeds reopen() => MoFeeds(
        secrets: feeds.secrets, store: () async => store, client: feeds.client, clock: () => t, siteGate: MoMikanFeedGate(() async => mikan));
    Future<List<Map<String, Object?>>> rows() => store.db.query('feed_cache');

    test('条目存一份在本机：重新打开先用它，不联网；拉到新的整份换掉，没变的留着；订阅源删了一起删', () async {
      final f = await site();
      final items = feeds.view(f.id)!.items!;
      expect(items, hasLength(17));
      final again = reopen();
      await again.load();
      expect(requests, hasLength(1));
      expect(again.triedThisRun(f.id), isFalse);
      final kept = again.view(f.id)!.items!;
      expect([for (final i in kept) i.toJson()], [for (final i in items) i.toJson()]);
      expect([for (final i in kept) (i.keyHash, i.published, i.published!.isUtc, i.downloadUrl)],
          [for (final i in items) (i.keyHash, i.published, i.published!.isUtc, i.downloadUrl)]);

      // 对方说没变：留着，再打开还在。
      t = t.add(const Duration(hours: 1));
      status = 304;
      await again.refresh(f.id);
      expect((requests.length, again.view(f.id)!.items!.length, again.view(f.id)!.feed.failures), (2, 17, 0));
      expect(again.triedThisRun(f.id), isTrue);
      // 拉到新的：整份换掉。没拉成的不动。
      status = 200;
      body = body.replaceFirst(RegExp(r'<item>.*?</item>', dotAll: true), '');
      t = t.add(const Duration(hours: 1));
      await again.refresh(f.id);
      status = 503;
      t = t.add(const Duration(hours: 1));
      await again.refresh(f.id);
      final third = reopen();
      await third.load();
      expect(third.view(f.id)!.items, hasLength(16));
      expect(await rows(), hasLength(1));

      await third.remove(f.id);
      expect(await rows(), isEmpty);
      final fourth = reopen();
      await fourth.load();
      expect(fourth.feeds, isEmpty);
    });

    test('条目每个订阅源只留最新的 200 条；读不出来的当没有，下次拉到就好；订阅源已经不在的，打开时清掉', () async {
      String item(int i) => '<item><title>[G] Show - ${i + 1} [1080p]</title><guid>g$i</guid>'
          '<pubDate>${t.subtract(Duration(days: i)).toUtc().toIso8601String()}</pubDate></item>';
      // 最新的放在中间，看是不是按发布时间挑的。
      final order = [for (var i = 150; i < 260; i++) i, for (var i = 0; i < 150; i++) i];
      body = '<?xml version="1.0"?><rss version="2.0"><channel><title>x</title>${order.map(item).join()}</channel></rss>';
      final f = await site();
      expect(feeds.view(f.id)!.items, hasLength(260));
      final again = reopen();
      await again.load();
      final kept = again.view(f.id)!.items!;
      expect({for (final i in kept) i.guid}, {for (var i = 0; i < MoFeeds.keptItems; i++) 'g$i'});

      await store.db.update('feed_cache', {'items': '[{"坏的'});
      await store.db.insert('feed_cache', {'feed_id': '没有的', 'items': '[]', 'saved_at': 0});
      final broken = reopen();
      await broken.load();
      expect(broken.view(f.id)!.items, isNull);
      expect([for (final r in await rows()) r['feed_id']], [f.id]);
      await broken.refresh(f.id);
      expect(broken.view(f.id)!.items, hasLength(260));
    });

    test('粘贴的订阅源的条目不存：里面的地址可能带私人密钥', () async {
      final f = await feeds.add('https://rss.example.test/feed?key=abc');
      t = t.add(const Duration(hours: 1));
      await feeds.refresh(f.id);
      expect(feeds.view(f.id)!.items, isNotEmpty);
      expect(await rows(), isEmpty);
      final again = reopen();
      await again.load();
      expect(again.view(f.id)!.items, isNull);
    });

    test('粘贴的订阅源不经过蜜柑的闸门', () async {
      await feeds.add('https://rss.example.test/feed?key=abc');
      expect(mikan.requestsSent, 0);
      expect(requests.single.host, 'rss.example.test');
    });
  });

  group('从番剧页订阅', () {
    late Directory dir;
    late MoFeedStore store;
    late MoFeeds feeds;
    late MoSubscriptions subs;
    late MoDiscoverVersions v;
    late _Dl dl;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mo_disc_sub');
      store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
      final client = MockClient((r) async {
        if (r.url.path == '/RSS/Bangumi') return http.Response.bytes(utf8.encode(_f('rss-4061-382.xml')), 200);
        if (r.url.path == '/Home/Bangumi/4061') return http.Response.bytes(utf8.encode(_f('bangumi-multi-4061.html')), 200);
        return http.Response('', 404);
      });
      final mikan = MoMikanClient(client: () => client, host: () => 'mikan.example.test', clock: () => now, delay: (_) async {});
      feeds = MoFeeds(
          secrets: MoSecretStore.memory(), store: () async => store, client: MoFeedClient(client: client), clock: () => now,
          siteGate: MoMikanFeedGate(() async => mikan));
      dl = _Dl();
      subs = MoSubscriptions(feeds: feeds, downloads: dl, store: () async => store, clock: () => now);
      await subs.load();
      v = MoDiscoverVersions(
        client: mikan,
        matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {537738: 4061}), cache: MoMemoryBangumiCache()),
        downloads: dl,
        subs: subs,
        feeds: feeds,
      );
    });

    tearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });

    const subject = MoBgmCatalogItem(id: 537738, name: 'Toaru Anbu', nameCn: '某暗部的少女共栖', eps: 12);

    test('建好站点订阅源、追番和规则：按订阅源认，字幕组、分辨率、版本偏好照那一行；自动下载默认关；同一个组只建一次', () async {
      final r = await v.versions(subject);
      final g = r.groups.firstWhere((g) => g.id == 382);
      final row = g.rows.firstWhere((x) => x.sig.script == MoScript.chs);
      expect(v.subscriptionFor(4061, 382), isNull);
      final sub = await v.subscribe(subject, 4061, g, row: row);
      expect(sub.follow.subjectId, 537738);
      expect(sub.follow.title, '某暗部的少女共栖');
      expect(sub.rule.feedScoped, isTrue);
      expect(sub.rule.groups, ['喵萌奶茶屋']);
      expect(sub.rule.resolutions, ['1080p']);
      expect(sub.rule.versionPrefs.script, MoScript.chs);
      expect((sub.rule.auto, sub.rule.totalCap, sub.rule.savePath), (false, 30, ''));
      final feed = feeds.view(sub.rule.feedIds.single)!.feed;
      expect((feed.origin, feed.siteKey, feed.siteName), ('site:mikan', 'mikan:4061:382', '喵萌奶茶屋'));
      expect(v.subscriptionFor(4061, 382)!.id, sub.id);
      expect((await v.subscribe(subject, 4061, g, row: row)).id, sub.id);
      expect(subs.subscriptions, hasLength(1));
      // 试运行：站点订阅源里的条目都算，按偏好每集挑简体。
      final checks = await subs.dryRun(sub);
      final adds = [for (final c in checks) if (c.willAdd) c.entry.item.title];
      expect(adds, isNotEmpty);
      expect(adds.every((t) => t.contains('简日')), isTrue);
    });

    test('框里打开自动下载：只下之后发布的（auto_since 记成现在）', () async {
      final r = await v.versions(subject);
      final g = r.groups.firstWhere((g) => g.id == 382);
      final sub = await v.subscribe(subject, 4061, g, row: g.rows.first, auto: true);
      expect((sub.rule.auto, sub.rule.autoSince), (true, now));
    });

    test('同一部番两条订阅：另一条加过的集写「另一条订阅已下载」；交给了 qBittorrent 但里面没有的不算', () async {
      final r = await v.versions(subject);
      final g = r.groups.firstWhere((g) => g.id == 382);
      final a = await v.subscribe(subject, 4061, g, row: g.rows.firstWhere((x) => x.sig.script == MoScript.chs));
      final b = await subs.create(title: '某暗部的少女共栖', subjectId: 537738, feedIds: a.rule.feedIds, aliases: const ['x'], feedScoped: true);
      expect(b.follow.id, a.follow.id, reason: '同一个条目复用那条追番');
      final entry = [for (final c in await subs.dryRun(a)) if (c.willAdd) c.entry].first;
      await store.db.insert('items', MoItemRecord.fromEntry(entry, a.rule.feedIds.single,
          state: 'added', reason: 'auto', ruleId: a.id, now: now, infoHash: 'a' * 40).toRow());
      final ctx = await subs.contextFor(subjectId: 537738, ruleId: b.id);
      expect(ctx.otherEpisodes, {entry.episode!: a.id});
      final checks = await subs.dryRun(b);
      final same = checks.where((c) => c.entry.episode == entry.episode && c.skip == MoSkipReason.otherSubscription);
      expect(same, isNotEmpty);
      expect(same.first.detail, a.id);
      // a 自己看：照旧是「已有其他版本 / 加过」，不写另一条订阅。
      expect((await subs.dryRun(a)).where((c) => c.skip == MoSkipReason.otherSubscription), isEmpty);

      // 加了 20 分钟还不在 qBittorrent 里（没加进去）：不挡别的订阅。
      final later = DateTime(2026, 11, 15, 12, 20);
      final subs2 = MoSubscriptions(feeds: feeds, downloads: dl, store: () async => store, clock: () => later);
      await subs2.load();
      expect((await subs2.contextFor(subjectId: 537738, ruleId: b.id)).otherEpisodes, isEmpty);
    });
  });
}
