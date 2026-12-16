import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/player/mo_uosc.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/player/mo_playback_stats.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_lift.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_menus.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_panels.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';

/// 摩多的播放层。
///
/// 只用在 Windows 桌面的摩多外框里（`MoPlayerLayerScope` 存在时）；其他平台、
/// 大屏幕模式、画中画仍用底座的播放控件。画面、弹幕、字幕和点击手势仍是底座的
/// `VideoPlayerWidget`，这一层叠在它上面：控制条、菜单、面板、浮件。顶部标题条
/// （返回、标题、置顶、窗口按钮）在外框里画（`MoShellFrame`），盖在这一层上面。
///
/// 叠放顺序：视频 < 弹幕 < 字幕（都在底座的 `VideoPlayerWidget`
/// 里）< 控制层和右上角按钮组 < 菜单和面板。
class MoPlayerOverlay extends StatefulWidget {
  const MoPlayerOverlay({super.key, this.controller, this.model});

  /// 测试用：传入自己的控制器。
  final MoPlayerUiController? controller;

  /// 测试用：传入假的播放状态。不传时用上层 `Provider` 里的 `VideoPlayerState`。
  final MoPlayerModel? model;

  @override
  State<MoPlayerOverlay> createState() => MoPlayerOverlayState();
}

class MoPlayerOverlayState extends State<MoPlayerOverlay>
    implements MoPlayerUiHandle {
  late final MoPlayerUiController _controller =
      widget.controller ?? MoPlayerUiController();
  MoPlayerModel? _videoState;
  bool _attached = false;
  bool _lastHold = false;
  Timer? _hideTimer;
  bool _speedBoostOsdShown = false;

  MoPlayerUiController get controller => _controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    MoPlayerUiBridge.topBarHovered.addListener(_onControllerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _videoState ??=
        widget.model ?? MoVideoPlayerModel(context.read<VideoPlayerState>());
    // 原生视频：控制条藏着、没有东西逐帧动时 Flutter 一帧不画，mpv 换 display-resample（MoNativeVideo）。
    if (widget.model == null) MoNativeVideo.bind(context.read<VideoPlayerState>());
    final scope = MoPlayerLayerScope.maybeOf(context);
    final active = scope?.playerLayerActive ?? false;
    if (active && !_attached) {
      MoPlayerUiBridge.attach(this);
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _attached = true;
    } else if (!active && _attached) {
      MoPlayerUiBridge.detach(this);
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
      MoPlayerUiBridge.toastBottom.value = null;
      _attached = false;
      // 标题条在离开播放层时被拆掉，收不到鼠标离开的事件。
      MoPlayerUiBridge.topBarHovered.value = false;
      // 离开播放层时把开着的菜单和面板关掉，回来时是干净的。
      _controller.close();
    }
  }

  @override
  void dispose() {
    if (_attached) {
      MoPlayerUiBridge.detach(this);
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
      MoPlayerUiBridge.toastBottom.value = null;
    }
    _hideTimer?.cancel();
    _controller.removeListener(_onControllerChanged);
    MoPlayerUiBridge.topBarHovered.removeListener(_onControllerChanged);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() => _reevaluateHold();

  /// 按任意键时控制层出现，2.5 秒后淡出。
  /// 只看不拦：按键照常交给快捷键服务。
  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final vs = _videoState;
    if (vs == null || !vs.hasVideo) return false;
    if (!vs.showControls) vs.setShowControls(true);
    _hideTimer?.cancel();
    if (!holdsControls) {
      _hideTimer = Timer(MoMotion.controlsHideDelay, () {
        final state = _videoState;
        if (!mounted || state == null || holdsControls) return;
        if (state.hasVideo && state.showControls) state.setShowControls(false);
      });
    }
    return false;
  }

  // ------------------------------------------------------- MoPlayerUiHandle

  @override
  bool get holdsControls {
    final vs = _videoState;
    return _controller.hasPopup ||
        _controller.pointerOverControls ||
        MoPlayerUiBridge.topBarHovered.value ||
        (vs != null && vs.status == PlayerStatus.paused);
  }

  /// 不再需要保持显示时（关了菜单、继续播放、鼠标离开控制条），2.5 秒后淡出。
  void _reevaluateHold() {
    final hold = holdsControls;
    if (hold == _lastHold) return;
    _lastHold = hold;
    _hideTimer?.cancel();
    if (hold) {
      final vs = _videoState;
      if (vs != null && vs.hasVideo && !vs.showControls) {
        vs.setShowControls(true);
      }
      return;
    }
    _hideTimer = Timer(MoMotion.controlsHideDelay, () {
      final vs = _videoState;
      if (!mounted || vs == null || holdsControls) return;
      if (vs.hasVideo && vs.showControls) vs.setShowControls(false);
    });
  }

  @override
  bool handleEscape() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null && focused.widget is EditableText) return false;
    // 播放层上面盖着对话框（关窗询问、选文件、出错……）：Esc 只关对话框，不能传到「返回」。
    // 热键服务把 Esc 吃掉了，对话框自己收不到，这里替它关（点框外能关的才关）。
    final above = _dialogAbove();
    if (above != null) {
      if (above.barrierDismissible) unawaited(Navigator.of(above.subtreeContext ?? context).maybePop());
      return true;
    }
    if (_controller.hasPopup) {
      _controller.close();
      return true;
    }
    final vs = _videoState;
    // 切进全屏的动画中途按的 Esc 也是「退出全屏」，不是离开播放层。
    if (vs != null && (vs.isFullscreen || vs.moFullscreenOrEntering)) {
      unawaited(vs.moExitFullscreen());
      return true;
    }
    final leave = MoPlayerLayerScope.maybeOf(context)?.onLeave;
    if (leave == null) return false;
    leave();
    return true;
  }

  /// 盖在播放层上面的弹出页（对话框、菜单）：先看根导航器最上面的，再看播放层自己所在的导航器。没有时 null。
  ModalRoute<dynamic>? _dialogAbove() {
    for (final nav in {Navigator.maybeOf(context, rootNavigator: true), Navigator.maybeOf(context)}) {
      if (nav == null) continue;
      Route<dynamic>? top;
      nav.popUntil((r) {
        top = r;
        return true;
      });
      final t = top;
      if (t is PopupRoute && t.isActive) return t;
    }
    return null;
  }

  @override
  void toggleEpisodePanel() => _controller.toggle(MoPlayerPopup.episodes);

  @override
  void toggleSettingsPanel() => _controller.toggle(MoPlayerPopup.settings);

  @override
  void showOsd(MoOsdEvent event) {
    if (mounted) _controller.showOsd(event);
  }

  @override
  void handlePlaylistFinished() {
    if (!mounted) return;
    MoPlayerLayerScope.maybeOf(context)?.onCloseVideo?.call();
  }

  @override
  void openContextMenu(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    final local =
        box == null ? globalPosition : box.globalToLocal(globalPosition);
    _controller.openContextMenu(local);
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Theme(
        data: moPlayerLayerTheme(),
        child: MoPlayerUiScope(
          controller: _controller,
          child: ListenableBuilder(
            listenable: _videoState!,
            builder: (context, _) {
              final vs = _videoState!;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  _reevaluateHold();
                  _syncSpeedBoostOsd(vs);
                  if (_attached) moSyncToastBottom(_controller, vs.showControls);
                  _syncSubtitleLift(vs);
                }
              });
              if (!vs.hasVideo) return const SizedBox.shrink();
              // 播放层的按钮不接键盘焦点：方向键、空格、Enter 都是播放快捷键，
              // 按钮能拿焦点的话，方向键会把焦点挪到按钮上，下一下空格就既
              // 暂停又「按」了那个按钮（实测：空格触发了「下一集」）。菜单和
              // 面板用鼠标点，键盘直接用快捷键。
              return ExcludeFocus(child: MoPlayerLayerBody(videoState: vs));
            },
          ),
        ),
      ),
    );
  }

  /// 控制层出现时字幕上移、隐藏后回到原位（见 mo_subtitle_lift.dart）。
  void _syncSubtitleLift(MoPlayerModel vs) {
    // mpv 接管、界面是 uosc 时：控件在 mpv 那侧，显没显示由 uosc 告诉摩多（MoUosc.followControls）。这里的控制层
    // 被盖在 mpv 下面，它自己的显隐和画面上的不一样，再按它调字幕位置会和那边来回抢
    if (vs is MoVideoPlayerModel && MoUosc.enabled && MoNativeVideo.ownsWindow(vs.state)) return;
    final area = context.size;
    if (area == null || area.isEmpty) return;
    final visible = vs.hasVideo && vs.showControls;
    if (vs is MoVideoPlayerModel) {
      final state = vs.state;
      MoSubtitleLift.update(
        controlsVisible: visible,
        videoHeight: moVideoHeightIn(area, state.aspectRatio),
        player: state.player,
        kernelAss: _kernelAssActive(state),
      );
    } else {
      MoSubtitleLift.update(controlsVisible: visible, videoHeight: area.height);
    }
  }

  /// 当前是不是内核在渲染 ASS：内核加载的外挂 ASS，或选中的内封轨是 ASS / SSA。
  static bool _kernelAssActive(VideoPlayerState state) {
    try {
      if (state.isKernelRenderedExternalAssActive) return true;
      final tracks = state.player.mediaInfo.subtitle ?? const [];
      for (final i in state.player.activeSubtitleTracks) {
        if (i < 0 || i >= tracks.length) continue;
        final meta = tracks[i].metadata;
        final codec =
            (meta['codec'] ?? meta['codec_name'] ?? '').toString().toLowerCase();
        if (codec.contains('ass') || codec.contains('ssa')) return true;
      }
    } catch (_) {}
    return false;
  }

  /// 长按 → 临时倍速时，OSD 一直显示当前倍速，松开后消失。
  void _syncSpeedBoostOsd(MoPlayerModel vs) {
    if (vs.isSpeedBoostActive) {
      _controller.showOsd(MoOsdEvent.speed(vs.speedBoostRate));
      _speedBoostOsdShown = true;
    } else if (_speedBoostOsdShown) {
      _speedBoostOsdShown = false;
      _controller.showOsd(MoOsdEvent.speed(vs.playbackRate));
    }
  }
}

