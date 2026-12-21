import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/meta/mo_meta_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/tracking/mo_playback_events.dart';
import 'package:nipaplay/moduo/tracking/mo_played_meter.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// 追番状态的编号（照 Bangumi：2 是看过，3 是在看），0 是本机多出来的「未标记」。
abstract final class MoCollection {
  static const none = 0;
  static const wish = 1;
  static const done = 2;
  static const doing = 3;
  static const onHold = 4;
  static const dropped = 5;
  static const all = [none, wish, done, doing, onHold, dropped];
}

/// 逐集状态的编号（照 Bangumi 章节状态）。
abstract final class MoEpisodeState {
  static const none = 0;
  static const watched = 2;
  static const dropped = 3;
}

/// 字段的值从哪来（四种，加上以后的摩多账号）：
///
/// - [user]：用户在摩多里亲手改的（改状态、打分、点「看到」、标一集）；
/// - [auto]：自动规则改的（看完一集、从想看开始播放、看完最后一集、订阅时标想看）；
/// - [migrated]：迁移和回填推断出来的，不是用户标的；
/// - [bangumi]：从 Bangumi 读回来的，按 Bangumi 开发者协议只用于摩多本身，**不上传到摩多自己的服务**；
/// - [moduo]：从摩多账号读回来的（以后）。
///
/// 只有 [user] 和 [auto] 算「本机改过」，之后正常推送；[migrated] 的值永远不覆盖 Bangumi 上的值。
/// 早期版本写进库的 `local` 按 [user] 算。
abstract final class MoTrackOrigin {
  static const user = 'user';
  static const auto = 'auto';
  static const migrated = 'migrated';
  static const bangumi = 'bangumi';
  static const moduo = 'moduo';

  /// 早期版本的写法，等同 [user]。
  static const legacyLocal = 'local';

  /// 算不算「本机改过」（会推出去、冲突时按时间比）。
  static bool isLocalEdit(String origin) => origin == user || origin == auto || origin == legacyLocal;

  /// 这个来源的改动要记成哪些同步对象的「待推」。
  static List<String> pushTargets(String origin) => switch (origin) {
        user || auto || legacyLocal => const [MoSyncTarget.bangumi, MoSyncTarget.moduo],
        moduo => const [MoSyncTarget.bangumi],
        // 从 Bangumi 读回来的不发往任何地方：Bangumi 本来就有；摩多的服务不能收（开发者协议）。
        // 迁移来的不推：是推断的，第一次连接时让位给 Bangumi 上的。
        _ => const [],
      };
}

/// 同步对象。
abstract final class MoSyncTarget {
  static const bangumi = 'bangumi';
  static const moduo = 'moduo';
}

/// 一部番现在的记录。
@immutable
class MoTrackRecord {
  const MoTrackRecord({
    required this.subjectId,
    this.followId,
    this.collection = MoCollection.none,
    this.epStatus = 0,
    this.rating = 0,
    this.collectionAt,
    this.epStatusAt,
    this.ratingAt,
    this.collectionOrigin = '',
    this.epStatusOrigin = '',
    this.ratingOrigin = '',
    this.watched = const {},
  });

  final int subjectId;

  /// `follows` 里的那一行；还没有记录时 null。
  final String? followId;
  final int collection;
  final int epStatus;
  final int rating;
  final DateTime? collectionAt;
  final DateTime? epStatusAt;
  final DateTime? ratingAt;
  final String collectionOrigin;
  final String epStatusOrigin;
  final String ratingOrigin;

  /// 看过的章节 id。
  final Set<int> watched;
}

/// 改之前的样子，撤销用。
@immutable
class MoTrackSnapshot {
  const MoTrackSnapshot(
      {required this.subjectId, required this.followId, required this.follow, required this.marks, this.createdFollow = false, this.sync = const []});
  final int subjectId;
  final String followId;

  /// 改之前 `follows` 里这一行的追番列。
  final Map<String, Object?> follow;

  /// 改之前这部番的全部逐集记录。
  final List<Map<String, Object?>> marks;

  /// 这次是新建的追番行（撤销时打删除标记）。
  final bool createdFollow;

  /// 改之前这条追番的同步状态（每个同步对象一行：待推、快照、回拉跳过），撤销时恢复。
  final List<Map<String, Object?>> sync;
}

/// 自动规则改了一次（界面出提示条、能撤销）。
@immutable
class MoTrackChange {
  const MoTrackChange({required this.kind, required this.subjectId, required this.from, required this.to, required this.snapshot, this.title = '', this.ep});

  /// `started`（想看 / 未标记的真的看起来了 → 在看）、`finished`（看完最后一集 → 看过）、
  /// `subscribed`（订阅未标记的番 → 想看）、`episode`（看完一集，只标了这一集）。
  final String kind;
  final int subjectId;
  final int from;
  final int to;
  final MoTrackSnapshot snapshot;

