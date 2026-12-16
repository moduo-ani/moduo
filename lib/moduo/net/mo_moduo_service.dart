import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 摩多服务的地址。纯 Dart（偏好用 shared_preferences）。
///
/// 地址从哪来，按先后：
/// 1. 设置里手填的「服务地址」（https，或者本机的 `http://127.0.0.1:端口`；服务端刮削起正式版也收本机地址，
///    本机跑的摩多服务就这样连）；
/// 2. 上次连上的那个；
/// 3. 服务端 `/v1/meta` 下发、用内置公钥验过签的地址表（版本只升不降，过期不用）；
/// 4. 随应用带的内置地址（[moModuoBuiltinApi]）。
///
/// 连不上时按这个顺序换下一个，连上的记下来下次先用；全部连不上由调用方用本地缓存。
class MoModuoService extends ChangeNotifier {
  MoModuoService({
    List<String>? builtinApi,
    Map<String, String>? publicKeys,
    bool? allowPlainLoopback,
    DateTime Function()? clock,
  })  : builtinApi = builtinApi ?? moModuoBuiltinApi,
        publicKeys = publicKeys ?? moModuoPublicKeys,
        allowPlainLoopback = allowPlainLoopback ?? true,
        _clock = clock ?? DateTime.now;

  static MoModuoService? _instance;
  static MoModuoService get instance => _instance ??= MoModuoService();
  @visibleForTesting
  static set debugInstance(MoModuoService? v) => _instance = v;

  /// 内置的接口地址（https）。
  final List<String> builtinApi;

  /// 验地址表用的公钥：key id → base64。
  final Map<String, String> publicKeys;

  /// 手填地址可以是本机的 http（127.0.0.1、localhost、::1）。局域网和别的 http 地址一律不收；签名地址表只认 https。
  final bool allowPlainLoopback;
  final DateTime Function() _clock;

  static const overrideKey = 'moduo_service_override';
  static const signedKey = 'moduo_service_endpoints';
  static const lastGoodKey = 'moduo_service_last_good';
  static const metaAtKey = 'moduo_service_meta_at';
  static const adultKey = 'moduo_show_adult';
  static const adultConfirmedKey = 'moduo_adult_age_confirmed';

  /// 年龄确认过了（确认过一次以后再开关都不再问；只记在这份配置的设置里）。
  bool adultConfirmed = false;

  Future<void> confirmAdultAge() async {
    adultConfirmed = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool(adultConfirmedKey, true);
  }
  static const adultIdsKey = 'moduo_adult_subjects';

  /// 见过的成人向条目（来源给的 nsfw 标记）。开关关着时这些条目不显示海报。
  final Set<int> adultIds = {};

  bool isAdult(int subjectId) => adultIds.contains(subjectId);

  /// 记下新见到的成人向条目。
  Future<void> noteAdult(Iterable<int> ids) async {
    final before = adultIds.length;
    adultIds.addAll(ids);
    if (adultIds.length == before) return;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(adultIdsKey, [for (final i in adultIds) '$i']);
    notifyListeners();
  }

  /// 手填的「服务地址」。
  String override = '';
  String? _lastGood;
  Map<String, Object?>? _list; // 验过签的 payload
  DateTime? _metaAt;