/// 播放层本体：只接收播放状态，方便测试。
class MoPlayerLayerBody extends StatelessWidget {
  const MoPlayerLayerBody({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.of(context);
    final vs = videoState;
    final show = vs.showControls;
    final popup = ui.popup;
    // 开着任何菜单或面板时，点外面只关它，不传给视频，也不算双击全屏的第一下。
    final barrier = popup != MoPlayerPopup.none;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        const player = MoSize.player;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // 上下两段渐变压暗，保证控件在任何画面上可读。
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 120,
              child: _MoFade(
                visible: show,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [MoPlayerColors.scrimTop, Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 220,
              child: _MoFade(
                visible: show,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          MoPlayerColors.scrimBottom,
                          Color(0x00000000)
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // 点菜单外关闭菜单；这一层在控制条下面，直接点别的按钮就是换菜单。
            if (barrier)
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('mo-player-barrier'),
                  behavior: HitTestBehavior.opaque,
                  onTap: ui.close,
                  onSecondaryTap: ui.close,
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: player.controlBarHeight,
              child: _MoFade(
                visible: show,
                child: _MoHoverRegion(
                  child: MoPlayerBottomBar(
                    videoState: vs,
                    compact: size.width < MoSize.layout.breakpointCompact,
                  ),
                ),
              ),
            ),
            Positioned(
              top: player.topBarHeight + MoSpace.s6,
              left: MoSpace.s8,
              child: const IgnorePointer(child: MoPlayerOsd()),
            ),
            // 播放统计（I 键）：在左上角提示的下面。
            Positioned(
              top: player.topBarHeight + MoSpace.s6 + 52,
              left: MoSpace.s8,
              child: const MoPlaybackStatsView(),
            ),
            // 浮件不跟控制层走：控制层显示时在控制条上方 16，
            // 隐藏时落到离底边 24。
            AnimatedPositioned(
              duration: MoMotion.controlsFade,
              curve: MoMotion.standard,
              right: player.controlBarPaddingX,
              bottom: moFloatsBottom(showControls: show),
              child: KeyedSubtree(
                key: ui.floatsKey,
                child: MoPlayerFloats(videoState: vs),
              ),
            ),
            if (popup == MoPlayerPopup.subtitles ||
                popup == MoPlayerPopup.audio ||
                popup == MoPlayerPopup.speed ||
                popup == MoPlayerPopup.screenshot)
              _menuPositioned(context, ui, size, vs),
            if (popup == MoPlayerPopup.episodes ||
                popup == MoPlayerPopup.settings)
              Positioned(
                top: player.topBarHeight + MoSpace.s4,
                right: MoSpace.s6,
                bottom: player.controlBarHeight + MoSpace.s4,
                width: math.min(player.sidePanelWidth, size.width - 32),
                child: _MoHoverRegion(
                  child: popup == MoPlayerPopup.episodes
                      ? MoEpisodesPanel(videoState: vs)
                      : MoSettingsPanel(
                          videoState: vs,
                          compact:
                              size.width < MoSize.layout.breakpointCompact,
                        ),
                ),
              ),
            if (popup == MoPlayerPopup.contextMenu &&
                ui.contextMenuAt != null)
              MoContextMenuPositioned(
                at: ui.contextMenuAt!,
                area: size,
                videoState: vs,
              ),
          ],
        );
      },
    );
  }

  Widget _menuPositioned(
    BuildContext context,
    MoPlayerUiController ui,
    Size size,
    MoPlayerModel vs,
  ) {
    final popup = ui.popup;
    final width = switch (popup) {
      MoPlayerPopup.subtitles => 320.0,
      MoPlayerPopup.screenshot => 240.0,
      _ => MoSize.player.menuWidth,
    };
    // 从对应按钮上方弹出：菜单中线对准按钮中线，左右不出画面。
    final anchorKey = ui.anchors[popup] ?? ui.anchors[MoPlayerPopup.settings]!;
    double centerX = size.width - 104;
    final anchorBox =
        anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final selfBox = context.findRenderObject() as RenderBox?;
    if (anchorBox != null &&
        anchorBox.hasSize &&
        selfBox != null &&
        selfBox.hasSize) {
      final topLeft =
          anchorBox.localToGlobal(Offset.zero, ancestor: selfBox);
      centerX = topLeft.dx + anchorBox.size.width / 2;
    }
    final left = (centerX - width / 2)
        .clamp(MoSpace.s6, math.max(MoSpace.s6, size.width - width - MoSpace.s6))
        .toDouble();
    final bottom = MoSize.player.controlBarHeight + MoSpace.s2;
    final maxHeight = math.max(120.0, size.height - bottom - 56);
    final Widget menu = switch (popup) {
      MoPlayerPopup.subtitles => MoSubtitleMenu(videoState: vs),
      MoPlayerPopup.audio => MoAudioMenu(videoState: vs),
      MoPlayerPopup.screenshot => MoScreenshotMenu(
          videoState: vs,
          onShot: (withSubs) async {
            await vs.setScreenshotIncludesSubtitles(withSubs);
            ui.close();
            if (context.mounted) moTakeScreenshot(context, vs);
          },
        ),
      _ => MoSpeedMenu(videoState: vs),
    };
    return Positioned(
      left: left,
      bottom: bottom,
      width: width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: _MoHoverRegion(child: menu),
      ),
    );
  }
}

