import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/download/mo_qbit_prefs.dart';
import 'package:nipaplay/moduo/net/mo_moduo_service.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 下载器的设置由摩多记一份。单位和写法照自带的 5.3.0 nox 实测：
/// 限速是字节/秒，`proxy_type` 是区分大小写的字符串。
class _Client extends MoQbitClient {
  _Client({this.fail = false}) : super(baseUrl: Uri.parse('http://127.0.0.1:1'), username: 'u', password: () async => 'p');
  final bool fail;
  final List<Map<String, Object?>> sent = [];

  @override
  Future<void> setPreferences(Map<String, Object?> values) async {
    if (fail) throw const MoQbitException(MoQbitErrorKind.unreachable, 'down');
    sent.add(values);
  }

  @override
  Future<Map<String, Object?>> preferences() async => {
        'dl_limit': 512000,
        'up_limit': 0,
        'alt_dl_limit': 10240,
        'listen_port': 51413,
        'dht': false,
        'current_interface_address': '127.0.0.1',
        'proxy_type': 'SOCKS5',
      };
}

/// 「限速时」是接口默认值的下载器。
class _Client10 extends _Client {
  @override
  Future<Map<String, Object?>> preferences() async => {'alt_dl_limit': 10240, 'alt_up_limit': 10240, 'listen_port': 51413};
}

