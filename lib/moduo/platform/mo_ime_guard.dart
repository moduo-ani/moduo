import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 中文输入法下快捷键失灵的修正。
///
/// 中文输入法处于中文模式时，Windows 把字母键、`[` `]`、退格等先交给输入法，
/// 窗口收到的是 `VK_PROCESSKEY`，Flutter 不把它当成按键事件，播放器的快捷键
/// 就全部失灵。做法：**没有文本输入框获得焦点时，关掉摩多窗口的输入法上下文**；
/// 一旦有输入框（搜索、发弹幕、设置里的输入等）获得焦点就恢复。
///
/// 只作用于摩多自己的窗口（原生侧 `ImmAssociateContextEx`，见
/// `windows/runner/moduo_ime.cpp`），不改系统的输入法设置；切到别的程序时
/// 输入法照常。副作用：没有输入框获得焦点时，任务栏的输入法指示对摩多窗口
/// 显示为不可用（这时本来也没有地方可以打字）。
abstract final class MoImeGuard {
  static const MethodChannel _channel = MethodChannel('moduo/ime');

  static bool _installed = false;
  static bool? _enabled;

  /// 测试或诊断用：当前给原生侧下发的状态（null 表示还没下发过）。
  @visibleForTesting
  static bool? get debugEnabled => _enabled;

  static bool get _supported => !kIsWeb && Platform.isWindows;

  /// 开始跟随焦点切换输入法上下文。可以重复调用。
  static void install() {
    if (_installed || !_supported) return;
    _installed = true;
    FocusManager.instance.addListener(_sync);
    _sync();
  }

  static void _sync() {
    final want = isEditableTextFocused(FocusManager.instance.primaryFocus);
    if (_enabled == want) return;
    _enabled = want;
    unawaited(
      _channel
          .invokeMethod<bool>('setEnabled', <String, Object>{'enabled': want})
          .catchError((Object e) {
        debugPrint('[MoImeGuard] 切换输入法上下文失败: $e');
        return false;
      }),
    );
  }

  /// 焦点是不是在一个文本输入框里。
  static bool isEditableTextFocused(FocusNode? node) {
    final context = node?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    return context.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}
