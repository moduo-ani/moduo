// 设置 → 关于摩多「版本」那一行和背后的状态（自动检查、提示一次、有更新）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/update/mo_app_update_ui.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_update_check.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 不联网的假检查：按顺序吐出给定的结果，记着被调了几次。
class _FakeCheck extends MoUpdateCheck {
  _FakeCheck(this.results, {this.hasUrl = true}) : super(urls: const [], current: () async => ('0.1.0', 1));
  final List<MoUpdateResult> results;
  final bool hasUrl;
  int calls = 0;
  @override
  bool get configured => hasUrl;
  @override
  Future<MoUpdateResult> check() async {
    calls++;
    return results.isEmpty ? const MoUpdateResult(MoUpdateStatus.notConfigured) : results.removeAt(0);
  }
}

final _manifest = MoUpdateManifest(
    version: '0.2.0',
    build: 2,
    publishedAt: DateTime.utc(2026, 12, 6, 12), // 当地时间也是 12 月 6 日（这台机器 -08:00）
    notes: '媒体库：来源目录的「类型」照资源管理器的写法。\n\n播放器：返回媒体库时不再闪一下。',
    downloadPage: 'https://example.com/moduo');

MoUpdateResult _available() => MoUpdateResult(MoUpdateStatus.available, manifest: _manifest, currentVersion: '0.1.0', currentBuild: 1);
MoUpdateResult _upToDate() => MoUpdateResult(MoUpdateStatus.upToDate, manifest: _manifest, currentVersion: '0.2.0', currentBuild: 2);
const _unreachable = MoUpdateResult(MoUpdateStatus.failed, failKind: MoUpdateFailKind.unreachable, failHost: 'example.org');
const _invalid = MoUpdateResult(MoUpdateStatus.failed, failKind: MoUpdateFailKind.invalid, failHost: 'example.org');

