import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/home/mo_home_text.dart';
import 'package:nipaplay/moduo/platform/mo_l10n.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/player/mo_next_episode_prompt.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_opening_view.dart';
import 'package:nipaplay/moduo/remote/mo_path_guard.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_dialog.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_gate.dart';
import 'package:nipaplay/moduo/remote/mo_web_proxy_policy.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/moduo/shell/mo_shell.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/services/web_ui_proxy_api.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/hotkey_service.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shelf/shelf.dart';

String _name(Symbol s) {
  final raw = s.toString();
  return raw.substring(8, raw.length - 2);
}

/// 播放状态替身：只用到类本身的公开 getter（status、hasVideo、error…）。
class _FakeVideoState extends ChangeNotifier implements VideoPlayerState {
  final Map<String, Object?> values = <String, Object?>{
    'status': PlayerStatus.loading,
    'hasVideo': false,
    'error': null,
    'statusMessages': <String>['正在初始化播放器...'],
    'currentVideoPath': r'D:\Anime\[Group] Show - 03 [1080p].mkv',
  };

  void set(String key, Object? value) {
    values[key] = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = _name(invocation.memberName);
    if (invocation.isGetter && values.containsKey(name)) return values[name];
    return super.noSuchMethod(invocation);
  }
}

/// 播放层模型替身（下一集提前提示用）。
class _FakeModel extends ChangeNotifier implements MoPlayerModel {
  final ValueNotifier<double> time = ValueNotifier<double>(0);
  Duration durationValue = const Duration(minutes: 24);
  List<SkipSegment> segments = <SkipSegment>[];
  PlaybackEndAction endAction = PlaybackEndAction.autoNext;
  bool hasNext = true;
  String? path = r'D:\Anime\Show - 03.mkv';
  MoNextEpisodePreview? next = const MoNextEpisodePreview(
    path: r'D:\Anime\Show - 04.mkv',
  );
  int nextCalls = 0;
  int peeks = 0;

  @override
  ValueListenable<double> get playbackTimeMs => time;
  @override
  Duration get duration => durationValue;
  @override
  Iterable<SkipSegment> get moSkipSegments => segments;
  @override
  PlaybackEndAction get playbackEndAction => endAction;
  @override
  bool get canPlayNextEpisode => hasNext;
  @override
  bool get hasVideo => true;
  @override
  String? get currentVideoPath => path;
  @override
  Future<MoNextEpisodePreview?> moPeekNextEpisode() async {
    peeks++;
    return next;
  }

