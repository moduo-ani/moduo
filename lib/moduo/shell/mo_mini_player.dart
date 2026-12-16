import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/shell/mo_frame_probe.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 播放层以外一直浮着的圆形小窗（一直在、有红点、按下一挪就拖）。
///
/// - 圆形，直径 [MoMiniPlayer.diameter]，1 像素描边，浮层阴影。
///   - 有视频开着：里面是暂停那一帧的画面裁成圆，右上角压着一个红点（[MoMiniPlayer.dotSize]）；悬停提示「番名 第 N 集」；
///     右键菜单只有「关闭该视频」。
///   - 没有视频：表面色底、中间一个播放图标，没有红点，右键没有菜单；点它进播放层的空状态。
/// - 默认在窗口右下角、离边 [MoMiniPlayer.margin]；按下一挪就拖（几个像素的移动阈值区分点和拖），松手停在那里，不吸边；
///   位置按离最近的角的偏移记下（[MoMiniPlayerPosition]），窗口变小时挤回窗口里（至少离边 [MoMiniPlayer.minMargin]）。
/// - 在所有页面（包括设置）之上，在对话框、菜单、提示之下（外框把它放在自己那一层的最上面，对话框这些在导航层上面）。
/// - 进出播放层的过渡见 [MoMiniReveal]。
abstract final class MoMiniPlayer {
  static const double diameter = 76;
  static const double margin = 24;
  static const double minMargin = 12;

  /// 有视频时右上角的红点。
  static const double dotSize = 10;

  /// 圆里画面的高斯模糊：看得出是这个视频的色调，看不清内容。
  static const double blurSigma = 8;

  /// 返回时圆形遮罩收到圆、点圆时从圆展开的时长。
  static const Duration transition = Duration(milliseconds: 280);

  /// 进出播放层放不放圆形遮罩的过渡。现在不放：点返回，
  /// 下一帧就是摩多的页面和右下角的圆；点圆，下一帧就是播放层。只为过渡服务的东西（收起预热、原生模式下留住视频窗口
  /// 截停住的那一帧）跟着不跑。要恢复动画改成 true（测试里放遮罩的那些用例临时打开）。
  static bool animated = false;

  /// 收起的最后、展开的开头，圆里的东西淡出淡入占动画的几分之一（遮罩收到圆时换成真的圆，不跳一下）。
  static const double fade = 0.25;
}

/// 圆形小窗和播放层空状态的文字。
abstract final class MoMiniText {
  static const closeVideo = '关闭该视频';

  /// 没有视频时圆的悬停提示。
  static const player = '播放器';
  static const noVideo = '没有正在播放的视频';
  static const openFile = '打开文件';
  static const openLink = '打开链接';
}

/// 离圆最近的窗口角。
enum MoMiniCorner { topLeft, topRight, bottomLeft, bottomRight }

/// 圆的位置：离最近的那个角在横竖两个方向上各多远（圆的外沿到窗口边）。
@immutable
class MoMiniPos {
  const MoMiniPos(this.corner, this.dx, this.dy);

  /// 默认：右下角，离边 24。
  static const MoMiniPos initial = MoMiniPos(MoMiniCorner.bottomRight, MoMiniPlayer.margin, MoMiniPlayer.margin);

  final MoMiniCorner corner;
  final double dx;
  final double dy;

  bool get _right => corner == MoMiniCorner.topRight || corner == MoMiniCorner.bottomRight;
  bool get _bottom => corner == MoMiniCorner.bottomLeft || corner == MoMiniCorner.bottomRight;

  /// 圆在 [size] 那么大的窗口里的位置；放不下时挤回来，离边至少 [MoMiniPlayer.minMargin]，上面让开 [topInset]（标题栏）。
  Rect rectIn(Size size, {double topInset = 0}) {
    const d = MoMiniPlayer.diameter;
    const m = MoMiniPlayer.minMargin;
    var left = _right ? size.width - dx - d : dx;
    var top = _bottom ? size.height - dy - d : dy;
    final maxLeft = math.max(m, size.width - m - d);
    final minTop = topInset + m;
    final maxTop = math.max(minTop, size.height - m - d);
    left = left.clamp(m, maxLeft);
    top = top.clamp(minTop, maxTop);
    return Rect.fromLTWH(left, top, d, d);
  }

