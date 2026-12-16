import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_guard.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_token.dart';
import 'package:nipaplay/moduo/remote/mo_remote_host_tokens.dart';
import 'package:nipaplay/services/web_server_service.dart';
import 'package:shelf/shelf.dart';

/// 摩多 ⑨B：内置 Web 服务的访问令牌鉴权。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('moduo_remote_access_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  MoSecretStore fileStore() => MoSecretStore(
        codec: const MoReversibleTestCodec(),
        locateFile: () async => File('${tempDir.path}/moduo_secrets.json'),
      );

  group('访问令牌', () {
    test('生成的令牌是 43 个 base64url 字符，每次不同', () {
      final random = Random.secure();
      final a = MoRemoteAccessToken.generate(random);
      final b = MoRemoteAccessToken.generate(random);
      expect(a, hasLength(43));
      expect(MoRemoteAccessToken.isWellFormed(a), isTrue);
      expect(a, isNot(b));
    });

    test('ensure 生成后存进凭据存储，下次读回同一个', () async {
      final first = MoRemoteAccessToken(store: fileStore());
      final token = await first.ensure();
      expect(first.current, token);
      expect(await first.ensure(), token);

      final second = MoRemoteAccessToken(store: fileStore());
      expect(await second.ensure(), token);

      final raw = File('${tempDir.path}/moduo_secrets.json').readAsStringSync();
      expect(raw, contains(MoRemoteAccessToken.secretKey));
    });

    test('regenerate 换新令牌并保存，旧的作废', () async {
      final holder = MoRemoteAccessToken(store: fileStore());
      final old = await holder.ensure();
      final fresh = await holder.regenerate();
      expect(fresh, isNot(old));
      expect(holder.current, fresh);
      expect(await MoRemoteAccessToken(store: fileStore()).ensure(), fresh);
    });

    test('存的值格式不对就重新生成', () async {
      final store = fileStore();
      await store.write(MoRemoteAccessToken.secretKey, 'short');
      final token = await MoRemoteAccessToken(store: store).ensure();
      expect(MoRemoteAccessToken.isWellFormed(token), isTrue);
    });

    test('凭据存储不可用时只在内存里', () async {
      final holder = MoRemoteAccessToken(store: MoSecretStore.unavailable());
      final token = await holder.ensure();
      expect(MoRemoteAccessToken.isWellFormed(token), isTrue);
      expect(await holder.ensure(), token);
    });

    test('定长比较', () {
      const t = 'abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG';
      expect(MoRemoteAccessToken.constantTimeEquals(t, t), isTrue);
      expect(MoRemoteAccessToken.constantTimeEquals('${t}x', t), isFalse);
      expect(MoRemoteAccessToken.constantTimeEquals(t.substring(1), t), isFalse);
      expect(
          MoRemoteAccessToken.constantTimeEquals(
              '${t.substring(0, 42)}H', t),
          isFalse);
      expect(MoRemoteAccessToken.constantTimeEquals('', t), isFalse);
    });
  });

  group('公开路由清单', () {
    test('只有 /api/info 和 /api/remote/input/<密钥> 公开', () {
      const publicPaths = ['api/info', 'api/remote/input/AbCdEf123'];
      const protectedPaths = [
        'api',
        'api/',
        'api/info/x',
        'api/infox',
        'api/remote/input/',
        'api/remote/control/state',
        'api/remote/control/command',
        'api/media/local/manage/folders',
        'api/media/local/manage/browse',
        'api/media/local/manage/stream',
        'api/media/local/manage/webdav',
        'api/media/local/manage/smb/list',
        'api/media/local/manage/scan/rescan',
        'api/media/local/share/animes',
        'api/media/local/share/episodes/abc/stream',
        'api/media/libraries',
        'api/media/local/items',
        'api/history',
        'api/history/progress',
        'api/web_proxy',
        'api/image_proxy',
        'api/danmaku/video_info',
        'api/bangumi/calendar',
        'api/bangumi/login_status',
        'api/dandanplay/login',
        'api/dandanplay/webtoken',
        'api/search/config',
        'api/settings/network/jellyfin',
      ];
      for (final path in publicPaths) {
        expect(MoRemoteAccessGuard.isPublicApiPath(path), isTrue, reason: path);
      }
      for (final path in protectedPaths) {
        expect(MoRemoteAccessGuard.isPublicApiPath(path), isFalse,
            reason: path);
      }
    });
  });

  group('守卫', () {
    const token = 'tok_0123456789abcdefghijklmnopqrstuvwxyzABCD';
    late DateTime now;
    late String? current;
    late MoRemoteAccessGuard guard;
    late Handler handler;

    setUp(() {
      now = DateTime(2026, 11, 13, 12);
      current = token;
      guard = MoRemoteAccessGuard(
        currentToken: () => current,
        clock: () => now,
      );
      handler = guard.middleware((request) => Response.ok('inner'));
    });

    Request req(
      String path, {
      String method = 'GET',
      Map<String, String>? headers,
      String ip = '192.168.1.20',
      String? body,
    }) {
      return Request(
        method,
        Uri.parse('http://192.168.1.10:1280/$path'),
        headers: headers,
        body: body,
        context: {'shelf.io.connection_info': _FakeConnectionInfo(ip)},
      );
    }

    Map<String, String> bearer(String value) => {'authorization': 'Bearer $value'};

    test('没带令牌：401，说明能看懂，不发 CORS 头', () async {
      final res = await handler(req('api/media/local/manage/folders',
          headers: {'origin': 'http://evil.example'}));
      expect(res.statusCode, 401);
      expect(res.headers['www-authenticate'], contains('Bearer'));
      expect(res.headers['access-control-allow-origin'], isNull);
      final body = jsonDecode(await res.readAsString()) as Map;
      expect(body['error'], 'unauthorized');
      expect(body['message'], contains('访问令牌'));
    });

    test('错令牌 401，对的令牌放行且不发 CORS 头', () async {
      final wrong = await handler(
          req('api/media/local/manage/folders', headers: bearer('nope')));
      expect(wrong.statusCode, 401);

      final ok = await handler(req('api/media/local/manage/folders',
          headers: {...bearer(token), 'origin': 'http://evil.example'}));
      expect(ok.statusCode, 200);
      expect(await ok.readAsString(), 'inner');
      expect(ok.headers['access-control-allow-origin'], isNull);
    });

    test('Bearer 大小写不敏感，Basic 不认', () async {
      final ok = await handler(req('api/history',
          headers: {'authorization': 'bearer $token'}));
      expect(ok.statusCode, 200);
      final basic = await handler(req('api/history', headers: {
        'authorization': 'Basic ${base64Encode(utf8.encode('a:$token'))}'
      }));
      expect(basic.statusCode, 401);
    });

    test('Cookie 里的令牌也认', () async {
      final res = await handler(req('api/media/local/share/animes',
          headers: {'cookie': 'other=1; moduo_access=$token'}));
      expect(res.statusCode, 200);
    });

    test('URL 参数里的令牌不认', () async {
      final res = await handler(req('api/history?access_token=$token'));
      expect(res.statusCode, 401);
    });

    test('回环地址不豁免', () async {
      final res = await handler(req('api/web_proxy', ip: '127.0.0.1'));
      expect(res.statusCode, 401);
      final v6 = await handler(req('api/image_proxy', ip: '::1'));
      expect(v6.statusCode, 401);
    });

    test('令牌还没加载时一律拒绝', () async {
      current = null;
      final res =
          await handler(req('api/history', headers: bearer('anything')));
      expect(res.statusCode, 401);
    });

    test('公开接口不要令牌、保留 CORS 头', () async {
      final info = await handler(
          req('api/info', headers: {'origin': 'http://example.com'}));
      expect(info.statusCode, 200);
      expect(info.headers['access-control-allow-origin'], '*');

      final preflight = await handler(req('api/info', method: 'OPTIONS',
          headers: {'origin': 'http://example.com'}));
      expect(preflight.statusCode, 200);

      final input = await handler(req('api/remote/input/AbCdEf'));
      expect(input.statusCode, 200);
    });

    test('受保护接口的跨域预检拿不到 CORS 许可', () async {
      final preflight = await handler(req('api/media/local/manage/folders',
          method: 'OPTIONS',
          headers: {
            'origin': 'http://evil.example',
            'access-control-request-method': 'POST',
          }));
      expect(preflight.statusCode, 401);
      expect(preflight.headers['access-control-allow-origin'], isNull);
    });

    test('不是 API 的地址不要令牌、不出填令牌的页面（没有网页界面）', () async {
      for (final path in ['', 'index.html', 'library', 'main.dart.js']) {
        final res = await handler(req(path));
        expect(res.statusCode, 200, reason: path);
        expect(await res.readAsString(), 'inner', reason: path);
      }
      final post = await handler(req('',
          method: 'POST',
          headers: {'content-type': 'application/x-www-form-urlencoded'},
          body: 'access_token=${Uri.encodeQueryComponent(token)}'));
      expect(post.headers['set-cookie'], isNull);
    });

    test('服务给不是 API 的地址回一句纯文字 404', () async {
      final res = WebServerService.noWebPage();
      expect(res.statusCode, 404);
      expect(res.headers['content-type'], contains('text/plain'));
      expect(await res.readAsString(), WebServerService.noWebPageText);
      expect(WebServerService.noWebPageText, contains('没有网页界面'));
    });

    test('连续错 10 次锁 1 分钟，期间对的令牌也 429；别的 IP 不受影响', () async {
      for (var i = 0; i < 9; i++) {
        final res =
            await handler(req('api/history', headers: bearer('wrong-$i')));
        expect(res.statusCode, 401);
      }
      expect(guard.debugIsLocked('192.168.1.20'), isFalse);
      final tenth =
          await handler(req('api/history', headers: bearer('wrong-10')));
      expect(tenth.statusCode, 401);
      expect(guard.debugIsLocked('192.168.1.20'), isTrue);

      final locked = await handler(req('api/history', headers: bearer(token)));
      expect(locked.statusCode, 429);
      expect(locked.headers['retry-after'], isNotNull);

      final other = await handler(
          req('api/history', headers: bearer(token), ip: '192.168.1.21'));
      expect(other.statusCode, 200);

      now = now.add(const Duration(seconds: 61));
      final after = await handler(req('api/history', headers: bearer(token)));
      expect(after.statusCode, 200);
    });

    test('没带令牌不计入错误次数；窗口过了重新计数', () async {
      for (var i = 0; i < 20; i++) {
        await handler(req('api/history'));
      }
      expect(guard.debugIsLocked('192.168.1.20'), isFalse);

      for (var i = 0; i < 9; i++) {
        await handler(req('api/history', headers: bearer('x')));
      }
      now = now.add(const Duration(seconds: 61));
      await handler(req('api/history', headers: bearer('x')));
      expect(guard.debugIsLocked('192.168.1.20'), isFalse);
    });

    test('成功一次清零错误计数', () async {
      for (var i = 0; i < 9; i++) {
        await handler(req('api/history', headers: bearer('x')));
      }
      await handler(req('api/history', headers: bearer(token)));
      for (var i = 0; i < 9; i++) {
        await handler(req('api/history', headers: bearer('x')));
      }
      expect(guard.debugIsLocked('192.168.1.20'), isFalse);
    });

    test('只认连接的对端地址，不认 X-Forwarded-For', () async {
      for (var i = 0; i < 10; i++) {
        await handler(req('api/history',
            headers: {...bearer('x'), 'x-forwarded-for': '10.0.0.$i'}));
      }
      expect(guard.debugIsLocked('192.168.1.20'), isTrue);
    });
  });

  group('远程主机令牌表', () {
    test('按 origin 匹配：大小写、默认端口都算同一台，别的端口不算', () async {
      final tokens = MoRemoteHostTokens(store: fileStore());
      await tokens.save('h1', 'http://192.168.1.10:1280', 'secret-1');
      expect(tokens.headersFor(Uri.parse('http://192.168.1.10:1280/api/x')),
          {'Authorization': 'Bearer secret-1'});
      expect(tokens.tokenFor(Uri.parse('HTTP://192.168.1.10:1280/')),
          'secret-1');
      expect(tokens.headersFor(Uri.parse('http://192.168.1.10:1281/api/x')),
          isEmpty);
      expect(tokens.headersFor(Uri.parse('http://192.168.1.11:1280/api/x')),
          isEmpty);
      expect(tokens.headersFor(Uri.parse('https://192.168.1.10:1280/')),
          isEmpty);

      await tokens.save('h2', 'http://NAS.local', 'secret-2');
      expect(tokens.tokenFor(Uri.parse('http://nas.local:80/a')), 'secret-2');
    });

    test('存进凭据存储、能读回；删除后不再带', () async {
      final tokens = MoRemoteHostTokens(store: fileStore());
      await tokens.save('h1', 'http://192.168.1.10:1280', 'secret-1');
      expect(await MoRemoteHostTokens(store: fileStore()).load('h1'),
          'secret-1');
      await tokens.forget('h1', 'http://192.168.1.10:1280');
      expect(await tokens.load('h1'), isNull);
      expect(tokens.tokenFor(Uri.parse('http://192.168.1.10:1280/')), isNull);
    });

    test('空令牌等于清除', () async {
      final tokens = MoRemoteHostTokens(store: fileStore());
      await tokens.save('h1', 'http://a:1', 'x');
      await tokens.save('h1', 'http://a:1', '   ');
      expect(await tokens.load('h1'), isNull);
      expect(tokens.tokenFor(Uri.parse('http://a:1/')), isNull);
    });

    test('401 / 429 的说明', () {
      final remote = MoRemoteAuthException.fromResponse(
          401, utf8.encode(jsonEncode({'message': '对方的说明'})));
      expect(remote.message, '对方的说明');
      final fallback = MoRemoteAuthException.fromResponse(401, utf8.encode('x'));
      expect(fallback.message, contains('访问令牌'));
      final locked = MoRemoteAuthException.fromResponse(429, const []);
      expect(locked.message, contains('暂时拒绝'));
      expect(MoRemoteAuthException.isAuthStatus(403), isFalse);
    });
  });
}

class _FakeConnectionInfo implements HttpConnectionInfo {
  _FakeConnectionInfo(String ip) : remoteAddress = InternetAddress(ip);

  @override
  final InternetAddress remoteAddress;

  @override
  int get remotePort => 50000;

  @override
  int get localPort => 1280;
}
