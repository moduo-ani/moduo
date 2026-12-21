import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_test_net_guard.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:sqflite/sqflite.dart';

// 摩多服务的新集清单：哪部番的哪个字幕组在蜜柑计划上有了新发布。所有人取到的都一样，请求里没有订了什么，也没有
// 谁在问。清单说有新的，才去拉那一个订阅源；取不到就等，不自己去资源站查。

/// 清单里的一行：一部番的一个字幕组，正好是一个蜜柑计划的订阅源。
@immutable
class MoUpdateItem {
  const MoUpdateItem({required this.mikan, required this.group, required this.n, required this.seen, this.episode, this.published, this.maybe = false});
  final int mikan;
  final int group;

  /// 这个订阅源最新一次发布的序号，只增不减。
  final int n;
  final double? episode;

  /// 服务端看到的时间、蜜柑计划上写的发布时间。
  final DateTime seen;
  final DateTime? published;

  /// 服务端没能核对是不是这部番。
  final bool maybe;

  String get siteKey => 'mikan:$mikan:$group';

  static DateTime? _time(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000) : null;

  static MoUpdateItem? _parse(Object? j) {
    if (j is! Map) return null;
    final m = j['m'], g = j['g'], n = j['n'], t = _time(j['t']), e = j['e'];
    if (m is! int || g is! int || n is! int || t == null) return null;
    return MoUpdateItem(
        mikan: m, group: g, n: n, seen: t, episode: e is num ? e.toDouble() : null, published: _time(j['p']), maybe: j['maybe'] == true);
  }
}

/// 一份清单。
@immutable
class MoUpdateList {
  const MoUpdateList({required this.epoch, required this.latest, required this.since, required this.spread, required this.items});

  /// 服务端重建过就会变，变了以后以前的序号都不作数。
  final String epoch;

  /// 最新的序号；比 [since] 还早的不在这一份里。
  final int latest;
  final int since;

  /// 知道有新的以后，随机等多久再去拉，最多这么久。
  final Duration spread;

  /// `mikan:<番剧号>:<字幕组号>` → 那一行。
  final Map<String, MoUpdateItem> items;

  /// 看不懂时 null。多出来不认识的字段不管。
  static MoUpdateList? parse(String body) {
    try {
      final j = jsonDecode(body);
      if (j is! Map) return null;
      final epoch = j['epoch'], latest = j['latest'], since = j['since'], spread = j['spread'], items = j['items'];
      if (epoch is! String || latest is! int || since is! int || items is! List) return null;
      final minutes = spread is num ? spread.toDouble().clamp(0.0, 180.0) : 10.0;
      return MoUpdateList(
        epoch: epoch,
        latest: latest,
        since: since,
        spread: Duration(seconds: (minutes * 60).round()),
        items: {for (final x in items) if (MoUpdateItem._parse(x) case final i?) i.siteKey: i},
      );
    } on FormatException {
      return null;
    }
  }
}

enum MoUpdatesState {
  ok,

  /// 和上次一样。
  same,

  /// 服务端自己说好久没检查了，带着上次检查的时间。
  stopped,

  /// 没取到：连不上、太忙、没开这个功能、看不懂。
  failed,
}

@immutable
class MoUpdatesReply {
  const MoUpdatesReply(this.state, {this.list, this.etag, this.checkedAt, this.why = ''});
  final MoUpdatesState state;
  final MoUpdateList? list;
  final String? etag;

  /// 服务端上次检查的时间。
  final DateTime? checkedAt;

  /// 没取到的原因，只进日志。
  final String why;
}

/// 取清单。地址用摩多服务的那几个，前一个连不上就试下一个；番剧资料来源选了别的也一样取。
class MoUpdatesClient {
  MoUpdatesClient({http.Client? client, List<Uri> Function()? bases, this.timeout = const Duration(seconds: 15)})
      : _client = client,
        _bases = bases ?? (() => MoNet.instance.moduo.apiBases());

  final http.Client? _client;
  final List<Uri> Function() _bases;
  final Duration timeout;

  static const path = '/v1/updates/mikan';
  static const allPath = '/v1/updates/mikan/all';

