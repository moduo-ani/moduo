import 'package:flutter/foundation.dart';
import 'package:nipaplay/services/server_history_sync_service.dart';
import 'package:nipaplay/services/web_server_service.dart';
import 'package:nipaplay/services/scan_service.dart';

import 'dandanplay_remote_provider.dart';
import 'emby_provider.dart';
import 'jellyfin_provider.dart';
import 'watch_history_provider.dart';

class ServiceProvider {
  ServiceProvider._();

  static final WebServerService webServer = WebServerService();
  static final JellyfinProvider jellyfinProvider = JellyfinProvider();
  static final EmbyProvider embyProvider = EmbyProvider();
  static final DandanplayRemoteProvider dandanplayRemoteProvider =
      DandanplayRemoteProvider();
  static final WatchHistoryProvider watchHistoryProvider =
      WatchHistoryProvider();
  static final ScanService scanService = ScanService();
  static final ServerHistorySyncService serverHistorySyncService =
      ServerHistorySyncService.instance;

  static Future<void> initialize({bool deferBackground = false}) async {
    // 可以在这里添加服务的初始化逻辑
    // 并行初始化网络媒体库服务，不等待连接验证完成
    await Future.wait([
      jellyfinProvider.initialize(),
      embyProvider.initialize(),
      dandanplayRemoteProvider.initialize(),
    ]);

    watchHistoryProvider.setScanService(scanService);
    if (!deferBackground) await initializeAfterFirstFrame();
  }

  static Future<void>? _backgroundInitialization;
  static Future<void> initializeAfterFirstFrame() =>
      _backgroundInitialization ??= _initializeBackground();

  static Future<void> _initializeBackground() async {
    await watchHistoryProvider.loadHistory();

    // 初始化服务器观看历史同步（当前仅支持 Jellyfin 下行同步）
    serverHistorySyncService.initialize(
      onHistoryUpdated: () => watchHistoryProvider.refresh(),
    );

    // 远程访问服务：若用户开启了“软件启动自动开启”，则在此启动服务
    // （loadSettings 里按 web_server_auto_start 启动）。
    // 摩多：原来「被遥控端」开关（默认开）也会在启动时直接
    // 启动服务，等于远程访问默认就监听 0.0.0.0。现在只有用户打开了远程访问的
    // 「自动开启」才在启动时监听；被遥控端开关只决定服务运行时是否接受遥控。
    try {
      await webServer.loadSettings();
    } catch (e) {
      debugPrint('ServiceProvider: WebServer 初始化失败: $e');
    }
  }
}
