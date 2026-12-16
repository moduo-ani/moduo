// 认番金标（服务端刮削 M1/M2）：真实清单的作品组，用本机的解析器算出要发给服务端的内容（MoMatchQuery，只有作品名、季、
// 年份、类型、集号，没有文件名和路径），再分别用两种方式认：
//   - 本机认：识别器走摩多服务的通用接口（/v1/search、/v1/subjects…），这是搬到服务端之前的做法；
//   - 服务端认：POST /v1/match/batch。
// 两边逐组比，并写出金标（服务端仓库 test/fixtures/match_golden.json 用）。可选：要设 MODUO_DIFF_SERVER（本机服务）和
// MODUO_DIFF_LISTING（清单）才跑，不向 Bangumi 发请求。
//
//   MODUO_DIFF_SERVER=http://127.0.0.1:18731 MODUO_DIFF_LISTING=<清单.json> MODUO_MATCH_GOLDEN_OUT=<金标.json> \
//     flutter test --no-pub test/moduo_match_golden_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_parse.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';

const _video = {'mkv', 'mp4', 'avi', 'ts', 'm2ts', 'webm', 'mov', 'wmv', 'flv', 'rmvb', 'm4v'};

void main() {
  final server = Platform.environment['MODUO_DIFF_SERVER'];
  final listingPath = Platform.environment['MODUO_DIFF_LISTING'];
  final listing = File(listingPath ?? '');
  test('真实清单：本机认和服务端认逐组一致，写出金标', () async {
    final base = Uri.parse(server!);
    final client = MoBangumiClient(
      httpClient: http.Client(),
      version: 'golden',
      enabled: () => true,
      endpoint: () => MoBgmEndpoint.moduo(apiBases: [base]),
      minInterval: Duration.zero,
      timeout: const Duration(seconds: 30),
    );
    final recognizer = MoRecognizer(MoBangumiRepository(client, MoMemoryBangumiCache()));
    final entries = (jsonDecode(listing.readAsStringSync()) as Map)['entries'] as List;
    final groups = <String, ({String part, List<MoRecFile> files})>{};
    for (final e in entries.cast<Map>()) {
      if (e['dir'] == true) continue;
      final path = e['path'] as String;
      final parts = path.split('/');
      final name = parts.last;
      final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
      if (!_video.contains(ext)) continue;
      final rel = parts.sublist(1).join('/');
      final folders = parts.sublist(1, parts.length - 1);
      final dir = moRecognitionGroupDir(folders.join('/'));
      final parsed = moParseLibraryFile(name, folders);
      groups.putIfAbsent(dir, () => (part: parts[1], files: <MoRecFile>[])).files.add(MoRecFile(
            relPath: rel,
            title: parsed.title,
            season: parsed.season,
            episode: parsed.episode,
            kind: parsed.kind,
            year: parsed.year,
            searchTitles: parsed.searchTitles,
          ));
    }
    final keys = groups.keys.toList();
    final local = <String, MoRecResult>{};
    for (final k in keys) {
      local[k] = await recognizer.recognize(MoRecGroup(groupDir: k, files: groups[k]!.files));
    }
    final localRequests = client.requestsSent;
    // 服务端认：20 组一批。
    final queries = {for (final k in keys) k: MoMatchQuery.ofGroup(MoRecGroup(groupDir: k, files: groups[k]!.files))};
    final served = <String, Map>{};
    var batches = 0;
    final http.Client h = http.Client();
    final withTitles = [for (final k in keys) if (queries[k]!.titles.isNotEmpty) k];
    for (var i = 0; i < withTitles.length; i += 20) {
      final chunk = withTitles.sublist(i, i + 20 > withTitles.length ? withTitles.length : i + 20);
      final res = await h.post(base.resolve('/v1/match/batch'),
          headers: {'content-type': 'application/json', 'user-agent': 'Moduo/golden'},
          body: jsonEncode({'groups': [for (final k in chunk) queries[k]!.toJson()], 'nsfw': 0}));
      batches++;
      expect(res.statusCode, 200, reason: res.body);
      final results = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['results'] as List;
      for (final (j, k) in chunk.indexed) {
        served[k] = results[j] as Map;
      }
    }
    h.close();
    final golden = <Map<String, Object?>>[];
    final diffs = <String>[];
    for (final k in keys) {
      final l = local[k]!;
      final s = served[k];
      final work = k.split('/').last;
      final sState = s?['state'] ?? 'unmatched';
      final sId = s?['subject_id'];
      if (l.state.name != sState || l.subject?.id != sId) diffs.add('$work：本机 ${l.state.name} ${l.subject?.id}，服务端 $sState $sId');
      // 自动认出时，拿服务端的链在本机对集，和本机直接对集逐个文件比。
      if (s != null && s['chain'] != null && l.state == MoRecState.auto) {
        final chain = MoMatchChain.fromJson(s['chain'] as Map);
        final subject = chain.subjects[sId]!;
        final viaChain = await MoMatcher(chain.catalog).mapEpisodes(subject, groups[k]!.files);
        for (final f in groups[k]!.files) {
          final a = viaChain[f.relPath], b = l.files[f.relPath];
          if (a?.subjectId != b?.subjectId || a?.episodeId != b?.episodeId) diffs.add('$work：有文件对的集不一样');
        }
      }
      golden.add({
        'part': k.split('/').first,
        'work': work,
        'query': queries[k]!.toJson(),
        'expect': {'state': l.state.name, 'id': l.subject?.id},
      });
    }
    final out = Platform.environment['MODUO_MATCH_GOLDEN_OUT'];
    if (out != null) File(out).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(golden));
    final count = <String, int>{};
    for (final g in golden) {
      final s = (g['expect'] as Map)['state'] as String;
      count[s] = (count[s] ?? 0) + 1;
    }
    // ignore: avoid_print
    print('作品组 ${keys.length}：$count；本机认 $localRequests 个请求，服务端认 $batches 个请求；不一致 ${diffs.length} 处');
    for (final d in diffs.toSet()) {
      // ignore: avoid_print
      print('  $d');
    }
    expect(diffs, isEmpty);
  }, skip: server == null || listingPath == null || !listing.existsSync() ? '没设 MODUO_DIFF_SERVER / MODUO_DIFF_LISTING，跳过' : false, timeout: const Timeout(Duration(minutes: 20)));
}
