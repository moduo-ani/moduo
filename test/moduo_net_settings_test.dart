import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/theme/mo_tokens.dart';
import 'package:nipaplay/moduo/discover/sites/mo_release_site.dart';
import 'package:nipaplay/moduo/discover/mikan/mo_mikan_client.dart';
import 'package:nipaplay/moduo/discover/mo_discover.dart';
import 'package:nipaplay/moduo/library/mo_library_recognition.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/net/mo_net_probe.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:nipaplay/moduo/settings/mo_settings_network.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/moduo/subscribe/mo_feed_store.dart';
import 'package:nipaplay/moduo/subscribe/mo_feeds.dart';
import 'package:nipaplay/moduo/widgets/mo_controls.dart';
import 'package:nipaplay/utils/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 设置 → 网络的前三组。不联网：系统代理用假的注册表输出，
/// 测试连接用假的探测。
class _FakeFeeds extends MoFeeds {
  _FakeFeeds(this.views) : super(secrets: MoSecretStore.memory());
  List<MoFeedView> views;
  final origins = <String>[];

  @override
  bool get loaded => true;
  @override
  List<MoFeedView> get feeds => views;
  @override
  Future<void> load() async {}
  @override
  Future<Uri?> originOf(String id) async {
    origins.add(id);
    final f = views.firstWhere((v) => v.feed.id == id).feed;
    return Uri(scheme: 'https', host: f.host);
  }
}

class _FakeProbe extends MoNetProbe {
  _FakeProbe(MoNet net) : super(net: net);
  final calls = <String>[];
  MoProbeResult feedResult = const MoProbeResult(
      outcome: MoProbeOutcome.ok, host: 'rss.example.com', elapsed: Duration(milliseconds: 412), via: '127.0.0.1:7890');
  MoProbeResult apiResult = const MoProbeResult(outcome: MoProbeOutcome.ok, host: 'api.bgm.tv', elapsed: Duration(milliseconds: 380));
  MoProbeResult imageResult = const MoProbeResult(outcome: MoProbeOutcome.httpError, host: 'lain.bgm.tv', status: 404);

  @override
  Future<MoProbeResult> feed(Uri origin) async {
    calls.add('feed:${origin.host}');
    return feedResult;
  }

  @override
  Future<MoProbeResult> bangumiApi() async {
    calls.add('api');
    return apiResult;
  }

  @override
  Future<MoProbeResult> bangumiImage() async {
    calls.add('image');
    return imageResult;
  }

  MoProbeResult moduoResult = const MoProbeResult(outcome: MoProbeOutcome.unreachable, host: '127.0.0.1', tried: 2);

  @override
  Future<MoProbeResult> moduo() async {
    calls.add('moduo');
    return moduoResult;
  }

  MoProbeResult mikanResult = const MoProbeResult(outcome: MoProbeOutcome.ok, host: 'mikanani.me', elapsed: Duration(milliseconds: 520));

  @override
  Future<MoProbeResult> mikan(String host) async {
    calls.add('mikan:$host');
    return mikanResult;
  }
}

MoFeed _feed(String id, String label, String host) => MoFeed(
      id: id,
      label: label,
      host: host,
      secretKey: 'k-$id',
      createdAt: DateTime(2026, 11, 14),
      updatedAt: DateTime(2026, 11, 14),
    );

const _regManual = '''
HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    127.0.0.1:7890
''';

