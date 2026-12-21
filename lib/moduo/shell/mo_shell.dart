import 'dart:io' show Platform;
import 'dart:ui' as ui;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/moduo/platform/mo_startup_trace.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/player/mo_frame_watch.dart';
import 'package:nipaplay/moduo/player/mo_uosc.dart';
import 'package:nipaplay/moduo/player/mo_mpv_panel.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/l10n/l10n.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/account/mo_account_page.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/discover/mo_discover_page.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/sites/mo_site_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/download/mo_qbit_component.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/home/mo_home_page.dart';
import 'package:nipaplay/moduo/home/mo_open_link_dialog.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_source_names.dart';
import 'package:nipaplay/moduo/platform/mo_ime_guard.dart';
import 'package:nipaplay/moduo/platform/mo_l10n.dart';
import 'package:nipaplay/moduo/player/mo_player_actions.dart';
import 'package:nipaplay/moduo/library/mo_add_source.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo_writer.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:nipaplay/moduo/library/mo_library_watcher.dart';
import 'package:nipaplay/moduo/library/mo_remote_checks.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_empty_view.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_menus.dart' show moLoadSubtitleFile;
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart' show MoVideoPlayerModel;
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_opening_view.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_dialog.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_gate.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_app_update_ui.dart' show moRestartAndUpdate, moShowUpdateNotes;
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/services/desktop_exit_handler_stub.dart'
    if (dart.library.io) 'package:nipaplay/services/desktop_exit_handler.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/moduo/shell/mo_file_drop.dart';
import 'package:nipaplay/moduo/shell/mo_large_screen_entry.dart';
import 'package:nipaplay/moduo/shell/mo_open_file.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/shell/mo_shell_logic.dart';
import 'package:nipaplay/moduo/shell/mo_frame_probe.dart';
import 'package:nipaplay/moduo/player/mo_playback_hold.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/moduo/shell/mo_rail.dart';
import 'package:nipaplay/moduo/shell/mo_route.dart';
import 'package:nipaplay/moduo/shell/mo_split_view.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/shell/mo_titlebar.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/services/desktop_player_window_service.dart';
import 'package:nipaplay/services/playback_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/themes/nipaplay/widgets/custom_scaffold.dart'
    show TabControllerScope;
import 'package:nipaplay/themes/nipaplay/widgets/switchable_view.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/moduo/platform/mo_log_clock.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';

/// 摩多的应用外框：自绘标题栏 + 左侧栏 + 内容画布。
///
/// 只用在 Windows 桌面的 nipaplay 主题、非大屏幕模式下（见 [isEnabledFor]）；
/// 手机、平板、电视大屏模式、Web 仍走底座的 `CustomScaffold`。
/// 页面栈不变：页面清单、`TabController`、`SwitchableView` 都沿用底座的，
/// 外框只决定它们摆在哪里。「视频播放」页在前台且有视频时，外框收起侧栏和
/// 标题栏，让它铺满窗口（播放层）。
class MoShell extends StatelessWidget {
  const MoShell({
    super.key,
    required this.pageDefinitions,
    required this.pages,
    required this.tabController,
    required this.isMaximized,
    required this.onMinimize,
    required this.onMaximizeRestore,
    required this.onClose,
    required this.onOpenSettings,
    this.onToggleLargeScreen,
  });

  final List<UnifiedAppPage> pageDefinitions;
  final List<Widget> pages;
  final TabController? tabController;
  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onMaximizeRestore;
  final VoidCallback onClose;
  final VoidCallback onOpenSettings;
  final VoidCallback? onToggleLargeScreen;

  static bool isEnabledFor({
    required bool isWindowsDesktop,
    required bool isLargeScreenLayoutActive,
    required bool isTelevisionSurface,
  }) {
    return isWindowsDesktop &&
        !isLargeScreenLayoutActive &&
        !isTelevisionSurface;
  }

  @override
  Widget build(BuildContext context) {
    final controller = tabController;
    if (controller == null) {
      return ColoredBox(color: context.mo.surfaceFrame);
    }
    final service = DesktopPlayerWindowService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final detached = DesktopPlayerWindowService.isFeatureEnabled &&
            service.isPlayerDetached;
        return ListenableBuilder(
          listenable: Listenable.merge([MoPlayerOpening.instance, MoNativeVideo.revealPending]),
          builder: (context, _) => Selector<VideoPlayerState,
              (bool, PlayerStatus, String?, double)>(
          selector: (_, videoState) => (
            videoState.hasVideo,
            videoState.status,
            videoState.currentVideoPath,
            videoState.aspectRatio,
          ),
          builder: (context, state, _) {
            final (hasVideo, status, currentPath, aspect) = state;
            // 播放时后台扫描先停；只记状态，不在 build 里通知别人。
            MoLibraryScanner.instance.setPlaybackActive(hasVideo && status == PlayerStatus.playing);
            final hasPath = currentPath != null;
            final opening = MoPlayerOpening.instance;
            // 上一个视频还开着、要打开的是另一个：照样盖「正在打开」。
            final openingOther = opening.pending &&
                opening.item!.videoPath != currentPath;
            if (hasVideo && opening.pending && !openingOther) {
              // 要打开的那个开始播了：「正在打开」结束。放到帧后，不在 build 里改状态。
              WidgetsBinding.instance.addPostFrameCallback((_) => opening.clear());
            }
            // mpv 接管、还没露出来（准备好了才露出来）：照样是「正在打开」。
            final revealing = MoNativeVideo.revealPending.value;
            final playerOpening = moOpeningPhase(
                  status: status,
                  hasVideo: hasVideo && !openingOther && !revealing,
                  pending: opening.pending || revealing,
                  pendingFailed: opening.failure != null,
                  hasPath: hasPath,
                ) !=
                MoOpeningPhase.none;
            return MoShellFrame(
              pageDefinitions: pageDefinitions,
              pages: pages,
              tabController: controller,
              hasVideo: hasVideo,
              playerOpening: playerOpening,
              onCancelOpening: () => unawaited(_cancelOpening(context)),
              onRetryOpening: () => unawaited(_retryOpening(context)),
              playerDetached: detached,
              isMaximized: isMaximized,
              onMinimize: onMinimize,
              onMaximizeRestore: onMaximizeRestore,
              onClose: onClose,
              onOpenSettings: onOpenSettings,
              onToggleLargeScreen: onToggleLargeScreen,
              onStartWindowDrag: () => unawaited(windowManager.startDragging()),
              onOpenFile: () => unawaited(moPickAndPlayVideoFile(context)),
              onOpenLink: () => unawaited(moShowOpenLinkDialog(context)),
              onDropFiles: (paths) => _handleDrop(context, paths),
              homePageBuilder: (context, active, selectPage) => MoHomePage(
                active: active,
                onSelectPage: selectPage,
              ),
              onLeavePlayerLayer: () => _MoLeavePause.leave(context),
              onEnterPlayerLayer: () => _MoLeavePause.enter(context),
              onToggleAlwaysOnTop: () => unawaited(
                context.read<VideoPlayerState>().moToggleAlwaysOnTop(),
              ),
              onCloseVideo: () => unawaited(_closeVideo(context)),
              videoAspect: aspect,
              playerFrameBuilder: (context) => const _MoVideoFrame(),
              miniTooltipBuilder: (context, build) => Selector<VideoPlayerState, String>(
                selector: (_, videoState) => moDisplayNameOf(videoState).full,
                builder: (context, tooltip, _) => build(tooltip),
              ),
              onOpenMiniPlayer: _MoLeavePause.keepPausedOnce,
              playerChromeBuilder: _wrapPlayerChrome,
              playerTitleBuilder: _buildPlayerTitle,
            );
          },
        ),
        );
      },
    );
  }

  /// 「正在打开」时的「取消」「返回」：作废这次打开（不写观看记录）。
  static Future<void> _cancelOpening(BuildContext context) async {
    final videoState = context.read<VideoPlayerState>();
    MoPlayerOpening.instance.clear();
    try {
      await videoState.moCancelOpening();
    } catch (e) {
      debugPrint('[MoShell] 取消打开失败: $e');
    }
  }

  /// 打不开时的「重试」：再打开一次同一个视频。
  static Future<void> _retryOpening(BuildContext context) async {
    final videoState = context.read<VideoPlayerState>();
    final item = MoPlayerOpening.instance.item;
    final path = videoState.currentVideoPath;
    try {
      await videoState.moCancelOpening();
      if (item != null) {
        await PlaybackService().play(item, episodeFileSelectionHandled: true);
      } else if (path != null) {
        await moPlayVideoPath(path);
      }
    } catch (e) {
      debugPrint('[MoShell] 重试打开失败: $e');
      MoPlayerOpening.instance.fail(e);
    }
  }

  /// 把文件拖进窗口（任何页面、播放层里都一样，见 [MoFileDrop.classify]）：视频文件直接播放（正在放别的视频时换成它，
  /// 照换视频的规矩记进度）；有视频开着时，字幕文件、弹幕文件照播放器里加载的规矩挂上；别的不处理。
  static void _handleDrop(BuildContext context, List<String> paths) {
    final videoState = context.read<VideoPlayerState>();
    final drop = MoFileDrop.classify(paths, hasVideo: videoState.hasVideo);
    debugPrint('[MoShell] 拖进来 ${paths.length} 个文件：${drop.kind.name}');
    switch (drop.kind) {
      case MoDropKind.video:
        unawaited(() async {
          try {
            await moPlayVideoPath(drop.path!);
          } catch (e) {
            debugPrint('[MoShell] 播放拖进来的文件失败: $e');
            if (context.mounted) {
              BlurSnackBar.show(context, context.l10n.moduoOpenFileFailed('$e'));
            }
          }
        }());
      case MoDropKind.subtitle:
        if (!moLoadSubtitleFile(MoVideoPlayerModel(videoState), drop.path!) && context.mounted) {
          BlurSnackBar.show(context, MoPlayerText.subtitleFileUnsupported);
        }
      case MoDropKind.danmaku:
        unawaited(() async {
          String? tell;
          try {
            final count = await MoVideoPlayerModel(videoState).moLoadDanmakuFile(drop.path!);
            if (count > 0) {
              final text = MoPlayerText.danmakuLoaded(count);
              if (!MoPlayerUiBridge.showOsd(MoOsdEvent.text(text, icon: MoOsdIcon.danmaku))) tell = text;
            }
          } on MoDanmakuFileEmpty {
            tell = MoPlayerText.danmakuFileEmpty;
          } catch (e) {
            debugPrint('[MoShell] 拖进来的弹幕文件载入不了: ${e.runtimeType}');
            tell = MoPlayerText.danmakuFileUnreadable;
          }
          if (tell != null && context.mounted) BlurSnackBar.show(context, tell);
        }());
      case MoDropKind.none:
        break;
    }
  }

  /// 关闭视频（圆形小窗右键的「关闭该视频」、播放层右键菜单的「关闭视频」）：停止播放、记下看到哪（底座
  /// `resetPlayer` 会保存观看记录），圆随之消失。
  static Future<void> _closeVideo(BuildContext context) async {
    final videoState = context.read<VideoPlayerState>();
    _MoLeavePause.reset();
    MoNowPlayingThumb.clear();
    AutoNextEpisodeService.instance.cancelAutoNext();
    try {
      await videoState.resetPlayer();
    } catch (e) {
      debugPrint('[MoShell] 关闭视频失败: $e');
    }
  }

  /// 播放层的标题条跟着播放控制层一起出现和隐藏；全屏时没有窗口按钮。
  /// 鼠标停在标题条上时控制层不隐藏。
  static Widget _wrapPlayerChrome(
    BuildContext context,
    Widget Function(bool fullscreen) buildChrome,
  ) {
    return Selector<VideoPlayerState, (bool, bool)>(
      selector: (_, videoState) => (
        // 「正在打开」时标题条一直在：能返回、能拖动和关掉窗口。
        videoState.showControls ||
            !videoState.hasVideo ||
            MoPlayerOpening.instance.pending,
        videoState.isFullscreen,
      ),
      builder: (context, state, _) {
        final (showControls, fullscreen) = state;
        return MouseRegion(
          opaque: false,
          onEnter: (_) => MoPlayerUiBridge.topBarHovered.value = true,
          onExit: (_) => MoPlayerUiBridge.topBarHovered.value = false,
          child: IgnorePointer(
            ignoring: !showControls,
            child: AnimatedOpacity(
              opacity: showControls ? 1 : 0,
              duration: MoMotion.controlsFade,
              curve: MoMotion.standard,
              // 和播放层的控制条一样不接键盘焦点（空格、Enter 是播放快捷键）。
              child: ExcludeFocus(child: buildChrome(fullscreen)),
            ),
          ),
        );
      },
    );
  }

  /// 标题条上的番名和集名（`.player-top .titles`）。没识别的视频写
  /// 「作品名　第 49 集」，tooltip 是完整文件名。
  static Widget _buildPlayerTitle(BuildContext context) {
    return Selector<VideoPlayerState, (String, String, String)>(
      selector: (_, videoState) {
        // 没有在放也没有在开（取消加载、关掉视频以后是空闲）：标题空着，和第一次打开播放器一样。播放状态里还留着
        // 上一个文件的名字（取消以后还要拿它把观看记录退回去），不能拿来显示
        if (videoState.status == PlayerStatus.idle) return ('', '', '');
        final name = moDisplayNameOf(videoState);
        return (name.work, name.episodeLine, name.fileName);
      },
      builder: (context, titles, _) {
        final (title, episode, tooltip) = titles;
        return MoPlayerTitles(title: title, episode: episode, tooltip: tooltip);
      },
    );
  }
}

/// 播放层标题条上的番名（14 粗）和集名（13，72% 白），集名放不下时截断。
class MoPlayerTitles extends StatelessWidget {
  const MoPlayerTitles({
    super.key,
    required this.title,
    this.episode = '',
    this.tooltip = '',
  });

  final String title;
  final String episode;

  /// 完整文件名（带扩展名）；空串时不加 tooltip。
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final row = _buildRow();
    if (tooltip.isEmpty) return row;
    return Tooltip(message: tooltip, child: row);
  }

  Widget _buildRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MoText.body.copyWith(
              color: MoPlayerColors.text,
              fontWeight: MoFont.bold,
            ),
          ),
        ),
        if (episode.isNotEmpty && episode != title) ...[
          const SizedBox(width: MoSpace.s5),
          Flexible(
            child: Text(
              episode,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  MoText.bodySm.copyWith(color: MoPlayerColors.textSecondary),
            ),
          ),
        ],
      ],
    );
  }
}

