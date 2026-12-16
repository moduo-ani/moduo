import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo_writer.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_scope.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_scan_scope.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Lister extends MoLibraryLister {
  _Lister(this.source);

  @override
  final MoSourceRef source;
  final Map<String, List<MoListedEntry>> tree = {};
  final List<String> listed = [];

  @override
  String get rootLocator => '/';

  @override
  Duration get minInterval => Duration.zero;

  void dir(String parent, String name) {
    final path = parent == '/' ? '/$name' : '$parent/$name';
    tree.putIfAbsent(parent, () => []).add(MoListedEntry(
        name: name, isDirectory: true, locator: path, modified: DateTime(2026)));
    tree.putIfAbsent(path, () => []);
  }

  void file(String parent, String name) {
    tree.putIfAbsent(parent, () => []).add(MoListedEntry(
        name: name, isDirectory: false, locator: '$parent/$name', size: 1, modified: DateTime(2026)));
  }

  /// 测试用：列某一层之前先等它（返回 null 不等）。
  Future<void>? Function(String locator)? onList;

  @override
  Future<List<MoListedEntry>> list(String locator) async {
    listed.add(locator);
    final wait = onList?.call(locator);
    if (wait != null) await wait;
    return List.of(tree[locator] ?? const []);
  }
}

void main() {
  // 选目录的例子用 SMB（WebDAV 不选目录，整个连接就是范围）。
  const nas = MoSourceRef(MoSourceKind.smb, 'conn-1', label: '客厅 NAS');
  const dav = MoSourceRef(MoSourceKind.webdav, 'dav-1', label: '书房 DAV', address: 'http://127.0.0.1:18080/dav/anime');

  late MoLibraryDb db;
  late MoLibraryStore store;
  late _Lister lister;
  late MoLibraryScope scope;

  setUp(() async {
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
    store = MoLibraryStore(db);
    lister = _Lister(nas)
      ..tree['/'] = []
      ..dir('/', '连载中')
      ..dir('/', '番剧')
      ..dir('/连载中', '药屋少女的呢喃 第三季')
      ..file('/连载中/药屋少女的呢喃 第三季', '[Group] Kusuriya no Hitorigoto - 49 [1080p].mkv')
      ..file('/连载中/药屋少女的呢喃 第三季', '[Group] Kusuriya no Hitorigoto - 50 [1080p].mkv');
    scope = MoLibraryScope(
      store: () async => store,
      sources: () async => [nas],
      listerFor: (s) async => s == nas ? lister : null,
      scanner: MoLibraryScanner(
        store: () async => store,
        listerFor: (s) async => s == nas ? lister : null,
        delay: (_) async {},
      ),
    );
  });

  tearDown(() async => db.close());

  Future<void> pumpSection(WidgetTester tester,
      {MoLibraryRecognition? recognition, VoidCallback? openNetwork, MoNfoWriter? nfoWriter}) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: MoScanScopeSection(scope: scope, recognition: recognition, openNetwork: openNetwork, nfoWriter: nfoWriter),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('写入 tvshow.nfo：只有本机文件夹才有这一组，一个文件夹一个开关，默认关；打开后写一遍、行里写结果', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final writer = MoNfoWriter(store: () async => store);
    // 识别关着（默认开，这里自己关上）：行里写「识别未开启」。
    final recognition = MoLibraryRecognition(
      store: () async => store,
      settings: MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: true),
      names: MoLibraryNames(),
    );
    await pumpSection(tester, nfoWriter: writer, recognition: recognition);
    expect(find.text(MoScanScopeText.nfoGroup), findsNothing, reason: '没有本机文件夹时不出现');
    await tester.pumpWidget(const SizedBox());   // 换一个扫描范围：先拆掉，下面重新建

    const local = MoSourceRef(MoSourceKind.local, r'D:\Anime', label: 'Anime');
    scope = MoLibraryScope(
      store: () async => store,
      sources: () async => [nas, local],
      listerFor: (s) async => s == nas ? lister : null,
      scanner: scope.scanner,
    );
    await pumpSection(tester, nfoWriter: writer, recognition: recognition);
    expect(find.text(MoScanScopeText.nfoGroup), findsOneWidget);
    expect(find.text(MoScanScopeText.nfoGroupDesc), findsOneWidget);
    final row = find.byKey(ValueKey('mo-nfo-${local.key}'));
    expect(find.descendant(of: row, matching: find.text(r'D:\Anime')), findsOneWidget);
    expect(tester.widget<MoSwitch>(find.byKey(ValueKey('mo-nfo-switch-${local.key}'))).value, isFalse);

    await tester.tap(find.byKey(ValueKey('mo-nfo-switch-${local.key}')));
    await tester.pumpAndSettle();
    expect(writer.isEnabled(local), isTrue);
    expect(tester.widget<MoSwitch>(find.byKey(ValueKey('mo-nfo-switch-${local.key}'))).value, isTrue);
    expect(find.descendant(of: row, matching: find.text('识别未开启')), findsOneWidget,
        reason: '什么都没写、识别没开：和识别那一组同一句');
  });

  test('写入 tvshow.nfo 的状态行：是 0 的那段不写；三段都是 0 时看识别开没开', () {
    MoNfoWriteStatus st(int w, int f, int k) => MoNfoWriteStatus(written: w, foreign: f, failed: k, at: DateTime(2026));
    expect(MoScanScopeText.nfoStatus(st(12, 3, 2), recognitionOn: true), '已写入 12 个文件夹 · 3 个已有 NFO，未覆盖 · 2 个写入失败，下次扫描重试');
    expect(MoScanScopeText.nfoStatus(st(12, 0, 0), recognitionOn: true), '已写入 12 个文件夹');
    expect(MoScanScopeText.nfoStatus(st(0, 3, 0), recognitionOn: true), '3 个已有 NFO，未覆盖');
    expect(MoScanScopeText.nfoStatus(st(0, 0, 2), recognitionOn: false), '2 个写入失败，下次扫描重试');
    expect(MoScanScopeText.nfoStatus(st(0, 0, 0), recognitionOn: true), '没有认出的番剧文件夹');
    expect(MoScanScopeText.nfoStatus(st(0, 0, 0), recognitionOn: false), '识别未开启');
    expect(MoScanScopeText.nfoGroupDesc, '写到认出的番剧文件夹里，带 Bangumi 条目号，Jellyfin、Kodi 等能读取');
  });

  testWidgets('没选目录：每个来源写「没有选目录，不扫描」，立即扫描是灰的', (tester) async {
    await pumpSection(tester);
    expect(find.text('本机'), findsOneWidget);
    expect(find.text('客厅 NAS'), findsOneWidget);
    expect(find.text('未选目录'), findsNWidgets(2));
    expect(find.text('添加来源'), findsOneWidget);
    expect(lister.listed, isEmpty, reason: '打开设置页不读来源');
    await tester.tap(find.byKey(const ValueKey('mo-scan-now')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-scan-status')), findsNothing);
  });

  testWidgets('选目录：点开才读、父目录勾上子目录写「已包含」、保存后扫描', (tester) async {
    await pumpSection(tester);
    await tester.tap(find.text('选择目录').last);
    await tester.pumpAndSettle();
    expect(find.text('选择要扫描的目录'), findsOneWidget);
    expect(find.text('连载中'), findsOneWidget);
    expect(lister.listed, ['/']);

    // 点开「连载中」才读它下面一层。
    await tester.tap(find.text('连载中'));
    await tester.pumpAndSettle();
    expect(lister.listed, ['/', '/连载中']);
    expect(find.text('药屋少女的呢喃 第三季'), findsOneWidget);

    // 勾子目录：父目录是「部分」。
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('mo-tree-smb|conn-1|连载中/药屋少女的呢喃 第三季')),
        matching: find.byKey(const ValueKey('mo-check-off'))));
    await tester.pump();
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('mo-tree-smb|conn-1|连载中')),
            matching: find.byKey(const ValueKey('mo-check-partial'))),
        findsOneWidget);

    // 勾父目录：子目录变成「已包含」，只算一个。
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('mo-tree-smb|conn-1|连载中')),
        matching: find.byKey(const ValueKey('mo-check-partial'))));
    await tester.pump();
    expect(find.text('已包含'), findsOneWidget);
    expect(find.text('已选 1 个目录'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('mo-scope-save')));
    await tester.pumpAndSettle();
    expect(find.text('选择要扫描的目录'), findsNothing);
    expect(find.textContaining('已选 1 个目录 · 0 个视频'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mo-scan-now')));
    await tester.pumpAndSettle();
    expect(find.text('扫描完成：新增 2 个视频'), findsOneWidget);
    expect(find.textContaining('2 个视频 · 上次扫描'), findsOneWidget);
    expect(lister.listed.where((p) => p.startsWith('/番剧')), isEmpty);
  });

  testWidgets('连接删了：单独一行写清后果，可以移除', (tester) async {
    await store.setRoots(nas, {'连载中': '/连载中'});
    await MoLibraryScanner(
            store: () async => store, listerFor: (_) async => lister, delay: (_) async {})
        .scan();
    scope = MoLibraryScope(
      store: () async => store,
      sources: () async => const [],
      listerFor: (_) async => null,
      scanner: MoLibraryScanner(store: () async => store, listerFor: (_) async => null),
    );
    await pumpSection(tester);
    expect(find.text('已删除的 SMB 连接'), findsOneWidget);
    expect(find.textContaining('连接已删除，媒体库里还有它的 2 个视频'), findsOneWidget);
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(find.text('已删除的 SMB 连接'), findsNothing);
  });

  group('WebDAV 不选目录', () {
    late _Lister davLister;

    setUp(() {
      davLister = _Lister(dav)
        ..tree['/'] = []
        ..dir('/', '连载中')
        ..dir('/', '剧场版')
        ..dir('/连载中', '药屋少女的呢喃 第三季')
        ..file('/连载中/药屋少女的呢喃 第三季', '[Group] Kusuriya no Hitorigoto - 49 [1080p].mkv')
        ..file('/剧场版', '[Group] Some Movie [BD 1080p].mkv');
      MoLibraryLister? listerOf(MoSourceRef s) => s == nas ? lister : (s == dav ? davLister : null);
      scope = MoLibraryScope(
        store: () async => store,
        sources: () async => [nas, dav],
        listerFor: (s) async => listerOf(s),
        scanner: MoLibraryScanner(store: () async => store, listerFor: (s) async => listerOf(s), delay: (_) async {}),
      );
    });

    testWidgets('一个连接一行：地址 · 未扫描，右边「扫描」，没有「选择目录」；打开设置页不读来源', (tester) async {
      await pumpSection(tester);
      expect(find.text('来源'), findsOneWidget);
      expect(find.text('扫描范围'), findsNothing);
      expect(find.text('书房 DAV'), findsOneWidget);
      expect(find.text('http://127.0.0.1:18080/dav/anime · 未扫描'), findsOneWidget);
      final row = find.byKey(const ValueKey('mo-scope-webdav|dav-1'));
      expect(find.descendant(of: row, matching: find.text('选择目录')), findsNothing);
      expect(find.descendant(of: row, matching: find.text('扫描')), findsOneWidget);
      // SMB 和本机照旧选目录。
      expect(find.text('选择目录'), findsNWidgets(2));
      expect(davLister.listed, isEmpty);
      // 整个连接已经是范围：「立即扫描」能点。
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-scan-now'))).onTap, isNotNull);
      final roots = await store.roots();
      expect(roots.where((r) => r.source == dav).single.relPath, '');
    });

    testWidgets('点那一行的「扫描」只扫这个连接，连接地址往下全扫；扫完写视频数和上次扫描', (tester) async {
      await pumpSection(tester);
      await tester.tap(find.byKey(const ValueKey('mo-scope-scan-webdav|dav-1')));
      await tester.pumpAndSettle();
      expect(davLister.listed, containsAll(['/', '/连载中', '/连载中/药屋少女的呢喃 第三季', '/剧场版']));
      expect(lister.listed, isEmpty, reason: '只扫这一个连接');
      expect(find.text('扫描完成：新增 2 个视频'), findsOneWidget);
      expect(find.textContaining('http://127.0.0.1:18080/dav/anime · 2 个视频 · 上次扫描'), findsOneWidget);
    });

    testWidgets('扫描中：写后面还有几个来源，正在扫的连接转圈；取消以后「已取消 · 已找到」几秒后收起', (tester) async {
      await store.setRoots(nas, {'连载中': '/连载中'});
      final gate = Completer<void>();
      lister.onList = (locator) => locator == '/连载中/药屋少女的呢喃 第三季' ? gate.future : null;
      await pumpSection(tester);
      await tester.tap(find.byKey(const ValueKey('mo-scan-now')));
      await tester.pump();
      await tester.pump();
      expect(find.text('正在扫描 客厅 NAS'), findsOneWidget);
      expect(find.textContaining('后面还有 1 个来源'), findsOneWidget);
      // 组头和正在扫的那一行换成转圈加「扫描中」；别的连接的「扫描」点不了。
      expect(find.text('扫描中'), findsOneWidget);
      expect(tester.widget<MoButton>(find.byKey(const ValueKey('mo-scope-scan-webdav|dav-1'))).onTap, isNull);
      await tester.tap(find.byKey(const ValueKey('mo-scan-cancel')));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('已取消 · 已找到'), findsOneWidget);
      expect(davLister.listed, isEmpty, reason: '取消以后后面的来源不再扫');
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('已取消 · 已找到'), findsNothing);
    });

    testWidgets('连不上：前面黄点，写原因和地址', (tester) async {
      final root = (await (() async {
        await scope.load();
        return store.roots();
      })())
          .firstWhere((r) => r.source == dav);
      await store.markRootScanned(root.id, error: '连不上');
      await pumpSection(tester);
      expect(find.textContaining('连不上 · http://127.0.0.1:18080/dav/anime'), findsOneWidget);
    });
  });

  testWidgets('识别结果：开着时一行数量（按条目数，是 0 的不写）；关着时写「识别未开启」、行尾「去开启」跳到网络页，这一页没有开关', (tester) async {
    final settings = MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true);
    final recognition = MoLibraryRecognition(
      store: () async => store,
      settings: settings,
      names: MoLibraryNames(),
    );
    Future<void> group(String dir, String state, int? subject) async {
      await db.db.insert('groups', {
        'source_kind': 'webdav',
        'source_id': 'conn-1',
        'group_dir': dir,
        'state': state,
        'subject_id': subject,
      });
      // 只数还有文件在的组。
      await db.db.insert('files', {
        'source_kind': 'webdav',
        'source_id': 'conn-1',
        'rel_path': '$dir/01.mkv',
        'dir_path': dir,
        'name': '01.mkv',
        'locator': '/$dir/01.mkv',
        'first_seen': 0,
        'last_seen': 0,
        'parser_version': 0,
      });
    }
    await group('a', 'auto', 7);
    await group('b', 'auto', 7);
    await group('c', 'pending', null);
    await group('d', 'unmatched', null);
    var wentNetwork = 0;
    await pumpSection(tester, recognition: recognition, openNetwork: () => wentNetwork++);
    expect(find.text('识别结果'), findsOneWidget);
    expect(find.text('已识别 1 部 · 待确认 1 部 · 未识别 1 个文件夹'), findsOneWidget);
    settings.debugSet(enabled: false);
    await tester.pumpAndSettle();
    expect(find.text('识别结果'), findsOneWidget);
    expect(find.text('识别未开启'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-recognition-switch')), findsNothing);
    expect(find.byKey(const ValueKey('mo-recognition-ask')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-recognition-go-enable')));
    expect(wentNetwork, 1);
  });
}
