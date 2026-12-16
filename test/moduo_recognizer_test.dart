import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';

/// 识别器。响应是录下来的 Bangumi 公开数据（test/fixtures/moduo_bangumi_recorded.json，
/// 只裁了需要的条目），不联网。
void main() {
  final fixture = (jsonDecode(File('test/fixtures/moduo_bangumi_recorded.json').readAsStringSync()) as Map)
      .cast<String, Object?>();
  final searches = (fixture['search'] as Map).cast<String, Object?>();
  final episodes = (fixture['episodes'] as Map).cast<String, Object?>();
  final subjects = (fixture['subjects'] as Map).cast<String, Object?>();
  final relations = (fixture['relations'] as Map).cast<String, Object?>();

  late List<http.Request> requests;
  late bool enabled;

  MockClient mock() => MockClient((r) async {
        requests.add(r);
        final path = r.url.path;
        if (path == '/v0/search/subjects') {
          final body = jsonDecode(r.body) as Map;
          var key = MoBangumiRepository.normalizeKeyword(body['keyword'] as String);
          final air = ((body['filter'] as Map)['air_date'] as List?)?.cast<String>();
          if (air != null) {
            final from = air.first.substring(2, 6);
            final to = int.parse(air.last.substring(1, 5)) - 1;
            key = '$key|$from-$to';
          }
          return http.Response(jsonEncode({'data': searches[key] ?? []}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        final ep = RegExp(r'^/v0/episodes$').hasMatch(path);
        if (ep) {
          final id = r.url.queryParameters['subject_id']!;
          return http.Response(jsonEncode(episodes[id] ?? {'data': [], 'total': 0}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        final rel = RegExp(r'^/v0/subjects/(\d+)/subjects$').firstMatch(path);
        if (rel != null) {
          return http.Response(jsonEncode(relations[rel[1]] ?? []), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        final sub = RegExp(r'^/v0/subjects/(\d+)$').firstMatch(path);
        if (sub != null && subjects.containsKey(sub[1])) {
          return http.Response(jsonEncode(subjects[sub[1]]), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response('{}', 404);
      });

  MoRecognizer recognizer() => MoRecognizer(MoBangumiRepository(
        MoBangumiClient(httpClient: mock(), version: '0.1.0', enabled: () => enabled, delay: (_) async {}),
        MoMemoryBangumiCache(),
      ));

  /// 按扫描时的规则把文件名和文件夹变成作品组。
  MoRecGroup group(List<String> dirs, List<String> names) => MoRecGroup(
        groupDir: dirs.join('/'),
        files: [
          for (final n in names)
            () {
              final w = MoWorkInfo.of(n, dirs);
              return MoRecFile(
                relPath: '${dirs.join('/')}/$n',
                title: w.release.title,
                season: w.season,
                episode: w.release.episode,
                kind: w.kind?.name,
                year: w.year,
                searchTitles: w.searchTitles,
              );
            }(),
        ],
      );

  setUp(() {
    requests = [];
    enabled = true;
  });

  test('药屋第三季：文件是第 49～54 集，对到条目的连续集数', () async {
    final g = group(['连载中', '2026年10月TV', '药屋少女的呢喃 第三季'], [
      for (var i = 49; i <= 54; i++) '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv',
    ]);
    final r = await recognizer().recognize(g);
    expect(r.state, MoRecState.auto);
    expect(r.subject!.id, 568244);
    expect(r.subject!.displayName, '药屋少女的呢喃 第三季');
    final m = r.files['${g.groupDir}/[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p].mkv']!;
    expect(m.episodeSort, 49);
    expect(m.episodeNumber, 1);
    expect(m.episodeTitle, '蝗虫');
    expect(r.files.values.where((m) => m.episodeId != null), hasLength(6));
  });

  test('Re:Zero 第四季 夺还篇：两个第四季里按集数挑对的那个', () async {
    final g = group(['2026年07月TV', 'Re：从零开始的异世界生活 第四季 夺还篇'], [
      for (var i = 78; i <= 81; i++) '[Group] Re Zero kara Hajimeru Isekai Seikatsu - $i [1080p].mkv',
    ]);
    final r = await recognizer().recognize(g);
    expect(r.state, MoRecState.auto);
    expect(r.subject!.id, 633836);
  });

  test('繁体文件名：转成简体再搜', () async {
    final g = group(['2026年07月TV', '与你相恋到生命尽头'], [
      for (var i = 1; i <= 3; i++) '[Group] 與妳相戀到生命盡頭 - 0$i [1080p].mkv',
    ]);
    final r = await recognizer().recognize(g);
    expect(r.state, MoRecState.auto);
    expect(r.subject!.displayName, '与你相恋到生命尽头');
    expect(r.queries.join(), isNot(contains('與')));
  });

  test('同名的迷你动画、第2部分：名字完全一样、季对得上的那个', () async {
    final a = await recognizer().recognize(group(['2026年07月TV', '尼古喵喵'], [
      for (var i = 1; i <= 3; i++) '[Group] Yani Neko - 0$i [1080p].mkv',
    ]));
    expect(a.state, MoRecState.auto);
    expect(a.subject!.displayName, '尼古喵喵');
    final b = await recognizer().recognize(group(['2026年10月TV', '罗梅莉亚战记'], [
      for (var i = 1; i <= 3; i++) '[Group] Romelia Senki - 0$i [1080p].mkv',
    ]));
    expect(b.state, MoRecState.auto);
    expect(b.subject!.displayName, '罗梅莉亚战记');
  });

  test('同名老作品很多：先只搜文件夹给的年份（攻壳机动队 2026）', () async {
    final r = await recognizer().recognize(group(['2026年07月TV', '攻壳机动队 THE GHOST IN THE SHELL'], [
      for (var i = 1; i <= 3; i++) '[Group] The Ghost in the Shell - 0$i [1080p].mkv',
    ]));
    expect(r.state, MoRecState.auto);
    expect(r.subject!.year, 2026);
    expect(r.queries.first, contains('2025～2026'));
  });

  test('一个文件夹跨几个条目（银魂）：条目里没有的集数沿续集往后找', () async {
    final r = await recognizer().recognize(group(['粤配 银魂', '[PorterRAWS]银魂.Gintama.TV&Movie.2006'], [
      for (final i in [200, 201, 202, 203]) '银魂.Gintama.2006.SD.E$i.mkv',
    ]));
    expect(r.state, MoRecState.auto);
    expect(r.subject!.id, 247);
    final byEp = {for (final e in r.files.entries) RegExp(r'E(\d+)').firstMatch(e.key)![1]: e.value};
    expect(byEp['201']!.subjectId, 247);
    expect(byEp['202']!.subjectId, 11834);
    expect(byEp['202']!.subjectTitle, "银魂'");
    expect(byEp['203']!.episodeNumber, 2);
  });

  test('认不出：没有像样的候选就当普通视频', () async {
    final r = await recognizer().recognize(group(['电影', '星落'], [
      'Starfall 2014 IMAX BluRay 1080p AVC DTS-HD MA 5.1 x264-MgX [ETRX].mkv',
    ]));
    expect(r.state, MoRecState.unmatched);
    expect(r.subject, isNull);
    expect(r.files, isEmpty);
  });

  test('拿不准：两个候选差不多时放进待确认，不硬配', () async {
    // 季数不明、两个条目名字一样、集数都对得上。
    final repo = MoBangumiRepository(
      MoBangumiClient(
        httpClient: MockClient((r) async {
          if (r.url.path == '/v0/search/subjects') {
            return http.Response(
                jsonEncode({
                  'data': [
                    {'id': 1, 'name': 'Same Name', 'name_cn': '同名', 'date': '2020-01-01', 'platform': 'TV', 'eps': 12},
                    {'id': 2, 'name': 'Same Name', 'name_cn': '同名', 'date': '2020-04-01', 'platform': 'TV', 'eps': 12},
                  ],
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return http.Response(
              jsonEncode({
                'total': 12,
                'data': [for (var i = 1; i <= 12; i++) {'id': i, 'type': 0, 'sort': i, 'ep': i}],
              }),
              200);
        }),
        version: '0.1.0',
        enabled: () => true,
        delay: (_) async {},
      ),
      MoMemoryBangumiCache(),
    );
    final r = await MoRecognizer(repo).recognize(group(['动画', '同名'], ['[G] 同名 - 01 [1080p].mkv']));
    expect(r.state, MoRecState.pending);
    expect(r.candidates.map((c) => c.subject.id), containsAll([1, 2]));
    expect(r.files, isEmpty);
  });

  test('联网识别关着：不发请求，记成「这次没识别成」', () async {
    enabled = false;
    final r = await recognizer().recognize(group(['2026年10月TV', '药屋少女的呢喃 第三季'], [
      '[G] Kusuriya no Hitorigoto - 49 [1080p].mkv',
    ]));
    expect(r.state, MoRecState.error);
    expect(requests, isEmpty);
  });

  test('发出去的请求里没有路径和文件名', () async {
    await recognizer().recognize(group(['连载中.做种', '连载中', '2026年10月TV', '药屋少女的呢喃 第三季'], [
      '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 49 [WebRip 1080p].mkv',
    ]));
    expect(requests, isNotEmpty);
    for (final r in requests) {
      final text = '${r.url} ${r.body}';
      for (final leak in ['.mkv', '连载中', '2026年10月TV/', 'Nekomoe', 'WebRip']) {
        expect(text.contains(leak), isFalse, reason: '$leak 出现在 $text');
      }
    }
  });

  MoRecognizer singleRepo({int eps = 1, List<Map<String, Object>>? episodeList}) => MoRecognizer(MoBangumiRepository(
        MoBangumiClient(
          httpClient: MockClient((r) async {
            final list = episodeList ??
                [
                  {'id': 1588712, 'type': 0, 'sort': 1, 'ep': 1},
                  {'id': 1588713, 'type': 4, 'sort': 1, 'ep': 0},
                ];
            return http.Response(jsonEncode({'total': list.length, 'data': list}), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }),
          version: '0.1.0',
          enabled: () => true,
          delay: (_) async {},
        ),
        MoMemoryBangumiCache(),
      ));

  test('条目只有一集正片（剧场版）时，解析不出集号的文件算第 1 集；多个版本都算，SP、PV、菜单不算', () async {
    const movie = MoBgmSubject(id: 604826, name: '超かぐや姫！', nameCn: '超辉夜姬！', eps: 1, platform: '剧场版');
    final g = group(['剧场版', '超时空辉夜姬！'], [
      '[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封].mkv',
      '[Other] Chou Kaguya-hime! [BDRip 2160p].mkv',
      '[Pre-T] Chou Kaguya-hime! [SP01][1080p].mkv',
      '[Pre-T] Chou Kaguya-hime! [PV][1080p].mkv',
      '[Pre-T] Chou Kaguya-hime! [Menu][1080p].mkv',
    ]);
    final files = await singleRepo().mapEpisodes(movie, g.files);
    final mains = [for (final f in g.files.take(2)) files[f.relPath]!];
    for (final m in mains) {
      expect(m.episodeId, 1588712);
      expect(m.episodeNumber, 1);
    }
    for (final f in g.files.skip(2)) {
      expect(files[f.relPath]!.subjectId, 604826);
      expect(files[f.relPath]!.episodeId, isNull, reason: f.relPath);
    }
  });

  test('总集数不止一集的条目（刚开播、列表里只有一集）不套单集的规则', () async {
    const tv = MoBgmSubject(id: 9, name: 'New', nameCn: '新番', eps: 12, platform: 'TV');
    final g = group(['2026年10月TV', '新番'], ['[G] 新番 [1080p].mkv']);
    final files = await singleRepo(eps: 12, episodeList: [
      {'id': 1, 'type': 0, 'sort': 1, 'ep': 1},
    ]).mapEpisodes(tv, g.files);
    expect(files.values.single.episodeId, isNull);
  });

  test('作品组的文件夹：特典、季这类子文件夹并回上一层', () {
    expect(moRecognitionGroupDir('a/药屋/Extras'), 'a/药屋');
    expect(moRecognitionGroupDir('a/乱马1/2 第三季'), 'a/乱马1');
    expect(moRecognitionGroupDir('a/Show/SPs/NCOP'), 'a/Show');
    expect(moRecognitionGroupDir('a/Show'), 'a/Show');
  });

  test('名字的相似度和条目季数', () {
    expect(moTitleSimilarity(moNormalizeTitleForMatch('药屋少女的呢喃 第三季'), moNormalizeTitleForMatch('药屋少女的呢喃')), 1.0);
    expect(moTitleSimilarity(moNormalizeTitleForMatch('與妳相戀到生命盡頭'), moNormalizeTitleForMatch('与你相恋到生命尽头')), 1.0);
    expect(moSubjectSeason(const MoBgmSubject(id: 1, name: 'x 第3期', nameCn: '药屋少女的呢喃 第三季')), 3);
    expect(moSubjectSeason(const MoBgmSubject(id: 1, name: '', nameCn: '霓虹朋克：边缘行走者 2')), 2);
    expect(moSubjectSeason(const MoBgmSubject(id: 1, name: '', nameCn: '罗梅莉亚战记 第2部分')), 2);
    expect(moSubjectSeason(const MoBgmSubject(id: 1, name: '', nameCn: '乱马1/2')), isNull);
  });
}
