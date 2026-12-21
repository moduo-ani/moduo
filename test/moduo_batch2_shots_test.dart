import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_series_page.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'moduo_shot_dir.dart';

/// 番剧详情和个人中心的离线截图（显示器休眠时 PrintWindow 截不到实机，用真字体在测试里画）。平时跳过：
/// `MODUO_SHOTS_DIR=<目录>` 时把几种状态存成 png，用来检查界面。数据都是编的。
const _fonts = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
  'Microsoft YaHei': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

Future<void> _loadFonts() async {
  for (final e in _fonts.entries) {
    final l = FontLoader(e.key);
    for (final p in e.value) {
      l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await l.load();
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final rel in ['artifacts/material_fonts/materialicons-regular.otf', 'bin/cache/artifacts/material_fonts/materialicons-regular.otf']) {
      final f = File('${dir.path}/$rel');
      if (f.existsSync()) {
        await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
        return;
      }
    }
    dir = dir.parent;
  }
}

Map<String, Object?> _subject() => {
      'id': 1,
      'name': '星屑ポストオフィス',
      'name_cn': '星屑邮局',
      'date': '2026-10-04',
      'platform': 'TV',
      'eps': 12,
      'air_weekday': 6,
      'rating': {'score': 7.8, 'total': 10},
      'tags': [{'name': '原创'}, {'name': '日常'}, {'name': '奇幻'}],
      'summary': '开在流星坠落点旁边的小邮局，只收寄不出去的信。新来的分拣员发现，每一封信都会在某个夜里自己找到收件人。',
    };

class _Dl extends MoDownloads {
  _Dl(this.list, {this.online = false}) : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  final bool online;
  @override
  MoDownloadsConnection get connection => online ? MoDownloadsConnection.connected : super.connection;
  final List<MoQbitTorrent> list;
  @override
  List<MoQbitTorrent> get torrents => list;
}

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

/// 给定几个组的版本表。
class _Versions extends MoDiscoverVersions {
  _Versions(this.list, List<MoQbitTorrent> tasks) : super(downloads: _Dl(tasks, online: true), subs: _Subs(const []));
  final List<MoMikanGroup> list;
  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) async =>
      MoSiteVersionsResult(site, MoSiteVersionsState.off);
  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) async =>
      MoVersionsResult(MoVersionsState.ok, mikanId: 9, groups: moBuildVersions(MoMikanBangumi(id: 9, title: 'x', groups: list)), fetchedAt: DateTime.now());

  /// 这个组第一排的规格键（拼方块的键用）。
  String sigOf(int group) => moBuildVersions(MoMikanBangumi(id: 9, title: 'x', groups: list)).firstWhere((g) => g.id == group).rows.first.sig.key;
}

const _names = ['寄往昨天的信', '没有地址的包裹', '雨天不投递', '夜班分拣员', '退回的明信片', '邮戳上的星图', '第二个邮筒', '迟到三年的回信', '流星季的加班', '收件人不在', '最后一班邮车', '星屑邮局'];
List<MoBgmEpisode> _eps() => [
      for (var i = 1; i <= 12; i++)
        MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: _names[i - 1], airdate: DateTime(2026, 10, 4).add(Duration(days: 7 * (i - 1))).toIso8601String().substring(0, 10)),
    ];

MoSubjectFile _file(int ep) => MoSubjectFile(
      source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'),
      relPath: 'x/$ep.mkv',
      dirPath: 'x',
      name: '$ep.mkv',
      locator: 'D:\\Anime\\x\\$ep.mkv',
      playablePath: 'D:\\Anime\\x\\$ep.mkv',
      size: 1600 << 20,
      episodeId: 100 + ep,
      episodeNumber: ep.toDouble(),
    );

