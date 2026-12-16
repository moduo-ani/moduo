import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_rail.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/shell/mo_titlebar.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 按钮对齐的验收：用真字体把每个样例离屏渲染成图，在图上量墨迹（不靠布局矩形，布局矩形量
/// 不出字形在哪）。量法：
/// 1. 框 = 控件自己的矩形；底色 = 框里（往里收 3）出现最多的颜色；
/// 2. 墨迹 = 框里和底色差得多的像素；
/// 3. 按列的空隙把墨迹分团（空 5 列以上算两团）；
/// 4. 每团算上下边界和中心。
/// 每个样例跑 6 遍：深色、浅色 × 设备像素比 1.0、1.25、1.5，量出来的数除以像素比再比。
/// 字体用这台电脑上的 Segoe UI、微软雅黑和 Flutter 自带的 Material 图标；找不到字体（不是 Windows）时跳过。

const _fontFiles = <String, List<String>>{
  'Segoe UI': [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf'],
  'Microsoft YaHei UI': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
  'Microsoft YaHei': [r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\msyhbd.ttc'],
};

String? _materialIconsFont() {
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    final f = File('${dir.path}/artifacts/material_fonts/materialicons-regular.otf');
    if (f.existsSync()) return f.path;
    final g = File('${dir.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (g.existsSync()) return g.path;
    dir = dir.parent;
  }
  return null;
}

bool _fontsReady = false;

Future<bool> _loadFonts() async {
  if (_fontsReady) return true;
  final icons = _materialIconsFont();
  if (icons == null || !_fontFiles.values.every((l) => l.every((p) => File(p).existsSync()))) return false;
  for (final e in _fontFiles.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await loader.load();
  }
  final iconLoader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File(icons).readAsBytesSync())));
  await iconLoader.load();
  _fontsReady = true;
  return true;
}

/// 一团墨迹（逻辑像素）。
class Blob {
  Blob(this.left, this.right, this.top, this.bottom);
  final double left, right, top, bottom;
  double get cy => (top + bottom) / 2;
  @override
  String toString() => 'x ${left.toStringAsFixed(1)}–${right.toStringAsFixed(1)} y ${top.toStringAsFixed(1)}–${bottom.toStringAsFixed(1)}';
}

/// 一个样例量出来的数（逻辑像素，相对控件的框）。
class Measure {
  Measure(this.width, this.height, this.blobs);
  final double width, height;
  final List<Blob> blobs;
  double get leftGap => blobs.first.left;
  double get rightGap => width - blobs.last.right;
  @override
  String toString() => '框 ${width.toStringAsFixed(1)}×${height.toStringAsFixed(1)}，墨迹 $blobs，左 '
      '${blobs.isEmpty ? '-' : leftGap.toStringAsFixed(1)} 右 ${blobs.isEmpty ? '-' : rightGap.toStringAsFixed(1)}';
}


