import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_prefs.dart';
import 'package:nipaplay/moduo/danmaku/mo_webdav_danmaku.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/services/webdav_service.dart';
import 'package:nipaplay/utils/local_danmaku_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地弹幕和显示的纯逻辑。界面在 moduo_player_ui_test、moduo_settings_test。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() {
    MoWebDavDanmaku.debugFetch = null;
    ModuoServices.debugOnlineDanmakuAllowed = null;
  });

  group('WebDAV 同名弹幕文件', () {
    test('认 webdav:// 路径和本机代理地址，别的不认', () {
      const path = 'webdav://NAS/番剧/星屑邮局/星屑邮局 - 08.mkv';
      expect(MoWebDavDanmaku.webDavPathOf(path), path);
      final proxied = 'http://127.0.0.1:1290/api/media/local/manage/stream?path=${Uri.encodeQueryComponent(path)}';
      expect(MoWebDavDanmaku.webDavPathOf(proxied), path);
      expect(MoWebDavDanmaku.webDavPathOf(r'D:\Anime\星屑邮局 - 08.mkv'), isNull);
      expect(MoWebDavDanmaku.webDavPathOf('smb://NAS/a.mkv'), isNull);
      expect(MoWebDavDanmaku.webDavPathOf('https://example.com/a.mkv'), isNull);
      expect(MoWebDavDanmaku.webDavPathOf('http://127.0.0.1:1290/api/media/local/manage/stream?path=smb://x/a.mkv'),
          isNull);
    });

    test('只换扩展名，文件夹不动', () {
      expect(MoWebDavDanmaku.siblingXmlOf('webdav://NAS/番剧/[Group] Show - 08 [1080p].mkv'),
          'webdav://NAS/番剧/[Group] Show - 08 [1080p].xml');
      expect(MoWebDavDanmaku.siblingXmlOf('webdav://NAS/a.b.mp4'), 'webdav://NAS/a.b.xml');
    });

    test('只取同名的 .xml 这一个文件；没有、太大、出错都当没有', () async {
      final asked = <String>[];
      MoWebDavDanmaku.debugFetch = (p) async {
        asked.add(p);
        return Uint8List.fromList('<i><d p="1,1,25,16777215">x</d></i>'.codeUnits);
      };
      final got = await MoWebDavDanmaku.fetchSibling('webdav://NAS/dir/ep 08.mkv');
      expect(got?.$1, 'webdav://NAS/dir/ep 08.xml');
      expect(asked, ['webdav://NAS/dir/ep 08.xml']);

      MoWebDavDanmaku.debugFetch = (_) async => null;
      expect(await MoWebDavDanmaku.fetchSibling('webdav://NAS/a.mkv'), isNull);

      MoWebDavDanmaku.debugFetch = (_) async => Uint8List(MoWebDavDanmaku.maxBytes + 1);
      expect(await MoWebDavDanmaku.fetchSibling('webdav://NAS/a.mkv'), isNull);

      MoWebDavDanmaku.debugFetch = (_) async => throw const SocketException('down');
      expect(await MoWebDavDanmaku.fetchSibling('webdav://NAS/a.mkv'), isNull);
    });
  });

  // 连本机 wsgidav（只听 127.0.0.1）真的取一次。要设 MODUO_TEST_DANMAKU_DAV（地址，根下放好
  // `dir/ep 08.xml`，账号 moduo / test）才跑。
  final davUrl = Platform.environment['MODUO_TEST_DANMAKU_DAV'];
  test('WebDAV：真的取同名 .xml；没有的、密码错的都回 null', () async {
    final ok = WebDAVConnection(name: 'NAS', url: davUrl!, username: 'moduo', password: 'test');
    final bytes = await MoWebDavDanmaku.downloadFrom(ok, '/dir/ep 08.xml');
    expect(bytes, isNotNull);
    final parsed = parseLocalDanmakuBytes(bytes!);
    expect((parsed['comments'] as List), isNotEmpty);
    expect(await MoWebDavDanmaku.downloadFrom(ok, '/dir/none.xml'), isNull);
    final bad = WebDAVConnection(name: 'NAS', url: davUrl, username: 'moduo', password: 'wrong');
    expect(await MoWebDavDanmaku.downloadFrom(bad, '/dir/ep 08.xml'), isNull);
  }, skip: davUrl == null ? '要本机 wsgidav' : null);

  test('轨道表：文件名（带扩展名）、条数、开关（默认开）、自动载入，时间轴告知轨道不列', () {
    final tracks = moDanmakuTracksOf(
      {
        'ep08': {'name': '星屑邮局 08', 'source': 'local', 'count': 1200, 'filePath': r'D:\Anime\星屑邮局 08.xml', 'moAuto': true},
        'dav': {'name': 'x', 'source': 'local', 'count': 9, 'filePath': 'webdav://NAS/%E7%95%AA/ep%2009.xml'},
        'ep08 (2)': {'name': '', 'source': 'local', 'count': 3},
        'timeline': {'name': '时间轴告知', 'source': 'timeline', 'count': 5},
      },
      {'ep08 (2)': false},
    );
    expect(tracks.map((t) => (t.id, t.name, t.count, t.enabled, t.auto)).toList(), [
      ('ep08', '星屑邮局 08.xml', 1200, true, true),
      ('dav', 'ep 09.xml', 9, true, false),
      ('ep08 (2)', 'ep08 (2)', 3, false, false),
    ]);
  });

  test('D 键注册、在设置里列出；发弹幕的 C 键仍然不注册', () {
    expect(ModuoServices.danmakuToggleEnabled, isTrue);
    expect(moHiddenHotkeyActions, isNot(contains('toggle_danmaku')));
    expect(moHiddenHotkeyActions, contains('send_danmaku'));
  });

  test('在线弹幕在 Windows 上关着（正式版前不做）', () {
    expect(ModuoServices.onlineDanmakuEnabled, isFalse);
    if (Platform.isWindows) expect(ModuoServices.onlineDanmakuAllowed, isFalse);
  });

  test('「自动加载同名弹幕文件」默认开，关掉存成底座的跳过弹幕匹配', () async {
    expect(await MoDanmakuPrefs.autoLoadLocal(), isTrue);
    await MoDanmakuPrefs.setAutoLoadLocal(false);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('skip_danmaku_matching'), isTrue);
    expect(await MoDanmakuPrefs.autoLoadLocal(), isFalse);

    SharedPreferences.setMockInitialValues(<String, Object>{'danmaku_auto_load_strategy': 'manual'});
    expect(await MoDanmakuPrefs.autoLoadLocal(), isFalse);
  });
}
