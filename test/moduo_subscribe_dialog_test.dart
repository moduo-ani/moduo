import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_releases.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_versions.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_dialog.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscribe_groups.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart' show MoCheckBox;
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'moduo_dialog_fit.dart';
import 'moduo_shot_dir.dart';

/// 订阅框：字幕组一列、规格一份、已出几集、停了以后怎么接着下。片源和订阅都在内存里，不联网、不开数据库。
/// 设 `MODUO_SHOTS_DIR` 时把几个状态存成图。
final _shotsDir = moShotDir('MODUO_SHOTS_DIR');

Future<void> _loadFonts() async {
  for (final (name, files) in [
    ('Segoe UI', ['segoeui.ttf', 'segoeuib.ttf']),
    ('Microsoft YaHei UI', ['msyh.ttc', 'msyhbd.ttc']),
  ]) {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File('C:\\Windows\\Fonts\\$f').readAsBytesSync())));
    }
    await l.load();
  }
  for (var dir = File(Platform.resolvedExecutable).parent; dir.path != dir.parent.path; dir = dir.parent) {
    final f = File('${dir.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
    return;
  }
}

const int _gb = 1 << 30;
final _now = DateTime(2026, 12, 18);
const _subject = MoBgmCatalogItem(id: 1, name: 'Yoru no Tomoshibi', nameCn: '夜色灯塔', eps: 12, date: '2026-10-09');
const _mikanId = 4001;

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  int? free;
  @override
  MoQbitServerState get server => MoQbitServerState(freeSpace: free);
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => const [];
  @override
  Future<String> defaultSavePath() async => r'D:\Anime';
  @override
  Future<MoBgmSubject?> cachedSubject(int id) async => null;
  @override
  Future<({String state, MoSourceRef? source, String relPath})> saveTargetOf(String qbitPath) async =>
      (state: 'inScope', source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'), relPath: '');
}

class _Feeds extends MoFeeds {
  _Feeds() : super(secrets: MoSecretStore.memory());
  final List<MoFeed> all = [];
  final Set<String> gone = {};
  final Map<String, List<MoFeedItem>> items = {};

  MoFeed put(String id, {String origin = 'mikan', String? siteKey, String name = '', List<String> titles = const []}) {
    final f = MoFeed(
        id: id, label: siteKey == null ? name : '', host: 'feed.example.test', secretKey: 'k-$id',
        origin: siteKey == null ? 'pasted' : origin, siteKey: siteKey, siteName: name, createdAt: _now, updatedAt: _now);
    all.add(f);
    items[id] = [for (final t in titles) _item(t)];
    return f;
  }

  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoFeedView> get feeds => [for (final f in all) if (!gone.contains(f.id)) MoFeedView(feed: f, items: items[f.id])];
  @override
  MoFeedView? view(String id) => feeds.where((v) => v.feed.id == id).firstOrNull;
  @override
  MoFeed? anyFeed(String id) => all.where((f) => f.id == id).firstOrNull;
  @override
  bool isRemoved(String id) => gone.contains(id);
  @override
  MoFeed? bySiteKey(String siteKey) => [for (final v in feeds) if (v.feed.siteKey == siteKey) v.feed].firstOrNull;
  @override
  Future<MoFeed> addSite(String url, {required String origin, required String siteKey, required String siteName}) async =>
      bySiteKey(siteKey) ?? put('feed${all.length}', origin: origin, siteKey: siteKey, name: siteName);
}

class _Subs extends MoSubscriptions {
  _Subs(MoFeeds feeds, MoDownloads dl) : super(feeds: feeds, downloads: dl);
  final List<MoSubscription> list = [];
  final downloaded = <(String, double?)>[];
  Set<double> library = const {};
  int _n = 0;

  MoSubscription put(MoRule Function(MoRule base) of, {int? subjectId = 1, String title = '夜色灯塔'}) {
    final n = _n++;
    final s = MoSubscription(
      follow: MoFollow(id: 'f$n', subjectId: subjectId, title: title, createdAt: _now, updatedAt: _now),
      rule: of(MoRule(id: 'r$n', followId: 'f$n', auto: true, createdAt: _now, updatedAt: _now)),
    );
    list.add(s);
    return s;
  }

  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => List.unmodifiable(list);
  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async =>
      MoEvalContext(libraryEpisodes: library, library: MoLibraryEpisodes(numbers: library));
  @override
  Future<MoSubscription> create({
    required String title,
    int? subjectId,
    required List<String> feedIds,
    required List<String> aliases,
    List<String> groups = const [],
    List<String> resolutions = const [],
    List<String> subtitleLangs = const [],
    List<String> mustContain = const [],
    List<String> mustNot = const [],
    MoVersionPrefs versionPrefs = MoVersionPrefs.none,
    String savePath = '',
    int totalCap = MoRule.defaultTotalCap,
    bool strictVersions = false,
    bool feedScoped = false,
    bool subjectScoped = false,
    bool feedGroups = false,
  }) async {
    final s = put(
        (b) => MoRule(
              id: b.id, followId: b.followId, feedIds: feedIds, aliases: aliases, groups: groups, resolutions: resolutions,
              mustContain: mustContain, mustNot: mustNot, versionPrefs: versionPrefs, strictVersions: strictVersions,
              savePath: savePath, totalCap: totalCap, feedScoped: feedScoped, subjectScoped: subjectScoped, feedGroups: feedGroups,
              createdAt: _now, updatedAt: _now),
        subjectId: subjectId,
        title: title);
    notifyListeners();
    return s;
  }

