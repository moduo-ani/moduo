import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/media_identity.dart';
import 'package:nipaplay/moduo/player/mo_series_track_prefs.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 同一部番记住手动选的字幕轨、音轨、字幕开关。
void main() {
  group('文件夹标识', () {
    test('本地文件：去掉文件名（路径是转义过的）', () {
      final video = MediaIdentity.object(
          source: 'local', sourceId: 'filesystem', objectId: r'd:\anime\番剧a\a - 01.mkv');
      final other = MediaIdentity.object(
          source: 'local', sourceId: 'filesystem', objectId: r'd:\anime\番剧a\a - 02.mkv');
      final elsewhere = MediaIdentity.object(
          source: 'local', sourceId: 'filesystem', objectId: r'd:\anime\番剧b\b - 01.mkv');
      expect(moFolderOfIdentity(video), isNotNull);
      expect(moFolderOfIdentity(video), moFolderOfIdentity(other));
      expect(moFolderOfIdentity(video), isNot(moFolderOfIdentity(elsewhere)));
    });

    test('WebDAV：路径里的 / 原样', () {
      final a = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c1', rawPath: '/番剧/A/A - 01.mkv');
      final b = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c1', rawPath: '/番剧/A/A - 02.mkv');
      final c = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c2', rawPath: '/番剧/A/A - 02.mkv');
      expect(moFolderOfIdentity(a), moFolderOfIdentity(b));
      expect(moFolderOfIdentity(a), isNot(moFolderOfIdentity(c)));
    });

    test('WebDAV 根目录下的文件：根目录也算一个文件夹', () {
      final a = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c1', rawPath: '/A - 01.mkv');
      final b = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c1', rawPath: '/A - 02.mkv');
      final sub = MediaIdentity.remotePathKey(source: 'webdav', connectionId: 'c1', rawPath: '/番剧/A - 01.mkv');
      expect(moFolderOfIdentity(a), isNotNull);
      expect(moFolderOfIdentity(a), moFolderOfIdentity(b));
      expect(moFolderOfIdentity(a), isNot(moFolderOfIdentity(sub)));
    });

    test('键：认出番剧时番剧在前、文件夹在后；Emby 不记', () {
      final store = MoSeriesTrackPrefs(
          keyOf: (p) => MediaIdentity.object(source: 'local', sourceId: 'filesystem', objectId: p));
      final keys = store.keysFor(r'd:\anime\a\a - 01.mkv', 123);
      expect(keys.first, 'anime:123');
      expect(keys.last, startsWith('dir:'));
      expect(store.keysFor(r'd:\anime\a\a - 01.mkv', null), hasLength(1));
      expect(store.keysFor('emby://x', 1), isEmpty);
    });
  });

  group('按特征对轨道（不看序号）', () {
    const tracks = <({String? title, String? language})>[
      (title: '日语', language: 'jpn'),
      (title: '评论音轨', language: 'jpn'),
      (title: 'English', language: 'eng'),
    ];

    test('标题和语言都一样', () {
      expect(moMatchTrackFeature(const MoTrackFeature(title: '评论音轨', language: 'jpn'), tracks), 1);
      expect(moMatchTrackFeature(const MoTrackFeature(title: ' english ', language: 'ENG'), tracks), 2);
    });

    test('序号变了照样找得到', () {
      const moved = <({String? title, String? language})>[
        (title: 'English', language: 'eng'),
        (title: '日语', language: 'jpn'),
      ];
      expect(moMatchTrackFeature(const MoTrackFeature(title: '日语', language: 'jpn'), moved), 1);
    });

    test('只有标题一样也算', () {
      expect(moMatchTrackFeature(const MoTrackFeature(title: 'English', language: 'en'), tracks), 2);
    });

    test('只按语言：只有一条时才用', () {
      expect(moMatchTrackFeature(const MoTrackFeature(language: 'eng'), tracks), 2);
      expect(moMatchTrackFeature(const MoTrackFeature(language: 'jpn'), tracks), isNull);   // 两条日语，不乱选
    });

    test('对不上返回 null（照默认规则）', () {
      expect(moMatchTrackFeature(const MoTrackFeature(title: '粤语', language: 'yue'), tracks), isNull);
    });
  });

  group('外挂字幕的后缀', () {
    test('以视频名开头时取后面那一截', () {
      expect(moSubtitleSuffix(r'D:\a\[Sub] A - 01 [1080p].mkv', r'D:\a\[Sub] A - 01 [1080p].sc.ass'), '.sc.ass');
      expect(moSubtitleSuffix(r'D:\a\A - 01.mkv', r'D:\a\A - 01.TC.ass'), '.tc.ass');
    });

    test('不以视频名开头时取最后两段', () {
      expect(moSubtitleSuffix(r'D:\a\A - 01.mkv', r'D:\a\subs\A 01.chs.ass'), '.chs.ass');
      expect(moSubtitleSuffix(r'D:\a\A - 01.mkv', r'D:\a\简体.srt'), '.srt');
    });

    test('网址里的转义解开再比', () {
      expect(moSubtitleSuffix('http://127.0.0.1/dav/A%20-%2001.mkv', 'http://127.0.0.1/dav/A%20-%2001.sc.ass'),
          '.sc.ass');
    });

    test('下一集里找后缀一样的', () {
      final candidates = <String>[r'D:\a\A - 02.tc.ass', r'D:\a\A - 02.sc.ass'];
      expect(moMatchExternalSuffix(r'D:\a\A - 02.mkv', '.sc.ass', candidates), r'D:\a\A - 02.sc.ass');
      expect(moMatchExternalSuffix(r'D:\a\A - 02.mkv', '.jp.ass', candidates), isNull);
    });
  });

  group('存坏的记录', () {
    test('内封字幕、音轨没有标题和语言的：读到当作没有，不按序号去对', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MoSeriesTrackPrefs.storageKey: '{"v":1,"items":{"anime:1":{"a":{"i":1},"s":{"k":"embedded","i":1},"u":1}}}',
      });
      final s = MoSeriesTrackPrefs(keyOf: (p) => p);
      expect(await s.load(['anime:1']), isNull);
      expect(MoSeriesSubtitle.fromJson({'k': 'embedded'}), isNull);
      expect(MoSeriesSubtitle.fromJson({'k': 'embedded', 't': ' ', 'l': ''}), isNull);
      expect(MoTrackFeature.fromJson({'i': 2}), isNull);
    });
  });

  group('存取', () {
    setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

    MoSeriesTrackPrefs store() => MoSeriesTrackPrefs(
        keyOf: (p) => MediaIdentity.object(source: 'local', sourceId: 'filesystem', objectId: p));

    test('第一集选的，第二集按番剧键、文件夹键都能读到', () async {
      final s = store();
      await s.saveAudio(s.keysFor(r'd:\a\a - 01.mkv', 7), const MoTrackFeature(title: '日语', language: 'jpn'));
      await s.saveSubtitle(s.keysFor(r'd:\a\a - 01.mkv', 7), const MoSeriesSubtitle.external('.sc.ass'));
      final byAnime = await s.load(s.keysFor(r'd:\b\a - 02.mkv', 7));
      expect(byAnime?.audio, const MoTrackFeature(title: '日语', language: 'jpn'));
      expect(byAnime?.subtitle, const MoSeriesSubtitle.external('.sc.ass'));
      // 打开时还没认出番剧：同一个文件夹
      final byFolder = await s.load(s.keysFor(r'd:\a\a - 02.mkv', null));
      expect(byFolder?.subtitle?.suffix, '.sc.ass');
      // 别的文件夹、别的番：没有
      expect(await s.load(s.keysFor(r'd:\c\c - 01.mkv', 8)), isNull);
    });

    test('字幕关也记；音轨和字幕分开记', () async {
      final s = store();
      final keys = s.keysFor(r'd:\a\a - 01.mkv', null);
      await s.saveSubtitle(keys, const MoSeriesSubtitle.off());
      var got = await s.load(keys);
      expect(got?.subtitle?.kind, MoSubtitleKind.off);
      expect(got?.audio, isNull);
      await s.saveAudio(keys, const MoTrackFeature(language: 'eng'));
      got = await s.load(keys);
      expect(got?.subtitle?.kind, MoSubtitleKind.off);
      expect(got?.audio?.language, 'eng');
    });

    test('条目多了丢最久没用的', () async {
      final s = store();
      for (var i = 0; i < MoSeriesTrackPrefs.maxEntries + 5; i++) {
        await s.saveSubtitle(<String>['anime:$i'], const MoSeriesSubtitle.off());
      }
      expect(await s.load(<String>['anime:0']), isNull);
      expect(await s.load(<String>['anime:${MoSeriesTrackPrefs.maxEntries + 4}']), isNotNull);
    });
  });
}
