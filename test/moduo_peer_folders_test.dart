import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_folder_index.dart';
import 'package:nipaplay/moduo/library/mo_library_folder_pages.dart';
import 'package:nipaplay/moduo/library/mo_library_folders.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/remote/mo_peer_paths.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'moduo_shot_dir.dart';

/// 来源目录里的另一台摩多：卡片、打开文件夹、连不上。设 `MODUO_SHOTS_DIR` 时把每个状态存成图。
const _pc = MoSourceRef(MoSourceKind.moduo, 'pc', label: '客厅电脑', address: '192.168.1.20:1280');
const _old = MoSourceRef(MoSourceKind.moduo, 'host-b', label: '书房电脑', address: '192.168.1.31:1280');
const _disk = MoSourceRef(MoSourceKind.local, r'D:\番剧');
final _now = DateTime(2026, 12, 17, 21);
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

class _Peers extends MoPeerSync {
  final List<String> calls = [];
  @override
  Future<void> sync(String hostId, {bool fresh = false}) async => calls.add('sync $hostId');
  @override
  Future<bool> rescan(String hostId) async {
    calls.add('rescan $hostId');
    return true;
  }
}

void main() {
  late _Peers peers;
  late MoFolderIndex index;
  final screen = GlobalKey();

  MoPeer pc(MoPeerState state, {bool scanning = false}) => MoPeer(
      host: (id: 'a', name: '客厅电脑', baseUrl: 'http://192.168.1.20:1280'),
      sourceId: 'pc', state: state, scanning: scanning, folders: 2, videos: 214, lastScanAt: DateTime(2026, 12, 17, 20, 15));
  MoPeer old() => const MoPeer(host: (id: 'b', name: '书房电脑', baseUrl: 'http://192.168.1.31:1280'), state: MoPeerState.online, legacy: true, folders: 1);

  const dir = 'anime/星屑邮局';
  MoFolderFile file(MoSourceRef s, int ep, {int? subject = 1}) => MoFolderFile(
        source: s, relPath: '$dir/星屑邮局 - 0$ep.mkv', dirPath: dir, name: '星屑邮局 - 0$ep.mkv', locator: '/D:/$dir/$ep.mkv',
        playablePath: 'moduo://${s.id}/D:/$dir/$ep.mkv', size: 1400 << 20, subjectId: subject, seriesTitle: subject == null ? null : '星屑邮局',
        episodeNumber: ep.toDouble());

  setUpAll(() async {
    if (_shotsDir != null) await _loadFonts();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoPeerSync.debugInstance = peers = _Peers()..debugSet([pc(MoPeerState.online), old()]);
    MoScanRoot root(int id, MoSourceRef s, String rel, {DateTime? at}) =>
        MoScanRoot(id: id, source: s, relPath: rel, locator: '/$rel', lastScanAt: at);
    index = MoFolderIndex()
      ..debugSet(
        sources: [
          MoFolderSource(source: _disk, roots: [root(1, _disk, '')], lastScanAt: DateTime(2026, 12, 17, 20, 40)),
          MoFolderSource(source: _pc, roots: [root(2, _pc, 'anime'), root(3, _pc, '连载中')], lastScanAt: DateTime(2026, 12, 17, 20, 15)),
          MoFolderSource(source: _old, roots: [root(4, _old, '番剧')]),
        ],
        folders: const [
          MoFolderSummary(source: _disk, groupDir: '潮汐图书馆', files: 12, recognized: 10, bytes: 12 << 30, subjects: {2: (title: '潮汐图书馆', files: 10)}),
          MoFolderSummary(source: _pc, groupDir: dir, files: 3, recognized: 2, bytes: 3 << 30, subjects: {1: (title: '星屑邮局', files: 2)}),
          MoFolderSummary(source: _pc, groupDir: '连载中/纸飞机航线', files: 9, recognized: 9, bytes: 9 << 30, subjects: {3: (title: '纸飞机航线', files: 9)}),
        ],
      );
  });
  tearDown(() {
    MoPeerSync.debugInstance = null;
    MoPeerPaths.debugClear();
    index.dispose();
  });

  Future<void> pump(WidgetTester t, Widget child) async {
    t.view.physicalSize = const Size(1128, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: RepaintBoundary(key: screen, child: Scaffold(body: child)),
    ));
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (_shotsDir == null) return;
    final box = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async => (await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    File('$_shotsDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!);
  }

  Finder card(MoSourceRef s) => find.byKey(ValueKey('mo-folder-source-${s.key}'));
  Finder inCard(MoSourceRef s, String text) => find.descendant(of: card(s), matching: find.text(text));
  Future<List<String>> menuOf(WidgetTester t, MoSourceRef s) async {
    await t.tap(find.byKey(ValueKey('mo-folder-source-more-${s.key}')));
    await t.pump(const Duration(milliseconds: 400));
    final items = t.widgetList<MenuItemButton>(find.byType(MenuItemButton)).toList();
    final out = [for (final i in items) '${(i.child! as Text).data}${i.onPressed == null ? '（禁用）' : ''}'];
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 400));
    return out;
  }

  MoFolderPage page(MoSourceRef s, {String rel = dir, List<MoFolderFile>? files, ValueChanged<int>? onSeries}) => MoFolderPage(
        key: UniqueKey(),
        folderKey: moFolderKey(s, rel),
        index: index,
        onOpenSeries: onSeries ?? (_) {},
        onOpenFolder: (_) {},
        files: (_, __) async => files ?? [file(s, 1), file(s, 2), file(s, 3, subject: null)],
        clock: () => _now,
      );

  testWidgets('卡片：标签、地址、视频数、那台扫描的时间；扫描中、旧版、连不上各有写法', (t) async {
    await pump(t, MoAllSourcesPage(index: index, onOpenFolder: (_) {}, clock: () => _now));
    for (final text in ['客厅电脑', '另一台摩多', '192.168.1.20:1280', '2 个文件夹 · 12 个视频', '扫描于今天 20:15']) {
      expect(inCard(_pc, text), findsOneWidget, reason: text);
    }
    expect(find.descendant(of: card(_pc), matching: find.byIcon(Icons.devices_outlined)), findsOneWidget);
    expect(await menuOf(t, _pc), ['重新扫描', '管理来源']);
    expect(inCard(_old, '1 个文件夹'), findsOneWidget);
    expect(inCard(_old, '版本较旧，更新后番剧才会并进列表'), findsOneWidget);
    expect(await menuOf(t, _old), ['管理来源']);
    // 页头的未识别只数本机能处理的（那台上还有 1 个）。
    expect(find.text('2 个文件未识别'), findsNothing);
    expect(index.unrecognizedTotal, 2);
    expect(inCard(_disk, '本机 · 番剧'), findsOneWidget);
    await shot(t, '1-cards');

    peers.debugSet([pc(MoPeerState.online, scanning: true), old()]);
    await t.pump();
    expect(inCard(_pc, '正在扫描…'), findsNothing, reason: '索引没接到外框上时不跟着重画');
    await pump(t, MoAllSourcesPage(key: UniqueKey(), index: index, onOpenFolder: (_) {}, clock: () => _now));
    expect(inCard(_pc, '正在扫描…'), findsOneWidget);
    expect(await menuOf(t, _pc), ['重新扫描（禁用）', '管理来源']);
    await shot(t, '2-cards-scanning');

    peers.debugSet([pc(MoPeerState.offline), old()]);
    await pump(t, MoAllSourcesPage(key: UniqueKey(), index: index, onOpenFolder: (_) {}, clock: () => _now));
    expect(inCard(_pc, '连不上 · 上次扫描 今天'), findsOneWidget);
    expect(inCard(_pc, '2 个文件夹 · 12 个视频'), findsOneWidget);
    await shot(t, '3-cards-offline');
  });

  testWidgets('打开文件夹：没认出来的只写「未识别」，没有「指定」和行尾的「更多」；番名能点', (t) async {
    final opened = <int>[];
    await pump(t, page(_pc, onSeries: opened.add));
    expect(find.text('未识别'), findsOneWidget);
    expect(find.text('指定'), findsNothing);
    expect(find.text('3 个文件 · 4.1 GB'), findsOneWidget, reason: '灰字不写未识别');
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget, reason: '只有地址栏右边的');
    await t.tap(find.byKey(const ValueKey('mo-folder-series-$dir/星屑邮局 - 01.mkv')));
    expect(opened, [1]);
    // 选中以后没有「指定番剧」「重新识别」；右键没有菜单。
    await t.tap(find.text('星屑邮局 - 03.mkv'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('mo-folder-selected')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-folder-sel-assign')), findsNothing);
    expect(find.byKey(const ValueKey('mo-folder-sel-reidentify')), findsNothing);
    await shot(t, '4-folder');
    await t.tap(find.byKey(const ValueKey('mo-folder-bar-more')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('打开番剧页'), findsOneWidget);
    expect(find.text('复制路径'), findsNothing);
    expect(find.text('重新识别该文件夹内容'), findsNothing);
  });

  testWidgets('旧版：「识别为」空着，没打开过的文件夹不写个数', (t) async {
    index.debugSet(
      sources: [
        const MoFolderSource(source: _old, roots: [MoScanRoot(id: 4, source: _old, relPath: 'anime', locator: '/D:/anime')]),
      ],
      folders: const [],
      dirs: const [
        MoDirRow(source: _old, rel: 'anime', videos: 0, recognized: 0, bytes: 0),
        MoDirRow(source: _old, rel: dir, videos: 1, recognized: 0, bytes: 1),
        MoDirRow(source: _old, rel: 'anime/没打开过', videos: 0, recognized: 0, bytes: 0),
      ],
    );
    await pump(t, page(_old, rel: 'anime', files: [file(_old, 1, subject: null)]));
    expect(find.text('未识别'), findsNothing);
    expect(find.text('没打开过'), findsOneWidget);
    expect(find.text('0 个文件'), findsNothing);
    expect(find.text('1 个文件'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-folder-bar-more')), findsNothing, reason: '没有可放的项');
  });

  testWidgets('连不上：空状态，不显示上次列过的文件，刷新键禁用，「重试」再连一次；令牌不对时是「编辑连接」', (t) async {
    peers.debugSet([pc(MoPeerState.offline), old()]);
    await pump(t, page(_pc));
    expect(find.text('连不上客厅电脑'), findsOneWidget);
    expect(find.text('那台电脑要开着摩多，并打开远程访问'), findsOneWidget);
    expect(find.textContaining('星屑邮局 - 0'), findsNothing);
    expect(t.widget<MoIconButton>(find.byKey(const ValueKey('mo-folder-rescan'))).onTap, isNull);
    await shot(t, '5-offline');
    await t.tap(find.byKey(const ValueKey('mo-folder-peer-retry')));
    await t.pump();
    expect(peers.calls, ['sync a']);

    peers.debugSet([pc(MoPeerState.badToken), old()]);
    await pump(t, page(_pc));
    expect(find.text('客厅电脑的访问令牌不对'), findsOneWidget);
    expect(find.text('在那台电脑的「设置 → 远程访问」复制'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-folder-peer-edit')), findsOneWidget);
    await shot(t, '6-token');
  });
}
