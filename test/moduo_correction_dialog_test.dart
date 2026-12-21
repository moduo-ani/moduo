import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/settings/mo_correction_dialog.dart';
import 'package:nipaplay/utils/app_theme.dart';

import 'moduo_dialog_fit.dart';

const _subject = MoBgmSubject(id: 568244, name: '薬屋のひとりごと 第3期', nameCn: '药屋少女的呢喃 第三季', date: '2026-10-02', platform: 'TV', eps: 12);

class _FakeCorrection extends MoLibraryCorrection {
  _FakeCorrection({this.online = true})
      : super(recognition: MoLibraryRecognition(settings: MoRecognitionSettings()..debugSet(enabled: online)));

  final bool online;
  final calls = <String>[];
  List<MoCorrectionTarget> pendingItems = [];
  List<MoCorrectionTarget> unmatchedItems = [];

  @override
  bool get searchEnabled => online;

  @override
  Future<MoBgmSubject?> subject(int id) async {
    calls.add('subject:$id');
    return id == 568244 ? _subject : null;
  }

  @override
  Future<Uint8List?> posterOf(MoBgmSubject subject) async => null;

  @override
  Future<List<MoBgmSubject>> search(String keyword) async {
    if (!online) throw const MoBangumiDisabled();
    calls.add('search:$keyword');
    return [_subject];
  }

  @override
  Future<List<MoCorrectionPreview>> preview(MoCorrectionTarget target, MoBgmSubject subject,
      {int offset = 0, MoEpisodeMode mode = MoEpisodeMode.auto, int limit = 3}) async {
    return [
      for (final f in [49, 50, 51])
        MoCorrectionPreview(
          fileEpisode: f.toDouble(),
          match: f + offset >= 1 && f + offset <= 12
              ? MoRecFileMatch(
                  subjectId: subject.id,
                  subjectTitle: subject.displayName,
                  episodeId: f,
                  episodeNumber: (f + offset).toDouble(),
                  episodeTitle: f == 49 ? '蝗虫' : '')
              : null,
        ),
    ];
  }

  @override
  Future<void> assign(MoCorrectionTarget target, MoBgmSubject subject,
      {int offset = 0, MoEpisodeMode mode = MoEpisodeMode.auto}) async {
    calls.add('assign:${subject.id}:$offset:${mode.name}');
  }

  @override
  Future<void> markNotAnime(MoCorrectionTarget target) async => calls.add('notAnime:${target.groupDir}');

  @override
  Future<void> revert(MoCorrectionTarget target) async => calls.add('revert');

  @override
  Future<List<MoCorrectionTarget>> pending() async => pendingItems;

  @override
  Future<List<MoCorrectionTarget>> unmatched() async => unmatchedItems;
}