/// 右下角浮件离窗口底边多远：控制层显示时在控制条上方 16，隐藏时 24。
double moFloatsBottom({required bool showControls}) => showControls
    ? MoSize.player.controlBarHeight + MoSpace.s6
    : MoSpace.s8;

/// 播放层里的提示条叠在浮件上面（间距 8），没有浮件时和浮件同一个位置；
/// 永远不盖住控制条。
double moToastBottom({required bool showControls, required double floatsHeight}) {
  final base = moFloatsBottom(showControls: showControls);
  return floatsHeight > 0 ? base + floatsHeight + MoSpace.s4 : base;
}

/// 量一下浮件有多高，更新提示条的位置。
void moSyncToastBottom(MoPlayerUiController ui, bool showControls) {
  final size = ui.floatsKey.currentContext?.size;
  final bottom = moToastBottom(
    showControls: showControls,
    floatsHeight: size?.height ?? 0,
  );
  if (MoPlayerUiBridge.toastBottom.value != bottom) {
    MoPlayerUiBridge.toastBottom.value = bottom;
  }
}

/// 跟着控制层一起淡入淡出；隐藏时不接收点击。
class _MoFade extends StatelessWidget {
  const _MoFade({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: MoMotion.controlsFade,
        curve: MoMotion.standard,
        child: child,
      ),
    );
  }
}

/// 鼠标停在控制条、菜单、面板上时控制层不隐藏。
class _MoHoverRegion extends StatefulWidget {
  const _MoHoverRegion({required this.child});

  final Widget child;

  @override
  State<_MoHoverRegion> createState() => _MoHoverRegionState();
}

class _MoHoverRegionState extends State<_MoHoverRegion> {
  bool _inside = false;
  MoPlayerUiController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = MoPlayerUiScope.read(context);
  }

  @override
  void dispose() {
    if (_inside) {
      final c = _controller;
      // 在下一帧再改，不在卸载过程中通知监听者。
      WidgetsBinding.instance.addPostFrameCallback((_) => c?.hoverExit());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 控制条、菜单、面板里的点击、双击、右键、拖动、滚轮都停在这里，不传给后面的视频（点一下暂停、双击全屏、
    // 横向拖动快进、滚轮音量）。`MouseRegion(opaque: false)` 的命中测试永远报「没命中」（Flutter 的
    // RenderMouseRegion.hitTest 是 `super.hitTest(...) && opaque`），点面板空白处会穿到后面的视频上；
    // 外面这层 Listener 对命中不透明，把它挡住。
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: _region(),
    );
  }

  Widget _region() {
    return MouseRegion(
      opaque: false,
      onEnter: (_) {
        if (_inside) return;
        _inside = true;
        _controller?.hoverEnter();
      },
      onExit: (_) {
        if (!_inside) return;
        _inside = false;
        _controller?.hoverExit();
      },
      child: widget.child,
    );
  }
}

// ======================================================================
// 底部控制条
// ======================================================================

/// 底部控制条：进度条一行、按钮一行。
class MoPlayerBottomBar extends StatelessWidget {
  const MoPlayerBottomBar({
    super.key,
    required this.videoState,
    this.compact = false,
  });

  final MoPlayerModel videoState;

