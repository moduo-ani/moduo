import 'dart:async';
import 'dart:convert';

import 'package:nipaplay/moduo/library/mo_play_progress.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/library/mo_folder_columns.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelectable;
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_library_unrecognized.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库的文件管理（大纲加资源管理器）。数据库在内存里，来源是假的列目录器，不碰硬盘和网络。

const _nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: '客厅 NAS', address: 'https://nas.example.test/dav');
const _local = MoSourceRef(MoSourceKind.local, r'D:\Anime', label: 'Anime');

MoListedEntry _video(String dir, String name, {int size = 1 << 30}) =>
    MoListedEntry(name: name, isDirectory: false, locator: '/$dir/$name', size: size);
MoListedEntry _dir(String parent, String name) => MoListedEntry(name: name, isDirectory: true, locator: '/$parent/$name/');

class _Lister extends MoLibraryLister {
  _Lister(this.source, this.listing, {this.all = const {}});
  @override
  final MoSourceRef source;
  final Map<String, List<MoListedEntry>> listing;

  /// listAll 才给的（隐藏文件等）。
  final Map<String, List<MoListedEntry>> all;
  final calls = <String>[];
  bool down = false;
  @override
  String get rootLocator => '/';
  @override
  Duration get minInterval => Duration.zero;
  @override
  Future<List<MoListedEntry>> list(String locator) async {
    calls.add(locator);
    if (down) throw const SocketExceptionLike();
    return [for (final e in listing[locator] ?? const <MoListedEntry>[]) if (e.isDirectory || moIsLibraryVideoName(e.name)) e];
  }

  @override
  Future<List<MoListedEntry>> listAll(String locator) async {
    calls.add(locator);
    if (down) throw const SocketExceptionLike();
    // 真的列目录器不列隐藏文件（moIsHiddenFileName）；这里照样滤一遍。
    return [for (final e in [...?listing[locator], ...?all[locator]]) if (e.isDirectory || !moIsHiddenFileName(e.name)) e];
  }
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}

MoFolderSummary _folder(MoSourceRef s, String dir, {int files = 3, int recognized = 3, Map<int, ({String title, int files})>? subjects}) =>
    MoFolderSummary(source: s, groupDir: dir, files: files, recognized: recognized, bytes: files << 30, subjects: subjects ?? const {});

