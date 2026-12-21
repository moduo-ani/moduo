import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart' show MoProgressRow;
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_shows.dart';
import 'package:nipaplay/moduo/subscribe/mo_sub_tiles.dart';
import 'package:nipaplay/moduo/subscribe/mo_subs_page.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_updates.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 下载页的「全部订阅」：一部番一行，开关和右边的字，方块怎么排成两排。

final _day = DateTime(2026, 11, 14);

MoSubscription _sub(String id, {int? subject = 1, String title = '星屑邮局', String group = '', bool auto = true, String? paused, List<String> feeds = const ['a']}) =>
    MoSubscription(
      follow: MoFollow(id: 'f$id', subjectId: subject, title: title, createdAt: _day, updatedAt: _day),
      rule: MoRule(
        id: id,
        followId: 'f$id',
        feedIds: feeds,
        aliases: const ['x'],
        groups: [if (group.isNotEmpty) group],
        feedScoped: true,
        auto: auto,
        pausedReason: paused,
        createdAt: _day,
        updatedAt: _day,
      ),
    );

MoEpisodeCell _cell(int n, MoEpState state, {double loaded = 0, double? seen, bool live = false, bool aired = true}) => MoEpisodeCell(
      number: n.toDouble(),
      state: state,
      aired: aired,
      loaded: loaded,
      live: live,
      watched: state == MoEpState.watched || state == MoEpState.gone,
      seen: seen ?? (state == MoEpState.watched || state == MoEpState.gone ? 1 : 0),
      load: state == MoEpState.loading ? MoEpLoad.downloading : null,
    );

