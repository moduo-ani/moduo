import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/moduo_services.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart';
import 'package:nipaplay/services/dandanplay_service.dart';
import 'package:nipaplay/services/random_recommendation_service.dart';
import 'package:nipaplay/services/server_connectivity_service.dart';
import 'package:nipaplay/services/update_service.dart';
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
}

Future<T> _recording<T>(_Recorder recorder, Future<T> Function() body) {
  return http.runWithClient(body, recorder.client);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
  });

  group('底座请求的去向', () {
    test('弹弹play 的接口主机', () {
      for (final url in [
        'https://api.dandanplay.net/api/v2/comment/1',
        'https://dandanplay.net/',
      ]) {
        expect(ModuoServices.isDandanplayApiUri(Uri.parse(url)), isTrue,
            reason: url);
      }
      for (final url in [
        'https://api.bgm.tv/v0/subjects/1',
        'https://api.aniskip.com/v2/skip-times/1/1',
        'https://third-party.example/dandanplay/api/v2/match',
      ]) {
        expect(ModuoServices.isDandanplayApiUri(Uri.parse(url)), isFalse,
            reason: url);
      }
    });

    test('上游仓库（含 GitHub 加速代理转发）和弹弹play 接口都不允许', () {
      for (final url in [
        'https://api.github.com/repos/AimesSoft/NipaPlay-Reload/releases/latest',
        'https://raw.githubusercontent.com/AimesSoft/Nipaplay-plugins/refs/heads/main/plugins.json',
        'https://gh-proxy.com/https://raw.githubusercontent.com/AimesSoft/Nipaplay-plugins/refs/heads/main/plugins.json',
        'https://api.dandanplay.net/api/v2/match',
      ]) {
        expect(ModuoServices.allowsRequestTo(Uri.parse(url)), isFalse,
            reason: url);
      }
      expect(ModuoServices.allowsRequestTo(Uri.parse('https://api.bgm.tv/v0/subjects/1')), isTrue);
    });
  });

  group('底座的弹弹play 客户端不联网', () {
    test('更新检查和插件市场固定关闭', () {
      expect(ModuoServices.updateCheckEnabled, isFalse);
      expect(ModuoServices.pluginMarketEnabled, isFalse);
    });

    test('弹弹play 请求出口：发往弹弹play 接口的请求不会发出', () async {
      final sent = <Uri>[];
      final client = DandanplayHttpClient(
        authorization: () => {'Authorization': 'Bearer token'},
        inner: MockClient((request) async {
          sent.add(request.url);
          return http.Response('{}', 200);
        }),
      );
      for (final url in [
        'https://api.dandanplay.net/api/v2/search/anime',
        'https://api.dandanplay.net/api/v2/comment/1',
        // 经本机 Web 中转的弹弹play 地址同样拦截。
        'http://127.0.0.1:1280/api/web_proxy?url='
            '${Uri.encodeComponent('https://api.dandanplay.net/api/v2/bangumi/1')}',
      ]) {
        await expectLater(
          client.get(Uri.parse(url)),
          throwsA(isA<DandanplayServiceDisabled>()),
          reason: url,
        );
      }
      expect(sent, isEmpty);

      // 第三方服务不受影响，也拿不到弹弹play 账号的令牌。
      await client.get(Uri.parse('https://api.bgm.tv/v0/subjects/1'),
          headers: {'Authorization': 'Bearer token'});
      expect(sent.single.host, 'api.bgm.tv');
      client.close();
    });

    test('取不到服务器地址，也不发任何请求', () async {
      final recorder = _Recorder();
      await _recording(recorder, () async {
        await expectLater(
          DandanplayService.getApiBaseUrl(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
        await expectLater(
          DandanplayService.getAccountApiBaseUrl(),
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

    test('其他平台（允许账号时）：登录返回「未配置弹幕服务」，不联网', () async {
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

    test('每日随机推荐不联网', () async {
      final recorder = _Recorder();
      await _recording(recorder, () async {
        await expectLater(
          RandomRecommendationService.instance.fetchDailyRecommendations(),
          throwsA(isA<DandanplayServiceDisabled>()),
        );
      });
      expect(recorder.seen, isEmpty);
    });

    test('启动时的连通性检测：联网识别和找番都自己关了时一个请求都不发，结果是「未检测」', () async {
      SharedPreferences.setMockInitialValues(
          {MoRecognitionSettings.enabledKey: false, MoDiscoverSettings.enabledKey: false, MoDiscoverSettings.defaultOnKey: true});
      await MoRecognitionSettings.instance.load();
      await MoDiscoverSettings.instance.load();
      expect(MoRecognitionSettings.instance.enabled, isFalse);
      expect(MoDiscoverSettings.instance.enabled, isFalse);
      final recorder = _Recorder();
      await _recording(
        recorder,
        () => ServerConnectivityService.instance.checkConnectivity(),
      );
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
}
