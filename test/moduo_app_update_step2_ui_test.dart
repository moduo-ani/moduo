// 自动更新：设置 → 关于摩多「版本」那一行
// 在下载中、校验中、已准备好、选了退出时更新、自动更新关着时有新版本、下载失败、更新失败已换回时的样子；
// 「重启并更新」放片时先确认；更新说明对话框的主按钮跟着状态。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/update/mo_app_update_ui.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_update_apply.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:nipaplay/moduo/update/mo_update_download.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 正在放片（只答 status）。
class _Playing extends ChangeNotifier implements VideoPlayerState {
  @override
  PlayerStatus get status => PlayerStatus.playing;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCheck extends MoUpdateCheck {
  _FakeCheck() : super(urls: const ['http://127.0.0.1/m/manifest.json'], current: () async => ('0.1.0', 1));
  @override
  bool get configured => true;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final manifest = MoUpdateManifest(
      version: '0.2.0', build: 2, publishedAt: DateTime.utc(2026, 12, 6, 12), notes: '说明', downloadPage: 'https://example.com/moduo');

  Future<void> pump(WidgetTester tester, MoAppUpdates u) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: u,
          builder: (context, _) => MoSetCard(children: moAppVersionRows(context, updates: u, version: '0.1.0', platform: 'Windows')),
        ),
      ),
    ));
    await tester.pump();
  }

  MoAppUpdates preset(MoAppUpdatePhase phase) => MoAppUpdates(check: _FakeCheck(), canDownload: () => true)
    ..phase = phase
    ..available = manifest;

  testWidgets('「自动更新」那一行：名字、说明、默认开', (tester) async {
    await pump(tester, MoAppUpdates(check: _FakeCheck(), canDownload: () => true));
    expect(find.text('自动更新'), findsOneWidget);
    expect(find.text('每天检查一次，有新版本就在后台下载，好了再提示，不会自动重启'), findsOneWidget);
  });

  testWidgets('正在下载：「正在下载 0.2.0」、进度条和「3 / 10 MB · 1.5 MB/s」，行尾「更新说明」「取消」', (tester) async {
    final u = preset(MoAppUpdatePhase.downloading)
      ..downloadDone = 3 << 20
      ..downloadTotal = 10 << 20
      ..downloadSpeed = 1.5 * (1 << 20);
    await pump(tester, u);
    expect(find.text('正在下载 0.2.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-progress')), findsOneWidget);
    expect(find.text('3 / 10 MB · 1.5 MB/s'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-notes')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-cancel')), findsOneWidget);
  });

  testWidgets('正在校验：转圈＋「正在校验 0.2.0…」，行尾没有键', (tester) async {
    await pump(tester, preset(MoAppUpdatePhase.verifying));
    expect(find.text('正在校验 0.2.0…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-notes')), findsNothing);
  });

  testWidgets('已准备好、选了退出时更新：文案和行尾', (tester) async {
    final u = preset(MoAppUpdatePhase.ready);
    await pump(tester, u);
    expect(find.text('0.2.0 已准备好，重启后换上，下载器会停几秒'), findsOneWidget);
    expect(find.text('更新说明'), findsOneWidget);
    expect(find.text('退出时更新'), findsOneWidget);
    expect(find.text('重启并更新'), findsOneWidget);
    u
      ..applyOnExit = true
      ..notifyListeners();
    await tester.pump();
    expect(find.text('退出摩多时换上 0.2.0'), findsOneWidget);
    expect(find.text('退出时更新'), findsNothing);
    expect(find.text('重启并更新'), findsOneWidget);
  });

  testWidgets('点「退出时更新」：记住、换文案；没在放片时点「重启并更新」直接走退出流程（不弹确认框）', (tester) async {
    final u = preset(MoAppUpdatePhase.ready);
    var exits = 0;
    u.exitApp = () async => exits++;
    await pump(tester, u);
    await tester.tap(find.byKey(const ValueKey('mo-about-update-on-exit')));
    await tester.pump();
    expect(u.applyOnExit, isTrue);
    expect(find.text('退出摩多时换上 0.2.0'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getInt(MoAppUpdates.applyOnExitKey), 2);
    await tester.tap(find.byKey(const ValueKey('mo-about-update-restart')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-update-restart-confirm')), findsNothing);
    expect(exits, 1);
  });

  testWidgets('正在放片时点「重启并更新」：先确认（宽 400，标题、正文照设计）；「取消」不动，确认了才走退出流程', (tester) async {
    final u = preset(MoAppUpdatePhase.ready);
    var exits = 0;
    u.exitApp = () async => exits++;
    await tester.pumpWidget(ChangeNotifierProvider<VideoPlayerState>.value(
      value: _Playing(),
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: u,
            builder: (context, _) => MoSetCard(children: moAppVersionRows(context, updates: u, version: '0.1.0', platform: 'Windows')),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mo-about-update-restart')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-update-restart-confirm')), findsOneWidget);
    expect(tester.widget<MoDialogFrame>(find.byKey(const ValueKey('mo-update-restart-confirm'))).width, 400);
    expect(find.text('重启并更新？'), findsOneWidget);
    expect(find.text('正在播放的视频会停下，下载器会停几秒。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(exits, 0);
    await tester.tap(find.byKey(const ValueKey('mo-about-update-restart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-update-restart-confirm-ok')));
    await tester.pumpAndSettle();
    expect(exits, 1);
  });

  testWidgets('自动更新关着、查到新版本：「有新版本 0.2.0」，主按钮「下载」不带箭头，点了在摩多里下', (tester) async {
    final u = preset(MoAppUpdatePhase.available);
    await pump(tester, u);
    expect(find.text('有新版本 0.2.0'), findsOneWidget);
    final b = tester.widget<MoButton>(find.byKey(const ValueKey('mo-about-update-download')));
    expect(b.icon, isNull);
    expect(b.kind, MoButtonKind.primary);
  });

  testWidgets('下载失败：连不上（红字、「网络设置」「重试」）；校验没过、磁盘不够、别的（「下载页」「重试」）', (tester) async {
    final u = preset(MoAppUpdatePhase.downloadFailed)
      ..downloadFail = MoUpdateDownloadFail.unreachable
      ..downloadFailHost = 'example.org';
    await pump(tester, u);
    expect(find.text('下载 0.2.0 失败：连不上 example.org'), findsOneWidget);
    expect(find.text('网络设置'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-retry')), findsOneWidget);
    for (final (kind, text) in [
      (MoUpdateDownloadFail.invalid, '下载 0.2.0 失败：文件校验没有通过'),
      (MoUpdateDownloadFail.disk, '下载 0.2.0 失败：磁盘空间不够'),
      (MoUpdateDownloadFail.other, '下载 0.2.0 失败'),
    ]) {
      u
        ..downloadFail = kind
        ..notifyListeners();
      await tester.pump();
      expect(find.text(text), findsOneWidget);
      expect(find.text('网络设置'), findsNothing);
      expect(find.byKey(const ValueKey('mo-about-update-page')), findsOneWidget);
    }
  });

  testWidgets('更新失败、已换回：黄点「更新到 0.2.0 没有成功，已换回 0.1.0」，行尾「下载页」「重试」', (tester) async {
    final u = preset(MoAppUpdatePhase.applyFailed)..lastApply = MoUpdateApplyResult.parse('fail\t0.2.0\t2\t0.1.0\t1\tstart\tx');
    await pump(tester, u);
    expect(find.text('更新到 0.2.0 没有成功，已换回 0.1.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-retry')), findsOneWidget);
    expect(u.navTrailing, '有更新');
  });

  testWidgets('更新说明对话框的主按钮跟着状态：有新版本「下载」；下载中只有「关闭」；已准备好「重启并更新」', (tester) async {
    for (final (phase, key) in [
      (MoAppUpdatePhase.available, 'mo-update-notes-download'),
      (MoAppUpdatePhase.downloading, null),
      (MoAppUpdatePhase.ready, 'mo-update-notes-restart'),
    ]) {
      final u = preset(phase);
      await pump(tester, u);
      await tester.tap(find.byKey(const ValueKey('mo-about-update-notes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-update-notes')), findsOneWidget);
      expect(find.byKey(const ValueKey('mo-update-notes-download')), key == 'mo-update-notes-download' ? findsOneWidget : findsNothing);
      expect(find.byKey(const ValueKey('mo-update-notes-restart')), key == 'mo-update-notes-restart' ? findsOneWidget : findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    }
  });
}
