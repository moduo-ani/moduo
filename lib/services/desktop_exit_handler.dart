import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' as material;
import 'package:flutter/services.dart';
import 'dart:async';

import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart' show MoDlText;
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/shell/mo_close_prompt.dart';
import 'package:nipaplay/moduo/shell/mo_tray.dart';
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/providers/service_provider.dart';
import 'package:nipaplay/plugins/plugin_service.dart';
import 'package:nipaplay/services/single_instance_service.dart';
import 'package:nipaplay/services/smb2_native_service_ffi.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:nipaplay/moduo/window/mo_window_memory.dart';
import 'package:provider/provider.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:nipaplay/services/playback_position_store.dart';

import 'desktop_exit_preferences.dart';

enum DesktopExitAction {
  cancelAndReturn,
  minimizeToTrayOrTaskbar,
  closePlayer,
}

class DesktopExitDecision {
  final DesktopExitAction action;
  final bool remember;

  const DesktopExitDecision({
    required this.action,
    required this.remember,
  });
}

class DesktopExitHandler
    with TrayListener, material.WidgetsBindingObserver, WindowListener {
  DesktopExitHandler._();

  static final DesktopExitHandler instance = DesktopExitHandler._();

  @visibleForTesting
  static bool supportsWindowCloseInterception({
    required bool isWindows,
    required bool isMacOS,
    required bool isLinux,
  }) {
    return isWindows || isMacOS || isLinux;
  }

  static bool get _supportsWindowCloseInterception =>
      supportsWindowCloseInterception(
        isWindows: Platform.isWindows,
        isMacOS: Platform.isMacOS,
        isLinux: Platform.isLinux,
      );

  material.GlobalKey<material.NavigatorState>? _navigatorKey;

  bool _bindingHooked = false;
  bool _windowListenerHooked = false;
  bool _preventCloseEnabled = false;
  bool _closingWindow = false;
  bool _trayReady = false;
  bool _handlingExitRequest = false;
  bool _quitting = false;
  bool _hardExitScheduled = false;

  Future<void> initialize(
    material.GlobalKey<material.NavigatorState> navigatorKey,
  ) async {
    if (kIsWeb || !globals.isDesktop) return;
    _navigatorKey ??= navigatorKey;

    if (!_bindingHooked) {
      material.WidgetsBinding.instance.addObserver(this);
      _bindingHooked = true;
    }

    if (_supportsWindowCloseInterception && !_windowListenerHooked) {
      try {
        await windowManager.setPreventClose(true);
        _preventCloseEnabled = true;
      } catch (e) {
        debugPrint('[DesktopExitHandler] 设置关闭拦截失败: $e');
      }
      windowManager.addListener(this);
      _windowListenerHooked = true;
    }

    // 摩多：运行期间托盘里一直有图标（窗口开着也有），不再等关窗口缩到托盘时才建。
    await _ensureTray();

    // 关机、注销：runner 收到 WM_ENDSESSION 时经这个通道叫 Dart，等它回复（有上限）再放行。
    if (Platform.isWindows) sessionChannel.setMethodCallHandler(_onSessionCall);
  }

  /// runner（windows/runner/flutter_window.cpp）在关机、注销时调 `endSession`。
  static const sessionChannel = MethodChannel('moduo/session');

  Future<Object?> _onSessionCall(MethodCall call) async {
    if (call.method != 'endSession') return null;
    // 先让反吸血和 qBittorrent 正常退出（存封禁表、续传数据），再存播放进度。系统随后会结束摩多。
    await _quitDownloadParts(const Duration(seconds: 12));
    try {
      await PlaybackPositionStore.instance.flush();
    } catch (_) {}
    return true;
  }

  /// 摩多退出前先让专用的 qBittorrent 正常退出、等它退完（有上限）：nox 只在摩多进程活着的时候运行。
  /// 等的时候窗口先收起来。
  Future<void> _quitQbit() async {
    try {
      await windowManager.hide();
    } catch (_) {}
    // 等的时候托盘图标留着，菜单两项都禁用；提示写正在退出。
    if (_trayReady) {
      try {
        await _refreshTrayMenu();
      } catch (_) {}
      try {
        final tip = MoTrayText.quittingTooltip(downloader: _downloaderRunning());
        _tooltip = tip;
        await trayManager.setToolTip(tip);
      } catch (_) {}
    }
    await _quitDownloadParts(const Duration(seconds: 20));
  }

  /// 自动更新：用户点了「重启并更新」或选了「下次退出时更新」时，下载器停好以后起 moduo-update.exe（不等它），
  /// 它等摩多退出再换文件。关机、注销那条路不换。
  Future<void> _launchPendingUpdate() async {
    try {
      await MoUpdateApply.instance.launchPendingOnExit().timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DesktopExitHandler] 起更新程序失败: $error');
    }
  }

  /// 反吸血（PeerBanHelper，约半秒）和下载器一起正常退出，各自有上限。
  Future<void> _quitDownloadParts(Duration limit) async {
    Future<void> guard(String what, Future<void> Function() f) async {
      try {
        await f().timeout(limit);
      } catch (error) {
        debugPrint('[DesktopExitHandler] 退出$what失败: $error');
      }
    }

    await Future.wait([
      guard('反吸血', MoAntiLeech.instance.shutdownForExit),
      guard(' qBittorrent ', MoManagedQbit.instance.shutdownForExit),
    ]);
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (kIsWeb || !globals.isDesktop) return ui.AppExitResponse.exit;
    if (_quitting) return ui.AppExitResponse.exit;

    if (_handlingExitRequest) {
      return ui.AppExitResponse.cancel;
    }

    _handlingExitRequest = true;
    try {
      final action = await _resolveExitAction();
      switch (action) {
        case DesktopExitAction.cancelAndReturn:
          return ui.AppExitResponse.cancel;
        case DesktopExitAction.minimizeToTrayOrTaskbar:
          await _minimizeToTrayOrTaskbar();
          return ui.AppExitResponse.cancel;
        case DesktopExitAction.closePlayer:
          _quitting = true;
          await _quitQbit();
          await _launchPendingUpdate();
          await _destroyTray();
          _scheduleHardExitFallback();
          await _prepareForExit();
          await _closeWindowSafely();
          // Windows/Linux: 所有 Dart 侧清理已完成，直接 exit(0) 终止进程，
          // 避免等待 Flutter 引擎的原生 shutdown（media_kit/libmpv 线程等）耗时数秒。
          if (Platform.isWindows || Platform.isLinux) {
            exit(0);
          }
          return ui.AppExitResponse.exit;
      }
    } finally {
      _handlingExitRequest = false;
    }
  }

  @override
  void onWindowClose() async {
    if (!_supportsWindowCloseInterception) return;
    if (_closingWindow) return;
    if (_quitting) {
      await _closeWindowSafely();
      return;
    }
    if (_handlingExitRequest) {
      return;
    }

    _handlingExitRequest = true;
    try {
      final action = await _resolveExitAction();
      switch (action) {
        case DesktopExitAction.cancelAndReturn:
          return;
        case DesktopExitAction.minimizeToTrayOrTaskbar:
          await _minimizeToTrayOrTaskbar();
          return;
        case DesktopExitAction.closePlayer:
          await _exitApp();
          return;
      }
    } finally {
      _handlingExitRequest = false;
    }
  }

  /// 关窗口时做什么：「关闭窗口后继续在后台运行」开着就收到托盘，关着就退出。第一次关窗口时问一次
  /// （之后不再问；用户之前自己动过开关的不问）。对话框关掉（Esc、点外面）就是不关窗口。
  Future<DesktopExitAction> _resolveExitAction() async {
    if (!await DesktopExitPreferences.closeAsked()) {
      final context = _navigatorKey?.currentState?.overlay?.context;
      if (context != null && context.mounted) {
        final keep = await moAskKeepRunning(context);
        if (keep == null) return DesktopExitAction.cancelAndReturn;
        await DesktopExitPreferences.setKeepRunningInBackground(keep);
      }
    }
    final keep = await DesktopExitPreferences.keepRunningInBackground();
    return keep ? DesktopExitAction.minimizeToTrayOrTaskbar : DesktopExitAction.closePlayer;
  }

  Future<void> _minimizeToTrayOrTaskbar() async {
    final trayOk = await _ensureTray();
    if (!trayOk) {
      await windowManager.minimize();
      return;
    }

    if (Platform.isMacOS) {
      try {
        await windowManager.hide();
      } catch (_) {
        await windowManager.minimize();
        return;
      }

      try {
        await windowManager.setSkipTaskbar(true);
      } catch (_) {}
      return;
    }

    try {
      await windowManager.setSkipTaskbar(true);
    } catch (_) {}

    try {
      await windowManager.hide();
      return;
    } catch (_) {
      await windowManager.minimize();
    }
  }

  Future<void> _allowWindowClose() async {
    if (!_preventCloseEnabled) return;
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
    _preventCloseEnabled = false;
  }

  Future<void> _closeWindowSafely() async {
    if (_closingWindow) return;
    _closingWindow = true;
    try {
      await _allowWindowClose();
      await windowManager.close();
    } catch (_) {
    } finally {
      _closingWindow = false;
    }
  }

  /// 摩多：别处请求退出（单实例通道的「请退出」，换版时用）：和托盘「退出」同一条流程。正在退出时不重复。
  /// [why]：谁请的（日志用）。自动更新的「重启并更新」也走这里。
  Future<void> requestExit({String why = '单实例通道'}) async {
    if (_quitting) return;
    debugPrint('[DesktopExitHandler] 收到退出请求（$why）');
    await _exitApp();
  }

  Future<void> _exitApp() async {
    _quitting = true;
    await _quitQbit();
    await _launchPendingUpdate();
    await _destroyTray();
    _scheduleHardExitFallback();
    await _prepareForExit();

    if (Platform.isMacOS) {
      try {
        // 给最近一次偏好写入一个短暂收尾窗口，避免刚改完设置立即退出时丢失。
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await windowManager.destroy();
        return;
      } catch (e) {
        debugPrint('[DesktopExitHandler] macOS destroy 失败，回退为 close: $e');
      }
    }

    try {
      await _closeWindowSafely();
    } catch (_) {}
    // Windows/Linux: Dart 侧清理已完成，直接 exit(0) 终止进程，
    // 避免等待 Flutter 引擎的原生 shutdown 耗时数秒。
    if (Platform.isWindows || Platform.isLinux) {
      exit(0);
    }
  }

  Future<void> _prepareForExit() async {
    await PluginService.shutdownExternalProcesses();

    // 摩多的 qBittorrent 在这之前已经退出（_quitQbit）。

    try {
      final context = _navigatorKey?.currentContext;
      if (context != null && context.mounted) {
        await Provider.of<VideoPlayerState>(context, listen: false)
            .savePlaybackPositionForExit();
      }
      await PlaybackPositionStore.instance.flush();
    } catch (error) {
      debugPrint('[DesktopExitHandler] 保存播放进度失败: $error');
    }

    try {
      await ServiceProvider.webServer.stopServer();
    } catch (_) {}

    try {
      ServiceProvider.serverHistorySyncService.dispose();
    } catch (_) {}

    try {
      Smb2NativeService.instance.dispose();
    } catch (_) {}

    try {
      await SingleInstanceService.dispose();
    } catch (_) {}

    // 进度条悬停缩略图的临时文件（exit(0) 不经过播放器的收尾）
    if (Platform.isWindows) {
      try {
        await const MethodChannel('moduo/window').invokeMethod<void>('beforeExit');
      } catch (_) {}
    }

    await _destroyTray();
  }

  /// 删托盘图标。等完下载器就删（等的时候图标留着、菜单禁用），不留到收尾最后：后面 2 秒的兜底
  /// exit(0) 不删图标，收尾哪一步慢了就会在托盘里留一个要鼠标划过才消失的空图标。
  Future<void> _destroyTray() async {
    if (!_trayReady) return;
    _tooltipTimer?.cancel();
    _tooltipTimer = null;
    try {
      trayManager.removeListener(this);
    } catch (_) {}
    try {
      await trayManager.destroy();
    } catch (_) {}
    _trayReady = false;
  }

  void _scheduleHardExitFallback() {
    if (_hardExitScheduled) return;
    if (!globals.isDesktop) return;
    if (!(Platform.isWindows || Platform.isLinux)) return;
    _hardExitScheduled = true;

    Future.delayed(const Duration(seconds: 2), () async {
      if (!_quitting) return;
      await PluginService.shutdownExternalProcesses();
      exit(0);
    });
  }

  Future<bool> _ensureTray() async {
    if (_trayReady) return true;
    if (!globals.isDesktop) return false;

    try {
      final iconPath = await _prepareTrayIconPath();
      await trayManager.setIcon(
        iconPath,
        isTemplate: Platform.isMacOS,
      );
      _trayAsset = await _trayIconAsset();

      if (!Platform.isLinux) {
        // 测试配置写「摩多 [test]」；下载器在运行、有任务时多一行上下行速度，两秒看一次，没变就不动。
        await trayManager.setToolTip(MoTrayText.tooltip());
        _tooltip = MoTrayText.tooltip();
        _tooltipTimer ??= Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_syncTooltip()));
      }

      await _refreshTrayMenu();

      trayManager.addListener(this);
      _trayReady = true;
      return true;
    } catch (e) {
      debugPrint('[DesktopExitHandler] 初始化系统托盘失败: $e');
      return false;
    }
  }

  /// 连着摩多的下载器（退出时要等它存完的那种情况）。
  static bool _downloaderRunning() {
    try {
      return MoDownloads.instance.connection == MoDownloadsConnection.connected;
    } catch (_) {
      return false;
    }
  }

  /// 下载器在运行、里面有任务（托盘菜单的「退出（停止下载和做种）」和提示的第二行）。
  static bool _downloaderHasTasks() {
    try {
      final d = MoDownloads.instance;
      return d.connection == MoDownloadsConnection.connected && d.torrents.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 右键菜单：「打开摩多」「退出」；有任务时第二项写成「退出（停止下载和做种）」。
  Future<void> _refreshTrayMenu() async {
    await trayManager.setContextMenu(Menu(items: [
      for (final item in moTrayMenu(hasTasks: _downloaderHasTasks(), quitting: _quitting))
        item.isSeparator ? MenuItem.separator() : MenuItem(key: item.key, label: item.label, disabled: !item.enabled),
    ]));
  }

  /// 托盘图标用单色版（moduo-tray-on-dark / -light，16、20、24、32 四层），按任务栏深浅选：
  /// 深色任务栏用白色的，浅色用深色的。Windows 要文件路径：按名字和长度缓存，换了图标不会沿用旧的。
  Future<String> _prepareTrayIconPath() async {
    final asset = await _trayIconAsset();
    if (Platform.isMacOS || Platform.isLinux) {
      return asset;
    }

    final data = await rootBundle.load(asset);
    final bytes = data.buffer.asUint8List();

    final baseDir = await getApplicationSupportDirectory();
    final trayDir = Directory(path.join(baseDir.path, 'tray'));
    if (!trayDir.existsSync()) {
      trayDir.createSync(recursive: true);
    }

    final icoFile = File(path.join(trayDir.path, '${path.basenameWithoutExtension(asset)}-${bytes.length}.ico'));
    if (!icoFile.existsSync() || icoFile.lengthSync() != bytes.length) {
      await icoFile.writeAsBytes(bytes, flush: true);
    }
    return icoFile.path;
  }

  String? _trayAsset;
  String? _tooltip;
  Timer? _tooltipTimer;

  Future<void> _syncTooltip() async {
    if (!_trayReady || _quitting) return;
    String? speeds;
    if (_downloaderHasTasks()) {
      final s = MoDownloads.instance.server;
      speeds = MoDlText.connSpeeds(s.dlSpeed, s.upSpeed);
    }
    final next = MoTrayText.tooltip(speeds);
    if (next == _tooltip) return;
    _tooltip = next;
    try {
      await trayManager.setToolTip(next);
    } catch (_) {}
  }

  /// 任务栏是浅色的（只读注册表里 Windows 的设置，不改）就用深色的那套，否则用白色的。
  Future<String> _trayIconAsset() async {
    var light = false;
    if (Platform.isWindows) {
      try {
        final r = await Process.run('reg', [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize',
          '/v',
          'SystemUsesLightTheme',
        ]);
        light = RegExp(r'SystemUsesLightTheme\s+REG_DWORD\s+0x0*1\b').hasMatch('${r.stdout}');
      } catch (_) {}
    }
    return light ? 'assets/moduo/tray-on-light.ico' : 'assets/moduo/tray-on-dark.ico';
  }

  /// 任务栏深浅变了就换一套托盘图标（右键菜单弹出前顺便看一眼）。
  Future<void> _syncTrayIcon() async {
    final asset = await _trayIconAsset();
    if (asset == _trayAsset) return;
    try {
      await trayManager.setIcon(await _prepareTrayIconPath(), isTemplate: Platform.isMacOS);
      _trayAsset = asset;
    } catch (_) {}
  }

  Future<void> _showMainWindow() async {
    await windowManager.setSkipTaskbar(false);
    // 摩多：开机自启时上次是最大化的，第一次打开时才最大化（MoWindowMemory.pendingMaximize）。
    await MoWindowMemory.showMain();
    // 窗口最小化在任务栏时，左键托盘图标也要把它调回来。
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.focus();
  }

  @override
  void onTrayIconMouseDown() async {
    await _showMainWindow();
  }

  @override
  void onTrayIconRightMouseDown() async {
    await _syncTrayIcon();
    await _refreshTrayMenu();
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show':
        if (_quitting) return;
        await _showMainWindow();
        return;
      case 'exit':
        if (_quitting) return;
        await _exitApp();
        return;
    }
  }
}
