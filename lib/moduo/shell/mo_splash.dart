import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:window_manager/window_manager.dart';

/// 启动屏的开关和计时（12.25 方案 A）。
///
/// 启动屏前后有两份：主题还没读出来时单独的 MaterialApp 里一份，主界面上盖着的一份。
/// 「超过 1 秒才出细条」从第一份出现时算起，两份共用这里的计时，换的时候不重新数。
abstract final class MoSplashGate {
  /// 开机自动启动（带 `--autostart`，缩在托盘里）时不显示启动屏。
  static bool skip = false;

  /// 在 main() 里调：按启动参数决定要不要启动屏。
  static void configure(List<String> args) => skip = MoAutostart.launchedAtLogin(args);

  /// 超过这么久还没进主界面，才出细条。
  static const slowAfter = Duration(seconds: 1);

  /// 是不是已经慢了（出细条）。
  static final ValueNotifier<bool> slow = ValueNotifier<bool>(false);

  static Timer? _timer;
  static int _mounted = 0;

  static void _attach() {
    _mounted++;
    if (slow.value || _timer != null) return;
    _timer = Timer(slowAfter, () {
      _timer = null;
      slow.value = true;
    });
  }

  // 换份时新的一份先挂上、旧的后拆，计数不会落到 0；全拆了（进了主界面）才停计时。
  static void _detach() {
    _mounted--;
    if (_mounted > 0) return;
    _mounted = 0;
    _timer?.cancel();
    _timer = null;
  }

  @visibleForTesting
  static void debugReset() {
    _timer?.cancel();
    _timer = null;
    _mounted = 0;
    slow.value = false;
    skip = false;
  }
}

abstract final class MoSplashText {
  static const name = '摩多';
  static const loading = '正在启动';
}

/// 启动屏（12.25 方案 A）：空的外框，整个窗口正中品牌标 56 和「摩多」；
/// 右上角窗口按钮从第一帧就在，标题栏那一条能拖动窗口。超过 1 秒还没进主界面，名字下面出一条 96 × 2 的细条。
/// 不写版本号，不加别的装饰。颜色按传进来的 [brightness]，不看外面的主题：主题还没读出来时那一份也不会是白底。
class MoSplash extends StatefulWidget {
  const MoSplash({
    super.key,
    required this.brightness,
    this.isMaximized = false,
    this.windowControls = true,
    this.onMinimize,
    this.onMaximizeRestore,
    this.onClose,
    this.onStartDrag,
  });

  final Brightness brightness;
  final bool isMaximized;

  /// 标题栏那一条（窗口按钮、拖动）。只有桌面有。
  final bool windowControls;

  /// 窗口按钮和拖动；不传就直接调 window_manager。
  final VoidCallback? onMinimize;
  final VoidCallback? onMaximizeRestore;
  final VoidCallback? onClose;
  final VoidCallback? onStartDrag;

  @override
  State<MoSplash> createState() => _MoSplashState();
}

class _MoSplashState extends State<MoSplash> {
  bool? _maximized;

  @override
  void initState() {
    super.initState();
    if (!MoSplashGate.skip) MoSplashGate._attach();
    // 主题读出来以前那一份没人告诉它窗口是不是最大化的（「启动时最大化」），自己问一下，按钮的图标才对。
    if (widget.windowControls && widget.onMaximizeRestore == null) unawaited(_readMaximized());
  }

  @override
  void dispose() {
    if (!MoSplashGate.skip) MoSplashGate._detach();
    super.dispose();
  }

  Future<void> _readMaximized() async {
    try {
      final v = await windowManager.isMaximized();
      if (mounted) setState(() => _maximized = v);
    } catch (_) {
      // 没有窗口（测试、不是桌面）：照传进来的。
    }
  }

