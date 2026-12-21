import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 一个页面（或对话框）要的资源站内容。取数都在 [run] 里跑，客户端从 [current] 认出是哪一页要的，不用一层层往下传。
///
/// 页面关了 [cancel]：还没发的不发了，正在取的断开，不占着队列。几页都在要时，后打开的排在前面。
class MoPageRequests {
  MoPageRequests() : _order = ++_last;

  static int _last = 0;
  final int _order;
  final Completer<void> _left = Completer<void>();

  bool get cancelled => _left.isCompleted;
  Future<void> get whenCancelled => _left.future;

  void cancel() {
    if (!_left.isCompleted) _left.complete();
  }

  T run<T>(T Function() body) => runZoned(body, zoneValues: {MoPageRequests: this});

  static MoPageRequests? get current => Zone.current[MoPageRequests] as MoPageRequests?;
}

/// 要这份内容的页面已经关了。
class MoPageLeft implements Exception {
  const MoPageLeft();
  @override
  String toString() => 'MoPageLeft';
}

/// 一次没取到的情况：[connectivity] 连不上，[timedOut] 等太久没取完（这时 [connectivity] 也是 true）。
typedef MoSiteFailure = ({String reason, bool connectivity, bool timedOut});

class _Job {
  _Job(this.rank, this.run, this.fail);

  /// 大的先发：订阅源在后台查的是 0，不知道哪一页要的是 1，页面按打开的先后往上排。
  final int rank;
  final Future<void> Function() run;
  final void Function(Object error) fail;
}

/// 一个资源站的请求队列：一次只发一个，两次至少隔 [minInterval]；没取到以后冷却（30 秒起翻倍，最长 30 分钟，对方写了
/// `Retry-After` 就照它），冷却里不发。
class MoSiteQueue {
  MoSiteQueue({
    required this.minInterval,
    required this.unavailable,
    required this.log,
    required DateTime Function() clock,
    required Future<void> Function(Duration) delay,
  })  : _clock = clock,
        _delay = delay;

  final Duration minInterval;

  /// 没有发、或者断开了的请求，抛什么给调用方。
  final Exception Function(MoSiteFailure f) unavailable;

  /// 日志前面写的（`[MoMikan]`）。
  final String log;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  final List<_Job> _jobs = [];
  bool _draining = false;
  DateTime? _lastSent;
  int _failures = 0;
  DateTime? _coolingUntil;
  DateTime? _failedAt;
  bool _lastConnectivity = false;
  bool _lastTimedOut = false;

  /// 这次冷却是对方要求的（429、`Retry-After`）：用户亲手重试也要等。
  bool _askedToWait = false;

  /// 用户亲手重试的那一次最早什么时候发。
  DateTime? _notBefore;

  /// 用户亲手重试，离上一次失败至少隔这么久。
  static const retryGap = Duration(seconds: 3);
  static const _left = (reason: '离开了页面', connectivity: false, timedOut: false);

  DateTime? get coolingUntil => _coolingUntil;

  /// 排一个请求。[page]：哪一页要的；[background]：不是页面要的（订阅源自己定时查的），让页面的先发。
  Future<T> add<T>(Future<T> Function() run, {MoPageRequests? page, bool background = false}) {
    if (page?.cancelled ?? false) return Future.error(unavailable(_left));
    final c = Completer<T>();
    final zone = Zone.current;
    late final _Job job;
    job = _Job(background ? 0 : 1 + (page?._order ?? 0), () => zone.run(() async {
          try {
            c.complete(await run());
          } on MoPageLeft {
            c.completeError(unavailable(_left));
          } catch (e, st) {
            c.completeError(e, st);
          }
        }), c.completeError);
    _jobs.add(job);
    unawaited(page?.whenCancelled.then((_) {
      if (_jobs.remove(job)) job.fail(unavailable(_left));
    }));
    if (!_draining) unawaited(_drain());
    return c.future;
  }

  _Job _take() {
    var best = 0;
    for (var i = 1; i < _jobs.length; i++) {
      if (_jobs[i].rank > _jobs[best].rank) best = i;
    }
    return _jobs.removeAt(best);
  }

