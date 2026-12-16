import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/library/mo_new_episode_dots.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 媒体库中栏的红点：代替「新 N」，订阅的新一集下完入库才冒，
/// 点开这部番消失。冒不冒由订阅那边决定（moduo_subscriptions_test、moduo_downloads_test），这里看中栏怎么显示、怎么消失。
MoSeriesEntry _entry(int id, String name, {int collection = MoCollection.doing, int epStatus = 1, Set<double>? files, DateTime? watched}) =>
    MoSeriesEntry(subjectId: id, name: name, collection: collection, epStatus: epStatus, fileEpisodes: files ?? {1, 2, 3}, date: '2026-10-04', platform: 'TV', lastWatched: watched);

void main() {
  final now = DateTime(2026, 11, 19, 20);
  late MoNewEpisodeDots dots;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dots = MoNewEpisodeDots();
    MoNewEpisodeDots.debugInstance = dots;
  });
  tearDown(() => MoNewEpisodeDots.debugInstance = null);

  Future<void> pump(WidgetTester tester, List<MoSeriesEntry> entries) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final index = MoSeriesIndex(load: () async => entries, unrecognized: () async => 0);
    addTearDown(index.dispose);
    final account = MoBangumiAccount(secrets: MoSecretStore.memory(), clock: () => now);
    final sync = MoBangumiSync(account: account, clock: () => now);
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
          seriesBuilder: (context, entry, id) => Center(child: Text('series:$id')),
          overviewBuilder: (context) => const Center(child: Text('overview')),
          folders: MoFolderIndex()..debugSet(folders: const []),
          folderBuilder: (context, key) => Center(child: Text('folder:$key')),
          banners: const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final sample = [
    // 1：订阅的新一集下完入了库（冒红点）。2：本机文件夹里别处放进来的新集，看到 1、本机有 1–3（以前会写「新 2」）。
    _entry(1, '星屑邮局'),
    _entry(2, '潮汐图书馆'),
  ];

  testWidgets('只有订阅的新一集下完入库的番行尾一个红点：没有数字、status.danger、读屏「有新集」；别的新集不冒；没有「新 N」', (tester) async {
    await dots.mark(1);
    await pump(tester, sample);
    final dot = find.byKey(const ValueKey('mo-lib-dot-1'));
    expect(dot, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('mo-lib-row-1')), matching: dot), findsOneWidget, reason: '在那一行的行尾');
    expect(find.byKey(const ValueKey('mo-lib-dot-2')), findsNothing, reason: '本机文件夹里新放进来的集不冒红点');
    expect(find.textContaining('新 '), findsNothing, reason: '「新 N」去掉了');
    final circle = tester.widget<Container>(find.descendant(of: dot, matching: find.byType(Container)));
    final deco = circle.decoration! as BoxDecoration;
    expect(deco.shape, BoxShape.circle);
    expect(deco.color, tester.element(dot).mo.statusDanger);
    expect(tester.getSize(find.descendant(of: dot, matching: find.byType(Container))), const Size(MoNewDot.size, MoNewDot.size));
    // 红点的读屏文字并进这一行：读出来是「星屑邮局」加「有新集」。
    expect(tester.getSemantics(find.byKey(const ValueKey('mo-lib-row-1'))).label, contains('有新集'));
    final row = tester.widget<MoMiddleRow>(find.byKey(const ValueKey('mo-lib-row-1')));
    expect(row.trailing, isA<MoNewDot>());
  });

  testWidgets('点开这部番（右栏显示它的番剧页）红点消失、存下来；之后订阅再有新一集下完入库又冒出来', (tester) async {
    await dots.mark(1);
    await pump(tester, sample);
    await tester.tap(find.byKey(const ValueKey('mo-lib-row-1')));
    await tester.pumpAndSettle();
    expect(find.text('series:1'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-lib-dot-1')), findsNothing);
    expect(dots.has(1), isFalse);
    expect((await SharedPreferences.getInstance()).getStringList(MoNewEpisodeDots.prefsKey), isEmpty);
    // 番剧页开着的时候又有新一集下完：照样冒（下次点开才消失）。
    await tester.tap(find.byKey(const ValueKey('mo-lib-row-2')));
    await tester.pumpAndSettle();
    await dots.mark(1);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-lib-dot-1')), findsOneWidget);
  });

  testWidgets('「最近观看」里的番在状态组里还有一行：点开后两行都高亮，不报 GlobalKey 重复', (tester) async {
    await pump(tester, [_entry(1, '星屑邮局', watched: now.subtract(const Duration(days: 1))), _entry(2, '潮汐图书馆')]);
    expect(find.byKey(const ValueKey('mo-lib-row-1')), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('mo-lib-row-1')).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('series:1'), findsOneWidget);
    expect(tester.widgetList<MoMiddleRow>(find.byKey(const ValueKey('mo-lib-row-1'))).map((r) => r.selected), [true, true]);
    // 从别处换到这部番（比如首页点进来）也一样。
    await tester.tap(find.byKey(const ValueKey('mo-lib-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-lib-row-1')).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('series:1'), findsOneWidget);
  });

  testWidgets('重开摩多红点还在（读设置）', (tester) async {
    SharedPreferences.setMockInitialValues({MoNewEpisodeDots.prefsKey: ['1']});
    await pump(tester, sample);
    expect(find.byKey(const ValueKey('mo-lib-dot-1')), findsOneWidget);
  });

  test('不按看没看过算：标了看过也不消失；只有点开才消失', () async {
    await dots.mark(5);
    expect(dots.has(5), isTrue);
    await dots.mark(5);
    expect(dots.subjects, {5}, reason: '重复冒不重复记');
    await dots.clear(5);
    expect(dots.has(5), isFalse);
  });
}
