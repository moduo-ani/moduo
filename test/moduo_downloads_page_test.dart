import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_import.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_diagnosis.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/download/mo_tracker_settings_section.dart';
import 'package:nipaplay/moduo/download/mo_tracker_supplement.dart';
import 'package:nipaplay/moduo/download/mo_torrent_fetch.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_client.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart' show MoCheckBox, moSkipText;
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/fake_rss/fake_rss.dart';

const _kusuriya = MoBgmSubject(id: 568244, name: '薬屋のひとりごと 第3期', nameCn: '药屋少女的呢喃 第三季', platform: 'TV', eps: 12);

/// 不连网络的下载数据：状态和任务直接给，操作记下来。
class _FakeDownloads extends MoDownloads {
  _FakeDownloads({this.conn = MoDownloadsConnection.connected, this.list = const [], this.imports = const {}, MoManagedQbit? managed})
      : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), managed: managed ?? _fakeManaged());

  MoDownloadsConnection conn;
  List<MoQbitTorrent> list;
  Map<String, MoImportOutcome> imports;
  bool alt = false;
  final calls = <String>[];
  MoQbitException? testError;
  Object? addError;

  @override
  MoDownloadsConnection get connection => conn;
  @override
  bool get configured => conn != MoDownloadsConnection.unconfigured;
  @override
  MoQbitVersion? get version => const MoQbitVersion(app: 'v5.0.2', api: '2.11.2');
  @override
  String get host => '192.168.1.20';
  @override
  String get url => 'http://192.168.1.20:8080';
  @override
  MoQbitServerState get server => MoQbitServerState(dlSpeed: 3355443, upSpeed: 430080, altSpeedLimits: alt);
  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  MoImportOutcome importOf(MoQbitTorrent t) => imports[t.hash] ?? const MoImportOutcome(MoImportState.notFinished);
  @override
  MoBgmSubject? subjectOf(MoQbitTorrent t) => t.subjectId == 568244 ? _kusuriya : null;
  @override
  String? posterOf(MoQbitTorrent t) => null;
  @override
  Future<List<MoQbitFile>> files(MoQbitTorrent t) async => [MoQbitFile(name: '${t.name}.mkv', size: 1288490188)];
  @override
  void setVisible(bool visible) => calls.add('visible:$visible');
  @override
  Future<void> load() async => calls.add('load');
  @override
  Future<void> stop(MoQbitTorrent t) async => calls.add('stop:${t.hash}');
  @override
  Future<void> start(MoQbitTorrent t) async => calls.add('start:${t.hash}');
  @override
  Future<void> delete(MoQbitTorrent t, {required bool deleteFiles}) async => calls.add('delete:${t.hash}:$deleteFiles');
  @override
  Future<void> toggleSpeedLimits() async {
    alt = !alt;
    calls.add('alt');
    notifyListeners();
  }

  @override
  Future<String> defaultSavePath() async => '/downloads/';
  bool managedFlag = false;
  @override
  bool get managedMode => managedFlag;
  @override
  int get activeCount =>
      conn == MoDownloadsConnection.connected ? list.where((t) => t.status == MoQbitStatus.downloading).length : 0;
  @override
  Future<MoQbitStartResult> startManaged() async {
    calls.add('startManaged');
    return MoQbitStartResult.ready;
  }
  /// 查 Bangumi 时连不上。
  bool guessUnreachable = false;
  bool? online;

  @override
  Future<bool> onlineRecognitionEnabled() async => online ?? await super.onlineRecognitionEnabled();

  @override
  Future<MoDownloadGuess?> guess(String torrentName) async {
    lastGuessUnreachable = guessUnreachable;
    if (guessUnreachable) return null;
    return torrentName.contains('Kusuriya') ? const MoDownloadGuess(subject: _kusuriya, episode: 4) : null;
  }
  @override
  Future<String?> add({
    String? magnet,
    ({String name, List<int> bytes})? torrentFile,
    String? savePath,
    bool sequential = false,
    MoDownloadGuess? guess,
  }) async {
    if (addError != null) throw addError!;
    calls.add('add:${guess?.tags.join(',')}:$savePath');
    return null;
  }
  @override
  Future<MoQbitVersion> test({required String url, required String username, required String password}) async {
    if (testError != null) throw testError!;
    calls.add('test:$url:$username');
    return version!;
  }

  @override
  Future<void> save({required String url, required String username, required String password}) async {
    calls.add('save:$url:$username');
    await settings.saveConnection(url: url, username: username, password: password);
  }
}

class _LocalDownloads extends _FakeDownloads {
  _LocalDownloads({super.conn, super.list, super.imports});
  @override
  bool get isLocal => true;
  @override
  String get host => '本机';
  @override
  String get url => 'http://127.0.0.1:8080';
}

/// 来源读不出来的扫描范围（目录树测试用）。
class _BrokenScope extends MoLibraryScope {
  _BrokenScope() : super(store: () async => throw StateError('no library'), sources: () async => const []);
  int browsed = 0;
  @override
  List<MoScopeSourceRow> get rows => const [
        MoScopeSourceRow(source: MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS'), roots: [], videoCount: 0),
      ];
  @override
  Future<void> load() async {}
  @override
  Future<List<MoScopeFolder>> browse(MoSourceRef source, MoScopeFolder? parent) async {
    browsed++;
    throw const SocketException('Connection refused');
  }
}

/// 不碰这台电脑的托管模式：注册表、文件、进程都是假的。
/// 连接诊断和补充 Tracker 的界面测试：诊断结果、Tracker、能不能补都直接给。
class _DiagDownloads extends _FakeDownloads {
  _DiagDownloads({super.list});
  MoNetDiagnosis diag = const MoNetDiagnosis(reachability: MoReachability.connected);
  List<MoQbitTracker>? rows;
  MoStallDiagnosis? stall;
  MoTrackerEligibility elig = MoTrackerEligibility.ok;
  MoSupplementResult result = const MoSupplementResult(MoSupplementOutcome.added, count: 18);

  @override
  MoNetDiagnosis networkDiagnosis({MoQbitNetPrefs? prefs}) => diag;
  @override
  Future<MoQbitNetPrefs?> readNetPrefs() async {
    calls.add('prefs');
    return null;
  }

  @override
  Future<void> refresh() async {}
  @override
  Future<List<MoQbitTracker>?> trackersOf(MoQbitTorrent t) async => rows;
  @override
  MoStallDiagnosis? stallOf(MoQbitTorrent t, {List<MoQbitTracker>? trackers, MoNetDiagnosis? network}) => stall;
  @override
  Future<MoTrackerEligibility> trackerEligibility(MoQbitTorrent t) async => elig;
  @override
  Future<MoSupplementResult> supplementTrackers(MoQbitTorrent t) async {
    calls.add('supplement:${t.hash}');
    return result;
  }
}

/// 下载器的设置：只在内存里。
/// 记下「改用 Anime」时加进媒体库的文件夹。
class _RecScope extends _BrokenScope {
  final List<String> added = [];
  @override
  Future<MoSourceRef> addLocalFolder(String folder, {bool scan = true}) async {
    added.add(folder);
    return MoSourceRef(MoSourceKind.local, folder);
  }
}

MoQbitPrefs _prefs() => MoQbitPrefs(secrets: MoSecretStore.memory(), testProfile: () => false);

MoManagedQbit _fakeManaged() => MoManagedQbit(
      apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
      secrets: MoSecretStore.memory(),
      dataDir: () async => Directory.systemTemp,
    );

final _torrents = [
  const MoQbitTorrent(
    hash: 'a1',
    name: '[Group] Kusuriya no Hitorigoto - 04 [1080p]',
    state: 'downloading',
    progress: 0.62,
    size: 1288490188,
    downloaded: 798863917,
    dlspeed: 2202009,
    eta: 180,
    savePath: '/downloads/连载中.做种/',
    tags: ['moduo', 'bgm:568244', 'ep:4'],
    addedOn: 1763100300,
  ),
  const MoQbitTorrent(
    hash: 'b2',
    name: '[Other] Some Movie [BD 1080p]',
    state: 'stalledUP',
    progress: 1,
    size: 4294967296,
    downloaded: 4294967296,
    upspeed: 184320,
    savePath: '/downloads/电影/',
    contentPath: '/downloads/电影/[Other] Some Movie [BD 1080p]',
    addedOn: 1763100000,
  ),
  const MoQbitTorrent(hash: 'c3', name: 'Paused one', state: 'stoppedDL', progress: 0.2, size: 1000, addedOn: 1763099000),
];

/// 不联网、不开数据库的订阅源（界面测试用）。
class _FakeFeeds extends MoFeeds {
  _FakeFeeds(this.views) : super(secrets: MoSecretStore.memory());
  List<MoFeedView> views;
  final calls = <String>[];
  Object? addError;

  @override
  bool get loaded => true;
  @override
  List<MoFeedView> get feeds => views;
  @override
  MoFeedView? view(String id) => views.where((v) => v.feed.id == id).firstOrNull;
  @override
  Future<void> load() async {}
  @override
  Future<MoFeed> add(String url, {bool Function()? cancelled}) async {
    calls.add('add');
    if (addError != null) throw addError!;
    final f = _feed('new', label: '新订阅源', host: Uri.parse(url).host);
    views = [...views, MoFeedView(feed: f, items: const [])];
    notifyListeners();
    return f;
  }

  @override
  Future<void> refresh(String id) async => calls.add('refresh:$id');
  @override
  Future<void> remove(String id) async {
    calls.add('remove:$id');
    views = [for (final v in views) if (v.feed.id != id) v];
    notifyListeners();
  }
}

MoFeed _feed(String id, {String label = '', String host = 'rss.example.com', String? error, DateTime? lastOk}) => MoFeed(
      id: id,
      label: label,
      host: host,
      secretKey: 'k-$id',
      lastFetch: DateTime(2026, 11, 14, 12),
      lastOk: lastOk ?? DateTime(2026, 11, 14, 12),
      lastError: error,
      failures: error == null ? 0 : 1,
      itemCount: 7,
      createdAt: DateTime(2026, 11, 14),
      updatedAt: DateTime(2026, 11, 14),
    );

List<MoFeedItem> _feedItems() => const MoFeedParser().parse(FakeRss().rss(FakeRss.sampleItems())).items;

/// 不开数据库的订阅（界面测试用）：判断照真的走，存取放内存。
class _FakeSubs extends MoSubscriptions {
  _FakeSubs(MoFeeds feeds, MoDownloads downloads) : super(feeds: feeds, downloads: downloads);
  final List<MoSubscription> _list = [];
  final List<MoItemRecord> _records = [];
  final created = <String>[];
  int downloaded = 0;

  /// 加完核实的状态直接给；没给的当作已经在 qBittorrent 里。
  final Map<String, MoAddedState> states = {};

  @override
  MoAddedState addedStateOf(MoItemRecord r) => states[r.keyHash] ?? MoAddedState.inQbit;

  @override
  Future<void> updateRule(MoRule rule) async {
    final i = _list.indexWhere((s) => s.rule.id == rule.id);
    _list[i] = MoSubscription(follow: _list[i].follow, rule: rule);
    notifyListeners();
  }

