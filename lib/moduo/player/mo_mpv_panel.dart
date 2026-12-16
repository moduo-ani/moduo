import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/player/mo_uosc.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_menus.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_panels.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 由 mpv 接管播放时摩多自己的面板（选集、设置、字幕、音轨）：放在窗口右边一栏，mpv 让出这一栏（runner 的
/// `setOwnedPanel`：画面缩到左边、mpv 的窗口裁掉右边一栏，露出这里画的面板）。面板就是播放层原来的
/// [MoEpisodesPanel]、[MoSettingsPanel]、[MoSubtitleMenu]、[MoAudioMenu]，改动照旧作用到同一个 mpv、存进摩多的设置。
/// osc 的字幕、音轨按钮打开后两个（runner 设的 osc 选项，不再弹 mpv 的英文列表）。
abstract final class MoMpvPanel {
  /// 这一栏的面板开关（和播放层自己的控制器分开：播放层这时藏着）。
  static final MoPlayerUiController controller = MoPlayerUiController()..addListener(_sync);

  /// 这一栏画的是哪个面板。关上时 mpv 要先等自己画出全宽的画面才取消裁剪（最多一百多毫秒），这期间面板还得在，
  /// 不然会露出底下的页面，所以比 [controller] 晚一点变成 none。
  static final ValueNotifier<MoPlayerPopup> shown = ValueNotifier(MoPlayerPopup.none);

  /// 右栏的宽度（逻辑像素）：面板 380 加两边的留白。浮在画面上时就是面板的 380。
  static double get columnWidth =>
      floating ? MoSize.player.sidePanelWidth : MoSize.player.sidePanelWidth + MoSpace.s4 * 2;

  /// 面板浮在画面上：画面、顶栏、
  /// 控制条照常铺满，面板是盖在画面右边的一块，mpv 的窗口在那一块挖空露出这里画的面板。uosc 时这样；
  /// `MODUO_PLAYER_UI=osc` 还是原来让出右边一栏的样子。
  static bool get floating => MoUosc.enabled;

  /// 浮着时：面板是控制条上方靠右的一张圆角卡片。右边离窗口 24（对着全屏键的右沿），底边离
  /// 控制条顶 8（离窗口底 104），高 480；窗口矮时收到顶栏下面 8（离顶 48）为止，里面滚动。全屏一样。
  static const double floatRight = 24;
  static const double floatTop = 48;
  static const double floatBottom = 104;
  static const double floatHeight = 480;

  /// 卡片的圆角；mpv 窗口上的洞照它挖成圆角矩形。
  static const double floatRadius = MoRadius.xl;

  static bool _isPanel(MoPlayerPopup p) =>
      p == MoPlayerPopup.episodes ||
      p == MoPlayerPopup.settings ||
      p == MoPlayerPopup.subtitles ||
      p == MoPlayerPopup.audio;

  static bool get isOpen => _isPanel(controller.popup);

  static void toggle(MoPlayerPopup popup) => controller.toggle(popup);

  static void close() => controller.close();

  /// 离开播放层时：面板马上不画（收起过渡里不能留着这一栏），mpv 那边照常收回。
  static void closeNow() {
    controller.close();
    shown.value = MoPlayerPopup.none;
  }

  static bool _sentOpen = false;
  static int _serial = 0;
  static bool _escHooked = false;

