import 'dart:async';
import 'dart:io';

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
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';
import '../tool/fake_rss/fake_rss.dart';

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
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId) async =>
      (ids: const <int>{}, chapters: chapters);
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
  // 订阅源里的条目是 2026-11-14 12:00（UTC）往前推的；时钟从 12:30 开始。
  var now = DateTime.utc(2026, 11, 14, 12, 30);

  FakeRssItem item(String title, int minutesAgo, {String? hash}) => FakeRssItem(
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

  test('拉取间隔至少 30 分钟；订阅源出错按退避；启动时补上订阅源里还在的新条目', () async {
    rss.items = [item('[Group] Kusuriya no Hitorigoto - 55 [1080p]', 0)];
    final sub = await subscribe();
    now = DateTime.utc(2026, 11, 13);
    await subs.setAuto(sub, true);
    now = DateTime.utc(2026, 11, 14, 12, 30);
    await auto.settings.save(enabled: true);
    await auto.attach();
    await auto.idle();
    await auto.runOnce();
    expect(qb.torrents, hasLength(1));
    final fetches = rss.requests.where((r) => r.path == '/rss').length;
    now = now.add(const Duration(minutes: 10));
    await auto.runOnce();
    expect(rss.requests.where((r) => r.path == '/rss').length, fetches);
    now = now.add(const Duration(minutes: 25));
    await auto.runOnce();
    expect(rss.requests.where((r) => r.path == '/rss').length, fetches + 1);
    // 出错：退避（第一次失败等 30 分钟，再失败 60 分钟）。
    rss.failWith = 503;
    now = now.add(const Duration(minutes: 31));
    await auto.runOnce();
    final failed = rss.requests.where((r) => r.path == '/rss').length;
    now = now.add(const Duration(minutes: 20));
    await auto.runOnce();
    expect(rss.requests.where((r) => r.path == '/rss').length, failed);

    // 「启动」：新的订阅源和自动下载对象，订阅源里又多了一集。
    rss.failWith = null;
    rss.items = [...rss.items, item('[Group] Kusuriya no Hitorigoto - 56 [1080p]', -30)];
    final feeds2 = MoFeeds(secrets: feeds.secrets, store: () async => store, client: MoFeedClient(), clock: () => now);
    // 订阅源列表不先读：外框启动时没有人读它，自动下载要自己读。
    final subs2 = MoSubscriptions(feeds: feeds2, downloads: downloads, store: () async => store, clock: () => now);
    await subs2.load();
    final auto2 = MoAutoDownloader(subs: subs2, feeds: feeds2, downloads: downloads, settings: MoAutoSettings(), clock: () => now, timer: (e, t) => _FakeTimer());
    await auto2.attach();
    await auto2.idle();
    await auto2.runOnce();
    expect(qb.torrents, hasLength(2));
    auto2.dispose();
    expect(sub.id, isNotEmpty);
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