  /// 番名（提示条用；不知道时空串）。
  final String title;

  /// 看完的是第几集（`episode`、`finished`）。
  final double? ep;
}

/// 从观看记录回填的结果（报告用）。
@immutable
class MoBackfillReport {
  const MoBackfillReport({required this.skipped, this.history = 0, this.completed = 0, this.marked = 0, this.unmatched = 0, this.subjects = 0, this.elapsed = Duration.zero});
  final bool skipped;
  final int history;
  final int completed;
  final int marked;
  final int unmatched;
  final int subjects;
  final Duration elapsed;

  @override
  String toString() => skipped
      ? '回填做过了，跳过'
      : '观看记录 $history 条，看完的 $completed 条，标了 $marked 集（$subjects 部番），对不上 $unmatched 条，用了 ${elapsed.inMilliseconds} 毫秒';
}

/// 追番记录：存在 `subscriptions.db`。
///
/// - 状态、看到第几集、评分改了立刻存本机，带更新时间和来源；本机改的记成「待推」（发往 Bangumi 和
///   摩多账号）；
/// - 「看到 N」= 前 N 集都看过（加一标下一集、减一把最后那集标回没看、直接输数）；
/// - 三条自动规则：想看或未标记的放满 60 秒、或者放到片尾 → 在看；看完最后一集 → 看过；订阅未标记的番 → 想看。都留着
///   改之前的样子，能撤销。只对认出来的文件生效。
class MoTracking extends ChangeNotifier {
  MoTracking({
    Future<MoFeedStore> Function()? store,
    DateTime Function()? clock,
    Future<List<MoBgmEpisode>?> Function(int subjectId)? episodesOf,
    Future<MoBgmSubject?> Function(int subjectId)? subjectOf,
    MoLibraryNames? names,
    MoPlayedMeter? meter,
  })  : _store = store ?? MoFeedStore.instance,
        _clock = clock ?? DateTime.now,
        _episodesOf = episodesOf,
        _subjectOf = subjectOf,
        _names = names,
        _meter = meter ?? MoPlayedMeter();

  static MoTracking? _instance;
  static MoTracking get instance => _instance ??= MoTracking();
  @visibleForTesting
  static set debugInstance(MoTracking? v) => _instance = v;

  final Future<MoFeedStore> Function() _store;
  final DateTime Function() _clock;
  final Future<List<MoBgmEpisode>?> Function(int subjectId)? _episodesOf;
  final Future<MoBgmSubject?> Function(int subjectId)? _subjectOf;
  final MoLibraryNames? _names;
  final MoPlayedMeter _meter;

  MoLibraryNames get names => _names ?? MoLibraryNames.instance;

  /// 最近一次自动规则改的（界面出提示条、撤销用）。
  final ValueNotifier<MoTrackChange?> lastAuto = ValueNotifier<MoTrackChange?>(null);

  static const _followCols = [
    'collection', 'collection_at', 'collection_origin', 'ep_status', 'ep_status_at', 'ep_status_origin', 'rating', 'rating_at', 'rating_origin',
  ];

  Future<void> _queue = Future<void>.value();