  @override
  bool get loaded => true;
  @override
  List<MoSubscription> get subscriptions => List.unmodifiable(_list);
  @override
  Future<void> load() async {}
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
  }) async {
    created.add('${aliases.join(',')}|${groups.join(',')}|${resolutions.join(',')}|$subjectId');
    final now = DateTime(2026, 11, 14);
    final sub = MoSubscription(
      follow: MoFollow(id: 'f${_list.length}', subjectId: subjectId, title: title, createdAt: now, updatedAt: now),
      rule: MoRule(
        id: 'r${_list.length}',
        followId: 'f${_list.length}',
        feedIds: feedIds,
        aliases: aliases,
        groups: groups,
        resolutions: resolutions,
        versionPrefs: versionPrefs,
        feedScoped: feedScoped,
        createdAt: now,
        updatedAt: now,
      ),
    );
    _list.add(sub);
    notifyListeners();
    return sub;
  }

  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async {
    final mine = [for (final r in _records) if (r.ruleId == ruleId) r];
    final counted = [for (final r in mine) if (addedStateOf(r) != MoAddedState.missing) r];
    return MoEvalContext(
      addedKeys: {for (final r in counted) r.keyHash},
      addedEpisodes: {for (final r in counted) if (r.episode != null) r.episode!},
      addedStates: {for (final r in mine) r.keyHash: addedStateOf(r)},
    );
  }
  @override
  Future<int> download(MoSubscription sub, List<MoFeedEntry> picked, {String reason = 'manual'}) async {
    downloaded += picked.length;
    for (final e in picked) {
      _records.add(MoItemRecord.fromEntry(e, 'a', state: 'added', reason: reason, ruleId: sub.id, now: DateTime(2026, 11, 14)));
    }
    notifyListeners();
    return picked.length;
  }

  @override
  Future<List<MoItemRecord>> records({String? ruleId, String? state, int limit = 500}) async => [
        for (final r in _records.reversed)
          if ((ruleId == null || r.ruleId == ruleId) && (state == null || r.state == state)) r,
      ];
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // 这些用例按 Bangumi 官方来源写；没选过来源时默认是摩多服务，另有用例（moduo_net_test）。
    MoNet.instance.bgmSource = MoBgmSource.official;
    // 开机启动项：测试里只记在设置里，不碰注册表。
    MoAutostart.debugInstance = MoPrefsAutostart();
  });

  testWidgets('没有连接（只有底层抽象走得到）：不再出「还没有设置下载器」那套空状态，照常是红横幅加「重试」', (tester) async {
    final d = _FakeDownloads(conn: MoDownloadsConnection.unconfigured);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.text('还没有设置下载器'), findsNothing);
    expect(find.byKey(const ValueKey('mo-dl-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dl-retry')), findsOneWidget);
    expect(find.text('检查设置'), findsNothing);
    expect(d.calls, contains('visible:true'));
  });

  testWidgets('番剧视角：认出来的写番名和集数，种子名降成小字；页头写速度和连接', (tester) async {
    final d = _FakeDownloads(list: _torrents, imports: {
      'b2': const MoImportOutcome(MoImportState.notInScope, source: MoSourceRef(MoSourceKind.webdav, 'c'), relPath: '电影'),
    });
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.text('药屋少女的呢喃 第三季 第 4 集'), findsOneWidget);
    expect(find.text('[Group] Kusuriya no Hitorigoto - 04 [1080p]'), findsOneWidget);
    expect(find.text('[Other] Some Movie [BD 1080p]'), findsOneWidget);
    // 中栏头上的连接状态写速度，右栏页头写「N 个 · N 个在下载」。
    expect(find.textContaining('↓ 3.2 MB/s · ↑ 420 KB/s'), findsOneWidget); // 放不下时去掉「qBittorrent · 」
    expect(find.text('3 个 · 1 个在下载'), findsOneWidget);
    // 只连本机那一份，不写地址；版本号只在关于摩多里。
    expect(find.byTooltip('去设置'), findsOneWidget);
    expect(find.textContaining('192.168.1.20'), findsNothing);
    expect(find.text('62% · 762 MB / 1.2 GB'), findsOneWidget);
    expect(find.text('剩 3 分钟'), findsOneWidget);
    // 下完的：标签只说入没入库，后面一行写做种和分享率，没入库的原因接在后面（保证做种）。
    expect(find.text('已完成'), findsWidgets);
    expect(find.text('做种中 · 分享率 0.00'), findsOneWidget);
    // 第二行只在入库有问题时出，黄字。
    expect(find.text('未入库：目录不在扫描范围内'), findsOneWidget);
    expect(find.text('做种中'), findsOneWidget); // 只剩中栏那一行，不再有「做种中」标签
    // 限速是页头的图标开关。
    expect(find.byKey(const ValueKey('mo-dl-speed-limit')), findsOneWidget);
    expect(find.text('0% · 暂停'), findsNothing);
    expect(find.text('20% · 暂停'), findsOneWidget);
  });

  testWidgets('下载器不认存着的密码、摩多自己修好以后：任务上面一行「已重新连接下载器」，点 × 收起，不弹窗', (tester) async {
    final m = _fakeManaged()..repairedAt = DateTime(2026, 11, 24, 18);
    final d = _FakeDownloads(list: _torrents, managed: m);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.byKey(const ValueKey('mo-dl-repaired')), findsOneWidget);
    expect(find.text('已重新连接下载器'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-dl-repaired-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-dl-repaired')), findsNothing);
  });

  testWidgets('没修过：不出那一行', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.byKey(const ValueKey('mo-dl-repaired')), findsNothing);
  });

  testWidgets('筛选：做种只剩做种的任务', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    await tester.tap(find.byKey(const ValueKey('mo-dl-filter-seeding')));
    await tester.pumpAndSettle();
    expect(find.text('[Other] Some Movie [BD 1080p]'), findsOneWidget);
    expect(find.text('药屋少女的呢喃 第三季 第 4 集'), findsNothing);
  });

  testWidgets('点一行出详情：传输、文件、保存位置；目录不在扫描范围时给「去勾选」', (tester) async {
    final d = _FakeDownloads(list: _torrents, imports: {
      'b2': const MoImportOutcome(MoImportState.notInScope, relPath: '电影'),
    });
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    await tester.tap(find.text('[Other] Some Movie [BD 1080p]'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-dl-detail-b2')), findsOneWidget);
    expect(find.text('传输'), findsOneWidget);
    expect(find.text('/downloads/电影/'), findsOneWidget);
    expect(find.text('目录不在扫描范围内，不会入库'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dl-go-pick')), findsOneWidget);
    expect(find.text('其他方式添加'), findsOneWidget);
    // 详情栏开着时去掉速度和剩余两列。
    expect(find.text('速度'), findsNothing);
  });

  testWidgets('鼠标先移到「更多」菜单项上再点，菜单不会先关掉（焦点环出现时不改子树结构）', (tester) async {
    // 真实鼠标一定先悬停再点；以前悬停时焦点挪到菜单项，任务行的焦点环一变就把整行重建，菜单跟着关掉，
    // 点下去落在下面一行的「打开位置」上。
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    final more = tester.getCenter(
        find.descendant(of: find.byKey(const ValueKey('mo-dl-row-more-b2')), matching: find.byIcon(Icons.more_horiz_rounded)));
    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: more);
    await tester.pump();
    await g.down(more);
    await g.up();
    await tester.pumpAndSettle();
    final item = tester.getCenter(find.byKey(const ValueKey('mo-dl-delete-files-b2')));
    await g.moveTo(item);
    await tester.pumpAndSettle();
    expect(find.text('保留文件'), findsOneWidget);
    await g.down(item);
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('连文件一起删除？'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-cancel')));
    await tester.pumpAndSettle();
    expect(d.calls.where((c) => c.startsWith('delete') || c.startsWith('open')), isEmpty);
    await g.removePointer();
  });

  testWidgets('「更多」菜单和排序下拉用鼠标点开后按 Esc 能关', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-more-b2')), matching: find.byIcon(Icons.more_horiz_rounded)));
    await tester.pumpAndSettle();
    expect(find.text('保留文件'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('保留文件'), findsNothing);
    await tester.tap(find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('MoSelect<')).first);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(d.calls.where((c) => c.startsWith('delete')), isEmpty);
  });

  testWidgets('暂停 / 继续；删除已下完的任务先确认、写分享率；连文件删的确认框写清哪台机器哪个路径，按钮写全、危险色', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    await tester.tap(find.byKey(const ValueKey('mo-dl-pause-a1')));
    await tester.tap(find.byKey(const ValueKey('mo-dl-resume-c3')));
    await tester.pumpAndSettle();
    expect(d.calls, containsAll(['stop:a1', 'start:c3']));

    Future<void> openMenu() async {
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-more-b2')), matching: find.byIcon(Icons.more_horiz_rounded)));
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(find.text('保留文件'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-files-b2')));
    await tester.pumpAndSettle();
    expect(find.text('连文件一起删除？'), findsOneWidget);
    expect(find.textContaining('分享率 0.00，已上传 0 B。'), findsOneWidget);
    expect(find.textContaining('将删除这台电脑上的 /downloads/电影/[Other] Some Movie [BD 1080p]，不可恢复。'),
        findsOneWidget);
    final confirm = tester.widget<MoButton>(find.byKey(const ValueKey('mo-dl-delete-confirm')));
    expect(confirm.label, '删除任务和文件');
    expect(confirm.kind, MoButtonKind.danger);
    expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-dl-delete-cancel'))).autofocus, isTrue);
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-cancel')));
    await tester.pumpAndSettle();
    expect(d.calls.where((c) => c.startsWith('delete')), isEmpty);

    await openMenu();
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-b2')));
    await tester.pumpAndSettle();
    // 已下完的：先确认，写分享率；删了不再做种。
    expect(find.text('删除这个任务？'), findsOneWidget);
    expect(find.text('分享率 0.00，已上传 0 B。删除后保留文件，停止做种。'), findsOneWidget);
    expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-dl-delete-confirm'))).label, '删除任务');
    expect(d.calls.where((c) => c.startsWith('delete')), isEmpty);
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-confirm')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('delete:b2:false'));
    expect(find.text('已删除任务，文件保留'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('已入库的任务：操作列和详情栏都有「播放」；入库的一集被连文件删时确认框多一句', (tester) async {
    final d = _FakeDownloads(list: _torrents, imports: {'b2': const MoImportOutcome(MoImportState.imported, relPath: '电影')});
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.byKey(const ValueKey('mo-dl-play-b2')), findsOneWidget);
    expect(find.text('已入库'), findsOneWidget);
    await tester.tap(find.text('[Other] Some Movie [BD 1080p]'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-dl-detail-play')), findsOneWidget);
    expect(find.text('入库'), findsOneWidget);
    // 详情栏「传输」有已上传和分享率（保证做种）。
    expect(find.text('已上传'), findsOneWidget);
    expect(find.text('分享率'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-more-b2')), matching: find.byIcon(Icons.more_horiz_rounded)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-dl-delete-files-b2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('媒体库里的这一集也会移除。'), findsOneWidget);
  });

  testWidgets('连不上：红色横幅说明后果，列表降到 50%，给「重试」', (tester) async {
    final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    // 横幅和中栏都写「下载器没有回应」。
    expect(find.text('下载器没有回应'), findsNWidgets(2));
    expect(find.textContaining('http://'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-dl-retry')));
    expect(d.calls, contains('load'));
  });

  testWidgets('限速模式：页头的图标开关，切换后按下去并写「限速中」', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.textContaining('限速中'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-dl-speed-limit')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('alt'));
    // 开着时页头数字后面「· 限速中」，限速键也变成带字的「限速中」（上传也被限制）。
    expect(find.textContaining('限速中'), findsNWidgets(2));
    expect(find.byType(MoIconButton).evaluate().where((e) => e.widget.key == const ValueKey('mo-dl-speed-limit')), isEmpty);
  });

  testWidgets('qBittorrent 在本机：连不上时字里不写地址；没入库的已完成任务给「打开位置」', (tester) async {
    final down = _LocalDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents);
    await _pump(tester, MoDownloadsPage(active: true, downloads: down));
    expect(find.text('下载器没有回应'), findsWidgets);
    expect(find.textContaining('127.0.0.1'), findsNothing);
    expect(find.textContaining('照常下载'), findsNothing);

    final up = _LocalDownloads(list: _torrents, imports: {'b2': const MoImportOutcome(MoImportState.unmapped)});
    await _pump(tester, MoDownloadsPage(active: true, downloads: up));
    expect(find.byKey(const ValueKey('mo-dl-open-b2')), findsOneWidget);
    expect(up.localFolderOfSync(_torrents[1]), '/downloads/电影/[Other] Some Movie [BD 1080p]');
  });

  testWidgets('添加对应：来源读不出来时写原因并给「重试」', (tester) async {
    final scope = _BrokenScope();
    await _pump(tester, MoPathMappingDialog(scope: scope, suggestions: const ['/downloads/']));
    expect(find.text('连不上'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-qbit-mapping-retry')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-qbit-mapping-retry')));
    await tester.pumpAndSettle();
    expect(scope.browsed, 2);
  });

  testWidgets('托管模式、qBittorrent 只是没在运行：中性横幅给「启动 qBittorrent」，速度和剩余写「—」', (tester) async {
    final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents)..managedFlag = true;
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.byKey(const ValueKey('mo-dl-banner-idle')), findsOneWidget);
    // 中栏的连接状态是灰点「qBittorrent 没有在运行」（不是黄点「未连接」）。
    expect(find.text('下载器没有在运行'), findsOneWidget); // 中栏
    expect(find.text('下载器没有在运行，任务未在下载'), findsOneWidget);
    expect(find.text('下载器没有回应'), findsNothing);
    expect(find.byKey(const ValueKey('mo-dl-banner')), findsNothing);
    expect(find.byKey(const ValueKey('mo-dl-retry')), findsNothing);
    // 连不上时不出「暂停」「继续」和更多菜单；靠本机文件的「打开位置」留着。
    expect(find.byKey(const ValueKey('mo-dl-pause-a1')), findsNothing);
    expect(find.byKey(const ValueKey('mo-dl-resume-c3')), findsNothing);
    expect(find.byKey(const ValueKey('mo-dl-row-more-a1')), findsNothing);
    // 不显示上一次的速度和剩余时间。
    expect(find.text('2.1 MB/s'), findsNothing);
    expect(find.textContaining('分钟'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-dl-start-qbit')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('startManaged'));
  });

  testWidgets('托管模式、启动失败：红横幅写原因，「重试」再启动一次', (tester) async {
    final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents)..managedFlag = true;
    d.managed.lastStartResult = MoQbitStartResult.timeout;
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.byKey(const ValueKey('mo-dl-banner')), findsOneWidget);
    expect(find.text('下载器启动失败：启动后没有响应'), findsOneWidget);
    // 启动失败只给「重试」，不给「检查设置」。
    expect(find.text('检查设置'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-dl-retry')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('startManaged'));
  });

  testWidgets('没有任务时不出排序，右栏正中是空状态和主按钮「添加下载」', (tester) async {
    final d = _FakeDownloads(list: const []);
    await _pump(tester, MoDownloadsPage(active: true, downloads: d));
    expect(find.text('排序'), findsNothing);
    expect(find.text('没有下载任务'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dl-empty-add')), findsOneWidget);
  });

  testWidgets('标题栏下载速度：有正在下载的任务才出现，连不上时不出现', (tester) async {
    final d = _FakeDownloads(list: _torrents);
    var tapped = 0;
    await _pump(tester, MoDownloadSpeedChip(downloads: d, onTap: () => tapped++));
    expect(find.text('↓ 3.2 MB/s'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-titlebar-speed')));
    expect(tapped, 1);
    d.conn = MoDownloadsConnection.unreachable;
    d.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-titlebar-speed')), findsNothing);
  });

  testWidgets('设置 → 下载器：下载器的文件不全时红横幅和红字，没有程序位置、去官网、打开 qBittorrent、反吸血卡片', (tester) async {
    final d = _FakeDownloads(conn: MoDownloadsConnection.unconfigured);
    final m = MoManagedQbit(
      apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
      secrets: MoSecretStore.memory(),
      dataDir: () async => Directory.systemTemp,
    );
    await tester.runAsync(() => m.install());
    final d2 = _FakeDownloads(conn: MoDownloadsConnection.unreachable, managed: m)..managedFlag = true;
    await _pump(tester, MoDownloaderSettingsPage(downloads: d2, managed: m, scope: _BrokenScope(), prefs: _prefs()));
    expect(d.connection, MoDownloadsConnection.unconfigured);
    expect(find.text('下载器的文件不全，重新安装摩多可以恢复'), findsOneWidget);
    expect(find.text('文件不全，无法启动'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dlset-banner-action-missing')), findsNothing);
    expect(find.textContaining('qBittorrent'), findsNothing);
    expect(find.text('去官网下载'), findsNothing);
    expect(find.text('程序位置'), findsNothing);
    expect(find.text('反吸血'), findsNothing);
    expect(find.textContaining('PeerBanHelper'), findsNothing);
    expect(find.text('添加对应'), findsWidgets);
    expect(find.text('把保存位置对应到媒体来源，下完才能入库'), findsOneWidget);
  });

  testWidgets('设置 → 下载器：在运行时绿点「在运行」和「重新启动」；运行一组四行；保存位置写剩余空间', (tester) async {
    final d = _LocalDownloads(conn: MoDownloadsConnection.connected);
    final p = _prefs();
    // 只用微任务，不用 runAsync（凭据存储的锁在 runAsync 里等不到）。
    await p.recordFresh(savePath: Directory.systemTemp.path, listenPort: 50000);
    await _pump(tester, MoDownloaderSettingsPage(downloads: d, scope: _BrokenScope(), prefs: p));
    expect(find.byKey(const ValueKey('mo-dlset-status-running')), findsOneWidget);
    expect(find.text('在运行'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dlset-status-action-running')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dlset-banner-running')), findsNothing);
    for (final t in ['随摩多启动', '关闭窗口后继续在后台运行', '开机时自动启动摩多', '边下边播', '未下完的文件另放一处']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('缩到系统托盘，下载、做种和远程访问不中断'), findsOneWidget);
    expect(find.text('更改只用于以后新加的任务，已有的任务不搬动'), findsOneWidget);
    expect(find.textContaining('qBittorrent'), findsNothing);
    expect(find.text('退出摩多时'), findsNothing);
  });

  testWidgets('程序目录写不进去、默认保存位置退回了别处：保存位置下面写明', (tester) async {
    final d = _LocalDownloads(conn: MoDownloadsConnection.connected);
    final p = _prefs();
    final dir = Directory.systemTemp.path;
    await p.recordFresh(savePath: dir, listenPort: 50000);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(MoManagedQbit.defaultSaveDirKey, dir);
    await sp.setString(MoManagedQbit.defaultSaveFallbackKey, r'C:\Program Files\Moduo\Anime');
    await _pump(tester, MoDownloaderSettingsPage(downloads: d, scope: _BrokenScope(), prefs: p));
    expect(find.byKey(const ValueKey('mo-dlset-save-fallback')), findsOneWidget);
    expect(find.text('程序目录不能写入，改用这里'), findsOneWidget);
    // 用户换了保存位置：不再写。
    await sp.remove(MoManagedQbit.defaultSaveFallbackKey);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, MoDownloaderSettingsPage(downloads: d, scope: _BrokenScope(), prefs: p));
    expect(find.byKey(const ValueKey('mo-dlset-save-fallback')), findsNothing);
  });

  testWidgets('老用户的保存位置不是 Anime 时多一行「改用」「不用」；改用后保存位置改成 Anime、记进媒体库、这一行消失', (tester) async {
    final root = (await tester.runAsync(() async => Directory.systemTemp.createTemp('moduo-anime-')))!;
    addTearDown(() => root.deleteSync(recursive: true));
    final program = Directory('${root.path}${Platform.pathSeparator}Moduo')..createSync();
    final m = MoManagedQbit(
      apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
      secrets: MoSecretStore.memory(),
      dataDir: () async => Directory('${root.path}${Platform.pathSeparator}data'),
      programDir: () => program.path,
      testProfile: () => false,
    );
    final d = _LocalDownloads(conn: MoDownloadsConnection.unconfigured);
    final p = _prefs();
    await p.recordFresh(savePath: '${root.path}${Platform.pathSeparator}data${Platform.pathSeparator}downloads', listenPort: 50000);
    final scope = _RecScope();
    await tester.runAsync(() async {
      await _pump(tester, MoDownloaderSettingsPage(downloads: d, managed: m, scope: scope, prefs: p));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final anime = MoManagedQbit.animeDirUnder(program.path);
    expect(find.byKey(const ValueKey('mo-dlset-anime-offer')), findsOneWidget);
    expect(find.text(r'可改为程序目录下的 dkp\anime 文件夹'), findsOneWidget);
    expect(find.text(anime), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('mo-dlset-anime-use')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(p.text('save_path'), anime, reason: '摩多记的那份改了；下载器没在运行，连上时整份送过去');
    expect(p.toApi({'save_path': p.text('save_path')})['save_path_changed_tmm_enabled'], isFalse, reason: '送过去时带「不搬」');
    expect(Directory(anime).existsSync(), isTrue);
    expect(scope.added, [anime], reason: '记进来源列表、算进扫描范围（不扫）');
    expect(find.byKey(const ValueKey('mo-dlset-anime-offer')), findsNothing);
  });

  testWidgets('保存位置不是 Anime 时点「不用」：这一行消失，以后不再出现', (tester) async {
    final root = (await tester.runAsync(() async => Directory.systemTemp.createTemp('moduo-anime-')))!;
    addTearDown(() => root.deleteSync(recursive: true));
    final program = Directory('${root.path}${Platform.pathSeparator}Moduo')..createSync();
    MoManagedQbit managed() => MoManagedQbit(
          apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
          secrets: MoSecretStore.memory(),
          dataDir: () async => Directory('${root.path}${Platform.pathSeparator}data'),
          programDir: () => program.path,
          testProfile: () => false,
        );
    final d = _LocalDownloads(conn: MoDownloadsConnection.unconfigured);
    final p = _prefs();
    await p.recordFresh(savePath: root.path, listenPort: 50000);
    await tester.runAsync(() async {
      await _pump(tester, MoDownloaderSettingsPage(downloads: d, managed: managed(), scope: _BrokenScope(), prefs: p));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('mo-dlset-anime-decline')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-dlset-anime-offer')), findsNothing);
    expect(p.text('save_path'), root.path, reason: '保存位置不变');
    expect(Directory(MoManagedQbit.animeDirUnder(program.path)).existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await _pump(tester, MoDownloaderSettingsPage(downloads: d, managed: managed(), scope: _BrokenScope(), prefs: p));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-dlset-anime-offer')), findsNothing, reason: '以后不再出现');
  });

  testWidgets('设置 → 下载器：在运行却不回应：红横幅「下载器没有回应」带「重新启动」，状态行红字', (tester) async {
    final d = _LocalDownloads(conn: MoDownloadsConnection.authFailed);
    await _pump(tester, MoDownloaderSettingsPage(downloads: d, scope: _BrokenScope(), prefs: _prefs()));
    expect(find.text('下载器没有回应'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dlset-banner-action-unresponsive')), findsOneWidget);
    expect(find.text('没有回应'), findsOneWidget);
    expect(find.textContaining('WebUI'), findsNothing);
  });

  testWidgets('添加下载：粘贴磁链后先显示认出来的番和集，开始下载时带上标签', (tester) async {
    final d = _FakeDownloads(list: const []);
    await _pump(tester, MoAddDownloadDialog(downloads: d));
    final field = find.descendant(of: find.byKey(const ValueKey('mo-dl-add-magnet')), matching: find.byType(EditableText));
    await tester.enterText(field, 'magnet:?xt=urn:btih:${'ab' * 20}&dn=%5BGroup%5D%20Kusuriya%20no%20Hitorigoto%20-%2004');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('识别为 药屋少女的呢喃 第三季 第 4 集'), findsOneWidget);
    expect(find.text('不对，手动选'), findsOneWidget);
    // 下载-按番剧分文件夹：认出了番，显示的就是最终的保存位置（默认保存位置 + 这部番的文件夹）。
    expect(find.text('/downloads/药屋少女的呢喃 第三季'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-dl-add-start')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('add:moduo,bgm:568244,ep:4:/downloads/药屋少女的呢喃 第三季'));
  });

  testWidgets('添加下载：用户自己改了保存位置就照用，不再跟着认出的番换；没认出来时显示默认保存位置', (tester) async {
    final d = _FakeDownloads(list: const []);
    await _pump(tester, MoAddDownloadDialog(downloads: d));
    final magnet = find.descendant(of: find.byKey(const ValueKey('mo-dl-add-magnet')), matching: find.byType(EditableText));
    final path = find.descendant(of: find.byKey(const ValueKey('mo-dl-add-path')), matching: find.byType(EditableText));
    await tester.enterText(magnet, 'magnet:?xt=urn:btih:${'cd' * 20}&dn=Something%20Else%20-%2001');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('/downloads/'), findsOneWidget, reason: '没认出来：默认那一层');
    await tester.enterText(path, '/mine');
    await tester.enterText(magnet, 'magnet:?xt=urn:btih:${'ab' * 20}&dn=%5BGroup%5D%20Kusuriya%20no%20Hitorigoto%20-%2004');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('识别为 药屋少女的呢喃 第三季 第 4 集'), findsOneWidget);
    expect(find.text('/mine'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-dl-add-start')));
    await tester.pumpAndSettle();
    expect(d.calls, contains('add:moduo,bgm:568244,ep:4:/mine'));
  });

  group('订阅分页', () {
    testWidgets('还没有订阅源：空状态和主按钮，分页那一行不再放重复的「添加订阅源」', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: _FakeFeeds([])));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('还没有订阅源'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-add-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-add-open')), findsNothing);
      // 任务分页的筛选片不出现在订阅分页。
      expect(find.byKey(const ValueKey('mo-dl-filter-all')), findsNothing);
    });

    testWidgets('订阅源列表和按作品分组的条目：失败时留着上次的条目、「刷新」变「重试」；已添加的不出「下载」', (tester) async {
      final items = _feedItems();
      final added = MoQbitTorrent(hash: items.first.infoHash!, name: items.first.title, state: 'downloading', progress: 0.1, size: 1);
      final d = _FakeDownloads(list: [..._torrents, added]);
      final feeds = _FakeFeeds([
        MoFeedView(feed: _feed('a', label: '示例订阅源'), items: items),
        MoFeedView(
            feed: _feed('b', host: 'feed.example.org', error: 'timeout', lastOk: DateTime(2026, 11, 14, 10, 32)),
            items: items.take(2).toList()),
      ]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-feed-add-open')), findsOneWidget);
      expect(find.text('示例订阅源'), findsOneWidget);
      expect(find.textContaining('rss.example.com'), findsWidgets);
      expect(find.textContaining('刷新失败：20 秒无响应'), findsOneWidget);
      expect(find.textContaining('显示 11 月 14 日 10:32 的 2 条'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-feed-refresh-b')), matching: find.text('重试')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-feed-refresh-a')), matching: find.text('刷新')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-filter')), findsOneWidget);
      // 同一个种子在两个订阅源里都有：合成一条。
      expect(find.textContaining('订阅源里的条目 · 7 条'), findsOneWidget);
      // 第一组展开：药屋，第 54 集在最上面；第一条已经有任务了。
      expect(find.text('Kusuriya no Hitorigoto'), findsOneWidget);
      expect(find.text('第 54 集'), findsWidgets);
      expect(find.text('已添加'), findsWidgets);
      expect(find.byKey(ValueKey('mo-feed-download-${items.first.keyHash}')), findsNothing);
      expect(find.byKey(ValueKey('mo-feed-download-${items[2].keyHash}')), findsOneWidget);
      // 第二组默认收着，点卡片头展开。
      expect(find.text('Frieren'), findsOneWidget);
      expect(find.byKey(ValueKey('mo-feed-item-${items[4].keyHash}')), findsNothing);
      await tester.tap(find.text('Frieren'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('mo-feed-item-${items[4].keyHash}')), findsOneWidget);
      // 刷新、删除（要确认）。
      await tester.tap(find.byKey(const ValueKey('mo-feed-refresh-a')));
      await tester.pumpAndSettle();
      expect(feeds.calls, contains('refresh:a'));
      await tester.tap(find.byKey(const ValueKey('mo-feed-delete-b')));
      await tester.pumpAndSettle();
      expect(find.text('删除这个订阅源？'), findsOneWidget);
      // 引号里写这一行的名字。
      expect(find.textContaining('将删除「feed.example.org」'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-confirm-ok')));
      await tester.pumpAndSettle();
      expect(feeds.calls, contains('remove:b'));
    });

    testWidgets('「下载」打开添加下载：只显示条目标题和订阅源，不显示地址', (tester) async {
      final items = _feedItems();
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: items)]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-feed-download-${items.first.keyHash}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-add-preset')), findsOneWidget);
      expect(find.text('来自订阅源 rss.example.com'), findsOneWidget);
      expect(find.text('要下载的条目'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-add-magnet')), findsNothing);
      expect(find.textContaining('magnet:'), findsNothing);
      expect(find.textContaining('key='), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-dl-add-start')));
      await tester.pumpAndSettle();
      expect(d.calls.where((c) => c.startsWith('add:')), hasLength(1));
    });

    testWidgets('这次打开后还没拉过的订阅源：写在它自己那一行；条目区全空时一行提示', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a', label: '示例订阅源'))]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.textContaining('本次启动后未拉取'), findsOneWidget);
      expect(find.textContaining('上次拉取 11 月 14 日 12:00'), findsOneWidget);
      expect(find.text('暂无条目，点「刷新」拉取'), findsOneWidget);
    });

    testWidgets('连不上 qBittorrent：出和任务分页同一条横幅，条目照常能看，不出「下载」', (tester) async {
      final items = _feedItems();
      final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: items)]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-banner')), findsOneWidget);
      expect(find.text('Kusuriya no Hitorigoto'), findsOneWidget);
      expect(find.byKey(ValueKey('mo-feed-download-${items.first.keyHash}')), findsNothing);
    });

    testWidgets('添加订阅源：地址显示成圆点，下面写主机名；http 提示；出错不关、写原因、按钮变「重试」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([])..addError = const MoFeedException(MoFeedErrorKind.http, status: 403);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-feed-add-empty')));
      await tester.pumpAndSettle();
      final field = find.descendant(of: find.byKey(const ValueKey('mo-feed-url')), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(field.first).obscureText, isTrue);
      await tester.enterText(field.first, 'http://rss.example.com/feed?key=secret-passkey-123');
      await tester.pumpAndSettle();
      expect(find.text('主机：rss.example.com'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-http-note')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-feed-add')));
      await tester.pumpAndSettle();
      expect(find.text('rss.example.com 拒绝访问（403），密钥可能已失效'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-feed-add')), matching: find.text('重试')), findsOneWidget);
      feeds.addError = null;
      await tester.tap(find.byKey(const ValueKey('mo-feed-add')));
      await tester.pumpAndSettle();
      expect(find.text('新订阅源'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-url')), findsNothing);
      // 提示条自己消失。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });

  group('连不上时带「网络设置」', () {
    testWidgets('订阅源那一行：连不上的带「网络设置」，对方回错误的不带', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([
        MoFeedView(feed: _feed('a', error: 'hostNotFound'), items: _feedItems()),
        MoFeedView(feed: _feed('b', host: 'feed.example.org', error: 'http:404'), items: _feedItems()),
      ]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      final rowA = find.byKey(const ValueKey('mo-feed-row-a'));
      final rowB = find.byKey(const ValueKey('mo-feed-row-b'));
      expect(find.descendant(of: rowA, matching: find.byKey(const ValueKey('mo-net-settings'))), findsOneWidget);
      expect(find.descendant(of: rowB, matching: find.byKey(const ValueKey('mo-net-settings'))), findsNothing);
    });

    testWidgets('添加订阅源连不上：原因后面说「多半是网络问题，或者需要代理」，提一句别的域名，给「去网络设置」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([])..addError = const MoFeedException(MoFeedErrorKind.timeout);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-feed-add-empty')));
      await tester.pumpAndSettle();
      final field = find.descendant(of: find.byKey(const ValueKey('mo-feed-url')), matching: find.byType(EditableText));
      await tester.enterText(field.first, 'https://rss.example.com/feed?key=secret-passkey-123');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-feed-add')));
      await tester.pumpAndSettle();
      expect(find.text('连不上 rss.example.com：20 秒无响应，可能需要代理'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-other-domain')), findsOneWidget);
      expect(find.widgetWithText(MoButton, '去网络设置'), findsOneWidget);
      // 改了地址，提示收起来。
      await tester.enterText(field.first, 'https://rss.example.com/feed?key=other');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-feed-other-domain')), findsNothing);
    });

    testWidgets('添加下载时取不到种子文件：写主机名不写地址；连不上的带「网络设置」', (tester) async {
      final d = _FakeDownloads(list: const [])
        ..addError = const MoTorrentFetchException(MoTorrentFetchErrorKind.unreachable);
      final items = _feedItems();
      final torrentOnly = items.firstWhere((i) => i.magnet == null && i.torrentUrl != null);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: [torrentOnly])]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-feed-download-${torrentOnly.keyHash}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-dl-add-start')));
      await tester.pumpAndSettle();
      expect(find.text('取不到种子文件：连不上 rss.example.com，可能需要代理'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-net-settings')), findsOneWidget);
      expect(find.textContaining('key='), findsNothing);

      d.addError = const MoTorrentFetchException(MoTorrentFetchErrorKind.notTorrent);
      await tester.tap(find.byKey(const ValueKey('mo-dl-add-start')));
      await tester.pumpAndSettle();
      expect(find.text('取不到种子文件：rss.example.com 返回的不是种子文件'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-net-settings')), findsNothing);
    });
  });

  group('连接诊断和补充 Tracker', () {
    const firewalled = MoNetDiagnosis(
      reachability: MoReachability.firewalled,
      dhtNodes: 312,
      headline: MoDiagText.headlineProxy,
      items: [
        MoDiagItem(id: 'reach', dot: MoDiagDot.warning, name: '入站连接', result: '外网连不进来', advice: [
          '在光猫和路由器的 IPv6 防火墙放行端口 51413',
          '无公网地址且无 IPv6 时无法解决',
        ]),
        MoDiagItem(id: 'dht', dot: MoDiagDot.ok, name: 'DHT', result: '312 个节点'),
      ],
    );

    testWidgets('页头的诊断键：有问题时带黄点，提示写结论；点开是右边的侧栏，和任务详情只开一个', (tester) async {
      final d = _DiagDownloads(list: _torrents)..diag = firewalled;
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: _FakeFeeds([])));
      expect(find.byKey(const ValueKey('mo-dl-diag')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-diag-dot')), findsOneWidget);
      expect(find.byTooltip('连接诊断：BT 连接走代理'), findsOneWidget);
      // 先开一个任务详情，再点诊断：详情换成诊断。
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-a1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-dl-diag')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-a1')), findsNothing);
      expect(find.byKey(const ValueKey('mo-dl-diag-panel')), findsOneWidget);
      expect(d.calls, contains('prefs'));
      expect(find.text(MoDiagText.headlineProxy), findsOneWidget);
      expect(find.text('检查项'), findsOneWidget);
      expect(find.text('外网连不进来'), findsOneWidget);
      expect(find.textContaining('端口 51413'), findsOneWidget);
      expect(find.text(MoDiagText.footer), findsOneWidget);
      expect(find.text('刚刚检查'), findsOneWidget);
      // 重新检查再读一次设置。
      d.calls.clear();
      await tester.tap(find.byKey(const ValueKey('mo-dl-diag-recheck')));
      await tester.pumpAndSettle();
      expect(d.calls, contains('prefs'));
      // 点任务：诊断换成详情。
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-diag-panel')), findsNothing);
    });

    testWidgets('一切正常：没有黄点，侧栏写「连接正常。」；连不上 qBittorrent 时没有这个键', (tester) async {
      final d = _DiagDownloads(list: _torrents);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: _FakeFeeds([])));
      expect(find.byKey(const ValueKey('mo-dl-diag-dot')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-dl-diag')));
      await tester.pumpAndSettle();
      expect(find.text('连接正常'), findsOneWidget);
      d.conn = MoDownloadsConnection.unreachable;
      d.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-diag')), findsNothing);
    });

    testWidgets('详情：一直没有速度时进度下面一条黄色说明，「连接诊断」可以点；Tracker 只写主机名，原话照写', (tester) async {
      final d = _DiagDownloads(list: _torrents)
        ..diag = firewalled
        ..stall = const MoStallDiagnosis(MoStallReason.trackersFailed, '可以「补充 Tracker」，或查看「连接诊断」')
        ..rows = [
          const MoQbitTracker(url: '** [DHT] **', state: MoTrackerState.working),
          const MoQbitTracker(url: 'udp://dead.example.test:1337/announce?passkey=secret', state: MoTrackerState.notWorking),
          const MoQbitTracker(url: 'https://bt.example.test/announce', state: MoTrackerState.trackerError, message: 'torrent not registered'),
          const MoQbitTracker(url: 'http://ok.example.test/announce', state: MoTrackerState.working, seeds: 31, leeches: 4),
        ];
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: _FakeFeeds([])));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集').first);
      await tester.pumpAndSettle();
      expect(find.text('长时间无速度：Tracker 全部失败'), findsOneWidget);
      expect(find.text('Tracker'), findsOneWidget);
      expect(find.text('ok.example.test'), findsOneWidget);
      expect(find.text('做种 31 · 下载 4'), findsOneWidget);
      expect(find.text('Tracker 返回：torrent not registered'), findsOneWidget);
      expect(find.text('返回错误'), findsOneWidget);
      expect(find.textContaining('passkey'), findsNothing);
      expect(find.textContaining('DHT]'), findsNothing);
      expect(find.textContaining('全网：做种'), findsOneWidget);
      // 正常的排在最前面。
      final okY = tester.getTopLeft(find.text('ok.example.test')).dy;
      final deadY = tester.getTopLeft(find.text('dead.example.test')).dy;
      expect(okY, lessThan(deadY));
      // 点说明里的「连接诊断」：侧栏换成诊断。
      await tester.tapOnText(find.textRange.ofSubstring('连接诊断'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-diag-panel')), findsOneWidget);
    });

    testWidgets('补充 Tracker：公开的点了直接加；私有的不出键；不知道是不是私有时禁用；没地址时提示去设置', (tester) async {
      final d = _DiagDownloads(list: _torrents)..rows = const [];
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: _FakeFeeds([])));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-dl-trackers-supplement')));
      await tester.pumpAndSettle();
      expect(d.calls, contains('supplement:a1'));
      expect(find.text('已添加 18 个 Tracker'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      d.result = const MoSupplementResult(MoSupplementOutcome.emptyList);
      await tester.tap(find.byKey(const ValueKey('mo-dl-trackers-supplement')));
      await tester.pumpAndSettle();
      expect(find.text('还没有 Tracker 地址'), findsOneWidget);
      expect(find.text('去设置'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 关掉再打开详情，换成私有、不知道两种。
      Future<void> reopen() async {
        await tester.tap(find.byKey(const ValueKey('mo-dl-detail-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集').first);
        await tester.pumpAndSettle();
      }

      d.elig = MoTrackerEligibility.private;
      await reopen();
      expect(find.byKey(const ValueKey('mo-dl-trackers-supplement')), findsNothing);
      expect(find.text('私有种子，不补充'), findsOneWidget);

      d.elig = MoTrackerEligibility.unknown;
      await reopen();
      final btn = tester.widget<MoButton>(find.byKey(const ValueKey('mo-dl-trackers-supplement')));
      expect(btn.onTap, isNull);
      expect(find.byTooltip('获取种子信息后才能补充'), findsOneWidget);
    });

    testWidgets('设置里的「补充 Tracker」：默认关；开了而没有地址时黄字；不像地址的行离开时去掉；点公开列表只填地址不联网；更新替换上面的', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final fetched = <Uri>[];
      var fail = false;
      await _pump(
        tester,
        SingleChildScrollView(
          child: MoTrackerSettingsSection(fetch: (u) async {
            fetched.add(u);
            if (fail) throw const MoTrackerListFetchException('连不上 lists.example.test', connectivity: true);
            return ['udp://a.example.test:1337/announce', 'http://b.example.test/announce'];
          }),
        ),
      );
      final sw = tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-trackers-auto')));
      expect(sw.value, isFalse);
      await tester.tap(find.byKey(const ValueKey('mo-trackers-auto')));
      await tester.pumpAndSettle();
      expect(await MoTrackerSettings().enabled(), isTrue);
      expect(find.text('地址列表为空'), findsOneWidget);

      final list = find.descendant(of: find.byKey(const ValueKey('mo-trackers-list')), matching: find.byType(EditableText));
      await tester.enterText(list, 'udp://x.example.test:80/announce\nnot a tracker\nftp://y.example.test\n');
      await tester.pumpAndSettle();
      expect(find.text('地址列表为空'), findsNothing);
      // 离开文本框：去掉两行，保存。
      await tester.tap(find.byKey(const ValueKey('mo-trackers-url')));
      await tester.pumpAndSettle();
      expect(find.text('已移除 2 行无效地址'), findsOneWidget);
      expect(await MoTrackerSettings().list(), ['udp://x.example.test:80/announce']);

      await tester.tap(find.byKey(ValueKey('mo-trackers-preset-${MoTrackerListPreset.all.first.name}')));
      await tester.pumpAndSettle();
      expect(fetched, isEmpty);
      final url = tester.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('mo-trackers-url')), matching: find.byType(EditableText)));
      expect(url.controller.text, MoTrackerListPreset.all.first.url);
      expect(find.textContaining('列表未经摩多验证'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mo-trackers-update')));
      await tester.pumpAndSettle();
      expect(fetched.single.toString(), MoTrackerListPreset.all.first.url);
      expect(await MoTrackerSettings().list(), ['udp://a.example.test:1337/announce', 'http://b.example.test/announce']);
      expect(find.text('已更新，共 2 个'), findsOneWidget);
      expect(find.textContaining('共 2 个 ·'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 失败：红字、带「网络设置」，上面的地址不动。
      fail = true;
      await tester.tap(find.byKey(const ValueKey('mo-trackers-update')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-trackers-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-net-settings')), findsOneWidget);
      expect(await MoTrackerSettings().list(), hasLength(2));
    });
  });

  group('订阅和记录分页', () {
    testWidgets('没有订阅：中栏写「还没有订阅」；「订阅源」切到订阅源', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      expect(find.text('还没有订阅'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('Kusuriya no Hitorigoto'), findsOneWidget);
    });

    testWidgets('订阅这部：认出是哪部番、默认勾上条目最多的字幕组和它的分辨率、自动下载默认开；订阅后变「已订阅」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-feed-subscribe-0')));
      await tester.pumpAndSettle();
      expect(find.text('订阅 药屋少女的呢喃 第三季'), findsOneWidget);
      expect(tester.widget<MoPickTile>(find.byKey(const ValueKey('mo-sub-auto'))).value, isTrue);
      expect(tester.widget<MoAiredTile>(find.byKey(const ValueKey('mo-sub-aired'))).value, isTrue);
      expect(find.text('订阅并下载 3 集'), findsOneWidget);
      // 累计上限收在「更多条件」里。
      expect(find.textContaining('自动下载累计'), findsNothing);
      expect(find.textContaining('保存路径未对应到来源'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
      await tester.pumpAndSettle();
      expect(subs.created.single, 'Kusuriya no Hitorigoto|Group|1080p|568244');
      expect(subs.subscriptions.single.rule.auto, isTrue);
      expect(subs.subscriptions.single.rule.autoSince, isNotNull);
      expect(subs.downloaded, 3);
      expect(find.text('已订阅 药屋少女的呢喃 第三季，添加了 3 个任务'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-subscribed-0')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('订阅这部时连不上 Bangumi：写「连不上 Bangumi」，带「网络设置」和「选一个」，照常能订阅', (tester) async {
      final d = _FakeDownloads(list: const [])
        ..guessUnreachable = true
        ..online = true;
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-feed-subscribe-0')));
      await tester.pumpAndSettle();
      final block = find.byKey(const ValueKey('mo-sub-subject'));
      expect(find.descendant(of: block, matching: find.text('连不上 Bangumi')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.byKey(const ValueKey('mo-net-settings'))), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('选择')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
      await tester.pumpAndSettle();
      expect(subs.created.single, endsWith('|null'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('订阅列表和详情：还没下的条数、勾选下载、试运行写原因；记录分页', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      // 原来那条「摩多不会自动下载」的横幅换成自动下载的总开关卡片（默认开着，这条订阅自己没开）。
      expect(find.text('摩多不会自动下载。订阅帮你把订阅源里新出的集挑出来，下不下由你点。'), findsNothing);
      expect(find.text(MoAutoText.onNone), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-auto-master')), findsOneWidget);
      // Group 的 54、53 会下；52v2 只有种子地址也算，52 那集只有 v2，所以也会下。
      expect(find.text('3 集未下载'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${subs.subscriptions.single.id}')));
      await tester.pumpAndSettle();
      expect(find.text('匹配的条目 · 3 条 · 3 集未下载'), findsOneWidget);
      expect(find.text('下载选中的 3 条'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-sub-download')));
      await tester.pumpAndSettle();
      expect(subs.downloaded, 3);
      expect(find.text('已添加 3 个任务'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      // 试运行：别的字幕组写「不合规则：字幕组」。
      await tester.tap(find.byKey(const ValueKey('mo-sub-dryrun')));
      await tester.pumpAndSettle();
      expect(find.text('按当前规则预览，不会添加任务'), findsOneWidget);
      expect(find.text('不匹配：字幕组'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-dry-close')));
      await tester.pumpAndSettle();
      // 记录分页。
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-records')));
      await tester.pumpAndSettle();
      expect(find.text('已添加'), findsNWidgets(4));
      expect(find.text('保留 90 天'), findsOneWidget);
      expect(find.text('已跳过'), findsOneWidget); // 筛选片放出来了
    });
  });

  group('从找番订阅', () {
    MoFeed site(String id, String group, {String? error}) => MoFeed(
          id: id,
          host: 'mikanani.me',
          secretKey: 'k-$id',
          origin: 'site:mikan',
          siteKey: 'mikan:4061:$id',
          siteName: group,
          lastFetch: DateTime(2026, 11, 14, 12),
          lastOk: DateTime(2026, 11, 14, 12),
          lastError: error,
          failures: error == null ? 0 : 1,
          createdAt: DateTime(2026, 11, 14),
          updatedAt: DateTime(2026, 11, 14),
        );

    testWidgets('订阅源分页：来自找番的单独一张卡片，默认收起；展开后写「蜜柑计划 · 字幕组」和番名，不写地址和主机名，没有删除键', (tester) async {
      final d = _FakeDownloads(list: const []);
      final items = _feedItems();
      final feeds = _FakeFeeds([
        MoFeedView(feed: _feed('a', label: '示例订阅源'), items: items),
        MoFeedView(feed: site('s1', '喵萌奶茶屋'), items: items.take(3).toList()),
        MoFeedView(feed: site('s2', 'LoliHouse', error: 'unreachable'), items: null),
      ]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: '某暗部的少女共栖', subjectId: 537738, feedIds: const ['s1'], aliases: const ['x'], feedScoped: true);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('来自番剧页'), findsOneWidget);
      expect(find.text('2 个 · 随订阅添加和删除'), findsOneWidget);
      expect(find.text('蜜柑计划 · 喵萌奶茶屋'), findsNothing, reason: '默认收起');
      // 下面的条目和「订阅源」下拉只管粘贴的。
      expect(find.byKey(const ValueKey('mo-feed-filter')), findsNothing);
      expect(find.textContaining('订阅源里的条目 · 7 条'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-feed-sites')));
      await tester.pumpAndSettle();
      expect(find.text('蜜柑计划 · 喵萌奶茶屋'), findsOneWidget);
      expect(find.textContaining('某暗部的少女共栖 · '), findsOneWidget);
      expect(find.textContaining('刷新失败：连不上 mikanani.me'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-feed-refresh-s2')), matching: find.text('重试')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-feed-delete-s1')), findsNothing);
      final row = find.byKey(const ValueKey('mo-feed-site-s1'));
      expect(find.descendant(of: row, matching: find.textContaining('mikanani.me')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-feed-refresh-s1')));
      await tester.pumpAndSettle();
      expect(feeds.calls, contains('refresh:s1'));
      // 「查看订阅」去那条订阅的详情。
      await tester.tap(find.byKey(const ValueKey('mo-feed-site-sub-s1')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('mo-sub-detail-${subs.subscriptions.single.id}')), findsOneWidget);
    });

    testWidgets('只有来自找番的、没有粘贴的：上面是来自找番的卡片，下面照旧是「还没有订阅源」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: site('s1', '喵萌奶茶屋'), items: const [])]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('来自番剧页'), findsOneWidget);
      expect(find.text('还没有订阅源'), findsOneWidget);
    });

    testWidgets('订阅详情：来源写「蜜柑计划」，有「在找番里打开」；编辑规则没有字幕组和订阅源，换成只读的来源一行，番剧不能换', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: site('s1', '喵萌奶茶屋'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(
          title: '某暗部的少女共栖', subjectId: 568244, feedIds: const ['s1'], aliases: const ['x'], groups: const ['喵萌奶茶屋'], feedScoped: true);
      final opened = <MoSubscription>[];
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs, onOpenInDiscover: opened.add));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${subs.subscriptions.single.id}')));
      await tester.pumpAndSettle();
      expect(find.text('蜜柑计划', findRichText: true), findsOneWidget);
      expect(find.text('1 个订阅源'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-sub-open-discover')));
      expect(opened.single.id, subs.subscriptions.single.id);
      await tester.tap(find.byKey(const ValueKey('mo-sub-edit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-sub-site-source')), findsOneWidget);
      expect(find.text('蜜柑计划 · 喵萌奶茶屋'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-sub-group-')), findsNothing);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('mo-sub-feed-')), findsNothing);
      expect(find.text('更换'), findsNothing);
      expect(find.byKey(const ValueKey('mo-sub-cap')), findsOneWidget, reason: '其余一样');
    });

    testWidgets('订阅详情的匹配表：从找番建的订阅写订阅源的组名（标题里常认不准），完整标题只在悬停提示里', (tester) async {
      final d = _FakeDownloads(list: const []);
      final item = MoFeedItem(
        title: '★10月新番★[某暗部的少女共栖][06][1080p][简日双语]',
        guid: 'x',
        magnet: 'magnet:?xt=urn:btih:${'a' * 40}',
        published: DateTime(2026, 11, 14, 9),
      );
      final feeds = _FakeFeeds([MoFeedView(feed: site('s1', '喵萌奶茶屋'), items: [item])]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: '某暗部的少女共栖', subjectId: 568244, feedIds: const ['s1'], aliases: const ['x'], groups: const ['喵萌奶茶屋'], feedScoped: true);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${subs.subscriptions.single.id}')));
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('mo-sub-match-${item.keyHash}'));
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('喵萌奶茶屋')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text(item.title)), findsNothing);
    });

    testWidgets('订阅详情：合集排在最下面，状态写「合集」，默认不勾、不算进条数；自己勾了照样能下', (tester) async {
      final d = _FakeDownloads(list: const []);
      MoFeedItem one(String title, int day) =>
          MoFeedItem(title: title, guid: title, magnet: 'magnet:?xt=urn:btih:${(title.hashCode & 0xffffff).toRadixString(16).padLeft(40, '0')}', published: DateTime(2026, 11, day));
      final single = one('[Group] Show 88 - 02 [1080p]', 10);
      final wrong = one('[Group] Show 88 [01-12 合集][1080p]', 12);
      final range = one('[Group] Show 88 [01-12][1080p]', 13);
      final feeds = _FakeFeeds([MoFeedView(feed: site('s1', 'Group'), items: [range, wrong, single])]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: 'Show 88', subjectId: 568244, feedIds: const ['s1'], aliases: const ['Show 88'], groups: const ['Group'], feedScoped: true);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${subs.subscriptions.single.id}')));
      await tester.pumpAndSettle();
      Finder row(MoFeedItem i) => find.byKey(ValueKey('mo-sub-match-${i.keyHash}'));
      String status(MoFeedItem i) => tester.widget<Text>(find.byKey(ValueKey('mo-sub-status-${i.keyHash}'))).data!;
      bool checked(MoFeedItem i) => tester.widget<MoCheckBox>(find.descendant(of: row(i), matching: find.byType(MoCheckBox))).value;
      expect(tester.widget<Text>(find.byKey(const ValueKey('mo-sub-matched-title'))).data, '匹配的条目 · 1 条 · 1 集未下载');
      expect([for (final i in [single, range, wrong]) status(i)], ['未下载', '合集', '合集']);
      expect([for (final i in [single, range, wrong]) checked(i)], [true, false, false]);
      expect(tester.getTopLeft(row(single)).dy, lessThan(tester.getTopLeft(row(wrong)).dy));
      expect(find.descendant(of: row(range), matching: find.text('第 1–12 集')), findsOneWidget);
      expect(find.descendant(of: row(wrong), matching: find.textContaining('第 ')), findsNothing, reason: '88 是名字里的数');
      expect(moSkipText(MoSkipReason.notMatching, 'batch'), '不匹配：合集');
      await tester.tap(find.byKey(const ValueKey('mo-sub-pick-notyet')));
      await tester.pumpAndSettle();
      expect(checked(wrong), isFalse, reason: '「选中未下载的」不带合集');
      await tester.tap(row(wrong));
      await tester.pumpAndSettle();
      expect(find.text('下载选中的 2 条'), findsOneWidget);
    });

    testWidgets('记录：另一条订阅下过的写「跳过：另一条订阅已下载本集」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      final it = _feedItems().first;
      subs._records.add(MoItemRecord(
        feedId: 'a',
        keyHash: it.keyHash,
        title: it.title,
        ruleId: subs.subscriptions.single.id,
        state: 'skipped',
        reason: 'otherSubscription:r9',
        seenAt: DateTime(2026, 11, 14),
        actedAt: DateTime(2026, 11, 14),
      ));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-records')));
      await tester.pumpAndSettle();
      expect(find.text('跳过：另一条订阅已下载本集'), findsOneWidget);
      expect(moSkipText(MoSkipReason.otherSubscription), '另一条订阅已下载本集');
    });
  });

  group('三栏', () {
    Future<void> pumpAt(WidgetTester tester, Widget child, Size size, {MoNav? nav}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final body = nav == null ? child : MoNavScope(nav: nav, child: child);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: body)));
      await tester.pumpAndSettle();
    }

    testWidgets('中栏：连接状态一行、等宽的「添加下载」、任务四行带数量，「出错」是 0 时不出', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      expect(find.textContaining('↓ 3.2 MB/s · ↑ 420 KB/s'), findsOneWidget); // 放不下时去掉「qBittorrent · 」
      expect(find.byKey(const ValueKey('mo-dl-tab-tasks')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-filter-downloading')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-filter-seeding')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-filter-error')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-dl-tab-tasks')), matching: find.text('3')), findsOneWidget);
      // 「添加下载」和中栏的行一样宽。
      final add = tester.getRect(find.byKey(const ValueKey('mo-dl-add')));
      final row = tester.getRect(find.byKey(const ValueKey('mo-dl-tab-tasks')));
      expect(add.left, closeTo(row.left, 1));
      expect(add.right, closeTo(row.right, 1));
      // 右栏页头写选的是哪一种和数量。
      expect(find.text('全部任务'), findsOneWidget);
      expect(find.text('3 个 · 1 个在下载'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-dl-filter-seeding')));
      await tester.pumpAndSettle();
      expect(find.text('全部任务'), findsNothing);
      expect(find.text('1 个'), findsOneWidget);
    });

    testWidgets('「出错」有任务时才出，数字是红的', (tester) async {
      final d = _FakeDownloads(list: [..._torrents, const MoQbitTorrent(hash: 'e4', name: 'Broken', state: 'error', size: 1, addedOn: 1)]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      final row = find.byKey(const ValueKey('mo-dl-filter-error'));
      expect(row, findsOneWidget);
      final count = tester.widget<Text>(find.descendant(of: row, matching: find.text('1')));
      expect(count.style?.color, isNot(equals(tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('mo-dl-tab-tasks')), matching: find.text('4'))).style?.color)));
    });

    testWidgets('任务详情：宽窗口停在右边（去掉速度、剩余两列），窄窗口盖在列表上；Esc 关掉', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d), const Size(1440, 900));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-a1')), findsOneWidget);
      expect(find.text('速度'), findsNothing);
      expect(find.ancestor(of: find.byKey(const ValueKey('mo-dl-panel')), matching: find.byType(Stack)), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-a1')), findsNothing);

      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d), const Size(1200, 800));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-a1')), findsOneWidget);
      // 盖住的时候列表不动：速度列还在。
      expect(find.text('速度'), findsOneWidget);
      final panel = tester.getRect(find.byKey(const ValueKey('mo-dl-panel')));
      expect(panel.width, 360);
      await tester.tap(find.byKey(const ValueKey('mo-dl-detail-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-panel')), findsNothing);

      // 960：表格放不下速度、剩余两列，去掉（不溢出）。
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d), const Size(960, 600));
      expect(find.text('速度'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有海报的占位看得见（认不出的放文件图标）；中栏 224 宽时连接状态去掉「qBittorrent · 」', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d), const Size(960, 600));
      // a1 认出来了、没有海报：空的占位；b2、c3 认不出：文件图标。
      expect(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-a1')), matching: find.byKey(const ValueKey('mo-dl-poster-empty'))), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-b2')), matching: find.byKey(const ValueKey('mo-dl-poster-file'))), findsOneWidget);
      final box = tester.widget<Container>(find.descendant(of: find.byKey(const ValueKey('mo-dl-row-a1')), matching: find.byKey(const ValueKey('mo-dl-poster-empty'))));
      expect((box.decoration! as BoxDecoration).border, isNotNull);
      expect(find.text('↓ 3.2 MB/s · ↑ 420 KB/s'), findsOneWidget);
      expect(find.textContaining('qBittorrent · '), findsNothing);
    });

    testWidgets('详情不显示标签；添加方式写「手动添加」「订阅自动添加」「在 qBittorrent 里添加」', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final s = await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      final it = _feedItems().first;
      subs._records.add(MoItemRecord(
          feedId: 'a', keyHash: it.keyHash, title: it.title, infoHash: 'A1', ruleId: s.id, state: 'added', reason: 'auto',
          seenAt: DateTime(2026, 11, 14), actedAt: DateTime(2026, 11, 14)));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集'));
      await tester.pumpAndSettle();
      expect(find.text('订阅自动添加'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-detail-sub')), findsOneWidget);
      expect(find.text('标签'), findsNothing);
      expect(find.text('bgm:568244'), findsNothing);
      await tester.tap(find.text('[Other] Some Movie [BD 1080p]'));
      await tester.pumpAndSettle();
      expect(find.text('其他方式添加'), findsOneWidget);
    });

    testWidgets('960 宽时记录的「条目」栏至少 160', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final s = await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      final it = _feedItems().first;
      subs._records.add(MoItemRecord(
          feedId: 'a', keyHash: it.keyHash, title: it.title, episode: 4, group: 'Group', resolution: '1080p', ruleId: s.id,
          state: 'added', reason: 'auto', seenAt: DateTime(2026, 11, 14), actedAt: DateTime(2026, 11, 14)));
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs), const Size(960, 600));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-records')));
      await tester.pumpAndSettle();
      final item = find.ancestor(of: find.text('第 4 集 · Group 1080p'), matching: find.byType(Expanded)).first;
      expect(tester.getSize(item).width, greaterThanOrEqualTo(160));
      expect(tester.takeException(), isNull);
    });

    testWidgets('任务详情里的「暂停」「更多 → 删除」和任务行是同一个方法、同一个确认框', (tester) async {
      final d = _FakeDownloads(list: _torrents);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      await tester.tap(find.text('药屋少女的呢喃 第三季 第 4 集'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-detail-eta')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-dl-detail-pause')));
      await tester.pumpAndSettle();
      expect(d.calls, contains('stop:a1'));
      // 下完在做种的：详情里删任务一样先出带分享率的确认框。
      await tester.tap(find.text('[Other] Some Movie [BD 1080p]'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mo-dl-detail-more')), matching: find.byType(MoIconButton)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-dl-detail-delete')));
      await tester.pumpAndSettle();
      expect(find.text('删除这个任务？'), findsOneWidget);
      expect(find.textContaining('分享率'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('mo-dl-delete-cancel')));
      await tester.pumpAndSettle();
      expect(d.calls.where((c) => c.startsWith('delete:')), isEmpty);
    });

    testWidgets('qBittorrent 没在运行：灰点「qBittorrent 没有在运行」，进度那一行写「未在下载」，「添加下载」是灰的', (tester) async {
      final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents)..managedFlag = true;
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      expect(find.text('下载器没有在运行'), findsOneWidget);
      expect(find.textContaining('未在下载 · 62%'), findsOneWidget);
      expect(find.text('没有在做种 · 分享率 0.00'), findsOneWidget); // b2 上一次看到时在做种
      await tester.tap(find.byKey(const ValueKey('mo-dl-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-add-magnet')), findsNothing);
    });

    testWidgets('Ctrl N：连着 qBittorrent 时登记「添加下载」，连不上时清掉', (tester) async {
      final reg = ValueNotifier<VoidCallback?>(null);
      addTearDown(reg.dispose);
      final d = _FakeDownloads(list: _torrents);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, addAction: reg));
      expect(reg.value, isNotNull);
      reg.value!();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dl-add-magnet')), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      d.conn = MoDownloadsConnection.unreachable;
      d.notifyListeners();
      await tester.pumpAndSettle();
      expect(reg.value, isNull);
    });

    testWidgets('订阅：中栏每条一行，有还没下的集时行尾是青色的数，悬停「N 集未下载」；点了右栏换成这条订阅（没有面包屑），右边有「规则」「最近记录」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      final id = subs.subscriptions.single.id;
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      final row = find.byKey(ValueKey('mo-dl-sub-$id'));
      expect(row, findsOneWidget);
      expect(
          find.descendant(
              of: row, matching: find.byWidgetPredicate((w) => w is Tooltip && RegExp(r'^\d+ 集未下载$').hasMatch(w.message ?? ''))),
          findsOneWidget);
      expect(find.descendant(of: row, matching: find.textContaining('新 ')), findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('mo-sub-detail-$id')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-crumb')), findsNothing);
      expect(find.text('规则'), findsOneWidget);
      expect(find.text('最近记录'), findsOneWidget);
      expect(find.text('还没有记录'), findsOneWidget);
    });

    testWidgets('被防护停了自动下载的订阅：行尾写「已暂停」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final s = await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      await subs.updateRule(s.rule.copyWith(auto: false, pausedReason: 'cap'));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      expect(find.descendant(of: find.byKey(ValueKey('mo-dl-sub-${s.id}')), matching: find.text('已暂停')), findsOneWidget);
    });

    testWidgets('没有订阅：中栏「订阅」组里一句「还没有订阅」和「去首页找番」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([]);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: _FakeSubs(feeds, d)));
      expect(find.byKey(const ValueKey('mo-dl-subs-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-subs-go-discover')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-tab-subs')), findsNothing);
    });

    testWidgets('没有订阅时右栏：指向番剧页的「片源」，主按钮去首页找番', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final nav = MoNav(initial: const MoRoute.downloads(view: MoDlView.subscriptions));
      addTearDown(nav.dispose);
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: _FakeSubs(feeds, d)), const Size(1440, 900),
          nav: nav);
      expect(find.text('在番剧页的「片源」里订阅字幕组'), findsOneWidget);
      expect(find.text('在「订阅源」里点「订阅这部」'), findsNothing);
      expect(find.widgetWithText(MoButton, '去首页找番'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('mo-sub-empty-home')));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.home());
    });

    testWidgets('外框里：右栏跟着路由换，后退回到上一条订阅；「添加订阅源」的路由打开对话框后换成订阅源，不记历史', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final a = await subs.create(title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      final b = await subs.create(title: '另一部', feedIds: const ['a'], aliases: const ['Another']);
      final nav = MoNav(initial: const MoRoute.downloads());
      addTearDown(nav.dispose);
      await pumpAt(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs), const Size(1440, 900), nav: nav);
      await tester.tap(find.byKey(ValueKey('mo-dl-sub-${a.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-dl-sub-${b.id}')));
      await tester.pumpAndSettle();
      expect(nav.current, MoRoute.downloads(subscriptionId: b.id));
      expect(find.byKey(ValueKey('mo-sub-detail-${b.id}')), findsOneWidget);
      nav.back();
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('mo-sub-detail-${a.id}')), findsOneWidget);

      nav.go(const MoRoute.downloads(addFeed: true));
      await tester.pumpAndSettle();
      expect(nav.current, const MoRoute.downloads(view: MoDlView.feeds));
      expect(nav.backStack.whereType<MoDownloadsRoute>().where((r) => r.addFeed), isEmpty);
      expect(find.byKey(const ValueKey('mo-feed-add')), findsOneWidget);
    });
  });

  group('版本偏好、要你挑、加完核实', () {
    MoFeedItem item(String title, int hoursAgo) => MoFeedItem(
          title: title,
          guid: title,
          magnet: 'magnet:?xt=urn:btih:${(title.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0') * 5).substring(0, 40)}',
          infoHash: (title.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0') * 5).substring(0, 40),
          published: DateTime(2026, 11, 14, 12).subtract(Duration(hours: hoursAgo)),
        );
    final items = [
      item('[G] Show - 05 [1080p][HEVC 10bit][简繁内封].mkv', 2),
      item('[G] Show - 05 [1080p][AVC 8bit][简体内嵌].mp4', 1),
      item('[G] Show - 04 [1080p][HEVC 10bit][简繁内封].mkv', 100),
      item('[G] Show - 03 [1080p][HEVC 10bit][简繁内封].mkv', 200),
      item('[G] Show - 02 [1080p][HEVC 10bit][简繁内封].mkv', 300),
    ];

    Future<(_FakeSubs, _FakeDownloads, _FakeFeeds)> setUpSubs() async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: items)]);
      final subs = _FakeSubs(feeds, d);
      await subs.create(title: 'Show', feedIds: const ['a'], aliases: const ['Show'], groups: const ['G']);
      final rule = subs.subscriptions.single.rule;
      // 4 交给了 qBittorrent 但里面没有，3 加进去 3 天没动，2 用户在 qBittorrent 里删了。
      for (final (i, st) in [(2, MoAddedState.missing), (3, MoAddedState.stuck), (4, MoAddedState.removed)]) {
        final it = items[i];
        subs._records.add(MoItemRecord(
          feedId: 'a',
          keyHash: it.keyHash,
          title: it.title,
          infoHash: it.infoHash,
          episode: 6.0 - i,
          group: 'G',
          ruleId: rule.id,
          state: 'added',
          reason: 'manual',
          seenAt: DateTime(2026, 11, 10),
          actedAt: DateTime(2026, 11, 10),
        ));
        subs.states[it.keyHash] = st;
      }
      return (subs, d, feeds);
    }

    testWidgets('订阅列表：第一行写最需要处理的那一件（要你挑在前），还没下挪到第二行', (tester) async {
      final (subs, d, feeds) = await setUpSubs();
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      final id = subs.subscriptions.single.id;
      expect(tester.widget<Text>(find.byKey(ValueKey('mo-sub-now-$id'))).data, '1 集有多个版本，待选择');
      expect(find.textContaining('1 集未下载 · '), findsOneWidget);
    });

    testWidgets('详情：要你挑的说明和「以后都要」；没加进去、3 天没动、下过了；「以后都要」写进规则，可以撤销', (tester) async {
      final (subs, d, feeds) = await setUpSubs();
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      final sub = subs.subscriptions.single;
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${sub.id}')));
      await tester.pumpAndSettle();
      expect(find.text('匹配的条目 · 5 条 · 1 集未下载 · 1 集待选择'), findsOneWidget);
      expect(find.text('第 5 集有 2 个版本，未下载'), findsOneWidget);
      expect(find.text('以后都要 HEVC 10bit · 简繁内封'), findsOneWidget);
      expect(find.text('以后都要 AVC 8bit · 简体内嵌'), findsOneWidget);
      String status(MoFeedItem it) => tester.widget<Text>(find.byKey(ValueKey('mo-sub-status-${it.keyHash}'))).data!;
      expect(status(items[0]), '有 2 个版本，待选择');
      expect(status(items[2]), '添加失败，可重下');
      expect(status(items[3]), '下载中，3 天无进度');
      expect(status(items[4]), '已下载过');
      // 默认勾上的只有「没加进去」那一条（要你挑的不勾）。
      expect(find.text('下载选中的 1 条'), findsOneWidget);
      expect(find.textContaining('已下载过的集不会重复下载'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mo-sub-prefer-0')));
      await tester.pumpAndSettle();
      expect(subs.subscriptions.single.rule.versionPrefs, const MoVersionPrefs(codec: 'HEVC', bitDepth: 10, script: MoScript.both, pack: MoSubPack.soft));
      expect(find.text('规则已改：编码 HEVC 10bit，简繁 简繁都有，字幕封装 内封'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-pick-banner')), findsNothing);
      expect(status(items[0]), '未下载');
      // 变成「还没下」的那一集也勾上；规格标签把位深写全。
      expect(find.text('下载选中的 2 条'), findsOneWidget);
      expect(find.text('HEVC 10bit'), findsWidgets);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(subs.subscriptions.single.rule.versionPrefs, MoVersionPrefs.none);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('试运行：中间一段「分不出来、要你挑的 1 集」；记录写没加进去和 3 天没动', (tester) async {
      final (subs, d, feeds) = await setUpSubs();
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${subs.subscriptions.single.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-dryrun')));
      await tester.pumpAndSettle();
      expect(find.text('待选择版本 · 1 集'), findsOneWidget);
      expect(find.text('有 2 个版本'), findsNWidgets(2));
      expect(find.text('已下载过'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('mo-dry-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-records')));
      await tester.pumpAndSettle();
      // 结果格只写「没加进去」，全文在悬停提示里。
      expect(find.text('添加失败'), findsOneWidget);
      expect(find.byTooltip('添加失败：下载里没有这个任务'), findsOneWidget);
      expect(find.text('已添加，3 天无进度'), findsOneWidget);
      expect(find.text('已添加'), findsWidgets);
    });

    testWidgets('编辑规则：分辨率、编码、简繁、字幕封装四个下拉，选项只列订阅源里出现过的；旧的字幕语言搬到简繁', (tester) async {
      final (subs, d, feeds) = await setUpSubs();
      final sub = subs.subscriptions.single;
      await subs.updateRule(sub.rule.copyWith(subtitleLangs: const ['简繁内封']));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${sub.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-edit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-sub-resolution')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-codec')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-script')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-pack')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-lang')), findsNothing);
      expect(find.textContaining('最多等待 2 小时'), findsOneWidget);
      expect(find.text('只下载选中的版本'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-sub-codec')));
      await tester.pumpAndSettle();
      // 出现得多的在前：HEVC 10bit 4 次，AVC 8bit 1 次。
      final hevc = tester.getTopLeft(find.text('HEVC 10bit').last).dy;
      final avc = tester.getTopLeft(find.text('AVC 8bit').last).dy;
      expect(hevc, lessThan(avc));
      expect(find.text('AV1'), findsNothing);
      await tester.tap(find.text('AVC 8bit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
      await tester.pumpAndSettle();
      final saved = subs.subscriptions.single.rule;
      expect(saved.versionPrefs.codec, 'AVC');
      expect(saved.versionPrefs.bitDepth, 8);
      // 旧规则里存的「简繁内封」搬到了「简繁都有」；字幕语言清掉了。
      expect(saved.versionPrefs.script, MoScript.both);
      expect(saved.subtitleLangs, isEmpty);
    });
  });

  group('只用自带的 nox（设置 › 下载器、下载页）', () {
    testWidgets('下载页：下载器的文件不全时红色横幅（没有按钮），页头红点', (tester) async {
      final mm = _fakeManaged()..lastStartResult = MoQbitStartResult.componentMissing;
      final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents, managed: mm)..managedFlag = true;
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      expect(find.byKey(const ValueKey('mo-dl-banner-missing')), findsOneWidget);
      expect(find.text('下载器的文件不全，重新安装摩多可以恢复'), findsOneWidget);
      expect(find.text('下载器的文件不全'), findsOneWidget);
      expect(find.textContaining('自动下载已暂停'), findsNothing);
      expect(find.byKey(const ValueKey('mo-dl-go-settings')), findsNothing);
      expect(find.byKey(const ValueKey('mo-dl-start-qbit')), findsNothing);
      expect(find.byKey(const ValueKey('mo-dl-retry')), findsNothing);
    });

    testWidgets('下载页：测试配置下自带的 nox 不启动，中性横幅不带「启动 qBittorrent」并接一句', (tester) async {
      final mm = MoManagedQbit(
        apps: MoLocalApps(
          reg: (_) async => '',
          exists: (p) => p.endsWith('qbittorrent-nox.exe'),
          environment: const {},
          bundledDir: 'C:/Moduo/qbittorrent-nox',
          processes: (_) async => const [],
          start: (exe, args) async => 1,
        ),
        secrets: MoSecretStore.memory(),
        dataDir: () async => Directory.systemTemp,
        testProfile: () => true,
        bundledAllowedInTest: () => false,
      );
      await tester.runAsync(() => mm.install());
      final d = _FakeDownloads(conn: MoDownloadsConnection.unreachable, list: _torrents, managed: mm)..managedFlag = true;
      await _pump(tester, MoDownloadsPage(active: true, downloads: d));
      expect(find.byKey(const ValueKey('mo-dl-banner-idle')), findsOneWidget);
      expect(find.text('下载器没有在运行，任务未在下载。测试配置下不自动启动。'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-dl-start-qbit')), findsNothing);
    });

    test('诊断建议不再叫用户去 qBittorrent 的界面里改', () {
      expect(MoDiagText.adviceProxy.single, isNot(contains('qBittorrent')));
      expect(MoDiagText.adviceListen.single, isNot(contains('qBittorrent')));
    });
  });
  group('自动下载和防护', () {
    MoAutoDownloader useAuto(_FakeSubs subs, _FakeFeeds feeds, _FakeDownloads d) {
      final a = MoAutoDownloader(subs: subs, feeds: feeds, downloads: d, settings: MoAutoSettings(), timer: (e, t) => _NoTimer());
      MoAutoDownloader.debugInstance = a;
      addTearDown(() {
        MoAutoDownloader.debugInstance = null;
        a.dispose();
      });
      return a;
    }

    testWidgets('总开关卡片；打开一条订阅先问要不要下载已出的几集（总开关关着时写一句），取消不变；关掉不用确认', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final auto = useAuto(subs, feeds, d);
      await auto.attach();
      await auto.settings.save(enabled: false);
      final sub = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      expect(find.text('状态'), findsOneWidget);
      expect(find.text(MoAutoText.colAuto), findsNWidgets(2)); // 卡片标题和列名
      // 打开：先弹确认。
      await tester.tap(find.byKey(ValueKey('mo-sub-auto-${sub.id}')));
      await tester.pumpAndSettle();
      expect(find.text('打开自动下载 · 药屋少女的呢喃 第三季'), findsOneWidget);
      expect(find.text('下载已出的 3 集'), findsOneWidget);
      expect(find.text('之后的新集自动下载，每轮最多 2 条，累计最多 30 条'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-auto-global-off')), findsOneWidget);
      expect(find.text('打开并下载 3 集'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-auto-enable-cancel')));
      await tester.pumpAndSettle();
      expect(subs.byId(sub.id)!.rule.auto, isFalse);
      await tester.tap(find.byKey(ValueKey('mo-sub-auto-${sub.id}')));
      await tester.pumpAndSettle();
      // 去掉勾：只打开。
      await tester.tap(find.byKey(const ValueKey('mo-auto-enable-aired')));
      await tester.pump();
      expect(find.text('打开'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-auto-enable-ok')));
      await tester.pumpAndSettle();
      expect(subs.downloaded, 0);
      expect(subs.byId(sub.id)!.rule.auto, isTrue);
      expect(subs.byId(sub.id)!.rule.autoSince, isNotNull);
      // 暂停着 → 恢复：写几个订阅、下次什么时候检查。
      expect(find.text('已全部暂停'), findsOneWidget);
      expect(find.widgetWithText(MoButton, '恢复'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-auto-master')));
      await tester.pumpAndSettle();
      expect(auto.settings.enabled, isTrue);
      expect(find.widgetWithText(MoButton, '全部暂停'), findsOneWidget);
      expect(find.textContaining('1 个订阅 · 下次检查'), findsOneWidget);
      expect(auto.hasTimer, isTrue);
      // 关掉一条：不用确认。
      await tester.tap(find.byKey(ValueKey('mo-sub-auto-${sub.id}')));
      await tester.pumpAndSettle();
      expect(find.text('打开自动下载 · 药屋少女的呢喃 第三季'), findsNothing);
      expect(subs.byId(sub.id)!.rule.auto, isFalse);
      expect(find.text(MoAutoText.onNone), findsOneWidget);
      expect(auto.hasTimer, isFalse);
    });

    testWidgets('被防护停下：那一行黄点写原因、开关关着，横幅「查看」进详情，详情有黄色说明和「继续」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      useAuto(subs, feeds, d);
      final sub = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await subs.updateRule(sub.rule.copyWith(auto: false, pausedReason: MoAutoPause.cap, addedCount: 30));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      expect(find.text('自动下载已停：已达累计上限（30 条）'), findsOneWidget);
      expect(find.textContaining('自动添加 30 条'), findsOneWidget);
      expect(find.text('「药屋少女的呢喃 第三季」已停止自动下载：已达累计上限（30 条）'), findsOneWidget);
      expect(tester.widget<MoSwitch>(find.byKey(ValueKey('mo-sub-auto-${sub.id}'))).value, isFalse);
      await tester.tap(find.byKey(const ValueKey('mo-auto-banner-view')));
      await tester.pumpAndSettle();
      expect(find.text('已达累计上限（30 条），自动下载已停'), findsOneWidget);
      expect(find.text('自动下载 · 已添加 30 / 30'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-paused-reopen')), findsOneWidget);
      // 一轮匹配太多的写法。
      await subs.updateRule(subs.byId(sub.id)!.rule.copyWith(pausedReason: MoAutoPause.tooMany(7)));
      await tester.pumpAndSettle();
      expect(find.text('一轮匹配 7 条（上限 5 条），未添加，自动下载已停'), findsOneWidget);
      expect(find.text('编辑规则'), findsWidgets);
    });

    testWidgets('「停」和「积压」一眼分得开：停的黄点写原因、详情有「继续」；积压的只写「还有 N 集未下载」', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      final auto = useAuto(subs, feeds, d);
      final stopped = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await subs.updateRule(stopped.rule.copyWith(auto: false, pausedReason: MoAutoPause.otherWork('Sousou no Frieren')));
      final behind = await subs.create(title: '另一部', feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await subs.updateRule(behind.rule.copyWith(auto: true, autoSince: DateTime(2026, 11, 1)));
      await auto.settings.save(enabled: true);
      auto.status[behind.id] = const MoAutoRuleStatus(added: 2, left: 6);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      final stoppedRow = find.byKey(ValueKey('mo-sub-row-${stopped.id}'));
      final behindRow = find.byKey(ValueKey('mo-sub-row-${behind.id}'));
      expect(find.descendant(of: stoppedRow, matching: find.text('自动下载已停：匹配到其他番剧（Sousou no Frieren）')), findsOneWidget);
      expect(find.descendant(of: behindRow, matching: find.text('还有 6 集未下载')), findsOneWidget);
      expect(find.descendant(of: behindRow, matching: find.textContaining('已停')), findsNothing);
      expect(find.textContaining('规则可能太宽'), findsNothing);
      await tester.tap(stoppedRow);
      await tester.pumpAndSettle();
      expect(find.text('匹配到其他番剧（Sousou no Frieren），未添加，自动下载已停'), findsOneWidget);
      expect(find.widgetWithText(MoButton, '继续'), findsOneWidget);
      expect(find.text('编辑规则'), findsWidgets);
      expect(find.text('下载选中的 0 条'), findsOneWidget, reason: '匹配错了停下的，条目不默认勾');
      // 集号超出的写法。
      await subs.updateRule(subs.byId(stopped.id)!.rule.copyWith(pausedReason: MoAutoPause.outOfRange('25')));
      await tester.pumpAndSettle();
      expect(find.text('匹配到超出集数的条目（第 25 集），未添加，自动下载已停'), findsOneWidget);
    });

    testWidgets('因为一轮匹配太多停下的订阅：进详情时条目不默认勾', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      useAuto(subs, feeds, d);
      final sub = await subs.create(
          title: '药屋少女的呢喃 第三季', subjectId: 568244, feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto'], groups: const ['Group']);
      await subs.updateRule(sub.rule.copyWith(auto: false, pausedReason: MoAutoPause.tooMany(7)));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${sub.id}')));
      await tester.pumpAndSettle();
      expect(find.text('下载选中的 0 条'), findsOneWidget);
    });

    testWidgets('在等你选的版本：列表青点写还要多久、第二行写先来的是什么；详情那一行不勾、写在等', (tester) async {
      final d = _FakeDownloads(list: const []);
      final now = DateTime.now();
      final items = const MoFeedParser()
          .parse(FakeRss().rss([
            FakeRssItem(
              title: '[G] Show - 05 [1080p][CHS]',
              guid: 'chs',
              hash: 'aa' * 20,
              size: 1288490188,
              published: now.subtract(const Duration(minutes: 30)).toUtc(),
            ),
          ]))
          .items;
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: items)]);
      final subs = _FakeSubs(feeds, d);
      final auto = useAuto(subs, feeds, d);
      await auto.settings.save(enabled: true);
      final sub = await subs.create(title: 'Show', feedIds: const ['a'], aliases: const ['Show'], versionPrefs: const MoVersionPrefs(script: MoScript.cht));
      await subs.updateRule(sub.rule.copyWith(auto: true, autoSince: now.subtract(const Duration(hours: 1))));
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      expect(find.textContaining('等待选中的版本，还剩 1 小时'), findsOneWidget);
      expect(find.textContaining('第 5 集先到的是简体'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${sub.id}')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 集等待中'), findsOneWidget);
      expect(find.text('下载选中的 0 条'), findsOneWidget);
    });

    testWidgets('编辑规则：三项都不限时「只要选中的版本」点不动；选了简繁能勾，灰字跟着变，保存进规则；累计上限能改', (tester) async {
      final d = _FakeDownloads(list: const []);
      final feeds = _FakeFeeds([MoFeedView(feed: _feed('a'), items: _feedItems())]);
      final subs = _FakeSubs(feeds, d);
      useAuto(subs, feeds, d);
      final plain = await subs.create(title: 'A', feedIds: const ['a'], aliases: const ['Kusuriya no Hitorigoto']);
      await _pump(tester, MoDownloadsPage(active: true, downloads: d, feeds: feeds, subs: subs));
      await tester.tap(find.byKey(const ValueKey('mo-dl-tab-subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('mo-sub-row-${plain.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-edit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('mo-sub-strict')));
      await tester.tap(find.byKey(const ValueKey('mo-sub-strict')));
      await tester.pumpAndSettle();
      expect(tester.widget<MoCheckBox>(find.descendant(of: find.byKey(const ValueKey('mo-sub-strict')), matching: find.byType(MoCheckBox))).value,
          isFalse);
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();

      await subs.updateRule(subs.byId(plain.id)!.rule.copyWith(versionPrefs: const MoVersionPrefs(script: MoScript.cht)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-edit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('最多等待 2 小时'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('mo-sub-strict')));
      await tester.tap(find.byKey(const ValueKey('mo-sub-strict')));
      await tester.pumpAndSettle();
      expect(find.text('分辨率不符的不下载'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('mo-sub-cap')));
      await tester.enterText(find.byKey(const ValueKey('mo-sub-cap')), '0');
      await tester.pumpAndSettle();
      expect(find.text('请输入 1 以上的数字'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('mo-sub-cap')), '12');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-sub-save')));
      await tester.pumpAndSettle();
      expect(subs.byId(plain.id)!.rule.strictVersions, isTrue);
      expect(subs.byId(plain.id)!.rule.totalCap, 12);
    });

    testWidgets('设置 · 订阅：开关和下拉，数字填 0 时红字、留着原来的值，失去焦点或回车才存；最下面写明不动已有任务', (tester) async {
      final s = MoAutoSettings();
      await s.load();
      await _pump(tester, SingleChildScrollView(child: MoSubscriptionSettingsPage(settings: s)));
      expect(find.text(MoAutoText.perRound), findsOneWidget);
      expect(find.text(MoAutoText.footer), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('mo-auto-set-per-round')), '0');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-auto-set-per-round-bad')), findsOneWidget);
      expect(s.perRound, 3);
      // 输入时不存，按回车才存：填 15 不会先存 1。
      await tester.enterText(find.byKey(const ValueKey('mo-auto-set-per-round')), '1');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-auto-set-per-round-bad')), findsNothing);
      expect(s.perRound, 3);
      await tester.enterText(find.byKey(const ValueKey('mo-auto-set-per-round')), '15');
      await tester.pumpAndSettle();
      expect(s.perRound, 3);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(s.perRound, 15);
      // 失去焦点也存。
      await tester.enterText(find.byKey(const ValueKey('mo-auto-set-per-rule')), '4');
      await tester.pumpAndSettle();
      expect(s.perRule, 2);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(s.perRule, 4);
      expect(s.enabled, isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-auto-set-paused')));
      await tester.pumpAndSettle();
      expect(s.enabled, isFalse);
      expect((await SharedPreferences.getInstance()).getBool(MoAutoSettings.enabledKey), isFalse);
    });
  });

  testWidgets('小球在右下角时，任务列表滚到底，最后一行的「播放」「…」不被小球盖住', (tester) async {
    final list = [
      for (var i = 0; i < 30; i++)
        MoQbitTorrent(hash: 'h$i', name: 'Task $i', state: 'stalledUP', progress: 1, size: 1000, addedOn: 1763100000 - i),
    ];
    final d = _FakeDownloads(list: list, imports: {
      for (final t in list) t.hash: const MoImportOutcome(MoImportState.imported),
    });
    // 外框给页面的底边距（[moMiniBallBottomInset]），和小球默认停的位置
    const size = Size(1440, 900);
    final inset = moMiniBallBottomInset(MoMiniPos.initial);
    final ball = MoMiniPos.initial.rectIn(size);
    await _pump(
      tester,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: EdgeInsets.only(bottom: inset)),
          child: MoDownloadsPage(active: true, downloads: d),
        ),
      ),
    );
    final last = list.last.hash;
    await tester.scrollUntilVisible(find.byKey(ValueKey('mo-dl-row-more-$last')), 300,
        scrollable: find.byType(Scrollable).last);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    final more = tester.getRect(find.byKey(ValueKey('mo-dl-row-more-$last')));
    expect(more.overlaps(ball), isFalse, reason: 'more $more, ball $ball');
    final play = find.byKey(ValueKey('mo-dl-play-$last'));
    if (play.evaluate().isNotEmpty) expect(tester.getRect(play).overlaps(ball), isFalse);
  });
}


class _NoTimer implements Timer {
  @override
  void cancel() {}
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
}
