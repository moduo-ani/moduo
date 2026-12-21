import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';
import 'package:nipaplay/moduo/library/mo_library_overview.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 媒体库。数据都是编的。
MoBgmSubject _subject(int id, String cn, {String name = '', String date = '2026-10-04', String platform = 'TV', int eps = 12, List<String> aliases = const []}) =>
    MoBgmSubject.fromJson({'id': id, 'name': name.isEmpty ? 'jp$id' : name, 'name_cn': cn, 'date': date, 'platform': platform, 'eps': eps, 'infobox': [
      if (aliases.isNotEmpty) {'key': '别名', 'value': [for (final a in aliases) {'v': a}]},
    ]});

MoRecognizedFileRow _file(int subject, double ep, {String folder = ''}) =>
    MoRecognizedFileRow(playablePath: 'D:\\Anime\\$subject\\$ep.mkv', subjectId: subject, seriesTitle: folder, episodeNumber: ep);

MoSeriesEntry _entry(int id, String name, {int collection = MoCollection.none, int epStatus = 0, Set<double>? files, String date = '2026-10-04', String platform = 'TV', DateTime? watched}) =>
    MoSeriesEntry(subjectId: id, name: name, collection: collection, epStatus: epStatus, fileEpisodes: files ?? {1}, date: date.isEmpty ? null : date, platform: platform, lastWatched: watched);

