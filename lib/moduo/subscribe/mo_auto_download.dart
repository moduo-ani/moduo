import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 自动下载的设置。
class MoAutoSettings extends ChangeNotifier {
  static const enabledKey = 'moduo_auto_enabled';
  static const perRoundKey = 'moduo_auto_per_round';
  static const perRuleKey = 'moduo_auto_per_rule';
  static const totalCapKey = 'moduo_auto_total_cap';
  static const minFreeKey = 'moduo_auto_min_free_gb';
  static const intervalKey = 'moduo_auto_interval_min';
  static const waitKey = 'moduo_auto_prefer_wait_min';

  /// 「总开关默认开」已经生效过。
  static const defaultOnKey = 'moduo_auto_default_on';

  /// 总开关，默认开；关掉就是暂停全部订阅的自动下载。
  bool enabled = true;

  bool _defaultOnDone = true;
  bool _openedByDefault = false;

  /// 总开关以前默认关。还没有 [defaultOnKey] 标记的设置要转一次：存着「关」的也改成开，由
  /// [MoAutoDownloader.attach] 做完以后调 [finishDefaultOn] 记下；之后用户再关，就一直关着。
  bool get needsDefaultOn => _loaded && !_defaultOnDone;

  /// 这一次转换把总开关从关变成了开（原来就开着的不算）。
  bool get openedByDefault => needsDefaultOn && _openedByDefault;

  /// 每轮全局最多加几条。
  int perRound = 3;

  /// 单条订阅每轮最多加几条。
  int perRule = 2;

  /// 新订阅的累计上限默认值。
  int defaultTotalCap = MoRule.defaultTotalCap;

  /// qBittorrent 默认保存位置那块盘剩不到这么多 GB 时全部不加。
  int minFreeGb = 10;

  /// 每个订阅源至少隔多久拉一次（分钟，至少 30）。
  int intervalMinutes = 30;

  /// 到的这条不合版本偏好时，等合偏好的版本多久（分钟）。
  int preferWaitMinutes = 120;

  bool _loaded = false;
  bool get loaded => _loaded;

  Duration get preferWait => Duration(minutes: preferWaitMinutes);
  Duration get interval => Duration(minutes: intervalMinutes < 30 ? 30 : intervalMinutes);
  int get minFreeBytes => minFreeGb * 1024 * 1024 * 1024;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final stored = p.getBool(enabledKey);
    _defaultOnDone = p.getBool(defaultOnKey) ?? false;
    _openedByDefault = stored != true;
    enabled = _defaultOnDone ? stored ?? true : true;
    perRound = p.getInt(perRoundKey) ?? 3;
    perRule = p.getInt(perRuleKey) ?? 2;
    defaultTotalCap = p.getInt(totalCapKey) ?? MoRule.defaultTotalCap;
    minFreeGb = p.getInt(minFreeKey) ?? 10;
    intervalMinutes = p.getInt(intervalKey) ?? 30;
    preferWaitMinutes = p.getInt(waitKey) ?? 120;
    _loaded = true;
    notifyListeners();
  }

  Future<void> finishDefaultOn() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(enabledKey, enabled);
    await p.setBool(defaultOnKey, true);
    _defaultOnDone = true;
  }

  Future<void> save({bool? enabled, int? perRound, int? perRule, int? defaultTotalCap, int? minFreeGb, int? intervalMinutes, int? preferWaitMinutes}) async {
    final p = await SharedPreferences.getInstance();
    if (enabled != null) {
      await p.setBool(enabledKey, this.enabled = enabled);
      // 用户自己定过了，不再转。
      await p.setBool(defaultOnKey, true);
      _defaultOnDone = true;
    }
    if (perRound != null) await p.setInt(perRoundKey, this.perRound = perRound.clamp(1, 50));
    if (perRule != null) await p.setInt(perRuleKey, this.perRule = perRule.clamp(1, 50));
    if (defaultTotalCap != null) await p.setInt(totalCapKey, this.defaultTotalCap = defaultTotalCap.clamp(1, 9999));
    if (minFreeGb != null) await p.setInt(minFreeKey, this.minFreeGb = minFreeGb.clamp(0, 100000));
    if (intervalMinutes != null) await p.setInt(intervalKey, this.intervalMinutes = intervalMinutes < 30 ? 30 : intervalMinutes);
    if (preferWaitMinutes != null) await p.setInt(waitKey, this.preferWaitMinutes = preferWaitMinutes.clamp(0, 24 * 60));
    notifyListeners();
  }
}

