import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/discover/mo_source_card.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_episode_grid.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 番剧页的版本表和选集（界面）。蜜柑用页面样本，qBittorrent 是假的。
String _f(String name) => File('test/fixtures/mikan/$name').readAsStringSync();

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  bool online = true;
  final added = <String>[];
  final failOn = <String>{};
  List<MoQbitTorrent> list = const [];
  final started = <String>[];
  @override
  MoDownloadsConnection get connection => online ? MoDownloadsConnection.connected : MoDownloadsConnection.unreachable;
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  Future<void> start(MoQbitTorrent t) async => started.add(t.hash);
  void touch() => notifyListeners();
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
  @override
  Future<String?> add({String? magnet, ({String name, List<int> bytes})? torrentFile, String? savePath, bool sequential = false, MoDownloadGuess? guess}) async {
    if (failOn.any((f) => magnet!.contains(f))) throw StateError('假的失败');
    added.add(magnet!);
    return 'h';
  }
}

class _Subs extends MoSubscriptions {
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

void main() {
  final now = DateTime(2026, 11, 14, 22);
  late _Dl dl;
  late List<String> requests;
  late Map<String, String> pages;
  late bool down;
  // 设了就一直不回，等到超时。
  late bool stuck;
  late bool expandFails;
  late DateTime clock;
  MoMemoryBangumiCache? stored;

  MoDiscoverVersions versions({Map<int, int> data = const {537738: 4061, 137722: 641}, bool Function()? enabled}) {
    final client = MockClient((r) async {
      requests.add('${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}');
      if (down) throw const SocketException('down');
      if (stuck) return Completer<http.Response>().future;
      if (r.url.path == '/Home/Search') {
        final q = r.url.queryParameters['searchstr']!;
        return http.Response.bytes(utf8.encode(q.contains('芙莉莲') ? _f('search-hits.html') : _f('search-none.html')), 200);
      }
      if (r.url.path == '/Home/ExpandEpisodeTable') {
        if (expandFails) return http.Response('', 500);
        return http.Response.bytes(utf8.encode(_f('expand-4061-382.html')), 200);
      }
      final p = pages[r.url.path];
      if (p == null) return http.Response.bytes(utf8.encode(_f('bangumi-long-3141.html')), 404);
      return http.Response.bytes(utf8.encode(p), 200);
    });
    final cache = stored ?? MoMemoryBangumiCache();
    final mikan = MoMikanClient(
        client: () => client, host: () => 'mikan.example.test', cache: cache, enabled: enabled, clock: () => clock, delay: (_) async {});
    return MoDiscoverVersions(
      client: mikan,
      matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(data), cache: cache, clock: () => now),
      downloads: dl,
      subs: _Subs(),
    );
  }