  /// 松手时圆在 [circle]：按离它最近的角记下偏移。
  static MoMiniPos fromRect(Rect circle, Size size) {
    final right = circle.center.dx > size.width / 2;
    final bottom = circle.center.dy > size.height / 2;
    final corner = right
        ? (bottom ? MoMiniCorner.bottomRight : MoMiniCorner.topRight)
        : (bottom ? MoMiniCorner.bottomLeft : MoMiniCorner.topLeft);
    final dx = right ? size.width - circle.right : circle.left;
    final dy = bottom ? size.height - circle.bottom : circle.top;
    return MoMiniPos(corner, dx, dy);
  }

  Map<String, Object> toJson() => {'corner': corner.name, 'dx': dx, 'dy': dy};

  static MoMiniPos? fromJson(Object? json) {
    if (json is! Map) return null;
    final corner = MoMiniCorner.values.where((c) => c.name == json['corner']).firstOrNull;
    final dx = json['dx'], dy = json['dy'];
    if (corner == null || dx is! num || dy is! num) return null;
    return MoMiniPos(corner, dx.toDouble(), dy.toDouble());
  }

  @override
  bool operator ==(Object other) => other is MoMiniPos && other.corner == corner && other.dx == dx && other.dy == dy;

  @override
  int get hashCode => Object.hash(corner, dx, dy);
}

/// 圆的位置，记在设置里（下次启动还在）。测试和截图集出图可以直接设 [value]。
/// 小球在下面两个角时，页面底下要让出来的高度（球到窗口底边的距离、球的直径，再加一点空隙），列表最后几行行末的按钮
/// 不被它盖住。球在上面两个角时是 0。外框把它放进页面的 [MediaQuery] 底边距：没写死 padding 的
/// 列表自己会让开，写死了的加上 `MediaQuery.paddingOf(context).bottom`。
double moMiniBallBottomInset(MoMiniPos p) =>
    p.corner == MoMiniCorner.bottomLeft || p.corner == MoMiniCorner.bottomRight ? p.dy + MoMiniPlayer.diameter + 12 : 0;

class MoMiniPlayerPosition extends ValueNotifier<MoMiniPos> {
  MoMiniPlayerPosition() : super(MoMiniPos.initial);

  static final MoMiniPlayerPosition instance = MoMiniPlayerPosition();
  static const String prefsKey = 'moduo_mini_player_position';
  bool _loaded = false;

  /// 外框启动时读一次。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      final pos = raw == null ? null : MoMiniPos.fromJson(jsonDecode(raw));
      if (pos != null) value = pos;
    } catch (_) {}
  }

  /// 拖完松手：记下。
  Future<void> save(MoMiniPos pos) async {
    value = pos;
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, jsonEncode(pos.toJson()));
    } catch (_) {}
  }
}

/// 视频画面：铺满给它的框（不管比例，比例由用的地方安排）。
typedef MoVideoFrameBuilder = Widget Function(BuildContext context);

/// 画面按 [aspect] 的比例铺满 [size] 那么大的框、多出来的裁掉（cover）。
Widget _coverFrame(BuildContext context, MoVideoFrameBuilder frame, double aspect) => FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: (aspect <= 0 ? 16 / 9 : aspect) * 100, height: 100, child: frame(context)),
    );

/// 圆面：画面裁成圆、模糊（没有视频时 [frame] 为 null，是播放图标）、描边、阴影。小窗和预热（[MoMiniWarmup]）共用。
Widget moMiniCircleFace(BuildContext context,
    {MoVideoFrameBuilder? frame, double aspect = 16 / 9, bool hovered = false, bool dragging = false}) {
  final c = context.mo;
  final video = frame != null;
  return Container(
    width: MoMiniPlayer.diameter,
    height: MoMiniPlayer.diameter,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: video ? Colors.black : c.surfaceRaised,
      border: Border.all(color: hovered || dragging ? c.borderStrong : c.borderDefault),
      boxShadow: context.moShadows.overlay,
    ),
    child: ClipOval(
      child: video
          ? ImageFiltered(
              key: const ValueKey('mo-mini-player-blur'),
              // 边上取边缘的颜色往外延（clamp），圆的边不会被模糊成一圈黑。
              imageFilter: ui.ImageFilter.blur(sigmaX: MoMiniPlayer.blurSigma, sigmaY: MoMiniPlayer.blurSigma, tileMode: TileMode.clamp),
              child: SizedBox.expand(child: _coverFrame(context, frame, aspect)),
            )
          : Center(
              child: Icon(Icons.play_arrow_rounded,
                  key: const ValueKey('mo-mini-player-idle'), size: MoSize.icon.lg, color: hovered ? c.textPrimary : c.textSecondary),
            ),
    ),
  );
}