  /// 窗口小于 1100 时，截图和音轨收进播放设置面板。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.of(context);
    final vs = videoState;
    final playing = vs.status == PlayerStatus.playing;
    final rate = vs.playbackRate;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MoSize.player.controlBarPaddingX,
        0,
        MoSize.player.controlBarPaddingX,
        MoSpace.s4,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          MoSeekBar(videoState: vs),
          SizedBox(
            height: 56,
            child: Row(
              children: [
                MoPButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: moTooltip(MoPlayerText.previous, 'previous_episode'),
                  onTap: vs.canPlayPreviousEpisode
                      ? () => unawaited(vs.playPreviousEpisode())
                      : null,
                ),
                const SizedBox(width: MoSpace.s2),
                MoPButton(
                  key: const ValueKey('mo-play-pause'),
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  tooltip: moTooltip(
                      playing ? MoPlayerText.pause : MoPlayerText.play,
                      'play_pause'),
                  size: MoPButtonSize.play,
                  onTap: vs.togglePlayPause,
                ),
                const SizedBox(width: MoSpace.s2),
                MoPButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: moTooltip(MoPlayerText.next, 'next_episode'),
                  onTap: vs.canPlayNextEpisode
                      ? () => unawaited(vs.playNextEpisode())
                      : null,
                ),
                const SizedBox(width: MoSpace.s2),
                // 关闭视频：和圆形小窗右键的「关闭该视频」一样，关掉以后照遮罩动画回到进来之前的页面。
                MoPButton(
                  key: const ValueKey('mo-close-video'),
                  icon: Icons.stop_rounded,
                  tooltip: MoMiniText.closeVideo,
                  onTap: () => MoPlayerLayerScope.maybeOf(context)?.onCloseVideo?.call(),
                ),
                const SizedBox(width: MoSpace.s2),
                _MoVolume(videoState: vs),
                const SizedBox(width: MoSpace.s5),
                _MoTimeLabel(videoState: vs),
                const Expanded(child: SizedBox.shrink()),
                // 中段留空：摩多不发送弹幕，没有发送框。
                // 弹幕开关在右边这组按钮的最左边。
                if (ModuoServices.danmakuToggleEnabled) ...[
                  MoPButton(
                    key: const ValueKey('mo-danmaku-toggle'),
                    icon: vs.danmakuVisible
                        ? Icons.chat_bubble_outline_rounded
                        : Icons.comments_disabled_outlined,
                    // 提示写动作，一直能点。
                    tooltip: moTooltip(
                        vs.danmakuVisible
                            ? MoPlayerText.hideDanmaku
                            : MoPlayerText.showDanmaku,
                        'toggle_danmaku'),
                    onTap: () => unawaited(vs.moToggleDanmaku()),
                  ),
                  const SizedBox(width: MoSpace.s2),
                ],
                KeyedSubtree(
                  key: ui.anchors[MoPlayerPopup.subtitles],
                  child: MoPButton(
                    icon: Icons.subtitles_outlined,
                    tooltip: _subtitleTooltip(),
                    expanded: ui.isOpen(MoPlayerPopup.subtitles),
                    onTap: () => ui.toggle(MoPlayerPopup.subtitles),
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: MoSpace.s2),
                  KeyedSubtree(
                    key: ui.anchors[MoPlayerPopup.audio],
                    child: MoPButton(
                      icon: Icons.graphic_eq_rounded,
                      tooltip: _audioTooltip(),
                      expanded: ui.isOpen(MoPlayerPopup.audio),
                      onTap: () => ui.toggle(MoPlayerPopup.audio),
                    ),
                  ),
                ],
                const SizedBox(width: MoSpace.s2),
                KeyedSubtree(
                  key: ui.anchors[MoPlayerPopup.speed],
                  child: MoPButton(
                    label: moFormatRate(rate),
                    tooltip: MoPlayerText.speed,
                    labelColor: (rate - 1.0).abs() < 0.001
                        ? null
                        : MoPlayerColors.accentText,
                    expanded: ui.isOpen(MoPlayerPopup.speed),
                    onTap: () => ui.toggle(MoPlayerPopup.speed),
                  ),
                ),
                const SizedBox(width: MoSpace.s2),
                KeyedSubtree(
                  key: ui.anchors[MoPlayerPopup.episodes],
                  child: MoPButton(
                    icon: Icons.playlist_play_rounded,
                    tooltip: moTooltip(MoPlayerText.episodes, 'toggle_episode_panel'),
                    expanded: ui.isOpen(MoPlayerPopup.episodes),
                    onTap: moHasEpisodeList(vs)
                        ? () => ui.toggle(MoPlayerPopup.episodes)
                        : null,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: MoSpace.s2),
                  _MoScreenshotButtons(videoState: vs),
                ],
                const SizedBox(width: MoSpace.s2),
                KeyedSubtree(
                  key: ui.anchors[MoPlayerPopup.settings],
                  child: MoPButton(
                    icon: Icons.tune_rounded,
                    tooltip: moTooltip(MoPlayerText.settings, 'toggle_settings_panel'),
                    expanded: ui.isOpen(MoPlayerPopup.settings),
                    onTap: () => ui.toggle(MoPlayerPopup.settings),
                  ),
                ),
                const SizedBox(width: MoSpace.s2),
                MoPButton(
                  icon: vs.isFullscreen
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  tooltip: moTooltip(
                      vs.isFullscreen
                          ? MoPlayerText.exitFullscreen
                          : MoPlayerText.fullscreen,
                      'fullscreen'),
                  onTap: () => unawaited(vs.toggleFullscreen()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _subtitleTooltip() {
    final cycle = moShortcutOf('cycle_subtitle_track');
    final toggle = moShortcutOf('toggle_subtitles');
    final parts = <String>[
      if (cycle != null) MoPlayerText.keyToSwitch(cycle),
      if (toggle != null) MoPlayerText.keyToToggle(toggle),
    ];
    return parts.isEmpty
        ? MoPlayerText.subtitles
        : '${MoPlayerText.subtitles}  ${parts.join(' · ')}';
  }

  static String _audioTooltip() {
    final cycle = moShortcutOf('cycle_audio_track');
    return cycle == null
        ? MoPlayerText.audio
        : '${MoPlayerText.audio}  ${MoPlayerText.keyToSwitch(cycle)}';
  }
}

/// 截图键加右边贴着的 18 宽小箭头。点截图键用上次选的方式截一张；点小箭头或
/// 在截图键上点右键开「截图选项」菜单。
class _MoScreenshotButtons extends StatelessWidget {
  const _MoScreenshotButtons({required this.videoState});

  final MoPlayerModel videoState;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.of(context);
    final vs = videoState;
    final open = ui.isOpen(MoPlayerPopup.screenshot);
    return KeyedSubtree(
      key: ui.anchors[MoPlayerPopup.screenshot],
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onSecondaryTap: () => ui.toggle(MoPlayerPopup.screenshot),
          child: MoPButton(
            key: const ValueKey('mo-screenshot'),
            icon: Icons.photo_camera_outlined,
            tooltip: moTooltip(
                MoPlayerText.screenshotTip(vs.screenshotSubtitlesSupported && vs.screenshotIncludesSubtitles),
                'screenshot'),
            onTap: () => moTakeScreenshot(context, vs),
          ),
        ),
        MoPressable(
          key: const ValueKey('mo-screenshot-options'),
          onTap: () => ui.toggle(MoPlayerPopup.screenshot),
          tooltip: MoPlayerText.screenshotOptions,
          semanticLabel: MoPlayerText.screenshotOptions,
          selected: open,
          focusRadius: MoRadius.md,
          focusColor: MoPlayerColors.accent,
          builder: (context, state) => AnimatedContainer(
            duration: MoMotion.instant,
            curve: MoMotion.standard,
            width: 18,
            height: MoSize.player.buttonSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: state.pressed
                  ? MoPlayerColors.pressed
                  : state.hovered
                      ? MoPlayerColors.hover
                      : open
                          ? MoPlayerColors.selected
                          : Colors.transparent,
              borderRadius: BorderRadius.circular(MoRadius.sm),
            ),
            child: const Icon(Icons.arrow_drop_up_rounded, size: 18, color: MoPlayerColors.text),
          ),
        ),
      ]),
    );
  }
}

