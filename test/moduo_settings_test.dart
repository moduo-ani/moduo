import 'dart:convert';
import 'dart:io';

import 'moduo_d1_shots.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/library/mo_library_page.dart';
import 'package:nipaplay/moduo/window/mo_window_min_size.dart';
import 'package:nipaplay/app/app_page_ids.dart';
import 'package:nipaplay/app/unified_app_pages.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/backup_restore_page.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/moduo/download/mo_local_apps.dart';
import 'package:nipaplay/moduo/download/mo_managed_qbit.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/remote/mo_remote_host_tokens.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart' show MoDotState;
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_preview.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_settings_tab.dart';
import 'package:nipaplay/moduo/settings/mo_settings_danmaku.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_player_model.dart';
import 'package:nipaplay/moduo/platform/mo_a11y_gate.dart';
import 'package:nipaplay/moduo/settings/mo_settings_pages.dart';
import 'package:nipaplay/moduo/settings/mo_settings_remote.dart';
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/shell/mo_rail.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/player_abstraction/player_data_models.dart';
import 'package:nipaplay/providers/app_language_provider.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/providers/dandanplay_remote_provider.dart';
import 'package:nipaplay/providers/developer_options_provider.dart';
import 'package:nipaplay/providers/downloader_settings_provider.dart';
import 'package:nipaplay/providers/emby_provider.dart';
import 'package:nipaplay/providers/jellyfin_provider.dart';
import 'package:nipaplay/providers/labs_settings_provider.dart';
import 'package:nipaplay/providers/remote_access_settings_provider.dart';
import 'package:nipaplay/providers/settings_provider.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/settings/unified_settings_entries.dart';
import 'package:nipaplay/utils/anime4k_shader_manager.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/crt_shader_manager.dart';
import 'package:nipaplay/utils/tab_change_notifier.dart';
import 'package:nipaplay/utils/theme_notifier.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';
import 'package:nipaplay/moduo/platform/mo_autostart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/remote/mo_peer_client.dart';
import 'package:nipaplay/moduo/remote/mo_peer_sync.dart';

/// 播放设置的替身：getter 从 [values] 里取，`setXxx(v)` 记进 [calls]。
class _FakeVideoState extends ChangeNotifier implements MoPlayerSettings {
  final Map<String, Object?> values = <String, Object?>{
    'hasVideo': false,
    'useHardwareDecoder': true,
    'erikaUpscalerMode': PlayerUpscalerMode.off,
    'isDoubleResolutionSupported': false,
    'doubleResolutionPlaybackEnabled': false,
    'anime4kProfile': Anime4KProfile.off,
    'crtProfile': CrtProfile.off,
    'introSkipEnabled': false,
    'playbackEndAction': PlaybackEndAction.autoNext,
    'autoNextCountdownSeconds': 5,
    'seekStepSeconds': 10.0,
    'speedBoostRate': 2.0,
    'skipSeconds': 90,
    'autoFullscreenEnabled': false,
    'chapterMarkersEnabled': true,
    'precacheBufferSizeMb': 32,
    'screenshotSaveDirectory': null,
    'screenshotCaptureIncludesSubtitles': true,
    'screenshotCaptureIncludesDanmaku': true,
    'screenshotCropLetterbox': false,
    'screenshotFormat': ScreenshotFormat.jpeg,
    'screenshotQuality': ScreenshotQuality.ultra,
    'subtitleScale': 1.0,
    'subtitlePosition': 100.0,
    'subtitleBorderSize': 2.0,
    'subtitleShadowOffset': 1.0,
    'subtitleFontName': '',
    'subtitleOverrideMode': SubtitleStyleOverrideMode.auto,
    'spoilerPreventionEnabled': false,
    'spoilerAiDebugPrintResponse': false,
    'danmakuVisible': true,
    'danmakuOpacity': 1.0,
    'danmakuFontSize': 25.0,
    'danmakuSpeedMultiplier': 1.0,
    'danmakuDisplayArea': 1.0,
    'blockTopDanmaku': false,
    'blockBottomDanmaku': false,
    'blockScrollDanmaku': false,
    'mergeDanmaku': false,
    'danmakuBlockWords': <String>['剧透'],
    'danmakuStacking': false,
    'danmakuRowGap': 0.15,
    'danmakuFontFamily': '',
    'danmakuOutline': MoDanmakuOutline.medium,
  };
  final List<(String, Object?)> calls = <(String, Object?)>[];

