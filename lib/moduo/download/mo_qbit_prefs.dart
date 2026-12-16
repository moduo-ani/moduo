import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/download/mo_qbit_client.dart';
import 'package:nipaplay/moduo/net/mo_net.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:nipaplay/moduo/platform/mo_secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 下载器的代理怎么走。
enum MoQbitProxyMode {
  /// 不用代理（默认）。
  none,

  /// 和摩多用同一个：设置 → 网络里摩多正在用的那个。
  moduo,

  /// 单独填写。
  custom,
}

/// 单独填写时的代理类型。WebAPI 里 `proxy_type` 是区分大小写的字符串（实测 5.3.0：写数字或小写都会变成 `None`）。
enum MoQbitProxyKind {
  http('HTTP'),
  socks5('SOCKS5'),
  socks4('SOCKS4');

  const MoQbitProxyKind(this.api);
  final String api;
}

/// 改设置的结果。
enum MoQbitPrefResult {
  /// 下载器在运行，送过去了。
  applied,

  /// 下载器没在运行：记在摩多里，下次启动时一起送。
  pending,

  /// 下载器在运行，但送不过去：值退回原来的。
  failed,
}

/// 下载器（自带的 qbittorrent-nox）的设置：摩多自己记一份，连上后送给下载器。
///
/// - 值用界面上的单位记（限速是 KB/s，0 是不限；连接数 -1 是不限），送出去时换成 WebAPI 的写法：
///   **限速在 `app/preferences` 里是字节/秒**（文档写 KiB/s，实测 5.3.0 读回的是字节，而且按 1024 取整），
///   所以乘 1024。
/// - 下载器在运行时改了马上送，送成功才算改了；送不过去时退回原值（调用方出「没有改成」）。
/// - 没在运行时照常记，下次连上时整份送一遍（[pushAll]）。
/// - 从旧版本升上来、还没记过值：第一次连上先从下载器读一遍当初值（[adopt]）。
/// - 测试配置（`MODUO_PROFILE`）下送出去时固定只绑本机、关 DHT / PeX / LSD / UPnP，不产生真实流量。
class MoQbitPrefs extends ChangeNotifier {
  MoQbitPrefs({MoSecretStore? secrets, bool Function()? testProfile, MoNet? net, Random? random})
      : _secrets = secrets,
        _testProfile = testProfile ?? (() => !MoProfile.isDefault),
        _net = net,
        _random = random ?? Random();

  static MoQbitPrefs? _instance;
  static MoQbitPrefs get instance => _instance ??= MoQbitPrefs();
  @visibleForTesting
  static set debugInstance(MoQbitPrefs? v) => _instance = v;

  final MoSecretStore? _secrets;
  final bool Function() _testProfile;
  final MoNet? _net;
  final Random _random;

  MoSecretStore get secrets => _secrets ?? MoSecretStore.instance;
  MoNet get net => _net ?? MoNet.instance;
  bool get isTestProfile => _testProfile();

  static const storeKey = 'moduo_qbit_prefs';
  static const proxyPasswordSecret = 'qbittorrent.proxy.password';

  /// 第一次写进配置的值。监听端口另由 [randomListenPort] 挑。
  static const defaults = <String, Object?>{
    'save_path': '',
    'temp_path_enabled': false,
    'temp_path': '',
    // 没下完的文件加「.!qB」后缀：媒体库扫描只收视频，没下完的自然不进库；下完时下载器去掉后缀，
    // 监视收到改名正好入库。打开时下载器会把已有任务里没下完的文件也改名（下载照常），下完的、做种的不动。
    'incomplete_files_ext': true,
    'dl_limit': 0,
    'up_limit': 0,
    // 接口自己的默认是两项都 10 KB/s，上传 10 KB/s 等于不做种，不用它。
    'alt_dl_limit': 2048,
    'alt_up_limit': 1024,
    'scheduler_enabled': false,
    'schedule_from_hour': 1,
    'schedule_from_min': 0,
    'schedule_to_hour': 7,
    'schedule_to_min': 0,
    'scheduler_days': 0,
    'listen_port': 0,
    'upnp': true,
    'max_connec': 500,
    'max_connec_per_torrent': 100,
    'max_uploads': 20,
    'max_uploads_per_torrent': 4,
    'dht': true,
    'pex': true,
    'lsd': true,
    'bittorrent_protocol': 0,
    'encryption': 0,
    'anonymous_mode': false,
    'current_network_interface': '',
    'current_interface_name': '',
    'current_interface_address': '',
    // 摩多自己的键（不送给下载器）：代理方式和单独填写的几项。
    'moduo_proxy_mode': 'none',
    'moduo_proxy_kind': 'SOCKS5',
    'moduo_proxy_host': '',
    'moduo_proxy_port': 0,
    'moduo_proxy_user': '',
    'proxy_peer_connections': false,
  };

  /// 摩多自己的键，送出去前换成 `proxy_*`。
  static bool _local(String key) => key.startsWith('moduo_');