/// 一轮里整体为什么一条都没加（恢复后自己继续，不写进规则）。
enum MoAutoBlock {
  /// 连不上 qBittorrent。
  qbit,

  /// 选的 qBittorrent 程序找不到。
  qbitMissing,

  /// qBittorrent 只是没在运行（和真连不上分开写）。
  qbitIdle,

  /// 默认保存位置那块盘空间不够。
  disk,
}

/// 停下一条订阅的原因（写进 `rules.paused_reason`，用户看过可以重新打开）。
abstract final class MoAutoPause {
  /// 到了累计上限。
  static const cap = 'cap';

  /// 这一轮匹配到太多条（`tooMany:N`）。现在不再写（积压不算规则太宽），只读以前存下的。
  static String tooMany(int n) => 'tooMany:$n';
  static int? tooManyCount(String? reason) =>
      reason != null && reason.startsWith('tooMany:') ? int.tryParse(reason.substring(8)) : null;

  /// 匹配到别的番（`otherWork:作品名`）。
  static String otherWork(String title) => 'otherWork:$title';
  static String? otherWorkOf(String? reason) =>
      reason != null && reason.startsWith('otherWork:') ? reason.substring(10) : null;

  /// 匹配到超出这部番集数的条目（`outOfRange:集号`）。
  static String outOfRange(String ep) => 'outOfRange:$ep';
  static String? outOfRangeOf(String? reason) =>
      reason != null && reason.startsWith('outOfRange:') ? reason.substring(11) : null;

  /// 是不是「规则可能匹配错了」那一类（进详情时条目不默认勾）。
  static bool isTooWide(String? reason) =>
      tooManyCount(reason) != null || otherWorkOf(reason) != null || outOfRangeOf(reason) != null;
}

/// 这一轮「会加」的新条目（一集一条）是不是匹配错了：
/// - 按订阅源认的规则里出现别的番：作品名不在别名里、也不是这个订阅源里最常见的那个作品名；
/// - 知道这部番的章节时，集号大于本篇最大的集号（`ep`、`sort` 取大的）加 3：多半是别的季、合集或认错了番。
/// 都不是时返回 null：集多只是积压，照每轮上限慢慢下。
({String reason, String detail})? moAutoTooWide(
  MoRule rule,
  List<MoFeedEntry> candidates, {
  List<MoFeedEntry> history = const [],
  List<MoBgmEpisode>? chapters,
}) {
  if (candidates.isEmpty) return null;
  // 按番剧认的规则（别的资源站）不用这一条：试运行已经按作品名、季号、集数范围筛过。
  if (rule.feedScoped) {
    final aliases = {for (final a in rule.aliases) moNormalizeWork(a)};
    final counts = <String, int>{};
    for (final e in [...history, ...candidates]) {
      final t = e.release.title;
      if (t != null && t.trim().isNotEmpty) counts.update(moNormalizeWork(t), (n) => n + 1, ifAbsent: () => 1);
    }
    String? main;
    for (final MapEntry(key: t, value: n) in counts.entries) {
      if (main == null || n > counts[main]!) main = t;
    }
    for (final e in candidates) {
      final t = e.release.title;
      if (t == null || t.trim().isEmpty) continue;
      final k = moNormalizeWork(t);
      // 老订阅的别名是按旧的解析结果存的：几种写法有一个对得上就不算别的番。
      if (k != main && !e.titleKeys.any(aliases.contains)) {
        final w = e.workTitle ?? t.trim();
        return (reason: MoAutoPause.otherWork(w), detail: w);
      }
    }
  }
  final main = [for (final e in chapters ?? const <MoBgmEpisode>[]) if (e.isMain) e];
  if (main.isNotEmpty) {
    var last = 0.0;
    for (final e in main) {
      for (final v in [e.ep, e.sort]) {
        if (v != null && v > last) last = v.toDouble();
      }
    }
    for (final e in candidates) {
      final ep = e.episode;
      if (ep != null && last > 0 && ep > last + 3) {
        final s = moFormatEpisodeNumber(ep);
        return (reason: MoAutoPause.outOfRange(s), detail: s);
      }
    }
  }
  return null;
}

