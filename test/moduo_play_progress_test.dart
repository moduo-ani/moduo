import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_play_progress.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 来源目录里视频的播放进度，和摩多自己存的那份进度：
/// 番剧按集共用，别的视频按文件（内容指纹：大小加修改时间到秒，撞了按路径，不读文件内容）。
const _local = MoSourceRef(MoSourceKind.local, 'D:/anime');
const _nas = MoSourceRef(MoSourceKind.webdav, 'nas');

MoProgressRow _row(String key, {int pos = 720000, int dur = 1440000, bool done = false, String? from}) => MoProgressRow(
    key: key, positionMs: pos, durationMs: dur, completed: done, updatedAt: DateTime(2026, 11, 26), lastSource: 'x', lastRel: from);

MoFolderFile _v(String name, {int? subject, int? ep}) => MoFolderFile(
    source: _nas, relPath: 'd/$name', dirPath: 'd', name: name, locator: '/d/$name', playablePath: 'webdav://nas/d/$name', subjectId: subject, episodeId: ep);

void main() {
  sqfliteFfiInit();

  group('算法', () {
    test('番剧的一集看集那一行；标了看过就是看完；看完了但没标看过不画', () {
      final a = _v('A - 03.mkv', subject: 1, ep: 103);
      final c = _v('A - 04.mkv', subject: 1, ep: 104);
      final d = _v('A - 05.mkv', subject: 1, ep: 105);
      final p = MoPlayProgress.build({'ep:103': _row('ep:103'), 'ep:105': _row('ep:105', pos: 1435000, done: true)}, watchedOf: {1: {104}});
      expect(p.of(a).state, MoPlayState.partial);
      expect(p.of(a).progress, closeTo(0.5, 0.001));
      expect(p.of(c).state, MoPlayState.done, reason: '标了看过');
      expect(p.of(d).state, MoPlayState.none, reason: '和剧集行一样不算看完，也不画条');
    });

    test('没认出的视频看它的「文件」键：看完就是看完，没看过什么都没有', () {
      final x = _v('random.mp4');
      final y = _v('other.mp4');
      final z = _v('started.mp4');
      final p = MoPlayProgress.build(
        {'fp:1:1': _row('fp:1:1', done: true), 'fp:2:2': _row('fp:2:2', pos: 360000)},
        fileKeys: {'webdav|nas|d/random.mp4': 'fp:1:1', 'webdav|nas|d/other.mp4': 'fp:9:9', 'webdav|nas|d/started.mp4': 'fp:2:2'},
      );
      expect(p.of(x).state, MoPlayState.done);
      expect(p.of(y).state, MoPlayState.none);
      expect(p.of(z).state, MoPlayState.partial);
      expect(p.of(z).progress, closeTo(0.25, 0.001));
    });
  });

  group('存储', () {
    late MoLibraryDb db;
    late MoPlayProgressStore store;
    setUp(() async {
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoPlayProgressStore.forStore(MoLibraryStore(db));
    });
    tearDown(() => db.close());

    // 片库里放一个文件，返回它的播放路径。
    Future<String> put(MoSourceRef s, String rel, {int size = 1 << 30, int? mtime = 1764100000123, int? subject, int? ep}) async {
      final name = rel.split('/').last;
      final locator = s.kind == MoSourceKind.local ? 'D:/anime/$rel' : '/$rel';
      await db.db.insert('files', {
        'source_kind': s.kind.name,
        'source_id': s.id,
        'rel_path': rel,
        'dir_path': rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '',
        'name': name,
        'locator': locator,
        'size': size,
        'mtime': mtime,
        'first_seen': 0,
        'last_seen': 0,
        'parser_version': 1,
        'subject_id': subject,
        'episode_id': ep,
      });
      return MoLibrarySources.playablePath(s.kind, s.id, locator);
    }

    WatchHistoryItem seen(String path, {int pos = 720000, int dur = 1440000, DateTime? at}) => WatchHistoryItem(
        filePath: path, animeName: 'x', watchProgress: pos / dur, lastPosition: pos, duration: dur, lastWatchTime: at ?? DateTime(2026, 11, 26, 20));

    test('同一集的两个版本：第一个看到一半，打开第二个从同一处接着放；同一个文件再开也是这一处（播放器自己记的更新时用它）', () async {
      final a = await put(_local, 'A/[甲] A - 03 [1080p].mkv', size: 100, subject: 1, ep: 103);
      final b = await put(_local, 'A/[乙] A - 03 [720p].mkv', size: 200, subject: 1, ep: 103);
      await store.record(seen(a));
      expect(await store.resumeFor(b), 720000);
      expect(await store.resumeFor(a), 720000, reason: '同一个文件再开，结果一样');
      expect(await store.resumeFor(a, ownPosition: (_) async => 730000), 730000, reason: '最近在这个文件上看的：用播放器按路径记的（更新）');
      expect(await store.resumeFor(b, ownPosition: (_) async => 1), 720000, reason: '别的文件上看的：不看这个文件自己记的');
      // 文件夹里两个版本的进度一样
      final files = [
        for (final (rel, size) in [('A/[甲] A - 03 [1080p].mkv', 100), ('A/[乙] A - 03 [720p].mkv', 200)])
          MoFolderFile(
              source: _local, relPath: rel, dirPath: 'A', name: rel.split('/').last, locator: 'D:/anime/$rel', playablePath: 'D:/anime/$rel',
              size: size, modified: DateTime.fromMillisecondsSinceEpoch(1764100000123), subjectId: 1, episodeId: 103),
      ];
      final keys = await store.fileKeys([for (final f in files) MoPlayProgress.ref(f)]);
      final p = MoPlayProgress.build(await store.rows([...keys.values, 'ep:103']), fileKeys: keys);
      expect(p.of(files[0]).progress, closeTo(0.5, 0.001));
      expect(p.of(files[1]).progress, closeTo(0.5, 0.001));
      // 又在第二个上看到 80%：第一个打开时接着这里
      await store.record(seen(b, pos: 1152000, at: DateTime(2026, 11, 26, 21)));
      expect(await store.resumeFor(a), 1152000);
      // 旧的记录晚到不盖掉新的
      await store.record(seen(a, pos: 10000, at: DateTime(2026, 11, 26, 19)));
      expect(await store.resumeFor(a), 1152000);
    });

    test('本机一份、WebDAV 一份（没认出来）：修改时间本机到毫秒、WebDAV 到秒，指纹一样，接得上', () async {
      final l = await put(_local, 'B/clip.mkv', mtime: 1764100000987);
      final w = await put(_nas, 'video/clip.mkv', mtime: 1764100000000);
      await store.record(seen(l));
      expect(await store.resumeFor(w), 720000);
    });

    test('没认出的视频改了名再打开，接得上', () async {
      final old = await put(_local, 'C/old name.mkv');
      await store.record(seen(old));
      final renamed = await put(_local, 'C/new name.mkv');
      await db.db.update('files', {'missing_since': 1}, where: 'name = ?', whereArgs: ['old name.mkv']);
      expect(await store.resumeFor(renamed), 720000);
    });

    test('两个不相干的文件大小和修改时间碰巧一样：退回按路径，互不串', () async {
      final x = await put(_local, 'D/x.mkv');
      final y = await put(_local, 'D/y.mkv');
      await store.record(seen(x));
      expect(await store.resumeFor(y), isNull);
      final keys = (await db.db.query('play_progress')).map((r) => r['key']).toList();
      expect(keys, ['path:local|D:/anime|D/x.mkv']);
    });

    test('大小为 0、没有修改时间的不算指纹，按路径', () async {
      expect(MoPlayProgressStore.fingerprint(0, 1), isNull);
      expect(MoPlayProgressStore.fingerprint(5, null), isNull);
      expect(MoPlayProgressStore.fingerprint(5, 1999), 'fp:5:1');
      final z = await put(_local, 'E/z.mkv', mtime: null);
      await store.record(seen(z));
      expect((await db.db.query('play_progress')).single['key'], 'path:local|D:/anime|E/z.mkv');
    });

    test('续播只看停在哪：九成以后、离结尾还有 20 多秒，算看完了也接着放；离结尾不到 15 秒、播完了从头；片库外的路径不记', () async {
      final a = await put(_local, 'F/a.mkv', subject: 2, ep: 201);
      final b = await put(_local, 'F/b.mkv', size: 7, subject: 2, ep: 201);
      await store.record(seen(a, pos: 1440000 - 25000));
      expect(await store.resumeFor(b), 1440000 - 25000, reason: '已经算看完（≥ 90%），但离结尾还有 25 秒：接着放');
      await store.record(seen(a, pos: 1440000 - 10000, at: DateTime(2026, 11, 26, 21)));
      expect(await store.resumeFor(b), 0, reason: '离结尾不到 15 秒：从头');
      expect(await store.resumeFor(a), 0, reason: '同一个文件也一样');
      await store.record(seen(a, pos: 1440000, at: DateTime(2026, 11, 26, 22)));
      expect(await store.resumeFor(b), 0, reason: '播完了：从头');
      expect(MoPlayProgressStore.resumeFrom(0, 1440000), 0);
      expect(MoPlayProgressStore.resumeFrom(1424999, 1440000), 1424999);
      expect(MoPlayProgressStore.resumeFrom(1425000, 1440000), 0);
      await store.record(seen('D:/elsewhere/x.mkv'));
      expect(await store.resumeFor('D:/elsewhere/x.mkv'), isNull);
    });

    test('观看记录只导一次，对不上片库的跳过', () async {
      final a = await put(_local, 'G/a.mkv', subject: 3, ep: 301);
      final b = await put(_local, 'G/b.mkv', size: 9, subject: 3, ep: 301);
      expect(await store.importHistoryOnce([seen(a), seen('D:/elsewhere/y.mkv')]), 1);
      expect(await store.resumeFor(b), 720000);
      expect(await store.importHistoryOnce([seen(b, pos: 5000, at: DateTime(2027))]), 0, reason: '导过了');
    });
  });

  group('格子', () {
    Future<void> pump(WidgetTester tester, MoFolderView view, MoPlayMark mark) async {
      await tester.pumpWidget(MaterialApp(
        theme: MoTheme.build(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
                width: view == MoFolderView.small ? 280 : 236,
                child: MoFolderTile(view: view, data: MoTileData(key: 'k', kind: MoTileKind.video, name: '某番 - 01.mkv', mark: mark), selected: false, hovered: false)),
          ),
        ),
      ));
    }

    for (final view in [MoFolderView.small, MoFolderView.medium, MoFolderView.large]) {
      testWidgets('${view.name}：看到一半画条、看完换成对勾、没看过什么都不画', (tester) async {
        await pump(tester, view, const MoPlayMark(MoPlayState.partial, 0.4));
        final bar = find.byKey(const ValueKey('mo-play-bar-k'));
        expect(bar, findsOneWidget);
        expect(tester.getSize(bar).height, view == MoFolderView.small ? 2 : 3);
        expect(find.byKey(const ValueKey('mo-play-done-k')), findsNothing);
        await pump(tester, view, MoPlayMark.done);
        expect(find.byKey(const ValueKey('mo-play-bar-k')), findsNothing, reason: '看完不画条');
        expect(find.byKey(const ValueKey('mo-play-done-k')), findsOneWidget);
        if (view != MoFolderView.small) {
          expect(tester.getSize(find.byKey(const ValueKey('mo-play-done-k'))), const Size(20, 20));
        }
        await pump(tester, view, MoPlayMark.none);
        expect(find.byKey(const ValueKey('mo-play-bar-k')), findsNothing);
        expect(find.byKey(const ValueKey('mo-play-done-k')), findsNothing);
      });
    }
  });
}