/// 预热：每次启动后第一次收起时，切换那一帧和遮罩第一帧的光栅要 20～24 毫秒（第二次起
/// 1 毫秒左右），是小窗的模糊、圆形遮罩、描边、整层淡出这些画法第一次用时现编着色器（去掉视频画面不影响，所以不用视频）。
/// 所以启动后（外框出来 [delay] 之后，带着视频启动时多半还在打开视频）没有视频在播时把它们按真实尺寸各画一帧，共几帧，再变空。
///
/// 放在外框最底下（根 Stack 的第一个孩子），上面不透明的界面把它盖住；不透明度也只有 0.02。一直挂着、只是里面变空，外框的
/// 结构不变（页面不重建）。每次启动只做一次；界面测试里不做。
///
/// 带着视频启动时一直在播，上面这次等不到；视频画面（[texture]）第一次出来时就用真的画面再按同样的几帧画一遍（不管在不在播，
/// 只在每次启动第一次有画面时做一次）：第一次收起时「圆形裁剪下面画视频」和「小窗里缩小再模糊视频」也要现编着色器，
/// 不预热的话收起的第一帧和遮罩第一帧各要 20～30 毫秒。
class MoMiniWarmup extends StatefulWidget {
  const MoMiniWarmup({
    super.key,
    required this.circle,
    required this.busy,
    this.onStart,
    this.delay = const Duration(seconds: 1),
    this.frame,
    this.texture,
    this.skip,
  });

  /// 现在不该预热（原生视频输出：视频在透明窗口底下，画在外框底下的东西会透出来盖住视频）。
  final bool Function()? skip;

  /// 用真的视频画面预热开始时：外框借这个时刻在播放层底下把收起后的样子画几帧（`MoShellFrame` 的 `_warmShellUnderPlayer`）。
  final VoidCallback? onStart;

  /// 视频画面（和小窗里画的同一个）；和 [texture] 一起给时，画面第一次出来用它预热一次。
  final MoVideoFrameBuilder? frame;

  /// 视频画面的纹理编号（没有画面时是 null 或负数）。
  final ValueListenable<int?>? texture;

  /// 这次启动已经用真的视频画面预热过了。
  static bool liveDone = false;

  /// 小窗的圆在窗口里的位置（遮罩照真的收起那样收向它）。
  final Rect Function() circle;

  /// 现在不适合做（有视频在播）：过一秒再看。
  final bool Function() busy;
  final Duration delay;

  /// 这次启动已经预热过了。
  static bool done = false;

  /// 界面测试里不做（等待的定时器会让测试报「还有定时器没走完」）；测试想看它时自己打开。
  static bool enabled = !Platform.environment.containsKey('FLUTTER_TEST');

  /// 遮罩依次停在这几个进度上，每个画一帧（半径从盖满窗口到小窗，最后一个落在结尾的淡出里）。
  static const List<double> steps = [0.02, 0.3, 0.55, 0.8, 0.97];

  /// 测试用：画的时候记下的逐帧耗时（[MoFrameProbe]）。
  static void Function(String label)? debugOnStart;

  @override
  State<MoMiniWarmup> createState() => _MoMiniWarmupState();
}

class _MoMiniWarmupState extends State<MoMiniWarmup> {
  Timer? _timer;
  int _painted = -1; // -1：还在等；0..steps：画了几帧
  Rect _circle = Rect.zero;
  MoFrameProbe? _probe;

  /// 这一轮用的是真的视频画面（[MoMiniWarmup.frame]）。
  bool _live = false;

