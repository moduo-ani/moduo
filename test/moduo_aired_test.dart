import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_aired.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download_view.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions_view.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 订阅时、打开自动下载时一起下载已出的几集。设 `MODUO_SHOTS_DIR` 时把每个状态存成图。
const int _gb = 1 << 30;
final _shotsDir = Platform.environment['MODUO_SHOTS_DIR'];

MoFeedEntry _entry(int ep, {String tags = '[1080p][HEVC][CHS&CHT]', int? size = _gb * 142 ~/ 100, int version = 1, int day = 1}) {
  final title = '[晨星字幕组] 群青调律师 - ${'$ep'.padLeft(2, '0')}${version > 1 ? 'v$version' : ''} $tags';
  return MoFeedEntry(
    item: MoFeedItem(title: title, torrentUrl: 'https://mikan.example.test/Download/$ep-$version-${tags.hashCode}.torrent',
        infoHash: ('$ep$version${tags.hashCode.abs()}' * 8).replaceAll(RegExp('[^0-9]'), '').padRight(40, '0').substring(0, 40),
        size: size, published: DateTime.utc(2026, 10, day).add(Duration(days: 7 * ep))),
    release: moReleaseOfTitle(title),
  );
}

List<MoFeedEntry> _eps(int from, int to) => [for (var i = from; i <= to; i++) _entry(i)];

class _Dl extends MoDownloads {
  _Dl() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()));
  int? free;
  @override
  MoQbitServerState get server => MoQbitServerState(freeSpace: free);
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  List<MoQbitTorrent> get torrents => const [];
  @override
  Future<String> defaultSavePath() async => r'D:\Anime';
  @override
  Future<({String state, MoSourceRef? source, String relPath})> saveTargetOf(String qbitPath) async =>
      (state: 'inScope', source: const MoSourceRef(MoSourceKind.local, r'D:\Anime'), relPath: '');
}

class _Subs extends MoSubscriptions {
  _Subs(MoDownloads dl) : super(feeds: MoFeeds(secrets: MoSecretStore.memory()), downloads: dl);
  Set<double> library = const {};
  List<MoFeedEntry> entries = const [];
  final askedFor = <int?>[];
  final downloaded = <double?>[];
  final auto = <bool>[];
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {}
  @override
  List<MoSubscription> get subscriptions => const [];
  @override
  List<({MoFeedEntry entry, String feedId})> entriesForRule(MoRule rule) => [for (final e in entries) (entry: e, feedId: 'a')];
  /// 查本机有什么时等它（模拟拉订阅源、查库要一阵）。
  Future<void>? wait;

  @override
  Future<MoEvalContext> contextFor({int? subjectId, String? ruleId}) async {
    await wait;
    askedFor.add(subjectId);
    return MoEvalContext(libraryEpisodes: library, library: MoLibraryEpisodes(numbers: library));
  }

  @override
  Future<void> setAuto(MoSubscription sub, bool on, {String? reason}) async => auto.add(on);
  @override
  Future<int> download(MoSubscription sub, List<MoFeedEntry> picked, {String reason = 'manual'}) async {
    downloaded.addAll([for (final e in picked) e.episode]);
    return picked.length;
  }
}

Future<void> _loadFonts() async {
  for (final (name, files) in [
    ('Segoe UI', ['segoeui.ttf', 'segoeuib.ttf']),
    ('Microsoft YaHei UI', ['msyh.ttc', 'msyhbd.ttc']),
  ]) {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File('C:\\Windows\\Fonts\\$f').readAsBytesSync())));
    }
    await l.load();
  }
  for (var dir = File(Platform.resolvedExecutable).parent; dir.path != dir.parent.path; dir = dir.parent) {
    final f = File('${dir.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
    return;
  }
}

