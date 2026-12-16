import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:async';
import 'video_player_state.dart';
import 'danmaku_dialog_manager.dart'; // 导入弹幕对话框管理器
import 'package:nipaplay/services/desktop_player_window_service.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart' show moShowScreenshotResult;
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart' show moScreenshotSubtitlesSupported;
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/moduo/player/mo_key_forward.dart';
import 'package:nipaplay/moduo/player/mo_playback_stats.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';

@visibleForTesting
bool shouldBlockDesktopHotkeys({
  required bool isLargeScreenModeActive,
  required bool hasActiveOverlay,
  required bool isEditableTextFocused,
  required bool playerHotkeysSuppressed,
}) {
  return isLargeScreenModeActive ||
      hasActiveOverlay ||
      isEditableTextFocused ||
      playerHotkeysSuppressed;
}

/// 热键管理服务，用于替代Flutter内部的键盘事件处理
class HotkeyService extends ChangeNotifier {
  static final HotkeyService _instance = HotkeyService._internal();
  static const String _shortcutsKey = 'keyboard_shortcuts';

  bool get _supportsHotkeys {
    if (kIsWeb) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
        return true;
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return false;
      default:
        return false;
    }
  }

  // 单例模式
  factory HotkeyService() {
    return _instance;
  }

  HotkeyService._internal();

  // 存储注册的热键
  final List<HotKey> _registeredHotkeys = [];

  // 快捷键配置
  final Map<String, String> _shortcuts = {};

  // 上下文，用于访问Provider
  BuildContext? _context;

  // 大屏幕模式拥有独立的焦点与遥控输入层，激活时必须屏蔽全部旧热键。
  bool _isLargeScreenModeActive = false;

  // overlay 计数器，>0 时表示有对话框/overlay 在视频播放界面上方
  static int _overlayCount = 0;

  static bool get hasActiveOverlay => _overlayCount > 0;

  /// overlay 打开时调用：0→1 时注销热键
  static void overlayPush() {
    _overlayCount++;
    if (_overlayCount == 1) {
      HotkeyService().unregisterHotkeys();
    }
  }

  /// overlay 关闭时调用：1→0 时恢复热键
  static void overlayPop() {
    if (_overlayCount > 0) _overlayCount--;
    if (_overlayCount == 0) {
      HotkeyService().registerHotkeys();
    }
  }

  // 按住快进 / 快退的连发计时
  Timer? _seekRepeatTimer;

  void setLargeScreenModeActive(bool isActive) {
    if (_isLargeScreenModeActive == isActive) {
      return;
    }
    _isLargeScreenModeActive = isActive;
    if (!isActive) {
      return;
    }

    _stopSeekRepeat();
  }

  // 初始化热键服务
  Future<void> initialize(BuildContext context) async {
    _context = context;

    if (!_supportsHotkeys) {
      await loadShortcuts();
      return;
    }

    // 初始化hotkey_manager，但不注册任何热键
    await hotKeyManager.unregisterAll();

    // 加载快捷键配置
    await loadShortcuts();

    // 不在此处注册热键，等待明确调用
    ////debugPrint('[HotkeyService] 初始化完成，等待指令注册热键');
  }

  // 注册热键
  Future<void> registerHotkeys() async {
    if (!_supportsHotkeys) return;
    if (hasActiveOverlay) {
      await unregisterHotkeys();
      return;
    }
    // 先清理已注册的热键，再重新注册
    if (_registeredHotkeys.isNotEmpty) {
      //debugPrint('[HotkeyService] 清理现有热键后重新注册');
      await unregisterHotkeys();
    }
    await registerAllHotkeys();
  }

  // 注销热键
  Future<void> unregisterHotkeys() async {
    if (!_supportsHotkeys) {
      _registeredHotkeys.clear();
      return;
    }
    await hotKeyManager.unregisterAll();
    if (_registeredHotkeys.isEmpty) {
      //debugPrint('[HotkeyService] 没有已注册的热键需要注销');
      return;
    }
    //debugPrint('[HotkeyService] 开始注销 ${_registeredHotkeys.length} 个热键');
    // 清空已注册列表，以便下次可以重新注册
    _registeredHotkeys.clear();
    //debugPrint('[HotkeyService] 热键注销完成');
  }

  // 加载保存的快捷键配置
  Future<void> loadShortcuts() async {
    final prefs = await SharedPreferences.getInstance();
    final savedShortcutsString = prefs.getString(_shortcutsKey);

    // 先加载默认值（摩多：默认表在 lib/moduo/player/mo_hotkeys.dart，含新加的动作；
    // 下面用已存的设置覆盖，已经存过的键位不改）
    Map<String, String> currentShortcutsConfig = {};
    currentShortcutsConfig.addAll(moDefaultShortcuts);

    if (savedShortcutsString != null) {
      try {
        final Map<String, dynamic> decodedSaved = json.decode(
          savedShortcutsString,
        );
        // 用保存的值覆盖默认配置，但只覆盖存在的键，新键保持默认值
        decodedSaved.forEach((key, value) {
          if (value is String && currentShortcutsConfig.containsKey(key)) {
            currentShortcutsConfig[key] = value;
          }
        });
      } catch (e) {
        ////debugPrint('[HotkeyService] 解析保存的快捷键配置失败: $e，使用默认配置');
      }
    }

    // 摩多：上下集键位的一次性迁移（只做一次，做过记下来）。
    if (savedShortcutsString != null &&
        prefs.getBool(moShortcutMigrationKey) != true) {
      currentShortcutsConfig = moMigrateEpisodeShortcuts(currentShortcutsConfig);
    }
    if (prefs.getBool(moShortcutMigrationKey) != true) {
      await prefs.setBool(moShortcutMigrationKey, true);
    }

    _shortcuts.clear();
    _shortcuts.addAll(currentShortcutsConfig);

    // 将当前配置保存回去
    await saveShortcuts();

    // 通知监听者
    notifyListeners();

    ////debugPrint('[HotkeyService] 加载快捷键配置完成: ${_shortcuts.toString()}');
  }

  // 保存快捷键配置
  Future<void> saveShortcuts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_shortcutsKey, json.encode(_shortcuts));
  }

  // 注册所有热键
  Future<void> registerAllHotkeys() async {
    if (!_supportsHotkeys) return;
    if (hasActiveOverlay) {
      await unregisterHotkeys();
      return;
    }
    //debugPrint('[HotkeyService] 开始注册所有热键');
    // 先清除所有已注册的热键
    await hotKeyManager.unregisterAll();
    _registeredHotkeys.clear();

    // 注册播放/暂停热键
    await _registerHotkey('play_pause', '播放/暂停', _handlePlayPause);

    // 注册全屏热键
    await _registerHotkey('fullscreen', '全屏', _handleFullscreen);

    // 注册快退、快进热键（按住连续跳）
    await _registerRewindHotkeyWithRepeat();
    await _registerForwardHotkeyWithLongPress();

    // 注册弹幕开关热键（摩多）
    if (ModuoServices.danmakuToggleEnabled) {
      await _registerHotkey('toggle_danmaku', '弹幕开关', _handleToggleDanmaku);
    }

    // 注册音量增加热键
    await _registerHotkey('volume_up', '音量+', _handleVolumeUp);

    // 注册音量减少热键
    await _registerHotkey('volume_down', '音量-', _handleVolumeDown);

    // 摩多：倍速步进 0.5（照弹弹play）。
    await _registerHotkey(
        'speed_up', '倍速 +$moSpeedStep', () => _changePlaybackRate(moSpeedStep));
    await _registerHotkey('speed_down', '倍速 -$moSpeedStep',
        () => _changePlaybackRate(-moSpeedStep));
    await _registerHotkey('speed_reset', '恢复 1 倍速', () => _changePlaybackRate(null));

    // 注册上一集热键
    await _registerHotkey('previous_episode', '上一集', _handlePreviousEpisode);

    // 注册下一集热键
    await _registerHotkey('next_episode', '下一集', _handleNextEpisode);

    // 注册发送弹幕热键（摩多：弹幕阶段之前不注册）
    if (ModuoServices.danmakuHotkeysEnabled) {
      await _registerHotkey('send_danmaku', '发送弹幕', _handleSendDanmaku);
    }

    // 注册跳过热键
    await _registerHotkey('skip', '跳过', _handleSkip);

    // 注册逐帧前进热键
    await _registerHotkey('step_forward', '逐帧前进', _handleStepForward);

    // 注册逐帧后退热键
    await _registerHotkey('step_backward', '逐帧后退', _handleStepBackward);

    // 注册窗口适配视频热键
    await _registerHotkey('resize_to_video', '窗口适配视频', _handleResizeToVideo);

    // 画中画和独立窗口（摩多：功能做好之前不注册 P / W）。
    if (DesktopPlayerWindowService.isFeatureEnabled) {
      await _registerHotkey(
        'toggle_picture_in_picture',
        '切换画中画',
        _handleTogglePictureInPicture,
      );
      await _registerHotkey(
        'toggle_detached_player',
        '切换独立窗口',
        _handleToggleDetachedPlayer,
      );
    }

    // 摩多新加的动作（lib/moduo/player/mo_hotkeys.dart）
    await _registerModuoHotkeys();

    // 注册ESC键退出全屏
    await _registerEscapeKey();

    // 摩多：全屏的固定备用键 F。
    await _registerFullscreenBackupKey();

    //debugPrint('[HotkeyService] 所有热键注册完成，已注册 ${_registeredHotkeys.length} 个热键');
  }

  /// 摩多：动作名 → 处理函数（由 mpv 接管播放时，mpv 窗口里的按键按动作名转过来，见 [runAction]）。
  final Map<String, Function> _actionHandlers = {};

  /// 摩多：按动作名执行摩多自己的处理（mpv 窗口里按的键，`lib/moduo/player/mo_mpv_keys.dart`）。
  /// 键已经在 mpv 窗口里按下了，不再查 Flutter 这边的拦截条件。
  bool runAction(String action) {
    final handler = _actionHandlers[action];
    if (handler == null) return false;
    handler();
    return true;
  }

  // 注册单个热键
  Future<void> _registerHotkey(
    String action,
    String description,
    Function handler,
  ) async {
    _actionHandlers[action] = handler;
    final keyString = _shortcuts[action];
    if (keyString == null) {
      ////debugPrint('[HotkeyService] 未找到 $action 的快捷键配置');
      return;
    }

    try {
      final keyInfo = _parseKeyString(keyString);
      if (keyInfo == null) {
        ////debugPrint('[HotkeyService] 无法解析快捷键: $keyString');
        return;
      }

      final hotKey = HotKey(
        key: keyInfo.keyCode,
        modifiers: keyInfo.modifiers,
        scope: HotKeyScope.inapp,
      );

      await hotKeyManager.register(
        hotKey,
        keyDownHandler: (HotKey hotKey) {
          if (_shouldBlockHotkey()) {
            return;
          }
          ////debugPrint('[HotkeyService] 热键触发: $description ($keyString)');
          handler();
        },
      );

      _registeredHotkeys.add(hotKey);
      ////debugPrint('[HotkeyService] 已注册热键: $description ($keyString)');
    } catch (e) {
      ////debugPrint('[HotkeyService] 注册热键失败 $description ($keyString): $e');
    }
  }

  bool _isEditableTextFocused() {
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    if (focusedContext == null) {
      return false;
    }
    return focusedContext.widget is EditableText;
  }

  bool _shouldBlockHotkey() {
    if (_isLargeScreenModeActive) {
      return true;
    }
    // 摩多：mpv 接管、播放层显示时，落到这边的键原样交给 mpv（MoKeyForward），这边让开
    if (MoKeyForward.active) {
      return true;
    }
    // 摩多：上面盖着对话框、关窗询问这些弹出层时热键让开（以前关窗询问开着时按空格会切换暂停）；
    // Esc 关对话框走 _handleEscape，在这之前
    if (MoKeyForward.popupAbove()) {
      return true;
    }
    final videoState = _getVideoPlayerState();
    return shouldBlockDesktopHotkeys(
      isLargeScreenModeActive: false,
      hasActiveOverlay: hasActiveOverlay,
      isEditableTextFocused: _isEditableTextFocused(),
      playerHotkeysSuppressed: videoState?.hotkeysSuppressed ?? false,
    );
  }

  bool _isShiftPressed() {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight) ||
        pressed.contains(LogicalKeyboardKey.shift);
  }

  bool _isShiftShortcutConfigured(String action, PhysicalKeyboardKey arrowKey) {
    final shortcut = _shortcuts[action];
    if (shortcut == null || !shortcut.contains('Shift+')) {
      return false;
    }
    final info = _parseKeyString(shortcut);
    if (info == null) {
      return false;
    }
    final modifierSet = info.modifiers.toSet();
    if (modifierSet.length != 1 ||
        !modifierSet.contains(HotKeyModifier.shift)) {
      return false;
    }
    return info.keyCode == arrowKey;
  }

  Future<void> _registerModuoHotkeys() async {
    final handlers = <String, void Function()>{
      'seek_backward_large': () => _seekBy(-moLargeSeekSeconds),
      'seek_forward_large': () => _seekBy(moLargeSeekSeconds),
      'toggle_mute': _handleToggleMute,
      'screenshot': _handleScreenshot,
      'screenshot_original': _handleScreenshotOriginal,
      'cycle_audio_track': _handleCycleAudioTrack,
      'cycle_subtitle_track': _handleCycleSubtitleTrack,
      'toggle_subtitles': _handleToggleSubtitles,
      'subtitle_delay_minus': () => _handleSubtitleDelay(-moSubtitleDelayStep),
      'subtitle_delay_plus': () => _handleSubtitleDelay(moSubtitleDelayStep),
      'subtitle_delay_reset': () => _handleSubtitleDelay(null),
      'toggle_always_on_top': _handleToggleAlwaysOnTop,
      'toggle_episode_panel': _handleToggleEpisodePanel,
      'toggle_settings_panel': _handleToggleSettingsPanel,
      'toggle_playback_stats': MoPlaybackStats.toggle,
    };
    for (final action in moHotkeyActions) {
      final handler = handlers[action.id];
      if (handler == null) continue;
      await _registerHotkey(action.id, action.label, handler);
    }
  }

  void _handleToggleEpisodePanel() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    MoPlayerUiBridge.toggleEpisodePanel();
  }

  void _handleToggleSettingsPanel() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    MoPlayerUiBridge.toggleSettingsPanel();
  }

  /// 摩多的播放层：「状态变了」的提示用左上角 OSD，不用提示条。
  /// 没有新播放层时照旧弹提示条。
  void _moNotice(String message, MoOsdIcon icon) {
    if (MoPlayerUiBridge.showOsd(MoOsdEvent.text(message, icon: icon))) return;
    _showHotkeyMessage(message);
  }

  void _showHotkeyMessage(String message) {
    final context = _context;
    if (context == null || !context.mounted || message.isEmpty) return;
    BlurSnackBar.show(context, message);
  }

  void _seekBy(int seconds) {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    videoState.seekTo(videoState.position + Duration(seconds: seconds), fast: true);
    _moShowSeekOsd(videoState, seconds.toDouble());
  }

  /// 摩多的播放层：快进快退在左上角出 OSD（「+5 秒  12:52」）。
  void _moShowSeekOsd(VideoPlayerState videoState, double seconds) {
    if (!MoPlayerUiBridge.active) return;
    MoPlayerUiBridge.showOsd(MoOsdEvent.seek(seconds, videoState.position));
  }

  void _handleToggleMute() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    unawaited(videoState.moToggleMute().then((muted) {
      if (MoPlayerUiBridge.showOsd(MoOsdEvent.muted(muted))) return;
      _showHotkeyMessage(muted ? '已静音' : '已取消静音');
    }));
  }

  void _handleScreenshot() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    // 当前内核截不到字幕（Erika）时按不带字幕截，存下的选择不动。
    unawaited(videoState
        .captureScreenshot(includeSubtitles: moScreenshotSubtitlesSupported() ? null : false)
        .then((path) {
      final context = _context;
      if (context == null || !context.mounted) return;
      // 摩多：「截图已保存」加「打开文件夹」，路径放悬停提示。
      moShowScreenshotResult(context, path);
    }));
  }

  void _handleScreenshotOriginal() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    unawaited(videoState.moCaptureOriginalScreenshot().then((path) {
      final context = _context;
      if (context == null || !context.mounted) return;
      moShowScreenshotResult(context, path, original: true);
    }));
  }

  void _handleCycleAudioTrack() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    unawaited(videoState.moCycleAudioTrack().then((label) {
      _moNotice(label == null ? '只有一条音轨' : '音轨：$label', MoOsdIcon.audio);
    }));
  }

  void _handleCycleSubtitleTrack() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    unawaited(videoState.moCycleSubtitleTrack().then((label) {
      if (label == null) {
        _moNotice('没有可用的字幕', MoOsdIcon.subtitles);
      } else {
        _moNotice(label.isEmpty ? '已关闭字幕' : '字幕：$label',
            MoOsdIcon.subtitles);
      }
    }));
  }

  void _handleToggleSubtitles() {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    unawaited(videoState.moToggleSubtitles().then((visible) {
      _moNotice(visible ? '已显示字幕' : '已隐藏字幕', MoOsdIcon.subtitles);
    }));
  }

  void _handleSubtitleDelay(double? delta) {
    final videoState = _getVideoPlayerState();
    if (videoState == null || !videoState.hasVideo) return;
    if (delta == null) {
      unawaited(videoState.moResetSubtitleDelays().then((_) {
        if (MoPlayerUiBridge.showOsd(const MoOsdEvent.subtitleDelay(0))) {
          return;
        }
        _showHotkeyMessage('字幕偏移 0.0 秒');
      }));
      return;
    }
    unawaited(videoState.moAdjustSubtitleDelay(delta).then((value) {
      if (MoPlayerUiBridge.showOsd(MoOsdEvent.subtitleDelay(value))) return;
      final sign = value > 0 ? '+' : '';
      _showHotkeyMessage('字幕偏移 $sign${value.toStringAsFixed(1)} 秒');
    }));
  }

  void _handleToggleAlwaysOnTop() {
    final videoState = _getVideoPlayerState();
    if (videoState == null) return;
    unawaited(videoState.moToggleAlwaysOnTop().then((pinned) {
      _moNotice(pinned ? '窗口已置顶' : '已取消置顶', MoOsdIcon.pin);
    }));
  }

  /// 摩多：全屏的第二个键 `F`。不存进键位表、不能在设置里改：底座一个动作只能
  /// 存一个键，不为它改存储。别的动作用了 `F` 时它让位（改键后会重新注册）。
  static bool moFullscreenBackupKeyAvailable(Map<String, String> shortcuts) =>
      !shortcuts.values.any((value) => value.trim().toUpperCase() == 'F');

  Future<void> _registerFullscreenBackupKey() async {
    if (!moFullscreenBackupKeyAvailable(_shortcuts)) return;
    try {
      final hotKey = HotKey(
        key: PhysicalKeyboardKey.keyF,
        scope: HotKeyScope.inapp,
      );
      await hotKeyManager.register(
        hotKey,
        keyDownHandler: (HotKey hotKey) {
          if (_shouldBlockHotkey()) return;
          _handleFullscreen();
        },
      );
      _registeredHotkeys.add(hotKey);
    } catch (e) {
      debugPrint('[HotkeyService] 注册全屏备用键 F 失败: $e');
    }
  }

  // 特别处理ESC键
  Future<void> _registerEscapeKey() async {
    try {
      final hotKey = HotKey(
        key: PhysicalKeyboardKey.escape,
        scope: HotKeyScope.inapp,
      );

      await hotKeyManager.register(
        hotKey,
        keyDownHandler: (HotKey hotKey) {
          ////debugPrint('[HotkeyService] ESC键被按下 - 退出全屏');
          _handleEscape();
        },
      );

      _registeredHotkeys.add(hotKey);
      ////debugPrint('[HotkeyService] 已注册ESC热键');
    } catch (e) {
      ////debugPrint('[HotkeyService] 注册ESC热键失败: $e');
    }
  }

  // 解析键位字符串
  _KeyInfo? _parseKeyString(String keyString) {
    ////debugPrint('[HotkeyService] 解析键位字符串: $keyString');
    PhysicalKeyboardKey? keyCode;
    List<HotKeyModifier> modifiers = [];

    // 处理组合键
    if (keyString.contains('+')) {
      final parts = keyString.split('+');
      final keyPart = parts.last.trim(); // 最后一部分是主键

      // 处理所有修饰键（除了最后一部分）
      for (int i = 0; i < parts.length - 1; i++) {
        final modifierPart = parts[i].trim();

        switch (modifierPart.toLowerCase()) {
          case 'shift':
            modifiers.add(HotKeyModifier.shift);
            break;
          case 'ctrl':
            modifiers.add(HotKeyModifier.control);
            break;
          case 'alt':
            modifiers.add(HotKeyModifier.alt);
            break;
          case 'meta':
            modifiers.add(HotKeyModifier.meta);
            break;
        }
      }

      // 解析主键
      keyCode = _getKeyCodeFromString(keyPart);
      ////debugPrint('[HotkeyService] 解析组合键: 修饰键=${modifiers.length}个, 主键=$keyPart, 解析结果=${keyCode != null ? "成功" : "失败"}');
    } else {
      // 单键
      keyCode = _getKeyCodeFromString(keyString);
      ////debugPrint('[HotkeyService] 解析单键: $keyString, 解析结果=${keyCode != null ? "成功" : "失败"}');
    }

    if (keyCode == null) {
      ////debugPrint('[HotkeyService] 键位解析失败: $keyString');
      return null;
    }

    return _KeyInfo(keyCode, modifiers);
  }

  // 将字符串转换为PhysicalKeyboardKey
  PhysicalKeyboardKey? _getKeyCodeFromString(String keyString) {
    ////debugPrint('[HotkeyService] _getKeyCodeFromString: 尝试解析键位字符串: "$keyString"');

    // 特殊键的映射
    switch (keyString) {
      case '空格':
        return PhysicalKeyboardKey.space;
      case 'Enter':
        return PhysicalKeyboardKey.enter;
      case '←':
        return PhysicalKeyboardKey.arrowLeft;
      case '→':
        return PhysicalKeyboardKey.arrowRight;
      case '↑':
        return PhysicalKeyboardKey.arrowUp;
      case '↓':
        return PhysicalKeyboardKey.arrowDown;
      case 'Esc':
        return PhysicalKeyboardKey.escape;
      case '+':
        return PhysicalKeyboardKey.equal;
      case '-':
        return PhysicalKeyboardKey.minus;
      case 'PageUp':
        return PhysicalKeyboardKey.pageUp;
      case 'PageDown':
        return PhysicalKeyboardKey.pageDown;
      case 'Home':
        return PhysicalKeyboardKey.home;
      case 'End':
        return PhysicalKeyboardKey.end;
      case 'Tab':
        return PhysicalKeyboardKey.tab;
      case '[':
        return PhysicalKeyboardKey.bracketLeft;
      case ']':
        return PhysicalKeyboardKey.bracketRight;
      case '退格':
        return PhysicalKeyboardKey.backspace;
      case 'Del':
        return PhysicalKeyboardKey.delete;
      case 'Caps':
        return PhysicalKeyboardKey.capsLock;
      case 'NumLock':
        return PhysicalKeyboardKey.numLock;
      case 'ScrollLock':
        return PhysicalKeyboardKey.scrollLock;
      case 'PrtSc':
        return PhysicalKeyboardKey.printScreen;
      case 'Ins':
        return PhysicalKeyboardKey.insert;
      case ';':
        return PhysicalKeyboardKey.semicolon;
      case '=':
        return PhysicalKeyboardKey.equal;
      case ',':
        return PhysicalKeyboardKey.comma;
      case '.':
        return PhysicalKeyboardKey.period;
      case '/':
        return PhysicalKeyboardKey.slash;
      case '`':
        return PhysicalKeyboardKey.backquote;
      case '[':
        return PhysicalKeyboardKey.bracketLeft;
      case '\\':
        return PhysicalKeyboardKey.backslash;
      case ']':
        return PhysicalKeyboardKey.bracketRight;
      case '\'':
        return PhysicalKeyboardKey.quote;

      // 单个字母键 (A-Z)
      case 'A':
        return PhysicalKeyboardKey.keyA;
      case 'B':
        return PhysicalKeyboardKey.keyB;
      case 'C':
        return PhysicalKeyboardKey.keyC;
      case 'D':
        return PhysicalKeyboardKey.keyD;
      case 'E':
        return PhysicalKeyboardKey.keyE;
      case 'F':
        return PhysicalKeyboardKey.keyF;
      case 'G':
        return PhysicalKeyboardKey.keyG;
      case 'H':
        return PhysicalKeyboardKey.keyH;
      case 'I':
        return PhysicalKeyboardKey.keyI;
      case 'J':
        return PhysicalKeyboardKey.keyJ;
      case 'K':
        return PhysicalKeyboardKey.keyK;
      case 'L':
        return PhysicalKeyboardKey.keyL;
      case 'M':
        return PhysicalKeyboardKey.keyM;
      case 'N':
        return PhysicalKeyboardKey.keyN;
      case 'O':
        return PhysicalKeyboardKey.keyO;
      case 'P':
        return PhysicalKeyboardKey.keyP;
      case 'Q':
        return PhysicalKeyboardKey.keyQ;
      case 'R':
        return PhysicalKeyboardKey.keyR;
      case 'S':
        return PhysicalKeyboardKey.keyS;
      case 'T':
        return PhysicalKeyboardKey.keyT;
      case 'U':
        return PhysicalKeyboardKey.keyU;
      case 'V':
        return PhysicalKeyboardKey.keyV;
      case 'W':
        return PhysicalKeyboardKey.keyW;
      case 'X':
        return PhysicalKeyboardKey.keyX;
      case 'Y':
        return PhysicalKeyboardKey.keyY;
      case 'Z':
        return PhysicalKeyboardKey.keyZ;

      // 数字键 (0-9)
      case '0':
        return PhysicalKeyboardKey.digit0;
      case '1':
        return PhysicalKeyboardKey.digit1;
      case '2':
        return PhysicalKeyboardKey.digit2;
      case '3':
        return PhysicalKeyboardKey.digit3;
      case '4':
        return PhysicalKeyboardKey.digit4;
      case '5':
        return PhysicalKeyboardKey.digit5;
      case '6':
        return PhysicalKeyboardKey.digit6;
      case '7':
        return PhysicalKeyboardKey.digit7;
      case '8':
        return PhysicalKeyboardKey.digit8;
      case '9':
        return PhysicalKeyboardKey.digit9;
    }

    // 功能键 (F1-F24)
    final functionKeyRegExp = RegExp(r'^F([0-9]{1,2})$');
    final functionKeyMatch = functionKeyRegExp.firstMatch(keyString);
    if (functionKeyMatch != null && functionKeyMatch.groupCount >= 1) {
      final number = int.tryParse(functionKeyMatch.group(1)!);
      if (number != null && number >= 1 && number <= 24) {
        switch (number) {
          case 1:
            return PhysicalKeyboardKey.f1;
          case 2:
            return PhysicalKeyboardKey.f2;
          case 3:
            return PhysicalKeyboardKey.f3;
          case 4:
            return PhysicalKeyboardKey.f4;
          case 5:
            return PhysicalKeyboardKey.f5;
          case 6:
            return PhysicalKeyboardKey.f6;
          case 7:
            return PhysicalKeyboardKey.f7;
          case 8:
            return PhysicalKeyboardKey.f8;
          case 9:
            return PhysicalKeyboardKey.f9;
          case 10:
            return PhysicalKeyboardKey.f10;
          case 11:
            return PhysicalKeyboardKey.f11;
          case 12:
            return PhysicalKeyboardKey.f12;
          case 13:
            return PhysicalKeyboardKey.f13;
          case 14:
            return PhysicalKeyboardKey.f14;
          case 15:
            return PhysicalKeyboardKey.f15;
          case 16:
            return PhysicalKeyboardKey.f16;
          case 17:
            return PhysicalKeyboardKey.f17;
          case 18:
            return PhysicalKeyboardKey.f18;
          case 19:
            return PhysicalKeyboardKey.f19;
          case 20:
            return PhysicalKeyboardKey.f20;
          case 21:
            return PhysicalKeyboardKey.f21;
          case 22:
            return PhysicalKeyboardKey.f22;
          case 23:
            return PhysicalKeyboardKey.f23;
          case 24:
            return PhysicalKeyboardKey.f24;
        }
      }
    }

    // 小键盘数字键
    final numpadRegExp = RegExp(r'^Num\s+([0-9])$');
    final numpadMatch = numpadRegExp.firstMatch(keyString);
    if (numpadMatch != null && numpadMatch.groupCount >= 1) {
      final number = int.tryParse(numpadMatch.group(1)!);
      if (number != null && number >= 0 && number <= 9) {
        switch (number) {
          case 0:
            return PhysicalKeyboardKey.numpad0;
          case 1:
            return PhysicalKeyboardKey.numpad1;
          case 2:
            return PhysicalKeyboardKey.numpad2;
          case 3:
            return PhysicalKeyboardKey.numpad3;
          case 4:
            return PhysicalKeyboardKey.numpad4;
          case 5:
            return PhysicalKeyboardKey.numpad5;
          case 6:
            return PhysicalKeyboardKey.numpad6;
          case 7:
            return PhysicalKeyboardKey.numpad7;
          case 8:
            return PhysicalKeyboardKey.numpad8;
          case 9:
            return PhysicalKeyboardKey.numpad9;
        }
      }
    }

    // 小键盘其他键
    switch (keyString) {
      case 'Num /':
        return PhysicalKeyboardKey.numpadDivide;
      case 'Num *':
        return PhysicalKeyboardKey.numpadMultiply;
      case 'Num -':
        return PhysicalKeyboardKey.numpadSubtract;
      case 'Num +':
        return PhysicalKeyboardKey.numpadAdd;
      case 'Num Enter':
        return PhysicalKeyboardKey.numpadEnter;
      case 'Num .':
        return PhysicalKeyboardKey.numpadDecimal;
    }

    debugPrint("[HotkeyService] 未知的键位字符串: '$keyString'");
    return null;
  }

  // 获取VideoPlayerState实例
  VideoPlayerState? _getVideoPlayerState() {
    if (_context == null) {
      ////debugPrint('[HotkeyService] 上下文为空，无法获取VideoPlayerState');
      return null;
    }

    try {
      return Provider.of<VideoPlayerState>(_context!, listen: false);
    } catch (e) {
      ////debugPrint('[HotkeyService] 获取VideoPlayerState失败: $e');
      return null;
    }
  }

  // 热键处理函数
  void _handlePlayPause() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.togglePlayPause();
    }
  }

  void _handleFullscreen() {
    final windowService = DesktopPlayerWindowService.instance;
    if (windowService.isPlayerDetached) {
      unawaited(windowService.toggleDetachedFullscreen());
      return;
    }
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.toggleFullscreen();
    }
  }

  void _handleRewind() {
    if (_isShiftPressed() &&
        _isShiftShortcutConfigured(
          'previous_episode',
          PhysicalKeyboardKey.arrowLeft,
        )) {
      _handlePreviousEpisode();
      return;
    }
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.seekBackwardByStep();
      _moShowSeekOsd(videoState, -videoState.seekStepSeconds);
    }
  }

  void _handleForward() {
    if (_isShiftPressed() &&
        _isShiftShortcutConfigured(
          'next_episode',
          PhysicalKeyboardKey.arrowRight,
        )) {
      _handleNextEpisode();
      return;
    }
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.seekForwardByStep();
      _moShowSeekOsd(videoState, videoState.seekStepSeconds);
    }
  }

  void _handleToggleDanmaku() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      unawaited(videoState.moToggleDanmakuVisible());
    }
  }

  void _changePlaybackRate(double? delta) {
    final state = _getVideoPlayerState();
    if (state == null || !state.hasVideo) return;
    // 摩多：倍速只有五档（moSpeedPresets），加减一次走一档
    final rate = delta == null ? 1.0 : moSpeedStepped(state.playbackRate, up: delta > 0);
    unawaited(state.setPlaybackRate(rate).then((_) {
      MoPlayerUiBridge.showOsd(MoOsdEvent.speed(state.playbackRate));
    }));
  }

  void _handleVolumeUp() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.increaseVolume();
    }
  }

  void _handleVolumeDown() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.decreaseVolume();
    }
  }

  void _handlePreviousEpisode() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.playPreviousEpisode();
    }
  }

  void _handleNextEpisode() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.playNextEpisode();
    }
  }

  void _handleSendDanmaku() {
    ////debugPrint('[HotkeyService] 处理发送弹幕快捷键');

    // 先检查是否已经有弹幕对话框在显示
    final dialogManager = DanmakuDialogManager();

    // 如果已经在显示弹幕对话框，则关闭它，否则显示新对话框
    if (!dialogManager.handleSendDanmakuHotkey()) {
      // 对话框未显示，显示新对话框
      final videoState = _getVideoPlayerState();
      if (videoState != null) {
        videoState.showSendDanmakuDialog();
      }
    }
  }

  void _handleSkip() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      // 摩多：S 是「跳过片头片尾」。在片头或片尾区间里就跳到
      // 区间结尾；不在区间里照底座原来的做法，按「跳过时间」往后跳。
      if (videoState.hasActiveSkipSegment) {
        unawaited(videoState.skipCurrentSegment());
        return;
      }
      videoState.skip();
      // OSD 写实际跳了多少秒（「+90 秒」）。
      _moShowSeekOsd(videoState, videoState.skipSeconds.toDouble());
    }
  }

  void _handleStepForward() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.stepForward();
    }
  }

  void _handleStepBackward() {
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.stepBackward();
    }
  }

  void _handleResizeToVideo() {
    final windowService = DesktopPlayerWindowService.instance;
    if (windowService.isPlayerDetached) {
      unawaited(windowService.resizeDetachedWindowToVideo());
      return;
    }
    final videoState = _getVideoPlayerState();
    if (videoState != null) {
      videoState.resizeWindowToVideoSize();
    }
  }

  void _handleTogglePictureInPicture() {
    final windowService = DesktopPlayerWindowService.instance;
    if (!DesktopPlayerWindowService.isFeatureEnabled) return;

    if (windowService.isPlayerDetached) {
      debugPrint('[HotkeyService] 切换画中画: 当前播放器已在独立窗口');
      unawaited(windowService.togglePictureInPicture());
      return;
    }

    final context = _context;
    final videoState = _getVideoPlayerState();
    if (context == null || videoState == null || !videoState.hasVideo) return;
    debugPrint('[HotkeyService] 切换画中画: 从主窗口拆离并进入画中画');
    unawaited(
      windowService.detachAndEnterPictureInPicture(context, videoState),
    );
  }

  void _handleToggleDetachedPlayer() {
    final windowService = DesktopPlayerWindowService.instance;
    if (!DesktopPlayerWindowService.isFeatureEnabled) return;

    if (windowService.isPlayerDetached) {
      debugPrint('[HotkeyService] 切换独立窗口: 将播放器移回主窗口');
      unawaited(windowService.returnPlayerToMain());
      return;
    }

    final context = _context;
    final videoState = _getVideoPlayerState();
    if (context == null || videoState == null || !videoState.hasVideo) return;
    debugPrint('[HotkeyService] 切换独立窗口: 将播放器移入独立窗口');
    unawaited(windowService.detachPlayer(context, videoState));
  }

  // 摩多：按住快进 / 快退键是连续跳（和 mpv 本体按住方向键一样），不是临时倍速。
  // 按下先跳一次，按住 [_repeatDelay] 后每 [_repeatEvery] 再跳一次，松开停。热键库吞掉了按键的自动重复，这里自己计时。
  static const Duration _repeatDelay = Duration(milliseconds: 300);
  static const Duration _repeatEvery = Duration(milliseconds: 100);

  // 注册快进热键（按住连续跳）
  Future<void> _registerForwardHotkeyWithLongPress() =>
      _registerRepeatingSeekHotkey('forward', _handleForward);

  // 注册快退热键（按住连续退）
  Future<void> _registerRewindHotkeyWithRepeat() =>
      _registerRepeatingSeekHotkey('rewind', _handleRewind);

  Future<void> _registerRepeatingSeekHotkey(String action, VoidCallback handler) async {
    _actionHandlers[action] = handler;
    final keyString = _shortcuts[action];
    if (keyString == null || keyString.isEmpty) {
      return;
    }

    final keyInfo = _parseKeyString(keyString);
    if (keyInfo == null) {
      return;
    }

    try {
      final hotKey = HotKey(
        key: keyInfo.keyCode,
        modifiers: keyInfo.modifiers,
        scope: HotKeyScope.inapp,
      );

      await hotKeyManager.register(
        hotKey,
        keyDownHandler: (HotKey hotKey) {
          _stopSeekRepeat();
          if (_shouldBlockHotkey()) {
            return;
          }
          handler();
          // Shift+方向键是上一集 / 下一集时不连发
          if (_isShiftPressed()) return;
          _seekRepeatTimer = Timer(_repeatDelay, () {
            _seekRepeatTimer = Timer.periodic(_repeatEvery, (_) {
              if (_shouldBlockHotkey()) {
                _stopSeekRepeat();
                return;
              }
              handler();
            });
          });
        },
        // 松开时不管 block 与否都停，免得 keyUp 被吞掉后一直跳
        keyUpHandler: (HotKey hotKey) => _stopSeekRepeat(),
      );

      _registeredHotkeys.add(hotKey);
    } catch (e) {
      ////debugPrint('[HotkeyService] 注册快进快退热键失败: $e');
    }
  }

  void _stopSeekRepeat() {
    _seekRepeatTimer?.cancel();
    _seekRepeatTimer = null;
  }

  void _handleEscape() {
    // 摩多：mpv 接管、播放层显示时 Esc 也交给 mpv（MoKeyForward：runner 的圆形收起）
    if (MoKeyForward.active) {
      return;
    }
    // 摩多的播放层：Esc 先关菜单和面板，全屏时退出全屏，否则离开播放层。
    // 它自己判断输入框焦点。
    if (!_isLargeScreenModeActive && MoPlayerUiBridge.handleEscape()) {
      return;
    }
    if (_shouldBlockHotkey()) {
      return;
    }
    final windowService = DesktopPlayerWindowService.instance;
    final detachedWindow = windowService.activeWindow;
    if (windowService.isPlayerDetached &&
        detachedWindow != null &&
        detachedWindow.isFullscreen) {
      unawaited(detachedWindow.setFullscreen(false));
      return;
    }
    final videoState = _getVideoPlayerState();
    if (videoState != null && videoState.isFullscreen) {
      videoState.toggleFullscreen();
    }
  }

  // 更新快捷键
  Future<void> updateShortcut(String action, String shortcut) async {
    ////debugPrint('[HotkeyService] 更新快捷键: $action -> $shortcut');
    _shortcuts[action] = shortcut;
    await saveShortcuts();
    if (!hasActiveOverlay) {
      await registerAllHotkeys(); // 重新注册所有热键
    }
    notifyListeners(); // 通知监听者
  }

  // 获取所有快捷键配置
  Map<String, String> get allShortcuts => Map.unmodifiable(_shortcuts);

  // 获取指定动作的快捷键文本
  String getShortcutText(String action) {
    return _shortcuts[action] ?? '';
  }

  // 格式化动作和快捷键
  String formatActionWithShortcut(String action, String shortcut) {
    return '$action ($shortcut)';
  }

  // 清理资源
  @override
  Future<void> dispose() async {
    _stopSeekRepeat();
    if (_supportsHotkeys) {
      await hotKeyManager.unregisterAll();
    }
    _registeredHotkeys.clear();
    super.dispose();
  }
}

// 用于存储键位信息的辅助类
class _KeyInfo {
  final PhysicalKeyboardKey keyCode;
  final List<HotKeyModifier> modifiers;

  _KeyInfo(this.keyCode, this.modifiers);
}