  Future<void> _toggleMaximize() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
      await _readMaximized();
    } catch (_) {}
  }

  void _run(Future<void> Function() f) => unawaited(f().catchError((Object _) {}));

  @override
  Widget build(BuildContext context) {
    final theme = MoTheme.build(widget.brightness);
    final c = MoColors.of(widget.brightness);
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    final titlebarHeight = MoSize.layout.titlebarHeight;
    final maximized = _maximized ?? widget.isMaximized;
    return Theme(
      data: theme,
      child: Material(
        key: const ValueKey('mo-splash'),
        color: c.surfaceFrame,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: titlebarHeight,
              child: !widget.windowControls ? null : Stack(children: [
                Positioned.fill(
                  child: MoWindowDragArea(
                    key: const ValueKey('mo-splash-drag'),
                    onStartDrag: () => widget.onStartDrag != null ? widget.onStartDrag!() : _run(windowManager.startDragging),
                    onDoubleClick: () => widget.onMaximizeRestore != null ? widget.onMaximizeRestore!() : _run(_toggleMaximize),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  child: MoWindowButtons(
                    isMaximized: maximized,
                    onMinimize: widget.onMinimize ?? () => _run(windowManager.minimize),
                    onMaximizeRestore: widget.onMaximizeRestore ?? () => _run(_toggleMaximize),
                    onClose: widget.onClose ?? () => _run(windowManager.close),
                    minimizeLabel: l10n?.moduoWindowMinimize ?? '最小化',
                    maximizeLabel: l10n?.moduoWindowMaximize ?? '最大化',
                    restoreLabel: l10n?.moduoWindowRestore ?? '还原',
                    closeLabel: l10n?.moduoWindowClose ?? '关闭',
                  ),
                ),
              ]),
            ),
            // 开机自动启动：只留外框（窗口这时藏在托盘里，从托盘打开时多半已经进了主界面）。
            if (!MoSplashGate.skip)
              Expanded(
                // 底下垫一条标题栏的高度，整组落在整个窗口的正中（照稿子）。
                child: Padding(
                  padding: EdgeInsets.only(bottom: titlebarHeight),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset(
                        'assets/images/logo512.png',
                        key: const ValueKey('mo-splash-mark'),
                        width: 56,
                        height: 56,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: MoSpace.s6),
                      Text(
                        MoSplashText.name,
                        style: MoText.titleLg.copyWith(
                          color: c.textPrimary,
                          letterSpacing: 2,
                          fontFamily: MoFont.family,
                          fontFamilyFallback: MoFont.fallback,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      // 细条的位置一直留着（没出来时看不见），出来时品牌标和名字不挪。
                      const SizedBox(height: MoSpace.s6 + MoSpace.s4),
                      ValueListenableBuilder<bool>(
                        valueListenable: MoSplashGate.slow,
                        builder: (context, slow, _) =>
                            slow ? const _MoSplashBar() : const SizedBox(width: _MoSplashBar.width, height: _MoSplashBar.height),
                      ),
                    ]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 96 × 2 的细条：底是 `border.subtle`，上面一小段 `accent.default` 来回走。系统关了动画时那一段停在正中。
class _MoSplashBar extends StatefulWidget {
  const _MoSplashBar();

  static const double width = 96;
  static const double height = 2;
  static const double segment = 0.28;

  @override
  State<_MoSplashBar> createState() => _MoSplashBarState();
}

class _MoSplashBarState extends State<_MoSplashBar> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Animation<double> _t = CurvedAnimation(parent: _ctl, curve: Curves.easeInOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _ctl.stop();
      _ctl.value = 0.5;
    } else if (!_ctl.isAnimating) {
      _ctl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    const w = _MoSplashBar.width;
    const seg = w * _MoSplashBar.segment;
    return Semantics(
      label: MoSplashText.loading,
      child: SizedBox(
        key: const ValueKey('mo-splash-bar'),
        width: w,
        height: _MoSplashBar.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(1),
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: c.borderSubtle)),
            AnimatedBuilder(
              animation: _t,
              builder: (context, _) => Positioned(
                left: (w - seg) * _t.value,
                top: 0,
                bottom: 0,
                width: seg,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.accentDefault, borderRadius: BorderRadius.circular(1)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
