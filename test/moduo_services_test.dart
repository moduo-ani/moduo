import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart';
import 'package:nipaplay/services/dandanplay_service.dart';
import 'package:nipaplay/services/nipaplay_server_router.dart';
import 'package:nipaplay/services/random_recommendation_service.dart';
import 'package:nipaplay/services/server_connectivity_service.dart';
import 'package:nipaplay/services/update_service.dart';
import 'package:nipaplay/utils/network_settings.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';

/// 记录所有经过 [http.runWithClient] 的请求，并一律返回 200。
class _Recorder {
  final List<Uri> seen = [];

  http.Client client() => MockClient((request) async {
        seen.add(request.url);
        return http.Response('{"success":true}', 200);
      });

  Iterable<Uri> get upstream => seen.where(ModuoServices.isUpstreamGatewayUri);
}

Future<T> _recording<T>(_Recorder recorder, Future<T> Function() body) {
  return http.runWithClient(body, recorder.client);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ModuoServices.resetForTesting();
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
  });

  group('上游地址识别', () {
    test('网关一族：NipaPlay 网关和弹弹play 官方 API', () {
      for (final url in [
        NetworkSettings.hongKongServer,
        '${NetworkSettings.chinaServer}/region',
        'https://nipaplay.aimes-soft.com/api/random-recommendations',
        'https://api.dandanplay.net/api/v2/comment/1',
        'http://139.224.252.88:16001/api/v2/match',
      ]) {
        expect(ModuoServices.isUpstreamGatewayUri(Uri.parse(url)), isTrue,
            reason: url);
      }
      for (final url in [
        'https://api.bgm.tv/v0/subjects/1',
        'https://api.aniskip.com/v2/skip-times/1/1',
        'https://third-party.example/dandanplay/api/v2/match',
      ]) {
        expect(ModuoServices.isUpstreamGatewayUri(Uri.parse(url)), isFalse,
            reason: url);
      }
    });

    test('上游仓库（含 GitHub 加速代理转发）始终不允许', () async {
      SharedPreferences.setMockInitialValues(
          {MoRecognitionSettings.enabledKey: false, ModuoServices.upstreamGatewayKey: true});
      for (final url in [
        'https://api.github.com/repos/AimesSoft/NipaPlay-Reload/releases/latest',
        'https://raw.githubusercontent.com/AimesSoft/Nipaplay-plugins/refs/heads/main/plugins.json',
        'https://gh-proxy.com/https://raw.githubusercontent.com/AimesSoft/Nipaplay-plugins/refs/heads/main/plugins.json',
      ]) {
        expect(await ModuoServices.allowsRequestTo(Uri.parse(url)), isFalse,
            reason: url);
      }
    });
  });

  group('默认状态（上游网关关闭）', () {
    test('开关默认关闭', () async {
      expect(await ModuoServices.isUpstreamGatewayEnabled(), isFalse);
      expect(ModuoServices.upstreamGatewayEnabled, isFalse);
      expect(ModuoServices.updateCheckEnabled, isFalse);
      expect(ModuoServices.pluginMarketEnabled, isFalse);
    });

    test('弹弹play 请求出口：发往上游网关的请求不会发出', () async {
      final sent = <Uri>[];
      final client = DandanplayHttpClient(
        authorization: () => {'Authorization': 'Bearer token'},
        inner: MockClient((request) async {
          sent.add(request.url);
          return http.Response('{}', 200);
        }),
      );
      for (final url in [
        '${NetworkSettings.hongKongServer}/api/v2/comment/1',
        '${NetworkSettings.chinaServer}/api/v2/match',
        '${NetworkSettings.hongKongServer}/healthz',
        'https://api.dandanplay.net/api/v2/search/anime',
        // 经本机 Web 中转的上游地址同样拦截。
        'http://127.0.0.1:1280/api/web_proxy?url='
            '${Uri.encodeComponent('${NetworkSettings.hongKongServer}/api/v2/bangumi/1')}',
      ]) {
        await expectLater(
          client.get(Uri.parse(url)),
          throwsA(isA<DandanplayServiceDisabled>()),
          reason: url,
        );
      }
      expect(sent, isEmpty);

      // 第三方服务不受影响。
      await client.get(Uri.parse('https://api.bgm.tv/v0/subjects/1'));
      expect(sent.single.host, 'api.bgm.tv');
      client.close();
    });

    test('网关路由不给出地址，也不做归属地和健康探测', () async {
      final recorder = _Recorder();
      await _recording(recorder, () async {
        await expectLater(
          NipaplayServerRouter.instance.effectiveServer(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
        await expectLater(
          NipaplayServerRouter.instance.officialSiteBase(forceRefresh: true),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
        await expectLater(
          NipaplayServerRouter.instance.refresh(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
        await expectLater(
          DandanplayService.getApiBaseUrl(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
      });
      expect(recorder.seen, isEmpty);
    });

    test('弹幕匹配视为不可用，且是「未配置」而不是「未登录」', () async {
      expect(await DandanplayService.canAccessCurrentServer(), isFalse);
      await expectLater(
        DandanplayService.ensureLoggedInForMatching(),
        throwsA(isA<DandanplayServiceDisabled>()),
      );
      // 已有的「无法访问弹弹play」分支仍能按空状态处理。
      expect(DandanplayServiceDisabled(), isA<DandanplayLoginRequired>());
    });

    test('弹弹play 登录直接返回「不使用弹弹play 账号」，不联网', () async {
      final recorder = _Recorder();
      final result = await _recording(
        recorder,
        () => DandanplayService.login('user', 'password'),
      );
      expect(result['success'], isFalse);
      expect(result['message'], contains('不使用弹弹play 账号'));
      expect(recorder.seen, isEmpty);
    });

    test('其他平台（允许账号时）：网关关着，登录返回「未配置弹幕服务」，不联网', () async {
      ModuoServices.debugDandanplayAccountAllowed = true;
      addTearDown(() => ModuoServices.debugDandanplayAccountAllowed = null);
      final recorder = _Recorder();
      final result = await _recording(
        recorder,
        () => DandanplayService.login('user', 'password'),
      );
      expect(result['success'], isFalse);
      expect(result['message'], contains('未配置弹幕服务'));
      expect(recorder.seen, isEmpty);
    });

    test('每日随机推荐不请求上游站点', () async {
      final recorder = _Recorder();
      await _recording(recorder, () async {
        await expectLater(
          RandomRecommendationService.instance.fetchDailyRecommendations(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
      });
      expect(recorder.seen, isEmpty);
    });

    test('启动时的连通性检测：联网识别（自己关了；默认开）和找番都关着时一个请求都不发，不探测上游网关，结果是「未检测」', () async {
      await MoRecognitionSettings.instance.load();
      expect(MoRecognitionSettings.instance.enabled, isFalse);
      final recorder = _Recorder();
      await _recording(
        recorder,
        () => ServerConnectivityService.instance.checkConnectivity(),
      );
      expect(recorder.upstream, isEmpty);
      expect(recorder.seen, isEmpty, reason: '收尾 · 启动联网检查：以前每次启动都请求 api.bgm.tv/v0/subjects/1');
      expect(ServerConnectivityService.instance.dandanplayAvailable, isNull);
      expect(ServerConnectivityService.instance.bangumiAvailable, isNull);
    });
  });

  group('更新检查', () {
    setUp(() {
      PackageInfo.setMockInitialValues(
        appName: 'Moduo',
        packageName: 'moduo',
        version: '0.1.0',
        buildNumber: '1',
        buildSignature: '',
      );
    });

    test('自动检查默认关闭，即使旧设置里存的是开', () async {
      SharedPreferences.setMockInitialValues({
        MoRecognitionSettings.enabledKey: false,
        'auto_check_updates_in_background': true,
        'auto_check_updates_on_about_page': true,
      });
      expect(await UpdateService.isAutoCheckEnabled(), isFalse);
    });

    test('检查更新不联网，也不会提示有新版本', () async {
      final recorder = _Recorder();
      final info = await _recording(recorder, UpdateService.checkForUpdates);
      expect(recorder.seen, isEmpty);
      expect(info.hasUpdate, isFalse);
      expect(info.currentVersion, '0.1.0');
    });
  });

  group('打开上游网关后恢复底座原来的行为', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        MoRecognitionSettings.enabledKey: false,
        ModuoServices.upstreamGatewayKey: true,
        // 预置自动判定缓存，避免测试真的发起网络探测。
        NetworkSettings.autoRegionKey: NetworkSettings.autoRegionOverseas,
        NetworkSettings.autoRegionAtKey: DateTime.now().millisecondsSinceEpoch,
      });
    });

    test('开关状态存在摩多自己的键里，并同步到界面', () async {
      SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
      await ModuoServices.setUpstreamGatewayEnabled(true);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('moduo_use_upstream_gateway'), isTrue);
      expect(ModuoServices.upstreamGatewayEnabled, isTrue);
      await ModuoServices.setUpstreamGatewayEnabled(false);
      expect(await ModuoServices.isUpstreamGatewayEnabled(), isFalse);
    });

    test('网关路由照旧给出上游地址', () async {
      expect(
        await NipaplayServerRouter.instance.effectiveServer(),
        NetworkSettings.hongKongServer,
      );
      expect(
        await NipaplayServerRouter.instance.officialSiteBase(),
        'https://nipaplay.aimes-soft.com',
      );
      expect(
        await RandomRecommendationService.instance.resolveEndpoint(),
        'https://nipaplay.aimes-soft.com/api/random-recommendations',
      );
    });

    test('请求出口照旧发往网关并附带登录凭据', () async {
      final sent = <http.BaseRequest>[];
      final client = DandanplayHttpClient(
        authorization: () => {'Authorization': 'Bearer token'},
        inner: MockClient((request) async {
          sent.add(request);
          return http.Response('{}', 200);
        }),
      );
      await client.get(
        Uri.parse('${NetworkSettings.hongKongServer}/api/v2/comment/1'),
      );
      expect(sent.single.url.host, 'nipaplay.aimes-soft.com');
      expect(sent.single.headers['Authorization'], 'Bearer token');
      client.close();
    });

    test('未登录时回到「需要登录弹弹play」的原有判断', () async {
      expect(await DandanplayService.canAccessCurrentServer(), isFalse);
      await expectLater(
        DandanplayService.ensureLoggedInForMatching(),
        throwsA(
          allOf(
            isA<DandanplayLoginRequired>(),
            isNot(isA<DandanplayServiceDisabled>()),
          ),
        ),
      );
    });
  });
}
