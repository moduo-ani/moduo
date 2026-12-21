import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_new_episode_dots.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// 订阅：建订阅、改规则、试运行、手动勾选下载、记录。**没有自动下载，也没有定时
/// 任务**；联网只有用户点「刷新」拉订阅源（[MoFeeds]）和确认条目时的识别（照媒体库识别的规矩）。
///
/// 保证做种：手动下载的任务不带分享率、做种时间、限速参数；「同一集已有别的
/// 版本」只是跳过新的，不动已有的任务和文件。
class MoSubscriptions extends ChangeNotifier {
  MoSubscriptions({
    MoFeeds? feeds,
    MoDownloads? downloads,
    Future<MoFeedStore> Function()? store,
    MoTracking? tracking,
    DateTime Function()? clock,
    MoNewEpisodeDots? dots,
  })  : _dots = dots,
        _feeds = feeds,
        _downloads = downloads,
        _store = store ?? MoFeedStore.instance,
        _tracking = tracking,
        _clock = clock ?? DateTime.now;

  static MoSubscriptions? _instance;
  static MoSubscriptions get instance => _instance ??= MoSubscriptions();
  @visibleForTesting
  static set debugInstance(MoSubscriptions? v) => _instance = v;

  final MoFeeds? _feeds;
  final MoDownloads? _downloads;
  final MoNewEpisodeDots? _dots;
  MoNewEpisodeDots get dots => _dots ?? MoNewEpisodeDots.instance;
  final Future<MoFeedStore> Function() _store;
  final DateTime Function() _clock;

  /// 追番数据（「订阅一部未标记的番，自动标成想看」）。没给时用同一个库建一个。
  MoTracking? _tracking;
  MoTracking get tracking => _tracking ??= _store == MoFeedStore.instance ? MoTracking.instance : MoTracking(store: _store, clock: _clock);

  MoFeeds get feeds => _feeds ?? MoFeeds.instance;
  MoDownloads get downloads => _downloads ?? MoDownloads.instance;

  List<MoSubscription> _subs = const [];
  bool _loaded = false;
  bool get loaded => _loaded;
  List<MoSubscription> get subscriptions => _subs;

  MoSubscription? byId(String id) => subscriptions.where((s) => s.id == id).firstOrNull;

  /// 这部作品（按解析出的作品名）已经有订阅了吗：预览卡片头上「订阅这部」变成「已订阅」用。
  MoSubscription? forWork(String work) {
    final w = moNormalizeWork(work);
    return subscriptions.where((s) => s.rule.aliases.any((a) => moNormalizeWork(a) == w)).firstOrNull;
  }

  Future<void> load() async {
    final db = (await _store()).db;
    final follows = {
      for (final r in await db.query('follows', where: 'deleted = 0')) r['id']! as String: MoFollow.fromRow(r),
    };
    final rules = [for (final r in await db.query('rules', where: 'deleted = 0', orderBy: 'created_at ASC')) MoRule.fromRow(r)];
    _subs = [
      for (final rule in rules)
        if (follows[rule.followId] != null) MoSubscription(follow: follows[rule.followId]!, rule: rule),
    ];
    _loaded = true;
    notifyListeners();
  }