  /// 写入一个一个来（播放进度和界面可能同时改）。
  Future<T> _serial<T>(Future<T> Function() body) {
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        c.complete(await body());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<List<MoBgmEpisode>?> _episodes(int subjectId) async {
    final f = _episodesOf;
    if (f != null) return f(subjectId);
    return (await MoMetaStore.current?.episodes(subjectId))?.episodes;
  }

  /// 这部番的剧集（资料库里存着的；同步时补集号用）。
  Future<List<MoBgmEpisode>?> episodesFor(int subjectId) => _episodes(subjectId);

  Future<MoBgmSubject?> _subject(int subjectId) async {
    final f = _subjectOf;
    if (f != null) return f(subjectId);
    final r = await MoMetaStore.current?.subject(subjectId);
    return r == null || r.missing ? null : r.subject;
  }

  // ------------------------------------------------------------------ 读

  static Future<Map<String, Object?>?> _liveFollow(DatabaseExecutor db, int subjectId) async {
    final rows = await db.query('follows', where: 'subject_id = ? AND deleted = 0', whereArgs: [subjectId], orderBy: 'created_at ASC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static DateTime? _t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;

  Future<MoTrackRecord> record(int subjectId) async {
    final db = (await _store()).db;
    final f = await _liveFollow(db, subjectId);
    final watched = {
      for (final r in await db.query('episode_marks', columns: ['episode_id'], where: 'subject_id = ? AND state = ?', whereArgs: [subjectId, MoEpisodeState.watched]))
        r['episode_id']! as int,
    };
    if (f == null) return MoTrackRecord(subjectId: subjectId, watched: watched);
    return MoTrackRecord(
      subjectId: subjectId,
      followId: f['id']! as String,
      collection: (f['collection'] as int?) ?? 0,
      epStatus: (f['ep_status'] as int?) ?? 0,
      rating: (f['rating'] as int?) ?? 0,
      collectionAt: _t(f['collection_at']),
      epStatusAt: _t(f['ep_status_at']),
      ratingAt: _t(f['rating_at']),
      collectionOrigin: (f['collection_origin'] as String?) ?? '',
      epStatusOrigin: (f['ep_status_origin'] as String?) ?? '',
      ratingOrigin: (f['rating_origin'] as String?) ?? '',
      watched: watched,
    );
  }

  /// [chapters] 里看过的本篇（章节 id）：逐集标过的照标的；没标过的看「看到第 N 集」，和 [reconcile] 补出来的一样。
  Future<Set<int>> watchedChapters(int subjectId, List<MoBgmEpisode> chapters) async {
    final db = (await _store()).db;
    final n = ((await _liveFollow(db, subjectId))?['ep_status'] as int?) ?? 0;
    final states = {
      for (final r in await db.query('episode_marks', columns: ['episode_id', 'state'], where: 'subject_id = ?', whereArgs: [subjectId]))
        r['episode_id']! as int: r['state']! as int,
    };
    return {
      for (final e in chapters)
        if (e.isMain && (states.containsKey(e.id) ? states[e.id] == MoEpisodeState.watched : n > 0 && _epOf(e) <= n)) e.id,
    };
  }

  /// 全部有条目的追番（媒体库的番剧列表用）：条目、番名、状态、看到第几集。
  Future<List<({int subjectId, String title, int collection, int epStatus})>> followSummaries() async {
    final db = (await _store()).db;
    final rows = await db.query('follows',
        columns: ['subject_id', 'title', 'collection', 'ep_status'], where: 'deleted = 0 AND subject_id IS NOT NULL', orderBy: 'created_at ASC');
    final seen = <int>{};
    return [
      for (final r in rows)
        if (seen.add(r['subject_id']! as int))
          (
            subjectId: r['subject_id']! as int,
            title: (r['title'] as String?) ?? '',
            collection: (r['collection'] as int?) ?? 0,
            epStatus: (r['ep_status'] as int?) ?? 0,
          ),
    ];
  }

  /// 这条追番有没有记录（状态、看到第几集、评分、逐集任一样）。取消订阅时有记录的追番不删。
  Future<bool> hasRecord(String followId) async {
    final db = (await _store()).db;
    final rows = await db.query('follows', where: 'id = ?', whereArgs: [followId]);
    if (rows.isEmpty) return false;
    final f = rows.first;
    if (((f['collection'] as int?) ?? 0) != 0 || ((f['ep_status'] as int?) ?? 0) > 0 || ((f['rating'] as int?) ?? 0) > 0) return true;
    final sid = f['subject_id'] as int?;
    if (sid == null) return false;
    return (await db.query('episode_marks', where: 'subject_id = ? AND state != 0', whereArgs: [sid], limit: 1)).isNotEmpty;
  }

  /// 一部番的待推字段（按同步对象）。
  Future<Map<String, Set<String>>> dirtyOf(int subjectId) async {
    final db = (await _store()).db;
    final f = await _liveFollow(db, subjectId);
    if (f == null) return const {};
    return {
      for (final r in await db.query('sync_state', where: 'follow_id = ?', whereArgs: [f['id']]))
        r['target']! as String: {for (final x in (jsonDecode(r['dirty']! as String) as List)) x as String},
    };
  }

  /// 回拉时要不要跳过这部（本机改回了未标记）。
  Future<bool> pullSkipped(int subjectId, {String target = MoSyncTarget.bangumi}) async {
    final db = (await _store()).db;
    final f = await _liveFollow(db, subjectId);
    if (f == null) return false;
    final r = await db.query('sync_state', columns: ['pull_skip'], where: 'follow_id = ? AND target = ?', whereArgs: [f['id'], target]);
    return r.isNotEmpty && r.first['pull_skip'] == 1;
  }

  // ------------------------------------------------------------------ 写

  /// 改一部番：没有追番行就建一行（未标记），先记下改之前的样子，再跑 [body]。
  Future<MoTrackSnapshot> _change(int subjectId, Future<void> Function(Transaction txn, String followId) body, {String? title}) =>
      _serial(() async {
        final db = (await _store()).db;
        final snap = await db.transaction((txn) async {
          var f = await _liveFollow(txn, subjectId);
          var created = false;
          if (f == null) {
            final now = _clock().millisecondsSinceEpoch;
            final name = title ?? (await _subject(subjectId))?.displayName ?? '';
            await txn.insert('follows', {
              'id': const Uuid().v4(),
              'subject_id': subjectId,
              'title': name,
              'created_at': now,
              'updated_at': now,
              'deleted': 0,
            });
            f = (await _liveFollow(txn, subjectId))!;
            created = true;
          }
          final id = f['id']! as String;
          final snap = MoTrackSnapshot(
            subjectId: subjectId,
            followId: id,
            follow: {for (final c in _followCols) c: f[c]},
            marks: await txn.query('episode_marks', where: 'subject_id = ?', whereArgs: [subjectId]),
            createdFollow: created,
            sync: await txn.query('sync_state', columns: ['target', 'dirty', 'remote_snapshot', 'pull_skip'], where: 'follow_id = ?', whereArgs: [id]),
          );
          await body(txn, id);
          return snap;
        });
        notifyListeners();
        return snap;
      });

  Future<void> _setField(Transaction txn, String followId, String field, int value, String origin) async {
    final now = _clock().millisecondsSinceEpoch;
    await txn.update('follows', {field: value, '${field}_at': now, '${field}_origin': origin, 'updated_at': now}, where: 'id = ?', whereArgs: [followId]);
    await _markDirty(txn, followId, [field], origin);
  }

  Future<void> _markDirty(Transaction txn, String followId, List<String> fields, String origin) async {
    for (final target in MoTrackOrigin.pushTargets(origin)) {
      final r = await txn.query('sync_state', columns: ['dirty'], where: 'follow_id = ? AND target = ?', whereArgs: [followId, target]);
      final set = r.isEmpty ? <String>{} : {for (final x in (jsonDecode(r.first['dirty']! as String) as List)) x as String};
      set.addAll(fields);
      final dirty = jsonEncode(set.toList()..sort());
      if (r.isEmpty) {
        await txn.insert('sync_state', {'follow_id': followId, 'target': target, 'dirty': dirty});
      } else {
        await txn.update('sync_state', {'dirty': dirty}, where: 'follow_id = ? AND target = ?', whereArgs: [followId, target]);
      }
    }
  }

  Future<void> _setPullSkip(Transaction txn, String followId, bool skip) async {
    const target = MoSyncTarget.bangumi;
    final r = await txn.query('sync_state', columns: ['pull_skip'], where: 'follow_id = ? AND target = ?', whereArgs: [followId, target]);
    if (r.isEmpty) {
      if (skip) await txn.insert('sync_state', {'follow_id': followId, 'target': target, 'pull_skip': 1});
    } else {
      await txn.update('sync_state', {'pull_skip': skip ? 1 : 0}, where: 'follow_id = ? AND target = ?', whereArgs: [followId, target]);
    }
  }

  /// 改状态。在本机改回「未标记」时记住它，之后从 Bangumi 回拉时跳过这部（Bangumi 删不掉收藏）；
  /// 重新标了别的状态就不再跳过。
  Future<MoTrackSnapshot> setCollection(int subjectId, int value, {String origin = MoTrackOrigin.user, String? title}) {
    if (!MoCollection.all.contains(value)) throw ArgumentError.value(value, 'value', '追番状态是 0–5');
    return _change(subjectId, (txn, id) async {
      await _setField(txn, id, 'collection', value, origin);
      if (origin == MoTrackOrigin.user) await _setPullSkip(txn, id, value == MoCollection.none);
    }, title: title);
  }

  /// 改评分（0–10，0 是没评分）。
  Future<MoTrackSnapshot> setRating(int subjectId, int value, {String origin = MoTrackOrigin.user, String? title}) {
    if (value < 0 || value > 10) throw ArgumentError.value(value, 'value', '评分是 0–10');
    return _change(subjectId, (txn, id) => _setField(txn, id, 'rating', value, origin), title: title);
  }

  static double _epOf(MoBgmEpisode e) => e.ep ?? e.sort;

  /// 「看到 N」= 前 N 集都看过：本篇里集号 ≤ N 的标成看过，> N 的标回没看。不知道剧集时只存数字，
  /// 取到剧集后用 [reconcile] 补逐集的。
  Future<MoTrackSnapshot> setEpStatus(int subjectId, int n, {String origin = MoTrackOrigin.user, List<MoBgmEpisode>? episodes, String? title}) {
    if (n < 0) throw ArgumentError.value(n, 'n', '集数不能小于 0');
    return _change(subjectId, (txn, id) async {
      final list = episodes ?? await _episodes(subjectId);
      final now = _clock().millisecondsSinceEpoch;
      var changed = false;
      if (list != null) {
        for (final e in list.where((e) => e.isMain)) {
          final want = _epOf(e) <= n ? MoEpisodeState.watched : MoEpisodeState.none;
          changed = await _putMark(txn, subjectId, e.id, ep: _epOf(e), main: true, state: want, origin: origin, at: now, onlyIfExists: want == MoEpisodeState.none) || changed;
        }
      }
      // 剧集外的（不知道剧集时）：集号大于 N 的标回没看。
      final extra = await txn.query('episode_marks',
          where: 'subject_id = ? AND main = 1 AND state = ? AND ep > ?', whereArgs: [subjectId, MoEpisodeState.watched, n]);
      for (final r in extra) {
        await txn.update('episode_marks', {'state': MoEpisodeState.none, 'updated_at': now, 'origin': origin},
            where: 'subject_id = ? AND episode_id = ?', whereArgs: [subjectId, r['episode_id']]);
        changed = true;
      }
      await _setField(txn, id, 'ep_status', n, origin);
      if (changed) await _markDirty(txn, id, const ['episodes'], origin);
    }, title: title);
  }

  /// 标一集（看完一集、剧集列表里点了）。改完重算「看到第几集」。
  Future<MoTrackSnapshot> markEpisode(int subjectId, int episodeId,
      {required double ep, bool main = true, int state = MoEpisodeState.watched, String origin = MoTrackOrigin.user, String? title}) {
    return _change(subjectId, (txn, id) async {
      final now = _clock().millisecondsSinceEpoch;
      if (await _putMark(txn, subjectId, episodeId, ep: ep, main: main, state: state, origin: origin, at: now)) {
        await _markDirty(txn, id, const ['episodes'], origin);
        await _recomputeEpStatus(txn, id, subjectId, origin);
      }
    }, title: title);
  }

  /// 取到剧集以后：只存了数字（「看到 N」）、还没有逐集记录的，补上前 N 集。
  Future<void> reconcile(int subjectId, List<MoBgmEpisode> episodes) => _serial(() async {
        final db = (await _store()).db;
        await db.transaction((txn) async {
          final f = await _liveFollow(txn, subjectId);
          if (f == null) return;
          final n = (f['ep_status'] as int?) ?? 0;
          if (n <= 0) return;
          final origin = (f['ep_status_origin'] as String?) ?? MoTrackOrigin.user;
          final at = (f['ep_status_at'] as int?) ?? _clock().millisecondsSinceEpoch;
          for (final e in episodes.where((e) => e.isMain && _epOf(e) <= n)) {
            await txn.insert(
              'episode_marks',
              {'subject_id': subjectId, 'episode_id': e.id, 'ep': _epOf(e), 'main': 1, 'state': MoEpisodeState.watched, 'updated_at': at, 'origin': origin},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        });
      });

  /// 写一集的状态；真的变了返回 true。[onlyIfExists] 时没有记录就不建（标回没看的不用建行）。
  Future<bool> _putMark(Transaction txn, int subjectId, int episodeId,
      {required double ep, required bool main, required int state, required String origin, required int at, bool onlyIfExists = false}) async {
    final old = await txn.query('episode_marks', columns: ['state'], where: 'subject_id = ? AND episode_id = ?', whereArgs: [subjectId, episodeId]);
    if (old.isEmpty) {
      if (onlyIfExists || state == MoEpisodeState.none) return false;
      await txn.insert('episode_marks', {'subject_id': subjectId, 'episode_id': episodeId, 'ep': ep, 'main': main ? 1 : 0, 'state': state, 'updated_at': at, 'origin': origin});
      return true;
    }
    if (old.first['state'] == state) return false;
    await txn.update('episode_marks', {'state': state, 'ep': ep, 'main': main ? 1 : 0, 'updated_at': at, 'origin': origin},
        where: 'subject_id = ? AND episode_id = ?', whereArgs: [subjectId, episodeId]);
    return true;
  }

  /// 有逐集记录时，「看到第几集」= 看过的本篇里最大的集号（不连着时也是最后一个看过的）。
  Future<void> _recomputeEpStatus(Transaction txn, String followId, int subjectId, String origin) async {
    final r = await txn.rawQuery(
        'SELECT MAX(ep) AS m FROM episode_marks WHERE subject_id = ? AND main = 1 AND state = ?', [subjectId, MoEpisodeState.watched]);
    final n = ((r.first['m'] as num?) ?? 0).floor();
    final cur = await txn.query('follows', columns: ['ep_status'], where: 'id = ?', whereArgs: [followId]);
    if (cur.isNotEmpty && cur.first['ep_status'] == n) return;
    await _setField(txn, followId, 'ep_status', n, origin);
  }

  /// 撤销：追番列、逐集记录、待推都恢复成改之前的样子（值、时间、来源、哪些字段待推）。这次新建的追番行
  /// 打删除标记。不另加待推，只有一种例外：改过的值在这期间已经推到了 Bangumi（快照变了），恢复的值和
  /// Bangumi 上现在的不一样，这个字段记成待推，把它改回去。
  Future<void> undo(MoTrackSnapshot s) => _serial(() async {
        final db = (await _store()).db;
        await db.transaction((txn) async {
          final now = _clock().millisecondsSinceEpoch;
          await txn.update('follows', {...s.follow, 'updated_at': now, if (s.createdFollow) 'deleted': 1}, where: 'id = ?', whereArgs: [s.followId]);
          await txn.delete('episode_marks', where: 'subject_id = ?', whereArgs: [s.subjectId]);
          for (final m in s.marks) {
            await txn.insert('episode_marks', m);
          }
          final before = {for (final r in s.sync) r['target']! as String: r};
          for (final cur in await txn.query('sync_state', where: 'follow_id = ?', whereArgs: [s.followId])) {
            final target = cur['target']! as String;
            final old = before[target];
            final dirty = <String>{...?_dirtySet(old?['dirty'])};
            if (target == MoSyncTarget.bangumi && !s.createdFollow) {
              dirty.addAll(_pushedMeanwhile(_snapOf(old?['remote_snapshot']), _snapOf(cur['remote_snapshot']), s));
            }
            await txn.update('sync_state', {'dirty': jsonEncode(dirty.toList()..sort()), 'pull_skip': (old?['pull_skip'] as int?) ?? 0},
                where: 'follow_id = ? AND target = ?', whereArgs: [s.followId, target]);
          }
        });
        notifyListeners();
      });

  static Set<String>? _dirtySet(Object? raw) => raw is String ? {for (final x in (jsonDecode(raw) as List)) x as String} : null;

  static Map<String, Object?> _snapOf(Object? raw) {
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final j = jsonDecode(raw);
      return j is Map ? j.cast<String, Object?>() : const {};
    } catch (_) {
      return const {};
    }
  }

  /// 改了以后、撤销以前，Bangumi 那边（快照）变了的字段里，恢复的值和它不一样的。
  static Set<String> _pushedMeanwhile(Map<String, Object?> was, Map<String, Object?> now, MoTrackSnapshot s) {
    final out = <String>{};
    for (final field in const ['collection', 'rating']) {
      final remote = now[field];
      if (remote == null || remote == was[field]) continue;
      if (((s.follow[field] as int?) ?? 0) != remote) out.add(field);
    }
    final wasW = was['watched'], nowW = now['watched'];
    if (nowW is List && jsonEncode(wasW) != jsonEncode(nowW)) {
      final restored = {
        for (final m in s.marks)
          if (m['main'] == 1 && m['state'] == MoEpisodeState.watched) m['episode_id']! as int,
      };
      final remote = {for (final x in nowW) if (x is int) x};
      if (restored.length != remote.length || !restored.containsAll(remote)) out.add('episodes');
    }
    return out;
  }

  // ------------------------------------------------------------------ 同步用（MoBangumiSync）

  /// 在写队列里开一个事务（和界面、播放的写入排在一起）。
  Future<T> syncTransaction<T>(Future<T> Function(Transaction txn) body) => _serial(() async {
        final db = (await _store()).db;
        final r = await db.transaction(body);
        notifyListeners();
        return r;
      });

  static Future<Map<String, Object?>?> liveFollowIn(DatabaseExecutor db, int subjectId) => _liveFollow(db, subjectId);

  /// 没有追番行就建一行（未标记），返回它的 id。
  Future<String> ensureFollowIn(Transaction txn, int subjectId, {String title = ''}) async {
    final f = await _liveFollow(txn, subjectId);
    if (f != null) return f['id']! as String;
    final now = _clock().millisecondsSinceEpoch;
    final id = const Uuid().v4();
    await txn.insert('follows', {'id': id, 'subject_id': subjectId, 'title': title, 'created_at': now, 'updated_at': now, 'deleted': 0});
    return id;
  }

  Future<void> setFieldIn(Transaction txn, String followId, String field, int value, String origin) => _setField(txn, followId, field, value, origin);

  Future<bool> putMarkIn(Transaction txn, int subjectId, int episodeId, {required double ep, required bool main, required int state, required String origin}) =>
      _putMark(txn, subjectId, episodeId, ep: ep, main: main, state: state, origin: origin, at: _clock().millisecondsSinceEpoch);

  Future<void> recomputeEpStatusIn(Transaction txn, String followId, int subjectId, String origin) => _recomputeEpStatus(txn, followId, subjectId, origin);

  /// 只给 Bangumi 记待推（冲突时本机赢、要推过去）。
  Future<void> markBangumiDirtyIn(Transaction txn, String followId, List<String> fields) => _markDirty(txn, followId, fields, MoTrackOrigin.moduo);

  // ------------------------------------------------------------------ 自动规则

  MoTrackChange _announce(String kind, int subjectId, int from, int to, MoTrackSnapshot snap, {String? title, double? ep}) {
    final c = MoTrackChange(kind: kind, subjectId: subjectId, from: from, to: to, snapshot: snap, title: title ?? '', ep: ep);
    lastAuto.value = c;
    return c;
  }

  /// 「想看」或「未标记」的真的看起来了（见 [MoPlayedMeter]）→ 「在看」。
  Future<MoTrackChange?> onPlaybackStarted(int subjectId, {String? title}) async {
    final r = await record(subjectId);
    if (r.collection != MoCollection.none && r.collection != MoCollection.wish) return null;
    final snap = await setCollection(subjectId, MoCollection.doing, origin: MoTrackOrigin.auto, title: title);
    return _announce('started', subjectId, r.collection, MoCollection.doing, snap, title: title);
  }

  /// 订阅一部「未标记」的番 → 「想看」。
  Future<MoTrackChange?> onSubscribed(int subjectId, {String? title}) async {
    final r = await record(subjectId);
    if (r.collection != MoCollection.none) return null;
    final snap = await setCollection(subjectId, MoCollection.wish, origin: MoTrackOrigin.auto, title: title);
    return _announce('subscribed', subjectId, r.collection, MoCollection.wish, snap, title: title);
  }

  /// 看完一集：标成看过；看的是最后一集（总集数已知）时状态改成「看过」。[ep]、[main] 不知道
  /// 时从剧集里找。
  Future<MoTrackChange?> onEpisodeFinished(int subjectId, int episodeId, {double? ep, bool? main, String? title}) async {
    final list = await _episodes(subjectId);
    final e = list?.where((x) => x.id == episodeId).firstOrNull;
    final number = e != null ? _epOf(e) : ep;
    if (number == null) return null;
    final isMain = e?.isMain ?? main ?? true;
    final before = await record(subjectId);
    if (before.watched.contains(episodeId)) return null;
    final snap = await markEpisode(subjectId, episodeId, ep: number, main: isMain, origin: MoTrackOrigin.auto, title: title);
    // 最后一集：本篇里最大的集号；没有剧集时用条目的集数。
    final mains = list?.where((x) => x.isMain).toList() ?? const <MoBgmEpisode>[];
    final total = mains.isNotEmpty ? mains.map(_epOf).reduce((a, b) => a > b ? a : b) : ((await _subject(subjectId))?.eps ?? 0).toDouble();
    if (isMain && total > 0 && number >= total && before.collection != MoCollection.done) {
      await setCollection(subjectId, MoCollection.done, origin: MoTrackOrigin.auto, title: title);
      return _announce('finished', subjectId, before.collection, MoCollection.done, snap, title: title, ep: number);
    }
    return _announce('episode', subjectId, before.collection, before.collection, snap, title: title, ep: number);
  }

  // ------------------------------------------------------------------ 接到播放上

  bool _attached = false;
  final Set<String> _finished = {};

  /// 播放触发的规则一条一条来：短片放到片尾时两条规则几乎同时到，不能让「在看」盖掉「看过」。
  Future<void> _rules = Future.value();
  void _runRule(Future<void> Function() rule) {
    _rules = _rules.then((_) => rule()).catchError((Object e) => debugPrint('[MoTracking] 播放的规则失败：${e.runtimeType}'));
  }

  /// 外框启动时调：装上播放的几个钩子，从观看记录回填一次（做过就跳过）。
  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    MoPlaybackEvents.onStart = (_) => _meter.open();
    MoPlaybackEvents.onPlaying = (path, pos, dur) {
      if (_meter.tick(path, pos, dur)) _runRule(() => _onWatching(path));
    };
    MoPlaybackEvents.onProgress = (path, pos, dur, progress) => _runRule(() => _onProgress(path, pos, dur, progress));
    try {
      final r = await backfillFromHistory();
      debugPrint('[MoTracking] $r');
    } catch (e) {
      debugPrint('[MoTracking] 回填失败（下次启动再试）：$e');
    }
  }

  /// 这一次真的看起来了。
  Future<void> _onWatching(String path) async {
    final row = names.of(path);
    if (row == null) return;
    try {
      await onPlaybackStarted(row.subjectId, title: row.seriesTitle);
    } catch (e) {
      debugPrint('[MoTracking] 改成在看失败：${e.runtimeType}');
    }
  }

  Future<void> _onProgress(String path, int positionMs, int durationMs, double progress) async {
    if (durationMs <= 0) return;
    final done = progress.clamp(0.0, 1.0) >= moCompletionProgressThreshold || positionMs >= durationMs - moCompletionTailToleranceMs;
    if (!done) return;
    final key = moNormalizePathKey(path);
    if (_finished.contains(key)) return;
    final row = names.of(path);
    final episodeId = row?.episodeId;
    if (row == null || episodeId == null) return;
    _finished.add(key);
    try {
      await onEpisodeFinished(row.subjectId, episodeId, ep: row.episodeNumber ?? row.episodeSort, title: row.seriesTitle);
    } catch (e) {
      _finished.remove(key);
      debugPrint('[MoTracking] 看完一集的规则失败：${e.runtimeType}');
    }
  }

  // ------------------------------------------------------------------ 从观看记录回填

  static const backfillKey = 'backfill.watch_history';

  /// 以前的观看记录里看完的集，标成看过（来源记成迁移，时间用观看记录的）。状态不动（以前看过但没标记的番留「未标记」）。
  /// 整个在一个事务里做，断了下次重来；已有的逐集记录不覆盖。
  Future<MoBackfillReport> backfillFromHistory({List<WatchHistoryItem>? history, List<MoRecognizedFileRow>? files}) => _serial(() async {
        final store = await _store();
        final db = store.db;
        final done = await db.query('kv', where: 'key = ?', whereArgs: [backfillKey]);
        if (done.isNotEmpty) return const MoBackfillReport(skipped: true);
        final sw = Stopwatch()..start();
        final items = history ?? await WatchHistoryDatabase.instance.getAllWatchHistory();
        final rows = files ?? await (await MoLibraryStore.instance()).recognizedFiles();
        final byKey = {for (final f in rows) moNormalizePathKey(f.playablePath): f};
        var completed = 0, marked = 0, unmatched = 0;
        final touched = <int, String>{};
        final episodeCache = <int, List<MoBgmEpisode>?>{};
        final plan = <({MoRecognizedFileRow file, double ep, bool main, int at})>[];
        for (final item in items) {
          if (!moHistoryCompleted(item)) continue;
          completed++;
          final f = byKey[moNormalizePathKey(item.filePath)];
          final eid = f?.episodeId;
          if (f == null || eid == null) {
            unmatched++;
            continue;
          }
          final list = episodeCache.containsKey(f.subjectId) ? episodeCache[f.subjectId] : (episodeCache[f.subjectId] = await _episodes(f.subjectId));
          final e = list?.where((x) => x.id == eid).firstOrNull;
          final ep = e != null ? _epOf(e) : (f.episodeNumber ?? f.episodeSort);
          if (ep == null) {
            unmatched++;
            continue;
          }
          plan.add((file: f, ep: ep, main: e?.isMain ?? true, at: item.lastWatchTime.millisecondsSinceEpoch));
        }
        await db.transaction((txn) async {
          for (final p in plan) {
            final exists = await txn.query('episode_marks',
                columns: ['state'], where: 'subject_id = ? AND episode_id = ?', whereArgs: [p.file.subjectId, p.file.episodeId]);
            touched[p.file.subjectId] = p.file.seriesTitle;
            if (exists.isNotEmpty) continue;
            await txn.insert(
              'episode_marks',
              {
                'subject_id': p.file.subjectId,
                'episode_id': p.file.episodeId,
                'ep': p.ep,
                'main': p.main ? 1 : 0,
                'state': MoEpisodeState.watched,
                'updated_at': p.at,
                'origin': MoTrackOrigin.migrated,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            marked++;
          }
          final now = _clock().millisecondsSinceEpoch;
          for (final e in touched.entries) {
            var f = await _liveFollow(txn, e.key);
            if (f == null) {
              await txn.insert('follows', {'id': const Uuid().v4(), 'subject_id': e.key, 'title': e.value, 'created_at': now, 'updated_at': now, 'deleted': 0});
              f = (await _liveFollow(txn, e.key))!;
            }
            final r = await txn.rawQuery(
                'SELECT MAX(ep) AS m, MAX(updated_at) AS t FROM episode_marks WHERE subject_id = ? AND main = 1 AND state = ?', [e.key, MoEpisodeState.watched]);
            final n = ((r.first['m'] as num?) ?? 0).floor();
            if (((f['ep_status'] as int?) ?? 0) < n) {
              await txn.update('follows', {'ep_status': n, 'ep_status_at': (r.first['t'] as int?) ?? now, 'ep_status_origin': MoTrackOrigin.migrated},
                  where: 'id = ?', whereArgs: [f['id']]);
            }
          }
          await txn.insert('kv', {'key': backfillKey, 'value': 'done'}, conflictAlgorithm: ConflictAlgorithm.replace);
        });
        sw.stop();
        notifyListeners();
        return MoBackfillReport(
            skipped: false, history: items.length, completed: completed, marked: marked, unmatched: unmatched, subjects: touched.length, elapsed: sw.elapsed);
      });

  // ------------------------------------------------------------------ 计数（报告）

  Future<Map<String, int>> counts() async {
    final db = (await _store()).db;
    Future<int> n(String sql, [List<Object?> args = const []]) async => ((await db.rawQuery(sql, args)).first.values.first as int?) ?? 0;
    return {
      'follows': await n('SELECT COUNT(*) FROM follows WHERE deleted = 0'),
      for (final c in MoCollection.all) 'collection_$c': await n('SELECT COUNT(*) FROM follows WHERE deleted = 0 AND collection = ?', [c]),
      'rules': await n('SELECT COUNT(*) FROM rules WHERE deleted = 0'),
      'episode_marks': await n('SELECT COUNT(*) FROM episode_marks'),
      'episode_marks_watched': await n('SELECT COUNT(*) FROM episode_marks WHERE state = ?', [MoEpisodeState.watched]),
      'sync_state': await n('SELECT COUNT(*) FROM sync_state'),
    };
  }
}
