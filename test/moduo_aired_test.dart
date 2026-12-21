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
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';

import 'moduo_shot_dir.dart';

/// 订阅时、打开自动下载时一起下载已出的几集。设 `MODUO_SHOTS_DIR` 时把每个状态存成图。
const int _gb = 1 << 30;
final _shotsDir = moShotDir('MODUO_SHOTS_DIR');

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
      expect((some.count, some.have, some.line), (7, 3, '第 4–10 集 · 9.9 GB · 已有 3 集'));
      expect(of([_entry(1), _entry(2, size: null)]).line, '第 1–2 集 · 约 1.4 GB');
      expect(of([_entry(1, size: null)]).line, '第 1 集');
      expect(of(_eps(1, 3), library: {1, 2, 3}).isEmpty, isTrue);
      expect(of(const []).isEmpty, isTrue);
    });

    test('看过的不算要下的，也不算已有', () {
      final chapters = [for (var i = 1; i <= 12; i++) MoBgmEpisode(id: i, type: 0, sort: i.toDouble(), ep: i.toDouble())];
      MoAired run(Set<int> watched, {Set<int> have = const {}}) => MoAired.of(
          moEvaluateRule(rule, _eps(1, 10), library: MoLibraryEpisodes(episodeIds: have, chapters: chapters, watchedIds: watched)));
      expect(run({1, 2, 3}).line, '第 4–10 集 · 9.9 GB');
      expect(run({1, 2, 3}, have: {3, 4}).line, '第 5–10 集 · 8.5 GB · 已有 2 集');
      expect(run({for (var i = 1; i <= 10; i++) i}).isEmpty, isTrue);
    });

    test('同一集有几个版本的只算一次；几个组合起来，都发了的算在前面那个组上', () {
      final a = of([..._eps(1, 10), _entry(5, tags: '[1080p][AVC][CHS&CHT]'), _entry(7, tags: '[1080p][AVC][CHS&CHT]')]);
      expect((a.count, a.line), (10, '第 1–10 集 · 14.2 GB'));
      final m = MoAired.merge([of(_eps(3, 6)), of(_eps(1, 8)), of(const [])]);
      expect([for (final e in m.all.entries) e.episode], [for (var i = 1; i <= 8; i++) i]);
      expect([for (final p in m.parts) [for (final e in p.entries) e.episode]], [[3, 4, 5, 6], [1, 2, 7, 8], <double>[]]);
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

    testWidgets('打开自动下载：等的时候又点了一下，只问一次，也不会绕过去直接打开', (t) async {
      final ctx = await pump(t);
      subs.entries = _eps(1, 10);
      final gate = Completer<void>();
      subs.wait = gate.future;
      final first = moEnableAuto(ctx, subs, [sub], auto);
      expect(await moEnableAuto(ctx, subs, [sub], auto), isFalse);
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
      final done = moEnableAuto(ctx, subs, [sub], auto);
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
        done = moEnableAuto(ctx, subs, [sub], auto);
        await t.pumpAndSettle();
      }

      await enable();
      expect(find.text('打开自动下载 · 群青调律师'), findsOneWidget);
      expect(find.text('下载已出的 1 集'), findsOneWidget);
      expect(find.text('第 10 集 · 1.4 GB · 已有 9 集'), findsOneWidget);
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