  /// 代替视频画面的一张小图（遮罩里「圆形裁剪下面画贴图」、小窗里「贴图缩小再模糊」也要预热；纯色块预热不到）。
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    if (!MoMiniWarmup.enabled) return;
    if (widget.frame != null && widget.texture != null && !MoMiniWarmup.liveDone) {
      widget.texture!.addListener(_onTexture);
      WidgetsBinding.instance.addPostFrameCallback((_) => _onTexture());
    }
    if (MoMiniWarmup.done) return;
    _timer = Timer(widget.delay, _tryStart);
  }

  bool get _hasTexture {
    final id = widget.texture?.value;
    return id != null && id >= 0;
  }

  /// 视频画面出来了：没在画的话马上用真的画面画一轮（正在用小图画的那一轮画完再来）。
  bool get _skipped {
    try {
      return widget.skip?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  void _onTexture() {
    if (!mounted || MoMiniWarmup.liveDone || _painted >= 0 || !_hasTexture || _skipped) return;
    _timer?.cancel();
    _start(live: true);
  }

  void _start({required bool live}) {
    _live = live;
    final label = live ? '收起预热（视频画面）' : '收起预热';
    _probe = MoFrameProbe.start(label);
    MoMiniWarmup.debugOnStart?.call(label);
    if (live) widget.onStart?.call();
    setState(() {
      _circle = widget.circle();
      _painted = 0;
    });
    _next();
  }

  void _tryStart() {
    if (!mounted || MoMiniWarmup.done) return;
    if (_skipped) {
      _timer = Timer(const Duration(seconds: 1), _tryStart);
      return;
    }
    bool busy;
    try {
      busy = widget.busy();
    } catch (_) {
      busy = false;
    }
    if (busy) {
      _timer = Timer(const Duration(seconds: 1), _tryStart);
      return;
    }
    if (_image == null) {
      // 64×36 的灰度渐变，和视频一样按中等画质缩放（Texture 用的是 FilterQuality.medium）。
      const w = 64, h = 36;
      final pixels = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final v = (i % w) * 4;
        pixels[i * 4] = v;
        pixels[i * 4 + 1] = v;
        pixels[i * 4 + 2] = v;
        pixels[i * 4 + 3] = 255;
      }
      ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888, (image) {
        if (!mounted) {
          image.dispose();
          return;
        }
        _image = image;
        _tryStart();
      });
      return;
    }
    _start(live: false);
  }

  void _next() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (++_painted >= MoMiniWarmup.steps.length) {
        MoMiniWarmup.done = true;
        if (_live) MoMiniWarmup.liveDone = true;
        _probe?.stop(tail: Duration.zero);
        _image?.dispose();
        _image = null;
        debugPrint('[MoMiniPlayer] 预热完${_live ? '（视频画面）' : ''}');
        setState(() {
          _painted = -1;
          _live = false;
        });
        // 用小图画的时候视频画面出来了：接着用真的画面再画一轮。
        WidgetsBinding.instance.addPostFrameCallback((_) => _onTexture());
      } else {
        setState(() {});
        _next();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.texture?.removeListener(_onTexture);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final frame = widget.frame;
    if (_painted < 0) return const SizedBox.shrink();
    final MoVideoFrameBuilder picture;
    if (_live && frame != null) {
      picture = frame;
    } else if (!_live && image != null) {
      picture = (_) => RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
    } else {
      return const SizedBox.shrink();
    }
    // 和真的收起一样大：整个窗口的遮罩收向小窗的圆，加上小窗的圆面（模糊）。
    return IgnorePointer(
      child: Opacity(
        key: const ValueKey('mo-mini-warmup'),
        opacity: 0.02,
        child: Stack(children: [
          Positioned.fill(
            child: MoMiniReveal(
              circle: _circle,
              leaving: true,
              progress: AlwaysStoppedAnimation<double>(MoMiniWarmup.steps[_painted]),
              child: SizedBox.expand(child: picture(context)),
            ),
          ),
          Positioned.fromRect(rect: _circle, child: moMiniCircleFace(context, frame: picture)),
        ]),
      ),
    );
  }
}

/// 红点的圆心：压在圆的边上、右上 45 度。
Offset moMiniDotCenter() {
  const r = MoMiniPlayer.diameter / 2;
  const k = r * math.sqrt1_2;
  return const Offset(r + k, r - k);
}

