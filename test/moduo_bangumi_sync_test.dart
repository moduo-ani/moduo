import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_account.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_egress.dart';
import 'package:nipaplay/moduo/bangumi/mo_bangumi_user.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/tracking/mo_bangumi_sync.dart';
import 'package:nipaplay/moduo/tracking/mo_tracking.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nipaplay/moduo/download/mo_downloads.dart';
import 'package:nipaplay/moduo/download/mo_downloads_settings.dart';
import 'package:nipaplay/moduo/subscribe/mo_auto_download.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscriptions.dart';

/// 连接 Bangumi（令牌、到期日、旧的明文令牌）、带令牌请求的出口、同步规则。
/// 只用假的 Bangumi（MockClient），不联网。
const _token = 'tok_GOOD_0123456789abcdef';

/// 另一个 Bangumi 账号的令牌（换账号）。
const _otherToken = 'tok_OTHER_fedcba9876543210';

/// 假的 Bangumi：收藏、逐集、令牌状态，能切到未授权、限流、连不上。
class _FakeBangumi {
  final collections = <int, Map<String, Object?>>{};

  /// 另一个账号（[_otherToken]，id 8、bkun）的收藏。
  final otherCollections = <int, Map<String, Object?>>{};

  /// 设了就在这个路径的请求上停住，等它完成（模拟同步做到一半）。
  String? holdPath;
  Completer<void>? hold;
  final episodes = <int, Map<int, int>>{}; // 条目 → 章节 id → 状态
  final requests = <String>[];
  final writes = <String>[];
  final hosts = <String>{};
  bool offline = false;
  bool limited = false;
  bool revoked = false;
  int? expires = 1800000000; // 令牌状态接口返回的到期时间（秒）；null 表示接口 404
  DateTime now = DateTime.utc(2026, 11, 15, 12);

  static double epOf(int episodeId) => (episodeId % 100).toDouble();

  void collect(int id, int type, {int rate = 0, DateTime? at, bool noTime = false, bool other = false}) => (other ? otherCollections : collections)[id] = {
        'subject_id': id,
        'type': type,
        'rate': rate,
        if (!noTime) 'updated_at': (at ?? now).toIso8601String(),
        'subject': {'name': 'n$id', 'name_cn': '番$id', 'eps': 12},
      };

  http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});

  MockClient client() => MockClient((r) async {
        hosts.add(r.url.host);
        requests.add('${r.method} ${r.url.path}');
        if (offline) throw http.ClientException('connection refused');
        if (limited) return http.Response('', 429, headers: {'retry-after': '60'});
        if (r.url.path == '/oauth/token_status') {
          final ok = r.bodyFields['access_token'] == _token && !revoked;
          if (expires == null) return http.Response('', 404);
          return ok ? _json({'access_token': 'x', 'user_id': 7, 'expires': expires}) : _json({'error': 'invalid'}, 401);
        }
        if (holdPath != null && r.url.path == holdPath) await hold!.future;
        final other = r.headers['Authorization'] == 'Bearer $_otherToken';
        if ((r.headers['Authorization'] != 'Bearer $_token' && !other) || revoked) return _json({'title': 'Unauthorized'}, 401);
        final collections = other ? otherCollections : this.collections;
        final p = r.url.pathSegments;
        if (r.url.path == '/v0/me') {
          return other
              ? _json({'id': 8, 'username': 'bkun', 'nickname': 'B 君'})
              : _json({'id': 7, 'username': 'acheng', 'nickname': '阿澄', 'avatar': {'large': 'https://lain.bgm.tv/a.jpg'}});
        }
        if (p.length == 5 && p[1] == 'users' && p[3] == 'collections' && r.method == 'GET') {
          final c = collections[int.parse(p[4])];
          return c == null ? _json({'title': 'Not Found'}, 404) : _json(c);
        }
        if (p.length == 4 && p[1] == 'users' && p[3] == 'collections') {
          final offset = int.parse(r.url.queryParameters['offset'] ?? '0');
          final all = collections.values.toList();
          return _json({'total': all.length, 'limit': 50, 'offset': offset, 'data': all.skip(offset).take(50).toList()});
        }
        if (p.length == 6 && p[5] == 'episodes') {
          final id = int.parse(p[4]);
          if (r.method == 'GET') {
            if (!collections.containsKey(id)) return _json({'title': 'Not Found'}, 404);
            final eps = episodes[id] ?? {};
            return _json({
              'data': [for (final e in eps.entries) {'episode': {'id': e.key, 'ep': epOf(e.key), 'sort': epOf(e.key), 'type': 0}, 'type': e.value}],
            });
          }
          if (!collections.containsKey(id)) return _json({'title': 'Bad Request'}, 400);
          final b = jsonDecode(r.body) as Map;
          writes.add('PATCH $id ${b['type']} ${b['episode_id']}');
          for (final e in (b['episode_id'] as List)) {
            (episodes[id] ??= {})[e as int] = b['type'] as int;
          }
          return http.Response('', 204);
        }
        if (p.length == 5 && p[3] == 'collections' && r.method == 'POST') {
          final id = int.parse(p[4]);
          final b = jsonDecode(r.body) as Map;
          writes.add('POST $id ${b['type']} ${b['rate']}');
          final old = collections[id];
          collect(id, (b['type'] as int?) ?? (old?['type'] as int? ?? 1), rate: (b['rate'] as int?) ?? (old?['rate'] as int? ?? 0), other: other);
          return http.Response('', 204);
        }
        return _json({'title': 'Not Found'}, 404);
      });
}

