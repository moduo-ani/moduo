import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/models/watch_history_database.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_moves.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 媒体库索引：多一集在本机对集、等章节、攒 30 秒、数据版本变了
/// 重认、改名搬家迁移。服务端是假的（MockClient），数请求；不连任何真实站点。

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  void fire() {
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => 0;
}

void main() {
  sqfliteFfiInit();
  const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');
  const tv = '连载中/2026年10月TV';
  const show = '$tv/药屋少女的呢喃 第三季';
  const movie = '连载中/电影/星落';

  late MoLibraryDb db;
  late MoLibraryStore store;
  late MoRecognitionSettings settings;
  late MoLibraryRecognition recognition;
  late List<http.BaseRequest> requests;
  late List<Map<String, Object?>> batches;
  late String dataVersion;
  late List<_FakeTimer> timers;
  late List<(String, String)> moved;
  late MoBangumiClient client;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

  Map<String, Object?> episode(int i) =>
      {'id': 9000 + i, 'type': 0, 'sort': 48 + i, 'ep': i, 'name': '', 'name_cn': '第$i话', 'airdate': ''};

  Map<String, Object?> autoResult() => {
        'state': 'auto',
        'subject_id': 568244,
        'score': 0.93,
        'reason': null,
        'candidates': [
          {
            'subject': {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'date': '2026-10-02', 'platform': 'TV', 'eps': 12},
            'score': 0.93,
          },
        ],
        'chain': {
          'subjects': [
            {'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季', 'date': '2026-10-02', 'platform': 'TV', 'eps': 12},
          ],
          'episodes': {
            '568244': [for (var i = 1; i <= 12; i++) episode(i)],
          },
          'relations': {},
        },
      };

  String kusuriya(int i) => '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv';
  List<MoListedEntry> eps(String dir, Iterable<int> list) => [
        for (final i in list) MoListedEntry(name: kusuriya(i), isDirectory: false, locator: '/$dir/$i.mkv', size: 1),
      ];
  Iterable<http.BaseRequest> nonMeta() => requests.where((r) => r.url.path != '/v1/meta');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    settings = MoRecognitionSettings()..debugSet(enabled: true, promptAnswered: true);
    requests = [];
    batches = [];
    dataVersion = '2026-11-10';
    timers = [];
    moved = [];
    client = MoBangumiClient(
      httpClient: MockClient((r) async {
        requests.add(r);
        final path = r.url.path;
        if (path == '/v1/meta') return json({'data_version': dataVersion, 'matcher_version': '1.0.0+o.aaaa1111'});
        if (path == '/v1/match/batch') {
          final body = (jsonDecode(r.body) as Map).cast<String, Object?>();
          batches.add(body);
          return json({
            'matcher_version': '1.0.0+o.aaaa1111',
            'results': [
              for (final g in (body['groups'] as List).cast<Map>())
                (g['titles'] as List).any((t) => '$t'.contains('药屋') || '$t'.toLowerCase().contains('kusuriya'))
                    ? autoResult()
                    : {'state': 'unmatched', 'subject_id': null, 'score': 0.1, 'reason': null, 'candidates': [], 'chain': null},
            ],
          });
        }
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
      timer: (d, f) {
        final t = _FakeTimer(d, f);
        timers.add(t);
        return t;
      },
      moveWatchHistory: (from, to) async {
        moved.add((from, to));
        return 1;
      },
    );
    await store.setRoots(nas, {'连载中': '/连载中'});
    await store.applyListing(source: nas, relPath: tv, locator: '/tv/', mtime: 1, entries: const [
      MoListedEntry(name: '药屋少女的呢喃 第三季', isDirectory: true, locator: '/$show/'),
    ]);
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 1, entries: eps(show, [49, 50, 51]));
    await store.applyListing(source: nas, relPath: movie, locator: '/m/', mtime: 1, entries: const [
      MoListedEntry(name: 'Starfall 2014 IMAX BluRay 1080p AVC DTS-HD MA 5.1 x264-MgX [ETRX].mkv', isDirectory: false, locator: '/m/i.mkv', size: 1),
    ]);
  });

  tearDown(() async {
    MoMediaDisplayName.recognizedLookup = null;
    recognition.dispose();
    await db.close();
  });

  Future<Map<String, Object?>> fileRow(int ep) async =>
      (await db.db.query('files', where: 'rel_path LIKE ? AND missing_since IS NULL', whereArgs: ['%- $ep %'])).single;

  group('多一集', () {
    test('已认出的番多一集：用本机存的章节对集，一个请求都不发（连 /v1/meta 都不问）', () async {
      await recognition.run();
      expect((await fileRow(49))['episode_id'], 9001);
      requests.clear();
      await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: eps(show, [49, 50, 51, 52]));
      await recognition.run();
      expect(requests, isEmpty, reason: '应为 0 个请求');
      final row = await fileRow(52);
      expect(row['subject_id'], 568244);
      expect(row['episode_id'], 9004, reason: '文件 52 按连续集数对到第 4 集（组里已有的就是这么对的）');
      expect(row['episode_number'], 4);
      expect(row['episode_wait'], 0);
      expect((await store.storedGroups())['${nas.key}|$show']!.state, MoRecState.auto);
    });

    test('本机章节里没有这一集：只记番名、标成等章节，不对到别的集；章节更新后再对上', () async {
      await recognition.run();
      requests.clear();
      await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: eps(show, [49, 50, 51, 61]));
      await recognition.run();
      var row = await fileRow(61);
      expect(row['subject_id'], 568244);
      expect(row['episode_id'], isNull, reason: '不乱对');
      expect(row['episode_number'], isNull);
      expect(row['episode_wait'], 1);
      expect(nonMeta(), isEmpty);

      // 章节更新了（比如在播的番一天一次重取以后多了第 13 集）：下一遍识别在本机对上。
      final cache = MoDbBangumiCache(store.database);
      await cache.write('${client.cacheScope}episodes', '568244',
          jsonEncode([for (var i = 1; i <= 13; i++) episode(i)]), DateTime.now());
      await recognition.run();
      row = await fileRow(61);
      expect(row['episode_id'], 9013);
      expect(row['episode_number'], 13);
      expect(row['episode_wait'], 0);
      expect(nonMeta(), isEmpty);
    });

    test('塞进来的是别的番（作品名对不上）：照平常整组重认', () async {
      await recognition.run();
      batches.clear();
      await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: [
        ...eps(show, [49, 50, 51]),
        const MoListedEntry(name: '[Group] Some Other Show - 01 [1080p].mkv', isDirectory: false, locator: '/x/1.mkv', size: 1),
      ]);
      await recognition.run();
      expect(batches, hasLength(1));
    });

    test('下完任务入库（reprocessGroup 不强制）：马上认、照样在本机对集，不联网', () async {
      await recognition.run();
      requests.clear();
      await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: eps(show, [49, 50, 51, 52]));
      await recognition.reprocessGroup(nas, show, force: false);
      expect(nonMeta(), isEmpty);
      expect((await fileRow(52))['episode_id'], 9004);
    });
  });

  group('攒成一批', () {
    test('扫描完等 30 秒没有新的扫描才认；中间又扫了一次就重新计时', () async {
      final scanner = MoLibraryScanner(store: () async => store, listerFor: (s) async => null);
      addTearDown(scanner.dispose);
      // attach 会从偏好里重读开关。
      await (await SharedPreferences.getInstance()).setBool(MoRecognitionSettings.enabledKey, true);
      await recognition.attach(scanner: scanner);
      final daily = timers.where((t) => t.duration == MoLibraryRecognition.dailyFirst).toList();
      expect(daily, hasLength(1), reason: '联网识别开着：排了例行识别');
      await scanner.scan();
      final first = timers.lastWhere((t) => t.duration == MoLibraryRecognition.batchDelay);
      expect(batches, isEmpty, reason: '还没到 30 秒');
      await scanner.scan();
      final second = timers.lastWhere((t) => t.duration == MoLibraryRecognition.batchDelay);
      expect(first.cancelled, isTrue);
      expect(identical(first, second), isFalse);
      second.fire();
      for (var i = 0; i < 50 && (recognition.isRunning || batches.isEmpty); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(batches, hasLength(1), reason: '一次批量发');
    });
  });

  group('数据版本', () {
    test('元信息一天问一次；数据版本变了，认不出和待确认的组再认一次（每天最多一次），自动认出的不动', () async {
      await recognition.run();
      expect(requests.where((r) => r.url.path == '/v1/meta'), hasLength(1));
      expect((await store.storedGroups())['${nas.key}|$movie']!.state, MoRecState.unmatched);
      batches.clear();
      requests.clear();
      await recognition.run();
      expect(requests, isEmpty, reason: '一天之内不再问元信息，也没有要认的');

      // 过了一天，数据版本变了。
      final prefs = await SharedPreferences.getInstance();
      dataVersion = '2026-11-11';
      await prefs.remove(MoLibraryRecognition.metaAtKey);
      await recognition.run();
      expect(batches, hasLength(1));
      final titles = [for (final g in (batches.single['groups'] as List).cast<Map>()) ...(g['titles'] as List)];
      expect(titles.any((t) => '$t'.contains('药屋') || '$t'.toLowerCase().contains('kusuriya')), isFalse, reason: '自动认出的不重认');

      // 同一天里数据版本又变了：今天已经重认过，不再重认。
      batches.clear();
      dataVersion = '2026-11-12';
      await prefs.remove(MoLibraryRecognition.metaAtKey);
      await recognition.run();
      expect(batches, isEmpty);
    });

    test('联网识别关着：不问元信息、不排例行识别', () async {
      await settings.setEnabled(false);   // 存进设置：attach 会重读（没存过的按开算）
      final scanner = MoLibraryScanner(store: () async => store, listerFor: (s) async => null);
      addTearDown(scanner.dispose);
      await recognition.attach(scanner: scanner);
      await recognition.run();
      expect(requests, isEmpty);
      expect(timers.where((t) => t.duration == MoLibraryRecognition.dailyFirst), isEmpty);
    });

    test('来源是 Bangumi 官方：认不出的组每 7 天再认一次', () async {
      final bgmRequests = <http.BaseRequest>[];
      final bgm = MoBangumiClient(
        httpClient: MockClient((r) async {
          bgmRequests.add(r);
          if (r.url.path == '/v0/search/subjects') return json({'data': []});
          return json({}, 404);
        }),
        version: '0.1.0',
        enabled: () => settings.enabled,
        delay: (_) async {},
      );
      var now = DateTime(2026, 11, 18, 12);
      final rec = MoLibraryRecognition(
        store: () async => store,
        repository: (s) async => MoBangumiRepository(bgm, _NoCache(), clock: () => now),
        settings: settings,
        names: MoLibraryNames(),
        clock: () => now,
        moveWatchHistory: (a, b) async => 0,
      );
      addTearDown(rec.dispose);
      await rec.run();
      expect((await store.storedGroups())['${nas.key}|$movie']!.state, MoRecState.unmatched);
      bgmRequests.clear();
      now = now.add(const Duration(days: 3));
      await rec.run();
      expect(bgmRequests, isEmpty, reason: '不到 7 天');
      now = now.add(const Duration(days: 5));
      await rec.run();
      expect(bgmRequests.where((r) => r.url.path == '/v0/search/subjects'), isNotEmpty, reason: '到了 7 天');
    });
  });

  group('改名、搬家', () {
    test('文件夹改名：识别结果、组的结论、单个文件的人工指定、观看进度迁到新路径，不联网', () async {
      await recognition.run();
      await store.putOverride(nas, MoOverride(relPath: '$show/${kusuriya(50)}', scope: 'file', subjectId: 568244));
      requests.clear();
      const renamed = '$tv/药屋 S3';
      await store.applyListing(source: nas, relPath: tv, locator: '/tv/', mtime: 2, entries: const [
        MoListedEntry(name: '药屋 S3', isDirectory: true, locator: '/$renamed/'),
      ]);
      await store.applyListing(source: nas, relPath: renamed, locator: '/$renamed/', mtime: 2, entries: [
        for (final i in [49, 50, 51]) MoListedEntry(name: kusuriya(i), isDirectory: false, locator: '/$renamed/$i.mkv', size: 1),
      ]);
      await recognition.run();
      expect(nonMeta(), isEmpty);
      expect((await fileRow(49))['dir_path'], renamed);
      expect((await fileRow(49))['episode_id'], 9001);
      expect((await db.db.query('files', where: 'dir_path = ?', whereArgs: [show])), isEmpty, reason: '旧行迁完删掉');
      final g = (await store.storedGroups())['${nas.key}|$renamed']!;
      expect(g.state, MoRecState.auto);
      expect(g.subjectId, 568244);
      expect((await store.overrides(nas)).single.relPath, '$renamed/${kusuriya(50)}');
      expect(moved, hasLength(3));
      expect(moved.first.$1, contains('/$show/'));
      expect(moved.first.$2, contains('/$renamed/'));
    });

    test('对不上唯一的就不迁：两个旧文件都对得上、或者一个旧文件对得上两个新文件', () async {
      final t = DateTime(2026, 11, 1);
      MoListedEntry f(String dir) => MoListedEntry(name: 'Show - 01.mkv', isDirectory: false, locator: '/$dir/1.mkv', size: 5, modified: t);
      MoListedEntry d(String name) => MoListedEntry(name: name, isDirectory: true, locator: '/x/$name/');
      await store.applyListing(source: nas, relPath: 'x', locator: '/x/', mtime: 1, entries: [d('A'), d('B'), d('Z')]);
      await store.applyListing(source: nas, relPath: 'x/A', locator: '/x/A/', mtime: 1, entries: [f('A')]);
      await store.applyListing(source: nas, relPath: 'x/B', locator: '/x/B/', mtime: 1, entries: [f('B')]);
      await db.db.update('files', {'subject_id': 1, 'series_title': 'S'}, where: "dir_path IN ('x/A', 'x/B')");
      // A、B 都不见了，C 出现了一个一样的：两个候选，不迁。
      await store.applyListing(source: nas, relPath: 'x', locator: '/x/', mtime: 2, entries: [d('C'), d('Z')]);
      await store.applyListing(source: nas, relPath: 'x/C', locator: '/x/C/', mtime: 1, entries: [f('C')]);
      var r = await store.migrateMoved();
      expect(r.files, 0);
      expect((await db.db.query('files', where: "dir_path = 'x/C'")).single['subject_id'], isNull);

      // 一个旧文件、两个新文件：也不迁。
      await store.applyListing(source: nas, relPath: 'y', locator: '/y/', mtime: 1, entries: [d('P'), d('W')]);
      await store.applyListing(source: nas, relPath: 'y/P', locator: '/y/P/', mtime: 1, entries: [
        MoListedEntry(name: 'Other - 02.mkv', isDirectory: false, locator: '/y/P/2.mkv', size: 7, modified: t),
      ]);
      await db.db.update('files', {'subject_id': 2}, where: "dir_path = 'y/P'");
      await store.applyListing(source: nas, relPath: 'y', locator: '/y/', mtime: 2, entries: [d('Q'), d('R'), d('W')]);
      for (final dir in ['Q', 'R']) {
        await store.applyListing(source: nas, relPath: 'y/$dir', locator: '/y/$dir/', mtime: 1, entries: [
          MoListedEntry(name: 'Other - 02.mkv', isDirectory: false, locator: '/y/$dir/2.mkv', size: 7, modified: t),
        ]);
      }
      r = await store.migrateMoved();
      expect(r.files, 0);

      // 大小或修改时间不一样：不是同一个文件。
      await store.applyListing(source: nas, relPath: 'z', locator: '/z/', mtime: 1, entries: [d('M'), d('V')]);
      await store.applyListing(source: nas, relPath: 'z/M', locator: '/z/M/', mtime: 1, entries: [
        MoListedEntry(name: 'Third - 03.mkv', isDirectory: false, locator: '/z/M/3.mkv', size: 9, modified: t),
      ]);
      await store.applyListing(source: nas, relPath: 'z', locator: '/z/', mtime: 2, entries: [d('N'), d('V')]);
      await store.applyListing(source: nas, relPath: 'z/N', locator: '/z/N/', mtime: 1, entries: [
        MoListedEntry(name: 'Third - 03.mkv', isDirectory: false, locator: '/z/N/3.mkv', size: 9, modified: t.add(const Duration(minutes: 1))),
      ]);
      r = await store.migrateMoved();
      expect(r.files, 0);
    });

    test('改了名字但作品名、集数、大小、修改时间都一样：也算同一个文件', () async {
      final t = DateTime(2026, 11, 1);
      MoListedEntry d(String name) => MoListedEntry(name: name, isDirectory: true, locator: '/k/$name/');
      await store.applyListing(source: nas, relPath: 'k', locator: '/k/', mtime: 1, entries: [d('A'), d('W')]);
      await store.applyListing(source: nas, relPath: 'k/A', locator: '/k/A/', mtime: 1, entries: [
        MoListedEntry(name: '[GroupA] Kusuriya no Hitorigoto - 05 [1080p].mkv', isDirectory: false, locator: '/k/A/5.mkv', size: 11, modified: t),
      ]);
      await db.db.update('files', {'subject_id': 568244, 'episode_id': 9005}, where: "dir_path = 'k/A'");
      await store.applyListing(source: nas, relPath: 'k', locator: '/k/', mtime: 2, entries: [d('B'), d('W')]);
      await store.applyListing(source: nas, relPath: 'k/B', locator: '/k/B/', mtime: 1, entries: [
        MoListedEntry(name: 'Kusuriya no Hitorigoto - 05.mkv', isDirectory: false, locator: '/k/B/5.mkv', size: 11, modified: t),
      ]);
      final r = await store.migrateMoved();
      expect(r.files, 1);
      expect((await db.db.query('files', where: "dir_path = 'k/B'")).single['episode_id'], 9005);
    });
  });

  group('底座的观看记录', () {
    test('movePath：旧路径的记录挪到新路径；新路径已经有记录时不动', () async {
      final wh = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
              version: 2, singleInstance: false, onCreate: (db, v) => WatchHistoryDatabase.applyMigrations(db, 0, 2)));
      addTearDown(wh.close);
      Map<String, Object?> row(String path) => {
            'file_path': path,
            'anime_name': '药屋',
            'watch_progress': 0.5,
            'last_position': 600,
            'duration': 1440,
            'last_watch_time': '2026-11-18T12:00:00',
            'is_from_scan': 0,
          };
      await wh.insert('watch_history', row('webdav://conn-1/old/1.mkv'));
      expect(await WatchHistoryDatabase.movePathIn(wh, 'webdav://conn-1/old/1.mkv', 'webdav://conn-1/new/1.mkv'), 1);
      final moved = (await wh.query('watch_history')).single;
      expect(moved['file_path'], 'webdav://conn-1/new/1.mkv');
      expect(moved['last_position'], 600);
      await wh.insert('watch_history', row('webdav://conn-1/old/2.mkv'));
      await wh.insert('watch_history', row('webdav://conn-1/new/2.mkv'));
      expect(await WatchHistoryDatabase.movePathIn(wh, 'webdav://conn-1/old/2.mkv', 'webdav://conn-1/new/2.mkv'), 0);
    });
  });
}

/// 什么都不存的缓存（Bangumi 那条测试每次都真的去问假服务器）。
class _NoCache implements MoBangumiCache {
  @override
  Future<({String json, DateTime fetchedAt})?> read(String kind, String key) async => null;
  @override
  Future<void> write(String kind, String key, String json, DateTime fetchedAt) async {}
}