  /// 限速的四个键：界面 KB/s，接口字节/秒。
  static const limitKeys = {'dl_limit', 'up_limit', 'alt_dl_limit', 'alt_up_limit'};

  Map<String, Object?> _values = Map.of(defaults);
  String _proxyPassword = '';
  bool _recorded = false;
  bool _loaded = false;

  /// 摩多已经记过一份（新装的写 ini 时就记上；从旧版本升上来的第一次连上时从下载器读）。
  bool get recorded => _recorded;
  bool get loaded => _loaded;

  Object? operator [](String key) => _values[key];
  bool flag(String key) => _values[key] == true;
  int number(String key) => (_values[key] as num?)?.toInt() ?? 0;
  String text(String key) => (_values[key] as String?) ?? '';

  MoQbitProxyMode get proxyMode =>
      MoQbitProxyMode.values.firstWhere((m) => m.name == text('moduo_proxy_mode'), orElse: () => MoQbitProxyMode.none);
  MoQbitProxyKind get proxyKind =>
      MoQbitProxyKind.values.firstWhere((k) => k.api == text('moduo_proxy_kind'), orElse: () => MoQbitProxyKind.socks5);
  String get proxyPassword => _proxyPassword;
  bool get hasProxyPassword => _proxyPassword.isNotEmpty;