/// 播放层标题条上的小按钮（32，图标 20，`.p-btn.sm`）。窗口置顶的选中底用
/// 播放层的颜色，不跟随应用主题。
class MoPlayerTopButton extends StatelessWidget {
  const MoPlayerTopButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
    this.onPressDown,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;

  /// 按下（还没松开）时：返回按钮在 mpv 接管、放圆形过渡时用来先取帧。
  final VoidCallback? onPressDown;

  @override
  Widget build(BuildContext context) {
    final button = _buildButton(context);
    if (onPressDown == null) return button;
    return Listener(onPointerDown: (_) => onPressDown!(), child: button);
  }

  Widget _buildButton(BuildContext context) {
    return MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: selected,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        final background = state.pressed
            ? MoPlayerColors.pressed
            : state.hovered
                ? MoPlayerColors.hover
                : selected
                    ? MoPlayerColors.selected
                    : Colors.transparent;
        return AnimatedContainer(
          duration: MoMotion.instant,
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(MoRadius.md),
          ),
          child: Icon(icon, size: MoSize.icon.md, color: MoPlayerColors.text),
        );
      },
    );
  }
}

/// 播放界面是 uosc 时摩多自己画的播放层顶栏上的键（[MoShellFrameState] 的 `_uoscChrome`），照 uosc 顶栏的画法
/// （`windows/uosc/scripts/uosc/elements/TopBar.lua` 的 render_moduo：空页要和播放时一个样）：
/// - 直角，高 40（标题条高），宽 [width]（返回键 40，其余 46）；
/// - 图标是 uosc 那套图标字体（`UoscIcons`，即 uosc 的 `uosc_icons.otf`）里同名的字形 [glyph]，20 号白；
///   [outline] 时（没置顶的图钉）照 uosc 只画描边：uosc 是 18 号、往外描 1.5，这里描边在轮廓两侧各一半，所以用
///   19.5 号、描 1.5，内外边和 uosc 一样；
/// - 悬停白 10%，按下和悬停一样（uosc 的顶栏没有按下的底色）；面板开着白 12%；
/// - 窗口键的图标平时白 72%、悬停白；关闭键悬停、按下红底（#C42B1C）。
class MoUoscTopKey extends StatelessWidget {
  const MoUoscTopKey({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.width = 46,
    this.selected = false,
    this.windowKey = false,
    this.close = false,
    this.outline = false,
    this.onPressDown,
  });

  /// uosc 图标字体里的字形名（Material Icons 的名字，比如 `arrow_back`、`push_pin`）。
  final String glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double width;
  final bool selected;
  final bool windowKey;
  final bool close;

  /// 只画描边（空心）。
  final bool outline;

  /// 按下（还没松开）时：返回键在 mpv 接管、放圆形过渡时用来先取帧。
  final VoidCallback? onPressDown;

  static const String fontFamily = 'UoscIcons';

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final button = MoPressable(
      onTap: onTap,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: selected,
      focusable: !windowKey,
      focusRadius: 0,
      focusColor: MoPlayerColors.accent,
      builder: (context, state) {
        final active = state.hovered || state.pressed;
        var background = Colors.transparent;
        if (close && active) {
          background = c.windowCloseHover;
        } else if (active) {
          background = MoPlayerColors.hover;
        } else if (selected) {
          background = MoPlayerColors.selected;
        }
        final color = Colors.white.withValues(alpha: windowKey && !active ? 0.72 : 1.0);
        final style = outline
            ? TextStyle(
                fontFamily: fontFamily,
                fontSize: 19.5,
                height: 1,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.5
                  ..color = color,
              )
            : TextStyle(fontFamily: fontFamily, fontSize: MoSize.icon.md, height: 1, color: color);
        return Container(
          width: width,
          height: MoSize.layout.titlebarHeight,
          color: background,
          alignment: Alignment.center,
          child: Text(glyph, style: style, textScaler: TextScaler.noScaling, maxLines: 1, softWrap: false),
        );
      },
    );
    if (onPressDown == null) return button;
    return Listener(onPointerDown: (_) => onPressDown!(), child: button);
  }
}

/// 离开播放层时抓一帧画面给「正在播放」卡片当缩略图。
/// 用播放内核现成的截图接口抓一次；抓不到（或内核给的不是能显示的图片）就是
/// 占位。关闭视频时清掉。
abstract final class MoNowPlayingThumb {
  /// （视频路径，图片字节）。
  static final ValueNotifier<(String, Uint8List)?> frame =
      ValueNotifier<(String, Uint8List)?>(null);

  static Future<void> capture(VideoPlayerState videoState) async {
    final path = videoState.currentVideoPath;
    if (path == null || !videoState.hasVideo) return;
    // mpv 出画时（Windows）：用 runner 在收起开始时截好的那一帧（圆形收起在 mpv 的工作线程上截，直接切的收起在 runner
    // 自己的线程上截），不在收起以后再向 mpv 要截图——那时 mpv 的窗口被摩多的页面盖着、暂停着，要截图得等它出帧，而
    // media_kit 的截图占着播放器的锁，等的时候别的播放器调用都排在后面。
    // 这次收起没有那一帧（2 秒内没截到）就不换，留着旧的。
    // 测试配置下 MODUO_TEST_THUMB_VIA_SNAPSHOT=1：照旧向播放内核要截图（量改前改后的帧时间用，只认测试配置）
    final oldWay = Platform.environment['MODUO_TEST_THUMB_VIA_SNAPSHOT'] == '1' &&
        (Platform.environment['MODUO_PROFILE'] ?? '').isNotEmpty;
    if (MoNativeVideo.ownsWindow(videoState) && !oldWay) {
      final sw = Stopwatch()..start();
      MoNativeVideo.diag('thumbnail starts (the frame taken at the collapse)');
      final slow = Timer(const Duration(seconds: 1), () => MoNativeVideo.diag('thumbnail not done after 1 s'));
      try {
        final f = await MoNativeVideo.awaitCollapseFrame();
        if (f == null) {
          MoNativeVideo.diag('thumbnail skipped: no frame from the collapse, the old one stays');
          return;
        }
        if (videoState.currentVideoPath != path) return;
        final jpeg = await videoState.moSaveLeaveThumbnailFromBgra(f.bytes, f.width, f.height, path);
        if (jpeg != null && videoState.currentVideoPath == path) frame.value = (path, jpeg);
        MoNativeVideo.diag('thumbnail done in ${sw.elapsedMilliseconds} ms gen=${f.gen} hash=${f.hash} luma=${f.luma}'
            '${jpeg == null ? ' (not saved)' : ''}');
      } catch (e) {
        debugPrint('[MoShell] 缩略图失败: $e');
      } finally {
        slow.cancel();
      }
      return;
    }
    try {
      final snapshot = await videoState.player.snapshot();
      if (snapshot == null || snapshot.bytes.isEmpty) return;
      if (videoState.currentVideoPath != path) return;
      frame.value = (path, snapshot.bytes);
      // 顺手存成这条观看记录的缩略图（避免首页是片头黑帧）。
      unawaited(videoState.moSaveLeaveThumbnail(snapshot, path));
    } catch (e) {
      debugPrint('[MoShell] 抓取缩略图失败: $e');
    }
  }

  static void clear() => frame.value = null;
}

/// 圆形小窗和进出播放层的遮罩里的画面：直接画播放器的视频纹理（暂停时就是暂停那一帧，不用等截图）；拿不到纹理时用
/// 离开播放层时抓的那一帧，再不行是黑底。铺满给它的框。
class _MoVideoFrame extends StatelessWidget {
  const _MoVideoFrame();

  @override
  Widget build(BuildContext context) {
    final videoState = context.read<VideoPlayerState>();
    return ValueListenableBuilder<int?>(
      valueListenable: videoState.player.textureId,
      builder: (context, id, _) {
        if (id != null && id >= 0) return Texture(textureId: id, filterQuality: FilterQuality.medium);
        // 原生视频：离开播放层时取的那一帧；还没取到时透明（视频窗口这时还在，透出来的就是这一帧）。
        if (MoNativeVideo.active(videoState)) {
          return ValueListenableBuilder<(String, ui.Image)?>(
            valueListenable: MoNativeVideo.frame,
            builder: (context, f, _) {
              if (f != null && f.$1 == (videoState.currentVideoPath ?? '')) {
                return RawImage(image: f.$2, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
              }
              return const SizedBox.expand();
            },
          );
        }
        return ValueListenableBuilder<(String, Uint8List)?>(
          valueListenable: MoNowPlayingThumb.frame,
          builder: (context, frame, _) {
            if (frame == null || frame.$1 != videoState.currentVideoPath) return const ColoredBox(color: Colors.black);
            return Image.memory(frame.$2, fit: BoxFit.fill, gaplessPlayback: true);
          },
        );
      },
    );
  }
}

/// 当前视频给人看的名字（集中在 [MoMediaDisplayName]）。
MoMediaDisplayName moDisplayNameOf(VideoPlayerState videoState) =>
    MoMediaDisplayName.of(
      videoPath: videoState.currentVideoPath,
      animeId: videoState.animeId,
      animeTitle: videoState.animeTitle,
      episodeTitle: videoState.episodeTitle,
    );

/// 离开播放层时暂停、回到播放层时继续。只有离开时是摩多把视频暂停的，回来时才继续播；
/// 离开前用户自己暂停的，回来还是暂停。
abstract final class _MoLeavePause {
  static bool _pausedByLeaving = false;
  static String? _leftPath;
  static bool _keepPaused = false;

  static void reset() {
    _pausedByLeaving = false;
    _leftPath = null;
    _keepPaused = false;
  }

  /// 点圆形小窗回到播放层：保持暂停，停在原来的进度，用户再点播放才继续。
  static void keepPausedOnce() => _keepPaused = true;

  static void leave(BuildContext context) {
    // 只要播放层收起来了，视频就得停着，不管这时它在打开、缓冲还是刚要起播（MoPlaybackHold）。原来只在
    // 「有视频、正在播」时暂停一次，打开到一半返回的视频载入完会自己播起来。
    MoPlaybackHold.hold('离开播放层');
    final videoState = context.read<VideoPlayerState>();
    // mpv 出画、圆形收起时 runner 会先替摩多暂停：用收起之前记下的状态（MoNativeVideo.takePlayingBeforeLeave）
    final wasPlaying = MoNativeVideo.takePlayingBeforeLeave() ?? videoState.status == PlayerStatus.playing;
    MoBackTimeline.mark('暂停开始');
    videoState.moHoldPause();
    // mpv 自己出画：圆形小窗没有纹理可画，用 runner 收起时截的那一帧（MoNativeVideo.frame），在后台取。
    unawaited(MoNativeVideo.captureForCollapse(videoState));
    MoBackTimeline.mark('暂停返回');
    if (!videoState.hasVideo) {
      reset();
      return;
    }
    if (wasPlaying) {
      _pausedByLeaving = true;
      _leftPath = videoState.currentVideoPath;
    }
    // 收起后这几秒摩多画的帧有多慢（换缩略图那一下在里面），记进输入诊断记录
    if (MoNativeVideo.ownsWindow(videoState)) MoFrameWatch.watch('after the collapse', const Duration(milliseconds: 2500));
    // 抓一帧当观看记录的缩略图：等收起的圆形遮罩放完再抓（mpv 截图、编码、存文件都不跟动画抢）。
    Timer((MoMiniPlayer.animated ? MoMiniPlayer.transition : Duration.zero) + const Duration(milliseconds: 300),
        () => unawaited(MoNowPlayingThumb.capture(videoState)));
  }

  static void enter(BuildContext context) {
    // 回到播放层：放开「停着」，要不要继续播照下面原来的规矩（点圆回来保持暂停）。
    MoPlaybackHold.release('回到播放层');
    final pausedByLeaving = _pausedByLeaving;
    final keepPaused = _keepPaused;
    final leftPath = _leftPath;
    reset();
    final videoState = context.read<VideoPlayerState>();
    debugPrint('[MoMiniPlayer] 进播放层：离开时摩多暂停的=$pausedByLeaving 保持暂停=$keepPaused 现在=${videoState.status.name} ${moLogClock()}');
    if (moShouldResumeOnEnter(
      pausedByLeaving: pausedByLeaving,
      keepPaused: keepPaused,
      leftPath: leftPath,
      currentPath: videoState.currentVideoPath,
      openingPath: MoPlayerOpening.instance.pending
          ? MoPlayerOpening.instance.item?.videoPath
          : null,
      hasVideo: videoState.hasVideo,
      status: videoState.status,
    )) {
      videoState.play();
    }
  }
}

/// 回到播放层时要不要把视频继续播（[_MoLeavePause]）。进播放层是因为要打开
/// 另一个视频时不继续：旧视频先恢复播放会和新视频的初始化抢，新视频开头会卡在
/// 暂停（WebDAV 上复现过）。
@visibleForTesting
bool moShouldResumeOnEnter({
  required bool pausedByLeaving,
  required String? leftPath,
  required String? currentPath,
  required String? openingPath,
  required bool hasVideo,
  required PlayerStatus status,
  bool keepPaused = false,
}) {
  // 点圆形小窗回来的：保持暂停，用户再点播放才继续。
  if (keepPaused) return false;
  if (!pausedByLeaving) return false;
  if (openingPath != null) return false;
  if (leftPath == null || leftPath != currentPath) return false;
  return hasVideo && status == PlayerStatus.paused;
}

/// 圆形小窗的悬停提示：外框把建圆的函数交给它，它按播放状态的番名和集数调（换了视频、认出了番名时跟着变）。
typedef MoMiniTooltipBuilder = Widget Function(BuildContext context, Widget Function(String tooltip) build);

typedef MoPlayerChromeBuilder = Widget Function(
  BuildContext context,
  Widget Function(bool fullscreen) buildChrome,
);

/// 外框本体，只接收普通的值，不直接读播放状态，方便测试。
///
/// 标题栏 + 入口栏（[MoRail]，宽 64）+ 画布。
/// 去哪由 [MoNav] 管（[MoRoute]，历史记整个路由）；分栏的入口用 [MoSplitView]。
class MoShellFrame extends StatefulWidget {
  const MoShellFrame({
    super.key,
    required this.pageDefinitions,
    required this.pages,
    required this.tabController,
    required this.hasVideo,
    required this.isMaximized,
    required this.onMinimize,
    required this.onMaximizeRestore,
    required this.onClose,
    required this.onOpenSettings,
    required this.onStartWindowDrag,
    required this.onOpenFile,
    this.onOpenLink,
    this.onDropFiles,
    this.homePageBuilder,
    this.playerDetached = false,
    this.playerOpening = false,
    this.onCancelOpening,
    this.onRetryOpening,
    this.onToggleLargeScreen,
    this.onLeavePlayerLayer,
    this.onEnterPlayerLayer,
    this.onToggleAlwaysOnTop,
    this.onCloseVideo,
    this.playerFrameBuilder,
    this.videoAspect = 16 / 9,
    this.miniTooltipBuilder,
    this.onOpenMiniPlayer,
    this.playerChromeBuilder,
    this.playerTitleBuilder,
    this.settingsPageBuilder,
  });