/// 只数加了几个任务。
class _Downloads extends MoDownloads {
  _Downloads() : super(settings: MoDownloadsSettings(secrets: MoSecretStore.memory()), store: () async => throw StateError('不读媒体库'));
  int added = 0;
  @override
  MoDownloadsConnection get connection => MoDownloadsConnection.connected;
  @override
  Future<String> defaultSavePath() async => '';
  @override
  Future<String?> add({String? magnet, ({String name, List<int> bytes})? torrentFile, String? savePath, bool sequential = false, MoDownloadGuess? guess}) async {
    added++;
    return null;
  }
}

/// 凭据存储出错。
class _FailingSecrets extends MoSecretStore {
  _FailingSecrets() : super.memory();
  bool failWrite = false;
  bool failDelete = false;
  @override
  Future<void> write(String key, String value) => failWrite ? Future.error(const MoSecretStoreException('写入失败')) : super.write(key, value);
  @override
  Future<void> delete(String key) => failDelete ? Future.error(const MoSecretStoreException('删除失败')) : super.delete(key);
}

void main() {
  sqfliteFfiInit();

  group('出口：带令牌的请求只发 Bangumi 官方', () {
    const ua = 'Moduo/0.1.0 (desktop; open-source anime player)';
    test('白名单只有 api.bgm.tv 和 bgm.tv；令牌在请求头，查令牌状态时在请求体，不进地址', () {
      for (final call in const <MoBgmUserCall>[
        MoBgmMeCall(),
        MoBgmCollectionsCall('acheng'),
        MoBgmCollectionEpisodesCall(1),
        MoBgmPostCollectionCall(1, type: 2, rate: 9),
        MoBgmPatchEpisodesCall(1, [11], type: 2),
      ]) {
        final r = MoBangumiUserEgress.build(call, token: _token, userAgent: ua);
        expect(r.url.host, 'api.bgm.tv', reason: call.template);
        expect(r.url.scheme, 'https');
        expect(r.headers['Authorization'], 'Bearer $_token');
        expect(r.url.toString(), isNot(contains(_token)));
        expect(r.headers['User-Agent'], ua);
      }
      final status = MoBangumiUserEgress.build(const MoBgmTokenStatusCall(), token: _token, userAgent: ua);
      expect((status.url.host, status.url.path), ('bgm.tv', '/oauth/token_status'));
      expect(status.bodyFields, {'access_token': _token});
      expect(status.headers.containsKey('Authorization'), isFalse);
      expect(moBangumiTokenHosts, {'api.bgm.tv', 'bgm.tv'});
    });

    test('用户名像路径、id 不对、空令牌、没有要改的：一律拒绝', () {
      for (final bad in const <MoBgmUserCall>[
        MoBgmCollectionsCall('../me'),
        MoBgmCollectionsCall('a/b'),
        MoBgmCollectionEpisodesCall(0),
        MoBgmPostCollectionCall(1),
        MoBgmPostCollectionCall(1, type: 6),
        MoBgmPatchEpisodesCall(1, [], type: 2),
      ]) {
        expect(() => MoBangumiUserEgress.build(bad, token: _token, userAgent: ua), throwsA(isA<MoBangumiEgressRejected>()));
      }
      expect(() => MoBangumiUserEgress.build(const MoBgmMeCall(), token: ' ', userAgent: ua), throwsA(isA<MoBangumiEgressRejected>()));
    });

    test('假 Bangumi 只在测试配置下、设了环境变量才认；正式配置里环境变量不起作用', () {
      expect(MoBangumiUserEgress.testBase(environment: {'MODUO_BGM_USER_API': 'http://127.0.0.1:18090'}, profile: null), isNull);
      final t = MoBangumiUserEgress.testBase(environment: {'MODUO_BGM_USER_API': 'http://127.0.0.1:18090'}, profile: 'test')!;
      expect(MoBangumiUserEgress.build(const MoBgmMeCall(), token: _token, userAgent: ua, testBase: t).url.toString(), 'http://127.0.0.1:18090/v0/me');
      expect(MoBangumiUserEgress.hostAllowed('moduo.example', testBase: null), isFalse);
      expect(MoBangumiUserEgress.hostAllowed('mirror.bgm.example'), isFalse);
    });
  });

  group('连接、同步', () {
    late _FakeBangumi bgm;
    late MoFeedStore store;
    late MoTracking tracking;
    late MoBangumiAccount account;
    late MoBangumiSync sync;
    late MoSecretStore secrets;
    late DateTime now;
    final logs = <String>[];
    final origDebugPrint = debugPrint;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      logs.clear();
      debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
      now = DateTime(2026, 11, 15, 20);
      bgm = _FakeBangumi();
      store = await MoFeedStore.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
      secrets = MoSecretStore.memory();
      tracking = MoTracking(store: () async => store, clock: () => now, episodesOf: (_) async => null, subjectOf: (_) async => null);
      final client = MoBangumiUserClient(client: bgm.client, userAgent: 'Moduo/0.1.0 (desktop; open-source anime player)', minInterval: Duration.zero, delay: (_) async {}, clock: () => now);
      account = MoBangumiAccount(secrets: secrets, client: client, clock: () => now);
      sync = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now, pushDelay: const Duration(hours: 1));
    });
    tearDown(() async {
      debugPrint = origDebugPrint;
      sync.dispose();
      await store.db.close();
    });

    Future<Map<String, Object?>> follow(int sid) async =>
        (await store.db.query('follows', where: 'subject_id = ? AND deleted = 0', whereArgs: [sid])).single;

    Future<void> migratedFollow(int sid, int collection, {List<int> watched = const []}) async {
      await store.db.insert('follows', {
        'id': 'f$sid', 'subject_id': sid, 'title': '本机$sid', 'created_at': 1, 'updated_at': 1,
        'collection': collection, 'collection_at': 1, 'collection_origin': MoTrackOrigin.migrated,
      });
      for (final e in watched) {
        await store.db.insert('episode_marks', {'subject_id': sid, 'episode_id': e, 'ep': _FakeBangumi.epOf(e), 'main': 1, 'state': 2, 'updated_at': 1, 'origin': MoTrackOrigin.migrated});
      }
    }

    Future<void> connect() async => expect(await account.connect(_token), MoConnectResult.ok);

    test('连接：核对是谁、查令牌状态拿到期日；令牌只在凭据存储里，偏好和日志里都没有', () async {
      await connect();
      expect(account.user!.displayName, '阿澄');
      expect(account.expiresAt, DateTime.fromMillisecondsSinceEpoch(1800000000 * 1000));
      expect(account.expirySource, 'status');
      expect(await secrets.read(MoBangumiAccount.tokenKey), _token);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonEncode({for (final k in prefs.getKeys()) k: prefs.get(k)}), isNot(contains(_token)));
      expect(logs.join('\n'), isNot(contains(_token)));
      expect(logs.join('\n'), contains('令牌状态：拿到了到期日'));
      expect(bgm.hosts, {'api.bgm.tv', 'bgm.tv'});
    });

    test('查令牌状态拿不到：用连接时选的有效期；也没选：不知道到期日', () async {
      bgm.expires = null;
      expect(await account.connect(_token, validityDays: 90), MoConnectResult.ok);
      expect((account.expirySource, account.expiresAt), ('user', now.add(const Duration(days: 90))));
      expect(logs.join('\n'), contains('令牌状态：没拿到到期日'));
      await account.disconnect();
      expect(await account.connect(_token), MoConnectResult.ok);
      expect(account.expiresAt, isNull);
    });

    test('令牌不对：什么都不存；连不上：说连不上', () async {
      expect(await account.connect('tok_WRONG'), MoConnectResult.invalidToken);
      expect(await secrets.read(MoBangumiAccount.tokenKey), isNull);
      expect(account.connected, isFalse);
      bgm.offline = true;
      expect(await account.connect(_token), MoConnectResult.unavailable);
      expect(logs.join('\n'), isNot(contains('tok_WRONG')));
    });

    test('到期提醒：前 14 天起算快到期；到了就算到期', () async {
      bgm.expires = now.add(const Duration(days: 12)).millisecondsSinceEpoch ~/ 1000;
      await connect();
      expect((account.expiringSoon, account.daysLeft, account.expired), (true, 12, false));
      now = now.add(const Duration(days: 13));
      expect((account.expiringSoon, account.expired), (false, true));
    });

    test('底座明文存的令牌：搬进凭据存储，偏好里的三个键删掉，偏好文件里搜不到令牌', () async {
      SharedPreferences.setMockInitialValues({
        'bangumi_access_token': _token,
        'bangumi_user_info': jsonEncode({'id': 7, 'username': 'acheng', 'nickname': '阿澄'}),
        'bangumi_logged_in': true,
      });
      await account.load();
      expect(await secrets.read(MoBangumiAccount.tokenKey), _token);
      final prefs = await SharedPreferences.getInstance();
      for (final k in MoBangumiAccount.legacyKeys) {
        expect(prefs.containsKey(k), isFalse, reason: k);
      }
      expect(jsonEncode({for (final k in prefs.getKeys()) k: prefs.get(k)}), isNot(contains(_token)));
      expect((account.connected, account.needsCheck, account.user!.username), (true, true, 'acheng'));
      await account.check();
      expect(account.needsCheck, isFalse);
      // 凭据存储里已经有令牌：只删明文。
      SharedPreferences.setMockInitialValues({'bangumi_access_token': 'tok_OTHER'});
      expect(await account.migrateLegacy(), isFalse);
      expect(await secrets.read(MoBangumiAccount.tokenKey), _token);
      expect((await SharedPreferences.getInstance()).containsKey('bangumi_access_token'), isFalse);
    });

    test('第一次连接只拉不推：Bangumi 上「看过 9 分」、本机迁移来的「在看」→ 本机变成「看过 9 分」，Bangumi 不变，一个写请求都没发', () async {
      bgm.collect(1, 2, rate: 9);
      await migratedFollow(1, MoCollection.doing);
      await connect();
      await sync.syncNow();
      final f = await follow(1);
      expect((f['collection'], f['rating'], f['collection_origin'], f['rating_origin']), (2, 9, 'bangumi', 'bangumi'));
      expect(bgm.writes, isEmpty);
      expect(bgm.collections[1]!['type'], 2);
      expect(sync.pending, 0);
      expect(await tracking.dirtyOf(1), anyOf(isEmpty, {'bangumi': <String>{}}), reason: '读回来的不进摩多账号的待推');
    });

    test('第一次：逐集合成并集但不推；本机有而 Bangumi 上没有的列出来等确认，确认了才加；Bangumi 上有本机没有的建追番行', () async {
      bgm.collect(2, 3);
      bgm.episodes[2] = {201: 2, 202: 0, 203: 0};
      bgm.collect(6, 1);
      await migratedFollow(2, MoCollection.doing, watched: [202, 203]);
      await migratedFollow(5, MoCollection.wish);
      await connect();
      await sync.syncNow();
      expect((await tracking.record(2)).watched, {201, 202, 203});
      expect(bgm.writes, isEmpty);
      expect(sync.candidates.map((c) => (c.subjectId, c.collection)), [(5, MoCollection.wish)]);
      expect(sync.readBack, {3: 1, 1: 1});
      expect((await follow(6))['collection'], MoCollection.wish);
      expect((await follow(6))['title'], '番6');
      expect(await sync.addToBangumi([5]), 1);
      expect(bgm.writes, ['POST 5 1 null']);
      expect(sync.candidates, isEmpty);
      // 再同步一次：迁移来的逐集（202、203）也不推。
      await sync.syncNow();
      expect(bgm.writes, hasLength(1));
    });

    test('订阅只跟本机：登录、同步以后不多出订阅，也不加下载任务；原来的订阅不变', () async {
      final feeds = MoFeeds(secrets: secrets, store: () async => store);
      final downloads = _Downloads();
      final subs = MoSubscriptions(feeds: feeds, downloads: downloads, store: () async => store, tracking: tracking, clock: () => now);
      await subs.load();
      final mine = await subs.create(title: '番9', subjectId: 9, feedIds: const [], aliases: const ['n9']);
      final auto = MoAutoDownloader(subs: subs, feeds: feeds, downloads: downloads, settings: MoAutoSettings(), clock: () => now, timer: (every, tick) => Timer(Duration.zero, () {})..cancel());
      addTearDown(auto.dispose);
      await auto.settings.save(enabled: true);
      await auto.attach();
      // Bangumi 上想看、在看、看过的都有，有的看了几集。
      for (final (id, type) in [(1, 1), (2, 3), (3, 2), (9, 3)]) {
        bgm.collect(id, type);
      }
      bgm.episodes[2] = {201: 2, 202: 2};
      bgm.episodes[9] = {901: 2};
      Future<List<Map<String, Object?>>> rows(String table) => store.db.query(table);
      final before = (jsonEncode(await rows('rules')), jsonEncode(await rows('feeds')), jsonEncode(await rows('items')));

      await connect();
      await sync.syncNow();
      bgm.collect(4, 3, at: now.toUtc().add(const Duration(hours: 1)));
      await sync.syncNow();
      expect((await follow(4))['collection'], MoCollection.doing, reason: '追番记录同步过来了');
      expect((await tracking.record(2)).epStatus, 2);

      await subs.load();
      await auto.runOnce();
      await auto.idle();
      expect(subs.subscriptions.map((s) => (s.id, s.follow.subjectId)), [(mine.id, 9)]);
      expect((jsonEncode(await rows('rules')), jsonEncode(await rows('feeds')), jsonEncode(await rows('items'))), before);
      expect(downloads.added, 0);
    });

    test('之后：用户改的、自动规则改的推过去；Bangumi 上改的拉回来；两边都改了按时间比', () async {
      bgm.collect(1, 3, at: DateTime.utc(2026, 11, 1));
      bgm.episodes[1] = {101: 2};
      await connect();
      await sync.syncNow();
      expect(bgm.writes, isEmpty);
      // 用户在摩多里改：状态、评分、看到 3（逐集）。
      await tracking.setCollection(1, MoCollection.done);
      await tracking.setRating(1, 8);
      await tracking.markEpisode(1, 102, ep: 2);
      await tracking.markEpisode(1, 103, ep: 3, origin: MoTrackOrigin.auto);
      expect((await tracking.dirtyOf(1))['bangumi'], {'collection', 'rating', 'episodes', 'ep_status'});
      await sync.syncNow();
      expect(bgm.writes, ['POST 1 2 8', 'PATCH 1 2 [102, 103]']);
      expect(bgm.collections[1]!['type'], 2);
      expect(sync.pending, 0);
      // Bangumi 网页上改成搁置、本机没动：拉回来。
      bgm.collect(1, 4, rate: 8, at: now.toUtc().add(const Duration(hours: 1)));
      await sync.syncNow();
      expect((await follow(1))['collection'], MoCollection.onHold);
      // 两边都改了：本机的更新（时间晚）赢。
      now = now.add(const Duration(hours: 3));
      bgm.collect(1, 5, rate: 8, at: now.toUtc().subtract(const Duration(hours: 1)));
      await tracking.setCollection(1, MoCollection.doing);
      bgm.writes.clear();
      await sync.syncNow();
      expect((await follow(1))['collection'], MoCollection.doing);
      expect(bgm.writes, ['POST 1 3 null']);
    });

    test('迁移来的值永远不覆盖 Bangumi 上的（之后的同步也一样）', () async {
      bgm.collect(1, 3);
      await connect();
      await sync.syncNow();
      // 比如之后又回填出一个「看过」：来源是迁移。
      await store.db.update('follows', {'collection': 2, 'collection_origin': MoTrackOrigin.migrated, 'collection_at': now.millisecondsSinceEpoch + 1},
          where: 'subject_id = 1');
      await sync.syncNow();
      expect((await follow(1))['collection'], MoCollection.doing);
      expect(bgm.writes, isEmpty);
    });

    test('改回未标记：不推（Bangumi 删不掉），回拉时跳过；详情页那一行能写「Bangumi 上仍是在看」', () async {
      bgm.collect(1, 3);
      await connect();
      await sync.syncNow();
      await tracking.setCollection(1, MoCollection.none);
      await sync.syncNow();
      expect(bgm.writes, isEmpty);
      expect((await follow(1))['collection'], MoCollection.none);
      final info = await sync.infoOf(1);
      expect((info.everSynced, info.remoteCollection, info.pullSkipped, info.pending), (true, 3, true, 0));
      // 重新标了：照常推。
      await tracking.setCollection(1, MoCollection.wish);
      await sync.syncNow();
      expect(bgm.writes, ['POST 1 1 null']);
    });

    test('连不上、限流：改动留在本机，之后补上；未授权：记成令牌到期，换了令牌自己补', () async {
      bgm.collect(1, 3);
      await connect();
      await sync.syncNow();
      await tracking.setRating(1, 7);
      bgm.offline = true;
      await sync.syncNow();
      expect((sync.failure, sync.failureConnectivity, sync.pending), (MoBgmUserFailure.unavailable, true, 1));
      bgm.offline = false;
      bgm.limited = true;
      now = now.add(const Duration(hours: 1)); // 过了冷却
      await sync.syncNow();
      expect((sync.failure, sync.pending), (MoBgmUserFailure.rateLimited, 1));
      bgm.limited = false;
      bgm.revoked = true;
      now = now.add(const Duration(hours: 1));
      await sync.syncNow();
      expect((sync.failure, account.unauthorized, account.expired), (MoBgmUserFailure.unauthorized, true, true));
      bgm.revoked = false;
      await connect(); // 更换令牌
      await sync.syncNow();
      expect((sync.failure, sync.pending), (null, 0));
      expect(bgm.writes, ['POST 1 null 7'], reason: '已有收藏只发改了的字段');
      expect(logs.join('\n'), isNot(contains(_token)));
    });

    test('断开：令牌删掉、同步状态清掉，本机的追番记录留着', () async {
      bgm.collect(1, 2, rate: 9);
      await connect();
      await sync.syncNow();
      await sync.disconnect();
      expect(await secrets.read(MoBangumiAccount.tokenKey), isNull);
      expect(account.connected, isFalse);
      expect(await store.db.query('sync_state'), isEmpty);
      expect((await follow(1))['collection'], 2);
      expect(sync.firstSyncDone, isFalse);
    });

    test('个人中心的开关：不推逐集时只推状态', () async {
      bgm.collect(1, 3);
      await connect();
      await sync.syncNow();
      await sync.setOption(episodes: false);
      await tracking.markEpisode(1, 101, ep: 1);
      await tracking.setCollection(1, MoCollection.done);
      await sync.syncNow();
      expect(bgm.writes, ['POST 1 2 null']);
      expect(sync.pending, 1, reason: '逐集留着，开关打开后再推');
    });

    // ---------------------------------------------------------------- 代码审查发现的问题

    Future<Set<String>> bgmDirty(int sid) async => (await tracking.dirtyOf(sid))['bangumi'] ?? const <String>{};

    test('第一次连接只拉不推——本机「想看」（来源 user / auto / 旧版的 local）和本机独有的看过的集，都不构成推送的理由；2 秒那一轮和下一次定时同步也一个写请求都没有', () async {
      bgm.collect(11, 2, at: DateTime.utc(2001)); // 很早
      bgm.collect(12, 2, noTime: true); // 没有更新时间
      bgm.collect(13, 2, at: DateTime.utc(2001));
      bgm.episodes[11] = {1102: 2};
      bgm.episodes[12] = {1202: 2};
      // 连接之前，在摩多里标的（时间都比 Bangumi 的晚）。
      await tracking.setCollection(11, MoCollection.wish);
      await tracking.setCollection(12, MoCollection.wish, origin: MoTrackOrigin.auto);
      await tracking.setCollection(13, MoCollection.wish, origin: MoTrackOrigin.legacyLocal);
      await tracking.markEpisode(11, 1101, ep: 1);
      await tracking.markEpisode(12, 1201, ep: 1, origin: MoTrackOrigin.auto);
      expect(await bgmDirty(11), containsAll(['collection', 'episodes']));
      now = now.add(const Duration(hours: 1));
      await connect();
      await sync.syncNow(); // 第一次
      expect(sync.pending, 0);
      await sync.syncNow(pushOnly: true); // 改了以后 2 秒的那一轮
      now = now.add(const Duration(hours: 6));
      await sync.syncNow(); // 下一次定时同步
      expect(bgm.writes, isEmpty);
      for (final sid in [11, 12, 13]) {
        final f = await follow(sid);
        expect((f['collection'], f['collection_origin']), (MoCollection.done, MoTrackOrigin.bangumi), reason: '$sid');
        expect(await bgmDirty(sid), isEmpty, reason: '$sid');
      }
      // 并集：本机独有的集留在本机。
      expect((await tracking.record(11)).watched, {1101, 1102});
      expect((await tracking.record(12)).watched, {1201, 1202});
      // 之后亲手改进度：和第一次的快照（Bangumi 上只有 1102）比，差的推过去。
      await tracking.markEpisode(11, 1103, ep: 3);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, ['PATCH 11 2 [1101, 1103]']);
    });

    test('同步做到一半断开——之后不再发请求、库里没有 Bangumi 的同步状态；再连接还是只拉不推的第一次', () async {
      bgm.collect(1, 2, rate: 9);
      bgm.collect(2, 3);
      await tracking.setCollection(1, MoCollection.doing); // 连接之前改的
      await connect();
      bgm.holdPath = '/v0/users/acheng/collections';
      bgm.hold = Completer<void>();
      final running = sync.syncNow();
      while (!bgm.requests.contains('GET /v0/users/acheng/collections')) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final before = bgm.requests.length;
      final disconnecting = sync.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      bgm.hold!.complete(); // Bangumi 这时才回应
      expect(await disconnecting, isTrue);
      await running;
      expect(bgm.requests.length, before, reason: '断开以后一个请求都不再发');
      expect(await store.db.query('sync_state', where: 'target = ?', whereArgs: [MoSyncTarget.bangumi]), isEmpty);
      expect(await store.db.query('kv', where: "key LIKE 'bangumi.%'"), isEmpty);
      expect(await store.db.query('follows', where: 'subject_id = 2'), isEmpty, reason: '那一轮的写库也没做');
      expect(sync.firstSyncDone, isFalse);
      expect(sync.candidates, isEmpty);
      expect(sync.readBack, isEmpty);
      expect(logs.join('\n'), contains('这一轮作废'));
      bgm.holdPath = null;
      await connect();
      await sync.syncNow();
      expect(sync.firstSyncDone, isTrue);
      expect((await follow(1))['collection'], MoCollection.done);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, isEmpty);
    });

    test('连上、换令牌、断开都让代数加一（正在跑的那一轮据此作废）；核对期间断开的结果不算数', () async {
      final g0 = account.generation;
      await connect();
      expect(account.generation, g0 + 1);
      await connect(); // 更换令牌（同一个账号）
      expect(account.generation, g0 + 2);
      expect(await account.disconnect(), isTrue);
      expect(account.generation, g0 + 3);
      // 核对是谁的途中断开：回来的结果不写回连接信息。
      await connect();
      bgm.holdPath = '/v0/me';
      bgm.hold = Completer<void>();
      final checking = account.check();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sync.disconnect();
      bgm.hold!.complete();
      await checking;
      expect(account.connected, isFalse);
      expect((await SharedPreferences.getInstance()).containsKey(MoBangumiAccount.prefsKey), isFalse);
    });

    test('「忽略」以后这些番不同步——自动规则改了不推，亲手改了才解除、作为新收藏推过去；待确认的亲手改了也等列表', () async {
      bgm.collect(1, 3);
      await tracking.setCollection(5, MoCollection.wish);
      await tracking.setCollection(6, MoCollection.doing);
      await tracking.setCollection(7, MoCollection.wish);
      now = now.add(const Duration(minutes: 1));
      await connect();
      await sync.syncNow();
      expect(sync.candidates.map((c) => c.subjectId), [5, 6, 7]);
      // 待确认的：自动规则改的、亲手改的都不推，等列表。
      now = now.add(const Duration(minutes: 1));
      await tracking.setCollection(5, MoCollection.doing, origin: MoTrackOrigin.auto);
      await tracking.setRating(6, 7);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, isEmpty);
      expect(sync.pending, 0);
      // 添加时没勾的记成忽略。
      expect(await sync.addToBangumi([6], declineRest: true), 1);
      expect(bgm.writes, ['POST 6 3 7']);
      expect(sync.candidates, isEmpty);
      expect(sync.declinedCandidates.map((c) => c.subjectId), [5, 7]);
      // 选了不加：自动规则改了不推。
      now = now.add(const Duration(minutes: 1));
      await tracking.setCollection(5, MoCollection.done, origin: MoTrackOrigin.auto);
      await tracking.markEpisode(5, 501, ep: 1, origin: MoTrackOrigin.auto);
      await sync.syncNow(pushOnly: true);
      await sync.syncNow();
      expect(bgm.writes, hasLength(1));
      expect(await bgmDirty(5), isEmpty);
      // 个人中心能重新打开列表：忽略的列着、标着。
      final live = await sync.liveCandidates();
      expect(live.map((c) => (c.subjectId, c.declined, c.collection)), [(5, true, MoCollection.done), (7, true, MoCollection.wish)]);
      // 亲手改了评分：解除，作为新收藏推（带上状态）。
      now = now.add(const Duration(minutes: 1));
      await tracking.setRating(5, 8);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes.sublist(1), ['POST 5 2 8', 'PATCH 5 2 [501]']);
      expect(sync.declinedCandidates.map((c) => c.subjectId), [7]);
      // 忽略状态存在库里，重启后还在。
      final again = MoBangumiSync(account: account, tracking: tracking, store: () async => store, clock: () => now);
      await again.reload();
      expect(again.declinedCandidates.map((c) => c.subjectId), [7]);
      again.dispose();
    });

    test('个人中心「忽略」把待确认的都记成忽略；重新勾上能加', () async {
      bgm.collect(1, 3);
      await tracking.setCollection(5, MoCollection.wish);
      now = now.add(const Duration(minutes: 1));
      await connect();
      await sync.syncNow();
      await sync.dismissCandidates();
      expect(sync.candidates, isEmpty);
      expect(sync.declinedCandidates.single.subjectId, 5);
      expect(await sync.addToBangumi([5], declineRest: true), 1);
      expect(bgm.writes, ['POST 5 1 null']);
      expect(sync.declinedCandidates, isEmpty);
    });

    test('已有收藏只发改了的字段；只推的那一轮先取现在的收藏，Bangumi 上改过且更晚的用 Bangumi 的', () async {
      bgm.collect(1, 3, rate: 6, at: DateTime.utc(2026, 11, 1));
      await connect();
      await sync.syncNow();
      now = now.add(const Duration(minutes: 1));
      await tracking.setRating(1, 8);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, ['POST 1 null 8']);
      expect(bgm.requests, contains('GET /v0/users/acheng/collections/1'));
      // 本机改了状态，Bangumi 网页上之后又改了（更晚）：用 Bangumi 的，不推。
      await tracking.setCollection(1, MoCollection.done);
      bgm.collect(1, 4, rate: 8, at: now.toUtc().add(const Duration(minutes: 30)));
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, hasLength(1));
      final f = await follow(1);
      expect((f['collection'], f['collection_origin']), (MoCollection.onHold, MoTrackOrigin.bangumi));
      expect(sync.pending, 0);
      // Bangumi 上改过，但比本机早：本机的推过去。
      now = now.add(const Duration(hours: 2));
      bgm.collect(1, 5, rate: 8, at: now.toUtc().subtract(const Duration(minutes: 30)));
      await tracking.setCollection(1, MoCollection.doing);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes.last, 'POST 1 3 null');
      // 新收藏带上本机的状态。
      await tracking.setCollection(9, MoCollection.wish);
      await tracking.setRating(9, 7);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes.last, 'POST 9 1 7');
    });

    test('撤销恢复原来的值、来源和待推，不另加待推；改过的已经推上去了才把恢复的值推回去', () async {
      bgm.collect(1, 3, rate: 6);
      await connect();
      await sync.syncNow();
      now = now.add(const Duration(minutes: 1));
      final at0 = (await follow(1))['collection_at'];
      // 还没推就撤销：什么都不推。
      final s1 = await tracking.setCollection(1, MoCollection.done);
      expect(await bgmDirty(1), {'collection'});
      await tracking.undo(s1);
      expect(await bgmDirty(1), isEmpty);
      expect(await tracking.dirtyOf(1), {'bangumi': <String>{}, 'moduo': <String>{}});
      final f = await follow(1);
      expect((f['collection'], f['collection_origin'], f['collection_at']), (MoCollection.doing, MoTrackOrigin.bangumi, at0));
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, isEmpty);
      // 原来就待推的评分：撤销后还待推。
      await tracking.setRating(1, 9);
      final s2 = await tracking.setCollection(1, MoCollection.done);
      await tracking.undo(s2);
      expect(await bgmDirty(1), {'rating'});
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes, ['POST 1 null 9']);
      // 已经推上去了再撤销：只把这个字段推回去。
      final s3 = await tracking.setCollection(1, MoCollection.done);
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes.last, 'POST 1 2 null');
      await tracking.undo(s3);
      expect(await bgmDirty(1), {'collection'});
      await sync.syncNow(pushOnly: true);
      expect(bgm.writes.last, 'POST 1 3 null');
    });

    test('换成另一个账号的令牌要确认；确认后清掉同步状态和待确认的，重新做第一次同步，第一次不跟着「Bangumi 上删了」改', () async {
      bgm.collect(1, 3);
      await tracking.setCollection(5, MoCollection.wish);
      now = now.add(const Duration(minutes: 1));
      await connect();
      await sync.syncNow();
      expect(sync.candidates.map((c) => c.subjectId), [5]);
      // 换令牌：属于另一个账号，先不存。
      expect(await account.connect(_otherToken), MoConnectResult.otherAccount);
      expect((account.user!.id, account.otherUser!.username), (7, 'bkun'));
      expect(await secrets.read(MoBangumiAccount.tokenKey), _token);
      expect(await account.connect(_otherToken, allowSwitch: true), MoConnectResult.ok);
      expect(account.user!.id, 8);
      // 第一次同步做完之前不能「添加到 Bangumi」（列表是上一个账号的）。
      expect(await sync.addToBangumi([5]), 0);
      bgm.collect(2, 2, other: true);
      await sync.syncNow();
      expect(logs.join('\n'), contains('令牌属于另一个 Bangumi 账号'));
      // 番 1 是上一个账号的收藏，这个账号上没有：第一次同步不把它改成未标记，列成待确认的。
      expect((await follow(1))['collection'], MoCollection.doing);
      expect((await follow(2))['collection'], MoCollection.done);
      expect(sync.candidates.map((c) => c.subjectId), [5, 1]);
      expect(bgm.writes, isEmpty);
      expect(await store.db.query('kv', where: 'key = ?', whereArgs: [MoBangumiSync.firstSyncKey]), [
        {'key': MoBangumiSync.firstSyncKey, 'value': '8'}
      ]);
      expect(await sync.addToBangumi([5]), 1);
      expect(bgm.otherCollections.keys, containsAll([2, 5]));
      expect(bgm.collections.keys, isNot(contains(5)), reason: '加到了现在这个账号');
    });

    test('断开时凭据存储删令牌出错——其余照样清，告诉调用方令牌没删掉', () async {
      final failing = _FailingSecrets()..failDelete = true;
      final a = MoBangumiAccount(
          secrets: failing,
          client: MoBangumiUserClient(client: bgm.client, userAgent: 'ua', minInterval: Duration.zero, delay: (_) async {}, clock: () => now),
          clock: () => now);
      final s = MoBangumiSync(account: a, tracking: tracking, store: () async => store, clock: () => now);
      bgm.collect(1, 3);
      expect(await a.connect(_token), MoConnectResult.ok);
      await s.syncNow();
      expect(await s.disconnect(), isFalse);
      expect(a.connected, isFalse);
      expect(await store.db.query('sync_state'), isEmpty);
      expect((await SharedPreferences.getInstance()).containsKey(MoBangumiAccount.prefsKey), isFalse);
      expect(logs.join('\n'), contains('令牌没能从凭据存储删掉'));
      s.dispose();
    });

    test('搬底座的令牌时凭据存储写入出错——明文照样删掉', () async {
      SharedPreferences.setMockInitialValues({'bangumi_access_token': _token, 'bangumi_logged_in': true, 'bangumi_user_info': '{"id":7}'});
      final failing = _FailingSecrets()..failWrite = true;
      final a = MoBangumiAccount(secrets: failing, clock: () => now);
      expect(await a.migrateLegacy(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      for (final k in MoBangumiAccount.legacyKeys) {
        expect(prefs.containsKey(k), isFalse, reason: k);
      }
      expect(await failing.read(MoBangumiAccount.tokenKey), isNull);
      expect(logs.join('\n'), isNot(contains(_token)));
    });
  });
}
