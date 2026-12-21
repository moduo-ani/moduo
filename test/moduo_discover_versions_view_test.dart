import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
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
  Set<double> library = const {};
  @override
  MoDownloadsConnection get connection => online ? MoDownloadsConnection.connected : MoDownloadsConnection.unreachable;
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId) async => library;
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId) async => (ids: const <int>{}, chapters: null);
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

  MoDiscoverVersions versions({Map<int, int> data = const {537738: 4061, 137722: 641}, bool Function()? enabled}) {
    final client = MockClient((r) async {
      requests.add('${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}');
      if (down) throw const SocketException('down');
      if (r.url.path == '/Home/Search') {
        final q = r.url.queryParameters['searchstr']!;
        return http.Response.bytes(utf8.encode(q.contains('芙莉莲') ? _f('search-hits.html') : _f('search-none.html')), 200);
      }
      if (r.url.path == '/Home/ExpandEpisodeTable') return http.Response.bytes(utf8.encode(_f('expand-4061-382.html')), 200);
      final p = pages[r.url.path];
      if (p == null) return http.Response.bytes(utf8.encode(_f('bangumi-long-3141.html')), 404);
      return http.Response.bytes(utf8.encode(p), 200);
    });
    final cache = MoMemoryBangumiCache();
    final mikan = MoMikanClient(
        client: () => client, host: () => 'mikan.example.test', cache: cache, enabled: enabled, clock: () => now, delay: (_) async {});
    return MoDiscoverVersions(
      client: mikan,
      matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(data), cache: cache, clock: () => now),
      downloads: dl,
      subs: _Subs(),
    );
  }

  Future<void> pump(WidgetTester tester, MoDiscoverVersions v, MoBgmCatalogItem subject) async {
    tester.view.physicalSize = const Size(1440, 1600);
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
    await tester.pumpAndSettle();
  }

  setUp(() {
    dl = _Dl();
    requests = [];
    down = false;
    pages = {
      '/Home/Bangumi/4061': _f('bangumi-multi-4061.html'),
      '/Home/Bangumi/3821': _f('bangumi-single-4121.html'),
      '/Home/Bangumi/641': _f('bangumi-old-641.html'),
    };
  });

  const toaru = MoBgmCatalogItem(id: 537738, name: 'x', nameCn: '某暗部的少女共栖', eps: 12);

  /// 4128 那一页的内容，页上的条目链接换成 [toaru] 的（不然会当成对照表指错了）。
  String emptyPage() => _f('bangumi-empty-4128.html').replaceAll('bgm.tv/subject/502499', 'bgm.tv/subject/537738');

  testWidgets('版本表：一个字幕组一张卡片，来源和时间在标题右边；行里有规格标签、更新到哪、「下载」', (tester) async {
    await pump(tester, versions(), toaru);
    expect(find.text('字幕组版本'), findsOneWidget);
    expect(find.text('蜜柑计划 · 刚刚更新'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-group-382')), findsOneWidget);
    expect(find.text('喵萌奶茶屋'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^更新到第 \d+ 集$|^全 12 集$')), findsWidgets);
    expect(find.text('下载'), findsWidgets);
    expect(requests, ['/Home/Bangumi/4061']);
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
    expect(requests, ['/Home/Bangumi/4061']);
  });

  testWidgets('选集：点「下载」展开；组只列了一部分时先去取这个组的完整列表', (tester) async {
    await pump(tester, versions(), toaru);
    final group = find.byKey(const ValueKey('mo-ver-group-382'));
    final dlButton = find.descendant(of: group, matching: find.text('下载')).first;
    await tester.tap(dlButton);
    await tester.pumpAndSettle();
    expect(requests.last, '/Home/ExpandEpisodeTable?bangumiId=4061&subtitleGroupId=382&take=65');
    expect(find.byKey(const ValueKey('mo-ver-eps')), findsOneWidget);
    // 番剧页上这一行 5 集，完整列表里 6 集。
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-ver-eps-summary'))).data, '6 条');
    expect(find.text('下载选中的'), findsOneWidget, reason: '一条没选时主按钮禁用');
    await tester.tap(dlButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-ver-eps')), findsNothing, reason: '再点收起');
  });

  testWidgets('出齐了写「全 12 集」；选中未下载的、超过 10 条先确认；加完写「qBittorrent 里已有」，选集不收起', (tester) async {
    const old = MoBgmCatalogItem(id: 137722, name: 'x', nameCn: '老番', eps: 12);
    await pump(tester, versions(), old);
    final group = find.byKey(const ValueKey('mo-ver-group-23'));
    expect(find.descendant(of: group, matching: find.text('全 12 集')), findsOneWidget);
    await tester.tap(find.descendant(of: group, matching: find.text('下载')).first);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('mo-ver-eps-summary'))).data, '12 条');
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-new')));
    await tester.pump();
    const picked = 12;
    expect(find.text('下载选中的 $picked 条'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-ver-download')));
    await tester.pumpAndSettle();
    expect(find.text('下载 $picked 条？'), findsOneWidget);
    expect(find.textContaining('，保存到默认位置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-confirm-ok')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dl.added, hasLength(picked));
    expect(dl.added.every((u) => u.startsWith('https://mikan.example.test/Download/')), isTrue);
    expect(find.text('下载里已有'), findsWidgets);
    expect(find.text('已添加 $picked 个任务'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-eps')), findsOneWidget, reason: '选集不收起');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('10 条以内直接加，不弹确认；qBittorrent 没连上时上面一行换成黄点', (tester) async {
    await pump(tester, versions(), toaru);
    final firstRow = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-dl-')).first;
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    final eps = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-ep-'));
    final keys = [for (final e in eps.evaluate().take(2)) '${(e.widget.key as ValueKey).value}'.substring('mo-ver-ep-'.length)];
    await tester.tap(eps.at(0));
    await tester.tap(eps.at(1));
    await tester.pump();
    expect(find.text('下载选中的 2 条'), findsOneWidget);
    expect(find.textContaining('已选 2 条'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-ver-download')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('下载 2 条？'), findsNothing);
    expect(dl.added, hasLength(2));
    expect(find.byKey(ValueKey('mo-ver-st-${keys[0]}')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(ValueKey('mo-ver-st-${keys[0]}'))).data, '下载里已有');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    dl.online = false;
    await tester.tap(eps.at(2));
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-ver-qbit-off')), findsOneWidget);
    // 真连不上：「连不上 qBittorrent，无法添加」加「重试」（没在运行、没找到程序另有两种写法）。
    expect(find.text('下载器没有回应，无法添加'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-ver-qbit-retry')), findsOneWidget);
    expect(find.text('去下载页'), findsNothing);
    expect(find.text('下载选中的 1 条'), findsOneWidget, reason: '勾选照常能用');
  });

  testWidgets('添加失败：那几行黄字「添加失败」，还能再勾', (tester) async {
    await pump(tester, versions(), toaru);
    final firstRow = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-dl-')).first;
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    dl.failOn.add('https://');
    final ep = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-ep-')).first;
    final hash = '${(ep.evaluate().first.widget.key as ValueKey).value}'.substring('mo-ver-ep-'.length);
    await tester.tap(ep);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mo-ver-download')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<Text>(find.byKey(ValueKey('mo-ver-st-$hash'))).data, '添加失败');
    expect(find.text('1 个任务添加失败'), findsOneWidget);
    expect(find.text('下载选中的 1 条'), findsOneWidget, reason: '加失败的还勾着，能再试');
    await tester.pump(const Duration(days: 1, seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('本机状态：媒体库已有；qBittorrent 里有同一个种子的那一行不能勾', (tester) async {
    await pump(tester, versions(), toaru);
    final firstRow = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-dl-')).first;
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    final eps = find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-ver-ep-'));
    final hashes = [for (final e in eps.evaluate().take(2)) '${(e.widget.key as ValueKey).value}'.substring('mo-ver-ep-'.length)];
    // 收起再展开，重新读本机状态。
    dl.list = [MoQbitTorrent.fromJson(hashes[1], const {'name': 'x', 'tags': ''})];
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(ValueKey('mo-ver-st-${hashes[1]}'))).data, '下载里已有');
    await tester.tap(find.byKey(ValueKey('mo-ver-ep-${hashes[1]}')));
    await tester.pump();
    expect(find.text('下载选中的'), findsOneWidget, reason: '同一个种子不能勾');
    await tester.tap(find.byKey(const ValueKey('mo-ver-pick-new')));
    await tester.pump();
    expect(find.text('下载选中的 1 条'), findsNothing);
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
}
