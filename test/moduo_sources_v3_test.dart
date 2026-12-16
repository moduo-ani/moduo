import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_folder_columns.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 来源目录：四种看法、单击选中双击打开、多选、批量指定、全部来源。
const _nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: '客厅 NAS', address: 'https://nas.example.test/dav');
const _dir = '连载中/星屑邮局';

MoFolderFile _file(String name, {int? subject, double? ep, int size = 1600 << 20}) => MoFolderFile(
      source: _nas,
      relPath: '$_dir/$name',
      dirPath: _dir,
      name: name,
      locator: '/$_dir/$name',
      playablePath: 'https://nas.example.test/dav/$_dir/$name',
      size: size,
      subjectId: subject,
      seriesTitle: subject == null ? null : '星屑邮局',
      episodeNumber: ep,
    );

String _ep(int i) => '[晨星字幕组] Hoshikuzu Post Office - 0$i [1080p][CHS].mkv';
const _ncop = '[晨星字幕组] Hoshikuzu Post Office - NCOP [1080p].mkv';
const _ass = '[晨星字幕组] Hoshikuzu Post Office - 08 [1080p][CHS].ass';

final _files = [
  for (var i = 1; i <= 9; i++) _file(_ep(i), subject: 1, ep: i.toDouble()),
  _file(_ncop, size: 212 << 20),
];

MoFolderIndex _index({Set<String> unreachable = const {}}) => MoFolderIndex()
  ..debugSet(
    folders: [const MoFolderSummary(source: _nas, groupDir: _dir, files: 10, recognized: 9, bytes: 10 << 30, subjects: {1: (title: '星屑邮局', files: 9)})],
    sources: [const MoFolderSource(source: _nas, roots: [MoScanRoot(id: 1, source: _nas, relPath: '连载中', locator: '/连载中/')])],
    unreachable: unreachable,
    extras: {
      moFolderKey(_nas, _dir): [
        const MoListedEntry(name: _ass, isDirectory: false, locator: '/x.ass', size: 41 << 10),
        // 压缩包不列，外挂音轨列（筛选在 extrasOf 那一层）
        const MoListedEntry(name: '字体包.7z', isDirectory: false, locator: '/x.7z', size: 37 << 20),
        const MoListedEntry(name: '星屑邮局 - 08.mka', isDirectory: false, locator: '/x.mka', size: 37 << 20),
      ],
    },
  );

/// 只记下写了什么，不读库。
class _Correction extends MoLibraryCorrection {
  _Correction() : super(store: () async => throw StateError('不读库'), sources: () async => const []);
  final List<List<MoCorrectionTarget>> many = [];
  int undone = 0;

  @override
  bool get searchEnabled => true;

  @override
  Future<MoCorrectionTarget?> target(MoSourceRef source, String groupDir) async => MoCorrectionTarget(
        source: source,
        groupDir: groupDir,
        files: [for (final f in _files) MoRecFile(relPath: f.relPath, title: 'Hoshikuzu Post Office', episode: f.episodeNumber)],
        state: MoRecState.auto,
        subjectId: 1,
        title: '星屑邮局',
      );

  @override
  Future<MoBgmSubject?> subject(int id) async => const MoBgmSubject(id: 1, name: 'Hoshikuzu Yuubinkyoku', nameCn: '星屑邮局');

  @override
  Future<List<MoBgmSubject>> search(String keyword) async => const [];