void main() {
  sqfliteFfiInit();
  final out = moShotDir('MODUO_SHOTS_DIR');
  final now = DateTime(2026, 11, 15, 20);
  late MoFeedStore store;
  late MoTracking tracking;
  late MoBangumiAccount account;
  late MoBangumiSync sync;
  final key = GlobalKey();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => _eps(), subjectOf: (_) async => null);
    account = MoBangumiAccount(
        clock: () => now,
        secrets: MoSecretStore.memory(),
        client: MoBangumiUserClient(client: () => MockClient((_) async => http.Response('', 500)), userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}));
    sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
  });
  tearDown(() async {
    sync.dispose();
    await store.db.close();
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> shot(WidgetTester t, String name) async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 1);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File('$out/$name.png').writeAsBytesSync(bytes!);
  }

  Future<void> host(WidgetTester t, Widget child, {bool light = false, Size size = const Size(1184, 860)}) async {
    await t.runAsync(_loadFonts);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
        home: Builder(builder: (context) => Scaffold(backgroundColor: context.mo.surfaceCanvas, body: child)),
      ),
    ));
    await settle(t);
  }

  MoDiscover discover({bool down = false, List<MoSubscription> subs = const [], MoDownloads? downloads}) => MoDiscover(
        repository: () async => MoBangumiRepository(
          MoBangumiClient(
            httpClient: MockClient((r) async {
              if (down) throw http.ClientException('down');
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

  Widget series({List<MoSubjectFile> files = const [], List<WatchHistoryItem> history = const [], bool down = false, List<MoSubscription> subs = const [], String back = '本季新番'}) => MoSeriesPage(
        item: const MoBgmCatalogItem(id: 1, name: '星屑ポストオフィス', nameCn: '星屑邮局'),
        discover: discover(down: down, subs: subs),
        posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
        onBack: () {},
        backLabel: back,
        versions: _NoVersions(),
        tracking: tracking,
        sync: sync,
        account: account,
        filesOf: (_) async => files,
        historyOf: () async => history,
        episodesOf: (_) async => down ? null : _eps(),
        clock: () => now,
      );

  final skip = out == null; // 要 MODUO_SHOTS_DIR

  MoSubscription sub() {
    final t = DateTime(2026, 11, 1);
    return MoSubscription(
      follow: MoFollow(id: 'f', subjectId: 1, title: '星屑邮局', createdAt: t, updatedAt: t),
      rule: MoRule(id: 'r', followId: 'f', groups: const ['晨星字幕组'], resolutions: const ['1080p'], subtitleLangs: const ['简体内嵌'], auto: true, createdAt: t, updatedAt: t),
    );
  }

  testWidgets('详情-本机有文件', (t) async {
    account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'));
    final s = (await t.runAsync(() => tracking.setCollection(1, MoCollection.doing, origin: MoTrackOrigin.bangumi)))!;
    await t.runAsync(() => tracking.setEpStatus(1, 7, origin: MoTrackOrigin.bangumi, episodes: _eps()));
    await t.runAsync(() => tracking.setRating(1, 8, origin: MoTrackOrigin.bangumi));
    await t.runAsync(() => store.db.insert('sync_state', {'follow_id': s.followId, 'target': 'bangumi', 'remote_snapshot': '{"collection":3}', 'synced_at': 1}));
    await host(t, series(files: [for (var i = 1; i <= 9; i++) _file(i)], subs: [sub()], history: [
      WatchHistoryItem(filePath: r'D:\Anime\x\8.mkv', animeName: 'x', watchProgress: 0.53, lastPosition: 767000, duration: 1440000, lastWatchTime: now),
    ]), size: const Size(1184, 1180));
    await shot(t, '详情-本机有文件');
  }, skip: skip);

  // ------------------------------------------------------------------ 「剧集」的方块
  List<MoBgmEpisode> named(int n, {int base = 2000, String Function(int i)? air}) => [
        for (var i = 1; i <= n; i++)
          MoBgmEpisode(id: base + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: i == 3 ? '迟到十年的回信' : '第 $i 封信', airdate: air?.call(i) ?? '2020-01-01'),
      ];
  MoSubjectFile ownFile(int ep, {MoSourceRef source = const MoSourceRef(MoSourceKind.local, r'D:\Anime'), String dir = '星屑邮局', String? name, int size = 1503238553}) {
    final file = name ?? '[晨星字幕组] 星屑邮局 - ${ep.toString().padLeft(2, '0')} [1080p][简繁外挂].mkv';
    return MoSubjectFile(
        source: source,
        relPath: '$dir/$file',
        dirPath: dir,
        name: file,
        locator: 'D:\\Anime\\$dir\\$file',
        playablePath: '${source.key}/$dir/$file',
        size: size,
        episodeId: 2000 + ep,
        episodeNumber: ep.toDouble());
  }

  MoQbitTorrent task(int ep, {String state = 'downloading', double progress = 0.45}) => MoQbitTorrent.fromJson('t$ep', {
        'name': '[晨星字幕组] 星屑邮局 - ${ep.toString().padLeft(2, '0')} [1080p]',
        'state': state,
        'progress': progress,
        'size': 1 << 30,
        'tags': 'moduo,bgm:1,ep:$ep',
      });
  WatchHistoryItem half(MoSubjectFile f) => WatchHistoryItem(
      filePath: f.playablePath, animeName: 'x', watchProgress: 0.52, lastPosition: 750000, duration: 1440000, lastWatchTime: now);
  const nas = MoSourceRef(MoSourceKind.webdav, '1', label: '客厅 NAS', address: 'http://127.0.0.1:9/dav');

  Future<void> tiles(WidgetTester t, String name,
      {required List<MoBgmEpisode> eps, required List<MoSubjectFile> files, List<MoQbitTorrent> tasks = const [], MoSubjectFile? playing, int watched = 0,
      bool chapters = false, Size size = const Size(1136, 1100), MoDiscoverVersions? versions, List<MoSubscription> subs = const [], int eps0 = 12, String? pick}) async {
    MoSeriesPage.debugChaptersOpen = chapters;
    addTearDown(() => MoSeriesPage.debugChaptersOpen = null);
    await t.runAsync(() => tracking.setCollection(1, MoCollection.doing));
    if (watched > 0) await t.runAsync(() => tracking.setEpStatus(1, watched, episodes: eps));
    await host(
        t,
        MoSeriesPage(
          item: MoBgmCatalogItem(id: 1, name: '星屑ポストオフィス', nameCn: '星屑邮局', eps: eps0),
          discover: discover(subs: subs, downloads: _Dl(tasks)),
          posters: MoDiscoverPosters(dir: () async => Directory.systemTemp, enabled: () => false),
          versions: versions ?? _NoVersions(),
          tracking: tracking,
          sync: sync,
          account: account,
          filesOf: (_) async => files,
          historyOf: () async => [if (playing != null) half(playing)],
          episodesOf: (_) async => eps,
          clock: () => now,
        ),
        size: size);
    if (versions != null) {
      await t.tap(find.byKey(const ValueKey('mo-series-tab-sources')));
      await settle(t);
      if (pick != null) {
        await t.tap(find.byKey(ValueKey(pick)));
        await settle(t);
      }
    }
    await shot(t, name);
  }

  String weekly(int i) {
    final d = DateTime(2026, 10, 3 + 7 * (i - 1));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  for (final chapters in [false, true]) {
    testWidgets('剧集-放送期间${chapters ? '-章节展开' : ''}', (t) async {
      final files = [for (var i = 1; i <= 4; i++) ownFile(i)];
      await tiles(t, '剧集-放送期间${chapters ? '-章节展开' : ''}',
          eps: named(13, air: weekly),
          files: files,
          watched: 2,
          playing: files[2],
          chapters: chapters,
          size: Size(1136, chapters ? 1400 : 1100),
          tasks: [task(6, state: 'error', progress: 0.1), task(7)]);
    }, skip: skip);
  }

  testWidgets('剧集-148集', (t) async {
    final files = [for (var i = 1; i <= 146; i++) if (i != 58) ownFile(i)];
    await tiles(t, '剧集-148集', eps: named(148), files: files, watched: 119, playing: files[118], tasks: [task(147)]);
  }, skip: skip);

  testWidgets('剧集-1150集', (t) async {
    final files = [for (var i = 1; i <= 1149; i++) if (i != 300) ownFile(i, source: nas, dir: '番剧/星屑邮局')];
    await tiles(t, '剧集-1150集', eps: named(1150, air: (i) => i < 1150 ? '2010-01-01' : '2026-11-28'), files: files, watched: 1145, playing: files[1144]);
  }, skip: skip);

  testWidgets('剧集-两个文件', (t) async {
    final a = ownFile(4);
    await tiles(t, '剧集-两个文件',
        eps: named(13, air: weekly),
        files: [a, ownFile(4, source: nas, dir: '番剧/星屑邮局', name: '[纸鸢字幕社&晨星字幕组] Hoshikuzu Yuubinkyoku ~Nagareboshi no Ochiru Machi de~ - 04 (BDRip 1920x1080 HEVC-10bit FLACx2 ASSx2) [CHS&CHT&JPN].mkv')],
        watched: 3);
  }, skip: skip);

  // ------------------------------------------------------------------ 「片源」的方块
  MoMikanRow release(String group, String ep, String spec, {int size = 552 << 20}) {
    final title = '[$group] 星屑邮局 / Hoshikuzu Yuubinkyoku - $ep $spec';
    return MoMikanRow(title: title, infoHash: title.hashCode.toRadixString(16).padLeft(40, '0'), magnet: 'magnet:?', size: size, published: DateTime(2026, 11, 1, 0, 12));
  }

  List<MoMikanRow> releases(String group, Iterable<int> eps, String spec) => [for (final e in eps) release(group, e.toString().padLeft(2, '0'), spec)];
  MoQbitTorrent own(MoMikanRow r, int ep, String state, double progress) => MoQbitTorrent.fromJson(
      r.infoHash, {'name': r.title, 'state': state, 'progress': progress, 'dlspeed': state == 'downloading' ? 1 << 20 : 0, 'size': 1 << 30, 'tags': 'moduo,bgm:1,ep:$ep'});

  testWidgets('片源-放送期间', (t) async {
    const a = '[1080p][简繁外挂]', b = '[1080p][简体内嵌].mp4';
    final morning = releases('晨星字幕组', [1, 2, 3, 4, 6, 7, 8], a);
    final ver = _Versions([
      MoMikanGroup(id: 1, name: '晨星字幕组', rows: morning),
      MoMikanGroup(id: 2, name: '纸鸢字幕社', rows: [
        ...releases('纸鸢字幕社', [1, 2, 3, 4, 5, 6, 7, 8], b),
        release('纸鸢字幕社', '01-06', '[1080p][简体内嵌][合集]', size: 3 << 30),
        ...releases('纸鸢字幕社', [1, 2, 3, 4, 5, 6, 7], '[720p][简体内嵌].mp4'),
      ]),
      MoMikanGroup(id: 3, name: 'Lumen-Raws', rows: releases('Lumen-Raws', [1, 2, 3, 4, 6, 7], '[1080p][HEVC]')),
    ], [own(morning[4], 6, 'error', 0.1), own(morning[5], 7, 'downloading', 0.45), own(morning[6], 8, 'queuedDL', 0)]);
    final files = [for (var i = 1; i <= 4; i++) ownFile(i)];
    await tiles(t, '片源-放送期间',
        eps: named(13, air: weekly), files: files, watched: 2, playing: files[2], tasks: ver.downloads.torrents, versions: ver, size: const Size(1136, 1000), eps0: 13,
        pick: 'mo-ver-tile-2||1080p|${ver.sigOf(2)}-ep:5');
  }, skip: skip);

  testWidgets('片源-1150集', (t) async {
    final ver = _Versions([
      MoMikanGroup(id: 3, name: 'Lumen-Raws', rows: [
        ...releases('Lumen-Raws', [for (var i = 1085; i <= 1149; i++) i], '[1080p][HEVC]'),
        release('Lumen-Raws', '1-1000', '[1080p][HEVC][合集]'),
        release('Lumen-Raws', '1001-1100', '[1080p][HEVC][合集]'),
      ]),
      MoMikanGroup(id: 2, name: '纸鸢字幕社', rows: [
        ...releases('纸鸢字幕社', [for (var i = 1120; i <= 1150; i++) i], '[1080p][简体内嵌].mp4'),
        ...releases('纸鸢字幕社', [for (var i = 1120; i <= 1148; i++) i], '[720p][简体内嵌].mp4'),
      ]),
      MoMikanGroup(id: 1, name: '晨星字幕组', rows: releases('晨星字幕组', [for (var i = 1137; i <= 1150; i++) i], '[1080p][简繁外挂]')),
    ], const []);
    final files = [for (var i = 1; i <= 1149; i++) ownFile(i)];
    await tiles(t, '片源-1150集', eps: named(1150, air: (i) => i < 1150 ? '2010-01-01' : '2026-11-10'), files: files, watched: 1145, playing: files[1145], versions: ver, eps0: 1150);
  }, skip: skip);

  testWidgets('详情-只在追-没连账号', (t) async {
    await host(t, series(), size: const Size(1184, 1180));
    await shot(t, '详情-只在追-没连账号');
  }, skip: skip);

  testWidgets('详情-资料没取到', (t) async {
    await host(t, series(files: [for (var i = 1; i <= 6; i++) _file(i)], down: true), size: const Size(1184, 860));
    await shot(t, '详情-资料没取到');
  }, skip: skip);

  testWidgets('详情-浅色', (t) async {
    await host(t, series(files: [for (var i = 1; i <= 9; i++) _file(i)], subs: [sub()]), light: true, size: const Size(1184, 1180));
    await shot(t, '详情-浅色');
  }, skip: skip);

  testWidgets('详情-窄窗口', (t) async {
    await host(t, series(files: [for (var i = 1; i <= 4; i++) _file(i)], subs: [sub()]), size: const Size(824, 1180));
    await shot(t, '详情-窄窗口');
  }, skip: skip);

  testWidgets('详情-改成未标记确认框', (t) async {
    account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'));
    final s = (await t.runAsync(() => tracking.setCollection(1, MoCollection.doing, origin: MoTrackOrigin.bangumi)))!;
    await t.runAsync(() => store.db.insert('sync_state', {'follow_id': s.followId, 'target': 'bangumi', 'remote_snapshot': '{"collection":3}', 'synced_at': 1}));
    await host(t, series(files: [_file(1)]));
    await t.tap(find.byKey(const ValueKey('mo-series-status')));
    await settle(t);
    await t.tap(find.text('未标记').last);
    await settle(t);
    await shot(t, '详情-改成未标记确认框');
  }, skip: skip);

  testWidgets('个人中心-没连', (t) async {
    await host(t, MoAccountPage(account: account, sync: sync, tracking: tracking, clock: () => now), size: const Size(1184, 1000));
    await shot(t, '个人中心-没连');
  }, skip: skip);

  testWidgets('个人中心-连接对话框', (t) async {
    await host(t, MoAccountPage(account: account, sync: sync, tracking: tracking, clock: () => now), size: const Size(1184, 860));
    await t.tap(find.byKey(const ValueKey('mo-account-connect')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('mo-bgm-token')), 'abcdefghijklmnopqrstuvwxyz0123456789');
    await settle(t);
    await shot(t, '个人中心-连接对话框');
  }, skip: skip);

  testWidgets('个人中心-连着-快到期', (t) async {
    account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng', nickname: '阿澄'), expiresAt: now.add(const Duration(days: 12)));
    await t.runAsync(() async {
      await store.db.insert('kv', {'key': MoBangumiSync.firstSyncKey, 'value': '7'});
      await store.db.insert('kv', {'key': MoBangumiSync.readBackKey, 'value': '{"3":5,"2":7,"1":4,"4":1,"5":1}'});
      await store.db.insert('kv', {'key': MoBangumiSync.candidatesKey, 'value': '{"user":7,"items":[{"id":5,"t":"本机的番","c":1},{"id":6,"t":"另一部","c":3}]}'});
      await store.db.insert('kv', {'key': MoBangumiSync.lastSyncKey, 'value': '${now.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch}'});
      await sync.reload();
    });
    await host(t, MoAccountPage(account: account, sync: sync, tracking: tracking, clock: () => now), size: const Size(1184, 1000));
    await shot(t, '个人中心-连着-快到期');
  }, skip: skip);
}