  @override
  Future<void> updateRule(MoRule rule) async {
    final i = list.indexWhere((s) => s.rule.id == rule.id);
    if (i >= 0) list[i] = MoSubscription(follow: list[i].follow, rule: rule);
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    final gone = byId(id)!;
    final rest = [for (final s in sameShow(gone)) if (s.id != id) s];
    if (rest.isNotEmpty) await updateRule(rest.first.rule.copyWith(addedCount: rest.first.rule.addedCount + gone.rule.addedCount));
    list.removeWhere((s) => s.id == id);
    notifyListeners();
  }

  @override
  Future<int> download(MoSubscription sub, List<MoFeedEntry> picked, {String reason = 'manual'}) async {
    downloaded.addAll([for (final e in picked) (sub.rule.groups.join(), e.episode)]);
    return picked.length;
  }
}

/// 片源：蜜柑和几个站各自什么时候有结果由用例定。
class _Versions extends MoDiscoverVersions {
  _Versions(MoMikanClient mikan, _Feeds feeds, _Subs subs, _Dl dl)
      : super(
          client: mikan,
          matcher: MoMikanMatcher(client: mikan, data: () async => MoBangumiData(const {}), cache: MoMemoryBangumiCache()),
          downloads: dl,
          subs: subs,
          feeds: feeds,
          siteClients: {
            for (final s in MoReleaseSite.values)
              s: MoSiteClient(s, client: () => MockClient((_) async => http.Response('', 404)), host: () => '${s.id}.example.test', clock: () => _now, delay: (_) async {}),
          },
        );

  Future<MoVersionsResult> Function() mikan = () async => const MoVersionsResult(MoVersionsState.notOnMikan);
  final Map<MoReleaseSite, Future<MoSiteVersionsResult> Function()> sites = {};
  final Map<int, MoVersionGroup> fullOf = {};
  int lookups = 0;

  @override
  Future<MoVersionsResult> versions(MoBgmCatalogItem subject, {bool refresh = false}) {
    lookups++;
    return mikan();
  }

  @override
  Future<MoSiteVersionsResult> siteVersions(MoBgmCatalogItem subject, MoReleaseSite site, {bool refresh = false}) =>
      sites[site]?.call() ?? Future.value(MoSiteVersionsResult(site, MoSiteVersionsState.none));
  @override
  Future<MoVersionGroup?> fullGroup(MoShowVersions v, MoVersionGroup g, {bool refresh = false}) async => fullOf[g.id];
}

String _hash(String title) => title.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x7fffffff).toRadixString(16).padLeft(40, '0');
String _title(String group, int ep, [String tags = '[1080p][HEVC][简繁内封]']) => '[$group] 夜色灯塔 - ${'$ep'.padLeft(2, '0')} $tags';
List<String> _eps(String group, int from, int to, [String tags = '[1080p][HEVC][简繁内封]']) => [for (var i = from; i <= to; i++) _title(group, i, tags)];
MoFeedItem _item(String title) =>
    MoFeedItem(title: title, torrentUrl: 'https://mikan.example.test/Download/${_hash(title)}.torrent', infoHash: _hash(title), size: _gb, published: _now);

MoMikanGroup _group(int id, String name, List<String> titles, {bool hasMore = false}) => MoMikanGroup(
      id: id,
      name: name,
      hasMore: hasMore,
      rows: [
        for (final t in titles) MoMikanRow(title: t, infoHash: _hash(t), torrentPath: '/Download/${_hash(t)}.torrent', size: _gb, published: _now),
      ],
    );

MoVersionsResult _mikan(List<MoMikanGroup> groups) {
  final page = MoMikanBangumi(id: _mikanId, title: '夜色灯塔', groups: groups);
  return MoVersionsResult(MoVersionsState.ok, mikanId: _mikanId, page: page, groups: moBuildVersions(page));
}

MoSiteVersionsResult _site(MoReleaseSite site, List<String> titles) => MoSiteVersionsResult(site, MoSiteVersionsState.ok,
    keyword: '夜色灯塔', releases: [for (final t in titles) MoSiteRelease.fromItem(site, _item(t))]);

Future<T> _never<T>() => Completer<T>().future;