  @override
  Future<Future<void> Function()> assignMany(List<MoCorrectionTarget> targets, MoBgmSubject subject) async {
    many.add(targets);
    return () async => undone++;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoFolderViewPref.instance.debugReset();
    MoFolderColumns.instance.value = const MoFolderWidths();
  });

  Future<void> pump(WidgetTester tester, Widget page, {Size size = const Size(1440, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: page)));
    await tester.pumpAndSettle();
  }

  Widget page({MoFolderIndex? index, MoLibraryCorrection? correction, MoSeriesIndex? series, ValueChanged<int>? onOpenSeries, String dir = _dir, Key? key}) =>
      MoFolderPage(
        key: key,
        folderKey: moFolderKey(_nas, dir),
        index: index ?? _index(),
        seriesIndex: series,
        correction: correction,
        onOpenSeries: onOpenSeries ?? (_) {},
        onOpenFolder: (_) {},
        files: (s, g) async => _files,
        clock: () => DateTime(2026, 11, 19, 22),
      );

  Finder row(String name) => find.byKey(ValueKey('mo-folder-file-$_dir/$name'));
  String? selectedText() => find.byKey(const ValueKey('mo-folder-selected')).evaluate().isEmpty
      ? null
      : (find.byKey(const ValueKey('mo-folder-selected')).evaluate().single.widget as Text).data;
  String? selectedMeta() => (find.byKey(const ValueKey('mo-folder-selected-meta')).evaluate().singleOrNull?.widget as Text?)?.data;

  Future<void> withKey(WidgetTester tester, LogicalKeyboardKey key, Future<void> Function() body) async {
    await tester.sendKeyDownEvent(key);
    await body();
    await tester.sendKeyUpEvent(key);
  }

  group('选中（MoSelection）', () {
    test('单击只选它；Ctrl 加选、再点去掉；Shift 从上次单击的那一项连选；Ctrl+Shift 在原来的上面加一段', () {
      final s = MoSelection()..setOrder(['a', 'b', 'c', 'd', 'e', 'f']);
      s.click('b');
      expect(s.selected, {'b'});
      s.click('d', shift: true);
      expect(s.selected, {'b', 'c', 'd'});
      s.click('a', shift: true);
      expect(s.selected, {'a', 'b'}, reason: '连选的起点不变');
      s.click('f', ctrl: true);
      expect(s.selected, {'a', 'b', 'f'});
      s.click('f', ctrl: true);
      expect(s.selected, {'a', 'b'});
      s.click('d');
      s.click('f', ctrl: true, shift: true);
      expect(s.selected, {'d', 'e', 'f'});
    });

    test('方向键挪、Shift 扩选；全选；右键点没选中的只选它、点选中的不变；列表变了去掉不在的', () {
      final s = MoSelection()..setOrder(['a', 'b', 'c', 'd']);
      s.move(1);
      expect(s.selected, {'a'}, reason: '还没选过从第一项开始');
      s.move(1);
      expect(s.selected, {'b'});
      s.move(2, shift: true);
      expect(s.selected, {'b', 'c', 'd'});
      s.move(5);
      expect(s.selected, {'d'}, reason: '到头就停');
      s.selectAll();
      expect(s.length, 4);
      s.press('c');
      expect(s.length, 4, reason: '右键点在选中里：不变');
      s.clear();
      s.click('a');
      s.press('c');
      expect(s.selected, {'c'});
      s.setOrder(['a', 'b']);
      expect(s.isEmpty, isTrue);
    });
  });

  group('来源目录 · 看法', () {
    testWidgets('看法键在工具条右边，菜单四项、当前的打勾；换了马上换样子，记在设置里，重开还是它', (tester) async {
      await pump(tester, page());
      expect(find.byKey(const ValueKey('mo-folder-table')), findsOneWidget, reason: '默认详细信息');
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-view')), matching: find.text('详细信息')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-view')));
      await tester.pumpAndSettle();
      for (final v in ['详细信息', '小图标', '中图标', '大图标']) {
        expect(find.descendant(of: find.byType(MenuItemButton), matching: find.text(v)), findsOneWidget, reason: v);
      }
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-view-detail')), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-folder-view-medium')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-table')), findsNothing);
      expect(find.byKey(const ValueKey('mo-folder-icons')), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString(MoFolderViewPref.prefsKey), 'medium');
      // 重开（读回设置）。
      MoFolderViewPref.instance.debugReset();
      await pump(tester, page(key: const ValueKey('again')));
      expect(find.byKey(const ValueKey('mo-folder-icons')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-view')), matching: find.text('中图标')), findsOneWidget);
    });

    testWidgets('小图标一项 32 高、一列最窄 280；中图标最窄 148；大图标最窄 236，名字下面一行灰字', (tester) async {
      final series = MoSeriesIndex(
          load: () async => [const MoSeriesEntry(subjectId: 1, name: '星屑邮局', posterPath: r'C:\nope\poster.jpg')], unrecognized: () async => 0);
      addTearDown(series.dispose);
      await tester.runAsync(() => series.refresh());
      MoFolderViewPref.instance.value = MoFolderView.small;
      await pump(tester, page(series: series));
      final first = row(_ep(1));
      expect(tester.getSize(first).height, 32);
      expect(tester.getSize(first).width, greaterThanOrEqualTo(280));
      MoFolderViewPref.instance.value = MoFolderView.medium;
      await tester.pumpAndSettle();
      expect(tester.getSize(row(_ep(1))).width, greaterThanOrEqualTo(148));
      expect(tester.getSize(row(_ep(1))).width, lessThan(148 * 2));
      expect(find.text('星屑邮局 第 1 集 · 1.6 GB'), findsNothing, reason: '中图标没有那行灰字');
      // 认出来的视频：框左下角写集数；没认出来的、字幕、别的文件是类型图标。
      expect(find.byKey(ValueKey('mo-folder-tile-ep-f:$_dir/${_ep(3)}')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-tile-ep-f:$_dir/$_ncop')), findsNothing);
      MoFolderViewPref.instance.value = MoFolderView.large;
      await tester.pumpAndSettle();
      expect(tester.getSize(row(_ep(1))).width, greaterThanOrEqualTo(236));
      expect(find.text('星屑邮局 第 1 集 · 1.6 GB'), findsOneWidget);
      expect(find.text('未识别 · 212 MB'), findsOneWidget);
      expect(find.text('41 KB'), findsOneWidget, reason: '字幕只写大小');
    });

    testWidgets('图标看法里按详细信息里点的那一列排', (tester) async {
      await pump(tester, page());
      await tester.tap(find.byKey(const ValueKey('mo-folder-sort-size')));
      await tester.pumpAndSettle();
      MoFolderViewPref.instance.value = MoFolderView.small;
      await tester.pumpAndSettle();
      final ass = tester.getTopLeft(row(_ass));
      final big = tester.getTopLeft(row(_ep(9)));
      expect(ass.dy < big.dy || (ass.dy == big.dy && ass.dx < big.dx), isTrue, reason: '小的在前');
    });
  });

  group('来源目录 · 选中', () {
    testWidgets('单击选中（工具条换成「已选 1 项」、大小、指定番剧、重新识别、×），Shift 连选、Ctrl 加选，详细信息里连着的几行连成一块', (tester) async {
      await pump(tester, page());
      expect(find.text('12 个文件 · 14.3 GB · 1 个未识别'), findsOneWidget);
      await tester.tap(row(_ep(3)));
      await tester.pump();
      expect(selectedText(), '已选 1 项');
      expect(selectedMeta(), '1.6 GB');
      expect(find.text('12 个文件 · 14.3 GB · 1 个未识别'), findsNothing);
      expect(find.byKey(const ValueKey('mo-folder-sel-assign')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-sel-reidentify')), findsOneWidget);
      expect(find.byTooltip('取消选择  Esc'), findsOneWidget);
      await withKey(tester, LogicalKeyboardKey.shiftLeft, () async {
        await tester.tap(row(_ep(5)));
        await tester.pump();
      });
      expect(selectedText(), '已选 3 项');
      await withKey(tester, LogicalKeyboardKey.controlLeft, () async {
        await tester.tap(row(_ncop));
        await tester.pump();
      });
      expect(selectedText(), '已选 4 项');
      expect(selectedMeta(), '4.9 GB');
      // 连着的 03、04、05：中间那一行上下都没有圆角。
      BoxDecoration deco(String name) =>
          tester.widget<Container>(find.descendant(of: row(name), matching: find.byType(Container)).first).decoration! as BoxDecoration;
      expect(deco(_ep(4)).borderRadius, BorderRadius.zero);
      expect((deco(_ep(3)).borderRadius! as BorderRadius).bottomLeft, Radius.zero);
      expect((deco(_ep(3)).borderRadius! as BorderRadius).topLeft, isNot(Radius.zero));
      expect(deco(_ep(4)).color, isNotNull);
      expect(deco(_ep(6)).color, isNull);
      // ×：取消。
      await tester.tap(find.byKey(const ValueKey('mo-folder-sel-clear')));
      await tester.pump();
      expect(selectedText(), isNull);
    });

    testWidgets('键盘：Ctrl A 全选、Esc 取消、方向键挪、Shift 加方向键扩选；点空白处取消', (tester) async {
      await pump(tester, page());
      await tester.tap(row(_ep(2)));
      await tester.pump();
      await withKey(tester, LogicalKeyboardKey.controlLeft, () => tester.sendKeyEvent(LogicalKeyboardKey.keyA));
      await tester.pump();
      expect(selectedText(), '已选 12 项');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(selectedText(), isNull);
      await tester.tap(row(_ep(5)));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(selectedText(), '已选 1 项');
      expect(tester.widget<Semantics>(find.descendant(of: row(_ep(6)), matching: find.byType(Semantics)).first).properties.selected, isTrue);
      await withKey(tester, LogicalKeyboardKey.shiftLeft, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      });
      await tester.pump();
      expect(selectedText(), '已选 3 项');
      await tester.tapAt(const Offset(800, 880));
      await tester.pump();
      expect(selectedText(), isNull, reason: '点空白处取消');
    });

    testWidgets('行里的番名、「更多」单击做它们自己的事，不改变选中', (tester) async {
      final opened = <int>[];
      await pump(tester, page(onOpenSeries: opened.add));
      await tester.tap(row(_ep(1)));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('mo-folder-series-$_dir/${_ep(4)}')));
      await tester.pump();
      expect(opened, [1]);
      expect(selectedText(), '已选 1 项');
      expect(tester.widget<Semantics>(find.descendant(of: row(_ep(4)), matching: find.byType(Semantics)).first).properties.selected, isFalse);
      await tester.tap(find.byKey(ValueKey('mo-folder-more-$_dir/${_ep(6)}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-more-assign')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selectedText(), '已选 1 项');
    });

    testWidgets('只选了字幕和别的文件：「指定番剧」「重新识别」禁用；右键先选中再出菜单（两个操作加「复制路径」）', (tester) async {
      await pump(tester, page());
      await tester.tap(row(_ass));
      await tester.pump();
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-folder-sel-assign'))).onTap, isNull);
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-folder-sel-reidentify'))).onTap, isNull);
      await tester.tap(row(_ep(2)), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(selectedText(), '已选 1 项', reason: '右键点没选中的那一项：只选它');
      expect(find.byKey(const ValueKey('mo-folder-context-assign')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-context-reidentify')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-folder-context-locate')), matching: find.text('复制路径')), findsOneWidget);
    });

    testWidgets('多选以后「指定番剧」：一个对话框选一部、主按钮写「指定 2 个文件」（对话框本身就是确认），只写选中的视频（字幕不算）；做完出提示条，能撤销', (tester) async {
      final correction = _Correction();
      await pump(tester, page(correction: correction));
      await tester.tap(row(_ep(1)));
      await tester.pump();
      await withKey(tester, LogicalKeyboardKey.controlLeft, () async {
        await tester.tap(row(_ncop));
        await tester.pump();
        await tester.tap(row(_ass));
        await tester.pump();
      });
      expect(selectedText(), '已选 3 项');
      await tester.tap(find.byKey(const ValueKey('mo-folder-sel-assign')));
      await tester.pumpAndSettle();
      expect(find.text('已选 3 项 · 10 个视频 · 客厅 NAS'), findsNothing, reason: '对话框里的视频数是选中的视频，不是整组');
      expect(find.byKey(const ValueKey('mo-correction-head')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-correction-mode')), findsNothing, reason: '批量时不选集数对法');
      expect(find.byKey(const ValueKey('mo-correction-not-anime')), findsNothing);
      expect(find.text('已选 2 项 · 2 个视频 · 客厅 NAS'), findsOneWidget, reason: '顶上的数只算真的会被指定的');
      expect(find.text('集数按文件名里的集号对，对不上的只记番名'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('mo-correction-save')), matching: find.text('指定 2 个文件')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-correction-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-confirm-ok')), findsNothing, reason: '不另弹确认框');
      expect(correction.many, hasLength(1));
      expect(correction.many.single.map((t) => t.fileRelPath).toSet(), {'$_dir/${_ep(1)}', '$_dir/$_ncop'});
      expect(find.text('2 个文件已指定为「星屑邮局」'), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(correction.undone, 1);
    });

    testWidgets('对话框里点取消：什么都不写', (tester) async {
      final correction = _Correction();
      await pump(tester, page(correction: correction));
      await tester.tap(row(_ep(1)));
      await tester.pump();
      await withKey(tester, LogicalKeyboardKey.shiftLeft, () async {
        await tester.tap(row(_ep(3)));
        await tester.pump();
      });
      await tester.tap(find.byKey(const ValueKey('mo-folder-sel-assign')));
      await tester.pumpAndSettle();
      expect(find.text('指定 3 个文件'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(correction.many, isEmpty);
      expect(find.byKey(const ValueKey('mo-folder-toast')), findsNothing);
    });

    testWidgets('「重新识别」：选中的视频所在的那一组重认一次，别的组不动；跑的时候写「正在识别…」', (tester) async {
      final reprocessed = <String>[];
      final index = MoFolderIndex(reprocess: (s, g) async => reprocessed.add(g))
        ..debugSet(folders: [
          const MoFolderSummary(source: _nas, groupDir: _dir, files: 10, recognized: 9, bytes: 1, subjects: {}),
          const MoFolderSummary(source: _nas, groupDir: '连载中/别的番', files: 3, recognized: 3, bytes: 1, subjects: {}),
        ], sources: [const MoFolderSource(source: _nas)]);
      addTearDown(index.dispose);
      await pump(tester, page(index: index));
      await tester.tap(row(_ep(1)));
      await tester.pump();
      await withKey(tester, LogicalKeyboardKey.controlLeft, () async {
        await tester.tap(row(_ep(2)));
        await tester.pump();
      });
      await tester.tap(find.byKey(const ValueKey('mo-folder-sel-reidentify')));
      await tester.pumpAndSettle();
      expect(reprocessed, [_dir], reason: '两个视频在同一组：只认一次');
      expect(find.text('已重新识别 10 个文件'), findsOneWidget);
      expect(selectedText(), '已选 2 项', reason: '跑完照旧选着');
    });

    testWidgets('选中的文件夹下面又分了几部：「指定番剧」禁用、悬停写「选中的文件夹里不止一部番」；「重新识别」照常', (tester) async {
      final index = MoFolderIndex()
        ..debugSet(folders: [
          const MoFolderSummary(source: _nas, groupDir: '连载中/秋季合集/甲', files: 3, recognized: 3, bytes: 1, subjects: {}),
          const MoFolderSummary(source: _nas, groupDir: '连载中/秋季合集/乙', files: 2, recognized: 2, bytes: 1, subjects: {}),
        ], sources: [const MoFolderSource(source: _nas)], dirs: const [
          MoDirRow(source: _nas, rel: '连载中'),
          MoDirRow(source: _nas, rel: '连载中/秋季合集'),
          MoDirRow(source: _nas, rel: '连载中/秋季合集/甲', videos: 3),
          MoDirRow(source: _nas, rel: '连载中/秋季合集/乙', videos: 2),
        ]);
      await pump(tester, page(index: index, dir: '连载中'));
      await tester.tap(find.byKey(ValueKey('mo-folder-dir-${moFolderKey(_nas, '连载中/秋季合集')}')));
      await tester.pump();
      final assign = tester.widget<MoButton>(find.byKey(const ValueKey('mo-folder-sel-assign')));
      expect(assign.onTap, isNull);
      expect(assign.tooltip, '选中的文件夹里不止一部番');
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-folder-sel-reidentify'))).onTap, isNotNull);
      expect(selectedMeta(), '5 个文件');
    });

    testWidgets('换一个文件夹，选中清空', (tester) async {
      final index = _index();
      await pump(tester, page(index: index));
      await tester.tap(row(_ep(1)));
      await tester.pump();
      expect(selectedText(), '已选 1 项');
      await pump(tester, page(index: index, dir: '连载中'));
      expect(selectedText(), isNull);
    });

    testWidgets('中图标里也能选：整格的底色；悬停视频出播放键，点它不改选中', (tester) async {
      MoFolderViewPref.instance.value = MoFolderView.medium;
      await pump(tester, page(index: _index(unreachable: {})));
      await tester.tap(row(_ep(2)));
      await tester.pump();
      expect(selectedText(), '已选 1 项');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(row(_ep(4))));
      await tester.pump();
      expect(find.byKey(ValueKey('mo-folder-tile-play-f:$_dir/${_ep(4)}')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-folder-tile-play-f:$_dir/$_ass')), findsNothing);
    });
  });

  group('来源目录 · 拖列宽', () {
    testWidgets('拖的时候那一条一直画到列表底；识别为最窄 120', (tester) async {
      await pump(tester, page());
      final rec = find.byKey(const ValueKey('mo-folder-col-handle-recognized'));
      final g = await tester.startGesture(tester.getCenter(rec), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(400, 0));
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-folder-col-line')), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('mo-folder-col-line'))).height, greaterThan(400));
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-folder-col-line')), findsNothing);
      expect(MoFolderColumns.instance.value.recognized, MoFolderWidths.minRecognized);
    });
  });
}
