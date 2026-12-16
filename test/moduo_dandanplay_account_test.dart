import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/models/trending_bangumi.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart';
import 'package:nipaplay/services/dandanplay_service.dart';
import 'package:nipaplay/services/trending_bangumi_service.dart';
import 'package:nipaplay/utils/network_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 摩多不用弹弹play 账号：存着的令牌不读、不发，登录和注册
/// 不可用。上游网关在这里故意打开，确认即使网关开着也一样。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final seen = <http.BaseRequest>[];
  http.Client recorder() => MockClient((r) async {
        seen.add(r);
        return http.Response('{"success":true}', 200);
      });

  setUp(() async {
    seen.clear();
    ModuoServices.resetForTesting();
    SharedPreferences.setMockInitialValues({
      ModuoServices.upstreamGatewayKey: true,
      'dandanplay_token': 'stored-token',
      'dandanplay_logged_in': true,
      'dandanplay_username': 'user',
      'last_token_renew_time': 0, // 早就该续期了
    });
    await ModuoServices.load();
  });

  test('一次性清掉存着的弹弹play 账号，记下已做过，第二次不再动', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dandanplay_linked_bangumi_account', '{}');
    expect(await ModuoServices.clearStoredDandanplayAccountOnce(), 5);
    for (final k in ModuoServices.dandanplayAccountKeys) {
      expect(prefs.containsKey(k), isFalse, reason: k);
    }
    expect(prefs.getBool(ModuoServices.dandanplayAccountClearedKey), isTrue);
    // 别的设置不动。
    expect(prefs.getBool(ModuoServices.upstreamGatewayKey), isTrue);
    await prefs.setString('dandanplay_token', 'later');
    expect(await ModuoServices.clearStoredDandanplayAccountOnce(), 0);
    expect(prefs.getString('dandanplay_token'), 'later');
  });

  test('允许用账号的平台（测试开关）：不清', () async {
    ModuoServices.debugDandanplayAccountAllowed = true;
    addTearDown(() => ModuoServices.debugDandanplayAccountAllowed = null);
    expect(await ModuoServices.clearStoredDandanplayAccountOnce(), 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dandanplay_token'), 'stored-token');
  });

  test('Windows 上默认关着', () {
    expect(ModuoServices.dandanplayAccountEnabled, isFalse);
    expect(ModuoServices.dandanplayAccountAllowed, isFalse);
  });

  test('启动：存着的令牌不读，不续期，也不发请求', () async {
    await http.runWithClient(() async {
      await DandanplayService.initialize();
      await DandanplayService.loadToken();
    }, recorder);
    expect(DandanplayService.isLoggedIn, isFalse);
    expect(DandanplayService.userName, isNull);
    expect(DandanplayService.authorizationHeaders, isEmpty);
    expect(seen, isEmpty);
    // 旧值留在存储里不动。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dandanplay_token'), 'stored-token');
  });

  test('登录、注册直接返回不可用，不联网；保存登录信息不生效', () async {
    await http.runWithClient(() async {
      final login = await DandanplayService.login('user', 'password');
      expect(login['success'], isFalse);
      final register = await DandanplayService.register(
          username: 'u', password: 'p', email: 'u@example.com', screenName: 'U');
      expect(register['success'], isFalse);
    }, recorder);
    expect(seen, isEmpty);
    await DandanplayService.saveLoginInfo('new-token', 'user', 'User');
    await DandanplayService.saveToken('new-token');
    expect(DandanplayService.isLoggedIn, isFalse);
    expect(DandanplayService.authorizationHeaders, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dandanplay_token'), 'stored-token');
  });

  test('统一请求出口：直连网关、经 web_proxy 转发、其他站点，都不带账号令牌', () async {
    await DandanplayService.initialize(renewToken: false);
    final inner = recorder();
    final client = DandanplayHttpClient(inner: inner);
    final gateway = Uri.parse('${NetworkSettings.primaryServer}/api/v2/favorite');
    // 网关的账号接口没有令牌就不发出去。
    await expectLater(client.get(gateway), throwsA(isA<DandanplayLoginRequired>()));
    final relayed = Uri.parse('http://192.168.1.10:1180/api/web_proxy')
        .replace(queryParameters: {'url': gateway.toString()});
    await expectLater(client.get(relayed), throwsA(isA<DandanplayLoginRequired>()));
    expect(seen, isEmpty);
    // 其他站点：出口不会自己加上账号令牌。
    await client.get(Uri.parse('https://example.com/a.json'));
    expect(seen.single.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
  });

  test('排行榜：不带存着的令牌', () async {
    final service = TrendingBangumiService.forTesting(client: recorder(), delay: (_) async {});
    await http.runWithClient(() async {
      try {
        await service.fetch(TrendingBangumiQuery(kind: TrendingRankingKind.values.first),
            forceRefresh: true);
      } catch (_) {
        // 返回体不是排行榜格式，解析失败没关系，只看请求头。
      }
    }, recorder);
    expect(seen, isNotEmpty);
    for (final r in seen) {
      expect(r.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    }
  });
}
