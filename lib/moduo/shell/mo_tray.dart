import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';

/// 托盘的文字。
abstract final class MoTrayText {
  static const open = '打开摩多';
  static const quit = '退出';

  /// 下载器在运行、里面有任务时：后果在点之前看得到，不弹确认框。
  static const quitStopsSeeding = '退出（停止下载和做种）';

  /// 鼠标停在托盘图标上的提示第一行：「摩多」，测试配置「摩多 [test]」。
  static String get title => MoProfile.windowTitle('摩多');

  /// 下载器在运行、里面有任务时多第二行，写法和下载页中栏那一行一样（「↓ 3.2 MB/s · ↑ 1.1 MB/s」）。
  static String tooltip([String? speeds]) => speeds == null ? title : '$title\n$speeds';

  /// 退出途中、等下载器正常存完退出的那几秒（图标留着、菜单禁用）的提示。
  static String quittingTooltip({required bool downloader}) =>
      '$title\n${downloader ? '正在退出，保存下载进度' : '正在退出'}';
}

/// 托盘菜单里的一项。[key] 为空的是分隔线；[enabled] 为 false 时灰着点不了。
@immutable
class MoTrayItem {
  const MoTrayItem(this.key, this.label, {this.enabled = true});
  const MoTrayItem.separator()
      : key = '',
        label = '',
        enabled = false;

  final String key;
  final String label;
  final bool enabled;

  bool get isSeparator => key.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is MoTrayItem && other.key == key && other.label == label && other.enabled == enabled;

  @override
  int get hashCode => Object.hash(key, label, enabled);

  @override
  String toString() => isSeparator ? '---' : '$label${enabled ? '' : '（灰）'}';
}

/// 托盘右键菜单：「打开摩多」；「退出」。[hasTasks]：下载器在运行、里面有任务。[quitting]：点了退出、
/// 正在等下载器退出，两项都禁用。
List<MoTrayItem> moTrayMenu({bool hasTasks = false, bool quitting = false}) => [
      MoTrayItem('show', MoTrayText.open, enabled: !quitting),
      const MoTrayItem.separator(),
      MoTrayItem('exit', hasTasks ? MoTrayText.quitStopsSeeding : MoTrayText.quit, enabled: !quitting),
    ];
