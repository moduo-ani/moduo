import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/fake_qbittorrent/fake_qbittorrent.dart';
import '../tool/fake_rss/fake_rss.dart';
import '../tool/fake_updates/fake_updates.dart';

/// 读摩多服务的新集清单：对着本机的假清单、假订阅源和假 qBittorrent 跑。设了 `MODUO_UPDATES_FAKE`（本机另一个假清单的地址）
/// 时改用它，切换情况的办法一样。
class _Timer implements Timer {
  _Timer(this.run);
  final void Function() run;
  @override
  bool isActive = true;
  @override
  void cancel() => isActive = false;
  @override
  int get tick => 0;
}

void main() {
  sqfliteFfiInit();
  final outside = Platform.environment['MODUO_UPDATES_FAKE'] ?? '';

  late FakeUpdates fake;
  late Uri base;
  late FakeRss rss;
  late FakeQbittorrent qb;
  late MoFeedStore store;
  late MoSecretStore secrets;
  late MoDownloads downloads;
  late MoFeeds feeds;
  late MoSubscriptions subs;
  late MoAutoDownloader auto;
  late Directory dir;
  late DateTime now;
  late double random;
  _Timer? timer;

  Future<int> fakeDo(String what) async {
    final r = await http.get(base.resolve('/_fake/$what'));
    expect(r.statusCode, 200, reason: what);
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    return (j['gets'] ?? j['清单被取了几次']) as int;
  }

  Future<int> gets() => fakeDo('status');
  int secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  /// 拉了几次订阅源。
  int pulls() => rss.requests.where((r) => r.path == '/rss').length;

  Future<void> open() async {
    feeds = MoFeeds(secrets: secrets, store: () async => store, client: MoFeedClient(), clock: () => now);
    subs = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => store, clock: () => now);
    await subs.load();
    auto = MoAutoDownloader(
      subs: subs,
      feeds: feeds,
      downloads: downloads,
      settings: MoAutoSettings(),
      clock: () => now,
      timer: (_, tick) => timer = _Timer(tick),
      pause: (_) async {},
      random: () => random,
      updates: outside.isEmpty ? null : MoUpdates(client: MoUpdatesClient(bases: () => [base]), store: () async => store, clock: () => now, random: () => random),
    );
  }

  /// 叫一次定时器，等清单和下载都看完。
  Future<void> minute([Duration after = const Duration(minutes: 1)]) async {
    now = now.add(after);
    if (!(timer?.isActive ?? false)) return;
    await auto.runOnce();
    await auto.readUpdates();
    await auto.idle();
  }

  Future<void> start() async {
    await auto.attach();
    await auto.idle();
    await auto.readUpdates();
    await auto.idle();
    // attach 里自己起的那一次可能还没完。
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await auto.idle();
  }

  Future<void> restart() async {
    await auto.idle();
    auto.dispose();
    await open();
    await start();
  }

  FakeRssItem release(int ep, DateTime at) =>
      FakeRssItem(title: '[Group] Hoshikuzu - $ep [1080p]', guid: '$ep', hash: (FakeRss.sha('$ep') * 3).substring(0, 40), size: 1 << 30, published: at.toUtc());

  Future<MoSubscription> subscribe(int group, {String origin = 'site:mikan', bool on = true}) async {
    final f = await feeds.addSite('${rss.url('/rss')}&g=$group', origin: origin, siteKey: '${origin.substring(5)}:4088:$group', siteName: 'Group');
    final s = await subs.create(title: '星屑邮局 $group', feedIds: [f.id], aliases: const ['Hoshikuzu'], groups: const ['Group'], feedScoped: true);
    if (on) await subs.setAuto(s, true);
    return subs.byId(s.id)!;
  }

  /// 蜜柑计划上架一集，清单上也有了。
  Future<void> publish(int ep, {int group = 370, DateTime? at, bool listed = true, bool onSite = true, bool maybe = false}) async {
    final p = at ?? now;
    if (onSite) rss.items = [release(ep, p), ...rss.items];
    if (listed) await fakeDo('new?m=4088&g=$group&e=$ep&p=${secs(p)}&t=${secs(p.add(const Duration(minutes: 5)))}${maybe ? '&maybe=1' : ''}');
  }

  setUp(() async {
    final n = DateTime.now();
    now = DateTime.fromMillisecondsSinceEpoch(n.millisecondsSinceEpoch ~/ 1000 * 1000);
    random = 0.5;
    timer = null;
    fake = FakeUpdates();
    if (outside.isEmpty) await fake.start();
    base = outside.isEmpty ? fake.base : Uri.parse(outside);
    await fakeDo(outside.isEmpty ? 'status' : 'reset');
    await fakeDo('spread?min=10');
    SharedPreferences.setMockInitialValues({MoModuoService.overrideKey: '$base'});
    MoModuoService.debugInstance = MoModuoService();
    await MoModuoService.instance.load();
    MoNet.debugInstance = MoNet(moduo: MoModuoService.instance);
    dir = await Directory.systemTemp.createTemp('mo_updates');
    store = await MoFeedStore.openAt('${dir.path}/subscriptions.db', factory: databaseFactoryFfi);
    secrets = MoSecretStore.memory();
    rss = FakeRss();
    rss.items = [release(10, now.subtract(const Duration(days: 3)))];
    await rss.start();
    qb = FakeQbittorrent();
    await qb.start();
    final settings = MoDownloadsSettings(secrets: MoSecretStore.memory());
    await settings.saveConnection(url: qb.uri.toString(), username: 'admin', password: 'secret-pass');
    downloads = MoDownloads(
      settings: settings,
      source: MoManualQbitSource(settings),
      importer: MoDownloadsImport(settings: settings, store: () async => throw StateError('不该读媒体库')),
      store: () async => throw StateError('不读媒体库'),
      clock: () => now,
    );
    await downloads.load();
    await open();
  });

  tearDown(() async {
    await auto.idle();
    auto.dispose();
    downloads.dispose();
    await rss.close();
    await qb.close();
    await fake.close();
    await store.db.close();
    await dir.delete(recursive: true);
    MoNet.debugInstance = null;
    MoModuoService.debugInstance = null;
  });

  test('有新的：随机等一会儿才拉那一个，下完记下序号；没变化时 10 分钟问一次，不取全部、也不碰资源站', () async {
    await subscribe(370);
    await subscribe(371);
    rss.requests.clear();
    final had = await gets();
    await start();
    expect((await gets() - had, pulls()), (1, 0));
    await publish(11);
    for (var i = 0; i < 10; i++) {
      await minute();
    }
    expect((await gets() - had, pulls()), (2, 0), reason: '看到了，随机数 0.5：再等 5 分钟');
    for (var i = 0; i < 4; i++) {
      await minute();
    }
    expect(pulls(), 0);
    await minute();
    expect(pulls(), 1);
    expect({for (final t in qb.torrents.values) t['name']}, {'[Group] Hoshikuzu - 11 [1080p]'});
    for (var i = 0; i < 60; i++) {
      await minute();
    }
    expect((await gets() - had, pulls()), (8, 1));
    if (outside.isEmpty) {
      expect(fake.requests.where((r) => r.uri.endsWith('/all')), isEmpty);
    }
    // 重新打开：不从头来。
    await restart();
    await minute(const Duration(minutes: 30));
    expect(pulls(), 1);
  });

  test('请求里没有订了什么、也没有谁在问', () async {
    final s = await subscribe(370);
    await start();
    await minute(const Duration(minutes: 11));
    expect(fake.requests, hasLength(greaterThanOrEqualTo(2)));
    for (final r in fake.requests) {
      expect(r.uri, '/v1/updates/mikan');
      expect(r.headers.keys.toSet().difference({'user-agent', 'accept', 'accept-encoding', 'if-none-match', 'host', 'content-length'}), isEmpty);
      expect(r.headers['user-agent'], 'Moduo');
      final all = '${r.headers}';
      for (final private in ['4088', '370', s.id, s.rule.feedIds.single, 'Hoshikuzu', '星屑']) {
        expect(all, isNot(contains(private)));
      }
    }
  }, skip: outside.isEmpty ? false : '要看请求头');

  test('一条开着自动下载的蜜柑计划订阅都没有、全部暂停着：清单也不取', () async {
    final a = await subscribe(370, on: false);
    await subscribe(371, origin: 'site:dmhy');
    final had = await gets();
    await start();
    expect(auto.hasTimer, isTrue, reason: '动漫花园那条开着');
    for (var i = 0; i < 30; i++) {
      await minute();
    }
    expect(await gets(), had);
    await subs.setAuto(subs.byId(a.id)!, true);
    await minute();
    expect(await gets(), had + 1);
    await auto.settings.save(enabled: false);
    for (var i = 0; i < 30; i++) {
      await minute();
    }
    expect(await gets(), had + 1);
  });

  test('隔了很久没开：平时那份里已经没有，取一次全部的补上，只拉有新的那个', () async {
    await subscribe(370);
    await subscribe(371);
    await start();
    await minute(const Duration(minutes: 11));
    await auto.idle();
    auto.dispose();
    now = now.add(const Duration(days: 20));
    await publish(11, at: now.subtract(const Duration(days: 12)));
    await fakeDo('old');
    rss.requests.clear();
    final had = await gets();
    await open();
    await start();
    expect(await gets() - had, 2);
    for (var i = 0; i < 12; i++) {
      await minute();
    }
    expect((await gets() - had, pulls()), (3, 1), reason: '全部的只取一次');
    expect(qb.torrents, hasLength(1));
  });

  test('一个订阅源很久没人要、又打开：它错过的在平时那份里没有，也补得上', () async {
    final a = await subscribe(370);
    await subscribe(371);
    await start();
    await subs.setAuto(a, false);
    await minute();
    now = now.add(const Duration(days: 10));
    await publish(11, at: now.subtract(const Duration(days: 8)));
    await fakeDo('old');
    await minute();
    await minute(const Duration(minutes: 11));
    rss.requests.clear();
    await subs.setAuto(subs.byId(a.id)!, true);
    for (var i = 0; i < 22; i++) {
      await minute();
    }
    expect(pulls(), 1);
  });

  test('服务端重建过：序号不作数，按时间比，只拉真有新的，不是全部', () async {
    for (var g = 370; g < 375; g++) {
      await publish(10, group: g, at: now.subtract(const Duration(days: 2)), onSite: false);
      await subscribe(g);
    }
    rss.requests.clear();
    await start();
    expect(pulls(), 0, reason: '第一次取也是按时间比');
    now = now.add(const Duration(hours: 5));
    await publish(11, group: 372);
    await fakeDo('epoch');
    for (var i = 0; i < 25; i++) {
      await minute();
    }
    expect(pulls(), 1);
    await fakeDo('epoch');
    await restart();
    for (var i = 0; i < 25; i++) {
      await minute();
    }
    expect(pulls(), 1);
  });

  group('第一次比（刚升级、服务端重建过、很久没人要又打开）', () {
    /// 用了一阵以后服务端重建过。清单上的第 11 集是 [ago] 以前看到的，刚才拉订阅源时还没有它，拉完才有。返回又拉了
    /// 几次、下了几个。
    Future<(int, int)> first(Duration ago, {bool dated = true, bool had = false, bool later = true}) async {
      final s = await subscribe(370);
      await start();
      now = now.add(const Duration(days: 3));
      await fakeDo('epoch');
      final seen = now.subtract(ago), at = seen.subtract(const Duration(minutes: 5));
      await fakeDo('new?m=4088&g=370&e=11&t=${secs(seen)}&p=${dated ? secs(at) : ''}');
      if (had) rss.items = [release(11, at), ...rss.items];
      await feeds.refresh(s.rule.feedIds.single);
      if (!had && later) rss.items = [release(11, at), ...rss.items];
      rss.requests.clear();
      await restart();
      for (var i = 0; i < 30; i++) {
        await minute();
      }
      return (pulls(), qb.torrents.length);
    }

    for (final m in [12, 20, 40, 60 * 23]) {
      test('清单早 $m 分钟就有，拉的时候订阅源里还没有：补拉一次', () async {
        expect(await first(Duration(minutes: m)), (1, 1));
      });
    }

    test('手上已经有这一条：不拉', () async {
      expect(await first(const Duration(minutes: 40), had: true), (0, 1));
    });

    test('早了一天以上：照旧当看过了', () async {
      expect((await first(const Duration(hours: 25))).$1, 0);
    });

    test('没写发布时间，早 40 分钟：分不清手上有没有，照旧当看过了', () async {
      expect((await first(const Duration(minutes: 40), dated: false)).$1, 0);
    });

    test('补拉了还是没有：照样过 1 小时再拉，不会一直拉', () async {
      expect((await first(const Duration(minutes: 40), later: false)).$1, 1);
      for (var i = 0; i < 12 * 24; i++) {
        await minute(const Duration(minutes: 5));
      }
      expect(pulls(), 3);
    });
  });

  test('停了、太忙、连不上、没开这个功能：都只等，不去查资源站；恢复后补上', () async {
    await subscribe(370);
    await start();
    await minute(const Duration(minutes: 11));
    rss.requests.clear();
    await publish(11);
    for (final what in ['stale?hours=3', 'busy', 'down', if (outside.isEmpty) 'off']) {
      await fakeDo(what);
      for (var i = 0; i < 60 * 8; i++) {
        await minute(const Duration(minutes: 5));
      }
      expect(pulls(), 0, reason: what);
      expect(auto.outage, isNotNull, reason: what);
    }
    await fakeDo('ok');
    for (var i = 0; i < 16; i++) {
      await minute();
    }
    expect((pulls(), auto.outage), (1, null));
    expect(qb.torrents, hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('停了多久按服务给的时间算；连不上从这次打开后第一次没取到算起；不满 3 小时不说', () async {
    await subscribe(370);
    await fakeDo('stale?hours=2');
    await start();
    expect(auto.outage, isNull);
    await fakeDo('stale?hours=5');
    await minute(const Duration(minutes: 11));
    final o = auto.outage!;
    expect((o.stopped, (o.lasted.inMinutes / 60).round()), (true, 5));

    // 连不上：以前停了多久先照旧说，自己数满 3 小时再换。
    await fakeDo('down');
    await restart();
    expect(auto.outage, isNull, reason: '重新打开，不拿以前的时间');
    for (var i = 0; i < 17; i++) {
      await minute(const Duration(minutes: 10));
    }
    expect(auto.outage, isNull);
    await minute(const Duration(minutes: 10));
    expect((auto.outage!.stopped, auto.outage!.lasted), (false, const Duration(hours: 3)));

    // 本机自己查、全部暂停、没有这种订阅时不说。
    await auto.settings.save(checkHere: true);
    expect(auto.outage, isNull);
    await auto.settings.save(checkHere: false);
    expect(auto.outage, isNotNull);
    await auto.settings.save(enabled: false);
    expect(auto.outage, isNull);
    await auto.settings.save(enabled: true);
    expect(auto.outage, isNull, reason: '暂停以后重新数');

    // 没取到过一次，然后电脑睡了一觉，醒来又没取到：睡着的时间不算。
    await minute(const Duration(minutes: 11));
    await minute(const Duration(hours: 9));
    expect(auto.outage, isNull);
  });

  test('「停了多久」的写法：满一天按天，往下取整', () {
    String t(bool stopped, Duration d) => MoAutoText.outageNote(stopped: stopped, lasted: d);
    expect(t(true, const Duration(hours: 3, minutes: 59)), '摩多服务已 3 小时没有检查新集');
    expect(t(false, const Duration(hours: 23, minutes: 59)), '已 23 小时连不上摩多服务');
    expect(t(false, const Duration(hours: 47)), '已 1 天连不上摩多服务');
    expect(t(true, const Duration(days: 2)), '摩多服务已 2 天没有检查新集');
  });

  test('拉回来没有清单上那一条：过 1 小时、6 小时各再拉一次就算了；没核对过的不再拉', () async {
    random = 0;
    await subscribe(370);
    await start();
    rss.requests.clear();
    await publish(11, onSite: false);
    await minute(const Duration(minutes: 11));
    expect(pulls(), 1);
    for (var i = 0; i < 11; i++) {
      await minute(const Duration(minutes: 5));
    }
    expect(pulls(), 1);
    await minute(const Duration(minutes: 6));
    expect(pulls(), 2);
    // 中间重新打开也记得。
    await restart();
    for (var i = 0; i < 58; i++) {
      await minute(const Duration(minutes: 5));
    }
    expect(pulls(), 2);
    for (var i = 0; i < 6 * 60; i++) {
      await minute(const Duration(minutes: 5));
    }
    expect(pulls(), 3);

    await publish(12, onSite: false, maybe: true);
    for (var i = 0; i < 12 * 12; i++) {
      await minute(const Duration(minutes: 5));
    }
    expect(pulls(), 4);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('第二次拉到了就不再拉', () async {
    random = 0;
    await subscribe(370);
    await start();
    rss.requests.clear();
    final at = now;
    await publish(11, onSite: false);
    await minute(const Duration(minutes: 11));
    expect((pulls(), qb.torrents.length), (1, 0));
    rss.items = [release(11, at), ...rss.items];
    for (var i = 0; i < 12 * 10; i++) {
      await minute(const Duration(minutes: 5));
    }
    expect((pulls(), qb.torrents.length), (2, 1));
  });

  test('没拉成：按退避再拉；还没拉成就退出了，下次打开靠清单再比出来', () async {
    random = 0;
    await subscribe(370);
    await start();
    rss.requests.clear();
    await publish(11, maybe: true);
    rss.failWith = 503;
    await minute(const Duration(minutes: 11));
    expect(pulls(), 1);
    for (var i = 0; i < 25; i++) {
      await minute();
    }
    expect(pulls(), 1, reason: '半小时以后再试');
    await auto.idle();
    auto.dispose();
    now = now.add(const Duration(days: 9));
    await fakeDo('old');
    rss.failWith = null;
    await open();
    await start();
    await minute();
    expect((pulls(), qb.torrents.length), (2, 1));
  });

  test('等的时候别处已经拉到了：不再拉一遍；时间只差几分钟、手上已经有的也不拉', () async {
    random = 0.9;
    final s = await subscribe(370);
    await start();
    await publish(11);
    await minute(const Duration(minutes: 11));
    rss.requests.clear();
    await feeds.refresh(s.rule.feedIds.single);
    expect(pulls(), 1);
    for (var i = 0; i < 30; i++) {
      await minute();
    }
    expect((pulls(), qb.torrents.length), (1, 1));

    // 刚拉过、清单才看到，新装的第一次比：时间在余量里，但手上有这一条。
    now = now.add(const Duration(hours: 1));
    await publish(12);
    await feeds.refresh(s.rule.feedIds.single);
    await fakeDo('epoch');
    rss.requests.clear();
    for (var i = 0; i < 30; i++) {
      await minute();
    }
    expect((pulls(), qb.torrents.length), (0, 2));
  });

  test('本机定时检查开着：清单照读，自己也查', () async {
    await subscribe(370);
    await auto.settings.load();
    await auto.settings.save(checkHere: true);
    final had = await gets();
    await start();
    rss.requests.clear();
    for (var i = 0; i < 26; i++) {
      await minute(const Duration(minutes: 60));
    }
    expect(pulls(), greaterThan(0));
    expect(await gets(), greaterThan(had));
  });

  group('看不懂的清单', () {
    test('缺字段、类型不对、不是 JSON：当没取到；多出来的字段、坏掉的几行不管', () {
      expect(MoUpdateList.parse('<html>'), isNull);
      expect(MoUpdateList.parse('[]'), isNull);
      expect(MoUpdateList.parse('{"epoch":1,"latest":1,"since":0,"items":[]}'), isNull);
      expect(MoUpdateList.parse('{"epoch":"a","latest":1,"since":0}'), isNull);
      final l = MoUpdateList.parse('{"epoch":"a","latest":9,"since":2,"x":1,"items":['
          '{"m":1,"g":2,"n":9,"t":1797639011,"e":11.5,"p":null,"new":[]},{"m":"1"},7,{"m":1,"g":3,"n":4,"t":1797639011,"e":null,"p":1797638411}]}')!;
      expect((l.epoch, l.latest, l.since, l.spread), ('a', 9, 2, const Duration(minutes: 10)));
      expect(l.items.keys, ['mikan:1:2', 'mikan:1:3']);
      expect((l.items['mikan:1:2']!.episode, l.items['mikan:1:2']!.published, l.items['mikan:1:3']!.episode), (11.5, null, null));
    });
  });
}