  /// [all]：一年内的全部；平时那份只有最近 7 天的。
  Future<MoUpdatesReply> fetch({bool all = false, String? etag}) async {
    final client = _client ?? MoNet.instance.client();
    var why = '没有地址';
    try {
      for (final base in _bases()) {
        if (_client == null && MoTestNetGuard.blocks(base.host)) continue;
        try {
          final r = await client.get(base.replace(path: '${base.path}${all ? allPath : path}'), headers: {
            'User-Agent': MoFeedClient.userAgent,
            'Accept': 'application/json',
            if (etag != null) 'If-None-Match': etag,
          }).timeout(timeout);
          final checked = _checked(r);
          if (r.statusCode == 304 && etag != null) return MoUpdatesReply(MoUpdatesState.same, etag: etag, checkedAt: checked);
          if (r.statusCode == 200) {
            final list = MoUpdateList.parse(utf8.decode(r.bodyBytes, allowMalformed: true));
            return list == null ? const MoUpdatesReply(MoUpdatesState.failed, why: '看不懂') : MoUpdatesReply(MoUpdatesState.ok, list: list, etag: r.headers['etag'], checkedAt: checked);
          }
          if (r.statusCode == 503 && checked != null) return MoUpdatesReply(MoUpdatesState.stopped, checkedAt: checked);
          why = '${r.statusCode}';
        } on Exception catch (e) {
          why = '${e.runtimeType}';
        }
      }
      return MoUpdatesReply(MoUpdatesState.failed, why: why);
    } finally {
      if (_client == null) client.close();
    }
  }

  static DateTime? _checked(http.Response r) {
    var s = int.tryParse(r.headers['x-moduo-checked'] ?? '');
    if (s == null && r.statusCode == 503) {
      try {
        final j = jsonDecode(r.body);
        if (j is Map && j['checked_at'] is int) s = j['checked_at'] as int;
      } on FormatException {
        // 正文不是 JSON：当没写。
      }
    }
    return s == null || s <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(s * 1000);
  }
}

class _Pull {
  _Pull(this.item, this.at, {this.again = false});
  final MoUpdateItem item;

  /// 什么时候去拉。
  final DateTime at;

  /// 第一次叫去拉的时刻；订阅源在这以后拉成过一次才算完。
  DateTime? sentAt;

  /// 上次拉回来没有那一条，再拉一次。
  final bool again;
}

/// 拉成了但没有清单上说的那条发布：过 1 小时、6 小时各再拉一次。
class _Again {
  const _Again(this.item, this.first, this.tries);
  final MoUpdateItem item;
  final DateTime first;
  final int tries;

  DateTime get at => first.add(MoUpdates.recheck[tries]);

  Map<String, Object?> toJson() => {
        'm': item.mikan,
        'g': item.group,
        'n': item.n,
        'e': item.episode,
        't': item.seen.millisecondsSinceEpoch ~/ 1000,
        'p': item.published == null ? null : item.published!.millisecondsSinceEpoch ~/ 1000,
        'first': first.millisecondsSinceEpoch,
        'tries': tries,
      };

  static _Again? parse(Object? j) {
    final item = MoUpdateItem._parse(j);
    if (item == null || j is! Map) return null;
    final first = j['first'], tries = j['tries'];
    if (first is! int || tries is! int || tries < 0 || tries >= MoUpdates.recheck.length) return null;
    return _Again(item, DateTime.fromMillisecondsSinceEpoch(first), tries);
  }
}

/// 读清单、和每个订阅源处理到的序号比、到时候去拉。由自动下载每分钟叫一次（[tick]）。
class MoUpdates extends ChangeNotifier {
  MoUpdates({MoUpdatesClient? client, Future<MoFeedStore> Function()? store, DateTime Function()? clock, double Function()? random})
      : client = client ?? MoUpdatesClient(),
        _store = store ?? MoFeedStore.instance,
        _clock = clock ?? DateTime.now,
        _random = random ?? Random().nextDouble;

  final MoUpdatesClient client;
  final Future<MoFeedStore> Function() _store;
  final DateTime Function() _clock;
  final double Function() _random;

  /// 多久取一次清单。
  static const every = Duration(minutes: 10);

  static const recheck = [Duration(hours: 1), Duration(hours: 6)];

  /// 按时间比时留的余量：两边的钟可能差一点。
  static const margin = Duration(minutes: 10);

  /// 单个字幕组的订阅源会比全站的晚出来：清单先看到的，拉的时候那边可能还没有。写了发布时间、手上又没有的，早这么久
  /// 以内都再拉一次。
  static const feedLate = Duration(days: 1);

  /// 平时那份清单管 7 天，留半天余量。
  static const window = Duration(days: 6, hours: 12);

  /// 连着这么久没有新集的消息才告诉用户。
  static const tellAfter = Duration(hours: 3);

  static const _key = 'updates.mikan';

  /// 蜜柑计划的订阅源才有清单。
  static bool covers(MoFeed feed) => feed.origin == 'site:mikan' && feed.siteKey != null;

  bool _loaded = false;
  bool _busy = false;
  DateTime? _askedAt;
  String? _etag;
  MoUpdateList? _list;