/// 有没有选集可看：底座只要有当前视频（或识别出了番剧）就能列出同一部番或
/// 同一个文件夹里的视频（`PlaylistMenu` 的判断）。
bool moHasEpisodeList(MoPlayerModel vs) =>
    vs.currentVideoPath != null || vs.animeId != null;

/// 截图（和快捷键 `Ctrl S` 一样），结果用提示条告诉用户。
void moTakeScreenshot(BuildContext context, MoPlayerModel vs) {
  unawaited(vs.captureScreenshot().then((path) {
    if (!context.mounted) return;
    moShowScreenshotResult(context, path);
  }));
}

/// 截图的结果：「截图已保存」加「打开文件夹」，完整路径放悬停提示（整条路径折成三行还会截断）。
/// [original] 是原画截图。快捷键（`hotkey_service.dart`）也走这里。
void moShowScreenshotResult(BuildContext context, String? path, {bool original = false}) {
  if (path == null) {
    BlurSnackBar.show(context, original ? MoPlayerText.originalScreenshotFailed : MoPlayerText.screenshotFailed);
    return;
  }
  BlurSnackBar.show(
    context,
    original ? MoPlayerText.originalScreenshotSavedShort : MoPlayerText.screenshotSavedShort,
    tooltip: path,
    actionText: MoPlayerText.openFolder,
    onAction: () => unawaited(_moRevealFile(path)),
  );
}

Future<void> _moRevealFile(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', ['/select,${path.replaceAll('/', r'\')}']);
    } else if (Platform.isMacOS) {
      await Process.start('open', ['-R', path]);
    } else {
      await Process.start('xdg-open', [File(path).parent.path]);
    }
  } catch (e) {
    debugPrint('[MoPlayer] 打开截图文件夹失败: $e');
  }
}

class _MoTimeLabel extends StatelessWidget {
  const _MoTimeLabel({required this.videoState});

  final MoPlayerModel videoState;

  @override
  Widget build(BuildContext context) {
    final style = MoText.num(MoText.bodySm);
    return ValueListenableBuilder<double>(
      valueListenable: videoState.playbackTimeMs,
      builder: (context, ms, _) {
        final position = videoState.duration > Duration.zero
            ? Duration(milliseconds: ms.round())
            : videoState.position;
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: moFormatClock(position),
                style: style.copyWith(color: MoPlayerColors.text),
              ),
              TextSpan(
                text: ' / ${moFormatClock(videoState.duration)}',
                style: style.copyWith(color: MoPlayerColors.textSecondary),
              ),
            ],
          ),
          maxLines: 1,
          softWrap: false,
        );
      },
    );
  }
}

/// 音量：静音按钮加 88 宽的滑杆。
class _MoVolume extends StatelessWidget {
  const _MoVolume({required this.videoState});

  final MoPlayerModel videoState;

  void _setVolume(double target) => videoState.setVolume(target);

