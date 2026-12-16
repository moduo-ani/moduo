import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_page.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_api.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_config.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_pbh_install.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mo_pbh_fakes.dart';

/// 设置 → 反吸血的界面。反吸血是摆好状态的假的，动作只记下来。
class _Downloads extends MoDownloads {
  _Downloads() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), managed: MoFakeManaged());
  @override
  Future<void> load() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    MoAntiLeech.debugInstance = null;
    MoAntiLeechSettingsPage.debugPickFiles = null;
  });

  Future<void> pump(WidgetTester t, MoPosedAntiLeech al, {bool bans = false}) async {
    t.view.physicalSize = const Size(1440, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    MoAntiLeech.debugInstance = al;
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: MoAntiLeechSettingsPage(
            antiLeech: al, downloads: _Downloads(), now: () => DateTime(2026, 11, 17, 14, 0), initialBans: bans),
      ),
    ));
    // 转圈的状态不会停下来，不用 pumpAndSettle。
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  MoSwitch sw(WidgetTester t, String key) => t.widget<MoSwitch>(find.byKey(ValueKey('mo-al-$key')));

  testWidgets('没有开启（从没下载过）：开关关着、下面一行灰字；打开开关先出确认框，两样东西、主机、大小', (t) async {
    final al = MoPosedAntiLeech();
    await pump(t, al);
    expect(find.text(MoAlText.off), findsOneWidget);
    expect(find.text(MoAlText.note('118 MB')), findsOneWidget);
    expect(find.text(MoAlText.gWhat), findsNothing);
    await t.tap(find.byKey(const ValueKey('mo-al-switch')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-al-confirm')), findsOneWidget);
    for (final s in ['PeerBanHelper 9.5.5', 'github.com', '62 MB', 'Java 运行时 25', 'mirrors.tuna.tsinghua.edu.cn', '56 MB']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    await t.tap(find.byKey(const ValueKey('mo-al-confirm-ok')));
    await t.pumpAndSettle();
    expect(al.calls, ['download']);
  });

  testWidgets('确认框的「从本地文件导入…」：选了文件出结果，「导入并开启」', (t) async {
    final al = MoPosedAntiLeech();
    MoAntiLeechSettingsPage.debugPickFiles = () async => [r'D:\x\PeerBanHelper_9.5.5.zip', r'D:\x\jre.zip'];
    await pump(t, al);
    await t.tap(find.byKey(const ValueKey('mo-al-switch')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('mo-al-confirm-import')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-al-import')), findsOneWidget);
    expect(t.widget<Widget>(find.byKey(const ValueKey('mo-al-import-ok'))), isA<Widget>());
    await t.tap(find.byKey(const ValueKey('mo-al-import-pick')));
    await t.pumpAndSettle();
    expect(find.text(MoAlText.importVerified('9.5.5')), findsOneWidget);
    expect(find.text('PeerBanHelper_9.5.5.zip、jre.zip'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-import-ok')));
    await t.pumpAndSettle();
    expect(al.calls, ['import 9.5.5']);
  });

  testWidgets('导入：不是这个程序的包、比现在用的旧，主按钮禁用', (t) async {
    final al = MoPosedAntiLeech()..posedInstalled();
    al.importResult = const MoAlImportCheck(kind: MoAlImportKind.older, version: '9.4.0');
    MoAntiLeechSettingsPage.debugPickFiles = () async => [r'D:\x\old.zip'];
    await pump(t, al);
    await t.tap(find.text(MoAlText.importFile).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('mo-al-import-pick')));
    await t.pumpAndSettle();
    expect(find.text(MoAlText.importOlder('9.5.5')), findsOneWidget);
    // 悬停写完整路径。
    expect(t.widget<Tooltip>(find.byKey(const ValueKey('mo-al-import-files'))).message, endsWith('old.zip'));
    expect(find.text(MoAlText.importUpdate), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-import-ok')));
    await t.pumpAndSettle();
    expect(al.calls, isEmpty);
  });

  testWidgets('下载中：「正在下载，第 1 项，共 2 项」、进度和速度、「取消」', (t) async {
    final al = MoPosedAntiLeech()
      ..enabled = true
      ..phase = MoAlPhase.downloading
      ..progress = const MoPbhProgress(index: 1, count: 2, received: 36 << 20, total: 62 << 20, speed: 2.1 * 1024 * 1024);
    await pump(t, al);
    expect(find.text(MoAlText.downloading(1, 2)), findsOneWidget);
    expect(find.text('36 / 62 MB · 2.1 MB/s'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-al-cancel')), findsOneWidget);
  });

  testWidgets('下载失败：红字写连不上的主机，「网络设置」「从文件导入…」「重试」', (t) async {
    final al = MoPosedAntiLeech()
      ..enabled = true
      ..phase = MoAlPhase.downloadFailed
      ..failHost = 'github.com';
    await pump(t, al);
    expect(find.text(MoAlText.downloadFailed('github.com')), findsOneWidget);
    expect(find.text(MoAlText.netSettings), findsOneWidget);
    expect(find.text(MoAlText.importFile), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-retry')));
    expect(al.calls, ['download']);
  });

  testWidgets('解压时写不进文件（安全软件拦了）：不写「校验不过」，换成这一句', (t) async {
    final al = MoPosedAntiLeech()
      ..enabled = true
      ..phase = MoAlPhase.verifyFailed
      ..failBlocked = true;
    await pump(t, al);
    expect(find.text(MoAlText.installBlocked), findsOneWidget);
    expect(find.text(MoAlText.verifyFailed), findsNothing);
    await t.tap(find.byKey(const ValueKey('mo-al-redownload')));
    expect(al.calls, ['retryInstall']);
  });

  testWidgets('在运行：内存、封禁计数；「封禁哪些」改一项就送出去', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..memory = 412 << 20
      ..downloaderOk = true
      ..counts = const MoPbhCounts(banned: 12, total: 348);
    await pump(t, al);
    expect(find.text(MoAlText.running('412 MB')), findsOneWidget);
    expect(find.text(MoAlText.banCounts(12, 348)), findsOneWidget);
    expect(sw(t, 'idle').value, isFalse);
    expect(sw(t, 'progress-cheat').value, isTrue);
    await t.tap(find.byKey(const ValueKey('mo-al-progress-cheat')));
    await t.pumpAndSettle();
    expect(al.calls, ['settings']);
    expect(al.settings.progressCheat, isFalse);
    expect(find.text(MoAlText.netNote), findsOneWidget);
    expect(find.text(MoAlText.versionTitle('9.5.5')), findsOneWidget);
    expect(find.text(MoAlText.upToDate('')), findsOneWidget);
  });

  testWidgets('正在应用：最上面转圈、开关和下拉都禁用', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.applying;
    await pump(t, al);
    expect(find.text(MoAlText.applying), findsOneWidget);
    expect(sw(t, 'switch').onChanged, isNull);
    expect(sw(t, 'behavior').onChanged, isNull);
    expect(sw(t, 'subscription').onChanged, isNull);
    // 「版本」一组不受影响。
    expect(sw(t, 'auto-check').onChanged, isNotNull);
  });

  testWidgets('连不上下载器：红字、「重试」', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..downloaderOk = false;
    await pump(t, al);
    expect(find.text(MoAlText.unreachable), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-retry')));
    expect(al.calls, ['retry']);
  });

  testWidgets('告警：黄色横幅，最多两条，「知道了」', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..alerts = const [
        MoPbhAlert(id: 'a', text: '封禁名单更新失败：连不上 bcr.pbh-btn.com'),
        MoPbhAlert(id: 'b', text: '二'),
        MoPbhAlert(id: 'c', text: '三'),
      ];
    await pump(t, al);
    expect(find.byKey(const ValueKey('mo-al-alert-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-al-alert-c')), findsNothing);
    await t.tap(find.text(MoAlText.alertOk).first);
    await t.pumpAndSettle();
    expect(al.calls, ['dismiss a']);
  });

  testWidgets('订阅封禁名单：开着时「立即更新」和更新时间、条数；更新失败时红字、「网络设置」「重试」', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..settings = const MoPbhSettings(subscription: true)
      ..subRule = MoPbhSubRule(id: 'all-in-one', enabled: true, lastUpdate: DateTime(2026, 11, 17, 12), count: 1204);
    await pump(t, al);
    expect(find.text(MoAlText.subscriptionOn('2 小时前', 1204)), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-sub-update')));
    expect(al.calls, ['sub update']);
    al.pose((a) => a.subFailed = true);
    await t.pumpAndSettle();
    expect(find.text(MoAlText.subscriptionFailed('2 小时前')), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-al-sub-retry')), findsOneWidget);
  });

  testWidgets('BTN：对话框两格，填满才能开启；保存后第二行「已开启」', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running;
    await pump(t, al);
    await t.tap(find.byKey(const ValueKey('mo-al-btn-settings')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-al-btn-dialog')), findsOneWidget);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('mo-al-btn-id')), matching: find.byType(EditableText)), 'id1');
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('mo-al-btn-secret')), matching: find.byType(EditableText)), 's3');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('mo-al-btn-ok')));
    await t.pumpAndSettle();
    expect(al.settings.btn, isTrue);
    expect(al.settings.btnAppId, 'id1');
    expect(find.text(MoAlText.btnOn), findsOneWidget);
  });

  testWidgets('有新版本：冒号后面是清单里那一句，「更新说明」「更新」', (t) async {
    final pk = (await t.runAsync(() async =>
        moTestManifest(await Directory.systemTemp.createTemp('moduo-alp'), pbh: '9.5.6', notes: '新增两条客户端识别规则')))!;
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..latest = pk
      ..updatePhase = MoAlUpdatePhase.available;
    await pump(t, al);
    expect(find.text(MoAlText.available('9.5.6', '新增两条客户端识别规则')), findsOneWidget);
    expect(find.text(MoAlText.releaseNotes), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-update')));
    expect(al.calls, ['update']);
  });

  testWidgets('更新失败：黄点「已换回」；检查失败：红字', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..updatePhase = MoAlUpdatePhase.failed
      ..updateFailedVersion = '9.5.6';
    await pump(t, al);
    expect(find.text(MoAlText.updateFailed('9.5.6', '9.5.5')), findsOneWidget);
    al.pose((a) => a.updatePhase = MoAlUpdatePhase.checkFailed);
    await t.pumpAndSettle();
    expect(find.text(MoAlText.checkFailed('')), findsOneWidget);
  });

  testWidgets('关着（下载过）：「已下载的组件」「删除」，确认框是红色的「删除」', (t) async {
    final al = MoPosedAntiLeech()
      ..posedInstalled()
      ..diskBytes = 258 << 20;
    await pump(t, al);
    expect(find.text(MoAlText.offDownloaded), findsOneWidget);
    expect(find.text(MoAlText.componentsDesc('9.5.5', '258 MB')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-delete')));
    await t.pumpAndSettle();
    expect(find.text(MoAlText.deleteTitle), findsOneWidget);
    expect(find.text(MoAlText.deleteBody('258 MB')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-al-danger-ok')));
    await t.pumpAndSettle();
    expect(al.calls, ['delete']);
    // 再打开开关：直接启动，不再确认。
    await t.tap(find.byKey(const ValueKey('mo-al-switch')));
    await t.pumpAndSettle();
    expect(al.calls, ['delete', 'enable']);
  });

  testWidgets('封禁列表：没报名称、原因、解封时间；单个解封；全部解封先确认', (t) async {
    final al = MoPosedAntiLeech(
      page: MoPbhBanPage(page: 1, size: 50, total: 2, items: [
        MoPbhBan(
            address: '203.0.113.48',
            client: 'QuickPull 3.2',
            module: 'x.ProgressCheatBlocker',
            unbanAt: DateTime(2026, 11, 17, 16, 0)),
        MoPbhBan(address: '198.51.100.201', module: 'x.MultiDialingBlocker', unbanAt: DateTime(2026, 11, 18, 3, 20)),
      ]),
    )
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running;
    await pump(t, al, bans: true);
    expect(find.text('203.0.113.48'), findsOneWidget);
    expect(find.text(MoAlText.noClient), findsOneWidget);
    expect(find.text(MoAlText.progressCheat), findsOneWidget);
    expect(find.text(MoAlText.multiDial), findsOneWidget);
    expect(find.text('2 小时后'), findsOneWidget);
    expect(find.text('明天 03:20'), findsOneWidget);
    expect(find.text(MoAlText.autoUnban), findsOneWidget);
    // 只有一页：不出翻页那一行。
    expect(find.byKey(const ValueKey('mo-al-bans-next')), findsNothing);
    await t.tap(find.byKey(const ValueKey('mo-al-unban-203.0.113.48')));
    await t.pumpAndSettle();
    expect(al.calls, ['unban 203.0.113.48']);
    await t.tap(find.byKey(const ValueKey('mo-al-unban-all')));
    await t.pumpAndSettle();
    expect(find.text(MoAlText.unbanAllBody(2)), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mo-confirm-ok')));
    await t.pumpAndSettle();
    expect(al.calls.last, 'unban *');
    await t.tap(find.byKey(const ValueKey('mo-al-bans-back')));
    await t.pumpAndSettle();
    expect(find.text(MoAlText.lead), findsOneWidget);
  });

  testWidgets('封禁列表是空的：空状态，没有搜索框和「全部解封」', (t) async {
    final al = MoPosedAntiLeech(page: const MoPbhBanPage(page: 1, size: 50, total: 0, items: []))
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running;
    await pump(t, al, bans: true);
    expect(find.text(MoAlText.empty), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-al-bans-search')), findsNothing);
    expect(find.byKey(const ValueKey('mo-al-unban-all')), findsNothing);
  });

  testWidgets('设置中栏「反吸血」那一行：没开启写「未开启」，有更新写「有更新」', (t) async {
    final al = MoPosedAntiLeech();
    MoAntiLeech.debugInstance = al;
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(body: MoSettingsPage(pageBuilder: (_, __, ___) => const SizedBox())),
    ));
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('mo-settings-nav-${MoSettingsPageIds.antiLeech}'));
    expect(find.descendant(of: row, matching: find.text(MoAlText.navOff)), findsOneWidget);
    al.pose((a) => a
      ..posedInstalled()
      ..enabled = true
      ..phase = MoAlPhase.running
      ..updatePhase = MoAlUpdatePhase.available);
    await t.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text(MoAlText.navUpdate)), findsOneWidget);
  });

  test('解封时间和更新时间的写法', () {
    final now = DateTime(2026, 11, 17, 14, 0);
    expect(moAlUnbanAt(DateTime(2026, 11, 17, 16, 0), now), '2 小时后');
    expect(moAlUnbanAt(DateTime(2026, 11, 18, 3, 20), now), '明天 03:20');
    expect(moAlUnbanAt(DateTime(2026, 11, 20, 8), now), '11 月 20 日');
    expect(moAlUnbanAt(DateTime(2126, 11, 20), now), '—');
    expect(moAlAgo(DateTime(2026, 11, 15, 14), now), '2 天前');
    expect(moAlWhen(DateTime(2026, 11, 17, 14, 2), now), '今天 14:02 ');
    expect(moAlReason('com.ghostchu.peerbanhelper.module.impl.rule.AntiVampire'), MoAlText.behavior);
    expect(moAlReason(''), '—');
  });
}