  @override
  Future<void> playNextEpisode() async {
    nextCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? AppTheme.darkTheme(),
      home: Scaffold(body: child),
    );

void main() {
  // ======================================================================
  // A1 打开视频时的播放层
  // ======================================================================
  group('A1 正在打开', () {
    test('取消以后，解析完远程路径的那一次不算当前的（不再加载）', () {
      final opening = MoPlayerOpening();
      opening.begin(PlayableItem(videoPath: 'http://127.0.0.1:18080/dav/A - 01.mkv'));
      final first = opening.serial;
      expect(opening.isCurrent(first), isTrue);
      opening.clear();                                   // 点了取消
      expect(opening.isCurrent(first), isFalse);
      opening.begin(PlayableItem(videoPath: 'http://127.0.0.1:18080/dav/A - 02.mkv'));
      expect(opening.isCurrent(first), isFalse);         // 又开了别的：旧的那次也不算
      expect(opening.isCurrent(opening.serial), isTrue);
    });

    test('什么时候盖「正在打开」/「打不开」', () {
      MoOpeningPhase phase(PlayerStatus status,
              {bool hasVideo = false,
              bool pending = false,
              bool failed = false,
              bool hasPath = false,
              Duration elapsed = Duration.zero}) =>
          moOpeningPhase(
            status: status,
            hasVideo: hasVideo,
            pending: pending,
            pendingFailed: failed,
            hasPath: hasPath,
            elapsed: elapsed,
          );
      expect(phase(PlayerStatus.loading), MoOpeningPhase.opening);
      expect(phase(PlayerStatus.recognizing), MoOpeningPhase.opening);
      // 交给播放器之前（还是 idle）也算正在打开。
      expect(phase(PlayerStatus.idle, pending: true), MoOpeningPhase.opening);
      expect(phase(PlayerStatus.idle), MoOpeningPhase.none);
      // 正在播上一个视频、新的还没开始加载：也是正在打开。
      expect(phase(PlayerStatus.playing, pending: true), MoOpeningPhase.opening);
      expect(phase(PlayerStatus.playing, hasVideo: true, pending: true),
          MoOpeningPhase.none);
      expect(phase(PlayerStatus.error, pending: true), MoOpeningPhase.failed);
      expect(phase(PlayerStatus.error, hasPath: true), MoOpeningPhase.failed);
      expect(phase(PlayerStatus.error), MoOpeningPhase.none);
      expect(phase(PlayerStatus.idle, pending: true, failed: true),
          MoOpeningPhase.failed);
      expect(
          phase(PlayerStatus.idle,
              pending: true, elapsed: moOpeningStallTimeout),
          MoOpeningPhase.failed);
    });

    test('等什么、为什么打不开的说法', () {
      // 识别不挡播放，不再出「还在识别」。
      expect(
          moOpeningWaitHint(
              statusMessages: const ['正在识别视频...'], path: r'D:\a.mkv'),
          '正在读取视频文件');
      expect(
          moOpeningWaitHint(
              statusMessages: const ['正在初始化播放器...'],
              path: 'webdav://家里/番剧/a.mkv'),
          contains('远程来源'));
      expect(
          moOpeningWaitHint(
              statusMessages: const ['正在初始化播放器...'], path: r'D:\a.mkv'),
          '正在读取视频文件');
      // 底座的「null」不出现。
      expect(
          moOpeningErrorText(
              failure: null,
              playerError: '初始化 null',
              statusMessages: const [],
              path: r'D:\a.mkv'),
          isNot(contains('null')));
      expect(
          moOpeningErrorText(
              failure: null,
              playerError: null,
              statusMessages: const ['正在初始化播放器...', '找不到文件或无法访问: a.mkv'],
              path: r'D:\a.mkv'),
          '找不到文件或无法访问: a.mkv');
      expect(
          moOpeningErrorText(
              failure: 'Exception: 连不上服务器',
              playerError: null,
              statusMessages: const [],
              path: r'D:\a.mkv'),
          '连不上服务器');
      // 播放器的英文原话不上界面
      expect(
          moOpeningErrorText(
              failure: null,
              playerError: '播放器打开媒体失败: Failed to recognize file format.',
              statusMessages: const [],
              path: r'D:\a.mkv'),
          '无法识别文件格式');
      expect(
          moOpeningErrorText(
              failure: null,
              playerError: 'Some unexpected libmpv error',
              statusMessages: const [],
              path: r'D:\a.mkv'),
          '无法打开这个视频');
    });

    test('名字按显示名写，不带扩展名', () {
      expect(moOpeningDisplayName(r'D:\Anime\[Group] Show - 03 [1080p].mkv'),
          'Show 第 3 集');
      expect(moOpeningDisplayName('https://example.com/v/Show%20-%2007.mkv?x=1'),
          isNot(contains('.mkv')));
      expect(moOpeningDisplayName(null), '');
    });

    testWidgets('转圈、文件名；超过 10 秒加等什么和取消；出错给重试和返回',
        (tester) async {
      final vs = _FakeVideoState();
      final opening = MoPlayerOpening();
      opening.begin(
        PlayableItem(videoPath: r'D:\Anime\[Group] Show - 03 [1080p].mkv'),
        now: DateTime.now(),
      );
      var cancels = 0;
      var retries = 0;
      await tester.pumpWidget(_app(ChangeNotifierProvider<VideoPlayerState>.value(
        value: vs,
        child: MoPlayerOpeningView(
          opening: opening,
          onCancel: () => cancels++,
          onRetry: () => retries++,
        ),
      )));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('正在打开 Show 第 3 集'), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-player-opening-cancel')), findsNothing);

      opening.begin(
        PlayableItem(videoPath: r'D:\Anime\[Group] Show - 03 [1080p].mkv'),
        now: DateTime.now().subtract(const Duration(seconds: 11)),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('正在读取视频文件'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-player-opening-cancel')));
      expect(cancels, 1);

      vs.set('status', PlayerStatus.error);
      vs.set('error', '播放器打开媒体失败: 不支持的格式');
      await tester.pump();
      expect(find.byKey(const ValueKey('mo-player-open-failed')), findsOneWidget);
      // 「播放器打开媒体失败:」这个前缀不上界面，只写原因
      expect(find.text('不支持的格式'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mo-player-open-retry')));
      await tester.tap(find.byKey(const ValueKey('mo-player-open-back')));
      expect(retries, 1);
      expect(cancels, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    test('打开另一个视频进播放层时，不先恢复离开时暂停的旧视频', () {
      bool resume({String? opening, String? current = 'a.mkv'}) =>
          moShouldResumeOnEnter(
            pausedByLeaving: true,
            leftPath: 'a.mkv',
            currentPath: current,
            openingPath: opening,
            hasVideo: true,
            status: PlayerStatus.paused,
          );
      expect(resume(), isTrue, reason: '回到同一个视频：继续播');
      expect(resume(opening: 'b.mkv'), isFalse);
      expect(resume(opening: 'a.mkv'), isFalse);
      expect(resume(current: 'b.mkv'), isFalse);
      expect(
          moShouldResumeOnEnter(
            pausedByLeaving: false,
            leftPath: 'a.mkv',
            currentPath: 'a.mkv',
            openingPath: null,
            hasVideo: true,
            status: PlayerStatus.paused,
          ),
          isFalse,
          reason: '用户自己暂停的，回来还是暂停');
    });
  });

  // ======================================================================
  // A2 下一集提前提示
  // ======================================================================
  group('A2 下一集提前提示', () {
    SkipSegment ending(double start, double end) => SkipSegment(
          kind: SkipSegmentKind.ending,
          source: SkipSegmentSource.values.first,
          startSeconds: start,
          endSeconds: end,
          evidenceCount: 3,
        );

    test('出卡的时间（只在视频结束时切）', () {
      const d = Duration(minutes: 24);
      const lead = Duration(minutes: 23, seconds: 45);
      // 没有片尾：剩 15 秒出卡就倒计时。
      expect(moNextPromptWindow(duration: d), const MoNextPromptWindow(lead, lead, d));
      // 片尾一直到结束（离结束不到 5 秒）：片尾开始就倒计时到结束。
      expect(moNextPromptWindow(duration: d, segments: [ending(1350, 1438)]),
          const MoNextPromptWindow(Duration(seconds: 1350), Duration(seconds: 1350), d));
      // 片尾后面还有内容：片尾开始出卡不倒计时，剩 15 秒才倒计时，到结束才切。
      expect(moNextPromptWindow(duration: d, segments: [ending(1290, 1380)]),
          const MoNextPromptWindow(Duration(seconds: 1290), lead, d));
      // 片尾超出时长时截到时长；太短的片尾不算。
      expect(moNextPromptWindow(duration: d, segments: [ending(1400, 1500)])!.end, d);
      expect(moNextPromptWindow(duration: d, segments: [ending(1430, 1432)]),
          const MoNextPromptWindow(lead, lead, d));
      expect(moNextPromptWindow(duration: const Duration(seconds: 40)), isNull);
    });

    test('片尾后面还有内容：先出不倒计时的卡，片尾结束不切', () async {
      final vs = _FakeModel()..segments = [ending(1290, 1380)];
      final prompt = MoNextEpisodePrompt();
      vs.time.value = const Duration(seconds: 1300).inMilliseconds.toDouble();
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isTrue);
      expect(prompt.counting, isFalse);
      // 片尾结束、后面的内容在播：不切。
      vs.time.value = const Duration(seconds: 1390).inMilliseconds.toDouble();
      prompt.tick(vs);
      expect(vs.nextCalls, 0);
      expect(prompt.counting, isFalse);
      // 剩 15 秒变倒计时，到结束才切。
      vs.time.value = const Duration(seconds: 1430).inMilliseconds.toDouble();
      prompt.tick(vs);
      expect(prompt.counting, isTrue);
      expect(prompt.remainingSeconds, 10);
      vs.time.value = const Duration(minutes: 24).inMilliseconds - 100;
      prompt.tick(vs);
      expect(vs.nextCalls, 1);
    });

    test('进时间段出卡、倒计时、到点切下一集', () async {
      final vs = _FakeModel();
      final prompt = MoNextEpisodePrompt();
      vs.time.value = const Duration(minutes: 20).inMilliseconds.toDouble();
      prompt.tick(vs);
      expect(prompt.visible, isFalse);
      expect(vs.peeks, 0);

      vs.time.value = const Duration(minutes: 23, seconds: 50).inMilliseconds.toDouble();
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isTrue);
      expect(prompt.counting, isTrue);
      expect(prompt.preview!.path, r'D:\Anime\Show - 04.mkv');
      expect(prompt.remainingSeconds, 10);
      expect(prompt.totalSeconds, 15);

      vs.time.value = const Duration(minutes: 24).inMilliseconds - 100;
      prompt.tick(vs);
      expect(vs.nextCalls, 1);
      prompt.tick(vs);
      expect(vs.nextCalls, 1, reason: '同一集只切一次');
    });

    test('取消后这一集不再出、不切；换一集重新算', () async {
      final vs = _FakeModel();
      final prompt = MoNextEpisodePrompt();
      vs.time.value = const Duration(minutes: 23, seconds: 50).inMilliseconds.toDouble();
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isTrue);
      prompt.cancel();
      expect(prompt.visible, isFalse);
      vs.time.value = const Duration(minutes: 24).inMilliseconds - 100;
      prompt.tick(vs);
      expect(vs.nextCalls, 0);

      vs.path = r'D:\Anime\Show - 04.mkv';
      vs.time.value = const Duration(minutes: 23, seconds: 50).inMilliseconds.toDouble();
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isTrue);
    });

    test('没有下一集、不是自动下一集时不出', () async {
      final vs = _FakeModel()..hasNext = false;
      final prompt = MoNextEpisodePrompt();
      vs.time.value = const Duration(minutes: 23, seconds: 50).inMilliseconds.toDouble();
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isFalse);

      vs.hasNext = true;
      vs.endAction = PlaybackEndAction.pause;
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      expect(prompt.visible, isFalse);

      vs.endAction = PlaybackEndAction.autoNext;
      vs.next = null; // 播放列表里其实没有下一集
      prompt.tick(vs);
      await Future<void>.delayed(Duration.zero);
      prompt.tick(vs);
      expect(prompt.visible, isFalse);
    });
  });

  // ======================================================================
  // A3 全屏的备用键 F
  // ======================================================================
  group('A3 全屏备用键 F', () {
    test('别的动作用了 F 时让位', () {
      expect(HotkeyService.moFullscreenBackupKeyAvailable(moDefaultShortcuts), isTrue);
      final taken = Map<String, String>.of(moDefaultShortcuts)..['toggle_mute'] = 'F';
      expect(HotkeyService.moFullscreenBackupKeyAvailable(taken), isFalse);
      final combo = Map<String, String>.of(moDefaultShortcuts)..['toggle_mute'] = 'Ctrl+F';
      expect(HotkeyService.moFullscreenBackupKeyAvailable(combo), isTrue);
    });

    testWidgets('快捷键页的全屏一行多一个不能改的 F', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = _MemoryShortcuts();
      await tester.pumpWidget(_app(MoShortcutsPage(store: store)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-shortcut-fullscreen-backup')), findsOneWidget);
      await store.set('toggle_mute', 'F');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-shortcut-fullscreen-backup')), findsNothing);
    });
  });

  // ======================================================================
  // A4 播放层和首页的文案跟着界面语言走
  // ======================================================================
  group('A4 多语言', () {
    tearDown(() {
      MoL10n.current = lookupAppLocalizations(const Locale('zh'));
    });

    test('简体、繁体、英文', () {
      expect(MoPlayerText.pin, '窗口置顶');
      expect(MoHomeText.resume, '继续观看');
      expect(MoHomeText.today(DateTime(2026, 11, 12)), '11 月 12 日 周四');

      MoL10n.current = lookupAppLocalizations(
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'));
      expect(MoPlayerText.pin, '視窗置頂');
      expect(MoPlayerText.fullscreen, '全螢幕');
      expect(MoPlayerText.nextIn('9'), '下一集 · 9 秒後播放');
      expect(MoHomeText.videoCount(3), '3 部影片');
      expect(MoHomeText.today(DateTime(2026, 11, 12)), '11 月 12 日 週四');

      MoL10n.current = lookupAppLocalizations(const Locale('en'));
      expect(MoPlayerText.back, 'Back');
      expect(MoPlayerText.opening, 'Opening');
      expect(MoHomeText.remaining(const Duration(minutes: 23)), '23 min left');
      expect(MoHomeText.day(DateTime(2026, 11, 8), DateTime(2026, 11, 12)), '11/8');
      expect(MoHomeText.today(DateTime(2026, 11, 12)), 'Thu, 11/12');
    });
  });

  // ======================================================================
  // B 收窄访问令牌的权限
  // ======================================================================
  group('B web_proxy 只转发到摩多自己会访问的域名', () {
    test('允许的', () {
      expect(MoWebProxyPolicy.allows(Uri.parse('https://api.bgm.tv/v0/subjects/1')), isTrue);
      expect(MoWebProxyPolicy.allows(Uri.parse('https://lain.bgm.tv/pic/cover/l/a.jpg')), isTrue);
      expect(MoWebProxyPolicy.allows(Uri.parse('https://bgm.tv/subject/1')), isTrue);
      expect(
          MoWebProxyPolicy.allows(Uri.parse('http://192.168.1.30:3000/v0/me'),
              extraOrigins: {'http://192.168.1.30:3000'}),
          isTrue);
      expect(
          MoWebProxyPolicy.allows(Uri.parse('https://api.dandanplay.net/api/v2/x'),
              gatewayEnabled: true),
          isTrue);
    });

    test('拒绝的', () {
      for (final url in [
        'http://192.168.1.20:5005/',
        'http://127.0.0.1:33222/dav/',
        'http://localhost:33221/',
        'https://example.com/',
        'ftp://api.bgm.tv/',
        'http://api.bgm.tv/v0/x', // Bangumi 只认 https
        'file:///C:/Windows/win.ini',
      ]) {
        expect(MoWebProxyPolicy.allows(Uri.parse(url)), isFalse, reason: url);
      }
      // 网关没开时弹弹play 也不行；自定义服务器换了端口不行。
      expect(MoWebProxyPolicy.allows(Uri.parse('https://api.dandanplay.net/api/v2/x')), isFalse);
      expect(
          MoWebProxyPolicy.allows(Uri.parse('http://192.168.1.30:3001/'),
              extraOrigins: {'http://192.168.1.30:3000'}),
          isFalse);
    });

    test('绕过尝试', () {
      for (final url in [
        'https://api.bgm.tv@example.com/', // 用户名伪装
        'https://user:pass@api.bgm.tv/', // 带账号
        'https://evil-bgm.tv/', // 后缀相似
        'https://bgm.tv.example.com/', // 前缀相似
        'https://API.BGM.TV.example.com/',
      ]) {
        expect(MoWebProxyPolicy.allows(Uri.parse(url)), isFalse, reason: url);
      }
      expect(MoWebProxyPolicy.allows(Uri.parse('https://API.BGM.TV/v0/x')), isTrue);
    });

    test('转发时不带访问令牌，也不把上游的 Cookie 转回来；拒绝的根本不发出去',
        () async {
      final sent = <http.BaseRequest>[];
      final client = MockClient((request) async {
        sent.add(request);
        return http.Response('ok', 200, headers: {
          'content-type': 'text/plain',
          'set-cookie': 'evil=1',
        });
      });
      final api = WebUiProxyApi(
        client: client,
        allows: (uri) async => MoWebProxyPolicy.allows(uri),
      );
      final allowed = await api.handle(Request(
        'GET',
        Uri.parse(
            'http://127.0.0.1:1280/api/web_proxy?url=${Uri.encodeComponent('https://api.bgm.tv/v0/me')}'),
        headers: {
          'authorization': 'Bearer secret-token',
          'cookie': 'moduo_access=secret-token',
          'accept': 'application/json',
        },
      ));
      expect(allowed.statusCode, 200);
      expect(sent, hasLength(1));
      final headers = sent.single.headers.map((k, v) => MapEntry(k.toLowerCase(), v));
      expect(headers.containsKey('authorization'), isFalse);
      expect(headers.containsKey('cookie'), isFalse);
      expect(headers['accept'], 'application/json');
      expect(allowed.headers.keys.map((k) => k.toLowerCase()), isNot(contains('set-cookie')));

      final denied = await api.handle(Request(
        'GET',
        Uri.parse(
            'http://127.0.0.1:1280/api/web_proxy?url=${Uri.encodeComponent('http://127.0.0.1:33222/dav/')}'),
      ));
      expect(denied.statusCode, 403);
      expect(sent, hasLength(1));
    });
  });

  group('B 本机路径限制在库根和缓存目录', () {
    late Directory temp;
    late String root;
    late String outside;
    setUp(() {
      temp = Directory.systemTemp.createTempSync('moduo_path_guard_');
      root = p.join(temp.path, 'library');
      outside = p.join(temp.path, 'library2');
      Directory(p.join(root, 'Show')).createSync(recursive: true);
      Directory(outside).createSync(recursive: true);
      File(p.join(root, 'Show', 'cover.png')).writeAsBytesSync([1]);
      File(p.join(outside, 'secret.png')).writeAsBytesSync([1]);
    });
    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('允许的', () async {
      final guard = MoPathGuard();
      expect(await guard.allows(p.join(root, 'Show', 'cover.png'), [root]), isTrue);
      expect(await guard.allows(root, [root]), isTrue);
    });

    test('拒绝的', () async {
      final guard = MoPathGuard();
      // 名字以库根开头的兄弟目录不算在里面。
      expect(await guard.allows(p.join(outside, 'secret.png'), [root]), isFalse);
      expect(await guard.allows(p.join(root, 'nope.png'), [root]), isFalse, reason: '不存在');
      expect(await guard.allows('Show/cover.png', [root]), isFalse, reason: '相对路径');
      expect(await guard.allows(p.join(root, 'Show', 'cover.png'), const []), isFalse);
    });

    test('绕过尝试：.. 和链接', () async {
      final guard = MoPathGuard();
      expect(
          await guard.allows(
              p.join(root, 'Show', '..', '..', 'library2', 'secret.png'), [root]),
          isFalse);
      expect(guard.isWithinAny('$root${p.separator}..${p.separator}x.png', [root]), isFalse);
      expect(guard.isWithinAny('${p.join(root, 'a.png')}\u0000.png', [root]), isFalse);
      // 库根里的目录链接（Windows 上是目录联接，不要管理员权限）指向外面。
      final link = Link(p.join(root, 'escape'));
      try {
        link.createSync(outside);
      } catch (e) {
        markTestSkipped('这台机器建不了目录链接: $e');
        return;
      }
      expect(await guard.allows(p.join(root, 'escape', 'secret.png'), [root]), isFalse);
    });
  });

  group('B 确认框', () {
    MoPendingRemoteAction act(MoRemoteActionKind kind, String subject,
            {String? service, String? account}) =>
        MoPendingRemoteAction(
          id: 'p1',
          kind: kind,
          subject: subject,
          service: service,
          account: account,
          from: '192.168.1.20',
          createdAt: DateTime(2026),
          apply: () async => Response.ok(''),
        );

    test('整个盘、用户文件夹加黄字提醒', () {
      expect(moRemoteFolderWarning(r'C:\'), '这是整个 C 盘，其中所有文件都能被看到');
      expect(moRemoteFolderWarning('d:'), contains('D 盘'));
      expect(moRemoteFolderWarning(r'C:\Users\me', userHome: r'C:\Users\me'),
          contains('用户文件夹'));
      expect(moRemoteFolderWarning(r'D:\Anime', userHome: r'C:\Users\me'), isNull);
      expect(moRemoteConfirmText(act(MoRemoteActionKind.folder, r'C:\')).warning,
          isNotNull);
    });

    test('四种文案', () {
      final webdav = moRemoteConfirmText(act(
          MoRemoteActionKind.webdav, 'http://192.168.1.5/dav',
          service: '客厅 NAS'));
      expect(webdav.title, '允许添加 WebDAV 连接？');
      expect(webdav.body, contains('「客厅 NAS」（http://192.168.1.5/dav）'));
      expect(webdav.body, contains('其中的视频会出现在媒体库'));
      final login = moRemoteConfirmText(act(
          MoRemoteActionKind.mediaServer, 'http://192.168.1.6:8096',
          service: 'jellyfin', account: 'xx'));
      expect(login.title, '允许用这个账号登录 Jellyfin？');
      expect(login.body, contains('用账号「xx」登录 Jellyfin（http://192.168.1.6:8096）'));
      expect(login.body, contains('原有的 Jellyfin 连接会被替换'));
    });

    testWidgets('拒绝和允许一样重，焦点在拒绝；Enter 不会允许', (tester) async {
      bool? result;
      await tester.pumpWidget(_app(Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async {
              result = await showDialog<bool>(
                context: context,
                builder: (_) => MoRemoteConfirmDialog(
                    action: act(MoRemoteActionKind.folder, r'C:\')),
              );
            },
            child: const Text('open'),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-remote-confirm-warning')), findsOneWidget);
      final reject = tester.widget<MoButton>(find.byKey(const ValueKey('mo-remote-confirm-reject')));
      final allow = tester.widget<MoButton>(find.byKey(const ValueKey('mo-remote-confirm-allow')));
      expect(reject.kind, MoButtonKind.secondary);
      expect(allow.kind, MoButtonKind.secondary);
      expect(reject.autofocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(result, isFalse, reason: 'Enter 落在「拒绝」上');
    });
  });

  group('B 扩大访问面的写操作要在本机确认', () {
    test('哪些请求要确认', () {
      expect(MoRemoteConfirmGate.gatedKind('POST', 'media/local/manage/folders'),
          MoRemoteActionKind.folder);
      expect(MoRemoteConfirmGate.gatedKind('POST', '/api/media/local/manage/folders/'),
          MoRemoteActionKind.folder);
      expect(MoRemoteConfirmGate.gatedKind('POST', 'media/local/manage/webdav'),
          MoRemoteActionKind.webdav);
      expect(MoRemoteConfirmGate.gatedKind('POST', 'media/local/manage/smb'),
          MoRemoteActionKind.smb);
      expect(MoRemoteConfirmGate.gatedKind('POST', 'settings/network/jellyfin'),
          MoRemoteActionKind.mediaServer);
      // 读、删不用确认（不扩大访问面）。
      expect(MoRemoteConfirmGate.gatedKind('GET', 'media/local/manage/folders'), isNull);
      expect(MoRemoteConfirmGate.gatedKind('DELETE', 'media/local/manage/folders'), isNull);
      expect(MoRemoteConfirmGate.gatedKind('POST', 'history/progress'), isNull);
    });

    List<int> body(Map<String, dynamic> m) => utf8.encode(json.encode(m));

    test('远程请求只登记成待确认，点允许才执行；拒绝不执行', () async {
      final gate = MoRemoteConfirmGate();
      var applied = 0;
      final response = gate.submit(
        kind: MoRemoteActionKind.folder,
        body: body({'path': r'C:\'}),
        path: 'media/local/manage/folders',
        from: '192.168.1.20',
        apply: () async {
          applied++;
          return Response.ok('done');
        },
      );
      expect(response.statusCode, HttpStatus.accepted);
      final payload = json.decode(await response.readAsString()) as Map;
      expect(payload['pending'], isTrue);
      expect(applied, 0);
      expect(gate.pending.single.subject, r'C:\');

      expect(await gate.approve(gate.pending.single.id), 200);
      expect(applied, 1);
      expect(gate.pending, isEmpty);

      gate.submit(
        kind: MoRemoteActionKind.webdav,
        body: body({'name': 'nas', 'url': 'http://192.168.1.5/dav'}),
        path: 'media/local/manage/webdav',
        from: '192.168.1.20',
        apply: () async {
          applied++;
          return Response.ok('done');
        },
      );
      gate.reject(gate.pending.single.id);
      expect(applied, 1);
      expect(await gate.approve('p999'), HttpStatus.gone);
    });

    test('重复的不叠、太多的拒、过期的作废、内容不全的 400', () async {
      var now = DateTime(2026, 11, 13, 12);
      final gate = MoRemoteConfirmGate(clock: () => now);
      Future<Response> noop() async => Response.ok('');
      for (var i = 0; i < 3; i++) {
        gate.submit(
            kind: MoRemoteActionKind.folder,
            body: body({'path': r'D:\Anime'}),
            path: 'media/local/manage/folders',
            from: '192.168.1.20',
            apply: noop);
      }
      expect(gate.pending, hasLength(1));
      for (var i = 0; i < MoRemoteConfirmGate.maxPending - 1; i++) {
        gate.submit(
            kind: MoRemoteActionKind.folder,
            body: body({'path': 'D:\\Anime$i'}),
            path: 'media/local/manage/folders',
            from: '192.168.1.20',
            apply: noop);
      }
      final full = gate.submit(
          kind: MoRemoteActionKind.folder,
          body: body({'path': r'D:\More'}),
          path: 'media/local/manage/folders',
          from: '192.168.1.20',
          apply: noop);
      expect(full.statusCode, HttpStatus.tooManyRequests);

      now = now.add(MoRemoteConfirmGate.expiry + const Duration(seconds: 1));
      final bad = gate.submit(
          kind: MoRemoteActionKind.folder,
          body: utf8.encode('not json'),
          path: 'media/local/manage/folders',
          from: '192.168.1.20',
          apply: noop);
      expect(bad.statusCode, HttpStatus.badRequest);
      expect(gate.pending, isEmpty, reason: '过期的作废了');
    });

    test('包在路由外面：读照常，写先确认；本机界面点允许后才真的执行', () async {
      final gate = MoRemoteConfirmGate();
      final calls = <String>[];
      FutureOr<Response> inner(Request request) async {
        calls.add('${request.method} ${request.url.path} ${await request.readAsString()}');
        return Response.ok('inner');
      }

      final handler = gate.wrap(inner);
      final get = await handler(Request(
          'GET', Uri.parse('http://127.0.0.1:1280/media/local/manage/folders')));
      expect(get.statusCode, 200);
      final post = await handler(Request(
        'POST',
        Uri.parse('http://127.0.0.1:1280/media/local/manage/folders'),
        body: json.encode({'path': r'C:\'}),
      ));
      expect(post.statusCode, HttpStatus.accepted);
      expect(calls, hasLength(1));

      final asked = <MoPendingRemoteAction>[];
      gate.attachPresenter((action) async {
        asked.add(action);
        return true;
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(asked.single.kind, MoRemoteActionKind.folder);
      expect(calls, hasLength(2));
      expect(calls.last, contains(r'C:\'), reason: '执行时请求体原样重放');
    });

    test('确认框的文案说清楚是谁、要加什么', () {
      final action = MoPendingRemoteAction(
        id: 'p1',
        kind: MoRemoteActionKind.folder,
        subject: r'D:\Anime',
        from: '192.168.1.20',
        createdAt: DateTime(2026),
        apply: () async => Response.ok(''),
      );
      final text = moRemoteConfirmText(action);
      expect(text.warning, isNull);
      expect(text.title, '允许添加媒体库文件夹？');
      expect(text.body, contains('192.168.1.20'));
      expect(text.body, contains(r'D:\Anime'));
    });
  });
}