/// 自动下载跳过的原因（记录里的 `reason`）。
abstract final class MoAutoSkip {
  static const tooMany = 'auto_too_many';
  static const otherWork = 'auto_other_work';
  static const outOfRange = 'auto_out_of_range';
  static const cap = 'auto_cap';
  static const disk = 'auto_disk';
  static const qbit = 'auto_qbit';
  static const qbitIdle = 'auto_qbit_idle';
}

/// 一条订阅在这一轮里怎么样（订阅页看得出在等什么）。
class MoAutoRuleStatus {
  const MoAutoRuleStatus(
      {this.added = 0, this.left = 0, this.waiting = const [], this.picks = 0, this.diskUnchecked = false, this.blockedByDisk = false});

  /// 这一轮加了几条。
  final int added;

  /// 积压：这一轮因为每轮上限没加、留到下一轮的新集数。
  final int left;

  /// 在等偏好版本的（集号、等到什么时候）。
  final List<({double episode, DateTime until})> waiting;

  /// 有多个版本、要你挑的集数。
  final int picks;

  /// 保存位置和默认保存路径不在同一块盘：查不了剩余空间，照常加。
  final bool diskUnchecked;

  /// 空间不够，这条没加（保存位置在默认那块盘上）。
  final bool blockedByDisk;
}

/// 自动下载。
///
/// - **只在总开关开着、且至少有一条订阅开着自动下载时才有定时器**；每分钟看一次哪些订阅源到点了
///   （每个订阅源至少隔 [MoAutoSettings.interval]，出错按 [MoFeedClient.backoff] 退避），拉了就算一轮。
///   窗口关到托盘时照常；摩多完全退出就不拉，下次启动时订阅源里还在的新条目会补上（第一轮）。
/// - 只加 `auto_since` 之后发布的；同一集只下一个，版本有歧义的、在等偏好版本的不加。
/// - **防护全部只停「新加任务」**：每轮全局 / 单条上限（多出的是积压，下一轮接着下）、单条累计上限（到了停这条）、
///   匹配到别的番或集号超出这部番（[moAutoTooWide]，一条都不加、停这条）、剩余空间（默认盘不够时不加；保存位置不在默认盘上的
///   写明查不了，照常加）、qBittorrent 连不上或程序找不到（不加，恢复后自己继续）。**不暂停、不删除、
///   不重新校验任何已有任务**（保证做种）。
/// - 加任务走已有的添加（分类、标签、保存位置、种子地址摩多自己取、加完核实），不带分享率、做种时间、
///   限速参数；「补充 Tracker」开着时照它的规矩补。
class MoAutoDownloader extends ChangeNotifier {
  MoAutoDownloader({
    MoSubscriptions? subs,
    MoFeeds? feeds,
    MoDownloads? downloads,
    MoAutoSettings? settings,
    DateTime Function()? clock,
    Timer Function(Duration every, void Function() tick)? timer,
  })  : _subs = subs,
        _feeds = feeds,
        _downloads = downloads,
        settings = settings ?? MoAutoSettings(),
        _clock = clock ?? DateTime.now,
        _timerOf = timer ?? ((d, f) => Timer.periodic(d, (_) => f()));

  static MoAutoDownloader? _instance;
  static MoAutoDownloader get instance => _instance ??= MoAutoDownloader();
  @visibleForTesting
  static set debugInstance(MoAutoDownloader? v) => _instance = v;

  final MoSubscriptions? _subs;
  final MoFeeds? _feeds;
  final MoDownloads? _downloads;
  final MoAutoSettings settings;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timerOf;

  MoSubscriptions get subs => _subs ?? MoSubscriptions.instance;
  MoFeeds get feeds => _feeds ?? MoFeeds.instance;
  MoDownloads get downloads => _downloads ?? MoDownloads.instance;

  /// 以前一轮匹配到超过这么多条就停下这条订阅；现在积压不再停（[moAutoTooWide]），留着给旧的说明和测试对数。
  static const tooManyThreshold = 5;
  static const tick = Duration(minutes: 1);

  Timer? _timer;
  bool _attached = false;
  bool _disposed = false;
  Future<void>? _running;

  /// 测试用：等正在跑的这一轮跑完（没有在跑时马上返回）。
  @visibleForTesting
  Future<void> idle() => _running ?? Future.value();

  /// 测试用：现在有没有定时器。
  @visibleForTesting
  bool get hasTimer => _timer != null;

