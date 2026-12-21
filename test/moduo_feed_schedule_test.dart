import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_schedule.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';

/// 定时检查订阅源的时间：拿样本里真实的发布时间和造出来的几种时间线，一次次推过去，数查了几次、每一集晚多久看到。
MoRuleCheck _check(String title, DateTime? at, {MoSkipReason? skip, String? detail}) => MoRuleCheck(
      entry: MoFeedEntry(item: MoFeedItem(title: title, published: at), release: moReleaseOfTitle(title)),
      skip: skip,
      detail: detail,
    );

const _interval = Duration(minutes: 30);
const _week = Duration(days: 7);

typedef _Run = ({double perWeek, double settled, Duration worst, int found});

/// 从第一集发布后不久订阅，一直到最后一集之后一周。[settled]：有三集以后（看得出规律了）平均一周几次。
_Run _simulate(List<DateTime> releases, {required int seed, Duration interval = _interval}) {
  final rnd = Random(seed);
  final all = [...releases]..sort();
  final start = all.first.add(Duration(minutes: rnd.nextInt(120))), end = all.last.add(_week);
  final settledFrom = all.length > 3 ? all[2] : end;
  var last = start, n = 0, settled = 0;
  var seen = all.where((t) => !t.isAfter(start)).length;
  final found = seen;
  var worst = Duration.zero, got = found;
  while (true) {
    var at = MoFeedSchedule.next(last: last, releases: [for (final t in all) if (!t.isAfter(last)) t], interval: interval, random: rnd.nextDouble());
    // 定时器一分钟看一次。
    final late = at.difference(last);
    expect(late, greaterThanOrEqualTo(interval), reason: '怎样都不比设置里的间隔勤');
    at = last.add(Duration(minutes: (late.inSeconds / 60).ceil()));
    if (at.isAfter(end)) break;
    last = at;
    n++;
    if (last.isAfter(settledFrom)) settled++;
    final now = all.where((t) => !t.isAfter(last)).length;
    for (final t in all.sublist(seen, now)) {
      if (last.difference(t) > worst) worst = last.difference(t);
      got++;
    }
    seen = now;
  }
  double weeks(Duration d) => d.inMinutes / _week.inMinutes;
  return (
    perWeek: n / weeks(end.difference(start)),
    settled: settledFrom == end ? 0 : settled / weeks(end.difference(settledFrom)),
    worst: worst,
    found: got,
  );
}

/// 换 20 组随机数各推一遍：次数取平均，晚多久取最坏的。
_Run _average(String name, List<DateTime> releases, {Duration interval = _interval}) {
  final runs = [for (var s = 0; s < 20; s++) _simulate(releases, seed: s, interval: interval)];
  expect(runs.map((r) => r.found), everyElement(releases.length), reason: '$name：一集不漏');
  double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / runs.length;
  final r = (
    perWeek: mean(runs.map((r) => r.perWeek)),
    settled: mean(runs.map((r) => r.settled)),
    worst: runs.map((r) => r.worst).reduce((a, b) => a > b ? a : b),
    found: releases.length,
  );
  // ignore: avoid_print
  print('[排程] $name：${releases.length} 集，一周 ${r.perWeek.toStringAsFixed(0)} 次（有规律以后 ${r.settled.toStringAsFixed(0)}），'
      '最晚 ${(r.worst.inMinutes / 60).toStringAsFixed(1)} 小时看到');
  return r;
}