  /// 单独填写的代理填完了没有（主机和端口都填了才开始走代理）。
  bool get customProxyReady => text('moduo_proxy_host').trim().isNotEmpty && number('moduo_proxy_port') > 0;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<void> load() async {
    final p = await _prefs;
    final raw = p.getString(storeKey);
    _recorded = raw != null;
    _values = Map.of(defaults);
    if (raw != null) {
      try {
        final m = jsonDecode(raw);
        if (m is Map) {
          for (final e in m.entries) {
            if (defaults.containsKey(e.key)) _values[e.key as String] = e.value;
          }
        }
      } catch (_) {}
    }
    try {
      _proxyPassword = await secrets.read(proxyPasswordSecret) ?? '';
    } catch (_) {
      _proxyPassword = '';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await _prefs;
    await p.setString(storeKey, jsonEncode(_values));
    _recorded = true;
  }

  /// 监听端口：49152 到 65535 之间随机挑（不用接口默认的 6881）。
  int randomListenPort() => 49152 + _random.nextInt(65535 - 49152 + 1);

  /// 新装的：写 ini 的时候把默认值记成一份（[savePath] 是写进 ini 的默认保存位置）。
  Future<void> recordFresh({required String savePath, required int listenPort}) async {
    if (!_loaded) await load();
    _values = Map.of(defaults)
      ..['save_path'] = savePath
      ..['listen_port'] = listenPort;
    await _save();
    notifyListeners();
  }

  /// 从旧版本升上来、还没记过：拿下载器现在的设置当初值（[current] 是 `app/preferences` 的结果）。
  /// 不读的：测试配置下被固定的那几项（它们读回来是测试用的值），和代理（下载器里原来的代理照旧，
  /// 摩多这边先当「不用代理」，用户改了才送）。
  ///
  /// 「限速时」读到接口自己的默认值（两项都 10 KB/s）时换成摩多的默认 2048 / 1024：上传 10 KB/s 等于不做种。
  /// 换了时返回 true，调用方把这两项送过去。
  Future<bool> adopt(Map<String, Object?> current) async {
    if (!_loaded) await load();
    for (final k in defaults.keys) {
      if (_local(k) || k == 'proxy_peer_connections') continue;
      if (isTestProfile && _testFixed.containsKey(k)) continue;
      // 摩多的预设，不照下载器原来的（连上时送过去，见 [syncOnConnect]）。
      if (k == 'incomplete_files_ext') continue;
      final v = current[k];
      if (v == null) continue;
      if (limitKeys.contains(k) && v is num) {
        _values[k] = v.toInt() <= 0 ? 0 : (v.toInt() / 1024).round();
      } else {
        _values[k] = v;
      }
    }
    final replaced = number('alt_dl_limit') == apiDefaultAltLimit && number('alt_up_limit') == apiDefaultAltLimit;
    if (replaced) {
      _values['alt_dl_limit'] = defaults['alt_dl_limit'];
      _values['alt_up_limit'] = defaults['alt_up_limit'];
    }
    await _save();
    notifyListeners();
    return replaced;
  }

  /// 接口自己的「限速时」默认值（KB/s）。
  static const apiDefaultAltLimit = 10;

  /// 测试配置下送出去时固定的值（不产生真实流量；ini 里每次启动前也写一遍）。
  static const _testFixed = <String, Object?>{
    'dht': false,
    'pex': false,
    'lsd': false,
    'upnp': false,
    'current_network_interface': '',
    'current_interface_name': '',
    'current_interface_address': '127.0.0.1',
  };

  /// [values] 里这几项换成 WebAPI 的写法（限速乘 1024、代理几项展开、测试配置固定项）。
  Map<String, Object?> toApi(Map<String, Object?> values) {
    final out = <String, Object?>{};
    var proxyTouched = false;
    for (final e in values.entries) {
      if (_local(e.key) || e.key == 'proxy_peer_connections') {
        proxyTouched = true;
        continue;
      }
      if (limitKeys.contains(e.key)) {
        final kb = (e.value as num?)?.toInt() ?? 0;
        out[e.key] = kb <= 0 ? 0 : kb * 1024;
      } else if (e.key == 'temp_path' || e.key == 'save_path') {
        final s = '${e.value ?? ''}';
        if (s.isNotEmpty) out[e.key] = s;
      } else {
        out[e.key] = e.value;
      }
    }
    if (proxyTouched) out.addAll(_proxyApi());
    // 改默认保存位置时，开了自动管理的任务不跟着搬（先切成手动、路径不变）：qBittorrent 的默认本来就是这样
    // （DisableAutoTMMTriggers/DefaultSavePathChanged 默认 true），用户若在别处改成了「跟着搬」，摩多送保存位置时
    // 显式改回「不搬」，免得已有任务搬家、做种停下。接口里这一项排在 save_path 前面处理。
    if (out.containsKey('save_path')) out['save_path_changed_tmm_enabled'] = false;
    if (isTestProfile) {
      for (final k in _testFixed.keys) {
        if (out.containsKey(k)) out[k] = _testFixed[k];
      }
    }
    return out;
  }

  /// 代理那几项（`proxy_bittorrent`、`proxy_hostname_lookup` 固定开）。
  Map<String, Object?> _proxyApi() {
    String type = 'None';
    var host = '';
    var port = 8080;
    var user = '';
    var pass = '';
    switch (proxyMode) {
      case MoQbitProxyMode.none:
        break;
      case MoQbitProxyMode.moduo:
        final r = moduoProxy();
        if (r != null) {
          type = r.kind == MoProxyKind.socks5 ? 'SOCKS5' : 'HTTP';
          host = r.host;
          port = r.port;
          user = r.username ?? '';
          pass = r.password ?? '';
        }
      case MoQbitProxyMode.custom:
        if (customProxyReady) {
          type = proxyKind.api;
          host = text('moduo_proxy_host').trim();
          port = number('moduo_proxy_port');
          if (proxyKind != MoQbitProxyKind.socks4) {
            user = text('moduo_proxy_user').trim();
            pass = _proxyPassword;
          }
        }
    }
    return {
      'proxy_type': type,
      'proxy_ip': host,
      'proxy_port': port,
      'proxy_auth_enabled': user.isNotEmpty,
      'proxy_username': user,
      'proxy_password': pass,
      'proxy_peer_connections': type != 'None' && flag('proxy_peer_connections'),
      'proxy_bittorrent': true,
      'proxy_hostname_lookup': true,
    };
  }

  /// 摩多现在用的代理（设置 → 网络）；不用代理、系统代理是自动配置脚本时 null。
  MoProxyRoute? moduoProxy() => net.routeFor(Uri.parse('https://example.com/'));

  /// 整份送给下载器（刚连上时）。
  Future<bool> pushAll(MoQbitClient c) async {
    if (!_loaded) await load();
    try {
      await c.setPreferences(toApi(_values));
      return true;
    } catch (e) {
      debugPrint('[MoQbitPrefs] 送设置失败: $e');
      return false;
    }
  }

  /// 刚连上下载器：记过就整份送一遍；没记过（从旧版本升上来）就先读一遍当初值。
  Future<void> syncOnConnect(MoQbitClient c) async {
    if (!_loaded) await load();
    if (_recorded) {
      await pushAll(c);
      return;
    }
    try {
      final replaced = await adopt(await c.preferences());
      await c.setPreferences(toApi({
        if (replaced) ...{'alt_dl_limit': number('alt_dl_limit'), 'alt_up_limit': number('alt_up_limit')},
        'incomplete_files_ext': flag('incomplete_files_ext'),
      }));
    } catch (e) {
      debugPrint('[MoQbitPrefs] 读下载器的设置失败: $e');
    }
  }

  /// 改设置：先记下，下载器在运行（[client] 不为 null）就马上送；送不过去时退回原值。
  Future<MoQbitPrefResult> set(Map<String, Object?> changes, {MoQbitClient? client, String? proxyPassword}) async {
    if (!_loaded) await load();
    final before = Map.of(_values);
    final beforePass = _proxyPassword;
    _values.addAll(changes);
    if (proxyPassword != null) _proxyPassword = proxyPassword;
    notifyListeners();
    if (client != null) {
      try {
        await client.setPreferences(toApi({...changes, if (proxyPassword != null) 'moduo_proxy_mode': text('moduo_proxy_mode')}));
      } catch (e) {
        _values = before;
        _proxyPassword = beforePass;
        notifyListeners();
        return MoQbitPrefResult.failed;
      }
    }
    await _save();
    if (proxyPassword != null) {
      if (proxyPassword.isEmpty) {
        await secrets.delete(proxyPasswordSecret);
      } else {
        await secrets.write(proxyPasswordSecret, proxyPassword);
      }
    }
    return client == null ? MoQbitPrefResult.pending : MoQbitPrefResult.applied;
  }
}
