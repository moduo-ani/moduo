/// 摩多外框里「打开设置」的总入口。
///
/// 外框（`MoShell`）启动时注册 [handler]；底座里别处打开设置的地方
/// （`UnifiedAppViewPresenter.show(viewId: settings)`，比如媒体库里的「远程访问」
/// 按钮）先问这里，注册了就打开画布里的新设置页，不再弹旧的设置对话框。
abstract final class MoSettingsRouter {
  static void Function(String? unifiedEntryId)? _handler;
  static void Function(String appPageId)? _leave;

  static void register(
    void Function(String? unifiedEntryId) handler, {
    void Function(String appPageId)? leave,
  }) {
    _handler = handler;
    _leave = leave;
  }

  static void unregister(void Function(String? unifiedEntryId) handler) {
    // 方法拆下来的函数每次都是新对象，只能用 == 比。
    if (_handler == handler) {
      _handler = null;
      _leave = null;
    }
  }

  /// 打开设置；[unifiedEntryId] 是底座的设置条目 id（可以为空）。没有注册时
  /// 返回 false，调用方照旧弹底座的对话框。
  static bool open([String? unifiedEntryId]) {
    final handler = _handler;
    if (handler == null) return false;
    handler(unifiedEntryId);
    return true;
  }

  /// 从设置页去外框的某一页（`AppPageIds`），设置页让开；已经停在那一页也照样
  /// 关掉设置。没有注册时返回 false。
  static bool leaveTo(String appPageId) {
    final leave = _leave;
    if (leave == null) return false;
    leave(appPageId);
    return true;
  }
}
