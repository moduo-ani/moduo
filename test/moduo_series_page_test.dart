import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart' show MoSelectable;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/account/mo_account_page.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart' show MoDiscoverPoster;
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/series/mo_episode_grid.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_source_names.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';

/// 番剧详情页和个人中心。不联网。
Map<String, Object?> _subject({String summary = '猫猫是一名药师。'}) => {
      'id': 1,
      'name': '薬屋のひとりごと',
      'name_cn': '药屋少女的呢喃',
      'date': '2025-01-10',
      'platform': 'TV',
      'eps': 4,
      'air_weekday': 5,
      'images': {'common': 'https://lain.bgm.tv/c/1.jpg'},
      'rating': {'score': 8.1, 'total': 10},
      'tags': [{'name': '推理'}, {'name': '宫廷'}],
      'summary': summary,
    };

class _Subs extends MoSubscriptions {
  _Subs(this._list, {super.downloads});
  final List<MoSubscription> _list;
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => _list;
}

class _NoVersions extends MoDiscoverVersions {
  // 别的资源站在这里不测，按关着算（不去建客户端、不发请求）。
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  _NoVersions() : super(downloads: MoDownloads(settings: MoDownloadsSettings(secrets: MoSecretStore.memory())));
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async => const MoVersionsResult(MoVersionsState.notOnMikan);
}