  final List<UnifiedAppPage> pageDefinitions;
  final List<Widget> pages;
  final TabController tabController;
  final bool hasVideo;
  final bool playerDetached;

  /// 正在打开视频（或刚才没打开）：也进播放层，盖上「正在打开」。
  final bool playerOpening;
  final VoidCallback? onCancelOpening;
  final VoidCallback? onRetryOpening;
  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onMaximizeRestore;
  final VoidCallback onClose;
  final VoidCallback onOpenSettings;
  final VoidCallback onStartWindowDrag;

  /// `Ctrl O`：直接弹出文件选择。首页页头的「打开文件」也是它。
  final VoidCallback onOpenFile;

  /// 「打开链接」对话框（没有视频时的播放层里的次级按钮）。为 null 时不放那个按钮。
  final VoidCallback? onOpenLink;

  /// 文件拖进窗口后松开（见 [MoFileDrop]）。为 null 时外框不接手拖放。
  final void Function(List<String> paths)? onDropFiles;

  /// 画布里的首页换成摩多自己的（`lib/moduo/home/`）。为 null 时用页面清单里
  /// 底座的首页。[active] 是首页是否在前台。
  final Widget Function(
    BuildContext context,
    bool active,
    ValueChanged<String> selectPage,
  )? homePageBuilder;

  /// 进入大屏幕模式。入口在设置的「外观」页（见 [MoLargeScreenEntry]）。
  final VoidCallback? onToggleLargeScreen;

  /// 有视频时离开播放层（视频该暂停）。
  final VoidCallback? onLeavePlayerLayer;

  /// 有视频时回到播放层（离开时暂停的要继续播）。
  final VoidCallback? onEnterPlayerLayer;

  /// 主窗口置顶开关（播放层右上角的按钮）。
  final VoidCallback? onToggleAlwaysOnTop;

  /// 关闭视频：停止播放、记下看到哪（播放层右键菜单的「关闭视频」、播完最后
  /// 一集）。外框会先回到进来之前的页面再调它。
  final VoidCallback? onCloseVideo;

  /// 视频画面（铺满给它的框）：圆形小窗里画它。为 null 时没有小窗（也就没有进出播放层的圆形遮罩）。
  final MoVideoFrameBuilder? playerFrameBuilder;

  /// 视频的宽高比（小窗裁圆、遮罩动画按它算画面框）。
  final double videoAspect;

  /// 小窗的悬停提示（「番名 第 N 集」）；为 null 时没有提示。
  final MoMiniTooltipBuilder? miniTooltipBuilder;

  /// 点小窗回到播放层之前调（外框让播放层保持暂停）。
  final VoidCallback? onOpenMiniPlayer;
  final MoPlayerChromeBuilder? playerChromeBuilder;

  /// 测试用：播放层顶栏用不用 uosc 的样子（null 时照 [MoUosc.enabled] 和 mpv 接管）。
  @visibleForTesting
  static bool? uoscChromeForTest;

  /// 测试用：有视频时是不是 runner 放圆形过渡（mpv 接管、开着「圆形过渡」）；null 时照 [PlayerFactory]。
  @visibleForTesting
  static bool? ownedCircleForTest;

  /// 播放层标题条上的番名和集名。
  final WidgetBuilder? playerTitleBuilder;

  /// 设置页各分类的内容；测试时换掉，默认是 `moBuildSettingsPage`。
  final Widget Function(BuildContext context, String pageId, MoSettingsContext ctx)?
      settingsPageBuilder;

  @override
  State<MoShellFrame> createState() => MoShellFrameState();
}

/// 有中栏的入口（设置、媒体库、下载）。
/// 外框空下来以后预建媒体库页（[MoShellFrameState] 的 _schedulePreload）；界面测试里不做（2 秒的定时器会让测试报还有定时器没走完）。
bool moShellPreloadEnabled = !Platform.environment.containsKey('FLUTTER_TEST');

const Set<String> moSplitEntries = <String>{MoRoute.settingsEntry, AppPageIds.mediaLibrary, AppPageIds.torrent};

@visibleForTesting
class MoShellFrameState extends State<MoShellFrame> with SingleTickerProviderStateMixin {
  final MoNav _nav = MoNav();
  bool? _lastPlayerLayer;
  late String _currentPageId;
  String? _lastNonVideoPageId;

  /// 正在按路由切页（`TabController` 的变化是自己引起的，不再记历史）。
  bool _applying = false;

  final FocusScopeNode _railScope = FocusScopeNode(debugLabel: 'mo-rail');
  final FocusScopeNode _pageScope = FocusScopeNode(debugLabel: 'mo-page');
  final FocusScopeNode _settingsMiddle = FocusScopeNode(debugLabel: 'mo-settings-middle');
  final FocusScopeNode _settingsRight = FocusScopeNode(debugLabel: 'mo-settings-right');
  final FocusScopeNode _libraryMiddle = FocusScopeNode(debugLabel: 'mo-library-middle');
  final FocusScopeNode _libraryRight = FocusScopeNode(debugLabel: 'mo-library-right');
  final FocusScopeNode _downloadsMiddle = FocusScopeNode(debugLabel: 'mo-downloads-middle');
  final FocusScopeNode _downloadsRight = FocusScopeNode(debugLabel: 'mo-downloads-right');
  // 每个有中栏的入口各登记各的搜索框（`Ctrl F` 找当前入口的）。
  final ValueNotifier<FocusNode?> _search = ValueNotifier<FocusNode?>(null);
  final ValueNotifier<FocusNode?> _librarySearch = ValueNotifier<FocusNode?>(null);
  // 下载的中栏没有搜索框，登记处一直是空的（`Ctrl F` 不动）。
  final ValueNotifier<FocusNode?> _downloadsSearch = ValueNotifier<FocusNode?>(null);
  // 首页、找番那一页（搜索结果、浏览番剧）页头的搜索框（`Ctrl F` 把焦点放进去）。
  final ValueNotifier<FocusNode?> _homeSearch = ValueNotifier<FocusNode?>(null);
  final ValueNotifier<FocusNode?> _discoverSearch = ValueNotifier<FocusNode?>(null);

  /// 下载页登记的「添加下载」（`Ctrl N`；连不上 qBittorrent 时是 null）。
  final ValueNotifier<VoidCallback?> _downloadsAdd = ValueNotifier<VoidCallback?>(null);

  /// 媒体库最后显示的路由：点入口栏的「媒体库」回到它（选着的那部番还在）。
  MoLibraryRoute? _lastLibrary;

  /// 下载页最后显示的路由：点入口栏的「下载」回到它。
  MoDownloadsRoute? _lastDownloads;

  /// 从首页进的浏览番剧、番剧页、人物页最后显示的那一个：在番剧页开始播放，返回时还在这部番。
  MoRoute? _lastDiscover;

  /// 圆形小窗和播放层之间的过渡（返回时收成圆、点圆时展开）。
  late final AnimationController _mini;

  /// 返回时已经先通知过「离开播放层」（[_backFromPlayerLayer]），build 里不再发。
  bool _leftEarly = false;

  /// 正在过渡时圆的位置；没在过渡时 null。
  Rect? _miniCircle;

  /// 过渡的方向：true 是返回（收成圆），false 是点圆（展开成播放层）。
  bool _miniLeaving = true;

  MoFrameProbe? _miniProbe;

  /// 过渡放完（或被下一次打断）时要做的事：展开放完切到播放层、关闭视频的收起放完再关。
  VoidCallback? _miniDone;

  /// 这次过渡里播放层是不是空状态（收起时外框已经离开了播放页，空状态还要画到收完）。
  bool _miniEmpty = false;

  /// 播放层（视频那一页）自己的焦点区：它不在页面切换里，单独放在窗口最上面一层。
  final FocusScopeNode _playerScope = FocusScopeNode(debugLabel: 'mo-player');

  /// 没有视频时点圆进来的播放层（空状态）。有视频了、离开播放页了就不算。
  bool _emptyPlayer = false;

  /// 测试用。
  bool get playerLayerActive => _lastPlayerLayer ?? false;

  /// 测试用：圆形小窗和播放层之间的过渡在不在放、往哪个方向、圆在哪。
  bool get miniTransitionRunning => _miniCircle != null;
  bool get miniTransitionLeaving => _miniLeaving;
  Rect? get miniTransitionCircle => _miniCircle;

  /// 测试用：没有视频时的播放层开着。
  bool get emptyPlayerOpen => _emptyPlayer && playerLayerActive;
  MoNav get nav => _nav;
  String get currentEntry => _settingsOpen ? MoRoute.settingsEntry : _currentPageId;
  bool get hasMiddle => moSplitEntries.contains(currentEntry) && !playerLayerActive;
  FocusScopeNode get railScope => _railScope;
  FocusScopeNode get pageScope => _pageScope;
  FocusScopeNode get settingsMiddleScope => _settingsMiddle;
  FocusScopeNode get settingsRightScope => _settingsRight;
  FocusScopeNode get libraryMiddleScope => _libraryMiddle;
  FocusScopeNode get libraryRightScope => _libraryRight;
  FocusScopeNode get downloadsMiddleScope => _downloadsMiddle;
  FocusScopeNode get downloadsRightScope => _downloadsRight;

  List<String> get _pageIds =>
      widget.pageDefinitions.map((page) => page.id).toList(growable: false);

  String _pageIdAt(int index) {
    final pages = widget.pageDefinitions;
    if (index < 0 || index >= pages.length) return AppPageIds.home;
    return pages[index].id;
  }

  /// 入口栏按哪一页高亮（mpv 盖着时是原来那一页，见 build）。
  String _railPageId = AppPageIds.home;

  /// 哪一页算活跃、是不是被（Flutter 的）播放层盖着（见 build、[_pageAt]）。
  String? _activePageId;
  bool _activeCoveredByPlayer = false;
  bool _underMpvNow = false;

  /// 试验：mpv 自己开窗时正在走 [MoNativeVideo.leaveOwned]。
  bool _ownedLeaving = false;

  void _onOwnedShown() {
    if (mounted) setState(() {});
  }

  /// 由 mpv 接管播放、它的窗口已经出来：播放时外框按「已经返回」的样子画在 mpv 的窗口底下（页面、入口栏、圆形小窗都在，
  /// 顶上一条是播放层的标题条），返回只把 mpv 的窗口隐身、展开只取消隐身，底下一帧都不用重画。播放期间底下停住动画
  /// （TickerMode）。
  bool _mpvOwnsVideo() {
    // mpv 的窗口给摩多的对话框、出错界面让开时（MoNativeVideo.yielded）照平常的播放层画
    // 正在打开、还没露出来（MoNativeVideo.revealPending）也照平常的播放层画：盖着「正在打开」
    if (!widget.hasVideo || !MoNativeVideo.ownedShown.value || MoNativeVideo.yielded.value || MoNativeVideo.revealPending.value) {
      return false;
    }
    final vs = context.read<VideoPlayerState?>();
    return vs != null && MoNativeVideo.ownsWindow(vs);
  }