void main() {
  final now = DateTime(2026, 11, 16, 20); // 周一

  group('番剧列表的数据', () {
    test('本机有文件的、标了状态的番都在；名字中文名优先，没有用原名，再没有用文件夹里认出来的名字', () {
      final list = moBuildSeriesEntries(
        files: [_file(1, 1), _file(1, 2), _file(2, 1, folder: 'Kohaku'), _file(3, 1, folder: '文件夹名')],
        follows: [
          (subjectId: 1, title: '', collection: MoCollection.doing, epStatus: 1),
          (subjectId: 4, title: '只在追', collection: MoCollection.wish, epStatus: 0),
          (subjectId: 5, title: '没标记也没文件', collection: MoCollection.none, epStatus: 0),
          // 从 Bangumi 读回来的收藏：本机没有文件，也在列表里。
          (subjectId: 6, title: 'Bangumi 上在看', collection: MoCollection.doing, epStatus: 3),
        ],
        subjects: {1: _subject(1, '星屑邮局'), 2: _subject(2, '', name: 'Kohaku Houkago'), 4: _subject(4, '群青调律师')},
      );
      final byId = {for (final e in list) e.subjectId: e};
      expect(byId.keys.toSet(), {1, 2, 3, 4, 6});
      expect(byId[1]!.name, '星屑邮局');
      expect(byId[2]!.name, 'Kohaku Houkago');
      expect(byId[3]!.name, '文件夹名');
      expect((byId[4]!.hasFiles, byId[6]!.hasFiles, byId[6]!.collection, byId[6]!.name), (false, false, MoCollection.doing, 'Bangumi 上在看'));
    });

    test('按追番状态分组：顺序、空组不显示、「看过」「抛弃」默认收起；组里按最近看的（不再按「新 N」把有新集的排前面）', () {
      final entries = [
        _entry(1, '甲', collection: MoCollection.doing, watched: DateTime(2026, 11, 1)),
        _entry(2, '乙', collection: MoCollection.doing, epStatus: 0, files: {1}, watched: DateTime(2026, 10, 1)),
        _entry(3, '丙', collection: MoCollection.doing, watched: DateTime(2026, 11, 10), epStatus: 1),
        _entry(4, '丁', collection: MoCollection.done),
        _entry(5, '戊', collection: MoCollection.dropped),
        _entry(6, '己'),
      ];
      // 这一条只看状态组：「最近观看」是另一条，这里放在半年以后看。
      final groups = moGroupSeries(entries, grouping: MoSeriesGrouping.status, now: DateTime(2027, 6, 1));
      expect(groups.map((g) => g.label), ['在看', '看过', '抛弃', '没有标记']);
      expect(groups.map((g) => g.defaultCollapsed), [false, true, true, false]);
      // 只按最近看的时间：丙（11-10）、甲（11-01）、乙（10-01）。
      expect(groups.first.entries.map((e) => e.name), ['丙', '甲', '乙']);
    });

    test('按追番状态也有「最近观看」，放在最上面，和按时间的那一组一样', () {
      final entries = [
        for (var i = 0; i < 7; i++) _entry(i, '番$i', collection: i.isEven ? MoCollection.doing : MoCollection.done, watched: now.subtract(Duration(days: i * 2))),
        _entry(10, '很久以前', collection: MoCollection.doing, watched: now.subtract(const Duration(days: 40))),
        _entry(11, '没看过', collection: MoCollection.wish),
      ];
      final status = moGroupSeries(entries, grouping: MoSeriesGrouping.status, now: now);
      final time = moGroupSeries(entries, grouping: MoSeriesGrouping.time, now: now);
      expect(status.first.label, '最近观看');
      expect(status.first.defaultCollapsed, isFalse);
      expect(status.first.entries.map((e) => e.name), time.first.entries.map((e) => e.name));
      expect(status.first.entries.map((e) => e.name), ['番0', '番1', '番2', '番3', '番4'], reason: '30 天里、最多 5 部、最近的在上');
      expect(status.map((g) => g.label).skip(1), ['在看', '想看', '看过'], reason: '这些番在自己的状态组里照样列着');
      expect(status[1].entries.map((e) => e.name), containsAll(['番0', '很久以前']));
      // 一部都没看过：没有这一组。
      expect(moGroupSeries([_entry(11, '没看过', collection: MoCollection.wish)], grouping: MoSeriesGrouping.status, now: now).first.label, '想看');
    });

    test('按时间分组：「最近观看」（30 天里、最多 5 部、最近的在上）；最近四个季度；更早的合成一组收起；没有放送时间的在最后、收起；还没开播的季度排最上面', () {
      final groups = moGroupSeries([
        _entry(1, '今季', date: '2026-10-04', watched: now.subtract(const Duration(days: 1))),
        _entry(2, '夏季', date: '2026-07-01', watched: now.subtract(const Duration(days: 40))),
        _entry(3, '冬季', date: '2026-01-10', watched: now.subtract(const Duration(days: 3))),
        _entry(4, '去年', date: '2025-10-02'),
        _entry(5, '没日期', date: ''),
        _entry(6, '下季', date: '2027-01-08'),
      ], grouping: MoSeriesGrouping.time, now: now);
      expect(groups.map((g) => g.label), ['最近观看', '2027 年 1 月', '2026 年 10 月', '2026 年 7 月', '2026 年 1 月', '2025 年及更早', '没有放送时间']);
      expect(groups.first.entries.map((e) => e.name), ['今季', '冬季'], reason: '30 天里看过的，最近的在上');
      expect(groups[2].entries.map((e) => e.name), ['今季'], reason: '最近观看里的番在自己的季度里照样列着');
      expect(groups[5].defaultCollapsed, isTrue);
      expect(groups[5].entries.single.name, '去年');
      expect(groups.last.defaultCollapsed, isTrue);
      expect(groups.last.entries.single.name, '没日期');
      // 不在年底的时候写到月。
      final may = moGroupSeries([_entry(1, 'x', date: '2024-01-01')], grouping: MoSeriesGrouping.time, now: DateTime(2026, 5, 1));
      expect(may.single.label, '2025 年 4 月及更早');
      // 最近观看最多 5 部。
      final many = moGroupSeries([for (var i = 0; i < 8; i++) _entry(i, '$i', watched: now.subtract(Duration(days: i)))],
          grouping: MoSeriesGrouping.time, now: now);
      expect(many.first.entries.length, 5);
    });

    test('筛选：类型多选、只看本机有文件的、只看连载中的；不是默认值时 isDefault 是 false', () {
      final list = [
        _entry(1, 'TV', platform: 'TV'),
        _entry(2, '剧场版', platform: '剧场版'),
        _entry(3, 'OVA', platform: 'OVA'),
        _entry(4, 'WEB', platform: 'WEB'),
        _entry(5, '只在追', files: <double>{}, collection: MoCollection.wish),
        _entry(6, '老番', date: '2020-01-01'),
      ];
      List<String> names(MoSeriesFilter f) => [for (final g in moGroupSeries(list, grouping: MoSeriesGrouping.status, now: now, filter: f)) ...g.entries.map((e) => e.name)];
      expect(const MoSeriesFilter().isDefault, isTrue);
      expect(names(const MoSeriesFilter(kinds: {MoSeriesKind.tv})).toSet(), {'TV', '只在追', '老番'});
      expect(names(const MoSeriesFilter(onlyLocal: true)), isNot(contains('只在追')));
      expect(names(const MoSeriesFilter(onlyAiring: true)), isNot(contains('老番')));
      // 本机存着章节的和番剧页写的一个算法：填了总集数的最后一集放送就算放完，没填的满 30 天；没存章节的照旧按开播日期估。
      bool airing({int eps = 12, int count = 12, String? last}) => MoSeriesEntry(
            subjectId: 1,
            name: '',
            date: '2026-07-05',
            eps: eps,
            chapters: (count: count, lastDated: last == null ? null : DateTime.parse(last), lastHasDate: last != null),
          ).airingAt(DateTime(2026, 9, 25));
      expect(airing(last: '2026-09-20'), isFalse);
      expect(airing(last: '2026-09-27'), isTrue);
      expect(airing(eps: 24, last: '2026-09-20'), isTrue);
      expect(airing(eps: 0, last: '2026-09-20'), isTrue);
      expect(airing(eps: 0, last: '2026-08-20'), isFalse);
      expect(airing(count: 0), isTrue);
      expect(const MoSeriesFilter(onlyLocal: true).isDefault, isFalse);
    });

    test('搜索：中文名、原名、别名、文件夹名都能搜到，不分大小写', () {
      final list = moBuildSeriesEntries(
        files: [_file(1, 1, folder: 'Hoshikuzu Post')],
        follows: [(subjectId: 2, title: '', collection: MoCollection.wish, epStatus: 0)],
        subjects: {1: _subject(1, '星屑邮局', name: '星屑ポストオフィス'), 2: _subject(2, '月面邮差', aliases: ['Moon Mail'])},
      );
      expect(moSearchSeries(list, '邮').map((e) => e.name).toSet(), {'星屑邮局', '月面邮差'});
      expect(moSearchSeries(list, 'ポスト').single.name, '星屑邮局');
      expect(moSearchSeries(list, 'moon').single.name, '月面邮差');
      expect(moSearchSeries(list, 'hoshikuzu').single.name, '星屑邮局');
      expect(moSearchSeries(list, '  '), isEmpty);
    });

    test('500 部番、6000 个文件、3000 条观看记录：拼列表和分组的时间（报告用）', () {
      final files = [for (var s = 0; s < 500; s++) for (var e = 1; e <= 12; e++) _file(1000 + s, e.toDouble())];
      final follows = [for (var s = 0; s < 500; s += 2) (subjectId: 1000 + s, title: '', collection: MoCollection.doing, epStatus: 3)];
      final subjects = {for (var s = 0; s < 500; s++) 1000 + s: _subject(1000 + s, '番剧 $s')};
      final watched = {for (var i = 0; i < 3000; i++) 'd:/anime/${1000 + i % 500}/${(i % 12 + 1).toDouble()}.mkv': DateTime(2026, 11, 1).add(Duration(minutes: i))};
      final sw = Stopwatch()..start();
      final list = moBuildSeriesEntries(files: files, follows: follows, subjects: subjects, watchedAt: watched);
      final build = sw.elapsedMicroseconds;
      sw.reset();
      final groups = moGroupSeries(list, grouping: MoSeriesGrouping.status, now: now);
      final group = sw.elapsedMicroseconds;
      expect(list, hasLength(500));
      expect(groups.map((g) => g.label).take(2), ['最近观看', '在看'], reason: '观看记录都在 30 天里');
      // ignore: avoid_print
      print('[媒体库性能] 拼 500 部番的列表 ${(build / 1000).toStringAsFixed(1)} 毫秒，分组 ${(group / 1000).toStringAsFixed(1)} 毫秒');
      expect(build, lessThan(1000000));
    });

    test('今日放送（开关没开）：只算在看和想看的番，周一到周日按本机存的剧集', () {
      final days = moAiringDays(now: now, entries: [
        _entry(1, '在看的', collection: MoCollection.doing),
        _entry(2, '看过的', collection: MoCollection.done),
      ], episodesOf: {
        1: [MoBgmEpisode(id: 11, type: 0, sort: 7, ep: 7, airdate: '2026-11-16'), MoBgmEpisode(id: 12, type: 0, sort: 8, ep: 8, airdate: '2026-11-23')],
        2: [MoBgmEpisode(id: 21, type: 0, sort: 3, ep: 3, airdate: '2026-11-18')],
      });
      expect(days[0].single.item.displayName, '在看的');
      expect(days[0].single.ep, 7);
      expect(days.expand((d) => d).length, 1);
    });

    test('每日放送：从今天起七天，第一格今天、第二格明天', () {
      final wed = DateTime(2026, 11, 18, 9); // 周三
      final days = moAiringDays(now: wed, entries: [_entry(1, '在看的', collection: MoCollection.doing)], episodesOf: {
        1: [
          MoBgmEpisode(id: 11, type: 0, sort: 7, ep: 7, airdate: '2026-11-16'),
          MoBgmEpisode(id: 12, type: 0, sort: 8, ep: 8, airdate: '2026-11-18'),
          MoBgmEpisode(id: 13, type: 0, sort: 9, ep: 9, airdate: '2026-11-19'),
          MoBgmEpisode(id: 14, type: 0, sort: 10, ep: 10, airdate: '2026-11-23'),
          MoBgmEpisode(id: 15, type: 0, sort: 11, ep: 11, airdate: '2026-11-25'),
        ],
      });
      expect([for (final d in days) d.map((i) => i.ep).toList()], [
        [8], [9], [], [], [], [10], [],
      ], reason: '前天的和七天以后的不算');
    });
  });

  group('媒体库页面', () {
    late MoBangumiAccount account;
    late MoBangumiSync sync;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      account = MoBangumiAccount(secrets: MoSecretStore.memory(), clock: () => now);
      sync = MoBangumiSync(account: account, clock: () => now);
    });

    Future<MoSeriesIndex> pump(WidgetTester tester, List<MoSeriesEntry> entries,
        {int unrecognized = 0, Size size = const Size(1280, 900), MoSeriesIndex? reuse, MoFolderIndex? folders, VoidCallback? onAddSource,
        MoRecognitionSettings? recognition}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final index = reuse ?? MoSeriesIndex(load: () async => entries, unrecognized: () async => unrecognized);
      if (reuse == null) addTearDown(index.dispose);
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
            seriesBuilder: (context, entry, id) => Center(child: Text('series:$id:${entry?.name}')),
            overviewBuilder: (context) => const Center(child: Text('overview')),
            folders: folders ?? (MoFolderIndex()..debugSet(folders: const [])),
            folderBuilder: (context, key) => Center(child: Text('folder:$key')),
            banners: const SizedBox.shrink(),
            onAddSource: onAddSource,
            recognition: recognition,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return index;
    }

    final sample = [
      _entry(1, '星屑邮局', collection: MoCollection.doing, epStatus: 7, files: {7, 8}),
      _entry(2, '潮汐图书馆', collection: MoCollection.doing, epStatus: 1),
      _entry(3, '群青调律师', collection: MoCollection.wish, files: <double>{}),
      _entry(4, '雨后的温室', collection: MoCollection.done),
      _entry(5, '机械鲸落'),
    ];

    testWidgets('中栏：第一行「概览」；按状态分组、组头带数量；一行只有中文名，行尾不再有「新 N」；只在追的字是淡的；「看过」默认收起', (tester) async {
      await pump(tester, sample);
      expect(find.byKey(const ValueKey('mo-lib-overview')), findsOneWidget);
      expect(find.text('overview'), findsOneWidget);
      expect(find.text('在看'), findsOneWidget);
      expect(find.text('想看'), findsOneWidget);
      expect(find.text('看过'), findsOneWidget);
      expect(find.text('没有标记'), findsOneWidget);
      expect(find.text('新 1'), findsNothing, reason: '「新 N」换成了红点，没有订阅的新集时什么都不显示');
      // 行里没有图标、海报。
      final row = find.byKey(const ValueKey('mo-lib-row-1'));
      expect(find.descendant(of: row, matching: find.byType(Icon)), findsNothing);
      expect(find.descendant(of: row, matching: find.byType(Image)), findsNothing);
      final dim = tester.widget<MoMiddleRow>(find.byKey(const ValueKey('mo-lib-row-3')));
      expect(dim.dimmed, isTrue);
      // 字的颜色：常态 primary，只在追的 tertiary，只在追的选中时 secondary 加粗。
      final mo = tester.element(find.byType(MoLibraryPage)).mo;
      expect(tester.widget<Text>(find.text('潮汐图书馆')).style?.color, mo.textPrimary);
      expect(tester.widget<Text>(find.text('群青调律师')).style?.color, mo.textTertiary);
      await tester.tap(find.text('群青调律师'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text('群青调律师')).style?.color, mo.textSecondary);
      expect(tester.widget<Text>(find.text('群青调律师')).style?.fontWeight, MoFont.bold);
      expect(find.text('雨后的温室'), findsNothing, reason: '「看过」默认收起');
      // 折叠展开只由最前面的折叠键管
      await tester.tap(find.byKey(const ValueKey('mo-middle-group-toggle-看过')));
      await tester.pumpAndSettle();
      expect(find.text('雨后的温室'), findsOneWidget);
      // 点分组名：右栏是这一组的全部（页头「看过  N 部」、海报卡），分组名那一块是选中的样子；组照样能折叠
      await tester.tap(find.byKey(const ValueKey('mo-middle-group-看过')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-group-page-status-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-group-page-count')), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('mo-lib-group-card-')),
          findsWidgets);
      expect(tester.widget<MoMiddleGroupHeader>(find.byKey(const ValueKey('mo-lib-group-status-2'))).selected, isTrue);
      expect(find.text('雨后的温室'), findsWidgets, reason: '打开分组不改折叠');
      await tester.tap(find.byKey(const ValueKey('mo-middle-group-toggle-看过')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-group-page-status-2')), findsOneWidget, reason: '折叠不关右栏');
      // 选一部：右栏是番剧详情页，选中行加粗。
      await tester.tap(find.text('星屑邮局'));
      await tester.pumpAndSettle();
      expect(find.text('series:1:星屑邮局'), findsOneWidget);
      expect(tester.widget<MoMiddleRow>(row).selected, isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-lib-overview')));
      await tester.pumpAndSettle();
      expect(find.text('overview'), findsOneWidget);
    });

    testWidgets('分组行：整行一块、高 28、和「概览」同宽；箭头 16 和「概览」的图标同一格，名字和「概览」的字对齐；行左 0～32 点了收起展开；光标在箭头上只有箭头变色、整行不出底；其余部分整行悬停底；打开着整行选中底', (tester) async {
      // 桌面的高亮方式（测试默认按触摸算，悬停底不显示）
      final strategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
      await pump(tester, sample);
      final mo = tester.element(find.byType(MoLibraryPage)).mo;
      final overview = find.byKey(const ValueKey('mo-lib-overview'));
      final row = find.byKey(const ValueKey('mo-middle-group-row-在看'));
      final arrow = find.byKey(const ValueKey('mo-middle-group-arrow-在看'));
      final label = find.byKey(const ValueKey('mo-middle-group-label-在看'));
      Color? rowColor() => (tester.widget<AnimatedContainer>(row).decoration as BoxDecoration?)?.color;
      Color? arrowColor() => tester.widget<Icon>(arrow).color;
      // 尺寸和对齐
      expect(tester.getSize(row).height, 28);
      final ov = tester.getRect(find.descendant(of: overview, matching: find.byType(Container)).first);
      expect(tester.getRect(row).left, closeTo(ov.left, 0.5), reason: '和「概览」那一行左边齐');
      expect(tester.getRect(row).right, closeTo(ov.right, 0.5), reason: '和「概览」那一行右边齐');
      expect(tester.getSize(arrow).width, 16);
      final ovIcon = find.descendant(of: overview, matching: find.byType(Icon)).first;
      expect(tester.getCenter(arrow).dx, closeTo(tester.getCenter(ovIcon).dx, 0.5), reason: '箭头和「概览」的图标同一格');
      expect(tester.getRect(arrow).left - tester.getRect(row).left, closeTo(8, 0.5));
      final ovText = find.descendant(of: overview, matching: find.byType(Text)).first;
      expect(tester.getTopLeft(label).dx, closeTo(tester.getTopLeft(ovText).dx, 0.5), reason: '分组名和「概览」的字对齐（行左 32）');
      expect(tester.getTopLeft(label).dx - tester.getRect(row).left, closeTo(32, 0.5));
      // 常态：箭头 accent.text，整行没有底
      expect(arrowColor(), mo.accentText);
      expect(rowColor(), Colors.transparent);
      // 光标在箭头那一块：只有箭头变色，整行不出底
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(arrow));
      await tester.pumpAndSettle();
      expect(arrowColor(), mo.textPrimary);
      expect(rowColor(), Colors.transparent);
      // 按下：箭头 text.secondary
      await mouse.down(tester.getCenter(arrow));
      await tester.pumpAndSettle();
      expect(arrowColor(), mo.textSecondary);
      expect(rowColor(), Colors.transparent);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('潮汐图书馆'), findsNothing, reason: '点箭头收起了「在看」');
      // 行左 4（箭头左边的空处，还在 0～32 里）点了展开
      await tester.tapAt(tester.getRect(row).centerLeft + const Offset(4, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('潮汐图书馆'), findsOneWidget, reason: '行左 0～32 点了展开');
      // 光标在行的其余部分：整行悬停底，箭头和字的颜色不变
      await mouse.moveTo(tester.getCenter(label));
      await tester.pumpAndSettle();
      expect(rowColor(), mo.stateHover);
      expect(arrowColor(), mo.accentText);
      expect(tester.widget<Text>(label).style?.color, mo.accentText);
      // 点了打开这一组：整行选中底，分组名 text.primary 粗体；箭头照旧，移到箭头上照样只变箭头
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(rowColor(), mo.stateSelected);
      expect(tester.widget<Text>(label).style?.color, mo.textPrimary);
      expect(tester.widget<Text>(label).style?.fontWeight, MoFont.bold);
      await mouse.moveTo(tester.getCenter(arrow));
      await tester.pumpAndSettle();
      expect(arrowColor(), mo.textPrimary);
      expect(rowColor(), mo.stateSelected);
      await mouse.removePointer();
    });

    testWidgets('排序键：按状态 / 按时间，总有一个按下，记住；类型多选下拉：只勾 TV 写「TV」，勾两个用顿号，最后一个去不掉，记住', (tester) async {
      await pump(tester, [
        _entry(1, 'TV 番', platform: 'TV'),
        _entry(2, '剧场版番', platform: '剧场版', date: '2025-08-01'),
        _entry(3, 'OVA 番', platform: 'OVA'),
      ]);
      MoPressable sort(String g) => tester.widget<MoPressable>(find.byKey(ValueKey('mo-lib-sort-$g')));
      expect(sort('status').selected, isTrue);
      expect(sort('time').selected, isFalse);
      await tester.tap(find.byKey(const ValueKey('mo-lib-sort-time')));
      await tester.pumpAndSettle();
      expect(sort('time').selected, isTrue);
      expect(find.text('2025 年及更早'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString(MoLibraryPageState.sortKey), 'time');
      await tester.tap(find.byKey(const ValueKey('mo-lib-sort-status')));
      await tester.pumpAndSettle();
      // 类型：全勾着「全部类型」。
      expect(find.text('全部类型'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-lib-kinds')));
      await tester.pumpAndSettle();
      for (final k in ['ova', 'other']) {
        await tester.tap(find.byKey(ValueKey('mo-lib-kind-$k')));
        await tester.pumpAndSettle();
      }
      expect(find.text('TV、剧场版'), findsOneWidget);
      expect(find.text('OVA 番'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-lib-kind-movie')));
      await tester.pumpAndSettle();
      expect(find.text('TV'), findsWidgets);
      // 最后一个去不掉。
      await tester.tap(find.byKey(const ValueKey('mo-lib-kind-tv')));
      await tester.pumpAndSettle();
      expect(tester.state<MoLibraryPageState>(find.byType(MoLibraryPage)).filter.kinds, {MoSeriesKind.tv});
      expect((await SharedPreferences.getInstance()).getStringList(MoLibraryPageState.kindsKey), ['tv']);
      // 筛选里只剩「只看」：按下以后键保持按下，重置回来。
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-filter-tv')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter-local')));
      await tester.pumpAndSettle();
      expect(tester.widget<MoPressable>(find.byKey(const ValueKey('mo-lib-filter'))).selected, isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter-reset')));
      await tester.pumpAndSettle();
      expect(tester.state<MoLibraryPageState>(find.byType(MoLibraryPage)).filter.onlyLocal, isFalse);
    });

    testWidgets('以前的设置键（分组、番剧 / 文件夹）照旧值换成新的，然后删掉', (tester) async {
      SharedPreferences.setMockInitialValues({'moduo_library_grouping': 'season', 'moduo_library_view': 'folders'});
      await pump(tester, sample);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(MoLibraryPageState.sortKey), 'time');
      expect(prefs.getBool(MoLibraryPageState.filesKey), isTrue);
      expect(prefs.containsKey(MoLibraryPageState.legacyGroupingKey), isFalse);
      expect(prefs.containsKey(MoLibraryPageState.legacyViewKey), isFalse);
      expect(find.text('folder:null'), findsOneWidget, reason: '上次在文件管理，进来还是它');
    });

    testWidgets('工具行：类型下拉占剩下的宽度，右边两个排序键；筛选键在搜索框里最右边，弹层出在搜索框下面、和它等宽', (tester) async {
      await pump(tester, sample);
      final kinds = tester.getRect(find.byKey(const ValueKey('mo-lib-kinds')));
      final status = tester.getRect(find.byKey(const ValueKey('mo-lib-sort-status')));
      expect(kinds.right, lessThan(status.left));
      final search = tester.getRect(find.byKey(const ValueKey('mo-lib-search-series')));
      final filter = tester.getRect(find.byKey(const ValueKey('mo-lib-filter')));
      expect(filter.right, lessThan(search.right));
      expect(filter.left, greaterThan(search.center.dx), reason: '在搜索框末尾');
      expect(find.byKey(const ValueKey('mo-lib-view')), findsNothing, reason: '「番剧 | 文件夹」的切换去掉了');
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter')));
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.ancestor(of: find.byKey(const ValueKey('mo-lib-filter-local')), matching: find.byType(Material)).first);
      expect(menu.left, closeTo(search.left, 1.5));
      expect(menu.width, closeTo(search.width, 2));
      expect(menu.top, greaterThan(search.bottom - 1));
    });

    testWidgets('中栏标题右边的「+」只管添加来源：提示「添加来源」，点了直接出添加来源的对话框，没有菜单；打开文件、打开链接都不在这里', (tester) async {
      var added = 0;
      await pump(tester, sample, onAddSource: () => added++);
      final add = find.byKey(const ValueKey('mo-lib-add'));
      expect(tester.widget<MoIconButton>(add).tooltip, '添加来源');
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(added, 1, reason: '点了直接添加来源');
      expect(find.byType(MenuItemButton), findsNothing, reason: '没有下拉菜单');
      expect(tester.widget<MoIconButton>(add).selected, isFalse);
      for (final gone in ['打开文件', '打开链接', 'Ctrl O']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
    });

    testWidgets('筛选弹层、分组菜单用鼠标点开后拿焦点，Esc 关掉，焦点回到打开它的键', (tester) async {
      await pump(tester, sample);
      FocusNode buttonFocus(String key) =>
          Focus.of(tester.element(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Focus)).last));
      // 筛选：勾过一项以后按 Esc 也能关。
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mo-lib-filter-local')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-filter-airing')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-lib-filter-airing')), findsNothing);
      expect(buttonFocus('mo-lib-filter').hasFocus, isTrue, reason: '焦点回到筛选键');
    });

    testWidgets('弹层开着时点外面的输入框，弹层关掉，输入框拿到焦点、能打字（焦点不被要回打开弹层的键）', (tester) async {
      // 媒体库里筛选弹层正好盖住搜索框，点不到；这里用同一套弹层焦点（MoMenuFocus，MoSelect 里）旁边放一个输入框。
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(40),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MoSelect<int>(
                key: const ValueKey('select'),
                value: 1,
                options: const [MoSelectOption(1, '一'), MoSelectOption(2, '二')],
                onChanged: (_) {},
              ),
              const SizedBox(width: 400),
              SizedBox(width: 200, child: TextField(key: const ValueKey('field'), controller: text)),
            ]),
          ),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('select')));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
      tester.testTextInput.enterText('馆');
      await tester.pumpAndSettle();
      expect(text.text, '馆');
    });

    testWidgets('搜索：边打边筛、分组消失、行尾写状态；不再有「去首页搜」那一行；搜不到写「库里没有」；Esc 清空', (tester) async {
      await pump(tester, sample);
      await tester.enterText(find.byType(TextField), '馆');
      await tester.pumpAndSettle();
      expect(find.text('潮汐图书馆'), findsOneWidget);
      expect(find.text('在看'), findsOneWidget, reason: '行尾写状态');
      expect(find.byKey(const ValueKey('mo-middle-group-在看')), findsNothing, reason: '分组消失');
      expect(find.textContaining('去首页搜'), findsNothing);
      await tester.enterText(find.byType(TextField), '没有的番');
      await tester.pumpAndSettle();
      expect(find.text('库里没有「没有的番」'), findsOneWidget);
      expect(find.textContaining('去首页搜'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-middle-group-在看')), findsOneWidget);
    });

    testWidgets('中栏脚：「来源目录」那一行行尾写未识别的数（0 不写）；点了它留在原位、列表区往上换成大纲、右栏「全部来源」，再点回番剧；Bangumi 同步那一行的几种写法', (tester) async {
      await pump(tester, sample);
      expect(find.byKey(const ValueKey('mo-lib-unrecognized')), findsNothing);
      expect(find.text('连接 Bangumi'), findsOneWidget);
      // 识别关着时行尾写「识别未开启」，开着才写个数。
      await pump(tester, sample, unrecognized: 14, recognition: MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: true));
      expect(find.text('识别未开启'), findsOneWidget);
      expect(find.text('14 个未识别'), findsNothing);
      await pump(tester, sample, unrecognized: 14, recognition: MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true));
      expect(find.text('来源目录'), findsOneWidget);
      expect(find.text('14 个未识别'), findsOneWidget);
      final before = tester.getRect(find.byKey(const ValueKey('mo-lib-files')));
      await tester.tap(find.byKey(const ValueKey('mo-lib-files')));
      // 动画进行到一半：旧的列表区（类型下拉）和新的大纲都在，脚上那一行一直在原位。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('mo-lib-kinds')), findsOneWidget, reason: '旧的列表区正在滑走');
      expect(tester.getRect(find.byKey(const ValueKey('mo-lib-files-bar'))), before, reason: '入口不动');
      await tester.pumpAndSettle();
      expect(find.text('folder:null'), findsOneWidget, reason: '右栏是「全部来源」');
      expect(find.byKey(const ValueKey('mo-lib-files')), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('mo-lib-files-bar'))), before, reason: '还在脚上原来的位置');
      expect(find.text('14 个未识别'), findsOneWidget, reason: '整行照旧，未识别的数也在');
      expect(find.byKey(const ValueKey('mo-lib-kinds')), findsNothing, reason: '文件管理里没有工具行');
      expect((await SharedPreferences.getInstance()).getBool(MoLibraryPageState.filesKey), isTrue);
      await tester.tap(find.byKey(const ValueKey('mo-lib-files-bar')));
      await tester.pumpAndSettle();
      expect(find.text('overview'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-files')), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool(MoLibraryPageState.filesKey), isFalse);
      // 连着、正常：「已同步」；快到期：行尾黄字；到期：「Bangumi 令牌已到期」＋「更换」。
      account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'), expiresAt: now.add(const Duration(days: 200)));
      await tester.pumpAndSettle();
      expect(find.text('已同步'), findsOneWidget);
      account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'), expiresAt: now.add(const Duration(days: 12)));
      await tester.pumpAndSettle();
      expect(find.text('令牌 12 天后到期'), findsOneWidget);
      account.debugSet(user: const MoBgmUser(id: 7, username: 'acheng'), unauthorized: true);
      await tester.pumpAndSettle();
      expect(find.text('Bangumi 令牌已到期'), findsOneWidget);
      expect(find.text('更换'), findsOneWidget);
    });

    testWidgets('库是空的：中栏只有「概览」，右栏是空状态（添加来源、去首页找番）；「还没有番剧」只写一次', (tester) async {
      await pump(tester, const []);
      expect(find.byKey(const ValueKey('mo-lib-empty-line')), findsNothing);
      expect(find.text('还没有番剧'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-empty-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-lib-empty-discover')), findsOneWidget);
      expect(find.text('添加本机文件夹、WebDAV 或 SMB，或在首页把番标成想看'), findsOneWidget);
    });

    testWidgets('懒加载：500 部番时中栏只建看得见的行；打开和切换一部番的时间（报告用）', (tester) async {
      final many = [for (var i = 0; i < 500; i++) _entry(1000 + i, '番剧 $i', collection: MoCollection.all[i % 6], files: {1, 2, 3}, epStatus: i % 3)];
      final sw = Stopwatch()..start();
      await pump(tester, many);
      final open = sw.elapsedMilliseconds;
      final rows = find.byType(MoMiddleRow).evaluate().length;
      expect(rows, lessThan(80), reason: '只建看得见的');
      sw.reset();
      final first = find.byType(MoMiddleRow).at(1);
      final label = tester.widget<MoMiddleRow>(first).label;
      await tester.tap(first);
      await tester.pumpAndSettle();
      final switchMs = sw.elapsedMilliseconds;
      expect(find.textContaining(':$label'), findsOneWidget);
      // ignore: avoid_print
      print('[媒体库性能] 500 部番：打开媒体库（含分组、首帧）$open 毫秒，建了 $rows 行；切换一部番 $switchMs 毫秒');
      expect(open, lessThan(3000));
      expect(switchMs, lessThan(1500));
    });
  });


  testWidgets('首页「继续观看」：点番名去媒体库里这部番，点卡片照旧直接播', (tester) async {
    var played = 0, opened = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: SizedBox(
          width: 280,
          child: MoResumeCard(
            entry: MoResumeEntry(filePath: 'a.mkv', title: '星屑邮局', meta: '第 8 集', isNext: false, progress: 0.5, lastWatchTime: now, subjectId: 1),
            onTap: () => played++,
            onOpenSeries: () => opened++,
          ),
        ),
      ),
    ));
    await tester.tap(find.text('星屑邮局'));
    await tester.pump();
    expect((played, opened), (0, 1));
    await tester.tap(find.byType(AspectRatio));
    await tester.pump();
    expect((played, opened), (1, 1));
  });

  group('概览', () {
    testWidgets('页头「概览」和总数；今日放送只有追的番（开关没开）；最近入库按入库时间', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final entries = [
        MoSeriesEntry(subjectId: 1, name: '星屑邮局', collection: MoCollection.doing, fileEpisodes: {1}, firstSeen: 10),
        MoSeriesEntry(subjectId: 2, name: '潮汐图书馆', collection: MoCollection.doing, fileEpisodes: {1}, firstSeen: 20),
        const MoSeriesEntry(subjectId: 3, name: '群青调律师', collection: MoCollection.wish),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MoLibraryOverview(
            entries: entries,
            now: now,
            onOpenSeries: (_) {},
            historyOf: () async => const [],
            episodesOf: (id) async => id == 3 ? [MoBgmEpisode(id: 31, type: 0, sort: 7, ep: 7, airdate: '2026-11-16')] : null,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('概览'), findsOneWidget);
      expect(find.text('3 部 · 本机有 2 部 · 在看 2 部'), findsOneWidget);
      expect(find.text('今日放送'), findsOneWidget);
      expect(find.text('周一 · 11 月 16 日'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-air-card-3')), findsOneWidget);
      expect(find.text('想看'), findsWidgets);
      // 概览「今日放送」那一行照旧有第二行（只有每日放送页只写番名）。
      expect(find.descendant(of: find.byKey(const ValueKey('mo-air-card-3')), matching: find.text('第 7 集')), findsOneWidget);
      // 没有海报的卡片：番名居中、secondary 色。
      final title = tester.widget<Text>(find.byKey(const ValueKey('mo-lib-recent-title-1')));
      expect((title.textAlign, title.maxLines), (TextAlign.center, 3));
      final a = tester.getTopLeft(find.byKey(const ValueKey('mo-lib-recent-2'))).dx;
      final b = tester.getTopLeft(find.byKey(const ValueKey('mo-lib-recent-1'))).dx;
      expect(a, lessThan(b), reason: '最近入库：新入库的在前');
    });
  });
}
