import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';
import '../tool/fake_rss/fake_rss.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';

/// 自动下载对着本机假订阅源和假 qBittorrent 跑，时钟和定时器都换成假的。
class _FakeTimer implements Timer {
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => 0;
}

/// 章节能换的下载（「集号超出这部番」要用；媒体库照旧不读）。
class _ChapterDownloads extends MoDownloads {
  _ChapterDownloads({super.settings, super.source, super.importer, super.store, super.clock});
  List<MoBgmEpisode>? chapters;

  /// 只有另一台摩多上有的章节。
  Set<int> onPeer = const {};

  /// 每加一条之前调：模拟加的时候用户在改订阅。
  Future<void> Function()? onAdd;

  @override
  Future<String?> add({
    String? magnet,
    ({String name, List<int> bytes})? torrentFile,
    String? savePath,
    bool sequential = false,
    MoDownloadGuess? guess,
  }) async {
    await onAdd?.call();
    return super.add(magnet: magnet, torrentFile: torrentFile, savePath: savePath, sequential: sequential, guess: guess);
  }

  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async =>
      (ids: peers ? onPeer : const <int>{}, chapters: chapters);
}

void main() {
  sqfliteFfiInit();

  late FakeRss rss;
  late FakeQbittorrent qb;
  late MoFeeds feeds;
  late MoDownloads downloads;
  late MoSubscriptions subs;
  late MoAutoDownloader auto;
  late MoFeedStore store;
  late Directory dir;
  final timers = <_FakeTimer>[];
  // 几个订阅源一起到点时中间隔的时间。
  final pauses = <Duration>[];
  // 订阅源里的条目是 2026-11-14 12:00（UTC）往前推的；时钟从 12:30 开始。
  var now = DateTime.utc(2026, 11, 14, 12, 30);

  FakeRssItem item(String title, int minutesAgo, {String? hash, bool dated = true}) => FakeRssItem(
        dated: dated,
        title: title,
        guid: title,
        hash: hash ?? (FakeRss.sha(title) * 3).substring(0, 40),
        size: 1288490188,
        published: DateTime.utc(2026, 11, 14, 12).subtract(Duration(minutes: minutesAgo)),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 11, 14, 12, 30);
    timers.clear();
    pauses.clear();
    dir = await Directory.systemTemp.createTemp('mo_autodl');
    store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
    rss = FakeRss();
    await rss.start();
    qb = FakeQbittorrent();
    await qb.start();
    final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
    await settings.saveConnection(url: qb.uri.toString(), username: 'admin', password: 'secret-pass');
    downloads = _ChapterDownloads(
      settings: settings,
      // 测试用手填地址的连接来源连假的 qBittorrent（界面上已没有这个入口）。
      source: MoManualQbitSource(settings),
      importer: MoDownloadsImport(settings: settings, store: () async => throw StateError('不该读媒体库')),
      store: () async => throw StateError('不读媒体库'),
      clock: () => now,
    );
    await downloads.load();
    feeds = MoFeeds(secrets: MoSecretStore.memory(), store: () async => store, client: MoFeedClient(), clock: () => now);
    await feeds.load();
    subs = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => store, clock: () => now);
    await subs.load();
    auto = MoAutoDownloader(
      subs: subs,
      feeds: feeds,
      downloads: downloads,
      settings: MoAutoSettings(),
      clock: () => now,
      timer: (every, tick) {
        final t = _FakeTimer();
        timers.add(t);
        return t;
      },
      pause: (d) async => pauses.add(d),
      random: Random(7).nextDouble,
    );
  });

  tearDown(() async {
    await auto.idle();
    auto.dispose();
    downloads.dispose();
    await rss.close();
    await qb.close();
    await store.db.close();
    await dir.delete(recursive: true);
  });

  /// 加订阅源、建一条订阅（只要 Group 的 1080p）。
  Future<MoSubscription> subscribe({String savePath = '', int totalCap = 30}) async {
    final f = await feeds.add(rss.url('/rss').toString());
    return subs.create(
      title: '药屋少女的呢喃',
      feedIds: [f.id],
      aliases: const ['Kusuriya no Hitorigoto'],
      groups: const ['Group'],
      resolutions: const ['1080p'],
      savePath: savePath,
      totalCap: totalCap,
    );
  }

  void expectNoStateChanges() {
    expect(qb.requests.where((r) => FakeQbittorrent.stateChangingPaths.contains(r.path)), isEmpty);
    expect(qb.preferenceWrites, isEmpty);
  }

  test('总开关关着：没有定时器，跑一轮也一条都不加；开着但没有订阅开自动下载：也没有定时器', () async {
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
    await auto.settings.save(enabled: false);
    final sub = await subscribe();
    await auto.attach();
    await auto.idle();
    expect(auto.hasTimer, isFalse);
    await subs.setAuto(sub, true);
    expect(auto.hasTimer, isFalse);
    await auto.runOnce();
    expect(qb.torrents, isEmpty);

    await auto.settings.save(enabled: true);
    expect(auto.hasTimer, isTrue);
    await auto.idle();
    await subs.setAuto(subs.byId(sub.id)!, false);
    expect(auto.hasTimer, isFalse);
    expect(timers.single.cancelled, isTrue);
  });

  test('修正版：只有修正版的照下，两版都在的只下修正版；打开以前就出了的旧集补了修正版也不下；下过的不换', () async {
    rss.items = [
      item('[Group] Kusuriya no Hitorigoto - 56v2 [1080p]', 5),
      item('[Group] Kusuriya no Hitorigoto - 55v2 [1080p]', 10),
      item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 20),
      item('[Group] Kusuriya no Hitorigoto - 54v2 [1080p]', 15),
      item('[Group] Kusuriya no Hitorigoto - 54 [1080p]', 24 * 60), // 打开之前
    ];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 14, 11);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    await auto.runOnce();
    const got = {'[Group] Kusuriya no Hitorigoto - 55v2 [1080p]', '[Group] Kusuriya no Hitorigoto - 56v2 [1080p]'};
    expect({for (final t in qb.torrents.values) t['name']}, got);

    // 下过以后又出了更高的修正版：不换。
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55v3 [1080p]', -60), ...rss.items];
    now = DateTime.utc(2026, 11, 14, 14);
    await auto.runOnce();
    await auto.idle();
    expect({for (final t in qb.torrents.values) t['name']}, got);
  });

  group('一轮进行中用户在改', () {
    Future<MoSubscription> ready() async {
      rss.items = [for (var i = 0; i < 2; i++) item('[Group] Kusuriya no Hitorigoto - 5${5 + i} [1080p]', 10 - i)];
      final sub = await subscribe();
      now = DateTime.utc(2026, 11, 14, 11);
      await subs.setAuto(sub, true);
      now = DateTime.utc(2026, 11, 14, 12, 30);
      await auto.settings.save(enabled: true);
      return sub;
    }

    test('拉订阅源时关掉了：这一轮不加', () async {
      final sub = await ready();
      var off = false;
      void listen() {
        if (off || !feeds.feeds.any((v) => v.fetching)) return;
        off = true;
        unawaited(subs.setAuto(sub, false));
      }

      now = now.add(const Duration(minutes: 35));
      feeds.addListener(listen);
      addTearDown(() => feeds.removeListener(listen));
      await auto.checkNow(sub.rule.feedIds);
      expect(off, isTrue);
      expect(qb.torrents, isEmpty);
      expect(subs.byId(sub.id)!.rule.auto, isFalse);
    });

    test('加第一条时关掉了、改了规则：剩下的不加，改的都留着，数记上', () async {
      final sub = await ready();
      (downloads as _ChapterDownloads).onAdd = () async {
        await subs.setAuto(subs.byId(sub.id)!, false);
        await subs.updateRule(subs.byId(sub.id)!.rule.copyWith(totalCap: 7));
      };
      await auto.runOnce();
      expect(qb.torrents, hasLength(1));
      final rule = subs.byId(sub.id)!.rule;
      expect((rule.auto, rule.totalCap, rule.addedCount), (false, 7, 1));
    });

    test('加第一条时取消了订阅：不会又冒出来', () async {
      final sub = await ready();
      (downloads as _ChapterDownloads).onAdd = () => subs.remove(sub.id);
      await auto.runOnce();
      expect(qb.torrents, hasLength(1));
      expect(subs.byId(sub.id), isNull);
      final again = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => store, clock: () => now);
      await again.load();
      expect(again.subscriptions, isEmpty);
    });
  });

  test('看过的、另一台上有的不自动下；自己勾照样能下；已经在下的不动', () async {
    final dl = downloads as _ChapterDownloads;
    // 第二季：条目内 1–12 集，订阅源里接着编号 13–24。
    dl.chapters = [for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 1000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble())];
    dl.onPeer = {1004};
    String title(int ep) => '[Group] Kusuriya no Hitorigoto - $ep [1080p]';
    rss.items = [for (var ep = 18; ep >= 13; ep--) item(title(ep), 40 - ep)];
    final f = await feeds.add(rss.url('/rss').toString());
    final sub = await subs.create(
        title: '药屋少女的呢喃', subjectId: 400, feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group'], resolutions: const ['1080p']);
    // 第 3 集（15）已经在下，之后才标成看过。
    await feeds.refresh(f.id);
    MoFeedEntry entry(int ep) => subs.entriesForRule(sub.rule).map((e) => e.entry).firstWhere((e) => e.episode == ep);
    expect(await subs.download(sub, [entry(15)]), 1);
    final had = {...qb.torrents.keys};
    await subs.tracking.setEpStatus(400, 3);

    now = DateTime.utc(2026, 11, 14, 11);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 14);
    await auto.settings.save(enabled: true);
    for (var i = 0; i < 3; i++) {
      await auto.runOnce();
      await auto.idle();
      now = now.add(const Duration(minutes: 31));
    }
    expect({for (final t in qb.torrents.values) t['name']}, {title(15), title(17), title(18)}, reason: '13、14 看过，16 另一台上有');
    expect(qb.torrents.keys, containsAll(had));
    expectNoStateChanges();
    expect(subs.byId(sub.id)!.rule.auto, isTrue);
    final skips = {for (final c in await subs.dryRun(subs.byId(sub.id)!)) c.entry.episode!: c.skip};
    expect((skips[13], skips[14], skips[16]), (MoSkipReason.watched, MoSkipReason.watched, MoSkipReason.inLibrary));

    // 自己勾上的照下。
    expect(await subs.download(sub, [entry(13), entry(16)]), 2);
    expect({for (final t in qb.torrents.values) t['name']}, {for (final ep in [13, 15, 16, 17, 18]) title(ep)});
  });

  // 标题里没有单集号时，作品名末尾的两位数会被认成集号。标了「合集」的一律不加，也不让订阅停下。
  group('合集', () {
    // 作品名和源里单独发的几集；「Show 11」没有单独的第 11 集。
    const shows = {'Show 88': [9, 10], '86': [9, 10], 'Show 11': [9, 10, 12]};
    for (final MapEntry(key: name, value: eps) in shows.entries) {
      for (final feedScoped in [true, false]) {
        for (final chapters in [true, false]) {
          test('「$name」，${feedScoped ? '蜜柑订阅源' : '按番剧'}，${chapters ? '有' : '没有'}章节：只加单集，订阅还开着；「下载已出的」也一样', () async {
            if (chapters) {
              (downloads as _ChapterDownloads).chapters = [
                for (var i = 1; i <= 12; i++) MoBgmEpisode(id: i, type: 0, sort: i.toDouble(), ep: i.toDouble()),
              ];
            }
            String single(int ep) => '[Group] $name - ${'$ep'.padLeft(2, '0')} [1080p]';
            final singles = [for (final (i, ep) in eps.indexed) item(single(ep), 20 - i)];
            final batches = [
              for (final (i, b) in ['[01-12 合集]', '[第01-12话 合集]', '[合集]', '[Batch]'].indexed) item('[Group] $name $b[1080p]', 10 - i),
            ];
            Future<MoSubscription> make() async {
              final f = await feeds.add(rss.url('/rss').toString());
              final sub = await subs.create(
                  title: name, subjectId: 400, feedIds: [f.id], aliases: [name], groups: const ['Group'], feedScoped: feedScoped, subjectScoped: !feedScoped);
              await feeds.refresh(f.id);
              return sub;
            }

            // 没有合集时会加的几集：有合集时应该一模一样。
            rss.items = singles;
            final sub = await make();
            Future<MoAired> aired() async =>
                MoAired.of(subs.check(subs.byId(sub.id)!.rule, await subs.contextFor(subjectId: 400, ruleId: sub.id)));
            final want = {for (final e in (await aired()).entries) e.item.title};
            if (name != '86') expect(want, {for (final ep in eps) single(ep)});

            rss.items = [...batches, ...singles];
            now = DateTime.utc(2026, 11, 14, 11);
            await subs.setAuto(sub, true);
            now = DateTime.utc(2026, 11, 14, 14);
            await feeds.refresh(sub.rule.feedIds.single);
            expect({for (final e in (await aired()).entries) e.item.title}, want, reason: '「下载已出的」');
            expect((await aired()).have, 0, reason: '合集不算已有');

            await auto.settings.save(enabled: true);
            // 每轮最多加 2 条，多跑两轮：合集一直不加。
            for (var i = 0; i < 3; i++) {
              await auto.runOnce();
              await auto.idle();
              now = now.add(const Duration(minutes: 31));
            }
            expect({for (final t in qb.torrents.values) t['name']}, want);
            final rule = subs.byId(sub.id)!.rule;
            expect((rule.auto, rule.pausedReason), (true, null));
          });
        }
      }
    }

    test('源里大多是合集：不拿合集的名字去比，单集照加', () async {
      rss.items = [
        item('[Group] Show 88 - 10 [1080p]', 5),
        for (final (i, res) in ['1080p', '720p', '2160p'].indexed) item('[Group] Show 88 [01-12 合集][$res]', 60 + i),
      ];
      final f = await feeds.add(rss.url('/rss').toString());
      final sub = await subs.create(title: 'Show 88', feedIds: [f.id], aliases: const ['某番'], feedScoped: true);
      now = DateTime.utc(2026, 11, 14, 11, 30);
      await subs.setAuto(sub, true);
      now = DateTime.utc(2026, 11, 14, 14);
      await auto.settings.save(enabled: true);
      await auto.runOnce();
      await auto.idle();
      expect({for (final t in qb.torrents.values) t['name']}, {'[Group] Show 88 - 10 [1080p]'});
      expect(subs.byId(sub.id)!.rule.auto, isTrue);
    });

    test('自己勾合集：整包加进去，不记成某一集；单独的那一集之后照加', () async {
      rss.items = [item('[Group] Show 11 [01-12 合集][1080p]', 60)];
      final f = await feeds.add(rss.url('/rss').toString());
      final sub = await subs.create(title: 'Show 11', subjectId: 400, feedIds: [f.id], aliases: const ['Show 11'], groups: const ['Group'], feedScoped: true);
      await feeds.refresh(f.id);
      final batch = subs.entriesForRule(sub.rule).single.entry;
      expect(await subs.download(sub, [batch]), 1);
      expect(qb.torrents.values.single['name'], '[Group] Show 11 [01-12 合集][1080p]');
      expect('${qb.torrents.values.single['tags']}', isNot(contains('ep:')));
      expect((await subs.records(ruleId: sub.id, state: 'added')).single.episode, isNull);

      rss.items = [item('[Group] Show 11 - 11 [1080p]', -60), ...rss.items];
      now = DateTime.utc(2026, 11, 14, 12, 40);
      await subs.setAuto(sub, true);
      now = DateTime.utc(2026, 11, 14, 15);
      await auto.settings.save(enabled: true);
      await auto.checkNow([f.id]);
      await auto.idle();
      expect({for (final t in qb.torrents.values) t['name']}, {'[Group] Show 11 [01-12 合集][1080p]', '[Group] Show 11 - 11 [1080p]'});
    });
  });

  test('修正版没写发布时间：按这一集最早那版算，不耽误别的集', () async {
    rss.items = [
      item('[Group] Kusuriya no Hitorigoto - 55v2 [1080p]', 5, dated: false),
      item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 20),
      item('[Group] Kusuriya no Hitorigoto - 56 [1080p]', 10),
    ];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 14, 11);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.runOnce();
    expect({for (final t in qb.torrents.values) t['name']},
        {'[Group] Kusuriya no Hitorigoto - 55v2 [1080p]', '[Group] Kusuriya no Hitorigoto - 56 [1080p]'});
  });

  test('只下打开之后发布的；关着自动下载的订阅一条都不加；记录写「auto」', () async {
    rss.items = [
      item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0), // 12:00，打开之后
      item('[Group] Kusuriya no Hitorigoto - 54 [1080p]', 24 * 60), // 前一天，打开之前
      item('[Other] Kusuriya no Hitorigoto - 55 [1080p]', 0), // 别的组
    ];
    final on = await subscribe();
    final off = await subs.create(
        title: '别的订阅', feedIds: on.rule.feedIds, aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Other']);
    now = DateTime.utc(2026, 11, 14, 11); // 11:00 打开
    await subs.setAuto(on, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    await auto.runOnce();
    expect(qb.torrents.values.map((t) => t['name']), ['[Group] Kusuriya no Hitorigoto - 55 [1080p]']);
    final recs = await subs.records(ruleId: on.id, state: 'added');
    expect(recs.single.reason, 'auto');
    expect(await subs.records(ruleId: off.id), isEmpty);
    expectNoStateChanges();
  });

  test('积压：一轮 50 集新的不停订阅，照每轮上限先早后晚加 2 条，写还剩几集', () async {
    rss.items = [for (var i = 1; i <= 50; i++) item('[Group] Kusuriya no Hitorigoto - $i [1080p]', 50 - i)];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    await auto.runOnce();
    expect(qb.torrents, hasLength(2));
    expect({for (final r in await subs.records(ruleId: sub.id, state: 'added')) r.episode}, {1, 2});
    final after = subs.byId(sub.id)!.rule;
    expect(after.auto, isTrue);
    expect(after.pausedReason, isNull);
    expect(auto.status[sub.id]!.left, 48);
    expect(auto.hasTimer, isTrue);
    expectNoStateChanges();
  });

  test('每轮单条最多 2 条、累计上限到了停下；全局每轮最多 3 条', () async {
    rss.items = [for (var i = 1; i <= 5; i++) item('[Group] Kusuriya no Hitorigoto - $i [1080p]', 10 - i)];
    final sub = await subscribe(totalCap: 3);
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    expect(qb.torrents, hasLength(2));
    now = now.add(const Duration(minutes: 5)); // 同一轮里：每分钟看一次也不多加
    await auto.runOnce();
    expect(qb.torrents, hasLength(2));
    now = now.add(const Duration(minutes: 26));
    await auto.runOnce();
    expect(qb.torrents, hasLength(3));
    final after = subs.byId(sub.id)!.rule;
    expect(after.addedCount, 3);
    expect((after.auto, after.pausedReason), (false, MoAutoPause.cap));
    expectNoStateChanges();
  });

  test('全局每轮最多 3 条：三条订阅各有 2 条新的，这一轮只加 3 条，下一轮接着加', () async {
    rss.items = [
      for (final g in ['A', 'B', 'C'])
        for (var i = 1; i <= 2; i++) item('[$g] Kusuriya no Hitorigoto - $i [1080p]', 10 - i),
    ];
    final f = await feeds.add(rss.url('/rss').toString());
    now = DateTime.utc(2026, 11, 13);
    for (final g in ['A', 'B', 'C']) {
      final s = await subs.create(title: '订阅 $g', feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: [g]);
      await subs.setAuto(s, true);
    }
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    expect(qb.torrents, hasLength(3));
    now = now.add(const Duration(minutes: 30));
    await auto.runOnce();
    expect(qb.torrents, hasLength(6));
    expectNoStateChanges();
  });

  group('同一部番订了两个组', () {
    Future<(MoSubscription, MoSubscription)> two(List<FakeRssItem> items, {int cap = 30}) async {
      rss.items = items;
      final f = await feeds.add(rss.url('/rss').toString());
      now = DateTime.utc(2026, 11, 13);
      final out = <MoSubscription>[];
      for (final g in ['A', 'B']) {
        final s = await subs.create(title: '药屋少女的呢喃', subjectId: 1, feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: [g], totalCap: cap);
        await subs.setAuto(s, true);
        out.add(s);
      }
      now = DateTime.utc(2026, 11, 14, 12, 30);
      await auto.settings.save(enabled: true, perRound: 20);
      return (out[0], out[1]);
    }

    test('哪个组先出就下哪个，同一集只下一次', () async {
      await two([
        item('[A] Kusuriya no Hitorigoto - 1 [1080p]', 10),
        item('[B] Kusuriya no Hitorigoto - 1 [1080p]', 12),
        item('[B] Kusuriya no Hitorigoto - 2 [1080p]', 5),
      ]);
      await auto.attach();
      await auto.idle();
      now = now.add(const Duration(hours: 1));
      await auto.runOnce();
      expect(qb.torrents, hasLength(2));
      final got = [for (final t in qb.torrents.values) '${t['name']}'];
      expect(got.where((n) => n.contains(' - 1 ')), hasLength(1));
      expect(got.where((n) => n.contains(' - 2 ')).single, startsWith('[B]'));
    });

    test('每轮的上限、累计上限合起来数；到了一起停，只说一次；去掉一个组，它下过的还算', () async {
      final (a, b) = await two([
        for (var i = 1; i <= 4; i++) item('[A] Kusuriya no Hitorigoto - $i [1080p]', 100 - i),
        for (var i = 5; i <= 8; i++) item('[B] Kusuriya no Hitorigoto - $i [1080p]', 50 - i),
      ], cap: 5);
      final paused = <String>[];
      auto.onPaused = (s) => paused.add(s.id);
      await auto.attach();
      await auto.idle();
      expect(qb.torrents, hasLength(2), reason: '两个组合起来一轮 2 条');
      for (var i = 0; i < 2; i++) {
        now = now.add(const Duration(minutes: 31));
        await auto.runOnce();
      }
      expect(qb.torrents, hasLength(5));
      expect(subs.limitOf(a), (added: 5, cap: 5));
      for (final s in [a, b]) {
        expect((subs.byId(s.id)!.rule.auto, subs.byId(s.id)!.rule.pausedReason), (false, MoAutoPause.cap));
      }
      expect(paused, hasLength(1));

      await subs.remove(a.id);
      expect(subs.limitOf(subs.byId(b.id)!), (added: 5, cap: 5));
      // 再订一个组：跟着这部番的上限，不从头数。
      final c = await subs.create(title: '药屋少女的呢喃', subjectId: 1, feedIds: const [], aliases: const ['x'], groups: const ['C']);
      expect(subs.limitOf(c), (added: 5, cap: 5));
      await subs.setCap(c, 9);
      expect([for (final s in subs.subscriptions) s.rule.totalCap], [9, 9]);
      // 全取消了才清零。
      await subs.remove(b.id);
      await subs.remove(c.id);
      final d = await subs.create(title: '药屋少女的呢喃', subjectId: 1, feedIds: const [], aliases: const ['x'], groups: const ['C']);
      expect(subs.limitOf(d), (added: 0, cap: 30));
    });

    test('没认出是哪部番的各算各的；后来认出是已经订了的一部，两边加起来', () async {
      final a = await subs.create(title: 'A', subjectId: 1, feedIds: const [], aliases: const ['a']);
      final b = await subs.create(title: 'B', feedIds: const [], aliases: const ['b'], totalCap: 12);
      final c = await subs.create(title: 'C', feedIds: const [], aliases: const ['c'], totalCap: 7);
      await subs.updateRule(b.rule.copyWith(addedCount: 4));
      expect([for (final s in [a, b, c]) subs.limitOf(subs.byId(s.id)!)], [(added: 0, cap: 30), (added: 4, cap: 12), (added: 0, cap: 7)]);
      await subs.updateFollow(subs.byId(b.id)!.follow.copyWith(subjectId: 1));
      expect(subs.limitOf(subs.byId(a.id)!), (added: 4, cap: 42));
      expect(subs.limitOf(subs.byId(c.id)!), (added: 0, cap: 7));
      await subs.updateFollow(subs.byId(b.id)!.follow.copyWith(title: '改名'));
      expect(subs.limitOf(subs.byId(a.id)!), (added: 4, cap: 42));
    });
  });

  test('剩余空间不够：默认盘上的不加；保存位置在别的盘上的写明查不了、照常加', () async {
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
    qb.freeSpace = 1024 * 1024 * 1024; // 1 GB
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await downloads.refresh();
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    expect(qb.torrents, isEmpty);
    expect(auto.status[sub.id]!.blockedByDisk, isTrue);
    expect(subs.byId(sub.id)!.rule.auto, isTrue); // 空间不够不停订阅，空出来自己继续
    await subs.updateRule(subs.byId(sub.id)!.rule.copyWith(savePath: 'D:/anime/'));
    await auto.runOnce();
    expect(qb.torrents, hasLength(1));
    expect(auto.status[sub.id]!.diskUnchecked, isTrue);
  });

  test('qBittorrent 连不上：不加，恢复后自己继续', () async {
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await qb.close();
    await downloads.refresh();
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    expect(auto.block, MoAutoBlock.qbit);
    expect(qb.torrents, isEmpty);
    expect((await subs.records(ruleId: sub.id, state: 'skipped')).single.reason, MoAutoSkip.qbit);
    await qb.start();
    await downloads.load();
    now = now.add(const Duration(minutes: 1));
    await auto.runOnce();
    expect(auto.block, isNull);
    expect(qb.torrents, hasLength(1));
  });

  group('谁去发现新集', () {
    int fetches() => rss.requests.length;

    /// [n] 条开着自动下载的订阅，各用各的订阅源，订阅源里各有一集打开之后才出的。
    Future<List<MoSubscription>> several(int n) async {
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
      now = DateTime.utc(2026, 11, 13);
      await auto.settings.save(enabled: true);
      final out = <MoSubscription>[];
      for (var i = 0; i < n; i++) {
        final f = await feeds.add('${rss.url('/rss')}&n=$i');
        final s = await subs.create(
            title: '番 $i', feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group'], resolutions: const ['1080p']);
        await subs.setAuto(s, true);
        out.add(subs.byId(s.id)!);
      }
      now = DateTime.utc(2026, 11, 14, 12, 30);
      rss.requests.clear();
      return out;
    }

    /// 「启动」：同一个库，新的订阅源、订阅和自动下载对象。
    Future<(MoFeeds, MoAutoDownloader, Future<void> Function())> launch() async {
      final feeds2 = MoFeeds(secrets: feeds.secrets, store: () async => store, client: MoFeedClient(), clock: () => now);
      // 订阅源列表不先读：外框启动时没有人读它，自动下载要自己读。
      final subs2 = MoSubscriptions(feeds: feeds2, downloads: downloads, store: () async => store, clock: () => now);
      await subs2.load();
      late void Function() tick;
      final auto2 = MoAutoDownloader(
        subs: subs2,
        feeds: feeds2,
        downloads: downloads,
        settings: MoAutoSettings(),
        clock: () => now,
        timer: (every, t) {
          expect(every, const Duration(minutes: 1));
          tick = t;
          return _FakeTimer();
        },
        pause: (d) async => pauses.add(d),
        random: Random(3).nextDouble,
      );
      addTearDown(() async {
        await auto2.idle();
        auto2.dispose();
      });
      await auto2.attach();
      await auto2.idle();
      return (
        feeds2,
        auto2,
        () async {
          now = now.add(const Duration(minutes: 1));
          tick();
          await auto2.idle();
        }
      );
    }

    test('默认：开着自动下载的订阅有好几条，启动并过几小时，一次都不拉', () async {
      await several(4);
      final (feeds2, auto2, minute) = await launch();
      expect((auto2.settings.checkHere, auto2.settings.enabled, auto2.hasTimer), (false, true, true));
      for (var i = 0; i < 6 * 60; i++) {
        await minute();
      }
      expect(fetches(), 0);
      expect(auto2.nextCheckAt(), isNull);
      expect(qb.torrents, isEmpty);

      // 打开开关：下一次看的时候就拉，一个一个来，中间隔几秒。
      await auto2.settings.save(checkHere: true);
      expect((await SharedPreferences.getInstance()).getBool(MoAutoSettings.checkHereKey), isTrue);
      await minute();
      expect(fetches(), 4);
      expect(pauses, hasLength(3));
      expect(pauses, everyElement(allOf(greaterThanOrEqualTo(const Duration(seconds: 4)), lessThanOrEqualTo(const Duration(seconds: 12)))));
      expect(pauses.toSet(), hasLength(3));
      expect(qb.torrents, isNotEmpty);
      expect(auto2.nextCheckAt(), isNotNull);

      // 又关掉：不再拉。
      await auto2.settings.save(checkHere: false);
      now = now.add(const Duration(days: 2));
      await minute();
      expect((fetches(), auto2.nextCheckAt()), (4, null));
      expect(feeds2.feeds, hasLength(4));
    });

    test('外面说哪几个有新集：只拉那几个，各一次；没有开着自动下载的订阅用的、总开关关着时不拉', () async {
      final all = await several(3);
      await subs.setAuto(all[2], false);
      await auto.attach();
      await auto.idle();
      expect(fetches(), 0);
      expect(qb.torrents, hasLength(1), reason: '加订阅源那一下拿到的条目照常看');
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 56 [1080p]', -20), ...rss.items];
      await auto.checkNow([all[1].rule.feedIds.single, all[2].rule.feedIds.single, '没有的']);
      expect(fetches(), 1);
      expect(qb.torrents, hasLength(2));
      await auto.runOnce();
      now = now.add(const Duration(hours: 5));
      await auto.runOnce();
      expect(fetches(), 1);
      await auto.settings.save(enabled: false);
      await auto.checkNow(all[0].rule.feedIds);
      expect(fetches(), 1);
    });

    test('外面说有新集、没拉成：按退避再拉，拉成为止；对方说了等多久就等多久；刚拉过的等满 5 分钟', () async {
      final sub = (await several(1)).single;
      await auto.attach();
      await auto.idle();
      rss
        ..failWith = 429
        ..retryAfter = '7200';
      await auto.checkNow(sub.rule.feedIds);
      expect(fetches(), 1);
      for (final wait in const [Duration(minutes: 31), Duration(minutes: 60), Duration(minutes: 28)]) {
        now = now.add(wait);
        await auto.runOnce();
        expect(fetches(), 1);
      }
      rss.failWith = 503;
      rss.retryAfter = null;
      now = now.add(const Duration(minutes: 2));
      await auto.runOnce();
      expect(fetches(), 2);
      rss.failWith = null;
      now = now.add(const Duration(minutes: 59));
      await auto.runOnce();
      expect(fetches(), 2, reason: '连着两次没拉成，等一小时多一点');
      now = now.add(const Duration(minutes: 8));
      await auto.runOnce();
      expect((fetches(), feeds.view(sub.rule.feedIds.single)!.feed.failures), (3, 0));
      now = now.add(const Duration(minutes: 2));
      await auto.checkNow(sub.rule.feedIds);
      expect(fetches(), 3);
      now = now.add(const Duration(minutes: 3));
      await auto.runOnce();
      expect(fetches(), 4);
      now = now.add(const Duration(hours: 12));
      await auto.runOnce();
      expect(fetches(), 4);
    });

    test('重新打开不联网：没加完的接着加，在等选中版本的到时间照加；取消订阅以后存着的条目一起删', () async {
      now = DateTime.utc(2026, 11, 13);
      await auto.settings.save(enabled: true, perRule: 2);
      rss.items = [for (var i = 0; i < 5; i++) item('[Group] Kusuriya no Hitorigoto - 5$i [1080p]', 50 - i * 10)];
      final f = await feeds.addSite(rss.url('/rss').toString(), origin: 'site:mikan', siteKey: 'mikan:1:2', siteName: 'Group');
      final s = await subs.create(title: '番', feedIds: [f.id], aliases: const ['番'], groups: const ['Group'], feedScoped: true);
      await subs.setAuto(s, true);
      now = DateTime.utc(2026, 11, 14, 12, 30);
      rss.requests.clear();
      await launch();
      expect((fetches(), qb.torrents.length), (0, 2));
      final (_, auto2, minute) = await launch();
      // 一轮的上限只记在这次运行里，重新打开从头算。
      expect((fetches(), qb.torrents.length), (0, 4));
      for (var i = 0; i < 30; i++) {
        await minute();
      }
      expect((fetches(), qb.torrents.length), (0, 5));

      rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p][AVC]', -20), ...rss.items];
      await subs.updateRule(subs.byId(s.id)!.rule.copyWith(versionPrefs: const MoVersionPrefs(codec: 'HEVC')));
      await auto2.subs.load();
      now = DateTime.utc(2026, 11, 14, 13, 10);
      await auto2.checkNow([f.id]);
      expect((fetches(), qb.torrents.length), (1, 5));
      expect(auto2.status[s.id]!.waiting, isNotEmpty);
      final (feeds3, auto3, later) = await launch();
      expect((fetches(), qb.torrents.length), (1, 5));
      expect(auto3.status[s.id]!.waiting, isNotEmpty);
      now = now.add(const Duration(hours: 2));
      await later();
      expect((fetches(), qb.torrents.length), (1, 6));

      expect(await store.db.query('feed_cache'), hasLength(1));
      await auto3.subs.remove(s.id);
      expect(feeds3.feeds, isEmpty);
      expect(await store.db.query('feed_cache'), isEmpty);
    });

    test('由这台电脑检查：启动时没拉成、手上也没有条目的，按退避再试，不是每分钟一次', () async {
      await several(1);
      await auto.settings.save(checkHere: true);
      rss.failWith = 503;
      final (_, _, minute) = await launch();
      expect(fetches(), 1);
      for (var i = 0; i < 29; i++) {
        await minute();
      }
      expect(fetches(), 1);
      for (var i = 0; i < 5; i++) {
        await minute();
      }
      expect(fetches(), 2);
    });

    test('由这台电脑检查：刚关掉又打开的等满间隔；没拉成的启动时再试，对方要求等的除外；启动时补上还在的新条目', () async {
      await several(1);
      await auto.settings.save(checkHere: true);
      await launch();
      expect(fetches(), 1);
      expect(qb.torrents, hasLength(1));
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 56 [1080p]', -30), ...rss.items];
      now = now.add(const Duration(minutes: 10));
      final (_, _, minute) = await launch();
      expect(fetches(), 1);
      for (var i = 0; i < 19; i++) {
        await minute();
      }
      expect(fetches(), 1);
      await minute();
      expect(fetches(), 2);
      expect(qb.torrents, hasLength(2));

      rss.failWith = 503;
      now = now.add(const Duration(hours: 1));
      await launch();
      expect(fetches(), 3);
      rss
        ..failWith = 429
        ..retryAfter = '10800';
      now = now.add(const Duration(minutes: 1));
      await launch();
      expect(fetches(), 4, reason: '上次没拉成：启动时再试一次');
      rss.failWith = null;
      now = now.add(const Duration(hours: 2));
      await launch();
      expect(fetches(), 4, reason: '对方要求等三小时');
      now = now.add(const Duration(minutes: 61));
      await launch();
      expect(fetches(), 5);
    });

    test('由这台电脑检查一条周更的订阅，六周：一集不漏，窗口里半小时左右加上，次数降八成以上', () async {
      final start = DateTime.utc(2026, 9, 4, 15);
      final times = [for (var i = 0; i < 9; i++) start.add(Duration(days: 7 * i, minutes: 7 * i))];
      FakeRssItem ep(int i) => FakeRssItem(
          title: '[Group] Kusuriya no Hitorigoto - ${'${i + 1}'.padLeft(2, '0')} [1080p]', guid: 'g$i', hash: (FakeRss.sha('e$i') * 3).substring(0, 40), size: 1, published: times[i]);
      void publish() => rss.items = [for (var i = times.length - 1; i >= 0; i--) if (!times[i].isAfter(now)) ep(i)];
      now = times[2].add(const Duration(hours: 2));
      publish();
      final sub = await subscribe();
      await subs.setAuto(sub, true);
      await auto.settings.save(checkHere: true);
      await auto.attach();
      await auto.idle();
      rss.requests.clear();
      final end = times.last.add(const Duration(days: 1));
      final found = <int, Duration>{};
      while (true) {
        final next = auto.nextCheckAt()!;
        expect(next.isAfter(now), isTrue);
        final mins = (next.difference(now).inMilliseconds / 60000).ceil();
        // 到点之前的那一分钟还不拉。
        now = now.add(Duration(minutes: mins - 1));
        final n = fetches();
        await auto.runOnce();
        expect(fetches(), n);
        now = now.add(const Duration(minutes: 1));
        if (now.isAfter(end)) break;
        publish();
        await auto.runOnce();
        expect(fetches(), n + 1);
        for (var i = 3; i < times.length; i++) {
          if (!found.containsKey(i) && qb.torrents.length > i - 3) found[i] = now.difference(times[i]);
        }
      }
      expect(found.keys, [3, 4, 5, 6, 7, 8]);
      expect(found.values, everyElement(lessThan(const Duration(minutes: 35))));
      final perWeek = fetches() / (end.difference(times[2]).inHours / 168);
      // ignore: avoid_print
      print('[排程] 整套跑六周：一周 ${perWeek.toStringAsFixed(0)} 次，最晚 ${found.values.map((d) => d.inMinutes).reduce(max)} 分钟加上');
      expect(perWeek, lessThan(336 * 0.2));
      expectNoStateChanges();
    });

    test('由这台电脑检查：粘贴的全站源照设置里的间隔；在等选中的版本时也是', () async {
      await auto.settings.save(checkHere: true);
      rss.items = [for (var i = 0; i < 40; i++) item('[G$i] Show $i - 01 [1080p]', i * 30)];
      final sub = await subscribe();
      now = DateTime.utc(2026, 11, 14, 12, 31);
      await subs.setAuto(sub, true);
      await auto.attach();
      await auto.idle();
      final last = feeds.view(sub.rule.feedIds.single)!.feed.lastFetch!;
      int wait() => auto.nextCheckAt()!.difference(feeds.view(sub.rule.feedIds.single)!.feed.lastFetch!).inMinutes;
      expect(auto.nextCheckAt()!.isAfter(last), isTrue);
      expect(wait(), inInclusiveRange(30, 33));

      // 条目少、看不出规律的：隔三小时左右。
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
      now = now.add(const Duration(minutes: 33));
      await auto.runOnce();
      expect(wait(), inInclusiveRange(180, 198));
    });
  });

  group('总开关默认开', () {
    /// 已经开着自动下载的一条订阅，打开的时间早于两集的发布时间。
    Future<MoSubscription> withBacklog() async {
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0), item('[Group] Kusuriya no Hitorigoto - 54 [1080p]', 5)];
      final sub = await subscribe();
      now = DateTime.utc(2026, 11, 13);
      await subs.setAuto(sub, true);
      now = DateTime.utc(2026, 11, 14, 12, 30);
      return sub;
    }

    for (final stored in [null, false]) {
      test('以前${stored == null ? '没动过' : '存过「关」'}：改成开，关着时发布的不补，之后新出的照下；各条开关不动', () async {
        SharedPreferences.setMockInitialValues({if (stored != null) MoAutoSettings.enabledKey: stored});
        final on = await withBacklog();
        final off = await subs.create(title: '另一条', feedIds: on.rule.feedIds, aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Other']);
        await auto.attach();
        await auto.idle();
        expect(auto.settings.enabled, isTrue);
        expect(auto.hasTimer, isTrue);
        expect(qb.torrents, isEmpty);
        expect(subs.byId(on.id)!.rule.autoSince!.isAtSameMomentAs(now), isTrue);
        expect((subs.byId(off.id)!.rule.auto, subs.byId(off.id)!.rule.autoSince), (false, null));
        final p = await SharedPreferences.getInstance();
        expect((p.getBool(MoAutoSettings.enabledKey), p.getBool(MoAutoSettings.defaultOnKey)), (true, true));

        rss.items = [item('[Group] Kusuriya no Hitorigoto - 56 [1080p]', -40), ...rss.items];
        now = now.add(const Duration(minutes: 31));
        await auto.checkNow(on.rule.feedIds);
        expect(qb.torrents, hasLength(1));
        expectNoStateChanges();
      });
    }

    test('以前就开着：不动打开的时间，攒下的照旧补', () async {
      SharedPreferences.setMockInitialValues({MoAutoSettings.enabledKey: true});
      final sub = await withBacklog();
      await auto.attach();
      await auto.idle();
      expect(subs.byId(sub.id)!.rule.autoSince!.isAtSameMomentAs(DateTime.utc(2026, 11, 13)), isTrue);
      expect(qb.torrents, hasLength(2));
      expect((await SharedPreferences.getInstance()).getBool(MoAutoSettings.defaultOnKey), isTrue);
    });

    test('转过以后用户再关，下次启动还是关着', () async {
      SharedPreferences.setMockInitialValues({MoAutoSettings.enabledKey: false});
      await auto.attach();
      expect(auto.settings.enabled, isTrue);
      await auto.settings.save(enabled: false);
      final again = MoAutoSettings();
      await again.load();
      expect((again.enabled, again.needsDefaultOn), (false, false));
    });

    test('没转完就退出：下次启动再来一次', () async {
      SharedPreferences.setMockInitialValues({MoAutoSettings.enabledKey: false});
      final first = MoAutoSettings();
      await first.load();
      expect((first.enabled, first.needsDefaultOn, first.openedByDefault), (true, true, true));
      final second = MoAutoSettings();
      await second.load();
      expect(second.openedByDefault, isTrue);
    });
  });

  test('自动加了任务时通知一次（外框出提示条）', () async {
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0), item('[Group] Kusuriya no Hitorigoto - 54 [1080p]', 5)];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    final notes = <int>[];
    auto.onAdded = notes.add;
    await auto.attach();
    await auto.idle();
    await auto.runOnce();
    expect(notes, [2]);
  });

  test('同一部番两条订阅：同一集只下一份，先处理的那条下；另一条的记录写明是另一条订阅下的', () async {
    rss.items = [
      item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0),
      item('[Other] Kusuriya no Hitorigoto - 55 [1080p]', 5),
      item('[Other] Kusuriya no Hitorigoto - 56 [1080p]', 0),
    ];
    final f = await feeds.add(rss.url('/rss').toString());
    final a = await subs.create(
        title: '药屋少女的呢喃', subjectId: 400, feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
    final b = await subs.create(
        title: '药屋少女的呢喃', subjectId: 400, feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Other']);
    expect(b.follow.id, a.follow.id);
    now = DateTime.utc(2026, 11, 14, 11);
    await subs.setAuto(a, true);
    await subs.setAuto(b, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    final names = qb.torrents.values.map((t) => t['name']).toSet();
    expect(names, {'[Group] Kusuriya no Hitorigoto - 55 [1080p]', '[Other] Kusuriya no Hitorigoto - 56 [1080p]'},
        reason: '55 集只下一份（先建的订阅先处理）；56 集只有另一个组有，照常下');
    final skipped = await subs.records(ruleId: b.id, state: 'skipped');
    expect(skipped.single.title, '[Other] Kusuriya no Hitorigoto - 55 [1080p]');
    expect(skipped.single.reason, 'otherSubscription:${a.id}');
    // 下一轮也不会再下另一份。
    now = now.add(const Duration(minutes: 31));
    await auto.runOnce();
    expect(qb.torrents, hasLength(2));
    expectNoStateChanges();
  });

  group('积压和规则太宽：七种情况加开启时已有的集', () {
    /// 打开自动下载在 11:00，条目从 12:00 往前推 [minutesAgo]（小于 60 的是打开之后发布的）。
    Future<void> enableAt11(MoSubscription s) async {
      now = DateTime.utc(2026, 11, 14, 11);
      await subs.setAuto(s, true);
      now = DateTime.utc(2026, 11, 14, 12, 30);
      await auto.settings.save(enabled: true);
      await auto.attach();
      await auto.idle();
    }

    Future<Set<double?>> addedEps(MoSubscription s) async =>
        {for (final r in await subs.records(ruleId: s.id, state: 'added')) r.episode};

    test('1 正常更新，一轮 1 集：加这 1 集', () async {
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 05 [1080p]', 0)];
      final sub = await subscribe();
      await enableAt11(sub);
      expect(await addedEps(sub), {5});
      expect(subs.byId(sub.id)!.rule.pausedReason, isNull);
      expect(auto.status[sub.id]!.left, 0);
    });

    test('2 积压第 3–10 集：不停，这轮加 3、4，还剩 6 集；下一轮接着加 5、6', () async {
      rss.items = [for (var i = 3; i <= 10; i++) item('[Group] Kusuriya no Hitorigoto - ${i.toString().padLeft(2, '0')} [1080p]', 20 - i)];
      final sub = await subscribe();
      await enableAt11(sub);
      expect(await addedEps(sub), {3, 4});
      expect(auto.status[sub.id]!.left, 6);
      expect((subs.byId(sub.id)!.rule.auto, subs.byId(sub.id)!.rule.pausedReason), (true, null));
      now = now.add(const Duration(minutes: 31));
      await auto.runOnce();
      expect(await addedEps(sub), {3, 4, 5, 6});
      expect(auto.status[sub.id]!.left, 4);
      expectNoStateChanges();
    });

    test('3 字幕组一次补发 1–12 集：照积压慢慢下，累计上限照旧管着（到了停，原因是累计上限）', () async {
      rss.items = [for (var i = 1; i <= 12; i++) item('[Group] Kusuriya no Hitorigoto - ${i.toString().padLeft(2, '0')} [1080p]', 30 - i)];
      final sub = await subscribe(totalCap: 5);
      await enableAt11(sub);
      for (var round = 0; round < 3; round++) {
        now = now.add(const Duration(minutes: 31));
        await auto.runOnce();
      }
      expect(await addedEps(sub), {1, 2, 3, 4, 5});
      final rule = subs.byId(sub.id)!.rule;
      expect((rule.auto, rule.pausedReason), (false, MoAutoPause.cap));
    });

    test('4 按订阅源认的规则里混进别的番：一条不加，停，原因写作品名', () async {
      rss.items = [
        for (var i = 1; i <= 4; i++) item('[Group] Kusuriya no Hitorigoto - 0$i [1080p]', 24 * 60 + i), // 打开之前的
        item('[Group] Kusuriya no Hitorigoto - 05 [1080p]', 10),
        item('[Group] Sousou no Frieren - 09 [1080p]', 5),
      ];
      final f = await feeds.add(rss.url('/rss').toString());
      final sub = await subs.create(title: '药屋少女的呢喃', feedIds: [f.id], aliases: const ['药屋少女的呢喃'], feedScoped: true);
      await enableAt11(sub);
      expect(qb.torrents, isEmpty);
      final rule = subs.byId(sub.id)!.rule;
      expect(rule.auto, isFalse);
      expect(MoAutoPause.otherWorkOf(rule.pausedReason), 'Sousou no Frieren');
      expect((await subs.records(ruleId: sub.id, state: 'skipped')).map((r) => r.reason).toSet(), {MoAutoSkip.otherWork});
    });

    test('5 集号 25、这部番只有 12 集：一条不加，停，原因写第几集', () async {
      (downloads as _ChapterDownloads).chapters = [
        for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble()),
      ];
      rss.items = [item('[Group] Kusuriya no Hitorigoto - 25 [1080p]', 0)];
      final f = await feeds.add(rss.url('/rss').toString());
      final sub = await subs.create(
          title: '药屋少女的呢喃', subjectId: 400, feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await enableAt11(sub);
      expect(qb.torrents, isEmpty);
      final rule = subs.byId(sub.id)!.rule;
      expect((rule.auto, MoAutoPause.outOfRangeOf(rule.pausedReason)), (false, '25'));
    });

    test('6 不限字幕组，同一集 4 个组都发：只下最早的那一条，不停', () async {
      rss.items = [for (final (i, g) in ['A', 'B', 'C', 'D'].indexed) item('[$g] Kusuriya no Hitorigoto - 07 [1080p]', 20 - i)];
      final f = await feeds.add(rss.url('/rss').toString());
      final sub = await subs.create(title: '药屋少女的呢喃', feedIds: [f.id], aliases: const ['Kusuriya no Hitorigoto']);
      await enableAt11(sub);
      expect(qb.torrents.values.map((t) => t['name']), ['[A] Kusuriya no Hitorigoto - 07 [1080p]']);
      expect(subs.byId(sub.id)!.rule.pausedReason, isNull);
    });

    test('7 累计到上限：停，原因是累计上限（和以前一样）', () async {
      rss.items = [for (var i = 1; i <= 3; i++) item('[Group] Kusuriya no Hitorigoto - 0$i [1080p]', 10 - i)];
      final sub = await subscribe(totalCap: 2);
      await enableAt11(sub);
      expect(await addedEps(sub), {1, 2});
      final rule = subs.byId(sub.id)!.rule;
      expect((rule.auto, rule.pausedReason), (false, MoAutoPause.cap));
    });

    test('8 打开时订阅源里已有的 8 集：不算积压、不自动下，订阅照旧开着', () async {
      rss.items = [for (var i = 1; i <= 8; i++) item('[Group] Kusuriya no Hitorigoto - 0$i [1080p]', 24 * 60 - i)];
      final sub = await subscribe();
      await enableAt11(sub);
      now = now.add(const Duration(minutes: 31));
      await auto.runOnce();
      expect(qb.torrents, isEmpty);
      expect(auto.status[sub.id]!.left, 0);
      final rule = subs.byId(sub.id)!.rule;
      expect((rule.auto, rule.pausedReason), (true, null));
    });
  });
}
