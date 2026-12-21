import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku.dart';

/// 一季的正片：连续号从 [sort] 起、本季从 [ep] 起，共 [count] 集。
List<MoEpNumbers> _season(int sort, int ep, int count) =>
    [for (var i = 0; i < count; i++) (sort: (sort + i).toDouble(), ep: (ep + i).toDouble())];

/// 在线弹幕的纯逻辑：密钥文件、签名、剧集表、对集、弹幕解析、缓存时长。不联网。
void main() {
  group('密钥文件', () {
    test('两个字段都是非空字符串才算配置了', () {
      expect(MoDandanCredentials.parse('{"appId": "a", "appSecret": "s"}')!.appId, 'a');
      expect(MoDandanCredentials.parse('\uFEFF{"appId": " a ", "appSecret": " s "}')!.appSecret, 's');
      expect(MoDandanCredentials.parse('{"appId": "a"}'), isNull);
      expect(MoDandanCredentials.parse('{"appId": "", "appSecret": "s"}'), isNull);
      expect(MoDandanCredentials.parse('{"appId": 1, "appSecret": "s"}'), isNull);
      expect(MoDandanCredentials.parse('不是 JSON'), isNull);
      expect(MoDandanCredentials.parse('[]'), isNull);
    });

    test('仓库里的样例只有字段名、没有值（读出来是没有配置）', () {
      final sample = File('docs/dandanplay-app.sample.json').readAsStringSync();
      final data = jsonDecode(sample) as Map;
      expect(data.keys.toSet(), {'appId', 'appSecret'});
      expect(data.values.every((v) => v == ''), isTrue);
      expect(MoDandanCredentials.parse(sample), isNull);
    });

    test('toString 不带内容', () {
      final c = MoDandanCredentials.parse('{"appId": "id-123", "appSecret": "secret-456"}')!;
      expect(c.toString(), isNot(contains('id-123')));
      expect(c.toString(), isNot(contains('secret-456')));
    });

    test('位置：APPDATA 下 moduo\\dandanplay-app.json；正式配置不看测试用的变量', () {
      expect(moDandanCredentialsPath(env: {'APPDATA': r'C:\Users\x\AppData\Roaming'}),
          r'C:\Users\x\AppData\Roaming\moduo\dandanplay-app.json'.replaceAll('\\', Platform.pathSeparator));
      expect(moDandanCredentialsPath(env: {'APPDATA': 'C:/a', 'MODUO_TEST_DANDANPLAY_KEY_FILE': 'D:/fake.json'}),
          'C:/a/moduo/dandanplay-app.json'.replaceAll('/moduo/', '${Platform.pathSeparator}moduo${Platform.pathSeparator}'));
      expect(moDandanCredentialsPath(env: const {}), isNull);
    });

    test('测试配置、单元测试只认变量指的假文件，不碰用户那一份', () async {
      for (final testing in [
        {'APPDATA': 'C:/a', 'MODUO_PROFILE': 'walk'},
        {'APPDATA': 'C:/a', 'FLUTTER_TEST': 'true'},
      ]) {
        expect(moDandanCredentialsPath(env: testing), isNull);
        expect(moDandanCredentialsPath(env: {...testing, 'MODUO_TEST_DANDANPLAY_KEY_FILE': ' D:/fake.json '}), 'D:/fake.json');
        // 发版脚本用这个变量指真密钥：在那个环境里跑测试也不能去读
        expect(moDandanCredentialsPath(env: {...testing, 'MODUO_DANDANPLAY_KEY_FILE': 'D:/real.json'}), isNull);
      }
      // 现在就在单元测试里：不给变量时没有文件可读
      expect(moDandanTesting(), isTrue);
      expect(moDandanCredentialsPath(), isNull);
      expect(await moReadDandanCredentials(), isNull);
    });

    test('读文件：没有、太大、格式不对都当没配置', () async {
      final dir = await Directory.systemTemp.createTemp('mo_ddp_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/k.json');
      expect(await moReadDandanCredentials(path: f.path), isNull);
      await f.writeAsString('{"appId": "a", "appSecret": "s"}');
      expect((await moReadDandanCredentials(path: f.path))!.appId, 'a');
      await f.writeAsString('{"appId": "a", "appSecret": "${'s' * 5000}"}');
      expect(await moReadDandanCredentials(path: f.path), isNull);
      await f.writeAsString('{');
      expect(await moReadDandanCredentials(path: f.path), isNull);
    });
  });

  group('签名', () {
    test('base64(sha256(AppId + Timestamp + Path + AppSecret))（期望值用 Python hashlib 另算）', () {
      expect(
          moDandanSignature(appId: 'testapp', timestamp: 1700000000, path: '/api/v2/comment/123450001', appSecret: 'testsecret'),
          'xTBDPIDKEWp4x9CBkFe/rUk8O7DQtcInPlSZEKxwNlw=');
      expect(moDandanSignature(appId: '摩多应用', timestamp: 1700000000, path: '/api/v2/bangumi/bgmtv/425998', appSecret: '秘密'),
          '/r4tFImnQtCTu2VIVfhMCBz1ssmc2AOtHttqgJ00ENo=');
    });

    test('三个头：时间戳是 Unix 秒', () {
      final h = moDandanSignedHeaders(const MoDandanCredentials('testapp', 'testsecret'), '/api/v2/comment/123450001',
          now: DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000 + 999, isUtc: true));
      expect(h['X-AppId'], 'testapp');
      expect(h['X-Timestamp'], '1700000000');
      expect(h['X-Signature'], 'xTBDPIDKEWp4x9CBkFe/rUk8O7DQtcInPlSZEKxwNlw=');
      expect(h.values.join(), isNot(contains('testsecret')), reason: '密钥本身不发');
    });
  });

  group('剧集表', () {
    String body(List<Map<String, Object?>> eps, {bool nullBangumi = false}) => jsonEncode({
          'success': true,
          'bangumi': nullBangumi
              ? null
              : {'animeId': 17859, 'animeTitle': '药屋少女的呢喃', 'episodes': eps},
        });

    test('解析：集号可能是数字或带字母的字符串', () {
      final s = moParseDandanBgmtv(body([
        {'episodeId': 178590001, 'episodeNumber': '1', 'episodeTitle': '第1话 猫猫', 'airDate': '2023-10-22T00:00:00'},
        {'episodeId': 178590002, 'episodeNumber': 2},
        {'episodeId': 178591001, 'episodeNumber': 'S1'},
        {'episodeNumber': '3'},
      ]))!;
      expect(s.animeId, 17859);
      expect(s.episodes.map((e) => e.number), ['1', '2', 'S1']);
      expect(s.episodes.first.airDate, DateTime(2023, 10, 22));
      expect(s.episodes[2].numeric, isNull);
    });

    test('弹弹play 没收这部番、出错、格式不对：null', () {
      expect(moParseDandanBgmtv(body(const [], nullBangumi: true)), isNull);
      expect(moParseDandanBgmtv('{"success": false, "errorCode": 404}'), isNull);
      expect(moParseDandanBgmtv('<html>'), isNull);
    });
  });

  group('对集', () {
    MoDandanEpisode e(String n, [int? id]) => MoDandanEpisode(episodeId: id ?? (100000 + n.hashCode.abs() % 9999), number: n);
    final normal = [for (var i = 1; i <= 12; i++) e('$i', 1000 + i), e('S1', 2001), e('SP2', 2002), e('C1', 3001)];

    test('正片按序号对数字集号', () {
      expect(moMatchDandanEpisode(sort: 3, type: moBgmEpMain, episodes: normal)!.episodeId, 1003);
      expect(moMatchDandanEpisode(sort: 12, type: moBgmEpMain, episodes: normal, mains: _season(1, 1, 12))!.episodeId, 1012);
      expect(moMatchDandanEpisode(sort: 13, type: moBgmEpMain, episodes: normal), isNull);
      expect(moMatchDandanEpisode(sort: 12.5, type: moBgmEpMain, episodes: normal), isNull, reason: '半集不对');
    });

    test('集号前面带 0 也对得上', () {
      expect(moMatchDandanEpisode(sort: 1, type: moBgmEpMain, episodes: [e('01', 7)])!.episodeId, 7);
    });

    test('特别篇只和 S / SP 对；OP、ED（C）不对', () {
      expect(moMatchDandanEpisode(sort: 1, type: moBgmEpSpecial, episodes: normal)!.episodeId, 2001);
      expect(moMatchDandanEpisode(sort: 2, type: moBgmEpSpecial, episodes: normal)!.episodeId, 2002);
      expect(moMatchDandanEpisode(sort: 3, type: moBgmEpSpecial, episodes: normal), isNull);
      expect(moMatchDandanEpisode(sort: 1, type: 2, episodes: normal), isNull, reason: 'OP 不对弹幕');
    });

    group('第二季的两种编号', () {
      List<MoDandanEpisode> table(int from, int to) => [for (var i = from; i <= to; i++) e('$i', 4000 + i)];
      int? hit(List<MoDandanEpisode> eps, {required double sort, double? ep, List<MoEpNumbers> mains = const []}) =>
          moMatchDandanEpisode(sort: sort, ep: ep, type: moBgmEpMain, episodes: eps, mains: mains)?.episodeId;
      final s2 = _season(26, 1, 12); // 第一季 25 集，第二季 12 集

      test('弹弹play 从 1 重新编：按本季第几集对', () {
        expect(hit(table(1, 12), sort: 26, ep: 1, mains: s2), 4001);
        expect(hit(table(1, 12), sort: 37, ep: 12, mains: s2), 4012);
        expect(hit(table(1, 3), sort: 28, ep: 3, mains: s2), 4003, reason: '还在播，后面的没有');
      });

      test('弹弹play 接着上一季编：按连续的集号对', () {
        expect(hit(table(26, 37), sort: 26, ep: 1, mains: s2), 4026);
        expect(hit(table(26, 28), sort: 28, ep: 3, mains: s2), 4028);
      });

      test('两种编号都在表里：整张表更像哪种就用哪种', () {
        // 第一季 12 集、第二季 24 集：连续号 13～36，本季 1～24
        final long = _season(13, 1, 24);
        expect(hit(table(1, 24), sort: 13, ep: 1, mains: long), 4001);
        expect(hit(table(1, 14), sort: 14, ep: 2, mains: long), 4002);
        expect(hit(table(13, 20), sort: 13, ep: 1, mains: long), 4013, reason: '前 12 集不在表里，不会是从 1 编的');
        // 连续号只差 1（前面有个第 0 集之类）
        final shifted = _season(2, 1, 12);
        expect(hit(table(1, 12), sort: 2, ep: 1, mains: shifted), 4001);
        expect(hit(table(2, 13), sort: 2, ep: 1, mains: shifted), 4002);
      });

      test('分不清、都不像：不猜', () {
        // 弹弹play 把两季合成一条 1～24，本季是后 12 集：两种都有 12 集对不上
        expect(hit(table(1, 24), sort: 13, ep: 1, mains: _season(13, 1, 12)), isNull);
        expect(hit(table(50, 61), sort: 26, ep: 1, mains: s2), isNull);
      });

      test('不知道整季的编号：只有一个在表里才用', () {
        expect(hit(table(1, 12), sort: 26, ep: 1), 4001);
        expect(hit(table(26, 37), sort: 26, ep: 1), 4026);
        expect(hit(table(1, 24), sort: 13, ep: 1), isNull);
        expect(hit(table(1, 12), sort: 26), isNull, reason: '只知道连续号，表里没有');
      });
    });

    test('总集数差太多（对应关系不对）：一集都不对', () {
      final many = [for (var i = 1; i <= 60; i++) e('$i', 5000 + i)];
      expect(moMatchDandanEpisode(sort: 3, type: moBgmEpMain, episodes: many, mains: _season(1, 1, 12)), isNull);
      expect(moMatchDandanEpisode(sort: 3, type: moBgmEpMain, episodes: many)!.episodeId, 5003, reason: '不知道集数时不做这一条');
    });

    test('同一个集号出现两次：不猜', () {
      expect(moMatchDandanEpisode(sort: 1, type: moBgmEpMain, episodes: [e('1', 1), e('1', 2)]), isNull);
    });

    test('一季一张表、每季从 1 编，Bangumi 接着上一季编（49～60）：第 49 集是表里的第 1 集', () {
      final s3 = _season(49, 1, 12);
      final table = [for (var i = 1; i <= 12; i++) e('$i', 6000 + i), for (var i = 1; i <= 8; i++) e('S$i', 6100 + i)];
      for (var i = 1; i <= 12; i++) {
        expect(moMatchDandanEpisode(sort: 48.0 + i, ep: i.toDouble(), type: moBgmEpMain, episodes: table, mains: s3)!.episodeId, 6000 + i);
      }
    });

    group('表里可能合了几季（比这一季多一半以上）', () {
      MoDandanEpisode at(int n, {String? title, String? air}) =>
          MoDandanEpisode(episodeId: 7000 + n, number: '$n', title: title, airDate: air == null ? null : DateTime.parse(air));
      final first = DateTime(2025, 1, 5);
      // 24 集一张表：前 12 集 2025 年 1 月起，后 12 集 7 月起
      final table = [
        for (var i = 1; i <= 24; i++)
          at(i, title: '第$i话 集名$i', air: (i <= 12 ? first.add(Duration(days: 7 * (i - 1))) : DateTime(2025, 7, 6).add(Duration(days: 7 * (i - 13)))).toIso8601String()),
      ];
      int? hit(double sort, double ep, {DateTime? air, List<String> titles = const [], List<MoDandanEpisode>? eps}) => moMatchDandanEpisode(
              sort: sort, ep: ep, type: moBgmEpMain, episodes: eps ?? table, mains: _season(sort.toInt() - ep.toInt() + 1, 1, 12), airDate: air, titles: titles)
          ?.episodeId;

      test('开播日期或集名对得上：取；差几天也算', () {
        expect(hit(3, 3, air: DateTime(2025, 1, 19)), 7003);
        expect(hit(3, 3, air: DateTime(2025, 1, 21)), 7003);
        expect(hit(3, 3, titles: ['', '集名3']), 7003);
        expect(hit(15, 3, air: DateTime(2025, 7, 20)), 7015, reason: '第二季接着编');
      });

      test('第二季也从 1 编、日期和集名都不是这一集：不取', () {
        expect(hit(3, 3, air: DateTime(2025, 7, 20), titles: ['别的集名']), isNull);
        expect(hit(3, 3), isNull, reason: '没有日期和集名');
        expect(hit(3, 3, titles: ['第3話', '集']), isNull, reason: '只有集号、太短的不算集名');
      });

      test('多一两集不算合了季', () {
        expect(hit(3, 3, eps: [for (var i = 1; i <= 14; i++) at(i)]), 7003);
      });
    });
  });

  group('弹幕', () {
    test('换成底座轨道的格式；同一个 cid 只留一条', () {
      final list = moParseDandanComments(jsonEncode({
        'count': 4,
        'comments': [
          {'cid': 1, 'p': '12.50,1,16777215,[BiliBili]abc', 'm': '来了'},
          {'cid': 2, 'p': '13.00,5,16711680,u2', 'm': '顶部红字'},
          {'cid': 3, 'p': '14.00,4,255,u3', 'm': '底部蓝字'},
          {'cid': 1, 'p': '12.50,1,16777215,[BiliBili]abc', 'm': '来了'},
        ],
      }))!;
      expect(list, hasLength(3));
      expect(list[0], containsPair('time', 12.5));
      expect(list[0], containsPair('type', 'scroll'));
      expect(list[0], containsPair('color', 'rgb(255,255,255)'));
      expect(list[0], containsPair('source', 'dandanplay'));
      expect(list[1], containsPair('type', 'top'));
      expect(list[1], containsPair('color', 'rgb(255,0,0)'));
      expect(list[2], containsPair('type', 'bottom'));
    });

    test('没有弹幕：空列表；格式不对：null', () {
      expect(moParseDandanComments('{"count": 0, "comments": []}'), isEmpty);
      expect(moParseDandanComments('{"error": 1}'), isNull);
      expect(moParseDandanComments('x'), isNull);
    });
  });

  group('AppSecret 的 v1 写法', () {
    const plain = 'fake-secret-0123456789';
    String mix(String secret, List<int> pad, {bool bare = true}) {
      final s = utf8.encode(secret);
      String enc(List<int> b) => bare ? base64Url.encode(b).replaceAll('=', '') : base64Url.encode(b);
      return 'v1.${enc(pad)}.${enc([for (var i = 0; i < s.length; i++) s[i] ^ pad[i]])}';
    }

    // 0xFB、0xFF 编出来带 - 和 _，顺带看 base64url 认不认
    final pad = [for (var i = 0; i < plain.length; i++) i.isEven ? 0xFB : 0xFF - i];

    test('能解，带不带 = 都行；不是 v1. 开头的就是原文', () {
      final v = mix(plain, pad);
      expect(v, isNot(contains(plain)));
      expect(v, isNot(contains('=')));
      expect(moDandanPlainSecret(v), plain);
      expect(moDandanPlainSecret(mix(plain, pad, bare: false)), plain);
      expect(moDandanPlainSecret(plain), plain);
      expect(moDandanPlainSecret('v2.a.b'), 'v2.a.b');
    });

    test('和发版脚本写出来的对得上', () {
      // tool/release/test_dandanplay_key.py 里那组固定的对照（SECRET、SEALED）
      expect(moDandanPlainSecret('v1.AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA.R2NoYTVVYmt7b389S2F9IkV3YGBmJVh2dWMvfX99e0U'),
          'Fake0Secret1For2Tests3Only4abcde');
    });

    test('空的、少一段、长度不一样、不是 base64、解出来不是文字：当没有密钥', () {
      final v = mix(plain, pad), parts = v.split('.');
      for (final bad in ['', 'v1.', 'v1..', 'v1.${parts[1]}', '$v.x', 'v1.${parts[1]}.AAAA', 'v1.%%%.%%%', 'v1.A.A', 'v1.AAAA.____']) {
        expect(moDandanPlainSecret(bad), isNull, reason: bad);
        expect(MoDandanCredentials.checked('id', bad), isNull, reason: bad);
      }
      expect(MoDandanCredentials.checked(' ', plain), isNull);
    });

    test('签名用解出来的；存着的、打出来的都不是原文', () {
      final c = MoDandanCredentials.checked('id', ' ${mix(plain, pad)} ', builtIn: true)!;
      expect(c.appSecret, startsWith('v1.'));
      expect('$c', isNot(contains('v1.')));
      final at = DateTime.utc(2026, 1, 1);
      expect(moDandanSignedHeaders(c, '/api/v2/comment/1', now: at),
          moDandanSignedHeaders(const MoDandanCredentials('id', plain), '/api/v2/comment/1', now: at));
      expect(moDandanSignedHeaders(c, '/x', now: at).values.join(), isNot(contains(plain)));
    });
  });

  group('缓存时长', () {
    final now = DateTime(2026, 11, 24, 12);
    test('开播两天内 1 小时、当季 12 小时、更早 7 天、不知道 12 小时', () {
      expect(moDanmakuCacheTtl(airDate: now.subtract(const Duration(hours: 5)), now: now), const Duration(hours: 1));
      expect(moDanmakuCacheTtl(airDate: now.subtract(const Duration(days: 20)), now: now), const Duration(hours: 12));
      expect(moDanmakuCacheTtl(airDate: DateTime(2020, 1, 1), now: now), const Duration(days: 7));
      expect(moDanmakuCacheTtl(now: now), const Duration(hours: 12));
      expect((moDandanSeriesTtl, moDandanRecheck), (const Duration(days: 7), const Duration(hours: 12)));
    });
  });
}