  Future<void> _drain() async {
    _draining = true;
    try {
      // 和调用方隔开一步：同一刻排进来的几个，先排好再挑。
      await null;
      while (_jobs.isNotEmpty) {
        final cooling = _coolingUntil;
        if (cooling != null && _clock().isBefore(cooling)) {
          _take().fail(unavailable((reason: '冷却中', connectivity: _lastConnectivity, timedOut: _lastTimedOut)));
          continue;
        }
        await _pace();
        // 等的时候页面可能关了，也可能有更急的排进来：等完再挑。
        if (_jobs.isEmpty) return;
        _lastSent = _clock();
        await _take().run();
      }
    } finally {
      _draining = false;
    }
  }

  /// 等够两次请求之间的间隔。
  Future<void> _pace() async {
    final now = _clock();
    final last = _lastSent, notBefore = _notBefore;
    _notBefore = null;
    var wait = last == null ? Duration.zero : minInterval - now.difference(last);
    if (notBefore != null) {
      final more = notBefore.difference(now);
      if (more > wait) wait = more < retryGap ? more : retryGap;
    }
    if (wait > Duration.zero) await _delay(wait);
  }

  /// 用户亲手点了「重试」「刷新」「搜索」：自己定的冷却不再拦，离上一次失败至少隔 [retryGap] 再发；对方要求的（429、
  /// `Retry-After`）照旧等。这一次再失败，冷却不因此变长。
  void retryByUser() {
    final until = _coolingUntil;
    if (until == null || _askedToWait || !_clock().isBefore(until)) return;
    _coolingUntil = null;
    _notBefore = _failedAt?.add(retryGap);
    if (_failures > 0) _failures--;
  }

  void markOk() {
    _failures = 0;
    _coolingUntil = null;
  }

  /// [why] 只进日志。
  void markFailed(String why, {required bool connectivity, bool timedOut = false, int? retryAfter, bool tooMany = false}) {
    _failures++;
    _lastConnectivity = connectivity;
    _lastTimedOut = timedOut;
    _failedAt = _clock();
    _askedToWait = tooMany || (retryAfter != null && retryAfter > 0);
    var wait = const Duration(seconds: 30) * math.pow(2, math.min(_failures - 1, 10)).toInt();
    if (wait > const Duration(minutes: 30)) wait = const Duration(minutes: 30);
    if (retryAfter != null && retryAfter > 0) {
      final asked = Duration(seconds: retryAfter);
      wait = asked > const Duration(minutes: 30) ? const Duration(minutes: 30) : asked;
    }
    _coolingUntil = _clock().add(wait);
    debugPrint('$log 没取到：$why；${wait.inSeconds} 秒内不再自动请求');
  }

  final Map<String, (Future<Object?>, MoPageRequests?)> _fetching = {};

  /// 同一份内容（[key]）正在取时等它，不再排一次。取它的那一页先关了、自己还开着，就自己取。
  Future<T> shared<T>(String key, Future<T> Function() fetch) async {
    final mine = MoPageRequests.current;
    while (true) {
      final busy = _fetching[key];
      if (busy == null) break;
      try {
        return await busy.$1 as T;
      } catch (_) {
        final left = busy.$2?.cancelled ?? false;
        if (!left || (mine?.cancelled ?? false)) rethrow;
      }
    }
    final f = fetch();
    _fetching[key] = (f, mine);
    try {
      return await f;
    } finally {
      if (identical(_fetching[key]?.$1, f)) _fetching.remove(key);
    }
  }

  /// 发一个请求，整个取完；[timeout] 管全程（连上、等回应、收内容）。到时间了、[page] 关了都断开连接，分别抛
  /// [TimeoutException] 和 [MoPageLeft]。
  static Future<http.Response> get(http.Client client, Uri uri,
      {required Map<String, String> headers, required Duration timeout, MoPageRequests? page}) async {
    final stop = Completer<void>();
    final req = http.AbortableRequest('GET', uri, abortTrigger: stop.future)..headers.addAll(headers);
    final got = client.send(req).then(http.Response.fromStream);
    try {
      return await (page == null ? got : Future.any([got, page.whenCancelled.then<http.Response>((_) => throw const MoPageLeft())]))
          .timeout(timeout);
    } on TimeoutException {
      stop.complete();
      rethrow;
    } on MoPageLeft {
      stop.complete();
      debugPrint('离开了页面，不取了：${uri.host}${uri.path}');
      rethrow;
    }
  }
}
