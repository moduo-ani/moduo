import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';

/// 在真实清单上测出来的三处认错，各补一条通用规则；这里是它们的回归用例。
/// 条目是编出来的，不联网。
void main() {
  MoRecognizer recognizer(List<Map<String, Object?>> results) => MoRecognizer(MoBangumiRepository(
        MoBangumiClient(
          httpClient: MockClient((r) async {
            if (r.url.path == '/v0/search/subjects') {
              return http.Response(jsonEncode({'data': results}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            if (r.url.path == '/v0/episodes') {
              return http.Response(jsonEncode({'data': [], 'total': 0}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            return http.Response('[]', 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }),
          version: '0.1.0',
          enabled: () => true,
          delay: (_) async {},
        ),
        MoMemoryBangumiCache(),
      ));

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

  test('名字只是长名字里的一小段：不按包含关系加分', () {
    // 占一半以上才算「一个包含另一个」。
    expect(moTitleSimilarity('尼古喵喵', '尼古喵喵迷你动画'), greaterThanOrEqualTo(0.8));
    expect(moTitleSimilarity('starfall', 'starfallstartsfromhere'), lessThan(0.8));
  });

  test('名字分不到 0.8 的唯一候选：放进待确认，不自动认', () async {
    final r = await recognizer([
      {'id': 1, 'name': 'Starfall Starts From Here', 'name_cn': '', 'date': '2014-04-01', 'platform': 'TV', 'eps': 12},
    ]).recognize(group(['连载中', 'Starfall'], [
      for (final i in [1, 2, 3]) 'Starfall - 0$i [1080p].mkv',
    ]));
    expect(r.state, isNot(MoRecState.auto));
  });

  test('电影文件夹配上多集 TV 条目：类型冲突，不自动认', () async {
    final r = await recognizer([
      {'id': 2, 'name': 'Some Film', 'name_cn': '某电影', 'date': '2014-01-01', 'platform': 'TV', 'eps': 12},
    ]).recognize(group(['电影', '某电影'], ['Some Film 2014 1080p BluRay x264.mkv']));
    expect(r.state, isNot(MoRecState.auto));
  });

  test('发布组文件夹套发布组文件夹：往上找用户自己起的名字', () {
    final w = MoWorkInfo.of('[ACG-Studio] Kawa no Susume [01][Ma10p_1080p][x265_flac].mkv', const [
      '番剧',
      '向河进发',
      '[ACG-Studio] Kawa no Susume',
      '[ACG-Studio] Kawa no Susume [Ma10p_1080p]',
    ]);
    expect(w.searchTitles.first, '向河进发');
  });
}