  @override
  void initState() {
    super.initState();
    MoNativeVideo.onBack = () {
      if (mounted) _backFromPlayerLayer();
    };
    MoNativeVideo.onClose = () => widget.onClose();
    MoNativeVideo.onCloseVideo = () {
      if (mounted) _closeVideoAndLeave();
    };
    MoNativeVideo.onMinimize = () => widget.onMinimize();
    MoNativeVideo.onMaximizeRestore = () => widget.onMaximizeRestore();
    MoNativeVideo.onDropFiles = (paths) {
      if (mounted) _handleDrop(paths);
    };
    MoNativeVideo.ownedShown.addListener(_onOwnedShown);
    MoNativeVideo.yielded.addListener(_onOwnedShown);
    MoNativeVideo.revealPending.addListener(_onOwnedShown);
    MoNativeVideo.inPlayerLayer = () => mounted && (_lastPlayerLayer ?? false);
    MoPlayerOpening.showsErrorsInPlace = true;
    _mini = AnimationController(vsync: this, duration: MoMiniPlayer.transition);
    // 动画第一次往前走（这一帧画出来的就是收起的第一步）记进返回的时间线。
    _mini.addListener(() {
      if (_mini.value > 0) _miniProbe?.markFirstMove();
      if (_mini.value > 0 && MoBackTimeline.running) MoBackTimeline.end('遮罩动画第一帧（t=${_mini.value.toStringAsFixed(3)}）');
    });
    // 摩多媒体库的识别：装上显示名查询，读开关；扫描完、开关打开时自动识别。
    unawaited(MoLibraryRecognition.instance.attach());
    // 媒体库扫描：库里有疑点（一次列表要去掉一大片、先没当真）的文件夹排好过一阵再列一次。
    unawaited(MoLibraryScanner.instance.attach());
    // 新装的下载器默认存到 Moduo.exe 旁边的 dkp\anime：算进媒体库的扫描范围。
    MoManagedQbit.onFreshSaveDir = moAddDefaultSaveDirToLibrary;
    // 本机扫描目录的变动监视和启动补扫：不理会摩多自己的数据目录和下载器的临时位置。
    MoLibraryWatcher.excludedProvider = () async => [
          (await StorageService.getAppStorageDirectory()).path,
          if (MoQbitPrefs.instance.flag('temp_path_enabled')) MoQbitPrefs.instance.text('temp_path'),
        ];
    unawaited(MoLibraryWatcher.instance.attach());
    // 网络来源（WebDAV、SMB）分三层定时检查；没有网络来源时不排定时器。
    unawaited(MoRemoteChecks.instance.attach());
    // 另外几台摩多：接到来源列表和播放上；加过哪几台由底座读出来以后告诉它，一台都没加时不发请求。底座那份是用到才建的，
    // 这里读一下，不然要等打开设置才去连。
    MoPeerSync.instance.install();
    context.read<SharedRemoteLibraryProvider?>();
    // 可选的 tvshow.nfo 写入（默认关）：识别每跑完一遍，给开着的本机文件夹写一遍。
    unawaited(MoNfoWriter.instance.attach());
    // 退出播放后的圆形小窗：读上次拖到的位置。
    unawaited(MoMiniPlayerPosition.instance.load());
    // 追番记录：装上播放的钩子，从观看记录回填一次。
    unawaited(MoTracking.instance.attach());
    // 播放进度按集、按文件另存一份：装上观看记录的钩子，第一次导一遍。
    MoPlayProgressStore.attach();
    // 连接 Bangumi：读连接信息（顺手搬走底座的明文令牌），连着就同步一次。
    unawaited(MoBangumiSync.instance.attach());
    // 自动规则改了状态：出一条带「撤销」的提示条。
    MoTracking.instance.lastAuto.addListener(_onAutoTrack);
    // 在线弹幕：播放中开、关或者改了转简体，正在放的这一集马上跟上。读设置本身不算改。
    unawaited(MoOnlineDanmaku.instance.load().then((_) {
      if (!mounted) return;
      _onlineDanmaku = (MoOnlineDanmaku.instance.enabled, MoOnlineDanmaku.instance.chConvert);
      MoOnlineDanmaku.instance.addListener(_onOnlineDanmakuChanged);
    }));
    // 摩多自己的更新检查：有发布地址、开着「自动检查更新」时，启动以后满一天查一次；查到新版本出一次提示条。
    // 没有发布地址（现在的正式版）时什么都不做、不发请求。
    MoAppUpdates.instance.onAutoFound = _onAppUpdateFound;
    // 新版本在后台下好、核对过了出一次提示条；「重启并更新」走托盘「退出」同一条流程（下载器先体面停）；
    // 换版以后第一次启动告诉用户换好了还是没换成。
    MoAppUpdates.instance.onReady = _onAppUpdateReady;
    MoAppUpdates.instance.onApplied = _onAppUpdateApplied;
    MoAppUpdates.instance.exitApp = () => DesktopExitHandler.instance.requestExit(why: '重启并更新');
    MoAppUpdates.instance.start();
    // 下载器：托管模式下按设置先把本机的 qBittorrent 带起来，再连一次，
    // 看有没有下完要入库的；没配不发任何请求。
    // 第一次启动下载器时的防火墙提示条：不自己消失，点「知道了」才走，只出一次。
    MoManagedQbit.instance.addListener(_onManagedQbit);
    // 下载器的代理选了「和摩多用同一个」：设置 → 网络里的代理改了，这边跟着改。
    MoNet.instance.addListener(_onNetChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(() async {
          // 自动更新换过版：外壳画出来了就写启动标记（moduo-update.exe 等的就是它），读上次换版的结果
          try {
            await MoAppUpdates.instance.applied(await MoUpdateApply.instance.onShellReady());
          } catch (e) {
            debugPrint('[MoShell] 读换版结果失败: $e');
          }
          try {
            // 下载器用随摩多带的和单独更新装好的里较新的那一份：先读装好的是哪个版本。
            await MoQbitComponent.instance.load();
            await MoManagedQbit.instance.onAppStart();
          } catch (e) {
            debugPrint('[MoShell] 启动 qBittorrent 失败: $e');
          }
          // 反吸血开着就跟着下载器起来；测试配置下不自动启动。
          unawaited(MoAntiLeech.instance.onAppStart().catchError((Object e) {
            debugPrint('[MoShell] 启动反吸血失败: $e');
          }));
          await MoDownloads.instance.load();
          // 订阅加的任务：每次同步完核实 qBittorrent 里真有。
          MoSubscriptions.instance.attach();
          // 从找番建的站点订阅源走蜜柑客户端的队列和冷却，和番剧页共用一个客户端。
          MoFeeds.instance.addSiteGate(MoMikanFeedGate(MoDiscoverVersions.instance.mikanClient));
          // 动漫花园、ACG.RIP 的站点订阅源：各走自己站的客户端，和番剧页共用。
          for (final site in MoReleaseSite.values) {
            MoFeeds.instance.addSiteGate(MoSiteFeedGate(site, () => MoDiscoverVersions.instance.siteClient(site)));
          }
          // 自动下载：总开关开着、有订阅打开了才有定时器；启动这一轮把订阅源里还在的新条目补上。
          final auto = MoAutoDownloader.instance;
          auto.onAdded = (n) {
            if (!mounted) return;
            BlurSnackBar.show(context, MoAutoText.addedToast(n),
                actionText: MoAutoText.goSee, onAction: () => _nav.go(const MoRoute.downloads()), duration: const Duration(seconds: 5));
          };
          auto.onPaused = (s) {
            if (!mounted) return;
            BlurSnackBar.show(context, MoAutoText.toast(s.follow.title),
                actionText: MoAutoText.goSee,
                onAction: () => _nav.go(moShowRoute(s.follow.subjectId, s.follow.title) ?? const MoRoute.downloads(view: MoDlView.subscriptions)));
          };
          try {
            await auto.attach();
          } catch (e) {
            debugPrint('[MoShell] 自动下载没有启动: ${e.runtimeType}');
          }
        }()));
    MoRemoteConfirmGate.instance.attachPresenter(moShowRemoteConfirmDialog);
    MoSettingsRouter.register(_openSettingsFromRouter, leave: _leaveTo);
    _currentPageId = _pageIdAt(widget.tabController.index);
    if (_currentPageId != AppPageIds.video) {
      _lastNonVideoPageId = _currentPageId;
    }
    _nav.replace(MoRoute.forPage(_currentPageId));
    _nav.onApply = _apply;
    _nav.addListener(_onNavChanged);
    widget.tabController.addListener(_handleTabChanged);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    MoLargeScreenEntry.register(widget.onToggleLargeScreen);
    // 没有输入框获得焦点时关掉窗口的输入法上下文，中文输入法下快捷键照常生效。
    MoImeGuard.install();
    // 同一集两个版本时区分词写连接名。
    moInstallConnectionNames();
    if (widget.onDropFiles != null) MoFileDrop.register(_handleDrop);
  }

  void _handleDrop(List<String> paths) => widget.onDropFiles?.call(paths);

  void _onNavChanged() {
    final current = _nav.current;
    if (current is MoLibraryRoute) _lastLibrary = current;
    if (current.page == AppPageIds.discover) _lastDiscover = current;
    // 「添加订阅源」的路由只用一次（页面打开对话框后换掉它），不记成回来的地方。
    if (current is MoDownloadsRoute && !current.addFeed) _lastDownloads = current;
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant MoShellFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController.removeListener(_handleTabChanged);
      widget.tabController.addListener(_handleTabChanged);
    }
    if (!listEquals(
      oldWidget.pageDefinitions.map((e) => e.id).toList(),
      _pageIds,
    )) {
      _nav.retainEntries(<String>{..._pageIds, MoRoute.settingsEntry});
    }
    _currentPageId = _pageIdAt(widget.tabController.index);
    if (oldWidget.onToggleLargeScreen != widget.onToggleLargeScreen) {
      MoLargeScreenEntry.register(widget.onToggleLargeScreen);
    }
  }

  @override
  void dispose() {
    _preloadTimer?.cancel();
    MoNativeVideo.ownedShown.removeListener(_onOwnedShown);
    MoNativeVideo.yielded.removeListener(_onOwnedShown);
    MoNativeVideo.revealPending.removeListener(_onOwnedShown);
    MoManagedQbit.instance.removeListener(_onManagedQbit);
    MoNet.instance.removeListener(_onNetChanged);
    MoPlayerOpening.showsErrorsInPlace = false;
    MoRemoteConfirmGate.instance.detachPresenter(moShowRemoteConfirmDialog);
    MoSettingsRouter.unregister(_openSettingsFromRouter);
    widget.tabController.removeListener(_handleTabChanged);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    MoLargeScreenEntry.unregister(widget.onToggleLargeScreen);
    MoFileDrop.unregister(_handleDrop);
    MoTracking.instance.lastAuto.removeListener(_onAutoTrack);
    MoOnlineDanmaku.instance.removeListener(_onOnlineDanmakuChanged);
    if (MoAppUpdates.instance.onAutoFound == _onAppUpdateFound) MoAppUpdates.instance.onAutoFound = null;
    if (MoAppUpdates.instance.onReady == _onAppUpdateReady) MoAppUpdates.instance.onReady = null;
    if (MoAppUpdates.instance.onApplied == _onAppUpdateApplied) MoAppUpdates.instance.onApplied = null;
    _nav.removeListener(_onNavChanged);
    _nav.onApply = null;
    _nav.dispose();
    _mini.dispose();
    _playerScope.dispose();
    _railScope.dispose();
    _pageScope.dispose();
    _settingsMiddle.dispose();
    _settingsRight.dispose();
    _libraryMiddle.dispose();
    _libraryRight.dispose();
    _downloadsMiddle.dispose();
    _downloadsRight.dispose();
    _downloadsSearch.dispose();
    _homeSearch.dispose();
    _discoverSearch.dispose();
    _downloadsAdd.dispose();
    _search.dispose();
    _librarySearch.dispose();
    super.dispose();
  }

  /// `TabController` 变了。不是按路由切的（开始播放、底座设了下标、滑动）：只记历史。
  void _handleTabChanged() {
    final next = _pageIdAt(widget.tabController.index);
    if (next == _currentPageId) return;
    _currentPageId = next;
    if (next != AppPageIds.video) {
      _lastNonVideoPageId = next;
      _emptyPlayer = false;
    }
    if (!_applying) {
      // 别处切了页（比如开始播放）：设置页让开。
      _settingsOpen = false;
      _nav.visit(MoRoute.forPage(next));
    }
    if (mounted) setState(() {});
  }

  /// 按路由显示：切到路由画在的那一页（[MoRoute.page]）；页面自己看路由（媒体库、下载、找番那一页）。
  void _apply(MoRoute route) {
    // 切页面时收掉悬停提示：离开的页面不再收到鼠标移出，提示会一直浮着。
    Tooltip.dismissAllToolTips();
    if (route is MoSettingsRoute) {
      _showSettings(route.pageId);
      return;
    }
    final index = appPageIndexById(widget.pageDefinitions, route.page);
    if (index < 0) return;
    if (_settingsOpen) setState(() => _settingsOpen = false);
    _switchTab(index);
  }

  void _switchTab(int index) {
    if (index == widget.tabController.index) return;
    final was = _applying;
    _applying = true;
    try {
      widget.tabController.index = index;
    } finally {
      _applying = was;
    }
  }

  void _selectPage(String pageId) =>
      _nav.go(switch (pageId) {
        AppPageIds.mediaLibrary => _lastLibrary ?? const MoRoute.library(),
        AppPageIds.torrent => switch (_lastDownloads) {
            final r? when !r.undecided => r,
            _ => moDownloadsStart(MoSubscriptions.instance),
          },
        AppPageIds.discover => _lastDiscover ?? const MoRoute.browse(),
        _ => MoRoute.forPage(pageId),
      });

  void _leaveTo(String pageId) => _selectPage(pageId);

  /// 设置页开着（入口栏里一个正常的入口，分类在中栏）。
  bool _settingsOpen = false;
  String _settingsPage = MoSettingsPageIds.appearance;
  int _settingsGeneration = 0;

  void _openSettingsFromRouter(String? unifiedEntryId) {
    _openSettings(unifiedEntryId == null
        ? null
        : MoSettingsPageIds.fromUnifiedEntry(unifiedEntryId));
  }

  bool _firewallHintShown = false;

  /// 第一次启动下载器：Windows 会弹防火墙框，摩多在窗口底部说一声。框里「名称」一栏是 exe 的文件说明「qBittorrent - A
  /// Bittorrent Client」，所以提示写 qBittorrent。
  void _onManagedQbit() {
    final m = MoManagedQbit.instance;
    if (!m.firewallHintPending || _firewallHintShown || !mounted) return;
    _firewallHintShown = true;
    // 出过就算看过：点「知道了」、点「×」都一样，以后不再出。
    BlurSnackBar.show(context, MoShellText.firewallHint,
        actionText: MoShellText.gotIt, onAction: () {}, duration: const Duration(days: 1), behindDialogs: true);
    unawaited(m.dismissFirewallHint());
  }

  /// 设置 → 网络里的代理改了：下载器的代理是「和摩多用同一个」时跟着送一次。
  void _onNetChanged() {
    final prefs = MoQbitPrefs.instance;
    if (!prefs.loaded || prefs.proxyMode != MoQbitProxyMode.moduo) return;
    if (MoDownloads.instance.connection != MoDownloadsConnection.connected) return;
    unawaited(() async {
      final c = await MoManagedQbit.instance.connectedClient();
      if (c == null) return;
      try {
        await prefs.set(const {'moduo_proxy_mode': 'moduo'}, client: c);
      } finally {
        c.close();
      }
    }());
  }

  /// 打开设置（入口栏的设置、`Ctrl ,`、底座别处的「打开设置」）。
  void _openSettings([String? page]) => _nav.go(MoRoute.settings(pageId: page ?? _settingsPage));

  void _showSettings(String? page) {
    if (!mounted) return;
    // 在播放层里先离开播放层（视频暂停、保持打开）。
    if (_currentPageId == AppPageIds.video && (widget.hasVideo || _emptyPlayer)) {
      final target = _lastNonVideoPageId;
      final index = appPageIndexById(widget.pageDefinitions, target != null && _pageIds.contains(target) ? target : AppPageIds.home);
      if (index >= 0) _switchTab(index);
    }
    setState(() {
      if (page != null && page != _settingsPage) {
        _settingsPage = page;
        _settingsGeneration++;
      }
      _settingsOpen = true;
    });
  }

