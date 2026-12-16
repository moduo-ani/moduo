import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/player/mo_uosc.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_page.dart';
import 'package:nipaplay/moduo/window/mo_window_min_size.dart';
import 'package:nipaplay/utils/ui_scale_policy.dart';
import 'package:nipaplay/constants/media_extensions.dart';
import 'package:nipaplay/constants/settings_keys.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_connection.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/settings/mo_about_components.dart';
import 'package:nipaplay/moduo/download/mo_dl_settings_speed.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/update/mo_app_update_ui.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/settings/mo_settings_player_model.dart';
import 'package:nipaplay/moduo/settings/mo_settings_remote.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/player_abstraction/player_data_models.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/providers/app_language_provider.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/providers/developer_options_provider.dart';
import 'package:nipaplay/providers/labs_settings_provider.dart';
import 'package:nipaplay/providers/settings_provider.dart';
import 'package:nipaplay/providers/webdav_quick_access_provider.dart';
import 'package:nipaplay/services/app_http_proxy.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/services/danmaku_cache_manager.dart';
import 'package:nipaplay/services/debug_log_service.dart';
import 'package:nipaplay/services/desktop_exit_preferences.dart';
import 'package:nipaplay/services/desktop_startup_window_preferences.dart';
import 'package:nipaplay/services/external_player_console_service.dart';
import 'package:nipaplay/services/external_player_console_window_service.dart';
import 'package:nipaplay/services/file_log_service.dart';
import 'package:nipaplay/services/file_picker_service.dart';
import 'package:nipaplay/settings/about_settings_data.dart';
import 'package:nipaplay/settings/adaptive_settings_navigation.dart';
import 'package:nipaplay/settings/pages/general_settings_content.dart'
    show defaultPageIndexKey;
import 'package:nipaplay/settings/pages/network_settings_content.dart'
    show supportsUnifiedHttpProxySetting;
import 'package:nipaplay/settings/pages/plugin_settings_content.dart';
import 'package:nipaplay/settings/pages/webdav_quick_settings_content.dart';
import 'package:nipaplay/moduo/platform/mo_a11y_gate.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/backup_restore_page.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/debug_log_viewer_page.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/dependency_versions_window.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/nipaplay_ui_preview_window.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/themes/nipaplay/widgets/nipaplay_window.dart';
import 'package:nipaplay/utils/anime4k_shader_manager.dart';
import 'package:nipaplay/utils/build_info.dart';
import 'package:nipaplay/utils/build_target_label.dart';
import 'package:nipaplay/utils/crt_shader_manager.dart';
import 'package:nipaplay/utils/external_player_utils.dart';
import 'package:nipaplay/utils/image_cache_manager.dart';
import 'package:nipaplay/utils/mpv_utils.dart';
import 'package:nipaplay/utils/network_settings.dart';
import 'package:nipaplay/utils/settings_storage.dart';
import 'package:nipaplay/utils/theme_notifier.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/settings/mo_settings_danmaku.dart';

/// 设置页各分类的内容。
Widget moBuildSettingsPage(
    BuildContext context, String pageId, MoSettingsContext ctx) {
  switch (pageId) {
    case MoSettingsPageIds.appearance:
      return MoAppearancePage(onEnterLargeScreen: ctx.onEnterLargeScreen);
    case MoSettingsPageIds.language:
      return const MoLanguagePage();
    case MoSettingsPageIds.player:
      return const MoPlayerSettingsPage();
    case MoSettingsPageIds.subtitles:
      return const MoSubtitleSettingsPage();
    case MoSettingsPageIds.shortcuts:
      return const MoShortcutsPage();
    case MoSettingsPageIds.externalPlayer:
      return const MoExternalPlayerPage();
    case MoSettingsPageIds.sources:
      return const MoSourcesPage();
    case MoSettingsPageIds.storage:
      return const MoStoragePage();
    case MoSettingsPageIds.backup:
      // 摩多的设置行；动作和对话框还是底座的。
      return const BackupRestorePage(moduoLayout: true);
    case MoSettingsPageIds.downloader:
      return const MoDownloaderPage();
    case MoSettingsPageIds.speed:
      return const MoSpeedSettingsPage();
    case MoSettingsPageIds.connection:
      return const MoConnectionSettingsPage();
    case MoSettingsPageIds.antiLeech:
      return const MoAntiLeechSettingsPage();
    case MoSettingsPageIds.subscriptions:
      return const MoSubscriptionSettingsPage();
    case MoSettingsPageIds.network:
      return const MoNetworkPage();
    case MoSettingsPageIds.remoteAccess:
      return const MoRemoteAccessPage();
    case MoSettingsPageIds.labs:
      return const MoLabsPage();
    case MoSettingsPageIds.plugins:
      return const MoEmbeddedSettingsBody(
        title: '插件',
        lead: '导入和启用本机的 JS 插件',
        child: PluginSettingsContent(),
      );
    case MoSettingsPageIds.developer:
      return const MoDeveloperPage();
    case MoSettingsPageIds.about:
      return const MoAboutPage();
    case MoSettingsPageIds.danmaku:
      return const MoDanmakuSettingsPage();
    default:
      return const MoSetBody(title: '', children: <Widget>[]);
  }
}

void _toast(BuildContext context, String message) {
  if (context.mounted) BlurSnackBar.show(context, message);
}

// ======================================================================
// 外观
// ======================================================================

/// 外观：主题、界面缩放、窗口、媒体库、大屏幕模式。
class MoAppearancePage extends StatefulWidget {
  const MoAppearancePage({super.key, this.onEnterLargeScreen});

  final VoidCallback? onEnterLargeScreen;

  @override
  State<MoAppearancePage> createState() => _MoAppearancePageState();
}

class _MoAppearancePageState extends State<MoAppearancePage> {
  bool _loaded = false;
  int _startPage = 0;
  bool _keepRunning = true;
  DesktopStartupWindowState _windowState = DesktopStartupWindowState.rememberLast;
  DesktopStartupWindowPosition _position = DesktopStartupWindowPosition.center;
  Size _size = DesktopStartupWindowPreferences.defaultWindowSize;

