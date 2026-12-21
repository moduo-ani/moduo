import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_new_episode_dots.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

MoFeedEntry _e(String title, {int hoursAgo = 0, String? hash, bool link = true}) => MoFeedEntry(
      item: MoFeedItem(
        title: title,
        guid: title,
        magnet: link ? 'magnet:?xt=urn:btih:${hash ?? FakeHash.of(title)}' : null,
        infoHash: hash ?? FakeHash.of(title),
        published: DateTime.utc(2026, 11, 14, 12).subtract(Duration(hours: hoursAgo)),
      ),
      release: MoWorkInfo.of(title, const []).release,
    );

abstract final class FakeHash {
  static String of(String s) => (s.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0') * 5).substring(0, 40);
}

final _now = DateTime(2026, 11, 14, 12);

MoRule _rule({List<String> groups = const ['Group'], List<String> res = const ['1080p']}) => MoRule(
      id: 'r1',
      followId: 'f1',
      feedIds: const ['feed-a'],
      aliases: const ['Kusuriya no Hitorigoto'],
      groups: groups,
      resolutions: res,
      createdAt: _now,
      updatedAt: _now,
    );

class _FakeDownloads extends MoDownloads {
  _FakeDownloads() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  final added = <String>[];
  List<MoQbitTorrent> list = const [];
  Set<double> library = const {};

  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => library;
  @override
  Future<String?> add({
    String? magnet,
    ({String name, List<int> bytes})? torrentFile,
    String? savePath,
    bool sequential = false,
    MoDownloadGuess? guess,
  }) async {
    added.add('$magnet|$savePath|${guess?.tags.join(',')}');
    final m = RegExp(r'btih:([0-9a-fA-F]{40})').firstMatch(magnet ?? '');
    return m?[1]?.toLowerCase();
  }
}

class _FakeFeeds extends MoFeeds {
  _FakeFeeds(this.views) : super(secrets: MoSecretStore.memory());
  List<MoFeedView> views;
  @override
  List<MoFeedView> get feeds => views;
  @override
  bool get loaded => true;
}

MoFeed _feed(String id) =>
    MoFeed(id: id, host: 'rss.example.com', secretKey: 'k-$id', createdAt: _now, updatedAt: _now, lastOk: _now, lastFetch: _now);

void main() {
  sqfliteFfiInit();

  group('试运行的判断', () {
    final entries = [
      _e('[Group] Kusuriya no Hitorigoto - 54 [1080p]', hoursAgo: 2),
      _e('[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁]', hoursAgo: 1), // 同一集后来的版本
      _e('[Other] Kusuriya no Hitorigoto - 54 [720p]', hoursAgo: 3),
      _e('[Group] Kusuriya no Hitorigoto - 53 [1080p]', hoursAgo: 100),
      _e('[Group] Kusuriya no Hitorigoto - 52 [1080p]', hoursAgo: 300),
      _e('[Group] Kusuriya no Hitorigoto - 52v2 [1080p]', hoursAgo: 200),
      _e('[Group] Kusuriya no Hitorigoto - 51 [1080p]', hoursAgo: 400, link: false),
      _e('[Group] Kusuriya no Hitorigoto - 01-12 [1080p]', hoursAgo: 500),
      _e('[Sub] Frieren - 30 [1080p]', hoursAgo: 5),
    ];

    test('先到先下、都没下过时要修正版、不合规则写哪一项、别的作品不列', () {
      final checks = moEvaluateRule(_rule(), entries);
      MoRuleCheck find(String title) => checks.firstWhere((c) => c.entry.item.title == title);
      expect(checks.any((c) => c.entry.item.title.contains('Frieren')), isFalse);
      expect(find('[Group] Kusuriya no Hitorigoto - 54 [1080p]').willAdd, isTrue);
      expect(find('[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁]').skip, MoSkipReason.otherVersion);
      final other = find('[Other] Kusuriya no Hitorigoto - 54 [720p]');
      expect(other.skip, MoSkipReason.notMatching);
      expect(other.detail, 'group');
      expect(find('[Group] Kusuriya no Hitorigoto - 53 [1080p]').willAdd, isTrue);
      expect(find('[Group] Kusuriya no Hitorigoto - 52v2 [1080p]').willAdd, isTrue);
      expect(find('[Group] Kusuriya no Hitorigoto - 52 [1080p]').skip, MoSkipReason.otherVersion);
      expect(find('[Group] Kusuriya no Hitorigoto - 51 [1080p]').skip, MoSkipReason.noLink);
      expect(find('[Group] Kusuriya no Hitorigoto - 01-12 [1080p]').detail, 'batch');
      // 按集号从大到小排。
      expect(checks.first.entry.episode, 54);
    });

    test('修正版：要版本号最高的；分辨率不同、版本对不上的不算；下过旧的就不换', () {
      List<MoRuleCheck> run(List<MoFeedEntry> list, {Set<double> added = const {}, MoRule? rule}) =>
          moEvaluateRule(rule ?? _rule(), list, addedEpisodes: added);
      String will(List<MoRuleCheck> checks) => checks.singleWhere((c) => c.willAdd).entry.item.title;
      final v1 = _e('[Group] Kusuriya no Hitorigoto - 55 [1080p][HEVC]', hoursAgo: 30);
      final v2 = _e('[Group] Kusuriya no Hitorigoto - 55v2 [1080p][HEVC]', hoursAgo: 20);
      final v3 = _e('[Group] Kusuriya no Hitorigoto - 55v3 [1080p][HEVC]', hoursAgo: 10);
      expect(will(run([v1, v2])), v2.item.title);
      expect(will(run([v3, v1, v2])), v3.item.title);
      expect(will(run([v2])), v2.item.title, reason: '只有修正版的照下');
      final out = run([v1, v2]).singleWhere((c) => c.willAdd);
      expect(out.outAt, v1.item.published, reason: '这一集是 v1 那时候出的');
      final any = _rule().copyWith(resolutions: const []);
      final small = _e('[Group] Kusuriya no Hitorigoto - 55v2 [720p][HEVC]', hoursAgo: 20);
      expect(will(run([v1, small], rule: any)), v1.item.title);
      expect([for (final c in run([v1, v2], added: {55})) c.skip], [MoSkipReason.v2, MoSkipReason.otherVersion]);
    });

    test('库里已有、qBittorrent 里已有这个种子或同一集、摩多加过的', () {
      final checks = moEvaluateRule(
        _rule(),
        entries,
        libraryEpisodes: {53},
        qbitHashes: {entries[4].item.infoHash!},
        qbitEpisodes: {54},
        addedKeys: {entries[5].item.keyHash},
      );
      MoRuleCheck find(String title) => checks.firstWhere((c) => c.entry.item.title == title);
      expect(find('[Group] Kusuriya no Hitorigoto - 53 [1080p]').skip, MoSkipReason.inLibrary);
      expect(find('[Group] Kusuriya no Hitorigoto - 52 [1080p]').skip, MoSkipReason.inQbit);
      expect(find('[Group] Kusuriya no Hitorigoto - 52v2 [1080p]').skip, MoSkipReason.alreadyAdded);
      expect(find('[Group] Kusuriya no Hitorigoto - 54 [1080p]').skip, MoSkipReason.otherVersion);
      expect(checks.where((c) => c.willAdd), isEmpty);
    });

    test('关键词：必须包含、排除；不限字幕组和分辨率时都算', () {
      final rule = MoRule(
        id: 'r',
        followId: 'f',
        aliases: const ['Kusuriya no Hitorigoto'],
        mustContain: const ['简繁'],
        mustNot: const ['720p'],
        createdAt: _now,
        updatedAt: _now,
      );
      final checks = moEvaluateRule(rule, entries.take(3).toList());
      expect(checks.where((c) => c.willAdd).single.entry.item.title, '[Group] Kusuriya no Hitorigoto - 54 [1080p][简繁]');
      expect(checks.map((c) => c.detail).whereType<String>(), containsAll(['mustContain:简繁', 'mustNot:720p']));
    });
  });

  group('订阅', () {
    late MoFeedStore store;
    late _FakeDownloads downloads;
    late MoSubscriptions subs;

    setUp(() async {
      store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      downloads = _FakeDownloads();
      final items = [
        for (final t in const [
          '[Group] Kusuriya no Hitorigoto - 54 [1080p]',
          '[Group] Kusuriya no Hitorigoto - 53 [1080p]',
          '[Other] Kusuriya no Hitorigoto - 54 [720p]',
        ])
          _e(t).item,
      ];
      subs = MoSubscriptions(
        feeds: _FakeFeeds([MoFeedView(feed: _feed('feed-a'), items: items)]),
        downloads: downloads,
        store: () async => store,
        clock: () => _now,
      );
    });
    tearDown(() => store.db.close());

    test('订阅加的任务下完入库：订阅的那部番冒红点；不是订阅加的、订阅没对上番的不冒', () async {
      SharedPreferences.setMockInitialValues({});
      final dots = MoNewEpisodeDots();
      final s2 = MoSubscriptions(feeds: subs.feeds, downloads: downloads, store: () async => store, clock: () => _now, dots: dots);
      final sub = await s2.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['feed-a'], aliases: const ['Kusuriya no Hitorigoto']);
      final noSubject = await s2.create(title: '没对上番', feedIds: const ['feed-a'], aliases: const ['Unknown Show']);
      Future<void> record(String hash, String? ruleId) => store.db.insert('items', {
            'feed_id': 'feed-a',
            'key_hash': 'k-$hash',
            'title': 't',
            'info_hash': hash,
            'rule_id': ruleId,
            'state': 'added',
            'seen_at': _now.millisecondsSinceEpoch,
          });
      await record('ABCDEF', sub.id);
      await record('nosubj', noSubject.id);
      MoQbitTorrent t(String hash) => MoQbitTorrent(hash: hash, name: 'n', state: 'stalledUP', progress: 1);
      // 和记录里的大小写不一样也认。
      await s2.noteImported(t('abcdef'));
      expect(dots.subjects, {568244});
      await s2.noteImported(t('nosubj'));
      await s2.noteImported(t('manual-add'));
      expect(dots.subjects, {568244}, reason: '订阅没对上番的、不是订阅加的（手动加的任务）不冒');
      // 存下来了：重开还在。
      final again = MoNewEpisodeDots();
      await again.load();
      expect(again.has(568244), isTrue);
    });

    test('订的组发过哪几集：只看组、不看规格，合集展开，取最早的那一天；一次都没取到过时不知道', () async {
      MoFeedItem at(String title, int day) => MoFeedItem(
          title: title, guid: title, magnet: 'magnet:?xt=urn:btih:${'ab' * 20}', published: DateTime(2026, 11, day));
      final items = [
        at('[Group] Kusuriya no Hitorigoto - 54 [720p]', 9),
        at('[Group] Kusuriya no Hitorigoto - 54 [1080p]', 8),
        at('[Group] Kusuriya no Hitorigoto [49-52 合集][1080p]', 5),
        at('[Other] Kusuriya no Hitorigoto - 55 [1080p]', 10),
        at('[Group] Another Show - 3 [1080p]', 10),
      ];
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('feed-a'))]);
      final s2 = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => store, clock: () => _now);
      final sub = await s2.create(
          title: '药屋少女的呢喃 第三季',
          subjectId: 568244,
          feedIds: const ['feed-a'],
          aliases: const ['Kusuriya no Hitorigoto'],
          groups: const ['Group'],
          resolutions: const ['1080p']);
      expect(s2.releasedOf(sub, null), isNull, reason: '还没取到过');
      feeds.views = [MoFeedView(feed: _feed('feed-a'), items: items)];
      final r = s2.releasedOf(sub, null)!;
      expect(r.first, {49: DateTime(2026, 11, 5), 50: DateTime(2026, 11, 5), 51: DateTime(2026, 11, 5), 52: DateTime(2026, 11, 5), 54: DateTime(2026, 11, 8)});
      expect(identical(s2.releasedOf(sub, null), r), isTrue, reason: '条目没变就不重算');
      feeds.views = [MoFeedView(feed: _feed('feed-a'), items: [...items, at('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 12)])];
      expect(s2.releasedOf(sub, null)!.first.keys, contains(55));
    });

    test('建订阅分两层：追番以条目为键，同一条目复用；规则只在本机；自动下载默认关', () async {
      final a = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['feed-a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      final b = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['feed-a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Other']);
      expect(a.follow.id, b.follow.id);
      expect(a.rule.auto, isFalse);
      expect(a.rule.totalCap, 30);
      expect(await store.db.query('follows'), hasLength(1));
      expect(await store.db.query('rules'), hasLength(2));
      expect(subs.forWork('kusuriya no  hitorigoto'), isNotNull);

      await subs.updateRule(a.rule.copyWith(resolutions: const ['1080p'], totalCap: 40));
      final again = MoSubscriptions(store: () async => store, feeds: subs.feeds, downloads: downloads);
      await again.load();
      expect(again.byId(a.id)!.rule.resolutions, ['1080p']);
      expect(again.byId(a.id)!.rule.totalCap, 40);

      // 订阅一部未标记的番，自动标成想看。
      expect((await store.db.query('follows')).single['collection'], 1);
      // 删一条：追番还有别的规则，留着；再删一条：追番有记录（想看），也留着——取消订阅不等于不追了。
      await subs.remove(a.id);
      expect((await store.db.query('follows', where: 'deleted = 0')), hasLength(1));
      await subs.remove(b.id);
      expect((await store.db.query('follows', where: 'deleted = 0')), hasLength(1));
      expect(await store.db.query('rules'), hasLength(2));
      // 没有任何记录的追番（状态改回未标记）随最后一条订阅一起打删除标记。
      final c = await subs.create(
          title: '另一部', subjectId: 100, feedIds: const ['feed-a'], aliases: const ['Another'], groups: const ['Group']);
      await subs.tracking.setCollection(100, 0);
      await subs.remove(c.id);
      expect((await store.db.query('follows', where: 'deleted = 0 AND subject_id = 100')), isEmpty);
    });

    test('试运行不加任务不写记录；手动勾选下载走 3a 的添加、带标签和保存位置、写记录、不存地址', () async {
      final sub = await subs.create(
        title: '药屋少女的呢喃 第三季',
        subjectId: 568244,
        feedIds: const ['feed-a'],
        aliases: const ['Kusuriya no Hitorigoto'],
        groups: const ['Group'],
        savePath: '/downloads/连载中.做种/',
      );
      downloads.library = {53};
      final checks = await subs.dryRun(sub);
      expect(checks.where((c) => c.willAdd).map((c) => c.entry.episode), [54]);
      expect(checks.firstWhere((c) => c.entry.episode == 53).skip, MoSkipReason.inLibrary);
      expect(downloads.added, isEmpty);
      expect(await subs.records(), isEmpty);

      final pick = checks.where((c) => c.willAdd).map((c) => c.entry).toList();
      expect(await subs.download(sub, pick), 1);
      expect(downloads.added.single, contains('|/downloads/连载中.做种/|moduo,bgm:568244,ep:54'));
      final recs = await subs.records(ruleId: sub.id);
      expect(recs.single.state, 'added');
      expect(recs.single.reason, 'manual');
      expect(recs.single.episode, 54);
      // 3c-3：累计上限只算自动下载加的，手动勾选的不算。
      expect(subs.byId(sub.id)!.rule.addedCount, 0);
      final row = (await store.db.query('items')).single;
      expect(row.values.join('|'), isNot(contains('magnet:')));
      // 再试运行：加过的那条写「摩多加过」。
      final after = await subs.dryRun(subs.byId(sub.id)!);
      expect(after.firstWhere((c) => c.entry.item.keyHash == pick.single.item.keyHash).skip, MoSkipReason.alreadyAdded);

      // 加完核实：记录里存了加进去的 infohash；qBittorrent 里出现以后记下确认时间，
      // 之后用户删了任务算「自己删的」，照旧算下过。
      final hash = recs.single.infoHash!;
      expect(hash, pick.single.item.infoHash);
      expect(subs.addedStateOf(recs.single), MoAddedState.pending);
      await subs.confirmAdded();
      expect((await subs.records(ruleId: sub.id)).single.confirmedAt, isNull);
      downloads.list = [MoQbitTorrent(hash: hash, name: 'x', state: 'downloading', dlspeed: 1)];
      await subs.confirmAdded();
      final confirmed = (await subs.records(ruleId: sub.id)).single;
      expect(confirmed.confirmedAt, isNotNull);
      expect(subs.addedStateOf(confirmed), MoAddedState.inQbit);
      downloads.list = const [];
      expect(subs.addedStateOf(confirmed), MoAddedState.removed);
      final again = await subs.dryRun(subs.byId(sub.id)!);
      expect(again.firstWhere((c) => c.entry.item.keyHash == pick.single.item.keyHash).skip, MoSkipReason.alreadyAdded);
    });
  });

  test('保存位置和默认保存位置在不在同一块盘：Windows 看盘符，别的看第一段目录，认不出时不算', () {
    expect(moDifferentDisk('D:/Anime/x', r'C:\Downloads'), isTrue);
    expect(moDifferentDisk(r'd:\a', 'D:/b'), isFalse);
    expect(moDifferentDisk('/volume2/anime', '/volume1/downloads'), isTrue);
    expect(moDifferentDisk('/downloads/a', '/downloads/'), isFalse);
    expect(moDifferentDisk('relative/path', '/downloads'), isFalse);
    expect(moSkipText(MoSkipReason.notMatching, 'mustNot:合集'), '不匹配：标题有「合集」');
    expect(moSkipText(MoSkipReason.v2), '修正版，不重复下载');
  });

  test('数据库从 3c-1（版本 1）升到 2：加三张表，feeds 里的数据不动', () async {
    final dir = await Directory.systemTemp.createTemp('mo_sub_mig');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/subscriptions.db';
    final v1 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 1)));
    await v1.insert('feeds', _feed('old').toRow());
    await v1.close();
    final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    expect((await store.feeds()).single.id, 'old');
    for (final t in ['follows', 'rules', 'items']) {
      expect(await store.db.query(t), isEmpty);
    }
    await store.db.close();
  });

  test('数据库从 3 升到 4：加 strict_versions；以前手动加的不算进自动下载的累计数', () async {
    final dir = await Directory.systemTemp.createTemp('mo_sub_mig4');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/subscriptions.db';
    final v3 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 3, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 3)));
    final cols = {for (final r in await v3.rawQuery('PRAGMA table_info(rules)')) r['name']};
    expect(cols, isNot(contains('strict_versions')));
    await v3.insert('rules', {
      'id': 'r1', 'follow_id': 'f1', 'feed_ids': '[]', 'aliases': '[]', 'added_count': 2,
      'created_at': 0, 'updated_at': 0,
    });
    await v3.close();
    final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    final row = (await store.db.query('rules')).single;
    expect((row['strict_versions'], row['added_count']), (0, 0));
    await store.db.close();
  });
}