  @override
  Widget build(BuildContext context) {
    final level = videoState.currentSystemVolume.clamp(0.0, 1.0);
    return ValueListenableBuilder<bool>(
      valueListenable: MoPlayerUiBridge.muted,
      builder: (context, muted, _) {
        final icon = muted || level <= 0
            ? Icons.volume_off_rounded
            : level < 0.5
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoPButton(
              icon: icon,
              tooltip: moTooltip(
                  muted ? MoPlayerText.unmute : MoPlayerText.mute,
                  'toggle_mute'),
              onTap: () => unawaited(videoState.moToggleMute()),
            ),
            const SizedBox(width: MoSpace.s2),
            SizedBox(
              width: MoSize.player.volumeSliderWidth,
              child: MoPSlider(
                value: muted ? 0 : level,
                semanticLabel: MoPlayerText.volume,
                onChanged: _setVolume,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ======================================================================
// 进度条
// ======================================================================

/// 进度条：轨道 4 高，鼠标移上来变 6 并出现 14 的
/// 白色滑块；三层：轨道、已缓冲、已播放（青色）；片头片尾的边界和章节是 2px 的
/// 深色小缺口；悬停时上方显示时间和所在段落。拖动时画面跟着跳，松手才是最终位置。
class MoSeekBar extends StatefulWidget {
  const MoSeekBar({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  State<MoSeekBar> createState() => _MoSeekBarState();
}

class _MoSeekBarState extends State<MoSeekBar> {
  double? _hoverX;
  double? _dragFraction;
  DateTime _lastDragSeek = DateTime.fromMillisecondsSinceEpoch(0);
  String? _previewPath;
  int? _previewBucket;

  MoPlayerModel get _vs => widget.videoState;

  Duration _timeAt(double fraction) => Duration(
      milliseconds: (_vs.duration.inMilliseconds * fraction.clamp(0.0, 1.0))
          .round());

  void _seekFraction(double fraction, {bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastDragSeek).inMilliseconds < 100) return;
    _lastDragSeek = now;
    _vs.seekTo(_timeAt(fraction));
  }

  void _updatePreview(double fraction) {
    if (!_vs.isTimelinePreviewAvailable) return;
    final time = _timeAt(fraction);
    final bucket = _vs.getTimelinePreviewBucket(time);
    if (bucket == null || bucket == _previewBucket) return;
    _previewBucket = bucket;
    unawaited(_vs.getTimelinePreview(time).then((path) {
      if (!mounted || _previewBucket != bucket) return;
      setState(() => _previewPath = path);
    }));
  }

  /// 鼠标所在位置属于哪一段：片头、片尾、正片；有章节时用章节名。
  String _segmentLabel(Duration time) {
    for (final segment in _vs.moSkipSegments) {
      if (time >= segment.start && time < segment.end) {
        return segment.kind == SkipSegmentKind.ending
            ? MoPlayerText.segmentEnding
            : MoPlayerText.segmentOpening;
      }
    }
    final chapters = _vs.chapters;
    if (chapters.isNotEmpty) {
      String? title;
      for (final chapter in chapters) {
        if (chapter.startMs <= time.inMilliseconds) title = chapter.title;
      }
      if (title != null && title.trim().isNotEmpty) return title.trim();
    }
    return MoPlayerText.segmentMain;
  }

  List<double> _marks() {
    final total = _vs.duration.inMilliseconds;
    if (total <= 0) return const <double>[];
    final marks = <double>[];
    if (_vs.chapterMarkersEnabled) {
      for (final chapter in _vs.chapters) {
        if (chapter.startMs > 0) marks.add(chapter.startMs / total);
      }
    }
    for (final segment in _vs.moSkipSegments) {
      marks
        ..add(segment.start.inMilliseconds / total)
        ..add(segment.end.inMilliseconds / total);
    }
    return marks.where((m) => m > 0 && m < 1).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final hit = MoSize.player.seekHitHeight;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double fractionAt(double dx) =>
            width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);
        final hovering = _hoverX != null || _dragFraction != null;
        final hoverFraction = _dragFraction ??
            (_hoverX == null ? null : fractionAt(_hoverX!));
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) {
            setState(() => _hoverX = e.localPosition.dx);
            _updatePreview(fractionAt(e.localPosition.dx));
          },
          onExit: (_) => setState(() {
            _hoverX = null;
            _previewPath = null;
            _previewBucket = null;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _seekFraction(fractionAt(d.localPosition.dx),
                force: true),
            onHorizontalDragStart: (d) {
              setState(() => _dragFraction = fractionAt(d.localPosition.dx));
              _seekFraction(_dragFraction!);
            },
            onHorizontalDragUpdate: (d) {
              setState(() => _dragFraction = fractionAt(d.localPosition.dx));
              _seekFraction(_dragFraction!);
            },
            onHorizontalDragEnd: (_) {
              final f = _dragFraction;
              setState(() => _dragFraction = null);
              if (f != null) _seekFraction(f, force: true);
            },
            child: SizedBox(
              height: hit,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _vs.playbackTimeMs,
                      builder: (context, ms, _) {
                        final total = _vs.duration.inMilliseconds;
                        final played = _dragFraction ??
                            (total > 0 ? (ms / total).clamp(0.0, 1.0) : 0.0);
                        return CustomPaint(
                          painter: MoSeekBarPainter(
                            played: played,
                            buffered: _vs.bufferedProgress.clamp(0.0, 1.0),
                            marks: _marks(),
                            hovering: hovering,
                            ghost: _dragFraction == null ? hoverFraction : null,
                          ),
                        );
                      },
                    ),
                  ),
                  if (hoverFraction != null)
                    Positioned(
                      left: hoverFraction * width -
                          MoSize.player.previewThumbWidth / 2,
                      bottom: hit + 10,
                      width: MoSize.player.previewThumbWidth,
                      child: IgnorePointer(
                        child: _MoSeekPreview(
                          time: _timeAt(hoverFraction),
                          segment: _segmentLabel(_timeAt(hoverFraction)),
                          imagePath: _previewPath,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MoSeekPreview extends StatelessWidget {
  const _MoSeekPreview({
    required this.time,
    required this.segment,
    required this.imagePath,
  });

  final Duration time;
  final String segment;
  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    final path = imagePath;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 缩略图要内核支持抽帧；做不到时只显示时间和段落名。
        if (path != null && File(path).existsSync()) ...[
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(MoRadius.md),
              border: Border.all(color: MoPlayerColors.panelBorder),
              boxShadow: MoShadows.dark.overlay,
            ),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.file(File(path), fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: MoSpace.s3),
        ],
        Container(
          padding: const EdgeInsets.symmetric(
              horizontal: MoSpace.s4, vertical: 2),
          decoration: BoxDecoration(
            color: MoPlayerColors.osd,
            borderRadius: BorderRadius.circular(MoRadius.sm),
          ),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: moFormatClock(time)),
              TextSpan(
                text: '  $segment',
                style: const TextStyle(color: MoPlayerColors.textSecondary),
              ),
            ]),
            maxLines: 1,
            softWrap: false,
            style: MoText.num(MoText.caption)
                .copyWith(color: MoPlayerColors.text),
          ),
        ),
      ],
    );
  }
}

/// 进度条的画法，单独拿出来方便测试。
class MoSeekBarPainter extends CustomPainter {
  const MoSeekBarPainter({
    required this.played,
    required this.buffered,
    required this.marks,
    required this.hovering,
    this.ghost,
  });

  final double played;
  final double buffered;
  final List<double> marks;
  final bool hovering;
  final double? ghost;

  @override
  void paint(Canvas canvas, Size size) {
    const player = MoSize.player;
    final h = hovering ? player.seekTrackHeightHover : player.seekTrackHeight;
    final cy = size.height / 2;
    final r = Radius.circular(h / 2);
    Rect bar(double from, double to) => Rect.fromLTRB(
        size.width * from, cy - h / 2, size.width * to, cy + h / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(bar(0, 1), r),
        Paint()..color = MoPlayerColors.track);
    if (buffered > 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(bar(0, buffered), r),
          Paint()..color = MoPlayerColors.trackBuffered);
    }
    if (played > 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(bar(0, played), r),
          Paint()..color = MoPlayerColors.trackPlayed);
    }
    final markPaint = Paint()..color = MoPlayerColors.chapterMark;
    for (final m in marks) {
      final x = size.width * m;
      canvas.drawRect(
          Rect.fromLTWH(x - 1, cy - h / 2, 2, h), markPaint);
    }
    final g = ghost;
    if (g != null) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * g, cy - 7, 1, 14),
        Paint()..color = MoPlayerColors.text.withValues(alpha: 0.8),
      );
    }
    if (hovering) {
      canvas.drawCircle(Offset(size.width * played, cy),
          player.seekThumbSize / 2, Paint()..color = MoPlayerColors.thumb);
    }
  }

  @override
  bool shouldRepaint(covariant MoSeekBarPainter old) =>
      old.played != played ||
      old.buffered != buffered ||
      old.hovering != hovering ||
      old.ghost != ghost ||
      old.marks.length != marks.length;
}