MoCorrectionTarget _target({
  MoRecState? state = MoRecState.pending,
  MoOverride? override,
  String dir = '连载中/2026年10月TV/药屋少女的呢喃 第三季',
  bool candidates = true,
  String? reason,
}) =>
    MoCorrectionTarget(
      source: const MoSourceRef(MoSourceKind.webdav, 'conn-1', label: '客厅 NAS'),
      groupDir: dir,
      files: [
        for (final i in [49, 50, 51])
          MoRecFile(relPath: 'x/Kusuriya - $i.mkv', episode: i.toDouble(), kind: 'episode'),
      ],
      state: state,
      candidates: candidates ? const [(id: 568244, name: '药屋少女的呢喃 第三季', score: 0.7)] : const [],
      override: override,
      reason: reason,
    );

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme(), home: Scaffold(body: Center(child: child))));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, Finder select, String label) async {
  await tester.ensureVisible(select);
  await tester.tap(select);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(MenuItemButton), matching: find.text(label)));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
  // 预览在 250 毫秒的计时器之后跑。
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('这是哪部：候选、「自己指定」算出偏移、对不上的集数、保存', (tester) async {
    final c = _FakeCorrection();
    await _pump(tester, MoCorrectionDialog(target: _target(), correction: c));
    expect(find.text('指定番剧'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-dialog-close')), findsOneWidget);
    expect(find.text('当前：待确认'), findsOneWidget);
    expect(find.textContaining('客厅 NAS'), findsOneWidget);
    expect(find.textContaining('2026 · TV · 12 集'), findsOneWidget);
    expect(find.text('集数对应'), findsOneWidget);
    expect(find.text('第 49 集 → 无对应'), findsOneWidget);
    expect(find.text('3 集超出本季集数'), findsOneWidget);

    await _choose(tester, find.byKey(const ValueKey('mo-correction-mode')), '自定义');
    // 文件的第 49 集（默认取第一集）是这一季的第 1 集（默认）→ 偏移 -48。
    expect(find.text('文件第'), findsOneWidget);
    expect(find.text('第 49 集 → 第 1 集 · 蝗虫'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-correction-mismatch')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mo-correction-save')));
    await tester.pumpAndSettle();
    expect(c.calls, contains('assign:568244:-48:ep'));
  });

  testWidgets('联网识别关着：搜索不可用、说明原因并给「去设置」；「不是番剧」照常', (tester) async {
    final c = _FakeCorrection(online: false);
    await _pump(tester, MoCorrectionDialog(target: _target(), correction: c));
    expect(find.text('识别未开启，无法搜索'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-correction-go-settings')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-correction-not-anime')));
    await tester.pumpAndSettle();
    expect(c.calls.where((s) => s.startsWith('notAnime')), hasLength(1));
  });

  testWidgets('人工指定的：「（你指定的）」和恢复自动', (tester) async {
    final c = _FakeCorrection();
    await _pump(
        tester,
        MoCorrectionDialog(
            target: _target(
                state: MoRecState.manual,
                override: const MoOverride(relPath: 'x', scope: 'group', subjectId: 568244, subjectTitle: '药屋少女的呢喃 第三季')),
            correction: c));
    expect(find.text('当前：药屋少女的呢喃 第三季（手动）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-correction-revert')));
    await tester.pumpAndSettle();
    expect(c.calls, contains('revert'));
  });

  testWidgets('已标成不是番剧、没有候选：不出「不是番剧」，也不出集数一组', (tester) async {
    final c = _FakeCorrection();
    await _pump(
        tester,
        MoCorrectionDialog(
            target: _target(
                state: MoRecState.ignored,
                candidates: false,
                override: const MoOverride(relPath: 'x', scope: 'group', ignored: true)),
            correction: c));
    expect(find.text('当前：非番剧'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-correction-not-anime')), findsNothing);
    expect(find.byKey(const ValueKey('mo-correction-revert')), findsOneWidget);
    expect(find.text('集数对应'), findsNothing);
  });

  testWidgets('搜索框：番名照常搜；条目链接直接取那个条目排第一', (tester) async {
    final c = _FakeCorrection();
    await _pump(tester, MoCorrectionDialog(target: _target(state: MoRecState.unmatched, candidates: false), correction: c));
    final field = find.descendant(of: find.byKey(const ValueKey('mo-correction-search')), matching: find.byType(EditableText));
    await tester.enterText(field, '药屋少女的呢喃');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(c.calls, contains('search:药屋少女的呢喃'));

    c.calls.clear();
    await tester.enterText(field, 'https://bgm.tv/subject/568244');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(c.calls.where((s) => s.startsWith('search:')), isEmpty);
    expect(c.calls, contains('subject:568244'));
    expect(MoLibraryCorrection.subjectIdOf('568244'), 568244);
    expect(MoLibraryCorrection.subjectIdOf('https://bangumi.tv/subject/12?x=1'), 12);
    expect(MoLibraryCorrection.subjectIdOf('药屋'), isNull);
  });

  testWidgets('列表：分「待确认」「没识别出来」两段；确认 = 选第一候选，没识别出来的能标不是番剧', (tester) async {
    final c = _FakeCorrection()
      ..pendingItems = [_target()]
      ..unmatchedItems = [_target(state: MoRecState.unmatched, candidates: false, dir: '其他/家庭录像')];
    await _pump(tester, MoPendingDialog(correction: c));
    expect(find.text('待处理的文件夹'), findsOneWidget);
    expect(find.text('待确认'), findsOneWidget);
    expect(find.text('未识别'), findsOneWidget);
    expect(find.textContaining('3 个视频 · 客厅 NAS · 可能是 药屋少女的呢喃 第三季'), findsOneWidget);
    expect(find.text('指定…'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(c.calls, contains('assign:568244:0:auto'));
    await tester.tap(find.byKey(const ValueKey('mo-unmatched-not-anime-其他/家庭录像')));
    await tester.pumpAndSettle();
    expect(c.calls, contains('notAnime:其他/家庭录像'));
  });

  testWidgets('摩多服务说可能不是番剧：对话框候选上方一行灰字，「不是番剧」照旧由用户点；别的原因不显示', (tester) async {
    final c = _FakeCorrection();
    await _pump(tester, MoCorrectionDialog(target: _target(reason: MoMatchReason.notAnime), correction: c));
    expect(find.byKey(const ValueKey('mo-correction-maybe-not-anime')), findsOneWidget);
    expect(find.text('可能不是番剧'), findsOneWidget);
    // 在「候选」上方。
    expect(tester.getTopLeft(find.text('可能不是番剧')).dy, lessThan(tester.getTopLeft(find.text('候选')).dy));
    // 不自动标：要用户点「不是番剧」。
    expect(c.calls.where((s) => s.startsWith('notAnime')), isEmpty);
    await tester.tap(find.byKey(const ValueKey('mo-correction-not-anime')));
    await tester.pumpAndSettle();
    expect(c.calls.where((s) => s.startsWith('notAnime')), hasLength(1));
  });

  for (final (state, reason) in [
    (MoRecState.pending, MoMatchReason.close),
    (MoRecState.pending, MoMatchReason.kindConflict),
    (MoRecState.pending, MoMatchReason.overridePending),
    (MoRecState.pending, null),
    (MoRecState.unmatched, MoMatchReason.notAnime),
  ]) {
    testWidgets('别的原因、不是待确认的：不写「可能不是番剧」（${state.name} $reason）', (tester) async {
      await _pump(tester, MoCorrectionDialog(target: _target(state: state, reason: reason), correction: _FakeCorrection()));
      expect(find.text('可能不是番剧'), findsNothing);
    });
  }

  testWidgets('列表：可能不是番剧的那一组，副文字写「可能不是番剧」；别的照旧写第一候选', (tester) async {
    final c = _FakeCorrection()
      ..pendingItems = [
        _target(reason: MoMatchReason.notAnime, dir: '电影/星际穿越'),
        _target(reason: MoMatchReason.close),
      ];
    await _pump(tester, MoPendingDialog(correction: c));
    expect(find.text('3 个视频 · 客厅 NAS · 可能不是番剧'), findsOneWidget);
    expect(find.textContaining('可能是 药屋少女的呢喃 第三季'), findsOneWidget);
  });

  testWidgets('列表：是 0 的那段不出', (tester) async {
    final c = _FakeCorrection()..unmatchedItems = [_target(state: MoRecState.unmatched, candidates: false)];
    await _pump(tester, MoPendingDialog(correction: c));
    expect(find.text('待确认'), findsNothing);
    expect(find.text('未识别'), findsOneWidget);
  });

  testWidgets('窗口矮：内容再多，下面一排键也点得中', variant: moFitVariant, (tester) async {
    final c = _FakeCorrection();
    await moCheckDialogFits(tester, (context) => unawaited(moShowCorrectionDialog(context, _target(), correction: c)), prepare: () async {
      await _choose(tester, find.byKey(const ValueKey('mo-correction-mode')), '自定义');
    });
    c.pendingItems = [for (var i = 0; i < 20; i++) _target(dir: '连载中/第 $i 部')];
    c.unmatchedItems = [for (var i = 0; i < 20; i++) _target(dir: '已完结/第 $i 部', state: MoRecState.unmatched)];
    await moCheckDialogFits(tester, (context) => unawaited(moShowPendingDialog(context, correction: c)), cancel: MoCorrectionText.close);
  });
}