  /// 设置里换了分类：记一步历史（后退回到上一个分类）。
  void _onSettingsPageChanged(String page) {
    _settingsPage = page;
    _nav.visit(MoRoute.settings(pageId: page));
  }

  void _goBack() => _nav.back();
  void _goForward() => _nav.forward();

  /// 回到播放层。
  void _returnToPlayerLayer() => _selectPage(AppPageIds.video);

  bool get _reduceMotion => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 圆现在（或者收完以后）在窗口里的位置。
  Rect _miniRect() => MoMiniPlayerPosition.instance.value
      .rectIn(MediaQuery.sizeOf(context), topInset: MoSize.layout.titlebarHeight);

  /// 现在能不能放圆形遮罩：有小窗、系统设置里没关动画。
  bool get _canAnimateMini => MoMiniPlayer.animated && !_reduceMotion && widget.playerFrameBuilder != null;

  /// 没有视频时的空播放层放不放圆形遮罩：和有视频时一样。有视频
  /// 时 mpv 接管、开着「圆形过渡」是 runner 放 280 毫秒的圆（[MoNativeVideo.expandOwned]、`ownedCollapse`）；空页
  /// 没有 mpv 的窗口，用摩多自己的圆形遮罩（[MoMiniReveal]，同样 280 毫秒），画的只是黑底和两个按钮，不会慢。
  bool get _canAnimateEmpty =>
      _canAnimateMini ||
      ((MoShellFrame.ownedCircleForTest ?? (PlayerFactory.mpvOwnsPlayback && PlayerFactory.mpvOwnsCircle)) &&
          !_reduceMotion &&
          widget.playerFrameBuilder != null);

  /// 正在放的过渡马上停掉（又按了返回、又点了圆），它放完要做的事马上做。
  void _finishMiniTransition() {
    if (_miniCircle == null) return;
    _mini.stop();
    _miniProbe?.stop();
    final done = _miniDone;
    setState(() {
      _miniProbe = null;
      _miniDone = null;
      _miniCircle = null;
    });
    done?.call();
  }

