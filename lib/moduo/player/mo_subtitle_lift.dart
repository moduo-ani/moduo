import 'package:flutter/widgets.dart';
import 'package:nipaplay/player_abstraction/player_abstraction.dart';

/// 控制层出现时字幕上移（默认离底边 40，控制层出现时
/// 上移到 112）。控制层隐藏后回到原位；暂停时控制层
/// 常显，字幕也保持上移。
///
/// 两条路：
/// - **内核渲染**（内封字幕、内核加载的外挂 ASS）：mpv 的 `sub-pos`。libass 只挪
///   没有自己定位、贴底排的常规对白（`\pos`、`\move`、顶部和中间对齐的特效不受
///   影响），所以特效字幕不会被挪乱。底座原来设 `sub-pos` 的几处改成经过
///   [kernelSubPos]，这里记下「底座想要的位置」，上移量叠在它上面。
///   代价：底座默认 `sub-ass-override=no`（ASS 照字幕组做的样子显示），这时 mpv
///   不把 `sub-pos` 用在原生 ASS 上。所以上移期间、当前是内核渲染的 ASS 时，临时把
///   它切到 `yes`，同时把 `sub-scale` 临时设 1（`yes` 会让 ASS 跟着字号缩放；设 1
///   就还是字幕组定的大小），控制层隐藏后切回底座原来的值。`yes` 还会套用其余
///   `--sub-ass-*` 覆盖项，它们底座都是默认值，画面上只有位置变化。
/// - **应用叠层**（SRT / VTT 等由应用自己画的字幕）：[overlayLift]，叠层组件把贴底的
///   字幕块往上平移这么多逻辑像素。
///
/// 只挪贴底的字幕：位置（0 顶、100 底）小于 [bottomThreshold] 的不挪，用户拖到
/// 上面去的字幕不跟着动。
abstract final class MoSubtitleLift {
  /// 上移的距离：112 − 40。
  static const double controlsLiftPx = 72;

  /// 位置在这以下的字幕不挪（不是贴底的）。
  static const double bottomThreshold = 60;

  /// 应用叠层的字幕要往上平移的逻辑像素（控制层隐藏时是 0）。
  static final ValueNotifier<double> overlayLift = ValueNotifier<double>(0);

  static double _kernelLiftPercent = 0;
  static double? _lastBase;
  static Player? _player;

  /// 底座想设的 `sub-ass-override`、`sub-scale`（播放器初始化时是 `no`、1）。
  static String _baseOverride = 'no';
  static String _baseScale = '1.00';

  /// 当前是不是内核在渲染 ASS（内封 ASS 或内核加载的外挂 ASS）。
  static bool _kernelAss = false;

  /// 上移期间要不要临时打开 ASS 覆盖（见类说明的「代价」）。
  static bool get _forceAssOverride =>
      _kernelLiftPercent > 0 && _kernelAss && _baseOverride == 'no';

  /// 现在给内核的上移量（占视频高度的百分比）。测试用。
  @visibleForTesting
  static double get kernelLiftPercent => _kernelLiftPercent;

  /// 底座要设 `sub-pos` 时调：[base] 是它本来想设的值（0～150，100 是原位）。
  /// 返回真正写给内核的值（整数字符串，老版本 libmpv 只认整数）。
  static String kernelSubPos(double base, [Player? player]) {
    _lastBase = base;
    if (player != null) _player = player;
    return lifted(base, _kernelLiftPercent).round().clamp(0, 150).toString();
  }

  /// 底座要设 `sub-ass-override` 时调，返回真正写给内核的值。
  static String kernelOverride(String base) {
    _baseOverride = base;
    return _forceAssOverride ? 'yes' : base;
  }

  /// 底座要设 `sub-scale` 时调，返回真正写给内核的值。
  static String kernelScale(String base) {
    _baseScale = base;
    return _forceAssOverride ? '1.00' : base;
  }

  /// [base] 叠上 [liftPercent] 以后的位置；不是贴底的字幕原样返回。
  static double lifted(double base, double liftPercent) =>
      base >= bottomThreshold ? base - liftPercent : base;

  /// 叠层字幕块该往上平移多少：贴底的才挪。
  static double overlayOffsetFor(double position) =>
      position >= bottomThreshold ? overlayLift.value : 0;

  /// 播放层调：控制层显示状态或播放区尺寸变了。[videoHeight] 是视频画面在播放区
  /// 里的高度（`sub-pos` 按视频高度算百分比）。
  static void update({
    required bool controlsVisible,
    required double videoHeight,
    Player? player,
    bool kernelAss = false,
  }) {
    final liftPx = controlsVisible ? controlsLiftPx : 0.0;
    if (overlayLift.value != liftPx) overlayLift.value = liftPx;
    final percent = videoHeight > 0 ? liftPx / videoHeight * 100 : 0.0;
    final target = player ?? _player;
    final wasForced = _forceAssOverride;
    final changed = (percent - _kernelLiftPercent).abs() >= 0.5 ||
        (percent == 0 && _kernelLiftPercent != 0);
    _kernelLiftPercent = percent;
    _kernelAss = kernelAss;
    if (player != null) _player = player;
    final forced = _forceAssOverride;
    if (target == null || (!changed && wasForced == forced)) return;
    try {
      if (wasForced != forced) {
        target.setProperty('sub-ass-override', forced ? 'yes' : _baseOverride);
        target.setProperty('sub-scale', forced ? '1.00' : _baseScale);
      }
      target.setProperty('sub-pos', kernelSubPos(_lastBase ?? 100));
    } catch (e) {
      debugPrint('[MoSubtitleLift] 设置字幕位置失败: $e');
    }
  }

  /// 现在是不是临时打开了 ASS 覆盖。测试用。
  @visibleForTesting
  static bool get assOverrideForced => _forceAssOverride;

  /// 关闭视频或测试时清零。
  static void reset() {
    overlayLift.value = 0;
    _kernelLiftPercent = 0;
    _kernelAss = false;
    _baseOverride = 'no';
    _baseScale = '1.00';
    _lastBase = null;
    _player = null;
  }
}

/// 叠层字幕组件里包一层：按 [position]（0 顶、100 底）决定要不要随控制层上移。
class MoSubtitleLiftShift extends StatelessWidget {
  const MoSubtitleLiftShift({
    super.key,
    required this.position,
    required this.child,
  });

  final double position;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: MoSubtitleLift.overlayLift,
      child: child,
      builder: (context, _, child) {
        final dy = MoSubtitleLift.overlayOffsetFor(position);
        if (dy == 0) return child!;
        return Transform.translate(offset: Offset(0, -dy), child: child);
      },
    );
  }
}