/// 圆本身：画面裁成圆（没有视频时是播放图标）、描边、阴影、红点、悬停提示；左键点、右键菜单、按下一挪就拖。
class MoMiniPlayerCircle extends StatefulWidget {
  const MoMiniPlayerCircle({
    super.key,
    required this.hasVideo,
    this.frame,
    this.aspect = 16 / 9,
    required this.tooltip,
    required this.onOpen,
    required this.onClose,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
  });

  /// 有视频开着：里面画 [frame]，右上角红点，右键能关。
  final bool hasVideo;
  final MoVideoFrameBuilder? frame;
  final double aspect;
  final String tooltip;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback? onDragStart;
  final ValueChanged<Offset>? onDragUpdate;
  final VoidCallback? onDragEnd;

  @override
  State<MoMiniPlayerCircle> createState() => _MoMiniPlayerCircleState();
}

class _MoMiniPlayerCircleState extends State<MoMiniPlayerCircle> {
  bool _hovered = false;
  bool _dragging = false;
  Offset _drag = Offset.zero;

  Future<void> _menu(Offset at) async {
    final c = context.mo;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final picked = await showMenu<String>(
      context: context,
      color: c.surfaceOverlay,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MoRadius.lg), side: BorderSide(color: c.borderDefault)),
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem<String>(
          key: const ValueKey('mo-mini-player-close'),
          value: 'close',
          height: 32,
          child: Text(MoMiniText.closeVideo, style: MoText.bodySm.copyWith(color: c.textPrimary)),
        ),
      ],
    );
    if (picked == 'close') widget.onClose();
  }

  void _endDrag() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onDragEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final frame = widget.frame;
    final video = widget.hasVideo && frame != null;
    final circle = moMiniCircleFace(context, frame: video ? frame : null, aspect: widget.aspect, hovered: _hovered, dragging: _dragging);
    final dot = moMiniDotCenter();
    final body = SizedBox(
      width: MoMiniPlayer.diameter,
      height: MoMiniPlayer.diameter,
      child: Stack(clipBehavior: Clip.none, children: [
        circle,
        if (video)
          Positioned(
            left: dot.dx - MoMiniPlayer.dotSize / 2,
            top: dot.dy - MoMiniPlayer.dotSize / 2,
            child: Container(
              key: const ValueKey('mo-mini-player-dot'),
              width: MoMiniPlayer.dotSize,
              height: MoMiniPlayer.dotSize,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.statusDanger),
            ),
          ),
      ]),
    );
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: _dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: <Type, GestureRecognizerFactory>{
            TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (t) {
                t.onTap = widget.onOpen;
                // 没有视频时右键没有菜单。
                t.onSecondaryTapUp = video ? (d) => unawaited(_menu(d.globalPosition)) : null;
              },
            ),
            // 按下一挪（超过拖动的阈值，鼠标是几个像素）就开始拖；按下没挪、松手就是点击（拖赢了，点击就不来了）。只认左键。
            PanGestureRecognizer: GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
              PanGestureRecognizer.new,
              (p) {
                p.dragStartBehavior = DragStartBehavior.down;
                p.onStart = (_) {
                  Tooltip.dismissAllToolTips();
                  _drag = Offset.zero;
                  setState(() => _dragging = true);
                  widget.onDragStart?.call();
                };
                p.onUpdate = (d) {
                  _drag += d.delta;
                  widget.onDragUpdate?.call(_drag);
                };
                p.onEnd = (_) => _endDrag();
                p.onCancel = _endDrag;
              },
            ),
          },
          child: _dragging
              ? body
              : Tooltip(
                  key: const ValueKey('mo-mini-player-tooltip'),
                  message: widget.tooltip,
                  waitDuration: const Duration(milliseconds: 500),
                  // 默认离中心 24，会压住圆的下沿：从圆的外沿再空 8。
                  verticalOffset: MoMiniPlayer.diameter / 2 + MoSpace.s4,
                  child: body,
                ),
        ),
      ),
    );
  }
}

/// 圆放在窗口里的那一层：按记下的位置摆，拖动时跟着走，松手记下。整层不挡点击（只有圆接收）。
class MoMiniPlayerLayer extends StatefulWidget {
  const MoMiniPlayerLayer({
    super.key,
    required this.hasVideo,
    this.frame,
    this.aspect = 16 / 9,
    required this.tooltip,
    required this.onOpen,
    required this.onClose,
    this.topInset = 0,
    this.position,
  });