  String? _epoch;

  /// 清单看到哪个序号了。
  int? _latest;

  /// 订阅源 id → 处理到的序号。拉成了才记，没拉成的下次比清单时还会出来。
  final Map<String, int> _done = {};
  final Map<String, _Pull> _pulls = {};
  final Map<String, _Again> _again = {};
  String _saved = '';

  DateTime? _stoppedSince;
  DateTime? _failedSince;

  /// 这么久没有新集的消息了：[stopped] 是服务端说自己没检查，否则是连不上。不到 [tellAfter] 时 null。
  ({bool stopped, Duration lasted})? outage() {
    final now = _clock();
    for (final (since, stopped) in [(_failedSince, false), (_stoppedSince, true)]) {
      if (since == null) continue;
      final lasted = now.difference(since);
      if (lasted >= tellAfter) return (stopped: stopped, lasted: lasted);
    }
    return null;
  }

  /// 不用读了（全部暂停、没有开着自动下载的订阅）：约好去拉的不算了，以后再开时从头比。
  void rest() {
    _pulls.clear();
    if (_stoppedSince == null && _failedSince == null) return;
    _stoppedSince = _failedSince = null;
    notifyListeners();
  }

  /// 到点了就取清单、去拉该拉的。[wanted] 是开着自动下载的订阅在用的蜜柑计划订阅源，一个都没有时清单也不取；[pull]
  /// 去拉几个订阅源，拉完（不管成没成）才返回，没拉成的每次都会再报给它，隔多久再试由它定。
  Future<void> tick({required List<MoFeedView> Function() wanted, required Future<void> Function(List<String> ids) pull}) async {
    if (_busy) return;
    _busy = true;
    try {
      await _load();
      Map<String, MoFeedView> look() {
        final feeds = {for (final v in wanted()) v.feed.id: v};
        // 没人要了的不再记：以后又要时按时间比，免得隔得太久、平时那份清单里已经没有它。
        for (final m in [_done, _pulls, _again]) {
          m.removeWhere((id, _) => !feeds.containsKey(id));
        }
        return feeds;
      }

      var feeds = look();
      if (feeds.isEmpty) {
        rest();
        return;
      }
      _settle(feeds);
      final now = _clock();
      final asked = _askedAt;
      if (asked == null || now.isBefore(asked) || !now.isBefore(asked.add(every))) {
        _askedAt = now;
        await _ask(feeds, asked);
        feeds = look();
      }
      for (final e in _again.entries) {
        if (!_pulls.containsKey(e.key) && !e.value.at.isAfter(now)) _pulls[e.key] = _Pull(e.value.item, e.value.at, again: true);
      }
      final at = _clock();
      final due = [for (final e in _pulls.entries) if (!e.value.at.isAfter(at)) e.key];
      if (due.isNotEmpty) {
        for (final id in due) {
          _pulls[id]!.sentAt ??= at;
        }
        await pull(due);
        _settle(look());
      }
      await _save();
    } finally {
      _busy = false;
    }
  }

  Future<void> _ask(Map<String, MoFeedView> feeds, DateTime? before) async {
    final r = await client.fetch(etag: _etag);
    switch (r.state) {
      case MoUpdatesState.ok || MoUpdatesState.same:
        _stoppedSince = _failedSince = null;
        if (r.list != null) {
          _list = r.list;
          _etag = r.etag;
        }
        if (_list != null) await _compare(_list!, feeds);
      case MoUpdatesState.stopped:
        _stoppedSince = r.checkedAt;
        _failedSince = null;
      case MoUpdatesState.failed:
        // 中间隔了很久没问过（电脑睡了一觉）：从现在重新算，那段时间不能说是连不上。
        final gap = before == null || _askedAt!.difference(before).abs() > every * 3;
        if (_failedSince == null || gap) {
          _failedSince = _askedAt;
          debugPrint('[MoUpdates] 清单没取到：${r.why}');
        }
    }
    notifyListeners();
  }

