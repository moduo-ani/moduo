// 识别差异表：真实清单的作品组走识别器，搜索、条目、章节全部从本机的
// 摩多服务（完整库）取。可选：只在设了 MODUO_DIFF_SERVER（如 http://127.0.0.1:18731）时跑，不向
// Bangumi 发请求。清单是 MODUO_DIFF_LISTING 指的 JSON（entries 里每项有 path、dir）。结果写到
// MODUO_DIFF_OUT（只有分区、作品名、状态和条目 id，没有文件名和路径）。
//
//   MODUO_DIFF_SERVER=http://127.0.0.1:18731 MODUO_DIFF_LISTING=<清单.json> MODUO_DIFF_OUT=<临时目录>/diff.json \
//     flutter test --no-pub test/moduo_service_diff_test.dart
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
  test('真实清单走本机摩多服务识别', () async {
    final base = Uri.parse(server!);
    final client = MoBangumiClient(
      httpClient: http.Client(),
      version: 'diff',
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
      // 第一层是清单的根，第二层是分区（连载中 / 做种中）。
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
    final out = <Map<String, Object?>>[];
    for (final e in groups.entries) {
      final r = await recognizer.recognize(MoRecGroup(groupDir: e.key, files: e.value.files));
      final work = e.key.split('/').last;
      out.add({
        'part': e.value.part,
        'work': work,
        'queries': r.queries,
        'state': r.state.name,
        'id': r.subject?.id,
        'name': r.subject?.displayName,
        'score': double.parse(r.score.toStringAsFixed(3)),
        'candidates': [for (final c in r.candidates.take(3)) {'id': c.subject.id, 'name': c.subject.displayName, 'score': double.parse(c.score.toStringAsFixed(3))}],
        'mainFiles': e.value.files.where((f) => f.isMain).length,
        'matchedFiles': r.files.length,
        if (r.error != null) 'error': r.error,
      });
    }
    final target = Platform.environment['MODUO_DIFF_OUT'];
    if (target != null) File(target).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
    // ignore: avoid_print
    print('作品组 ${out.length}，请求 ${client.requestsSent} 个');
  }, skip: server == null || listingPath == null || !listing.existsSync() ? '没设 MODUO_DIFF_SERVER / MODUO_DIFF_LISTING，跳过' : false, timeout: const Timeout(Duration(minutes: 20)));
}