// ======================================================================
// 浮件：OSD、跳过片头、下一集提示
// ======================================================================

/// 左上角的 OSD：刚发生的变化，停留 1.2 秒，新的替换旧的。
class MoPlayerOsd extends StatelessWidget {
  const MoPlayerOsd({super.key});

  @override
  Widget build(BuildContext context) {
    final event = MoPlayerUiScope.of(context).osd;
    return AnimatedOpacity(
      opacity: event == null ? 0 : 1,
      duration: MoMotion.fast,
      child: event == null ? const SizedBox.shrink() : _content(event),
    );
  }

  Widget _content(MoOsdEvent e) {
    final children = <Widget>[];
    switch (e.kind) {
      case MoOsdKind.volume:
        final level = e.value.clamp(0.0, 1.0);
        children.addAll([
          Icon(
            level <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: MoSize.icon.md,
            color: MoPlayerColors.text,
          ),
          SizedBox(
            width: 96,
            height: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Stack(children: [
                const Positioned.fill(
                    child: ColoredBox(color: MoPlayerColors.track)),
                // 高度要撑满 3：不然没有子件的 ColoredBox 高度是 0，填充那段画不出来。
                FractionallySizedBox(
                  widthFactor: level,
                  heightFactor: 1,
                  alignment: Alignment.centerLeft,
                  child: const ColoredBox(color: MoPlayerColors.text),
                ),
              ]),
            ),
          ),
          Text('${(level * 100).round()}%'),
        ]);
      case MoOsdKind.muted:
        children.addAll([
          Icon(
            e.flag ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: MoSize.icon.md,
            color: MoPlayerColors.text,
          ),
          Text(e.flag ? MoPlayerText.mute : MoPlayerText.unmute),
        ]);
      case MoOsdKind.seek:
        final seconds = e.value;
        final sign = seconds >= 0 ? '+' : '−';
        final amount = seconds.abs() == seconds.abs().roundToDouble()
            ? seconds.abs().round().toString()
            : seconds.abs().toStringAsFixed(1);
        children.addAll([
          Icon(
            seconds >= 0
                ? Icons.fast_forward_rounded
                : Icons.fast_rewind_rounded,
            size: MoSize.icon.md,
            color: MoPlayerColors.text,
          ),
          Text('$sign$amount ${MoPlayerText.seconds}'),
          if (e.position != null)
            Text(
              moFormatClock(e.position!),
              style: const TextStyle(color: MoPlayerColors.textSecondary),
            ),
        ]);
      case MoOsdKind.speed:
        children.addAll([
          Icon(Icons.speed_rounded,
              size: MoSize.icon.md, color: MoPlayerColors.text),
          Text('${MoPlayerText.speed} ${moFormatRate(e.value)}'),
        ]);
      case MoOsdKind.text:
        children.addAll([
          Icon(
            switch (e.icon) {
              MoOsdIcon.subtitles => Icons.subtitles_outlined,
              MoOsdIcon.audio => Icons.graphic_eq_rounded,
              MoOsdIcon.pin => Icons.push_pin_outlined,
              MoOsdIcon.info => Icons.info_outline_rounded,
              MoOsdIcon.danmaku => Icons.chat_bubble_outline_rounded,
              MoOsdIcon.danmakuOff => Icons.comments_disabled_outlined,
            },
            size: MoSize.icon.md,
            color: MoPlayerColors.text,
          ),
          Text(e.label ?? ''),
        ]);
      case MoOsdKind.subtitleDelay:
        children.addAll([
          Icon(Icons.timer_outlined,
              size: MoSize.icon.md, color: MoPlayerColors.text),
          Text('${MoPlayerText.subtitleDelay} ${moFormatDelay(e.value)}'),
        ]);
    }
    return Container(
      key: const ValueKey('mo-player-osd'),
      height: 36,
      padding: const EdgeInsets.only(left: MoSpace.s5, right: MoSpace.s6),
      decoration: BoxDecoration(
        color: MoPlayerColors.osd,
        borderRadius: BorderRadius.circular(MoRadius.lg),
      ),
      // merge：字体族跟着应用（摩多字体），不落到引擎默认字体。
      child: DefaultTextStyle.merge(
        style: MoText.num(MoText.body).copyWith(color: MoPlayerColors.text),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: MoSpace.s4),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// 画面右下角（控制条上方）的浮件：「跳过片头 / 片尾」按钮或下一集提示卡。
/// 下一集提示卡在片尾开始或剩 15 秒时就出（[MoNextEpisodePrompt]）；底座播完后
/// 的倒计时（比如很短的视频）照旧用同一张卡。
class MoPlayerFloats extends StatefulWidget {
  const MoPlayerFloats({super.key, required this.videoState, this.prompt});

  final MoPlayerModel videoState;

  /// 测试时换掉。
  final MoNextEpisodePrompt? prompt;

  @override
  State<MoPlayerFloats> createState() => _MoPlayerFloatsState();
}

class _MoPlayerFloatsState extends State<MoPlayerFloats> {
  late final MoNextEpisodePrompt _prompt =
      widget.prompt ?? MoNextEpisodePrompt();
  ValueListenable<double>? _time;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant MoPlayerFloats oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoState != widget.videoState) _listen();
  }

  void _listen() {
    _time?.removeListener(_tick);
    _time = widget.videoState.playbackTimeMs;
    _time!.addListener(_tick);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
  }

  void _tick() {
    if (mounted) _prompt.tick(widget.videoState);
  }