void main() {
  final now = DateTime(2026, 12, 6, 14, 2);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester tester, MoAppUpdates u) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: u,
          builder: (context, _) =>
              MoSetCard(children: moAppVersionRows(context, updates: u, version: '0.1.0', platform: 'Windows', now: now)),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('没有发布地址：只有「摩多 0.1.0 · Windows」一行，没有键、没有「自动更新」，不检查', (tester) async {
    final check = _FakeCheck([], hasUrl: false);
    final u = MoAppUpdates(check: check, clock: () => now);
    u.start(delay: Duration.zero);
    await pump(tester, u);
    expect(find.text('摩多 0.1.0 · Windows'), findsOneWidget);
    expect(find.text('检查更新'), findsNothing);
    expect(find.text('自动更新'), findsNothing);
    expect(find.textContaining('检查失败'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(check.calls, 0, reason: '一个请求也不发');
    expect(u.navTrailing, isNull);
  });

  testWidgets('有地址、没检查过：「没有检查过」＋「检查更新」；下面「自动更新」默认开', (tester) async {
    final u = MoAppUpdates(check: _FakeCheck([]), clock: () => now);
    await tester.runAsync(u.load);
    await pump(tester, u);
    expect(find.text('没有检查过'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('自动更新'), findsOneWidget);
    expect(find.text('每天检查一次，有新版本就在后台下载，好了再提示，不会自动重启'), findsOneWidget);
    expect(u.autoCheck, isTrue);
  });

  testWidgets('点「检查更新」已是最新：「已是最新 · 今天 14:02 检查」', (tester) async {
    final u = MoAppUpdates(check: _FakeCheck([_upToDate()]), clock: () => now);
    await pump(tester, u);
    await tester.tap(find.text('检查更新'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('已是最新 · 今天 14:02 检查'), findsOneWidget);
  });

  testWidgets('有新版本：「有新版本 0.2.0」＋「更新说明」＋「下载」；更新说明对话框：标题、发布日期、按原文分段', (tester) async {
    final u = MoAppUpdates(check: _FakeCheck([_available()]), clock: () => now);
    await pump(tester, u);
    await tester.tap(find.text('检查更新'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('有新版本 0.2.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-download')), findsOneWidget);
    expect(u.navTrailing, '有更新');
    await tester.tap(find.byKey(const ValueKey('mo-about-update-notes')));
    await tester.pumpAndSettle();
    expect(find.text('摩多 0.2.0'), findsOneWidget);
    expect(find.text('12 月 6 日发布'), findsOneWidget);
    expect(find.text('媒体库：来源目录的「类型」照资源管理器的写法。'), findsOneWidget);
    expect(find.text('播放器：返回媒体库时不再闪一下。'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
    // 对话框宽 480（量带底色的那一块，不是整个遮罩）
    expect(tester.getSize(find.ancestor(of: find.text('摩多 0.2.0'), matching: find.byType(Container)).last).width, 480);
  });

  testWidgets('清单没有更新说明：不出「更新说明」键', (tester) async {
    final m = MoUpdateManifest(version: '0.2.0', build: 2, publishedAt: DateTime.utc(2026), downloadPage: 'https://example.com/moduo');
    final u = MoAppUpdates(check: _FakeCheck([MoUpdateResult(MoUpdateStatus.available, manifest: m)]), clock: () => now);
    await pump(tester, u);
    await tester.tap(find.text('检查更新'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('有新版本 0.2.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-about-update-notes')), findsNothing);
  });

  testWidgets('手点失败写红字：连不上带主机名和「网络设置」；没通过校验；自动检查的失败不显示', (tester) async {
    final u = MoAppUpdates(check: _FakeCheck([_unreachable, _invalid, _unreachable]), clock: () => now);
    await pump(tester, u);
    await tester.tap(find.text('检查更新'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('检查失败：连不上 example.org'), findsOneWidget);
    expect(find.text('网络设置'), findsOneWidget);
    await tester.tap(find.text('检查更新'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('检查失败：更新信息没有通过校验'), findsOneWidget);
    expect(find.text('网络设置'), findsNothing);
    final u2 = MoAppUpdates(check: _FakeCheck([_unreachable]), clock: () => now);
    await tester.runAsync(() => u2.checkNow(manual: false));
    expect(u2.phase, MoAppUpdatePhase.idle, reason: '自动检查失败：留着上一次的结果');
  });

  test('自动检查查到新版本：通知一次；同一个版本再查到不再通知；手点查到的不通知', () async {
    final found = <String>[];
    final u = MoAppUpdates(check: _FakeCheck([_available(), _available()]), clock: () => DateTime(2026, 12, 6));
    u.onAutoFound = (m) => found.add(m.version);
    await u.checkNow(manual: false);
    await u.checkNow(manual: false);
    expect(found, ['0.2.0']);
    expect((await SharedPreferences.getInstance()).getString(MoAppUpdates.notifiedKey), '0.2.0');
    final u2 = MoAppUpdates(check: _FakeCheck([_available()]), clock: () => DateTime(2026, 12, 6));
    SharedPreferences.setMockInitialValues({});
    final found2 = <String>[];
    u2.onAutoFound = (m) => found2.add(m.version);
    await u2.checkNow(manual: true);
    expect(found2, isEmpty);
  });

  test('关掉「自动更新」记住；重开以后读回来', () async {
    final u = MoAppUpdates(check: _FakeCheck([]));
    await u.load();
    await u.setAutoCheck(false);
    final u2 = MoAppUpdates(check: _FakeCheck([]));
    await u2.load();
    expect(u2.autoCheck, isFalse);
  });

  test('记着的新版本：重开以后还显示；已经装到那个版本就不算了', () async {
    final u = MoAppUpdates(check: _FakeCheck([_available()]));
    await u.checkNow();
    final again = MoAppUpdates(check: _FakeCheck([]));
    await again.load();
    expect(again.phase, MoAppUpdatePhase.available);
    expect(again.available!.version, '0.2.0');
    final updated = MoAppUpdates(check: _FakeCheck2([]));
    await updated.load();
    expect(updated.phase, MoAppUpdatePhase.idle);
  });
}

/// 现在已经是构建 2 的假检查。
class _FakeCheck2 extends _FakeCheck {
  _FakeCheck2(super.results);
  @override
  Future<(String, int)> currentBuild() async => ('0.2.0', 2);
}