  /// 上一轮整体被挡住的原因；没挡住时 null。
  MoAutoBlock? block;

  /// 上一轮看到的默认保存位置那块盘的剩余空间（字节，qBittorrent 没给时 null）和够不够。
  int? freeBytes;
  bool diskLow = false;

  /// 现在有没有在跑（总开关开着、至少一条订阅开着自动下载）。
  bool get active => _active;

  /// 开着自动下载的订阅有几条（不管总开关）。
  int get autoCount => subs.subscriptions.where((s) => s.rule.auto && !s.rule.deleted).length;

  /// 下一次去看订阅源大概是什么时候（开着自动下载的订阅用到的订阅源里最早到点的那个）；没在跑时 null。
  DateTime? nextCheckAt() {
    if (!_active) return null;
    final now = _clock();
    final ids = {for (final s in subs.subscriptions) if (s.rule.auto && !s.rule.deleted) ...s.rule.feedIds};
    DateTime? next;
    for (final v in feeds.feeds) {
      if (!ids.contains(v.feed.id)) continue;
      final last = v.feed.lastFetch;
      final at = last == null || v.items == null
          ? now
          : last.add(v.feed.failures > 0 ? feedsBackoff(v.feed.failures) : settings.interval);
      if (next == null || at.isBefore(next)) next = at;
    }
    if (next == null) return null;
    // 定时器每分钟看一次：已经到点的算下一分钟。
    return next.isAfter(now) ? next : now.add(tick);
  }

  /// 这条订阅用到的订阅源是不是全都连不上（订阅列表写「订阅源连不上，N 分钟后再试」），连不上时给出
  /// 下一次再试的时间。
  DateTime? feedsDownRetryAt(MoSubscription s) {
    final views = [for (final id in s.rule.feedIds) feeds.view(id)].whereType<MoFeedView>().toList();
    if (views.isEmpty || views.any((v) => v.feed.lastError == null || v.feed.failures == 0)) return null;
    DateTime? at;
    for (final v in views) {
      final t = v.feed.lastFetch?.add(feedsBackoff(v.feed.failures));
      if (t != null && (at == null || t.isBefore(at))) at = t;
    }
    return at;
  }

  /// 每条订阅上一轮的情况（规则 id → 状态）。
  final Map<String, MoAutoRuleStatus> status = {};

  DateTime? lastRunAt;

  // 「每轮」按拉取间隔算：一轮从第一次加任务的检查开始，持续一个 [MoAutoSettings.interval]。定时器每分钟
  // 看一次（qBittorrent 恢复、空间空出来、等的偏好版本到点了能尽快接上），但每轮的数量上限不会因此被绕过。
  DateTime? _roundStart;
  int _roundAdded = 0;
  final Map<String, int> _roundByRule = {};

  /// 自动加了任务时调（外框出提示条）。
  void Function(int added)? onAdded;

  /// 防护停下了一条订阅时调（外框出提示条「「…」的自动下载停下了」）。
  void Function(MoSubscription sub)? onPaused;