void main() {
  group('一部番一行', () {
    test('同一部番的几条合成一行，次序照最先订的；没认出是哪部番的一条一行', () {
      final shows = moSubShows([
        _sub('r1', group: '喵萌奶茶屋'),
        _sub('r2', subject: 2, title: '潮汐图书馆'),
        _sub('r3', group: 'LoliHouse'),
        _sub('r4', subject: null, title: 'A'),
        _sub('r5', subject: null, title: 'B'),
      ]);
      expect([for (final s in shows) s.key], ['bgm:1', 'bgm:2', 'sub:r4', 'sub:r5']);
      expect([for (final s in shows.first.subs) s.id], ['r1', 'r3']);
      expect(shows.first.groups, ['喵萌奶茶屋', 'LoliHouse']);
      expect(shows[1].groups, ['不限']);
    });

    MoSubShowState state(List<MoSubscription> subs, {Set<String> removed = const {}, bool updates = true}) =>
        moSubShowState(MoSubShow(key: 'bgm:1', subs: subs), removed: (s) => removed.contains(s.id), updates: (_) => updates);

    test('都开着：开，不写字；不会自己来新集的写「不自动更新」', () {
      expect(state([_sub('a'), _sub('b')]), const MoSubShowState(on: true));
      expect(state([_sub('a')], updates: false), const MoSubShowState(on: true, text: '不自动更新'));
    });

    test('自己关的：全关了不写字，关了一个写「1 组已关」，没有黄点', () {
      expect(state([_sub('a', auto: false), _sub('b', auto: false)]), const MoSubShowState(on: false));
      expect(state([_sub('a'), _sub('b', auto: false, group: 'G2')]), const MoSubShowState(on: true, text: '1 组已关', tip: 'G2'));
    });

    test('被停下的：全停了写「已停」，停了一个写「1 组已停」、别的照旧开着；停上去写哪个组、为什么', () {
      expect(state([_sub('a', auto: false, paused: MoAutoPause.otherWork('潮汐图书馆'))]),
          const MoSubShowState(on: false, text: '已停', warning: true, tip: '匹配到其他番剧（潮汐图书馆）', stopped: true));
      expect(
          state([_sub('a', group: 'G1'), _sub('b', group: 'G2', auto: false, paused: MoAutoPause.cap)]),
          const MoSubShowState(on: true, text: '1 组已停', warning: true, tip: 'G2：已达累计上限（30 条）'));
      // 一个停了、一个自己关了：先说停了的，开关是关的。
      expect(state([_sub('a', auto: false), _sub('b', group: 'G2', auto: false, paused: MoAutoPause.cap)]).on, isFalse);
    });

    test('订阅源删了的算停下，自己打不开', () {
      final s = state([_sub('a')], removed: {'a'});
      expect((s.on, s.text, s.tip, s.canTurnOn), (false, '已停', '订阅源已删除', false));
      expect(state([_sub('a'), _sub('b')], removed: {'b'}).canTurnOn, isTrue);
    });
  });

  group('两排方块', () {
    ({List<MoSubTile> top, List<MoSubTile> bottom}) tiles(List<MoEpisodeCell> cells, {int columns = 13}) =>
        moSubTiles(cells, columns: columns, widthOf: (t) => t.wide ? 16 + t.label.length * 7 : 32, now: _day);
    String line(List<MoSubTile> list) => [for (final t in list) t.label].join(' ');

    test('26 集以内一集一块，一排 13 块；没有时是空的', () {
      final r = tiles([for (var i = 1; i <= 24; i++) _cell(i, MoEpState.watched)]);
      expect(line(r.top), '1 2 3 4 5 6 7 8 9 10 11 12 13');
      expect(line(r.bottom), '14 15 16 17 18 19 20 21 22 23 24');
      expect(tiles(const []).top, isEmpty);
      expect(tiles([_cell(1, MoEpState.watched)]).bottom, isEmpty);
    });

    test('放不下时：下面一排是最近的 13 集，上面一排照有没有文件并成宽块，单独一集照旧是一块', () {
      final r = tiles([
        for (var i = 1; i <= 60; i++)
          _cell(i, i == 58 ? MoEpState.missing : (i <= 40 ? MoEpState.watched : MoEpState.unwatched)),
        for (var i = 61; i <= 73; i++) _cell(i, MoEpState.unwatched),
      ]);
      expect(line(r.top), '1–57 58 59–60');
      expect(line(r.bottom), [for (var i = 61; i <= 73; i++) '$i'].join(' '));
      final first = r.top.first;
      expect((first.look, first.wide, first.hint), (MoEpLook.have, true, '第 1–57 集 · 看过 40 集'));
      expect(first.fill, closeTo(40 / 57, 0.001));
      expect((r.top[1].look, r.top[1].wide), (MoEpLook.empty, false));
    });

    test('在下的、出错的不并进别的里', () {
      final r = tiles([
        for (var i = 1; i <= 30; i++)
          _cell(i, i == 10 ? MoEpState.loading : (i == 12 ? MoEpState.error : MoEpState.unwatched), loaded: 0.4, live: i == 10),
      ]);
      expect(line(r.top), '1–9 10 11 12 13–17');
      expect((r.top[1].look, r.top[1].live, r.top[1].fill), (MoEpLook.loading, true, 0.4));
      expect(r.top[3].look, MoEpLook.error);
    });

    test('段太多放不下：从最前面收成一块，写哪几集没有', () {
      final missing = {88, 203, 391, 512, 530, 560, 590, 620, 650};
      final r = tiles([for (var i = 1; i <= 700; i++) _cell(i, missing.contains(i) ? MoEpState.missing : MoEpState.watched)]);
      double width(List<MoSubTile> list) => list.fold(-4.0, (w, t) => w + 4 + (t.wide ? 16 + t.label.length * 7 : 32));
      expect(width(r.top), lessThanOrEqualTo(MoEpTileSize.download.rowWidth(13)));
      final head = r.top.first;
      expect(head.look, MoEpLook.mixed);
      expect(head.hint, startsWith('第 1–'));
      expect(head.hint, contains('没有第 88、203、391'));
      expect(r.top.last.label, '651–687');
      expect(r.bottom, hasLength(13));
    });

    test('最后一段自己就放不下：整排是一块', () {
      final r = tiles([for (var i = 1; i <= 40; i++) _cell(i, i.isEven ? MoEpState.missing : MoEpState.watched)], columns: 2);
      expect(line(r.top), '1–38');
      expect(line(r.bottom), '39 40');
    });
  });

  group('列宽', () {
    test('宽窗口：一排 13 块，开关在右边；窄了先少放几块，再缩番名，都不超出去', () {
      final wide = MoSubColumns.of(1063);
      expect((wide.title, wide.tiles, wide.columns, wide.switchAt), (260, 488, 13, 879));
      for (var w = 572.0; w <= 1600; w += 7) {
        final c = MoSubColumns.of(w);
        expect(c.switchAt + c.rest, closeTo(w, 0.01), reason: '$w');
        expect(c.columns, inInclusiveRange(1, 13));
        expect(MoEpTileSize.download.rowWidth(c.columns), lessThanOrEqualTo(c.tiles), reason: '$w');
        expect(c.rest, greaterThanOrEqualTo(119.9), reason: '$w');
      }
      expect(MoSubColumns.of(672).columns, lessThan(13));
      expect(MoSubColumns.of(672).aligned, isFalse);
    });
  });

  group('页面', () {
    late _Subs subs;
    late _Downloads downloads;
    late _Feeds feeds;
    late MoAutoDownloader auto;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      feeds = _Feeds([_view('a')]);
      downloads = _Downloads();
      subs = _Subs(feeds, downloads);
      auto = MoAutoDownloader(subs: subs, feeds: feeds, downloads: downloads, settings: MoAutoSettings());
    });
    tearDown(() => auto.dispose());

    Future<({List<MoSubShow> opened, MoSubBoards boards})> pump(WidgetTester t,
        {MoSubSources sources = MoSubSources.none, double width = 1063, bool active = true, MoSubBoards? keep}) async {
      t.view.physicalSize = Size(width, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final opened = <MoSubShow>[];
      final boards = keep ?? MoSubBoards(subs: subs, downloads: downloads, sources: sources, clock: () => _day);
      if (keep == null) addTearDown(boards.dispose);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MoSubsPage(
              subs: subs, downloads: downloads, boards: boards, auto: auto, active: active, onOpen: opened.add, onGoFeeds: () {}, clock: () => _day),
        ),
      ));
      await t.pumpAndSettle();
      return (opened: opened, boards: boards);
    }

    /// [n] 集，第 1 集 10 月 3 日，一周一集。
    List<MoBgmEpisode> chapters(int n) => [
          for (var i = 1; i <= n; i++)
            MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), airdate: DateTime(2026, 10, 3 + 7 * (i - 1)).toIso8601String().substring(0, 10)),
        ];
    MoSubjectFile file(int n) => MoSubjectFile(
        source: const MoSourceRef(MoSourceKind.local, 's'), relPath: '$n.mkv', dirPath: '', name: '$n.mkv', locator: '$n.mkv', playablePath: 'D:/v/$n.mkv', episodeId: 100 + n);

    MoSubSources sources({List<MoSubjectFile> files = const [], List<WatchHistoryItem> history = const [], List<MoBgmEpisode>? eps}) => MoSubSources(
          files: (_) async => files,
          chapters: (_) async => eps ?? chapters(12),
          freshChapters: (_) async => null,
          subject: (_) async => (eps: 12, date: '2026-10-03', image: null),
          history: () async => history,
          gone: (_) async => const <int, Map<int, MoProgressRow>>{},
        );

    List<String> labels(WidgetTester t, String key) =>
        [for (final w in t.widgetList<MoEpTile>(find.descendant(of: find.byKey(ValueKey('mo-sub-tiles-$key')), matching: find.byType(MoEpTile)))) w.label];
    MoEpTile tile(WidgetTester t, String key, String label) => t.widget<MoEpTile>(
        find.descendant(of: find.byKey(ValueKey('mo-sub-tiles-$key')), matching: find.byWidgetPredicate((w) => w is MoEpTile && w.label == label)));

    testWidgets('只画放送了的集：有文件、在下的、没有文件的各是各的样子；百分比停上去写几集；点一行交给外面', (t) async {
      subs.add(_sub('r1', group: '喵萌奶茶屋'));
      subs.add(_sub('r2', group: 'LoliHouse'));
      downloads.list = const [MoQbitTorrent(hash: 'h', name: '[喵萌奶茶屋] 星屑邮局 - 07', state: 'downloading', progress: 0.5, dlspeed: 9, tags: ['moduo', 'bgm:1', 'ep:7'])];
      final p = await pump(t, sources: sources(files: [for (var i = 1; i <= 5; i++) file(i)]));
      // 11 月 14 日：放送到第 7 集（11 月 14 日那一集当天就算）。
      expect(labels(t, 'bgm:1'), ['1', '2', '3', '4', '5', '6', '7']);
      expect(tile(t, 'bgm:1', '5').look, MoEpLook.have);
      expect(tile(t, 'bgm:1', '7').look, MoEpLook.loading);
      expect(tile(t, 'bgm:1', '7').live, isTrue);
      expect(find.text('喵萌奶茶屋、LoliHouse'), findsOneWidget);
      final percent = find.byKey(const ValueKey('mo-sub-percent-bgm:1'));
      expect(t.widget<Text>(percent).data, '91%', reason: '第 6 集订的组都还没发，不算');
      expect(find.ancestor(of: percent, matching: find.byWidgetPredicate((w) => w is Tooltip && w.message!.contains('第 7 集'))), findsOneWidget);
      await t.tap(find.text('星屑邮局'));
      expect([for (final s in p.opened) s.key], ['bgm:1']);
      await t.tap(find.byWidget(tile(t, 'bgm:1', '3')), warnIfMissed: false);
      expect(p.opened, hasLength(2), reason: '方块不单独点，点哪都是去番剧页');
    });

    testWidgets('没有方块时写字：还没放送、还没有集数、没认出是哪部番；都不写百分比', (t) async {
      subs.add(_sub('r1'));
      final p = await pump(t, sources: sources(eps: [const MoBgmEpisode(id: 1, type: 0, sort: 1, ep: 1, airdate: '2027-01-03')]));
      expect(find.text('还没放送'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-sub-percent-bgm:1')), findsNothing);
      expect(p.opened, isEmpty);
      await t.pumpWidget(const SizedBox());
      subs.list.clear();
      subs.add(_sub('r2', subject: 2));
      subs.add(_sub('r3', subject: null, title: 'Unknown'));
      await pump(t, sources: sources(eps: const []));
      expect(find.text('还没有集数'), findsOneWidget);
      expect(find.text('没认出是哪部番'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('开关：关一下几个组都关，再开一下都开，只问一次；订阅源删了的不动', (t) async {
      feeds.views = [_view('a'), _view('b')];
      subs.add(_sub('r1', group: 'G1'));
      subs.add(_sub('r2', group: 'G2', feeds: const ['b'], auto: false, paused: MoAutoPause.tooMany(7)));
      subs.add(_sub('r3', group: 'G3', feeds: const ['gone']));
      await pump(t);
      Text state() => t.widget<Text>(find.byKey(const ValueKey('mo-sub-state-bgm:1')));
      expect(state().data, '2 组已停');
      final toggle = find.byKey(const ValueKey('mo-sub-auto-bgm:1'));
      expect(t.widget<MoSwitch>(toggle).value, isTrue);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect([for (final s in subs.list) s.rule.auto], [false, false, false]);
      expect(subs.byId('r1')!.rule.pausedReason, isNull);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect([for (final s in subs.list) s.rule.auto], [true, true, false]);
      expect(subs.byId('r2')!.rule.pausedReason, isNull);
      expect(state().data, '1 组已停');
    });

    testWidgets('到了累计上限停下的：拨开开关不直接开，打开订阅框改上限', (t) async {
      MoRule full(String id) => _sub(id, auto: false, paused: MoAutoPause.cap).rule.copyWith(addedCount: 15);
      subs.add(MoSubscription(follow: _sub('r1').follow, rule: full('r1')));
      subs.add(MoSubscription(follow: _sub('r2').follow, rule: full('r2')));
      await pump(t);
      await t.tap(find.byKey(const ValueKey('mo-sub-auto-bgm:1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-sub-cap')), findsOneWidget);
      expect([for (final s in subs.list) s.rule.auto], [false, false]);
    });

    testWidgets('自己粘贴的订阅源、本机定时检查关着：写「不自动更新」；打开定时检查就不写了', (t) async {
      subs.add(_sub('r1'));
      await pump(t);
      expect(find.text('不自动更新'), findsOneWidget);
      await auto.settings.save(checkHere: true);
      await t.pumpAndSettle();
      expect(find.text('不自动更新'), findsNothing);
    });

    testWidgets('摩多服务停了很久、很久连不上：标题下面写一行，恢复就没了；全部暂停着只写暂停，本机自己查、没有蜜柑计划的订阅时不写', (t) async {
      auto.dispose();
      final updates = _Updates();
      auto = MoAutoDownloader(subs: subs, feeds: feeds, downloads: downloads, settings: MoAutoSettings(), updates: updates);
      feeds.views = [_view('a', site: 'mikan'), _view('b', site: 'dmhy')];
      subs.add(_sub('r1'));
      await pump(t);
      final note = find.byKey(const ValueKey('mo-sub-note'));
      String? text() => note.evaluate().isEmpty ? null : t.widget<Text>(note).data;
      expect(text(), isNull);
      final top = t.getTopLeft(find.byKey(const ValueKey('mo-sub-table'))).dy;

      updates.set((stopped: true, lasted: const Duration(hours: 3, minutes: 20)));
      await t.pumpAndSettle();
      expect(text(), '摩多服务已 3 小时没有检查新集');
      expect(t.getTopLeft(find.byKey(const ValueKey('mo-sub-table'))).dy - top, closeTo(22, 2.1));
      updates.set((stopped: false, lasted: const Duration(hours: 50)));
      await t.pumpAndSettle();
      expect(text(), '已 2 天连不上摩多服务');

      await auto.settings.save(checkHere: true);
      await t.pumpAndSettle();
      expect(text(), isNull);
      await auto.settings.save(checkHere: false, enabled: false);
      await t.pumpAndSettle();
      expect(text(), '自动下载已全部暂停');
      await auto.settings.save(enabled: true);
      await t.pumpAndSettle();
      expect(text(), '已 2 天连不上摩多服务');
      feeds.views = [_view('a', site: 'dmhy')];
      updates.set((stopped: false, lasted: const Duration(hours: 50)));
      await t.pumpAndSettle();
      expect(text(), isNull);
      feeds.views = [_view('a', site: 'mikan')];
      updates.set(null);
      await t.pumpAndSettle();
      expect(text(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('下载的进度变了只重画那一行：别的行是原来的控件', (t) async {
      for (var i = 1; i <= 4; i++) {
        subs.add(_sub('r$i', subject: i, title: '番 $i'));
      }
      MoQbitTorrent task(double p) => MoQbitTorrent(hash: 'h', name: '[G] 番 2 - 07', state: 'downloading', progress: p, dlspeed: 9, tags: const ['moduo', 'bgm:2', 'ep:7']);
      downloads.list = [task(0.2)];
      await pump(t, sources: sources(files: [file(1)]));
      Widget row(int i) => t.widget(find.byKey(ValueKey('mo-sub-item-bgm:$i')));
      final before = [for (var i = 1; i <= 4; i++) row(i)];
      downloads.set([task(0.6)]);
      await t.pump();
      expect([for (var i = 1; i <= 4; i++) identical(row(i), before[i - 1])], [true, false, true, true]);
      expect(tile(t, 'bgm:2', '7').fill, 0.6);
    });

    testWidgets('看过一集、文件多了一集：页面露着时跟着变；没露着时不读', (t) async {
      subs.add(_sub('r1'));
      var files = [file(1)];
      var reads = 0;
      final boards = MoSubBoards(
          subs: subs,
          downloads: downloads,
          clock: () => _day,
          sources: MoSubSources(
            files: (_) async {
              reads++;
              return files;
            },
            chapters: (_) async => chapters(12),
            freshChapters: (_) async => null,
            subject: (_) async => null,
            history: () async => const [],
            gone: (_) async => const <int, Map<int, MoProgressRow>>{},
          ));
      addTearDown(boards.dispose);
      await pump(t, keep: boards);
      expect(reads, 1);
      expect(tile(t, 'bgm:1', '2').look, MoEpLook.pending, reason: '订的组还没发');
      files = [file(1), file(2)];
      subs.tracking.notifyListeners();
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect((reads, tile(t, 'bgm:1', '2').look), (2, MoEpLook.have));
      await pump(t, keep: boards, active: false);
      subs.tracking.notifyListeners();
      await t.pump(const Duration(seconds: 1));
      expect(reads, 2);
      await pump(t, keep: boards);
      expect(reads, 3, reason: '露出来时重读一遍');
    });

    testWidgets('各种宽度都放得下，方块最多两排', (t) async {
      subs.add(_sub('r1', group: '喵萌奶茶屋', title: '名字特别特别长的一部番，长到一行怎么也放不下只好省略'));
      subs.add(_sub('r2', subject: 2, group: 'G', auto: false, paused: MoAutoPause.cap));
      for (final w in [1063.0, 900.0, 704.0, 640.0, 520.0]) {
        await pump(t, width: w, sources: sources(files: [for (var i = 1; i <= 7; i++) file(i)], eps: [
          for (var i = 1; i <= 200; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), airdate: '2020-01-01'),
        ]));
        expect(t.takeException(), isNull, reason: '$w');
        expect(t.getSize(find.byKey(const ValueKey('mo-sub-tiles-bgm:1'))).height, 52, reason: '$w');
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  group('去番剧页', () {
    test('没认出是哪部番的没有地方去', () {
      expect(moShowRoute(null, 'x'), isNull);
      expect(moShowRoute(7, '星屑邮局', back: '下载'), isA<MoSubjectRoute>());
    });
  });
}

class _Updates extends MoUpdates {
  ({bool stopped, Duration lasted})? now;
  void set(({bool stopped, Duration lasted})? v) {
    now = v;
    notifyListeners();
  }

  @override
  ({bool stopped, Duration lasted})? outage() => now;
}

MoFeedView _view(String id, {String? site}) => MoFeedView(
      feed: MoFeed(
          id: id, host: 'rss.example.com', secretKey: 'k', origin: site == null ? 'user' : 'site:$site', siteKey: site == null ? null : '$site:1:1', createdAt: _day, updatedAt: _day),
      items: const <MoFeedItem>[],
    );

class _Feeds extends MoFeeds {
  _Feeds(this.views) : super(secrets: MoSecretStore.memory());
  List<MoFeedView> views;
  @override
  bool get loaded => true;
  @override
  List<MoFeedView> get feeds => views;
  @override
  MoFeedView? view(String id) => views.where((v) => v.feed.id == id).firstOrNull;
  @override
  Future<void> load() async {}
  @override
  Future<void> refresh(String id) async {}
}

class _Downloads extends MoDownloads {
  _Downloads() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  List<MoQbitTorrent> list = const [];
  void set(List<MoQbitTorrent> next) {
    list = next;
    notifyListeners();
  }

  @override
  List<MoQbitTorrent> get torrents => list;
  @override
  bool moving(MoQbitTorrent t) => t.dlspeed > 0;
  @override
  Future<String> defaultSavePath() async => 'D:/x';
}

class _Tracking extends MoTracking {
  @override
  Future<MoTrackRecord> record(int subjectId) async => MoTrackRecord(subjectId: subjectId);
}

class _Subs extends MoSubscriptions {
  _Subs(MoFeeds feeds, MoDownloads downloads) : super(feeds: feeds, downloads: downloads, tracking: _Tracking());
  final List<MoSubscription> list = [];
  void add(MoSubscription s) {
    list.add(s);
    notifyListeners();
  }

  @override
  bool get loaded => true;
  @override
  List<MoSubscription> get subscriptions => List.unmodifiable(list);
  @override
  MoSubscription? byId(String id) => list.where((s) => s.id == id).firstOrNull;
  @override
  Future<void> load() async {}
  @override
  Future<void> updateRule(MoRule rule) async {
    final i = list.indexWhere((s) => s.rule.id == rule.id);
    list[i] = MoSubscription(follow: list[i].follow, rule: rule);
    notifyListeners();
  }

  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async => const MoEvalContext();
}
