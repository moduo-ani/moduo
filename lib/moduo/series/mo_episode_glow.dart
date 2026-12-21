import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/widgets/mo_on_screen.dart';
import 'package:nipaplay/moduo/window/mo_window_cover.dart';

/// 「真的在下」的方块上那点微光的时钟：整个应用一个，所有方块同时出发、走得一样快。
///
/// 正在下的方块来登记。有一块看得见才走，每秒十几帧，不跟着屏幕刷新率；一块都看不见就停：窗口最小化、整个被挡住、
/// 切到别的页、播放器盖在上面、方块滚出去、系统关了动画效果。停着的时候每秒看一次要不要接着走；一块登记的都没有时
/// 连这个也没有。
class MoEpisodeGlowClock extends ChangeNotifier with WidgetsBindingObserver {
  MoEpisodeGlowClock._();
  static final MoEpisodeGlowClock instance = MoEpisodeGlowClock._();

  /// 一轮多久。首尾接得上。
  static const Duration period = Duration(milliseconds: 2600);

  /// 一帧多久（约每秒 17 帧）。
  static const Duration frame = Duration(milliseconds: 60);
  static const Duration check = Duration(seconds: 1);

  /// 测试里默认不走（定时器会让 `pumpAndSettle` 等不到头），要测它的打开。
  @visibleForTesting
  static bool debugEnabled = !Platform.environment.containsKey('FLUTTER_TEST');

  final Set<MoEpisodeGlowClient> _clients = {};
  final Stopwatch _watch = Stopwatch()..start();
  Timer? _frames;
  Timer? _check;
  bool _hidden = false;
  double _t = 0;

  /// 一轮里走到哪儿（0～1）。
  double get t => _t;

  /// 系统关了动画效果：亮带和柔光都不画。
  bool get off => _off;
  bool _off = false;

  bool get running => _frames != null;
  @visibleForTesting
  bool get watching => _check != null;

  void add(MoEpisodeGlowClient c) {
    if (!debugEnabled || !_clients.add(c)) return;
    if (_clients.length == 1) {
      WidgetsBinding.instance.addObserver(this);
      final s = WidgetsBinding.instance.lifecycleState;
      _hidden = s == AppLifecycleState.hidden || s == AppLifecycleState.paused;
    }
    // 登记是在搭界面的时候，位置还没排好：这一帧画完再看。
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  void remove(MoEpisodeGlowClient c) {
    if (!_clients.remove(c) || _clients.isNotEmpty) return;
    WidgetsBinding.instance.removeObserver(this);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _hidden = state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached;
    _update();
  }

  void _update() {
    final on = _clients.isNotEmpty && !_hidden;
    if (!on) {
      _check?.cancel();
      _check = null;
      _stop();
      return;
    }
    _check ??= Timer.periodic(check, (_) => _update());
    final off = MoWindowCover.animationsOff();
    if (off != _off) {
      _off = off;
      notifyListeners();
    }
    if (!off && _clients.any((c) => c.glowVisible) && !MoWindowCover.covered()) {
      _frames ??= Timer.periodic(frame, (_) => _tick());
    } else {
      _stop();
    }
  }

  void _stop() {
    _frames?.cancel();
    _frames = null;
  }

  void _tick() {
    _t = (_watch.elapsedMilliseconds % period.inMilliseconds) / period.inMilliseconds;
    notifyListeners();
  }
}

/// 填到 [fill]（0～1）在 [width] 宽的方块里是几个像素：有一点也至少 4，没满至少留 4，不然两头看不出来。
double moEpFillWidth(double fill, double width) {
  if (fill <= 0) return 0;
  if (fill >= 1) return width;
  return (width * fill).clamp(4.0, width - 4);
}

/// 来登记的一块。
abstract interface class MoEpisodeGlowClient {
  /// 现在看不看得见（不管窗口被没被挡住）。
  bool get glowVisible;
}

/// 微光本身：填好的那一段里一道匀速走过的亮带，加上填充最右边一小段慢慢亮暗的柔光。自己一层，只重画自己。
class MoEpisodeGlow extends StatefulWidget {
  const MoEpisodeGlow({super.key, required this.fill, required this.radius, required this.front});

  /// 填到几分之几。
  final double fill;
  final double radius;

  /// 前沿那段柔光的颜色。
  final Color front;

  @override
  State<MoEpisodeGlow> createState() => _MoEpisodeGlowState();
}

class _MoEpisodeGlowState extends State<MoEpisodeGlow> implements MoEpisodeGlowClient {
  bool _on = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) && TickerMode.valuesOf(context).enabled;
    if (on == _on) return;
    _on = on;
    on ? MoEpisodeGlowClock.instance.add(this) : MoEpisodeGlowClock.instance.remove(this);
  }

  @override
  void dispose() {
    MoEpisodeGlowClock.instance.remove(this);
    super.dispose();
  }

  @override
  bool get glowVisible => mounted && moOnScreen(context);

  @override
  Widget build(BuildContext context) {
    // 系统关了动画效果：两样都没有，只剩填充。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return const SizedBox.shrink();
    return RepaintBoundary(
      child: CustomPaint(painter: MoEpisodeGlowPainter(clock: MoEpisodeGlowClock.instance, fill: widget.fill, radius: widget.radius, front: widget.front)),
    );
  }
}

class MoEpisodeGlowPainter extends CustomPainter {
  MoEpisodeGlowPainter({required this.clock, required this.fill, required this.radius, required this.front}) : super(repaint: clock);
  final MoEpisodeGlowClock clock;
  final double fill;
  final double radius;
  final Color front;

  /// 亮带宽是方块的几分之几、最亮处多亮。
  static const double band = 0.6;
  static const Color bandColor = Color.fromRGBO(255, 255, 255, 0.14);
  static const Color _clear = Color.fromRGBO(255, 255, 255, 0);

  /// 前沿那一段多宽；在 12% 和 52% 之间慢慢亮暗。
  static const double edge = 6;
  static double edgeOpacity(double t) => 0.32 + 0.2 * math.cos(2 * math.pi * t);

  @override
  void paint(Canvas canvas, Size size) {
    // 左右各让出 1 像素的边框。
    const start = 1.0;
    final end = math.min(moEpFillWidth(fill, size.width), size.width - 1);
    if (end <= start || clock.off) return;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    canvas.clipRect(Rect.fromLTRB(start, 0, end, size.height));
    final w = size.width * band;
    final x = start + size.width * (clock.t * 2 - band);
    final rect = Rect.fromLTWH(x, 0, w, size.height);
    if (rect.right > 0 && rect.left < end) {
      canvas.drawRect(rect, Paint()..shader = const LinearGradient(colors: [_clear, bandColor, _clear]).createShader(rect));
    }
    final front = Rect.fromLTRB(math.max(start, end - edge), 0, end, size.height);
    final o = edgeOpacity(clock.t);
    canvas.drawRect(
        front,
        Paint()
          ..shader = LinearGradient(colors: [this.front.withValues(alpha: 0), this.front.withValues(alpha: this.front.a * o)]).createShader(front));
    canvas.restore();
  }

  @override
  bool shouldRepaint(MoEpisodeGlowPainter old) => old.fill != fill || old.radius != radius || old.front != front;
}
