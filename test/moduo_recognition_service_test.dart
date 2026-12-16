import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_client.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_models.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_repository.dart';
import 'package:nipaplay/moduo/home/mo_home_model.dart';
import 'package:nipaplay/moduo/library/mo_library_db.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';
import 'package:nipaplay/moduo/library/mo_series_index.dart';
import 'package:nipaplay/moduo/library/mo_library_correction.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition_store.dart';
import 'package:nipaplay/moduo/library/mo_library_scanner.dart';
import 'package:nipaplay/moduo/library/mo_library_source.dart';
import 'package:nipaplay/moduo/library/mo_library_store.dart';
import 'package:nipaplay/moduo/library/mo_recognizer.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/media/mo_release_name.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 识别调度、结果落库、显示名。数据库用内存里的 SQLite，Bangumi 用录下来的响应。
void main() {
  sqfliteFfiInit();
  final fixture = (jsonDecode(File('test/fixtures/moduo_bangumi_recorded.json').readAsStringSync()) as Map)
      .cast<String, Object?>();
  final searches = (fixture['search'] as Map).cast<String, Object?>();
  final episodes = (fixture['episodes'] as Map).cast<String, Object?>();

  const nas = MoSourceRef(MoSourceKind.webdav, 'conn-1', label: 'NAS');
  const show = '连载中/2026年10月TV/药屋少女的呢喃 第三季';

  late MoLibraryDb db;
  late MoLibraryStore store;
  late List<http.BaseRequest> requests;
  late MoRecognitionSettings settings;
  late MoLibraryNames names;
  late Directory posters;
  late MoLibraryRecognition recognition;

  http.Response json(Object? body, [int status = 200]) => http.Response(jsonEncode(body), status,
      headers: {'content-type': 'application/json; charset=utf-8'});

  setUp(() async {
    db = await MoLibraryDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
    store = MoLibraryStore(db);
    requests = [];
    settings = MoRecognitionSettings()..debugSet(enabled: false, promptAnswered: false);
    names = MoLibraryNames();
    posters = await Directory.systemTemp.createTemp('mo_posters');
    final client = MoBangumiClient(
      httpClient: MockClient((r) async {
        requests.add(r);
        if (r.url.host == 'lain.bgm.tv') return http.Response.bytes([1, 2, 3], 200);
        if (r.url.path == '/v0/search/subjects') {
          final body = jsonDecode(r.body) as Map;
          var key = MoBangumiRepository.normalizeKeyword(body['keyword'] as String);
          final air = ((body['filter'] as Map)['air_date'] as List?)?.cast<String>();
          if (air != null) key = '$key|${air.first.substring(2, 6)}-${int.parse(air.last.substring(1, 5)) - 1}';
          return json({'data': searches[key] ?? []});
        }
        if (r.url.path == '/v0/episodes') {
          if (r.url.queryParameters['subject_id'] == '604826') {
            return json({
              'total': 1,
              'data': [
                {'id': 1588712, 'type': 0, 'sort': 1, 'ep': 1, 'name': '', 'name_cn': ''},
              ],
            });
          }
          return json(episodes[r.url.queryParameters['subject_id']] ?? {'data': [], 'total': 0});
        }
        if (r.url.path == '/v0/subjects/604826') {
          return json({'id': 604826, 'name': '超かぐや姫！', 'name_cn': '超辉夜姬！', 'date': '2026-01-22', 'platform': '剧场版', 'eps': 1});
        }
        if (r.url.path == '/v0/subjects/568244') {
          return json({
            'id': 568244, 'name': '薬屋のひとりごと 第3期', 'name_cn': '药屋少女的呢喃 第三季',
            'date': '2026-10-02', 'platform': 'TV', 'eps': 12,
            'images': {'common': 'https://lain.bgm.tv/r/400/pic/cover/l/x.jpg'},
          });
        }
        return json({}, 404);
      }),
      version: '0.1.0',
      enabled: () => settings.enabled,
      delay: (_) async {},
    );
    recognition = MoLibraryRecognition(
      store: () async => store,
      repository: (s) async => MoBangumiRepository(client, MoDbBangumiCache(s.database)),
      settings: settings,
      names: names,
      posterDir: () async => posters,
    );
    // 扫到的文件：药屋第三季 49～51，一部电影。
    await store.setRoots(nas, {'连载中': '/连载中'});
    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 1, entries: [
      for (var i = 49; i <= 51; i++)
        MoListedEntry(
          name: '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv',
          isDirectory: false,
          locator: '/$show/$i.mkv',
          size: 1,
        ),
    ]);
    await store.applyListing(source: nas, relPath: '连载中/电影/星落', locator: '/m/', mtime: 1, entries: const [
      MoListedEntry(
          name: 'Starfall 2014 IMAX BluRay 1080p AVC DTS-HD MA 5.1 x264-MgX [ETRX].mkv',
          isDirectory: false,
          locator: '/m/i.mkv',
          size: 1),
    ]);
  });

  tearDown(() async {
    MoMediaDisplayName.recognizedLookup = null;
    await db.close();
    await posters.delete(recursive: true);
  });

  test('数据库从第 1 版升到第 2 版：加表、加列，可以重复跑', () async {
    await MoLibraryDb.applyMigrations(db.db, 1, 2);
    final tables = await db.db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
    expect(tables.map((r) => r['name']), containsAll(['groups', 'overrides', 'bgm_cache', 'posters']));
    final columns = (await db.db.rawQuery('PRAGMA table_info(files)')).map((r) => r['name']);
    expect(columns, containsAll(['subject_id', 'series_title', 'episode_id', 'episode_title']));
  });

  test('联网识别关着：不识别、不发请求', () async {
    await recognition.run();
    expect(requests, isEmpty);
    expect(await store.storedGroups(), isEmpty);
  });

  test('打开以后：认出来的落库，认不出的当普通视频；文件对上集', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    final groups = await store.storedGroups();
    expect(groups['${nas.key}|$show']!.state, MoRecState.auto);
    expect(groups['${nas.key}|$show']!.subjectId, 568244);
    expect(groups['${nas.key}|连载中/电影/星落']!.state, MoRecState.unmatched);
    final row = (await db.db.query('files', where: "rel_path LIKE '%- 49 %'")).single;
    expect(row['subject_id'], 568244);
    expect(row['episode_title'], '蝗虫');
    expect(row['episode_number'], 1);
    expect(recognition.counts.recognized, 1);
    expect(recognition.counts.unmatched, 1);
    // 海报下好了。
    final poster = names.posterOf(568244);
    expect(poster, isNotNull);
    expect(File(poster!).readAsBytesSync(), [1, 2, 3]);
  });

  test('显示名：番名换成识别出来的，集后面跟集名；首页文件夹卡换成海报卡', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    names.install();
    const path = 'webdav://conn-1/$show/49.mkv';
    final name = MoMediaDisplayName.of(videoPath: path);
    expect(name.work, '药屋少女的呢喃 第三季');
    // 集号写条目里的：文件是第 49 集（连续集数），条目里是第 1 集。
    expect(name.episodeLine, '第 1 集 · 蝗虫');
    expect(name.full, '药屋少女的呢喃 第三季 第 1 集');
    // 没识别的照旧。
    expect(MoMediaDisplayName.of(videoPath: 'webdav://conn-1/m/i.mkv').recognized, isFalse);

    final folder = (await store.folders()).firstWhere((f) => f.dirPath == show);
    expect(folder.subjectId, 568244);
    final entries = moBuildFolderEntries([
      MoLibraryFolder(
        path: 'webdav://conn-1/$show',
        name: '药屋少女的呢喃 第三季',
        videos: folder.videos,
        latestModified: DateTime(2026, 11, 1),
        series: MoFolderSeries(
          subjectId: 568244,
          title: folder.seriesTitle!,
          posterPath: names.posterOf(568244),
          totalEpisodes: (await store.subjectEpisodeTotals([568244]))[568244],
          episodeNumbers: folder.episodeNumbers,
        ),
      ),
    ], [
      WatchHistoryItem(
        filePath: 'webdav://conn-1/$show/50.mkv',
        animeName: '',
        watchProgress: 1,
        lastPosition: 1440000,
        duration: 1440000,
        lastWatchTime: DateTime(2026, 11, 2),
      ),
    ], now: DateTime(2026, 11, 14));
    final card = entries.recent.single;
    expect(card.title, '药屋少女的呢喃 第三季');
    expect(card.posterPath, isNotNull);
    // 文件是第 49～51 集（连续集数），不写「看到第 N 集」，写数量。
    expect(card.meta, '看了 1 集 · 共 12 集');
    expect(card.progress, closeTo(1 / 12, 0.001));
  });

  test('取集号的规则——知道条目集号写条目的；不知道、SP、剧场版照文件名', () {
    MoReleaseName p(String n) => MoReleaseName.parse(n);
    const kusuriya = '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - 50 [WebRip 1080p].mkv';
    expect(moEpisodeLabel(p(kusuriya), subjectEpisode: 2), '第 2 集');
    expect(moEpisodeLabel(p(kusuriya)), '第 50 集', reason: '不知道是条目的第几集时照文件名');
    expect(moEpisodeLabel(p('[G] Show - 49-50 [1080p].mkv'), subjectEpisode: 1), '第 1-2 集');
    expect(moEpisodeLabel(p('[G] Show - SP01 [1080p].mkv'), subjectEpisode: 1), 'SP 1');
    expect(moEpisodeLabel(p('[Pre-T] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P].mkv'), subjectEpisode: 1), isNull);
  });

  test('看了一半也不算「未观看」：写开始看的那一集', () {
    final result = moBuildFolderEntries([
      MoLibraryFolder(
        path: 'D:/E',
        name: '新世纪星舰战士',
        videos: const ['D:/E/01.mkv', 'D:/E/02.mkv'],
        latestModified: DateTime(2026, 11, 1),
        series: const MoFolderSeries(
            subjectId: 265, title: '新世纪星舰战士', totalEpisodes: 26, episodeNumbers: {'D:/E/01.mkv': 1, 'D:/E/02.mkv': 2}),
      ),
    ], [
      WatchHistoryItem(
        filePath: 'D:/E/02.mkv',
        animeName: '',
        watchProgress: 0.4,
        lastPosition: 600000,
        duration: 1440000,
        lastWatchTime: DateTime(2026, 11, 2),
      ),
    ], now: DateTime(2026, 11, 14));
    final card = result.recent.single;
    expect(card.meta, '看到第 2 集 · 共 26 集');
    expect(card.progress, 0, reason: '底边进度按看完的算');
    expect(result.unseen, isEmpty, reason: '开始看了就不在「还没开始看」里');
  });

  test('只有 1 集的条目（剧场版）：不写集数，写「未观看」「还剩 N 分钟」「已看完」', () {
    String metaFor(double progress) {
      final r = moBuildFolderEntries([
        MoLibraryFolder(
          path: 'D:/M',
          name: '超辉夜姬！',
          videos: const ['D:/M/Movie.mkv'],
          latestModified: DateTime(2026, 11, 1),
          series: const MoFolderSeries(
              subjectId: 604826, title: '超辉夜姬！', totalEpisodes: 1, episodeNumbers: {'D:/M/Movie.mkv': 1}),
        ),
      ], [
        if (progress > 0)
          WatchHistoryItem(
            filePath: 'D:/M/Movie.mkv',
            animeName: '',
            watchProgress: progress,
            lastPosition: (6000000 * progress).round(),
            duration: 6000000,
            lastWatchTime: DateTime(2026, 11, 2),
          ),
      ], now: DateTime(2026, 11, 14));
      return r.recent.single.meta;
    }

    expect(metaFor(0), '未观看');
    expect(metaFor(0.48), '还剩 52 分钟');
    expect(metaFor(1), '已看完');
  });

  test('同一个条目的几个文件夹合成一张海报卡；「已识别」按条目数', () async {
    MoLibraryFolder folder(String path, List<String> videos, Map<String, double> eps) => MoLibraryFolder(
          path: path,
          name: '药屋少女的呢喃 第三季',
          videos: videos,
          latestModified: DateTime(2026, 11, 1),
          series: MoFolderSeries(
              subjectId: 568244, title: '药屋少女的呢喃 第三季', totalEpisodes: 12, episodeNumbers: eps),
        );
    WatchHistoryItem done(String path) => WatchHistoryItem(
          filePath: path,
          animeName: '',
          watchProgress: 1,
          lastPosition: 1440000,
          duration: 1440000,
          lastWatchTime: DateTime(2026, 11, 2),
        );
    final result = moBuildFolderEntries([
      folder('D:/A', ['D:/A/Show - 01.mkv', 'D:/A/Show - 02.mkv'],
          {'D:/A/Show - 01.mkv': 1, 'D:/A/Show - 02.mkv': 2}),
      folder('webdav://c/A', ['webdav://c/A/Show - 01.mkv'], {'webdav://c/A/Show - 01.mkv': 1}),
      MoLibraryFolder(path: 'D:/B', name: '别的', videos: const ['D:/B/x.mkv'], latestModified: DateTime(2026, 10, 1)),
    ], [
      done('D:/A/Show - 01.mkv'),
      done('webdav://c/A/Show - 01.mkv'),
    ], now: DateTime(2026, 11, 14));
    expect(result.recent, hasLength(2));
    final card = result.recent.first;
    expect(card.videos, hasLength(3));
    // 同一集两个版本只算一集；文件集号在 1～12 里，写「看到第 1 集」。
    expect(card.meta, '看到第 1 集 · 共 12 集');
    expect(result.unseen.single.title, '别的');
    expect(result.unseenSeries, isFalse);

    settings.debugSet(enabled: true);
    await recognition.run();
    expect(recognition.counts.recognized, 1);
  });

  const movieDir = '连载中/剧场版/超时空辉夜姬！';
  const movieName = '[Pre-T&饭团摸鱼部&Z-Raws] 超时空辉夜姬 Chou Kaguya-hime! [WebRip 1080P HEVC 10Bit EAC3&AAC MKV][简繁日内封].mkv';

  /// 照旧的规则落库的剧场版：只有条目，没有集。
  Future<void> oldMovieResult() async {
    await store.applyListing(source: nas, relPath: movieDir, locator: '/k/', mtime: 1, entries: const [
      MoListedEntry(name: movieName, isDirectory: false, locator: '/k/a.mkv', size: 1),
    ]);
    final g = (await store.recognitionGroups()).firstWhere((g) => g.group.groupDir == movieDir);
    await store.writeRecognition(
      source: nas,
      group: g.group,
      result: const MoRecResult(
        state: MoRecState.auto,
        subject: MoBgmSubject(id: 604826, name: '超かぐや姫！', nameCn: '超辉夜姬！', eps: 1),
        score: 1,
        files: {'$movieDir/$movieName': MoRecFileMatch(subjectId: 604826, subjectTitle: '超辉夜姬！')},
      ),
      filesSig: moGroupFilesSignature(g.group.files.map((f) => f.relPath)),
    );
  }

  Future<Map<String, Object?>> movieRow() async =>
      (await store.database.query('files', where: 'rel_path = ?', whereArgs: ['$movieDir/$movieName'])).single;

  test('以前识别的剧场版只记了条目、没记集，启动时只用本机存着的资料补成第 1 集，一个请求都不发；番名先读好', () async {
    settings.debugSet(enabled: true);
    await oldMovieResult();
    // 本机存着的资料早就过期；客户端一被调用就记下并报错。
    var calls = 0;
    final client = MoBangumiClient(
      httpClient: MockClient((r) async {
        calls++;
        throw http.ClientException('不该联网');
      }),
      version: '0.1.0',
      enabled: () => true,
      delay: (_) async {},
    );
    final cache = MoDbBangumiCache(store.database);
    final old = DateTime(2020, 1, 1);
    await cache.write('${client.cacheScope}subject', '604826',
        jsonEncode({'id': 604826, 'name': '超かぐや姫！', 'name_cn': '超辉夜姬！', 'platform': '剧场版', 'eps': 1}), old);
    await cache.write('${client.cacheScope}episodes', '604826',
        jsonEncode([{'id': 1588712, 'type': 0, 'sort': 1, 'ep': 1, 'name': '', 'name_cn': ''}]), old);
    // 补集号读本机资料时先卡住：这时番名应该已经读好了。
    final gate = Completer<void>();
    final startup = MoLibraryRecognition(
      store: () async => store,
      repository: (s) async => MoBangumiRepository(client, _GatedCache(cache, gate.future)),
      settings: settings,
      names: names,
      posterDir: () async => posters,
    );
    final attaching = startup.attach(scanner: MoLibraryScanner(store: () async => store));
    for (var i = 0; i < 100 && names.rows.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final before = names.rows.firstWhere((r) => r.subjectId == 604826);
    expect(before.seriesTitle, '超辉夜姬！', reason: '番名不等补集号');
    expect(before.episodeId, isNull);
    gate.complete();
    await attaching;
    final row = await movieRow();
    expect(row['episode_id'], 1588712);
    expect(row['episode_number'], 1);
    expect(names.rows.firstWhere((r) => r.subjectId == 604826).episodeNumber, 1, reason: '补到了再读一次番名');
    expect(calls, 0, reason: '启动那一遍一个请求都不发');
  });

  test('启动时本机没有这部的资料就跳过，也不联网', () async {
    settings.debugSet(enabled: true);
    await oldMovieResult();
    final before = requests.length;
    await recognition.attach(scanner: MoLibraryScanner(store: () async => store));
    expect((await movieRow())['episode_id'], isNull);
    expect(requests.length, before);
  });

  test('识别完那一遍照常取资料，把以前的剧场版补成第 1 集（不重新识别这一组）', () async {
    settings.debugSet(enabled: true);
    await oldMovieResult();
    await recognition.run();
    final row = await movieRow();
    expect(row['subject_id'], 604826);
    expect(row['episode_id'], 1588712);
    expect(requests.where((r) => r.url.path == '/v0/search/subjects' && utf8.decode((r as http.Request).bodyBytes).contains('辉夜')), isEmpty);
  });

  test('未识别只有一个算法：没对上番剧的视频——组里已经各自带了条目的文件不算', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    final correction = MoLibraryCorrection(store: () async => store, recognition: recognition, sources: () async => [nas]);
    final group = (await correction.unmatched()).single;
    expect(group.groupDir, '连载中/电影/星落');
    final unmatched = (await store.database.rawQuery('SELECT COUNT(*) AS n FROM files WHERE subject_id IS NULL')).first['n']! as int;
    expect(await MoSeriesIndex.countUnrecognized(store: store), unmatched);
    expect(unmatched, greaterThanOrEqualTo(1));
    // 实机那种：组还是「没认出」，文件却已经有了条目。
    await store.database.update('files', {'subject_id': 1}, where: 'dir_path = ?', whereArgs: ['连载中/电影/星落']);
    expect(await store.unrecognizedFilesIn(group.source, group.groupDir), isEmpty);
    expect(await MoSeriesIndex.countUnrecognized(store: store), unmatched - 1);
  });

  test('文件没变就不再识别（不重复查询）；加了一集只重识别那一组', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    final before = (await db.db.query('groups')).map((r) => '${r['group_dir']}=${r['recognized_at']}').toSet();
    final sent = requests.length;
    await recognition.run();
    expect(requests.length, sent, reason: '第二次一个请求都没有');
    expect((await db.db.query('groups')).map((r) => '${r['group_dir']}=${r['recognized_at']}').toSet(), before);

    await store.applyListing(source: nas, relPath: show, locator: '/$show/', mtime: 2, entries: [
      for (var i = 49; i <= 52; i++)
        MoListedEntry(
          name: '[Hanamoe Sub&KiraHouse] Kusuriya no Hitorigoto - $i [WebRip 1080p].mkv',
          isDirectory: false,
          locator: '/$show/$i.mkv',
          size: 1,
        ),
    ]);
    final beforeAdd = requests.length;
    await recognition.run();
    // 已认出的番多一集，用本机存的章节对集，不重认、不联网。
    expect(recognition.total, 0, reason: '药屋那一组在本机对集，不进识别队列');
    expect(requests.length, beforeAdd, reason: '一个请求都不发');
    final row = (await db.db.query('files', where: "rel_path LIKE '%- 52 %'")).single;
    expect(row['episode_title'], isNotNull);
    expect(row['episode_wait'], 0);
  });

  test('人工指定优先：标成「不是番剧」的不识别，自动识别不覆盖', () async {
    settings.debugSet(enabled: true);
    await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', ignored: true));
    await recognition.run();
    expect((await store.storedGroups())['${nas.key}|$show']!.state, MoRecState.ignored);
    expect((await db.db.query('files', where: 'subject_id IS NOT NULL')), isEmpty);
    await recognition.run();
    expect((await store.storedGroups())['${nas.key}|$show']!.state, MoRecState.ignored);
  });

  test('媒体库里没有了的番，海报跟着删掉', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    final poster = names.posterOf(568244)!;
    expect(File(poster).existsSync(), isTrue);
    await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', ignored: true));
    await recognition.run();
    expect(File(poster).existsSync(), isFalse);
    expect(await db.db.query('posters', where: 'subject_id = 568244'), isEmpty);
  });

  test('追番的封面：两个开关都关着时不发请求；开着时在看的先补；清理旧封面时追番的不删', () async {
    MoLibraryRecognition.followPosterGap = Duration.zero;
    addTearDown(() => MoLibraryRecognition.followPosterGap = const Duration(milliseconds: 1500));
    const follows = [(subjectId: 604826, collection: 2, hasPoster: false), (subjectId: 568244, collection: 3, hasPoster: false)];
    await recognition.fillFollowPosters(follows);
    expect(requests, isEmpty, reason: '识别、找番都关着');
    settings.debugSet(enabled: true);
    await recognition.fillFollowPosters(follows);
    final subjects = [for (final r in requests) if (r.url.path.startsWith('/v0/subjects/')) r.url.path];
    expect(subjects.first, '/v0/subjects/568244', reason: '在看的先补');
    expect(subjects, contains('/v0/subjects/604826'));
    final poster = names.posterOf(568244);
    expect(poster, isNotNull);
    expect(File(poster!).readAsBytesSync(), [1, 2, 3]);
    expect(names.posterOf(604826), isNull, reason: '条目里没有封面地址');
    // 本机文件不再是这部番（标成不是番剧），清理旧封面时它还在追，封面留着。
    final sent = requests.length;
    await recognition.fillFollowPosters(follows);
    expect(requests.length, sent, reason: '这次启动里试过的不再试');
    await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', ignored: true));
    await recognition.run();
    expect(File(poster).existsSync(), isTrue);
  });

  test('人工指定了条目：按它对集，状态是人工', () async {
    settings.debugSet(enabled: true);
    await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', subjectId: 568244));
    await recognition.run();
    final g = (await store.storedGroups())['${nas.key}|$show']!;
    expect(g.state, MoRecState.manual);
    expect(g.subjectId, 568244);
    expect((await db.db.query('files', where: "rel_path LIKE '%- 51 %'")).single['episode_number'], 3);
  });

  group('片库记录：tvshow.nfo 和文件夹名里的条目号', () {
    Future<void> putNfo(String dir, int? bangumiId, {String? title, int sigSize = 10}) async {
      final todo = await store.noteFolderNfo(nas, dir, [
        MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: '/$dir/tvshow.nfo', size: sigSize),
      ]);
      expect(todo, isNotNull);
      await store.saveFolderNfo(nas, dir, todo!.sig, MoNfoInfo(bangumiId: bangumiId, title: title));
    }

    test('NFO 里有号：照它对集，不搜索；认法记 nfo，状态算自动认出', () async {
      settings.debugSet(enabled: true);
      await putNfo(show, 568244);
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect((g.state, g.subjectId, g.matcher), (MoRecState.auto, 568244, 'nfo:1'));
      final searched = requests.where((r) => r.url.path == '/v0/search/subjects').map((r) => (jsonDecode((r as http.Request).body) as Map)['keyword']);
      expect(searched, isNot(contains(contains('Kusuriya'))), reason: '有号的那一组不再按文件名搜');
      final row = (await db.db.query('files', where: "rel_path LIKE '%- 49 %'")).single;
      expect(row['subject_id'], 568244);
      // 再跑一遍：号没变、文件没变，不动
      final sent = requests.length;
      await recognition.run();
      expect(requests.length, sent);
    });

    test('从备份导进来的结果（片库记录第二步）：照它对集，不搜索，认法记 import', () async {
      settings.debugSet(enabled: true);
      await db.db.insert('imported_groups', {'source_kind': nas.kind.name, 'source_id': nas.id, 'group_dir': show, 'subject_id': 568244, 'imported_at': 1});
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect((g.state, g.subjectId, g.matcher), (MoRecState.auto, 568244, 'import:1'));
    });

    // 优先级：人工改正 > NFO 里的条目号 > 文件夹名里的条目号 > 导进来的结果 > NFO 只有片名、去搜。
    // 导进来的条目号故意和别的来源不同，才看得出谁赢。
    Future<void> putImported(String dir, int subjectId) =>
        db.db.insert('imported_groups', {'source_kind': nas.kind.name, 'source_id': nas.id, 'group_dir': dir, 'subject_id': subjectId, 'imported_at': 1});

    test('优先级：NFO 里有号，胜过导进来的结果（认法 nfo）', () async {
      settings.debugSet(enabled: true);
      await putNfo(show, 568244);
      await putImported(show, 604826);
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect((g.state, g.subjectId, g.matcher), (MoRecState.auto, 568244, 'nfo:1'));
    });

    test('优先级：文件夹名里有号，胜过导进来的结果（认法 folder）', () async {
      settings.debugSet(enabled: true);
      const dir = '连载中/药屋 [bangumi-568244]';
      await store.applyListing(source: nas, relPath: dir, locator: '/b/', mtime: 1, entries: const [
        MoListedEntry(name: '药屋 - 49.mkv', isDirectory: false, locator: '/b/49.mkv', size: 1),
      ]);
      await putImported(dir, 604826);
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$dir']!;
      expect((g.state, g.subjectId, g.matcher), (MoRecState.auto, 568244, 'folder:1'));
    });

    test('优先级：人工改正胜过导进来的结果（状态 manual）', () async {
      settings.debugSet(enabled: true);
      await putImported(show, 604826);
      await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', subjectId: 568244));
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect((g.state, g.subjectId), (MoRecState.manual, 568244));
    });

    test('文件夹名里的 [bangumi-号]', () async {
      settings.debugSet(enabled: true);
      const dir = '连载中/药屋 [bangumi-568244]';
      await store.applyListing(source: nas, relPath: dir, locator: '/b/', mtime: 1, entries: const [
        MoListedEntry(name: '药屋 - 49.mkv', isDirectory: false, locator: '/b/49.mkv', size: 1),
      ]);
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$dir']!;
      expect((g.subjectId, g.matcher), (568244, 'folder:1'));
    });

    test('人工改正排在前面：改正了就不看 NFO', () async {
      settings.debugSet(enabled: true);
      await putNfo(show, 604826);
      await store.putOverride(nas, const MoOverride(relPath: show, scope: 'group', subjectId: 568244));
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect((g.state, g.subjectId), (MoRecState.manual, 568244));
    });

    test('联网识别关着：号只存着，不生效、不发请求', () async {
      await putNfo(show, 568244);
      await recognition.run();
      expect(requests, isEmpty);
      expect(await store.storedGroups(), isEmpty);
      expect((await store.folderHint(nas, show))!.bangumiId, 568244, reason: '号已经记下了');
    });

    test('NFO 删掉以后：这一组重新自动识别（认法不再是 nfo）', () async {
      settings.debugSet(enabled: true);
      await putNfo(show, 568244);
      await recognition.run();
      expect((await store.storedGroups())['${nas.key}|$show']!.matcher, 'nfo:1');
      expect(await store.noteFolderNfo(nas, show, const []), isNull);
      expect(await store.folderHint(nas, show), isNull);
      await recognition.run();
      final g = (await store.storedGroups())['${nas.key}|$show']!;
      expect(g.subjectId, 568244);
      expect(moIsFolderHintTag(g.matcher), isFalse);
    });

    test('只有标题（TMDB 号）的 NFO：不当号用，标题排进搜索词最前面', () async {
      await putNfo(show, null, title: '药屋少女的呢喃 第三季');
      final h = (await store.folderHint(nas, show))!;
      expect(h.bangumiId, isNull);
      expect(h.titles, ['药屋少女的呢喃 第三季']);
      final g = moGroupWithTitles(const MoRecGroup(groupDir: 'x', files: [MoRecFile(relPath: 'a', searchTitles: ['Kusuriya'])]), h.titles);
      expect(g.files.single.searchTitles, ['药屋少女的呢喃 第三季', 'Kusuriya']);
    });

    test('一个文件夹拆开的几组（键里有 //）不认 NFO 和文件夹名', () async {
      await putNfo('连载中', 568244);
      expect(await store.folderHint(nas, '连载中//药屋'), isNull);
    });

    test('NFO 记录：第一次和变了要读，读过、没变不读；不在了删掉', () async {
      const dir = '连载中/某番';
      final e = [const MoListedEntry(name: 'TVSHOW.NFO', isDirectory: false, locator: '/x/tvshow.nfo', size: 5)];
      final first = await store.noteFolderNfo(nas, dir, e);
      expect(first, isNotNull);
      await store.saveFolderNfo(nas, dir, first!.sig, null);
      expect(await store.noteFolderNfo(nas, dir, e), isNull, reason: '读过、没变');
      final changed = [const MoListedEntry(name: 'tvshow.nfo', isDirectory: false, locator: '/x/tvshow.nfo', size: 6)];
      expect(await store.noteFolderNfo(nas, dir, changed), isNotNull, reason: '大小变了');
      await store.noteFolderNfo(nas, dir, const []);
      expect(await db.db.query('folder_nfo', where: 'dir_path = ?', whereArgs: [dir]), isEmpty);
    });
  });

  test('关掉开关：已有的识别结果和缓存都留着，也不再发请求', () async {
    settings.debugSet(enabled: true);
    await recognition.run();
    settings.debugSet(enabled: false);
    final sent = requests.length;
    await recognition.run();
    expect(requests.length, sent);
    expect((await db.db.query('files', where: 'subject_id IS NOT NULL')), hasLength(3));
    expect((await db.db.query('bgm_cache')), isNotEmpty);
  });
}

/// 读之前先等 [gate] 的缓存（测试「番名不等补集号」用）。
class _GatedCache implements MoBangumiCache {
  _GatedCache(this.inner, this.gate);
  final MoBangumiCache inner;
  final Future<void> gate;
  @override
  Future<({String json, DateTime fetchedAt})?> read(String kind, String key) async {
    await gate;
    return inner.read(kind, key);
  }

  @override
  Future<void> write(String kind, String key, String json, DateTime fetchedAt) => inner.write(kind, key, json, fetchedAt);
}
