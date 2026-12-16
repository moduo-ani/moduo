import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 摩多对底座联网功能的统一开关。
///
/// 底座（NipaPlay-Reload）有不少功能直接连上游作者运营的服务器：
/// 弹弹play 网关（香港域名 / 国内 IP）、每日随机推荐、日志分享、翻译、
/// 上游 GitHub 仓库的更新检查和插件市场。摩多是独立产品，默认一律不连。
///
/// 各调用点只在这里取判断，不改上游文件的结构，方便以后跟进上游修复。
class ModuoServices {
  ModuoServices._();

  /// 开发者选项里「使用 NipaPlay 上游网关（仅供个人测试）」的存储键。
  ///
  /// 摩多有了自己的弹幕服务后会移除这个开关。
  static const String upstreamGatewayKey = 'moduo_use_upstream_gateway';

  /// 更新检查：底座查的是上游仓库的发布，摩多还没有自己的发布渠道，固定关闭。
  static const bool updateCheckEnabled = false;

  /// 插件市场：读的是上游的插件仓库，固定关闭（本地导入和内置插件不受影响）。
  static const bool pluginMarketEnabled = false;

  /// 设置导航里的「插件」：现在只有两个过滤弹幕的内置插件，摩多不显示弹幕，开关看不到效果，先不显示。
  /// 功能和数据留着，弹幕阶段打开。
  static const bool pluginsSettingsEnabled = false;

  /// 「移入独立窗口」和画中画（靠独立窗口实现）：在 Windows 上点了会卡死，
  /// 先隐藏入口和快捷键，代码留着。查清之后再打开。
  static const bool detachedPlayerWindowEnabled = false;

  /// 发弹幕（快捷键 `C`、底座的发送对话框）：要登录弹弹play，摩多不做，
  /// 不注册，设置的快捷键页也不列。
  static const bool danmakuHotkeysEnabled = false;

  /// 弹幕开关（快捷键 `D`、控制条上的弹幕键）：打开。
  static const bool danmakuToggleEnabled = true;

  /// 续播位置：播放器取上次播到哪时先问摩多（按集、按文件另存的那份进度），返回 null 再照底座原来的找。
  /// `MoPlayProgressStore.attach` 装上。
  static Future<int?> Function(String path)? resumePosition;

  /// 在线弹幕：正式版之前不做。关着时 Windows 上起播只找本机和 WebDAV 视频旁的同名
  /// 弹幕文件，不走底座的在线识别和取弹幕（那条路本来也被网关开关挡着，这里连状态提示都不出）。
  static const bool onlineDanmakuEnabled = false;

  /// 现在这个平台上走不走在线弹幕（只管 Windows，其他平台照底座原样）。
  static bool get onlineDanmakuAllowed =>
      debugOnlineDanmakuAllowed ?? (onlineDanmakuEnabled || kIsWeb || !Platform.isWindows);

  /// 测试用：覆盖 [onlineDanmakuAllowed]。
  @visibleForTesting
  static bool? debugOnlineDanmakuAllowed;

  /// 弹幕阶段之前不为弹幕做任何等待（DFM+ 的「先灌字形再播」等）。
  static const bool danmakuStageEnabled = false;

  /// 识别（「这是哪部番、哪一集」）挡不挡播放。摩多定为不挡：视频能播就播，
  /// 识别在后台做。设成 true 时照底座的「快速开始播放」设置走。
  static const bool recognitionBlocksPlayback = false;

  /// 底座启动时的自动「智能刷新」（`ScanService.startStartupRefresh`）。摩多关掉：
  /// 摩多的媒体库只扫用户勾选的目录、只在手动触发时扫
  /// （`moduo/library/`），底座这条每次启动都会把本机媒体库文件夹重扫一遍。
  /// 只管 Windows（摩多的平台），其他平台照底座原样。代码留着。
  static const bool baseStartupLibraryRefreshEnabled = false;

  /// 弹弹play 用户账号：登录、注册、账号信息、收藏和观看进度同步、令牌续期、
  /// 弹弹play 绑定的 Bangumi 授权。摩多不用（可以用弹弹play
  /// 的弹幕，但不登录它的账号）。关着时已经存着的弹弹play 令牌不读、不发，
  /// 也不在备份里导出；个人中心不显示弹弹play 那一栏。弹幕接口的调用代码留着，
  /// 弹幕阶段走不需要用户登录的方式。只管 Windows（摩多的平台），其他平台照底座原样。
  static const bool dandanplayAccountEnabled = false;