  static String _name(Symbol s) {
    final raw = s.toString();
    return raw.substring(8, raw.length - 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = _name(invocation.memberName);
    if (invocation.isGetter && values.containsKey(name)) return values[name];
    if (name == 'listSubtitleFonts') {
      return Future<List<String>>.value(const <String>[]);
    }
    if (invocation.isMethod && name.startsWith('set')) {
      final arg = invocation.positionalArguments.isEmpty
          ? null
          : invocation.positionalArguments.first;
      calls.add((name, arg));
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

class _MemoryShortcuts extends ChangeNotifier implements MoShortcutStore {
  _MemoryShortcuts() : _map = Map<String, String>.of(moDefaultShortcuts);

  final Map<String, String> _map;

  @override
  Map<String, String> get all => Map<String, String>.unmodifiable(_map);

  @override
  Future<void> set(String action, String shortcut) async {
    _map[action] = shortcut;
    notifyListeners();
  }
}

/// 对方不认这个令牌。
class _WrongTokenClient extends MoPeerClient {
  @override
  Future<({int libraryApi, String version})> info(String baseUrl) async => throw const MoPeerException(MoPeerFault.badToken, '401');
}

class _Env {
  _Env({ThemeMode theme = ThemeMode.dark})
      : themeNotifier = ThemeNotifier(initialThemeMode: theme);

  final ThemeNotifier themeNotifier;
  final AppearanceSettingsProvider appearance = AppearanceSettingsProvider();
  final SettingsProvider settings = SettingsProvider();
  final DownloaderSettingsProvider downloader = DownloaderSettingsProvider();
  final _FakeVideoState video = _FakeVideoState();
  SharedRemoteLibraryProvider shared = SharedRemoteLibraryProvider(
    clientFactory: (_) => MockClient((_) async => http.Response('{}', 404)),
  );

  Widget wrap(Widget child, {ThemeData? theme}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeNotifier>.value(value: themeNotifier),
        ChangeNotifierProvider<AppearanceSettingsProvider>.value(
            value: appearance),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider<DownloaderSettingsProvider>.value(
            value: downloader),
        ChangeNotifierProvider<AppLanguageProvider>(
            create: (_) => AppLanguageProvider()),
        ChangeNotifierProvider<DeveloperOptionsProvider>(
            create: (_) => DeveloperOptionsProvider()),
        ChangeNotifierProvider<LabsSettingsProvider>(
            create: (_) => LabsSettingsProvider()),
        ChangeNotifierProvider<RemoteAccessSettingsProvider>(
            create: (_) => RemoteAccessSettingsProvider()),
        ChangeNotifierProvider<JellyfinProvider>(
            create: (_) => JellyfinProvider()),
        ChangeNotifierProvider<EmbyProvider>(create: (_) => EmbyProvider()),
        ChangeNotifierProvider<DandanplayRemoteProvider>(
            create: (_) => DandanplayRemoteProvider()),
        ChangeNotifierProvider<SharedRemoteLibraryProvider>.value(
            value: shared),
        ChangeNotifierProvider<TabChangeNotifier>(
            create: (_) => TabChangeNotifier()),
      ],
      child: MoPlayerSettingsOverride(
        settings: video,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme ?? AppTheme.darkTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
  }
}

Future<void> _size(WidgetTester tester,
    [Size size = const Size(1280, 900)]) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// 点开 [MoSelect]（按它的当前文字找）再选 [label]。
Future<void> _choose(WidgetTester tester, Finder select, String label) async {
  await tester.ensureVisible(select);
  await tester.tap(select);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(
      of: find.byType(MenuItemButton), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Finder _switchIn(Finder row) =>
    find.descendant(of: row, matching: find.byType(MoSwitch));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{MoRecognitionSettings.enabledKey: false});
  });

  group('分类导航', () {
    testWidgets('六组分类都在，点分类换页', (tester) async {
      await _size(tester);
      final env = _Env();
      await tester.pumpWidget(env.wrap(MoSettingsPage(
        pageBuilder: (context, id, ctx) => Center(child: Text('page:$id')),
      )));
      await tester.pumpAndSettle();
      for (final group in ['常规', '播放', '媒体库', '下载', '网络', '其他']) {
        expect(find.text(group), findsWidgets);
      }
      var count = 0;
      for (final (_, items) in moSettingsNav) {
        for (final item in items) {
          count++;
          expect(find.byKey(ValueKey('mo-settings-nav-${item.id}')),
              findsOneWidget);
        }
      }
      expect(count, 20); // 含「下载 · 订阅」「速度」「连接」「反吸血」；「插件」先不显示
      expect(find.text('插件'), findsNothing);
      expect(find.text('资源站'), findsNothing);
      expect(find.text('通用'), findsNothing);
      expect(find.text('page:appearance'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mo-settings-nav-danmaku')));
      await tester.pumpAndSettle();
      expect(find.text('page:danmaku'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey('mo-settings-nav-remote_access')));
      await tester.pumpAndSettle();
      expect(find.text('page:remote_access'), findsOneWidget);
    });

    test('底座的设置条目 id 都能对到分类', () {
      expect(
          MoSettingsPageIds.fromUnifiedEntry(
              UnifiedSettingEntryIds.remoteAccess),
          MoSettingsPageIds.remoteAccess);
      expect(
          MoSettingsPageIds.fromUnifiedEntry(
              UnifiedSettingEntryIds.remoteMediaLibrary),
          MoSettingsPageIds.sources);
      expect(
          MoSettingsPageIds.fromUnifiedEntry(
              UnifiedSettingEntryIds.backupRestore),
          MoSettingsPageIds.backup);
      expect(MoSettingsPageIds.fromUnifiedEntry(UnifiedSettingEntryIds.general),
          MoSettingsPageIds.appearance);
      expect(MoSettingsPageIds.fromUnifiedEntry(null),
          MoSettingsPageIds.appearance);
    });

    test('连接信息只列局域网地址', () {
      const urls = <String>[
        'http://169.254.13.103:1290',
        'http://192.168.1.20:1290',
        'http://10.0.0.8:1290',
        'http://172.20.1.2:1290',
        'http://172.32.1.2:1290',
        'http://127.0.0.1:1290',
        'http://localhost:1290',
        'http://8.8.8.8:1290',
        'http://[fe80::1]:1290',
        'http://[fd00::5]:1290',
        'http://[::1]:1290',
      ];
      expect(moLanAccessUrls(urls, ipv6: false), <String>[
        'http://192.168.1.20:1290',
        'http://10.0.0.8:1290',
        'http://172.20.1.2:1290',
      ]);
      expect(moLanAccessUrls(urls, ipv6: true).last, 'http://[fd00::5]:1290');
      expect(moLanAccessUrls(urls, ipv6: true), hasLength(4));
    });
  });

  group('各分类能渲染', () {
    const native = <String, String>{
      MoSettingsPageIds.appearance: '外观',
      MoSettingsPageIds.language: '语言',
      MoSettingsPageIds.player: '播放器',
      MoSettingsPageIds.subtitles: '字幕',
      MoSettingsPageIds.danmaku: '弹幕',
      MoSettingsPageIds.shortcuts: '快捷键',
      MoSettingsPageIds.externalPlayer: '外部播放器',
      MoSettingsPageIds.sources: '媒体来源',
      MoSettingsPageIds.storage: '存储',
      MoSettingsPageIds.downloader: '下载器',
      MoSettingsPageIds.network: '在线服务',
      MoSettingsPageIds.remoteAccess: '远程访问',
      MoSettingsPageIds.labs: '实验室',
      MoSettingsPageIds.developer: '开发者选项',
      MoSettingsPageIds.about: '关于摩多',
    };
    for (final entry in native.entries) {
      testWidgets('${entry.value}（${entry.key}）', (tester) async {
        await _size(tester);
        final env = _Env();
        await tester
            .pumpWidget(env.wrap(MoSettingsPage(initialPage: entry.key)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(ValueKey('mo-settings-page-${entry.key}')),
            findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(ValueKey('mo-settings-page-${entry.key}')),
            matching: find.text(entry.value),
          ),
          findsWidgets,
        );
      });
    }

    testWidgets('关于摩多 › 数据来源：蜜柑计划、动漫花园、ACG.RIP 各一行，第二行「字幕组发布」', (tester) async {
      await _size(tester, const Size(1280, 4000));
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.about)));
      await tester.pumpAndSettle();
      final ys = <double>[];
      for (final n in ['蜜柑计划', '动漫花园', 'ACG.RIP']) {
        final row = find.byKey(ValueKey('mo-about-source-$n'));
        expect(row, findsOneWidget, reason: n);
        expect(find.descendant(of: row, matching: find.text('字幕组发布')), findsOneWidget, reason: n);
        expect(find.descendant(of: row, matching: find.text('打开')), findsOneWidget, reason: n);
        ys.add(tester.getTopLeft(row).dy);
      }
      expect(ys, orderedEquals([...ys]..sort()), reason: '蜜柑、动漫花园、ACG.RIP 依次往下');
      // 弹弹play 的条款：「关于」页写明接入了，并注明网址
      final dandan = find.byKey(const ValueKey('mo-about-source-弹弹play开放弹幕网络'));
      expect(find.descendant(of: dandan, matching: find.textContaining('摩多接入了弹弹play开放弹幕网络 · www.dandanplay.com')), findsOneWidget);
      expect(find.descendant(of: dandan, matching: find.text('打开')), findsOneWidget);
    });

    testWidgets('备份和恢复换成摩多的设置行，插件页还是底座的内容（导航里不显示）', (tester) async {
      final built = <String, Widget>{};
      await tester.pumpWidget(Builder(builder: (context) {
        final ctx = MoSettingsContext(openPage: (_) {});
        for (final id in [
          MoSettingsPageIds.backup,
          MoSettingsPageIds.plugins
        ]) {
          built[id] = moBuildSettingsPage(context, id, ctx);
        }
        return const SizedBox.shrink();
      }));
      expect(built[MoSettingsPageIds.backup], isA<BackupRestorePage>());
      expect((built[MoSettingsPageIds.backup]! as BackupRestorePage).moduoLayout, isTrue);
      expect(built[MoSettingsPageIds.plugins], isA<MoEmbeddedSettingsBody>());
    });
  });

  group('读写', () {
    testWidgets('外观 › 辅助功能 › 读屏支持：默认关，点了改总闸（马上生效）', (tester) async {
      await _size(tester, const Size(1280, 3000));
      MoA11y.debugScreenReader = () => false;
      MoA11y.debugEnvironment = const {};
      addTearDown(() {
        MoA11y.debugScreenReader = null;
        MoA11y.debugEnvironment = null;
        MoA11y.exposed.value = false;
      });
      final env = _Env();
      await MoA11y.init();
      await tester.pumpWidget(env.wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.appearance)));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('mo-a11y-switch'));
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('给读屏软件和放大镜提供界面内容，改了马上生效')), findsOneWidget);
      expect(MoA11y.exposed.value, isFalse);
      await tester.tap(find.descendant(of: row, matching: find.byType(MoSwitch)));
      await tester.pumpAndSettle();
      expect(MoA11y.userOn, isTrue);
      expect(MoA11y.exposed.value, isTrue);
      await tester.tap(find.descendant(of: row, matching: find.byType(MoSwitch)));
      await tester.pumpAndSettle();
      expect(MoA11y.exposed.value, isFalse);
    });

    testWidgets('外观：界面缩放是下拉的六档，当前值打勾，选了马上生效；说明写和系统缩放相乘', (tester) async {
      await _size(tester, const Size(1280, 1400));
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('叠加在系统显示缩放之上'), findsOneWidget);
      final select = find.byKey(const ValueKey('mo-ui-scale'));
      expect(tester.widget<MoSelect<double>>(select).options.map((o) => o.label),
          ['80%', '90%', '100%（默认）', '110%', '125%', '150%']);
      expect(tester.widget<MoSelect<double>>(select).value, 1.0);
      await tester.tap(select);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.tap(find.text('125%').last);
      await tester.pumpAndSettle();
      expect(env.appearance.uiScale, 1.25);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('ui_scale_factor'), 1.25);
      await env.appearance.setUiScale(1.0);
      await tester.pumpAndSettle();
    });

    testWidgets('外观：屏幕放不下这一档的最小窗口时，说明行换成提示', (tester) async {
      await _size(tester, const Size(1280, 1400));
      final env = _Env();
      addTearDown(() => MoWindowMinSize.instance.fits.value = true);
      await tester.pumpWidget(env.wrap(const MoSettingsPage()));
      await tester.pumpAndSettle();
      MoWindowMinSize.instance.fits.value = false;
      await tester.pump();
      expect(find.text('屏幕放不下这一档，窗口已铺满'), findsOneWidget);
      expect(find.text('叠加在系统显示缩放之上'), findsNothing);
      MoWindowMinSize.instance.fits.value = true;
      await tester.pump();
      expect(find.text('叠加在系统显示缩放之上'), findsOneWidget);
    });

    testWidgets('外观：主题、记住窗口、启动页、大屏幕模式', (tester) async {
      await _size(tester, const Size(1280, 1400));
      final env = _Env();
      var entered = 0;
      await tester.pumpWidget(
          env.wrap(MoSettingsPage(onEnterLargeScreen: () => entered++)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mo-theme-light')));
      await tester.pumpAndSettle();
      expect(env.themeNotifier.themeMode, ThemeMode.light);

      final remember = find.byKey(const ValueKey('mo-remember-window'));
      expect(find.text('窗口位置'), findsNothing);
      await tester.tap(_switchIn(remember));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('desktop_startup_window_state'), 'windowed');
      expect(find.text('窗口位置'), findsOneWidget);

      await _choose(tester, find.text('首页').first, '媒体库');
      expect(prefs.getInt('default_page_index'), 2);
      expect(prefs.getString('default_home_tab'), AppPageIds.mediaLibrary);

      await tester.ensureVisible(find.byKey(const ValueKey('mo-large-screen')));
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('mo-large-screen')),
          matching: find.text('进入')));
      expect(entered, 1);
    });

    testWidgets('没有大屏幕入口时不显示那一组', (tester) async {
      await _size(tester, const Size(1280, 1400));
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-large-screen')), findsNothing);
    });

    group('弹幕 › 在线弹幕', () {
      Finder key(String k) => find.byKey(ValueKey(k));
      Finder inRow(String text) => find.descendant(of: key('mo-dm-connection'), matching: find.text(text));

      Future<MoOnlineDanmaku> pump(WidgetTester tester, {bool configured = true, bool builtIn = false, MoDanmakuFetch? result}) async {
        await _size(tester, const Size(1440, 2600));
        final env = _Env();
        final online = MoOnlineDanmaku(
          credentials: () async => configured ? MoDandanCredentials('a', 's', builtIn: builtIn) : null,
          lookup: (_) async => const MoOnlineEpisodeRef(subjectId: 1, sort: 1),
          sourceOf: (_) async => _FixedDanmakuSource(result!),
        );
        MoDanmakuSettingsTab.wanted.value = MoDanmakuSettingsTab.source;
        await tester.pumpWidget(env.wrap(MoDanmakuSettingsPage(filterSwitch: _FakeFilter(), online: online)));
        await tester.pumpAndSettle();
        return online;
      }

      testWidgets('开关默认开，说明写清发什么；转成简体默认开；写来源', (tester) async {
        final online = await pump(tester);
        expect(find.descendant(of: key('mo-dm-online'), matching: find.textContaining('只发送番剧的 Bangumi 条目号和弹弹play 的集编号，不发送文件名')), findsOneWidget);
        expect(find.text('数据来源：弹弹play开放弹幕网络'), findsOneWidget);
        expect((online.enabled, online.chConvert), (true, true));
        expect(inRow('直连弹弹play'), findsOneWidget);
        expect(inRow('用本机的弹弹play 密钥文件'), findsOneWidget);
        await tester.tap(_switchIn(key('mo-dm-online')));
        await tester.tap(_switchIn(key('mo-dm-chconvert')));
        await tester.pumpAndSettle();
        expect((online.enabled, online.chConvert), (false, false));
      });

      testWidgets('没有密钥文件：「没有配置」和原因，不带「网络设置」；开着时前面加黄点', (tester) async {
        final online = await pump(tester, configured: false);
        for (final on in [false, true]) {
          await online.setEnabled(on);
          await tester.pumpAndSettle();
          expect(inRow('没有配置'), findsOneWidget);
          expect(inRow('没有本机的密钥文件'), findsOneWidget);
          expect(find.descendant(of: key('mo-dm-connection'), matching: find.byType(MoDotState)), on ? findsOneWidget : findsNothing);
          expect(key('mo-dm-open-network'), findsNothing);
        }
        expect(find.textContaining('经摩多服务'), findsNothing);
      });

      testWidgets('用随摩多带的密钥：哪里都不提密钥', (tester) async {
        final online = await pump(tester, builtIn: true, result: const MoDanmakuFetch.failed(MoDanmakuFailure.denied));
        expect(inRow('直连弹弹play'), findsOneWidget);
        expect(find.textContaining('密钥'), findsNothing);
        await online.loadFor('x', install: (_) async {}, stillCurrent: () => true);
        await tester.pumpAndSettle();
        expect(inRow('弹弹play 拒绝了请求，电脑时间可能不对'), findsOneWidget);
        expect(find.textContaining('密钥'), findsNothing);
      });

      testWidgets('上次没取到：换成原因；连不上才带「网络设置」', (tester) async {
        for (final (failure, text, button) in [
          (MoDanmakuFailure.unreachable, '连不上 api.dandanplay.net，可能需要代理', true),
          (MoDanmakuFailure.denied, '弹弹play 拒绝了请求，密钥或电脑时间可能不对', false),
          (MoDanmakuFailure.quota, '今天的在线弹幕次数用完了', false),
          (MoDanmakuFailure.busy, '请求太频繁，稍后再试', false),
          (MoDanmakuFailure.internal, '上次没有取到弹幕', false),
        ]) {
          await tester.pumpWidget(const SizedBox());
          final online = await pump(tester, result: MoDanmakuFetch.failed(failure));
          await online.setEnabled(true);
          await online.loadFor('x', install: (_) async {}, stillCurrent: () => true);
          await tester.pumpAndSettle();
          expect(inRow(text), findsOneWidget, reason: text);
          expect(inRow('直连弹弹play'), findsOneWidget);
          expect(key('mo-dm-open-network'), button ? findsOneWidget : findsNothing);
        }
      });
    });

    group('弹幕的四个页签', () {
      Finder key(String k) => find.byKey(ValueKey(k));

      Future<(_Env, MoDanmakuStyle)> pump(WidgetTester tester, {_FakeFilter? filter, double width = 1440}) async {
        await _size(tester, Size(width, 1400));
        MoDanmakuFonts.existsOverride = (file) => file == 'simkai.ttf';
        addTearDown(() => MoDanmakuFonts.existsOverride = null);
        final env = _Env();
        final style = MoDanmakuStyle();
        await tester.pumpWidget(env.wrap(MoDanmakuSettingsPage(filterSwitch: filter ?? _FakeFilter(), style: style)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        return (env, style);
      }

      Future<void> tab(WidgetTester tester, String name) async {
        await tester.tap(key('mo-dm-tab-$name'));
        await tester.pumpAndSettle();
      }

      List<double> tops(WidgetTester tester, List<String> keys) => [for (final k in keys) tester.getTopLeft(key(k)).dy];

      testWidgets('进来停在「样式」：显示弹幕、预览、六项；字体只列这台电脑上有的', (tester) async {
        final (env, style) = await pump(tester);
        final ys = tops(tester, [
          'mo-dm-tabs', 'mo-dm-visible', 'mo-dm-preview', 'mo-dm-font', 'mo-dm-opacity', 'mo-dm-family', 'mo-dm-bold', 'mo-dm-outline', 'mo-dm-color'
        ]);
        expect(ys, orderedEquals(List<double>.of(ys)..sort()));
        expect(find.text('播放时按 D 也能切换'), findsOneWidget);
        expect(key('mo-dm-area'), findsNothing);
        await tester.tap(_switchIn(key('mo-dm-visible')));
        await _choose(tester, find.descendant(of: key('mo-dm-family'), matching: find.text('微软雅黑')), '楷体');
        expect(find.text('宋体'), findsNothing);
        await _choose(tester, find.descendant(of: key('mo-dm-outline'), matching: find.text('中')), '投影');
        await tester.tap(_switchIn(key('mo-dm-bold')));
        await tester.tap(find.text('白色'));
        await tester.pumpAndSettle();
        expect(env.video.calls, [
          ('setDanmakuVisible', false),
          ('setDanmakuFontFamily', 'KaiTi'),
          ('setDanmakuOutline', MoDanmakuOutline.shadow),
        ]);
        expect((style.bold, style.white), (true, true));
        final preview = tester.widget<MoDanmakuPreview>(find.byType(MoDanmakuPreview));
        expect((preview.bold, preview.white), (true, true));
        final p = await SharedPreferences.getInstance();
        expect((p.getBool(MoDanmakuStyle.boldKey), p.getBool(MoDanmakuStyle.whiteKey)), (true, true));

        env.video.calls.clear();
        await tester.tap(key('mo-dm-reset-style'));
        await tester.pumpAndSettle();
        expect(env.video.calls, [
          ('setDanmakuFontSize', 25.0),
          ('setDanmakuOpacity', 0.8),
          ('setDanmakuFontFamily', ''),
          ('setDanmakuOutline', MoDanmakuOutline.medium),
        ]);
        expect((style.bold, style.white), (false, false));
      });

      testWidgets('拖字号时预览跟着动，松手才存', (tester) async {
        final (env, _) = await pump(tester);
        double shown() => tester.widget<MoDanmakuPreview>(find.byType(MoDanmakuPreview)).fontSize;
        final slider = find.descendant(of: key('mo-dm-font'), matching: find.byType(Slider));
        expect(shown(), 25);
        final drag = await tester.startGesture(tester.getCenter(slider));
        await drag.moveBy(const Offset(30, 0));
        await tester.pump();
        expect(shown(), greaterThan(36));
        expect(env.video.calls, isEmpty);
        await drag.up();
        await tester.pumpAndSettle();
        expect(env.video.calls.single.$1, 'setDanmakuFontSize');
      });

      testWidgets('位置和速度：每一项改了都存，两个「恢复默认」各管各的', (tester) async {
        final (env, style) = await pump(tester);
        await tab(tester, 'position');
        final ys = tops(tester, [
          'mo-dm-preview', 'mo-dm-area', 'mo-dm-gap', 'mo-dm-max', 'mo-dm-stacking', 'mo-dm-keep-subtitles', 'mo-dm-speed', 'mo-dm-follow-rate', 'mo-dm-stay'
        ]);
        expect(ys, orderedEquals(List<double>.of(ys)..sort()));
        await _choose(tester, find.descendant(of: key('mo-dm-area'), matching: find.text('满屏')), '半屏');
        await tester.tap(find.text('宽松'));
        await _choose(tester, find.descendant(of: key('mo-dm-max'), matching: find.text('不限')), '40 条');
        await tester.tap(_switchIn(key('mo-dm-stacking')));
        await tester.tap(_switchIn(key('mo-dm-keep-subtitles')));
        await tester.tap(_switchIn(key('mo-dm-follow-rate')));
        final stay = find.descendant(of: key('mo-dm-stay'), matching: find.byType(Slider));
        await tester.tapAt(tester.getCenter(stay));
        await tester.pumpAndSettle();
        expect(env.video.calls, [('setDanmakuDisplayArea', 0.5), ('setDanmakuRowGap', 0.5), ('setDanmakuStacking', true)]);
        expect((style.maxOnScreen, style.keepSubtitles, style.followRate, style.staySeconds), (40, false, false, 6));
        expect(find.text('6 秒'), findsOneWidget);

        env.video.calls.clear();
        await tester.tap(key('mo-dm-reset-position'));
        await tester.pumpAndSettle();
        expect(env.video.calls, [('setDanmakuDisplayArea', 0.25), ('setDanmakuRowGap', 0.15), ('setDanmakuStacking', false)]);
        expect((style.maxOnScreen, style.keepSubtitles, style.followRate, style.staySeconds), (0, true, false, 6), reason: '速度那一组不动');
        env.video.calls.clear();
        await tester.tap(key('mo-dm-reset-speed'));
        await tester.pumpAndSettle();
        expect(env.video.calls, [('setDanmakuSpeedMultiplier', 1.0)]);
        expect((style.followRate, style.staySeconds), (true, 4));
      });

      testWidgets('屏蔽：类型三项（开 = 显示）、合并重复、敏感词、屏蔽词', (tester) async {
        final filter = _FakeFilter();
        final (env, _) = await pump(tester, filter: filter);
        await tab(tester, 'block');
        final ys = tops(tester, ['mo-dm-scroll', 'mo-dm-top', 'mo-dm-bottom', 'mo-dm-merge', 'mo-dm-sensitive', 'mo-dm-words']);
        expect(ys, orderedEquals(List<double>.of(ys)..sort()));
        expect(find.descendant(of: key('mo-dm-words'), matching: find.text('含有这些词的弹幕不显示。写成 /…/ 的按正则匹配。')), findsOneWidget);
        for (final text in <String>['匹配弹幕', '插件']) {
          expect(find.textContaining(text), findsNothing, reason: text);
        }
        await tester.tap(_switchIn(key('mo-dm-top')));
        await tester.tap(_switchIn(key('mo-dm-merge')));
        await tester.tap(_switchIn(key('mo-dm-sensitive')));   // 背后是内置的过滤插件
        await tester.pumpAndSettle();
        expect(env.video.calls, [('setBlockTopDanmaku', true), ('setMergeDanmaku', true)]);
        expect(filter.enabled, isFalse);
      });

      testWidgets('来源：在线在前、本地在后；关掉自动载入存成底座的「跳过弹幕匹配」', (tester) async {
        await pump(tester);
        await tab(tester, 'source');
        final ys = tops(tester, ['mo-dm-online', 'mo-dm-connection', 'mo-dm-chconvert', 'mo-dm-source', 'mo-dm-autoload']);
        expect(ys, orderedEquals(List<double>.of(ys)..sort()));
        await tester.tap(_switchIn(key('mo-dm-autoload')));
        await tester.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('skip_danmaku_matching'), isTrue);
      });

      testWidgets('别处点名要看「来源」：开着时换过去，没开时进来就停在那里；960 宽不溢出', (tester) async {
        await pump(tester, width: 960);
        MoDanmakuSettingsTab.wanted.value = MoDanmakuSettingsTab.source;
        await tester.pumpAndSettle();
        expect(key('mo-dm-online'), findsOneWidget);
        expect(MoDanmakuSettingsTab.wanted.value, isNull);
        await tester.pumpWidget(const SizedBox());
        MoDanmakuSettingsTab.wanted.value = MoDanmakuSettingsTab.source;
        await pump(tester, width: 960);
        expect(key('mo-dm-online'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await pump(tester, width: 960);
        expect(key('mo-dm-visible'), findsOneWidget);
        for (final t in MoDanmakuSettingsTab.values) {
          await tab(tester, t.name);
          expect(tester.takeException(), isNull, reason: t.label);
        }
      });
    });

    testWidgets('弹幕：屏蔽词能加能删；/…/ 存成底座的正则写法，写错了提示不加', (tester) async {
      await _size(tester, const Size(1440, 2400));
      final env = _Env();
      MoDanmakuSettingsTab.wanted.value = MoDanmakuSettingsTab.block;
      await tester.pumpWidget(env.wrap(MoDanmakuSettingsPage(filterSwitch: _FakeFilter())));
      await tester.pumpAndSettle();
      Finder input() => find.descendant(
          of: find.byKey(const ValueKey('mo-dm-word-input')), matching: find.byType(EditableText));

      expect(find.text('剧透'), findsOneWidget);
      await tester.enterText(input(), '广告');
      await tester.tap(find.byKey(const ValueKey('mo-dm-word-add')));
      await tester.pumpAndSettle();
      expect(env.video.calls.last.$1, 'setDanmakuBlockWords');
      expect(env.video.calls.last.$2, <String>['剧透', '广告']);

      await tester.enterText(input(), '/第[0-9]+集/');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(env.video.calls.last.$1, 'setDanmakuBlockWords');
      expect(env.video.calls.last.$2, <String>['剧透', '正则/第[0-9]+集/']);

      await tester.enterText(input(), '/[abc/');
      await tester.tap(find.byKey(const ValueKey('mo-dm-word-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-dm-word-error')), findsOneWidget);
      expect(find.text('这个正则写得不对'), findsOneWidget);
      expect(env.video.calls.last.$2, <String>['剧透', '正则/第[0-9]+集/']);

      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('mo-dm-word-剧透')), matching: find.byIcon(Icons.close_rounded)));
      await tester.pumpAndSettle();
      expect(env.video.calls.last.$2, isEmpty);
    });

    testWidgets('弹幕的截图：设置 › 弹幕整页（有屏蔽词、没有屏蔽词）', (tester) async {
      await tester.runAsync(moD1LoadFonts);
      await _size(tester, const Size(1440, 1900));
      final key = GlobalKey();
      for (final (name, words) in <(String, List<String>)>[
        ('设置-弹幕-有屏蔽词', <String>['剧透', '前方高能', '正则/第[0-9]+集/', '这是一个特别特别长的屏蔽词，用来看看放不下的时候末尾怎么省略']),
        ('设置-弹幕-没有屏蔽词', <String>[]),
      ]) {
        final env = _Env();
        env.video.values['danmakuBlockWords'] = words;
        env.video.values['danmakuOpacity'] = 0.8;
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: env.wrap(MoSettingsPage(
            initialPage: MoSettingsPageIds.danmaku,
            pageBuilder: (context, id, ctx) => MoDanmakuSettingsPage(filterSwitch: _FakeFilter()),
          )),
        ));
        await tester.pumpAndSettle();
        await moD1Shot(tester, key, name);
      }
    }, skip: moD1ShotsSkip);

    test('弹幕：屏蔽词的存法和显示', () {
      expect(MoBlockWordFormat.toStored(' 广告 '), '广告');
      expect(MoBlockWordFormat.toStored('/a+b/'), '正则/a+b/');
      expect(() => MoBlockWordFormat.toStored('/[x/'), throwsFormatException);
      expect(MoBlockWordFormat.toDisplay('正则/a+b/'), '/a+b/');
      expect(MoBlockWordFormat.toDisplay('旧规则/x|y/'), '/x|y/');
      expect(MoBlockWordFormat.toDisplay('a/b'), 'a/b');
    });

    testWidgets('播放器：快进快退步长、播完以后', (tester) async {
      await _size(tester, const Size(1280, 2400));
      final env = _Env();
      await tester.pumpWidget(env
          .wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.player)));
      await tester.pumpAndSettle();
      expect(find.text('下一集倒计时'), findsOneWidget);

      await _choose(
        tester,
        find.descendant(
            of: find.byKey(const ValueKey('mo-seek-step')),
            matching: find.text('10 秒')),
        '30 秒',
      );
      expect(env.video.calls, contains(('setSeekStepSeconds', 30.0)));

      await _choose(
        tester,
        find.descendant(
            of: find.byKey(const ValueKey('mo-end-action')),
            matching: find.text('自动下一集')),
        '停在这一集',
      );
      expect(env.video.calls,
          contains(('setPlaybackEndAction', PlaybackEndAction.pause)));
    });

    testWidgets('设置里的开发向字眼：外观没有「弹出窗口的大小」；播放内核的选项写「标准」；语言页一句话', (tester) async {
      await _size(tester);
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.appearance)));
      await tester.pumpAndSettle();
      expect(find.text('弹出窗口的大小'), findsNothing);
      await tester.pumpWidget(env.wrap(const MoSettingsPage(key: ValueKey('player'), initialPage: MoSettingsPageIds.player)));
      await tester.pumpAndSettle();
      expect(find.text('播放内核'), findsWidgets);
      expect(find.text('标准'), findsOneWidget);
      expect(find.text('libmpv'), findsNothing);
      await tester.pumpWidget(env.wrap(const MoSettingsPage(key: ValueKey('language'), initialPage: MoSettingsPageIds.language)));
      await tester.pumpAndSettle();
      expect(find.text('设置页目前只有简体中文'), findsOneWidget);
    });

    testWidgets('备份和恢复：两组七行，行尾是次级小号键或开关；没设置好时「同步」禁用', (tester) async {
      await _size(tester);
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.backup)));
      await tester.pumpAndSettle();
      expect(find.text('导出设置、媒体库和观看记录，或用 WebDAV 在多台电脑间同步'), findsOneWidget);
      // 改过的说法。
      for (final t in ['备份', '同步', '从备份恢复', '只备份观看进度', '恢复观看进度', '多设备同步', '同步设置', '立即同步', '选择备份文件，可选择内容', '导出为一个文件', '选择进度文件']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      for (final k in ['full-backup', 'full-restore', 'history-export', 'history-restore', 'sync-settings', 'sync-now']) {
        expect(find.byKey(ValueKey('mo-backup-$k')), findsOneWidget, reason: k);
      }
      expect(find.byKey(const ValueKey('mo-backup-sync-switch')), findsOneWidget);
      expect(find.text('需先完成同步设置'), findsOneWidget);
      for (final t in ['全量备份', '全量恢复', '多端增量同步', 'WebDAV 和同步内容']) {
        expect(find.text(t), findsNothing, reason: t);
      }
      expect(find.textContaining('.npb'), findsNothing);
      expect(find.textContaining('.nph'), findsNothing);
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-backup-sync-now'))).onTap, isNull);
      expect(find.text('冲突时观看记录保留最新的，其余保留本次修改的'), findsOneWidget);
      // 底座那段五句的「说明」和行首图标都不在了。
      expect(find.text('说明'), findsNothing);
      expect(find.byIcon(Icons.cloud_upload), findsNothing);
      // 卡片和别的页一样宽：都是 MoSetCard。
      expect(find.byType(MoSetCard), findsNWidgets(2));
    });

    testWidgets('下载器：摩多专用那一份的卡片，没有内置下载器的开关；边下边播写进设置', (tester) async {
      await _size(tester);
      MoSecretStore.debugOverride = MoSecretStore.memory();
      addTearDown(() => MoSecretStore.debugOverride = null);
      MoAutostart.debugInstance = MoPrefsAutostart();
      addTearDown(() => MoAutostart.debugInstance = null);
      // 不碰这台电脑上真的 qBittorrent：检测用假的。
      MoManagedQbit.debugInstance = MoManagedQbit(
        apps: MoLocalApps(reg: (_) async => '', exists: (_) => false, environment: const {}, processes: (_) async => const []),
        secrets: MoSecretStore.memory(),
        dataDir: () async => Directory.systemTemp,
      );
      addTearDown(() => MoManagedQbit.debugInstance = null);
      final env = _Env();
      await tester.pumpWidget(env.wrap(
          const MoSettingsPage(initialPage: MoSettingsPageIds.downloader)));
      await tester.pumpAndSettle();
      // 界面里只叫「下载器」，不出现 qBittorrent；没有「连接别处的」和「测试连接」。
      expect(find.textContaining('qBittorrent'), findsNothing);
      expect(find.text('测试连接'), findsNothing);
      expect(find.text('默认保存位置'), findsOneWidget);
      expect(find.text('随摩多启动'), findsOneWidget);
      expect(find.text('每个任务放进自己的文件夹'), findsNothing);
      expect(find.text('启用下载器'), findsNothing);
      await tester.tap(_switchIn(find.ancestor(
          of: find.text('边下边播'), matching: find.byType(MoSetRow))));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('moduo_qbit_sequential'), isTrue);
    });

    testWidgets('远程访问：服务关着时被遥控端置灰，没有连接信息', (tester) async {
      await _size(tester);
      final env = _Env();
      await tester.pumpWidget(env.wrap(
          const MoSettingsPage(initialPage: MoSettingsPageIds.remoteAccess)));
      await tester.pumpAndSettle();
      expect(find.text(MoRemoteText.receiverDesc), findsOneWidget);
      final receiver = find.byKey(const ValueKey('mo-remote-receiver'));
      expect(
        find.descendant(of: receiver, matching: find.byType(IgnorePointer)),
        findsWidgets,
      );
      final sw = tester.widget<MoSwitch>(_switchIn(receiver));
      expect(sw.onChanged, isNull);
      expect(find.byKey(const ValueKey('mo-remote-conn')), findsNothing);
      expect(find.text(MoRemoteText.token), findsNothing);
    });

    testWidgets('重新生成令牌的确认框', (tester) async {
      await _size(tester);
      final env = _Env();
      late BuildContext ctx;
      await tester.pumpWidget(env.wrap(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));
      final result = moConfirm(
        ctx,
        title: MoRemoteText.regenTitle,
        body: MoRemoteText.regenBody,
        confirmLabel: MoRemoteText.regen,
      );
      await tester.pumpAndSettle();
      expect(find.text('重新生成访问令牌？'), findsOneWidget);
      expect(find.text('旧令牌立即失效，已连接的设备需重新填写'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-confirm-ok')));
      await tester.pumpAndSettle();
      expect(await result, isTrue);
    });
  });

  group('添加另一台摩多', () {
    late Directory tempDir;
    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('moduo_settings_test_');
      MoRemoteHostTokens.debugInstance = MoRemoteHostTokens(
        store: MoSecretStore(
          codec: const MoReversibleTestCodec(),
          locateFile: () async => File('${tempDir.path}/moduo_secrets.json'),
        ),
      );
    });
    tearDown(() {
      MoRemoteHostTokens.debugInstance = null;
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('每台一行：名称、地址、状态；键跟着状态换', (tester) async {
      await _size(tester, const Size(1280, 1800));
      const ids = ['a', 'b', 'c', 'd', 'e', 'f'];
      SharedPreferences.setMockInitialValues({
        'shared_remote_hosts': jsonEncode([
          for (final (i, id) in ids.indexed) {'id': id, 'displayName': '电脑$id', 'baseUrl': 'http://192.168.1.2$i:1280'},
        ]),
      });
      // 不排下次什么时候再问。
      final sync = MoPeerSync(client: _WrongTokenClient(), store: () async => throw StateError('不读库'));
      MoPeerSync.debugInstance = sync;
      addTearDown(() => MoPeerSync.debugInstance = null);
      final env = _Env();
      await tester.pumpWidget(env.wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.sources)));
      await tester.pumpAndSettle();
      MoPeer peer(int i, MoPeerState s, {bool legacy = false, bool scanning = false}) => MoPeer(
          host: (id: ids[i], name: '电脑${ids[i]}', baseUrl: 'http://192.168.1.2$i:1280'),
          state: s, legacy: legacy, scanning: scanning, folders: 2, videos: 214);
      sync.debugSet([
        peer(0, MoPeerState.online),
        peer(1, MoPeerState.offline),
        peer(2, MoPeerState.badToken),
        peer(3, MoPeerState.online, scanning: true),
        peer(4, MoPeerState.online, legacy: true),
        peer(5, MoPeerState.self),
      ]);
      await tester.pump();
      Finder row(String id) => find.byKey(ValueKey('mo-host-$id'));
      Finder inRow(String id, String text) => find.descendant(of: row(id), matching: find.text(text));
      expect(tester.getSize(row('a')).height, 78);
      expect(inRow('a', '192.168.1.20:1280'), findsOneWidget, reason: '不写 http://');
      for (final (id, state, keys) in [
        ('a', '已连接 · 2 个文件夹 · 214 个视频', ['重新扫描', '删除', '编辑']),
        ('b', '连不上', ['重试', '删除', '编辑']),
        ('c', '访问令牌不对', ['重试', '删除', '编辑']),
        ('d', '正在扫描 · 2 个文件夹 · 214 个视频', ['重新扫描', '删除', '编辑']),
        ('e', '已连接 · 版本较旧，更新后番剧才会并进列表', ['删除', '编辑']),
        ('f', '就是这台电脑，不用添加', ['删除', '编辑']),
      ]) {
        expect(inRow(id, state), findsOneWidget, reason: id);
        final labels = tester.widgetList<MoButton>(find.descendant(of: row(id), matching: find.byType(MoButton))).map((b) => b.label);
        expect(labels, keys, reason: id);
      }
      MoButton rescan(String id) => tester.widget(find.byKey(ValueKey('mo-host-rescan-$id')));
      expect(rescan('a').onTap, isNotNull);
      expect(rescan('d').onTap, isNull, reason: '已经在扫了');
      for (final gone in ['使用', '刷新', '去媒体库', '浏览共享的媒体库']) {
        expect(find.descendant(of: find.byKey(const ValueKey('mo-sources-hosts')), matching: find.text(gone)), findsNothing);
      }
      expect(find.text('那台电脑要先打开「设置 → 远程访问」'), findsOneWidget);
    });

    testWidgets('对方回 401：令牌框变红、对话框不关、不留下这条', (tester) async {
      await _size(tester);
      final env = _Env();
      MoPeerSync.debugInstance = MoPeerSync(client: _WrongTokenClient(), store: () async => throw StateError('不读库'));
      addTearDown(() => MoPeerSync.debugInstance = null);
      await tester.pumpWidget(env
          .wrap(const MoSettingsPage(initialPage: MoSettingsPageIds.sources)));
      await tester.pumpAndSettle();

      await tester
          .ensureVisible(find.byKey(const ValueKey('mo-sources-add-host')));
      await tester.tap(find.byKey(const ValueKey('mo-sources-add-host')));
      await tester.pumpAndSettle();
      expect(find.text(MoSourcesText.addOther), findsWidgets);
      expect(find.text(MoSourcesText.tokenHint), findsOneWidget);
      expect(find.text('粘贴'), findsOneWidget);

      await tester.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('mo-host-url')),
              matching: find.byType(TextField)),
          'http://192.168.1.20:1280');
      await tester.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('mo-host-token')),
              matching: find.byType(TextField)),
          'wrong-token');
      // 令牌存进文件（真的 IO），要在 runAsync 里等它跑完。
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('mo-host-submit')));
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(find.text(MoSourcesText.tokenWrong), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-host-submit')), findsOneWidget);
      expect(env.shared.hosts, isEmpty);
    });
  });

  group('快捷键页', () {
    testWidgets('列出动作、按键名照规范、隐藏的动作不列', (tester) async {
      await _size(tester, const Size(1280, 2400));
      final env = _Env();
      final store = _MemoryShortcuts();
      await tester.pumpWidget(env.wrap(MoShortcutsPage(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('播放'), findsWidgets);
      expect(find.text('字幕和音轨'), findsOneWidget);
      expect(find.text('Page Up'), findsOneWidget);
      expect(find.text('PageUp'), findsNothing);
      for (final hidden in moHiddenHotkeyActions) {
        expect(find.byKey(ValueKey('mo-shortcut-$hidden')), findsNothing);
      }
    });

    testWidgets('点按键录入新组合键；冲突时在下面提示，覆盖后那一项变成未设置', (tester) async {
      await _size(tester, const Size(1280, 2400));
      final env = _Env();
      final store = _MemoryShortcuts();
      await tester.pumpWidget(env.wrap(MoShortcutsPage(store: store)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mo-shortcut-toggle_mute')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-shortcut-rec-toggle_mute')),
          findsOneWidget);
      expect(find.text('请按下新的按键…'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pumpAndSettle();
      expect(store.all['toggle_mute'], 'N');

      // 冲突：把静音改成 V（字幕开关在用）。
      await tester.tap(find.byKey(const ValueKey('mo-shortcut-toggle_mute')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.pumpAndSettle();
      expect(find.textContaining('已用于'), findsOneWidget);
      expect(store.all['toggle_mute'], 'N');
      await tester.tap(find.byKey(const ValueKey('mo-shortcut-overwrite')));
      await tester.pumpAndSettle();
      expect(store.all['toggle_mute'], 'V');
      expect(store.all['toggle_subtitles'], '');
    });

    testWidgets('Esc 取消录入；全部恢复默认要先确认', (tester) async {
      await _size(tester, const Size(1280, 2400));
      final env = _Env();
      final store = _MemoryShortcuts();
      await store.set('toggle_mute', 'N');
      await tester.pumpWidget(env.wrap(MoShortcutsPage(store: store)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mo-shortcut-toggle_mute')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('请按下新的按键…'), findsNothing);
      expect(store.all['toggle_mute'], 'N');

      await tester.tap(find.byKey(const ValueKey('mo-shortcuts-reset')));
      await tester.pumpAndSettle();
      expect(find.text('恢复所有快捷键的默认键位？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-confirm-ok')));
      await tester.pumpAndSettle();
      expect(store.all['toggle_mute'], moDefaultShortcuts['toggle_mute']);
    });
  });

  group('浅色主题', () {
    testWidgets('卡片和分类列用浅色 token', (tester) async {
      await _size(tester, const Size(1280, 1400));
      final env = _Env(theme: ThemeMode.light);
      await tester.pumpWidget(
          env.wrap(const MoSettingsPage(), theme: AppTheme.lightTheme()));
      await tester.pumpAndSettle();
      final card = tester.widget<Container>(find
          .descendant(
              of: find.byType(MoSetCard).first,
              matching: find.byType(Container))
          .first);
      final decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, MoColors.light.surfaceRaised);
      final title = tester.widget<Text>(find.text('外观').last);
      expect(title.style?.color, MoColors.light.textPrimary);
    });
  });

  group('外框里的入口', () {
    final pages = buildUnifiedAppPages(
      availability:
          const AppPageAvailability(showWebDAV: false, showDownloader: true),
    );

    Widget shell(TabController controller) => MaterialApp(
          theme: AppTheme.darkTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MoShellFrame(
            pageDefinitions: pages,
            pages: [for (final p in pages) Center(child: Text('page:${p.id}'))],
            tabController: controller,
            hasVideo: false,
            isMaximized: false,
            onMinimize: () {},
            onMaximizeRestore: () {},
            onClose: () {},
            onOpenSettings: () => fail('旧的设置对话框不该再弹'),
            onStartWindowDrag: () {},
            onOpenFile: () {},
            settingsPageBuilder: (context, id, ctx) =>
                Center(child: Text('settings:$id')),
          ),
        );

    testWidgets('入口栏底部的设置打开设置（正常的入口），去别的页面再返回能回来', (tester) async {
      await _size(tester);
      final controller =
          TabController(length: pages.length, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(shell(controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mo-rail-settings')));
      await tester.pumpAndSettle();
      expect(find.text('settings:appearance'), findsOneWidget);
      expect(tester.widget<MoRail>(find.byType(MoRail)).settings.selected, isTrue);

      final library = appPageIndexById(pages, AppPageIds.mediaLibrary);
      controller.index = library;
      await tester.pumpAndSettle();
      expect(find.text('settings:appearance'), findsNothing);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('settings:appearance'), findsOneWidget);
    });

    testWidgets('底座别处「打开设置的某一页」走新设置页', (tester) async {
      await _size(tester);
      final controller =
          TabController(length: pages.length, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(shell(controller));
      await tester.pumpAndSettle();
      expect(
          MoSettingsRouter.open(UnifiedSettingEntryIds.remoteAccess), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('settings:remote_access'), findsOneWidget);

      // 「去媒体库」：就算外框本来停在媒体库，设置页也要让开。
      controller.index = appPageIndexById(pages, AppPageIds.mediaLibrary);
      await tester.pumpAndSettle();
      expect(MoSettingsRouter.open(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('settings:remote_access'), findsOneWidget);
      expect(MoSettingsRouter.leaveTo(AppPageIds.mediaLibrary), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('settings:remote_access'), findsNothing);
      // 媒体库是摩多自己的页面。
      expect(find.byType(MoLibraryPage), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(MoSettingsRouter.open(), isFalse);
      expect(MoSettingsRouter.leaveTo(AppPageIds.home), isFalse);
    });
  });
}

class _FixedDanmakuSource implements MoDanmakuSource {
  const _FixedDanmakuSource(this.result);
  final MoDanmakuFetch result;
  @override
  Future<MoDanmakuFetch> fetch(MoDanmakuQuery query, {bool Function()? wanted}) async => result;
}

class _FakeFilter extends ChangeNotifier implements MoDanmakuFilterSwitch {
  bool value = true;
  @override
  bool get enabled => value;
  @override
  Future<void> setEnabled(bool v) async {
    value = v;
    notifyListeners();
  }
}
