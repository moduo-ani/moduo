import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/series/mo_episode_glow.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';

/// 方块的几种大小。
enum MoEpTileSize {
  /// 番剧页「剧集」。
  series(44, 34, MoRadius.md, 13, gap: 6, ringGap: 2, padding: 10),

  /// 番剧页「片源」。
  source(36, 28, MoRadius.sm, 12, gap: 4, ringGap: 1, padding: 10),

  /// 下载页。
  download(32, 24, MoRadius.sm, 11, gap: 4, ringGap: 1, padding: 8),

  /// 集数很多时的「剧集」「片源」。
  dense(30, 26, MoRadius.sm, 11, gap: 4, ringGap: 1, padding: 8),

  /// 图例里的小样，不写字。
  legend(20, 14, 3, 11, gap: 0, ringGap: 1, padding: 0);

  const MoEpTileSize(this.width, this.height, this.radius, this.font, {required this.gap, required this.ringGap, required this.padding});
  final double width;
  final double height;
  final double radius;
  final double font;

  /// 两块之间空多少。
  final double gap;

  /// 选中的圈离方块多远；圈宽 2。
  final double ringGap;

  /// 宽块左右各留多少。
  final double padding;

  static const double ringWidth = 2;

  /// [n] 块一排多宽。
  double rowWidth(int n) => n * width + (n - 1) * gap;

  /// [width] 里一排放得下几块（至少一块），最多 [max]。
  int fit(double width, int max) => math.max(1, math.min(max, ((width + gap) / (this.width + gap) + 1e-6).floor()));
}

/// 方块长什么样。颜色说什么状态，从左往右填了多少说走到哪：绿的是看了多少，青的是下了多少。
enum MoEpLook {
  /// 有文件：暗绿底，看过的部分亮绿。
  have,

  /// 宽块里有的有、有的没有：照有文件的画，加一圈边。
  mixed,

  /// 下载中：青边，下好的部分填青。
  loading,

  /// 出错：红边、淡红底、红字。
  error,

  /// 看过、没有文件：灰填。
  gone,

  /// 没有文件、可下：空心。
  empty,

  /// 待更新、没发：虚线。
  pending,

  /// 番剧页「片源」：这一集别的版本有文件，这一条没有。淡绿底（`episode.have` 的 55%），没有边，灰字，不填看了多少。
  otherHave,

  /// 番剧页「片源」：这一集别的版本在下，这一条没有。淡青边（`accent.default` 的 45%），没有底，灰字，不填也不动。
  otherLoading,
}

/// 一块单集方块（或者并起来的宽块）。只管画；点、悬停、键盘由外面包。
class MoEpTile extends StatelessWidget {
  const MoEpTile({
    super.key,
    required this.label,
    required this.look,
    required this.size,
    this.fill = 0,
    this.live = false,
    this.wide = false,
    this.ring = false,
    this.focused = false,
    this.hovered = false,
  });

  /// 一集照它的状态画。
  MoEpTile.of(MoEpisodeCell c, {super.key, required this.size, this.ring = false, this.focused = false, this.hovered = false})
      : label = c.label,
        look = lookOf(c),
        fill = fillOf(c),
        live = c.live,
        // 「SP12」这类放不下固定的宽。
        wide = c.label.length > 4;

  final String label;
  final MoEpLook look;
  final MoEpTileSize size;

  /// 填到几分之几（0～1）。
  final double fill;

  /// 真的在下：加一点微光。
  final bool live;

  /// 宽度跟着字走。
  final bool wide;

  /// 选中的圈。
  final bool ring;

  /// 正在用键盘：圈用焦点环的颜色。
  final bool focused;
  final bool hovered;

  static MoEpLook lookOf(MoEpisodeCell c) => switch (c.state) {
        MoEpState.watched || MoEpState.partial || MoEpState.unwatched => MoEpLook.have,
        MoEpState.error => MoEpLook.error,
        MoEpState.loading => MoEpLook.loading,
        MoEpState.gone => MoEpLook.gone,
        MoEpState.pending => MoEpLook.pending,
        // 看了一部分、没有文件的，灰色也填到看到的地方。
        MoEpState.missing => c.seen > 0 ? MoEpLook.gone : MoEpLook.empty,
      };

  static double fillOf(MoEpisodeCell c) => switch (c.state) {
        MoEpState.loading => c.loaded,
        MoEpState.error || MoEpState.pending => 0,
        _ => c.seen,
      };

  /// 方块上的字；颜色另外给。
  static TextStyle textStyle(MoEpTileSize size, MoEpLook look) => MoText.num(MoText.caption).copyWith(
      fontSize: size.font,
      height: 1.2,
      letterSpacing: 0,
      fontWeight: look == MoEpLook.have || look == MoEpLook.mixed ? MoFont.bold : MoFont.regular);

