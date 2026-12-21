import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/account/mo_bangumi_dialogs.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_parser.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions.dart';
import 'package:nipaplay/moduo/discover/mo_discover_versions_view.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech.dart';
import 'package:nipaplay/moduo/download/anti_leech/mo_anti_leech_page.dart';
import 'package:nipaplay/moduo/download/components/mo_component_ui.dart';
import 'package:nipaplay/moduo/download/mo_downloader_settings_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_page.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_managed_section.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_dialog.dart';
import 'package:nipaplay/moduo/remote/mo_remote_confirm_gate.dart';
import 'package:nipaplay/moduo/settings/mo_settings_forms.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/moduo/settings/mo_settings_sources.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/shell/mo_close_prompt.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds_view.dart';
import 'package:nipaplay/moduo/update/mo_app_update_ui.dart';
import 'package:nipaplay/moduo/update/mo_app_updates.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/providers/shared_remote_library_provider.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/widgets/in_view_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'moduo_dialog_fit.dart';

/// 窗口矮的时候，弹窗下面一排键也要点得中。「修改识别」「订阅」的在它们自己的测试文件里。
class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
}

/// 每个目录下都有 40 个文件夹。
class _Lister extends MoLibraryLister {
  _Lister(this.source);
  @override
  final MoSourceRef source;
  @override
  String get rootLocator => source.id;
  @override
  Duration get minInterval => Duration.zero;
  @override
  Future<List<MoListedEntry>> list(String locator) async =>
      [for (var i = 0; i < 40; i++) MoListedEntry(name: '文件夹 $i', isDirectory: true, locator: '$locator/$i')];
}

class _Scope extends MoLibraryScope {
  _Scope() : super(store: () async => throw StateError('不读库'), sources: () async => const [nas], listerFor: (s) async => _Lister(s));
  static const nas = MoSourceRef(MoSourceKind.webdav, 'nas', label: '客厅 NAS');
  @override
  List<MoScopeSourceRow> get rows => const [
        MoScopeSourceRow(source: nas, roots: [MoScanRoot(id: 1, source: nas, relPath: '文件夹 1', locator: '/1')], videoCount: 12),
      ];
}

