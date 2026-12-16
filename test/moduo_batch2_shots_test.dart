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
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_posters.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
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

class _Subs extends MoSubscriptions {
  _Subs(this._list);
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
  final out = Platform.environment['MODUO_SHOTS_DIR'];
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

  MoDiscover discover({bool down = false, List<MoSubscription> subs = const []}) => MoDiscover(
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
        subs: _Subs(subs),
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
