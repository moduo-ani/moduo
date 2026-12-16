import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// 第一次同步后、本机有而 Bangumi 上没有收藏的一部（等用户确认才加过去）。
///
/// [declined]：用户选了不加（个人中心「忽略」，或在「添加到 Bangumi」里没勾）。这些番不同步到 Bangumi：
/// 自动规则改了也不推，只有用户亲手改了状态、评分或进度才解除、推过去。
@immutable
class MoAddCandidate {
  const MoAddCandidate({required this.subjectId, required this.title, required this.collection, this.declined = false, this.declinedAt});
  final int subjectId;
  final String title;
  final int collection;
  final bool declined;

  /// 什么时候选了不加（毫秒）；之后用户亲手改过才解除。
  final int? declinedAt;

  MoAddCandidate copyWith({int? collection, bool? declined, int? declinedAt}) => MoAddCandidate(
      subjectId: subjectId,
      title: title,
      collection: collection ?? this.collection,
      declined: declined ?? this.declined,
      declinedAt: declined == false ? null : (declinedAt ?? this.declinedAt));

  Map<String, Object?> toJson() => {'id': subjectId, 't': title, 'c': collection, if (declined) 'd': declinedAt ?? 0};
  static MoAddCandidate? fromJson(Object? j) => j is Map && j['id'] is int
      ? MoAddCandidate(
          subjectId: j['id'] as int,
          title: (j['t'] as String?) ?? '',
          collection: (j['c'] as int?) ?? 0,
          declined: j['d'] is int,
          declinedAt: j['d'] as int?)
      : null;
}

/// 一部番和 Bangumi 的同步情况（详情页「我的记录」最右边那一行用）。
@immutable
class MoSubjectSyncInfo {
  const MoSubjectSyncInfo({this.pending = 0, this.everSynced = false, this.remoteCollection, this.pullSkipped = false});

  /// 待推的改动数（状态、评分、看到 / 逐集各算一项）。
  final int pending;

  /// 同步到过 Bangumi（有快照）。
  final bool everSynced;

  /// 上次同步时 Bangumi 上的状态（1–5）；没收藏时 null。
  final int? remoteCollection;

  /// 本机改回了未标记，回拉时跳过。
  final bool pullSkipped;
}

/// 这一轮同步已经作废（断开了、换了令牌）：后面的请求和写库都不做。
class _Cancelled implements Exception {
  const _Cancelled();
}

/// 一轮同步（或一次「添加到 Bangumi」、打开详情页时的取逐集）开始时的代数。断开、换令牌之后不再相等，
/// 每个请求、每次写库之前都查一次。
class _Round {
  _Round(this._o)
      : _account = _o.account.generation,
        _own = _o._generation;
  final MoBangumiSync _o;
  final int _account;
  final int _own;

  bool get alive => _o.account.generation == _account && _o._generation == _own && _o.account.connected;

  void check() {
    if (!alive) throw const _Cancelled();
  }
}

/// 和 Bangumi 同步追番记录。
///
/// - **第一次连接只拉不推**：连接之前本机已有的一切（不管来源、不管时间）都不构成推送的理由。Bangumi 上
///   有收藏的番直接取 Bangumi 的状态和评分，不做三方比较；逐集合成并集，本机独有的集留在本机、不记待推。
///   做完时所有待推清空，快照记下这一刻的 Bangumi。本机有、Bangumi 上没有收藏的番列成 [candidates]，
///   用户确认了（[addToBangumi]）才推；选了不加的（[declinedCandidates]）不同步，用户亲手改了才解除；
/// - 第一次同步做完之后（[firstSyncAt] 起）改的才算本机改动：推过去；Bangumi 上改过的拉回来；两边都改了
///   按更新时间比。自动规则的改动同样只算之后的，且不算待确认、选了不加的番；
/// - 推的时候：Bangumi 上已有收藏的只发改了的字段，新收藏带上本机的状态；只推不拉的那一轮先取一次这部番
///   现在的收藏，Bangumi 上改过、且比本机晚的字段用 Bangumi 的，不推；
/// - 改回未标记的番（`pull_skip`）回拉时跳过；Bangumi 删不掉收藏，所以未标记不推；
/// - 从 Bangumi 拉回来的值来源记成 `bangumi`，不进摩多账号的待推（开发者协议）；
/// - 断开、换令牌时正在跑的那一轮作废（[_Round]），断开等它退出后再清同步状态；换成另一个 Bangumi 账号
///   等于断开再连：清掉同步状态和待确认的，重新做第一次同步；
/// - 连不上、限流时改动留在本机，之后自己补（启动、每 6 小时、改了以后 2 秒、失败后 15 分钟）。
class MoBangumiSync extends ChangeNotifier {
  MoBangumiSync({
    MoBangumiAccount? account,
    MoTracking? tracking,
    Future<MoFeedStore> Function()? store,
    Future<SharedPreferences> Function()? prefs,
    DateTime Function()? clock,
    this.pushDelay = const Duration(seconds: 2),
  })  : _account = account,
        _tracking = tracking,
        _store = store ?? MoFeedStore.instance,
        _prefs = prefs ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now;

  static MoBangumiSync? _instance;
  static MoBangumiSync get instance => _instance ??= MoBangumiSync();
  @visibleForTesting
  static set debugInstance(MoBangumiSync? v) => _instance = v;

  final MoBangumiAccount? _account;
  final MoTracking? _tracking;
  final Future<MoFeedStore> Function() _store;
  final Future<SharedPreferences> Function() _prefs;
  final DateTime Function() _clock;
  final Duration pushDelay;

  MoBangumiAccount get account => _account ?? MoBangumiAccount.instance;
  MoTracking get tracking => _tracking ?? MoTracking.instance;

