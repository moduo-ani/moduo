import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_playback_stats.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';
import 'package:nipaplay/moduo/shell/mo_frame_probe.dart';
import 'package:nipaplay/moduo/shell/mo_mini_player.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 一帧：vsync 在 [at] 微秒，构建 [build] 毫秒、光栅 [raster] 毫秒。
FrameTiming frame(int at, double build, double raster) {
  final b = (build * 1000).round();
  final r = (raster * 1000).round();
  return FrameTiming(
    vsyncStart: at,
    buildStart: at,
    buildFinish: at + b,
    rasterStart: at + b,
    rasterFinish: at + b + r,
    rasterFinishWallTime: at + b + r,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mo-stats-');
    MoPlaybackStats.logDirOverride = dir.path;
    MoPlaybackStats.displayInfoOverride = () async => <Object?, Object?>{'hz': 240, 'width': 2560, 'height': 1440, 'primary': true, 'dwmHz': 240.0};
  });
  tearDown(() {
    MoPlaybackStats.debugReset();
    MoPlaybackStats.logDirOverride = null;
    MoPlaybackStats.displayInfoOverride = null;
    dir.deleteSync(recursive: true);
  });

  test('I 键默认是播放统计，快捷键页列出来', () {
    expect(moDefaultShortcuts['toggle_playback_stats'], 'I');
    expect(moDefaultShortcuts.values.where((k) => k == 'I'), hasLength(1));
    final rows = [for (final (_, rs) in moShortcutGroups()) ...rs];
    expect(rows.any((r) => r.actions.contains('toggle_playback_stats')), isTrue);
    expect(moShortcutActionName('toggle_playback_stats'), '播放统计');
  });

  test('出帧按刷新周期分档，超过一个周期的帧按界面和光栅分开数', () {
    const p = 1000 / 240; // 4.17 毫秒
    final frames = [
      frame(0, 1, 2),
      frame(4167, 1, 5), // 隔 1 个周期，光栅超
      frame(12500, 6, 1), // 隔 2 个周期，构建超
      frame(25000, 0, 1), // 隔 3 个周期，只合成
      frame(50000, 1, 1), // 隔 6 个周期 → 4+
    ];
    final lines = MoPlaybackStats.summarizeFrames(frames, periodMs: p, seconds: 1);
    expect(lines[0], '出帧 5/秒 间隔(刷新周期) 1:1 2:1 3:1 4+:1 只合成 1');
    expect(lines[1], '界面 >4.2ms 1 最长 6.0  光栅 >4.2ms 1 最长 5.0');
  });

  test('打开时写开头、采样后显示文字；关掉后不再写', () async {
    expect(MoPlaybackStats.visible, isFalse);
    MoPlaybackStats.log('没开时不写');
    MoPlaybackStats.toggle();
    expect(MoPlaybackStats.visible, isTrue);
    expect(MoPlaybackStats.text.value, isNotNull);
    await MoPlaybackStats.debugTick();
    final shown = MoPlaybackStats.text.value!;
    expect(shown, contains('没有视频'));
    expect(shown, contains('屏幕 240Hz 2560×1440 主屏 合成 240.0Hz'));
    expect(MoPlaybackStats.periodMs, closeTo(4.17, 0.01));
    MoPlaybackStats.log('[MoFrameProbe] 收起：测试');
    MoPlaybackStats.toggle();
    expect(MoPlaybackStats.text.value, isNull);
    MoPlaybackStats.log('关了以后不写');
    await MoPlaybackStats.debugFlush();
    final lines = File('${dir.path}${Platform.pathSeparator}playback-diag.log').readAsLinesSync();
    expect(lines, hasLength(3));
    expect(lines[0], contains('==== 统计打开'));
    expect(lines[1], endsWith('[MoFrameProbe] 收起：测试'));
    expect(lines[2], endsWith('统计关闭'));
    // 没有视频时不写采样行，日志里也不会有路径。
    expect(lines.join('\n'), isNot(contains(dir.path)));
  });

  test('视频帧上屏：每秒画完、取到几帧，没上屏几帧，间隔按刷新周期分档', () {
    final line = MoPlaybackStats.summarizeVideoFrames(<Object?, Object?>{
      'rendered': 120,
      'newComposites': 118,
      'allComposites': 120,
      'skipped': 2,
      'latencyMs': <Object?>[2.0, 4.0, 9.0],
      'intervalMs': <Object?>[16.6, 16.7, 25.0, 16.8],
    }, periodMs: 1000 / 240, seconds: 2);
    expect(line, '上屏 画完 60/秒 取到新帧 59/秒 没上屏 2 合成取纹理 60/秒 延迟 平均 5.0 最长 9.0 间隔(刷新周期) 4:3 6:1');
  });

  test('收起展开的逐帧记录：按刷新周期数，带点下去到第一帧画完', () {
    final frames = [
      frame(10000, 2, 3), // 切换的那一帧，画完在 15000
      frame(14167, 1, 6), // 遮罩第一次动，画完在 21167
      frame(22500, 1, 2), // 隔了两个周期
    ];
    final line = MoFrameProbe.summarize('收起', frames,
        startMicros: 10000, endMicros: 30000, periodMs: 1000 / 240, clickMicros: 2000, firstMoveMicros: 14167);
    expect(line, contains('点下去到第一帧画完 13.0 毫秒、到遮罩第一次动的那一帧画完 19.2 毫秒；前几帧 vsync/构建开始/构建完/光栅开始/光栅完：8.0/8.0/10.0/10.0/13.0 12.2/12.2/13.2/13.2/19.2 20.5/20.5/21.5/21.5/23.5；点下去前的帧 vsync/构建完/光栅开始/光栅完：没有；'));
    expect(line, contains('刷新周期 4.2 毫秒：超过一个周期 1 帧、隔了两个周期以上 1 处；'));
    expect(line, contains('最长一帧 6.0 毫秒（第 2 帧'));
  });

  testWidgets('面板只在有文字时出现', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: MoPlaybackStatsView(),
    ));
    expect(find.byKey(const ValueKey('mo-playback-stats')), findsNothing);
    MoPlaybackStats.text.value = '视频 hevc\n出帧 240/秒';
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-playback-stats')), findsOneWidget);
    expect(find.text('视频 hevc\n出帧 240/秒'), findsOneWidget);
    MoPlaybackStats.text.value = null;
    await tester.pump();
    expect(find.byKey(const ValueKey('mo-playback-stats')), findsNothing);
  });

  testWidgets('收起的预热：等一会儿、没有视频在播时画 5 帧（看不见），之后变空；每次启动只做一次', (tester) async {
    MoMiniWarmup.enabled = true;
    MoMiniWarmup.done = false;
    addTearDown(() {
      MoMiniWarmup.enabled = false;
      MoMiniWarmup.done = false;
    });
    var playing = true;
    Widget app() => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Stack(children: [
            Positioned.fill(
              child: MoMiniWarmup(
                circle: () => const Rect.fromLTWH(700, 500, 76, 76),
                busy: () => playing,
                delay: const Duration(milliseconds: 100),
              ),
            ),
          ]),
        );
    await tester.pumpWidget(app());
    final warm = find.byKey(const ValueKey('mo-mini-warmup'));
    expect(warm, findsNothing, reason: '先等一会儿');
    await tester.pump(const Duration(milliseconds: 120));
    expect(warm, findsNothing, reason: '有视频在播时不做');
    playing = false;
    await tester.pump(const Duration(seconds: 1));
    // 先在内存里生成一张小图（真的异步，假时钟里等不到）。
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(warm, findsOneWidget);
    expect(tester.widget<Opacity>(warm).opacity, lessThan(0.05), reason: '几乎看不见');
    expect(find.byKey(const ValueKey('mo-mini-player-blur')), findsOneWidget, reason: '小窗的模糊也画一遍');
    for (var i = 0; i < MoMiniWarmup.steps.length; i++) {
      await tester.pump(const Duration(milliseconds: 4));
    }
    expect(warm, findsNothing);
    expect(MoMiniWarmup.done, isTrue);
    // 再挂一次（再进播放层）：不再画。
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 200));
    expect(warm, findsNothing);
  });

  testWidgets('收起的预热：视频画面第一次出来时用真的画面画一轮（在播也做），每次启动只做一次', (tester) async {
    MoMiniWarmup.enabled = true;
    MoMiniWarmup.done = false;
    MoMiniWarmup.liveDone = false;
    addTearDown(() {
      MoMiniWarmup.enabled = false;
      MoMiniWarmup.done = false;
      MoMiniWarmup.liveDone = false;
    });
    final texture = ValueNotifier<int?>(null);
    var started = 0;
    Widget app() => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Stack(children: [
            Positioned.fill(
              child: MoMiniWarmup(
                circle: () => const Rect.fromLTWH(700, 500, 76, 76),
                busy: () => true,
                delay: const Duration(milliseconds: 100),
                frame: (_) => const ColoredBox(key: ValueKey('fake-video'), color: Colors.white),
                texture: texture,
                onStart: () => started++,
              ),
            ),
          ]),
        );
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 200));
    final warm = find.byKey(const ValueKey('mo-mini-warmup'));
    expect(warm, findsNothing, reason: '没有画面、又在播：不做');
    texture.value = 3;
    await tester.pump();
    expect(warm, findsOneWidget);
    expect(find.byKey(const ValueKey('fake-video')), findsNWidgets(2), reason: '遮罩里和小窗里都画真的画面');
    for (var i = 0; i < MoMiniWarmup.steps.length; i++) {
      await tester.pump(const Duration(milliseconds: 4));
    }
    await tester.pump();
    expect(warm, findsNothing);
    expect(MoMiniWarmup.liveDone, isTrue);
    expect(MoMiniWarmup.done, isTrue);
    expect(started, 1, reason: '外框在这时把收起后的样子在播放层底下画一次');
    texture.value = 4;
    await tester.pump();
    expect(warm, findsNothing, reason: '换了视频不再做');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('收起的预热：原生视频输出时两种预热都不做（画在外框底下会透出来盖住视频）', (tester) async {
    MoMiniWarmup.enabled = true;
    MoMiniWarmup.done = false;
    MoMiniWarmup.liveDone = false;
    addTearDown(() {
      MoMiniWarmup.enabled = false;
      MoMiniWarmup.done = false;
      MoMiniWarmup.liveDone = false;
    });
    final texture = ValueNotifier<int?>(null);
    var started = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Stack(children: [
        Positioned.fill(
          child: MoMiniWarmup(
            circle: () => const Rect.fromLTWH(700, 500, 76, 76),
            busy: () => false,
            delay: const Duration(milliseconds: 100),
            frame: (_) => const ColoredBox(key: ValueKey('fake-video'), color: Colors.white),
            texture: texture,
            onStart: () => started++,
            skip: () => true,
          ),
        ),
      ]),
    ));
    texture.value = 3;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('mo-mini-warmup')), findsNothing);
    expect(started, 0);
    expect(MoMiniWarmup.done, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('mpv owning playback: the stats as one ASS block for the OSD (top left; braces and backslashes neutralised)', () {
    final t = MoPlaybackStats.assText(['视频 h264 {x}', r'路径 a\b']);
    expect(t.startsWith(r'{\an7'), isTrue);
    expect(t.contains(r'\N'), isTrue);
    expect(t.contains('{x}'), isFalse);
    expect(t.contains('(x)'), isTrue);
    expect(t.contains('a/b'), isTrue);
  });

  test('raw mpv values in the stats read Chinese (yes / no, the sync mode); decoder names stay', () {
    expect(MoPlaybackStats.cnValue('yes'), '是');
    expect(MoPlaybackStats.cnValue('no'), '否');
    expect(MoPlaybackStats.cnValue('"audio"'), '音频');
    expect(MoPlaybackStats.cnValue('display-resample'), '显示·重采样');
    expect(MoPlaybackStats.cnValue('d3d11va'), 'd3d11va');
    expect(MoPlaybackStats.cnValue(null), '-');
  });
}