void main() {
  final rule = MoRule(
      id: 'r', followId: 'f', feedIds: const ['a'], aliases: const ['群青调律师'], feedScoped: true, createdAt: DateTime(2026), updatedAt: DateTime(2026));
  final sub = MoSubscription(follow: MoFollow(id: 'f', subjectId: 1, title: '群青调律师', createdAt: DateTime(2026), updatedAt: DateTime(2026)), rule: rule);

  group('算哪几集', () {
    test('集号：连着的写范围，分段用顿号，超过 4 段写总数', () {
      for (final (eps, want) in <(List<double>, String)>[
        ([10], '第 10 集'),
        ([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], '第 1–10 集'),
        ([1, 2, 3, 4, 6, 8, 9, 10], '第 1–4、6、8–10 集'),
        ([5, 7], '第 5、7 集'),
        ([5, 5.5, 6], '第 5、5.5、6 集'),
        ([1, 3, 5, 7], '第 1、3、5、7 集'),
        ([1, 3, 5, 7, 9, 24], '第 1–24 集里的 6 集'),
      ]) {
        expect(MoAiredText.episodes(eps), want);
      }
    });

    MoAired of(List<MoFeedEntry> entries, {Set<double> library = const {}}) =>
        MoAired.of(moEvaluateRule(rule, entries, library: MoLibraryEpisodes(numbers: library)));

    test('只数本机没有的，大小是这几集的和；有的不知道大小写「约」，都不知道就不写', () {
      expect(of(_eps(1, 10)).line, '第 1–10 集 · 14.2 GB');
      final some = of(_eps(1, 10), library: {1, 2, 3});
      expect((some.count, some.local, some.line), (7, 3, '第 4–10 集 · 9.9 GB · 本机已有 3 集'));
      expect(of([_entry(1), _entry(2, size: null)]).line, '第 1–2 集 · 约 1.4 GB');
      expect(of([_entry(1, size: null)]).line, '第 1 集');
      expect(of(_eps(1, 3), library: {1, 2, 3}).isEmpty, isTrue);
      expect(of(const []).isEmpty, isTrue);
    });

    test('同一集有几个版本分不出的不算在内，另外列出来', () {
      final a = of([..._eps(1, 10), _entry(5, tags: '[1080p][AVC][CHS&CHT]'), _entry(7, tags: '[1080p][AVC][CHS&CHT]')]);
      expect(a.count, 8);
      expect(a.picks, [5, 7]);
      expect(a.line, startsWith('第 1–4、6、8–10 集'));
    });

    test('能用的空间：剩余减下限；不在同一块盘、没连上时不拦', () {
      final d = _Dl()..free = 18 * _gb;
      int? usable(String path) => moUsableBytes(d, savePath: path, defaultPath: r'D:\Anime', minFreeBytes: 10 * _gb);
      expect(usable(''), 8 * _gb);
      expect(usable(r'D:\别处'), 8 * _gb);
      expect(usable(r'E:\Anime'), isNull);
      d.free = null;
      expect(usable(''), isNull);
      final a = of(_eps(1, 10));
      expect((a.fits(null), a.fits(8 * _gb), a.fits(20 * _gb)), (true, false, true));
    });
  });

  group('对话框', () {
    late _Dl dl;
    late _Subs subs;
    late MoAutoDownloader auto;
    final screen = GlobalKey();

    setUpAll(() async {
      if (_shotsDir != null) await _loadFonts();
    });

    Future<BuildContext> pump(WidgetTester t) async {
      SharedPreferences.setMockInitialValues({});
      dl = _Dl();
      subs = _Subs(dl);
      auto = MoAutoDownloader(subs: subs, feeds: subs.feeds, downloads: dl, settings: MoAutoSettings());
      MoAutoDownloader.debugInstance = auto;
      addTearDown(() {
        MoAutoDownloader.debugInstance = null;
        auto.dispose();
      });
      t.view.physicalSize = const Size(900, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late BuildContext ctx;
      await t.pumpWidget(RepaintBoundary(
        key: screen,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: Builder(builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          })),
        ),
      ));
      return ctx;
    }

    Future<void> shot(WidgetTester t, String name) async {
      if (_shotsDir == null) return;
      final box = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await t.runAsync(() async => (await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      File('$_shotsDir/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!);
    }

    MoSubscribeResult? result;
    final created = <(List<String>, bool)>[];
    Future<void> open(WidgetTester t, BuildContext ctx, List<MoFeedEntry> entries, {Future<List<MoFeedEntry>> Function()? loadAll}) async {
      result = null;
      created.clear();
      showDialog<MoSubscribeResult>(
        context: ctx,
        builder: (_) => MoSubscribeDialog(
          subs: subs,
          downloads: dl,
          site: MoSiteSubscribe(
            subjectId: 1,
            title: '群青调律师',
            groupName: '晨星字幕组',
            sourceLine: '蜜柑计划 · 更新到第 10 集',
            entries: entries,
            loadAll: loadAll,
            resolution: '1080p',
            sig: const MoVersionSig(),
            create: (draft, {required auto}) async {
              created.add((draft.resolutions, auto));
              return sub;
            },
          ),
        ),
      ).then((r) => result = r);
      await t.pumpAndSettle();
    }

    MoAiredTile aired(WidgetTester t) => t.widget(find.byKey(const ValueKey('mo-sub-aired')));
    String ok(WidgetTester t) => t.widget<MoButton>(find.byKey(const ValueKey('mo-sub-save'))).label;

    testWidgets('两项都勾着：主按钮写几集，点了回要下的那几集；尺寸照设计', (t) async {
      final ctx = await pump(t);
      await open(t, ctx, _eps(1, 10));
      expect(subs.askedFor, everyElement(1), reason: '本机有什么按这部番查');
      expect(find.text('下载已出的 10 集'), findsOneWidget);
      expect(find.text('第 1–10 集 · 14.2 GB'), findsOneWidget);
      expect(ok(t), '订阅并下载 10 集');
      expect(t.getSize(find.byKey(const ValueKey('mo-sub-aired'))), const Size(508, 60));
      expect(t.getSize(find.byType(MoPickCard)).width, 510);
      await shot(t, 'a-both');
      // 点整行去掉勾。
      await t.tap(find.text('第 1–10 集 · 14.2 GB'));
      await t.pump();
      expect(ok(t), '订阅');
      await t.tap(find.byKey(const ValueKey('mo-sub-aired')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('mo-sub-save')));
      await t.pumpAndSettle();
      expect(created.single.$2, isTrue);
      expect(result!.aired.map((e) => e.episode), [for (var i = 1; i <= 10; i++) i.toDouble()]);
      expect(subs.downloaded, isEmpty, reason: '框里不下，关了以后再下');
    });

    testWidgets('超过 13 集默认不勾；换了版本集数跟着变；自己点过以后不再改', (t) async {
      final ctx = await pump(t);
      await open(t, ctx, [..._eps(1, 24), for (var i = 1; i <= 6; i++) _entry(i, tags: '[720p][HEVC][CHS&CHT]')]);
      expect((aired(t).value, ok(t)), (false, '订阅'));
      await shot(t, 'b-many');
      Future<void> resolution(String v) async {
        await t.tap(find.byKey(const ValueKey('mo-sub-resolution')));
        await t.pumpAndSettle();
        await t.tap(find.text(v).last);
        await t.pumpAndSettle();
      }

      await resolution('720p');
      expect((aired(t).value, ok(t)), (true, '订阅并下载 6 集'));
      await t.tap(find.byKey(const ValueKey('mo-sub-aired')));
      await t.pump();
      expect(aired(t).value, isFalse);
      await resolution('1080p');
      await resolution('720p');
      expect(aired(t).value, isFalse, reason: '自己去掉过');
    });

    testWidgets('放不下：不能勾，黄字写要多少、能用多少', (t) async {
      final ctx = await pump(t);
      dl.free = 18 * _gb + _gb ~/ 10;
      await open(t, ctx, _eps(1, 10));
      expect(find.text('要 14.2 GB，能用的空间只有 8.1 GB'), findsOneWidget);
      expect((aired(t).value, ok(t)), (false, '订阅'));
      await t.tap(find.byKey(const ValueKey('mo-sub-aired')));
      await t.pump();
      expect(ok(t), '订阅');
      await shot(t, 'c-no-space');
    });

    testWidgets('分不出版本的写一句；全部暂停着写黄点；本机都有了不出第一项', (t) async {
      final ctx = await pump(t);
      auto.settings.enabled = false;
      await open(t, ctx, [..._eps(1, 10), _entry(5, tags: '[1080p][AVC][CHS&CHT]'), _entry(7, tags: '[1080p][AVC][CHS&CHT]')]);
      expect(find.text('第 5、7 集有多个版本，订阅后再选'), findsOneWidget);
      expect(ok(t), '订阅并下载 8 集');
      expect(t.getSize(find.byKey(const ValueKey('mo-sub-aired'))).height, 84);
      expect(find.text('自动下载已全部暂停，在「下载 → 订阅」恢复后生效'), findsOneWidget);
      await shot(t, 'd-picks-paused');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(result, isNull);

      subs.library = {for (var i = 1; i <= 10; i++) i.toDouble()};
      await open(t, ctx, _eps(1, 10));
      expect(find.byKey(const ValueKey('mo-sub-aired')), findsNothing);
      expect(ok(t), '订阅');
    });

    testWidgets('页上只列了一部分：取到全部以后重算', (t) async {
      final ctx = await pump(t);
      await open(t, ctx, _eps(10, 12), loadAll: () async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return _eps(1, 12);
      });
      await t.pump(const Duration(seconds: 1));
      expect(ok(t), '订阅并下载 12 集');
    });

    testWidgets('打开自动下载：等的时候又点了一下，只问一次，也不会绕过去直接打开', (t) async {
      final ctx = await pump(t);
      subs.entries = _eps(1, 10);
      final gate = Completer<void>();
      subs.wait = gate.future;
      final first = moEnableAuto(ctx, subs, sub, auto);
      expect(await moEnableAuto(ctx, subs, sub, auto), isFalse);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mo-auto-enable-aired')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mo-auto-enable-cancel')));
      await t.pumpAndSettle();
      expect(await first, isFalse);
      expect(subs.auto, isEmpty);
    });

    testWidgets('打开自动下载：作品名末尾带数字的合集不算一集，也不跟着下', (t) async {
      final ctx = await pump(t);
      MoFeedEntry one(String title) => MoFeedEntry(
          item: MoFeedItem(title: title, guid: title, torrentUrl: 'https://mikan.example.test/${title.hashCode}.torrent', size: _gb, published: DateTime.utc(2026, 10, 1)),
          release: moReleaseOfTitle(title));
      subs.entries = [
        one('[Group] Show 88 - 01 [1080p]'),
        one('[Group] Show 88 - 02 [1080p]'),
        one('[Group] Show 88 [01-12 合集][1080p]'),
      ];
      final done = moEnableAuto(ctx, subs, sub, auto);
      await t.pumpAndSettle();
      expect(find.text('下载已出的 2 集'), findsOneWidget);
      expect(find.textContaining('第 1–2 集 · 2.0 GB'), findsOneWidget);
      await t.tap(find.text('打开并下载 2 集'));
      await t.pumpAndSettle();
      expect(await done, isTrue);
      expect(subs.downloaded, [1, 2]);
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
    });

    testWidgets('打开自动下载：有本机没有的先问；取消不动；没有可下的直接打开', (t) async {
      final ctx = await pump(t);
      subs.entries = _eps(1, 10);
      subs.library = {for (var i = 1; i <= 9; i++) i.toDouble()};
      Future<bool>? done;
      Future<void> enable() async {
        done = moEnableAuto(ctx, subs, sub, auto);
        await t.pumpAndSettle();
      }

      await enable();
      expect(find.text('打开自动下载 · 群青调律师'), findsOneWidget);
      expect(find.text('下载已出的 1 集'), findsOneWidget);
      expect(find.text('第 10 集 · 1.4 GB · 本机已有 9 集'), findsOneWidget);
      expect(find.text('之后的新集自动下载，每轮最多 2 条，累计最多 30 条'), findsOneWidget);
      await shot(t, 'e-enable');
      await t.tap(find.byKey(const ValueKey('mo-auto-enable-cancel')));
      await t.pumpAndSettle();
      expect((await done, subs.auto.length), (false, 0));

      await enable();
      await t.tap(find.text('打开并下载 1 集'));
      await t.pumpAndSettle();
      expect(await done, isTrue);
      expect(subs.auto, [true]);
      expect(subs.downloaded, [10]);
      expect(find.text('已添加 1 个任务'), findsOneWidget);
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();

      subs.library = {for (var i = 1; i <= 10; i++) i.toDouble()};
      await enable();
      expect(find.text('打开自动下载 · 群青调律师'), findsNothing);
      expect(await done, isTrue);
      expect(subs.auto, [true, true]);
    });
  });
}
