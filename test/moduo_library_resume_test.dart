import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/home/mo_home_view.dart';
import 'package:nipaplay/moduo/library/mo_library_overview.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_resume.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_play_progress_store.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 概览「接着看」读摩多自己存的进度：认出的番同一集只出一条，不管从几个来源、几个版本看过；点了打开最后
/// 看的那个文件。
const _local = MoSourceRef(MoSourceKind.local, 'D:/anime');
const _nas = MoSourceRef(MoSourceKind.webdav, 'nas');

MoSubjectFile _f(MoSourceRef s, String rel, int ep, double n) => MoSubjectFile(
      source: s,
      relPath: rel,
      dirPath: 'X',
      name: rel.split('/').last,
      locator: s.kind == MoSourceKind.local ? 'D:/anime/$rel' : '/$rel',
      playablePath: s.kind == MoSourceKind.local ? 'D:/anime/$rel' : 'webdav://nas/$rel',
      episodeId: ep,
      episodeNumber: n,
    );

MoProgressRow _r(int ep, {required int pos, bool done = false, required DateTime at, required MoSubjectFile from}) => MoProgressRow(
    key: 'ep:$ep', positionMs: pos, durationMs: 1440000, completed: done, updatedAt: at, lastSource: from.source.key, lastRel: from.relPath);

void main() {
  final t0 = DateTime(2026, 11, 26, 20);
  final l3 = _f(_local, 'X/[甲] X - 03.mkv', 103, 3);
  final w3 = _f(_nas, 'X/[甲] X - 03.mkv', 103, 3);
  final l4 = _f(_local, 'X/[甲] X - 04.mkv', 104, 4);
  final w4 = _f(_nas, 'X/[甲] X - 04.mkv', 104, 4);

  group('哪一集', () {
    test('同一集本机看一半、WebDAV 上又看了一点：一条，打开最后看的 WebDAV 那个，进度是后一次的', () {
      final r = moSubjectResume(MoSubjectProgress(files: [l3, w3, l4, w4], rows: {103: _r(103, pos: 800000, at: t0, from: w3)}));
      expect(r!.file.playablePath, w3.playablePath);
      expect(r.isNext, isFalse);
      expect(r.row!.progress, closeTo(800000 / 1440000, 0.001));
    });

    test('最近那集看完了：下一集，挑和上次同一个来源的文件；标了看过也算看完', () {
      final r = moSubjectResume(MoSubjectProgress(files: [l3, w3, l4, w4], rows: {103: _r(103, pos: 1440000, done: true, at: t0, from: w3)}));
      expect((r!.file.playablePath, r.isNext), (w4.playablePath, true));
      final m = moSubjectResume(MoSubjectProgress(files: [l3, w3, l4, w4], rows: {103: _r(103, pos: 600000, at: t0, from: l3)}, watched: {103}));
      expect((m!.file.playablePath, m.isNext), (l4.playablePath, true));
    });

    test('放不了的（在一台连不上的摩多上）：同一集有别的就用别的，都放不了还是出它', () {
      final p = MoSubjectProgress(files: [l3, w3, l4, w4], rows: {103: _r(103, pos: 1440000, done: true, at: t0, from: w3)});
      expect(moSubjectResume(p, down: (f) => f.source == _nas)!.file.playablePath, l4.playablePath);
      expect(moSubjectResume(p, down: (f) => true)!.file.playablePath, w4.playablePath);
      // 看了一半的也一样，进度照旧。
      final half = moSubjectResume(MoSubjectProgress(files: [l3, w3], rows: {103: _r(103, pos: 800000, at: t0, from: w3)}), down: (f) => f.source == _nas);
      expect((half!.file.playablePath, half.row!.positionMs), (l3.playablePath, 800000));
    });

    test('后面没有了、一集都没看过：不出', () {
      expect(moSubjectResume(MoSubjectProgress(files: [l3, l4], rows: {104: _r(104, pos: 1440000, done: true, at: t0, from: l4)})), isNull);
      expect(moSubjectResume(MoSubjectProgress(files: [l3, l4], rows: const {})), isNull);
    });
  });

  testWidgets('概览：同一集两个来源都看过，「接着看」只有一条，进度是后一次的', (tester) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        body: MoLibraryOverview(
          entries: [MoSeriesEntry(subjectId: 7, name: '某番', collection: MoCollection.doing, fileEpisodes: {3, 4}, firstSeen: 10)],
          now: t0,
          onOpenSeries: (_) {},
          historyOf: () async => const [],
          episodesOf: (_) async => null,
          progressOf: (ids) async => {
            7: MoSubjectProgress(files: [l3, w3, l4, w4], rows: {103: _r(103, pos: 800000, at: t0, from: w3)}),
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('接着看'), findsOneWidget);
    expect(find.byType(MoResumeCard), findsOneWidget);
    expect(find.byKey(ValueKey('mo-home-resume-card-${w3.playablePath}')), findsOneWidget);
    expect(find.textContaining('第 3 集'), findsWidgets);
    expect(find.textContaining('13:20'), findsOneWidget, reason: '看到 800 秒（后一次）');
  });
}