  /// 「显示成人向条目」（默认关）。只对摩多服务起作用。
  bool showAdult = false;

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    override = p.getString(overrideKey) ?? '';
    _lastGood = p.getString(lastGoodKey);
    showAdult = p.getBool(adultKey) ?? false;
    adultConfirmed = p.getBool(adultConfirmedKey) ?? false;
    adultIds
      ..clear()
      ..addAll([for (final s in p.getStringList(adultIdsKey) ?? const <String>[]) if (int.tryParse(s) case final i?) i]);
    final at = p.getString(metaAtKey);
    _metaAt = at == null ? null : DateTime.tryParse(at);
    final raw = p.getString(signedKey);
    if (raw != null) {
      try {
        _list = await verify(jsonDecode(raw));
      } catch (_) {
        _list = null;
      }
    }
    _loaded = true;
    notifyListeners();
  }

  /// 地址能不能用：https 或本机的 http，有主机，不带查询、片段和用户信息。
  /// 能用返回规整后的地址（去掉结尾的 `/`）。
  Uri? parse(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.host.isEmpty || u.hasQuery || u.hasFragment || u.userInfo.isNotEmpty) return null;
    final loopback = u.host == '127.0.0.1' || u.host == 'localhost' || u.host == '::1' || u.host == '[::1]';
    if (u.scheme != 'https' && !(u.scheme == 'http' && loopback && allowPlainLoopback)) return null;
    final path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: path);
  }

  bool get _listValid {
    final l = _list;
    if (l == null) return false;
    final exp = DateTime.tryParse('${l['expires_at']}');
    return exp != null && _clock().isBefore(exp);
  }

  List<Uri> _urls(Object? list) => [
        for (final s in (list is List ? list : const []))
          if (s is String)
            if (parse(s) case final u?) u,
      ];

  /// 接口地址，按要试的先后。手填了能用的地址时只有它。
  List<Uri> apiBases() {
    final o = parse(override);
    if (o != null && override.trim().isNotEmpty) return [o];
    final out = <Uri>[];
    void add(Uri? u) {
      if (u != null && !out.contains(u)) out.add(u);
    }

    final listed = [if (_listValid) ..._urls(_list!['api']), for (final s in builtinApi) parse(s)].whereType<Uri>().toList();
    final last = _lastGood == null ? null : parse(_lastGood!);
    if (last != null && listed.contains(last)) add(last);
    for (final u in listed) {
      add(u);
    }
    return out;
  }

  /// 图片地址：地址表里给了就用，没给就和接口同一个地址。
  Uri? imageBase() {
    final o = parse(override);
    if (o != null && override.trim().isNotEmpty) return o;
    final images = _listValid ? _urls(_list!['images']) : const <Uri>[];
    if (images.isNotEmpty) return images.first;
    final api = apiBases();
    return api.isEmpty ? null : api.first;
  }

  /// 所有认得的摩多服务主机（海报地址换主机时用）。
  Set<String> knownHosts() => {
        for (final u in [...apiBases(), if (imageBase() != null) imageBase()!, if (_listValid) ..._urls(_list!['images'])]) u.host,
      };

  /// 有没有能用的地址（没有时设置里「摩多服务」不出现，来源照旧用 Bangumi 官方）。
  bool get available => apiBases().isNotEmpty;

  /// 地址表的版本（没有时 0）。
  int get listVersion => _listValid ? (_list!['version'] as int? ?? 0) : 0;

  /// 设置（手填地址、成人向开关、地址表）改一次加一。连上 / 连不上这类状态变化不算。
  int settingsRevision = 0;

  /// 最近一次：全部地址都连不上（设置里「当前地址」写红字「全部连不上」）。连上一次就清掉。
  bool allFailed = false;

  void markAllFailed() {
    if (allFailed) return;
    allFailed = true;
    notifyListeners();
  }

  /// 「当前地址」写的主机名：手填的、上次连上的；还没连过时 null（「未连接」）。
  String? get currentHost {
    final o = parse(override);
    if (o != null && override.trim().isNotEmpty) return o.host;
    final last = _lastGood == null ? null : parse(_lastGood!);
    return last != null && apiBases().contains(last) ? last.host : null;
  }

  /// 这个地址连上了：下次先试它。
  Future<void> markGood(Uri base) async {
    final s = base.toString();
    final wasFailed = allFailed;
    allFailed = false;
    if (_lastGood == s) {
      if (wasFailed) notifyListeners();
      return;
    }
    _lastGood = s;
    final p = await SharedPreferences.getInstance();
    await p.setString(lastGoodKey, s);
    notifyListeners();
  }

  /// 距上次取地址表超过一天。
  bool get metaDue => _metaAt == null || _clock().difference(_metaAt!) > const Duration(hours: 24);

  /// 收到 `/v1/meta` 的 `endpoints`：验签，版本比现在的新、没过期才换上。返回换上没有。
  Future<bool> offer(Object? signed) async {
    _metaAt = _clock();
    final p = await SharedPreferences.getInstance();
    await p.setString(metaAtKey, _metaAt!.toUtc().toIso8601String());
    final payload = await verify(signed);
    if (payload == null) return false;
    final exp = DateTime.tryParse('${payload['expires_at']}');
    if (exp == null || !_clock().isBefore(exp)) return false;
    if ((payload['version'] as int) <= listVersion) return false;
    _list = payload;
    settingsRevision++;
    await p.setString(signedKey, jsonEncode(signed));
    notifyListeners();
    return true;
  }

  /// 验签：key id 认得、签名对、内容格式对，返回 payload；否则 null。
  Future<Map<String, Object?>?> verify(Object? signed) async {
    if (signed is! Map) return null;
    final keyId = signed['key_id'], payload = signed['payload'], signature = signed['signature'];
    if (keyId is! String || payload is! String || signature is! String) return null;
    final pub = publicKeys[keyId];
    if (pub == null) return null;
    try {
      final bytes = base64.decode(payload);
      final ok = await Ed25519().verify(bytes,
          signature: Signature(base64.decode(signature), publicKey: SimplePublicKey(base64.decode(pub), type: KeyPairType.ed25519)));
      if (!ok) return null;
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map<String, Object?> || j['version'] is! int || j['api'] is! List || DateTime.tryParse('${j['expires_at']}') == null) return null;
      // 地址表里只认 https。
      for (final k in ['api', 'images']) {
        for (final s in (j[k] is List ? j[k] as List : const [])) {
          final u = s is String ? Uri.tryParse(s) : null;
          if (u == null || u.scheme != 'https' || u.host.isEmpty) return null;
        }
      }
      return j;
    } on FormatException {
      return null;
    }
  }

  Future<void> saveOverride(String text) async {
    override = text.trim();
    settingsRevision++;
    final p = await SharedPreferences.getInstance();
    await p.setString(overrideKey, override);
    notifyListeners();
  }

  Future<void> setShowAdult(bool v) async {
    showAdult = v;
    settingsRevision++;
    final p = await SharedPreferences.getInstance();
    await p.setBool(adultKey, v);
    notifyListeners();
  }
}

/// 内置的摩多服务接口地址。换域名、加备用地址走签名地址表，不用发新版。
const moModuoBuiltinApi = <String>['https://api.moduo.tv'];

/// 验地址表的公钥（key id → base64 Ed25519 公钥）。测试用的那一把只在测试里注入。
const moModuoPublicKeys = <String, String>{'moduo-2026': 'wy/TF61Gi3baeTpGT3JoJyRJRTymXmtffhsIvWYiB4c='};
