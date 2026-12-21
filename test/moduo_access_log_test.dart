import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/remote/mo_access_log.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_guard.dart';
import 'package:nipaplay/moduo/remote/mo_remote_access_token.dart';
import 'package:nipaplay/services/web_server_service.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';

/// 远程访问的请求日志，和测试配置只绑回环。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const token = 'tok_0123456789abcdefghijklmnopqrstuvwxyzABCD';
  late Directory tempDir;

  setUp(() => tempDir = Directory.systemTemp.createTempSync('moduo_access_log_test_'));
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  File logFile() => File('${tempDir.path}${Platform.pathSeparator}${MoAccessLog.fileName}');

  MoAccessLog newLog({int maxBytes = 2 * 1024 * 1024}) => MoAccessLog(
        directory: () async => tempDir,
        clock: () => DateTime(2026, 12, 18, 9, 5, 7, 42),
        maxBytes: maxBytes,
      );

  Future<List<String>> linesOf(MoAccessLog log) async {
    await log.flush();
    return logFile().existsSync() ? const LineSplitter().convert(logFile().readAsStringSync()) : const [];
  }

  Request req(String path, {String method = 'GET', Map<String, String>? headers, String ip = '192.168.1.20'}) => Request(
        method,
        Uri.parse('http://192.168.1.10:1280/$path'),
        headers: headers,
        context: {'shelf.io.connection_info': _FakeConnectionInfo(ip)},
      );

  group('一行里有什么', () {
    test('时间、对方 IP、方法、路径、状态码、耗时、字节数', () async {
      final log = newLog();
      final handler = log.middleware((r) => Response.ok('hello'));
      final res = await handler(req('api/info'));
      expect(await res.readAsString(), 'hello');
      final f = (await linesOf(log)).single.split('\t');
      expect(f.take(5), ['2026-12-18 09:05:07.042', '192.168.1.20', 'GET', '/api/info', '200']);
      expect(f[5], matches(r'^\d+ms$'));
      expect(f[6], '5');
      expect(f, hasLength(7));
    });

    test('令牌、Cookie、Authorization 和查询参数的值都不写', () async {
      final log = newLog();
      final handler = log.middleware((r) => Response.ok('x'));
      final res = await handler(req(
        'api/media/local/manage/stream?path=D%3A%5C%E7%95%AA%E5%89%A7%5Csecret.mkv&access_token=$token&$token',
        headers: {'authorization': 'Bearer $token', 'cookie': 'moduo_access=$token'},
      ));
      await res.readAsString();
      final line = (await linesOf(log)).single;
      expect(line, contains('/api/media/local/manage/stream?path&access_token&*'));
      for (final secret in [token, 'secret.mkv', '%E7%95%AA', 'Bearer']) {
        expect(line, isNot(contains(secret)), reason: secret);
      }
    });

    test('输入文字的一次性密钥换成 *，过长的路径截断，认不出的参数名写 *', () {
      String at(String s) => MoAccessLog.describePath(Uri.parse(s));
      expect(at('api/remote/input/AbCdEf123'), '/api/remote/input/*');
      expect(at(''), '/');
      expect(at('a' * 500), hasLength(202));
      expect(at('api/x?${'n' * 80}=1&%0A=2&ok=3'), '/api/x?*&ok');
    });

    test('处理时抛异常也记一行 500', () async {
      final log = newLog();
      final handler = log.middleware((r) => throw StateError('boom'));
      await expectLater(Future.sync(() => handler(req('api/x'))), throwsStateError);
      final f = (await linesOf(log)).single.split('\t');
      expect((f[4], f.last), ('500', '出错'));
    });
  });

  test('没带令牌的 401 和错太多次的 429 都记得到', () async {
    final log = newLog();
    final guard = MoRemoteAccessGuard(currentToken: () => token, maxFailures: 2);
    final handler = const Pipeline()
        .addMiddleware(log.middleware)
        .addMiddleware(guard.middleware)
        .addHandler((r) => Response.ok('inner'));
    Future<void> hit([String? bearer]) async =>
        (await handler(req('api/history', headers: bearer == null ? null : {'authorization': 'Bearer $bearer'}))).readAsString();
    await hit();
    await hit('wrong-1');
    await hit('wrong-2');
    await hit(token);
    final lines = await linesOf(log);
    expect([for (final l in lines) l.split('\t')[4]], ['401', '401', '401', '429']);
    expect(lines.join(), isNot(contains('wrong-')));
  });

  group('推流', () {
    test('传完才写，字节数是真的，长度头不变', () async {
      final log = newLog();
      final body = StreamController<List<int>>();
      final handler = log.middleware((r) => Response(206, body: body.stream, headers: {'content-length': '7'}));
      final res = await handler(req('api/media/local/manage/stream?path=x'));
      expect(res.headers['content-length'], '7');
      final got = res.read().expand((c) => c).toList();
      body.add([1, 2, 3]);
      await pumpEventQueue();
      expect(await linesOf(log), isEmpty);
      body.add([4, 5, 6, 7]);
      await body.close();
      expect(await got, [1, 2, 3, 4, 5, 6, 7]);
      final f = (await linesOf(log)).single.split('\t');
      expect((f[4], f[6], f.length), ('206', '7', 7));
    });

    test('对方中途断开：行尾写「断开」，源头的流也停掉', () async {
      final log = newLog();
      var cancelled = false;
      final body = StreamController<List<int>>(onCancel: () => cancelled = true);
      final handler = log.middleware((r) => Response.ok(body.stream));
      final res = await handler(req('api/media/local/manage/stream?path=x'));
      final first = Completer<void>();
      final sub = res.read().listen((_) => first.complete());
      body.add([1, 2, 3]);
      await first.future;
      await sub.cancel();
      expect(cancelled, isTrue);
      final f = (await linesOf(log)).single.split('\t');
      expect((f[6], f.last), ('3', '断开'));
    });

    test('HEAD、304 没有响应体，当场写', () async {
      final log = newLog();
      await log.middleware((r) => Response.ok('x', headers: {'content-length': '1'}))(req('api/a', method: 'HEAD'));
      await log.middleware((r) => Response.notModified())(req('api/b'));
      expect([for (final l in await linesOf(log)) l.split('\t')[4]], ['200', '304']);
    });
  });

  test('超过上限改名成 .old，只留一份', () async {
    final log = newLog(maxBytes: 100);
    Future<void> hit(String name) async {
      await (await log.middleware((r) => Response.ok('x'))(req('api/$name${'a' * 80}'))).readAsString();
      await log.flush();
    }

    await hit('1');
    await hit('2');
    await hit('3');
    expect(logFile().readAsStringSync(), contains('/api/3'));
    expect(logFile().readAsStringSync(), isNot(contains('/api/2')));
    final old = File('${logFile().path}.old').readAsStringSync();
    expect(old, contains('/api/2'));
    expect(old, isNot(contains('/api/1')));
  });

  test('日志目录写不进去也不影响服务', () async {
    final log = MoAccessLog(directory: () async => throw const FileSystemException('no'));
    final res = await log.middleware((r) => Response.ok('x'))(req('api/info'));
    expect(await res.readAsString(), 'x');
    await log.flush();
  });

  group('真的起一次服务', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService.debugAppStorageDirectoryOverride = tempDir;
      MoRemoteAccessToken.debugInstance = MoRemoteAccessToken(store: MoSecretStore.unavailable());
      MoProfile.debugSetName('test');
    });
    tearDown(() {
      StorageService.debugAppStorageDirectoryOverride = null;
      MoRemoteAccessToken.debugInstance = null;
      MoProfile.debugReset();
    });

    test('测试配置只绑回环，网卡地址连不上；请求写进 logs/remote-access.log', () async {
      final server = WebServerService();
      expect(await server.startServer(port: 0), isTrue, reason: server.lastStartErrorMessage);
      addTearDown(server.stopServer);
      expect(server.boundAddress!.address, '127.0.0.1');
      final url = Uri.parse((await server.getAccessUrls()).single);
      expect(url.host, '127.0.0.1');

      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final res = await (await client.getUrl(url.resolve('/api/history?limit=$token'))).close();
      expect(res.statusCode, 401);
      await res.drain<void>();

      for (final nic in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in nic.addresses) {
          await expectLater(
            Socket.connect(a, url.port, timeout: const Duration(seconds: 2)).then((s) => s.destroy()),
            throwsA(isA<SocketException>()),
            reason: a.address,
          );
        }
      }

      await server.stopServer();
      await server.accessLog.flush();
      final lines = File([tempDir.path, 'logs', MoAccessLog.fileName].join(Platform.pathSeparator)).readAsLinesSync();
      expect(lines.first, contains('服务启动\t127.0.0.1:${url.port}'));
      expect(lines[1], contains('\t127.0.0.1\tGET\t/api/history?limit\t401\t'));
      expect(lines.last, endsWith('服务停止'));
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
