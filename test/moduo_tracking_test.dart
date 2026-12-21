import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/tracking/mo_playback_events.dart';
import 'package:nipaplay/moduo/tracking/mo_played_meter.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 订阅库升到 v6（备份、退回）、追番记录（状态、看到第几集、评分、来源和待推）、
/// 三条自动规则和撤销、从观看记录回填、播放的两个钩子。
List<MoBgmEpisode> _eps(int n, {int firstId = 100}) => [
      for (var i = 1; i <= n; i++) MoBgmEpisode(id: firstId + i, type: 0, sort: i.toDouble(), ep: i.toDouble()),
      MoBgmEpisode(id: firstId + 900, type: 1, sort: 1, ep: 1),
    ];

void main() {
  sqfliteFfiInit();

  group('订阅库 v5 → v6', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('moduo_subs'));
    tearDown(() async => tmp.delete(recursive: true));

    Future<String> v5() async {
      final path = '${tmp.path}/subscriptions.db';
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: 5, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 5)));
      // 找番建的站点订阅：站点订阅源 + 按订阅源认的规则。
      await db.insert('feeds', {
        'id': 'feed-site', 'label': '', 'host': 'mikanani.me', 'secret_key': 'k', 'origin': 'site', 'interval_min': 30,
        'created_at': 1, 'updated_at': 1, 'site_key': 'mikan:3141:583', 'site_name': '喵萌奶茶屋',
      });
      for (final (id, sid, created, deleted) in [('f1', 568244, 10, 0), ('f2', 568244, 20, 0), ('f3', 400602, 5, 0), ('f4', 1, 1, 1)]) {
        await db.insert('follows', {'id': id, 'subject_id': sid, 'title': 't$id', 'created_at': created, 'updated_at': created + 1, 'deleted': deleted});
      }
      await db.insert('rules', {'id': 'r1', 'follow_id': 'f2', 'feed_ids': '["feed-site"]', 'created_at': 1, 'updated_at': 1, 'feed_scoped': 1});
      await db.insert('rules', {'id': 'r2', 'follow_id': 'f3', 'created_at': 1, 'updated_at': 1});
      await db.close();
      return path;
    }

    test('升级前留备份；追番加列、旧订阅算在看（来源是迁移）；重复的追番并到最早的那条；站点订阅原样', () async {
      final path = await v5();
      final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
      expect(File('$path.v5.bak').existsSync(), isTrue);
      expect(await store.db.getVersion(), MoFeedStore.version);
      final live = {for (final r in await store.db.query('follows', where: 'deleted = 0')) r['id']: r};
      expect(live.keys.toSet(), {'f1', 'f3'}, reason: 'f2 和 f1 是同一部，并到早建的 f1');
      expect(live['f1']!['collection'], 3);
      expect(live['f1']!['collection_origin'], 'migrated');
      expect(live['f1']!['collection_at'], 11);
      expect((await store.db.query('follows', where: "id = 'f4'")).single['collection'], 0, reason: '删了的不动');
      expect((await store.db.query('rules', where: "id = 'r1'")).single['follow_id'], 'f1');
      expect((await store.db.query('rules', where: "id = 'r1'")).single['feed_scoped'], 1);
      expect((await store.db.query('feeds')).single['site_key'], 'mikan:3141:583');
      for (final t in ['episode_marks', 'sync_state']) {
        expect(await store.db.query(t), isEmpty, reason: t);
      }
      // 只有「累计上限已经合过」那一笔。
      expect([for (final r in await store.db.query('kv')) r['key']], ['caps_merged'], reason: 'kv');
      await store.db.close();
      // 再开一次：不再备份、不出错。
      final again = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
      expect(await again.db.getVersion(), MoFeedStore.version);
      await again.db.close();
    });

    test('升级失败：回滚，原来的数据一点不少', () async {
      final path = '${tmp.path}/subscriptions.db';
      // 一份坏的 v5：版本号写着 5，表却缺了 follows。
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: 1, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 1)));
      await db.insert('feeds', {'id': 'feed-a', 'host': 'h', 'secret_key': 'k', 'created_at': 1, 'updated_at': 1});
      await db.setVersion(5);
      await db.close();
      final before = File(path).readAsBytesSync();
      await expectLater(MoFeedStore.openAt(path, factory: databaseFactoryFfi), throwsA(anything));
      expect(File(path).readAsBytesSync(), before);
      final check = await databaseFactoryFfi.openDatabase(path);
      expect(await check.getVersion(), 5);
      expect(await check.query('feeds'), hasLength(1));
      await check.close();
    });
  });

  group('看过哪些章节', () {
    late MoFeedStore store;
    late MoTracking t;
    setUp(() async {
      store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      t = MoTracking(store: () async => store, episodesOf: (_) async => null, subjectOf: (_) async => null);
    });
    tearDown(() => store.db.close());

    test('没有记录、只标了状态：都没看过', () async {
      expect(await t.watchedChapters(1, _eps(12)), isEmpty);
      await t.setCollection(1, MoCollection.doing);
      expect(await t.watchedChapters(1, [const MoBgmEpisode(id: 100, type: 0, sort: 0, ep: 0), ..._eps(12)]), isEmpty, reason: '第 0 集也不算');
    });

    test('「看到第 N 集」但没有逐集的：前 N 集，番外不算；第二季按条目内的集号', () async {
      await t.setEpStatus(1, 3);
      expect(await store.db.query('episode_marks'), isEmpty, reason: '不知道剧集，只存了数字');
      expect(await t.watchedChapters(1, _eps(12)), {101, 102, 103});
      final season2 = [for (var i = 1; i <= 12; i++) MoBgmEpisode(id: 1000 + i, type: 0, sort: 12.0 + i, ep: i.toDouble())];
      expect(await t.watchedChapters(1, season2), {1001, 1002, 1003});
      // 和番剧页打开时补出来的一样。
      final before = await t.watchedChapters(1, _eps(12));
      await t.reconcile(1, _eps(12));
      expect((await t.record(1)).watched, before);
    });

    test('逐集标过的照标的：标回没看的不算，往后单独看过的算', () async {
      await t.setEpStatus(1, 5, episodes: _eps(12));
      await t.markEpisode(1, 103, ep: 3, state: MoEpisodeState.none);
      expect(await t.watchedChapters(1, _eps(12)), {101, 102, 104, 105});
      await t.markEpisode(1, 1001, ep: 1, main: false);
      expect(await t.watchedChapters(1, _eps(12)), {101, 102, 104, 105}, reason: '番外不算');
    });
  });

  group('追番记录', () {
    late MoFeedStore store;
    late MoTracking t;
    var now = DateTime(2026, 11, 15, 20);
    final episodes = <int, List<MoBgmEpisode>>{};
    final subjects = <int, MoBgmSubject>{};

    setUp(() async {
      store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      now = DateTime(2026, 11, 15, 20);
      episodes
        ..clear()
        ..[1] = _eps(12);
      subjects
        ..clear()
        ..[1] = const MoBgmSubject(id: 1, name: 'n', nameCn: '药屋少女的呢喃', eps: 12)
        ..[2] = const MoBgmSubject(id: 2, name: 'm', nameCn: '不知道剧集的番', eps: 0);
      t = MoTracking(
        store: () async => store,
        clock: () => now,
        episodesOf: (id) async => episodes[id],
        subjectOf: (id) async => subjects[id],
      );
    });
    tearDown(() => store.db.close());

    Future<Map<String, Object?>> follow(int sid) async =>
        (await store.db.query('follows', where: 'subject_id = ? AND deleted = 0', whereArgs: [sid])).single;

    test('改状态：没有追番行就建一行（名字取资料），带时间和来源；本机改的记成两边都待推', () async {
      await t.setCollection(1, MoCollection.wish);
      final f = await follow(1);
      expect((f['title'], f['collection'], f['collection_origin']), ('药屋少女的呢喃', 1, 'user'));
      expect(f['collection_at'], now.millisecondsSinceEpoch);
      expect(await t.dirtyOf(1), {'bangumi': {'collection'}, 'moduo': {'collection'}});
      expect(() => t.setCollection(1, 6), throwsArgumentError);
    });

    test('来源：从 Bangumi 读回来的不记待推（不上传到摩多的服务）；从摩多账号读回来的只记 Bangumi；本机再改一次就两边都推', () async {
      await t.setCollection(1, MoCollection.doing, origin: MoTrackOrigin.bangumi);
      await t.setRating(1, 8, origin: MoTrackOrigin.bangumi);
      expect(await t.dirtyOf(1), isEmpty);
      expect((await t.record(1)).ratingOrigin, 'bangumi');
      await t.setCollection(1, MoCollection.onHold, origin: MoTrackOrigin.moduo);
      expect(await t.dirtyOf(1), {'bangumi': {'collection'}});
      await t.setRating(1, 9);
      expect(await t.dirtyOf(1), {'bangumi': {'collection', 'rating'}, 'moduo': {'rating'}});
      expect((await t.record(1)).ratingOrigin, 'user');
    });

    test('改回未标记：记住回拉时跳过这部；重新标了就不跳过', () async {
      await t.setCollection(1, MoCollection.doing);
      expect(await t.pullSkipped(1), isFalse);
      await t.setCollection(1, MoCollection.none);
      expect(await t.pullSkipped(1), isTrue);
      await t.setCollection(1, MoCollection.wish);
      expect(await t.pullSkipped(1), isFalse);
    });

    test('「看到 N」= 前 N 集都看过：直接输数、加一、减一；特别篇不算', () async {
      await t.setEpStatus(1, 7);
      var r = await t.record(1);
      expect(r.epStatus, 7);
      expect(r.watched, {for (var i = 1; i <= 7; i++) 100 + i});
      // 加一：标下一集。
      await t.setEpStatus(1, 8);
      expect((await t.record(1)).watched, contains(108));
      // 减一：把最后那集标回没看。
      await t.setEpStatus(1, 7);
      r = await t.record(1);
      expect((r.epStatus, r.watched.contains(108)), (7, false));
      expect((await t.dirtyOf(1))['bangumi'], containsAll(['ep_status', 'episodes']));
      await t.setEpStatus(1, 0);
      expect((await t.record(1)).watched, isEmpty);
    });

    test('看过的不连着：数字写最后一个看过的集号', () async {
      await t.markEpisode(1, 101, ep: 1);
      await t.markEpisode(1, 105, ep: 5);
      expect((await t.record(1)).epStatus, 5);
      await t.markEpisode(1, 105, ep: 5, state: MoEpisodeState.none);
      expect((await t.record(1)).epStatus, 1);
    });

    test('不知道剧集时只存数字；取到剧集后补上前 N 集', () async {
      await t.setEpStatus(2, 3);
      expect((await t.record(2)).watched, isEmpty);
      expect((await t.record(2)).epStatus, 3);
      await t.reconcile(2, _eps(10, firstId: 200));
      expect((await t.record(2)).watched, {201, 202, 203});
    });

    test('评分 0–10', () async {
      await t.setRating(1, 10);
      expect((await t.record(1)).rating, 10);
      expect(() => t.setRating(1, 11), throwsArgumentError);
    });

    group('自动规则', () {
      test('想看或未标记的看起来了 → 在看；已经在看、看过的不动；能撤销（时间、来源一起恢复）', () async {
        final c = (await t.onPlaybackStarted(1))!;
        expect((c.kind, c.from, c.to), ('started', 0, 3));
        expect(t.lastAuto.value, same(c));
        expect(await t.onPlaybackStarted(1), isNull);
        await t.undo(c.snapshot);
        expect((await store.db.query('follows', where: 'subject_id = 1 AND deleted = 0')), isEmpty, reason: '这次新建的追番行撤销时打删除标记');
        await t.setCollection(1, MoCollection.wish);
        final at = (await follow(1))['collection_at'];
        now = now.add(const Duration(minutes: 5));
        final c2 = (await t.onPlaybackStarted(1))!;
        expect(c2.from, 1);
        await t.undo(c2.snapshot);
        final f = await follow(1);
        expect((f['collection'], f['collection_at'], f['collection_origin']), (1, at, 'user'));
      });

      test('看完一集：标成看过；看完最后一集 → 看过；同一集再报不重复', () async {
        await t.setCollection(1, MoCollection.doing);
        final e = (await t.onEpisodeFinished(1, 105))!;
        expect((e.kind, e.to), ('episode', 3));
        expect((await t.record(1)).epStatus, 5);
        expect(await t.onEpisodeFinished(1, 105), isNull);
        final last = (await t.onEpisodeFinished(1, 112))!;
        expect((last.kind, last.from, last.to), ('finished', 3, 2));
        expect((await t.record(1)).collection, MoCollection.done);
        await t.undo(last.snapshot);
        final r = await t.record(1);
        expect((r.collection, r.watched.contains(112)), (MoCollection.doing, false));
      });

      test('特别篇看完不算最后一集', () async {
        await t.setCollection(1, MoCollection.doing);
        final sp = (await t.onEpisodeFinished(1, 1000))!;
        expect(sp.kind, 'episode');
        expect((await t.record(1)).epStatus, 0);
      });

      test('不知道剧集时用条目的集数判断最后一集', () async {
        subjects[3] = const MoBgmSubject(id: 3, name: 'x', eps: 2);
        final c = (await t.onEpisodeFinished(3, 302, ep: 2))!;
        expect(c.kind, 'finished');
      });

      test('订阅未标记的番 → 想看；已经有状态的不动', () async {
        final c = (await t.onSubscribed(1))!;
        expect((c.kind, c.to), ('subscribed', 1));
        await t.setCollection(1, MoCollection.doing);
        expect(await t.onSubscribed(1), isNull);
      });
    });

    test('从观看记录回填：看完的标成看过（来源迁移、时间用观看记录的）；状态不动；对不上的数出来；做过就跳过', () async {
      final watched = DateTime(2026, 10, 1, 21);
      WatchHistoryItem item(String path, double progress) => WatchHistoryItem(
          filePath: path, animeName: 'x', watchProgress: progress, lastPosition: (progress * 1440000).round(), duration: 1440000, lastWatchTime: watched);
      final files = [
        for (var i = 1; i <= 3; i++)
          MoRecognizedFileRow(playablePath: 'D:\\Anime\\Kusuriya\\$i.mkv', subjectId: 1, seriesTitle: '药屋', episodeId: 100 + i, episodeNumber: i.toDouble()),
        const MoRecognizedFileRow(playablePath: 'D:\\Anime\\Other\\1.mkv', subjectId: 9, seriesTitle: '别的'),
      ];
      final history = [
        item('d:/anime/kusuriya/1.mkv', 1.0),
        item('D:\\Anime\\Kusuriya\\2.mkv', 0.95),
        item('D:\\Anime\\Kusuriya\\3.mkv', 0.4),
        item('D:\\Anime\\Other\\1.mkv', 1.0),
        item('D:\\Gone\\1.mkv', 1.0),
      ];
      final r = await t.backfillFromHistory(history: history, files: files);
      expect((r.skipped, r.history, r.completed, r.marked, r.unmatched, r.subjects), (false, 5, 4, 2, 2, 1));
      final rec = await t.record(1);
      expect((rec.collection, rec.epStatus, rec.epStatusOrigin), (0, 2, 'migrated'));
      expect(rec.watched, {101, 102});
      final marks = await store.db.query('episode_marks', where: 'episode_id = 101');
      expect((marks.single['origin'], marks.single['updated_at']), ('migrated', watched.millisecondsSinceEpoch));
      expect(await t.dirtyOf(1), isEmpty, reason: '迁移来的等第一次同步再比较');
      expect((await t.backfillFromHistory(history: history, files: files)).skipped, isTrue);
    });

    group('播放的钩子', () {
      const ep4 = 'D:\\Anime\\Kusuriya\\4.mkv';
      const ep5 = 'D:\\Anime\\Kusuriya\\5.mkv';
      const short = 'D:\\Anime\\Short\\1.mkv';
      const full = 1440000;
      var ms = 0;
      late MoTracking hooked;

      setUp(() async {
        ms = 0;
        subjects[3] = const MoBgmSubject(id: 3, name: 's', nameCn: '短片', eps: 1);
        final names = MoLibraryNames()
          ..debugSet([
            const MoRecognizedFileRow(playablePath: ep4, subjectId: 1, seriesTitle: '药屋', episodeId: 104, episodeNumber: 4),
            const MoRecognizedFileRow(playablePath: ep5, subjectId: 1, seriesTitle: '药屋', episodeId: 105, episodeNumber: 5),
            const MoRecognizedFileRow(playablePath: short, subjectId: 3, seriesTitle: '短片', episodeId: 301, episodeNumber: 1),
          ]);
        hooked = MoTracking(
            store: () async => store,
            clock: () => now,
            episodesOf: (id) async => episodes[id],
            subjectOf: (id) async => subjects[id],
            names: names,
            meter: MoPlayedMeter(clockMs: () => ms));
        await hooked.backfillFromHistory(history: const [], files: const []);
        await hooked.attach();
      });
      tearDown(() {
        MoPlaybackEvents.onStart = null;
        MoPlaybackEvents.onPlaying = null;
        MoPlaybackEvents.onProgress = null;
      });

      Future<MoTrackRecord> settled([int id = 1]) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return hooked.record(id);
      }

      // 从 [from] 起连着放 [seconds] 秒，一秒报一次；返回放到哪
      int play(String path, int seconds, {int from = 0, int duration = full}) {
        MoPlaybackEvents.onPlaying!(path, from, duration);
        for (var i = 1; i <= seconds; i++) {
          ms += 1000;
          MoPlaybackEvents.onPlaying!(path, from + i * 1000, duration);
        }
        return from + seconds * 1000;
      }

      test('打开就退、放 3 秒就退 → 不动，也不记待推', () async {
        MoPlaybackEvents.onStart!(ep4);
        expect((await settled()).collection, MoCollection.none);
        play(ep4, 3);
        expect((await settled()).collection, MoCollection.none);
        expect(await store.db.query('follows'), isEmpty);
        expect(hooked.lastAuto.value, isNull);
      });

      test('放满 60 秒 → 在看，只报一次；59 秒还不动', () async {
        await hooked.setCollection(1, MoCollection.wish);
        MoPlaybackEvents.onStart!(ep4);
        final at = play(ep4, 59);
        expect((await settled()).collection, MoCollection.wish);
        play(ep4, 1, from: at);
        final r = await settled();
        expect(r.collection, MoCollection.doing);
        expect(r.watched, isEmpty);
        final c = hooked.lastAuto.value!;
        expect((c.kind, c.from, c.to), ('started', MoCollection.wish, MoCollection.doing));
        await hooked.undo(c.snapshot);
        play(ep4, 120, from: at + 1000);
        expect((await settled()).collection, MoCollection.wish, reason: '撤销以后，这一次接着放不再改');
      });

      test('从 8:20 续播也要再放满 60 秒', () async {
        MoPlaybackEvents.onStart!(ep4);
        final at = play(ep4, 30, from: 500000);
        expect((await settled()).collection, MoCollection.none);
        play(ep4, 30, from: at);
        expect((await settled()).collection, MoCollection.doing);
      });

      test('拖进度条、暂停的时间不算', () async {
        MoPlaybackEvents.onStart!(ep4);
        play(ep4, 10);
        play(ep4, 10, from: 700000); // 往后拖
        play(ep4, 10, from: 100000); // 往回拖
        ms += 600000; // 暂停 10 分钟
        play(ep4, 10, from: 111000);
        expect((await settled()).collection, MoCollection.none);
        play(ep4, 25, from: 121000);
        expect((await settled()).collection, MoCollection.doing);
      });

      test('中途换片、重新打开都从头算，同一部番的两集也不加在一起', () async {
        MoPlaybackEvents.onStart!(ep4);
        play(ep4, 40);
        play(ep5, 40); // 直接换片，没有经过「打开」
        MoPlaybackEvents.onStart!(ep5);
        play(ep5, 40, from: 40000);
        expect((await settled()).collection, MoCollection.none);
      });

      test('打开以前看完的一集：旧进度写回来不算这次看完，状态不动；接着片尾放几秒也不算', () async {
        MoPlaybackEvents.onStart!(ep4);
        MoPlaybackEvents.onProgress!(ep4, 1430000, full, 0.99);
        play(ep4, 3);
        final r = await settled();
        expect(r.collection, MoCollection.none);
        expect(r.watched, {104});
        MoPlaybackEvents.onStart!(ep4);
        play(ep4, 5, from: 1430000);
        expect((await settled()).collection, MoCollection.none);
      });

      test('不到 60 秒的短片放到片尾也算；只有这一集的直接是看过，「在看」不会盖掉它', () async {
        MoPlaybackEvents.onStart!(short);
        play(short, 38, duration: 40000);
        MoPlaybackEvents.onProgress!(short, 38000, 40000, 0.95);
        final r = await settled(3);
        expect(r.collection, MoCollection.done);
        expect(r.watched, {301});
      });

      test('看完一集 → 标这一集；认不出的文件不动', () async {
        MoPlaybackEvents.onStart!('D:\\Unknown\\x.mkv');
        play('D:\\Unknown\\x.mkv', 90);
        expect((await settled()).collection, MoCollection.none);
        MoPlaybackEvents.onStart!(ep4);
        play(ep4, 60, from: 500000);
        MoPlaybackEvents.onProgress!(ep4, 600000, full, 0.4);
        var r = await settled();
        expect(r.collection, MoCollection.doing);
        expect(r.watched, isEmpty);
        MoPlaybackEvents.onProgress!(ep4, 1430000, full, 0.99);
        r = await settled();
        expect(r.watched, {104});
        expect(r.epStatus, 4);
      });
    });

    test('计数', () async {
      await t.setCollection(1, MoCollection.doing);
      await t.setEpStatus(1, 2);
      final c = await t.counts();
      expect((c['follows'], c['collection_3'], c['episode_marks_watched']), (1, 1, 2));
      expect(jsonEncode(c), contains('sync_state'));
    });
  });
}