  /// 外框启动时调：读设置，看要不要定时器；订阅和设置变了再看。
  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    await settings.load();
    if (!subs.loaded) await subs.load();
    // 订阅源列表要先读出来（不然启动这一轮看不到订阅源，补不上；平时它在打开「订阅源」分页时才读）。
    if (!feeds.loaded) await feeds.load();
    if (settings.needsDefaultOn) {
      // 总开关关着的时候发布的不补：开着自动下载的订阅从现在算起。先改订阅再记标记，中途断了下次重来。
      if (settings.openedByDefault) await subs.restartAuto();
      await settings.finishDefaultOn();
    }
    settings.addListener(_reschedule);
    subs.addListener(_reschedule);
    _reschedule();
  }

  bool get _active => settings.enabled && subs.subscriptions.any((s) => s.rule.auto && !s.rule.deleted);

  void _reschedule() {
    if (_disposed) return;
    if (_active) {
      if (_timer == null) {
        _timer = _timerOf(tick, () => unawaited(runOnce()));
        // 启动时（和刚打开时）先跑一轮：把订阅源里还在的新条目补上。
        unawaited(runOnce());
      }
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_attached) {
      settings.removeListener(_reschedule);
      subs.removeListener(_reschedule);
    }
    super.dispose();
  }

  /// 跑一轮：拉到点的订阅源，然后看要不要加。同一时间只跑一轮。
  Future<void> runOnce() {
    final running = _running;
    if (running != null) return running;
    final f = _run().whenComplete(() => _running = null);
    _running = f;
    return f;
  }

  Future<void> _run() async {
    if (_disposed || !_active) return;
    if (!feeds.loaded) await feeds.load();
    final now = _clock();
    final auto = [for (final s in subs.subscriptions) if (s.rule.auto && !s.rule.deleted) s];
    // 1. 拉到点的订阅源（只拉开着自动下载的订阅用到的）。
    final feedIds = {for (final s in auto) ...s.rule.feedIds};
    for (final v in feeds.feeds) {
      final f = v.feed;
      if (!feedIds.contains(f.id)) continue;
      final fresh = v.items == null; // 这次打开摩多以后还没拉过：启动补上
      if (fresh || _dueFor(f, now)) {
        try {
          await feeds.refresh(f.id);
        } catch (e) {
          debugPrint('[MoAuto] 拉订阅源 ${f.id} 出错：${e.runtimeType}');
        }
      }
    }
    // 2. 整体能不能加。
    block = null;
    if (downloads.managedMissing) {
      block = MoAutoBlock.qbitMissing;
    } else if (downloads.managedNotRunning) {
      block = MoAutoBlock.qbitIdle;
    } else if (downloads.connection != MoDownloadsConnection.connected) {
      block = MoAutoBlock.qbit;
    }
    final free = downloads.server.freeSpace;
    freeBytes = free;
    diskLow = block == null && free != null && free < settings.minFreeBytes;
    final defaultPath = block == null ? await downloads.defaultSavePath() : '';
    if (_roundStart == null || !now.isBefore(_roundStart!.add(settings.interval))) {
      _roundStart = now;
      _roundAdded = 0;
      _roundByRule.clear();
    }
    var globalLeft = settings.perRound - _roundAdded;
    var total = 0;
    status.clear();
    for (final s0 in auto) {
      // 拉订阅源要等一阵：这期间暂停了全部、关掉了这条、取消了订阅，就不加。
      if (_disposed || !settings.enabled) break;
      final s = subs.byId(s0.id);
      if (s == null || !s.rule.auto) continue;
      final ctx = await subs.contextFor(subjectId: s.follow.subjectId, ruleId: s.id);
      final checks = moEvaluateRule(
        s.rule,
        [for (final e in subs.entriesForRule(s.rule)) e.entry],
        qbitHashes: ctx.qbitHashes,
        qbitEpisodes: ctx.qbitEpisodes,
        libraryEpisodes: ctx.libraryEpisodes,
        library: ctx.library,
        addedEpisodes: ctx.addedEpisodes,
        addedKeys: ctx.addedKeys,
        otherEpisodes: ctx.otherEpisodes,
        autoNow: now,
        preferWait: settings.preferWait,
      );
      final since = s.rule.autoSince;
      bool isNew(MoRuleCheck c) => since != null && c.outAt != null && !c.outAt!.isBefore(since);
      final news = [for (final c in checks) if (c.willAdd && isNew(c)) c]..sort((a, b) => a.outAt!.compareTo(b.outAt!));
      final candidates = [for (final c in news) c.entry];
      final waiting = [
        for (final c in checks)
          if (c.skip == MoSkipReason.waitingPreferred && isNew(c) && c.entry.episode != null)
            (episode: c.entry.episode!, until: c.waitUntil!),
      ];
      final picks = {for (final c in checks) if (c.skip == MoSkipReason.needsPick && isNew(c)) c.entry.episode}.length;
      for (final c in checks) {
        if (c.skip == MoSkipReason.needsPick && isNew(c)) await subs.recordSkipped(s, c.entry, MoSkipReason.needsPick.name);
        // 同一部番的另一条订阅已经下了这一集：记下来，记录里看得出这条为什么没下。
        if (c.skip == MoSkipReason.otherSubscription && isNew(c)) {
          await subs.recordSkipped(s, c.entry, '${MoSkipReason.otherSubscription.name}:${c.detail ?? ''}');
        }
      }
      final otherDisk = s.rule.savePath.isNotEmpty && defaultPath.isNotEmpty && moOnOtherDisk(s.rule.savePath, defaultPath);
      // 防误匹配：匹配到别的番、或者集号超出这部番时，一条都不加，停下等用户看。
      // 集多只是积压（离开很久、字幕组补发），不停，照每轮上限慢慢下。
      final wide = moAutoTooWide(s.rule, candidates,
          history: [for (final e in subs.entriesForRule(s.rule)) if (!e.entry.isBatch) e.entry], chapters: ctx.library?.chapters);
      if (wide != null) {
        final skip = MoAutoPause.otherWorkOf(wide.reason) != null ? MoAutoSkip.otherWork : MoAutoSkip.outOfRange;
        for (final e in candidates) {
          await subs.recordSkipped(s, e, skip);
        }
        await subs.setAuto(s, false, reason: wide.reason);
        onPaused?.call(s);
        status[s.id] = MoAutoRuleStatus(waiting: waiting, picks: picks);
        continue;
      }
      if (block != null || candidates.isEmpty) {
        for (final e in block == null ? const <MoFeedEntry>[] : candidates) {
          await subs.recordSkipped(s, e, block == MoAutoBlock.qbitIdle ? MoAutoSkip.qbitIdle : MoAutoSkip.qbit);
        }
        status[s.id] = MoAutoRuleStatus(waiting: waiting, picks: picks, diskUnchecked: otherDisk);
        continue;
      }
      if (diskLow && !otherDisk) {
        for (final e in candidates) {
          await subs.recordSkipped(s, e, MoAutoSkip.disk);
        }
        status[s.id] = MoAutoRuleStatus(waiting: waiting, picks: picks, blockedByDisk: true);
        continue;
      }
      final capLeft = s.rule.totalCap - s.rule.addedCount;
      if (capLeft <= 0) {
        for (final e in candidates) {
          await subs.recordSkipped(s, e, MoAutoSkip.cap);
        }
        await subs.setAuto(s, false, reason: MoAutoPause.cap);
        onPaused?.call(s);
        status[s.id] = MoAutoRuleStatus(waiting: waiting, picks: picks);
        continue;
      }
      final ruleLeft = settings.perRule - (_roundByRule[s.id] ?? 0);
      final n = [ruleLeft, capLeft, globalLeft].reduce((a, b) => a < b ? a : b);
      final take = n <= 0 ? const <MoFeedEntry>[] : candidates.take(n).toList();
      final added = take.isEmpty ? 0 : await subs.download(s, take, reason: 'auto');
      globalLeft -= added;
      total += added;
      _roundAdded += added;
      _roundByRule[s.id] = (_roundByRule[s.id] ?? 0) + added;
      final after = subs.byId(s.id);
      if (after != null && after.rule.addedCount >= after.rule.totalCap) {
        await subs.setAuto(after, false, reason: MoAutoPause.cap);
        onPaused?.call(after);
      }
      status[s.id] = MoAutoRuleStatus(
          added: added, left: candidates.length - added, waiting: waiting, picks: picks, diskUnchecked: otherDisk);
      if (globalLeft <= 0) break;
    }
    lastRunAt = now;
    if (_disposed) return;
    notifyListeners();
    if (total > 0) onAdded?.call(total);
  }

  bool _dueFor(MoFeed f, DateTime now) {
    final last = f.lastFetch;
    if (last == null) return true;
    final wait = f.failures > 0 ? feedsBackoff(f.failures) : settings.interval;
    return !now.isBefore(last.add(wait));
  }

  /// 订阅源出错后的退避（和 [MoFeedClient.backoff] 一样：30 分钟起翻倍，最多 6 小时）。
  static Duration feedsBackoff(int failures) => MoFeedClient.backoff(failures);
}

/// [path] 是不是在 [defaultPath] 以外的另一块盘上（`D:/…` 看盘符，别的看第一段目录）；认不出时
/// 当作同一块（照常查空间）。和订阅对话框里的 `moDifferentDisk` 一样的规则，这里用来决定空间保护作不作数。
bool moOnOtherDisk(String path, String defaultPath) {
  String? root(String p) {
    final t = p.replaceAll('\\', '/').trim();
    final drive = RegExp(r'^([A-Za-z]):').firstMatch(t);
    if (drive != null) return drive[1]!.toUpperCase();
    if (t.startsWith('/')) {
      final parts = t.split('/').where((x) => x.isNotEmpty).toList();
      return parts.isEmpty ? null : '/${parts.first}';
    }
    return null;
  }

  final a = root(path), b = root(defaultPath);
  return a != null && b != null && a != b;
}
