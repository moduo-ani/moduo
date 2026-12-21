import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show InkWell, Tooltip;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart' show MoPressable;

import 'moduo_shot_dir.dart';

/// 截图集：设了 `MODUO_CANVAS_DIR` 时，各批离屏渲染测试里名字以「截图集」开头的几条，把每一屏存成
/// `<编号>.png`（同一状态的 960 那张是 `<编号>-960.png`），旁边一个同名的 `.json` 写页面、状态、宽度、主题、缩放、
/// 条件和对应的测试名。这些测试要串行跑，跑完再把图拼成一页。
///
/// 编号以后不变：新加的状态往后排，删掉的号不再用。
final String? moCanvasDir = moShotDir('MODUO_CANVAS_DIR');

/// 没设 `MODUO_CANVAS_DIR` 时跳过（平时的全量测试不跑截图集）。
bool get moCanvasSkip => moCanvasDir == null;

/// 截图集的分区（一区一行，按这个顺序）。
const moCanvasSections = <String, String>{
  'A': '首页',
  'B': '媒体库（番剧）',
  'C': '媒体库（来源目录）',
  'D': '番剧详情',
  'E': '下载',
  'F': '设置',
  'G': '个人中心',
  'P': '播放器',
  'H': '浅色',
};

/// 把 [key] 下的画面存成截图集里的一屏。
Future<void> moCanvasShot(
  WidgetTester t,
  GlobalKey key, {
  required String id,
  required String page,
  required String state,
  required String note,
  required String test,
  int width = 1440,
  bool light = false,
  /// 界面缩放（设置 → 外观），只记进清单；存图一律 1 倍像素。
  double scale = 1,
}) async {
  final dir = moCanvasDir;
  if (dir == null) return;
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1);
    return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  });
  final name = width == 960 ? '$id-960' : id;
  final hotspots = _hotspots(key.currentContext! as Element, boundary);
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!);
  File('$dir/$name.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
    'id': id,
    'section': id.substring(0, 1),
    'page': page,
    'state': state,
    'width': width,
    'theme': light ? '浅色' : '深色',
    'scale': (scale * 100).round(),
    'note': note,
    'file': '图/$name.png',
    'test': test,
    'hotspots': hotspots,
  }));
}

/// 试玩页用的可点区域：这一屏里能点的控件（有 onTap 的 GestureDetector / InkWell、输入框、勾选框），
/// 取它在图上露出来的那块（被滚动区域裁掉的部分去掉；中心点被别的东西盖住的不要），
/// 名字取最近的提示文字或语义标签，没有就取里面的文字。坐标是图上的像素。
List<Map<String, Object>> _hotspots(Element root, RenderRepaintBoundary boundary) {
  final out = <Map<String, Object>>[];
  final seen = <String>{};
  final bounds = Offset.zero & boundary.size;

  Rect? visibleRect(RenderBox box) {
    if (!box.attached || !box.hasSize) return null;
    var rect = MatrixUtils.transformRect(box.getTransformTo(boundary), Offset.zero & box.size).intersect(bounds);
    RenderObject child = box;
    var parent = box.parent;
    while (parent != null && child != boundary) {
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        rect = rect.intersect(MatrixUtils.transformRect(parent.getTransformTo(boundary), clip));
      }
      if (parent == boundary) break;
      child = parent;
      parent = parent.parent;
    }
    if (rect.width < 4 || rect.height < 4) return null;
    return rect;
  }

  bool reachable(RenderBox box, Rect rect) {
    final result = BoxHitTestResult();
    boundary.hitTest(result, position: rect.center);
    return result.path.any((e) => e.target == box);
  }

  String labelOf(Element e) {
    String? found;
    var depth = 0;
    e.visitAncestorElements((a) {
      final w = a.widget;
      if (w is GestureDetector || w is InkWell) return false; // 到了外面另一个可点的，不再往上找
      if (w is MoPressable) found = w.tooltip ?? w.semanticLabel;
      if (w is Tooltip) found = w.message ?? w.richMessage?.toPlainText();
      if (w is Semantics && (w.properties.label ?? '').isNotEmpty) found = w.properties.label;
      depth++;
      return found == null && depth < 16 && a != root;
    });
    if (found != null && found!.trim().isNotEmpty) return found!.trim();
    final texts = <String>[];
    void walk(Element c) {
      final w = c.widget;
      if (w is RichText) {
        final s = w.text.toPlainText().trim();
        if (s.isNotEmpty) texts.add(s);
      } else if (w is Icon && w.semanticLabel != null) {
        texts.add(w.semanticLabel!);
      }
      if (texts.length < 3) c.visitChildElements(walk);
    }
    walk(e);
    return texts.join(' · ');
  }

  void add(Element e, String kind) {
    final ro = e.renderObject;
    if (ro is! RenderBox) return;
    final rect = visibleRect(ro);
    if (rect == null || !reachable(ro, rect)) return;
    final k = '${rect.left.round()},${rect.top.round()},${rect.width.round()},${rect.height.round()}';
    if (!seen.add(k)) return;
    out.add({
      'x': rect.left.round(),
      'y': rect.top.round(),
      'w': rect.width.round(),
      'h': rect.height.round(),
      'label': labelOf(e),
      'kind': kind,
    });
  }

  void visit(Element e) {
    final w = e.widget;
    if (w is GestureDetector && w.onTap != null) {
      add(e, 'tap');
    } else if (w is InkWell && w.onTap != null) {
      add(e, 'tap');
    } else if (w is EditableText) {
      add(e, 'field');
    }
    e.visitChildElements(visit);
  }

  visit(root);
  return out;
}