List<MoBgmEpisode> _eps() => [for (var i = 1; i <= 4; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第$i话', airdate: '2025-01-${10 + 7 * (i - 1)}')];

MoSubjectFile _file(int ep) => MoSubjectFile(
      source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
      relPath: 'Kusuriya/$ep.mkv',
      dirPath: 'Kusuriya',
      name: '$ep.mkv',
      locator: 'D:\\Anime\\Kusuriya\\$ep.mkv',
      playablePath: 'D:\\Anime\\Kusuriya\\$ep.mkv',
      size: 1 << 30,
      episodeId: 100 + ep,
      episodeNumber: ep.toDouble(),
    );

MoSubjectFile _nas(int ep) => MoSubjectFile(
      source: const MoSourceRef(MoSourceKind.webdav, 'nas', address: 'http://127.0.0.1:9/dav'),
      relPath: '番剧/Kusuriya/[纸鸢字幕社] Kusuriya - 0$ep [1080p HEVC 10bit].mkv',
      dirPath: '番剧/Kusuriya',
      name: '[纸鸢字幕社] Kusuriya - 0$ep [1080p HEVC 10bit].mkv',
      locator: 'x$ep',
      playablePath: 'http://127.0.0.1:9/dav/$ep.mkv',
      size: 1 << 30,
      episodeId: 100 + ep,
      episodeNumber: ep.toDouble(),
    );

/// 下载器里有几个任务，不连真的下载器。
class _Dl extends MoDownloads {
  _Dl(this.list) : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  List<MoQbitTorrent> list;
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  bool moving(MoQbitTorrent t) => t.status == MoQbitStatus.downloading;
  void set(List<MoQbitTorrent> v) {
    list = v;
    notifyListeners();
  }
}

MoQbitTorrent _task(int ep, {String state = 'downloading', double progress = 0.45}) => MoQbitTorrent.fromJson('t$ep', {
      'name': '[晨星字幕组] Kusuriya - 0$ep [1080p]',
      'state': state,
      'progress': progress,
      'size': 1 << 30,
      'tags': 'moduo,bgm:1,ep:$ep',
    });

/// 详情页的数据从真的 SQLite（ffi）读写：在假时间里等不到，所以让真时间走一会儿再画。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  sqfliteFfiInit();
  late MoFeedStore store;
  late MoTracking tracking;
  late MoBangumiAccount account;
  late MoBangumiSync sync;
  final now = DateTime(2026, 11, 15, 20);
  var metaDown = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    metaDown = false;
    store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => _eps(), subjectOf: (_) async => null);
    account = MoBangumiAccount(
        // 到期还剩几天按这个时钟算，不看真实时间（以前 11-16 20:00 以后这条测试会失败）。
        clock: () => now,
        secrets: MoSecretStore.memory(),
        client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
    sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
  });
  tearDown(() async {
    sync.dispose();
    await store.db.close();
  });

  MoDiscover discover({List<MoSubscription> subs = const [], MoDownloads? downloads}) => MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(
            httpClient: MockClient((r) async {
              if (metaDown) throw http.ClientException('down');
              return http.Response.bytes(utf8.encode(jsonEncode(_subject())), 200, headers: {'content-type': 'application/json; charset=utf-8'});
            }),
            version: '0.1',
            enabled: () => true,
            discoverEnabled: () => true,
            delay: (_) async {},
          ),
          MoMemoryBangumiCache(),
        ),
        libraryCounts: () async => const {},
        subs: _Subs(subs, downloads: downloads),
        clock: () => now,
      );

  Future<void> pump(WidgetTester tester,
      {List<MoSubjectFile> files = const [], List<WatchHistoryItem> history = const [], List<MoSubscription> subs = const [], bool noEpisodes = false, void Function(String folder, {String? file})? onOpenFolder,
      void Function({String? task})? onOpenTasks, MoDownloads? downloads, bool chapters = true, List<MoBgmEpisode>? eps, DateTime? at, Size size = const Size(1440, 1400), double bottomInset = 0, Future<List<MoBgmEpisode>?> Function(int id)? episodes}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    MoSeriesPage.debugChaptersOpen = chapters;
    addTearDown(() => MoSeriesPage.debugChaptersOpen = null);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: Builder(builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: EdgeInsets.only(bottom: bottomInset)),
          child: MoSeriesPage(
          item: const MoBgmCatalogItem(id: 1, name: '薬屋のひとりごと', nameCn: '药屋少女的呢喃'),
          discover: discover(subs: subs, downloads: downloads),
          posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
          onBack: () {},
          backLabel: '本季新番',
          versions: _NoVersions(),
          tracking: tracking,
          sync: sync,
          account: account,
          filesOf: (_) async => files,
          historyOf: () async => history,
          episodesOf: episodes ?? (_) async => noEpisodes ? null : (eps ?? _eps()),
          clock: () => at ?? now,
          onOpenFolder: onOpenFolder,
          onOpenTasks: onOpenTasks,
        ),
        )),
      ),
    ));
    await _settle(tester);
  }

  testWidgets('小球在右下角时，番剧页底下留出小球的高度：滚到底以后最后一样东西在小球上面', (tester) async {
    // 剧集下面还有出处一行，所以最后一集的行末按钮本来就不会在最底下；查的是页面的底边距让出了小球。
    const size = Size(1440, 640);
    final ball = MoMiniPos.initial.rectIn(size);
    final inset = moMiniBallBottomInset(MoMiniPos.initial);
    await pump(tester, files: [_file(1), _file(2), _file(3)], size: size, bottomInset: inset);
    final scroll = find.byKey(const ValueKey('mo-disc-subject-page-1'));
    final padding = tester.widget<ListView>(scroll).padding!.resolve(TextDirection.ltr);
    expect(padding.bottom, greaterThanOrEqualTo(inset));
    await tester.drag(scroll, const Offset(0, -3000));
    await _settle(tester);
    final credit = tester.getRect(find.byKey(const ValueKey('mo-disc-credit')));
    expect(credit.bottom, lessThanOrEqualTo(ball.top), reason: 'credit $credit, ball $ball');
  });

  testWidgets('资料头：名字、原名、资料行、标签、简介；本机有文件时「播放 第 N 集」和看到的位置', (tester) async {
    await pump(tester, files: [_file(1), _file(2), _file(3)], history: [
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\1.mkv', animeName: 'x', watchProgress: 1, lastPosition: 1440000, duration: 1440000, lastWatchTime: now),
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\2.mkv', animeName: 'x', watchProgress: 0.5, lastPosition: 767000, duration: 1440000, lastWatchTime: now),
    ]);
    await tester.runAsync(() => tracking.markEpisode(1, 101, ep: 1));
    await tester.runAsync(() => tracking.setCollection(1, MoCollection.doing));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-disc-subject-title')), findsOneWidget);
    expect(find.text('薬屋のひとりごと'), findsOneWidget);
    expect(find.text('2025 年 1 月'), findsOneWidget);
    expect(find.text('TV · 4 集'), findsOneWidget);
    expect(find.text('每周五'), findsOneWidget);
    expect(find.text('已完结'), findsOneWidget);
    expect(find.text('Bangumi 8.1'), findsOneWidget);
    expect(find.text('推理'), findsOneWidget);
    expect(find.text('播放 第 2 集'), findsOneWidget);
    expect(find.text('看到 12:47'), findsWidgets);
    // 剧集：看过、看到一半、本机有没看（新）、放送了本机没有（没有文件，行尾「找片源」）。
    Finder inTable(String t) => find.descendant(of: find.byKey(const ValueKey('mo-series-chapters')), matching: find.text(t));
    expect(inTable('已看完'), findsOneWidget);
    expect(inTable('新'), findsOneWidget);
    expect(inTable('没有文件'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-ep-find-4')), findsOneWidget);
    // 最上面一行列标题；看到一半的那一集背景填到看到的地方
    expect(find.byKey(const ValueKey('mo-series-ep-header')), findsOneWidget);
    for (final t in ['章节', '标题', '看完情况']) {
      expect(find.descendant(of: find.byKey(const ValueKey('mo-series-ep-header')), matching: find.text(t)), findsOneWidget, reason: t);
    }
    // 列标题和内容贴同一条边，都左对齐；列宽 32 / 剩下 / 112 / 96 / 84，列间 12，左右内边距 16 / 8；
    // 标题 13 号；一行里的字按基线对齐
    final head = tester.getRect(find.byKey(const ValueKey('mo-series-ep-header')));
    double left(String key) => tester.getRect(find.byKey(ValueKey(key))).left;
    expect(left('mo-series-col-ep') - head.left, closeTo(16, 0.5));
    expect(tester.getTopLeft(inTable('章节')).dx, closeTo(tester.getTopLeft(find.text('01')).dx, 0.5), reason: '「章节」和「01」左边对齐');
    expect(left('mo-series-col-title') - head.left, closeTo(60, 0.5));
    expect(tester.getTopLeft(find.text('标题')).dx, closeTo(left('mo-series-ep-title-1'), 0.5), reason: '「标题」和集名左边对齐');
    expect(tester.getSize(find.byKey(const ValueKey('mo-series-col-state'))).width, 96);
    expect(head.right - tester.getRect(find.byKey(const ValueKey('mo-series-col-state'))).right, closeTo(104, 0.5), reason: '看完情况 104～200');
    expect(head.right - tester.getRect(find.byKey(const ValueKey('mo-series-col-state'))).left, closeTo(200, 0.5));
    expect(head.right - tester.getRect(find.byKey(const ValueKey('mo-series-col-air'))).right, closeTo(212, 0.5), reason: '放送日期 212～324');
    expect(tester.getTopLeft(find.text('看完情况')).dx, closeTo(left('mo-series-ep-state-1'), 0.5), reason: '「看完情况」和状态左边对齐');
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-series-ep-title-1'))).style?.fontSize, 13);
    double baseline(Finder f) {
      final box = tester.renderObject<RenderBox>(f);
      // 布局以外量基线要先告诉框架这是在查（测试里读一下已经排好的值）
      final was = RenderObject.debugCheckingIntrinsics;
      RenderObject.debugCheckingIntrinsics = true;
      try {
        return box.localToGlobal(Offset.zero).dy + box.getDistanceToBaseline(TextBaseline.alphabetic)!;
      } finally {
        RenderObject.debugCheckingIntrinsics = was;
      }
    }
    final numText = find.descendant(of: find.byKey(const ValueKey('mo-series-ep-num-1')), matching: find.byType(RichText));
    final titleText = find.descendant(of: find.byKey(const ValueKey('mo-series-ep-title-1')), matching: find.byType(RichText));
    final doneText = find.descendant(of: find.byKey(const ValueKey('mo-series-ep-state-1')), matching: find.text('已看完'));
    expect(baseline(numText), closeTo(baseline(titleText), 0.5), reason: '集号和标题同一条基线');
    expect(baseline(doneText), closeTo(baseline(titleText), 0.5), reason: '状态和标题同一条基线');
    final bar = tester.widget<FractionallySizedBox>(find.byKey(const ValueKey('mo-series-ep-progress-2')));
    expect(bar.widthFactor, greaterThan(0));
    expect(bar.widthFactor, lessThan(1));
    expect(find.byKey(const ValueKey('mo-series-ep-progress-1')), findsNothing, reason: '看完的不画背景进度');
    // 「剧集」页签第一行就是原来的「文件」卡片；页签栏两个页签，默认停在「剧集」。
    expect(find.text('3 集 · 3.0 GB · 本机 · Anime'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-tab-episodes')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-tab-sources')), findsOneWidget);
    expect(find.text('查看版本'), findsNothing, reason: '「查看版本」键去掉了');
    expect(find.byKey(const ValueKey('mo-ver-1')), findsNothing, reason: '版本表只在「片源」页签里建（打开时才取）');
    expect(find.byKey(const ValueKey('mo-disc-credit')), findsOneWidget);
  });

  testWidgets('剧集一行里的字和行尾的键上下居中：看完情况那一格空着也一样', (tester) async {
    // 1～3 集有文件、没看过、没标在看：看完情况空着；4 集没有文件，写「没有文件」、行尾「找片源」
    await pump(tester, files: [_file(1), _file(2), _file(3)]);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters')), matching: find.text('没有文件')), findsOneWidget);
    for (final n in [1, 4]) {
      final row = tester.getRect(find.byKey(ValueKey('mo-series-ep-$n')));
      expect(row.height, 40, reason: '第 $n 集行高');
      for (final k in ['num', 'title']) {
        final cell = find.descendant(of: find.byKey(ValueKey('mo-series-ep-$k-$n')), matching: find.byType(RichText));
        expect(tester.getRect(cell).center.dy, closeTo(row.center.dy, 1.5), reason: '第 $n 集 $k');
      }
    }
    final row1 = tester.getRect(find.byKey(const ValueKey('mo-series-ep-1')));
    final play = find.descendant(of: find.byKey(const ValueKey('mo-series-ep-1')), matching: find.byIcon(Icons.play_arrow_rounded));
    expect(tester.getRect(play).center.dy, closeTo(row1.center.dy, 1), reason: '播放键');
    final row4 = tester.getRect(find.byKey(const ValueKey('mo-series-ep-4')));
    expect(tester.getRect(find.byKey(const ValueKey('mo-series-ep-find-4'))).center.dy, closeTo(row4.center.dy, 1), reason: '找片源');
  });

  testWidgets('第一行的键：「来源目录」「打开位置」，有任务时多「下载任务」；没有文件就没有前两个', (tester) async {
    final opened = <(String, String?)>[];
    final located = <(String, bool)>[];
    final tasks = <String?>[];
    MoSeriesPage.debugLocate = (path, {required select}) => located.add((path, select));
    addTearDown(() => MoSeriesPage.debugLocate = null);
    await pump(tester, files: [_file(1)], onOpenFolder: (f, {file}) => opened.add((f, file)));
    final folder = find.byKey(const ValueKey('mo-series-show-files'));
    final open = find.byKey(const ValueKey('mo-series-open-folder'));
    expect(find.descendant(of: folder, matching: find.text('来源目录')), findsOneWidget);
    expect(find.descendant(of: open, matching: find.text('打开位置')), findsOneWidget);
    expect(tester.getTopLeft(open).dx, greaterThan(tester.getTopLeft(folder).dx));
    expect(tester.getCenter(open).dy, closeTo(tester.getCenter(folder).dy, 1));
    expect(find.byKey(const ValueKey('mo-series-tasks')), findsNothing, reason: '下载器里没有这部番的任务');
    await tester.tap(folder);
    expect(opened, [(r'local|D:\Anime|Kusuriya', null)]);
    await tester.tap(open);
    expect(located, [(r'D:\Anime\Kusuriya', false)]);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, downloads: _Dl([_task(4)]), onOpenTasks: ({task}) => tasks.add(task));
    expect(folder, findsNothing);
    expect(open, findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-series-tasks')));
    expect(tasks, [null]);
  });

  testWidgets('文件在两个来源里：点「来源目录」先出小菜单，左边来源名、右边文件夹', (tester) async {
    final opened = <(String, String?)>[];
    await pump(tester, files: [_file(1), _nas(2)], onOpenFolder: (f, {file}) => opened.add((f, file)));
    await tester.tap(find.byKey(const ValueKey('mo-series-show-files')));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-folder-0')), matching: find.text('Kusuriya')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-folder-1')), matching: find.text(r'番剧\Kusuriya')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-series-folder-1')));
    await tester.pumpAndSettle();
    expect(opened, [('webdav|nas|番剧/Kusuriya', null)]);
  });

  testWidgets('一个来源里分在几个文件夹：「来源目录」去文件最多的那个，不去共同的上一层；一样多时去有最新一集的那个', (tester) async {
    MoSubjectFile at(String dir, int ep) => MoSubjectFile(
        source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
        relPath: '$dir/$ep.mkv',
        dirPath: dir,
        name: '$ep.mkv',
        locator: 'D:\\Anime\\$dir\\$ep.mkv',
        playablePath: '$dir/$ep.mkv',
        size: 1 << 30,
        episodeId: 100 + ep,
        episodeNumber: ep.toDouble());
    final opened = <String>[];
    Future<void> go(List<MoSubjectFile> files) async {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, files: files, onOpenFolder: (f, {file}) => opened.add(f));
      await tester.tap(find.byKey(const ValueKey('mo-series-show-files')));
    }

    await go([at('番剧/甲组版', 1), at('番剧/乙组版', 2), at('番剧/乙组版', 3)]);
    await go([at('番剧/甲组版', 4), at('番剧/甲组版', 1), at('番剧/乙组版', 2), at('番剧/乙组版', 3)]);
    expect(opened, [r'local|D:\Anime|番剧/乙组版', r'local|D:\Anime|番剧/甲组版']);
  });

  testWidgets('主按钮播最近一次播放、没看完的那一集，不是「看到」后面的第一集', (tester) async {
    // 实机：看到第 2 集（Bangumi 上），最后一次播放的是第 2 集（0:40，没看完），更早播过第 3 集（1:50）。
    await pump(tester, files: [_file(1), _file(2), _file(3)], history: [
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\1.mkv', animeName: 'x', watchProgress: 1, lastPosition: 1440000, duration: 1440000, lastWatchTime: now.subtract(const Duration(days: 2))),
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\3.mkv', animeName: 'x', watchProgress: 0.08, lastPosition: 110000, duration: 1440000, lastWatchTime: now.subtract(const Duration(minutes: 25))),
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\2.mkv', animeName: 'x', watchProgress: 0.03, lastPosition: 40000, duration: 1440000, lastWatchTime: now),
    ]);
    await tester.runAsync(() => tracking.markEpisode(1, 101, ep: 1));
    await tester.runAsync(() => tracking.markEpisode(1, 102, ep: 2));
    await _settle(tester);
    expect(find.text('播放 第 2 集'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-primary-note')), findsOneWidget);
    expect(find.text('看到 0:40'), findsWidgets);
  });

  testWidgets('「章节」里的行：单击只选中、不开播；双击开播；选中后回车开播；行尾的播放键单击照旧直接播', (tester) async {
    final played = <String>[];
    MoSeriesPage.debugPlay = played.add;
    addTearDown(() => MoSeriesPage.debugPlay = null);
    await pump(tester, files: [_file(1), _file(2), _file(3)]);
    final row1 = find.byKey(const ValueKey('mo-series-ep-1'));
    final row2 = find.byKey(const ValueKey('mo-series-ep-2'));
    bool selected(Finder f) => tester.widget<MoSelectable>(f).selected;
    // 单击：选中，不开播
    await tester.tap(row1, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 600));
    expect(played, isEmpty, reason: '单击不开播');
    expect(selected(row1), isTrue);
    // 点另一行：选中换过去
    await tester.tap(row2, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 600));
    expect((selected(row1), selected(row2)), (false, true));
    expect(played, isEmpty);
    // 回车：开选中的那一集
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(played, [_file(2).playablePath]);
    // 双击：开播
    played.clear();
    await tester.tap(row1, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row1, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 600));
    expect(played, [_file(1).playablePath]);
    // 行尾的播放键：单击直接播，也不改选中
    played.clear();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-series-ep-3')), matching: find.byIcon(Icons.play_arrow_rounded)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(played, [_file(3).playablePath]);
    expect(selected(find.byKey(const ValueKey('mo-series-ep-3'))), isFalse, reason: '按在播放键上不改选中');
  });

  group('「剧集」的方块', () {
    Finder tile(String label) => find.byKey(ValueKey('mo-series-tile-$label'));
    MoEpTile look(WidgetTester t, String label) => t.widget(find.descendant(of: tile(label), matching: find.byType(MoEpTile)));
    String panel(WidgetTester t, String part) => t.widget<Text>(find.byKey(ValueKey('mo-series-panel-$part'))).data!;
    List<String> ringed(WidgetTester t) => [for (final w in t.widgetList<MoEpTile>(find.byType(MoEpTile))) if (w.ring) w.label];
    List<MoBgmEpisode> many(int n, {int? air}) => [
          for (var i = 1; i <= n; i++)
            MoBgmEpisode(id: 1000 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '标题$i', airdate: i <= (air ?? n) ? '2025-01-10' : '2027-01-10'),
        ];
    MoSubjectFile longFile(int ep) => MoSubjectFile(
          source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
          relPath: 'L/$ep.mkv',
          dirPath: 'L',
          name: '$ep.mkv',
          locator: 'D:\\Anime\\L\\$ep.mkv',
          playablePath: 'D:\\Anime\\L\\$ep.mkv',
          size: 1 << 30,
          episodeId: 1000 + ep,
          episodeNumber: ep.toDouble(),
        );
    final played = <String>[];
    setUp(() {
      played.clear();
      MoSeriesPage.debugPlay = played.add;
    });
    tearDown(() => MoSeriesPage.debugPlay = null);

    testWidgets('进来选中主按钮指的那一集；图例只列出现了的；「章节」收着，上面写总数', (tester) async {
      await pump(tester, chapters: false, files: [_file(1), _file(2), _file(3)], history: [
        WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\2.mkv', animeName: 'x', watchProgress: 0.5, lastPosition: 750000, duration: 1500000, lastWatchTime: now),
      ]);
      expect(find.text('播放 第 2 集'), findsOneWidget);
      expect(ringed(tester), ['2']);
      expect((look(tester, '2').look, look(tester, '2').fill), (MoEpLook.have, 0.5));
      expect(look(tester, '4').look, MoEpLook.empty);
      expect((panel(tester, 'ep'), panel(tester, 'air'), panel(tester, 'state')), ('第 2 集', '2025 年 1 月 17 日放送', '看到 12:30'));
      expect(find.byKey(const ValueKey('mo-series-panel-title')), findsNothing, reason: '集名是「第2话」，和集数重了');
      Finder legend(String t) => find.descendant(of: find.byKey(const ValueKey('mo-series-legend')), matching: find.text(t));
      for (final t in ['未看', '看到一半', '没有文件']) {
        expect(legend(t), findsOneWidget, reason: t);
      }
      for (final t in ['看完', '看完，没有文件', '下载中', '出错', '待更新']) {
        expect(legend(t), findsNothing, reason: t);
      }
      expect(find.byKey(const ValueKey('mo-series-chapters')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters-header')), matching: find.text('4')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-series-chapters-header')));
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-series-chapters')), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool('moduo_series_chapters_open'), isTrue, reason: '记着，所有番共用');
    });

    testWidgets('单击选中、下面换成那一集；双击、回车播放，没有文件的不做事；点空白处不取消', (tester) async {
      await pump(tester, files: [_file(1), _file(2), _file(3)]);
      await tester.tap(tile('3'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      expect(ringed(tester), ['3']);
      expect(panel(tester, 'ep'), '第 3 集');
      expect(tester.widget<MoSelectable>(find.byKey(const ValueKey('mo-series-ep-3'))).selected, isTrue, reason: '表里那一行也是选中的');
      expect(played, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(played, [_file(3).playablePath]);
      played.clear();
      await tester.tap(tile('1'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(tile('1'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      expect(played, [_file(1).playablePath]);
      played.clear();
      await tester.tap(tile('4'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(tile('4'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(played, isEmpty);
      expect(panel(tester, 'state'), '没有文件');
      expect(find.byKey(const ValueKey('mo-series-panel-find')), findsOneWidget);
      await tester.tapAt(tester.getTopRight(find.byKey(const ValueKey('mo-series-card'))) + const Offset(-6, 6));
      await tester.pump();
      expect(ringed(tester), ['4']);
      // 反过来点表里的一行。
      await tester.tap(find.byKey(const ValueKey('mo-series-ep-title-2')), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      expect(ringed(tester), ['2']);
      expect(panel(tester, 'ep'), '第 2 集');
    });

    testWidgets('方向键：左右到头接上一排、下一排，上下跳一排，Home、End 到头尾；用键盘时圈换焦点环的颜色', (tester) async {
      await pump(tester, chapters: false, eps: many(24), files: [longFile(1)]);
      await tester.tap(tile('13'), warnIfMissed: false);
      await tester.pump();
      expect(tester.getTopLeft(tile('14')).dy, greaterThan(tester.getTopLeft(tile('13')).dy), reason: '一排 13 块');
      expect(look(tester, '13').focused, isFalse);
      Future<List<String>> press(LogicalKeyboardKey k) async {
        await tester.sendKeyEvent(k);
        await tester.pump();
        return ringed(tester);
      }

      expect(await press(LogicalKeyboardKey.arrowRight), ['14']);
      expect(look(tester, '14').focused, isTrue);
      expect(await press(LogicalKeyboardKey.arrowLeft), ['13']);
      expect(await press(LogicalKeyboardKey.arrowDown), ['24'], reason: '下面那一排短，停在最后一块');
      expect(await press(LogicalKeyboardKey.arrowUp), ['11']);
      expect(await press(LogicalKeyboardKey.home), ['1']);
      expect(await press(LogicalKeyboardKey.arrowLeft), ['1'], reason: '到头了不动');
      expect(await press(LogicalKeyboardKey.end), ['24']);
      expect(played, isEmpty);
    });

    testWidgets('没有文件时选中「看到」的下一集，都看完了是最后一集；还没放送的没有键', (tester) async {
      await tester.runAsync(() => tracking.markEpisode(1, 1001, ep: 1));
      await pump(tester, chapters: false, eps: many(4, air: 2));
      expect(ringed(tester), ['2']);
      await tester.tap(tile('3'), warnIfMissed: false);
      await tester.pump();
      expect((panel(tester, 'state'), panel(tester, 'air')), ('待更新', '2027 年 1 月 10 日放送'));
      expect(find.byKey(const ValueKey('mo-series-panel-find')), findsNothing);
      expect(find.byKey(const ValueKey('mo-series-panel-more')), findsNothing, reason: '没放送的标不了看过');
      expect(find.byTooltip('第 3 集 标题3 · 2027 年 1 月 10 日放送'), findsOneWidget);
      await tester.tap(tile('1'), warnIfMissed: false);
      await tester.pump();
      expect((panel(tester, 'state'), look(tester, '1').look), ('已看完', MoEpLook.gone));
      expect(find.byTooltip('第 1 集 标题1 · 看完，没有文件'), findsOneWidget);
    });

    testWidgets('下载中、出错的写状态和「查看」，点了带着那个任务去下载页；进度变了跟着变', (tester) async {
      final asked = <String?>[];
      final dl = _Dl([_task(3), _task(4, state: 'error', progress: 0.1)]);
      await pump(tester, files: [_file(1)], downloads: dl, onOpenTasks: ({task}) => asked.add(task));
      expect((look(tester, '3').look, look(tester, '3').live, look(tester, '4').look), (MoEpLook.loading, true, MoEpLook.error));
      await tester.tap(tile('3'), warnIfMissed: false);
      await tester.pump();
      expect(panel(tester, 'state'), '下载中 45%');
      await tester.tap(find.byKey(const ValueKey('mo-series-panel-view')));
      expect(asked, ['t3']);
      dl.set([_task(3, progress: 0.6), _task(4, state: 'error', progress: 0.1)]);
      await tester.pump();
      expect(panel(tester, 'state'), '下载中 60%');
      await tester.tap(find.byKey(const ValueKey('mo-series-ep-view-4')));
      expect(asked, ['t3', 't4']);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-series-ep-state-4')), matching: find.text('下载出错')), findsOneWidget);
      dl.set([_task(4, state: 'stoppedDL', progress: 0.1)]);
      await tester.pump();
      expect((look(tester, '3').look, panel(tester, 'state')), (MoEpLook.empty, '没有文件'));
      expect(find.descendant(of: find.byKey(const ValueKey('mo-series-ep-state-4')), matching: find.text('已暂停 10%')), findsOneWidget);
    });

    testWidgets('选中那一集的文件：完整文件名、灰字、露出来的键和「…」；网络位置的没有「打开位置」', (tester) async {
      final opened = <(String, String?)>[];
      final located = <(String, bool)>[];
      MoSeriesPage.debugLocate = (path, {required select}) => located.add((path, select));
      addTearDown(() => MoSeriesPage.debugLocate = null);
      await pump(tester, files: [_file(2), _nas(2)], onOpenFolder: (f, {file}) => opened.add((f, file)));
      const own = 'Kusuriya/2.mkv';
      final nas = _nas(2).relPath;
      String meta(String id) => tester.widget<Text>(find.byKey(ValueKey('mo-series-file-meta-$id'))).data!;
      expect(meta(own), r'本机 · Anime\Kusuriya · 1.0 GB');
      expect(meta(nas), contains(r'番剧\Kusuriya · 1.0 GB · 1080p HEVC 10bit'));
      expect(find.byKey(const ValueKey('mo-series-file-current-$own')), findsOneWidget);
      expect(find.byKey(ValueKey('mo-series-file-current-$nas')), findsNothing);
      expect(find.byKey(ValueKey('mo-series-file-locate-$nas')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-series-file-locate-$own')));
      expect(located, [(r'D:\Anime\Kusuriya\2.mkv', true)]);
      await tester.tap(find.byKey(ValueKey('mo-series-file-folder-$nas')));
      expect(opened, [('webdav|nas|番剧/Kusuriya', nas)]);
      await tester.tap(find.byKey(ValueKey('mo-series-file-play-$nas')));
      expect(played, [_nas(2).playablePath]);
      await tester.tap(find.byKey(const ValueKey('mo-series-file-more-$own')));
      await tester.pumpAndSettle();
      for (final t in ['指定', '重新识别', '整个文件夹', '复制路径']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('删除文件'), findsNothing);
    });

    testWidgets('超过 52 集：小块一排 20 块、100 集一段，筛选片写百分比；进来停在选中那一段，「章节」只列这一段', (tester) async {
      await pump(tester, eps: many(148), size: const Size(1440, 2200), files: [for (var i = 1; i <= 146; i++) if (i != 7) longFile(i)], history: [
        WatchHistoryItem(filePath: r'D:\Anime\L\120.mkv', animeName: 'x', watchProgress: 0.5, lastPosition: 700000, duration: 1400000, lastWatchTime: now),
      ]);
      expect(find.byKey(const ValueKey('mo-ep-segment-0')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-ep-segment-0')), matching: find.text('99%')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-ep-segment-1')), matching: find.text('101–148')), findsOneWidget);
      expect((tile('120').evaluate().length, tile('1').evaluate().length), (1, 0), reason: '停在第二段');
      expect(look(tester, '120').size, MoEpTileSize.dense);
      expect(tester.getTopLeft(tile('121')).dx, tester.getTopLeft(tile('101')).dx);
      expect(find.byKey(const ValueKey('mo-series-ep-101')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-series-ep-100')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters-header')), matching: find.text('148')), findsOneWidget);
      // 走到这一段的头，再按就到前一段的最后一块。
      await tester.tap(tile('101'), warnIfMissed: false);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(ringed(tester), ['100']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ringed(tester), ['101']);
      // 只换一段看看：选中的那一集不变。
      await tester.tap(find.byKey(const ValueKey('mo-ep-segment-0')));
      await tester.pump();
      expect(ringed(tester), isEmpty);
      expect((panel(tester, 'ep'), look(tester, '7').look), ('第 101 集', MoEpLook.empty));
    });

    testWidgets('超过六段：下拉加左右箭头，右边写这一段的百分比，到头了箭头变灰', (tester) async {
      await pump(tester, chapters: false, eps: many(1150), files: [for (var i = 1; i <= 1149; i++) if (i != 1010) longFile(i)]);
      expect(find.byKey(const ValueKey('mo-ep-segment-0')), findsNothing);
      String label() => tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('mo-ep-pager')), matching: find.byType(Text))).data!;
      bool on(String key) => tester.widget<MoIconButton>(find.byKey(ValueKey(key))).onTap != null;
      expect((label(), on('mo-ep-pager-prev'), on('mo-ep-pager-next')), ('1–100', false, true));
      await tester.tap(find.byKey(const ValueKey('mo-ep-pager')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('mo-ep-pager-10')), matching: find.text('99%')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-ep-pager-9')), matching: find.textContaining('%')), findsNothing, reason: '满了不写');
      await tester.ensureVisible(find.byKey(const ValueKey('mo-ep-pager-11')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-ep-pager-11')));
      await tester.pumpAndSettle();
      expect((label(), on('mo-ep-pager-prev'), on('mo-ep-pager-next')), ('1101–1150', true, false));
      expect(tester.widget<Text>(find.byKey(const ValueKey('mo-ep-pager-percent'))).data, '98%');
    });

    testWidgets('集数没定、资料没取到：照文件名里的号画，缺的空着；一样都不知道时只写「本机没有文件」', (tester) async {
      MoSubjectFile loose(int ep) => MoSubjectFile(
            source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
            relPath: 'L/$ep.mkv',
            dirPath: 'L',
            name: '$ep.mkv',
            locator: 'D:\\Anime\\L\\$ep.mkv',
            playablePath: 'D:\\Anime\\L\\$ep.mkv',
            size: 1 << 30,
            nameEpisode: ep.toDouble(),
          );
      await pump(tester, noEpisodes: true, files: [loose(1), loose(3)]);
      expect([for (final w in tester.widgetList<MoEpTile>(find.byType(MoEpTile))) if (w.label.isNotEmpty) (w.label, w.look)],
          [('1', MoEpLook.have), ('2', MoEpLook.empty), ('3', MoEpLook.have)]);
      expect(find.byKey(const ValueKey('mo-series-panel-more')), findsNothing, reason: '没有章节标不了看过');
      await tester.pumpWidget(const SizedBox());
      await pump(tester, noEpisodes: true);
      expect(find.byKey(const ValueKey('mo-series-card')), findsNothing);
      expect(find.byKey(const ValueKey('mo-series-chapters-header')), findsNothing);
      expect(find.text('本机没有文件'), findsOneWidget);
    });

    test('走到另一段停在哪一块：左右键接着走，上下键保持在同一列', () {
      expect(moEpEnterAt(100, 20, down: true), 0);
      expect(moEpEnterAt(100, 20, down: true, column: 7), 7);
      expect(moEpEnterAt(48, 20, down: false), 47);
      expect(moEpEnterAt(48, 20, down: false, column: 3), 43);
      expect(moEpEnterAt(48, 20, down: false, column: 15), 47);
    });
  });

  test('资料行写开播的那个月，不写季度的第一个月', () {
    expect(MoSeriesText.season(DateTime(2023, 9, 29)), '2023 年 9 月');
    expect(MoSeriesText.season(DateTime(2026, 1, 4)), '2026 年 1 月');
  });

  testWidgets('本机有的几集都看过了：主按钮写「重看 第 N 集」', (tester) async {
    await pump(tester, files: [_file(2)], history: [
      WatchHistoryItem(filePath: r'D:\Anime\Kusuriya\2.mkv', animeName: 'x', watchProgress: 1, lastPosition: 1440000, duration: 1440000, lastWatchTime: now),
    ]);
    await tester.runAsync(() => tracking.markEpisode(1, 102, ep: 2));
    await _settle(tester);
    expect(find.text('重看 第 2 集'), findsOneWidget);
    expect(find.text('播放 第 2 集'), findsNothing);
  });

  testWidgets('剧集没取到（本机没存过、取失败）、本机没有文件：只写「本机没有文件」，不写「已放送 0 集」', (tester) async {
    await pump(tester, noEpisodes: true);
    expect(find.text('本机没有文件'), findsOneWidget);
    expect(find.textContaining('已放送'), findsNothing);
  });

  testWidgets('取剧集很慢（资料过期、服务慢、连不上）：本机文件读到就画，不写「本机没有文件」', (tester) async {
    final slow = Completer<List<MoBgmEpisode>?>();
    await pump(tester, files: [_file(1), _file(2), _file(3)], episodes: (_) => slow.future);
    expect(find.textContaining('本机没有文件'), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-open-folder')), findsOneWidget, reason: '第一行的键已经在');
    slow.complete(_eps());
    await _settle(tester);
    expect(find.text('播放 第 1 集'), findsOneWidget, reason: '剧集回来以后照常');
  });

  testWidgets('取剧集失败：本机文件照样在', (tester) async {
    await pump(tester, files: [_file(1), _file(2)], episodes: (_) async => throw Exception('连不上'));
    expect(find.textContaining('本机没有文件'), findsNothing);
    expect(find.byKey(const ValueKey('mo-series-open-folder')), findsOneWidget);
  });

  testWidgets('放完了、本机没有文件：主按钮「找片源」，点了切到「片源」；剧集照样列；没连账号时同步那一行写「仅保存在本机」或「标成想看或在看后进媒体库」', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('mo-series-find-source')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-subscribe')), findsNothing, reason: '放完的番不出「订阅」');
    // 主按钮那一行的底边和封面的底边齐平（简介短时右边撑到封面那么高）。
    final poster = tester.getRect(find.byType(MoDiscoverPoster).first);
    final primary = tester.getRect(find.byKey(const ValueKey('mo-series-find-source')));
    expect(primary.bottom, moreOrLessEquals(poster.bottom, epsilon: 0.5));
    expect(find.text('标成想看或在看后进媒体库'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-connect')), findsNothing, reason: '未标记、本机没有文件：只写那一句');
    // 没有文件也列剧集，默认停在「剧集」；版本表还没建。
    expect(find.text('已放送 4 集 · 本机没有文件'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters')), matching: find.text('没有文件')), findsNWidgets(4));
    expect(find.byKey(const ValueKey('mo-ver-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-series-find-source')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('mo-ver-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-episodes')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-series-tab-episodes')));
    await _settle(tester);
    await tester.runAsync(() => tracking.setCollection(1, MoCollection.wish));
    await _settle(tester);
    expect(find.text('仅保存在本机'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-connect')), findsOneWidget);
  });

  testWidgets('我的记录：改状态、加减「看到」、直接输数（一次改了几集出带撤销的提示条）、评分；改了立刻存本机', (tester) async {
    await pump(tester, files: [_file(1)]);
    await tester.tap(find.byKey(const ValueKey('mo-series-status')));
    await _settle(tester);
    await tester.tap(find.text('在看').last);
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.collection, MoCollection.doing);
    await tester.tap(find.byKey(const ValueKey('mo-series-ep-plus')));
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.epStatus, 1);
    await tester.enterText(find.byKey(const ValueKey('mo-series-ep-input')), '4');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.watched, {101, 102, 103, 104});
    expect(find.text('第 2–4 集标为看过'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.epStatus, 1);
    await tester.tap(find.byKey(const ValueKey('mo-series-ep-minus')));
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.epStatus, 0);
    await tester.tap(find.byKey(const ValueKey('mo-series-rating')));
    await _settle(tester);
    await tester.tap(find.text('9').last);
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.rating, 9);
    expect((await tester.runAsync(() => tracking.record(1)))!.ratingOrigin, MoTrackOrigin.user);
  });

  testWidgets('同步那一行：连着、同步好了写「已同步到 Bangumi」；同步到过的番改回未标记先弹确认框，之后写「Bangumi 上仍是「在看」」', (tester) async {
    account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'));
    final f = (await tester.runAsync(() => tracking.setCollection(1, MoCollection.doing, origin: MoTrackOrigin.bangumi)))!;
    await tester.runAsync(() => store.db.insert('sync_state', {'follow_id': f.followId, 'target': 'bangumi', 'remote_snapshot': '{"collection":3}', 'synced_at': 1}));
    await pump(tester, files: [_file(1)]);
    expect(find.text('已同步到 Bangumi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-series-status')));
    await _settle(tester);
    await tester.tap(find.text('未标记').last);
    await _settle(tester);
    expect(find.text('改成未标记？'), findsOneWidget);
    expect(find.textContaining('仍会是「在看」'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-unmark-ok')));
    await _settle(tester);
    expect((await tester.runAsync(() => tracking.record(1)))!.collection, MoCollection.none);
    expect(find.text('Bangumi 上仍是「在看」'), findsOneWidget);
  });

  group('在另一台摩多上的集', () {
    const pc = MoSourceRef(MoSourceKind.moduo, 'pc');
    MoSubjectFile remote(int ep) => MoSubjectFile(
          source: pc,
          relPath: '番剧/Kusuriya/$ep.mkv',
          dirPath: '番剧/Kusuriya',
          name: '$ep.mkv',
          locator: '/D:/番剧/Kusuriya/$ep.mkv',
          playablePath: 'moduo://pc/D:/番剧/Kusuriya/$ep.mkv',
          size: 1 << 30,
          episodeId: 100 + ep,
          episodeNumber: ep.toDouble(),
        );
    late MoPeerSync peers;
    final played = <String>[];
    void state(MoPeerState s) => peers.debugSet([
          MoPeer(host: (id: 'h', name: '客厅电脑', baseUrl: 'http://127.0.0.1:1'), sourceId: 'pc', state: s),
        ]);
    setUp(() {
      played.clear();
      MoPeerSync.debugInstance = peers = MoPeerSync();
      moInstallConnectionNames();
      MoSeriesPage.debugPlay = played.add;
      state(MoPeerState.online);
    });
    tearDown(() {
      MoPeerSync.debugInstance = null;
      MoPeerPaths.debugClear();
      MoMediaDisplayName.connectionNameOf = null;
      MoSeriesPage.debugPlay = null;
    });
    String line(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('mo-series-files-line'))).data!;
    MoIconButton playOf(WidgetTester t, int ep) => t.widget(find.descendant(
        of: find.byKey(ValueKey('mo-series-ep-$ep')), matching: find.byWidgetPredicate((w) => w is MoIconButton && w.icon == Icons.play_arrow_rounded)));
    bool primaryOn(WidgetTester t) => t.widget<MoButton>(find.byKey(const ValueKey('mo-series-play'))).onTap != null;

    testWidgets('只在那台上：来源写它的名字，没有「打开位置」；连不上时换成提示和「重试」，那几集放不了；连上了恢复', (tester) async {
      await pump(tester, files: [remote(1), remote(2)], onOpenFolder: (_, {file}) {});
      expect(line(tester), '2 集 · 2.0 GB · 客厅电脑');
      expect(find.byTooltip(MoPeerSync.instance.peers.single.source!.address), findsOneWidget, reason: '悬停写它的地址');
      expect(find.byKey(const ValueKey('mo-series-open-folder')), findsNothing);
      expect(find.byKey(const ValueKey('mo-series-show-files')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-series-play')));
      expect(played, ['moduo://pc/D:/番剧/Kusuriya/1.mkv']);

      state(MoPeerState.offline);
      await tester.pump();
      expect(line(tester), '客厅电脑连不上，这 2 集暂时播不了');
      expect(find.byKey(const ValueKey('mo-series-peer-retry')), findsOneWidget);
      expect(primaryOn(tester), isFalse);
      expect(playOf(tester, 1).onTap, isNull);

      state(MoPeerState.badToken);
      await tester.pump();
      expect(line(tester), '客厅电脑的访问令牌不对，这 2 集暂时播不了');

      state(MoPeerState.online);
      await tester.pump();
      expect(primaryOn(tester), isTrue);
      expect(playOf(tester, 1).onTap, isNotNull);
    });

    testWidgets('两边都有：写「2 个来源」，同一集放本机的；连不上时只数那台独有的', (tester) async {
      await pump(tester, files: [remote(1), remote(2), remote(3), _file(1), _file(2)], onOpenFolder: (_, {file}) {});
      expect(line(tester), '3 集 · 5.0 GB · 2 个来源');
      expect(find.byTooltip('客厅电脑\n${r'D:\Anime'}'), findsOneWidget, reason: '一行一个，本机的写完整路径');
      expect(find.byKey(const ValueKey('mo-series-open-folder')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-series-play')));
      expect(played, [r'D:\Anime\Kusuriya\1.mkv']);
      state(MoPeerState.offline);
      await tester.pump();
      expect(line(tester), '客厅电脑连不上，有 1 集暂时播不了');
      expect(primaryOn(tester), isTrue);
      expect((playOf(tester, 2).onTap == null, playOf(tester, 3).onTap == null), (false, true));
    });

    testWidgets('只有一个本机文件夹：写「本机 · Anime」，悬停写完整路径', (tester) async {
      await pump(tester, files: [_file(1), _file(2)], onOpenFolder: (_, {file}) {});
      expect(line(tester), '2 集 · 2.0 GB · 本机 · Anime');
      expect(find.byTooltip(r'D:\Anime'), findsOneWidget);
    });

    testWidgets('那台的集本机都有：连不上也照常写', (tester) async {
      await pump(tester, files: [remote(1), _file(1), _file(2)], onOpenFolder: (_, {file}) {});
      state(MoPeerState.offline);
      await tester.pump();
      expect(line(tester), '2 集 · 3.0 GB · 2 个来源');
      expect(find.byKey(const ValueKey('mo-series-peer-retry')), findsNothing);
    });
  });

  testWidgets('资料没取到：一行原因加重试；剧集按文件名排；同步那一行写「取到资料后同步」', (tester) async {
    metaDown = true;
    await pump(tester, files: [_file(2), _file(1)], noEpisodes: true);
    expect(find.byKey(const ValueKey('mo-series-meta-failed')), findsOneWidget);
    expect(find.text('2 个文件 · 2.0 GB · 本机 · Anime'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-series-chapters')), matching: find.text('第 1 集')), findsOneWidget);
    expect(find.text('取到资料后同步'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-series-play')), findsOneWidget, reason: '能播放');
    expect(find.byKey(const ValueKey('mo-disc-credit')), findsNothing, reason: '资料没取到不放署名');
    expect(find.text('新'), findsNothing, reason: '没开始看的番不标「新」');
  });

  group('个人中心', () {
    Future<void> pumpAccount(WidgetTester tester, {Size size = const Size(1440, 1200)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: MoAccountPage(account: account, sync: sync, tracking: tracking, clock: () => now)),
      ));
      await _settle(tester);
    }

    test('观看记录的日期行：日期、星期、当天几集和看了多久', () {
      final today = DateTime(2026, 11, 16);
      expect(MoAccountText.historyDay(DateTime(2026, 11, 14), today, 1, 60000), '11 月 14 日 周六　1 集 · 1 分钟');
      expect(MoAccountText.historyDay(DateTime(2026, 11, 15), today, 3, 90 * 60000), '昨天　3 集 · 1 小时 30 分钟', reason: '今天、昨天不带星期');
      expect(MoAccountText.historyDay(today, today, 2, 2 * 3600000), '今天　2 集 · 2 小时');
    });

    testWidgets('窗口小于 1100 时右边两张卡片落到左边下面', (tester) async {
      await pumpAccount(tester, size: const Size(1440, 1200));
      final wideServices = tester.getTopLeft(find.byKey(const ValueKey('mo-account-services')));
      expect(wideServices.dx, greaterThan(900));
      await pumpAccount(tester, size: const Size(1000, 1600));
      final narrow = tester.getTopLeft(find.byKey(const ValueKey('mo-account-services')));
      expect(narrow.dx, lessThan(100));
      expect(narrow.dy, greaterThan(tester.getTopLeft(find.byKey(const ValueKey('mo-account-history'))).dy));
    });

    testWidgets('没连：本机用户、三件事、两种方式（摩多账号灰的）、已连接的服务', (tester) async {
      await pumpAccount(tester);
      expect(find.text('本机用户'), findsOneWidget);
      expect(find.text('不登录也能用，连接之后多三件事'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-account-connect')), findsOneWidget);
      expect(find.text('还没有开放'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-account-svc-connect')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-account-connect')));
      await _settle(tester);
      expect(find.text('在 Bangumi 上生成一个访问令牌'), findsOneWidget);
      final field = tester.widget<TextField>(find.byKey(const ValueKey('mo-bgm-token')));
      expect(field.obscureText, isTrue, reason: '令牌只显示圆点');
      expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    });

    testWidgets('连着：写出连上的是谁、读回了多少部和各状态各几部、待确认的；快到期时最上面一条横幅', (tester) async {
      account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng', nickname: '阿澄'), expiresAt: now.add(const Duration(days: 12)));
      await tester.runAsync(() => store.db.insert('kv', {'key': MoBangumiSync.firstSyncKey, 'value': '7'}));
      await tester.runAsync(() => store.db.insert('kv', {'key': MoBangumiSync.readBackKey, 'value': '{"3":5,"2":7,"1":2}'}));
      await tester.runAsync(() => store.db.insert('kv', {'key': MoBangumiSync.candidatesKey, 'value': '{"user":7,"items":[{"id":5,"t":"本机的番","c":1}]}'}));
      await tester.runAsync(() => sync.reload());
      await pumpAccount(tester);
      expect(find.text('阿澄'), findsOneWidget);
      expect(find.textContaining('Bangumi 已连接 · @acheng'), findsOneWidget);
      expect(find.text('从 Bangumi 读回 14 部：在看 5 · 想看 2 · 看过 7'), findsOneWidget);
      expect(find.text('1 部番 Bangumi 上没有收藏'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-account-expiring')), findsOneWidget);
      expect(find.text('Bangumi 的访问令牌 12 天后到期（11 月 27 日）'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-account-disconnect')), findsOneWidget);
    });

    testWidgets('选了「忽略」的番：个人中心能重新打开列表，忽略过的列着、默认不勾，可以重新勾上', (tester) async {
      account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng', nickname: '阿澄'), expiresAt: now.add(const Duration(days: 200)));
      await tester.runAsync(() async {
        await store.db.insert('kv', {'key': MoBangumiSync.firstSyncKey, 'value': '7'});
        await store.db.insert('kv', {'key': MoBangumiSync.candidatesKey, 'value': '{"user":7,"items":[{"id":5,"t":"本机的番","c":1,"d":1}]}'});
        await store.db.insert('follows', {'id': 'f5', 'subject_id': 5, 'title': '本机的番', 'created_at': 1, 'updated_at': 1, 'collection': 1, 'collection_origin': 'user'});
        await sync.reload();
      });
      await pumpAccount(tester);
      expect(find.byKey(const ValueKey('mo-account-candidates')), findsNothing);
      expect(find.text('1 部番不同步到 Bangumi'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-account-reopen')));
      await _settle(tester);
      expect(find.text('本机的番'), findsOneWidget);
      expect(find.text('已忽略'), findsOneWidget);
      expect(find.text('已选 0 部'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-bgm-add-5')));
      await tester.pump();
      expect(find.text('已选 1 部'), findsOneWidget);
      expect(find.text('添加 1 部'), findsOneWidget);
    });
  });
}