  /// 面板开着、键盘在摩多的窗口上时（点过面板）：Esc 关面板，不管焦点在面板里的哪个控件上。
  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape && isOpen) {
      close();
      return true;
    }
    return false;
  }

  static void _sync() {
    final want = controller.popup;
    final open = _isPanel(want);
    final serial = ++_serial;
    MoNativeVideo.syncUoscButtons();   // 控制条上播放设置键的选中底色
    // 面板开着时 mpv 的顶栏收起，面板那一栏上面露出摩多自己的标题条（两套窗口按钮不同时出现）
    // uosc 的顶栏面板开着时也在（只去掉窗口键，那一栏上面是摩多的窗口键，uosc 自己看让出的比例）
    if (!MoUosc.enabled) MoNativeVideo.setOwnedTopBar(!open);
    if (open != _escHooked) {
      _escHooked = open;
      open ? HardwareKeyboard.instance.addHandler(_onKey) : HardwareKeyboard.instance.removeHandler(_onKey);
    }
    if (open) {
      MoNativeVideo.closeUoscMenu();   // 菜单和面板同一时间只开一个
      shown.value = want;
      if (_sentOpen) return;
      _sentOpen = true;
      // 先让面板画出来（在 mpv 的窗口底下，看不见），再让 mpv 裁掉这一栏：露出来的一定是画好的面板
      unawaited(() async {
        await SchedulerBinding.instance.endOfFrame;
        await SchedulerBinding.instance.endOfFrame;
        if (serial == _serial && _sentOpen) MoNativeVideo.setOwnedPanel(true, columnWidth, float: floating);
      }());
    } else {
      if (!_sentOpen) {
        shown.value = MoPlayerPopup.none;
        return;
      }
      _sentOpen = false;
      MoNativeVideo.setOwnedPanel(false, columnWidth);
      Timer(const Duration(milliseconds: 400), () {
        if (serial == _serial) shown.value = MoPlayerPopup.none;
      });
    }
  }
}

/// 右栏本身（mpv 盖着时外框里，标题条下面、窗口右边）。没开面板时什么也不画。
class MoMpvPanelColumn extends StatelessWidget {
  const MoMpvPanelColumn({super.key, required this.videoState});

  final VideoPlayerState videoState;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MoPlayerPopup>(
      valueListenable: MoMpvPanel.shown,
      builder: (context, popup, _) {
        if (popup == MoPlayerPopup.none) return const SizedBox.shrink();
        final model = MoVideoPlayerModel(videoState);
        if (MoMpvPanel.floating) return _floating(model, popup);
        return RepaintBoundary(
          child: Focus(
            child: DecoratedBox(
              // 面板的底色（不透明）：和 mpv 的黑边分得开。浮着时一圈 1px 白 10% 的边，左边缘就靠这条线（不加阴影：
              // 阴影得画在画面上，摩多画不了）；直角（mpv 窗口上挖的洞做不出平滑的圆角）
              decoration: BoxDecoration(
                color: Color.alphaBlend(MoPlayerColors.panel, MoPlayerColors.canvas),
                border: MoMpvPanel.floating ? Border.all(color: MoPlayerColors.panelBorder) : null,
              ),
              child: Padding(
                padding: const EdgeInsets.all(MoSpace.s4),
                child: MoPlayerUiScope(
                  controller: MoMpvPanel.controller,
                  child: switch (popup) {
                    MoPlayerPopup.episodes => MoEpisodesPanel(videoState: model),
                    // 字幕、音轨：播放层原来的菜单，靠上放在这一栏里
                    MoPlayerPopup.subtitles => Align(
                        alignment: Alignment.topCenter, child: MoSubtitleMenu(videoState: model)),
                    MoPlayerPopup.audio => Align(
                        alignment: Alignment.topCenter, child: MoAudioMenu(videoState: model)),
                    _ => MoSettingsPanel(videoState: model, trackItems: true),
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 浮在画面上：只有一张圆角卡片（#111415 不透明、1px 白 10% 的边、圆角 12、没有阴影），
  /// 后面不垫底；卡片正好填满 mpv 窗口上挖的圆角洞。字幕、音轨菜单在这里也铺满这张卡片。
  Widget _floating(MoVideoPlayerModel model, MoPlayerPopup popup) {
    return RepaintBoundary(
      child: Focus(
        child: MoPPanelFill(
          child: MoPlayerUiScope(
            controller: MoMpvPanel.controller,
            child: switch (popup) {
              MoPlayerPopup.episodes => MoEpisodesPanel(videoState: model),
              MoPlayerPopup.subtitles => MoSubtitleMenu(videoState: model),
              MoPlayerPopup.audio => MoAudioMenu(videoState: model),
              _ => MoSettingsPanel(videoState: model, trackItems: true),
            },
          ),
        ),
      ),
    );
  }
}
