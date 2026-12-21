import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/series/mo_episode_state.dart';

// 一集是什么状态、一部番画哪几集、什么算完结、下到百分之几。

final now = DateTime(2026, 11, 23, 10);

/// [n] 集，第 1 集 [first] 放送，一周一集；章节 id 是 100 + 集号，连着上一季数的号加 [offset]。
List<MoBgmEpisode> chapters(int n, {String first = '2026-10-03', int offset = 0, bool dated = true}) {
  final d = DateTime.parse('${first}T00:00:00Z');
  return [
    for (var i = 1; i <= n; i++)
      MoBgmEpisode(
        id: 100 + i,
        type: 0,
        sort: (i + offset).toDouble(),
        ep: i.toDouble(),
        nameCn: '标题 $i',
        airdate: dated ? d.add(Duration(days: 7 * (i - 1))).toIso8601String().substring(0, 10) : '',
      ),
  ];
}

MoSubjectFile file(int? id, {double? ep, String name = 'a.mkv', MoSourceKind kind = MoSourceKind.local}) => MoSubjectFile(
      source: MoSourceRef(kind, 's'),
      relPath: name,
      dirPath: '',
      name: name,
      locator: name,
      playablePath: name,
      episodeId: id,
      nameEpisode: ep,
    );

MoQbitTorrent task(double? ep, {double progress = 0.45, String state = 'downloading', int speed = 1000, int done = -1, String name = '', String? hash}) =>
    MoQbitTorrent(
      hash: hash ?? 'h$ep$state$progress',
      name: name.isEmpty ? '[组] 某番 - ${ep?.toInt()} [1080p]' : name,
      state: state,
      progress: progress,
      dlspeed: speed,
      completionOn: done,
      tags: ['moduo', 'bgm:1', if (ep != null) 'ep:${ep.toInt()}'],
    );

MoReleasedEpisodes released(Iterable<num> eps, {DateTime? at}) => MoReleasedEpisodes({for (final e in eps) e.toDouble(): at});

Map<double, MoEpState> states(MoEpisodeBoard b) => {for (final c in b.mains) c.number: c.state};

