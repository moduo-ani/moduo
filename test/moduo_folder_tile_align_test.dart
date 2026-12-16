import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 以前中图标、大图标里文件夹图标在格子中间，名字和下面那行小字却贴着左边，对不齐。
/// 现在文字一律左对齐、贴着框的左沿；文件夹也画框（和字幕、别的文件一样），框里居中一个实心
/// 文件夹图标，中图标 40、大图标 56。
void main() {
  Future<void> pump(WidgetTester tester, MoFolderView view, MoTileData data) async {
    await tester.pumpWidget(MaterialApp(
      theme: MoTheme.build(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: view == MoFolderView.large ? 236 : 148, child: MoFolderTile(view: view, data: data, selected: false, hovered: false)),
        ),
      ),
    ));
  }

  double glyphLeft(WidgetTester tester, Finder text) {
    final para = tester.renderObject<RenderParagraph>(text);
    final box = para.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: para.text.toPlainText().length));
    return para.localToGlobal(Offset(box.first.left, 0)).dx;
  }

  for (final view in [MoFolderView.medium, MoFolderView.large]) {
    for (final kind in [MoTileKind.folder, MoTileKind.video, MoTileKind.subtitle]) {
      testWidgets('${view.name} · ${kind.name}：框一样大，名字和小字贴着框的左沿', (tester) async {
        await pump(tester, view, MoTileData(key: 'k', kind: kind, name: '短名', detail: '3 个文件'));
        // 每一格上面都是同样的框（ClipRRect 圆角 4）
        final frame = tester.getRect(find.byType(ClipRRect).first);
        final name = find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('短'));
        expect((glyphLeft(tester, name) - frame.left).abs(), lessThan(2.0), reason: '名字贴框左沿');
        if (view == MoFolderView.large) {
          expect((glyphLeft(tester, find.text('3 个文件')) - frame.left).abs(), lessThan(2.0), reason: '小字贴框左沿');
        }
        if (kind == MoTileKind.folder) {
          final icon = find.byIcon(Icons.folder_rounded);
          expect(tester.widget<Icon>(icon).size, view == MoFolderView.large ? 56 : 40);
          final ic = tester.getCenter(icon);
          expect((ic.dx - frame.center.dx).abs(), lessThan(1.0), reason: '图标在框里居中');
          expect((ic.dy - frame.center.dy).abs(), lessThan(1.0));
        }
      });
    }
  }
}