const _regPac = '''
HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings
    ProxyEnable    REG_DWORD    0x0
    AutoConfigURL    REG_SZ    http://192.168.1.1/proxy.pac
''';

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.darkTheme(),
    home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(24), child: child))),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoMikanSettings.debugHost = MoMikanSettings.defaultHost;
  });

  // 默认：没有摩多服务的地址，也不能填本机的 http（「摩多服务」不出现）。正式版带内置地址的另有一条。
  MoNet net(String reg, {MoModuoService? moduo}) => MoNet(
      secrets: MoSecretStore.memory(),
      readSystemRegistry: () async => reg,
      moduo: moduo ?? MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: false));

  testWidgets('直接打开这一页：找番开关照偏好里的显示（以前没读过就显示成关）', (tester) async {
    SharedPreferences.setMockInitialValues({'moduo_discover_network': true});
    MoDiscoverSettings.debugInstance = MoDiscoverSettings();
    addTearDown(() => MoDiscoverSettings.debugInstance = null);
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    expect(tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-net-discover'))).value, isTrue);
  });

  testWidgets('「摩多服务」一组：找番、识别番剧两个开关和资料来源；识别番剧搬过来以后存的值照旧', (tester) async {
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: true});
    final rec = MoRecognitionSettings();
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n), recognition: rec));
    expect(find.text('摩多服务'), findsWidgets);
    expect(find.text('浏览、每日放送和搜索，只发送筛选条件和搜索词'), findsOneWidget);
    expect(find.text('识别番剧'), findsOneWidget);
    expect(find.text('给本机文件认番，取海报和集名，只发送番名、季和集数'), findsOneWidget);
    expect(find.text('资料来源'), findsOneWidget);
    expect(find.text('找番和识别都从这里取'), findsOneWidget);
    expect(tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-net-recognition'))).value, isTrue, reason: '以前在媒体来源页开过的照旧开着');
    await tester.tap(find.byKey(const ValueKey('mo-net-recognition')));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(MoRecognitionSettings.enabledKey), isFalse);
    expect(prefs.getBool(MoRecognitionSettings.promptKey), isTrue, reason: '动过开关也算回答过，不再问');
  });

  testWidgets('识别番剧默认开：没存过的显示开；存过「关」的照旧关', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n), recognition: MoRecognitionSettings()));
    expect(tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-net-recognition'))).value, isTrue);
    SharedPreferences.setMockInitialValues({MoRecognitionSettings.enabledKey: false});
    final off = MoRecognitionSettings();
    await _pump(tester, MoNetSections(key: UniqueKey(), net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n), recognition: off));
    expect(off.loaded, isTrue);
    expect(tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-net-recognition'))).value, isFalse);
  });

  testWidgets('正式版带内置地址：没选过来源的显示「摩多服务」，Bangumi 官方照旧能选；服务地址留空用默认地址', (tester) async {
    final n = net('', moduo: MoModuoService(builtinApi: const ['https://api.example.com'], publicKeys: const {}));
    await n.load();
    expect(n.bgmSource, MoBgmSource.moduo);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    expect(tester.widget<MoSelect<MoBgmSource>>(find.byKey(const ValueKey('mo-net-source'))).value, MoBgmSource.moduo);
    expect(find.text('当前地址'), findsOneWidget);
    expect(find.text('留空时用默认地址'), findsOneWidget);
    expect(find.text('填写后可选「摩多服务」'), findsNothing);
    expect(find.byKey(const ValueKey('mo-net-adult')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bangumi 官方').last);
    await tester.pumpAndSettle();
    expect(n.bgmSource, MoBgmSource.official);
    expect(n.bangumiEndpoint.isOfficial, isTrue);
    expect((await SharedPreferences.getInstance()).getString(MoNet.bgmSourceKey), 'official');
    expect(find.text('当前地址'), findsNothing);
  });

  testWidgets('没有摩多服务的地址：来源里没有「摩多服务」，也没有成人向那一行', (tester) async {
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    expect(find.text('摩多服务'), findsOneWidget, reason: '只有组名，来源里没有这一项');
    expect(find.byKey(const ValueKey('mo-net-adult')), findsNothing);
    expect(find.text('找番'), findsOneWidget);
    expect(find.text('用于订阅源、种子文件和番剧资料，不影响 qBittorrent 和局域网来源'), findsNothing, reason: '页头那句在外面的页面里');
  });

  testWidgets('摩多服务（调试版）：当前地址、调试地址、成人向开关；找番开关的名字跟着换；别的来源时成人向禁用、显示成关、值留着', (tester) async {
    final moduo = MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: true);
    final n = net('', moduo: moduo);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    // 「服务地址」一直显示（正式版也能填本机的摩多服务，服务端刮削）；没填时「摩多服务」不能选。
    expect(find.text('服务地址'), findsOneWidget);
    expect(find.text('填写后可选「摩多服务」'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    expect(find.text('摩多服务'), findsOneWidget, reason: '只有组名，来源里没有这一项');
    await tester.tap(find.text('Bangumi 官方').last);
    await tester.pumpAndSettle();

    Finder input(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
    await tester.enterText(input('mo-net-moduo-address'), 'http://192.168.1.5:8080');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('需为 https 地址，或本机的 http 地址'), findsOneWidget);
    expect(moduo.override, '');
    await tester.enterText(input('mo-net-moduo-address'), 'http://127.0.0.1:18731');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(moduo.override, 'http://127.0.0.1:18731');
    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('摩多服务').last);
    await tester.pumpAndSettle();
    expect(n.bgmSource, MoBgmSource.moduo);
    expect(find.text('当前地址'), findsOneWidget);
    expect(find.text('连不上时自动切换'), findsOneWidget);
    expect(n.bangumiEndpoint.moduo, isTrue);
    expect(find.text('127.0.0.1'), findsOneWidget, reason: '当前地址写主机名');
    expect(find.text('找番'), findsOneWidget);

    moduo.markAllFailed();
    await tester.pumpAndSettle();
    expect(find.text('全部连不上'), findsOneWidget);

    expect(find.text('关闭时不出现在找番和搜索里，媒体库已有的不显示海报'), findsOneWidget);
    // 第一次打开问年龄：取消、Enter 都不算，开关留在关。
    await tester.tap(find.byKey(const ValueKey('mo-net-adult-switch')));
    await tester.pumpAndSettle();
    expect(find.text('显示成人向条目？'), findsOneWidget);
    expect(find.text('需年满 18 岁。开启后，找番、搜索和识别会包含成人向条目。'), findsOneWidget);
    // 焦点在「取消」上：Enter 按的是取消，不是确认。
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('显示成人向条目？'), findsNothing);
    expect(moduo.showAdult, isFalse);
    await tester.tap(find.byKey(const ValueKey('mo-net-adult-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mo-confirm-cancel')));
    await tester.pumpAndSettle();
    expect(moduo.showAdult, isFalse);
    expect(moduo.adultConfirmed, isFalse);
    await tester.tap(find.byKey(const ValueKey('mo-net-adult-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我已满 18 岁'));
    await tester.pumpAndSettle();
    expect(moduo.showAdult, isTrue);
    expect(moduo.adultConfirmed, isTrue);
    expect(n.showAdultNow, isTrue);
    // 确认过以后再关、再开都不再问。
    await tester.tap(find.byKey(const ValueKey('mo-net-adult-switch')));
    await tester.pumpAndSettle();
    expect(moduo.showAdult, isFalse);
    await tester.tap(find.byKey(const ValueKey('mo-net-adult-switch')));
    await tester.pumpAndSettle();
    expect(find.text('显示成人向条目？'), findsNothing);
    expect(moduo.showAdult, isTrue);

    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bangumi 官方').last);
    await tester.pumpAndSettle();
    expect(find.text('仅摩多服务支持'), findsOneWidget);
    expect(tester.widget<MoSwitch>(find.byKey(const ValueKey('mo-net-adult-switch'))).value, isFalse);
    expect(n.showAdultNow, isFalse);
    expect(moduo.showAdult, isTrue, reason: '存的值留着，切回摩多服务时恢复');
    expect(find.text('当前地址'), findsNothing);
    expect(find.text('找番'), findsOneWidget, reason: '找番开关的名字不再跟着来源换');
  });

  testWidgets('测试连接：来源是摩多服务时只有一行「摩多服务」；全部连不上写地址个数；连上写毫秒和主机名', (tester) async {
    // 设置是从偏好里读的（页面打开时 load）。
    SharedPreferences.setMockInitialValues({'moduo_bgm_source': 'moduo', 'moduo_service_override': 'http://127.0.0.1:18731'});
    final moduo = MoModuoService(builtinApi: const [], publicKeys: const {}, allowPlainLoopback: true);
    final n = net('', moduo: moduo);
    final probe = _FakeProbe(n);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: probe));
    expect(find.text('Bangumi 接口'), findsNothing);
    expect(find.text('Bangumi 图片'), findsNothing);
    expect(find.byKey(const ValueKey('mo-net-test-row-moduo')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mo-net-test-all')));
    await tester.pumpAndSettle();
    expect(probe.calls, containsAll(['moduo', 'mikan:mikanani.me']));
    expect(probe.calls, isNot(contains('api')));
    expect(find.text('全部连不上（2 个地址）'), findsOneWidget);
    probe.moduoResult = const MoProbeResult(outcome: MoProbeOutcome.ok, host: '127.0.0.1', elapsed: Duration(milliseconds: 180));
    await tester.tap(find.byKey(const ValueKey('mo-net-test-moduo')));
    await tester.pumpAndSettle();
    expect(find.text('正常 · 180 ms · 127.0.0.1'), findsOneWidget);
  });

  testWidgets('跟随系统代理：写出检测到的代理；没设时写直接连接；自动配置脚本时黄点', (tester) async {
    final n = net(_regManual);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    expect(find.text('跟随系统代理'), findsOneWidget);
    expect(find.text('系统代理：127.0.0.1:7890'), findsOneWidget);
    expect(find.text('摩多不提供代理'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-net-manual')), findsNothing);

    final none = net('');
    await _pump(tester, MoNetSections(key: const ValueKey('b'), net: none, feeds: _FakeFeeds([]), probe: _FakeProbe(none)));
    expect(find.text('系统未设代理，直接连接'), findsOneWidget);

    final pac = net(_regPac);
    await _pump(tester, MoNetSections(key: const ValueKey('c'), net: pac, feeds: _FakeFeeds([]), probe: _FakeProbe(pac)));
    expect(find.byKey(const ValueKey('mo-net-system-pac')), findsOneWidget);
    expect(find.text('系统使用自动配置脚本，不支持。请改用「手动填写」'), findsOneWidget);
  });

  testWidgets('手动填写：展开类型、主机、端口、用户名、密码；没填全时红字；填好即生效，密码进凭据存储', (tester) async {
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    await tester.tap(find.byKey(const ValueKey('mo-net-mode-manual')));
    await tester.pumpAndSettle();
    expect(n.mode, MoProxyMode.manual);
    expect(find.byKey(const ValueKey('mo-net-manual')), findsOneWidget);
    expect(find.text('主机和端口都要填'), findsOneWidget);

    Finder input(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
    await tester.enterText(input('mo-net-host'), '127.0.0.1');
    await tester.enterText(input('mo-net-port'), '7891');
    await tester.enterText(input('mo-net-user'), 'u');
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('mo-net-password')), matching: find.byType(EditableText)), 'pw-123');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('主机和端口都要填'), findsNothing);
    expect(n.host, '127.0.0.1');
    // 端口填了但不是数字：另写一句。
    await tester.enterText(input('mo-net-port'), '78a');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('端口要填 1 到 65535 的数字'), findsOneWidget);
    await tester.enterText(input('mo-net-port'), '7891');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(n.port, 7891);
    expect(n.username, 'u');
    expect(await n.secrets.read(MoNet.passwordSecret), 'pw-123');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().map((k) => '${prefs.get(k)}').join('|'), isNot(contains('pw-123')));

    await tester.tap(find.byKey(const ValueKey('mo-net-mode-none')));
    await tester.pumpAndSettle();
    expect(n.mode, MoProxyMode.none);
    expect(find.byKey(const ValueKey('mo-net-manual')), findsNothing);
  });

  testWidgets('番剧资料来源（正式版）：只有官方和自定义两项；自定义时展开两个地址，http 的红字、仍用官方', (tester) async {
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    expect(find.byKey(const ValueKey('mo-net-custom')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mo-net-source')));
    await tester.pumpAndSettle();
    expect(find.text('Bangumi 官方'), findsWidgets);
    expect(find.text('自定义地址'), findsOneWidget);
    await tester.tap(find.text('自定义地址'));
    await tester.pumpAndSettle();
    expect(n.bgmSource, MoBgmSource.custom);
    expect(find.byKey(const ValueKey('mo-net-custom')), findsOneWidget);
    expect(find.text('仅支持 https'), findsOneWidget);

    Finder input(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
    await tester.enterText(input('mo-net-api'), 'http://bgm-api.example.net');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('要 https 开头的地址'), findsOneWidget);
    expect(n.bangumiEndpoint.isOfficial, isTrue);

    await tester.enterText(input('mo-net-api'), 'https://bgm-api.example.net');
    await tester.enterText(input('mo-net-image'), 'https://bgm-img.example.net');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('要 https 开头的地址'), findsNothing);
    expect(n.bangumiEndpoint.api.host, 'bgm-api.example.net');
    expect(n.bangumiEndpoint.image!.host, 'bgm-img.example.net');
  });

  testWidgets('测试连接：没点不发；点了写结果（毫秒、主机、走的代理、对方回错误）；结果不存', (tester) async {
    final n = net('');
    final probe = _FakeProbe(n);
    final feeds = _FakeFeeds([
      MoFeedView(feed: _feed('a', '晨星字幕组的发布', 'rss.example.com')),
      MoFeedView(feed: _feed('b', '', 'feed.example.org')),
    ]);
    await _pump(tester, MoNetSections(net: n, feeds: feeds, probe: probe));
    expect(probe.calls, isEmpty);
    // 版本来源三个站各一行。
    expect(find.text('未测试'), findsNWidgets(6));

    await tester.tap(find.byKey(const ValueKey('mo-net-test-feed')));
    await tester.pumpAndSettle();
    expect(probe.calls, ['feed:rss.example.com']);
    expect(find.text('正常 · 412 ms · rss.example.com · 经代理 127.0.0.1:7890'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mo-net-test-all')));
    await tester.pumpAndSettle();
    expect(probe.calls, containsAll(['api', 'image', 'mikan:mikanani.me']));
    expect(find.text('正常 · 380 ms'), findsOneWidget);
    expect(find.text('返回错误（404）'), findsOneWidget);

    // 连不上：红字写原因；订阅源的接一句别的域名。
    probe.feedResult = const MoProbeResult(outcome: MoProbeOutcome.unreachable, host: 'rss.example.com', reason: '等了 20 秒没有回应');
    await tester.tap(find.byKey(const ValueKey('mo-net-test-feed')));
    await tester.pumpAndSettle();
    expect(find.text('连不上 rss.example.com：等了 20 秒没有回应，可能需要代理'), findsOneWidget);
    expect(find.text(MoNetText.otherDomain), findsOneWidget);

    // 走着代理还连不上、代理自己连不上：分开写。
    probe.apiResult = const MoProbeResult(
        outcome: MoProbeOutcome.unreachable, host: 'api.bgm.tv', reason: '代理连不上它', via: '127.0.0.1:7890');
    probe.imageResult = const MoProbeResult(
        outcome: MoProbeOutcome.proxyDown, host: 'lain.bgm.tv', reason: '对方拒绝了连接', via: '127.0.0.1:7890');
    await tester.tap(find.byKey(const ValueKey('mo-net-test-all')));
    await tester.pumpAndSettle();
    expect(find.text('连不上 api.bgm.tv：代理连不上它（经代理 127.0.0.1:7890）'), findsOneWidget);
    expect(find.text('连不上代理 127.0.0.1:7890'), findsOneWidget);

    // 换一个订阅源：结果清掉。
    await tester.tap(find.byKey(const ValueKey('mo-net-test-feed-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('feed.example.org').last);
    await tester.pumpAndSettle();
    expect(find.text('未测试'), findsOneWidget);

    // 重新打开：都是「还没有测过」。
    await _pump(tester, MoNetSections(key: const ValueKey('again'), net: n, feeds: feeds, probe: probe));
    // 版本来源三个站各一行。
    expect(find.text('未测试'), findsNWidgets(6));
  });

  testWidgets('没有订阅源：那一行写「还没有订阅源」，不放「测试」', (tester) async {
    final n = net('');
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: _FakeProbe(n)));
    expect(find.text('还没有订阅源'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-net-test-feed')), findsNothing);
    expect(find.widgetWithText(MoButton, '测试'), findsNWidgets(5));
  });

  testWidgets('蜜柑计划地址：默认 mikanani.me；选 mikanime.tv 即生效；自定义只收 https，认不出时红字、照旧用原来的；测试连接测现在的地址', (tester) async {
    final n = net('');
    final probe = _FakeProbe(n);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: probe));
    // 「蜜柑计划地址」并进「版本来源」，蜜柑计划一行。
    expect(find.byKey(const ValueKey('mo-net-source-mikan')), findsOneWidget);
    expect(find.text('番剧页的版本和订阅从打开的站取，关掉的站不再请求'), findsOneWidget);
    expect(find.text('mikanani.me（默认）'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-net-mikan-custom')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mo-net-mikan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mikanime.tv').last);
    await tester.pumpAndSettle();
    expect(MoMikanSettings.host, 'mikanime.tv');
    expect((await SharedPreferences.getInstance()).getString(MoMikanSettings.hostKey), 'mikanime.tv');
    await tester.tap(find.byKey(const ValueKey('mo-net-test-mikan')));
    await tester.pumpAndSettle();
    expect(probe.calls.last, 'mikan:mikanime.tv');
    expect(find.text('正常 · 520 ms'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mo-net-mikan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mo-net-mikan-custom')), findsOneWidget);
    expect(find.text('仅支持 https'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('mo-net-mikan-host')), 'http://mikan.example.net');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('要 https 开头的地址'), findsOneWidget);
    expect(MoMikanSettings.host, 'mikanime.tv', reason: '认不出时照旧用原来的');
    await tester.enterText(find.byKey(const ValueKey('mo-net-mikan-host')), 'https://mikan.example.net/');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('要 https 开头的地址'), findsNothing);
    expect(MoMikanSettings.host, 'mikan.example.net');

    // 换回默认：偏好里删掉这一项。
    await tester.tap(find.byKey(const ValueKey('mo-net-mikan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mikanani.me（默认）').last);
    await tester.pumpAndSettle();
    expect(MoMikanSettings.host, 'mikanani.me');
    expect((await SharedPreferences.getInstance()).getString(MoMikanSettings.hostKey), isNull);
    expect(find.byKey(const ValueKey('mo-net-mikan-custom')), findsNothing);
  });

  testWidgets('版本来源：三个站各一行，地址下拉加开关，默认都开；关掉的站下拉灰掉、测试连接不列；动漫花园的地址能自定义', (tester) async {
    final n = net('');
    final probe = _FakeProbe(n);
    await _pump(tester, MoNetSections(net: n, feeds: _FakeFeeds([]), probe: probe));
    expect(find.text('版本来源'), findsOneWidget);
    for (final k in ['mikan', 'dmhy', 'acgrip']) {
      expect(find.byKey(ValueKey('mo-net-source-$k')), findsOneWidget);
      expect(tester.widget<MoSwitch>(find.byKey(ValueKey('mo-net-source-on-$k'))).value, isTrue);
    }
    expect(find.text('share.dmhy.org（默认）'), findsOneWidget);
    expect(find.text('acg.rip（默认）'), findsOneWidget);
    expect(find.byKey(const ValueKey('mo-net-test-dmhy')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mo-net-source-on-dmhy')));
    await tester.pumpAndSettle();
    expect(MoReleaseSiteSettings.enabled(MoReleaseSite.dmhy), isFalse);
    expect((await SharedPreferences.getInstance()).getBool(MoReleaseSiteSettings.enabledKey(MoReleaseSite.dmhy)), isFalse);
    expect(find.byKey(const ValueKey('mo-net-test-dmhy')), findsNothing);
    final op = tester.widget<Opacity>(find.ancestor(of: find.byKey(const ValueKey('mo-net-site-dmhy')), matching: find.byType(Opacity)).first);
    expect(op.opacity, MoOpacity.disabled);
    await tester.tap(find.byKey(const ValueKey('mo-net-source-on-dmhy')));
    await tester.pumpAndSettle();
    expect(MoReleaseSiteSettings.enabled(MoReleaseSite.dmhy), isTrue);

    await tester.tap(find.byKey(const ValueKey('mo-net-site-dmhy')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mo-net-site-host-dmhy')), 'https://dmhy.mirror.example.net/');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'dmhy.mirror.example.net');
    await tester.tap(find.byKey(const ValueKey('mo-net-site-dmhy')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('share.dmhy.org（默认）').last);
    await tester.pumpAndSettle();
    expect(MoReleaseSiteSettings.hostOf(MoReleaseSite.dmhy), 'share.dmhy.org');
  });

  test('蜜柑计划地址的写法：主机名或 https 地址都行；http、带端口、带路径、乱写的不认', () {
    expect(MoMikanSettings.parse('mikanime.tv'), 'mikanime.tv');
    expect(MoMikanSettings.parse(' https://Mikan.Example.net/ '), 'mikan.example.net');
    expect(MoMikanSettings.parse('http://mikan.example.net'), isNull);
    expect(MoMikanSettings.parse('https://mikan.example.net:8443'), isNull);
    expect(MoMikanSettings.parse('https://mikan.example.net/RSS'), isNull);
    expect(MoMikanSettings.parse('mikan.example.net/x'), isNull);
    expect(MoMikanSettings.parse('localhost'), isNull);
    expect(MoMikanSettings.parse(''), isNull);
  });
}
