import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/l10n/app_localizations.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 在线弹幕：开关、密钥、什么时候取、状态、面板里那一行怎么写。
class _Source implements MoDanmakuSource {
  final List<MoDanmakuQuery> queries = [];

  /// 取的中间做点什么（关开关、关显示）。
  Future<void> Function()? during;
  MoDanmakuFetch next = const MoDanmakuFetch.loaded(
      MoDandanEpisode(episodeId: 178590003, number: '3', title: '第3话 没有地址的明信片'), [
    {'time': 1.0, 'content': 'a', 'type': 'scroll', 'color': 'rgb(255,255,255)'},
  ]);

  @override
  Future<MoDanmakuFetch> fetch(MoDanmakuQuery q, {bool Function()? wanted}) async {
    queries.add(q);
    await during?.call();
    return wanted == null || wanted() ? next : const MoDanmakuFetch.dropped();
  }
}

const _ep = MoOnlineEpisodeRef(subjectId: 425998, sort: 27, ep: 3, mains: [(sort: 25, ep: 1), (sort: 26, ep: 2), (sort: 27, ep: 3)]);
const _path = r'D:\a\A - 03.mkv';

void main() {
  late _Source source;
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    source = _Source();
  });

  MoOnlineDanmaku make({bool configured = true, bool recognized = true, bool recognition = true}) => MoOnlineDanmaku(
        credentials: () async => configured ? const MoDandanCredentials('a', 's') : null,
        lookup: (_) async => recognized ? _ep : null,
        sourceOf: (_) async => source,
        recognitionOn: () => recognition,
      );

  Future<(MoDanmakuFetch?, List<MoDanmakuFetch>)> load(MoOnlineDanmaku s, {bool current = true}) async {
    final installed = <MoDanmakuFetch>[];
    final r = await s.loadFor(_path, install: (f) async => installed.add(f), stillCurrent: () => current);
    return (r, installed);
  }

  test('默认开；关掉以后一个请求都不发，状态是关着，关了存得住', () async {
    final s = make();
    await s.load();
    expect(s.enabled, isTrue);
    await s.setEnabled(false);
    final (r, installed) = await load(s);
    expect(r, isNull);
    expect(installed, isEmpty);
    expect(source.queries, isEmpty);
    expect(s.status.value.state, MoOnlineDanmakuState.off);
    final again = make();
    await again.load();
    expect(again.enabled, isFalse);
  });

  test('放已认出的集：取一次、装成轨道；两个编号和整季的编号都交给对集，转简体默认开', () async {
    final s = make();
    final (r, installed) = await load(s);
    expect(r!.kind, MoDanmakuFetchKind.loaded);
    expect(installed, hasLength(1));
    final q = source.queries.single;
    expect((q.subjectId, q.sort, q.ep, q.mains.length), (425998, 27.0, 3.0, 3));
    expect((q.chConvert, q.withRelated), (true, true));
    final st = s.status.value;
    expect((st.state, st.count, st.episode!.number, st.videoPath), (MoOnlineDanmakuState.loaded, 1, '3', _path));
  });

  test('转简体关掉以后照设置发；设置存得住', () async {
    final s = make();
    await s.setChConvert(false);
    await load(s);
    expect(source.queries.single.chConvert, isFalse);
    final again = make();
    await again.load();
    expect((again.enabled, again.chConvert), (true, false));
  });

  test('没有密钥、没认出、联网识别关着：不取，状态各写各的', () async {
    for (final (s, state) in [
      (make(configured: false), MoOnlineDanmakuState.notConfigured),
      (make(recognized: false), MoOnlineDanmakuState.notRecognized),
      (make(recognized: false, recognition: false), MoOnlineDanmakuState.recognitionOff),
    ]) {
      await load(s);
      expect(s.status.value.state, state);
      expect(source.queries, isEmpty);
    }
    // 联网识别关着，但这一集以前认出来过：照样取
    final known = make(recognition: false);
    await load(known);
    expect(known.status.value.state, MoOnlineDanmakuState.loaded);
  });

  test('没对上、没取到：不装轨道；没取到的原因留给设置页，下次取到了就清掉', () async {
    final s = make();
    final loaded = source.next;
    source.next = const MoDanmakuFetch.failed(MoDanmakuFailure.quota);
    final (_, installed) = await load(s);
    expect(installed, isEmpty);
    expect((s.status.value.state, s.status.value.failure), (MoOnlineDanmakuState.failed, MoDanmakuFailure.quota));
    expect(s.lastFailure, MoDanmakuFailure.quota);
    source.next = const MoDanmakuFetch.notMatched();
    await load(s);
    expect((s.status.value.state, s.lastFailure), (MoOnlineDanmakuState.notMatched, null));
    source.next = loaded;
    await load(s);
    expect(s.status.value.state, MoOnlineDanmakuState.loaded);
  });

  test('取回来时已经换了视频：不装，那次的失败也不留给设置页', () async {
    final s = make();
    var current = true;
    final installed = <MoDanmakuFetch>[];
    for (final next in [source.next, const MoDanmakuFetch.failed(MoDanmakuFailure.denied)]) {
      current = true;
      source.next = next;
      source.during = () async => current = false;
      await s.loadFor(_path, install: (f) async => installed.add(f), stillCurrent: () => current);
    }
    expect(installed, isEmpty);
    expect(s.lastFailure, isNull);
  });

  group('「显示弹幕」关着', () {
    test('不取，状态记着；打开以后再叫一次才取', () async {
      final s = make();
      var visible = false;
      Future<void> go() => s.loadFor(_path, install: (_) async {}, stillCurrent: () => true, visible: () => visible);
      await go();
      expect(source.queries, isEmpty);
      expect((s.status.value.state, s.status.value.videoPath), (MoOnlineDanmakuState.hidden, _path));
      visible = true;
      await go();
      expect(source.queries, hasLength(1));
      expect(s.status.value.state, MoOnlineDanmakuState.loaded);
    });

    test('取的中间关了显示：后面的不取，也算没有取；取的中间关了开关写关着', () async {
      final s = make();
      var visible = true;
      source.during = () async => visible = false;
      await s.loadFor(_path, install: (_) async {}, stillCurrent: () => true, visible: () => visible);
      expect(s.status.value.state, MoOnlineDanmakuState.hidden);
      source.during = () => s.setEnabled(false);
      visible = true;
      await s.loadFor(_path, install: (_) async {}, stillCurrent: () => true, visible: () => visible);
      expect(s.status.value.state, MoOnlineDanmakuState.off);
    });
  });

  test('装轨道的中间关了开关、又取了一次：前一次不算数', () async {
    final s = make();
    await s.load();
    late int ticket;
    final wanted = <bool>[];
    final loading = s.loadFor(_path, stillCurrent: () => true, install: (_) async {
      wanted.add(s.wants(ticket));
      await s.setEnabled(false);
      wanted.add(s.wants(ticket));
      await s.setEnabled(true);
      wanted.add(s.wants(ticket));
      final again = s.loadFor(_path, install: (_) async {}, stillCurrent: () => true);
      wanted.add(s.wants(ticket));
      await again;
    });
    ticket = s.ticket;
    await loading;
    expect(wanted, [true, false, true, false]);
  });

  test('取的时候摩多自己出错：写没有取到，能重试；下次好了就清掉', () async {
    final s = make();
    source.during = () async => throw StateError('x');
    await load(s);
    expect((s.status.value.state, s.status.value.failure, s.lastFailure),
        (MoOnlineDanmakuState.failed, MoDanmakuFailure.internal, MoDanmakuFailure.internal));
    source.during = null;
    await load(s);
    expect((s.status.value.state, s.lastFailure), (MoOnlineDanmakuState.loaded, null));
  });

  test('面板里那一行：条数、集号、集名（去掉弹弹play 自带的「第3话」）', () {
    String track(int n, MoDandanEpisode? e) => MoPlayerText.onlineTrack(n, e);
    expect(track(1284, const MoDandanEpisode(episodeId: 1, number: '08', title: '第8话 没有地址的明信片')), '1,284 条 · 第 8 集 没有地址的明信片');
    expect(track(7, const MoDandanEpisode(episodeId: 1, number: '3')), '7 条 · 第 3 集');
    expect(track(7, const MoDandanEpisode(episodeId: 1, number: 'S1', title: '特别篇')), '7 条 · S1 特别篇');
    expect(track(0, null), '0 条');
    expect(MoPlayerText.onlineFailed(MoDanmakuFailure.unreachable, 'api.example.test'), '连不上 api.example.test');
  });

  test('片库里的一集 → 要哪一集：本机的剧集资料里没有它就不取，不当成正片', () {
    MoRecognizedFileRow row({int? id = 12, double? sort = 1}) =>
        MoRecognizedFileRow(playablePath: _path, subjectId: 9, seriesTitle: 'A', episodeId: id, episodeNumber: 1, episodeSort: sort);
    const eps = [
      MoBgmEpisode(id: 11, type: 0, sort: 1, ep: 1, name: '一話', nameCn: '第一话', airdate: '2026-10-02'),
      MoBgmEpisode(id: 12, type: 1, sort: 1, name: '特別編', nameCn: '特别篇'),
    ];
    final sp = MoOnlineDanmaku.refOf(row(), eps)!;
    expect((sp.subjectId, sp.sort, sp.type, sp.mains.length, sp.airDate), (9, 1.0, 1, 1, null));
    expect(sp.titles, ['特別編', '特别篇']);
    expect(MoOnlineDanmaku.refOf(row(id: 11), eps)!.airDate, DateTime(2026, 10, 2));
    for (final (r, e) in [(row(), null), (row(), eps.sublist(0, 1)), (row(id: null), eps), (row(sort: null), eps)]) {
      expect(MoOnlineDanmaku.refOf(r, e), isNull);
    }
  });

  test('来源标注只用条款允许的写法，三种语言都不翻译、不简写', () {
    expect(MoDandanSource.network, '弹弹play开放弹幕网络');
    expect(MoDandanSource.line, '数据来源：弹弹play开放弹幕网络');
    for (final locale in AppLocalizations.supportedLocales) {
      final l = lookupAppLocalizations(locale);
      expect(l.moPOnlineLoadedOsd('3'), contains('弹弹play开放弹幕网络'), reason: '$locale');
      expect(l.moPOnlineOpenTip, contains('Bangumi'), reason: '$locale');
    }
  });
}
