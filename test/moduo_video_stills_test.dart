import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_folder_views.dart';
import 'package:nipaplay/moduo/library/mo_video_stills.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:path/path.dart' as p;

/// 来源目录中、大图标的视频截图：一次只起一个 moduo-thumb、滚出视野就不要了、按 路径 + 大小 + 修改时间 缓存、
/// 截不出来记 .fail、超时这次不再试、缓存满了删最旧的。moduo-thumb 用假的（照参数里的 --o 写文件、给退出码）。
class _FakeJob implements MoStillJob {
  _FakeJob(this.args);
  final List<String> args;
  final Completer<int> done = Completer<int>();
  bool killed = false;

  String get out => args.firstWhere((a) => a.startsWith('--o=')).substring(4);
  String get file => args.last;

  /// 写出截图、以 [code] 退出。
  void finish({int code = 0, bool write = true}) {
    if (write) File(out).writeAsBytesSync([1, 2, 3]);
    if (!done.isCompleted) done.complete(code);
  }

  @override
  Future<int> get exitCode => done.future;

  @override
  void kill() {
    killed = true;
    if (!done.isCompleted) done.complete(1);
  }
}

void main() {
  late Directory tmp;
  late List<_FakeJob> jobs;

  MoVideoStills make({String? exe = 'moduo-thumb.exe', Duration timeout = const Duration(seconds: 20), int max = 4000, int keep = 3000}) =>
      MoVideoStills(
        dir: () async => Directory(p.join(tmp.path, 'stills')),
        exe: () => exe,
        launch: (exe, args) async {
          final j = _FakeJob(args);
          jobs.add(j);
          return j;
        },
        timeout: timeout,
        maxFiles: max,
        keepFiles: keep,
      );

  MoStillSource src(String name, {int size = 100, int mtime = 1}) =>
      MoStillSource(path: p.join(tmp.path, name), size: size, modifiedMs: mtime);

  // 缓存目录是真读盘（异步），先等它读完再让排着的回调跑完
  Future<void> settle([MoVideoStills? s]) async {
    await s?.ready;
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('moduo-stills-test-');
    jobs = [];
  });
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('进了视野就截：参数是 18% 处一帧、宽 480 的 webp，截好后通知格子', () async {
    final s = make();
    final a = src('a.mkv');
    var told = 0;
    s.watch(a.key, () => told++);
    s.want(a);
    await settle(s);
    expect(jobs, hasLength(1));
    expect(jobs.single.args, containsAll(['--start=18%', '--frames=1', '--ovc=libwebp', '--vf=scale=w=480:h=-2', '--hwdec=no', '--audio=no']));
    expect(jobs.single.file, a.path);
    expect(p.isWithin(p.join(tmp.path, 'stills'), jobs.single.out), isTrue, reason: '写进摩多自己的目录，不写番剧目录');
    jobs.single.finish();
    await settle(s);
    expect(s.stillOf(a), p.join(tmp.path, 'stills', '${a.key}.webp'));
    expect(File(s.stillOf(a)!).existsSync(), isTrue);
    expect(told, 1);
    expect(Directory(p.join(tmp.path, 'stills')).listSync().where((e) => e.path.endsWith('.part')), isEmpty);
  });

  test('一次只起一个，前一个截完才起下一个', () async {
    final s = make();
    final a = src('a.mkv'), b = src('b.mkv'), c = src('c.mkv');
    s.want(a);
    s.want(b);
    s.want(c);
    await settle(s);
    expect(jobs, hasLength(1));
    jobs[0].finish();
    await settle(s);
    expect(jobs, hasLength(2));
    expect(jobs[1].file, b.path, reason: '按进视野的先后');
    jobs[1].finish();
    await settle(s);
    jobs[2].finish();
    await settle(s);
    expect(jobs, hasLength(3));
    expect([a, b, c].every((x) => s.stillOf(x) != null), isTrue);
  });

  test('出了视野：正在截的结束掉，排着的不截了；滚回来重新排上', () async {
    final s = make();
    final a = src('a.mkv'), b = src('b.mkv');
    s.want(a);
    s.want(b);
    await settle(s);
    s.drop(b);
    s.drop(a);
    await settle(s);
    expect(jobs[0].killed, isTrue);
    expect(jobs, hasLength(1), reason: 'b 出了视野，不起');
    expect(s.stillOf(a), isNull);
    expect(File(p.join(tmp.path, 'stills', '${a.key}.fail')).existsSync(), isFalse, reason: '被结束的不算截不出来');
    s.want(a);
    await settle(s);
    expect(jobs, hasLength(2));
    expect(jobs[1].file, a.path);
  });

  test('截不出来（退出码 2）记 .fail，下次启动也不再试', () async {
    final s = make();
    final a = src('bad.mkv');
    s.want(a);
    await settle(s);
    jobs.single.finish(code: 2, write: false);
    await settle(s);
    expect(File(p.join(tmp.path, 'stills', '${a.key}.fail')).existsSync(), isTrue);
    final again = make();
    again.want(a);
    await settle(again);
    expect(jobs, hasLength(1), reason: '有 .fail 不再起');
    expect(again.stillOf(a), isNull);
  });

  test('缓存：下次启动直接用，不起 moduo-thumb；文件大小或修改时间变了重截', () async {
    final s = make();
    final a = src('a.mkv');
    s.want(a);
    await settle(s);
    jobs.single.finish();
    await settle(s);
    final again = make();
    var told = 0;
    again.watch(a.key, () => told++);
    again.want(a);
    await settle(again);
    expect(again.launches, 0);
    expect(again.stillOf(a), isNotNull);
    expect(told, 1, reason: '缓存读进来后通知格子');
    final changed = src('a.mkv', mtime: 2);
    expect(changed.key, isNot(a.key));
    again.want(changed);
    await settle(again);
    expect(again.launches, 1);
    final bigger = src('a.mkv', size: 101);
    expect(bigger.key, isNot(a.key));
  });

  test('超时：结束掉，这次运行内不再试，不记 .fail', () async {
    final s = make(timeout: const Duration(milliseconds: 50));
    final a = src('slow.mkv');
    s.want(a);
    await settle(s);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await settle(s);
    expect(jobs.single.killed, isTrue);
    s.drop(a);
    s.want(a);
    await settle(s);
    expect(jobs, hasLength(1));
    expect(File(p.join(tmp.path, 'stills', '${a.key}.fail')).existsSync(), isFalse);
  });

  test('缓存满了删最旧的', () async {
    final dir = Directory(p.join(tmp.path, 'stills'))..createSync();
    final base = DateTime(2026, 1, 1);
    for (var i = 0; i < 12; i++) {
      final f = File(p.join(dir.path, 'k${i.toString().padLeft(2, '0')}.webp'))..writeAsBytesSync([1]);
      f.setLastModifiedSync(base.add(Duration(minutes: i)));
    }
    File(p.join(dir.path, 'left.part')).writeAsBytesSync([1]);
    final s = make(max: 10, keep: 6);
    await s.ready;
    final left = dir.listSync().map((e) => p.basename(e.path)).toList()..sort();
    expect(left, ['k06.webp', 'k07.webp', 'k08.webp', 'k09.webp', 'k10.webp', 'k11.webp'], reason: '留最新的 6 张；没写完的 .part 删掉');
  });

  test('没有 moduo-thumb.exe 时什么都不做', () async {
    final s = make(exe: null);
    s.want(src('a.mkv'));
    await settle(s);
    expect(jobs, isEmpty);
    expect(s.enabled, isFalse);
  });

  group('格子', () {
    // 服务里等的是真读盘的 future（runAsync 里读的缓存目录），它的回调在真的事件循环里跑
    Future<void> flush(WidgetTester tester) => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    late MoVideoStills before;
    setUp(() => before = MoVideoStills.instance);
    tearDown(() => MoVideoStills.instance = before);

    testWidgets('中、大图标：有截图时框里放截图（不放海报）', (tester) async {
      final s = make();
      final a = src('a.mkv');
      final dir = Directory(p.join(tmp.path, 'stills'))..createSync();
      final still = File(p.join(dir.path, '${a.key}.webp'))..writeAsBytesSync([1]);
      await tester.runAsync(() => s.ready);
      MoVideoStills.instance = s;
      for (final view in [MoFolderView.medium, MoFolderView.large]) {
        await tester.pumpWidget(MaterialApp(
          theme: MoTheme.build(Brightness.dark),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 236,
                child: MoFolderTile(
                  view: view,
                  data: MoTileData(key: 'k', kind: MoTileKind.video, name: 'a.mkv', posterPath: p.join(tmp.path, 'poster.jpg'), still: a),
                  selected: false,
                  hovered: false,
                ),
              ),
            ),
          ),
        ));
        final img = tester.widget<Image>(find.byKey(const ValueKey('mo-folder-tile-image-k')));
        expect((img.image as FileImage).file.path, still.path, reason: view.name);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('还没截好时放海报；只要视野里（上下多半屏）的，滚走了就不要了', (tester) async {
      final s = make();
      await tester.runAsync(() => s.ready);
      MoVideoStills.instance = s;
      final items = [for (var i = 0; i < 40; i++) src('v$i.mkv')];
      final controller = ScrollController();
      await tester.pumpWidget(MaterialApp(
        theme: MoTheme.build(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 236,
              height: 600,
              child: SingleChildScrollView(
                controller: controller,
                child: Column(children: [
                  for (var i = 0; i < items.length; i++)
                    MoFolderTile(
                      view: MoFolderView.large,
                      data: MoTileData(key: 'k$i', kind: MoTileKind.video, name: 'v$i.mkv', posterPath: p.join(tmp.path, 'poster.jpg'), still: items[i]),
                      selected: false,
                      hovered: false,
                    ),
                ]),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await flush(tester);
      final img = tester.widget<Image>(find.byKey(const ValueKey('mo-folder-tile-image-k0')));
      expect((img.image as FileImage).file.path, p.join(tmp.path, 'poster.jpg'), reason: '截图没好时放海报');
      final tileH = tester.getSize(find.byType(MoFolderTile).first).height;
      final firstWanted = s.wantedKeys;
      expect(firstWanted, contains(items[0].key));
      expect(firstWanted.length, lessThanOrEqualTo((600 * 2 / tileH).ceil() + 1), reason: '只要视野里加上下半屏的');
      expect(firstWanted, isNot(contains(items[39].key)));
      expect(jobs, hasLength(1), reason: '一次一个');
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      await flush(tester);
      expect(s.wantedKeys, contains(items[39].key));
      expect(s.wantedKeys, isNot(contains(items[0].key)), reason: '滚走了就不要了');
      expect(jobs.first.killed, isTrue, reason: '正在截的第一个结束掉');
      await tester.pumpWidget(const SizedBox());
      expect(s.wantedKeys, isEmpty, reason: '格子没了都不要了');
    });
  });
}