  final bool hasVideo;
  final MoVideoFrameBuilder? frame;
  final double aspect;
  final String tooltip;

  /// 左键点：带着圆当时的位置（展开动画从这里开始）。
  final ValueChanged<Rect> onOpen;
  final VoidCallback onClose;

  /// 上面让开多少（标题栏）。
  final double topInset;
  final MoMiniPlayerPosition? position;

  @override
  State<MoMiniPlayerLayer> createState() => _MoMiniPlayerLayerState();
}

class _MoMiniPlayerLayerState extends State<MoMiniPlayerLayer> {
  MoMiniPlayerPosition get _pos => widget.position ?? MoMiniPlayerPosition.instance;
  Rect? _dragFrom;
  Offset _dragBy = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      return ValueListenableBuilder<MoMiniPos>(
        valueListenable: _pos,
        builder: (context, pos, _) {
          final placed = pos.rectIn(size, topInset: widget.topInset);
          var rect = placed;
          if (_dragFrom != null) {
            // 拖的时候也不出窗口。
            rect = MoMiniPos.fromRect(_dragFrom!.shift(_dragBy), size).rectIn(size, topInset: widget.topInset);
          }
          return Stack(children: [
            Positioned(
              key: const ValueKey('mo-mini-player'),
              left: rect.left,
              top: rect.top,
              width: rect.width,
              height: rect.height,
              child: MoMiniPlayerCircle(
                hasVideo: widget.hasVideo,
                frame: widget.frame,
                aspect: widget.aspect,
                tooltip: widget.tooltip,
                onOpen: () => widget.onOpen(placed),
                onClose: widget.onClose,
                onDragStart: () => setState(() {
                  _dragFrom = placed;
                  _dragBy = Offset.zero;
                }),
                onDragUpdate: (by) => setState(() => _dragBy = by),
                onDragEnd: () {
                  final from = _dragFrom;
                  if (from == null) return;
                  final end = MoMiniPos.fromRect(from.shift(_dragBy), size).rectIn(size, topInset: widget.topInset);
                  setState(() => _dragFrom = null);
                  final pos = MoMiniPos.fromRect(end, size);
                  debugPrint('[MoMiniPlayer] 拖完 ${pos.corner.name} ${pos.dx.round()},${pos.dy.round()}');
                  unawaited(_pos.save(pos));
                },
              ),
            ),
          ]);
        },
      );
    });
  }
}

/// 进出播放层的圆形遮罩（播放层不缩放、不位移，只有圆形的裁剪区域在变）。
///
/// 外框把整个播放层（视频那一页、顶栏、空状态、正在打开）放在窗口最上面一层，一直按整个窗口排好；这个组件包在它外面：
/// - 没在过渡（[circle] 是 null）：原样显示，不裁、不淡。
/// - 收起（[leaving]）：下面已经换回摩多界面（和圆），播放层原地不动，只露出圆里那一块；圆以小窗的圆心为中心，从盖满窗口
///   收到小窗的大小，最后 [MoMiniPlayer.fade] 那一段淡出，露出下面真的圆。
/// - 展开：点下去那一刻播放层就完整地在了（进度条、顶栏照它该有的样子），圆从小窗放大到盖满窗口；开头那一段从下面的圆
///   淡入。放完外框才把下面换成播放层的排法（这时候已经整个盖住，看不出来）。
///
/// 播放层是活的（不截图）：每一帧只改裁剪的圆，不重建、不重排里面的东西。第一版截整个窗口的图来画，隐藏桌面的实跑里每
/// 二三十次过渡就有一次光栅线程卡住两到七秒，去掉截图以后没再出现。
class MoMiniReveal extends StatelessWidget {
  const MoMiniReveal({
    super.key,
    required this.circle,
    required this.leaving,
    required this.progress,
    required this.child,
    this.warm,
  });

  /// 预热（没在过渡时）：按过渡时的画法画一帧（圆形裁剪、圆边、淡出），圆只切掉窗口四个角一两个像素，看上去和平时一样。
  /// 0 不透明，1 带一点点淡出。
  final int? warm;

