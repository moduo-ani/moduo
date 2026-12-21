import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_path_names.dart';
import 'package:nipaplay/moduo/download/mo_qbit_models.dart';
import 'package:nipaplay/moduo/media/mo_work_info.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_parser.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/subscribe/mo_release_version.dart';
import 'package:nipaplay/moduo/subscribe/mo_subscription_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 版本签名和偏好、「有多个版本，需要你挑」、加完核实、文件夹名、库升到版本 3。
final _now = DateTime(2026, 11, 14, 12);

String _hash(String s) => (s.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0') * 5).substring(0, 40);

MoFeedEntry _e(String title, {int hoursAgo = 0}) => MoFeedEntry(
      item: MoFeedItem(
        title: title,
        guid: title,
        magnet: 'magnet:?xt=urn:btih:${_hash(title)}',
        infoHash: _hash(title),
        published: DateTime.utc(2026, 11, 14, 12).subtract(Duration(hours: hoursAgo)),
      ),
      release: MoWorkInfo.of(title, const []).release,
    );

MoRule _rule({List<String> groups = const [], MoVersionPrefs prefs = MoVersionPrefs.none}) => MoRule(
      id: 'r1',
      followId: 'f1',
      aliases: const ['Show'],
      groups: groups,
      versionPrefs: prefs,
      createdAt: _now,
      updatedAt: _now,
    );

void main() {
  sqfliteFfiInit();

  group('版本签名', () {
    MoVersionSig sig(String t) => MoVersionSig.of(MoWorkInfo.of(t, const []).release);

    test('编码和位深、简繁、封装；给人看的写法', () {
      final a = sig('[G] Show - 05 [1080p][HEVC 10bit][简繁内封].mkv');
      expect((a.codec, a.bitDepth, a.script, a.pack), ('HEVC', 10, MoScript.both, MoSubPack.soft));
      expect(a.label, 'HEVC 10bit · 简繁内封');
      final b = sig('[G] Show - 05 [1080p][AVC 8bit][简体内嵌].mp4');
      expect(b.label, 'AVC 8bit · 简体内嵌');
      expect(sig('[G] Show - 05 [1080p][CHT].mkv').script, MoScript.cht);
      expect(sig('[G] Show - 05 [1080p][CHS&CHT].mkv').script, MoScript.both);
      expect(sig('[G] Show - 05 [1080p][简日双语].mp4').script, MoScript.chs);
      expect(sig('[G] Show - 05 [1080p].mp4').isEmpty, isTrue);
    });

    test('冲突只看两边都写了的那一项', () {
      expect(sig('[G] Show - 05 [HEVC][简繁内封]').conflicts(sig('[G] Show - 05 [AVC][简繁内封]')), isTrue);
      expect(sig('[G] Show - 05 [1080p]').conflicts(sig('[G] Show - 05 [简繁]')), isFalse);
      expect(sig('[G] Show - 05 [简体内嵌]').conflicts(sig('[G] Show - 05 [简繁内封]')), isTrue);
    });

    test('偏好存取；没写的那一项不算冲突', () {
      const p = MoVersionPrefs(codec: 'HEVC', script: MoScript.both, pack: MoSubPack.soft);
      expect(MoVersionPrefs.fromJson(p.toJson()), p);
      expect(MoVersionPrefs.fromJson(''), MoVersionPrefs.none);
      expect(MoVersionPrefs.none.toJson(), '');
      expect(p.conflict(sig('[G] Show - 05 [AVC][简繁内封]')), 'codec');
      expect(p.conflict(sig('[G] Show - 05 [HEVC][简体内封]')), 'script');
      expect(p.conflict(sig('[G] Show - 05 [1080p]')), isNull);
    });
  });

  group('有多个版本，需要你挑', () {
    test('同组同集两个版本、偏好不限：这一集不下，列出是哪几个版本', () {
      final checks = moEvaluateRule(_rule(), [
        _e('[G] Show - 05 [1080p][HEVC 10bit][简繁内封].mkv', hoursAgo: 2),
        _e('[G] Show - 05 [1080p][AVC 8bit][简体内嵌].mp4', hoursAgo: 1),
        _e('[G] Show - 04 [1080p][HEVC 10bit][简繁内封].mkv', hoursAgo: 100),
      ]);
      final five = checks.where((c) => c.entry.episode == 5).toList();
      expect(five.every((c) => c.skip == MoSkipReason.needsPick), isTrue);
      expect(five.first.versions.map((v) => v.label), ['HEVC 10bit · 简繁内封', 'AVC 8bit · 简体内嵌']);
      expect(checks.firstWhere((c) => c.entry.episode == 4).willAdd, isTrue);
    });

    test('设了偏好就按偏好挑；另一个版本是「这一集已经有别的版本」，开了「只要选中的版本」才算不合规则', () {
      final entries = [
        _e('[G] Show - 05 [1080p][HEVC 10bit][简繁内封].mkv', hoursAgo: 2),
        _e('[G] Show - 05 [1080p][AVC 8bit][简体内嵌].mp4', hoursAgo: 1),
      ];
      final checks = moEvaluateRule(_rule(prefs: const MoVersionPrefs(codec: 'HEVC')), entries);
      expect(checks.firstWhere((c) => c.entry.item.title.contains('HEVC')).willAdd, isTrue);
      expect(checks.firstWhere((c) => c.entry.item.title.contains('AVC')).skip, MoSkipReason.otherVersion);
      final strict = moEvaluateRule(
          _rule(prefs: const MoVersionPrefs(codec: 'HEVC')).copyWith(strictVersions: true), entries);
      final avc = strict.firstWhere((c) => c.entry.item.title.contains('AVC'));
      expect((avc.skip, avc.detail), (MoSkipReason.notMatching, 'codec'));
    });

    test('修正版不算多个版本；什么都没写的和写了简繁的不算；不同字幕组照旧先到先下', () {
      final v2 = moEvaluateRule(_rule(), [
        _e('[G] Show - 05 [1080p][简繁内封].mkv', hoursAgo: 2),
        _e('[G] Show - 05v2 [1080p][简繁内封].mkv', hoursAgo: 1),
      ]);
      expect(v2.where((c) => c.willAdd).single.entry.release.version, 2, reason: '都没下过，要修正版');
      expect(v2.where((c) => c.skip == MoSkipReason.otherVersion), hasLength(1));
      final plain = moEvaluateRule(_rule(), [
        _e('[G] Show - 05 [1080p].mkv', hoursAgo: 2),
        _e('[G] Show - 05 [1080p][简繁].mkv', hoursAgo: 1),
      ]);
      expect(plain.where((c) => c.willAdd), hasLength(1));
      final groups = moEvaluateRule(_rule(), [
        _e('[A] Show - 05 [1080p][HEVC][简繁内封].mkv', hoursAgo: 3),
        _e('[A] Show - 05 [1080p][AVC][简体内嵌].mp4', hoursAgo: 2),
        _e('[B] Show - 05 [1080p][HEVC][简繁内封].mkv', hoursAgo: 1),
      ]);
      // A 组分不出，B 组只有一个版本：下 B 组的；A 组的两条写「这一集已经有别的版本」。
      expect(groups.where((c) => c.willAdd).single.entry.group, 'B');
      expect(groups.where((c) => c.skip == MoSkipReason.otherVersion), hasLength(2));
    });

    test('这一集已经有了（摩多加过）就不再问', () {
      final checks = moEvaluateRule(_rule(), [
        _e('[G] Show - 05 [1080p][HEVC][简繁内封].mkv', hoursAgo: 2),
        _e('[G] Show - 05 [1080p][AVC][简体内嵌].mp4', hoursAgo: 1),
      ], addedEpisodes: {5});
      expect(checks.any((c) => c.skip == MoSkipReason.needsPick), isFalse);
    });
  });

  group('加完核实', () {
    MoItemRecord rec({String? hash = 'ab', DateTime? acted, DateTime? confirmed}) => MoItemRecord(
          feedId: 'f',
          keyHash: 'k',
          title: 't',
          infoHash: hash == null ? null : hash * 20,
          state: 'added',
          seenAt: acted ?? _now,
          actedAt: acted ?? _now,
          confirmedAt: confirmed,
        );
    final t = MoQbitTorrent(hash: 'ab' * 20, name: 'n', state: 'downloading', dlspeed: 100);
    MoAddedState st(MoItemRecord r, {List<MoQbitTorrent> torrents = const [], bool connected = true, DateTime? now}) =>
        moAddedStateOf(r, byHash: {for (final x in torrents) x.hash: x}, connected: connected, now: now ?? _now);

    test('在 qBittorrent 里；刚加还没出现；10 分钟还没有算「里面没有」；连不上时不下结论', () {
      expect(st(rec(), torrents: [t]), MoAddedState.inQbit);
      expect(st(rec(), now: _now.add(const Duration(minutes: 2))), MoAddedState.pending);
      expect(st(rec(), now: _now.add(const Duration(minutes: 11))), MoAddedState.missing);
      expect(st(rec(), connected: false, now: _now.add(const Duration(hours: 1))), MoAddedState.unknown);
      expect(st(rec(hash: null)), MoAddedState.unknown);
    });

    test('看到过、后来没了：用户自己删的，算下过；3 天没动算「很久没动」', () {
      expect(st(rec(confirmed: _now), now: _now.add(const Duration(days: 30))), MoAddedState.removed);
      final stalled = MoQbitTorrent(hash: 'ab' * 20, name: 'n', state: 'stalledDL');
      expect(st(rec(), torrents: [stalled], now: _now.add(const Duration(days: 1))), MoAddedState.inQbit);
      expect(st(rec(), torrents: [stalled], now: _now.add(const Duration(days: 4))), MoAddedState.stuck);
      final meta = MoQbitTorrent(hash: 'ab' * 20, name: 'n', state: 'metaDL');
      expect(st(rec(), torrents: [meta], now: _now.add(const Duration(days: 4))), MoAddedState.stuck);
      // 做种中的不算没动。
      final seeding = MoQbitTorrent(hash: 'ab' * 20, name: 'n', state: 'stalledUP', progress: 1);
      expect(st(rec(), torrents: [seeding], now: _now.add(const Duration(days: 40))), MoAddedState.inQbit);
    });

    test('用户在 qBittorrent 里删了任务，试运行照旧算「摩多加过」，不再下', () {
      final e = _e('[G] Show - 05 [1080p].mkv');
      final checks = moEvaluateRule(_rule(), [e], addedKeys: {e.item.keyHash}, addedEpisodes: {5});
      expect(checks.single.skip, MoSkipReason.alreadyAdded);
    });
  });

  test('文件夹名：Windows 不允许的字符、结尾的点和空格、保留名', () {
    expect(moSafeFolderName('Re:Zero kara Hajimeru Isekai Seikatsu'), 'Re：Zero kara Hajimeru Isekai Seikatsu');
    expect(moSafeFolderName('かぐや様は告らせたい?'), 'かぐや様は告らせたい？');
    expect(moSafeFolderName('A/B\\C*D"E<F>G|H'), 'A／B＼C＊D＂E＜F＞G｜H');
    expect(moSafeFolderName('Show...  '), 'Show');
    expect(moSafeFolderName('  前面有空格'), '前面有空格');
    expect(moSafeFolderName('CON'), 'CON_');
    expect(moSafeFolderName('com1.txt'), 'com1.txt_');
    expect(moSafeFolderName('...'), '未命名');
    expect(moSafeFolderName('a' * 300).length, 120);
    expect(moSafeFolderName('tab\there'), 'tabhere');
  });

  test('库从版本 2 升到 3：规则加版本偏好、记录加确认时间，已有的数据不动', () async {
    final dir = await Directory.systemTemp.createTemp('mo_sub_v3');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/subscriptions.db';
    final v2 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 2, onCreate: (db, v) => MoFeedStore.applyMigrations(db, 0, 2)));
    await v2.insert('items', {
      'feed_id': 'f',
      'key_hash': 'k',
      'title': 't',
      'info_hash': 'ab' * 20,
      'state': 'added',
      'seen_at': _now.millisecondsSinceEpoch,
      'acted_at': _now.millisecondsSinceEpoch,
    });
    await v2.insert('rules', {
      'id': 'r1',
      'follow_id': 'f1',
      'created_at': _now.millisecondsSinceEpoch,
      'updated_at': _now.millisecondsSinceEpoch,
    });
    await v2.close();
    final store = await MoFeedStore.openAt(path, factory: databaseFactoryFfi);
    final rule = MoRule.fromRow((await store.db.query('rules')).single);
    expect(rule.versionPrefs, MoVersionPrefs.none);
    await store.db.update('rules', {'version_prefs': const MoVersionPrefs(codec: 'HEVC').toJson()});
    expect(MoRule.fromRow((await store.db.query('rules')).single).versionPrefs.codec, 'HEVC');
    final cols = (await store.db.rawQuery('PRAGMA table_info(items)')).map((r) => r['name']);
    expect(cols, contains('confirmed_at'));
    // 升级前加的任务当作确认过：之后查不到算「用户自己删的」，不报「没加进去」。
    final rec = MoItemRecord.fromRow((await store.db.query('items')).single);
    expect(rec.confirmedAt, _now);
    expect(moAddedStateOf(rec, byHash: const {}, connected: true, now: _now.add(const Duration(days: 1))), MoAddedState.removed);
    await store.db.close();
  });
}