void main() {
  sqfliteFfiInit();

  group('存储层', () {
    late MoLibraryDb db;
    late MoLibraryStore store;

    setUp(() async {
      db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      store = MoLibraryStore(db);
      await store.setRoots(_nas, {'': '/'});
    });
    tearDown(() async => db.close());

    Future<void> list(String dir, List<MoListedEntry> entries) =>
        store.applyListing(source: _nas, relPath: dir, locator: '/$dir/', mtime: 1, entries: entries);

    test('一次汇总：季、容器子文件夹并进作品文件夹；文件数、认出数、大小、几部番；根目录下的文件单独一个', () async {
      const show = '连载中/星屑邮局';
      await list('连载中', [_dir('连载中', '星屑邮局'), _dir('连载中', 'Kohaku BD'), _dir('连载中', '2026 秋季合集')]);
      await list(show, [for (var i = 1; i <= 3; i++) _video(show, '[晨星] Hoshikuzu Post - 0$i [1080p].mkv'), _dir(show, 'Season 2')]);
      await list('$show/Season 2', [_video('$show/Season 2', '[晨星] Hoshikuzu Post S2 - 01 [1080p].mkv')]);
      await list('连载中/Kohaku BD', [_video('连载中/Kohaku BD', 'Kohaku Houkago - 01 [BD].mkv')]);
      await list('连载中/2026 秋季合集', [
        _video('连载中/2026 秋季合集', 'Kamihikouki Kouro - 05.mkv'),
        _video('连载中/2026 秋季合集', 'Hokui 30do no Yuki - 01.mkv'),
      ]);
      await list('', [_video('', 'loose.mkv'), _dir('', '连载中')]);
      for (final f in [...await store.dirFiles(_nas, show), ...await store.dirFiles(_nas, '$show/Season 2')]) {
        if (!f.name.contains('03')) await store.writeFileMatch(_nas, f.relPath, subjectId: 1, subjectTitle: '星屑邮局', episodeNumber: 1);
      }
      await store.writeFileMatch(_nas, '连载中/2026 秋季合集/Kamihikouki Kouro - 05.mkv', subjectId: 3, subjectTitle: '纸飞机航线');
      await store.writeFileMatch(_nas, '连载中/2026 秋季合集/Hokui 30do no Yuki - 01.mkv', subjectId: 4, subjectTitle: '北纬三十度的雪');

      final byDir = {for (final f in await store.folderSummaries()) f.groupDir: f};
      expect(byDir.keys.toSet(), {show, '连载中/Kohaku BD', '连载中/2026 秋季合集', ''}, reason: 'Season 2 并进星屑邮局');
      final star = byDir[show]!;
      expect((star.files, star.recognized, star.unrecognized, star.subjectId, star.parentDir), (4, 3, 1, 1, '连载中'));
      expect(star.bytes, 4 << 30);
      expect(byDir['连载中/Kohaku BD']!.recognized, 0);
      expect(byDir['连载中/2026 秋季合集']!.subjectCount, 2);
      expect(byDir['']!.parentDir, '');
      // 目录树（文件管理）：每个目录一个节点，视频数往上加总；未识别只有一个算法。
      final index = MoFolderIndex(store: () async => store, sources: () async => const [_nas]);
      addTearDown(index.dispose);
      await index.refresh();
      final root = index.nodeOf(moFolderKey(_nas, ''))!;
      expect(root.children.map((c) => c.name), ['连载中']);
      final serial = index.nodeOf(moFolderKey(_nas, '连载中'))!;
      expect(serial.children.map((c) => c.name), ['2026 秋季合集', 'Kohaku BD', '星屑邮局']);
      expect((serial.videos, serial.unrecognized), (7, 2));
      expect((root.videos, root.unrecognized, root.directVideos), (8, 3, 1));
      expect(index.nodeOf(moFolderKey(_nas, '$show/Season 2'))!.parent, index.nodeOf(moFolderKey(_nas, show)));
      expect(index.unrecognizedTotal, await store.unrecognizedVideoCount());
      // 「未识别的文件」那一页：同一个算法，按目录排。
      expect((await store.unrecognizedVideos()).map((f) => f.relPath), [
        'loose.mkv',
        '连载中/Kohaku BD/Kohaku Houkago - 01 [BD].mkv',
        '$show/[晨星] Hoshikuzu Post - 03 [1080p].mkv',
      ]);
      expect((await store.unrecognizedVideos(limit: 1)).single.source, _nas);
      expect((await store.dirFiles(_nas, show)).map((f) => f.name), hasLength(3), reason: '只列直接放在这一层的，Season 2 里的不算');
      expect((await store.dirFiles(_nas, '')).map((f) => f.name), ['loose.mkv']);
    });

    test('大库：3000 个作品文件夹、12000 个文件，汇总还是一条查询（耗时写进报告）', () async {
      final batch = db.db.batch();
      for (var d = 0; d < 3000; d++) {
        for (var i = 0; i < 4; i++) {
          batch.insert('files', {
            'source_kind': 'webdav',
            'source_id': 'conn-1',
            'rel_path': 'g${d ~/ 100}/show$d/ep$i.mkv',
            'dir_path': i == 3 ? 'g${d ~/ 100}/show$d/Season 2' : 'g${d ~/ 100}/show$d',
            'name': 'ep$i.mkv',
            'locator': '/x',
            'size': 1,
            'first_seen': 0,
            'last_seen': 0,
            'parser_version': 1,
            'subject_id': i == 0 ? null : d,
            'series_title': '番 $d',
          });
        }
      }
      await batch.commit(noResult: true);
      final sw = Stopwatch()..start();
      final all = await store.folderSummaries();
      sw.stop();
      // ignore: avoid_print
      print('[文件夹看法性能] 3000 个作品文件夹、12000 个文件：folderSummaries ${sw.elapsedMilliseconds} ms');
      expect(all, hasLength(3000));
      expect(all.every((f) => f.files == 4 && f.unrecognized == 1), isTrue);
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });

    test('文件管理打开一个目录（listDir）：现列这一层的全部东西，视频和子目录写回索引并接着识别，字幕等别的文件记下来给右栏，隐藏文件不列；连不上只记成连不上', () async {
      const show = '连载中/星屑邮局';
      await list('连载中', [_dir('连载中', '星屑邮局')]);
      await list(show, [_video(show, 'a - 01.mkv')]);
      final lister = _Lister(_nas, {
        '/$show/': [
          _video(show, 'a - 01.mkv'),
          _video(show, 'a - 02.mkv'),
          MoListedEntry(name: 'a - 01.ass', isDirectory: false, locator: '/$show/a - 01.ass', size: 40000),
          MoListedEntry(name: '字体包.7z', isDirectory: false, locator: '/$show/字体包.7z', size: 9),
          // 只列和播放有关的（字幕、外挂音轨、弹幕），脚本、表格、说明、NFO 这些不列
          MoListedEntry(name: 'a - 01.mka', isDirectory: false, locator: '/$show/a - 01.mka', size: 300),
          MoListedEntry(name: 'a - 01.xml', isDirectory: false, locator: '/$show/a - 01.xml', size: 20),
          MoListedEntry(name: 'rename.py', isDirectory: false, locator: '/$show/rename.py', size: 1),
          MoListedEntry(name: 'list.csv', isDirectory: false, locator: '/$show/list.csv', size: 1),
          MoListedEntry(name: 'README.md', isDirectory: false, locator: '/$show/README.md', size: 1),
          MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: '/$show/tvshow.nfo', size: 1),
          MoListedEntry(name: 'a - 01.nfo', isDirectory: false, locator: '/$show/a - 01.nfo', size: 1),
        ],
      }, all: {
        '/$show/': [MoListedEntry(name: '.DS_Store', isDirectory: false, locator: '/$show/.DS_Store')],
      });
      final reprocessed = <String>[];
      final index = MoFolderIndex(
        store: () async => store,
        sources: () async => const [_nas],
        listerFor: (_) async => lister,
        reprocess: (s, g) async => reprocessed.add(g),
        clock: () => DateTime(2026, 11, 17, 21),
      );
      addTearDown(index.dispose);
      await index.refresh();
      expect(await index.listDir(_nas, show), isTrue);
      expect(reprocessed, [show]);
      expect(index.nodeOf(moFolderKey(_nas, show))!.directVideos, 2);
      expect(index.extrasOf(moFolderKey(_nas, show)).map((e) => e.name), ['a - 01.ass', 'a - 01.mka', 'a - 01.xml']);
      expect(await index.listDir(_nas, show), isFalse, reason: '几分钟内不重复');
      lister.down = true;
      expect(await index.listDir(_nas, show, force: true), isFalse);
      expect(index.unreachable(_nas), isTrue);
    });
  });

  group('中栏 · 文件管理', () {
    late MoBangumiAccount account;
    late MoBangumiSync sync;
    final now = DateTime(2026, 11, 17, 21);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      account = MoBangumiAccount(secrets: MoSecretStore.memory(), clock: () => now);
      sync = MoBangumiSync(account: account, clock: () => now);
    });

    final folders = [
      _folder(_nas, '连载中/星屑邮局', files: 10, recognized: 9, subjects: {1: (title: '星屑邮局', files: 9)}),
      _folder(_nas, '连载中/Kohaku BD', recognized: 0),
      _folder(_nas, '连载中/2026 秋季合集', subjects: {3: (title: '纸飞机航线', files: 2), 4: (title: '北纬三十度的雪', files: 1)}),
      _folder(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [01-12][1080p]', subjects: {8: (title: '候车室', files: 3)}),
      _folder(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [13-24][1080p]', subjects: {8: (title: '候车室', files: 3)}),
      _folder(_local, '夜行动物观察日记', subjects: {9: (title: '夜行动物观察日记', files: 3)}),
    ];
    MoScanRoot root(MoSourceRef s, String rel, int id) => MoScanRoot(id: id, source: s, relPath: rel, locator: '/$rel/');
    final sources = [
      MoFolderSource(source: _nas, roots: [root(_nas, '连载中', 1), root(_nas, '完结', 2)]),
      MoFolderSource(source: _local, roots: [root(_local, '', 3)]),
    ];

    Future<MoFolderIndex> pump(WidgetTester tester,
        {Set<String> unreachable = const {}, Size size = const Size(1440, 900), bool files = true, MoRecognitionSettings? recognition}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final index = MoSeriesIndex(
          load: () async => [
                MoSeriesEntry(subjectId: 1, name: '星屑邮局', collection: MoCollection.doing, fileEpisodes: {1}),
              ],
          unrecognized: () async => 12);
      addTearDown(index.dispose);
      final f = MoFolderIndex()..debugSet(folders: folders, sources: sources, unreachable: unreachable);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MoLibraryPage(
            index: index,
            sync: sync,
            account: account,
            clock: () => now,
            seriesBuilder: (context, entry, id) => Center(child: Text('series:$id')),
            overviewBuilder: (context) => const Center(child: Text('overview')),
            folders: f,
            folderBuilder: (context, key) => Center(child: Text('folder:$key')),
            banners: const SizedBox.shrink(),
            recognition: recognition ?? (MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: true)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      if (files) {
        await tester.tap(find.byKey(const ValueKey('mo-lib-files')));
        await tester.pumpAndSettle();
      }
      return f;
    }

    Finder tree(MoSourceRef s, String rel) => find.byKey(ValueKey('mo-lib-tree-${moFolderKey(s, rel)}'));

    testWidgets('大纲里本机文件夹那一行：写「Anime」，悬停写完整路径，读屏念「本机 · Anime」；服务器照名字', (tester) async {
      await pump(tester);
      String? spoken(MoSourceRef s) => tester
          .widgetList<MoPressable>(find.descendant(of: tree(s, ''), matching: find.byType(MoPressable)))
          .map((p) => p.semanticLabel)
          .firstWhere((l) => l != '收起' && l != '展开');
      final local = tester.widget<MoMiddleRow>(tree(_local, ''));
      expect((local.label, local.tooltip), ('Anime', r'D:\Anime'));
      expect(spoken(_local), '本机 · Anime');
      final nas = tester.widget<MoMiddleRow>(tree(_nas, ''));
      expect((nas.label, nas.tooltip, spoken(_nas)), ('客厅 NAS', '客厅 NAS', '客厅 NAS'));
    });

    testWidgets('大纲：「全部来源」→ 来源 → 目录 → 文件夹；几个扫描目录时列目录，只有一个时直接列文件夹；行里写文件夹自己的名字，行尾不写未识别', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('mo-lib-all-sources')), findsOneWidget);
      expect(tree(_nas, ''), findsOneWidget);
      expect(tree(_nas, '连载中'), findsOneWidget, reason: '客厅 NAS 有两个扫描目录');
      expect(tree(_nas, '完结'), findsOneWidget);
      expect(tree(_nas, '连载中/星屑邮局'), findsOneWidget);
      expect(tree(_local, ''), findsOneWidget);
      expect(tree(_local, '夜行动物观察日记'), findsOneWidget, reason: '本机只有一个扫描目录（来源根）：直接列文件夹');
      // 行里写文件夹名，不写番名；行尾什么都不写。
      final row = tester.widget<MoMiddleRow>(tree(_nas, '连载中/星屑邮局'));
      expect(row.label, '星屑邮局');
      expect(row.trailing, isNull);
      expect(row.trailingText, isNull);
      expect(tester.widget<MoMiddleRow>(tree(_nas, '连载中/Kohaku BD')).trailingText, isNull);
      // 一层缩进 12。
      expect(tester.widget<MoMiddleRow>(tree(_nas, '连载中')).indent, 12);
      expect(tester.widget<MoMiddleRow>(tree(_nas, '连载中/星屑邮局')).indent, 24);
      // 点一行：右栏是那个文件夹。
      await tester.tap(tree(_nas, '连载中/星屑邮局'));
      await tester.pumpAndSettle();
      expect(find.text('folder:${moFolderKey(_nas, '连载中/星屑邮局')}'), findsOneWidget);
      expect(tester.widget<MoMiddleRow>(tree(_nas, '连载中/星屑邮局')).selected, isTrue);
    });

    testWidgets('点脚上的「N 个未识别」：进「未识别的文件」，大纲只留有未识别文件的文件夹', (tester) async {
      MoLibraryPage.debugUnrecognized = () async => const [];
      addTearDown(() => MoLibraryPage.debugUnrecognized = null);
      await pump(tester, files: false);
      await tester.tap(find.byKey(const ValueKey('mo-lib-unrecognized')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-unrecognized-page')), findsOneWidget);
      expect(find.text('未识别的文件'), findsWidgets);
      expect(tree(_nas, '连载中/星屑邮局'), findsOneWidget);
      expect(tree(_nas, '连载中/Kohaku BD'), findsOneWidget);
      expect(tree(_nas, '连载中/2026 秋季合集'), findsNothing, reason: '都认出来了');
      expect(tree(_nas, '完结'), findsNothing);
      expect(tree(_local, ''), findsNothing);
      // 点大纲里的一个文件夹：回到普通的文件管理、打开它。
      await tester.tap(tree(_nas, '连载中/Kohaku BD'));
      await tester.pumpAndSettle();
      expect(find.text('folder:${moFolderKey(_nas, '连载中/Kohaku BD')}'), findsOneWidget);
      expect(tree(_nas, '连载中/2026 秋季合集'), findsOneWidget);
    });

    testWidgets('识别默认开：没存过设置的按开算，不问，也没有「识别未开启」；存过「关」的照旧关着、不改写', (tester) async {
      MoLibraryPage.debugUnrecognized = () async => const [];
      addTearDown(() => MoLibraryPage.debugUnrecognized = null);
      final rec = MoRecognitionSettings();
      await rec.load();
      expect(rec.enabled, isTrue, reason: '没存过就是开');
      await pump(tester, files: false, recognition: rec);
      expect(find.text('12 个未识别'), findsOneWidget);
      expect(find.text('识别未开启'), findsNothing);
      expect(find.textContaining('没认出番剧'), findsNothing, reason: '不再先问');
      await tester.tap(find.byKey(const ValueKey('mo-lib-unrecognized')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-recognition-off')), findsNothing);
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
      final off = MoRecognitionSettings();
      await off.load();
      expect(off.enabled, isFalse, reason: '自己关过的不覆盖');
      expect((await SharedPreferences.getInstance()).getBool(MoRecognitionSettings.enabledKey), isFalse);
    });

    testWidgets('自己关了识别：脚上写「识别未开启」；「未识别的文件」页顶上一直有一条「识别未开启」，只有「开启」（不再先问）', (tester) async {
      MoLibraryPage.debugUnrecognized = () async => const [];
      addTearDown(() => MoLibraryPage.debugUnrecognized = null);
      final rec = MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: false);
      await pump(tester, files: false, recognition: rec);
      expect(find.byKey(const ValueKey('mo-recognition-off')), findsNothing, reason: '媒体库脚上只有那一行字，没有横幅');
      expect(find.textContaining('没认出番剧'), findsNothing);
      expect(find.text('识别未开启'), findsOneWidget);
      expect(find.text('12 个未识别'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-lib-unrecognized')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-recognition-off')), findsOneWidget);
      expect(find.text('开启识别会发送番名、季和集数，不发送文件名和路径'), findsOneWidget);
      expect(find.text('不用'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-recognition-on')));
      await tester.pumpAndSettle();
      expect(rec.enabled, isTrue);
      expect(find.byKey(const ValueKey('mo-recognition-off')), findsNothing);
      expect(find.text('12 个未识别'), findsOneWidget);
    });

    testWidgets('名字开头一长段相同、截断以后看不出区别的几个才加第二行写不同的那一段', (tester) async {
      await pump(tester);
      expect(tester.widget<MoMiddleRow>(tree(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [01-12][1080p]')).subtitle, '…[01-12][1080p]');
      expect(tester.widget<MoMiddleRow>(tree(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [13-24][1080p]')).subtitle, '…[13-24][1080p]');
      expect(tester.widget<MoMiddleRow>(tree(_nas, '连载中/星屑邮局')).subtitle, isNull);
    });

    testWidgets('展开收起：点箭头收起一层、记住；键盘左右也能收起展开', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(ValueKey('mo-lib-tree-toggle-${moFolderKey(_nas, '连载中')}')));
      await tester.pumpAndSettle();
      expect(tree(_nas, '连载中/星屑邮局'), findsNothing);
      final saved = (await SharedPreferences.getInstance()).getStringList(MoLibraryPageState.outlineKey)!;
      expect(saved, contains(moFolderKey(_nas, '')));
      expect(saved, isNot(contains(moFolderKey(_nas, '连载中'))));
      // 重新打开媒体库：还是收着的。
      await pump(tester, files: false);
      expect(find.byKey(const ValueKey('mo-lib-files-bar')), findsOneWidget, reason: '上次在文件管理');
      expect(tree(_nas, '连载中/星屑邮局'), findsNothing);
      expect(tree(_nas, '完结'), findsOneWidget);
    });

    testWidgets('来源连不上：大纲里那个来源的行尾写黄字「连不上」', (tester) async {
      await pump(tester, unreachable: {_nas.key});
      expect(find.byKey(ValueKey('mo-lib-unreachable-${moFolderKey(_nas, '')}')), findsOneWidget);
      expect(find.byKey(ValueKey('mo-lib-unreachable-${moFolderKey(_local, '')}')), findsNothing);
    });

    testWidgets('没有筛选：搜索框末尾没有筛选键，占位写「搜索」；边打边筛', (tester) async {
      await pump(tester);
      expect(find.text('搜索'), findsOneWidget);
      expect(find.text('搜索文件夹'), findsNothing);
      expect(find.byKey(const ValueKey('mo-lib-filter')), findsNothing);
      expect(find.byKey(const ValueKey('mo-lib-all-sources')), findsOneWidget);
      expect(tree(_local, ''), findsOneWidget, reason: '没有藏起来的来源');
      // 搜索：匹配的文件夹和它的上几层，全部展开。
      await tester.enterText(find.byType(TextField), '秋季');
      await tester.pumpAndSettle();
      expect(tree(_nas, '连载中/2026 秋季合集'), findsOneWidget);
      expect(tree(_nas, '连载中/星屑邮局'), findsNothing);
      expect(tree(_nas, '完结'), findsNothing);
      await tester.enterText(find.byType(TextField), '没有的文件夹');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-not-found')), findsOneWidget);
    });

    testWidgets('键盘：退格回到上一级（在来源最上面一层回到「全部来源」）；焦点在搜索框里时退格照常删字', (tester) async {
      await pump(tester);
      await tester.tap(tree(_nas, '连载中/星屑邮局'));
      await tester.pumpAndSettle();
      // 鼠标点不挪焦点：先用 Tab 把焦点放进页面里。
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.text('folder:${moFolderKey(_nas, '连载中')}'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.text('folder:${moFolderKey(_nas, '')}'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.text('folder:null'), findsOneWidget);
      // 搜索框里。
      await tester.tap(tree(_nas, '连载中'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '星');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.text('folder:${moFolderKey(_nas, '连载中')}'), findsOneWidget, reason: '没有跳到上一级');
    });

    testWidgets('从番剧详情页「在文件管理里看」进来：大纲把那个文件夹的上几层展开', (tester) async {
      final f = await pump(tester);
      await tester.tap(find.byKey(ValueKey('mo-lib-tree-toggle-${moFolderKey(_nas, '连载中')}')));
      await tester.pumpAndSettle();
      expect(tree(_nas, '连载中/星屑邮局'), findsNothing);
      // 右栏里点子文件夹 = 换路由；这里直接换。
      final state = tester.state<MoLibraryPageState>(find.byType(MoLibraryPage));
      expect(f.foldersOfSubject(1).single.key, moFolderKey(_nas, '连载中/星屑邮局'));
      // ignore: invalid_use_of_protected_member
      state.setState(() {});
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-lib-tree-toggle-${moFolderKey(_nas, '连载中')}')));
      await tester.pumpAndSettle();
      expect(tree(_nas, '连载中/星屑邮局'), findsOneWidget);
    });
  });

  group('右栏 · 文件夹', () {
    final now = DateTime(2026, 11, 17, 22);

    Future<void> pumpPage(WidgetTester tester, Widget page, {Size size = const Size(1440, 900)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: page)));
      await tester.pumpAndSettle();
    }

    MoFolderFile file(String dir, String name, {int? subject, String? title, double? ep, int size = 1600 << 20}) => MoFolderFile(
          source: _nas,
          relPath: '$dir/$name',
          dirPath: dir,
          name: name,
          locator: '/$dir/$name',
          playablePath: 'https://nas.example.test/dav/$dir/$name',
          size: size,
          subjectId: subject,
          seriesTitle: title,
          episodeNumber: ep,
        );
    const dir = '连载中/星屑邮局';
    final roots = [MoFolderSource(source: _nas, roots: [MoScanRoot(id: 1, source: _nas, relPath: '连载中', locator: '/连载中/')])];

    MoFolderIndex star({Map<String, List<MoListedEntry>> extras = const {}, Set<String> unreachable = const {}}) => MoFolderIndex()
      ..debugSet(
        folders: [_folder(_nas, dir, files: 10, recognized: 9, subjects: {1: (title: '星屑邮局', files: 9)})],
        sources: roots,
        unreachable: unreachable,
        extras: extras,
      );

    final starFiles = [
      for (var i = 1; i <= 9; i++) file(dir, '[晨星字幕组] Hoshikuzu Post Office - 0$i [1080p][CHS].mkv', subject: 1, title: '星屑邮局', ep: i.toDouble()),
      file(dir, '[晨星字幕组] Hoshikuzu Post Office - NCOP [1080p].mkv', size: 212 << 20),
    ];

    testWidgets('认出来的文件夹：地址栏（全部来源 › 客厅 NAS › 连载中 › 星屑邮局）、灰字带未识别的数；不放卡片；识别为写「星屑邮局 第 N 集」，番名能点；没认出的「未识别」加「指定」；字幕和别的文件也列出来，没有播放键、「识别为」空着', (tester) async {
      final series = MoSeriesIndex(load: () async => [MoSeriesEntry(subjectId: 1, name: '星屑邮局', collection: MoCollection.doing, fileEpisodes: {1})], unrecognized: () async => 0);
      addTearDown(series.dispose);
      await tester.runAsync(() => series.refresh());
      final opened = <int>[];
      final folders = <String?>[];
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, dir),
            index: star(extras: {
              moFolderKey(_nas, dir): [
                MoListedEntry(name: '[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].ass', isDirectory: false, locator: '/x.ass', size: 41 << 10),
                MoListedEntry(name: '字体包.7z', isDirectory: false, locator: '/x.7z', size: 36 << 20),
                MoListedEntry(name: '[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].mka', isDirectory: false, locator: '/x.mka', size: 36 << 20),
              ],
            }),
            seriesIndex: series,
            onOpenSeries: opened.add,
            onOpenFolder: folders.add,
            files: (s, g) async => starFiles,
            clock: () => now,
          ));
      for (final s in ['全部来源', '客厅 NAS', '连载中', '星屑邮局']) {
        expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-address')), matching: find.text(s)), findsOneWidget, reason: s);
      }
      expect(find.text('12 个文件 · 14.3 GB · 1 个未识别'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-card-subject')), findsNothing, reason: '卡片去掉了');
      expect(find.byKey(const ValueKey('mo-folder-locate')), findsNothing, reason: '不单独放「复制路径」键，在「更多」里');
      expect(find.text('重新扫描'), findsNothing);
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget, reason: '刷新是图标键');
      expect(find.text('星屑邮局'), findsNWidgets(10), reason: '地址栏一次，九个视频的「识别为」各一次');
      expect(find.text(' 第 1 集'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('mo-folder-series-$dir/[晨星字幕组] Hoshikuzu Post Office - 03 [1080p][CHS].mkv')));
      expect(opened, [1]);
      expect(find.text('未识别'), findsOneWidget);
      expect(find.byKey(ValueKey('mo-folder-assign-file-$dir/[晨星字幕组] Hoshikuzu Post Office - NCOP [1080p].mkv')), findsOneWidget);
      // 字幕、外挂音轨：列出来，没有播放键；压缩包不列（筛选在 extrasOf 这一层，别处放进来的也筛）。
      expect(find.text('字体包.7z'), findsNothing);
      expect(find.text('[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].mka'), findsOneWidget);
      expect(find.byKey(ValueKey('mo-folder-play-$dir/[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].mka')), findsNothing);
      expect(find.byIcon(Icons.subtitles_outlined), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
      // 按名字排：08 的字幕在 08 的视频前面。
      final ass = tester.getTopLeft(find.text('[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].ass')).dy;
      final mkv = tester.getTopLeft(find.text('[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].mkv')).dy;
      expect(ass, lessThan(mkv));
      // 文件的「更多」：指定番剧、复制路径，没有删除。
      await tester.tap(find.byKey(ValueKey('mo-folder-more-$dir/[晨星字幕组] Hoshikuzu Post Office - 01 [1080p][CHS].mkv')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-more-assign')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-more-locate')), findsOneWidget);
      expect(find.text('删除'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // 地址栏右边的「更多」：打开番剧页、重新指定番剧、复制路径（WebDAV 打不开位置）、重新识别该文件夹内容。
      await tester.tap(find.byKey(const ValueKey('mo-folder-bar-more')));
      await tester.pumpAndSettle();
      expect(find.text('打开番剧页'), findsOneWidget);
      expect(find.text('重新指定番剧'), findsOneWidget);
      expect(find.text('复制路径'), findsOneWidget);
      expect(find.text('重新识别该文件夹内容'), findsOneWidget);
      await tester.tap(find.text('打开番剧页'));
      await tester.pumpAndSettle();
      expect(opened, [1, 1]);
      // 「上一级」到连载中；地址栏「全部来源」到全部来源。
      await tester.tap(find.byKey(const ValueKey('mo-folder-up')));
      await tester.tap(find.byKey(const ValueKey('mo-folder-crumb-全部来源')));
      expect(folders, [moFolderKey(_nas, '连载中'), null]);
      // 窄窗口去掉「大小」一栏。
      await pumpPage(
          tester,
          MoFolderPage(folderKey: moFolderKey(_nas, dir), index: star(), seriesIndex: series, onOpenSeries: (_) {}, onOpenFolder: (_) {}, files: (s, g) async => starFiles),
          size: const Size(1000, 700));
      expect(find.text('1.6 GB'), findsNothing);
      expect(find.text('大小'), findsNothing);
    });

    testWidgets('从番剧页来：进来就选中那个文件，滚到看得见；别的文件点了照常换', (tester) async {
      final files = [
        for (var i = 1; i <= 60; i++) file(dir, '[晨星字幕组] Hoshikuzu Post Office - ${i.toString().padLeft(2, '0')} [1080p].mkv', subject: 1, title: '星屑邮局', ep: i.toDouble()),
      ];
      final want = files[50].relPath;
      await pumpPage(
          tester,
          MoFolderPage(
              folderKey: moFolderKey(_nas, dir), selectFile: want, index: star(), onOpenSeries: (_) {}, onOpenFolder: (_) {}, files: (s, g) async => files, clock: () => now),
          size: const Size(1200, 700));
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('mo-folder-file-$want'));
      expect(tester.widget<MoSelectable>(row).selected, isTrue);
      final r = tester.getRect(row);
      expect((r.top >= 0, r.bottom <= 700), (true, true));
      await tester.tap(find.byKey(ValueKey('mo-folder-file-${files[49].relPath}')), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      expect((tester.widget<MoSelectable>(row).selected, tester.widget<MoSelectable>(find.byKey(ValueKey('mo-folder-file-${files[49].relPath}'))).selected), (false, true));
    });

    testWidgets('播放进度（详细信息）：看到一半名字下面一条细条，看完名字后面一个对勾，没看过什么都没有', (tester) async {
      // 认出来的几集带上集的编号（按集算进度要用）
      final files = [
        for (final (i, f) in starFiles.indexed)
          MoFolderFile(
              source: f.source, relPath: f.relPath, dirPath: f.dirPath, name: f.name, locator: f.locator, playablePath: f.playablePath,
              size: f.size, subjectId: f.subjectId, seriesTitle: f.seriesTitle, episodeNumber: f.episodeNumber,
              episodeId: f.subjectId == null ? null : 100 + i),
      ];
      final half = files[1];   // 第 2 集
      final done = files[0];   // 第 1 集
      MoPlayProgress.debugLoad = (videos) async => MoPlayProgress.build({
            'ep:${half.episodeId}': MoProgressRow(
                key: 'ep:${half.episodeId}', positionMs: 720000, durationMs: 1440000, completed: false, updatedAt: DateTime(2026, 11, 26)),
          }, watchedOf: {1: {done.episodeId!}});
      addTearDown(() => MoPlayProgress.debugLoad = null);
      await pumpPage(
          tester,
          MoFolderPage(folderKey: moFolderKey(_nas, dir), index: star(), onOpenSeries: (_) {}, onOpenFolder: (_) {}, files: (s, g) async => files, clock: () => now));
      final bar = find.byKey(ValueKey('mo-play-bar-${half.relPath}'));
      expect(bar, findsOneWidget);
      expect(tester.getSize(bar).height, 2);
      expect(find.byKey(ValueKey('mo-play-done-${done.relPath}')), findsOneWidget);
      expect(find.byKey(ValueKey('mo-play-bar-${done.relPath}')), findsNothing, reason: '看完不画条');
      expect(find.byKey(ValueKey('mo-play-bar-${files[2].relPath}')), findsNothing, reason: '没看过什么都不画');
    });

    testWidgets('列宽能拖：分隔处拖「识别为」「类型」，名称列吃剩下的、至少 120；行跟着表头对齐；记住；双击恢复默认；拖动不触发排序', (tester) async {
      SharedPreferences.setMockInitialValues({});
      MoFolderColumns.instance.value = const MoFolderWidths();
      addTearDown(() => MoFolderColumns.instance.value = const MoFolderWidths());
      await pumpPage(
          tester,
          MoFolderPage(folderKey: moFolderKey(_nas, dir), index: star(), onOpenSeries: (_) {}, onOpenFolder: (_) {}, files: (s, g) async => starFiles, clock: () => now));
      final rec = find.byKey(const ValueKey('mo-folder-col-handle-recognized'));
      final type = find.byKey(const ValueKey('mo-folder-col-handle-type'));
      final size = find.byKey(const ValueKey('mo-folder-col-handle-size'));
      expect(rec, findsOneWidget);
      expect(type, findsOneWidget);
      expect(size, findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-col-handle-modified')), findsNothing, reason: '修改日期默认不显示');
      // 两个分隔处之间是「识别为」那一栏（220）加左边的间隔；「类型」默认 96。
      double recognizedWidth() => tester.getCenter(type).dx - tester.getCenter(rec).dx - MoSpace.s5 / 2;
      expect(tester.getCenter(size).dx - tester.getCenter(type).dx, closeTo(96, 0.5));
      expect(recognizedWidth(), closeTo(220, 0.5));
      // 「大小」靠左：和「类型」一样，列的左边空 space-5，表头的字和下面格子的字左边对齐
      final sizeLeft = tester.getCenter(size).dx + MoSpace.s5;
      expect(tester.getTopLeft(find.text('大小')).dx, closeTo(sizeLeft, 0.5));
      expect(tester.getTopLeft(find.text('1.6 GB').first).dx, closeTo(sizeLeft, 0.5));
      expect(tester.getTopLeft(find.text('类型')).dx, closeTo(tester.getCenter(type).dx + MoSpace.s5, 0.5));
      // 鼠标移上去是调整宽度的光标。
      final region = tester.widget<MouseRegion>(find.descendant(of: rec, matching: find.byType(MouseRegion)).first);
      expect(region.cursor, SystemMouseCursors.resizeColumn);
      final firstRow = '$dir/[晨星字幕组] Hoshikuzu Post Office - 01 [1080p][CHS].mkv';
      final before = tester.getTopLeft(find.text('[晨星字幕组] Hoshikuzu Post Office - 01 [1080p][CHS].mkv')).dy;
      // 往左拖 60：「识别为」变宽 60。
      await tester.drag(rec, const Offset(-60, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(recognizedWidth(), closeTo(280, 0.5));
      expect(MoFolderColumns.instance.value.recognized, closeTo(280, 0.5));
      // 行里的「识别为」跟着表头：番名从分隔处右边开始。
      final cell = tester.getTopLeft(find.byKey(ValueKey('mo-folder-series-$firstRow'))).dx;
      expect(cell, closeTo(tester.getCenter(rec).dx + MoSpace.s5 / 2, 0.5));
      // 拖动没有改排序：还是按名称正序、行的顺序不变。
      expect(find.byKey(const ValueKey('mo-folder-sort-arrow-name')), findsOneWidget);
      expect(tester.getTopLeft(find.text('[晨星字幕组] Hoshikuzu Post Office - 01 [1080p][CHS].mkv')).dy, before);
      // 记在设置里。
      final saved = (await SharedPreferences.getInstance()).getString(MoFolderColumns.prefsKey)!;
      expect(MoFolderWidths.fromJson(jsonDecode(saved)).recognized, closeTo(280, 0.5));
      // 「识别为」和「类型」之间往右拖 30：「类型」到最小 72 为止，「识别为」多出同样的宽度。
      await tester.drag(type, const Offset(30, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      // 「大小」不跟着变窄（照原来的拖法）。
      expect(MoFolderColumns.instance.value.type, closeTo(72, 0.5));
      expect(MoFolderColumns.instance.value.size, isNull);
      expect(MoFolderColumns.instance.value.recognized, closeTo(304, 0.5));
      // 双击分隔处：恢复它右边那一列的默认宽度。
      await tester.tap(type, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(type, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(MoFolderColumns.instance.value.type, isNull);
      await tester.tap(rec, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(rec, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(MoFolderColumns.instance.value, const MoFolderWidths());
      expect(recognizedWidth(), closeTo(220, 0.5));
      expect((await SharedPreferences.getInstance()).getString(MoFolderColumns.prefsKey), isNull);
      // 往左拖很远：名称列至少留 120。
      await tester.drag(rec, const Offset(-3000, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final nameLeft = tester.getTopLeft(find.text('名称')).dx;
      expect(tester.getCenter(rec).dx - MoSpace.s5 / 2 - nameLeft, greaterThanOrEqualTo(MoFolderWidths.minName - 0.5));
      expect(MoFolderColumns.instance.value.recognized, closeTo(MoFolderWidths.maxRecognized, 0.5), reason: '「识别为」最宽 480');
      // 点列标题照旧排序。
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-size')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-sort-arrow-size')), findsOneWidget);
    });

    test('列宽重开还在：读回设置里记的', () async {
      SharedPreferences.setMockInitialValues({MoFolderColumns.prefsKey: jsonEncode(const MoFolderWidths(recognized: 300, size: 90).toJson())});
      final c = MoFolderColumns();
      await c.load();
      expect(c.value, const MoFolderWidths(recognized: 300, size: 90));
      // 窄窗口只留「识别为」；放不下时先挤「识别为」，名称列至少 120。
      expect(moFolderColumnWidths(c.value, compact: true, rest: 1000), (recognized: 300.0, type: 0.0, size: 0.0, modified: 0.0));
      expect(moFolderColumnWidths(c.value, compact: false, rest: 500), (recognized: 500 - 96 - 90 - 120.0, type: 96.0, size: 90.0, modified: 0.0));
      // 显示哪几列也记着；和默认一样时不记。
      final shown = c.value.withShown(MoFolderCol.modified, true).withShown(MoFolderCol.type, false);
      expect(MoFolderWidths.fromJson(jsonDecode(jsonEncode(shown.toJson()))), shown);
      expect(shown.withShown(MoFolderCol.modified, false).withShown(MoFolderCol.type, true).shown, isNull);
      expect(moFolderColumnWidths(shown, compact: false, rest: 1000), (recognized: 300.0, type: 0.0, size: 90.0, modified: 140.0));
    });

    test('类型、修改日期两格的写法', () {
      // 照资源管理器的写法，格式在前、大类在后，扩展名大写；字幕不写语言
      expect(moFileTypeOf('a - 01.mkv').label, 'MKV 视频');
      expect(moFileTypeOf('a - 01.M2TS').label, 'M2TS 视频');
      expect(moFileTypeOf('a - 01.sc.ass').label, 'ASS 字幕');
      expect(moFileTypeOf('a - 01.chs.srt').label, 'SRT 字幕');
      expect(moFileTypeOf('a - 01.xml').label, 'XML 弹幕');
      expect(moFileTypeOf('a - 01.mka').label, 'MKA 音频');
      expect(moFileTypeOf('tvshow.nfo').label, 'NFO 文件', reason: '表里没有的扩展名');
      expect(moFileTypeOf('README').label, '文件', reason: '没有扩展名');
      expect([for (final n in ['a.mkv', 'a.mka', 'a.ass', 'a.xml', 'a.nfo']) moFileTypeOf(n).rank], [1, 2, 3, 4, 5],
          reason: '大类的先后：视频、音频、字幕、弹幕、别的（文件夹 0 在最前）');
      expect(moFolderType.label, '文件夹');
      final now = DateTime(2026, 11, 26, 12);
      expect(MoFolderText.modified(DateTime(2026, 11, 15, 1, 23), now), '11 月 15 日 01:23');
      expect(MoFolderText.modified(DateTime(2025, 3, 2, 18, 5), now), '2025 年 3 月 2 日');
    });

    testWidgets('一层目录：子文件夹在前（「识别为」空着，大小一栏写有几个文件），单击选中、双击进去；灰字「2 个文件夹 · …」', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [
          _folder(_nas, '连载中/星屑邮局', files: 10, recognized: 9),
          _folder(_nas, '连载中/Kohaku BD', files: 6, recognized: 0),
        ], sources: roots);
      final opened = <String?>[];
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, '连载中'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: opened.add,
            files: (s, g) async => [file('连载中', 'Tsuki no Yuubin - PV [1080p].mkv', size: 86 << 20)],
          ));
      expect(find.text('10 个文件'), findsOneWidget);
      expect(find.text('6 个文件'), findsOneWidget);
      expect(find.textContaining('2 个文件夹 · 17 个文件'), findsOneWidget);
      expect(find.textContaining('7 个未识别'), findsOneWidget);
      final dirRow = tester.getTopLeft(find.text('星屑邮局')).dy;
      final fileRow = tester.getTopLeft(find.text('Tsuki no Yuubin - PV [1080p].mkv')).dy;
      expect(dirRow, lessThan(fileRow), reason: '子文件夹在前');
      final star = find.byKey(ValueKey('mo-folder-dir-${moFolderKey(_nas, '连载中/星屑邮局')}'));
      await tester.tap(star);
      await tester.pump();
      expect(opened, isEmpty, reason: '单击只是选中');
      expect(find.text('已选 1 项'), findsOneWidget);
      expect(find.text('10 个文件'), findsNWidgets(2), reason: '只选了文件夹：「已选」后面写文件数');
      await tester.tap(star);
      await tester.pump();
      expect(opened, [moFolderKey(_nas, '连载中/星屑邮局')], reason: '双击进去');
      // 子文件夹那一行的「更多」：指定番剧（整个文件夹都没认出来的那个）。
      await tester.tap(find.byKey(ValueKey('mo-folder-dir-more-${moFolderKey(_nas, '连载中/Kohaku BD')}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-dir-more-assign')), findsOneWidget);
    });

    testWidgets('「N 个未识别」能点：全部来源的灰字、来源那一块、文件夹的灰字；子文件夹一行在「识别为」一栏写几个未识别', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [
          _folder(_nas, '连载中/星屑邮局', files: 10, recognized: 9),
          _folder(_nas, '连载中/Kohaku BD', files: 2, recognized: 0),
        ], sources: roots, dirs: [
          MoDirRow(source: _nas, rel: '连载中/星屑邮局', videos: 10, recognized: 9),
          MoDirRow(source: _nas, rel: '连载中/Kohaku BD', videos: 2),
        ]);
      var opened = 0;
      await pumpPage(tester, MoAllSourcesPage(index: index, clock: () => now, onOpenFolder: (_) {}, onOpenUnrecognized: () => opened++));
      expect(find.text('1 个来源 · 2 个文件夹 · '), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-all-unrecognized')));
      await tester.tap(find.byKey(ValueKey('mo-folder-source-unrecognized-${_nas.key}')));
      expect(opened, 2);
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, '连载中'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            onOpenUnrecognized: () => opened++,
            files: (s, g) async => const [],
          ));
      expect(find.text('3 个未识别'), findsOneWidget, reason: '灰字末尾那一段');
      await tester.tap(find.byKey(const ValueKey('mo-folder-meta-unrecognized')));
      expect(opened, 3);
      expect(find.byKey(ValueKey('mo-folder-dir-unrecognized-${moFolderKey(_nas, '连载中/星屑邮局')}')), findsOneWidget);
      expect(find.text('1 个未识别'), findsOneWidget);
      expect(find.text('2 个未识别'), findsOneWidget);
    });

    testWidgets('来源那一块的「…」：本机文件夹多一项「移除」，先确认再移除；是下载保存位置时用那一句；网络来源没有', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [_folder(_local, '夜行动物观察日记')], sources: [
          MoFolderSource(source: _nas, roots: [MoScanRoot(id: 1, source: _nas, relPath: '连载中', locator: '/连载中/')]),
          MoFolderSource(source: _local, roots: [MoScanRoot(id: 3, source: _local, relPath: '', locator: r'D:\Anime')]),
        ]);
      final removed = <MoSourceRef>[];
      var save = r'E:\Downloads';
      await pumpPage(
          tester,
          MoAllSourcesPage(
              index: index, clock: () => now, onOpenFolder: (_) {}, onRemove: (s) async => removed.add(s), downloadSavePath: () async => save));
      await tester.tap(find.byKey(ValueKey('mo-folder-source-more-${_nas.key}')));
      await tester.pumpAndSettle();
      expect(find.text('移除'), findsNothing, reason: '网络来源不在这里移除');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-folder-source-more-${_local.key}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(find.text('移除 Anime？'), findsOneWidget);
      expect(find.text('只从媒体库移除，文件不会删除'), findsOneWidget);
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(removed, isEmpty);
      save = r'D:\Anime\dkp';
      await tester.tap(find.byKey(ValueKey('mo-folder-source-more-${_local.key}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(find.text('移除下载保存位置？'), findsOneWidget);
      await tester.tap(find.text('移除').last);
      await tester.pumpAndSettle();
      expect(removed, [_local]);
    });

    testWidgets('「未识别的文件」：一行一个视频，灰字写来源和文件夹，行尾「指定」；点这一行进它所在的文件夹；一个都没有时空状态', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [_folder(_nas, '连载中/Kohaku BD', files: 2, recognized: 0)], sources: roots, dirs: [
          MoDirRow(source: _nas, rel: '连载中/Kohaku BD', videos: 2),
        ]);
      final opened = <String?>[];
      await pumpPage(
          tester,
          MoUnrecognizedPage(
            index: index,
            onOpenFolder: opened.add,
            load: () async => [file('连载中/Kohaku BD', 'a - 01.mkv'), file('连载中/Kohaku BD', 'a - 02.mkv')],
          ));
      expect(find.text('未识别的文件'), findsOneWidget);
      expect(find.text('2 个文件'), findsOneWidget);
      expect(find.text('a - 01.mkv'), findsOneWidget);
      expect(find.text('客厅 NAS · 连载中/Kohaku BD'), findsNWidgets(2));
      expect(find.byKey(ValueKey('mo-unrecognized-assign-${_nas.key}|连载中/Kohaku BD/a - 01.mkv')), findsOneWidget);
      await tester.tap(find.text('a - 02.mkv'));
      expect(opened, [moFolderKey(_nas, '连载中/Kohaku BD')]);
      await pumpPage(tester, MoUnrecognizedPage(key: const ValueKey('empty'), index: index, onOpenFolder: opened.add, load: () async => const []));
      expect(find.text('没有未识别的文件'), findsOneWidget);
    });

    testWidgets('一个都没认出来：灰字后面直接一个「指定番剧」；空文件夹：「没有文件」和不带框的空状态', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [_folder(_nas, '连载中/Kohaku BD', files: 2, recognized: 0)], sources: roots, dirs: [
          MoDirRow(source: _nas, rel: '连载中/Kohaku BD', videos: 2),
          const MoDirRow(source: _nas, rel: '连载中/新建文件夹'),
        ]);
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, '连载中/Kohaku BD'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => [file('连载中/Kohaku BD', 'a - 01.mkv'), file('连载中/Kohaku BD', 'a - 02.mkv')],
          ));
      expect(find.byKey(const ValueKey('mo-folder-assign')), findsOneWidget);
      expect(find.text('2 个文件 · 3.1 GB · 2 个未识别'), findsOneWidget);
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, '连载中/新建文件夹'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => const [],
          ));
      expect(find.text('没有文件'), findsOneWidget);
      expect(find.text('这个文件夹是空的'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-assign')), findsNothing);
      expect(find.byKey(const ValueKey('mo-folder-table')), findsNothing);
    });

    testWidgets('表头能点：名称、大小正序倒序；识别为按番名和集数，没认出来的落在一起，字幕和别的文件最后', (tester) async {
      final files = [
        file(dir, 'b - 02.mkv', subject: 1, title: '星屑邮局', ep: 2, size: 300),
        file(dir, 'a - 03.mkv', subject: 1, title: '星屑邮局', ep: 3, size: 100),
        file(dir, 'c - 01.mkv', subject: 1, title: '星屑邮局', ep: 1, size: 200),
        file(dir, 'aa NCOP.mkv', size: 50),
      ];
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, dir),
            index: star(extras: {
              moFolderKey(_nas, dir): [const MoListedEntry(name: '0 字幕.ass', isDirectory: false, locator: '/$dir/0 字幕.ass', size: 10)],
            }),
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => files,
          ));
      List<String> order() {
        final names = ['b - 02.mkv', 'a - 03.mkv', 'c - 01.mkv', 'aa NCOP.mkv', '0 字幕.ass'];
        final ys = {for (final n in names) n: tester.getTopLeft(find.text(n)).dy};
        return names..sort((a, b) => ys[a]!.compareTo(ys[b]!));
      }

      expect(order(), ['0 字幕.ass', 'a - 03.mkv', 'aa NCOP.mkv', 'b - 02.mkv', 'c - 01.mkv'], reason: '默认名称正序');
      expect(find.byKey(const ValueKey('mo-folder-sort-arrow-name')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-name')));
      await tester.pumpAndSettle();
      expect(order(), ['c - 01.mkv', 'b - 02.mkv', 'aa NCOP.mkv', 'a - 03.mkv', '0 字幕.ass'], reason: '再点倒过来');
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-size')));
      await tester.pumpAndSettle();
      expect(order(), ['0 字幕.ass', 'aa NCOP.mkv', 'a - 03.mkv', 'c - 01.mkv', 'b - 02.mkv'], reason: '换一列从正序开始');
      expect(find.byKey(const ValueKey('mo-folder-sort-arrow-name')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-recognized')));
      await tester.pumpAndSettle();
      expect(order(), ['c - 01.mkv', 'b - 02.mkv', 'a - 03.mkv', 'aa NCOP.mkv', '0 字幕.ass'], reason: '按集数；没认出来的、字幕在后面');
    });

    testWidgets('列宽照原来的拖法、列标题不能拖动换顺序；两种右键菜单都没有弹出动画', (tester) async {
      // 以前存过的列先后（'order'）不再认：照默认顺序显示
      SharedPreferences.setMockInitialValues({
        MoFolderColumns.prefsKey: jsonEncode({
          'shown': ['recognized', 'type', 'size', 'modified'],
          'order': ['modified', 'size', 'type', 'recognized'],
        }),
      });
      // instance 在别的测试里已经读过一次（只读一次），这里用新的一份读，再交给 instance
      final loaded = MoFolderColumns();
      await loaded.load();
      MoFolderColumns.instance.value = loaded.value;
      addTearDown(() => MoFolderColumns.instance.value = const MoFolderWidths());
      expect(MoFolderColumns.instance.value, const MoFolderWidths().withShown(MoFolderCol.modified, true));
      await pumpPage(
          tester,
          MoFolderPage(folderKey: moFolderKey(_nas, dir), index: star(), onOpenSeries: (_) {}, onOpenFolder: (_) {}, files: (s, g) async => starFiles, clock: () => now));
      double x(String label) => tester.getCenter(find.text(label)).dx;
      expect([x('识别为') < x('类型'), x('类型') < x('大小'), x('大小') < x('修改日期')], [true, true, true], reason: '默认先后');
      // 右键列标题：菜单一帧就完全出来，没有弹出动画（应用里别的菜单 MenuAnchor 默认也没有）
      await tester.tapAt(tester.getCenter(find.text('类型')), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-folder-colmenu-reset')), findsOneWidget);
      // 第一帧菜单就是停稳以后的样子：位置、大小、项数都不再变（没有长高、缩放、滑入）
      Finder panelOf(String key) => find.ancestor(of: find.byKey(ValueKey(key)), matching: find.byType(Material)).last;
      final firstRect = tester.getRect(panelOf('mo-folder-colmenu-reset'));
      final firstItems = find.byType(MenuItemButton).evaluate().length;
      await tester.pumpAndSettle();
      expect(tester.getRect(panelOf('mo-folder-colmenu-reset')), firstRect);
      expect(find.byType(MenuItemButton).evaluate().length, firstItems);
      final menuOpacities = tester.widgetList<FadeTransition>(
          find.ancestor(of: find.byKey(const ValueKey('mo-folder-colmenu-reset')), matching: find.byType(FadeTransition)));
      expect(menuOpacities.every((f) => f.opacity.value == 1), isTrue);
      // 和「更多」菜单同一种：MenuAnchor 的菜单，最小宽 200，不是 Material 的 showMenu
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(tester.widget(find.byKey(const ValueKey('mo-folder-colmenu-reset'))), isA<MenuItemButton>());
      final panel = tester.getRect(find.ancestor(of: find.byKey(const ValueKey('mo-folder-colmenu-reset')), matching: find.byType(Material)).last);
      expect(panel.width, greaterThanOrEqualTo(200 - 0.5));
      expect(tester.getSize(find.byKey(const ValueKey('mo-folder-colmenu-reset'))).height, 32);
      // 菜单里的列照默认顺序
      double y(String k) => tester.getCenter(find.byKey(ValueKey('mo-folder-colmenu-$k'))).dy;
      expect([y('recognized') < y('type'), y('type') < y('size'), y('size') < y('modified')], [true, true, true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // 按住「修改日期」拖到「大小」上：列不换顺序
      final before = MoFolderColumns.instance.value;
      final g = await tester.startGesture(tester.getCenter(find.text('修改日期')), kind: PointerDeviceKind.mouse);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await g.moveTo(tester.getCenter(find.text('大小')) + const Offset(-4, 0));
      await tester.pump();
      await g.moveTo(tester.getCenter(find.text('大小')));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byType(LongPressDraggable<MoFolderCol>), findsNothing);
      expect(find.byType(DragTarget<MoFolderCol>), findsNothing);
      expect(MoFolderColumns.instance.value, before);
      expect([x('类型') < x('大小'), x('大小') < x('修改日期')], [true, true]);
      // 拖列宽照原来：一条分界只在它左右两列之间让宽度，压到一边的最小或另一边的最大就停，不再推更远的列。
      // 「大小」和「修改日期」之间往左拖 200：「大小」72 压到最小 60 就停（「修改日期」多出 12），左边的「类型」「识别为」不动
      final modEdge = find.byKey(const ValueKey('mo-folder-col-handle-modified'));
      await tester.drag(modEdge, const Offset(-200, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      var v = MoFolderColumns.instance.value;
      expect([v.size, v.modified, v.type, v.recognized], [60, 152, null, null]);
      // 「识别为」和「类型」之间往右拖 400：「类型」96 压到最小 72 就停（「识别为」多出 24），右边的「大小」「修改日期」不动
      final typeEdge = find.byKey(const ValueKey('mo-folder-col-handle-type'));
      await tester.drag(typeEdge, const Offset(400, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      v = MoFolderColumns.instance.value;
      expect([v.recognized, v.type, v.size, v.modified], [244, 72, 60, 152]);
      // 文件行的右键菜单（moShowSelectionMenu）也没有弹出动画
      await tester.tapAt(tester.getCenter(find.text('[晨星字幕组] Hoshikuzu Post Office - 01 [1080p][CHS].mkv')),
          buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump();
      expect(find.byType(MenuItemButton), findsWidgets);
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      final rowMenu = tester.getRect(find.ancestor(of: find.byType(MenuItemButton).first, matching: find.byType(Material)).last);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.ancestor(of: find.byType(MenuItemButton).first, matching: find.byType(Material)).last), rowMenu,
          reason: '第一帧就是停稳以后的样子');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // 「恢复默认」：宽度、显示哪几列一起回到默认
      await tester.tapAt(tester.getCenter(find.text('名称')), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-folder-colmenu-reset')));
      await tester.pumpAndSettle();
      expect(MoFolderColumns.instance.value, const MoFolderWidths());
      expect(find.text('修改日期'), findsNothing);
      expect([x('识别为') < x('类型'), x('类型') < x('大小')], [true, true]);
      expect((await SharedPreferences.getInstance()).getString(MoFolderColumns.prefsKey), isNull);
    });

    test('以前存过的列先后不再认：读出来按默认顺序，再存时不带它', () {
      final w = MoFolderWidths.fromJson({'order': ['size', 'modified', 'type', 'recognized'], 'type': 80});
      expect(w, const MoFolderWidths(type: 80));
      expect(w.toJson().containsKey('order'), isFalse);
    });

    testWidgets('类型、修改日期：右键列标题出勾选菜单，名称勾灰着；勾上修改日期多一列、记住；点列标题按类型、从新到旧排；恢复默认；窄窗口三列都不显示', (tester) async {
      SharedPreferences.setMockInitialValues({});
      MoFolderColumns.instance.value = const MoFolderWidths();
      addTearDown(() => MoFolderColumns.instance.value = const MoFolderWidths());
      final files = [
        MoFolderFile(
            source: _nas, relPath: '$dir/b.mkv', dirPath: dir, name: 'b.mkv', locator: '/$dir/b.mkv', playablePath: 'x/b.mkv', size: 10,
            modified: DateTime(2026, 11, 15, 1, 23)),
        MoFolderFile(
            source: _nas, relPath: '$dir/a.mp4', dirPath: dir, name: 'a.mp4', locator: '/$dir/a.mp4', playablePath: 'x/a.mp4', size: 10,
            modified: DateTime(2025, 3, 2, 8)),
      ];
      final now = DateTime(2026, 11, 26, 12);
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, dir),
            index: star(extras: {
              moFolderKey(_nas, dir): [
                MoListedEntry(name: 'c.ass', isDirectory: false, locator: '/$dir/c.ass', size: 10, modified: DateTime(2026, 11, 20, 21, 40)),
              ],
            }),
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => files,
            clock: () => now,
          ));
      expect(find.text('类型'), findsOneWidget);
      expect(find.text('MKV 视频'), findsOneWidget);
      expect(find.text('MP4 视频'), findsOneWidget);
      expect(find.text('ASS 字幕'), findsOneWidget);
      expect(find.text('修改日期'), findsNothing, reason: '默认不显示');
      // 右键列标题：五项，名称勾灰着点不了；分隔线下面「恢复默认」。
      await tester.tapAt(tester.getCenter(find.text('类型')), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      for (final k in ['name', 'recognized', 'type', 'size', 'modified', 'reset']) {
        expect(find.byKey(ValueKey('mo-folder-colmenu-$k')), findsOneWidget, reason: k);
      }
      expect(tester.widget<MenuItemButton>(find.byKey(const ValueKey('mo-folder-colmenu-name'))).onPressed, isNull);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-colmenu-modified')), matching: find.byIcon(Icons.check_rounded)), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-colmenu-type')), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-colmenu-modified')));
      await tester.pumpAndSettle();
      expect(find.text('修改日期'), findsOneWidget);
      expect(find.text('11 月 15 日 01:23'), findsOneWidget);
      expect(find.text('2025 年 3 月 2 日'), findsOneWidget);
      expect(find.text('11 月 20 日 21:40'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-col-handle-modified')), findsOneWidget);
      final saved = (await SharedPreferences.getInstance()).getString(MoFolderColumns.prefsKey)!;
      expect(MoFolderWidths.fromJson(jsonDecode(saved)).isShown(MoFolderCol.modified), isTrue, reason: '记住');
      List<String> order() {
        final names = ['a.mp4', 'b.mkv', 'c.ass'];
        final ys = {for (final n in names) n: tester.getTopLeft(find.text(n)).dy};
        return names..sort((a, b) => ys[a]!.compareTo(ys[b]!));
      }

      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-modified')));
      await tester.pumpAndSettle();
      expect(order(), ['c.ass', 'b.mkv', 'a.mp4'], reason: '修改日期先从新到旧');
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-type')));
      await tester.pumpAndSettle();
      expect(order(), ['b.mkv', 'a.mp4', 'c.ass'], reason: '按大类再按格式：MKV 视频、MP4 视频、ASS 字幕');
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-type')));
      await tester.pumpAndSettle();
      expect(order(), ['c.ass', 'a.mp4', 'b.mkv'], reason: '倒序整个反过来');
      // 左键点列标题不出菜单
      expect(find.byKey(const ValueKey('mo-folder-colmenu-reset')), findsNothing);
      // 恢复默认
      await tester.tapAt(tester.getCenter(find.text('名称')), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-folder-colmenu-reset')));
      await tester.pumpAndSettle();
      expect(find.text('修改日期'), findsNothing);
      expect(MoFolderColumns.instance.value, const MoFolderWidths());
      // 窗口小于 1100：类型、修改日期、大小一起不显示
      MoFolderColumns.instance.value = const MoFolderWidths().withShown(MoFolderCol.modified, true);
      tester.view.physicalSize = const Size(1000, 800);
      await tester.pumpAndSettle();
      expect(find.text('类型'), findsNothing);
      expect(find.text('大小'), findsNothing);
      expect(find.text('修改日期'), findsNothing);
      expect(find.text('识别为'), findsOneWidget);
    });

    testWidgets('来源连不上：最上面一条中性横幅和「重试」，刷新键和播放键禁用', (tester) async {
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, dir),
            index: star(unreachable: {_nas.key}),
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => starFiles,
            clock: () => now,
          ));
      expect(find.byKey(const ValueKey('mo-folder-unreachable')), findsOneWidget);
      expect(find.text('客厅 NAS 现在连不上，显示的是上次扫描的结果'), findsOneWidget);
      expect(tester.widget<MoIconButton>(find.byKey(const ValueKey('mo-folder-rescan'))).onTap, isNull);
      expect(tester.widget<MoIconButton>(find.byKey(ValueKey('mo-folder-play-${starFiles.first.relPath}'))).onTap, isNull);
    });

    testWidgets('刷新：扫的时候键换成转圈、灰字写「正在扫描…」，扫完重新读', (tester) async {
      final done = Completer<void>();
      var loads = 0;
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, dir),
            index: star(),
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async {
              loads++;
              return starFiles;
            },
            rescan: (s, g) => done.future,
          ));
      final before = loads;
      await tester.tap(find.byKey(const ValueKey('mo-folder-rescan')));
      await tester.pump();
      expect(find.text('正在扫描…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      done.complete();
      await tester.pumpAndSettle();
      expect(find.text('正在扫描…'), findsNothing);
      expect(loads, greaterThan(before));
    });

    testWidgets('「更多」里的「重新识别该文件夹内容」：这个目录下面的作品组都强制重新识别，别的目录不动', (tester) async {
      final reprocessed = <String>[];
      final index = MoFolderIndex(reprocess: (s, g) async => reprocessed.add(g))
        ..debugSet(folders: [
          _folder(_nas, '连载中/星屑邮局', files: 10, recognized: 9),
          _folder(_nas, '连载中/Kohaku BD', recognized: 0),
          _folder(_nas, '完结/Nanaban'),
        ], sources: [const MoFolderSource(source: _nas)]);
      addTearDown(index.dispose);
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, '连载中'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: (_) {},
            files: (s, g) async => const [],
          ));
      await tester.tap(find.byKey(const ValueKey('mo-folder-bar-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重新识别该文件夹内容'));
      await tester.pumpAndSettle();
      expect(reprocessed..sort(), ['连载中/Kohaku BD', '连载中/星屑邮局']);
    });

    testWidgets('地址栏放不下：前面几段收成「…」，点了列出收起来的那几层；窄窗口只留最后两段', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [_folder(_nas, 'a/b/c/d/e/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS] 很长很长的名字')], sources: [MoFolderSource(source: _nas)]);
      final opened = <String?>[];
      await pumpPage(
          tester,
          MoFolderPage(
            folderKey: moFolderKey(_nas, 'a/b/c/d/e/[晨星字幕组] Hoshikuzu Post Office [1080p][CHS] 很长很长的名字'),
            index: index,
            onOpenSeries: (_) {},
            onOpenFolder: opened.add,
            files: (s, g) async => const [],
          ),
          size: const Size(1000, 700));
      expect(find.byKey(const ValueKey('mo-folder-crumb-hidden')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-address')), matching: find.text('全部来源')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-folder-crumb-hidden')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-folder-crumb-hidden-客厅 NAS')));
      await tester.pumpAndSettle();
      expect(opened, [moFolderKey(_nas, '')]);
    });

    testWidgets('全部来源：「上一级」禁用、右边「管理来源」；灰字「2 个来源 · N 个文件夹 · N 个文件未识别」；一个来源一块，不列扫描目录；单击选中、双击进去；「重新扫描」在「更多」里', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [
          _folder(_nas, '连载中/星屑邮局', files: 10, recognized: 9),
          _folder(_nas, '完结/海边的修表匠'),
          _folder(_local, '夜行动物观察日记', files: 3, recognized: 0),
        ], sources: [
          MoFolderSource(source: _nas, roots: [
            MoScanRoot(id: 1, source: _nas, relPath: '连载中', locator: '/连载中/'),
            MoScanRoot(id: 2, source: _nas, relPath: '完结', locator: '/完结/'),
          ], lastScanAt: DateTime(2026, 11, 17, 21, 40)),
          MoFolderSource(source: _local, roots: [MoScanRoot(id: 3, source: _local, relPath: '', locator: r'D:\Anime')]),
        ]);
      final opened = <String?>[];
      final rescanned = <String>[];
      await pumpPage(
          tester,
          MoAllSourcesPage(
              index: index,
              clock: () => now,
              onOpenFolder: opened.add,
              onRescan: (s) async {
                rescanned.add(s.key);
              }));
      expect(tester.widget<MoIconButton>(find.byKey(const ValueKey('mo-folder-up'))).onTap, isNull);
      expect(find.text('管理来源'), findsOneWidget);
      expect(find.text('2 个来源 · 3 个文件夹 · 4 个文件未识别'), findsOneWidget);
      expect(find.text('扫描于今天 21:40'), findsOneWidget);
      expect(find.text('WebDAV'), findsOneWidget);
      expect(find.text('文件夹'), findsOneWidget, reason: '本机来源的类型标签');
      // 文件夹数是来源下面第一层的个数，视频连同子目录（和点进去那一页对得上）。
      expect(find.text('2 个文件夹 · 13 个视频 · 1 个未识别'), findsOneWidget);
      expect(find.text('1 个文件夹 · 3 个视频 · 3 个未识别'), findsOneWidget);
      expect(find.text('连载中'), findsNothing, reason: '进去以后才列扫描目录');
      expect(find.byKey(const ValueKey('mo-folder-view')), findsNothing, reason: '这一层不放看法键');
      expect(find.text('重新扫描'), findsNothing, reason: '只在「更多」里');
      final nas = find.byKey(ValueKey('mo-folder-source-${_nas.key}'));
      // 每一块最窄 300、排成一排：两块并排。
      expect(tester.getTopLeft(nas).dy, tester.getTopLeft(find.byKey(ValueKey('mo-folder-source-${_local.key}'))).dy);
      await tester.tap(nas);
      await tester.pump();
      expect(opened, isEmpty, reason: '单击选中');
      expect(tester.widget<Semantics>(find.descendant(of: nas, matching: find.byType(Semantics)).first).properties.selected, isTrue);
      expect(find.textContaining('已选'), findsNothing, reason: '选中来源时工具条照旧是灰字');
      await tester.tap(nas);
      await tester.pump();
      expect(opened, [moFolderKey(_nas, '')], reason: '双击进来源那一层，下面是它的扫描目录');
      // 「更多」：重新扫描、管理来源；点「更多」不改选中。
      await tester.tap(find.byKey(ValueKey('mo-folder-source-more-${_local.key}')));
      await tester.pumpAndSettle();
      expect(find.text('重新扫描'), findsOneWidget);
      expect(find.byKey(ValueKey('mo-folder-source-manage-${_local.key}')), findsOneWidget);
      await tester.tap(find.text('重新扫描'));
      await tester.pumpAndSettle();
      expect(rescanned, [_local.key]);
      // 点空白处取消选中。
      await tester.tapAt(const Offset(700, 800));
      await tester.pump();
      expect(tester.widget<Semantics>(find.descendant(of: nas, matching: find.byType(Semantics)).first).properties.selected, isFalse);
      // 右键：先选中，菜单和「更多」一样。
      await tester.tap(nas, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(tester.widget<Semantics>(find.descendant(of: nas, matching: find.byType(Semantics)).first).properties.selected, isTrue);
      expect(find.byKey(const ValueKey('mo-folder-context-rescan')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-context-manage')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-context-rescan')));
      await tester.pumpAndSettle();
      expect(rescanned, [_local.key, _nas.key]);
    });
  });

  group('名字开头一样的几个（省略写法）', () {
    test('开头相同超过 12 个字符：省去相同的那段，断在左括号前面', () {
      const a = '[北极光汉化] Nanaban Machiaishitsu [01-12][1080p]';
      const b = '[北极光汉化] Nanaban Machiaishitsu [13-24][1080p]';
      expect(moFolderShortName(a, [a, b]), '…[01-12][1080p]');
      expect(moFolderShortName(b, [a, b]), '…[13-24][1080p]');
    });

    test('断在空格后面，不切开一个词', () {
      const a = 'Hoshikuzu Post Office Season 1';
      const b = 'Hoshikuzu Post Office Specials';
      expect(moFolderShortName(a, [a, b]), '…Season 1');
      expect(moFolderShortName(b, [a, b]), '…Specials');
    });

    test('相同的不到 12 个字符、或者省去以后什么都不剩：写完整的名字', () {
      expect(moFolderShortName('星屑邮局 第一季', ['星屑邮局 第一季', '星屑邮局 第二季']), '星屑邮局 第一季');
      const a = 'Hoshikuzu Post Office ';
      const b = 'Hoshikuzu Post Office BD';
      expect(moFolderShortName(a, [a, b]), a);
      expect(moFolderShortName(b, [a, b]), '…BD');
      expect(moFolderShortName('Yakou Doubutsu', ['Yakou Doubutsu', 'Yakou Doubutsu SP']), 'Yakou Doubutsu');
      expect(moFolderShortName('Yakou Doubutsu SP', ['Yakou Doubutsu', 'Yakou Doubutsu SP']), '…SP');
    });

    test('同一层里只有开头一长段相同（截断以后看不出区别）的几个才有第二行', () {
      MoDirNode n(String name) => MoDirNode(source: _nas, rel: '完结/$name');
      final subs = moSiblingSubtitles([
        n('[北极光汉化] Nanaban Machiaishitsu [01-12][1080p]'),
        n('[北极光汉化] Nanaban Machiaishitsu [13-24][1080p]'),
        n('[北极光汉化] Kikai Geiraku'),
        n('海边的修表匠'),
      ]);
      expect(subs, {
        moFolderKey(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [01-12][1080p]'): '…[01-12][1080p]',
        moFolderKey(_nas, '完结/[北极光汉化] Nanaban Machiaishitsu [13-24][1080p]'): '…[13-24][1080p]',
      });
    });

    testWidgets('带第二行的中栏行高 44，平常 32', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Material(
          child: Column(children: [
            MoMiddleRow(key: const ValueKey('one'), label: '超辉夜姬！', onTap: () {}),
            MoMiddleRow(key: const ValueKey('two'), label: '超辉夜姬！', subtitle: '…[13-24][1080p]', onTap: () {}),
          ]),
        ),
      ));
      final one = tester.getSize(find.byKey(const ValueKey('one'))).height;
      final two = tester.getSize(find.byKey(const ValueKey('two'))).height;
      expect(two - one, MoMiddleStyle.rowHeightTwoLine - MoMiddleStyle.rowHeight);
      expect(MoMiddleStyle.rowHeightTwoLine, 44);
      expect(find.text('…[13-24][1080p]'), findsOneWidget);
    });
  });
}