  /// 小窗的圆在窗口里的位置；没在过渡时 null。
  final Rect? circle;
  final bool leaving;

  /// 0 到 1，直线走（缓动在里面算）。
  final Animation<double> progress;
  final Widget child;

  /// [t]（0 到 1）时圆心、半径、播放层的不透明度。半径从盖满 [size] 那么大的窗口到小窗的半径。
  static ({Offset center, double radius, double fullRadius, double opacity}) geometry(Size size, Rect circle,
      {required bool leaving, required double t}) {
    final tt = t.clamp(0.0, 1.0);
    final e = MoMotion.standard.transform(tt);
    final center = circle.center;
    var full = 0.0;
    for (final corner in [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)]) {
      full = math.max(full, (corner - center).distance);
    }
    full += 1;
    final small = circle.shortestSide / 2;
    // 收起：k 从 0 到 1（盖满→小窗）；展开反过来。
    final k = leaving ? e : 1 - e;
    final radius = full + (small - full) * k;
    const f = MoMiniPlayer.fade;
    final opacity = leaving ? (tt <= 1 - f ? 1.0 : (1 - tt) / f) : (tt >= f ? 1.0 : tt / f);
    return (center: center, radius: radius, fullRadius: full, opacity: opacity.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final edge = context.mo.borderDefault;
    // 层级一直是 Opacity → CustomPaint → ClipOval → child，过渡开始、结束都不换结构（播放层不会重建）。
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final c = circle;
        return LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          var g = c == null ? null : geometry(size, c, leaving: leaving, t: progress.value);
          final w = warm;
          if (g == null && w != null) {
            final center = size.center(Offset.zero);
            // 圆刚好切掉窗口四个角 1 像素多一点：完全盖住时 Skia 会把裁剪和圆边整个省掉，预热不到真的画法。
            final r = center.distance - 1.5;
            g = (center: center, radius: r, fullRadius: r + 3, opacity: w == 0 ? 1.0 : 0.99);
          }
          return Opacity(
            opacity: g?.opacity ?? 1,
            child: CustomPaint(
              foregroundPainter: _MoMiniEdgePainter(g == null || g.radius >= g.fullRadius - 1 ? null : (g.center, g.radius), edge),
              // 圆用 ClipOval（解析式的椭圆裁剪），不用 ClipPath 的路径裁剪：路径裁剪每帧更贵，而且每次启动后第一次用要现编
              // 着色器，第一次收起那一帧光栅要 24 毫秒。
              child: ClipOval(
                clipper: _MoMiniClipper(g == null ? null : (g.center, g.radius)),
                // 没在过渡时不裁（原来平时也包着一层全窗口的抗锯齿裁剪，视频每一帧都多合成一遍）。只换裁剪
                // 方式、不换组件，播放层不会重建。
                clipBehavior: g == null ? Clip.none : Clip.antiAlias,
                child: child,
              ),
            ),
          );
        });
      },
    );
  }
}

/// 过渡时裁成圆；没在过渡时是整块矩形（不裁掉东西）。
class _MoMiniClipper extends CustomClipper<Rect> {
  const _MoMiniClipper(this.circle);
  final (Offset, double)? circle;

  /// 圆的外接正方形（ClipOval 在里面裁出内切的圆）。没在过渡时 clipBehavior 是 none、不裁，但 ClipOval 的点击判定也按
  /// 椭圆算：给一个把整块（连四个角）都盖住的圆，角上的返回键才点得到。
  @override
  Rect getClip(Size size) {
    final c = circle;
    if (c == null) return Rect.fromCircle(center: size.center(Offset.zero), radius: size.longestSide);
    return Rect.fromCircle(center: c.$1, radius: math.max(0, c.$2));
  }

  @override
  bool shouldReclip(_MoMiniClipper old) => old.circle != circle;
}

/// 圆的边：和小窗一样的 1 像素描边。
class _MoMiniEdgePainter extends CustomPainter {
  const _MoMiniEdgePainter(this.circle, this.color);
  final (Offset, double)? circle;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = circle;
    if (c == null) return;
    canvas.drawCircle(c.$1, c.$2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color);
  }

  @override
  bool shouldRepaint(_MoMiniEdgePainter old) => old.circle != circle || old.color != color;
}