  static const _target = MoSyncTarget.bangumi;
  static const firstSyncKey = 'bangumi.first_sync';
  static const firstSyncAtKey = 'bangumi.first_sync_at';
  static const candidatesKey = 'bangumi.candidates';
  static const readBackKey = 'bangumi.read_back';
  static const lastSyncKey = 'bangumi.last_sync';
  static const _kvKeys = [firstSyncKey, firstSyncAtKey, candidatesKey, readBackKey, lastSyncKey];

  // 个人中心「和 Bangumi 同步」的三个开关，默认都开。
  static const pullPref = 'moduo_bangumi_sync_pull';
  static const episodesPref = 'moduo_bangumi_sync_episodes';
  static const statusPref = 'moduo_bangumi_sync_status';

  bool pullEnabled = true;
  bool pushEpisodes = true;
  bool syncStatus = true;

  bool _syncing = false;
  MoBgmUserFailure? _failure;
  bool _failureConnectivity = false;
  DateTime? _lastSyncAt;
  int _pending = 0;
  List<MoAddCandidate> _candidates = const [];
  Map<int, int> _readBack = const {};
  bool _firstDone = false;
  int _firstAt = 0;

  /// 断开、清同步状态时加一（[_Round] 用）。
  int _generation = 0;

  bool get syncing => _syncing;

  /// 上一次同步失败的原因；成功后清掉。
  MoBgmUserFailure? get failure => _failure;
  bool get failureConnectivity => _failureConnectivity;
  DateTime? get lastSyncAt => _lastSyncAt;

  /// 待推的番有几部。
  int get pending => _pending;

  /// 等用户确认的（还没选加不加）。
  List<MoAddCandidate> get candidates => [for (final c in _candidates) if (!c.declined) c];

  /// 选了不加的（不同步到 Bangumi）。
  List<MoAddCandidate> get declinedCandidates => [for (final c in _candidates) if (c.declined) c];

  /// 上次读回来的收藏：状态（1–5）→ 部数。
  Map<int, int> get readBack => _readBack;
  int get readBackTotal => _readBack.values.fold(0, (a, b) => a + b);
  bool get firstSyncDone => _firstDone;

  /// 第一次同步做完的时间；这之后改的才算本机改动。
  DateTime? get firstSyncAt => _firstDone ? DateTime.fromMillisecondsSinceEpoch(_firstAt) : null;

  Future<void>? _running;
  final Set<Future<void>> _side = {};
  Timer? _debounce;
  Timer? _periodic;
  Timer? _retry;
  bool _attached = false;

  Future<Database> get _db async => (await _store()).db;

