import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/app/app_display_surface.dart';
import 'package:nipaplay/app/app_display_surface_scope.dart';
import 'package:nipaplay/app/app_navigation_scope.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/theme/mo_colors.dart';
import 'package:nipaplay/themes/nipaplay/widgets/settings_no_ripple_theme.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:provider/provider.dart';

class BlurSnackBar {
  static OverlayEntry? _currentOverlayEntry;
  static AnimationController? _controller; // 防止泄漏：保存当前动画控制器

  static bool _shouldUseGlassBackground(BuildContext context) {
    if (kIsWeb) return false;
    if (SettingsVisualScope.isBlurDisabled(context, listen: false)) {
      return false;
    }
    final videoState = Provider.of<VideoPlayerState>(context, listen: false);
    final isOnVideoPage =
        AppNavigationScope.maybeOf(context)?.selectedPageId == AppPageIds.video;
    return videoState.status == PlayerStatus.playing && isOnVideoPage;
  }

  /// 摩多：由 mpv 接管播放、它的窗口盖着时，提示改用 mpv 的 OSD 显示（MoNativeVideo 设）。返回 true 表示已经显示。
  static bool Function(String content)? osdOverride;

  static void show(
    BuildContext context,
    String content, {
    String? actionText,
    VoidCallback? onAction,
    Color? actionColor,
    Duration? duration,
    String? tooltip,
    // 摩多：前面的小图标（自动更新的提示条：信息、成功、警告）；不给就和原来一样
    IconData? icon,
    Color? iconColor,
    // 摩多：一直留着的提示条，开着弹窗时不出来，关了弹窗再出
    bool behindDialogs = false,
  }) {
    if (osdOverride?.call(content) ?? false) return;
    if (_currentOverlayEntry != null) {
      _currentOverlayEntry!.remove();
      _currentOverlayEntry = null;
    }

    // context 可能是 Navigator 自己的 context（无 Overlay 祖先，如 PlaybackService
    // 传入的 navigatorKey.currentContext），用 maybeOf + 回退到 Navigator 内部 Overlay。
    final overlay =
        Overlay.maybeOf(context) ?? globals.navigatorKey.currentState?.overlay;
    if (overlay == null) {
      debugPrint('[BlurSnackBar] 无可用 Overlay，放弃显示: $content');
      return;
    }
    // 摩多：提示条在右下角，窗口窄时会盖住弹窗下面那排键。弹窗是后开的就先收起来，关了弹窗再接着显示。
    final dialogsBefore = behindDialogs ? 0 : moInViewDialogs.value;
    late final OverlayEntry overlayEntry;
    late final Animation<double> animation;
    late final Animation<Offset> slideAnimation;
    late final Animation<double> scaleAnimation;
    bool useGlassBackground;
    final isPhoneSurface =
        AppDisplaySurfaceScope.of(context) == AppDisplaySurface.phone ||
            globals.isPhone;
    try {
      // 摩多的播放层不用毛玻璃（设计决定 7）。
      useGlassBackground =
          !MoPlayerUiBridge.active && _shouldUseGlassBackground(context);
    } catch (_) {
      useGlassBackground = false;
    }

    void dismiss() {
      _controller?.reverse().then((_) {
        overlayEntry.remove();
        if (_currentOverlayEntry == overlayEntry) {
          _currentOverlayEntry = null;
          _controller?.dispose();
          _controller = null;
        }
      });
    }

    // 如有旧控制器，先释放
    _controller?.dispose();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: globals.navigatorKey.currentState ?? Navigator.of(context),
    );

    animation = CurvedAnimation(
      parent: _controller!,
      curve: Curves.easeInOut,
    );
    slideAnimation = Tween<Offset>(
      begin: const Offset(0.2, 0.2),
      end: Offset.zero,
    ).animate(animation);
    scaleAnimation = Tween<double>(
      begin: 0.96,
      end: 1.0,
    ).animate(animation);