  /// 放一次圆形遮罩的过渡（[MoMiniReveal]，包着窗口最上面那层活的播放层）。收起时下面已经换回摩多界面；展开时下面还是
  /// 原来的界面，放完（[done]）才切到播放层。动画从下一帧才开始走，切换的那一帧（下面换页面、重排）不吃掉动画的开头。
  void _runMiniTransition({required bool leaving, required Rect circle, VoidCallback? done}) {
    _finishMiniTransition();
    debugPrint('[MoMiniPlayer] ${leaving ? '返回，收成圆' : '点圆，展开'} 圆在 ${circle.left.round()},${circle.top.round()} 直径 ${circle.width.round()} ${moLogClock()}');
    setState(() {
      _miniLeaving = leaving;
      _miniCircle = circle;
      _miniDone = done;
    });
    _mini.value = 0;
    final probe = _miniProbe = MoFrameProbe.start(leaving ? '收起' : '展开',
        clickMicros: MoBackTimeline.running ? MoBackTimeline.beganMicros : null);
    // 空的播放层（只有黑底和两个按钮）：切换那一帧很轻，圆在这一帧就起步，第二帧就动（有视频时 runner 的圆触发后约
    // 20 毫秒开始放，空页原来要到第三帧才动，慢一帧多）。有视频时照旧下一帧才起步，不让切换那一帧吃掉开头。
    void start() {
      if (leaving) MoBackTimeline.mark('切换的那一帧做完');
      if (!mounted || _miniProbe != probe) return;
      _mini.forward(from: 0).whenCompleteOrCancel(() {
        probe.stop();
        if (!mounted || _miniProbe != probe) return;
        final done = _miniDone;
        setState(() {
          _miniCircle = null;
          _miniProbe = null;
          _miniDone = null;
        });
        done?.call();
      });
    }
    if (_miniEmpty) {
      start();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => start());
    }
  }

  /// 左上角「返回」和 `Esc`：视频暂停，摩多界面马上换回来；播放层原地不动，用圆形遮罩收到圆形小窗的位置，
  /// 收完就是那个圆。没有视频时的播放层也一样。
  void _backFromPlayerLayer() {
    MoNativeVideo.clearYield();
    MoMpvPanel.closeNow();   // mpv 接管时右栏的面板
    // 试验：mpv 自己开窗时，先换界面、这一帧画好再藏 mpv 的窗口（MoNativeVideo.leaveOwned）。
    final vsOwned = context.read<VideoPlayerState?>();
    if (vsOwned != null && MoNativeVideo.ownsWindow(vsOwned) && !_ownedLeaving && _currentPageId == AppPageIds.video) {
      // 藏窗口之前再按返回不重复走；回调里 _ownedLeaving 还是 true，走下面原来的返回。
      _ownedLeaving = true;
      unawaited(MoNativeVideo.leaveOwned(vsOwned, _backFromPlayerLayer, pageUnder: _mpvOwnsVideo(), ball: _miniRect())
          .whenComplete(() => _ownedLeaving = false));
      return;
    }
    MoBackTimeline.begin('返回');
    final inPlayer = (widget.hasVideo || _emptyPlayer) && _currentPageId == AppPageIds.video;
    final emptyNow = _emptyPlayer && !widget.hasVideo;
    final animate = inPlayer && (emptyNow ? _canAnimateEmpty : _canAnimateMini);
    _miniEmpty = _emptyPlayer;
    _emptyPlayer = false;
    // 放遮罩时先暂停、再换页面，暂停引起的重建和换页面并进同一帧；原来暂停放在换页面那一帧之后，
    // 正好压在遮罩动画的第一帧上。build 里离开播放层的通知就不再发第二次（[_leftEarly]）。
    // 直接切（不放遮罩）时反过来：换页面那一帧只做换页面，暂停由 build 在这一帧之后发（离开播放层的通知）。
    if (animate && _currentPageId == AppPageIds.video && widget.onLeavePlayerLayer != null) {
      _leftEarly = true;
      widget.onLeavePlayerLayer!();
    }
    _leavePlayerLayer();
    MoBackTimeline.mark('换回摩多界面（同步部分）');
    if (animate) {
      _runMiniTransition(leaving: true, circle: _miniRect());
    } else if (inPlayer) {
      final c = _miniRect();
      debugPrint('[MoMiniPlayer] 返回（直接切） 圆在 ${c.left.round()},${c.top.round()} 直径 ${c.width.round()} ${moLogClock()}');
      _probeSwitch('返回');
    }
  }

  /// 直接切（[MoMiniPlayer.animated] 关着）时记一下切换那一帧：点下去到这一帧画完多久，日志里一行（[MoFrameProbe]）。
  void _probeSwitch(String label) {
    if (!MoFrameProbe.enabled) {
      MoBackTimeline.end('切换（同步部分）');
      return;
    }
    final probe = MoFrameProbe.start(label, clickMicros: MoBackTimeline.running ? MoBackTimeline.beganMicros : null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MoBackTimeline.end('切换的那一帧构建完');
      probe.markFirstMove();
      Timer(const Duration(milliseconds: 150), probe.stop);
    });
  }

  /// 左键点圆形小窗：点下去那一刻播放层就完整地出来（有视频时保持暂停、停在原来的进度；没有视频时是空状态），用圆形遮罩
  /// 从圆放大露出来；放完下面才切到播放层。
  void _openFromMiniPlayer(Rect circle) {
    MoBackTimeline.begin('点圆');
    if (widget.hasVideo) {
      widget.onOpenMiniPlayer?.call();
      _miniEmpty = false;
    } else {
      debugPrint('[MoMiniPlayer] 没有视频，进空的播放层 ${moLogClock()}');
      _miniEmpty = true;
      // 别处已经切到了视频页（画布里的占位页）时，切页不会重建，这里自己重建一次。
      setState(() => _emptyPlayer = true);
    }
    if (widget.hasVideo ? _canAnimateMini : _canAnimateEmpty) {
      _runMiniTransition(leaving: false, circle: circle, done: () {
        _returnToPlayerLayer();
        // 没有视频时是空的播放层，mpv 的窗口不出来
        if (widget.hasVideo) unawaited(MoNativeVideo.showOwned());
      });
    } else {
      debugPrint('[MoMiniPlayer] 点圆，展开（直接切） ${moLogClock()}');
      final vsOwned = context.read<VideoPlayerState?>();
      if (widget.hasVideo && vsOwned != null && MoNativeVideo.ownsWindow(vsOwned)) {
        // 试验：mpv 自己开窗时先把它的窗口显示出来（DWM 先给它上一次的画面），摩多再换到播放层，中间不露出别的
        if (PlayerFactory.mpvOwnsCircle) {
          // 圆形展开：过渡窗口从圆放大，放完 runner 取消 mpv 的隐身；摩多马上在逻辑上回到播放层（底下的页面不变）
          unawaited(MoNativeVideo.expandOwned(circle).then((ok) {
            if (!mounted) return;
            if (!ok) {
              unawaited(MoNativeVideo.showOwned());
            }
            _returnToPlayerLayer();
            _probeSwitch('点圆');
          }));
          return;
        }
        unawaited(MoNativeVideo.showOwned().whenComplete(() {
          if (!mounted) return;
          _returnToPlayerLayer();
          _probeSwitch('点圆');
        }));
        return;
      }
      _returnToPlayerLayer();
      _probeSwitch('点圆');
    }
  }

  /// 离开播放层，回到进来之前的页面；视频暂停、保持打开（窗口里出现圆形小窗）。
  void _leavePlayerLayer() {
    final target = _lastNonVideoPageId;
    if (target != null && _pageIds.contains(target)) {
      _selectPage(target);
    } else {
      _selectPage(AppPageIds.home);
    }
  }

  /// 「正在打开」时的取消和返回：回到进来之前的页面，作废这次打开。
  void _cancelOpening() {
    if (_currentPageId == AppPageIds.video) _leavePlayerLayer();
    widget.onCancelOpening?.call();
  }

  /// 关闭视频（控制条上的「关闭该视频」、画面右键菜单、播完最后一集）：先回到进来之前的页面（照返回的圆形遮罩收起），
  /// 收完再停止播放（收的时候圆里还是原来的画面）；小窗变成没有视频的样子。
  void _closeVideoAndLeave() {
    debugPrint('[MoMiniPlayer] 关闭视频 ${moLogClock()}');
    final close = widget.onCloseVideo;
    // mpv 自己开窗时（控制条的「关闭该视频」、右键菜单的「关闭视频」）：先藏 mpv 的窗口再离开播放层、关视频，和返回一样
    // 走 leaveOwned（不放圆形收起：视频要关了）。以前只换了页面，mpv 的窗口一直盖在页面上面。
    final vsOwned = context.read<VideoPlayerState?>();
    if (vsOwned != null && MoNativeVideo.ownsWindow(vsOwned) && !_ownedLeaving && _currentPageId == AppPageIds.video) {
      _ownedLeaving = true;
      MoNativeVideo.clearYield();
      MoMpvPanel.closeNow();
      unawaited(MoNativeVideo.leaveOwned(vsOwned, () {
        if (!mounted) return;
        _miniEmpty = false;
        _leavePlayerLayer();
        close?.call();
      }, pageUnder: _mpvOwnsVideo()).whenComplete(() => _ownedLeaving = false));
      return;
    }
    if (_currentPageId == AppPageIds.video) {
      final animate = widget.hasVideo && _canAnimateMini;
      _miniEmpty = false;
      _leavePlayerLayer();
      if (animate) {
        _runMiniTransition(leaving: true, circle: _miniRect(), done: close);
        return;
      }
    }
    close?.call();
  }

  List<MoNavEntry> get _mainEntries => moMainNavEntries(_pageIds);

  /// 三个焦点区：入口栏、中栏（有中栏的入口）、右栏（`F6`）。
  List<FocusScopeNode> get _focusRegions {
    final library = !_settingsOpen && _currentPageId == AppPageIds.mediaLibrary;
    final downloads = !_settingsOpen && _currentPageId == AppPageIds.torrent && hasMiddle;
    return <FocusScopeNode>[
      _railScope,
      if (_settingsOpen) _settingsMiddle,
      if (library) _libraryMiddle,
      if (downloads) _downloadsMiddle,
      if (_settingsOpen)
        _settingsRight
      else if (library)
        _libraryRight
      else if (downloads)
        _downloadsRight
      else
        _pageScope,
    ];
  }

  void _cycleFocus({required bool forward}) {
    final regions = _focusRegions;
    final at = regions.indexWhere((n) => n.hasFocus);
    final next = at < 0 ? (forward ? 0 : regions.length - 1) : (at + (forward ? 1 : -1)) % regions.length;
    moFocusRegion(regions[next]);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if ((_lastPlayerLayer ?? false) &&
        widget.playerOpening &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _cancelOpening();
      return true;
    }
    if ((_lastPlayerLayer ?? false) && _emptyPlayer && !widget.hasVideo && !widget.playerOpening) {
      // 没有视频时的播放层：没有播放快捷键，只接返回和打开文件。
      final kb = HardwareKeyboard.instance;
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _backFromPlayerLayer();
        return true;
      }
      if (kb.isControlPressed && !kb.isAltPressed && !kb.isShiftPressed && event.logicalKey == LogicalKeyboardKey.keyO) {
        widget.onOpenFile();
        return true;
      }
      return false;
    }
    if (_lastPlayerLayer ?? false) return false;
    if (MoShortcutsPage.recording.value) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed;
    final alt = keyboard.isAltPressed;
    final shift = keyboard.isShiftPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f6 && !ctrl && !alt) {
      _cycleFocus(forward: !shift);
      return true;
    }
    if (ctrl && !alt && !shift) {
      if (key == LogicalKeyboardKey.keyF) {
        final search = _settingsOpen
            ? _search.value
            : switch (_currentPageId) {
                AppPageIds.mediaLibrary => _librarySearch.value,
                AppPageIds.home => _homeSearch.value,
                AppPageIds.discover => _discoverSearch.value,
                _ => null,
              };
        if (search != null && search.context != null) {
          search.requestFocus();
          return true;
        }
        return false;
      }
      if (key == LogicalKeyboardKey.keyO) {
        widget.onOpenFile();
        return true;
      }
      // 下载页的「添加下载」。别的页面不接这个键。
      if (key == LogicalKeyboardKey.keyN && currentEntry == AppPageIds.torrent) {
        final add = _downloadsAdd.value;
        add?.call();
        return add != null;
      }
      if (key == LogicalKeyboardKey.comma) {
        _openSettings();
        return true;
      }
      const digits = <LogicalKeyboardKey>[
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
      ];
      final slot = digits.indexOf(key);
      final entries = _mainEntries;
      if (slot >= 0 && slot < entries.length && slot < moNavShortcutCount) {
        _selectPage(entries[slot].pageId);
        return true;
      }
    }
    if (alt && !ctrl && !shift) {
      if (key == LogicalKeyboardKey.arrowLeft && _nav.canGoBack) {
        _goBack();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowRight && _nav.canGoForward) {
        _goForward();
        return true;
      }
    }
    return false;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_lastPlayerLayer ?? false) return;
    if (event.buttons & kBackMouseButton != 0) {
      _goBack();
    } else if (event.buttons & kForwardMouseButton != 0) {
      _goForward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final l10n = context.l10n;
    // 播放层和首页的文案按这里的语言取（语言一变外框重建，下面跟着重建）。
    MoL10n.update(context);
    _currentPageId = _pageIdAt(widget.tabController.index);
    // 没有视频时点圆进来的空播放层：开始打开视频、有了视频就不算空的了。
    if (widget.hasVideo || widget.playerOpening) _emptyPlayer = false;
    final playerLayer = moIsPlayerLayerActive(
      currentPageId: _currentPageId,
      hasVideo: widget.hasVideo || widget.playerOpening || _emptyPlayer,
      playerDetached: widget.playerDetached,
    );
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final layerChanged =
        _lastPlayerLayer != null && _lastPlayerLayer != playerLayer;
    final leftEarly = _leftEarly;
    _leftEarly = false;
    if (layerChanged && !(leftEarly && !playerLayer) && (widget.hasVideo || widget.playerOpening || !playerLayer)) {
      // 离开播放层时暂停，回来时继续。放到帧后做，不在 build 里改状态。离开时不管有没有视频都通知
      // （视频还在打开、没算「有视频」时也要停着）。
      final callback =
          playerLayer ? widget.onEnterPlayerLayer : widget.onLeavePlayerLayer;
      if (callback != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) callback();
        });
      }
    }
    _lastPlayerLayer = playerLayer;
    if (layerChanged && playerLayer && widget.hasVideo) {
      // 不管从哪条路进的播放层，mpv 的窗口都要出来（[MoNativeVideo.ensureShownInPlayerLayer]）
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) MoNativeVideo.ensureShownInPlayerLayer('entered');
      });
    }
    // 由 mpv 接管时：逻辑上在播放层，画面上是 mpv 的窗口盖着「已经返回」的样子（[_mpvOwnsVideo]）。
    final underMpv = playerLayer && _mpvOwnsVideo();
    final shownLayer = playerLayer && !underMpv;
    // mpv 盖着时内容区和入口栏照收起后的样子画原来那一页（返回时圆外露出来的、直接切时一下子出现的都是它）
    final underMpvPage = underMpv ? _lastNonVideoPageId : null;
    _railPageId = underMpvPage ?? _currentPageId;
    _activePageId = underMpvPage ?? _currentPageId;
    _activeCoveredByPlayer = shownLayer;
    _underMpvNow = underMpv;
    // 外框露出来（不在播放层、也没被 mpv 的窗口盖着）才预建；mpv 盖着时要保持一帧不画。
    _schedulePreload(exposed: !shownLayer && !underMpv);

    const railWidth = MoRailStyle.width;
    final titlebarHeight = MoSize.layout.titlebarHeight;
    // 正在打开、mpv 的窗口还藏着时也先发过去（顶栏、窗口状态、小球的位置）。
    if (underMpv || (playerLayer && widget.hasVideo && MoNativeVideo.revealPending.value)) {
      final fullscreen = context.select<VideoPlayerState?, bool>((v) => v?.isFullscreen ?? false);
      // 标题栏浮在视频上：mpv 的窗口盖满客户区，标题栏是它的顶栏
      MoNativeVideo.setOwnedTopBar(MoUosc.enabled || !MoMpvPanel.isOpen);
      final vsBar = context.read<VideoPlayerState?>();
      if (vsBar != null) {
        MoNativeVideo.setOwnedWindowState(
            maximized: widget.isMaximized || fullscreen,
            fullscreen: fullscreen,
            pinned: MoWindowPin.pinned.value,
            title: moDisplayNameOf(vsBar).full,
            titleMain: moDisplayNameOf(vsBar).work,
            titleSub: moDisplayNameOf(vsBar).episode ?? '');
      }
      MoNativeVideo.setOwnedBall(_miniRect(), PlayerFactory.mpvOwnsCircle);
    }
    final duration =
        reduceMotion || layerChanged ? Duration.zero : MoMotion.slow;

    final content = MoPlayerLayerScope(
      topRightReserved: shownLayer ? titlebarHeight : 0,
      playerLayerActive: shownLayer,
      onLeave: _backFromPlayerLayer,
      onCloseVideo: _closeVideoAndLeave,
      child: TabControllerScope(
        controller: widget.tabController,
        enabled: true,
        child: Stack(
          children: [
            // 设置盖在页面上面时，底下的页面不进语义树（读屏读不到被盖住的东西；切到设置那一帧也不用给它们算位置）。
            // 在播放层里（播放层显示着、或者 mpv 的窗口盖着）时也不进：mpv 的窗口露出来时页面栈
            // 临时指回原来那一页，原来它的整棵语义子树会用原来的 id 接回去、开下一集时又脱下，正是框架已知会出错的那条路
            // （「挂空的节点」）。排除以后只在收起成小球时整块回来一次。
            // 排除着的时候也不接悬停、不弹提示：提示是挂在窗口最上面那层的，触发它的按钮却在排除的这块里，弹出来的那个
            // 节点引擎认不上父节点，整棵无障碍树从此收不下更新（隐藏桌面实测，`… will not be in the tree`）。
            ExcludeSemantics(
              excluding: (_settingsOpen && !shownLayer) || playerLayer,
              child: _moQuietUnderPlayer(playerLayer, FocusScope(
              node: _pageScope,
              child: SwitchableView(
                enableAnimation: false,
                keepAlive: true,
                preloadIndices: _preloadPages,
                currentIndex: widget.tabController.index,
                displayIndexOverride: underMpvPage == null ? null : appPageIndexById(widget.pageDefinitions, underMpvPage),
                physics: const PageScrollPhysics(),
                onPageChanged: (index) {
                  if (widget.tabController.index != index) {
                    widget.tabController.index = index;
                  }
                },
                children: [
                  // 视频那一页不在这里（窗口最上面那层播放层里，见 [_buildPlayerLayer]），这里占个位。
                  for (var i = 0; i < widget.pages.length; i++)
                    i == _videoIndex ? const SizedBox.shrink() : RepaintBoundary(child: _pageAt(context, i)),
                ],
              ),
            )),
            ),
            // 设置：入口栏里一个正常的入口，分类在中栏。摆在页面上面，底下的页面不重建。
            if (_settingsOpen && !shownLayer)
              Positioned.fill(
                child: ColoredBox(
                  color: c.surfaceCanvas,
                  child: MoShellFocus(
                    middle: _settingsMiddle,
                    right: _settingsRight,
                    search: _search,
                    child: MoSettingsPage(
                      key: ValueKey('mo-settings-$_settingsGeneration'),
                      initialPage: _settingsPage,
                      onPageChanged: _onSettingsPageChanged,
                      pageBuilder: widget.settingsPageBuilder ?? moBuildSettingsPage,
                      onEnterLargeScreen: widget.onToggleLargeScreen == null
                          ? null
                          : () {
                              _nav.go(MoRoute.forPage(_lastNonVideoPageId ?? AppPageIds.home));
                              widget.onToggleLargeScreen!();
                            },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    // 注意：内容永远是 Stack 的第二个孩子（第一个是一直挂着的收起预热）、外面包的组件层级也不变，
    // 进出播放层时页面（包括播放器）不会被重建。
    // 外面套一层透明 Scaffold：旧页面原来都在 CustomScaffold 的 Scaffold
    // 里，依赖它提供的 Material 祖先（文字样式、Ink、Tooltip 等）。
    return MoNavScope(
      nav: _nav,
      child: Scaffold(
        primary: false,
        backgroundColor: Colors.transparent,
        body: Listener(
          onPointerDown: _handlePointerDown,
          child: ColoredBox(
            // mpv 的窗口给对话框、出错界面让开时，播放区底下没有视频窗口：画不透明的黑底，不然透出桌面。
            color: shownLayer
                ? (MoNativeVideo.yielded.value || MoNativeVideo.revealPending.value ? MoPlayerColors.canvas : Colors.transparent)
                : c.surfaceFrame,
            child: TickerMode(
              enabled: !underMpv,
              child: Stack(
              children: [
                // 收起的预热（MoMiniWarmup）：启动后空闲时画几帧，被上面的界面盖住；画完是空的，但一直在这个位置。
                Positioned.fill(
                  child: MoMiniWarmup(
                    circle: _miniRect,
                    busy: () => context.read<VideoPlayerState>().status == PlayerStatus.playing,
                    frame: widget.playerFrameBuilder,
                    texture: context.read<VideoPlayerState?>()?.player.textureId,
                    onStart: _warmShellUnderPlayer,
                    skip: _nativeVideoOutput,
                  ),
                ),
                // 画布在播放层里也留在原来的位置、原来的大小（被不透明的播放层盖着，原生视频时是透明的占位页）：
                // 原来进出播放层时画布在整个窗口和右下那块之间跳，所有留着的页面跟着重排，媒体库页的 LayoutBuilder
                // 每次都重建概览，大库下返回、展开的头一帧多十几毫秒（返回慢半拍）。
                AnimatedPositioned(
                  duration: duration,
                  curve: MoMotion.standard,
                  left: railWidth,
                  top: titlebarHeight,
                  right: 0,
                  bottom: 0,
                  // 页面底下给小球让出位置。只跟着球的位置变，不跟进出播放层变：
                  // 进出播放层时改边距会让所有留着的页面重排（上面那条说的「返回慢半拍」）。
                  child: _MoCanvas(
                    plain: shownLayer && !_paintChrome,
                    child: widget.playerFrameBuilder == null
                        ? content
                        : ValueListenableBuilder<MoMiniPos>(
                            valueListenable: MoMiniPlayerPosition.instance,
                            child: content,
                            builder: (context, pos, child) {
                              final mq = MediaQuery.of(context);
                              return MediaQuery(
                                data: mq.copyWith(padding: mq.padding.copyWith(bottom: math.max(mq.padding.bottom, moMiniBallBottomInset(pos)))),
                                child: child!,
                              );
                            },
                          ),
                  ),
                ),
                // mpv 盖着时顶上露出来的一条：播放层的标题条（返回、标题、窗口按钮，空白处拖动窗口）。
                if (underMpv)
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    height: titlebarHeight,
                    // 播放层标题条自带的阴影是叠在视频上的，这里不能溢出到下面的页面（圆形展开时会看见）
                    child: ClipRect(child: ColoredBox(
                      color: Colors.black,
                      child: Stack(children: [
                        Positioned.fill(
                          child: MoWindowDragArea(
                            onStartDrag: widget.onStartWindowDrag,
                            onDoubleClick: widget.onMaximizeRestore,
                          ),
                        ),
                        Positioned.fill(
                          child: MoPlayerLayerScope(
                            topRightReserved: titlebarHeight,
                            playerLayerActive: true,
                            onLeave: _backFromPlayerLayer,
                            onCloseVideo: _closeVideoAndLeave,
                            child: _buildPlayerChrome(context, l10n, alwaysShown: true),
                          ),
                        ),
                      ]),
                    )),
                  )
                else if (!shownLayer || _paintChrome)
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    height: titlebarHeight,
                    child: _moChromeUnderPlayer(shownLayer, hideSemantics: playerLayer, MoTitlebar(
                      onBack: _nav.canGoBack ? _goBack : null,
                      onForward: _nav.canGoForward ? _goForward : null,
                      isMaximized: widget.isMaximized,
                      onMinimize: widget.onMinimize,
                      onMaximizeRestore: widget.onMaximizeRestore,
                      onClose: widget.onClose,
                      onStartDrag: widget.onStartWindowDrag,
                      trailing: MoDownloadSpeedChip(onTap: () => _nav.go(const MoRoute.downloads())),
                      onTogglePin: widget.onToggleAlwaysOnTop,
                    )),
                  ),
                if (!shownLayer || _paintChrome)
                  Positioned(
                    left: 0,
                    top: titlebarHeight,
                    bottom: 0,
                    width: railWidth,
                    // 「下载」上的任务数跟着下载器变，头像跟着 Bangumi 的连接变。
                    child: _moChromeUnderPlayer(shownLayer, hideSemantics: playerLayer, FocusScope(
                      node: _railScope,
                      child: ListenableBuilder(
                        listenable: Listenable.merge([MoDownloads.instance, MoBangumiAccount.instance]),
                        builder: (context, _) => _buildRail(context),
                      ),
                    )),
                  ),
                // 圆形小窗：在所有页面（包括设置）之上；对话框、菜单、提示在导航层，比它高。
                ..._buildMiniPlayer(context, shownLayer && !_paintChrome),
                // mpv 盖着时右边那一栏：摩多自己的面板（选集、设置），开着时 mpv 让出这一栏（MoMpvPanel）；
                // 在小球之上（收起后的样子里小球在右下角，会压在面板上）
                if (underMpv && MoMpvPanel.floating)
                  // 浮在画面上的面板：右 24、底 104，高最多 480（矮窗口收到离顶 48），全屏一样；和 runner 挖的洞一样大
                  Positioned(
                    top: MoMpvPanel.floatTop,
                    right: MoMpvPanel.floatRight,
                    bottom: MoMpvPanel.floatBottom,
                    width: MoMpvPanel.columnWidth,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: MoMpvPanel.floatHeight),
                        child: SizedBox(
                          height: double.infinity,
                          child: MoMpvPanelColumn(videoState: context.read<VideoPlayerState>()),
                        ),
                      ),
                    ),
                  )
                else if (underMpv)
                  Positioned(
                    top: context.select<VideoPlayerState?, bool>((v) => v?.isFullscreen ?? false) ? 0 : titlebarHeight,
                    right: 0,
                    bottom: 0,
                    width: MoMpvPanel.columnWidth,
                    child: MoMpvPanelColumn(videoState: context.read<VideoPlayerState>()),
                  ),
                // 播放层：在最上面，盖住整个窗口；进出时用圆形遮罩（[MoMiniReveal]）。
                _buildPlayerLayer(context, l10n, shownLayer),
                // 拖文件进窗口时的提示，播放层里也有。
                if (widget.onDropFiles != null)
                  Positioned(
                    left: shownLayer ? 0 : railWidth,
                    top: shownLayer ? 0 : titlebarHeight,
                    right: 0,
                    bottom: 0,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: MoFileDrop.dragging,
                      builder: (context, dragging, _) => dragging
                          ? const MoDropOverlay()
                          : const SizedBox.shrink(),
                    ),
                  ),
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  int get _videoIndex => appPageIndexById(widget.pageDefinitions, AppPageIds.video);

  /// 外框露出来、空了 2 秒以后在后台先把媒体库页建好（不显示）：第一次点进媒体库时过渡动画中途停 90 毫秒左右
  /// （流畅度测试配置，300 部），是第一次建这一页（番剧列表、概览、海报）。播放层盖着、mpv 的窗口盖着时不做（不在播放时
  /// 抢界面线程），等回到外框再算。每次启动做一次。
  List<int> _preloadPages = const <int>[];
  Timer? _preloadTimer;
  bool _preloadDone = false;

  /// 按顺序预建的页面：先媒体库，再隔 2 秒下载页（第一次切到下载那一帧要现建列表的行、第一次排文字，最长一帧
  /// 27～29 毫秒，profile）。下载页藏着时数据变了不重建（[MoDownloadsPage]），不多出帧。
  static const List<String> _preloadOrder = <String>[AppPageIds.mediaLibrary, AppPageIds.torrent];

  void _schedulePreload({required bool exposed}) {
    if (!moShellPreloadEnabled || _preloadDone || _preloadTimer != null || !exposed) return;
    _preloadTimer = Timer(const Duration(seconds: 2), () {
      _preloadTimer = null;
      if (!mounted || _preloadDone || (_lastPlayerLayer ?? false)) return;
      final next = <int>[..._preloadPages];
      for (final id in _preloadOrder) {
        final i = appPageIndexById(widget.pageDefinitions, id);
        if (i >= 0 && !next.contains(i)) {
          next.add(i);
          break;
        }
      }
      if (next.length == _preloadPages.length) {
        _preloadDone = true;
        return;
      }
      if (next.length >= _preloadOrder.length) _preloadDone = true;
      MoStartupTrace.mark('preload ${next.length}');
      setState(() => _preloadPages = next);
    });
  }

  /// 预热时让播放层的圆形遮罩按真的样子画（[MoMiniReveal.warm]）：0 不透明，1 带一点点淡出，-1 不画。
  int _warmRevealFrame = -1;
  bool _shellWarmed = false;

  /// 预热时在播放层底下建顶栏、入口栏、圆形小窗，画布带边框和圆角（平时播放层里它们根本不建）。
  bool _paintChrome = false;

  /// 播放层底下临时画的顶栏、入口栏：不接收点击和焦点（被播放层盖着，只是画一次）。
  /// [hideSemantics]：在播放层里（mpv 盖着时外框照收起后的样子画着）不进语义树，同页面那一层。
  /// 不进语义树的同时也不接悬停、不弹提示（见页面那一层的说明）。
  Widget _moChromeUnderPlayer(bool playerLayer, Widget child, {bool hideSemantics = false}) => ExcludeSemantics(
      excluding: hideSemantics,
      child: _moQuietUnderPlayer(hideSemantics,
          IgnorePointer(ignoring: playerLayer, child: ExcludeFocus(excluding: playerLayer, child: child))));

  /// 在播放层里（mpv 盖着时也算）：不接指针、不弹提示。mpv 的窗口盖着整块客户区，本来也碰不到这底下。
  Widget _moQuietUnderPlayer(bool quiet, Widget child) =>
      IgnorePointer(ignoring: quiet, child: TooltipVisibility(visible: !quiet, child: child));

  /// 带视频直接启动后第一次返回慢半拍：引擎时间线显示切换那一帧和遮罩头几帧的光栅大半是在现编
  /// GL 着色器（FillRectOp、CircularRRectOp 各 3～6 毫秒）——收起后的外框（顶栏、入口栏、带圆角边框的画布、首页、圆形小窗）
  /// 和遮罩的圆形裁剪、圆边、淡出在这次启动里从来没画过。首页不跟着画：带视频直接启动时首页还没建过，临时显示会提前
  /// 初始化它（读库、联网），不只是画。Flutter 3.44 在 Windows 上不存着色器缓存，只能事先按一模一样的画法
  /// 画一次：视频画面第一次出来时（[MoMiniWarmup.onStart]），在播放层（不透明，盖满窗口）底下把收起后的样子摆出来三帧，
  /// 播放层本身按遮罩的画法画两帧（圆只切掉窗口四个角），再恢复。每次启动做一次。第一次收起 33～36 / 60～64 毫秒 →
  /// 15～17 / 28～32 毫秒（隐藏桌面，release）。
  /// 原生视频输出（mpv 自己上屏，Flutter 窗口透明盖在上面）：播放层底下画的东西会透出来盖住视频，两种预热都不做。
  bool _nativeVideoOutput() => context.read<VideoPlayerState?>()?.player.prefersPlatformVideoSurface ?? false;

  void _warmShellUnderPlayer() {
    if (_shellWarmed || !mounted || _nativeVideoOutput()) return;
    _shellWarmed = true;
    // 直接切（不放遮罩）时只预热外框（返回那一帧照样是第一次画顶栏、入口栏、画布、圆形小窗），遮罩的画法不用。
    final reveal = MoMiniPlayer.animated;
    setState(() {
      _warmRevealFrame = reveal ? 0 : -1;
      _paintChrome = true;
    });
    var frames = 0;
    void next(Duration _) {
      if (!mounted) return;
      if (++frames < 3) {
        setState(() => _warmRevealFrame = reveal && frames < 2 ? frames : -1);
        WidgetsBinding.instance.addPostFrameCallback(next);
        WidgetsBinding.instance.scheduleFrame();
      } else {
        setState(() {
          _warmRevealFrame = -1;
          _paintChrome = false;
        });
      }
    }
    WidgetsBinding.instance.addPostFrameCallback(next);
  }

  /// 播放层：视频那一页、顶栏、空状态、正在打开，一直按整个窗口排好，放在窗口最上面一层（进出播放层时不重排、不重建）。
  /// 在播放层里、过渡中显示；别处切到视频页但没进播放层（没有视频、播放器拆到独立窗口）时放回画布的位置。
  Widget _buildPlayerLayer(BuildContext context, AppLocalizations l10n, bool playerLayer) {
    final index = _videoIndex;
    if (index < 0 || index >= widget.pages.length) return const SizedBox.shrink();
    final transition = _miniCircle != null;
    final shown = playerLayer || transition;
    // mpv 盖着时（[_underMpvNow]）播放层完全不出来：不能按「画布里的视频页」摆进内容区压在原来那一页上（它的控件和
    // 顶部压暗在圆形过渡时会露出来，播放时也会让 Flutter 出帧）
    final inCanvas = !shown && _currentPageId == AppPageIds.video && !_settingsOpen && !_underMpvNow;
    final visible = shown || inCanvas;
    final titlebarHeight = MoSize.layout.titlebarHeight;
    final empty = (playerLayer && _emptyPlayer) || (transition && _miniEmpty);
    final opening = widget.playerOpening && shown;
    return Positioned(
      key: const ValueKey('mo-player-layer'),
      left: inCanvas ? MoRailStyle.width + 1 : 0,
      top: inCanvas ? titlebarHeight + 1 : 0,
      right: 0,
      bottom: 0,
      child: Offstage(
        offstage: !visible,
        child: TickerMode(
          enabled: visible,
          child: ExcludeFocus(
            excluding: !visible || transition,
            child: IgnorePointer(
              ignoring: transition,
              child: MoMiniReveal(
                key: const ValueKey('mo-mini-transition'),
                circle: _miniCircle,
                leaving: _miniLeaving,
                progress: _mini,
                warm: _warmRevealFrame >= 0 ? _warmRevealFrame : null,
                child: MoPlayerLayerScope(
                  topRightReserved: titlebarHeight,
                  playerLayerActive: playerLayer,
                  onLeave: _backFromPlayerLayer,
                  onCloseVideo: _closeVideoAndLeave,
                  child: TabControllerScope(
                    controller: widget.tabController,
                    enabled: true,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: FocusScope(
                            node: _playerScope,
                            child: RepaintBoundary(child: _pageAt(context, index)),
                          ),
                        ),
                        // 没有视频时点圆进来的播放层：「没有正在播放的视频」，打开文件、打开链接。
                        if (empty)
                          Positioned.fill(
                            child: MoPlayerEmptyView(onOpenFile: widget.onOpenFile, onOpenLink: widget.onOpenLink),
                          ),
                        // 打开视频时的「正在打开」/「打不开」，盖住旧页面的加载卡片。
                        if (opening)
                          Positioned.fill(
                            child: MoPlayerOpeningView(
                              onCancel: _cancelOpening,
                              onRetry: widget.onRetryOpening ?? () {},
                            ),
                          ),
                        if (shown) ...[
                          // 播放层沿用底座的做法：顶部 40 高一条可以拖动窗口、双击最大化。点它的空白处不传给
                          // 后面的视频（单击不暂停、双击不同时切全屏）。
                          // 播放页自己的按钮都在这条下面（topRightReserved），不受影响。
                          Positioned(
                            left: 0,
                            top: 0,
                            right: 0,
                            height: titlebarHeight,
                            child: MoWindowDragArea(
                              onStartDrag: widget.onStartWindowDrag,
                              onDoubleClick: widget.onMaximizeRestore,
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: 0,
                            right: 0,
                            height: titlebarHeight,
                            child: _buildPlayerChrome(context, l10n),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 播放界面是 uosc 时，摩多自己画的那几处播放层（没有视频时的空页、正在打开）的标题条：和 uosc 画的顶栏一个样
  /// （`windows/uosc/scripts/uosc/elements/TopBar.lua` 的 render_moduo）。
  /// 返回键 40 × 40 直角贴左上角，图标离左、离顶各 10；隔 8 是标题；右边面板键（只在 mpv 盖着时露出来
  /// 的那一条上）、置顶键、最小化、最大化 / 还原、关闭，都是 46 × 40 直角挨着；置顶键没置顶是空心图钉、置顶了是实心，
  /// 不靠底色；全屏时不放窗口键。
  /// 有视频时顶栏由 uosc 画（mpv 接管、界面是 uosc）：摩多自己画的播放层顶栏照它的样子。不是 mpv 接管时（Erika 内核、
  /// 其他平台）有视频时也是摩多自己的旧顶栏，空页跟着用旧的。
  bool get _uoscChromeStyle => MoShellFrame.uoscChromeForTest ?? (MoUosc.enabled && PlayerFactory.mpvOwnsPlayback);

  Widget _uoscChrome(BuildContext context, AppLocalizations l10n, {required bool fullscreen, required bool alwaysShown}) {
    final titleBuilder = widget.playerTitleBuilder;
    return Row(
      children: [
        MoUoscTopKey(
          key: const ValueKey('mo-player-back'),
          glyph: 'arrow_back',
          tooltip: '返回  Esc',
          width: MoSize.layout.titlebarHeight,
          onPressDown: MoNativeVideo.precaptureOwned,
          onTap: widget.playerOpening ? _cancelOpening : _backFromPlayerLayer,
        ),
        const SizedBox(width: MoSpace.s3),
        // 标题占满中间（没有标题时右边的键照样贴右；Flexible 加 Spacer 时空标题那一半会空着，键跑到中间）
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: IgnorePointer(
              child: titleBuilder == null ? const SizedBox.shrink() : titleBuilder(context),
            ),
          ),
        ),
        // 播放设置的侧栏入口不在这里：uosc 的顶栏已经没有它了（挪到控制条），收起、展开动画
        // 期间露出来的这一条要和 uosc 的顶栏一样，不然动画里多一个键、展开完又没了
        ValueListenableBuilder<bool>(
          valueListenable: MoWindowPin.pinned,
          builder: (context, pinned, _) => MoUoscTopKey(
            key: const ValueKey('mo-player-pin'),
            glyph: 'push_pin',
            outline: !pinned,
            tooltip: pinned ? l10n.moduoUnpinWindow : l10n.moduoPinWindow,
            onTap: widget.onToggleAlwaysOnTop,
          ),
        ),
        if (!fullscreen) ...[
          MoUoscTopKey(
            key: const ValueKey('mo-player-minimize'),
            glyph: 'remove',
            tooltip: l10n.moduoWindowMinimize,
            windowKey: true,
            onTap: widget.onMinimize,
          ),
          MoUoscTopKey(
            key: const ValueKey('mo-player-maximize'),
            glyph: widget.isMaximized ? 'filter_none' : 'crop_square',
            tooltip: widget.isMaximized ? l10n.moduoWindowRestore : l10n.moduoWindowMaximize,
            windowKey: true,
            onTap: widget.onMaximizeRestore,
          ),
          MoUoscTopKey(
            key: const ValueKey('mo-player-close'),
            glyph: 'close',
            tooltip: l10n.moduoWindowClose,
            windowKey: true,
            close: true,
            onTap: widget.onClose,
          ),
        ],
      ],
    );
  }

  /// 播放层的标题条（`.player-top`）：返回、番名和集名、窗口置顶、窗口
  /// 按钮。小窗按钮在小窗功能做好之前不出现。原来右上角临时的
  /// 「收起播放器」按钮去掉了，离开播放层由「返回」和 `Esc` 负责。
  /// 中间空着的部分是窗口拖动区（下面那条拖动层接收）。
  Widget _buildPlayerChrome(BuildContext context, AppLocalizations l10n, {bool alwaysShown = false}) {
    Widget chrome(bool fullscreen) {
      final titleBuilder = widget.playerTitleBuilder;
      if (_uoscChromeStyle) return _uoscChrome(context, l10n, fullscreen: fullscreen, alwaysShown: alwaysShown);
      return Row(
        children: [
          const SizedBox(width: MoSpace.s6),
          MoPlayerTopButton(
            key: const ValueKey('mo-player-back'),
            icon: Icons.arrow_back_rounded,
            tooltip: '返回  Esc',
            // mpv 接管、放圆形过渡时：按下就先取帧，松开时圆马上开始收
            onPressDown: MoNativeVideo.precaptureOwned,
            onTap: widget.playerOpening
                ? _cancelOpening
                : _backFromPlayerLayer,
          ),
          const SizedBox(width: MoSpace.s4),
          Flexible(
            child: IgnorePointer(
              child: titleBuilder == null
                  ? const SizedBox.shrink()
                  : titleBuilder(context),
            ),
          ),
          const Spacer(),
          // mpv 接管时（只在 mpv 盖着时露出来的这一条上）：打开右栏的设置面板（MoMpvPanel）
          if (alwaysShown) ...[
            ListenableBuilder(
              listenable: MoMpvPanel.controller,
              builder: (context, _) => MoPlayerTopButton(
                key: const ValueKey('mo-player-mpv-settings'),
                icon: Icons.tune_rounded,
                tooltip: moTooltip(MoPlayerText.settings, 'toggle_settings_panel'),
                selected: MoMpvPanel.controller.isOpen(MoPlayerPopup.settings),
                onTap: () => MoMpvPanel.toggle(MoPlayerPopup.settings),
              ),
            ),
            const SizedBox(width: MoSpace.s4),
          ],
          // 窗口置顶（快捷键 T）：常态线性图钉，置顶时实心图钉加选中底。
          ValueListenableBuilder<bool>(
            valueListenable: MoWindowPin.pinned,
            builder: (context, pinned, _) => MoPlayerTopButton(
              key: const ValueKey('mo-player-pin'),
              icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              tooltip: pinned ? l10n.moduoUnpinWindow : l10n.moduoPinWindow,
              selected: pinned,
              onTap: widget.onToggleAlwaysOnTop,
            ),
          ),
          if (fullscreen)
            const SizedBox(width: MoSpace.s6)
          else ...[
            const SizedBox(width: MoSpace.s4),
            MoWindowButtons(
              isMaximized: widget.isMaximized,
              onMinimize: widget.onMinimize,
              onMaximizeRestore: widget.onMaximizeRestore,
              onClose: widget.onClose,
              minimizeLabel: l10n.moduoWindowMinimize,
              maximizeLabel: l10n.moduoWindowMaximize,
              restoreLabel: l10n.moduoWindowRestore,
              closeLabel: l10n.moduoWindowClose,
              player: true,
            ),
          ],
        ],
      );
    }

    final builder = widget.playerChromeBuilder;
    // mpv 盖着时露出来的那一条是窗口唯一的标题条：一直显示，不跟着摩多自己控制条的自动隐藏淡出
    // 自己一块语义：不包的话这条上的几个按钮直接挂在上层的语义节点下面，上层有一点变化（别处换页、文字变了）
    // 它们就整组新建、换新 id；包起来以后由这一块自己管，id 不变
    if (alwaysShown) {
      return Semantics(
          container: true, explicitChildNodes: true,
          child: chrome(context.select<VideoPlayerState?, bool>((v) => v?.isFullscreen ?? false)));
    }
    return Semantics(
        container: true, explicitChildNodes: true, child: builder == null ? chrome(false) : builder(context, chrome));
  }

  /// 自动检查查到摩多的新版本（同一个版本只来一次）：「摩多有新版本 0.2.0」＋「查看」，5 秒消失。
  void _onAppUpdateFound(MoUpdateManifest m) {
    if (!mounted) return;
    BlurSnackBar.show(context, MoUpdateText.toast(m.version),
        actionText: MoUpdateText.toastView,
        duration: const Duration(seconds: 5),
        onAction: () => MoSettingsRouter.open(MoSettingsPageIds.about));
  }

  /// 准备好了：信息图标，幽灵键「重启并更新」（放片时先确认），5 秒消失，同一个版本只出一次。
  void _onAppUpdateReady(MoUpdateManifest m) {
    if (!mounted) return;
    BlurSnackBar.show(context, MoUpdateText.toastReady(m.version),
        icon: Icons.info_outline_rounded,
        actionText: MoUpdateText.restartUpdate,
        duration: const Duration(seconds: 5),
        onAction: () => unawaited(moRestartAndUpdate(context, MoAppUpdates.instance)));
  }

  /// 换版以后第一次启动（图 T、U）：换上了是成功的样子、「更新说明」、5 秒消失；没换成是警告的样子、「查看」、不自己消失。
  void _onAppUpdateApplied(MoUpdateApplyResult r) {
    if (!mounted) return;
    final c = context.mo;
    if (r.ok) {
      final m = MoAppUpdates.instance.justInstalled;
      final notes = m != null && m.notes.trim().isNotEmpty;
      BlurSnackBar.show(context, MoUpdateText.toastUpdated(r.toVersion),
          icon: Icons.check_circle_outline_rounded,
          iconColor: c.statusSuccess,
          actionText: notes ? MoUpdateText.releaseNotes : null,
          onAction: notes ? () => unawaited(moShowUpdateNotes(context, m)) : null,
          duration: const Duration(seconds: 5));
      return;
    }
    BlurSnackBar.show(
        context, r.rolledBack ? MoUpdateText.applyRolledBack(r.toVersion, r.fromVersion) : MoUpdateText.applyFailed(r.toVersion),
        icon: Icons.error_outline_rounded,
        iconColor: c.statusWarning,
        actionText: MoUpdateText.toastView,
        onAction: () => MoSettingsRouter.open(MoSettingsPageIds.about),
        duration: const Duration(days: 1));
  }

  (bool, bool) _onlineDanmaku = (true, true);

  void _onOnlineDanmakuChanged() {
    final service = MoOnlineDanmaku.instance;
    final now = (service.enabled, service.chConvert);
    if (now == _onlineDanmaku || !mounted) return;
    _onlineDanmaku = now;
    final vs = context.read<VideoPlayerState?>();
    if (vs == null || !vs.hasVideo) return;
    if (service.enabled) {
      vs.moRefreshOnlineDanmaku();
    } else {
      vs.moRemoveOnlineDanmaku();
    }
  }

  void _onAutoTrack() {
    final c = MoTracking.instance.lastAuto.value;
    if (c == null || !mounted) return;
    final text = MoShellText.autoTrack(c.kind, c.title, c.ep);
    if (text == null) return;
    BlurSnackBar.show(context, text, actionText: '撤销', onAction: () => unawaited(MoTracking.instance.undo(c.snapshot)));
  }

  /// 画布里第 [index] 页。首页、找番、下载、个人中心换成摩多自己的（只在外框里），其余照旧。
  /// 跨页打开一律走 [MoNav]。
  Widget _pageAt(BuildContext context, int index) {
    final id = index < widget.pageDefinitions.length ? widget.pageDefinitions[index].id : null;
    // mpv 盖着时按收起后的样子算（显示出来的那一页是活跃的），圆形展开的头几帧页面不会变样
    final active = _activePageId == id && !_settingsOpen && !_activeCoveredByPlayer;
    final builder = widget.homePageBuilder;
    if (builder != null && id == AppPageIds.home) {
      return MoPageSearchScope(search: _homeSearch, child: builder(context, active, _selectPage));
    }
    // 找番那一页：画首页的搜索结果、浏览番剧、番剧详情页，跟着路由走。
    if (id == AppPageIds.discover) {
      final route = _nav.current;
      return MoPageSearchScope(
        search: _discoverSearch,
        child: MoDiscoverPage(
        active: active,
        route: route.page == AppPageIds.discover ? route : null,
        controlled: true,
        seriesIndex: MoSeriesIndex.instance,
        onOpenLibrary: (_) => _nav.go(const MoRoute.library()),
        onOpenDownloads: () => _nav.go(const MoRoute.downloads()),
        ),
      );
    }
    // 下载页换成摩多自己的（接 qBittorrent）；底座那一页不建，内置引擎也就不启动
    // （ModuoServices.builtInTorrentEngineEnabled）。中栏是任务、订阅、订阅源、记录。
    if (!ModuoServices.builtInTorrentEngineEnabled && id == AppPageIds.torrent) {
      return MoShellFocus(
        middle: _downloadsMiddle,
        right: _downloadsRight,
        search: _downloadsSearch,
        child: MoDownloadsPage(
          active: active,
          addAction: _downloadsAdd,
        ),
      );
    }
    // 媒体库换成摩多自己的：中栏番剧列表，右栏概览 / 番剧详情页；底座原来的媒体库页
    // 放在「远程媒体库」里。
    if (id == AppPageIds.mediaLibrary) {
      return MoShellFocus(
        middle: _libraryMiddle,
        right: _libraryRight,
        search: _librarySearch,
        child: MoLibraryPage(
          active: active,
          legacyPage: widget.pages[index],
        ),
      );
    }
    // 个人中心换成摩多自己的（连接 Bangumi、统计、观看记录）。
    if (id == AppPageIds.account) {
      return const MoAccountPage();
    }
    return widget.pages[index];
  }

  Widget _buildRail(BuildContext context) {
    final localizations = context.l10n;
    final pagesById = <String, UnifiedAppPage>{
      for (final page in widget.pageDefinitions) page.id: page,
    };
    final entries = _mainEntries;
    final items = <MoRailItem>[
      for (var i = 0; i < entries.length; i++)
        () {
          final entry = entries[i];
          final label = moNavLabel(entry.pageId, localizations) ?? pagesById[entry.pageId]?.title(localizations) ?? entry.pageId;
          return MoRailItem(
            id: entry.pageId,
            label: label,
            tooltip: i >= moNavShortcutCount
                ? label
                : entry.pageId == AppPageIds.torrent
                    ? moRailDownloadsTooltip(label, MoDownloads.instance.activeCount, 'Ctrl ${i + 1}')
                    : '$label  Ctrl ${i + 1}',
            icon: entry.icon,
            activeIcon: entry.activeIcon,
            selected: !_settingsOpen && moRailEntryOfPage(_railPageId) == entry.pageId,
            onTap: () => _selectPage(entry.pageId),
          );
        }(),
    ];
    final accountPage = pagesById[AppPageIds.account];
    final account = accountPage == null
        ? null
        : MoRailItem(
            id: 'account',
            label: accountPage.title(localizations),
            tooltip: accountPage.title(localizations),
            icon: Icons.person_outline_rounded,
            activeIcon: Icons.person_rounded,
            selected: !_settingsOpen && _railPageId == AppPageIds.account,
            onTap: () => _selectPage(AppPageIds.account),
          );
    return MoRail(
      items: items,
      account: account,
      settings: MoRailItem(
        id: 'settings',
        label: localizations.settingsLabel,
        tooltip: '${localizations.settingsLabel}  Ctrl ,',
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings_rounded,
        selected: _settingsOpen,
        onTap: () => _openSettings(),
      ),
      semanticLabel: localizations.moduoMainNavigation,
    );
  }

  /// 圆形小窗：播放层以外一直在（没有视频时也在，点它进空的播放层）。进出播放层的遮罩在窗口外面那一层。
  List<Widget> _buildMiniPlayer(BuildContext context, bool playerLayer) {
    final frame = widget.playerFrameBuilder;
    if (frame == null) return const [];
    final show = moShowMiniPlayer(
      playerLayerActive: playerLayer,
      playerDetached: widget.playerDetached,
    );
    if (!show) return const [];
    final hasVideo = widget.hasVideo;
    Widget layer(String tooltip) => MoMiniPlayerLayer(
          hasVideo: hasVideo,
          frame: frame,
          aspect: widget.videoAspect,
          tooltip: tooltip,
          topInset: MoSize.layout.titlebarHeight,
          onOpen: _openFromMiniPlayer,
          onClose: () {
            debugPrint('[MoMiniPlayer] 右键关闭该视频');
            widget.onCloseVideo?.call();
          },
        );
    final tooltip = widget.miniTooltipBuilder;
    return [
      Positioned.fill(
        child: !hasVideo
            ? layer(MoMiniText.player)
            : tooltip == null
                ? layer('')
                : tooltip(context, layer),
      ),
    ];
  }
}

/// 内容画布：`surface.canvas` 底，左上圆角 10，上边和左边各一条 `border.subtle`。
/// 播放层里这些都去掉（[plain]），但组件层级不变，页面不会重建。
class _MoCanvas extends StatelessWidget {
  const _MoCanvas({required this.plain, required this.child});

  final bool plain;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    final radius = plain ? 0.0 : MoSize.layout.canvasRadius;
    return CustomPaint(
      foregroundPainter: _MoCanvasEdgePainter(
        color: plain ? Colors.transparent : c.borderSubtle,
        radius: radius,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.only(topLeft: Radius.circular(radius)),
        child: ColoredBox(
          color: plain ? Colors.transparent : c.surfaceCanvas,
          // 边距两种状态一样（只换边框和底色），换状态时页面大小不变、不重排。
          child: Padding(
            padding: const EdgeInsets.only(left: 1, top: 1),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _MoCanvasEdgePainter extends CustomPainter {
  const _MoCanvasEdgePainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    const half = 0.5;
    final r = radius - half;
    final path = Path()
      ..moveTo(half, size.height)
      ..lineTo(half, half + r)
      ..arcToPoint(Offset(half + r, half), radius: Radius.circular(r))
      ..lineTo(size.width, half);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _MoCanvasEdgePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// 外框里的几句提示。
abstract final class MoShellText {
  /// 第一次启动下载器时的提示条（全应用唯一一处在「关于」以外写出程序文件名的地方）。
  static const firewallHint = 'Windows 可能会询问是否允许 qBittorrent 联网。它是摩多的下载器，请选「允许」';
  static const gotIt = '知道了';
  /// 自动规则改了以后的提示条。
  static String? autoTrack(String kind, String title, double? ep) {
    final name = title.trim().isEmpty ? '' : '「${title.trim()}」';
    String n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return switch (kind) {
      'started' => '$name已标为在看',
      'finished' => '$name看完了，已标为看过',
      'subscribed' => '$name已标为想看',
      'episode' when ep != null => '$name看到第 ${n(ep)} 集',
      _ => null,
    };
  }
}
