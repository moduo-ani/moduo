import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/series/mo_episode_glow.dart';
import 'package:nipaplay/moduo/series/mo_episode_grid.dart';
import 'package:nipaplay/moduo/series/mo_episode_tile.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/window/mo_window_cover.dart';
import 'package:nipaplay/utils/app_theme.dart';

import 'moduo_shot_dir.dart';

/// 单集方块的尺寸、颜色和填充，微光的时钟什么时候走。设了 `MODUO_SHOTS_DIR` 时另存一张图。
const _fonts = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

const _tiles = <(String, MoEpLook, double, bool)>[
  ('1', MoEpLook.have, 1, false),
  ('2', MoEpLook.have, 1, false),
  ('3', MoEpLook.have, 0.52, false),
  ('4', MoEpLook.have, 0, false),
  ('5', MoEpLook.loading, 0.1, true),
  ('6', MoEpLook.loading, 0.45, true),
  ('7', MoEpLook.loading, 0.9, true),
  ('8', MoEpLook.loading, 0, false),
  ('9', MoEpLook.loading, 0.45, false),
  ('10', MoEpLook.empty, 0, false),
  ('11', MoEpLook.gone, 1, false),
  ('12', MoEpLook.error, 0, false),
  ('13', MoEpLook.pending, 0, false),
];

Widget _app(Widget child, {bool light = false, bool reduce = false, bool ticker = true}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: light ? AppTheme.lightTheme() : AppTheme.darkTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: TickerMode(enabled: ticker, child: Scaffold(body: child)),
        ),
      ),
    );

/// [box] 里 ([x], [y]) 那一点的颜色。
Future<Color> _pixel(WidgetTester t, GlobalKey key, double x, double y) async {
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final data = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 1);
    return (w: img.width, d: (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!);
  });
  final i = (y.toInt() * data!.w + x.toInt()) * 4;
  return Color.fromARGB(data.d.getUint8(i + 3), data.d.getUint8(i), data.d.getUint8(i + 1), data.d.getUint8(i + 2));
}