  /// 建订阅：同一个 Bangumi 条目已经在追就复用那条追番，再加一条规则。
  Future<MoSubscription> create({
    required String title,
    int? subjectId,
    required List<String> feedIds,
    required List<String> aliases,
    List<String> groups = const [],
    List<String> resolutions = const [],
    List<String> subtitleLangs = const [],
    List<String> mustContain = const [],
    List<String> mustNot = const [],
    MoVersionPrefs versionPrefs = MoVersionPrefs.none,
    String savePath = '',
    int totalCap = MoRule.defaultTotalCap,
    bool strictVersions = false,
    bool feedScoped = false,
    bool subjectScoped = false,
  }) async {
    if (!_loaded) await load();
    final db = (await _store()).db;
    final now = _clock();
    MoFollow? follow;
    if (subjectId != null) {
      final rows = await db.query('follows', where: 'subject_id = ? AND deleted = 0', whereArgs: [subjectId], limit: 1);
      if (rows.isNotEmpty) follow = MoFollow.fromRow(rows.first);
    }
    follow ??= MoFollow(id: const Uuid().v4(), subjectId: subjectId, title: title, createdAt: now, updatedAt: now);
    // 只写基本字段：已有的追番（可能已经标了状态、看到第几集）不能被整行换掉。
    await MoFeedStore.putFollowRow(db, follow.toRow());
    final rule = MoRule(
      id: const Uuid().v4(),
      followId: follow.id,
      feedIds: feedIds,
      aliases: aliases,
      groups: groups,
      resolutions: resolutions,
      subtitleLangs: subtitleLangs,
      versionPrefs: versionPrefs,
      mustContain: mustContain,
      mustNot: mustNot,
      savePath: savePath.trim(),
      totalCap: totalCap,
      strictVersions: strictVersions,
      feedScoped: feedScoped,
      subjectScoped: subjectScoped,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('rules', rule.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    final sub = MoSubscription(follow: follow, rule: rule);
    _subs = [..._subs, sub];
    notifyListeners();
    // 订阅了一部还没标记的番：自动标成想看（能撤销，撤销的入口在界面上）。
    if (subjectId != null) {
      try {
        await tracking.onSubscribed(subjectId, title: title);
      } catch (e) {
        debugPrint('[MoSubscriptions] 自动标想看失败：${e.runtimeType}');
      }
    }
    return sub;
  }

  /// 改规则（自动下载另有开关，这里不改它）。
  /// 已经取消的订阅不写：下载、拉订阅源要等一阵，这期间可能被取消了。
  Future<void> updateRule(MoRule rule) async {
    if (!_subs.any((s) => s.rule.id == rule.id)) return;
    final next = rule.copyWith(updatedAt: _clock());
    await (await _store()).db.insert('rules', next.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    _subs = [for (final s in _subs) s.rule.id == rule.id ? MoSubscription(follow: s.follow, rule: next) : s];
    notifyListeners();
  }

  /// 改绑的条目（用户在详情里换了是哪部作品）。
  Future<void> updateFollow(MoFollow follow) async {
    final next = follow.copyWith(updatedAt: _clock());
    await MoFeedStore.putFollowRow((await _store()).db, next.toRow());
    _subs = [for (final s in _subs) s.follow.id == follow.id ? MoSubscription(follow: next, rule: s.rule) : s];
    notifyListeners();
  }

  /// 删订阅：规则打删除标记；这条追番没有别的规则、也没有追番记录（状态、看到第几集、评分、逐集）
  /// 时才打删除标记（同步用，删了的行留着）。有记录的留着：取消订阅不等于不追了。
  /// 已经加的下载任务和文件都不动。
  Future<void> remove(String id) async {
    final sub = byId(id);
    if (sub == null) return;
    final db = (await _store()).db;
    final now = _clock();
    await db.insert('rules', sub.rule.copyWith(deleted: true, updatedAt: now).toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    final others = _subs.where((s) => s.follow.id == sub.follow.id && s.id != id);
    if (others.isEmpty && !await tracking.hasRecord(sub.follow.id)) {
      await MoFeedStore.putFollowRow(db, sub.follow.copyWith(deleted: true, updatedAt: now).toRow());
    }
    _subs = [for (final s in _subs) if (s.id != id) s];
    // 从找番建的站点订阅源随订阅一起删（没有别的订阅在用时）。
    for (final fid in sub.rule.feedIds) {
      final f = feeds.view(fid)?.feed;
      if (f == null || !f.isSite || _subs.any((s) => s.rule.feedIds.contains(fid))) continue;
      await feeds.remove(fid);
    }
    notifyListeners();
  }

  /// 这条规则的订阅源里现在拉到的条目（只在内存里，按去重键合并）。
  List<({MoFeedEntry entry, String feedId})> entriesForRule(MoRule rule) {
    final seen = <String>{};
    final out = <({MoFeedEntry entry, String feedId})>[];
    for (final v in feeds.feeds) {
      if (!rule.feedIds.contains(v.feed.id)) continue;
      for (final g in v.groups) {
        for (final e in g.entries) {
          if (seen.add(e.item.keyHash)) out.add((entry: e, feedId: v.feed.id));
        }
      }
    }
    return out;
  }

  List<({MoFeedEntry entry, String feedId})> entriesOf(MoSubscription sub) => entriesForRule(sub.rule);

  /// 判断「库里已有、qBittorrent 里已有、摩多加过」要用的东西（只查本地）。
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async {
    final torrents = downloads.torrents;
    final qbitEpisodes = <double>{};
    if (subjectId != null) {
      for (final t in torrents) {
        if (t.subjectId == subjectId && t.episode != null) qbitEpisodes.add(t.episode!);
      }
    }
    final added = ruleId == null ? const <MoItemRecord>[] : await records(ruleId: ruleId, state: 'added');
    // 交给了 qBittorrent 但里面没有的，不算加过（可以再下）。
    final states = {for (final r in added) r.keyHash: addedStateOf(r)};
    final counted = [for (final r in added) if (states[r.keyHash] != MoAddedState.missing) r];
    final numbers = subjectId == null ? const <double>{} : await downloads.libraryEpisodesOf(subjectId);
    final chapters = subjectId == null ? null : await downloads.libraryChaptersOf(subjectId);
    // 同一部番去重：同一个条目（没有条目时同一条追番）的别的订阅加过的集。交给了 qBittorrent
    // 但里面没有的不算。
    final otherEpisodes = <double, String>{};
    final me = ruleId == null ? null : byId(ruleId);
    final siblings = [
      for (final s in _subs)
        if (s.id != ruleId &&
            ((subjectId != null && s.follow.subjectId == subjectId) || (me != null && s.follow.id == me.follow.id)))
          s.id,
    ];
    for (final id in siblings) {
      for (final r in await records(ruleId: id, state: 'added')) {
        final ep = r.episode;
        if (ep == null || otherEpisodes.containsKey(ep) || addedStateOf(r) == MoAddedState.missing) continue;
        otherEpisodes[ep] = id;
      }
    }
    return MoEvalContext(
      qbitHashes: {for (final t in torrents) t.hash.toLowerCase()},
      qbitEpisodes: qbitEpisodes,
      libraryEpisodes: numbers,
      library: MoLibraryEpisodes(numbers: numbers, episodeIds: chapters?.ids ?? const {}, chapters: chapters?.chapters),
      addedEpisodes: {for (final r in counted) if (r.episode != null) r.episode!},
      addedKeys: {for (final r in counted) r.keyHash},
      addedStates: states,
      otherEpisodes: otherEpisodes,
    );
  }

  /// 用 [rule]（可以是还没保存的草稿）和 [ctx] 检查订阅源里的条目。
  List<MoRuleCheck> check(MoRule rule, MoEvalContext ctx) =>
      checkEntries(rule, [for (final e in entriesForRule(rule)) e.entry], ctx);

  /// 同 [check]，条目由外面给（从番剧页订阅时，订阅源还没建）。
  List<MoRuleCheck> checkEntries(MoRule rule, List<MoFeedEntry> entries, MoEvalContext ctx) => moEvaluateRule(
        rule,
        entries,
        qbitHashes: ctx.qbitHashes,
        qbitEpisodes: ctx.qbitEpisodes,
        libraryEpisodes: ctx.libraryEpisodes,
        library: ctx.library,
        addedEpisodes: ctx.addedEpisodes,
        addedKeys: ctx.addedKeys,
        otherEpisodes: ctx.otherEpisodes,
      );

  /// 试运行：哪些会加、哪些会跳过和原因。**只给人看，不加任何任务，也不写记录**。
  Future<List<MoRuleCheck>> dryRun(MoSubscription sub) async => (await evaluate(sub)).checks;

  /// 试运行，加上摩多加过的每一条现在怎么样（订阅详情要写「没加进去」「3 天没动」「下过了」）。
  ///
  /// [autoNow]：这条订阅在自动下载时传现在的时间，「在等偏好版本」的写出来（只算打开自动下载之后发的；
  /// 之前发的照旧是「还没下」，因为自动下载不会去下它们）。
  Future<({List<MoRuleCheck> checks, Map<String, MoAddedState> states})> evaluate(MoSubscription sub,
      {DateTime? autoNow, Duration preferWait = const Duration(hours: 2)}) async {
    final ctx = await contextFor(subjectId: sub.follow.subjectId, ruleId: sub.id);
    if (autoNow == null) return (checks: check(sub.rule, ctx), states: ctx.addedStates);
    final since = sub.rule.autoSince;
    final checks = [
      for (final c in moEvaluateRule(
        sub.rule,
        [for (final e in entriesForRule(sub.rule)) e.entry],
        qbitHashes: ctx.qbitHashes,
        qbitEpisodes: ctx.qbitEpisodes,
        libraryEpisodes: ctx.libraryEpisodes,
        library: ctx.library,
        addedEpisodes: ctx.addedEpisodes,
        addedKeys: ctx.addedKeys,
        otherEpisodes: ctx.otherEpisodes,
        autoNow: autoNow,
        preferWait: preferWait,
      ))
        if (c.skip == MoSkipReason.waitingPreferred &&
            (since == null || c.outAt == null || c.outAt!.isBefore(since)))
          MoRuleCheck(entry: c.entry)
        else
          c,
    ];
    return (checks: checks, states: ctx.addedStates);
  }

  /// 「以后都要 …」：把这个版本的编码、简繁、字幕封装写进规则（只改规则，不下载）。返回改之前的偏好（撤销用）。
  Future<MoVersionPrefs> preferVersion(MoSubscription sub, MoVersionSig sig) async {
    final before = sub.rule.versionPrefs;
    await updateRule(sub.rule.copyWith(versionPrefs: MoVersionPrefs.fromSig(sig)));
    return before;
  }

  Future<void> setVersionPrefs(MoSubscription sub, MoVersionPrefs prefs) => updateRule(sub.rule.copyWith(versionPrefs: prefs));

  /// 手动勾选下载：每条一个任务，走下载页的添加（分类、`bgm:` `ep:` 标签、规则的保存位置），
  /// 不带分享率、做种时间、限速参数。加成功的写一条记录（`added`、`manual`）。返回加成功的条数。
  Future<int> download(MoSubscription sub, List<MoFeedEntry> picked, {String reason = 'manual'}) async {
    final byKey = {for (final e in entriesOf(sub)) e.entry.item.keyHash: e.feedId};
    final db = (await _store()).db;
    var ok = 0;
    lastDownloadError = null;
    final auto = reason == 'auto';
    for (final e in picked) {
      // 自动下载一条一条加的时候，用户关掉了或者取消了订阅：剩下的不加。
      if (auto && !(byId(sub.id)?.rule.auto ?? false)) break;
      final url = e.item.downloadUrl;
      if (url == null) continue;
      final subjectId = sub.follow.subjectId;
      String? hash;
      try {
        hash = await downloads.add(
          magnet: url,
          savePath: sub.rule.savePath.isEmpty ? null : sub.rule.savePath,
          guess: subjectId == null
              ? null
              : MoDownloadGuess(subject: MoBgmSubject(id: subjectId, name: sub.follow.title), episode: e.episode),
        );
      } catch (err) {
        debugPrint('[MoSubscriptions] 手动下载失败（订阅 ${sub.id}）：${err.runtimeType}');
        lastDownloadError ??= (error: err, host: Uri.tryParse(url)?.host ?? '');
        continue;
      }
      ok++;
      if (hash != null) _unconfirmed?.add(hash.toLowerCase());
      final rec = MoItemRecord.fromEntry(e, byKey[e.item.keyHash] ?? sub.rule.feedIds.firstOrNull ?? '',
          state: 'added', reason: reason, ruleId: sub.id, now: _clock(), infoHash: hash);
      await db.insert('items', rec.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    // 累计上限只算自动下载加的；手动勾选的不算。
    // 加到现在的规则上：下载要等一阵，这期间用户可能改过。
    final rule = byId(sub.id)?.rule;
    if (ok > 0 && auto && rule != null) await updateRule(rule.copyWith(addedCount: rule.addedCount + ok));
    notifyListeners();
    return ok;
  }

  /// 打开 / 关掉一条订阅的自动下载。打开时 `auto_since` 记成现在：只下之后新出的；
  /// 清掉停下的原因。关掉时原因可以写进 [reason]（到上限、匹配太多）。
  Future<void> setAuto(MoSubscription sub, bool on, {String? reason}) {
    final rule = (byId(sub.id) ?? sub).rule;
    return updateRule(on
        ? rule.copyWith(auto: true, autoSince: _clock(), clearPausedReason: true)
        : rule.copyWith(auto: false, pausedReason: reason, clearPausedReason: reason == null));
  }

  /// 开着自动下载的订阅都从现在算起：只下之后新出的，之前攒下的不补。各条的开关不动。
  Future<void> restartAuto() async {
    for (final s in [...subscriptions]) {
      if (s.rule.auto && !s.rule.deleted) await updateRule(s.rule.copyWith(autoSince: _clock()));
    }
  }

  /// 自动下载跳过的条目记进记录（同一条只记一次，加过的不会被改成跳过）。
  Future<void> recordSkipped(MoSubscription sub, MoFeedEntry e, String reason) async {
    final byKey = {for (final x in entriesOf(sub)) x.entry.item.keyHash: x.feedId};
    final rec = MoItemRecord.fromEntry(e, byKey[e.item.keyHash] ?? '', state: 'skipped', reason: reason, ruleId: sub.id, now: _clock());
    await (await _store()).db.insert('items', rec.toRow(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  /// 上一次 [download] 里第一个失败的原因和那条地址的主机名（界面上提示用；不带地址）。
  ({Object error, String host})? lastDownloadError;

  // ------------------------------------------------------------------ 加完核实

  /// 还没在 qBittorrent 里看到过的、加了任务的记录的 infohash（null：还没读）。
  Set<String>? _unconfirmed;
  bool _attached = false;

  /// 外框启动时调：每次同步完看一眼，第一次在 qBittorrent 里看到摩多加的任务时记下时间。
  void attach() {
    if (_attached) return;
    _attached = true;
    downloads.addListener(() => unawaited(confirmAdded()));
    // 订阅的新一集下完入了库：媒体库中栏那部番冒红点。
    downloads.onImported = (t) => unawaited(noteImported(t));
  }

  /// 一个任务下完入了库：是订阅加的（记录里有它的 infohash 和订阅），就给订阅的那部番冒红点。别的途径加的任务不管。
  Future<void> noteImported(MoQbitTorrent t) async {
    try {
      final id = await subjectOfAddedTask(t.hash);
      if (id != null) await dots.mark(id);
    } catch (e) {
      debugPrint('[MoSubscriptions] 记红点失败: ${e.runtimeType}');
    }
  }

  /// 这个任务（infohash）是哪个订阅加的、那个订阅是哪部番；不是订阅加的、订阅没对上番时 null。
  Future<int?> subjectOfAddedTask(String infoHash) async {
    final hash = infoHash.toLowerCase();
    if (hash.isEmpty) return null;
    final rows = await (await _store()).db.query('items',
        columns: ['rule_id'], where: "state = 'added' AND rule_id IS NOT NULL AND lower(info_hash) = ?", whereArgs: [hash], limit: 1);
    if (rows.isEmpty) return null;
    if (!loaded) await load();
    return byId(rows.first['rule_id']! as String)?.follow.subjectId;
  }

  /// 第一次在 qBittorrent 里按 infohash 看到加了的任务时记下确认时间（之后它没了就是用户删的，
  /// 照旧算下过）。只在连着 qBittorrent 时做。
  Future<void> confirmAdded() async {
    if (downloads.connection != MoDownloadsConnection.connected) return;
    final db = (await _store()).db;
    _unconfirmed ??= {
      for (final r in await db.query('items',
          columns: ['info_hash'], where: "state = 'added' AND confirmed_at IS NULL AND info_hash IS NOT NULL"))
        (r['info_hash']! as String).toLowerCase(),
    };
    final waiting = _unconfirmed!;
    if (waiting.isEmpty) return;
    final present = {for (final t in downloads.torrents) t.hash.toLowerCase()}.intersection(waiting);
    if (present.isEmpty) return;
    final now = _clock().millisecondsSinceEpoch;
    for (final h in present) {
      await db.update('items', {'confirmed_at': now},
          where: "state = 'added' AND confirmed_at IS NULL AND lower(info_hash) = ?", whereArgs: [h]);
    }
    waiting.removeAll(present);
    notifyListeners();
  }

  /// 一条加了任务的记录现在怎么样（订阅详情和记录里显示用）。
  MoAddedState addedStateOf(MoItemRecord r) => moAddedStateOf(
        r,
        byHash: {for (final t in downloads.torrents) t.hash.toLowerCase(): t},
        connected: downloads.connection == MoDownloadsConnection.connected,
        now: _clock(),
      );

  /// 记录（新的在前）。[ruleId] 只看一条订阅；[state] 只看加了的或跳过的。
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async {
    final where = <String>['acted_at IS NOT NULL'];
    final args = <Object?>[];
    if (ruleId != null) {
      where.add('rule_id = ?');
      args.add(ruleId);
    }
    if (state != null) {
      where.add('state = ?');
      args.add(state);
    }
    final rows = await (await _store())
        .db
        .query('items', where: where.join(' AND '), whereArgs: args, orderBy: 'acted_at DESC', limit: limit);
    return [for (final r in rows) MoItemRecord.fromRow(r)];
  }
}

/// 判断用的本地信息（见 [MoSubscriptions.contextFor]）。
class MoEvalContext {
  const MoEvalContext({
    this.qbitHashes = const {},
    this.qbitEpisodes = const {},
    this.libraryEpisodes = const {},
    this.addedEpisodes = const {},
    this.addedKeys = const {},
    this.addedStates = const {},
    this.library,
    this.otherEpisodes = const {},
  });
  final Set<String> qbitHashes;
  final Set<double> qbitEpisodes;
  final Set<double> libraryEpisodes;
  final Set<double> addedEpisodes;
  final Set<String> addedKeys;

  /// 摩多加过的每一条现在怎么样（按条目的 keyHash）。
  final Map<String, MoAddedState> addedStates;

  /// 媒体库里已有的集，比章节；null 时只比 [libraryEpisodes] 里的数字。
  final MoLibraryEpisodes? library;

  /// 同一部番的别的订阅加过的集 → 那条订阅的规则 id。
  final Map<double, String> otherEpisodes;
}