void main() {
  late MoSecretStore secrets;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secrets = MoSecretStore.memory();
  });

  MoQbitPrefs prefs({bool test = false, MoNet? net}) => MoQbitPrefs(secrets: secrets, testProfile: () => test, net: net);

  test('默认值：平时不限，限速时下载 2048、上传 1024 KB/s；连接数 500 / 100 / 20 / 4；DHT、PeX、本地发现、UPnP 开', () async {
    final p = prefs();
    await p.load();
    expect(p.recorded, isFalse);
    expect(p.number('dl_limit'), 0);
    expect(p.number('alt_dl_limit'), 2048);
    expect(p.number('alt_up_limit'), 1024);
    expect([p.number('max_connec'), p.number('max_connec_per_torrent'), p.number('max_uploads'), p.number('max_uploads_per_torrent')],
        [500, 100, 20, 4]);
    expect([p.flag('dht'), p.flag('pex'), p.flag('lsd'), p.flag('upnp')], everyElement(isTrue));
    expect(p.proxyMode, MoQbitProxyMode.none);
    for (var i = 0; i < 50; i++) {
      expect(p.randomListenPort(), inInclusiveRange(49152, 65535));
    }
  });

  test('送出去的写法：限速乘 1024（0 是不限），代理固定 proxy_bittorrent / proxy_hostname_lookup 开', () async {
    final p = prefs();
    await p.recordFresh(savePath: r'D:\M\downloads', listenPort: 50000);
    final api = p.toApi({'dl_limit': 300, 'up_limit': 0, 'moduo_proxy_mode': 'none'});
    expect(api['dl_limit'], 300 * 1024);
    expect(api['up_limit'], 0);
    expect(api['proxy_type'], 'None');
    expect(api['proxy_bittorrent'], isTrue);
    expect(api['proxy_hostname_lookup'], isTrue);
    expect(api.keys.where((k) => k.startsWith('moduo_')), isEmpty);
  });

  test('送保存位置时一并送「改默认保存路径时自动管理的任务不搬」；不送保存位置时不带', () async {
    final p = MoQbitPrefs(secrets: MoSecretStore.memory(), testProfile: () => false);
    final api = p.toApi({'save_path': r'D:\Moduo\Anime'});
    expect(api['save_path'], r'D:\Moduo\Anime');
    expect(api['save_path_changed_tmm_enabled'], isFalse);
    expect(p.toApi({'dl_limit': 300}).containsKey('save_path_changed_tmm_enabled'), isFalse);
    expect(p.toApi({'save_path': ''}).containsKey('save_path_changed_tmm_enabled'), isFalse, reason: '空的保存位置不送');
  });

  test('单独填写的代理：填完才走；SOCKS4 没有用户名和密码；HTTP / SOCKS5 带认证', () async {
    final p = prefs();
    await p.load();
    await p.set({'moduo_proxy_mode': 'custom', 'moduo_proxy_kind': 'SOCKS5', 'moduo_proxy_host': '127.0.0.1'});
    expect(p.customProxyReady, isFalse);
    expect(p.toApi({'moduo_proxy_mode': 'custom'})['proxy_type'], 'None');
    await p.set({'moduo_proxy_port': 1080, 'moduo_proxy_user': 'me'}, proxyPassword: 'secret');
    var api = p.toApi({'moduo_proxy_mode': 'custom'});
    expect(api['proxy_type'], 'SOCKS5');
    expect(api['proxy_ip'], '127.0.0.1');
    expect(api['proxy_port'], 1080);
    expect(api['proxy_auth_enabled'], isTrue);
    expect(api['proxy_username'], 'me');
    expect(api['proxy_password'], 'secret');
    expect(await secrets.read(MoQbitPrefs.proxyPasswordSecret), 'secret');
    // 密码不进摩多记的那一份设置。
    expect((await SharedPreferences.getInstance()).getString(MoQbitPrefs.storeKey), isNot(contains('secret')));
    await p.set({'moduo_proxy_kind': 'SOCKS4'});
    api = p.toApi({'moduo_proxy_mode': 'custom'});
    expect(api['proxy_type'], 'SOCKS4');
    expect(api['proxy_auth_enabled'], isFalse);
    expect(api['proxy_password'], '');
    // 「和其他下载者的连接也走代理」只在真的走代理时送 true。
    await p.set({'proxy_peer_connections': true, 'moduo_proxy_mode': 'none'});
    expect(p.toApi({'moduo_proxy_mode': 'none'})['proxy_peer_connections'], isFalse);
  });

  test('和摩多用同一个：写摩多正在用的代理；摩多不用代理时不走', () async {
    final net = MoNet(secrets: MoSecretStore.memory(), readSystemRegistry: () async => '',
        moduo: MoModuoService(builtinApi: const [], publicKeys: const {}));
    await net.saveProxy(mode: MoProxyMode.manual, kind: MoProxyKind.socks5, host: '127.0.0.1', port: 7890);
    final p = prefs(net: net);
    await p.load();
    await p.set({'moduo_proxy_mode': 'moduo'});
    var api = p.toApi({'moduo_proxy_mode': 'moduo'});
    expect(api['proxy_type'], 'SOCKS5');
    expect(api['proxy_port'], 7890);
    await net.saveProxy(mode: MoProxyMode.none);
    api = p.toApi({'moduo_proxy_mode': 'moduo'});
    expect(api['proxy_type'], 'None');
  });

  test('下载器在运行：送成功才算；送不过去时退回原值；没在运行时记下等启动后送', () async {
    final p = prefs();
    await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
    final ok = _Client();
    expect(await p.set({'dl_limit': 100}, client: ok), MoQbitPrefResult.applied);
    expect(ok.sent.single, {'dl_limit': 102400});
    expect(p.number('dl_limit'), 100);
    expect(await p.set({'dl_limit': 200}, client: _Client(fail: true)), MoQbitPrefResult.failed);
    expect(p.number('dl_limit'), 100);
    expect(await p.set({'dl_limit': 300}), MoQbitPrefResult.pending);
    final again = prefs();
    await again.load();
    expect(again.number('dl_limit'), 300);
    final push = _Client();
    expect(await again.pushAll(push), isTrue);
    expect(push.sent.single['dl_limit'], 300 * 1024);
    expect(push.sent.single['listen_port'], 50000);
  });

  test('从旧版本升上来：「限速时」是接口默认的 10 / 10 时换成 2048 / 1024，并把这两项送过去', () async {
    final p = prefs();
    final c = _Client10();
    await p.syncOnConnect(c);
    expect(p.number('alt_dl_limit'), 2048);
    expect(p.number('alt_up_limit'), 1024);
    expect(c.sent.single, {'alt_dl_limit': 2048 * 1024, 'alt_up_limit': 1024 * 1024, 'incomplete_files_ext': true});
    // 用户自己改过的（不是 10 / 10）照读，不换。
    final q = prefs();
    expect(await q.adopt({'alt_dl_limit': 51200, 'alt_up_limit': 10240}), isFalse);
    expect(q.number('alt_dl_limit'), 50);
    expect(q.number('alt_up_limit'), 10);
  });

  test('从旧版本升上来：第一次连上读下载器的值（字节换回 KB/s），不往回送（只送摩多的「.!qB」预设）；之后整份送', () async {
    final p = prefs();
    final c = _Client();
    await p.syncOnConnect(c);
    expect(c.sent.single, {'incomplete_files_ext': true}, reason: '没下完的文件加 .!qB 是摩多的预设');
    expect(p.flag('incomplete_files_ext'), isTrue, reason: '不照下载器原来的');
    expect(p.recorded, isTrue);
    expect(p.number('dl_limit'), 500);
    expect(p.number('alt_dl_limit'), 10);
    expect(p.number('listen_port'), 51413);
    expect(p.flag('dht'), isFalse);
    // 代理不从下载器读（摩多这边先当不用代理）。
    expect(p.proxyMode, MoQbitProxyMode.none);
    await p.syncOnConnect(c);
    expect(c.sent, hasLength(2));
    expect(c.sent.last['incomplete_files_ext'], isTrue, reason: '整份送时也带');
  });

  test('新装的默认就打开「没下完的文件加 .!qB」', () async {
    final p = prefs();
    await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
    expect(p.flag('incomplete_files_ext'), isTrue);
    expect(p.toApi({'incomplete_files_ext': true})['incomplete_files_ext'], isTrue);
  });

  test('测试配置：送出去时 DHT / PeX / 本地发现 / UPnP 固定关、只绑 127.0.0.1；读回来的这几项不记', () async {
    final p = prefs(test: true);
    await p.recordFresh(savePath: 'D:/x', listenPort: 50000);
    final api = p.toApi({'dht': true, 'pex': true, 'lsd': true, 'upnp': true, 'current_interface_address': '', 'dl_limit': 1});
    expect([api['dht'], api['pex'], api['lsd'], api['upnp']], everyElement(isFalse));
    expect(api['current_interface_address'], '127.0.0.1');
    expect(api['dl_limit'], 1024);
    final q = prefs(test: true);
    await q.adopt({'dht': false, 'current_interface_address': '127.0.0.1', 'max_connec': 300});
    expect(q.flag('dht'), isTrue);
    expect(q.text('current_interface_address'), '');
    expect(q.number('max_connec'), 300);
  });
}
