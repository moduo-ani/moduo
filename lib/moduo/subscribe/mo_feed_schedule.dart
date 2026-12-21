import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';

/// 定时检查订阅源：下一次什么时候去拉。平时少查，快到该出新集的时候才照设置里的间隔查。
///
/// 「该出」看的是这条订阅自己以往几集的发布时间，加整数周；不看放送日期：字幕组比放送晚多少各不相同，有的当晚出，有的
/// 晚几天，以往的发布时间已经把它算进去了。订阅源一次给出一季的条目，不用另外存。
abstract final class MoFeedSchedule {
  /// 平时隔多久。
  static const quiet = Duration(hours: 6);

  /// 看不出规律的（刚开播、条目太少、时早时晚）、该来没来的。
  static const unsure = Duration(hours: 3);

  /// 从上周同一时间提前这么久开始勤查，到推后这么久为止。准时的字幕组每周多在前后 5 小时以内。
  static const before = Duration(hours: 6);
  static const after = Duration(hours: 12);

  static const _week = Duration(days: 7);

  /// 几集隔不到这么久的算一次（补发、一次发几集）。
  static const _together = Duration(hours: 12);

  /// 看最近这么久的；这么久没有新集的当完结了，照平时的来。
  static const _recent = Duration(days: 28);

  /// 提前来的：早于窗口中间不到这么多的，也算这一次已经来了。
  static const _early = Duration(hours: 18);

  /// 加上随机错开：多等最多一成。
  static Duration spread(Duration d, double random) => d + d * (0.1 * random);

  /// 每一集最早什么时候发布，从早到晚。只算合规则的：先到的不是要的分辨率，就还不算来了。
  static List<DateTime> releasesOf(List<MoRuleCheck> checks) {
    final first = <double, DateTime>{};
    for (final c in checks) {
      final ep = c.entry.episode, at = c.entry.item.published;
      if (ep == null || at == null || c.skip == MoSkipReason.notMatching || c.skip == MoSkipReason.noLink) continue;
      final had = first[ep];
      if (had == null || at.isBefore(had)) first[ep] = at;
    }
    return first.values.toList()..sort();
  }

  /// [last] 拉过以后下一次什么时候拉。[releases] 见 [releasesOf]；[interval] 是设置里的间隔，怎样都不比它勤；
  /// [random] 在 0 到 1 之间，每次拉完换一个。
  static DateTime next({required DateTime last, required List<DateTime> releases, required Duration interval, required double random}) {
    DateTime by(Duration d) => last.add(spread(d > interval ? d : interval, random));
    final drops = _drops([for (final t in releases) if (!t.isAfter(last)) t]);
    if (drops.length < 3) return by(unsure);
    final newest = drops.last;
    if (last.difference(newest) > _recent) return by(quiet);
    // 最近三次里有两次是照规律来的，才算有规律。
    final from = drops.length > 3 ? drops.length - 3 : 1;
    final onTime = [for (var i = from; i < drops.length; i++) if (_expected(drops.sublist(0, i), drops[i])) true].length;
    if (onTime < 2) return by(unsure);

    var at = by(last.isAfter(newest.add(_week + after)) ? unsure : quiet);
    for (final d in drops) {
      for (var t = d.add(_week); !t.isAfter(newest.add(_recent + _week)); t = t.add(_week)) {
        if (newest.isAfter(t.subtract(_early))) continue; // 这一次已经来了
        final open = t.subtract(before), close = t.add(after);
        if (!last.isBefore(open) && last.isBefore(close)) return by(interval);
        if (!open.isAfter(last)) continue;
        // 窗口对谁都是同一刻打开：随机错开，别一起来。
        final start = open.add(interval * random), soonest = by(interval);
        final first = start.isAfter(soonest) ? start : soonest;
        if (first.isBefore(at)) at = first;
      }
    }
    return at;
  }

  /// 翻得快的订阅源（粘贴的全站源）：几天就换一遍，查得少会漏，一直照设置里的间隔。
  static bool rollsFast(List<MoFeedItem> items) {
    if (items.length < 10) return false;
    final times = [for (final i in items) if (i.published != null) i.published!]..sort();
    return times.length < 2 || times.last.difference(times.first) < _week;
  }

  static List<DateTime> _drops(List<DateTime> times) {
    final out = <DateTime>[];
    DateTime? prev;
    for (final t in [...times]..sort()) {
      if (prev == null || t.difference(prev) >= _together) out.add(t);
      prev = t;
    }
    return out.isEmpty ? out : [for (final t in out) if (out.last.difference(t) <= _recent) t];
  }

  static bool _expected(List<DateTime> earlier, DateTime t) {
    for (final d in earlier) {
      for (var at = d.add(_week); !at.isAfter(t.add(before)); at = at.add(_week)) {
        if (!t.isBefore(at.subtract(before)) && !t.isAfter(at.add(after))) return true;
      }
    }
    return false;
  }
}