  Future<String?> _kv(String key) async {
    final r = await (await _db).query('kv', columns: ['value'], where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value']! as String;
  }

  static Future<void> _setKvIn(DatabaseExecutor db, String key, String? value) async {
    if (value == null) {
      await db.delete('kv', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> _setKv(_Round r, String key, String? value) async {
    r.check();
    await _setKvIn(await _db, key, value);
  }

  /// 在追番的写队列里开事务；开始时这一轮已经作废就不写（整个事务回滚）。
  Future<T> _txn<T>(_Round r, Future<T> Function(Transaction txn) body) => tracking.syncTransaction((txn) async {
        r.check();
        return body(txn);
      });

  /// 外框启动时调：读开关和上次的结果，连着就同步一次；之后改了就推、每 6 小时拉一次。
  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    await account.load();
    await _loadState();
    _lastUserId = account.user?.id;
    tracking.addListener(_onTrackingChanged);
    account.addListener(_onAccountChanged);
    _periodic = Timer.periodic(const Duration(hours: 6), (_) => unawaited(syncNow()));
    if (account.connected) unawaited(syncNow());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _periodic?.cancel();
    _retry?.cancel();
    if (_attached) {
      tracking.removeListener(_onTrackingChanged);
      account.removeListener(_onAccountChanged);
    }
    super.dispose();
  }

  bool _wasExpired = false;
  int? _lastUserId;
  void _onAccountChanged() {
    final id = account.user?.id;
    final last = _lastUserId;
    _lastUserId = id;
    // 换成了另一个 Bangumi 账号：等于断开再连，清掉同步状态，重新做第一次同步。
    if (id != null && last != null && last != 0 && id != 0 && id != last) {
      debugPrint('[MoBangumiSync] 换了 Bangumi 账号：清掉同步状态，重新做第一次同步');
      unawaited(reset().then((_) => syncNow()));
    } else {
      // 换了令牌（从到期变回能用）：没同步的改动自己补上。
      final expired = account.expired;
      if (_wasExpired && !expired && account.connected) unawaited(syncNow());
    }
    _wasExpired = account.expired;
    notifyListeners();
  }

  void _onTrackingChanged() {
    if (_inSync || !account.connected || !_firstDone) return;
    _debounce?.cancel();
    _debounce = Timer(pushDelay, () => unawaited(syncNow(pushOnly: true)));
  }

  /// 重读开关和上次的结果（换了账号以后）。
  Future<void> reload() => _loadState();

  Future<void> _loadState() async {
    try {
      final prefs = await _prefs();
      pullEnabled = prefs.getBool(pullPref) ?? true;
      pushEpisodes = prefs.getBool(episodesPref) ?? true;
      syncStatus = prefs.getBool(statusPref) ?? true;
      final user = account.user;
      _firstDone = user != null && await _kv(firstSyncKey) == '${user.id}';
      _firstAt = int.tryParse(await _kv(firstSyncAtKey) ?? '') ?? 0;
      _candidates = _decodeCandidates(await _kv(candidatesKey), user?.id);
      final rb = await _kv(readBackKey);
      _readBack = rb == null ? const {} : {for (final e in (jsonDecode(rb) as Map).entries) int.parse(e.key as String): e.value as int};
      final ls = await _kv(lastSyncKey);
      _lastSyncAt = ls == null ? null : DateTime.fromMillisecondsSinceEpoch(int.parse(ls));
      _pending = await _pendingCount();
    } catch (e) {
      debugPrint('[MoBangumiSync] 读同步状态失败：${e.runtimeType}');
    }
    notifyListeners();
  }

  /// 待确认的列表属于哪个 Bangumi 账号；不是现在这个就当没有。
  static List<MoAddCandidate> _decodeCandidates(String? raw, int? userId) {
    if (raw == null || userId == null) return const [];
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['user'] != userId || j['items'] is! List) return const [];
      return [for (final x in j['items'] as List) if (MoAddCandidate.fromJson(x) case final c?) c];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveCandidates(_Round r, int userId) =>
      _setKv(r, candidatesKey, jsonEncode({'user': userId, 'items': [for (final c in _candidates) c.toJson()]}));

  Future<void> setOption({bool? pull, bool? episodes, bool? status}) async {
    final prefs = await _prefs();
    if (pull != null) await prefs.setBool(pullPref, pullEnabled = pull);
    if (episodes != null) await prefs.setBool(episodesPref, pushEpisodes = episodes);
    if (status != null) await prefs.setBool(statusPref, syncStatus = status);
    notifyListeners();
  }

  bool _inSync = false;

  /// 同步一次（同一时间只跑一次）。[pushOnly] 时只推不拉（改了以后的那 2 秒）。
  Future<void> syncNow({bool pushOnly = false}) {
    final running = _running;
    if (running != null) return running;
    final f = _sync(pushOnly: pushOnly).whenComplete(() => _running = null);
    _running = f;
    return f;
  }

  /// 「添加到 Bangumi」、取逐集这些不在 [syncNow] 里的：记下来，断开时等它们退出。
  Future<T> _tracked<T>(Future<T> Function() body) {
    final f = body();
    final v = f.then<void>((_) {}, onError: (_) {});
    _side.add(v);
    v.whenComplete(() => _side.remove(v));
    return f;
  }

  Future<void> _sync({required bool pushOnly}) async {
    final r = _Round(this);
    final token = await account.token();
    if (account.user == null || token == null || !r.alive) return;
    _syncing = true;
    _inSync = true;
    notifyListeners();
    final sw = Stopwatch()..start();
    var cancelled = false;
    try {
      final client = await account.client();
      if (account.needsCheck) {
        await account.check();
        // 搬过来的令牌还没核对上是谁（连不上）：这一轮不做，免得拿不准账号就同步。
        if (account.needsCheck) throw const MoBgmUserError(MoBgmUserFailure.unavailable, connectivity: true);
      }
      r.check();
      final u = account.user!;
      final stored = await _kv(firstSyncKey);
      if (stored != null && stored != '${u.id}') {
        // 换了账号（比如关着摩多的时候换的令牌）：上一个账号的同步状态不算数。
        debugPrint('[MoBangumiSync] 令牌属于另一个 Bangumi 账号：清掉同步状态，重新做第一次同步');
        await _txn(r, _clearStateIn);
        _clearFields();
      }
      _firstDone = stored == '${u.id}';
      if (!_firstDone) {
        await _pull(r, client, token, u, first: true);
        final at = _clock().millisecondsSinceEpoch;
        await _txn(r, (txn) async {
          // 连接之前本机已有的一切都不构成推送的理由：待推全部清空。
          await txn.update('sync_state', {'dirty': '[]', 'pull_skip': 0, 'attempts': 0, 'last_error': null}, where: 'target = ?', whereArgs: [_target]);
          await _setKvIn(txn, firstSyncAtKey, '$at');
          await _setKvIn(txn, firstSyncKey, '${u.id}');
        });
        _firstAt = at;
        _firstDone = true;
        debugPrint('[MoBangumiSync] 第一次同步（只拉不推）完成：读回 $readBackTotal 部，待确认添加 ${candidates.length} 部，${sw.elapsedMilliseconds} 毫秒');
      } else {
        if (!pushOnly && pullEnabled) await _pull(r, client, token, u, first: false);
        await _push(r, client, token, u, pushOnly: pushOnly);
        debugPrint('[MoBangumiSync] 同步完成${pushOnly ? '（只推）' : ''}，${sw.elapsedMilliseconds} 毫秒');
      }
      _failure = null;
      _failureConnectivity = false;
      _lastSyncAt = _clock();
      await _setKv(r, lastSyncKey, '${_lastSyncAt!.millisecondsSinceEpoch}');
      _retry?.cancel();
    } on _Cancelled {
      cancelled = true;
    } on MoBgmUserError catch (e) {
      if (!r.alive) {
        // 旧令牌的回应：不算到新令牌、新账号头上。
        cancelled = true;
      } else {
        _failure = e.failure;
        _failureConnectivity = e.connectivity;
        debugPrint('[MoBangumiSync] 同步没完成：${e.failure.name}');
        if (e.failure == MoBgmUserFailure.unauthorized) {
          await account.markUnauthorized();
        } else if (e.failure == MoBgmUserFailure.unavailable || e.failure == MoBgmUserFailure.rateLimited) {
          _retry?.cancel();
          _retry = Timer(const Duration(minutes: 15), () => unawaited(syncNow()));
        }
      }
    } catch (e) {
      if (!r.alive) {
        cancelled = true;
      } else {
        _failure = MoBgmUserFailure.badRequest;
        debugPrint('[MoBangumiSync] 同步出错：${e.runtimeType}');
      }
    } finally {
      _syncing = false;
      _inSync = false;
      try {
        _pending = await _pendingCount();
      } catch (_) {}
      notifyListeners();
    }
    if (cancelled) {
      debugPrint('[MoBangumiSync] 断开或换了令牌，这一轮作废');
      return;
    }
    // 第一次同步之后待推是空的；之后的完整同步里推不完的（比如两边都改了、本机赢），2 秒后再推一次。
    if (_failure == null && _pending > 0 && !pushOnly) {
      _debounce?.cancel();
      _debounce = Timer(pushDelay, () => unawaited(syncNow(pushOnly: true)));
    }
  }

  // ------------------------------------------------------------------ 拉

  static Map<String, Object?> _snap(Object? raw) {
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final j = jsonDecode(raw);
      return j is Map ? j.cast<String, Object?>() : const {};
    } catch (_) {
      return const {};
    }
  }

  static Set<int>? _watchedOf(Map<String, Object?> snap) {
    final w = snap['watched'];
    return w is List ? {for (final x in w) if (x is int) x} : null;
  }

  static Set<String> _dirtyOf(Object? raw) => raw is String ? {for (final x in (jsonDecode(raw) as List)) x as String} : <String>{};

  /// 第一次同步做完之后、本机亲手或自动规则改的（之前的都不算）。
  bool _editedAfterFirst(String origin, int? at) => MoTrackOrigin.isLocalEdit(origin) && at != null && at >= _firstAt;

  Future<void> _pull(_Round r, MoBangumiUserClient client, String token, MoBgmUser user, {required bool first}) async {
    r.check();
    final remote = await client.collections(token, user.username, guard: r.check);
    r.check();
    final counts = <int, int>{};
    for (final x in remote) {
      counts[x.type] = (counts[x.type] ?? 0) + 1;
    }
    _readBack = counts;
    await _setKv(r, readBackKey, jsonEncode({for (final e in counts.entries) '${e.key}': e.value}));
    final db = await _db;
    final states = {
      for (final s in await db.query('sync_state', where: 'target = ?', whereArgs: [_target])) s['follow_id']! as String: s,
    };
    final remoteIds = <int>{};
    for (final x in remote) {
      r.check();
      remoteIds.add(x.subjectId);
      final f = await MoTracking.liveFollowIn(db, x.subjectId);
      final st = f == null ? null : states[f['id']];
      // 第一次：连接之前的「改回未标记」也不算，照 Bangumi 的来。
      if (!first && st != null && st['pull_skip'] == 1) continue;
      final snap = first ? const <String, Object?>{} : _snap(st?['remote_snapshot']);
      final snapAt = snap['at'] is int ? snap['at'] as int : null;
      final remoteAt = x.updatedAt?.millisecondsSinceEpoch;
      final hasLocalMarks = f != null &&
          (await db.query('episode_marks', where: 'subject_id = ? AND state != 0', whereArgs: [x.subjectId], limit: 1)).isNotEmpty;
      final dirty = first ? const <String>{} : _dirtyOf(st?['dirty']);
      // 逐集：第一次连接时在看、看过、搁置的都取；之后 Bangumi 上改过、或者本机逐集有待推的才取。
      final needEpisodes = first
          ? (x.type == 2 || x.type == 3 || x.type == 4 || hasLocalMarks)
          : (remoteAt == null || remoteAt != snapAt || dirty.contains('episodes'));
      List<MoBgmRemoteEpisode>? remoteEps;
      if (needEpisodes) {
        r.check();
        remoteEps = await client.collectionEpisodes(token, x.subjectId);
      }
      final epNumbers = remoteEps == null ? const <int, double>{} : await _epNumbers(x.subjectId);
      await _txn(r, (txn) async {
        final followId = await tracking.ensureFollowIn(txn, x.subjectId, title: x.displayName);
        final row = (await txn.query('follows', where: 'id = ?', whereArgs: [followId])).first;
        if (syncStatus) {
          if (first) {
            // 第一次：直接取 Bangumi 的，不比。
            for (final (field, value) in [('collection', x.type), ('rating', x.rate)]) {
              if (((row[field] as int?) ?? 0) != value) await tracking.setFieldIn(txn, followId, field, value, MoTrackOrigin.bangumi);
            }
          } else {
            await _decide(txn, followId, row, 'collection', x.type, snap['collection'] as int?, remoteAt);
            await _decide(txn, followId, row, 'rating', x.rate, snap['rating'] as int?, remoteAt);
          }
        }
        Set<int>? watched = first ? null : _watchedOf(snap);
        if (remoteEps != null) {
          watched = await _mergeEpisodes(txn, followId, x.subjectId, remoteEps, first ? null : _watchedOf(snap), epNumbers, first: first);
        }
        await _putSnapshot(txn, followId, {
          'collection': x.type,
          'rating': x.rate,
          if (watched != null) 'watched': watched.toList()..sort(),
          if (remoteAt != null) 'at': remoteAt,
        });
      });
    }
    if (!first) {
      // 待确认、选了不加的番后来在 Bangumi 网页上收藏了：不再列着。
      if (_candidates.any((c) => remoteIds.contains(c.subjectId))) {
        _candidates = [for (final c in _candidates) if (!remoteIds.contains(c.subjectId)) c];
        await _saveCandidates(r, user.id);
      }
      // 同步到过、现在 Bangumi 上没有了（在网页上删了）：本机没再改过就跟着改成未标记。
      // 只在同一个账号之后的同步里做；第一次同步不做（换了账号时快照已清空）。
      for (final st in states.values) {
        r.check();
        final snap = _snap(st['remote_snapshot']);
        if (snap['collection'] == null) continue;
        final f = (await db.query('follows', where: 'id = ? AND deleted = 0', whereArgs: [st['follow_id']])).firstOrNull;
        final sid = f?['subject_id'] as int?;
        if (f == null || sid == null || remoteIds.contains(sid)) continue;
        await _txn(r, (txn) async {
          final edited = _editedAfterFirst((f['collection_origin'] as String?) ?? '', f['collection_at'] as int?) && f['collection'] != snap['collection'];
          if (!edited && f['collection'] != MoCollection.none) {
            await tracking.setFieldIn(txn, f['id']! as String, 'collection', MoCollection.none, MoTrackOrigin.bangumi);
          }
          await txn.update('sync_state', {'remote_snapshot': null}, where: 'follow_id = ? AND target = ?', whereArgs: [f['id'], _target]);
        });
      }
    } else {
      // 本机有、Bangumi 上没有收藏的：不自动加，等用户确认。
      final rows = await db.rawQuery(
          'SELECT id, subject_id, title, collection FROM follows WHERE deleted = 0 AND subject_id IS NOT NULL AND collection != 0 ORDER BY created_at');
      _candidates = [
        for (final row in rows)
          if (!remoteIds.contains(row['subject_id']))
            MoAddCandidate(subjectId: row['subject_id']! as int, title: (row['title'] as String?) ?? '', collection: row['collection']! as int),
      ];
      await _saveCandidates(r, user.id);
    }
  }

  /// 一个字段：谁的为准（第一次同步之后）。
  Future<void> _decide(Transaction txn, String followId, Map<String, Object?> row, String field, int remote, int? snap, int? remoteAt) async {
    final local = (row[field] as int?) ?? 0;
    final origin = (row['${field}_origin'] as String?) ?? '';
    final localAt = row['${field}_at'] as int?;
    final localEdited = _editedAfterFirst(origin, localAt) && (snap == null ? local != remote : local != snap);
    final remoteChanged = snap == null || remote != snap;
    var takeRemote = !localEdited;
    if (localEdited && remoteChanged) {
      // 两边都改了：按更新时间比（Bangumi 的时间不一定准，没有就本机赢）。
      takeRemote = remoteAt != null && localAt != null && remoteAt > localAt;
    }
    if (takeRemote) {
      if (local != remote) await tracking.setFieldIn(txn, followId, field, remote, MoTrackOrigin.bangumi);
      await _removeDirty(txn, followId, {field});
    } else if (local != remote) {
      await tracking.markBangumiDirtyIn(txn, followId, [field]);
    }
  }

  /// 章节 id → 条目内的集号（资料库里的剧集）。Bangumi 返回的章节里没带集号时用它。
  Future<Map<int, double>> _epNumbers(int subjectId) async {
    try {
      return {for (final e in await tracking.episodesFor(subjectId) ?? const <MoBgmEpisode>[]) e.id: e.ep ?? e.sort};
    } catch (_) {
      return const {};
    }
  }

  /// 逐集合并，返回 Bangumi 上现在看过的集。[first] 时只合成并集：Bangumi 上看过的标上，本机独有的留着，
  /// 不记待推。
  Future<Set<int>> _mergeEpisodes(Transaction txn, String followId, int subjectId, List<MoBgmRemoteEpisode> remote, Set<int>? snapW,
      Map<int, double> epNumbers, {required bool first}) async {
    final remoteW = {for (final e in remote) if (e.type == MoEpisodeState.watched) e.episodeId};
    final byId = {for (final e in remote) e.episodeId: e};
    final marks = {
      for (final m in await txn.query('episode_marks', where: 'subject_id = ?', whereArgs: [subjectId])) m['episode_id']! as int: m,
    };
    bool edited(Map<String, Object?> m) => !first && _editedAfterFirst((m['origin'] as String?) ?? '', m['updated_at'] as int?);
    var changed = false;
    var pushNeeded = false;
    for (final id in remoteW) {
      final m = marks[id];
      final e = byId[id]!;
      if (m != null && m['state'] == MoEpisodeState.watched) continue;
      // 第一次同步之后亲手标回没看的：本机赢，推过去。
      if (m != null && edited(m) && snapW != null && snapW.contains(id)) {
        pushNeeded = true;
        continue;
      }
      final number = (e.ep != null && e.ep! > 0) ? e.ep! : (epNumbers[id] ?? (e.sort > 0 ? e.sort : 0));
      changed = await tracking.putMarkIn(txn, subjectId, id, ep: number, main: true, state: MoEpisodeState.watched, origin: MoTrackOrigin.bangumi) ||
          changed;
    }
    if (!first) {
      for (final m in marks.values) {
        if (m['state'] != MoEpisodeState.watched || m['main'] != 1) continue;
        final id = m['episode_id']! as int;
        if (remoteW.contains(id)) continue;
        if (edited(m) && (snapW == null || !snapW.contains(id))) {
          pushNeeded = true;
        } else if (snapW != null && snapW.contains(id) && !edited(m)) {
          // Bangumi 上标回了没看，本机之后没再动过：跟着改。
          changed = await tracking.putMarkIn(txn, subjectId, id,
                  ep: (m['ep'] as num).toDouble(), main: true, state: MoEpisodeState.none, origin: MoTrackOrigin.bangumi) ||
              changed;
        }
        // 连接之前本机就有的、迁移和回填来的：留在本机，不推。
      }
    }
    if (changed) await tracking.recomputeEpStatusIn(txn, followId, subjectId, MoTrackOrigin.bangumi);
    if (pushNeeded) {
      await tracking.markBangumiDirtyIn(txn, followId, const ['episodes']);
    } else {
      await _removeDirty(txn, followId, {'episodes'});
    }
    return remoteW;
  }

  Future<void> _putSnapshot(Transaction txn, String followId, Map<String, Object?> snap) async {
    final now = _clock().millisecondsSinceEpoch;
    final n = await txn.update('sync_state', {'remote_snapshot': jsonEncode(snap), 'synced_at': now},
        where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]);
    if (n == 0) {
      await txn.insert('sync_state', {'follow_id': followId, 'target': _target, 'remote_snapshot': jsonEncode(snap), 'synced_at': now});
    }
  }

  Future<void> _removeDirty(Transaction txn, String followId, Set<String> fields) async {
    final r = await txn.query('sync_state', columns: ['dirty'], where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]);
    if (r.isEmpty) return;
    final set = _dirtyOf(r.first['dirty'])..removeAll(fields);
    await txn.update('sync_state', {'dirty': jsonEncode(set.toList()..sort())}, where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]);
  }

  // ------------------------------------------------------------------ 推

  /// 选了不加以后，用户亲手改过状态、评分或进度（[since] 之后）。
  Future<bool> _handEditedSince(Database db, Map<String, Object?> f, int subjectId, int since) async {
    bool hand(String field) {
      final o = (f['${field}_origin'] as String?) ?? '';
      final at = f['${field}_at'] as int?;
      return (o == MoTrackOrigin.user || o == MoTrackOrigin.legacyLocal) && at != null && at >= since;
    }

    if (hand('collection') || hand('rating') || hand('ep_status')) return true;
    return (await db.query('episode_marks',
            where: 'subject_id = ? AND origin IN (?, ?) AND updated_at >= ?', whereArgs: [subjectId, MoTrackOrigin.user, MoTrackOrigin.legacyLocal, since], limit: 1))
        .isNotEmpty;
  }

  Future<void> _push(_Round r, MoBangumiUserClient client, String token, MoBgmUser user, {required bool pushOnly}) async {
    final db = await _db;
    final rows = await db.rawQuery(
        "SELECT s.follow_id, s.dirty, s.remote_snapshot, s.attempts, f.subject_id FROM sync_state s JOIN follows f ON f.id = s.follow_id "
        "WHERE s.target = ? AND s.dirty != '[]' AND f.deleted = 0 AND f.subject_id IS NOT NULL",
        [_target]);
    for (final row in rows) {
      r.check();
      final sid = row['subject_id']! as int;
      final followId = row['follow_id']! as String;
      final cand = _candidates.where((c) => c.subjectId == sid).firstOrNull;
      var unblocked = false;
      if (cand != null) {
        final f = (await db.query('follows', where: 'id = ?', whereArgs: [followId])).first;
        if (!cand.declined || !await _handEditedSince(db, f, sid, cand.declinedAt ?? 0)) {
          // 待确认的等列表；选了不加的只有亲手改了才推（自动规则改的不算）。
          await _txn(r, (txn) => txn.update('sync_state', {'dirty': '[]'}, where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]));
          continue;
        }
        _candidates = [for (final c in _candidates) if (c.subjectId != sid) c];
        await _saveCandidates(r, user.id);
        unblocked = true;
        debugPrint('[MoBangumiSync] 一部选了不加的番被亲手改过：解除，加到 Bangumi');
      }
      try {
        // 解除了的番等于用户把它加进来：和「添加到 Bangumi」一样，按本机的状态、评分、看过的集加过去。
        await _pushOne(r, client, token, user, followId, sid, add: unblocked, checkRemote: pushOnly && !unblocked);
      } on MoBgmUserError catch (e) {
        if (e.failure == MoBgmUserFailure.unauthorized || e.failure == MoBgmUserFailure.unavailable || e.failure == MoBgmUserFailure.rateLimited) {
          rethrow;
        }
        r.check();
        final attempts = ((row['attempts'] as int?) ?? 0) + 1;
        debugPrint('[MoBangumiSync] 一部没推上（${e.failure.name}），第 $attempts 次');
        await _txn(
            r,
            (txn) => txn.update('sync_state', {'attempts': attempts, 'last_error': e.failure.name, if (attempts >= 3) 'dirty': '[]'},
                where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]));
      }
    }
  }

  /// 推一部。
  ///
  /// - Bangumi 上已有收藏（快照里有）：只发改了的字段；新收藏带上本机的状态；
  /// - [checkRemote]（只推不拉的那一轮）：先取这部番现在的收藏，和快照比；Bangumi 上改过、且比本机这个字段
  ///   晚的，用 Bangumi 的，不推；
  /// - [add]：用户确认的「添加到 Bangumi」、选了不加后亲手改了而解除的番，按本机的状态、评分、看过的集加过去。
  Future<void> _pushOne(_Round r, MoBangumiUserClient client, String token, MoBgmUser user, String followId, int subjectId,
      {required bool add, bool checkRemote = false}) async {
    final db = await _db;
    var f = (await db.query('follows', where: 'id = ?', whereArgs: [followId])).first;
    final st = (await db.query('sync_state', where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target])).firstOrNull;
    final dirty = add ? {'collection', 'rating', 'episodes'} : _dirtyOf(st?['dirty']);
    final snap = Map<String, Object?>.of(_snap(st?['remote_snapshot']));
    var inRemote = snap['collection'] != null;
    final done = <String>{};
    if (checkRemote && inRemote && syncStatus && (dirty.contains('collection') || dirty.contains('rating'))) {
      r.check();
      final now = await client.collection(token, user.username, subjectId);
      r.check();
      if (now == null) {
        // 在 Bangumi 网页上删了：按新收藏推。
        inRemote = false;
        snap.remove('collection');
        snap.remove('rating');
      } else {
        final remoteAt = now.updatedAt?.millisecondsSinceEpoch;
        final wins = <String, int>{};
        for (final (field, value) in [('collection', now.type), ('rating', now.rate)]) {
          if (!dirty.contains(field) || value == snap[field]) continue;
          final localAt = f['${field}_at'] as int?;
          if (remoteAt != null && localAt != null && remoteAt > localAt) wins[field] = value;
        }
        if (wins.isNotEmpty) {
          await _txn(r, (txn) async {
            for (final e in wins.entries) {
              await tracking.setFieldIn(txn, followId, e.key, e.value, MoTrackOrigin.bangumi);
            }
            await _removeDirty(txn, followId, wins.keys.toSet());
          });
          for (final e in wins.entries) {
            snap[e.key] = e.value;
            dirty.remove(e.key);
          }
          f = (await db.query('follows', where: 'id = ?', whereArgs: [followId])).first;
          debugPrint('[MoBangumiSync] 推之前发现 Bangumi 上改过、比本机晚：${wins.keys.join('、')} 用 Bangumi 的');
        }
      }
    }
    final collection = (f['collection'] as int?) ?? 0;
    final rating = (f['rating'] as int?) ?? 0;
    if (syncStatus && (dirty.contains('collection') || dirty.contains('rating'))) {
      if (collection == MoCollection.none) {
        // Bangumi 删不掉收藏：未标记不推（回拉时跳过，见 pull_skip）。收藏还在 Bangumi 上时评分照推。
        if (inRemote && dirty.contains('rating') && rating != snap['rating']) {
          r.check();
          await client.postCollection(token, subjectId, rate: rating);
          snap['rating'] = rating;
        }
      } else if (inRemote) {
        // 已有收藏：只发改了的字段（和快照一样的不发）。
        final type = dirty.contains('collection') && collection != snap['collection'] ? collection : null;
        final rate = dirty.contains('rating') && rating != snap['rating'] ? rating : null;
        if (type != null || rate != null) {
          r.check();
          await client.postCollection(token, subjectId, type: type, rate: rate);
          if (type != null) snap['collection'] = type;
          if (rate != null) snap['rating'] = rate;
        }
      } else {
        // 新收藏：带上本机的状态；评分有才带（改成 0 的也带）。
        final includeRate = add ? rating > 0 : (rating > 0 || dirty.contains('rating'));
        r.check();
        await client.postCollection(token, subjectId, type: collection, rate: includeRate ? rating : null);
        snap['collection'] = collection;
        if (includeRate) snap['rating'] = rating;
        inRemote = true;
      }
      done.addAll(['collection', 'rating']);
    }
    if (dirty.contains('episodes')) {
      if (pushEpisodes && inRemote) {
        var snapW = _watchedOf(snap);
        if (snapW == null) {
          r.check();
          snapW = {for (final e in await client.collectionEpisodes(token, subjectId)) if (e.type == MoEpisodeState.watched) e.episodeId};
        }
        final marks = await db.query('episode_marks', where: 'subject_id = ? AND main = 1', whereArgs: [subjectId]);
        final add0 = <int>[], remove0 = <int>[];
        for (final m in marks) {
          final id = m['episode_id']! as int;
          final origin = (m['origin'] as String?) ?? '';
          // 和快照比：本机看过、Bangumi 上没有的推过去（从 Bangumi 读回来的除外）；本机亲手标回没看的推过去。
          if (m['state'] == MoEpisodeState.watched && !snapW.contains(id) && (add || origin != MoTrackOrigin.bangumi)) add0.add(id);
          if (m['state'] == MoEpisodeState.none && snapW.contains(id) && MoTrackOrigin.isLocalEdit(origin)) remove0.add(id);
        }
        if (add0.isNotEmpty) {
          r.check();
          await client.patchEpisodes(token, subjectId, add0, type: MoEpisodeState.watched, guard: r.check);
        }
        if (remove0.isNotEmpty) {
          r.check();
          await client.patchEpisodes(token, subjectId, remove0, type: MoEpisodeState.none, guard: r.check);
        }
        snap['watched'] = ({...snapW, ...add0}..removeAll(remove0)).toList()..sort();
        done.add('episodes');
      } else if (collection == MoCollection.none && !inRemote) {
        // 没收藏，逐集推不过去（Bangumi 要先有收藏）：不再挂着。
        done.add('episodes');
      }
    }
    // 「看到第几集」在 Bangumi 那边就是逐集：跟着逐集一起算推完。
    done.add('ep_status');
    await _txn(r, (txn) async {
      await _putSnapshot(txn, followId, snap);
      await _removeDirty(txn, followId, done);
      await txn.update('sync_state', {'attempts': 0, 'last_error': null}, where: 'follow_id = ? AND target = ?', whereArgs: [followId, _target]);
    });
  }

  /// 用户确认的「添加到 Bangumi」：勾选的这些按本机的状态、评分、看过的集加过去。要求第一次同步做完、
  /// 待确认的列表属于现在连着的账号。[declineRest] 时列表里没勾的记成不加。
  Future<int> addToBangumi(List<int> subjectIds, {bool declineRest = false}) => _tracked(() async {
        final r = _Round(this);
        final token = await account.token();
        final user = account.user;
        if (token == null || user == null || !r.alive || !_firstDone) return 0;
        // 列表是这个账号第一次同步时列的才算数。
        if (_decodeCandidates(await _kv(candidatesKey), user.id).isEmpty) return 0;
        final client = await account.client();
        final db = await _db;
        final listed = {for (final c in _candidates) c.subjectId};
        var added = 0;
        _syncing = true;
        notifyListeners();
        try {
          for (final sid in subjectIds) {
            r.check();
            if (!listed.contains(sid)) continue;
            final f = await MoTracking.liveFollowIn(db, sid);
            if (f == null || f['collection'] == MoCollection.none) continue;
            await _pushOne(r, client, token, user, f['id']! as String, sid, add: true);
            added++;
            _candidates = [for (final c in _candidates) if (c.subjectId != sid) c];
            await _saveCandidates(r, user.id);
          }
          if (declineRest) await _declineIn(r, user.id, {for (final c in _candidates) if (!c.declined && !subjectIds.contains(c.subjectId)) c.subjectId});
          _failure = null;
        } on _Cancelled {
          // 断开了：什么都不再写。
        } on MoBgmUserError catch (e) {
          if (r.alive) {
            _failure = e.failure;
            _failureConnectivity = e.connectivity;
            if (e.failure == MoBgmUserFailure.unauthorized) await account.markUnauthorized();
          }
        } finally {
          _syncing = false;
          try {
            _pending = await _pendingCount();
          } catch (_) {}
          notifyListeners();
        }
        debugPrint('[MoBangumiSync] 添加到 Bangumi：$added 部');
        return added;
      });

  /// 「添加到 Bangumi」里列的：待确认的（默认勾上）和选了不加的（默认不勾，可以重新勾上）。现在还有状态、
  /// 没改回「未标记」的才列。
  Future<List<MoAddCandidate>> liveCandidates() async {
    final db = await _db;
    final out = <MoAddCandidate>[];
    for (final c in _candidates) {
      final f = await MoTracking.liveFollowIn(db, c.subjectId);
      final collection = (f?['collection'] as int?) ?? MoCollection.none;
      if (collection == MoCollection.none) continue;
      out.add(c.copyWith(collection: collection));
    }
    return out;
  }

  Future<void> _declineIn(_Round r, int userId, Set<int> ids) async {
    if (ids.isEmpty) return;
    final at = _clock().millisecondsSinceEpoch;
    _candidates = [for (final c in _candidates) ids.contains(c.subjectId) && !c.declined ? c.copyWith(declined: true, declinedAt: at) : c];
    await _saveCandidates(r, userId);
  }

  /// 不加了（个人中心「忽略」）：待确认的都记成选了不加。这些番留在本机、不同步到 Bangumi，自动规则改了也
  /// 不推；亲手改了状态、评分或进度才解除。之后还能在「添加到 Bangumi」里重新勾上。
  Future<void> dismissCandidates() async {
    final user = account.user;
    if (user == null) return;
    await _declineIn(_Round(this), user.id, {for (final c in candidates) c.subjectId});
    notifyListeners();
  }

  /// 打开详情页时：这部番的逐集从 Bangumi 拉一次（第一次同步只取了在看、看过、搁置的）。
  Future<void> refreshEpisodesOf(int subjectId) => _tracked(() async {
        final r = _Round(this);
        final token = await account.token();
        if (token == null || !r.alive || !_firstDone || !pullEnabled) return;
        final db = await _db;
        final f = await MoTracking.liveFollowIn(db, subjectId);
        if (f == null) return;
        final st = (await db.query('sync_state', where: 'follow_id = ? AND target = ?', whereArgs: [f['id'], _target])).firstOrNull;
        final snap = _snap(st?['remote_snapshot']);
        if (snap['collection'] == null || snap['watched'] != null || st?['pull_skip'] == 1) return;
        try {
          r.check();
          final remote = await (await account.client()).collectionEpisodes(token, subjectId);
          final numbers = await _epNumbers(subjectId);
          await _txn(r, (txn) async {
            final w = await _mergeEpisodes(txn, f['id']! as String, subjectId, remote, null, numbers, first: false);
            await _putSnapshot(txn, f['id']! as String, {...snap, 'watched': w.toList()..sort()});
          });
        } on _Cancelled {
          return;
        } on MoBgmUserError catch (e) {
          if (r.alive && e.failure == MoBgmUserFailure.unauthorized) await account.markUnauthorized();
        }
      });

  // ------------------------------------------------------------------ 状态

  Future<int> _pendingCount() async {
    final db = await _db;
    final r = await db.rawQuery(
        "SELECT COUNT(*) AS n FROM sync_state s JOIN follows f ON f.id = s.follow_id WHERE s.target = ? AND s.dirty != '[]' AND f.deleted = 0",
        [_target]);
    return (r.first['n'] as int?) ?? 0;
  }

  /// 一部番的同步情况（详情页那一行）。
  Future<MoSubjectSyncInfo> infoOf(int subjectId) async {
    final db = await _db;
    final f = await MoTracking.liveFollowIn(db, subjectId);
    if (f == null) return const MoSubjectSyncInfo();
    final st = (await db.query('sync_state', where: 'follow_id = ? AND target = ?', whereArgs: [f['id'], _target])).firstOrNull;
    if (st == null) return const MoSubjectSyncInfo();
    final snap = _snap(st['remote_snapshot']);
    final dirty = (jsonDecode(st['dirty']! as String) as List).length;
    return MoSubjectSyncInfo(
      pending: dirty,
      everSynced: st['synced_at'] != null,
      remoteCollection: snap['collection'] as int?,
      pullSkipped: st['pull_skip'] == 1,
    );
  }

  /// 断开：删令牌（[MoBangumiAccount.disconnect]），等正在跑的那一轮退出，清同步状态；本机的追番记录留着。
  /// 令牌没删掉（凭据存储出错）时返回 false，其余照样清。
  Future<bool> disconnect() async {
    _generation++;
    final deleted = await account.disconnect();
    await reset();
    return deleted;
  }

  Future<void> _clearStateIn(Transaction txn) async {
    await txn.delete('sync_state', where: 'target = ?', whereArgs: [_target]);
    for (final k in _kvKeys) {
      await _setKvIn(txn, k, null);
    }
  }

  void _clearFields() {
    _candidates = const [];
    _readBack = const {};
    _lastSyncAt = null;
    _failure = null;
    _firstDone = false;
    _firstAt = 0;
  }

  /// 清掉和 Bangumi 的同步状态（快照、待推、待确认、读回的计数）。正在跑的那一轮先作废、等它退出。本机的
  /// 追番记录不动。
  Future<void> reset() async {
    _generation++;
    _debounce?.cancel();
    _retry?.cancel();
    for (final f in [if (_running case final f?) f, ..._side]) {
      try {
        await f;
      } catch (_) {}
    }
    await tracking.syncTransaction(_clearStateIn);
    _clearFields();
    _pending = 0;
    notifyListeners();
  }
}