    overlayEntry = OverlayEntry(
      builder: (context) {
        final theme = Theme.of(context);
        // 摩多：播放层在前台时提示条也是播放层的深色实底，不跟随应用主题。
        final moPlayerLayer = MoPlayerUiBridge.active;
        final isDark = moPlayerLayer || theme.brightness == Brightness.dark;
        final mediaQuery = MediaQuery.of(context);
        final safePadding = mediaQuery.padding;
        final baseBottomOffset = 16 + safePadding.bottom;
        final size = mediaQuery.size;
        final maxWidth = math.min(
          360.0,
          (size.width - safePadding.left - safePadding.right - 32.0)
              .clamp(0.0, size.width)
              .toDouble(),
        );
        final maxHeight = math.min(
          160.0,
          (size.height - safePadding.top - safePadding.bottom - 32.0)
              .clamp(0.0, size.height)
              .toDouble(),
        );
        final backgroundColor = moPlayerLayer
            ? MoPlayerColors.panel
            : useGlassBackground
            ? (isDark
                ? Colors.black.withValues(alpha: 0.42)
                : Colors.white.withValues(alpha: 0.56))
            : (isDark ? const Color(0xF2252527) : const Color(0xFAF7F7F8));
        final borderColor = isDark
            ? Colors.white.withValues(alpha: useGlassBackground ? 0.2 : 0.14)
            : Colors.black.withValues(alpha: useGlassBackground ? 0.14 : 0.09);
        final textColor = isDark
            ? Colors.white.withValues(alpha: 0.92)
            : Colors.black.withValues(alpha: 0.86);
        final actionForeground = actionColor ?? textColor;
        final shadowColor = isDark
            ? Colors.black.withValues(alpha: 0.45)
            : Colors.black.withValues(alpha: 0.16);
        final radius = BorderRadius.circular(12);

        final body = Container(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: maxHeight,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: radius,
            border: Border.all(
              color: borderColor,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: iconColor ?? textColor.withValues(alpha: 0.75)),
                const SizedBox(width: 10),
              ],
              Flexible(
                fit: FlexFit.loose,
                // 摩多：完整内容（比如截图的路径）放悬停提示，正文只写短的一句。
                child: Tooltip(
                  message: tooltip ?? '',
                  child: Text(
                    content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              if (actionText != null && onAction != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    dismiss();
                    onAction();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: actionForeground,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(actionText),
                ),
              ],
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                  Icons.close,
                  color: textColor.withValues(alpha: 0.75),
                  size: 20,
                ),
                onPressed: dismiss,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        );

        final card = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: shadowColor,
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: useGlassBackground
              ? ClipRRect(
                  borderRadius: radius,
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: body,
                  ),
                )
              : body,
        );

        final animated = ValueListenableBuilder<int>(
          valueListenable: moInViewDialogs,
          builder: (context, open, child) => Visibility(visible: open <= dialogsBefore, maintainState: true, child: child!),
          child: FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: slideAnimation,
              child: ScaleTransition(
                scale: scaleAnimation,
                alignment: Alignment.bottomRight,
                child: Material(
                  type: MaterialType.transparency,
                  child: card,
                ),
              ),
            ),
          ),
        );
        // 摩多的播放层：右下角、控制条上方，有浮件时叠在浮件上面，永远不盖住
        // 控制条。
        if (moPlayerLayer) {
          return ValueListenableBuilder<double?>(
            valueListenable: MoPlayerUiBridge.toastBottom,
            builder: (context, bottom, child) => Positioned(
              bottom: bottom ?? baseBottomOffset,
              right: MoPlayerUiBridge.toastRight,
              child: child!,
            ),
            child: animated,
          );
        }
        return Positioned(
          bottom: isPhoneSurface ? baseBottomOffset * 2 : baseBottomOffset,
          right: 16 + safePadding.right,
          child: animated,
        );
      },
    );

    overlay.insert(overlayEntry);
    _currentOverlayEntry = overlayEntry;
    _controller!.forward();

    final resolvedDuration = duration ??
        (actionText != null && onAction != null
            ? const Duration(seconds: 4)
            : const Duration(seconds: 2));

    Future.delayed(resolvedDuration, () {
      if (overlayEntry.mounted) {
        dismiss();
      }
    });
  }
}
