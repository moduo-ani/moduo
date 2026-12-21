import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';

/// 设置 › 弹幕的四个页签。
enum MoDanmakuSettingsTab {
  style('样式'),
  position('位置和速度'),
  block('屏蔽'),
  source('来源');

  const MoDanmakuSettingsTab(this.label);

  final String label;

  /// 别处点名要看的页签；那一页拿走以后清空。平常进来停在「样式」。
  static final ValueNotifier<MoDanmakuSettingsTab?> wanted = ValueNotifier<MoDanmakuSettingsTab?>(null);

  /// 打开设置 › 弹幕，停在 [tab]。
  static void open(MoDanmakuSettingsTab tab) {
    wanted.value = tab;
    if (!MoSettingsRouter.open(MoSettingsPageIds.danmaku)) wanted.value = null;
  }
}