  Future<void> _compare(MoUpdateList list, Map<String, MoFeedView> feeds) async {
    final now = _clock();
    if (_epoch != list.epoch) {
      // 服务端重建过，或者第一次取：以前的序号都不作数，按时间比。
      _done.clear();
      _pulls.clear();
      _again.clear();
      _latest = null;
      _epoch = list.epoch;
    }
    // 平时那份只有最近 7 天：隔得更久的，取一次全部的。
    final behind = (_latest != null && _latest! < list.since) ||
        feeds.entries.any((e) {
          final ok = e.value.feed.lastOk;
          return !_done.containsKey(e.key) && !_pulls.containsKey(e.key) && (ok == null || now.difference(ok) > window);
        });
    var items = list.items;
    var whole = true;
    if (behind) {
      final all = (await client.fetch(all: true)).list;
      if (all != null && all.epoch == list.epoch) {
        items = {...all.items, ...list.items};
      } else {
        whole = false; // 没取到：先处理这 7 天的，下次再取。
      }
    }
    for (final MapEntry(key: id, value: v) in feeds.entries) {
      final item = items[v.feed.siteKey], done = _done[id], had = _pulls[id];
      if (had != null && !had.again && (item == null || had.item.n == item.n)) continue;
      if (item == null) {
        if (whole && done == null) _done[id] = list.latest;
        continue;
      }
      final ok = v.feed.lastOk;
      final since = ok?.subtract(item.published == null ? margin : feedLate);
      final old = done != null ? item.n <= done : since != null && (item.seen.isBefore(since) || _got(v, item));
      if (old) {
        _done[id] ??= item.n;
        continue;
      }
      // 大家都看到了这一条，随机错开，别一起去拉。已经约好、还没去的照原来的时间。
      final at = now.add(list.spread * _random());
      _pulls[id] = _Pull(item, had != null && had.sentAt == null && had.at.isBefore(at) ? had.at : at);
      _again.remove(id);
    }
    if (whole) _latest = list.latest;
  }

  /// 拉成了的记下序号，看看有没有清单上说的那一条。
  void _settle(Map<String, MoFeedView> feeds) {
    for (final id in [..._pulls.keys]) {
      final p = _pulls[id]!, v = feeds[id];
      if (v == null) continue;
      final ok = v.feed.lastOk, sent = p.sentAt;
      // 等的时候别处已经拉到了（打开番剧页、手动刷新）：不用再拉。
      if (_got(v, p.item)) {
        _pulls.remove(id);
        _again.remove(id);
        _done[id] = p.item.n;
        continue;
      }
      if (sent == null || ok == null || ok.isBefore(sent)) continue;
      _pulls.remove(id);
      _done[id] = p.item.n;
      final had = _again.remove(id);
      if (p.item.maybe || _has(v, p.item)) continue;
      final tries = p.again && had != null ? had.tries + 1 : 0;
      if (tries < recheck.length) _again[id] = _Again(p.item, p.again && had != null ? had.first : ok, tries);
    }
  }

  /// 已经拉到了清单上说的那一条（按发布时间认，清单没写发布时间时不算）。
  static bool _got(MoFeedView v, MoUpdateItem item) => item.published != null && _has(v, item);

  static bool _has(MoFeedView v, MoUpdateItem item) {
    final items = v.items ?? const <MoFeedItem>[];
    final p = item.published;
    if (p != null) return items.any((i) => i.published != null && i.published!.difference(p).inSeconds.abs() <= 60);
    final e = item.episode;
    return e == null || items.any((i) => moReleaseOfTitle(i.title).episode == e);
  }

  // ------------------------------------------------------------------ 存在本机

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final rows = await (await _store()).db.query('kv', where: 'key = ?', whereArgs: [_key]);
      if (rows.isEmpty) return;
      final text = rows.first['value']! as String;
      final j = jsonDecode(text) as Map;
      final epoch = j['epoch'] as String, latest = j['latest'] as int?;
      final done = {for (final e in (j['done'] as Map).entries) e.key as String: e.value as int};
      final again = {for (final e in (j['again'] as Map).entries) if (_Again.parse(e.value) case final a?) e.key as String: a};
      _epoch = epoch;
      _latest = latest;
      _done.addAll(done);
      _again.addAll(again);
      _saved = text;
    } catch (e) {
      debugPrint('[MoUpdates] 上次看到哪没读出来，按时间比：${e.runtimeType}');
    }
  }

  Future<void> _save() async {
    if (_epoch == null) return;
    // 还没拉成的，重新打开以后要从清单里再比出来：序号只记到它们前面，隔得太久时才知道要取全部的。
    var latest = _latest;
    for (final p in _pulls.values) {
      if (!p.again && latest != null && p.item.n <= latest) latest = p.item.n - 1;
    }
    final text = jsonEncode({
      'epoch': _epoch,
      'latest': latest,
      'done': _done,
      'again': {for (final e in _again.entries) e.key: e.value.toJson()},
    });
    if (text == _saved) return;
    try {
      await (await _store()).db.insert('kv', {'key': _key, 'value': text}, conflictAlgorithm: ConflictAlgorithm.replace);
      _saved = text;
    } catch (e) {
      debugPrint('[MoUpdates] 看到哪没存成：${e.runtimeType}');
    }
  }
}