void main() {
  final first = DateTime.utc(2026, 10, 9, 15, 30);
  List<DateTime> weekly(int n, [Map<int, Duration> shift = const {}]) =>
      [for (var i = 0; i < n; i++) first.add(_week * i + (shift[i] ?? Duration.zero))];
  const h = Duration(hours: 1);

  group('造的时间线', () {
    test('准点周更：一周从 336 次降八成以上；有规律以后在窗口里看到，和设置里的间隔一样快', () {
      final times = weekly(12);
      final r = _average('准点周更', times);
      expect(r.perWeek, lessThan(336 * 0.2));
      expect(r.settled, lessThan(336 * 0.2));
      expect(r.worst, lessThan(const Duration(hours: 3, minutes: 30)), reason: '头几集还看不出规律');

      // 第 4 集起：晚不过一个间隔加错开的一成。
      for (var s = 0; s < 20; s++) {
        final rnd = Random(s);
        var last = times[2].add(h);
        for (final t in times.skip(3)) {
          while (last.isBefore(t)) {
            last = MoFeedSchedule.next(last: last, releases: [for (final x in times) if (!x.isAfter(last)) x], interval: _interval, random: rnd.nextDouble());
          }
          expect(last.difference(t), lessThanOrEqualTo(const Duration(minutes: 33)));
        }
      }
    });

    test('每周早晚差几小时、有一集拖了一天：在窗口里照样快，窗口外最晚几小时', () {
      final r = _average('早晚不一', weekly(12, {2: h * 3, 3: -h * 2, 5: h * 5, 6: h * 26, 8: -h * 4, 10: h * 2}));
      expect(r.perWeek, lessThan(336 * 0.2));
      expect(r.worst, lessThan(const Duration(hours: 6, minutes: 40)));
    });

    test('停一周：窗口过了没来，按稍勤的查；再来的时候照样看到', () {
      final times = [for (var i = 0; i < 12; i++) if (i != 5) first.add(_week * i)];
      final r = _average('停一周', times);
      expect(r.perWeek, lessThan(336 * 0.2));
      expect(r.worst, lessThan(const Duration(hours: 3, minutes: 30)));
      // 该来没来：窗口关上以后 3 小时左右一次，不是 6 小时。
      final closed = times[4].add(_week + MoFeedSchedule.after + h);
      expect(MoFeedSchedule.next(last: closed, releases: times.take(5).toList(), interval: _interval, random: 0), closed.add(MoFeedSchedule.unsure));
    });

    test('一周两集：两个窗口都认', () {
      final times = [for (var i = 0; i < 8; i++) ...[first.add(_week * i), first.add(_week * i + const Duration(days: 3))]];
      final r = _average('一周两集', times);
      expect(r.perWeek, lessThan(336 * 0.25));
      final known = times.take(8).toList(), next = times[8];
      final quiet = next.subtract(const Duration(days: 2));
      expect(MoFeedSchedule.next(last: quiet, releases: known, interval: _interval, random: 0), quiet.add(MoFeedSchedule.quiet));
      expect(MoFeedSchedule.next(last: next, releases: known, interval: _interval, random: 0), next.add(_interval));
      final third = times[9].subtract(h);
      expect(MoFeedSchedule.next(last: third, releases: times.take(9).toList(), interval: _interval, random: 0), third.add(_interval));
    });

    test('补了 v2：按每一集最早那版算，下一周的窗口不动；不合规则的、没写时间的不算', () {
      String t(int ep, [String v = '']) => '[Group] Show - ${'$ep'.padLeft(2, '0')}$v [1080p]';
      final checks = [
        for (var i = 0; i < 4; i++) ...[
          _check(t(i + 1), first.add(_week * i), skip: MoSkipReason.inLibrary),
          _check(t(i + 1, 'v2'), first.add(_week * i + const Duration(days: 2)), skip: MoSkipReason.v2),
        ],
        _check('[Other] Show - 05 [1080p]', first.add(_week * 4), skip: MoSkipReason.notMatching, detail: 'group'),
        _check('[Group] Show [01-04 合集][1080p]', first.add(_week * 4), skip: MoSkipReason.notMatching, detail: 'batch'),
        _check(t(5), null),
      ];
      expect(MoFeedSchedule.releasesOf(checks), weekly(4));
    });

    test('一次出好几集的（补番、先行放送）算一次', () {
      final times = [first, first.add(const Duration(minutes: 1)), ...weekly(6).skip(1), first.add(_week * 5 + const Duration(minutes: 2))];
      final last = times.last.add(const Duration(days: 2));
      expect(MoFeedSchedule.next(last: last, releases: times, interval: _interval, random: 0), last.add(MoFeedSchedule.quiet));
    });

    test('条目太少、没有规律：按稍勤的；很久没有新集：按平时的', () {
      final last = first.add(const Duration(days: 1));
      expect(MoFeedSchedule.next(last: last, releases: const [], interval: _interval, random: 0), last.add(MoFeedSchedule.unsure));
      expect(MoFeedSchedule.next(last: last, releases: [first], interval: _interval, random: 0), last.add(MoFeedSchedule.unsure));
      final messy = [for (final d in [0, 2, 11, 13, 18]) first.add(Duration(days: d))];
      final m = messy.last.add(const Duration(days: 1));
      expect(MoFeedSchedule.next(last: m, releases: messy, interval: _interval, random: 0), m.add(MoFeedSchedule.unsure));
      final over = weekly(12).last.add(const Duration(days: 30));
      expect(MoFeedSchedule.next(last: over, releases: weekly(12), interval: _interval, random: 0), over.add(MoFeedSchedule.quiet));
    });

    test('设置里的间隔更久时照设置的，窗口里外都一样', () {
      final times = weekly(6);
      const six = Duration(hours: 6);
      final quiet = times.last.add(const Duration(days: 3)), open = times.last.add(_week);
      expect(MoFeedSchedule.next(last: quiet, releases: times, interval: six, random: 0), quiet.add(six));
      expect(MoFeedSchedule.next(last: open, releases: times, interval: six, random: 0), open.add(six));
      expect(_average('间隔设成 6 小时', weekly(12), interval: six).perWeek, lessThanOrEqualTo(28));
    });

    test('随机错开：同一时刻查过的，下一次各不相同；窗口打开的那一刻也不挤在一起', () {
      final times = weekly(6), rnd = Random(1);
      Set<DateTime> spread(DateTime last) =>
          {for (var i = 0; i < 100; i++) MoFeedSchedule.next(last: last, releases: times, interval: _interval, random: rnd.nextDouble())};
      Duration wide(Set<DateTime> s) {
        final all = s.toList()..sort();
        return all.last.difference(all.first);
      }

      expect(wide(spread(times.last.add(const Duration(days: 2)))), greaterThan(const Duration(minutes: 30)));
      expect(wide(spread(times.last.add(_week - MoFeedSchedule.before - h))), greaterThan(const Duration(minutes: 25)));
    });
  });

  test('样本里各字幕组真实的发布时间：一周降八成以上，一集不漏，最晚几小时', () {
    final series = <String, List<DateTime>>{};
    for (final (id, file) in [(4061, 'bangumi-multi-4061.html'), (641, 'bangumi-old-641.html')]) {
      final page = MoMikanParser.bangumiPage(id, File('test/fixtures/mikan/$file').readAsStringSync());
      for (final g in page.groups) {
        final times = MoFeedSchedule.releasesOf([for (final r in g.rows) _check(r.title, r.published)]);
        if (times.length >= 4) series['$id ${g.name}'] = times;
      }
    }
    expect(series.length, greaterThanOrEqualTo(15));
    final all = {for (final e in series.entries) e.key: _average(e.key, e.value)};
    final mean = all.values.map((r) => r.perWeek).reduce((a, b) => a + b) / all.length;
    final worst = all.values.map((r) => r.worst).reduce((a, b) => a > b ? a : b);
    // ignore: avoid_print
    print('[排程] ${all.length} 个字幕组平均一周 ${mean.toStringAsFixed(0)} 次，最多的 ${all.values.map((r) => r.perWeek).reduce(max).toStringAsFixed(0)} 次，'
        '最晚 ${(worst.inMinutes / 60).toStringAsFixed(1)} 小时');
    expect(mean, lessThan(336 * 0.2));
    expect(worst, lessThan(const Duration(hours: 6, minutes: 40)));
  });

  test('翻得快的订阅源（全站源）：看最早和最晚隔多久；没写时间的当翻得快；条目少的不算', () {
    List<MoFeedItem> items(int n, Duration step, {bool dated = true}) =>
        [for (var i = 0; i < n; i++) MoFeedItem(title: 'x$i', published: dated ? first.add(step * i) : null)];
    expect(MoFeedSchedule.rollsFast(items(100, const Duration(minutes: 20))), isTrue);
    expect(MoFeedSchedule.rollsFast(items(30, const Duration(hours: 12))), isFalse);
    expect(MoFeedSchedule.rollsFast(items(30, h, dated: false)), isTrue);
    expect(MoFeedSchedule.rollsFast(items(3, h)), isFalse);
  });
}
