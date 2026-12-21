import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';

/// 「库里已有这一集」比章节；自动下载和防护。
final _now = DateTime(2026, 11, 14, 12);

String _hash(String s) => (s.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0') * 5).substring(0, 40);

MoFeedEntry _e(String title, {int hoursAgo = 0}) => MoFeedEntry(
      item: MoFeedItem(
        title: title,
        guid: title,
        magnet: 'magnet:?xt=urn:btih:${_hash(title)}',
        infoHash: _hash(title),
        published: _now.subtract(Duration(hours: hoursAgo)),
      ),
      release: MoWorkInfo.of(title, const []).release,
    );

MoRule _rule() => MoRule(id: 'r1', followId: 'f1', aliases: const ['Show'], createdAt: _now, updatedAt: _now);

void main() {
  group('库里已有这一集：比章节', () {
    // 第二季：条目内 1–12 集，连续集数 13–24。
    final season2 = [
      for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 1000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble()),
      const MoBgmEpisode(id: 2001, type: 1, sort: 1, ep: 1), // SP 不算
    ];

    test('第二季接着编号的「- 13」和从 1 编号的「- 01」对上同一章', () {
      // 库里那一集是别的组发的「- 13」（绝对编号），识别时对上了第二季第 1 章。
      final lib = MoLibraryEpisodes(numbers: {13.0}, episodeIds: const {1001}, chapters: season2);
      expect(lib.has(1), isTrue); // 订阅源里的组写「- 01」
      expect(lib.has(13), isTrue); // 订阅源里的组也写绝对编号
      expect(lib.has(2), isFalse);
      expect(lib.has(14), isFalse);
    });

    test('只比数字时会漏判（改前的样子），没有章节缓存时退回数字', () {
      expect(MoLibraryEpisodes(numbers: {13.0}).has(1), isFalse);
      expect(MoLibraryEpisodes(numbers: {13.0}, episodeIds: const {1001}).has(13), isTrue);
      // 库里文件没对上章节：也只能比数字。
      expect(MoLibraryEpisodes(numbers: {5.0}, chapters: season2).has(5), isTrue);
      // 集号对不上任何一章（比如 99）：退回数字。
      expect(MoLibraryEpisodes(numbers: {99.0}, episodeIds: const {1001}, chapters: season2).has(99), isTrue);
    });

    test('另一台摩多上有的也算；一边的文件没对上章节，不影响另一边', () {
      const peer = {1002};
      final own = MoLibraryEpisodes(numbers: {5.0}, chapters: season2, peers: MoLibraryEpisodes(numbers: {14.0}, episodeIds: peer, chapters: season2));
      expect([own.has(5), own.has(2), own.has(14), own.has(3)], [true, true, true, false]);
      final other = MoLibraryEpisodes(numbers: {14.0}, episodeIds: peer, chapters: season2, peers: MoLibraryEpisodes(numbers: {5.0}, chapters: season2));
      expect([other.has(5), other.has(2), other.has(3)], [true, true, false]);
    });

    test('先认条目内集数，没有再认连续集数；SP 不算', () {
      expect(moChapterOf(season2, 5), 1005);
      expect(moChapterOf(season2, 17), 1005);
      expect(moChapterOf(season2, 30), isNull);
    });

    test('试运行用章节判断「媒体库里已有这一集」', () {
      final lib = MoLibraryEpisodes(numbers: {13.0}, episodeIds: const {1001}, chapters: season2);
      final checks = moEvaluateRule(_rule(), [_e('[G] Show - 01 [1080p].mkv'), _e('[G] Show - 02 [1080p].mkv')], library: lib);
      expect(checks.firstWhere((c) => c.entry.episode == 1).skip, MoSkipReason.inLibrary);
      expect(checks.firstWhere((c) => c.entry.episode == 2).willAdd, isTrue);
    });
  });

  group('看过的集不下', () {
    // 第二季：条目内 1–12 集，连续集数 13–24。
    final season2 = [
      for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 1000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble()),
      const MoBgmEpisode(id: 2001, type: 1, sort: 1, ep: 1),
    ];
    Map<double, MoSkipReason?> skips(List<String> titles, MoLibraryEpisodes library, {Set<double> added = const {}}) => {
          for (final c in moEvaluateRule(_rule(), [for (final t in titles) _e(t)], library: library, addedEpisodes: added)) c.entry.episode!: c.skip,
        };

    test('第二季两种编号都对上同一章', () {
      final lib = MoLibraryEpisodes(chapters: season2, watchedIds: const {1001, 1002});
      expect(skips(['[G] Show - 01 [1080p]', '[G] Show - 02 [1080p]', '[G] Show - 03 [1080p]'], lib), {1: MoSkipReason.watched, 2: MoSkipReason.watched, 3: null});
      expect(skips(['[G] Show - 13 [1080p]', '[G] Show - 14 [1080p]', '[G] Show - 15 [1080p]'], lib), {13: MoSkipReason.watched, 14: MoSkipReason.watched, 15: null});
    });

    test('换算不出来的当没看过：没有章节、集号对不上、番外', () {
      expect(const MoLibraryEpisodes(watchedIds: {1001}).watched(1), isFalse);
      final lib = MoLibraryEpisodes(chapters: season2, watchedIds: const {1001, 2001});
      expect([lib.watched(99), lib.watched(1.5), lib.watched(2)], [false, false, false]);
      expect(MoLibraryEpisodes(chapters: season2, watchedIds: const {2001}).watched(1), isFalse, reason: '看过的是番外 1');
    });

    test('两种编号分不清时当没看过：第二季有 24 集，「- 20」可能是第 20 集，也可能是接着编号的第 8 集', () {
      final long = [for (var i = 1; i <= 24; i++) MoBgmEpisode(id: 3000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble())];
      final lib = MoLibraryEpisodes(chapters: long, watchedIds: {for (var i = 1; i <= 10; i++) 3000 + i});
      expect(lib.watched(20), isFalse);
      expect(lib.watched(8), isTrue);
      expect(lib.watched(30), isFalse, reason: '接着编号的第 18 集');
    });

    test('库里有的、下过的照原来的写；修正版、几个版本分不出的，看过了都不用管', () {
      final lib = MoLibraryEpisodes(numbers: {13.0}, episodeIds: const {1001}, chapters: season2, watchedIds: const {1001, 1002, 1003, 1004});
      expect(
          skips(['[G] Show - 01 [1080p]', '[G] Show - 02 [1080p]', '[G] Show - 03v2 [1080p]', '[G] Show - 04 [1080p][CHS]', '[G] Show - 04 [1080p][CHT]'], lib, added: {2}),
          {1: MoSkipReason.inLibrary, 2: MoSkipReason.otherVersion, 3: MoSkipReason.watched, 4: MoSkipReason.watched});
    });
  });

  group('简体先到、繁体后到（自动下载的判断）', () {
    final t0 = _now;
    MoFeedEntry chs({int minutes = 0}) => MoFeedEntry(
          item: MoFeedItem(
            title: '[G] Show - 05 [1080p][CHS]',
            guid: 'chs',
            magnet: 'magnet:?xt=urn:btih:${'aa' * 20}',
            infoHash: 'aa' * 20,
            published: t0.add(Duration(minutes: minutes)),
          ),
          release: MoWorkInfo.of('[G] Show - 05 [1080p][CHS]', const []).release,
        );
    MoFeedEntry cht({int minutes = 90}) => MoFeedEntry(
          item: MoFeedItem(
            title: '[G] Show - 05 [1080p][CHT]',
            guid: 'cht',
            magnet: 'magnet:?xt=urn:btih:${'bb' * 20}',
            infoHash: 'bb' * 20,
            published: t0.add(Duration(minutes: minutes)),
          ),
          release: MoWorkInfo.of('[G] Show - 05 [1080p][CHT]', const []).release,
        );
    MoRule rule({MoScript? script, bool strict = false}) =>
        _rule().copyWith(versionPrefs: MoVersionPrefs(script: script), strictVersions: strict);
    MoRuleCheck one(List<MoRuleCheck> c, String guid) => c.firstWhere((x) => x.entry.item.guid == guid);

    test('偏好繁体（没开「只要选中的版本」）：简体先等 2 小时；繁体一到就下；等满了没来就下简体', () {
      final r = rule(script: MoScript.cht);
      final waiting = moEvaluateRule(r, [chs()], autoNow: t0.add(const Duration(hours: 1)));
      expect(waiting.single.skip, MoSkipReason.waitingPreferred);
      expect(waiting.single.waitUntil, t0.add(const Duration(hours: 2)));
      final arrived = moEvaluateRule(r, [chs(), cht()], autoNow: t0.add(const Duration(minutes: 95)));
      expect(one(arrived, 'cht').willAdd, isTrue);
      expect(one(arrived, 'chs').skip, MoSkipReason.otherVersion);
      final late = moEvaluateRule(r, [chs()], autoNow: t0.add(const Duration(hours: 2, minutes: 1)));
      expect(late.single.willAdd, isTrue);
      // 手动和试运行不等。
      expect(moEvaluateRule(r, [chs()]).single.willAdd, isTrue);
    });

    test('只要选中的版本（繁体）：简体一律不下，繁体来了下', () {
      final r = rule(script: MoScript.cht, strict: true);
      final only = moEvaluateRule(r, [chs()], autoNow: t0.add(const Duration(days: 1)));
      expect((only.single.skip, only.single.detail), (MoSkipReason.notMatching, 'script'));
      final both = moEvaluateRule(r, [chs(), cht()], autoNow: t0.add(const Duration(hours: 2)));
      expect(one(both, 'cht').willAdd, isTrue);
    });

    test('没有偏好：简体先到就下；繁体后到写「这一集已经有别的版本」；两个同时在、都还没下时要先出的那个', () {
      final r = rule();
      expect(moEvaluateRule(r, [chs()], autoNow: t0.add(const Duration(minutes: 1))).single.willAdd, isTrue);
      final later = moEvaluateRule(r, [chs(), cht()], autoNow: t0.add(const Duration(hours: 3)), addedEpisodes: {5});
      expect(one(later, 'cht').skip, MoSkipReason.otherVersion);
      final both = moEvaluateRule(r, [chs(), cht()], autoNow: t0.add(const Duration(hours: 3)));
      expect((one(both, 'chs').willAdd, one(both, 'cht').skip), (true, MoSkipReason.otherVersion));
    });
  });

  group('规则太宽还是积压', () {
    final chapters = [for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 1000 + i, type: 0, sort: i.toDouble(), ep: i.toDouble())];

    test('同一部番连着的很多集：积压，不算太宽', () {
      final c = [for (var i = 3; i <= 10; i++) _e('[G] Show - ${i.toString().padLeft(2, '0')} [1080p]')];
      expect(moAutoTooWide(_rule(), c, chapters: chapters), isNull);
    });

    test('集号超出本篇最大集号加 3：停，写第几集；不知道章节时不判', () {
      final c = [_e('[G] Show - 11 [1080p]'), _e('[G] Show - 25 [1080p]')];
      final r = moAutoTooWide(_rule(), c, chapters: chapters)!;
      expect(r.detail, '25');
      expect(MoAutoPause.outOfRangeOf(r.reason), '25');
      expect(moAutoTooWide(_rule(), [_e('[G] Show - 15 [1080p]')], chapters: chapters), isNull, reason: '12 + 3 以内');
      expect(moAutoTooWide(_rule(), c), isNull);
    });

    test('第二季接着编号（sort 13–24）：- 24 不算超出', () {
      final s2 = [for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 2000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble())];
      expect(moAutoTooWide(_rule(), [_e('[G] Show - 24 [1080p]')], chapters: s2), isNull);
    });

    test('按订阅源认的规则里混进别的番：停，写作品名；作品名对不上别名但是订阅源里的大多数时不算', () {
      final rule = MoRule(id: 'r2', followId: 'f1', aliases: const ['葬送的芙莉莲'], feedScoped: true, createdAt: _now, updatedAt: _now);
      final history = [for (var i = 1; i <= 4; i++) _e('[G] Sousou no Frieren - 0$i [1080p]')];
      final ok = [_e('[G] Sousou no Frieren - 05 [1080p]'), _e('[G] Sousou no Frieren - 06 [1080p]')];
      expect(moAutoTooWide(rule, ok, history: history), isNull);
      final mixed = [...ok, _e('[G] Kusuriya no Hitorigoto - 03 [1080p]')];
      final r = moAutoTooWide(rule, mixed, history: history)!;
      expect(MoAutoPause.otherWorkOf(r.reason), 'Kusuriya no Hitorigoto');
      expect(MoAutoPause.isTooWide(r.reason), isTrue);
    });

    test('不是按订阅源认的规则：作品名在进来之前就按别名筛过，不再判别的番', () {
      final c = [_e('[G] Show - 01 [1080p]'), _e('[G] Other - 01 [1080p]')];
      expect(moAutoTooWide(_rule(), c), isNull);
    });
  });
}
