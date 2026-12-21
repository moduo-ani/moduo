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
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'moduo_canvas.dart';

/// 截图集：番剧页版本这一块的五种状态和设置 › 网络 › 版本来源。平时跳过，
/// `MODUO_CANVAS_DIR` 设了才画。编号 D-81 起、F-75。
/// 版本这一块是单独渲染的（宽 1440 的页面里左右各留 32），不带外框。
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

String _mk(String name) => File('test/fixtures/mikan/$name').readAsStringSync();
String _st(String name) => File('test/fixtures/sites/$name').readAsStringSync();

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => const [];
  @override
  Future<Set<double>> libraryEpisodesOf(int subjectId, {bool peers = false}) async => const {};
  @override
  Future<({Set<int> ids, List<MoBgmEpisode>? chapters})> libraryChaptersOf(int subjectId, {bool peers = false}) async => (ids: const <int>{}, chapters: null);
}

class _Subs extends MoSubscriptions {
  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => const [];
}

class _NoFeeds extends MoFeeds {
  _NoFeeds() : super(secrets: MoSecretStore.memory());
  @override
  bool get loaded => true;
  @override
  List<MoFeedView> get feeds => const [];
  @override
  Future<void> load() async {}
}

/// 花园的样本加两条没有集数的发布（「其他发布」里有东西）。
String _dmhyWithPacks() {
  const extra = '<item><title><![CDATA[[LoliHouse] 某暗部的少女共栖 / Toaru Anbu no Item Vol.1 [BDRip 1080p HEVC-10bit FLAC]]]></title>'
      '<link>http://share.dmhy.org/topics/view/1.html</link><pubDate>Sun, 22 Nov 2026 21:30:00 +0800</pubDate>'
      '<enclosure url="magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&amp;dn=" length="1" type="application/x-bittorrent" />'
      '<category><![CDATA[動畫]]></category></item>'
      '<item><title><![CDATA[[绿茶字幕组] 某暗部的少女共栖 / Toaru Anbu no Item [01-24 全集][WebRip][1080p][简日内嵌]]]></title>'
      '<link>http://share.dmhy.org/topics/view/2.html</link><pubDate>Fri, 20 Nov 2026 23:40:00 +0800</pubDate>'
      '<enclosure url="magnet:?xt=urn:btih:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB&amp;dn=" length="1" type="application/x-bittorrent" />'
      '<category><![CDATA[季度全集]]></category></item>';
  return _st('dmhy-rss-search.xml').replaceFirst('<item>', '$extra<item>');
}

void main() {
  final now = DateTime(2026, 11, 24, 12);
  setUpAll(() async {
    moSiteFilterInline = true;
    if (!moCanvasSkip) await _loadFonts();
  });
  tearDownAll(() => moSiteFilterInline = false);

  const toaru = MoBgmCatalogItem(id: 537738, name: 'とある暗部の少女共棲', nameCn: '某暗部的少女共栖', eps: 12);

  MoDiscoverVersions versions({
    bool mikanOn = true,
    bool mikanDown = false,
    String? dmhy,
    bool dmhyDown = false,
    String? acg,
    bool acgDown = false,
    Duration sitesDelay = Duration.zero,
  }) {
    final cache = MoMemoryBangumiCache();
    final mikanHttp = MockClient((r) async {
      if (mikanDown) throw const SocketException('down');
      if (r.url.path == '/Home/Bangumi/4061' && mikanOn) return http.Response.bytes(utf8.encode(_mk('bangumi-multi-4061.html')), 200);
      if (r.url.path == '/Home/Search') return http.Response.bytes(utf8.encode(_mk('search-none.html')), 200);
      return http.Response.bytes(utf8.encode(_mk('bangumi-long-3141.html')), 404);
    });
    final mikan = MoMikanClient(client: () => mikanHttp, host: () => 'mikan.test', cache: cache, clock: () => now, delay: (_) async {});
    MoSiteClient site(MoReleaseSite s, String? body, bool down) => MoSiteClient(s,
        client: () => MockClient((_) async {
              if (sitesDelay > Duration.zero) await Future<void>.delayed(sitesDelay);
              if (down) throw const SocketException('down');
              return http.Response.bytes(utf8.encode(body ?? _st('dmhy-rss-none.xml')), 200);
            }),
        host: () => '${s.id}.test',
        cache: cache,
        clock: () => now,
        delay: (_) async {});
    return MoDiscoverVersions(
      client: mikan,
      matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(mikanOn ? const {537738: 4061} : const {}), cache: cache, clock: () => now),
      downloads: _Dl(),
      subs: _Subs(),
      siteClients: {MoReleaseSite.dmhy: site(MoReleaseSite.dmhy, dmhy, dmhyDown), MoReleaseSite.acgrip: site(MoReleaseSite.acgrip, acg, acgDown)},
    );
  }

  Future<void> shot(WidgetTester t, String id, String state, String note, Widget child, {double height = 1400, bool settle = true}) async {
    t.view.physicalSize = Size(1440, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: key,
        child: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.fromLTRB(32, 24, 32, 32), child: child))),
      ),
    ));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    await moCanvasShot(t, key, id: id, page: id.startsWith('F') ? '设置 · 网络' : '番剧详情 · 片源', state: state, note: note, test: '截图集 $state');
    if (!settle) {
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    }
  }

  Widget section(MoDiscoverVersions v) => MoDiscoverVersionsSection(subject: toaru, versions: v, clock: () => now);

  testWidgets('截图集 版本 · 三个站都取到（含其他发布、ACG.RIP 更早的发布）', (t) async {
    await shot(t, 'D-81', '版本 · 三个站都取到', '含其他发布、ACG.RIP 更早的发布',
        section(versions(dmhy: _dmhyWithPacks(), acg: _st('acgrip-rss-search.xml'))), height: 2200);
  }, skip: moCanvasSkip);

  testWidgets('截图集 版本 · 两个站还在取', (t) async {
    await shot(t, 'D-82', '版本 · 两个站还在取', '蜜柑计划先到',
        section(versions(dmhy: _st('dmhy-rss-search.xml'), acg: _st('acgrip-rss-search.xml'), sitesDelay: const Duration(seconds: 3))),
        settle: false);
  }, skip: moCanvasSkip);

  testWidgets('截图集 版本 · 一个站连不上、一个没找到', (t) async {
    await shot(t, 'D-83', '版本 · 一个站连不上、一个没找到', '', section(versions(dmhyDown: true)));
  }, skip: moCanvasSkip);

  testWidgets('截图集 版本 · 都连不上', (t) async {
    await shot(t, 'D-84', '版本 · 都连不上', '', section(versions(mikanDown: true, dmhyDown: true, acgDown: true)), height: 700);
  }, skip: moCanvasSkip);

  testWidgets('截图集 版本 · 都没找到', (t) async {
    await shot(t, 'D-85', '版本 · 都没找到', '', section(versions(mikanOn: false)), height: 700);
  }, skip: moCanvasSkip);

  testWidgets('截图集 设置 · 网络 · 版本来源', (t) async {
    SharedPreferences.setMockInitialValues({'moduo_discover_network': true});
    final n = MoNet(
        secrets: MoSecretStore.memory(),
        readSystemRegistry: () async => '',
        moduo: MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: false));
    await shot(t, 'F-75', '设置 · 网络 · 版本来源', '只画网络页内容区',
        SizedBox(width: 760, child: MoNetSections(net: n, feeds: _NoFeeds(), probe: MoNetProbe(net: n))), height: 1700);
  }, skip: moCanvasSkip);
}