  @override
  void dispose() {
    _time?.removeListener(_tick);
    if (widget.prompt == null) _prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videoState = widget.videoState;
    final service = AutoNextEpisodeService.instance;
    final ui = MoPlayerUiScope.read(context);
    return AnimatedBuilder(
      animation: Listenable.merge([service.moRevision, _prompt]),
      builder: (context, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (MoPlayerUiBridge.active) {
            moSyncToastBottom(ui, videoState.showControls);
          }
        });
        if (!service.isCountingDown && _prompt.visible) {
          final next = _prompt.preview!;
          return MoNextEpisodeCard(
            key: const ValueKey('mo-next-episode-early'),
            title: moNextEpisodeCardTitle(
              path: next.path,
              title: next.title,
              animeId: next.animeId,
            ),
            remainingSeconds: _prompt.remainingSeconds,
            totalSeconds: _prompt.totalSeconds,
            countdown: _prompt.counting,
            onPlayNow: _prompt.playNow,
            onCancel: _prompt.cancel,
          );
        }
        if (service.isCountingDown) {
          return MoNextEpisodeCard(
            title: moNextEpisodeCardTitle(
              path: service.nextEpisodePath,
              title: service.nextEpisodeTitle,
              animeId: service.moNextEpisodeAnimeId,
            ),
            remainingSeconds: service.remainingSeconds,
            totalSeconds: service.countdownDurationSeconds,
            onPlayNow: () => service.moPlayNow(),
            onCancel: service.cancelAutoNext,
          );
        }
        final segment = videoState.activeSkipSegment;
        if (videoState.hasActiveSkipSegment && segment != null) {
          return MoSkipButton(
            label: segment.kind == SkipSegmentKind.ending
                ? MoPlayerText.skipEndingButton
                : MoPlayerText.skipOpeningButton,
            keyHint: moShortcutOf('skip'),
            onTap: () => unawaited(videoState.skipCurrentSegment()),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}

/// 「跳过片头」按钮，带 `S` 的按键提示（`Enter` 只管全屏）。
class MoSkipButton extends StatelessWidget {
  const MoSkipButton({
    super.key,
    required this.label,
    required this.onTap,
    this.keyHint,
  });

  final String label;
  final String? keyHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MoPressableSurface(
      onTap: onTap,
      semanticLabel: label,
      builder: (hovered) => Container(
        height: 40,
        padding: const EdgeInsets.only(left: MoSpace.s6, right: MoSpace.s5),
        decoration: BoxDecoration(
          color: hovered ? MoPlayerColors.panel : MoPlayerColors.osd,
          border: Border.all(
            color: hovered
                ? const Color.fromRGBO(255, 255, 255, 0.3)
                : MoPlayerColors.panelBorder,
          ),
          borderRadius: BorderRadius.circular(MoRadius.lg),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: MoText.body.copyWith(color: MoPlayerColors.text)),
            if (keyHint != null) ...[
              const SizedBox(width: MoSpace.s4),
              MoPKeyHint(keyHint!),
            ],
            const SizedBox(width: MoSpace.s4),
            Icon(Icons.skip_next_rounded,
                size: MoSize.icon.md, color: MoPlayerColors.text),
          ],
        ),
      ),
    );
  }
}

/// 下一集提示卡：集名、倒计时、「立即播放」和「取消」，底边一条倒计时进度。
/// 不标按键（马上看按 `Page Down`，不想自动跳按 `Esc`）。底座拿不到下一集的
/// 缩略图，所以没有缩略图那一格。
class MoNextEpisodeCard extends StatelessWidget {
  const MoNextEpisodeCard({
    super.key,
    required this.title,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.onPlayNow,
    required this.onCancel,
    this.countdown = true,
  });

  final String title;
  final int remainingSeconds;
  final int totalSeconds;
  final VoidCallback onPlayNow;
  final VoidCallback onCancel;

  /// 倒计时中。不倒计时（片尾后面还有内容）时上面只写「下一集」、没有
  /// 底边进度，第二个按钮是「关闭」。
  final bool countdown;

  @override
  Widget build(BuildContext context) {
    final total = totalSeconds <= 0 ? 1 : totalSeconds;
    final elapsed = (1 - remainingSeconds / total).clamp(0.0, 1.0);
    return MoPPanel(
      width: 340,
      padding: const EdgeInsets.all(MoSpace.s5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            countdown ? MoPlayerText.nextIn('$remainingSeconds') : MoPlayerText.next,
            style: MoText.num(MoText.caption)
                .copyWith(color: MoPlayerColors.textTertiary),
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MoText.body.copyWith(
              color: MoPlayerColors.text,
              fontWeight: MoFont.bold,
            ),
          ),
          const SizedBox(height: MoSpace.s4),
          Row(
            children: [
              MoPCardButton(
                label: MoPlayerText.playNow,
                primary: true,
                onTap: onPlayNow,
              ),
              const SizedBox(width: MoSpace.s3),
              MoPCardButton(
                label: countdown ? MoPlayerText.cancel : MoPlayerText.close,
                onTap: onCancel,
              ),
            ],
          ),
          if (countdown) const SizedBox(height: MoSpace.s5),
          if (countdown)
          ClipRRect(
            borderRadius: BorderRadius.circular(1),
            child: SizedBox(
              height: 2,
              child: Stack(children: [
                const Positioned.fill(
                    child: ColoredBox(color: MoPlayerColors.track)),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: elapsed),
                  duration: const Duration(seconds: 1),
                  builder: (context, v, _) => FractionallySizedBox(
                    widthFactor: v,
                    child: const ColoredBox(color: MoPlayerColors.accent),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// 播放层里卡片上的小按钮（28 高）：主操作白底黑字，其余是半透明底。
class MoPCardButton extends StatelessWidget {
  const MoPCardButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return MoPressableSurface(
      onTap: onTap,
      semanticLabel: label,
      builder: (hovered) => Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary
              ? MoPlayerColors.text
              : hovered
                  ? MoPlayerColors.pressed
                  : MoPlayerColors.hover,
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Text(
          label,
          style: MoText.caption.copyWith(
            color: primary ? const Color(0xFF111111) : MoPlayerColors.text,
            fontWeight: primary ? MoFont.bold : MoFont.regular,
          ),
        ),
      ),
    );
  }
}

/// 下一集提示卡的标题：没识别的视频写
/// 「第 50 集」，没有集时退回作品名；识别出的番剧和 Jellyfin / Emby 这类自带剧集
/// 信息的来源照旧用底座给的集名。
String moNextEpisodeCardTitle({
  required String? path,
  required String? title,
  int? animeId,
}) {
  final videoPath = path ?? '';
  final given = title?.trim() ?? '';
  final recognized = (animeId != null && animeId > 0) ||
      moHasOwnEpisodeMetadata(videoPath);
  if (recognized && given.isNotEmpty) return given;
  if (videoPath.isEmpty) return given;
  return MoMediaDisplayName.of(videoPath: videoPath).nextCardTitle;
}

/// 视频画面在播放区 [area] 里的高度（按宽高比居中，留黑边）。宽高比不知道时
/// 当作铺满。
double moVideoHeightIn(Size area, double aspectRatio) {
  if (aspectRatio <= 0 || area.width <= 0 || area.height <= 0) return area.height;
  final byWidth = area.width / aspectRatio;
  return byWidth < area.height ? byWidth : area.height;
}
