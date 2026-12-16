/// 外框窗口的最大化状态（标题条上「最大化 / 还原」按钮用）。
///
/// window_manager 在 Windows 上的状态机（`window_manager_plugin.cpp` 的 WM_SIZE）有个漏洞：最大化时进全屏，
/// 退出全屏后窗口回到最大化，那一下的 SIZE_MAXIMIZED 被它吞掉（它还停在「全屏」）；之后把窗口还原，它报的是
/// `leave-full-screen` 而不是 `unmaximize`，于是外框以为窗口还是最大化，标题条按钮一直显示「还原」。
/// 这几个事件之后不信事件本身，重新问一次窗口。
const Set<String> moRecheckMaximizedEvents = {
  'enter-full-screen',
  'leave-full-screen',
  'maximize',
  'unmaximize',
  'restore',
};

/// [eventName] 之后要不要重新问窗口是不是最大化；要的话问 [isMaximized]，返回结果，不要就返回 null。
Future<bool?> moRecheckMaximized(String eventName, Future<bool> Function() isMaximized) async {
  if (!moRecheckMaximizedEvents.contains(eventName)) return null;
  return isMaximized();
}
