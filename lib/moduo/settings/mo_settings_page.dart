import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';

/// 设置页各分类的 id。
abstract final class MoSettingsPageIds {
  static const String appearance = 'appearance';
  static const String language = 'language';
  static const String player = 'player';
  static const String subtitles = 'subtitles';
  static const String danmaku = 'danmaku';
  static const String shortcuts = 'shortcuts';
  static const String externalPlayer = 'external_player';
  static const String sources = 'sources';
  static const String storage = 'storage';
  static const String backup = 'backup';
  static const String downloader = 'downloader';

  /// 下载的速度、连接。
  static const String speed = 'download_speed';
  static const String connection = 'download_connection';

  /// 反吸血。
  static const String antiLeech = 'anti_leech';

  /// 订阅和自动下载。和 `moSubscriptionSettingsId` 是同一个。
  static const String subscriptions = 'subscriptions';
  static const String network = 'network';
  static const String remoteAccess = 'remote_access';
  static const String labs = 'labs';
  static const String plugins = 'plugins';
  static const String developer = 'developer';
  static const String about = 'about';

  /// 底座的设置条目 id（别处「打开设置的某一页」用的）→ 这里的分类。
  static String fromUnifiedEntry(String? entryId) {
    // 摩多自己的分类 id（底座没有对应条目的，比如下载的速度、连接）直接用。
    if (entryId == speed || entryId == connection || entryId == antiLeech) return entryId!;
    switch (entryId) {
      case UnifiedSettingEntryIds.language:
        return language;
      // 底座「通用」的项都在外观的「窗口」组里（没有内容的分类不出现）。
      case UnifiedSettingEntryIds.general:
        return appearance;
      case UnifiedSettingEntryIds.storage:
        return storage;
      case UnifiedSettingEntryIds.network:
        return network;
      case UnifiedSettingEntryIds.backupRestore:
        return backup;
      case UnifiedSettingEntryIds.player:
        return player;
      case UnifiedSettingEntryIds.danmaku:
        return danmaku;
      case UnifiedSettingEntryIds.externalPlayer:
        return externalPlayer;
      case UnifiedSettingEntryIds.shortcuts:
        return shortcuts;
      case UnifiedSettingEntryIds.remoteAccess:
        return remoteAccess;
      case UnifiedSettingEntryIds.remoteMediaLibrary:
        return sources;
      case UnifiedSettingEntryIds.downloader:
        return downloader;
      case subscriptions:
        return subscriptions;
      case UnifiedSettingEntryIds.developerOptions:
        return developer;
      case UnifiedSettingEntryIds.labs:
        return labs;
      case UnifiedSettingEntryIds.plugins:
        return plugins;
      case UnifiedSettingEntryIds.about:
        return about;
      default:
        return appearance;
    }
  }
}

/// 分类列里的一项。
class MoSettingsNavItem {
  const MoSettingsNavItem(this.id, this.label, this.icon, {this.enabled = true});

  final String id;
  final String label;
  final IconData icon;

  /// 还没做好的先置灰。
  final bool enabled;
}

/// 分类按「要做的事」分六组。底座没有对应功能的分类
/// （「资源站」）不出现。
const List<(String, List<MoSettingsNavItem>)> moSettingsNav =
    <(String, List<MoSettingsNavItem>)>[
  ('常规', <MoSettingsNavItem>[
    MoSettingsNavItem(MoSettingsPageIds.appearance, '外观', Icons.palette_outlined),
    MoSettingsNavItem(MoSettingsPageIds.language, '语言', Icons.translate_rounded),
  ]),
  ('播放', <MoSettingsNavItem>[
    MoSettingsNavItem(
        MoSettingsPageIds.player, '播放器', Icons.play_circle_outline_rounded),
    MoSettingsNavItem(MoSettingsPageIds.subtitles, '字幕', Icons.subtitles_outlined),
    MoSettingsNavItem(
        MoSettingsPageIds.danmaku, '弹幕', Icons.chat_bubble_outline_rounded),
    MoSettingsNavItem(MoSettingsPageIds.shortcuts, '快捷键', Icons.keyboard_outlined),
    MoSettingsNavItem(
        MoSettingsPageIds.externalPlayer, '外部播放器', Icons.open_in_new_rounded),
  ]),
  ('媒体库', <MoSettingsNavItem>[
    MoSettingsNavItem(MoSettingsPageIds.sources, '媒体来源', Icons.dns_outlined),
    MoSettingsNavItem(MoSettingsPageIds.storage, '存储', Icons.folder_outlined),
    MoSettingsNavItem(MoSettingsPageIds.backup, '备份和恢复', Icons.backup_outlined),
  ]),
  ('下载', <MoSettingsNavItem>[
    MoSettingsNavItem(
        MoSettingsPageIds.downloader, '下载器', Icons.download_outlined),
    MoSettingsNavItem(MoSettingsPageIds.speed, '速度', Icons.speed_rounded),
    MoSettingsNavItem(MoSettingsPageIds.connection, '连接', Icons.hub_outlined),
    MoSettingsNavItem(MoSettingsPageIds.antiLeech, '反吸血', Icons.shield_outlined),
    MoSettingsNavItem(
        MoSettingsPageIds.subscriptions, '订阅', Icons.notifications_outlined),
  ]),
  ('网络', <MoSettingsNavItem>[
    MoSettingsNavItem(MoSettingsPageIds.network, '在线服务', Icons.wifi_rounded),
    MoSettingsNavItem(MoSettingsPageIds.remoteAccess, '远程访问', Icons.lan_outlined),
  ]),
  ('其他', <MoSettingsNavItem>[
    MoSettingsNavItem(MoSettingsPageIds.labs, '实验室', Icons.science_outlined),
    if (ModuoServices.pluginsSettingsEnabled)
      MoSettingsNavItem(MoSettingsPageIds.plugins, '插件', Icons.extension_outlined),
    MoSettingsNavItem(MoSettingsPageIds.developer, '开发者选项', Icons.code_rounded),
    MoSettingsNavItem(MoSettingsPageIds.about, '关于摩多', Icons.info_outlined),
  ]),
];