  /// 宽块画出来多宽（量字）。
  static double wideWidth(BuildContext context, String label, MoEpTileSize size, MoEpLook look) {
    final p = TextPainter(
      text: TextSpan(text: label, style: DefaultTextStyle.of(context).style.merge(textStyle(size, look))),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = p.width;
    p.dispose();
    return w + size.padding * 2;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final text = size == MoEpTileSize.legend
        ? null
        : Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            textAlign: TextAlign.center,
            style: textStyle(size, look).copyWith(
              color: switch (look) {
                MoEpLook.error => c.statusDanger,
                MoEpLook.gone || MoEpLook.otherHave || MoEpLook.otherLoading => c.textSecondary,
                MoEpLook.pending => c.textTertiary,
                _ => c.textPrimary,
              },
            ),
          );
    final painter = MoEpTilePainter(
      look: look,
      fill: fill,
      radius: size.radius,
      hover: hovered ? c.stateHover : null,
      ring: ring ? (focused ? c.focusRing : c.textPrimary) : null,
      ringGap: size.ringGap,
      back: switch (look) {
        MoEpLook.have || MoEpLook.mixed => c.episodeHave,
        MoEpLook.otherHave => c.episodeHave.withValues(alpha: c.episodeHave.a * 0.55),
        MoEpLook.error => c.statusDangerSubtle,
        _ => null,
      },
      front: switch (look) {
        MoEpLook.have || MoEpLook.mixed => c.episodeSeen,
        MoEpLook.loading => c.episodeLoading,
        MoEpLook.gone => c.episodeGone,
        _ => null,
      },
      border: switch (look) {
        MoEpLook.have => null,
        MoEpLook.mixed => c.textPrimary.withValues(alpha: 0.55),
        MoEpLook.loading => c.accentDefault,
        MoEpLook.error => c.statusDanger,
        MoEpLook.otherHave => null,
        MoEpLook.otherLoading => c.accentDefault.withValues(alpha: c.accentDefault.a * 0.45),
        MoEpLook.gone || MoEpLook.pending => c.borderDefault,
        MoEpLook.empty => c.borderStrong,
      },
    );
    Widget body = Center(
      widthFactor: wide ? 1 : null,
      child: wide ? Padding(padding: EdgeInsets.symmetric(horizontal: size.padding), child: text) : text,
    );
    if (live && look == MoEpLook.loading && fill > 0) {
      // 微光在填充上面、字下面。
      body = Stack(children: [
        Positioned.fill(child: MoEpisodeGlow(fill: fill, radius: size.radius, front: c.accentDefault)),
        // 固定宽的要撑满，宽块照字的宽。
        wide ? body : Positioned.fill(child: body),
      ]);
    }
    return SizedBox(
      width: wide ? null : size.width,
      height: size.height,
      child: CustomPaint(painter: painter, child: body),
    );
  }
}

class MoEpTilePainter extends CustomPainter {
  const MoEpTilePainter({
    required this.look,
    required this.fill,
    required this.radius,
    this.back,
    this.front,
    this.border,
    this.hover,
    this.ring,
    this.ringGap = 1,
  });
  final MoEpLook look;
  final double fill;
  final double radius;
  final Color? back;
  final Color? front;
  final Color? border;
  final Color? hover;
  final Color? ring;
  final double ringGap;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    if (back != null) canvas.drawRRect(shape, Paint()..color = back!);
    final w = front == null ? 0.0 : moEpFillWidth(fill, size.width);
    if (w >= size.width) {
      canvas.drawRRect(shape, Paint()..color = front!);
    } else if (w > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, w, size.height), doAntiAlias: false);
      canvas.drawRRect(shape, Paint()..color = front!);
      canvas.restore();
    }
    if (hover != null) canvas.drawRRect(shape, Paint()..color = hover!);
    final b = border;
    if (b != null) {
      final width = look == MoEpLook.error ? 2.0 : 1.0;
      final line = RRect.fromRectAndRadius(rect.deflate(width / 2), Radius.circular(radius - width / 2));
      final paint = Paint()
        ..color = b
        ..style = PaintingStyle.stroke
        ..strokeWidth = width;
      look == MoEpLook.pending ? _dashed(canvas, line, paint) : canvas.drawRRect(line, paint);
    }
    final r = ring;
    if (r != null) {
      const width = MoEpTileSize.ringWidth;
      final out = ringGap + width / 2;
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(out), Radius.circular(radius + out)),
          Paint()
            ..color = r
            ..style = PaintingStyle.stroke
            ..strokeWidth = width);
    }
  }

  /// 虚线：线长 3、空 3，按一圈的长度微调，接头处不会挤在一起。
  static void _dashed(Canvas canvas, RRect shape, Paint paint) {
    final path = Path()..addRRect(shape);
    for (final m in path.computeMetrics()) {
      final n = math.max(1, (m.length / 6).round());
      final step = m.length / n;
      for (var i = 0; i < n; i++) {
        canvas.drawPath(m.extractPath(i * step, (i + 0.5) * step), paint);
      }
    }
  }

  @override
  bool shouldRepaint(MoEpTilePainter o) =>
      o.look != look || o.fill != fill || o.radius != radius || o.back != back || o.front != front || o.border != border || o.hover != hover || o.ring != ring;
}
