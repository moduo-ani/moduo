import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'mo_window_memory.dart';

/// 主窗口的最小尺寸跟着界面缩放变：最小尺寸 = 100% 时的最小尺寸 × 缩放，
/// 任何一档下界面的逻辑尺寸都不小于 100% 时的最小值。
///
/// 换档时窗口比新的最小值小，就撑到最小值；屏幕工作区放不下这一档的最小窗口时不撑出屏幕，
/// 最小值贴到工作区大小（窗口铺满工作区），[fits] 变成 false，设置页给一行提示。
class MoWindowMinSize {
  MoWindowMinSize._();

  static final MoWindowMinSize instance = MoWindowMinSize._();

  /// 100% 时能用的区域（窗口客户区）的最小尺寸：设计的最小窗口 960 × 600（入口栏 64
  /// 加中栏 224 以后，右栏还要排得下）。用户存着的窗口比这个小时，[attach] 撑到最小值。
  ///
  /// window_manager 设的是连 Windows 看不见的边框在内的外框（按能用的区域算），
  /// 所以实际设的最小值 = 这个 × 缩放 + 边框（[frame]）。
  static const Size baseMinimum = Size(960, 600);

  /// 量不到边框时用的：Windows 10 / 11 看不见的边框左右各 8、下边 8（标题栏是自绘的，上边没有）。
  static const Size defaultFrame = Size(16, 8);

  Size _frame = defaultFrame;

  /// 外框比客户区大多少（逻辑像素）。窗口不是最大化、全屏时按 window_manager 的外框和 Flutter 视图的大小量。
  Size get frame => _frame;

  /// 当前这一档的最小窗口放不放得进窗口所在屏幕的工作区。
  final ValueNotifier<bool> fits = ValueNotifier<bool>(true);

  bool _attached = false;
  double _scale = 1.0;
  Future<void> _pending = Future<void>.value();

  /// 主窗口准备好以后调一次（main.dart）；之前收到的缩放这时才生效。
  Future<void> attach() async {
    _attached = true;
    await apply(_scale);
  }

  /// 按缩放设最小尺寸；窗口没准备好时只记下来。多次调用按顺序执行。
  Future<void> apply(double scale) {
    _scale = scale;
    if (!_attached) return Future<void>.value();
    return _pending = _pending.then((_) => _applyNow(scale)).catchError((Object e) {
      debugPrint('[MoWindowMinSize] 设最小尺寸失败: $e');
    });
  }

  Future<void> _applyNow(double scale) async {
    if (scale != _scale) return; // 后面又换了档，按最后一次的来
    final window = await windowManager.getBounds();
    final canResize =
        !(await windowManager.isMaximized()) && !(await windowManager.isFullScreen());
    Rect? workArea;
    try {
      final dpr = WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio ?? 1.0;
      workArea = moWorkAreaFor(window, await MoWindowMemory.displayRects(dpr));
    } catch (e) {
      debugPrint('[MoWindowMinSize] 读取显示器失败: $e');
    }
    if (canResize) {
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      if (view != null && view.devicePixelRatio > 0) {
        final client = view.physicalSize / view.devicePixelRatio;
        _frame = moMeasureWindowFrame(window.size, client) ?? _frame;
      }
    }
    final plan = moPlanMinWindowSize(scale: scale, window: window, workArea: workArea, canResize: canResize, frame: _frame);
    await windowManager.setMinimumSize(plan.minimum);
    if (plan.resizeTo != null) {
      await windowManager.setBounds(plan.resizeTo!);
    }
    fits.value = plan.fits;
  }
}

/// [moPlanMinWindowSize] 的结果。
@immutable
class MoMinWindowPlan {
  const MoMinWindowPlan({required this.minimum, required this.fits, this.resizeTo});

  /// 要设的最小尺寸（放不下时已贴到工作区大小）。
  final Size minimum;

  /// 这一档的最小窗口放得进工作区。
  final bool fits;

  /// 窗口要改成的位置和大小；不用改是 null。
  final Rect? resizeTo;
}

/// 算这一档的最小尺寸，以及窗口要不要撑大、撑到哪。纯函数，测试直接调。
///
/// 撑大时左上角不动，只在会超出工作区时往回挪；[canResize] 为 false（最大化、全屏）时只设最小尺寸。
MoMinWindowPlan moPlanMinWindowSize({
  required double scale,
  required Rect window,
  required Rect? workArea,
  bool canResize = true,
  Size frame = Size.zero,
}) {
  final want = Size(MoWindowMinSize.baseMinimum.width * scale + frame.width, MoWindowMinSize.baseMinimum.height * scale + frame.height);
  final fits = workArea == null || (want.width <= workArea.width && want.height <= workArea.height);
  final minimum = workArea == null
      ? want
      : Size(math.min(want.width, workArea.width), math.min(want.height, workArea.height));
  if (!canResize || (window.width >= minimum.width && window.height >= minimum.height)) {
    return MoMinWindowPlan(minimum: minimum, fits: fits);
  }
  final w = math.max(window.width, minimum.width);
  final h = math.max(window.height, minimum.height);
  var left = window.left;
  var top = window.top;
  if (workArea != null) {
    left = math.max(workArea.left, math.min(left, workArea.right - w));
    top = math.max(workArea.top, math.min(top, workArea.bottom - h));
  }
  return MoMinWindowPlan(minimum: minimum, fits: fits, resizeTo: Rect.fromLTWH(left, top, w, h));
}

/// 外框和客户区差多少（看不见的边框）。量出来的数不合理（负的、超过 40）时返回 null。
Size? moMeasureWindowFrame(Size window, Size client) {
  final w = window.width - client.width, h = window.height - client.height;
  if (w < 0 || h < 0 || w > 40 || h > 40) return null;
  return Size(w.roundToDouble(), h.roundToDouble());
}

/// 窗口所在的工作区：和窗口重叠最多的那块屏幕；都不重叠取第一块；没有屏幕是 null。
Rect? moWorkAreaFor(Rect window, List<Rect> workAreas) {
  Rect? best;
  var bestArea = -1.0;
  for (final area in workAreas) {
    final o = window.intersect(area);
    final a = (o.width > 0 && o.height > 0) ? o.width * o.height : 0.0;
    if (a > bestArea) {
      best = area;
      bestArea = a;
    }
  }
  return best;
}

/// 界面缩放变了就重设主窗口的最小尺寸（挂在应用最外层，和 `UiScaleWrapper` 用同一个缩放值）。
class MoWindowMinSizeSync extends StatefulWidget {
  const MoWindowMinSizeSync({super.key, required this.scale, required this.child, this.onScale});

  final double scale;
  final Widget child;

  /// 测试用：换掉真正去设窗口的那一步。
  final void Function(double scale)? onScale;

  @override
  State<MoWindowMinSizeSync> createState() => _MoWindowMinSizeSyncState();
}

class _MoWindowMinSizeSyncState extends State<MoWindowMinSizeSync> {
  void _push() {
    final onScale = widget.onScale;
    if (onScale != null) {
      onScale(widget.scale);
    } else {
      unawaited(MoWindowMinSize.instance.apply(widget.scale));
    }
  }

  @override
  void initState() {
    super.initState();
    _push();
  }

  @override
  void didUpdateWidget(MoWindowMinSizeSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scale != widget.scale) _push();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
