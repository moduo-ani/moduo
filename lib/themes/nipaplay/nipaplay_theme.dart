import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/moduo/window/mo_window_min_size.dart';
import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show PlatformInfo;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/providers/theme_background_reveal_provider.dart';
import 'package:nipaplay/themes/theme_descriptor.dart';
import 'package:nipaplay/themes/theme_ids.dart';
import 'package:nipaplay/themes/nipaplay/widgets/ui_scale_wrapper.dart';
import 'package:nipaplay/moduo/theme/mo_accent_sync.dart';
import 'package:nipaplay/utils/app_theme.dart';

class DesktopTabletThemeDescriptor extends ThemeDescriptor {
  const DesktopTabletThemeDescriptor()
      : super(
          id: ThemeIds.desktopTablet,
          displayName: '桌面和平板布局',
          preview: const ThemePreview(
            title: '桌面和平板布局',
            icon: Icons.color_lens_outlined,
            highlights: [
              '浅色/深色界面',
              '渐变背景',
              '圆角设计',
              '适合多媒体应用',
            ],
          ),
          supportsDesktop: true,
          supportsPhone: true,
          supportsWeb: false,
          supportsTelevision: true,
          appBuilder: _buildApp,
        );

  static Widget _buildApp(ThemeBuildContext context) {
    PlatformInfo.setPreferCupertinoControls(false);
    return Consumer<ThemeBackgroundRevealProvider>(
      builder: (buildContext, revealProvider, _) {
        final themeAnimationDuration = revealProvider.isActive
            ? Duration.zero
            : const Duration(milliseconds: 420);
        return MaterialApp(
          title: '摩多',
          debugShowCheckedModeBanner: false,
          color: Colors.transparent,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: context.themeNotifier.themeMode,
          themeAnimationDuration: themeAnimationDuration,
          themeAnimationCurve: Curves.easeInOutCubic,
          locale: context.locale,
          localizationsDelegates: [
            ...context.localizationsDelegates,
          ],
          supportedLocales: context.supportedLocales,
          navigatorKey: context.navigatorKey,
          // 摩多：由 mpv 接管播放时，对话框弹出前让 mpv 的窗口让开（不然被它盖住）
          navigatorObservers: [MoMpvDialogObserver()],
          home: context.buildHome(context.environment.displaySurface),
          builder: (buildContext, appChild) {
            final uiScale =
                buildContext.select<AppearanceSettingsProvider, double>(
              (provider) => provider.uiScale,
            );
            final overlayChild = context.overlayBuilder(
              appChild ?? const SizedBox.shrink(),
            );
            // 摩多：最小窗口跟着界面缩放变（MoWindowMinSize）。
            return MoWindowMinSizeSync(
              scale: uiScale,
              child: UiScaleWrapper(
                scale: uiScale,
                child: MoAccentBrightnessSync(child: overlayChild),
              ),
            );
          },
        );
      },
    );
  }
}