class _Versions extends MoDiscoverVersions {
  _Versions(MoMikanClient c, MoDownloads d)
      : super(client: c, matcher: MoMikanMatcher(client: c, data: () async => MoBangumiData(const {}), cache: MoMemoryBangumiCache()), downloads: d);
  @override
  Future<List<MoMikanSearchHit>> searchMikan(String keyword) async => [for (var i = 0; i < 40; i++) MoMikanSearchHit(i, '第 $i 部')];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // 前一条测试里开着没关的弹窗不算。
    debugForgetInViewDialogs();
  });

  MoDialogFrame frame(BuildContext context, Widget body, {bool bodyScrolls = false}) => MoDialogFrame(
        width: 560,
        title: '一个很长的标题，写得下两行也没关系：标题占的高度也要从正文里让出来，下面一排键照样在框里',
        subtitle: '已有 4 集，正在下第 7、8 集',
        showClose: true,
        bodyScrolls: bodyScrolls,
        body: body,
        actions: [
          MoButton(label: '取消', onTap: () => Navigator.of(context).pop()),
          MoButton(label: '好', onTap: () {}),
        ],
      );
  void show(BuildContext context, WidgetBuilder builder) => unawaited(showInViewDialog<void>(context: context, builder: builder));

  testWidgets('正文比窗口还高：由外框滚，滚到底能看到最后一行，键一直点得中', variant: moFitVariant, (t) async {
    await moCheckDialogFits(
      t,
      (c) => show(c, (context) => frame(context, Column(children: [for (var i = 0; i < 40; i++) SizedBox(height: 32, child: Text('第 $i 行'))]))),
      prepare: () async {
        final ok = t.getRect(find.text('好'));
        expect(t.getRect(find.text('第 39 行')).top, greaterThan(ok.bottom), reason: '先是看不到的');
        await t.ensureVisible(find.text('第 39 行'));
        await t.pumpAndSettle();
        expect(t.getRect(find.text('第 39 行')).bottom, lessThanOrEqualTo(ok.top));
        expect(t.getRect(find.text('好')), ok, reason: '滚正文，键不动');
      },
    );
  });

  testWidgets('正文放得下：不滚、不裁，框跟着正文高矮', variant: moFitVariant, (t) async {
    late BuildContext ctx;
    await moPumpFitPage(t, const Size(960, 600), (c) => ctx = c);
    show(ctx, (context) => frame(context, const SizedBox(height: 100)));
    await t.pumpAndSettle();
    final v = find.descendant(of: find.byType(MoDialogFrame), matching: find.byType(SingleChildScrollView));
    expect(t.getSize(v).height, 100);
    expect(t.widget<SingleChildScrollView>(v).clipBehavior, Clip.none);
  });

  testWidgets('正文自己会滚的：只拿到剩下的高度', variant: moFitVariant, (t) async {
    await moCheckDialogFits(
        t,
        (c) => show(
            c,
            (context) => frame(context, ConstrainedBox(constraints: const BoxConstraints(maxHeight: 900), child: ListView(children: const [SizedBox(height: 2000)])),
                bodyScrolls: true)));
  });

  testWidgets('弹窗在整个窗口中间，不跟着页面让开播放小球；开着时把窗口改矮，键照样点得中', variant: moFitVariant, (t) async {
    late BuildContext ctx;
    await moPumpFitPage(t, const Size(1264, 792), (c) => ctx = c);
    show(ctx, (context) => frame(context, const SizedBox(height: 480)));
    await t.pumpAndSettle();
    moExpectDialogFits(t);
    expect(t.getCenter(find.byType(MoDialogFrame)).dy, 396);
    t.view.physicalSize = const Size(960, 600);
    await t.pumpAndSettle();
    moExpectDialogFits(t);
  });

  testWidgets('先出的提示条不盖弹窗的键：开着弹窗时收起来，关了接着显示；一直留着的那种，开着弹窗时也不出来', variant: moFitVariant, (t) async {
    late BuildContext ctx;
    void toast({bool behind = false}) => BlurSnackBar.show(ctx, '提示条', actionText: '知道了', onAction: () {}, duration: const Duration(minutes: 1), behindDialogs: behind);
    for (final size in moFitSizes) {
      await moPumpFitPage(t, size, (c) => ctx = c);
      toast();
      await t.pumpAndSettle();
      expect(find.text('提示条'), findsOneWidget);
      show(ctx, (context) => frame(context, const SizedBox(height: 900)));
      await t.pumpAndSettle();
      expect(find.text('提示条'), findsNothing);
      final at = moExpectDialogFits(t);
      // 弹窗里又出的提示照旧看得见。
      toast();
      await t.pumpAndSettle();
      expect(find.text('提示条'), findsOneWidget);
      toast(behind: true);
      await t.pumpAndSettle();
      expect(find.text('提示条'), findsNothing);
      await t.tapAt(at['取消']!.center);
      await t.pumpAndSettle();
      expect(find.byType(MoDialogFrame), findsNothing);
      expect(find.text('提示条'), findsOneWidget);
      await t.tap(find.text('知道了'));
      await t.pumpAndSettle();
      expect(find.text('提示条'), findsNothing);
      await t.pump(const Duration(minutes: 2));
      expect(moTopInViewDialog.value, 0);
    }
  });

  testWidgets('关掉弹窗的同一刻弹出的提示条：接着再开一个弹窗，照样让开', variant: moFitVariant, (t) async {
    late BuildContext ctx;
    await moPumpFitPage(t, moFitSizes.first, (c) => ctx = c);
    show(ctx, (context) => frame(context, const SizedBox(height: 40)));
    await t.pumpAndSettle();
    Navigator.of(ctx, rootNavigator: true).pop();
    BlurSnackBar.show(ctx, '提示条', duration: const Duration(minutes: 1));
    show(ctx, (context) => frame(context, const SizedBox(height: 900)));
    await t.pumpAndSettle();
    expect(find.byType(MoDialogFrame), findsOneWidget);
    expect(find.text('提示条'), findsNothing);
    moExpectDialogFits(t);
    Navigator.of(ctx, rootNavigator: true).pop();
    await t.pumpAndSettle();
    expect(find.text('提示条'), findsOneWidget);
    await t.pump(const Duration(minutes: 2));
    await t.pumpAndSettle();
    expect(find.text('提示条'), findsNothing);
  });

  group('各个弹窗', () {
    testWidgets('确认、填一项、关窗口、删除一类', variant: moFitVariant, (t) async {
      await moCheckDialogFits(t, (c) => unawaited(moConfirm(c, title: '退出登录？', body: '一句说明。' * 60, confirmLabel: '退出')));
      await moCheckDialogFits(t, (c) => unawaited(moPromptText(c, title: '端口', label: '端口', hint: '1024 到 65535')));
      await moCheckDialogFits(t, (c) => unawaited(moAskKeepRunning(c)), cancel: MoClosePromptText.quit);
      await moCheckDialogFits(t, (c) => unawaited(moAlConfirmDanger(c, title: '删除反吸血组件？', body: '会删掉程序和它的记录。', confirmLabel: '删除')));
      await moCheckDialogFits(t, (c) => unawaited(moConfirmUnmark(c, subjectId: 1, hasFiles: true, remoteCollection: 3)));
    });

    testWidgets('连接 Bangumi', variant: moFitVariant, (t) async {
      await moCheckDialogFits(t, (c) => unawaited(moShowBangumiConnectDialog(c)));
    });

    testWidgets('从本地文件导入组件', variant: moFitVariant, (t) async {
      await moCheckDialogFits(
          t,
          (c) => unawaited(moComponentImportDialog<int>(c,
              keyPrefix: 'x',
              body: '选择下载好的两个压缩包。' * 8,
              okLabel: '导入',
              check: (_) async => 1,
              verdict: (_) => const MoImportVerdict(tone: MoDotTone.success, text: '核对过了', name: 'ok', usable: true),
              debugPickFiles: () async => const ['a.zip', 'b.zip'],
              initial: const ['a.zip', 'b.zip'])));
    });

    testWidgets('添加下载、手动选番剧', variant: moFitVariant, (t) async {
      final d = _Dl();
      await moCheckDialogFits(t, (c) => show(c, (_) => MoAddDownloadDialog(downloads: d)));
      await moCheckDialogFits(t, (c) => show(c, (_) => MoPickSubjectDialog(downloads: d)));
    });

    testWidgets('远程请求确认', variant: moFitVariant, (t) async {
      final a = MoPendingRemoteAction(
          id: '1', kind: MoRemoteActionKind.folder, subject: r'E:\很长的文件夹名字\' * 6, from: '192.168.1.20', createdAt: DateTime(2026), apply: () async => throw UnimplementedError());
      await moCheckDialogFits(t, (c) => show(c, (_) => MoRemoteConfirmDialog(action: a)), cancel: '拒绝');
    });

    testWidgets('打开自动下载', variant: moFitVariant, (t) async {
      final s = MoAutoSettings();
      await moCheckDialogFits(t, (c) => show(c, (_) => MoEnableAutoDialog(title: '夜色灯塔', totalCap: 30, aired: const MoAired(), settings: s)));
    });

    testWidgets('选扫描范围、目录对应', variant: moFitVariant, (t) async {
      final s = _Scope();
      await moCheckDialogFits(t, (c) => show(c, (_) => MoScanScopeDialog(scope: s, rows: s.rows, downloadSavePath: () async => '')));
      await moCheckDialogFits(t, (c) => show(c, (_) => MoPathMappingDialog(scope: s, suggestions: const ['/downloads'])));
    });

    testWidgets('搜索蜜柑计划、添加订阅源', variant: moFitVariant, (t) async {
      final v = _Versions(MoMikanClient(client: () => MockClient((_) async => http.Response('', 404)), host: () => 'mikan.example.test'), _Dl());
      await moCheckDialogFits(t, (c) => show(c, (_) => MoMikanSearchDialog(versions: v, initial: '夜色灯塔')), prepare: () async {
        expect(find.text('第 0 部'), findsOneWidget);
      });
      final f = MoFeeds(secrets: MoSecretStore.memory(), store: () async => throw StateError('不读库'));
      await moCheckDialogFits(t, (c) => show(c, (_) => MoAddFeedDialog(feeds: f)));
    });

    testWidgets('BTN 情报网络、添加另一台摩多', variant: moFitVariant, (t) async {
      final al = MoAntiLeech(secrets: MoSecretStore.memory());
      await moCheckDialogFits(t, (c) => unawaited(moAlBtnDialog(c, al)));
      final remote = SharedRemoteLibraryProvider();
      await moCheckDialogFits(t, (c) => unawaited(moShowRemoteHostDialog(c)),
          wrap: (app) => ChangeNotifierProvider<SharedRemoteLibraryProvider>.value(value: remote, child: app));
    });

    testWidgets('更新说明', variant: moFitVariant, (t) async {
      final m = MoUpdateManifest(version: '0.2.0', build: 20, publishedAt: DateTime(2026, 12, 20), notes: [for (var i = 0; i < 60; i++) '- 第 $i 条改动'].join('\n'));
      await moCheckDialogFits(t, (c) => unawaited(moShowUpdateNotes(c, m)), cancel: MoUpdateText.close);
    });
  });
}
