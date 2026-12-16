import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/player/mo_mpv_keys.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 由 mpv 接管播放、播放层显示时，落到摩多这边的键（键盘焦点在摩多的界面上：点过、拖过标题条以后）原样交给 mpv
/// （`keypress`），走 mpv 窗口的同一张按键表（[moMpvBindings]）：效果和按在 mpv 的窗口里一样，Esc 也走 runner 的
/// 圆形收起。以前这些键落到摩多的热键服务：空格、←→ 按摩多自己的做法处理（←→ 是按关键帧跳，跟 mpv 窗口里不一样），
/// I、Esc 没反应。这时热键服务让开（[active]，HotkeyService），免得处理两次。
///
/// 右栏面板开着、焦点在面板里也照样转（L、H 开合面板，Esc 关面板，和焦点在视频上时一样）。
/// 不转、键留给摩多：焦点在输入框里（输入法组字也在这时）；播放层上面盖着对话框、关窗询问这些弹出层；
/// 收成小球、不在播放层（键归页面）；热键被别处暂停时。
abstract final class MoKeyForward {
  static bool _installed = false;

  /// 程序启动时装一次（Windows）。
  static void install() {
    if (_installed || !Platform.isWindows) return;
    _installed = true;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  /// 现在落到摩多这边的键是不是交给 mpv。
  static bool get active => _whyNot() == null;

  /// 不转的原因（日志用），转的时候 null。
  static String? _whyNot() {
    if (!Platform.isWindows) return 'not Windows';
    final vs = MoNativeVideo.boundState;
    if (vs == null) return 'no player bound';
    if (!vs.hasVideo) return 'no video';
    if (!MoNativeVideo.ownsWindow(vs)) return 'mpv does not own playback';
    if (!(MoNativeVideo.inPlayerLayer?.call() ?? false)) return 'not in the player layer';
    if (vs.hotkeysSuppressed) return 'hotkeys suppressed';
    if (HotkeyService.hasActiveOverlay) return 'overlay up';
    if (popupAbove()) return 'dialog up';
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null && focused.widget is EditableText) return 'text field focused';
    return null;
  }

  /// 根导航器最上面是弹出层（对话框、菜单、关窗询问）。热键服务也用它：盖着弹出层时热键让开。
  static bool popupAbove() {
    final nav = globals.navigatorKey.currentState;
    if (nav == null) return false;
    Route<dynamic>? top;
    nav.popUntil((r) {
      top = r;
      return true;
    });
    final t = top;
    return t is PopupRoute && t.isActive;
  }

  static bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final why = _whyNot();
    if (why != null) {
      // 看得出某个键为什么留在摩多这边（按下时记一行）
      if (event is KeyDownEvent && why != 'not Windows') {
        debugPrint('[MoKeyForward] ${event.logicalKey.keyLabel}: stays with Moduo ($why)');
      }
      return false;
    }
    final kb = HardwareKeyboard.instance;
    // Esc 不在快捷键录入的表里（设置页不让录 Esc），这里单独认
    final shortcut = event.physicalKey == PhysicalKeyboardKey.escape
        ? 'Esc'
        : moShortcutFromKeyEvent(event.physicalKey,
            ctrl: kb.isControlPressed, shift: kb.isShiftPressed, alt: kb.isAltPressed);
    final name = shortcut == null ? null : moMpvKeyName(shortcut);
    if (name == null) {
      // 修饰键单独按下、认不出的键：留给摩多
      if (event is KeyDownEvent && shortcut != null) {
        debugPrint('[MoKeyForward] ${event.logicalKey.keyLabel}: stays with Moduo (no mpv name for $shortcut)');
      }
      return false;
    }
    final vs = MoNativeVideo.boundState;
    if (vs == null) return false;
    if (event is KeyDownEvent) debugPrint('[MoKeyForward] ${event.logicalKey.keyLabel} -> mpv keypress $name');
    // 键还会交给焦点系统：面板里拿着焦点的按钮会被空格、Enter 按下去。先让焦点放手，这个键只交给 mpv
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus.context != null) focus.unfocus();
    unawaited(vs.player.runKernelCommand(['keypress', name]).catchError((_) => false));
    return true;
  }
}