  /// 底座内置的 BT 引擎（librqbit）。摩多的下载页接 qBittorrent，内置引擎
  /// 默认关：不建会话，所以不起 DHT、LSD 组播，不上传、不做种，也不监听端口。它只在
  /// 底座的下载页打开时启动，摩多外框把那一页换成了自己的（`mo_shell.dart` 的
  /// `_pageAt`），设置里也没有它的开关。代码留着，其他界面照底座原样。
  static const bool builtInTorrentEngineEnabled = false;

  /// 现在这个平台上用不用弹弹play 账号（见 [dandanplayAccountEnabled]）。
  static bool get dandanplayAccountAllowed =>
      debugDandanplayAccountAllowed ??
      (dandanplayAccountEnabled || kIsWeb || !Platform.isWindows);

  /// 一次性清掉以前存着的弹弹play 账号（摩多不用弹弹play 账号）。做过就记下，
  /// 以后不再做；允许用账号的平台不动。
  static const String dandanplayAccountClearedKey = 'moduo_dandanplay_account_cleared_v1';

  /// 弹弹play 账号在存储里的键（和 `DandanplayService.clearLoginInfo` 删的一样）。
  static const List<String> dandanplayAccountKeys = [
    'dandanplay_token',
    'dandanplay_username',
    'dandanplay_screenname',
    'dandanplay_logged_in',
    'last_token_renew_time',
    'dandanplay_linked_bangumi_account',
    'dandanplay_login_timestamp',
  ];

  /// 启动时调用：不用弹弹play 账号时，把存着的账号信息删掉一次。返回这次删了几个键。
  static Future<int> clearStoredDandanplayAccountOnce() async {
    if (dandanplayAccountAllowed) return 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(dandanplayAccountClearedKey) ?? false) return 0;
      var removed = 0;
      for (final key in dandanplayAccountKeys) {
        if (prefs.containsKey(key)) {
          await prefs.remove(key);
          removed++;
        }
      }
      await prefs.setBool(dandanplayAccountClearedKey, true);
      return removed;
    } catch (e) {
      debugPrint('[ModuoServices] 清弹弹play 账号失败: $e');
      return 0;
    }
  }

  /// 测试用：底座里测弹弹play 登录、续期的用例照其他平台的样子跑。
  @visibleForTesting
  static bool? debugDandanplayAccountAllowed;

  /// 上游网关开关的当前值，供界面同步读取（启动时由 [load] 填好）。
  static final ValueNotifier<bool> upstreamGatewayNotifier =
      ValueNotifier<bool>(false);

  /// 同步读取上游网关开关。未加载时为 false（即默认关闭）。
  static bool get upstreamGatewayEnabled => upstreamGatewayNotifier.value;

  /// 启动时调用一次，把存储的开关值读进 [upstreamGatewayNotifier]。
  static Future<bool> load() => isUpstreamGatewayEnabled();

  /// 读取上游网关开关（以存储为准，同时刷新 [upstreamGatewayNotifier]）。
  static Future<bool> isUpstreamGatewayEnabled() async {
    bool enabled = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(upstreamGatewayKey) ?? false;
    } catch (_) {
      enabled = false;
    }
    if (upstreamGatewayNotifier.value != enabled) {
      upstreamGatewayNotifier.value = enabled;
    }
    return enabled;
  }

  static Future<void> setUpstreamGatewayEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(upstreamGatewayKey, enabled);
    upstreamGatewayNotifier.value = enabled;
  }

  /// 上游网关一族的主机：NipaPlay 网关（香港域名、国内 IP、旧备用 IP）
  /// 以及弹弹play 官方 API（底座用的是 NipaPlay 的 AppId）。
  static bool isUpstreamGatewayUri(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 'nipaplay.aimes-soft.com' ||
        host.endsWith('.aimes-soft.com') ||
        host == 'aimes-soft.com' ||
        host == '43.142.85.190' ||
        host == '139.224.252.88' ||
        host == 'dandanplay.net' ||
        host.endsWith('.dandanplay.net');
  }

  /// 上游作者的代码仓库（GitHub API、raw 文件、经 GitHub 加速代理转发的地址）。
  ///
  /// 这类请求无论开关如何都不发：更新检查和插件市场在摩多里固定关闭。
  static bool isUpstreamRepoUri(Uri uri) {
    final text = uri.toString().toLowerCase();
    return text.contains('api.github.com/repos/aimessoft/') ||
        text.contains('raw.githubusercontent.com/aimessoft/') ||
        text.contains('github.com/aimessoft/');
  }

  /// 是否允许向 [uri] 发请求。
  static Future<bool> allowsRequestTo(Uri uri) async {
    if (isUpstreamRepoUri(uri)) return false;
    if (isUpstreamGatewayUri(uri)) return isUpstreamGatewayEnabled();
    return true;
  }

  /// 测试用：重置内存里的开关值。
  @visibleForTesting
  static void resetForTesting() {
    upstreamGatewayNotifier.value = false;
  }
}
