import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 服务端刮削 M2：来源是摩多服务时由 `/v1/match/batch` 认，客户端只发解析出的字段，自动认出的用回来的续集链对集；
/// 换来源、服务端规则更新时只重认新的、待确认、认不出的；人工指定的不动。服务端是假的（MockClient）。
void main() {
  sqfliteFfiInit();
  const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');
  const show = '连载中/2026年10月TV/药屋少女的呢喃 第三季';
  const movie = '连载中/电影/星落';
  const extra = '连载中/2026年10月TV/某部新番';

  late MoLibraryDb db;
  late MoLibraryStore store;
  late MoRecognitionSettings settings;
  late MoLibraryRecognition recognition;
  late List<http.BaseRequest> requests;
  late List<Map<String, Object?>> batches;
  late String matcherVersion;
  late int batchStatus;
  late bool metaHasMatch;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

  Map<String, Object?> autoResult() => {
        'state': 'auto',
        'subject_id': 568244,
        'score': 0.93,
        'reason': null,
        'candidates': [
          {
            'subject': {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'date': '2026-10-02', 'platform': 'TV', 'eps': 12},
            'score': 0.93,
            'name_score': 1.0,
            'year_conflict': false,
            'parts': {'name': 1.0, 'season': 1.0, 'year': 1.0, 'kind': 1.0, 'episodes': 1.0},
          },
        ],
        'chain': {
          'subjects': [
            {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'date': '2026-10-02', 'platform': 'TV', 'eps': 12},
          ],
          'episodes': {
            '568244': [
              for (var i = 1; i <= 12; i++) {'id': 9000 + i, 'type': 0, 'sort': 48 + i, 'ep': i, 'name': '', 'name_cn': i == 1 ? '蝗虫' : '第$i话', 'airdate': ''},
            ],
          },
          'relations': {},
        },
      };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    settings = MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true);
    requests = [];
    batches = [];
    matcherVersion = '1.0.0+o.aaaa1111';
    batchStatus = 200;
    metaHasMatch = true;
    final client = MoBangumiClient(
      httpClient: MockClient((r) async {
        requests.add(r);
        final path = r.url.path;
        if (path == '/v1/meta') return json({'data_version': '2026-11-10', 'matcher_version': metaHasMatch ? matcherVersion : null});
        if (path == '/v1/match/batch') {
          if (batchStatus != 200) return json({'error': {'code': 'x', 'message': 'x'}}, batchStatus);
          final body = (jsonDecode(r.body) as Map).cast<String, Object?>();
          batches.add(body);
          final groups = (body['groups'] as List).cast<Map>();
          return json({
            'matcher_version': matcherVersion,
            'results': [
              for (final g in groups)
                (g['titles'] as List).any((t) => '$t'.contains('药屋'))
                    ? autoResult()
                    : {'state': 'pending', 'subject_id': null, 'score': 0.5, 'reason': 'not_anime', 'candidates': [], 'chain': null},
            ],
          });
        }
        if (path == '/v1/search') return json({'items': [], 'total': 0});
        if (path.startsWith('/v1/subjects/')) return json({'id': 568244, 'name': 'x', 'name_cn': '药屋少女的呢喃 第三季', 'eps': 12, 'aliases': [], 'relations': []});
        return json({}, 404);
      }),
      version: '0.1.0',
      enabled: () => settings.enabled,
      endpoint: () => MoBgmEndpoint.moduo(apiBases: [Uri.parse('http://127.0.0.1:18731')]),
      delay: (_) async {},
    );
    final posters = await Directory.systemTemp.createTemp('mo_posters');
    addTearDown(() => posters.delete(recursive: true));
    recognition = MoLibraryRecognition(
      store: () async => store,
      repository: (s) async => MoBangumiRepository(client, MoDbBangumiCache(s.database)),
      settings: settings,
      names: MoLibraryNames(),
      posterDir: () async => posters,
    );
    await store.setRoots(nas, {'连载中': '/连载中'});
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 1, entries: [
      for (var i = 49; i <= 51; i++)
        MoListedEntry(
            name: '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv', isDirectory: false, locator: '/$show/$i.mkv', size: 1),
    ]);
    await store.applyListing(source: nas, relPath: movie, locator: '/m/', mtime: 1, entries: const [
      MoListedEntry(name: 'Starfall 2014 IMAX BluRay 1080p AVC DTS-HD MA 5.1 x264-MgX [ETRX].mkv', isDirectory: false, locator: '/m/i.mkv', size: 1),
    ]);
  });

  tearDown(() async {
    MoMediaDisplayName.recognizedLookup = null;
    await db.close();
  });

  Future<Map<String, MoStoredGroup>> groups() => store.storedGroups();

  test('来源是摩多服务：一次批量认完；只发解析出的字段；自动认出的用回来的链对集；记下认法和原因', () async {
    await recognition.run();
    expect(batches, hasLength(1));
    expect(requests.where((r) => r.url.path == '/v1/search'), isEmpty);
    final sent = batches.single;
    expect(sent.keys.toSet(), {'groups', 'nsfw'});
    for (final g in (sent['groups'] as List).cast<Map>()) {
      expect(g.keys.toSet().difference(MoBangumiEgress.matchKeys), isEmpty);
    }
    // 请求体里没有文件名、路径、字幕组。
    final body = jsonEncode(sent);
    for (final leak in ['.mkv', 'Nekomoe', 'KiraHouse', '连载中/', 'conn-1', 'ETRX']) {
      expect(body.contains(leak), isFalse, reason: leak);
    }
    final g = await groups();
    expect([g['${nas.key}|$show']!.state, g['${nas.key}|$show']!.subjectId], [MoRecState.auto, 568244]);
    expect(g['${nas.key}|$show']!.matcher, 'moduo:1.0.0+o.aaaa1111');
    expect([g['${nas.key}|$movie']!.state, g['${nas.key}|$movie']!.reason], [MoRecState.pending, 'not_anime']);
    // 「这是哪部？」对话框读的那一份也带着原因（feat/match-reason）。
    expect((await store.groupDetail(nas, movie))!.reason, 'not_anime');
    final row = (await db.db.query('files', where: "rel_path LIKE '%- 49 %'")).single;
    expect([row['subject_id'], row['episode_number'], row['episode_title']], [568244, 1, '蝗虫']);
  });

  test('再跑一次：文件没变、规则没变，不再发；服务端规则或改正表更新了，只重认待确认的', () async {
    await recognition.run();
    batches.clear();
    await recognition.run();
    expect(batches, isEmpty);
    expect(requests.where((r) => r.url.path == '/v1/meta'), hasLength(1), reason: '元信息一天问一次');
    matcherVersion = '1.0.0+o.bbbb2222';
    // 过了一天：例行识别时再问元信息，才知道规则更新了。
    await (await SharedPreferences.getInstance()).remove(MoLibraryRecognition.metaAtKey);
    await recognition.run();
    expect(batches, hasLength(1));
    final titles = [for (final g in (batches.single['groups'] as List).cast<Map>()) ...(g['titles'] as List)];
    expect(titles.any((t) => '$t'.contains('药屋')), isFalse, reason: '自动认出的不重认');
    expect((await groups())['${nas.key}|$movie']!.matcher, 'moduo:1.0.0+o.bbbb2222');
  });

  test('从 Bangumi 换到摩多服务：自动认出的、人工指定的不动，只认新的和待确认的', () async {
    // 以前用 Bangumi 认的结果（以前的行没记认法）：药屋自动认出、星落待确认；另有一组人工指定。
    final recs = await store.recognitionGroups();
    MoRecGroup groupOf(String dir) => recs.firstWhere((r) => r.group.groupDir == dir).group;
    await store.writeRecognition(
        source: nas,
        group: groupOf(show),
        result: const MoRecResult(state: MoRecState.auto, subject: MoBgmSubject(id: 568244, name: 'x')),
        filesSig: moGroupFilesSignature(groupOf(show).files.map((f) => f.relPath)));
    await store.writeRecognition(
        source: nas,
        group: groupOf(movie),
        result: const MoRecResult(state: MoRecState.pending),
        filesSig: moGroupFilesSignature(groupOf(movie).files.map((f) => f.relPath)));
    await store.applyListing(source: nas, relPath: extra, locator: '/e/', mtime: 1, entries: const [
      MoListedEntry(name: '[ANi] 某部新番 - 01 [1080P].mp4', isDirectory: false, locator: '/e/1.mp4', size: 1),
    ]);
    await store.putOverride(nas, const MoOverride(relPath: extra, scope: 'group', subjectId: 400602, subjectTitle: '人工指定的'));
    await recognition.run();
    expect(batches, hasLength(1));
    final sent = (batches.single['groups'] as List).cast<Map>();
    expect(sent, hasLength(1), reason: '只有待确认的星落');
    expect((sent.single['titles'] as List).any((t) => '$t'.contains('药屋')), isFalse);
    final g = await groups();
    expect(g['${nas.key}|$show']!.matcher, isNull, reason: '自动认出的原样留着');
    expect(g['${nas.key}|$extra']!.state, MoRecState.manual);
  });

  test('旧的服务端没有认番接口：元信息里没有版本时直接在本机认；批量回 404 时也退回本机认', () async {
    metaHasMatch = false;
    await recognition.run();
    expect(batches, isEmpty);
    expect(requests.where((r) => r.url.path == '/v1/search'), isNotEmpty);
    expect((await groups())['${nas.key}|$show']!.matcher, startsWith('moduo-local:'));

    await db.db.delete('groups');
    await db.db.delete('bgm_cache');
    requests.clear();
    metaHasMatch = true;
    batchStatus = 404;
    await recognition.run();
    expect(requests.where((r) => r.url.path == '/v1/match/batch'), hasLength(1));
    expect(requests.where((r) => r.url.path == '/v1/search'), isNotEmpty);
    expect((await groups())['${nas.key}|$show']!.matcher, startsWith('moduo-local:'));
  });

  test('服务端出错（5xx）：这次没识别成，已有的结果不清掉，不改用 Bangumi', () async {
    await recognition.run();
    await db.db.update('groups', {'files_sig': 'changed'});
    batchStatus = 503;
    requests.clear();
    await recognition.run();
    expect(requests.any((r) => r.url.host == 'api.bgm.tv'), isFalse);
    final row = (await db.db.query('files', where: "rel_path LIKE '%- 49 %'")).single;
    expect(row['subject_id'], 568244);
    expect(recognition.lastError, contains('摩多服务'));
  });

  test('认法和重认的规则', () {
    expect(moMatcherTag(moduo: false), 'bangumi:$moMatchVersion');
    expect(moMatcherTag(moduo: true, serverVersion: '1.2.0+o.x'), 'moduo:1.2.0+o.x');
    expect(moMatcherTag(moduo: true), 'moduo-local:$moMatchVersion');
    // 自动认出的：大版本不变就留着（换来源也留着）。
    expect(moKeepPrevious(MoRecState.auto, null, 'moduo:1.3.0+o.y'), isTrue);
    expect(moKeepPrevious(MoRecState.auto, 'bangumi:1.0.0', 'moduo:2.0.0+o.y'), isFalse);
    // 待确认、认不出的：认法一样才留着；以前没记的算 Bangumi。
    expect(moKeepPrevious(MoRecState.pending, null, 'bangumi:$moMatchVersion'), isTrue);
    expect(moKeepPrevious(MoRecState.pending, null, 'moduo:1.0.0+o.x'), isFalse);
    expect(moKeepPrevious(MoRecState.unmatched, 'moduo:1.0.0+o.x', 'moduo:1.0.0+o.x'), isTrue);
    expect(moKeepPrevious(MoRecState.unmatched, 'moduo:1.0.0+o.x', 'moduo:1.0.0+o.z'), isFalse);
  });

  test('出口：认番只发给摩多服务；字段多了、作品名像路径都拒绝', () {
    final ep = MoBgmEndpoint.moduo(apiBases: [Uri.parse('http://127.0.0.1:1')]);
    final ok = MoBangumiEgress.build(const MoBgmMatchCall([
      {'titles': ['药屋少女的呢喃'], 'season': 3, 'kind': 'tv', 'episodes': [49, 50]},
    ]), userAgent: 'Moduo/x', endpoint: ep);
    expect([ok.method, ok.url.path], ['POST', '/v1/match/batch']);
    expect(() => MoBangumiEgress.build(const MoBgmMatchCall([{'titles': ['a']}]), userAgent: 'Moduo/x'), throwsA(isA<MoBangumiEgressRejected>()));
    for (final bad in [
      {'titles': ['a'], 'path': '/x'},
      {'titles': [r'D:\anime\a.mkv']},
      {'titles': ['a/b/c']},
      {'titles': []},
    ]) {
      expect(() => MoBangumiEgress.build(MoBgmMatchCall([bad]), userAgent: 'Moduo/x', endpoint: ep), throwsA(isA<MoBangumiEgressRejected>()), reason: '$bad');
    }
  });
}
