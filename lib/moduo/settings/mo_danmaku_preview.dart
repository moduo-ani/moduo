import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 设置 › 弹幕的预览：一块深到浅的底，上面几条样例，按 1264 宽的窗口里的大小画。不动。
/// 只跟着字号、不透明度、字体、粗体、描边、颜色、行距变。
class MoDanmakuPreview extends StatelessWidget {
  const MoDanmakuPreview({
    super.key,
    required this.fontSize,
    required this.opacity,
    required this.fontFamily,
    required this.bold,
    required this.outline,
    required this.white,
    required this.rowGap,
  });

  final double fontSize;
  final double opacity;
  final String fontFamily;
  final bool bold;
  final MoDanmakuOutline outline;
  final bool white;
  final double rowGap;

  static const double height = 140;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: context.mo.borderSubtle),
            borderRadius: BorderRadius.circular(MoRadius.lg),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MoRadius.lg),
            gradient: const LinearGradient(
              colors: [Color(0xFF1B2440), Color(0xFF1B2440), Color(0xFFC9BDA8), Color(0xFFC9BDA8)],
              stops: [0, 0.35, 0.73, 1],
            ),
          ),
          child: CustomPaint(size: Size.infinite, painter: _MoPreviewPainter(this)),
        ),
      );
}

class _MoPreviewPainter extends CustomPainter {
  _MoPreviewPainter(this.p);

  final MoDanmakuPreview p;

  /// 弹幕按 1920 宽排，1264 宽的窗口里缩成这么大。
  static const double _scale = 1264 / 1920;
  static const _samples = <(int row, double x, String text, Color color)>[
    (0, 0.05, '前方高能', Colors.white),
    (0, 0.565, '这段作画好细', Colors.white),
    (1, 0.232, '第一次看的举手', Colors.white),
    (1, 0.737, '名场面', Color(0xFFFFE600)),
    (2, 0.395, '完结撒花', Colors.white),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final o = p.outline;
    // 「粗」是均匀描边，生成弹幕时宽度再乘 1.5
    final edge = switch (o) {
          MoDanmakuOutline.thin => 1.0,
          MoDanmakuOutline.medium => 2.0,
          MoDanmakuOutline.thick => 3.0,
          _ => 0.0,
        } *
        _scale;
    final drop = switch (o) { MoDanmakuOutline.none => 0.0, MoDanmakuOutline.shadow => 2.0, _ => 1.0 } * _scale;
    final line = p.fontSize * 1.41;
    TextPainter text(String s, {Color? color, Paint? paint}) => TextPainter(
          text: TextSpan(
            text: s,
            style: TextStyle(
              fontFamily: p.fontFamily.isEmpty ? 'Microsoft YaHei' : p.fontFamily,
              fontFamilyFallback: const ['Microsoft YaHei'],
              fontSize: p.fontSize * 0.89,
              fontWeight: p.bold ? FontWeight.w700 : FontWeight.w400,
              color: color,
              foreground: paint,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
    canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, p.opacity));
    for (final (row, x, s, color) in _samples) {
      final fill = text(s, color: p.white ? Colors.white : color);
      final at = Offset(size.width * x, 6 + row * line * (1 + p.rowGap) + (line - fill.height) / 2);
      final stroke = edge == 0
          ? null
          : text(s,
              paint: Paint()
                ..style = PaintingStyle.stroke
                ..strokeJoin = StrokeJoin.round
                ..strokeWidth = edge * 2
                ..color = Colors.black);
      if (drop > 0) {
        final shade = Offset(drop, drop);
        text(s, color: Colors.black).paint(canvas, at + shade);
        stroke?.paint(canvas, at + shade);
      }
      stroke?.paint(canvas, at);
      fill.paint(canvas, at);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MoPreviewPainter old) =>
      old.p.fontSize != p.fontSize ||
      old.p.opacity != p.opacity ||
      old.p.fontFamily != p.fontFamily ||
      old.p.bold != p.bold ||
      old.p.outline != p.outline ||
      old.p.white != p.white ||
      old.p.rowGap != p.rowGap;
}