  Future<void> pump(WidgetTester tester, MoDiscoverVersions v, MoBgmCatalogItem subject, {double height = 1600, bool settle = true}) async {
    tester.view.physicalSize = Size(1440, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: MoDiscoverVersionsSection(subject: subject, versions: v, clock: () => now),
          ),
        ),
      ),
    ));
    settle ? await tester.pumpAndSettle() : await tester.pump(const Duration(seconds: 1));
  }

  setUp(() {
    dl = _Dl();
    requests = [];
    down = false;
    stuck = false;
    expandFails = false;
    clock = now;
    stored = null;
    pages = {
      '/Home/Bangumi/4061': _f('bangumi-multi-4061.html'),
      '/Home/Bangumi/3821': _f('bangumi-single-4121.html'),
      '/Home/Bangumi/641': _f('bangumi-old-641.html'),
    };
  });

  const toaru = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: '某暗部的少女共栖', eps: 12);

  /// 4128 那一页的内容，页上的条目链接换成 [toaru] 的（不然会当成对照表指错了）。
  String emptyPage() => _f('bangumi-empty-4128.html').replaceAll('bgm.tv/subject/502499', 'bgm.tv/subject/537738');

  Finder tile(String row, String key) => find.byKey(ValueKey('mo-ver-tile-$row-$key'));

  /// 一个组的第一排（[MoSourceRow.key]）。
  String rowOf(WidgetTester tester, int group, [int at = 0]) => '${(tester
      .widgetList(find.descendant(of: find.byKey(ValueKey('mo-ver-group-$group')), matching: find.byType(MoSourceRowView)))
      .elementAt(at)
      .key! as ValueKey)
      .value}'
      .substring('mo-ver-row-'.length);
  String meta(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('mo-ver-pick-meta'))).data!;

  testWidgets('版本表：一个字幕组一张卡片，来源和时间在标题右边；行里是规格标签和方块，行尾「下载 N 集」', (tester) async {
    await pump(tester, versions(), toaru);
    expect(find.text('字幕组版本'), findsOneWidget);
    expect(find.text('蜜柑计划 · 刚刚更新'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-group-382')), findsOneWidget);
    expect(find.text('喵萌奶茶屋'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^下载 \d+ 集$')), findsWidgets);
    expect(find.textContaining('更新到第'), findsNothing);
    expect(find.byKey(const ValueKey('mo-ver-pick')), findsNothing, reason: '进来没有选中的');
    expect(requests.first, '/Home/Bangumi/4061');
  });

  testWidgets('找番关着：不留空，写「找番已关闭」和「开启」，不发请求；点了就去查', (tester) async {
    SharedPreferences.setMockInitialValues({MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
    final settings = MoDiscoverSettings();
    await settings.load();
    MoDiscoverSettings.debugInstance = settings;
    addTearDown(() => MoDiscoverSettings.debugInstance = null);
    await pump(tester, versions(enabled: () => settings.enabled), toaru);
    expect(find.text('字幕组版本'), findsOneWidget);
    expect(find.text('找番已关闭，查不到片源'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-group-382')), findsNothing);
    expect(requests, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mo-ver-discover-on')));
    await tester.pumpAndSettle();
    expect(settings.enabled, isTrue);
    expect(find.text('找番已关闭，查不到片源'), findsNothing);
    expect(find.byKey(const ValueKey('mo-ver-group-382')), findsOneWidget);
    expect(requests.first, '/Home/Bangumi/4061');
  });

  testWidgets('蜜柑页上只列了一部分的组：早的几集没列出来时自己取这个组的完整列表，只取这一次', (tester) async {
    await pump(tester, versions(), toaru);
    // 样本里 382、615 两个组只列了后面几集，别的组没有漏。
    const expanded = [
      '/Home/ExpandEpisodeTable?bangumiId=4061&subtitleGroupId=382&take=65',
      '/Home/ExpandEpisodeTable?bangumiId=4061&subtitleGroupId=615&take=65',
    ];
    expect(requests.where((r) => r.contains('Expand')), expanded);
    final row = rowOf(tester, 382);
    for (var e = 1; e <= 6; e++) {
      expect(tile(row, 'ep:$e'), findsOneWidget, reason: '第 $e 集');
    }
    await tester.tap(tile(row, 'ep:6'));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.contains('Expand')), expanded);
  });

  Iterable<String> fullLists() => requests.where((r) => r.contains('Expand'));

  testWidgets('完整列表：露出来的组才取，滚到了再取下一个', (tester) async {
    // 喵萌在 326 到 588，第二个只列了一部分的组在 890 往下。
    await pump(tester, versions(), toaru, height: 400);
    expect(fullLists(), hasLength(1));
    expect(find.byKey(const ValueKey('mo-ver-group-615')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mo-ver-group-615')));
    await tester.pumpAndSettle();
    expect(fullLists(), hasLength(2));
  });

  testWidgets('完整列表没取到：都不取了，重画几次也不再试；点「刷新」才再来一次', (tester) async {
    expandFails = true;
    final v = versions();
    await pump(tester, v, toaru);
    expect(fullLists(), hasLength(1));
    // 还没取到时，比最早那条还早的集写「没找到」。
    expect(find.byTooltip('喵萌奶茶屋没找到第 1 集'), findsWidgets);
    expect(find.byTooltip('喵萌奶茶屋还没有第 1 集'), findsNothing);
    for (var i = 0; i < 5; i++) {
      // 出错以后客户端自己会冷却一阵：走过去，看的是这一页还要不要再取。
      clock = clock.add(const Duration(hours: 1));
      await pump(tester, v, toaru);
      dl.touch();
      await tester.pump(const Duration(seconds: 2));
    }
    expect(fullLists(), hasLength(1));
    expandFails = false;
    await tester.tap(find.byKey(const ValueKey('mo-ver-refresh')));
    await tester.pumpAndSettle();
    expect(fullLists(), hasLength(3), reason: '两个组都取到了');
  });

  testWidgets('完整列表存 7 天，新的一集从番剧页来；点「刷新」时满 1 天的才重取', (tester) async {
    stored = MoMemoryBangumiCache();
    Future<void> open(Duration later, {bool refresh = false}) async {
      requests.clear();
      clock = now.add(later);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, versions(), toaru);
      if (refresh) {
        requests.clear();
        await tester.tap(find.byKey(const ValueKey('mo-ver-refresh')));
        await tester.pumpAndSettle();
      }
    }

    await open(Duration.zero);
    expect(fullLists(), hasLength(2));
    await open(const Duration(days: 6));
    expect(requests, ['/Home/Bangumi/4061'], reason: '番剧页过了 30 分钟，重取；完整列表还用存着的');
    await open(const Duration(hours: 20), refresh: true);
    expect(requests, ['/Home/Bangumi/4061']);
    await open(const Duration(days: 2), refresh: true);
    expect(fullLists(), hasLength(2));
    await open(const Duration(days: 10));
    expect(fullLists(), hasLength(2));
  });

  testWidgets('点一块：下面一条写完整标题、第几集、大小、时间，「下载」只下这一条；再点一次收起；点别的一排就换过去', (tester) async {
    await pump(tester, versions(), toaru);
    final row = rowOf(tester, 382);
    await tester.tap(tile(row, 'ep:5'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-pick-title')), findsOneWidget);
    expect(meta(tester), startsWith('第 5 集 · '));
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-dl')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dl.added, hasLength(1));
    expect(dl.added.single, startsWith('https://mikan.example.test/Download/'));
    expect(find.text('已添加 1 个任务'), findsOneWidget);
    expect(meta(tester), endsWith('排队中'), reason: '加完马上写出来，不等下载器的列表');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    final other = rowOf(tester, 370);
    await tester.tap(tile(other, 'ep:4'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-pick')), findsOneWidget, reason: '一次只有一条');
    expect(find.descendant(of: find.byKey(ValueKey('mo-ver-row-$other')), matching: find.byKey(const ValueKey('mo-ver-pick'))), findsOneWidget);
    // 隔开一会儿再点（测试里的点按默认都是 0 时刻，会当成双击）。
    final at = tester.getCenter(tile(other, 'ep:4'));
    final g = await tester.createGesture(pointer: 77);
    await g.downWithCustomEvent(at, PointerDownEvent(pointer: 77, position: at, timeStamp: const Duration(seconds: 5)));
    await g.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-pick')), findsNothing);
  });

  testWidgets('行尾「下载 12 集」：不用先选，超过 10 条先确认', (tester) async {
    const old = MoBgmCatalogItem(id: 137722, name: 'x', nameCn: '老番', eps: 12);
    await pump(tester, versions(), old);
    final row = rowOf(tester, 23);
    final all = find.byKey(ValueKey('mo-ver-dl-$row'));
    await tester.ensureVisible(all);
    await tester.pumpAndSettle();
    expect(find.descendant(of: all, matching: find.text('下载 12 集')), findsOneWidget);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.text('下载 12 条？'), findsOneWidget);
    expect(find.textContaining('，保存到默认位置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-confirm-ok')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dl.added, hasLength(12));
    expect(dl.added.every((u) => u.startsWith('https://mikan.example.test/Download/')), isTrue);
    expect(find.text('已添加 12 个任务'), findsOneWidget);
    expect(all, findsNothing, reason: '没有可下的就没有这个键');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('Ctrl 点几块、Shift 点一段：「已选 3 集」「下载 3 集」；10 条以内直接加；普通点一下回到只选一块', (tester) async {
    await pump(tester, versions(), toaru);
    final row = rowOf(tester, 382);
    await tester.tap(tile(row, 'ep:2'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(tile(row, 'ep:4'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(meta(tester), startsWith('已选 3 集 · '));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(tile(row, 'ep:3'));
    await tester.tap(tile(row, 'ep:6'));
    await tester.tap(tile(row, 'ep:1'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(meta(tester), startsWith('已选 4 集 · '));
    expect(find.descendant(of: find.byKey(const ValueKey('mo-ver-pick-dl')), matching: find.text('下载 4 集')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-dl')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dl.added, hasLength(4));
    await tester.pump(const Duration(seconds: 10));
    await tester.tap(tile(row, 'ep:5'));
    await tester.pumpAndSettle();
    expect(meta(tester), startsWith('第 5 集'));
  });

  testWidgets('下载器没在运行：两处「下载」都点不了，灰字换成那一句和「重试」；方块照样能选', (tester) async {
    dl.online = false;
    await pump(tester, versions(), toaru);
    final row = rowOf(tester, 382);
    expect(tester.widget<MoButton>(find.byKey(ValueKey('mo-ver-dl-$row'))).onTap, isNull);
    await tester.tap(tile(row, 'ep:5'));
    await tester.pumpAndSettle();
    expect(find.text('下载器没有回应，无法添加'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-qbit-retry')), findsOneWidget);
    expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-ver-pick-dl'))).onTap, isNull);
    dl.online = true;
    dl.touch();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-qbit-off')), findsNothing);
    expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-ver-pick-dl'))).onTap, isNotNull);
  });

  testWidgets('添加失败：提示几个没加上，那一块还是空框，能再点', (tester) async {
    await pump(tester, versions(), toaru);
    final row = rowOf(tester, 382);
    dl.failOn.add('https://');
    await tester.tap(tile(row, 'ep:5'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-dl')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1 个任务添加失败'), findsOneWidget);
    expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-ver-pick-dl'))).onTap, isNotNull);
    await tester.pump(const Duration(days: 1, seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('就是这一条在下：写「下载中 45%」，键是「查看」；文件没了的重新下，不再加一遍', (tester) async {
    final v = versions();
    await pump(tester, v, toaru);
    final row = rowOf(tester, 382);
    String hashOf(String ep) =>
        tester.widgetList<MoSourceRowView>(find.byType(MoSourceRowView)).firstWhere((r) => r.row.key == row).row.tiles.firstWhere((t) => t.key == ep).release!.row.infoHash;
    final h5 = hashOf('ep:5'), h6 = hashOf('ep:6');
    dl.list = [
      MoQbitTorrent.fromJson(h5, const {'name': 'x', 'tags': '', 'state': 'downloading', 'progress': 0.456}),
      MoQbitTorrent.fromJson(h6, const {'name': 'x', 'tags': '', 'state': 'missingFiles', 'progress': 0, 'completion_on': 1700000000}),
    ];
    dl.touch();
    await tester.pump();
    await tester.tap(tile(row, 'ep:5'));
    await tester.pump();
    expect(meta(tester), endsWith('下载中 45%'));
    expect(find.byKey(const ValueKey('mo-ver-pick-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-pick-dl')), findsNothing);
    await tester.tap(tile(row, 'ep:6'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-dl')));
    await tester.pump();
    expect(dl.started, [h6]);
    expect(dl.added, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('方向键：没发的跳过去，下键到下一排的同一列；读屏和悬停写「第 5 集 可下」', (tester) async {
    await pump(tester, versions(), toaru);
    final first = rowOf(tester, 382);
    await tester.tap(tile(first, 'ep:2'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(meta(tester), startsWith('第 3 集'));
    expect(tester.widget<MoEpTileButton>(tile(first, 'ep:3')).hint, '第 3 集 可下');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final picked = find.ancestor(of: find.byKey(const ValueKey('mo-ver-pick')), matching: find.byType(MoSourceRowView));
    expect(tester.widget<MoSourceRowView>(picked).row.key, isNot(first));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(tester.widget<MoSourceRowView>(picked).row.key, first);
  });

  testWidgets('蜜柑上没有：给「搜索蜜柑计划」和「粘贴 RSS」；搜索对话框选一部「用这部」，记住对应，出「重新指定」', (tester) async {
    const frieren = MoBgmCatalogItem(id: 616694, name: 'Sousou no Frieren', nameCn: '葬送的芙莉莲');
    await pump(tester, versions(data: const {}), frieren);
    // 自动反查：搜「葬送的芙莉莲」命中 3141（404）和 3821（bgm 616694）→ 对上了。
    expect(find.byKey(const ValueKey('mo-ver-none')), findsNothing);
    expect(find.text('LoliHouse'), findsWidgets);
    expect(find.byKey(const ValueKey('mo-ver-repin')), findsNothing, reason: '自动对上的不出「重新指定」');

    const nothing = MoBgmCatalogItem(id: 1, name: 'nothing here', nameCn: '没有这部番');
    await pump(tester, versions(data: const {}), nothing);
    expect(find.byKey(const ValueKey('mo-ver-none')), findsOneWidget);
    expect(find.text('蜜柑计划上没有找到这部番'), findsOneWidget);
    expect(find.text('粘贴 RSS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-ver-search')));
    await tester.pumpAndSettle();
    expect(find.text('在蜜柑计划里找这部番'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-mikan-search-empty')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('mo-mikan-search-input')).last, '葬送的芙莉莲');
    await tester.tap(find.byKey(const ValueKey('mo-mikan-search-go')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-mikan-hit-3821')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mo-mikan-use')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-none')), findsNothing);
    expect(find.byKey(const ValueKey('mo-ver-repin')), findsOneWidget);
    expect(find.text('LoliHouse'), findsWidgets);
  });

  testWidgets('暂无字幕组发布：有「刷新」，站点上有了以后点一下就出来（这个结果会存 30 分钟，不用干等）', (tester) async {
    // 没有字幕组的页面（从真样本里删掉组改出来的）。4128 原样是剧场版的三条发布：现在不再丢掉（下一条测试）。
    pages['/Home/Bangumi/4061'] = emptyPage()
        .replaceAll(RegExp(r'<li class="leftbar-item">[\s\S]*?</li>'), '')
        .replaceAll(RegExp(r'<div class="subgroup-text"[\s\S]*?</table>\s*</div>'), '');
    final v = versions();
    await pump(tester, v, toaru);
    expect(find.text('蜜柑计划上暂无字幕组发布'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-refresh-empty')), findsOneWidget);

    pages['/Home/Bangumi/4061'] = _f('bangumi-multi-4061.html');
    await tester.tap(find.byKey(const ValueKey('mo-ver-refresh-empty')));
    await tester.pumpAndSettle();
    expect(find.text('蜜柑计划上暂无字幕组发布'), findsNothing);
    expect(find.text('喵萌奶茶屋'), findsWidgets);
  });

  testWidgets('没有集数的发布不再丢掉：TV 番放进最下面「其他发布」，剧场版条目直接列成版本', (tester) async {
    pages['/Home/Bangumi/4061'] = emptyPage();
    await pump(tester, versions(), toaru);
    expect(find.text('蜜柑计划上暂无字幕组发布'), findsNothing);
    expect(find.text('其他发布'), findsOneWidget);
    const movie = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: 'GROTESQQQUE', eps: 1, platform: '剧场版');
    await pump(tester, versions(), movie);
    expect(find.text('其他发布'), findsNothing);
    expect(find.text('北宇治字幕组'), findsOneWidget);
  });

  testWidgets('格式变了；连不上（没有存下来的）', (tester) async {
    pages['/Home/Bangumi/4061'] = _f('bangumi-multi-4061.html').replaceAll('leftbar-nav', 'nav2');
    await pump(tester, versions(), toaru);
    expect(find.text('蜜柑计划的页面格式变了，暂时无法读取'), findsOneWidget);
    expect(find.text('粘贴 RSS'), findsOneWidget);
    expect(find.text('重试'), findsNothing);

    down = true;
    await pump(tester, versions(), toaru);
    expect(find.text('连不上 mikan.example.test'), findsOneWidget);
    expect(find.text('可能需要代理，或更换蜜柑计划地址'), findsOneWidget);
    expect(find.text('网络设置'), findsOneWidget);
  });

  testWidgets('只开了蜜柑计划：过 10 秒写响应较慢；超时写「响应超时」，不提代理；有存下来的时横幅也这么写', (tester) async {
    stuck = true;
    stored = MoMemoryBangumiCache();
    await pump(tester, versions(), toaru, settle: false);
    expect(find.byKey(const ValueKey('mo-ver-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-slow')), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('蜜柑计划 响应较慢，仍在查找'), findsOneWidget);
    await tester.pump(const Duration(seconds: 50));
    await tester.pumpAndSettle();
    expect(find.text('mikan.example.test 响应超时'), findsOneWidget);
    expect(find.text('可重试，或更换蜜柑计划地址'), findsOneWidget);
    expect(find.textContaining('代理'), findsNothing);

    stuck = false;
    clock = clock.add(const Duration(minutes: 5));
    await tester.tap(find.byKey(const ValueKey('mo-ver-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-group-382')), findsOneWidget);
    stuck = true;
    await tester.tap(find.byKey(const ValueKey('mo-ver-refresh')));
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(find.text('mikan.example.test 响应超时，可重试，或更换蜜柑计划地址'), findsOneWidget);
  });

  testWidgets('搜索蜜柑计划：过 10 秒写响应较慢，超时写清；等着时关掉对话框就取消', (tester) async {
    final v = versions(data: const {});
    Future<void> openDialog() async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.darkTheme(), home: Scaffold(body: MoMikanSearchDialog(key: UniqueKey(), versions: v, initial: '葬送的芙莉莲'))));
      await tester.pump(const Duration(seconds: 1));
    }

    stuck = true;
    await openDialog();
    expect(find.byKey(const ValueKey('mo-mikan-search-slow')), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('蜜柑计划 响应较慢，仍在查找'), findsOneWidget);
    await tester.pump(const Duration(seconds: 50));
    expect(find.text('mikan.example.test 响应超时，可重试，或更换蜜柑计划地址'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-mikan-search-slow')), findsNothing);

    clock = clock.add(const Duration(minutes: 5));
    await openDialog();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
    expect((await v.mikanClient()).coolingUntil!.isAfter(clock), isFalse, reason: '自己关掉的不算没取到');
  });
}