/// 设置分类行首的图标：装饰性强调清单用户还没定，照现在的规范画；
/// 要拿掉时改成 false。
const bool moSettingsNavIcons = true;

/// 设置页：外框里一个正常的入口。分类在中栏（`MoMiddleColumn`，宽 256、窗口小于 1100
/// 时 224，能收起），这一类的设置项在右栏。
class MoSettingsPage extends StatefulWidget {
  const MoSettingsPage({
    super.key,
    this.initialPage = MoSettingsPageIds.appearance,
    this.onEnterLargeScreen,
    this.pageBuilder = moBuildSettingsPage,
    this.onPageChanged,
  });

  final String initialPage;

  /// 外观里的「大屏幕模式 · 进入」；平台不支持时为 null。
  final VoidCallback? onEnterLargeScreen;

  /// 测试时可以换掉各分类的内容。
  final Widget Function(BuildContext context, String pageId, MoSettingsContext ctx)
      pageBuilder;

  /// 换了分类（外框记进历史）。
  final ValueChanged<String>? onPageChanged;

  @override
  State<MoSettingsPage> createState() => MoSettingsPageState();
}

/// 各分类页面可以用到的外部动作。
class MoSettingsContext {
  const MoSettingsContext({this.onEnterLargeScreen, required this.openPage});

  final VoidCallback? onEnterLargeScreen;
  final ValueChanged<String> openPage;
}

class MoSettingsPageState extends State<MoSettingsPage> {
  late String _page = widget.initialPage;

  String get currentPage => _page;

  @override
  void didUpdateWidget(covariant MoSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPage != widget.initialPage) {
      _page = widget.initialPage;
    }
  }

  void openPage(String id) {
    if (id == _page) return;
    setState(() => _page = id);
    widget.onPageChanged?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final ctx = MoSettingsContext(
      onEnterLargeScreen: widget.onEnterLargeScreen,
      openPage: openPage,
    );
    // 「反吸血」那一行行尾的灰字：未开启 / 有更新。
    final al = MoAntiLeech.instance;
    // 「下载器」那一行：知道有新版本以后写「有更新」（单独更新，照反吸血）。
    final qc = MoQbitComponent.instance;
    return MoSplitView(
      middle: ListenableBuilder(
        listenable: Listenable.merge([al, qc, MoAppUpdates.instance]),
        builder: (context, _) => MoMiddleColumn(
        title: '设置',
        children: [
          for (final (group, items) in moSettingsNav)
            MoMiddleGroup(
              label: group,
              children: [
                for (final item in items)
                  MoMiddleRow(
                    key: ValueKey('mo-settings-nav-${item.id}'),
                    label: item.label,
                    icon: moSettingsNavIcons ? item.icon : null,
                    selected: item.id == _page,
                    trailingText: item.id == MoSettingsPageIds.antiLeech
                        ? al.navTrailing
                        : item.id == MoSettingsPageIds.downloader
                            ? qc.navTrailing
                            // 「关于摩多」：知道摩多有新版本以后写「有更新」（照反吸血）
                            : item.id == MoSettingsPageIds.about
                                ? MoAppUpdates.instance.navTrailing
                                : null,
                    onTap: item.enabled ? () => openPage(item.id) : null,
                  ),
              ],
            ),
        ],
        ),
      ),
      right: KeyedSubtree(
        key: ValueKey('mo-settings-page-$_page'),
        child: widget.pageBuilder(context, _page, ctx),
      ),
    );
  }
}