void main() {
  group('一集的状态', () {
    MoEpisodeBoard week8({List<MoReleasedEpisodes>? out, DateTime? at}) => moEpisodeBoard(
          chapters: chapters(13),
          now: at ?? now,
          total: 13,
          files: [for (final i in [1, 2, 3, 4]) file(100 + i)],
          tasks: [
            task(6, state: 'error', speed: 0),
            task(7),
            task(8, progress: 0, state: 'queuedDL', speed: 0),
          ],
          released: out ?? [released([1, 2, 3, 4, 6, 7, 8])],
          watchedIds: {101, 102},
          epStatus: 2,
          doing: true,
          progressOf: (id, _) => id == 103 ? const MoEpProgress(positionMs: 750000, durationMs: 1500000) : null,
        );

    test('放送到第 8 集：看完、看到一半、未看、没有文件、出错、下载中、排队、待更新', () {
      final b = week8();
      expect(states(b), {
        1: MoEpState.watched,
        2: MoEpState.watched,
        3: MoEpState.partial,
        4: MoEpState.unwatched,
        5: MoEpState.missing,
        6: MoEpState.error,
        7: MoEpState.loading,
        8: MoEpState.loading,
        for (var i = 9; i <= 13; i++) i.toDouble(): MoEpState.pending,
      });
      final c = {for (final x in b.cells) x.number: x};
      expect(c[3]!.seen, 0.5);
      expect(c[4]!.isNew, isTrue);
      expect(c[7]!.loaded, 0.45);
      expect(c[7]!.live, isTrue);
      expect(c[8]!.load, MoEpLoad.queued);
      expect(c[8]!.live, isFalse);
      expect(moEpPercent(b.mains), 55);
      expect(moEpSummary(b.mains), '已有 4 集，正在下第 7、8 集，没有第 5 集，第 6 集下载出错');
    });

    test('停上去那一句', () {
      final c = {for (final x in week8().cells) x.number: x};
      expect(MoEpText.hint(c[1]!), '第 1 集 标题 1 · 已看完');
      expect(MoEpText.hint(c[3]!), '第 3 集 标题 3 · 看到 12:30');
      expect(MoEpText.hint(c[4]!), '第 4 集 标题 4 · 新');
      expect(MoEpText.hint(c[6]!), '第 6 集 标题 6 · 下载出错');
      expect(MoEpText.hint(c[7]!), '第 7 集 标题 7 · 下载中 45%');
      expect(MoEpText.hint(c[9]!), '第 9 集 标题 9 · 11 月 28 日放送');
      expect(MoEpText.hint(const MoEpisodeCell(number: 7, state: MoEpState.loading, loaded: 0.45)), '第 7 集 下载中 45%');
      expect(MoEpText.hint(const MoEpisodeCell(number: 1, state: MoEpState.gone)), '第 1 集 看完，没有文件');
      expect(MoEpText.hint(const MoEpisodeCell(number: 1150, state: MoEpState.pending)), '第 1150 集 待更新');
      expect(MoEpText.hint(const MoEpisodeCell(number: 2, state: MoEpState.loading, loaded: 0.45, load: MoEpLoad.paused)), '第 2 集 已暂停 45%');
    });

    test('放送了、订的组还没发：待更新，不算进百分比；放送当天 0 点起就算放送了', () {
      final b = week8(out: [released([1, 2, 3, 4, 6, 7])], at: DateTime(2026, 11, 28, 0, 1));
      // 第 9 集 11 月 28 日放送，组只发到第 7 集；第 8 集有任务，照写下载中。
      expect(states(b)[8], MoEpState.loading);
      expect(states(b)[9], MoEpState.pending);
      final c9 = b.of('ep:9')!;
      expect(c9.aired, isTrue);
      expect(MoEpText.hint(c9), '第 9 集 标题 9 · 待更新');
      expect(moEpPercent(b.mains), 55);
      expect(moEpSummary(b.mains), endsWith('第 6 集下载出错，第 9 集待更新'));
      // 后面的集发了、它没发：不是还没发，是没有。
      expect(states(b)[5], MoEpState.missing);
    });

    test('没订阅，或者订阅源还没取到过：放送了就是没有文件', () {
      final b = moEpisodeBoard(chapters: chapters(13), now: now, total: 13);
      expect(b.mains.where((c) => c.state == MoEpState.missing).length, 8);
      expect(b.mains.where((c) => c.state == MoEpState.pending).length, 5);
      // 订了、一集都没发：全是待更新，没有百分比
      final w = moEpisodeBoard(chapters: chapters(13), now: now, total: 13, released: [released([])]);
      expect(w.mains.every((c) => c.state == MoEpState.pending), isTrue);
      expect(moEpPercent(w.mains), isNull);
    });

    test('有文件：哪个来源里有都算', () {
      final b = moEpisodeBoard(chapters: chapters(3), now: now, files: [file(101, kind: MoSourceKind.moduo)]);
      expect(states(b)[1], MoEpState.unwatched);
    });

    test('看过没有文件：写看完，算进百分比', () {
      final b = moEpisodeBoard(
          chapters: chapters(13, first: '2026-04-04'), now: now, total: 13, files: [for (var i = 4; i <= 13; i++) file(100 + i)], watchedIds: {101, 102, 103});
      expect(states(b)[1], MoEpState.gone);
      expect(moEpPercent(b.mains), 100);
      expect(moEpSummary(b.mains), '已有 10 集，看过没有文件 3 集');
      expect(moEpSummary(b.mains.where((c) => c.number > 3)), '10 集都有了');
    });

    test('文件不见了：以前下完过的不算出错，看过的是看完没有文件', () {
      final b = moEpisodeBoard(
        chapters: chapters(4),
        now: now,
        tasks: [
          task(1, state: 'missingFiles', progress: 0, speed: 0, done: 1797638814),
          task(2, state: 'missingFiles', progress: 0, speed: 0, done: 1797638814),
          task(3, state: 'missingFiles', progress: 0, speed: 0),
        ],
        watchedIds: {101},
      );
      expect(states(b), {1: MoEpState.gone, 2: MoEpState.missing, 3: MoEpState.error, 4: MoEpState.missing});
    });

    test('校验、移动文件：下完过的是有文件，没下完的是下载中、不动', () {
      final b = moEpisodeBoard(chapters: chapters(2), now: now, tasks: [
        task(1, state: 'checkingUP', progress: 0.3, speed: 0, done: 1797638814),
        task(2, state: 'checkingDL', progress: 0.3, speed: 0),
      ]);
      expect(states(b), {1: MoEpState.unwatched, 2: MoEpState.loading});
      expect(b.of('ep:2')!.live, isFalse);
    });

    test('刚下完、还没入库：先写下载中，不闪一下没有文件；入库要不了这么久的就是没有文件', () {
      final t = task(1, state: 'stalledUP', progress: 1, speed: 0, done: 1797638814);
      MoEpisodeCell at(bool arriving) => moEpisodeBoard(chapters: chapters(1), now: now, tasks: [t], arriving: (_) => arriving).mains.single;
      expect(at(true).state, MoEpState.loading);
      expect(at(true).loaded, 1);
      expect(at(true).live, isFalse);
      expect(at(false).state, MoEpState.missing);
    });

    test('没人做种、几天没进度：照旧是下载中，不动', () {
      final c = moEpisodeBoard(chapters: chapters(1), now: now, tasks: [task(1, state: 'stalledDL', speed: 0)]).mains.single;
      expect(c.state, MoEpState.loading);
      expect(c.live, isFalse);
    });

    test('同一集一个出错、一个在下：写在下的那个', () {
      final c = moEpisodeBoard(chapters: chapters(1), now: now, tasks: [task(1, state: 'error'), task(1, progress: 0.2)]).mains.single;
      expect(c.state, MoEpState.loading);
      expect(c.loaded, 0.2);
    });

    test('合集的任务算到它带着的每一集，进度是整个任务的；范围认不出来的不算', () {
      final b = moEpisodeBoard(chapters: chapters(6), now: now, files: [file(101)], tasks: [
        task(1, name: '[组] 某番 [01-04 合集][1080p]', progress: 0.5),
      ]);
      expect(states(b), {
        1: MoEpState.unwatched,
        for (var i = 2; i <= 4; i++) i.toDouble(): MoEpState.loading,
        5: MoEpState.missing,
        6: MoEpState.missing,
      });
      expect(b.of('ep:3')!.loaded, 0.5);
      final u = moEpisodeBoard(chapters: chapters(6), now: now, tasks: [task(1, name: '[组] 某番 [合集][1080p]')]);
      expect(u.mains.every((c) => c.state == MoEpState.missing), isTrue);
    });

    test('还没放送的提前发了：不再是虚线', () {
      final b = moEpisodeBoard(chapters: chapters(13), now: now, released: [released([for (var i = 1; i <= 9; i++) i])]);
      expect(states(b)[9], MoEpState.missing);
      expect(states(b)[10], MoEpState.pending);
    });
  });

  group('完结', () {
    MoCompletion at(int days, {int total = 12, int listed = 12, bool dated = true, DateTime? out, DateTime? beyond}) {
      final list = chapters(listed, dated: dated);
      final last = DateTime(2026, 10, 3 + 7 * (listed - 1));
      return moCompletionOf(
          total: total, chapters: list, now: DateTime(last.year, last.month, last.day + days, 1), lastReleased: out, beyondReleased: beyond);
    }

    test('填了总集数、章节也列够：最后一集放送就写已完结，满 14 天方块才按完结画', () {
      expect(at(-1).finished, isFalse);
      expect(at(0).finished, isTrue);
      expect(at(0).ended, isFalse);
      expect(at(13).ended, isFalse);
      expect(at(14).ended, isTrue);
    });

    test('章节没列够：不一直等，有日期的最晚一集满 30 天也算', () {
      for (final (days, done) in [(0, false), (29, false), (30, true)]) {
        final c = at(days, total: 13);
        expect((c.finished, c.ended), (done, done), reason: '$days 天');
      }
    });

    test('没填总集数：满 30 天，两条一起变', () {
      expect((at(29, total: 0).finished, at(29, total: 0).ended), (false, false));
      expect((at(30, total: 0).finished, at(30, total: 0).ended), (true, true));
    });

    test('最后一集没有日期：看有日期的最晚一集，再看最早有人发它的那天，都等 30 天', () {
      final half = [...chapters(6), for (final e in chapters(12, dated: false).skip(6)) e];
      MoCompletion on(DateTime t, {List<MoBgmEpisode>? list, DateTime? out}) =>
          moCompletionOf(total: 12, chapters: list ?? half, now: t, start: DateTime(2026, 10, 3), lastReleased: out);
      expect(on(DateTime(2026, 12, 6)).finished, isFalse); // 第 6 集是 11 月 7 日
      expect(on(DateTime(2026, 12, 7)).ended, isTrue);
      final none = chapters(12, dated: false);
      expect(on(DateTime(2026, 11, 30), list: none, out: DateTime(2026, 11, 1)).finished, isFalse);
      final c = on(DateTime(2026, 12, 1), list: none, out: DateTime(2026, 11, 1));
      expect((c.finished, c.ended), (true, true));
    });

    test('一个日期都没有：按开播日期估；开播日期也没有，或者还没开播的不写', () {
      MoCompletion on(DateTime t, {int total = 12, int listed = 12, DateTime? start}) =>
          moCompletionOf(total: total, chapters: chapters(listed, dated: false), now: t, start: start ?? DateTime(2026, 1, 1));
      // 12 集：12 周加两周，过了才算。
      expect(on(DateTime(2026, 1, 1 + 98)).finished, isFalse);
      expect((on(DateTime(2026, 1, 1 + 99)).finished, on(DateTime(2026, 1, 1 + 99)).ended), (true, true));
      // 没填集数按 12 集。
      expect(on(DateTime(2026, 1, 1 + 98), total: 0, listed: 3).finished, isFalse);
      expect(on(DateTime(2026, 1, 1 + 99), total: 0, listed: 0).finished, isTrue);
      // 一集的：开播那天就是它的放送日期。
      expect((on(DateTime(2026, 1, 1), total: 1, listed: 1).finished, on(DateTime(2026, 1, 1), total: 1, listed: 1).ended), (true, false));
      expect(on(DateTime(2026, 1, 15), total: 1, listed: 1).ended, isTrue);
      expect(on(DateTime(2025, 12, 31)).finished, isNull);
      final unknown = moCompletionOf(total: 12, chapters: chapters(12, dated: false), now: now);
      expect((unknown.finished, unknown.ended), (null, false));
      final loading = moCompletionOf(total: 12, chapters: null, now: now, start: DateTime(2020, 1, 1));
      expect((loading.finished, loading.ended), (null, false), reason: '章节还没取到');
    });

    // 总集数、章节和日期都照 Bangumi 上的：老番的总集数常常比列出来的章节多一两集，剧场版大多没有放送日期。
    for (final (name, total, listed, first, start) in [
      ('命运石之门', 25, 24, '2011-04-05', '2011-04-06'),
      ('CLANNAD ～AFTER STORY～', 24, 22, '2008-10-02', '2008-10-02'),
      ('秒速5厘米', 3, 3, null, '2007-03-03'),
      ('轻音少女 剧场版', 1, 1, null, '2011-12-03'),
    ]) {
      test('老番不会一直写连载中：$name', () {
        final list = chapters(listed, first: first ?? '2000-01-01', dated: first != null);
        final b = moEpisodeBoard(chapters: list, now: now, total: total, start: DateTime.parse(start), released: [released([1])]);
        expect((b.completion.finished, b.completion.ended), (true, true));
        expect(states(b).values.toSet(), {MoEpState.missing}, reason: '没有文件时不画成待更新');
        expect(b.aired, hasLength(listed));
      });
    }

    test('在播的、章节只占了 12 集的位：第 12 集放送满 30 天前都是连载中', () {
      MoEpisodeBoard on(DateTime t) => moEpisodeBoard(chapters: chapters(12), now: t, start: DateTime(2026, 10, 3));
      expect(on(now).completion.finished, isFalse);
      expect(states(on(now))[9], MoEpState.pending);
      expect(on(DateTime(2026, 12, 19 + 29)).completion.finished, isFalse);
      expect(on(DateTime(2026, 12, 19 + 30)).completion.finished, isTrue);
    });

    test('算完结以后又出了新的一集：两条都变回去', () {
      final c = at(40, beyond: DateTime(2026, 10, 3 + 7 * 11 + 39));
      expect((c.finished, c.ended), (false, false));
    });

    test('完结以后没有待更新', () {
      final b = moEpisodeBoard(chapters: chapters(13, first: '2026-04-04'), now: now, total: 13, released: [released([1, 2])]);
      expect(b.completion.ended, isTrue);
      expect(b.mains.every((c) => c.state == MoEpState.missing), isTrue);
    });
  });

  group('画哪几集', () {
    test('什么都没有：一块也不画', () {
      final b = moEpisodeBoard(chapters: null, now: now);
      expect(b.cells, isEmpty);
      expect(moEpPercent(b.cells), isNull);
      expect(moEpSummary(b.cells), '');
    });

    test('没有章节、出了 3 集：从第 1 集画到最新那一集，81%', () {
      final b = moEpisodeBoard(
          chapters: null, now: now, files: [file(null, ep: 1), file(null, ep: 2)], tasks: [task(3)], released: [released([1, 2, 3])]);
      expect(states(b), {1: MoEpState.unwatched, 2: MoEpState.unwatched, 3: MoEpState.loading});
      expect(moEpPercent(b.mains), 81);
      expect(b.hasChapters, isFalse);
    });

    test('没有章节、中间缺的是没有文件，后面不画虚线', () {
      final b = moEpisodeBoard(chapters: null, now: now, files: [file(null, ep: 5)], released: [released([3])]);
      expect(states(b), {for (var i = 1; i <= 4; i++) i.toDouble(): MoEpState.missing, 5: MoEpState.unwatched});
    });

    test('没有章节、文件名里也没有集号：一个文件一集；同一集几个文件算一集', () {
      final b = moEpisodeBoard(chapters: null, now: now, files: [file(null, name: 'b.mkv'), file(null, name: 'a.mkv')]);
      expect([for (final c in b.cells) c.files.single.name], ['a.mkv', 'b.mkv']);
      final same = moEpisodeBoard(chapters: null, now: now, files: [file(null, ep: 1, name: 'x'), file(null, ep: 1, name: 'y')]);
      expect(same.cells.single.files.length, 2);
    });

    test('章节只列到 12、第 13 集出了：多画一块，没有集名；最多多 3 集', () {
      final b = moEpisodeBoard(chapters: chapters(12, first: '2026-08-15'), now: now, total: 12, files: [file(null, ep: 13)], released: [released([13, 14])]);
      expect(b.mains.length, 14);
      expect(states(b)[13], MoEpState.unwatched);
      expect(states(b)[14], MoEpState.missing);
      expect(MoEpText.hint(b.mains.last), '第 14 集 没有文件');
      // 第 40 集多半是认错了
      expect(moEpisodeBoard(chapters: chapters(12), now: now, files: [file(null, ep: 40)]).mains.length, 12);
      // 对得上章节的号、识别时却没对上章节的，留给「其他文件」
      expect(moEpisodeBoard(chapters: chapters(12), now: now, files: [file(null, ep: 3)]).mains[2].files, isEmpty);
    });

    test('第二季接着上一季数：两个号都认，不多出一块', () {
      final ch = chapters(12, first: '2026-08-15', offset: 12);
      final b = moEpisodeBoard(chapters: ch, now: now, tasks: [task(13)], released: [released([for (var i = 13; i <= 22; i++) i])]);
      expect(b.mains.length, 12);
      expect(states(b)[1], MoEpState.loading);
      expect(states(b)[10], MoEpState.missing);
      expect(states(b)[11], MoEpState.pending);
      // 第 25 集是这一季的第 13 集
      expect(MoEpNumbers(ch).resolve(25), 13);
      // 同一个组发过「1」的，「13」是这一季自己的第 13 集
      expect(MoEpNumbers(ch).resolve(13), 1);
      expect(MoEpNumbers(ch).resolve(13, same: {1, 2, 13}), 13);
    });

    test('没有放送日期的集：它自己或者后面的集有人发过就算放送了，都没有是虚线', () {
      final b = moEpisodeBoard(chapters: chapters(6, dated: false), now: now, released: [released([1, 2, 4])]);
      expect(states(b), {
        for (var i = 1; i <= 4; i++) i.toDouble(): MoEpState.missing,
        5: MoEpState.pending,
        6: MoEpState.pending,
      });
      expect(b.aired.length, 4);
    });

    test('SP 有文件才画，排在正片后面，不算进百分比', () {
      final ch = [...chapters(2), const MoBgmEpisode(id: 900, type: 1, sort: 1, nameCn: '特别篇'), const MoBgmEpisode(id: 901, type: 1, sort: 2)];
      final b = moEpisodeBoard(chapters: ch, now: now, files: [file(101), file(900)]);
      expect([for (final c in b.cells) c.label], ['1', '2', 'SP1']);
      expect(moEpPercent(b.cells), 50);
      expect(MoEpText.hint(b.cells.last), 'SP1 特别篇');
    });
  });

  group('百分比和那一句', () {
    List<MoEpisodeCell> cells(int n, Map<int, MoEpisodeCell> other) =>
        [for (var i = 1; i <= n; i++) other[i] ?? MoEpisodeCell(number: i.toDouble(), state: MoEpState.unwatched)];

    test('往下取整：148 集有 146 集、最后一集下到 45% 是 98%；差一点不写 100%', () {
      final l = cells(148, {
        58: const MoEpisodeCell(number: 58, state: MoEpState.missing),
        148: const MoEpisodeCell(number: 148, state: MoEpState.loading, loaded: 0.45),
      });
      expect(moEpPercent(l), 98);
      expect(moEpPercent(cells(3000, {7: const MoEpisodeCell(number: 7, state: MoEpState.missing)})), 99);
      expect(moEpPercent(cells(1, {1: const MoEpisodeCell(number: 1, state: MoEpState.loading, loaded: 0.58)})), 58);
      expect(moEpPercent(cells(1, {1: const MoEpisodeCell(number: 1, state: MoEpState.loading, loaded: 1)})), 99);
    });

    test('集号：三集以上连着才并，最多写五段', () {
      expect(moEpRanges([5, 6, 7, 8, 9]), '第 5–9 集');
      expect(moEpRanges([7, 8]), '第 7、8 集');
      expect(moEpRanges([1, 3, 4, 5, 12.5]), '第 1、3–5、12.5 集');
      expect(moEpRanges([88, 203, 391, 512, 700, 829, 1013]), '第 88、203、391、512、700 集等 7 集');
    });
  });

  group('一遍遍算（MoEpisodeBoards）', () {
    final chapters = [
      for (var i = 1; i <= 20; i++) MoBgmEpisode(id: 100 + i, type: 0, sort: i.toDouble(), ep: i.toDouble(), nameCn: '第 $i 封信', airdate: i <= 10 ? '2026-10-01' : ''),
    ];
    MoSubjectFile f(int ep) => MoSubjectFile(
        source: const MoSourceRef(MoSourceKind.local, 'D'),
        relPath: '$ep.mkv',
        dirPath: '',
        name: '$ep.mkv',
        locator: '$ep.mkv',
        playablePath: '$ep.mkv',
        size: 1,
        episodeId: 100 + ep,
        episodeNumber: ep.toDouble());
    MoQbitTorrent t(int ep, double progress, {String state = 'downloading'}) => MoQbitTorrent.fromJson(
        'h$ep', {'name': '[组] 测试 - $ep [1080p]', 'state': state, 'progress': progress, 'dlspeed': 1, 'tags': 'moduo,bgm:1,ep:$ep'});
    final now = DateTime(2026, 11, 15, 20);
    String show(MoEpisodeBoard b) => [for (final c in b.cells) '${c.key} ${c.state.name} ${c.load?.name} ${c.loaded} ${c.seen} ${c.aired} ${c.live} ${c.isNew}'].join('\n');

    test('什么都没变就是同一个；进度变了只换有任务的那几集，别的还是原来那个对象', () {
      final boards = MoEpisodeBoards();
      final files = [for (var i = 1; i <= 8; i++) f(i)];
      const marks = <int>{101, 102};
      MoEpisodeBoard go(List<MoQbitTorrent> tasks) =>
          boards.build(chapters: chapters, now: now, files: files, tasks: tasks, watchedIds: marks, doing: true, start: DateTime(2026, 10));
      final idle = go(const []);
      expect(identical(go(const []), idle), isTrue);
      final a = go([t(9, 0.1)]), b = go([t(9, 0.2)]);
      for (var i = 0; i < a.cells.length; i++) {
        expect(identical(a.cells[i], b.cells[i]), i != 8, reason: '第 ${i + 1} 集');
      }
      expect((a.cells[8].loaded, b.cells[8].loaded), (0.1, 0.2));
      expect(identical(go(const []), go(const [])), isTrue, reason: '下完了回到原来的样子');
    });

    test('换着来算的和重新算的一样：文件、记录、看到哪儿、后面的集开始下（没有日期的集跟着算放送了）', () {
      final boards = MoEpisodeBoards();
      var files = [f(1), f(2)];
      var marks = <int>{101};
      var tasks = <MoQbitTorrent>[];
      var history = <int, MoEpProgress>{};
      var released = [MoReleasedEpisodes({1: null, 2: null, 3: null})];
      void check(String what) {
        MoEpProgress? progress(int? id, List<MoSubjectFile> files) => history[id];
        final same = boards.build(
            chapters: chapters, now: now, total: 20, files: files, tasks: tasks, released: released, watchedIds: marks, progressOf: progress, progressKey: [history]);
        final fresh = moEpisodeBoard(
            chapters: chapters, now: now, total: 20, files: files, tasks: tasks, released: released, watchedIds: marks, progressOf: progress);
        expect(show(same), show(fresh), reason: what);
        expect(same.completion.finished, fresh.completion.finished, reason: what);
      }

      check('开始');
      tasks = [t(3, 0.1)];
      check('第 3 集在下');
      tasks = [t(3, 0.5), t(15, 0)];
      check('第 15 集也在下：11 到 15 都算放送了');
      files = [...files, f(3)];
      tasks = [t(3, 1, state: 'stalledUP'), t(15, 0)];
      check('第 3 集下完入库');
      tasks = [];
      check('第 15 集的任务删了');
      marks = {101, 102};
      check('标了看过');
      history = {103: const MoEpProgress(positionMs: 60000, durationMs: 1440000)};
      check('第 3 集看了一分钟');
      released = [MoReleasedEpisodes({1: null, 2: null, 3: null, 12: null})];
      check('组发了第 12 集');
    });
  });
}