void main() {
  final clock = MoEpisodeGlowClock.instance;
  setUp(() {
    MoEpisodeGlowClock.debugEnabled = true;
    MoWindowCover.debugCovered = () => false;
    MoWindowCover.debugAnimationsOff = () => false;
  });
  tearDown(() {
    MoEpisodeGlowClock.debugEnabled = false;
    MoWindowCover.debugCovered = null;
    MoWindowCover.debugAnimationsOff = null;
  });

  test('填几个像素：有一点也至少 4，没满至少留 4', () {
    expect(moEpFillWidth(0, 44), 0);
    expect(moEpFillWidth(0.01, 44), 4);
    expect(moEpFillWidth(0.5, 44), 22);
    expect(moEpFillWidth(0.99, 44), 40);
    expect(moEpFillWidth(1, 44), 44);
  });

  test('一排放几块、多宽', () {
    expect(MoEpTileSize.series.rowWidth(13), 644);
    expect(MoEpTileSize.source.rowWidth(13), 516);
    expect(MoEpTileSize.download.rowWidth(13), 464);
    expect(MoEpTileSize.dense.rowWidth(20), 676);
    expect(MoEpTileSize.series.fit(644, 13), 13);
    expect(MoEpTileSize.series.fit(900, 13), 13);
    expect(MoEpTileSize.series.fit(643, 13), 12);
    expect(MoEpTileSize.series.fit(10, 13), 1);
  });

  testWidgets('尺寸：固定的几种，宽块照字的宽加左右留白', (t) async {
    for (final s in MoEpTileSize.values) {
      await t.pumpWidget(_app(Center(child: MoEpTile(label: '1', look: MoEpLook.have, size: s))));
      expect(t.getSize(find.byType(MoEpTile)), Size(s.width, s.height), reason: s.name);
    }
    await t.pumpWidget(_app(const Center(child: MoEpTile(label: '1–12', look: MoEpLook.mixed, size: MoEpTileSize.source, wide: true))));
    final text = t.getSize(find.text('1–12'));
    expect(t.getSize(find.byType(MoEpTile)), Size(text.width + 20, 28));
  });

  for (final light in [false, true]) {
    testWidgets('颜色：底、填充、边和字（${light ? '浅色' : '深色'}）', (t) async {
      final c = light ? MoColors.light : MoColors.dark;
      final key = GlobalKey();
      Future<void> show(MoEpLook look, double fill) async {
        await t.pumpWidget(_app(light: light, Center(child: RepaintBoundary(key: key, child: MoEpTile(label: '', look: look, size: MoEpTileSize.series, fill: fill)))));
        await t.pumpAndSettle();
      }

      await show(MoEpLook.have, 0.5);
      expect(await _pixel(t, key, 10, 17), c.episodeSeen);
      expect(await _pixel(t, key, 30, 17), c.episodeHave);
      await show(MoEpLook.have, 1);
      expect(await _pixel(t, key, 40, 17), c.episodeSeen);
      await show(MoEpLook.loading, 0.5);
      expect(await _pixel(t, key, 10, 17), c.episodeLoading);
      expect((await _pixel(t, key, 30, 17)).a, 0);
      expect(await _pixel(t, key, 22, 0), c.accentDefault);
      await show(MoEpLook.empty, 0);
      expect((await _pixel(t, key, 22, 17)).a, 0);
      expect((await _pixel(t, key, 22, 0)).a, closeTo(c.borderStrong.a, 0.01));
      await show(MoEpLook.error, 0);
      expect((await _pixel(t, key, 22, 17)).a, closeTo(c.statusDangerSubtle.a, 0.01));
      expect(await _pixel(t, key, 22, 1), c.statusDanger);
      await show(MoEpLook.pending, 0);
      expect((await _pixel(t, key, 22, 17)).a, 0);
    });
  }

  testWidgets('微光只在填好的那一段里，走到哪儿由一个时钟定', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(_app(Center(child: RepaintBoundary(key: key, child: const MoEpTile(label: '', look: MoEpLook.loading, size: MoEpTileSize.series, fill: 0.5, live: true)))));
    expect(clock.running, isTrue);
    await t.pump(const Duration(seconds: 1));
    expect((await _pixel(t, key, 30, 17)).a, 0, reason: '没填到的地方什么都没有');
    expect((await _pixel(t, key, 0, 17)), MoColors.dark.accentDefault, reason: '左边框不跟着变亮');
    expect((await _pixel(t, key, 21, 17)).b, greaterThan((await _pixel(t, key, 18, 17)).b), reason: '亮到填充的尽头');
    final edge = await _pixel(t, key, 20, 17);
    expect(edge, isNot(MoColors.dark.episodeLoading), reason: '前沿有柔光');
    expect(edge.b, greaterThan(MoColors.dark.episodeLoading.b));
    await t.pumpWidget(const SizedBox());
    expect(clock.watching, isFalse);
  });

  testWidgets('时钟：没有登记的不走；没在下、填 0 的不登记', (t) async {
    await t.pumpWidget(_app(const Row(children: [
      MoEpTile(label: '1', look: MoEpLook.loading, size: MoEpTileSize.series, fill: 0.5),
      MoEpTile(label: '2', look: MoEpLook.loading, size: MoEpTileSize.series, live: true),
      MoEpTile(label: '3', look: MoEpLook.have, size: MoEpTileSize.series, fill: 0.5, live: true),
    ])));
    expect(clock.running, isFalse);
    expect(clock.watching, isFalse);
  });

  testWidgets('时钟：窗口被挡住就停，露出来一秒内接着走；最小化、系统关动画也停', (t) async {
    const tile = MoEpTile(label: '1', look: MoEpLook.loading, size: MoEpTileSize.series, fill: 0.5, live: true);
    await t.pumpWidget(_app(const Center(child: tile)));
    expect(clock.running, isTrue);
    MoWindowCover.debugCovered = () => true;
    await t.pump(const Duration(seconds: 1));
    expect(clock.running, isFalse);
    expect(clock.watching, isTrue);
    MoWindowCover.debugCovered = () => false;
    await t.pump(const Duration(seconds: 1));
    expect(clock.running, isTrue);

    MoWindowCover.debugAnimationsOff = () => true;
    await t.pump(const Duration(seconds: 1));
    expect((clock.running, clock.off), (false, true));
    MoWindowCover.debugAnimationsOff = () => false;
    await t.pump(const Duration(seconds: 1));
    expect((clock.running, clock.off), (true, false));

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(clock.running, isTrue, reason: '只是没有焦点，还看得见');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect((clock.running, clock.watching), (false, false));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(clock.running, isTrue);

    // 别的页盖在上面、关了动画：都不登记。
    await t.pumpWidget(_app(const Center(child: tile), ticker: false));
    expect(clock.watching, isFalse);
    await t.pumpWidget(_app(const Center(child: tile)));
    expect(clock.running, isTrue);
    await t.pumpWidget(_app(const Center(child: tile), reduce: true));
    expect(clock.watching, isFalse);
    expect(find.descendant(of: find.byType(MoEpisodeGlow), matching: find.byType(CustomPaint)), findsNothing);
  });

  testWidgets('时钟：方块滚出去就停，滚回来接着走', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(_app(SingleChildScrollView(
      controller: scroll,
      child: const Column(children: [
        MoEpTile(label: '1', look: MoEpLook.loading, size: MoEpTileSize.series, fill: 0.5, live: true),
        SizedBox(height: 3000),
      ]),
    )));
    expect(clock.running, isTrue);
    scroll.jumpTo(800);
    await t.pump(const Duration(seconds: 1));
    expect(clock.running, isFalse);
    scroll.jumpTo(0);
    await t.pump(const Duration(seconds: 1));
    expect(clock.running, isTrue);
  });

  testWidgets('微光动的时候只重画自己', (t) async {
    var built = 0;
    await t.pumpWidget(_app(Center(
      child: Builder(builder: (_) {
        built++;
        return const MoEpTile(label: '1', look: MoEpLook.loading, size: MoEpTileSize.series, fill: 0.5, live: true);
      }),
    )));
    final glow = t.renderObject<RenderCustomPaint>(find.descendant(of: find.byType(MoEpisodeGlow), matching: find.byType(CustomPaint)).first);
    final tile = t.renderObject<RenderCustomPaint>(find.descendant(of: find.byType(MoEpTile), matching: find.byType(CustomPaint)).first);
    expect(glow.isRepaintBoundary || glow.parent is RenderRepaintBoundary, isTrue);
    await t.pump(MoEpisodeGlowClock.frame);
    expect(glow.debugNeedsPaint || tile.debugNeedsPaint, isFalse);
    expect(built, 1);
  });

  test('真的去问系统：窗口的位置、动画开关都不报错', () {
    MoWindowCover.debugCovered = null;
    MoWindowCover.debugAnimationsOff = null;
    expect(MoWindowCover.covered(), isFalse, reason: '测试进程没有摩多的窗口');
    MoWindowCover.animationsOff();
  }, skip: !Platform.isWindows);

  testWidgets('方块对读屏是一个键：点一下就选中，和左键按一下一样，不打开', (t) async {
    final handle = t.ensureSemantics();
    final got = <String>[];
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: MoEpTileButton(
          hint: '第 2 集 · 没有文件',
          selected: false,
          onSelect: ({required ctrl, required shift}) => got.add('选中 $ctrl $shift'),
          onOpen: () => got.add('打开'),
          tile: (_) => const MoEpTile(label: '2', look: MoEpLook.empty, size: MoEpTileSize.series),
        ),
      ),
    ));
    final node = find.semantics.byLabel('第 2 集 · 没有文件');
    expect(node, findsOne);
    expect(node.evaluate().single.getSemanticsData().flagsCollection.isButton, isTrue);
    t.semantics.tap(node);
    await t.pump();
    expect(got, ['选中 false false']);
    handle.dispose();
  });

  final shots = moShotDir('MODUO_SHOTS_DIR');
  testWidgets('存一张图', (t) async {
    await t.runAsync(() async {
      for (final e in _fonts.entries) {
        final l = FontLoader(e.key);
        for (final p in e.value) {
          l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
        }
        await l.load();
      }
    });
    t.view.physicalSize = const Size(2160, 1500);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    for (final light in [false, true]) {
      final key = GlobalKey();
      await t.pumpWidget(_app(
        light: light,
        RepaintBoundary(
          key: key,
          child: Builder(
            builder: (context) => ColoredBox(
              color: context.mo.surfaceRaised,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final s in MoEpTileSize.values) ...[
                    Row(children: [
                      for (final (label, look, fill, live) in _tiles)
                        Padding(
                          padding: EdgeInsets.only(right: s.gap == 0 ? 8 : s.gap),
                          child: MoEpTile(label: label, look: look, size: s, fill: fill, live: live, ring: label == '3' && s != MoEpTileSize.legend),
                        ),
                    ]),
                    const SizedBox(height: 14),
                  ],
                  const Row(children: [
                    MoEpTile(label: '1–12', look: MoEpLook.have, size: MoEpTileSize.source, fill: 0.5, wide: true),
                    SizedBox(width: 4),
                    MoEpTile(label: '1–25', look: MoEpLook.mixed, size: MoEpTileSize.source, fill: 0.3, wide: true),
                    SizedBox(width: 4),
                    MoEpTile(label: '26–50', look: MoEpLook.empty, size: MoEpTileSize.source, wide: true),
                    SizedBox(width: 4),
                    MoEpTile(label: '51–60', look: MoEpLook.loading, size: MoEpTileSize.download, fill: 0.4, live: true, wide: true),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 700));
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async => (await (await b.toImage(pixelRatio: 3)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      Directory(shots!).createSync(recursive: true);
      File('$shots/tiles-${light ? 'light' : 'dark'}.png').writeAsBytesSync(png!);
    }
    await t.pumpWidget(const SizedBox());
  }, skip: shots == null);
}