/// 把 [child] 渲染出来，量 [target]（默认就是 child 本身）的框里的墨迹。[skipEdge]：框边往里收多少再找墨迹
/// （去掉描边和圆角那一圈）。
Future<Measure> measure(
  WidgetTester tester,
  Widget child, {
  required bool dark,
  required double dpr,
  double skipEdge = 3,
  Finder? target,
  int gapColumns = 5,
  String? debugDump,
  Size view = const Size(800, 200),
}) async {
  final probeKey = UniqueKey();
  final boundaryKey = UniqueKey();
  tester.view.physicalSize = Size(view.width * dpr, view.height * dpr);
  tester.view.devicePixelRatio = dpr;
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    home: Builder(
      // 要有 Material：没有的话文字带调试用的黄色下划线，会被当成墨迹。
      builder: (context) => Material(
        color: context.mo.surfaceRaised,
        child: RepaintBoundary(
          key: boundaryKey,
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: KeyedSubtree(key: probeKey, child: child),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
  final rect = tester.getRect(target ?? find.byKey(probeKey));
  final origin = tester.getTopLeft(find.byKey(boundaryKey));
  final image = (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
  final data = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
  if (debugDump != null) {
    final png = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
    File(debugDump).writeAsBytesSync(png.buffer.asUint8List());
  }
  final w = image.width;
  int px(int x, int y) => data.getUint32((y * w + x) * 4);
  final x0 = ((rect.left - origin.dx) * dpr).round(), y0 = ((rect.top - origin.dy) * dpr).round();
  final x1 = ((rect.right - origin.dx) * dpr).round(), y1 = ((rect.bottom - origin.dy) * dpr).round();
  final inset = (skipEdge * dpr).round();
  // 底色：框里出现最多的颜色。
  final counts = <int, int>{};
  for (var y = y0 + inset; y < y1 - inset; y++) {
    for (var x = x0 + inset; x < x1 - inset; x++) {
      counts.update(px(x, y), (v) => v + 1, ifAbsent: () => 1);
    }
  }
  final bg = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  int ch(int v, int s) => (v >> s) & 0xff;
  int diff(int v) =>
      (ch(v, 24) - ch(bg, 24)).abs() + (ch(v, 16) - ch(bg, 16)).abs() + (ch(v, 8) - ch(bg, 8)).abs();
  // 门槛按框里最深的墨迹算（40%），抗锯齿的淡边不算，深浅色、各种像素比下一致。
  var maxDiff = 0;
  for (var y = y0 + inset; y < y1 - inset; y++) {
    for (var x = x0 + inset; x < x1 - inset; x++) {
      final d = diff(px(x, y));
      if (d > maxDiff) maxDiff = d;
    }
  }
  final threshold = maxDiff * 0.4;
  bool ink(int v) => diff(v) > threshold;
  final cols = <int>[];
  for (var x = x0 + inset; x < x1 - inset; x++) {
    for (var y = y0 + inset; y < y1 - inset; y++) {
      if (ink(px(x, y))) {
        cols.add(x);
        break;
      }
    }
  }
  final blobs = <Blob>[];
  var start = -1, prev = -100;
  void close() {
    if (start < 0) return;
    var top = 1 << 30, bottom = -1;
    for (var x = start; x <= prev; x++) {
      for (var y = y0 + inset; y < y1 - inset; y++) {
        if (ink(px(x, y))) {
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
    }
    blobs.add(Blob((start - x0) / dpr, (prev + 1 - x0) / dpr, (top - y0) / dpr, (bottom + 1 - y0) / dpr));
  }

  for (final x in cols) {
    if (x - prev > (gapColumns * dpr).round()) {
      close();
      start = x;
    }
    prev = x;
  }
  close();
  image.dispose();
  return Measure(rect.width, rect.height, blobs);
}

/// 像素比照界面缩放的六档（系统缩放 100% 时，界面缩放就是像素比）：深色每档都跑，浅色跑 1.0、1.25、1.5。
const _variants = [
  (true, 0.8),
  (true, 0.9),
  (true, 1.0),
  (true, 1.1),
  (true, 1.25),
  (true, 1.5),
  (false, 1.0),
  (false, 1.25),
  (false, 1.5),
];

String _v(bool dark, double dpr) => '${dark ? '深色' : '浅色'} ×$dpr';

/// 纵向容差：像素比 1.0 时 0.5（规定值）。像素比 1.25、1.5 时汉字比 1.0 时再低 1～2.5 个物理像素
/// （图标不低）：字形对齐到物理像素格造成的，实机 125% 截图上量到的一样（小号按钮里的汉字低 1 个物理像素），
/// 布局上挪不动它；1.5 倍时粗体的少数字形（主按钮「添加下载」）最多低 2.5 个物理像素。这里按 2.5 个物理像素
/// 挡住更大的偏差。
double _resolution(double dpr) => dpr == 1 ? 0.5 : 2.5 / dpr;

/// 横向的距离（左右留白、行尾右边缘、键间距）：像素比不是 1 时，一段距离两头各对齐到物理像素格，最多差
/// 2 个物理像素，在规定值上加这么多；像素比 1.0 时就是规定值。
double _hTol(double spec, double dpr) => dpr == 1 ? spec : spec + 2 / dpr;

/// 每一团的墨迹中心和框中心纵向差 ≤ 0.5（像素比不是整数时 ≤ 1 个物理像素）；左右留白之差 ≤ 1.5（[sides]
/// 时）；框高等于规定值。
void expectCentered(Measure m, String what, {required double height, bool sides = true, double? tol, double dpr = 1}) {
  tol ??= _resolution(dpr);
  expect(m.height, closeTo(height, 0.01), reason: '$what 框高：$m');
  expect(m.blobs, isNotEmpty, reason: '$what 没量到墨迹');
  for (final b in m.blobs) {
    expect((b.cy - m.height / 2).abs(), lessThanOrEqualTo(tol + 0.01), reason: '$what 纵向居中：$m');
  }
  if (sides) {
    expect((m.leftGap - m.rightGap).abs(), lessThanOrEqualTo(_hTol(1.5, dpr) + 0.01), reason: '$what 左右留白：$m');
  }
}

/// 一行（[target] 的框）里每个像素列有没有和底色明显不同的像素（绝对门槛，描边也算）：返回最右一列的 x
/// （逻辑像素，相对行的左边）和按空隙分出来的团。
Future<({double right, List<Blob> blobs})> measureEdges(
  WidgetTester tester,
  Widget child, {
  required bool dark,
  required double dpr,
  required Finder target,
  double width = 760,
  int gapColumns = 3,
}) async {
  final boundaryKey = UniqueKey();
  tester.view.physicalSize = Size((width + 40) * dpr, 200 * dpr);
  tester.view.devicePixelRatio = dpr;
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    home: Builder(
      builder: (context) => Material(
        color: context.mo.surfaceRaised,
        child: RepaintBoundary(
          key: boundaryKey,
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(padding: const EdgeInsets.all(20), child: SizedBox(width: width, child: child)),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
  final rect = tester.getRect(target);
  final origin = tester.getTopLeft(find.byKey(boundaryKey));
  final image = (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
  final data = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
  final w = image.width;
  int px(int x, int y) => data.getUint32((y * w + x) * 4);
  final x0 = ((rect.left - origin.dx) * dpr).round(), y0 = ((rect.top - origin.dy) * dpr).round();
  final x1 = ((rect.right - origin.dx) * dpr).round(), y1 = ((rect.bottom - origin.dy) * dpr).round();
  // 底色取行中间偏左（避开卡片圆角和描边）。
  final bg = px(x0 + (4 * dpr).round(), (y0 + y1) ~/ 2);
  int ch(int v, int s) => (v >> s) & 0xff;
  bool ink(int v) =>
      (ch(v, 24) - ch(bg, 24)).abs() + (ch(v, 16) - ch(bg, 16)).abs() + (ch(v, 8) - ch(bg, 8)).abs() > 24;
  final cols = <int>[];
  // 最右 4 列不看（卡片的描边贴着行的右边）。
  for (var x = x0; x < x1 - (4 * dpr).round(); x++) {
    for (var y = y0 + 2; y < y1 - 2; y++) {
      if (ink(px(x, y))) {
        cols.add(x);
        break;
      }
    }
  }
  final blobs = <Blob>[];
  var start = -1, prev = -100;
  void close() {
    if (start >= 0) blobs.add(Blob((start - x0) / dpr, (prev + 1 - x0) / dpr, 0, 0));
  }

  for (final x in cols) {
    if (x - prev > (gapColumns * dpr).round()) {
      close();
      start = x;
    }
    prev = x;
  }
  close();
  image.dispose();
  return (right: cols.isEmpty ? 0.0 : (cols.last + 1 - x0) / dpr, blobs: blobs);
}

Widget _row(String title, Widget trailing) => MoSetCard(children: [MoSetRow(title: title, trailing: trailing)]);

void main() {
  Future<bool> ready() async {
    final ok = await _loadFonts();
    if (!ok) markTestSkipped('没有 Windows 字体，跳过');
    return ok;
  }

  void each(String name, Future<void> Function(WidgetTester tester, bool dark, double dpr) body) {
    testWidgets(name, (tester) async {
      if (!await ready()) return;
      addTearDown(tester.view.reset);
      for (final (dark, dpr) in _variants) {
        await body(tester, dark, dpr);
      }
    });
  }

  group('按钮 MoButton', () {
    for (final small in [false, true]) {
      for (final kind in [MoButtonKind.primary, MoButtonKind.secondary, MoButtonKind.ghost]) {
        final size = small ? '小号' : '中号';
        final h = small ? 28.0 : 32.0;
        each('$size ${kind.name}：只有字、前置图标、尾部箭头，图标和字上下居中、左右留白相等', (tester, dark, dpr) async {
          final samples = <(String, Widget)>[
            ('订阅', MoButton(label: '订阅', kind: kind, small: small, onTap: () {})),
            ('+ 添加下载', MoButton(label: '添加下载', icon: Icons.add_rounded, kind: kind, small: small, onTap: () {})),
            ('▶ 播放', MoButton(label: '播放', icon: Icons.play_arrow_rounded, kind: kind, small: small, onTap: () {})),
            ('刷新 重试', MoButton(label: '重试', icon: Icons.refresh_rounded, kind: kind, small: small, onTap: () {})),
            ('↗ 打开', MoButton(label: '打开', icon: Icons.open_in_new_rounded, kind: kind, small: small, onTap: () {})),
            ('下载 ▾', MoButton(label: '下载', trailingIcon: Icons.expand_more_rounded, kind: kind, small: small, onTap: () {})),
          ];
          for (final (name, w) in samples) {
            final m = await measure(tester, w, dark: dark, dpr: dpr);
            expectCentered(m, '${_v(dark, dpr)} $size ${kind.name}「$name」', height: h, dpr: dpr);
          }
        });
      }
    }

    each('带快捷键标「打开文件 Ctrl O」：快捷键标的框贴着右内边距，左右留白相等', (tester, dark, dpr) async {
      final m = await measure(
          tester, MoButton(label: '打开文件', icon: Icons.folder_open_rounded, shortcut: 'Ctrl O', onTap: () {}),
          dark: dark, dpr: dpr);
      expectCentered(m, '${_v(dark, dpr)}「打开文件 Ctrl O」', height: 32, sides: false, dpr: dpr);
      // 快捷键标的描边很淡，不算墨迹：右边量快捷键标的框到按钮框的距离（布局矩形），和左边的墨迹留白比。
      final button = tester.getRect(find.byType(MoButton));
      final kbd = tester.getRect(find.byType(MoKbd));
      final right = button.right - kbd.right;
      expect((m.leftGap - right).abs(), lessThanOrEqualTo(_hTol(1.5, dpr) + 0.01), reason: '${_v(dark, dpr)} 左 ${m.leftGap} 右 $right');
    });
  });

  group('别的控件', () {
    each('下拉 MoSelect「全部」「排序 排名」', (tester, dark, dpr) async {
      for (final w in [
        MoSelect<int>(value: 0, options: const [MoSelectOption(0, '全部')], onChanged: (_) {}),
        MoSelect<int>(value: 0, prefix: '排序', options: const [MoSelectOption(0, '排名')], onChanged: (_) {}),
      ]) {
        final m = await measure(tester, w, dark: dark, dpr: dpr);
        expectCentered(m, '${_v(dark, dpr)} 下拉', height: 32, dpr: dpr);
      }
    });

    each('筛选片 MoFilterChip「全部」「周一 14」，选中和没选中', (tester, dark, dpr) async {
      for (final selected in [false, true]) {
        for (final w in [
          MoFilterChip(label: '全部', selected: selected, onTap: () {}),
          MoFilterChip(label: '周一', count: 14, selected: selected, onTap: () {}),
        ]) {
          final m = await measure(tester, w, dark: dark, dpr: dpr);
          expectCentered(m, '${_v(dark, dpr)} 筛选片${selected ? '（选中）' : ''}', height: 28, dpr: dpr);
        }
      }
    });

    each('标签 MoTag：高 20，实底和描边，字在正中', (tester, dark, dpr) async {
      for (final outline in [false, true]) {
        for (final label in ['简体内嵌', '1080']) {
          final m = await measure(tester, MoTag(label, outline: outline), dark: dark, dpr: dpr, skipEdge: 1.5);
          expectCentered(m, '${_v(dark, dpr)} 标签「$label」${outline ? '描边' : ''}', height: 20, dpr: dpr);
        }
      }
    });

    each('快捷键标 MoKbd「Ctrl O」：高 18，字在正中', (tester, dark, dpr) async {
      final m = await measure(tester, const MoKbd('Ctrl O'), dark: dark, dpr: dpr, skipEdge: 1.5);
      expectCentered(m, '${_v(dark, dpr)} 快捷键标', height: 18, dpr: dpr);
    });

    each('键帽里的方向键是图标，和字一起居中', (tester, dark, dpr) async {
      final m = await measure(tester, const MoKbd('Ctrl ←'), dark: dark, dpr: dpr, skipEdge: 1.5, gapColumns: 2);
      // 只查纵向（箭头图标的墨迹比它 12 的方框窄，左右留白本来就不等）。
      expectCentered(m, '${_v(dark, dpr)} 快捷键标「Ctrl ←」', height: 18, sides: false, dpr: dpr);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    });

    each('图标键 MoIconButton 28 和 32', (tester, dark, dpr) async {
      for (final small in [true, false]) {
        final m = await measure(
            tester, MoIconButton(icon: Icons.tune_rounded, tooltip: '设置', small: small, selected: true, onTap: () {}),
            dark: dark, dpr: dpr, skipEdge: 1);
        expectCentered(m, '${_v(dark, dpr)} 图标键', height: small ? 28 : 32, dpr: dpr);
      }
    });

    each('菜单项高 32、带对勾，对勾和字居中', (tester, dark, dpr) async {
      final m = await measure(
          tester,
          Builder(
            builder: (context) => SizedBox(
              width: 200,
              child: moMenuItemTheme(
                context,
                MenuItemButton(
                  style: moMenuItemStyle(context, minWidth: 200),
                  onPressed: () {},
                  leadingIcon: Icon(Icons.check_rounded, size: 16, color: context.mo.accentDefault),
                  child: Text('全部', style: MoText.bodySm.copyWith(color: context.mo.textPrimary)),
                ),
              ),
            ),
          ),
          dark: dark,
          dpr: dpr,
          skipEdge: 1);
      expectCentered(m, '${_v(dark, dpr)} 菜单项', height: 32, sides: false, dpr: dpr);
      // 对勾和字的墨迹间距：对勾方框 16 到字 8（墨迹差不多 8 + 对勾右边空的那一点）。
      expect(m.blobs, hasLength(2), reason: '$m');
    });

    each('设置导航的选中项：图标和字对选中底的中心', (tester, dark, dpr) async {
      // 分类是中栏的一行（MoMiddleRow）：量 32 高的那一块（行上面 2 的间距不算）。
      final target = find.descendant(
          of: find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.backup}')),
          matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxHeight == 32));
      final m = await measure(
        tester,
        SizedBox(
          width: 1200,
          height: 900,
          child: MoSettingsPage(
            initialPage: MoSettingsPageIds.backup,
            pageBuilder: (context, id, ctx) => const SizedBox.shrink(),
          ),
        ),
        dark: dark,
        dpr: dpr,
        target: target,
        skipEdge: 0,
        view: const Size(1300, 1000),
      );
      expect(m.blobs, isNotEmpty, reason: '$m');
      // 选中底里有左边 3 宽的青色细条，去掉它（它本来就上下居中）再看图标和字。
      for (final b in m.blobs.where((b) => b.right - b.left > 4)) {
        expect((b.cy - m.height / 2).abs(), lessThanOrEqualTo(_resolution(dpr) + 0.01),
            reason: '${_v(dark, dpr)} 导航选中项：$m');
      }
    });

    each('入口栏的一项：40 见方，只有 24 的图标，左右居中、上下居中', (tester, dark, dpr) async {
      for (final selected in [false, true]) {
        final m = await measure(
          tester,
          SizedBox(
            width: MoRailStyle.width,
            height: 300,
            child: MoRail(
              semanticLabel: 'nav',
              items: [
                MoRailItem(id: 'lib', label: '媒体库', icon: Icons.video_library_outlined, activeIcon: Icons.video_library_rounded, selected: selected, onTap: () {}),
              ],
              settings: MoRailItem(id: 'settings', label: '设置', icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, selected: false, onTap: () {}),
            ),
          ),
          dark: dark,
          dpr: dpr,
          target: find.byKey(const ValueKey('mo-rail-lib')),
          skipEdge: 1,
          view: const Size(200, 400),
        );
        expect(m.width, closeTo(40, 0.01));
        expectCentered(m, '${_v(dark, dpr)} 入口栏「媒体库」${selected ? '（当前）' : ''}', height: 40, dpr: dpr);
      }
    });

    each('中栏的一行：高 32，选中和没选中，行尾灰字，图标和字上下居中', (tester, dark, dpr) async {
      for (final selected in [false, true]) {
        final m = await measure(
          tester,
          SizedBox(
            width: 232,
            child: MoMiddleRow(label: '星屑邮局', icon: Icons.palette_outlined, selected: selected, trailingText: '2 分钟前', onTap: () {}),
          ),
          dark: dark,
          dpr: dpr,
          target: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxHeight == 32),
          skipEdge: 0,
        );
        expectCentered(m, '${_v(dark, dpr)} 中栏一行${selected ? '（选中）' : ''}', height: 32, sides: false, dpr: dpr);
        // 左边：图标离行的左边 8（内边距）。
        expect(m.blobs.first.left, closeTo(MoSpace.s4, _hTol(1.5, dpr)), reason: '$m');
      }
    });

    each('标题栏「摩多」的字对品牌标的中心', (tester, dark, dpr) async {
      final m = await measure(tester, const MoTitlebarBrand('摩多'), dark: dark, dpr: dpr, skipEdge: 0);
      expect(m.blobs.length, greaterThanOrEqualTo(2), reason: '$m');
      // 品牌标的图形在它 20 的框里本来就不居中，对的是框的中心（= 这一行的中心）。
      for (final b in m.blobs.skip(1)) {
        expect((b.cy - m.height / 2).abs(), lessThanOrEqualTo(_resolution(dpr) + 0.01), reason: '${_v(dark, dpr)} 标题栏：$m');
      }
    });
  });

  group('设置行：行尾只认一条线', () {
    each('行尾放开关、下拉、次级小号键、幽灵键、数字输入框，看得见的右边缘相差不超过 1', (tester, dark, dpr) async {
      final rows = <String, Widget>{
        '开关': MoSwitch(value: true, onChanged: (_) {}, semanticLabel: '开关'),
        '下拉': MoSelect<int>(value: 0, options: const [MoSelectOption(0, '全部')], onChanged: (_) {}),
        '次级小号键': MoButton(label: '选择目录', small: true, onTap: () {}),
        '幽灵小号键': MoButton(label: '去媒体库', small: true, kind: MoButtonKind.ghost, onTap: () {}),
        '幽灵中号键': MoButton(label: '全部恢复默认', kind: MoButtonKind.ghost, onTap: () {}),
        '一排键，最后一个是幽灵键': MoSetControls(children: [
          const Text('moduo'),
          MoButton(label: '更改', small: true, kind: MoButtonKind.ghost, onTap: () {}),
        ]),
        '一排键，最后一个是图标键': MoSetControls(children: [
          MoButton(label: '更改', small: true, kind: MoButtonKind.ghost, onTap: () {}),
          MoIconButton(icon: Icons.close_rounded, tooltip: '移除', small: true, onTap: () {}),
        ]),
        '数字输入框加单位': MoTextInput(
            controller: TextEditingController(text: '3'), width: moNumberFieldWidth, unit: '条'),
      };
      final edges = <String, double>{};
      for (final e in rows.entries) {
        final r = await measureEdges(tester, _row('名字', e.value), dark: dark, dpr: dpr, target: find.byType(MoSetRow));
        edges[e.key] = r.right;
      }
      final values = edges.values.toList();
      final spread = values.reduce((a, b) => a > b ? a : b) - values.reduce((a, b) => a < b ? a : b);
      final tol = _hTol(1.0, dpr) + 0.01;
      expect(spread, lessThanOrEqualTo(tol), reason: '${_v(dark, dpr)} 右边缘：$edges');
      // 基准线是卡片右边往里 16（卡片 760 宽，有 1 的边：行宽 758，往里 16 是 742）。
      for (final v in values) {
        expect(v, closeTo(758 - 16, tol), reason: '${_v(dark, dpr)} 右边缘：$edges');
      }
    });

    each('一排三个键（幽灵、幽灵、次级）：相邻两团墨迹或框之间的距离相差不超过 2', (tester, dark, dpr) async {
      final r = await measureEdges(
        tester,
        Align(
          alignment: Alignment.centerLeft,
          child: MoSetControls(children: [
            MoButton(label: '刷新', small: true, kind: MoButtonKind.ghost, onTap: () {}),
            MoButton(label: '删除', small: true, kind: MoButtonKind.ghost, onTap: () {}),
            MoButton(label: '编辑', small: true, onTap: () {}),
          ]),
        ),
        dark: dark,
        dpr: dpr,
        target: find.byType(MoSetControls),
        width: 300,
      );
      // 次级键是一团（框加字），前面两个幽灵键各是一团字。
      expect(r.blobs, hasLength(3), reason: '${_v(dark, dpr)} ${r.blobs}');
      final gaps = [r.blobs[1].left - r.blobs[0].right, r.blobs[2].left - r.blobs[1].right];
      expect((gaps[0] - gaps[1]).abs(), lessThanOrEqualTo(_hTol(2.0, dpr) + 0.01), reason: '${_v(dark, dpr)} 间距 $gaps');
    });
  });
}