void main() {
  late _Dl dl;
  late _Feeds feeds;
  late _Subs subs;
  late _Versions ver;
  late MoAutoDownloader auto;
  late BuildContext ctx;
  final screen = GlobalKey();

  setUpAll(() async {
    if (_shotsDir != null) await _loadFonts();
  });

  Future<void> shot(WidgetTester t, String name) async {
    final box = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async => (await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    File('$_shotsDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!);
  }

  Future<void> pump(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    dl = _Dl();
    feeds = _Feeds();
    subs = _Subs(feeds, dl);
    final client = MoMikanClient(
        client: () => MockClient((_) async => http.Response('', 404)), host: () => 'mikan.example.test', clock: () => _now, delay: (_) async {});
    ver = _Versions(client, feeds, subs, dl);
    auto = MoAutoDownloader(subs: subs, feeds: feeds, downloads: dl, settings: MoAutoSettings());
    MoAutoDownloader.debugInstance = auto;
    addTearDown(() {
      MoAutoDownloader.debugInstance = null;
      auto.dispose();
    });
    t.view.physicalSize = const Size(1440, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: screen,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        })),
      ),
    ));
  }

  /// 在蜜柑上订着的一条。
  MoSubscription onMikan(int groupId, String name, List<String> titles, [MoRule Function(MoRule r)? more]) {
    final f = feeds.put('m$groupId', siteKey: MoDiscoverVersions.siteKeyOf(_mikanId, groupId), name: name, titles: titles);
    return subs.put((b) {
      final r = b.copyWith(feedIds: [f.id], groups: [name], resolutions: const ['1080p']);
      final scoped = MoRule(
          id: r.id, followId: r.followId, feedIds: r.feedIds, aliases: const ['夜色灯塔'], groups: r.groups, resolutions: r.resolutions,
          auto: true, feedScoped: true, createdAt: _now, updatedAt: _now);
      return more == null ? scoped : more(scoped);
    });
  }

  final went = <String>[];
  Future<void> open(WidgetTester t,
      {List<MoSubscription>? existing, MoSubscribePick? pick, MoShowVersions? found, FutureOr<String> progress = '', MoBgmCatalogItem? subject = _subject}) async {
    went.clear();
    unawaited(moShowSubscribe(ctx,
        subs: subs,
        downloads: dl,
        subject: subject,
        existing: existing ?? subs.list,
        versions: ver,
        found: found,
        pick: pick,
        progress: progress,
        onGoSources: () => went.add('sources')));
    await t.pumpAndSettle();
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder rowOf(String name) => find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-sub-group-')));
  bool on(WidgetTester t, String name) => t.widget<MoCheckBox>(find.descendant(of: rowOf(name), matching: find.byType(MoCheckBox))).value;
  String note(WidgetTester t, String name) => t.widgetList<Text>(find.descendant(of: rowOf(name), matching: find.byType(Text))).last.data!;
  List<String> rows(WidgetTester t) => [
        for (final w in t.widgetList<MoPressable>(find.descendant(of: key('mo-sub-groups'), matching: find.byType(MoPressable))))
          if (w.semanticLabel case final l?) l.split('，').first,
      ];
  MoButton save(WidgetTester t) => t.widget(key('mo-sub-save'));
  bool autoOn(WidgetTester t) => t.widget<MoPickTile>(key('mo-sub-auto')).value;
  MoAiredTile aired(WidgetTester t) => t.widget(key('mo-sub-aired'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String field, String value) async {
    await tap(t, key(field));
    await t.tap(find.descendant(of: find.byType(MenuItemButton), matching: find.text(value)));
    await t.pumpAndSettle();
  }

  Future<void> done(WidgetTester t) async {
    await tap(t, key('mo-sub-save'));
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.byType(MoSubscribeDialog), findsNothing);
  }

  group('新订阅', () {
    testWidgets('列出各站的字幕组，默认只勾发得最全的一个，分辨率和简繁用它发得最多的那种、别的不限；存了以后只有勾着的组', (t) async {
      await pump(t);
      ver.mikan = () async => _mikan([
            _group(11, '潮汐字幕组', _eps('潮汐字幕组', 3, 6)),
            _group(12, '晨星字幕组', [..._eps('晨星字幕组', 1, 6), _title('晨星字幕组', 6, '[720p][AVC][简体内嵌]')]),
          ]);
      ver.sites[MoReleaseSite.dmhy] = () async => _site(MoReleaseSite.dmhy, _eps('纸鸢字幕社', 1, 4));
      await open(t);
      expect(find.text('订阅 夜色灯塔'), findsOneWidget);
      expect(key('mo-dialog-subtitle'), findsNothing, reason: '新订阅不写下到哪了');
      expect(rows(t).toSet(), {'潮汐字幕组', '晨星字幕组', '纸鸢字幕社'});
      expect([for (final n in rows(t)) if (on(t, n)) n], ['晨星字幕组']);
      expect(note(t, '晨星字幕组'), '蜜柑计划 · 更新到第 6 集');
      expect(note(t, '纸鸢字幕社'), '动漫花园 · 更新到第 4 集');
      expect(t.widget<MoSelect<String?>>(key('mo-sub-resolution')).value, '1080p');
      expect(t.widget<MoSelect<MoScript?>>(key('mo-sub-script')).value, MoScript.both);
      expect(t.widget<MoSelect<String?>>(key('mo-sub-codec')).value, isNull);
      expect(t.widget<MoSelect<MoSubPack?>>(key('mo-sub-pack')).value, isNull);
      expect(find.text('分辨率不符的不下载；选中的版本最多等 2 小时，没等到就下先出的'), findsOneWidget);
      expect((aired(t).value, autoOn(t), save(t).label), (true, true, '订阅并下载 6 集'));
      expect(find.text('第 1–6 集 · 6.0 GB'), findsOneWidget);
      expect(find.text('每轮最多 2 条，累计最多 30 条'), findsOneWidget);
      expect(key('mo-sub-unsubscribe'), findsNothing);
      expect(t.getSize(key('mo-sub-aired')), const Size(508, 60));
      expect(t.getSize(find.byType(MoPickCard)).width, 510);
      await done(t);
      final s = subs.list.single;
      expect((s.rule.groups.single, s.rule.feedScoped, s.rule.auto, s.rule.resolutions.single), ('晨星字幕组', true, true, '1080p'));
      expect(s.rule.savePath, '', reason: '默认位置不写进规则');
      expect(subs.downloaded, [for (var i = 1; i <= 6; i++) ('晨星字幕组', i)]);
    });

    testWidgets('多勾一个组：几个组都有的集只算一次，各自下各自的；存成两条', (t) async {
      await pump(t);
      ver.mikan = () async => _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 4)), _group(11, '潮汐字幕组', _eps('潮汐字幕组', 3, 6))]);
      await open(t);
      expect(save(t).label, '订阅并下载 4 集');
      await tap(t, rowOf('潮汐字幕组'));
      expect(save(t).label, '订阅并下载 6 集');
      expect(find.text('第 1–6 集 · 6.0 GB'), findsOneWidget);
      await done(t);
      expect([for (final s in subs.list) s.rule.groups.single], ['晨星字幕组', '潮汐字幕组']);
      expect(subs.downloaded, [for (var i = 1; i <= 4; i++) ('晨星字幕组', i), ('潮汐字幕组', 5), ('潮汐字幕组', 6)]);
    });

    testWidgets('一个都不勾点不了「订阅」；某个组没有选中的分辨率时右边写「没有 1080p」，照样能勾', (t) async {
      await pump(t);
      ver.mikan = () async =>
          _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 4)), _group(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 3, '[720p][AVC][简体内嵌]'))]);
      await open(t);
      expect(note(t, '潮汐字幕组'), '蜜柑计划 · 没有 1080p');
      await tap(t, rowOf('晨星字幕组'));
      expect((save(t).onTap, save(t).label), (null, '订阅'));
      expect(key('mo-sub-aired'), findsNothing);
      await tap(t, rowOf('潮汐字幕组'));
      expect(save(t).onTap, isNotNull);
      expect(key('mo-sub-aired'), findsNothing, reason: '分辨率不符的不下');
      await choose(t, 'mo-sub-resolution', '不限');
      expect(note(t, '潮汐字幕组'), '蜜柑计划 · 更新到第 3 集');
      expect(find.text('分辨率不符的不下载；选中的版本最多等 2 小时，没等到就下先出的'), findsOneWidget, reason: '简繁还选着');
    });

    testWidgets('从「片源」某一行点进来：勾那个组，规格用那一行的；已经查过的不再查', (t) async {
      await pump(t);
      final mikan = _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 6)), _group(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 3, '[720p][AVC][简体内嵌]'))]);
      final row = mikan.groups.firstWhere((g) => g.id == 11).rows.single;
      await open(t, found: MoShowVersions.of(mikan, const {}, single: false), pick: (groupId: 11, resolution: row.resolution, sig: row.sig));
      expect(ver.lookups, 0);
      expect([for (final n in rows(t)) if (on(t, n)) n], ['潮汐字幕组']);
      expect(t.widget<MoSelect<String?>>(key('mo-sub-resolution')).value, '720p');
      expect(t.widget<MoSelect<String?>>(key('mo-sub-codec')).value, 'AVC', reason: '自己挑的那一排，规格全照它');
      expect(t.widget<MoSelect<MoSubPack?>>(key('mo-sub-pack')).value, MoSubPack.hard);
      expect(save(t).label, '订阅并下载 3 集');
    });

    testWidgets('四行以内全露；再多露四行半，在里面滚', (t) async {
      await pump(t);
      List<MoMikanGroup> groups(int n) => [for (var i = 0; i < n; i++) _group(20 + i, '字幕组$i', _eps('字幕组$i', 1, 2))];
      ver.mikan = () async => _mikan(groups(4));
      await open(t);
      expect(t.getSize(key('mo-sub-groups')).height, 36 * 4 + 2);
      expect(t.getSize(rowOf('字幕组0')).height, 36);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      ver.mikan = () async => _mikan(groups(7));
      await open(t);
      expect(t.getSize(key('mo-sub-groups')).height, 162);
      await tap(t, rowOf('字幕组6'));
      expect(on(t, '字幕组6'), isTrue);
      expect(rows(t), [for (var i = 0; i < 7; i++) '字幕组$i'], reason: '勾哪个都不换位置');
    });

    testWidgets('还在查：写「正在查字幕组…」，点不了「订阅」；查不到换成「去片源」', (t) async {
      await pump(t);
      final mikan = Completer<MoVersionsResult>();
      ver.mikan = () => mikan.future;
      await open(t);
      expect(find.text('正在查字幕组…'), findsOneWidget);
      expect(save(t).onTap, isNull);
      expect(key('mo-sub-aired'), findsNothing);
      await t.pump(const Duration(seconds: 11));
      expect(find.text('蜜柑计划 响应较慢，仍在查找'), findsOneWidget);
      mikan.complete(const MoVersionsResult(MoVersionsState.unavailable));
      await t.pumpAndSettle();
      expect(find.text('没有找到字幕组版本'), findsOneWidget);
      expect(key('mo-sub-save'), findsNothing);
      expect(key('mo-sub-resolution'), findsNothing);
      await t.tap(key('mo-sub-go-sources'));
      await t.pumpAndSettle();
      expect(find.byType(MoSubscribeDialog), findsNothing);
      expect(went, ['sources']);
    });

    testWidgets('蜜柑先到就先列出来，晚到的站接在后面，勾着的不变', (t) async {
      await pump(t);
      ver.mikan = () async => _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 2))]);
      final dmhy = Completer<MoSiteVersionsResult>();
      ver.sites[MoReleaseSite.dmhy] = () => dmhy.future;
      await open(t);
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(rows(t), ['晨星字幕组']);
      expect(find.text('正在查字幕组…'), findsOneWidget);
      dmhy.complete(_site(MoReleaseSite.dmhy, _eps('纸鸢字幕社', 1, 8)));
      await t.pumpAndSettle();
      expect(rows(t), ['晨星字幕组', '纸鸢字幕社']);
      expect([for (final n in rows(t)) if (on(t, n)) n], ['晨星字幕组']);
      expect(find.text('正在查字幕组…'), findsNothing);
    });

    testWidgets('页上只列了最近几条的组：取回完整的以后重算', (t) async {
      await pump(t);
      final few = _group(12, '晨星字幕组', _eps('晨星字幕组', 5, 8), hasMore: true);
      ver.mikan = () async => _mikan([few, _group(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 6))]);
      ver.fullOf[12] = moBuildVersions(MoMikanBangumi(id: _mikanId, title: 'x', groups: [_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 8))])).single;
      await open(t);
      expect([for (final n in rows(t)) if (on(t, n)) n], ['晨星字幕组'], reason: '更新到第 8 集，前面的当它发过');
      expect(save(t).label, '订阅并下载 8 集');
    });

    testWidgets('超过 13 集默认不勾；放不下的不能勾；自己点过以后不再改', (t) async {
      await pump(t);
      ver.mikan = () async => _mikan([
            _group(12, '晨星字幕组', [..._eps('晨星字幕组', 1, 20), ..._eps('晨星字幕组', 1, 6, '[720p][HEVC][简繁内封]')]),
          ]);
      await open(t);
      expect((aired(t).value, save(t).label), (false, '订阅'));
      await choose(t, 'mo-sub-resolution', '720p');
      expect((aired(t).value, save(t).label), (true, '订阅并下载 6 集'));
      await tap(t, key('mo-sub-aired'));
      await choose(t, 'mo-sub-resolution', '1080p');
      await choose(t, 'mo-sub-resolution', '720p');
      expect(aired(t).value, isFalse, reason: '自己去掉过');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      dl.free = 12 * _gb;
      await open(t);
      await choose(t, 'mo-sub-resolution', '720p');
      expect(find.text('要 6.0 GB，能用的空间只有 2.0 GB'), findsOneWidget);
      expect((aired(t).value, save(t).label), (false, '订阅'));
      await tap(t, key('mo-sub-aired'));
      expect(aired(t).value, isFalse);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      dl.free = null;
      subs.library = {for (var i = 1; i <= 20; i++) i.toDouble()};
      await open(t);
      expect(key('mo-sub-aired'), findsNothing, reason: '本机都有了');
      expect(save(t).label, '订阅');
    });

    testWidgets('「更多条件」在左下角：标题包含、排除、累计上限；改小的上限写进卡片，不是数字存不了', (t) async {
      await pump(t);
      ver.mikan = () async => _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 4))]);
      await open(t);
      await tap(t, key('mo-sub-more-toggle'));
      expect(find.text('累计上限'), findsOneWidget);
      await t.enterText(key('mo-sub-mustnot'), '04');
      await t.pumpAndSettle();
      expect(save(t).label, '订阅并下载 3 集', reason: '改一项当场重算');
      await t.enterText(key('mo-sub-cap'), '0');
      await t.pumpAndSettle();
      expect(save(t).onTap, isNull);
      await t.enterText(key('mo-sub-cap'), '12');
      await t.pumpAndSettle();
      expect(find.text('每轮最多 2 条，累计最多 12 条'), findsOneWidget);
      await done(t);
      expect(subs.list.single.rule.totalCap, 12);
      expect(subs.list.single.rule.mustNot, ['04']);
    });

    testWidgets('全部暂停着：卡片下面写一句；别的站的组、本机定时检查关着：写哪个站的新集要由本机检查', (t) async {
      await pump(t);
      auto.settings.enabled = false;
      ver.mikan = () async => _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 4))]);
      ver.sites[MoReleaseSite.dmhy] = () async => _site(MoReleaseSite.dmhy, _eps('纸鸢字幕社', 1, 3));
      ver.sites[MoReleaseSite.acgrip] = () async => _site(MoReleaseSite.acgrip, _eps('海雾字幕组', 1, 3));
      await open(t);
      expect(find.text('自动下载已全部暂停，在「下载 → 订阅」恢复后生效'), findsOneWidget);
      expect(key('mo-sub-needs-local'), findsNothing, reason: '蜜柑的由摩多服务通知');
      await tap(t, rowOf('纸鸢字幕社'));
      expect(find.text('动漫花园的新集要由本机定时检查，现在关着'), findsOneWidget);
      await tap(t, rowOf('海雾字幕组'));
      expect(find.text('动漫花园、ACG.RIP 的新集要由本机定时检查，现在关着'), findsOneWidget);
      await tap(t, key('mo-sub-auto'));
      expect(key('mo-sub-needs-local'), findsNothing);
      expect(key('mo-sub-auto-global-off'), findsNothing);
      await tap(t, key('mo-sub-auto'));
      auto.settings.checkHere = true;
      await tap(t, rowOf('海雾字幕组'));
      expect(key('mo-sub-needs-local'), findsNothing, reason: '开着就不用说');
    });
  });

  group('已订阅', () {
    testWidgets('订了的组在最前面勾着；标题下面是进度；默认不下已出的，多勾一个组才自动勾上', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6), (r) => r.copyWith(addedCount: 7));
      ver.mikan = () async => _mikan([_group(11, '潮汐字幕组', _eps('潮汐字幕组', 5, 8)), _group(12, '晨星字幕组', _eps('晨星字幕组', 1, 6))]);
      subs.library = {1, 2, 3, 4};
      await open(t, progress: '已有 4 集，正在下第 5 集');
      expect(t.widget<Text>(key('mo-dialog-subtitle')).data, '已有 4 集，正在下第 5 集');
      expect(rows(t), ['晨星字幕组', '潮汐字幕组']);
      expect((on(t, '晨星字幕组'), on(t, '潮汐字幕组')), (true, false));
      expect((aired(t).value, save(t).label), (false, '保存'));
      expect(find.text('每轮最多 2 条，累计最多 30 条，已添加 7 条'), findsOneWidget);
      expect(key('mo-sub-unsubscribe'), findsOneWidget);
      expect(key('mo-sub-cap'), findsNothing, reason: '「更多条件」默认收着');
      await tap(t, rowOf('潮汐字幕组'));
      expect((aired(t).value, save(t).label), (true, '保存并下载 4 集'));
      await tap(t, rowOf('潮汐字幕组'));
      expect(save(t).label, '保存');
      await tap(t, rowOf('潮汐字幕组'));
      await done(t);
      expect([for (final s in subs.list) s.rule.groups.single], ['晨星字幕组', '潮汐字幕组']);
      expect(subs.downloaded, [('晨星字幕组', 5), ('晨星字幕组', 6), ('潮汐字幕组', 7), ('潮汐字幕组', 8)]);
    });

    testWidgets('从「片源」点另一个组的「订阅」：同一个框多勾上它，规格不动', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6));
      final mikan = _mikan([_group(12, '晨星字幕组', _eps('晨星字幕组', 1, 6)), _group(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 3, '[720p][AVC][简体内嵌]'))]);
      final row = mikan.groups.firstWhere((g) => g.id == 11).rows.single;
      await open(t, found: MoShowVersions.of(mikan, const {}, single: false), pick: (groupId: 11, resolution: row.resolution, sig: row.sig));
      expect((on(t, '晨星字幕组'), on(t, '潮汐字幕组')), (true, true));
      expect(t.widget<MoSelect<String?>>(key('mo-sub-resolution')).value, '1080p');
    });

    testWidgets('去掉一个组：它已经添加的还算着；两条规格不一样的，存一次才统一', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6), (r) => r.copyWith(addedCount: 5, totalCap: 60));
      onMikan(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 6, '[720p][HEVC][简繁内封]'), (r) => r.copyWith(addedCount: 3, totalCap: 60, resolutions: const ['720p']));
      ver.mikan = _never;
      await open(t);
      expect(find.text('每轮最多 2 条，累计最多 60 条，已添加 8 条'), findsOneWidget);
      expect(t.widget<MoSelect<String?>>(key('mo-sub-resolution')).value, '1080p', reason: '先写排在前面那个组的');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect([for (final s in subs.list) s.rule.resolutions.single], ['1080p', '720p'], reason: '不存就各自照旧');
      await open(t);
      await done(t);
      expect([for (final s in subs.list) s.rule.resolutions.single], ['1080p', '1080p']);
      await open(t);
      await tap(t, rowOf('晨星字幕组'));
      await done(t);
      expect((subs.list.single.rule.groups.single, subs.list.single.rule.addedCount, subs.list.single.rule.totalCap), ('潮汐字幕组', 8, 60));
    });

    testWidgets('下到哪了还没算出来：先打开，算好了再写', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6));
      ver.mikan = _never;
      final progress = Completer<String>();
      await open(t, progress: progress.future);
      expect(find.byType(MoSubscribeDialog), findsOneWidget);
      expect(key('mo-dialog-subtitle'), findsNothing);
      progress.complete('已有 4 集');
      await t.pumpAndSettle();
      expect(t.widget<Text>(key('mo-dialog-subtitle')).data, '已有 4 集');
    });

    testWidgets('「取消订阅」：这部番订的几个组一起', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6));
      onMikan(11, '潮汐字幕组', _eps('潮汐字幕组', 1, 6));
      subs.put((b) => b, subjectId: 2, title: '别的番');
      ver.mikan = _never;
      await open(t, existing: subs.list.take(2).toList());
      await tap(t, key('mo-sub-unsubscribe'));
      expect(find.text('取消订阅 夜色灯塔？'), findsOneWidget);
      await t.tap(find.text('取消订阅').last);
      await t.pumpAndSettle();
      expect(find.byType(MoSubscribeDialog), findsNothing);
      expect([for (final s in subs.list) s.follow.title], ['别的番']);
    });

    testWidgets('在动漫花园订的组，蜜柑上也有了：还是那一行，勾着，不会再订一条', (t) async {
      await pump(t);
      final f = feeds.put('d1', origin: MoReleaseSite.dmhy.origin, siteKey: MoReleaseSite.dmhy.siteKeyOf('夜色灯塔'), name: '夜色灯塔 · 动漫花园', titles: _eps('纸鸢字幕社', 1, 4));
      subs.put((b) => MoRule(
          id: b.id, followId: b.followId, feedIds: [f.id], aliases: const ['夜色灯塔'], groups: const ['纸鸢字幕社'], resolutions: const ['1080p'],
          auto: true, subjectScoped: true, createdAt: _now, updatedAt: _now));
      ver.mikan = () async => _mikan([_group(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 5))]);
      await open(t);
      expect(rows(t), ['纸鸢字幕社']);
      expect(on(t, '纸鸢字幕社'), isTrue);
      expect(note(t, '纸鸢字幕社'), '动漫花园 · 更新到第 5 集');
      await done(t);
      expect(subs.list, hasLength(1));
      expect(subs.list.single.rule.subjectScoped, isTrue);
    });
  });

  group('被停下时', () {
    String bar(WidgetTester t) => [for (final w in t.widgetList<Text>(find.descendant(of: key('mo-sub-stopped'), matching: find.byType(Text)))) w.data].join('\n');

    testWidgets('停了一个组：写组名和「保存后继续」，存一次就接着下', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6));
      onMikan(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.otherWork('潮汐图书馆')));
      ver.mikan = _never;
      await open(t);
      expect(bar(t), '纸鸢字幕社：匹配到其他番剧（潮汐图书馆），自动下载已停，保存后继续');
      expect(autoOn(t), isTrue);
      await done(t);
      expect([for (final s in subs.list) (s.rule.auto, s.rule.pausedReason)], [(true, null), (true, null)]);
    });

    testWidgets('全停了、原因一样的只写原因；原因不一样的一个组一行；要勾上「自动下载」再存', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.otherWork('潮汐图书馆')));
      onMikan(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.otherWork('潮汐图书馆')));
      ver.mikan = _never;
      await open(t);
      expect(bar(t), '匹配到其他番剧（潮汐图书馆），自动下载已停');
      expect(autoOn(t), isFalse);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      await subs.updateRule(subs.list.last.rule.copyWith(pausedReason: MoAutoPause.outOfRange('18')));
      await open(t);
      expect(bar(t), '晨星字幕组：匹配到其他番剧（潮汐图书馆），自动下载已停\n纸鸢字幕社：匹配到超出集数的条目（第 18 集），自动下载已停');
      await done(t);
      expect([for (final s in subs.list) s.rule.auto], [false, false], reason: '没勾就不打开');
      await open(t);
      await tap(t, key('mo-sub-auto'));
      await done(t);
      expect([for (final s in subs.list) s.rule.auto], [true, true]);
    });

    testWidgets('到了累计上限：「更多条件」展开、光标在那一格；改大了自动勾上「自动下载」', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.cap, addedCount: 18));
      onMikan(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.cap, addedCount: 12));
      ver.mikan = _never;
      await open(t);
      expect(bar(t), '已达累计上限（30 条），自动下载已停');
      expect(t.widget<MoTextInput>(key('mo-sub-cap')).focusNode!.hasFocus, isTrue);
      expect(autoOn(t), isFalse);
      await t.enterText(key('mo-sub-cap'), '30');
      await t.pumpAndSettle();
      expect(autoOn(t), isFalse, reason: '没有比已添加的多');
      await t.enterText(key('mo-sub-cap'), '40');
      await t.pumpAndSettle();
      expect(autoOn(t), isTrue);
      expect(find.text('每轮最多 2 条，累计最多 40 条，已添加 30 条'), findsOneWidget);
      await done(t);
      expect([for (final s in subs.list) (s.rule.auto, s.rule.totalCap, s.rule.addedCount)], [(true, 40, 18), (true, 40, 12)]);
    });

    testWidgets('到了上限，改大了又把「自动下载」去掉：算自己关的，不再写停在上限', (t) async {
      await pump(t);
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.cap, addedCount: 30));
      ver.mikan = _never;
      await open(t);
      await t.enterText(key('mo-sub-cap'), '40');
      await t.pumpAndSettle();
      await tap(t, key('mo-sub-auto'));
      await done(t);
      expect((subs.list.single.rule.auto, subs.list.single.rule.totalCap, subs.list.single.rule.pausedReason), (false, 40, null));
    });

    testWidgets('订阅源删掉了的：写明，勾上再存照原来的站和组建回来', (t) async {
      await pump(t);
      final s = onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 6));
      feeds.gone.add(s.rule.feedIds.single);
      await open(t);
      expect(bar(t), '订阅源已删除，自动下载已停');
      expect(note(t, '晨星字幕组'), '蜜柑计划 · 订阅源已删除');
      await subs.updateRule(subs.list.single.rule.copyWith(auto: false));
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      await open(t);
      await tap(t, key('mo-sub-auto'));
      await done(t);
      final now = subs.list.single.rule;
      expect(now.auto, isTrue);
      expect(now.feedIds.single, isNot(s.rule.feedIds.single));
      expect(feeds.bySiteKey(MoDiscoverVersions.siteKeyOf(_mikanId, 12))!.id, now.feedIds.single);
    });
  });

  group('粘贴的订阅源', () {
    testWidgets('订阅源里有几个组就列几行；没选过组的全勾着，去掉一个才写进规则；「番剧」能换', (t) async {
      await pump(t);
      final f = feeds.put('p1', name: '我的订阅', titles: [..._eps('晨星字幕组', 1, 6), ..._eps('潮汐字幕组', 1, 3)]);
      subs.put((b) => b.copyWith(feedIds: [f.id], aliases: const ['夜色灯塔']));
      ver.mikan = _never;
      await open(t);
      expect(rows(t), ['晨星字幕组', '潮汐字幕组']);
      expect((on(t, '晨星字幕组'), on(t, '潮汐字幕组')), (true, true));
      expect(note(t, '晨星字幕组'), '我的订阅 · 更新到第 6 集');
      expect(find.text('更换'), findsOneWidget);
      expect(find.text('这个订阅源的新集要由本机定时检查，现在关着'), findsOneWidget);
      await done(t);
      expect(subs.list.single.rule.groups, isEmpty, reason: '照旧不限');
      await open(t);
      await tap(t, rowOf('潮汐字幕组'));
      await done(t);
      expect(subs.list.single.rule.groups, ['晨星字幕组']);
    });

    testWidgets('条目都没写组名：一行「不限」', (t) async {
      await pump(t);
      final f = feeds.put('p1', name: '我的订阅', titles: ['夜色灯塔 - 01 [1080p]', '夜色灯塔 - 02 [1080p]']);
      subs.put((b) => b.copyWith(feedIds: [f.id], aliases: const ['夜色灯塔']), subjectId: null);
      await open(t, subject: null);
      expect(rows(t), ['不限']);
      expect(on(t, '不限'), isTrue);
      expect(find.text('选择'), findsOneWidget, reason: '没认出是哪部番');
    });
  });

  group('窗口矮', () {
    final names = [for (var i = 1; i <= 8; i++) '第 $i 字幕组'];

    for (final window in moFitSizes) {
      testWidgets('${window.width.round()}×${window.height.round()}：新订阅，展开更多条件，点主按钮真订上；已订阅的框也点得中', variant: moFitVariant, (t) async {
        await pump(t);
        await moPumpFitPage(t, window, (c) => ctx = c);
        ver.mikan = () async => _mikan([for (final (i, n) in names.indexed) _group(20 + i, n, _eps(n, 1, 3))]);
        await open(t);
        moExpectDialogFits(t);
        // 中间那段滚得到最下面，而且在下面一排键的上面。
        await t.ensureVisible(key('mo-sub-auto'));
        await t.pumpAndSettle();
        expect(t.getRect(key('mo-sub-auto')).bottom, lessThanOrEqualTo(t.getRect(key('mo-sub-save')).top));
        await t.tapAt(t.getCenter(key('mo-sub-more-toggle')));
        await t.pumpAndSettle();
        expect(key('mo-sub-cap'), findsOneWidget, reason: '「更多条件」点中了');
        final at = moExpectDialogFits(t);
        await t.ensureVisible(key('mo-sub-cap'));
        await t.pumpAndSettle();
        expect(t.getRect(key('mo-sub-cap')).bottom, lessThanOrEqualTo(at['订阅并下载 3 集']!.top));
        await t.tapAt(at['订阅并下载 3 集']!.center);
        await t.pumpAndSettle();
        expect(find.byType(MoSubscribeDialog), findsNothing);
        expect(subs.list, hasLength(1), reason: '真的订上了，不是点到框外关掉的');
        expect(subs.downloaded, hasLength(3));

        await open(t, progress: '已有 3 集');
        moExpectDialogFits(t);
        await t.tapAt(t.getCenter(key('mo-sub-unsubscribe')));
        await t.pumpAndSettle();
        expect(find.byType(MoDialogFrame), findsNWidgets(2), reason: '「取消订阅」点中了，问一句');
        moExpectDialogFits(t);
        // 等「已订阅」那条提示自己收走。
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      });
    }
  });

  group('出图', skip: _shotsDir == null, () {
    Future<void> at(WidgetTester t, [double height = 900]) async {
      await pump(t);
      t.view.physicalSize = Size(1440, height);
      await t.pumpAndSettle();
    }

    const sc = '[1080p][HEVC 10bit][简体内嵌]';
    MoVersionsResult three() => _mikan([
          _group(12, '晨星字幕组', _eps('晨星字幕组', 1, 8, sc)),
          _group(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 8, sc)),
          _group(14, 'Lumen-Raws', _eps('Lumen-Raws', 1, 7, sc)),
        ]);

    testWidgets('新订阅', (t) async {
      await at(t);
      subs.library = {1, 2, 3};
      ver.mikan = () async {
        final m = three();
        return _mikan([...m.page!.groups, _group(15, '青柠译制组', _eps('青柠译制组', 1, 8, '[720p][AVC][简体内嵌]'))]);
      };
      ver.sites[MoReleaseSite.dmhy] = () async => _site(MoReleaseSite.dmhy, _eps('夜航字幕社', 1, 6, sc));
      await open(t);
      await shot(t, '05-新订阅');
      await tap(t, key('mo-sub-more-toggle'));
      await shot(t, '05-新订阅-更多条件');
    });

    testWidgets('已订阅、停了一个组', (t) async {
      await at(t);
      subs.library = {1, 2, 3, 4};
      onMikan(12, '晨星字幕组', _eps('晨星字幕组', 1, 8, sc), (r) => r.copyWith(addedCount: 7));
      onMikan(13, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 8, sc));
      ver.mikan = () async => three();
      const progress = '已有 4 集，正在下第 7、8 集，没有第 5 集，第 6 集下载出错';
      await open(t, progress: progress);
      await tap(t, key('mo-sub-aired'));
      await shot(t, '05b-已订阅');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      await subs.updateRule(subs.list.last.rule.copyWith(auto: false, pausedReason: MoAutoPause.otherWork('潮汐图书馆')));
      await open(t, progress: progress);
      await shot(t, '05c-停了一个组');
    });

    testWidgets('到了累计上限', (t) async {
      await at(t, 1200);
      onMikan(12, '纸鸢字幕社', _eps('纸鸢字幕社', 1, 9, sc), (r) => r.copyWith(auto: false, pausedReason: MoAutoPause.cap, addedCount: 30));
      ver.mikan = () async => three();
      subs.library = {1, 2, 3, 4, 5, 6, 7, 8};
      await open(t, progress: '已有 8 集，没有第 9 集');
      await shot(t, '06-到了上限');
    });

    testWidgets('一个都没勾、还在查、查不到、别的站、全部暂停', (t) async {
      await at(t);
      ver.mikan = () async => three();
      await open(t);
      await tap(t, rowOf('晨星字幕组'));
      await shot(t, '06-一个都没勾');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      ver.mikan = _never;
      await open(t);
      await shot(t, '06-还在查');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      ver.mikan = () async => const MoVersionsResult(MoVersionsState.unavailable);
      await open(t);
      await shot(t, '06-查不到');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      ver.sites[MoReleaseSite.dmhy] = () async => _site(MoReleaseSite.dmhy, _eps('夜航字幕社', 1, 6, sc));
      auto.settings.enabled = false;
      await open(t);
      await shot(t, '06-动漫花园-全部暂停');
    });

    testWidgets('粘贴的订阅源，没认出是哪部番', (t) async {
      await at(t);
      final f = feeds.put('p1', name: '我的订阅', titles: [..._eps('晨星字幕组', 1, 6, sc), ..._eps('潮汐字幕组', 1, 3, sc)]);
      subs.put((b) => b.copyWith(feedIds: [f.id], aliases: const ['夜色灯塔']), subjectId: null);
      await open(t, subject: null);
      await shot(t, '粘贴的订阅源');
    });
  });

  group('勾哪个组', () {
    MoVersionGroup of(int id, List<String> titles, {bool hasMore = false}) =>
        moBuildVersions(MoMikanBangumi(id: 1, title: 'x', groups: [_group(id, '组$id', titles, hasMore: hasMore)])).single;

    test('发得最全的；一样全取前面的；只列了一部分的当它前面的都发过；合集展开算', () {
      final a = of(1, _eps('组1', 1, 4)), b = of(2, _eps('组2', 1, 4)), c = of(3, _eps('组3', 7, 9), hasMore: true);
      expect(moFullestGroup([a, b])!.id, 1);
      expect(moFullestGroup([a, b, c])!.id, 3);
      expect(moFullestGroup([a, of(4, ['[组4] 夜色灯塔 [01-12 合集][1080p]'])])!.id, 4);
      expect(moFullestGroup(const []), isNull);
      final two = of(5, [..._eps('组5', 1, 2), ..._eps('组5', 1, 5, '[720p][AVC][简体内嵌]')]);
      expect(moFullestRow(two)!.resolution, '720p');
    });
  });
}