  static const List<(Size, String)> _sizes = <(Size, String)>[
    (Size(960, 600), '紧凑 960 × 600'),
    (Size(1280, 720), '标准 1280 × 720'),
    (Size(1440, 900), '宽屏 1440 × 900'),
    (Size(1920, 1080), '超大 1920 × 1080'),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final keep = await DesktopExitPreferences.keepRunningInBackground();
    final state = await DesktopStartupWindowPreferences.loadState();
    final position = await DesktopStartupWindowPreferences.loadPosition();
    final size = await DesktopStartupWindowPreferences.loadSize();
    final tab = prefs.getString('default_home_tab');
    var index = _indexForTab(tab) ?? prefs.getInt(defaultPageIndexKey) ?? 0;
    if (index < 0 || index > 4) index = 0;
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _startPage = index;
      _keepRunning = keep;
      _windowState = state;
      _position = position;
      _size = size;
    });
  }

  static int? _indexForTab(String? tab) {
    switch (tab) {
      case WebDAVQuickAccessProvider.tabHome:
        return 0;
      case WebDAVQuickAccessProvider.tabVideo:
        return 1;
      case WebDAVQuickAccessProvider.tabMediaLibrary:
        return 2;
      case WebDAVQuickAccessProvider.tabTorrent:
        return 3;
      case WebDAVQuickAccessProvider.tabAccount:
        return 4;
    }
    return null;
  }

  static const List<String> _tabNames = <String>[
    WebDAVQuickAccessProvider.tabHome,
    WebDAVQuickAccessProvider.tabVideo,
    WebDAVQuickAccessProvider.tabMediaLibrary,
    WebDAVQuickAccessProvider.tabTorrent,
    WebDAVQuickAccessProvider.tabAccount,
  ];

  Future<void> _setStartPage(int index) async {
    setState(() => _startPage = index);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(defaultPageIndexKey, index);
    await prefs.setString('default_home_tab', _tabNames[index]);
  }

  Future<void> _setRemember(bool on) async {
    final state = on
        ? DesktopStartupWindowState.rememberLast
        : DesktopStartupWindowState.windowed;
    setState(() => _windowState = state);
    await DesktopStartupWindowPreferences.saveState(state);
  }

  Future<void> _customSize() async {
    final input = await moPromptText(
      context,
      title: '启动时的窗口大小',
      label: '宽 × 高',
      initialValue: '${_size.width.round()} × ${_size.height.round()}',
      hint: '比如 1600 × 900；最小 '
          '${DesktopStartupWindowPreferences.minWindowSize.width.round()} × '
          '${DesktopStartupWindowPreferences.minWindowSize.height.round()}',
      allowEmpty: false,
      validate: (v) => _parseSize(v) == null ? '要写成「宽 × 高」，比如 1600 × 900' : null,
    );
    if (input == null) return;
    final size = DesktopStartupWindowPreferences.sanitizeSize(_parseSize(input)!);
    await DesktopStartupWindowPreferences.saveSize(size);
    if (mounted) setState(() => _size = size);
  }

  static Size? _parseSize(String text) {
    final parts = text
        .split(RegExp(r'[x×X*,， ]+'))
        .where((s) => s.isNotEmpty)
        .map(double.tryParse)
        .toList();
    if (parts.length != 2 || parts.any((p) => p == null || p <= 0)) return null;
    return Size(parts[0]!, parts[1]!);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeNotifier>();
    final appearance = context.watch<AppearanceSettingsProvider>();
    final remember = _windowState == DesktopStartupWindowState.rememberLast;
    final presetSize = _sizes.any((s) => s.$1 == _size);
    return MoSetBody(
      title: '外观',
      lead: '播放器界面固定为深色',
      children: [
        MoSetCard(children: [
          MoSetRow(
            title: '主题',
            stack: true,
            trailing: _MoThemePicker(
              value: theme.themeMode,
              onChanged: (mode) => theme.themeMode = mode,
            ),
          ),
          // 下拉选一档，选了马上生效。和 Windows 的显示缩放相乘。
          // 屏幕放不下这一档的最小窗口时（窗口已铺满工作区），说明行换成一行提示。
          ValueListenableBuilder<bool>(
            valueListenable: MoWindowMinSize.instance.fits,
            builder: (context, fits, _) => MoSetRow(
              title: '界面缩放',
              description: fits ? moUiScaleDescription : moUiScaleTooLargeHint,
              descriptionColor: fits ? null : context.mo.statusWarning,
              trailing: MoSelect<double>(
                key: const ValueKey('mo-ui-scale'),
                value: UiScalePolicy.nearestDesktopLevel(appearance.uiScale),
                semanticLabel: '界面缩放',
                options: [
                  for (final level in UiScalePolicy.desktopLevels) MoSelectOption(level, moUiScaleLabel(level)),
                ],
                onChanged: (v) => unawaited(appearance.setUiScale(v)),
              ),
            ),
          ),
        ]),
        const MoSetGroup('窗口'),
        MoSetCard(children: [
          MoSetRow(
            title: '启动时显示',
            trailing: MoSelect<int>(
              value: _startPage,
              semanticLabel: '启动时显示',
              options: const [
                MoSelectOption(0, '首页'),
                MoSelectOption(1, '播放页'),
                MoSelectOption(2, '媒体库'),
                MoSelectOption(3, '下载'),
                MoSelectOption(4, '账户'),
              ],
              onChanged: _loaded ? (v) => unawaited(_setStartPage(v)) : null,
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-keep-running'),
            title: '关闭窗口后继续在后台运行',
            // 和设置 → 下载器「运行」里是同一个设置，名字和说明一样。
            description: '缩到系统托盘，下载、做种和远程访问不中断',
            trailing: MoSwitch(
              value: _keepRunning,
              semanticLabel: '关闭窗口后继续在后台运行',
              onChanged: _loaded
                  ? (v) {
                      setState(() => _keepRunning = v);
                      unawaited(DesktopExitPreferences.setKeepRunningInBackground(v));
                    }
                  : null,
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-remember-window'),
            title: '记住窗口的大小和位置',
            description: remember ? null : '关闭后按下面的设置打开窗口',
            trailing: MoSwitch(
              value: remember,
              semanticLabel: '记住窗口的大小和位置',
              onChanged: _loaded ? (v) => unawaited(_setRemember(v)) : null,
            ),
          ),
          if (!remember) ...[
            MoSetRow(
              title: '启动时窗口',
              trailing: MoSelect<DesktopStartupWindowState>(
                value: _windowState,
                options: const [
                  MoSelectOption(DesktopStartupWindowState.windowed, '窗口'),
                  MoSelectOption(DesktopStartupWindowState.maximized, '最大化'),
                ],
                onChanged: (v) {
                  setState(() => _windowState = v);
                  unawaited(DesktopStartupWindowPreferences.saveState(v));
                },
              ),
            ),
            if (_windowState == DesktopStartupWindowState.windowed) ...[
              MoSetRow(
                title: '窗口位置',
                trailing: MoSelect<DesktopStartupWindowPosition>(
                  value: _position,
                  options: const [
                    MoSelectOption(DesktopStartupWindowPosition.center, '居中'),
                    MoSelectOption(DesktopStartupWindowPosition.topLeft, '左上角'),
                    MoSelectOption(DesktopStartupWindowPosition.topRight, '右上角'),
                    MoSelectOption(DesktopStartupWindowPosition.bottomLeft, '左下角'),
                    MoSelectOption(DesktopStartupWindowPosition.bottomRight, '右下角'),
                  ],
                  onChanged: (v) {
                    setState(() => _position = v);
                    unawaited(DesktopStartupWindowPreferences.savePosition(v));
                  },
                ),
              ),
              MoSetRow(
                title: '窗口大小',
                trailing: MoSetControls(children: [
                  MoSelect<String>(
                    value: presetSize
                        ? '${_size.width.round()}x${_size.height.round()}'
                        : 'custom',
                    options: [
                      for (final (size, label) in _sizes)
                        MoSelectOption('${size.width.round()}x${size.height.round()}', label),
                      MoSelectOption(
                        'custom',
                        presetSize
                            ? '自定义…'
                            : '自定义 ${_size.width.round()} × ${_size.height.round()}',
                      ),
                    ],
                    onChanged: (v) {
                      if (v == 'custom') {
                        unawaited(_customSize());
                        return;
                      }
                      final size = _sizes
                          .firstWhere((s) => '${s.$1.width.round()}x${s.$1.height.round()}' == v)
                          .$1;
                      setState(() => _size = size);
                      unawaited(DesktopStartupWindowPreferences.saveSize(size));
                    },
                  ),
                  MoButton(
                    label: '恢复默认',
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: () async {
                      await DesktopStartupWindowPreferences.resetSize();
                      final size = await DesktopStartupWindowPreferences.loadSize();
                      if (mounted) setState(() => _size = size);
                    },
                  ),
                ]),
              ),
            ],
          ],
          // 「弹出窗口的大小」（终端输出、依赖库版本那些窗口）是给开发用的，从设置里拿掉了，值照旧（默认「窗口」）。
        ]),
        const MoSetGroup('媒体库'),
        MoSetCard(children: [
          MoSetRow(
            title: '番剧卡片显示简介',
            description: '关闭后只显示封面和标题',
            trailing: MoSwitch(
              value: appearance.showAnimeCardSummary,
              semanticLabel: '番剧卡片显示简介',
              onChanged: (v) => unawaited(appearance.setShowAnimeCardSummary(v)),
            ),
          ),
          MoSetRow(
            title: '「新」标记',
            description: '有新一集的番剧卡片上显示',
            trailing: MoSwitch(
              value: appearance.showMediaLibraryNewBadge,
              semanticLabel: '「新」标记',
              onChanged: (v) => unawaited(appearance.setShowMediaLibraryNewBadge(v)),
            ),
          ),
          MoSetRow(
            title: '过长的文件夹名',
            description: '文件夹管理里名字过长时的显示方式',
            trailing: MoSelect<FolderNameDisplayMode>(
              value: appearance.folderNameDisplayMode,
              options: const [
                MoSelectOption(FolderNameDisplayMode.ellipsis, '截断'),
                MoSelectOption(FolderNameDisplayMode.multiline, '多行显示'),
              ],
              onChanged: (v) => unawaited(appearance.setFolderNameDisplayMode(v)),
            ),
          ),
        ]),
        // 无障碍语义树的总闸（mo_a11y_gate.dart）：默认不交出，开了马上生效。
        const MoSetGroup('辅助功能'),
        MoSetCard(children: [
          ValueListenableBuilder<bool>(
            valueListenable: MoA11y.exposed,
            builder: (context, _, __) => MoSetRow(
              key: const ValueKey('mo-a11y-switch'),
              title: '读屏支持',
              description: '给读屏软件和放大镜提供界面内容，改了马上生效',
              trailing: MoSwitch(
                value: MoA11y.userOn,
                semanticLabel: '读屏支持',
                onChanged: (v) => unawaited(MoA11y.setUserOn(v)),
              ),
            ),
          ),
        ]),
        if (widget.onEnterLargeScreen != null) ...[
          const MoSetGroup('大屏幕模式'),
          MoSetCard(children: [
            MoSetRow(
              key: const ValueKey('mo-large-screen'),
              title: '大屏幕模式',
              description: '用手柄或遥控器操作的全屏界面',
              trailing: MoButton(
                label: '进入',
                small: true,
                onTap: widget.onEnterLargeScreen,
              ),
            ),
          ]),
        ],
      ],
    );
  }
}

/// `.theme-pick`：三张主题卡片（跟随系统 / 深色 / 浅色），72 高的预览块用两套
/// 主题自己的外框和画布颜色，下面一个单选圈和名字。
class _MoThemePicker extends StatelessWidget {
  const _MoThemePicker({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    const dark = MoColors.dark;
    const light = MoColors.light;
    final options = <(ThemeMode, String, List<(int, Color)>)>[
      (ThemeMode.system, '跟随系统', [
        (14, dark.surfaceFrame),
        (36, dark.surfaceCanvas),
        (14, light.surfaceFrame),
        (36, light.surfaceCanvas),
      ]),
      (ThemeMode.dark, '深色', [(28, dark.surfaceFrame), (72, dark.surfaceCanvas)]),
      (ThemeMode.light, '浅色', [(28, light.surfaceFrame), (72, light.surfaceCanvas)]),
    ];
    return Semantics(
      container: true,
      label: '主题',
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: MoSpace.s5),
            Expanded(
              child: _MoThemeOption(
                key: ValueKey('mo-theme-${options[i].$1.name}'),
                label: options[i].$2,
                swatches: options[i].$3,
                selected: value == options[i].$1,
                onTap: () => onChanged(options[i].$1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MoThemeOption extends StatelessWidget {
  const _MoThemeOption({
    super.key,
    required this.label,
    required this.swatches,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final List<(int, Color)> swatches;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return MoPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      builder: (context, state) => Container(
        padding: const EdgeInsets.all(MoSpace.s3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(MoRadius.lg),
          border: Border.all(
            color: selected
                ? c.accentDefault
                : state.hovered
                    ? c.borderStrong
                    : c.borderDefault,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(MoRadius.sm),
                border: Border.all(color: c.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (flex, color) in swatches)
                    Expanded(flex: flex, child: ColoredBox(color: color)),
                ],
              ),
            ),
            const SizedBox(height: MoSpace.s4),
            Padding(
              padding: const EdgeInsets.fromLTRB(MoSpace.s2, 0, MoSpace.s2, MoSpace.s1),
              child: Row(
                children: [
                  _MoRadio(selected: selected),
                  const SizedBox(width: MoSpace.s3),
                  Text(
                    label,
                    style: MoText.bodySm.copyWith(
                        color: selected ? c.textPrimary : c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoRadio extends StatelessWidget {
  const _MoRadio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? c.accentDefault : c.borderStrong),
      ),
      child: selected
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.accentDefault),
            )
          : null,
    );
  }
}

// ======================================================================
// 语言
// ======================================================================

class MoLanguagePage extends StatelessWidget {
  const MoLanguagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final language = context.watch<AppLanguageProvider>();
    return MoSetBody(
      title: '语言',
      lead: '设置页目前只有简体中文',
      children: [
        MoSetCard(children: [
          MoSetRow(
            title: '界面语言',
            trailing: MoSelect<AppLanguageMode>(
              value: language.mode,
              semanticLabel: '界面语言',
              options: const [
                MoSelectOption(AppLanguageMode.auto, '跟随系统'),
                MoSelectOption(AppLanguageMode.simplifiedChinese, '简体中文'),
                MoSelectOption(AppLanguageMode.traditionalChinese, '繁體中文'),
                MoSelectOption(AppLanguageMode.english, 'English'),
              ],
              onChanged: (v) => unawaited(context.read<AppLanguageProvider>().setMode(v)),
            ),
          ),
        ]),
      ],
    );
  }
}

// ======================================================================
// 播放器
// ======================================================================

class MoPlayerSettingsPage extends StatefulWidget {
  const MoPlayerSettingsPage({super.key});

  @override
  State<MoPlayerSettingsPage> createState() => _MoPlayerSettingsPageState();
}

class _MoPlayerSettingsPageState extends State<MoPlayerSettingsPage> {
  late PlayerKernelType _kernel = PlayerFactory.getKernelType();
  late bool _nativeVideo = PlayerFactory.getMacOSNativeVideoEnabled();
  // Windows 上总是由 mpv 接管（只有这一条路）；不接管时（macOS）照旧显示那几项
  final bool _mpvOwns = PlayerFactory.mpvOwnsPlayback;
  late bool _mpvOwnsCircle = PlayerFactory.mpvOwnsCircle;

  static const List<double> _seekSteps = <double>[1, 5, 10, 15, 30, 60];

  static String _seconds(double s) =>
      s == s.roundToDouble() ? '${s.round()} 秒' : '$s 秒';

  Future<void> _pickScreenshotDir(MoPlayerSettings vs) async {
    final dir = await FilePickerService()
        .pickDirectory(initialDirectory: vs.screenshotSaveDirectory);
    if (dir == null || dir.isEmpty) return;
    await vs.setScreenshotSaveDirectory(dir);
  }

  @override
  Widget build(BuildContext context) {
    final vs = MoPlayerSettings.of(context);
    final mpv = _kernel == PlayerKernelType.mediaKit;
    final erika = _kernel == PlayerKernelType.erika;
    final step = vs.seekStepSeconds;
    final steps = <double>{..._seekSteps, step}.toList()..sort();
    final shotDir = vs.screenshotSaveDirectory;
    return MoSetBody(
      title: '播放器',
      lead: '所有视频的默认值；单部番改过的音轨、字幕和跳过设置优先',
      children: [
        MoSetCard(children: [
          // 只有一个内核可选时（Windows 上不带 Erika）不显示这一项
          if (PlayerFactory.isErikaKernelSupported)
          MoSetRow(
            title: '播放内核',
            description: '下次打开视频时生效',
            trailing: MoSelect<PlayerKernelType>(
              value: _kernel,
              semanticLabel: '播放内核',
              options: [
                // 选项写用户看得懂的名字。
                const MoSelectOption(PlayerKernelType.mediaKit, '标准',
                    description: '默认，格式和字幕支持最全'),
                if (PlayerFactory.isErikaKernelSupported)
                  const MoSelectOption(PlayerKernelType.erika, 'Erika',
                      description: '试验，支持超分'),
              ],
              onChanged: (v) {
                setState(() => _kernel = v);
                unawaited(PlayerFactory.saveKernelType(v));
              },
            ),
          ),
          if (mpv)
            MoSetRow(
              title: MoPlayerText.hardwareDecoding,
              description: '花屏或绿屏时可改为「关闭」',
              trailing: MoSelect<bool>(
                value: vs.useHardwareDecoder,
                semanticLabel: MoPlayerText.hardwareDecoding,
                options: const [
                  MoSelectOption(true, '自动'),
                  MoSelectOption(false, '关闭'),
                ],
                onChanged: (v) => unawaited(vs.setHardwareDecoderEnabled(v)),
              ),
            ),
          // macOS 的原生视频输出照旧。Windows 上「原生视频输出」「由 mpv 接管播放」两个试验开关拿掉了：总是由 mpv 接管。
          // 由 mpv 接管时「双倍分辨率渲染」「进度条上显示章节」不起作用，不显示。
          if (mpv && Platform.isMacOS)
            MoSetRow(
              title: '原生视频输出（试验）',
              description: '由播放内核直接显示画面，异常时关闭',
              trailing: MoSwitch(
                value: _nativeVideo,
                semanticLabel: '原生视频输出',
                onChanged: (v) {
                  setState(() => _nativeVideo = v);
                  unawaited(PlayerFactory.saveMacOSNativeVideoEnabled(v));
                },
              ),
            ),
          if (mpv && Platform.isWindows && _mpvOwns)
            MoSetRow(
              title: '返回和展开的动画',
              description: '由 mpv 接管播放时',
              trailing: MoSwitch(
                value: _mpvOwnsCircle,
                semanticLabel: '返回和展开的动画',
                onChanged: (v) {
                  setState(() => _mpvOwnsCircle = v);
                  unawaited(PlayerFactory.saveMpvOwnsCircle(v));
                },
              ),
            ),
        ]),
        const MoSetGroup('画质'),
        MoSetCard(children: [
          if (erika)
            MoSetRow(
              title: 'Erika 超分辨率',
              description: '用 ART-CNN 实时放大画面，显卡负担较重',
              trailing: MoSelect<PlayerUpscalerMode>(
                value: vs.erikaUpscalerMode,
                options: const [
                  MoSelectOption(PlayerUpscalerMode.off, '关闭'),
                  MoSelectOption(PlayerUpscalerMode.erikaArtCnnC4F16, 'C4F16'),
                  MoSelectOption(PlayerUpscalerMode.erikaArtCnnC4F32, 'C4F32'),
                  MoSelectOption(PlayerUpscalerMode.erikaArtCnnC4F16Ds, 'C4F16 DS'),
                ],
                onChanged: (v) => unawaited(vs.setErikaUpscalerMode(v)),
              ),
            ),
          if (mpv) ...[
            if (!_mpvOwns)
            MoSetRow(
              title: '双倍分辨率渲染',
              description: '内嵌字幕更清晰，显卡负担加倍；不能与 Anime4K 同时使用',
              enabled: vs.isDoubleResolutionSupported || !vs.hasVideo,
              trailing: MoSwitch(
                value: vs.doubleResolutionPlaybackEnabled,
                semanticLabel: '双倍分辨率渲染',
                onChanged: (v) => unawaited(vs.setDoubleResolutionPlaybackEnabled(v)),
              ),
            ),
            MoSetRow(
              title: 'Anime4K 超分辨率（实验性）',
              description: '用着色器让动画线条更锐利',
              trailing: MoSelect<Anime4KProfile>(
                value: vs.anime4kProfile,
                options: const [
                  MoSelectOption(Anime4KProfile.off, '关闭'),
                  MoSelectOption(Anime4KProfile.lite, '轻量'),
                  MoSelectOption(Anime4KProfile.standard, '标准'),
                  MoSelectOption(Anime4KProfile.high, '高质量'),
                ],
                onChanged: (v) => unawaited(vs.setAnime4KProfile(v)),
              ),
            ),
            MoSetRow(
              title: 'CRT 显示效果',
              description: '模拟显像管扫描线，可与 Anime4K 同时使用',
              trailing: MoSelect<CrtProfile>(
                value: vs.crtProfile,
                options: const [
                  MoSelectOption(CrtProfile.off, '关闭'),
                  MoSelectOption(CrtProfile.lite, '轻量'),
                  MoSelectOption(CrtProfile.standard, '标准'),
                  MoSelectOption(CrtProfile.high, '高质量'),
                ],
                onChanged: (v) => unawaited(vs.setCrtProfile(v)),
              ),
            ),
          ],
        ]),
        const MoSetGroup('连续播放'),
        MoSetCard(children: [
          // 由 mpv 接管时「跳过」按钮要画在 mpv 那侧：界面是 uosc 时有（ModuoFloat），用 osc.lua 时没有、不显示这一项
          // （快捷键「跳过」照常能用，下面「一次跳多少」留着）
          if (!(_mpvOwns && _kernel == PlayerKernelType.mediaKit && !MoUosc.enabled))   // Erika 内核照常显示
          MoSetRow(
            title: MoPlayerText.skipOpening,
            description: '有片头片尾数据时显示「跳过」按钮；${MoPlayerText.skipOpeningSub}',
            trailing: MoSwitch(
              value: vs.introSkipEnabled,
              semanticLabel: MoPlayerText.skipOpening,
              onChanged: (v) => unawaited(vs.setIntroSkipEnabled(v)),
            ),
          ),
          MoSetRow(
            key: const ValueKey('mo-end-action'),
            title: '播完以后',
            trailing: MoSelect<PlaybackEndAction>(
              value: vs.playbackEndAction,
              semanticLabel: '播完以后',
              options: const [
                MoSelectOption(PlaybackEndAction.autoNext, '自动下一集'),
                MoSelectOption(PlaybackEndAction.pause, '停在这一集'),
                MoSelectOption(PlaybackEndAction.loop, '重播这一集'),
                MoSelectOption(PlaybackEndAction.exitPlayer, '回到上一页'),
              ],
              onChanged: (v) => unawaited(vs.setPlaybackEndAction(v)),
            ),
          ),
          if (vs.playbackEndAction == PlaybackEndAction.autoNext)
            MoSetRow(
              title: '下一集倒计时',
              description: '播完后等几秒再开始下一集',
              trailing: MoSetSlider(
                value: vs.autoNextCountdownSeconds.toDouble(),
                min: AutoNextEpisodeService.minCountdownSeconds.toDouble(),
                max: AutoNextEpisodeService.maxCountdownSeconds.toDouble(),
                divisions: AutoNextEpisodeService.maxCountdownSeconds -
                    AutoNextEpisodeService.minCountdownSeconds,
                format: (v) => '${v.round()} 秒',
                onChangeEnd: (v) => unawaited(vs.setAutoNextCountdownSeconds(v.round())),
              ),
            ),
          MoSetRow(
            key: const ValueKey('mo-seek-step'),
            title: MoPlayerText.seekStep,
            description: '方向键和快进、快退每次跳过的时长',
            trailing: MoSelect<double>(
              value: step,
              semanticLabel: MoPlayerText.seekStep,
              options: [for (final s in steps) MoSelectOption(s, _seconds(s))],
              onChanged: (v) => unawaited(vs.setSeekStepSeconds(v)),
            ),
          ),
          // 「长按快进的倍速」拿掉了：按住快进键是连续跳，不再临时倍速
          MoSetRow(
            title: '「跳过」一次跳多少',
            description: '快捷键「跳过」用的秒数',
            trailing: MoSetSlider(
              value: vs.skipSeconds.toDouble(),
              min: 10,
              max: 600,
              divisions: 59,
              format: (v) => '${v.round()} 秒',
              onChangeEnd: (v) => unawaited(vs.setSkipSeconds(v.round())),
            ),
          ),
          MoSetRow(
            title: '打开视频后自动全屏',
            trailing: MoSwitch(
              value: vs.autoFullscreenEnabled,
              semanticLabel: '打开视频后自动全屏',
              onChanged: (v) => unawaited(vs.setAutoFullscreenEnabled(v)),
            ),
          ),
          if (mpv && !_mpvOwns)
            MoSetRow(
              title: '进度条上显示章节',
              description: 'MKV 文件带章节时在进度条上画分隔线',
              trailing: MoSwitch(
                value: vs.chapterMarkersEnabled,
                semanticLabel: '进度条上显示章节',
                onChanged: (v) => unawaited(vs.setChapterMarkersEnabled(v)),
              ),
            ),
          if (mpv)
            MoSetRow(
              title: '预先缓存',
              description: '网络视频卡顿时调大；下次打开视频时生效',
              trailing: MoSetSlider(
                value: vs.precacheBufferSizeMb.toDouble(),
                min: PlayerFactory.minPrecacheBufferSizeMb.toDouble(),
                max: PlayerFactory.maxPrecacheBufferSizeMb.toDouble(),
                divisions: (PlayerFactory.maxPrecacheBufferSizeMb -
                        PlayerFactory.minPrecacheBufferSizeMb) ~/
                    4,
                format: (v) => '${v.round()} MB',
                onChangeEnd: (v) => unawaited(vs.setPrecacheBufferSizeMb(v.round())),
              ),
            ),
        ]),
        const MoSetGroup('截图'),
        MoSetCard(children: [
          MoSetRow(
            title: '保存位置',
            description: shotDir == null || shotDir.isEmpty ? '默认：下载文件夹' : shotDir,
            trailing: MoSetControls(children: [
              MoButton(
                label: '更改',
                small: true,
                onTap: () => unawaited(_pickScreenshotDir(vs)),
              ),
              if (shotDir != null && shotDir.isNotEmpty)
                MoButton(
                  label: '打开',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () => unawaited(launchUrl(Uri.directory(shotDir))),
                ),
            ]),
          ),
          // 「截图里带上字幕」搬到播放器截图键旁的小箭头菜单；「截图里带上弹幕」摩多现在不显示弹幕、看不到效果，
          // 先去掉，以后显示弹幕时再进同一个菜单。
          MoSetRow(
            title: '去掉黑边',
            description: '截图不包含画面外的黑边',
            enabled: !erika,
            trailing: MoSwitch(
              value: vs.screenshotCropLetterbox,
              semanticLabel: '去掉黑边',
              onChanged: erika ? null : (v) => unawaited(vs.setScreenshotCropLetterbox(v)),
            ),
          ),
          MoSetRow(
            title: '格式',
            trailing: MoSelect<ScreenshotFormat>(
              value: vs.screenshotFormat,
              options: const [
                MoSelectOption(ScreenshotFormat.jpeg, 'JPEG', description: '文件小'),
                MoSelectOption(ScreenshotFormat.png, 'PNG', description: '无损，文件大'),
              ],
              onChanged: (v) => unawaited(vs.setScreenshotFormat(v)),
            ),
          ),
          if (vs.screenshotFormat == ScreenshotFormat.jpeg)
            MoSetRow(
              title: 'JPEG 质量',
              trailing: MoSelect<ScreenshotQuality>(
                value: vs.screenshotQuality,
                options: const [
                  MoSelectOption(ScreenshotQuality.standard, '标准 70'),
                  MoSelectOption(ScreenshotQuality.high, '高 85'),
                  MoSelectOption(ScreenshotQuality.ultra, '很高 92'),
                  MoSelectOption(ScreenshotQuality.max, '最高 100'),
                ],
                onChanged: (v) => unawaited(vs.setScreenshotQuality(v)),
              ),
            ),
        ]),
      ],
    );
  }
}

// ======================================================================
// 字幕
// ======================================================================

/// 字幕：所有视频默认的字幕样式（和播放层「字幕样式」页是同一组设置）。
class MoSubtitleSettingsPage extends StatefulWidget {
  const MoSubtitleSettingsPage({super.key});

  @override
  State<MoSubtitleSettingsPage> createState() => _MoSubtitleSettingsPageState();
}

class _MoSubtitleSettingsPageState extends State<MoSubtitleSettingsPage> {
  static const double _maxFromBottom = 50;
  static const double _maxBorder = 10;
  List<String>? _fonts;
  double _lastShadow = 1.0;

  bool _fontsRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fontsRequested) return;
    _fontsRequested = true;
    unawaited(_loadFonts(MoPlayerSettings.of(context)));
  }

  Future<void> _loadFonts(MoPlayerSettings vs) async {
    try {
      final fonts = await vs.listSubtitleFonts();
      if (mounted) setState(() => _fonts = fonts);
    } catch (e) {
      debugPrint('[MoSettings] 读取字幕字体失败: $e');
      if (mounted) setState(() => _fonts = const <String>[]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vs = MoPlayerSettings.of(context);
    final full = PlayerFactory.getKernelType() == PlayerKernelType.mediaKit;
    const minScale = VideoPlayerState.minSubtitleScale;
    const maxScale = VideoPlayerState.maxSubtitleScale;
    final fromBottom = (100 - vs.subtitlePosition).clamp(0.0, _maxFromBottom);
    final border = vs.subtitleBorderSize.clamp(0.0, _maxBorder);
    final shadow = vs.subtitleShadowOffset;
    if (shadow > 0) _lastShadow = shadow;
    final font = vs.subtitleFontName.trim();
    final fonts = <String>{if (font.isNotEmpty) font, ...?_fonts}.toList();
    return MoSetBody(
      title: '字幕',
      lead: '所有视频的默认字幕样式，与播放时「字幕样式」里的是同一组',
      children: [
        MoSetCard(children: [
          MoSetRow(
            key: const ValueKey('mo-sub-scale'),
            title: MoPlayerText.fontSize,
            trailing: MoSetSlider(
              value: vs.subtitleScale.clamp(minScale, maxScale),
              min: minScale,
              max: maxScale,
              divisions: ((maxScale - minScale) * 20).round(),
              format: (v) => '${(v * 100).round()}%',
              onChangeEnd: (v) => unawaited(vs.setSubtitleScale((v * 20).round() / 20)),
            ),
          ),
          if (full)
            MoSetRow(
              title: MoPlayerText.fromBottom,
              description: '控制条出现时字幕自动避让',
              trailing: MoSetSlider(
                value: fromBottom,
                min: 0,
                max: _maxFromBottom,
                divisions: _maxFromBottom.round(),
                format: (v) => '${v.round()}%',
                onChangeEnd: (v) => unawaited(vs.setSubtitlePosition(100 - v.roundToDouble())),
              ),
            ),
        ]),
        if (full) ...[
          const MoSetGroup('描边和字体'),
          MoSetCard(children: [
            MoSetRow(
              title: '描边粗细',
              trailing: MoSetSlider(
                value: border,
                min: 0,
                max: _maxBorder,
                divisions: (_maxBorder * 2).round(),
                format: (v) => v.toStringAsFixed(1),
                onChangeEnd: (v) => unawaited(vs.setSubtitleBorderSize((v * 2).round() / 2)),
              ),
            ),
            MoSetRow(
              title: MoPlayerText.shadow,
              trailing: MoSwitch(
                value: shadow > 0,
                semanticLabel: MoPlayerText.shadow,
                onChanged: (v) => unawaited(vs.setSubtitleShadowOffset(v ? _lastShadow : 0)),
              ),
            ),
            MoSetRow(
              title: MoPlayerText.font,
              description: '列出摩多数据文件夹 subtitle_fonts 里的字体',
              trailing: MoSelect<String>(
                value: font,
                semanticLabel: MoPlayerText.font,
                options: [
                  MoSelectOption('', MoPlayerText.followSubtitleFile),
                  for (final f in fonts) MoSelectOption(f, f),
                ],
                onChanged: (v) => unawaited(vs.setSubtitleFontName(v)),
              ),
            ),
            MoSetRow(
              title: MoPlayerText.applyToAss,
              description: MoPlayerText.applyToAssSub,
              trailing: MoSwitch(
                value: vs.subtitleOverrideMode == SubtitleStyleOverrideMode.force,
                semanticLabel: MoPlayerText.applyToAss,
                onChanged: (v) => unawaited(vs.setSubtitleOverrideMode(v
                    ? SubtitleStyleOverrideMode.force
                    : VideoPlayerState.defaultSubtitleOverrideMode)),
              ),
            ),
          ]),
        ],
        const SizedBox(height: MoSpace.s7),
        Align(
          alignment: Alignment.centerLeft,
          child: MoButton(
            key: const ValueKey('mo-sub-reset'),
            label: '恢复默认样式',
            kind: MoButtonKind.ghost,
            icon: Icons.restart_alt_rounded,
            onTap: () => unawaited(vs.resetSubtitleStyle()),
          ),
        ),
      ],
    );
  }
}

// ======================================================================
// 外部播放器
// ======================================================================

class MoExternalPlayerPage extends StatelessWidget {
  const MoExternalPlayerPage({super.key});

  Future<void> _enable(BuildContext context, SettingsProvider settings, bool on) async {
    if (on && settings.externalPlayerPath.trim().isEmpty) {
      var path = await detectInstalledMpv();
      path ??= await FilePickerService().pickExternalPlayerExecutable();
      if (path == null || path.isEmpty) return;
      await settings.setExternalPlayerPath(path);
      await settings.setExternalPlayerType(detectExternalPlayerType(path));
    }
    await settings.setUseExternalPlayer(on);
  }

  Future<void> _pick(SettingsProvider settings) async {
    final path = await FilePickerService().pickExternalPlayerExecutable();
    if (path == null || path.isEmpty) return;
    await settings.setExternalPlayerPath(path);
    await settings.setExternalPlayerType(detectExternalPlayerType(path));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    final on = s.useExternalPlayer;
    final consoleSupported = ExternalPlayerConsoleService.isSupportedPlatform;
    final windowSupported = ExternalPlayerConsoleWindowService.isSupported;
    return MoSetBody(
      title: '外部播放器',
      lead: '用已安装的 mpv、PotPlayer 等播放，摩多记录进度并提供弹幕',
      children: [
        MoSetCard(children: [
          MoSetRow(
            title: '用外部播放器播放',
            description: '开启后所有视频用下面选的播放器打开',
            trailing: MoSwitch(
              value: on,
              semanticLabel: '用外部播放器播放',
              onChanged: (v) => unawaited(_enable(context, s, v)),
            ),
          ),
          MoSetRow(
            title: '播放器程序',
            description: s.externalPlayerPath.isEmpty ? '未选择' : s.externalPlayerPath,
            trailing: MoButton(
              label: '选择',
              small: true,
              onTap: () => unawaited(_pick(s)),
            ),
          ),
          MoSetRow(
            title: '播放器类型',
            // 选程序时已经按文件名判断了，这里只在认错时改。
            description: '选程序时自动判断，认错了可以改',
            trailing: MoSelect<ExternalPlayerType>(
              value: s.externalPlayerType,
              options: const [
                MoSelectOption(ExternalPlayerType.unset, '未设置'),
                MoSelectOption(ExternalPlayerType.mpv, 'mpv'),
                MoSelectOption(ExternalPlayerType.mpvNet, 'mpv.net'),
                MoSelectOption(ExternalPlayerType.potPlayer, 'PotPlayer'),
                MoSelectOption(ExternalPlayerType.vlc, 'VLC'),
                MoSelectOption(ExternalPlayerType.generic, '其他'),
              ],
              onChanged: (v) => unawaited(s.setExternalPlayerType(v)),
            ),
          ),
        ]),
        const MoSetGroup('播放时'),
        MoSetCard(children: [
          MoSetRow(
            title: '把弹幕交给外部播放器',
            description: '以 ASS 字幕的形式加进去（mpv、mpv.net、PotPlayer）',
            trailing: MoSwitch(
              value: s.externalPlayerDanmakuOverlay,
              semanticLabel: '把弹幕交给外部播放器',
              onChanged: (v) => unawaited(s.setExternalPlayerDanmakuOverlay(v)),
            ),
          ),
          if (consoleSupported)
            MoSetRow(
              title: '自动切到弹幕控制台',
              description: '外部播放开始后切到弹幕控制台',
              enabled: !s.externalPlayerConsoleWindowMode,
              trailing: MoSwitch(
                value: s.externalPlayerAutoSwitchToDanmakuConsole,
                semanticLabel: '自动切到弹幕控制台',
                onChanged: s.externalPlayerConsoleWindowMode
                    ? null
                    : (v) => unawaited(s.setExternalPlayerAutoSwitchToDanmakuConsole(v)),
              ),
            ),
          if (windowSupported)
            MoSetRow(
              title: '弹幕控制台用单独的窗口',
              description: '用竖长小窗代替控制台，可打开弹幕列表',
              trailing: MoSwitch(
                value: s.externalPlayerConsoleWindowMode,
                semanticLabel: '弹幕控制台用单独的窗口',
                onChanged: (v) async {
                  await s.setExternalPlayerConsoleWindowMode(v);
                  if (v) {
                    await ExternalPlayerConsoleWindowService.instance.showControlsWindow();
                  } else {
                    await ExternalPlayerConsoleWindowService.instance.closeAll();
                  }
                },
              ),
            ),
          MoSetRow(
            title: '外部播放时缩小摩多',
            description: '播放期间窗口缩到半屏宽，播完恢复',
            trailing: MoSwitch(
              value: s.externalPlayerShrinkWindow,
              semanticLabel: '外部播放时缩小摩多',
              onChanged: (v) => unawaited(s.setExternalPlayerShrinkWindow(v)),
            ),
          ),
        ]),
      ],
    );
  }
}

// ======================================================================
// 存储
// ======================================================================

class MoStoragePage extends StatefulWidget {
  const MoStoragePage({super.key});

  @override
  State<MoStoragePage> createState() => _MoStoragePageState();
}

class _MoStoragePageState extends State<MoStoragePage> {
  bool _clearOnLaunch = false;

  @override
  void initState() {
    super.initState();
    unawaited(SettingsStorage.loadBool(SettingsKeys.clearDanmakuCacheOnLaunch).then((v) {
      if (mounted) setState(() => _clearOnLaunch = v);
    }));
  }

  @override
  Widget build(BuildContext context) {
    return MoSetBody(
      title: '存储',
      lead: '摩多的缓存；截图保存位置在「播放器 → 截图」',
      children: [
        MoSetCard(children: [
          MoSetRow(
            title: '图片缓存',
            description: '封面和缩略图的缓存，清除后重新下载',
            trailing: MoButton(
              key: const ValueKey('mo-clear-image-cache'),
              label: '清除',
              small: true,
              onTap: () async {
                final ok = await moConfirm(
                  context,
                  title: '清除图片缓存？',
                  body: '封面和缩略图下次显示时重新下载或生成',
                  confirmLabel: '清除',
                );
                if (!ok) return;
                await ImageCacheManager.instance.clearCache();
                if (context.mounted) _toast(context, '图片缓存已清除');
              },
            ),
          ),
          MoSetRow(
            title: '弹幕缓存',
            description: '缓存异常时可清除',
            trailing: MoButton(
              label: '清除',
              small: true,
              onTap: () async {
                await DanmakuCacheManager.clearAllCache();
                if (context.mounted) _toast(context, '弹幕缓存已清除');
              },
            ),
          ),
          MoSetRow(
            title: '每次启动时清除弹幕缓存',
            trailing: MoSwitch(
              value: _clearOnLaunch,
              semanticLabel: '每次启动时清除弹幕缓存',
              onChanged: (v) async {
                setState(() => _clearOnLaunch = v);
                await SettingsStorage.saveBool(SettingsKeys.clearDanmakuCacheOnLaunch, v);
                if (v) await DanmakuCacheManager.clearAllCache();
              },
            ),
          ),
        ]),
      ],
    );
  }
}

// ======================================================================
// 下载器
// ======================================================================

/// 下载器：连 qBittorrent。内置下载器在摩多里关掉了，
/// 它的开关也不出现（见 `ModuoServices.builtInTorrentEngineEnabled`）。
class MoDownloaderPage extends StatelessWidget {
  const MoDownloaderPage({super.key});

  @override
  Widget build(BuildContext context) => const MoDownloaderSettingsPage();
}

// ======================================================================
// 网络
// ======================================================================

class MoNetworkPage extends StatefulWidget {
  const MoNetworkPage({super.key});

  @override
  State<MoNetworkPage> createState() => _MoNetworkPageState();
}

class _MoNetworkPageState extends State<MoNetworkPage> {
  String _ua = PlayerFactory.getCustomPlayerUA();
  String _proxy = PlayerFactory.getHttpProxy();
  DandanplayServerMode _mode = DandanplayServerMode.auto;
  String _custom = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final mode = await NetworkSettings.getDandanplayServerMode();
    final custom = await NetworkSettings.getCustomServer();
    if (!mounted) return;
    setState(() {
      _mode = mode;
      _custom = custom;
    });
  }

  Future<void> _editUa() async {
    final input = await moPromptText(
      context,
      title: '播放器 User-Agent',
      label: 'User-Agent',
      initialValue: _ua,
      hint: '播放器请求网络视频时发送；留空用内核默认值',
    );
    if (input == null) return;
    await PlayerFactory.saveCustomPlayerUA(input);
    if (mounted) setState(() => _ua = PlayerFactory.getCustomPlayerUA());
  }

  Future<void> _editProxy() async {
    final input = await moPromptText(
      context,
      title: '播放用的 HTTP 代理',
      label: '代理地址',
      initialValue: _proxy,
      placeholder: 'http://127.0.0.1:8000',
      hint: '只支持 http://；留空不用代理',
      validate: (v) => v.isEmpty ? null : _proxyError(v),
    );
    if (input == null) return;
    await PlayerFactory.saveHttpProxy(input);
    if (mounted) setState(() => _proxy = PlayerFactory.getHttpProxy());
  }

  static String? _proxyError(String value) {
    try {
      AppHttpProxy.validate(value);
      return null;
    } on FormatException {
      return '格式：http://地址:端口，不含用户名和路径';
    }
  }

  Future<void> _editCustomDandan() async {
    final input = await moPromptText(
      context,
      title: '自定义弹弹play API 服务器',
      label: '地址',
      initialValue: _custom,
      hint: '留空回到默认服务器',
      validate: (v) => v.isEmpty || NetworkSettings.isValidServerUrl(v)
          ? null
          : '要是 http:// 或 https:// 开头的地址',
    );
    if (input == null) return;
    if (input.isEmpty) {
      await NetworkSettings.clearCustomServer();
      await NetworkSettings.resetToDefaultServer();
    } else {
      await NetworkSettings.setDandanplayServer(input);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    // 设置 → 网络：代理、番剧资料来源、测试连接、播放网络视频时、
    // 弹弹play（上游网关）。底座的「网络检测」（测的是底座的服务）由「测试连接」代替；底座的
    // 「Bangumi API 服务器」跟着「番剧资料来源」的接口地址走，不再单独出现。
    return ValueListenableBuilder<bool>(
      valueListenable: ModuoServices.upstreamGatewayNotifier,
      builder: (context, gatewayOn, _) => MoSetBody(
        title: '在线服务',
        lead: MoNetText.lead,
        children: [
          const MoNetSections(),
          const MoSetGroup('播放网络视频时'),
          MoSetCard(children: [
            MoSetRow(
              title: 'User-Agent',
              description: _ua.isEmpty ? '内核默认' : _ua,
              trailing: MoSetControls(children: [
                if (_ua.isNotEmpty)
                  MoButton(
                    label: '恢复默认',
                    kind: MoButtonKind.ghost,
                    small: true,
                    onTap: () async {
                      await PlayerFactory.saveCustomPlayerUA('');
                      if (mounted) setState(() => _ua = '');
                    },
                  ),
                MoButton(label: '修改', small: true, onTap: () => unawaited(_editUa())),
              ]),
            ),
            if (supportsUnifiedHttpProxySetting(
                isWeb: false, platform: defaultTargetPlatform))
              MoSetRow(
                title: '播放用的 HTTP 代理',
                description: _proxy.isEmpty
                    ? '用于播放网络视频和连接媒体服务器，与上面的代理无关'
                    : _proxy,
                trailing: MoButton(label: '修改', small: true, onTap: () => unawaited(_editProxy())),
              ),
          ]),
          if (gatewayOn) ...[
            const MoSetGroup('弹弹play（上游网关）'),
            MoSetCard(children: [
              MoSetRow(
                title: '弹弹play 服务器',
                description: '弹幕和识别经过的弹弹play 服务器',
                trailing: MoSelect<DandanplayServerMode>(
                  value: _mode,
                  options: [
                    const MoSelectOption(DandanplayServerMode.auto, '自动选择'),
                    const MoSelectOption(DandanplayServerMode.hongKong, '香港（域名）'),
                    const MoSelectOption(DandanplayServerMode.china, '国内（IP 直连）'),
                    if (_custom.isNotEmpty)
                      MoSelectOption(DandanplayServerMode.custom, '自定义 $_custom'),
                  ],
                  onChanged: (v) async {
                    if (v == DandanplayServerMode.custom) {
                      await NetworkSettings.setDandanplayServer(_custom);
                    } else {
                      await NetworkSettings.setDandanplayServerMode(v);
                    }
                    await _load();
                  },
                ),
              ),
              MoSetRow(
                title: '自定义弹弹play API 服务器',
                description: _custom.isEmpty ? '没有设置' : _custom,
                trailing: MoButton(
                    label: '修改', small: true, onTap: () => unawaited(_editCustomDandan())),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

// ======================================================================
// 实验室
// ======================================================================

class MoLabsPage extends StatelessWidget {
  const MoLabsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final labs = context.watch<LabsSettingsProvider>();
    return MoSetBody(
      title: '实验室',
      lead: '还在试的功能，可能不稳定。',
      children: [
        MoSetCard(children: [
          MoSetRow(
            title: '新版番剧详情页',
            description: '在媒体库打开番剧时使用全屏详情页',
            trailing: MoSwitch(
              value: labs.enableImmersiveAnimeDetail,
              semanticLabel: '新版番剧详情页',
              onChanged: labs.isLoaded
                  ? (v) => unawaited(labs.setEnableImmersiveAnimeDetail(v))
                  : null,
            ),
          ),
          MoSetRow(
            title: 'WebDAV 快捷页',
            description: '默认服务器、默认目录、排序和季文件夹识别',
            trailing: MoButton(
              label: '设置',
              small: true,
              onTap: () => unawaited(AdaptiveSettingsNavigation.openChildPage<void>(
                context,
                title: 'WebDAV 快捷页',
                child: const WebDAVQuickSettingsContent(),
              )),
            ),
          ),
        ]),
      ],
    );
  }
}

// ======================================================================
// 开发者选项
// ======================================================================

class MoDeveloperPage extends StatelessWidget {
  const MoDeveloperPage({super.key});

  void _openWindow(BuildContext context, String title, Widget child) {
    unawaited(NipaplayWindow.show<void>(
      context: context,
      enableAnimation: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      child: Builder(builder: (dialogContext) {
        final size = MediaQuery.of(dialogContext).size;
        return NipaplayWindowScaffold(
          maxWidth: (size.width * 0.95).clamp(320.0, 1200.0),
          maxHeightFactor: 0.85,
          onClose: () => Navigator.of(dialogContext).maybePop(),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
            ),
            const Divider(height: 1),
            Expanded(child: child),
          ]),
        );
      }),
    ));
  }

  Future<void> _showBuildInfo(BuildContext context) async {
    final sections = await loadBuildInfoSections();
    if (!context.mounted) return;
    await showInViewDialog<void>(
      context: context,
      barrierColor: context.mo.scrimModal,
      builder: (dialogContext) => MoDialogFrame(
        width: MoSize.layout.dialogWidthMd,
        title: '构建信息',
        body: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: SingleChildScrollView(child: _MoBuildInfo(sections: sections)),
        ),
        actions: [
          MoButton(
            label: '关闭',
            kind: MoButtonKind.primary,
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dev = context.watch<DeveloperOptionsProvider>();
    final vs = MoPlayerSettings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: ModuoServices.upstreamGatewayNotifier,
      builder: (context, gatewayOn, _) => MoSetBody(
        title: '开发者选项',
        lead: '排查问题用的开关和信息。',
        children: [
          MoSetCard(children: [
            MoSetRow(
              title: '使用 NipaPlay 上游网关（仅供个人测试）',
              description: '开启后弹幕、弹弹play 识别和每日推荐经过 NipaPlay 作者的服务器',
              trailing: MoSwitch(
                value: gatewayOn,
                semanticLabel: '使用 NipaPlay 上游网关',
                onChanged: (v) => unawaited(ModuoServices.setUpstreamGatewayEnabled(v)),
              ),
            ),
            MoSetRow(
              title: '允许自签名证书',
              description: '所有连接不检查证书，仅用于内网或调试',
              trailing: MoSwitch(
                value: dev.allowInvalidCertsGlobal,
                semanticLabel: '允许自签名证书',
                onChanged: (v) => unawaited(dev.setAllowInvalidCertsGlobal(v)),
              ),
            ),
            MoSetRow(
              title: '显示 CPU、内存和帧率',
              trailing: MoSwitch(
                value: dev.showSystemResources,
                semanticLabel: '显示 CPU、内存和帧率',
                onChanged: (v) => unawaited(dev.setShowSystemResources(v)),
              ),
            ),
          ]),
          const MoSetGroup('日志'),
          MoSetCard(children: [
            MoSetRow(
              title: '收集调试日志',
              trailing: MoSwitch(
                value: dev.enableDebugLogCollection,
                semanticLabel: '收集调试日志',
                onChanged: (v) async {
                  await dev.setEnableDebugLogCollection(v);
                  if (v) {
                    DebugLogService().startCollecting();
                  } else {
                    DebugLogService().stopCollecting();
                  }
                },
              ),
            ),
            MoSetRow(
              title: '日志写入文件',
              description: '每秒写一次，保留最近 5 份',
              trailing: MoSwitch(
                value: dev.enableFileLog,
                semanticLabel: '日志写入文件',
                onChanged: (v) async {
                  await dev.setEnableFileLog(v);
                  if (v) {
                    await FileLogService().start();
                  } else {
                    await FileLogService().stop();
                  }
                },
              ),
            ),
            MoSetRow(
              title: '日志',
              trailing: MoSetControls(children: [
                MoButton(
                  label: '打开文件夹',
                  kind: MoButtonKind.ghost,
                  small: true,
                  onTap: () async {
                    final ok = await FileLogService().openLogDirectory();
                    if (!ok && context.mounted) _toast(context, '无法打开日志文件夹');
                  },
                ),
                MoButton(
                  label: '查看',
                  small: true,
                  onTap: () => _openWindow(context, '终端输出', const DebugLogViewerPage()),
                ),
              ]),
            ),
            MoSetRow(
              title: '打印 AI 返回内容',
              description: vs.spoilerPreventionEnabled ? '防剧透调试用' : '需先开启弹幕的防剧透模式',
              enabled: vs.spoilerPreventionEnabled,
              trailing: MoSwitch(
                value: vs.spoilerAiDebugPrintResponse,
                semanticLabel: '打印 AI 返回内容',
                onChanged: vs.spoilerPreventionEnabled
                    ? (v) => unawaited(vs.setSpoilerAiDebugPrintResponse(v))
                    : null,
              ),
            ),
          ]),
          const MoSetGroup('信息'),
          MoSetCard(children: [
            MoSetRow(
              title: '构建信息',
              description: '构建时间、处理器、内存和系统架构',
              trailing: MoButton(
                  label: '查看', small: true, onTap: () => unawaited(_showBuildInfo(context))),
            ),
            MoSetRow(
              title: '依赖库版本',
              trailing: MoButton(
                label: '查看',
                small: true,
                onTap: () => unawaited(NipaplayWindow.show<void>(
                  context: context,
                  enableAnimation: false,
                  barrierDismissible: true,
                  barrierColor: Colors.transparent,
                  child: const DependencyVersionsWindow(),
                )),
              ),
            ),
            MoSetRow(
              title: '底座界面组件预览',
              description: 'NipaPlay 原来的界面组件示例',
              trailing: MoButton(
                label: '查看',
                small: true,
                onTap: () => unawaited(NipaplayWindow.show<void>(
                  context: context,
                  enableAnimation: false,
                  barrierDismissible: true,
                  barrierColor: Colors.transparent,
                  child: const NipaplayUiPreviewWindow(),
                )),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class _MoBuildInfo extends StatelessWidget {
  const _MoBuildInfo({required this.sections});

  final List<BuildInfoSection> sections;

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final section in sections) ...[
          Padding(
            padding: const EdgeInsets.only(top: MoSpace.s5, bottom: MoSpace.s3),
            child: Text(section.title,
                style: MoText.bodySm.copyWith(color: c.textSecondary)),
          ),
          for (final entry in section.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: MoSpace.s1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(entry.label,
                        style: MoText.caption.copyWith(color: c.textTertiary)),
                  ),
                  Expanded(
                    child: SelectableText(entry.value,
                        style: MoText.caption.copyWith(color: c.textPrimary)),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// ======================================================================
// 关于摩多
// ======================================================================

class MoAboutPage extends StatefulWidget {
  const MoAboutPage({super.key});

  @override
  State<MoAboutPage> createState() => _MoAboutPageState();
}

class _MoAboutPageState extends State<MoAboutPage> {
  String _version = '';

  /// 进了「全部组件和许可证」那一层。
  bool _allComponents = false;

  /// 在那一层里又进了「许可证全文」。
  bool _licenses = false;

  @override
  void initState() {
    super.initState();
    unawaited(PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    }).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mo;
    if (_allComponents && _licenses) {
      return MoLicensesBody(version: _version, onBack: () => setState(() => _licenses = false));
    }
    if (_allComponents) {
      final v = MoDownloads.instance.version?.display;
      return MoAllComponentsBody(
        qbitVersion: v == null || v.isEmpty ? moBundledQbitVersion : v,
        onBack: () => setState(() => _allComponents = false),
        onShowLicenses: () => setState(() => _licenses = true),
      );
    }
    return MoSetBody(
      title: '关于摩多',
      lead: '独立的番剧播放器，以 AGPL-3.0 协议开源',
      children: [
        // 「版本」那一行和检查更新：第一行「摩多 0.1.0 · Windows」；没有发布地址时只有这一行，有地址时多「自动检查更新」。
        ListenableBuilder(
          listenable: MoAppUpdates.instance,
          builder: (context, _) => MoSetCard(children: [
          ...moAppVersionRows(context, updates: MoAppUpdates.instance, version: _version, platform: getBuildTargetLabel()),
          MoSetRow(
            title: '上游项目 NipaPlay-Reload',
            description: '摩多基于此项目修改；这是上游作者的仓库',
            trailing: MoButton(
              label: '打开',
              kind: MoButtonKind.ghost,
              small: true,
              icon: Icons.open_in_new_rounded,
              onTap: () => unawaited(launchUrl(Uri.parse(AboutSettingsData.repositoryUrl),
                  mode: LaunchMode.externalApplication)),
            ),
          ),
        ]),
        ),
        // 内置的组件：qBittorrent、PeerBanHelper、libmpv，最下面一行进下一层。
        MoAboutComponentsGroup(onShowAll: () => setState(() => _allComponents = true)),
        // 数据来源：bangumi-data 是 CC BY 4.0，要署名并写明改动（摩多只带了节选）。
        const MoSetGroup('数据来源'),
        MoSetCard(children: [
          // 摩多服务那一行只在这一项可用时出现；服务端网站有了以前不放「打开」。
          for (final s in [
            ('Bangumi 番组计划', '番剧资料和海报 · CC BY-SA 3.0', 'https://bgm.tv/'),
            if (MoNet.instance.moduoOffered) ('摩多服务', '对 Bangumi 的资料做了筛选和格式转换，同样按 CC BY-SA 3.0 提供', ''),
            ('蜜柑计划', '字幕组发布', 'https://mikanani.me/'),
            // 动漫花园、ACG.RIP：和蜜柑一样写「字幕组发布」，打开默认地址。
            ('动漫花园', '字幕组发布', 'https://share.dmhy.org/'),
            ('ACG.RIP', '字幕组发布', 'https://acg.rip/'),
            ('bangumi-data', '站点对照表（节选）· CC BY 4.0', 'https://github.com/bangumi-data/bangumi-data'),
          ])
            MoSetRow(
              key: ValueKey('mo-about-source-${s.$1}'),
              title: s.$1,
              description: s.$2,
              trailing: s.$3.isEmpty
                  ? null
                  : MoButton(
                      label: '打开',
                      kind: MoButtonKind.ghost,
                      small: true,
                      icon: Icons.open_in_new_rounded,
                      onTap: () => unawaited(launchUrl(Uri.parse(s.$3), mode: LaunchMode.externalApplication)),
                    ),
            ),
        ]),
        const MoSetGroup('致谢'),
        MoSetCard(children: [
          MoSetRow(
            title: '上游的致谢名单',
            stack: true,
            trailing: Text(
              AboutSettingsData.sponsorNames.join('、'),
              style: MoText.caption.copyWith(color: c.textTertiary),
            ),
          ),
        ]),
      ],
    );
  }
}

/// 「界面缩放」的说明：它和 Windows 的显示缩放是相乘的。
const String moUiScaleDescription = '叠加在系统显示缩放之上';

/// 屏幕工作区放不下这一档的最小窗口时的提示（窗口已铺满工作区）。
const String moUiScaleTooLargeHint = '屏幕放不下这一档，窗口已铺满';

/// 下拉里每一档的文字：100% 标「默认」。
String moUiScaleLabel(double level) => level == 1.0 ? '100%（默认）' : '${(level * 100).round()}%';
