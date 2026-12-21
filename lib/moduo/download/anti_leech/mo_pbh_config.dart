import 'dart:convert';
import 'dart:math';

/// 在按两格缩进写的 YAML 里找 a.b.c 这一行（只认「key:」形式的映射键），返回行号。
/// PeerBanHelper 自带的模板就是这样写的。找不到时抛 [StateError]。
int _yamlFind(List<String> lines, String path) {
  final parts = path.split('.');
  var start = 0, end = lines.length, indent = 0;
  var idx = -1;
  for (final key in parts) {
    idx = -1;
    final pat = RegExp('^${' ' * indent}${RegExp.escape(key)}\\s*:(\\s|\$)');
    for (var i = start; i < end; i++) {
      if (pat.hasMatch(lines[i])) {
        idx = i;
        break;
      }
    }
    if (idx < 0) throw StateError('yaml key not found: $path');
    // 子块：下一行起，到缩进不超过当前缩进的非空、非注释行为止（列表项「- 」允许和键同缩进）。
    start = idx + 1;
    var j = start;
    while (j < end) {
      final s = lines[j];
      final t = s.trimLeft();
      if (s.trim().isNotEmpty && !t.startsWith('#')) {
        final ind = s.length - t.length;
        if ((ind <= indent && !t.startsWith('- ')) || ind < indent) break;
      }
      j++;
    }
    end = j;
    indent += 2;
  }
  return idx;
}

/// 把 [path] 这一行的值换成 [value]（写好的 YAML 字面量：`false`、`"zh_cn"`、`[]`）。原来是列表块时，
/// 下面的「- 项」一起删掉。
String moYamlSet(String text, String path, String value) {
  final lines = text.split('\n');
  final i = _yamlFind(lines, path);
  final line = lines[i];
  final keyPart = line.split(':').first;
  final indent = line.length - line.trimLeft().length;
  lines[i] = '$keyPart: $value';
  var j = i + 1;
  while (j < lines.length) {
    final s = lines[j];
    final t = s.trim();
    final ind = s.length - s.trimLeft().length;
    if (t.startsWith('- ') && ind >= indent) {
      lines.removeAt(j);
      continue;
    }
    if (t.isEmpty || t.startsWith('#')) {
      j++;
      continue;
    }
    break;
  }
  return lines.join('\n');
}

/// [path] 这一行的值（去掉行尾注释）；没有这个键时 null。
String? moYamlGet(String text, String path) {
  final lines = text.split('\n');
  try {
    final i = _yamlFind(lines, path);
    final v = lines[i].split(':').skip(1).join(':');
    return v.split(' #').first.trim();
  } on StateError {
    return null;
  }
}

/// YAML 双引号字符串（JSON 字符串也是合法的写法）。
String moYq(String s) => jsonEncode(s);

/// 反吸血的设置（摩多记的那一份：「封禁哪些」「怎么封」「需要联网的功能」）。每次启动前按它从模板写
/// PeerBanHelper 的 config.yml / profile.yml。
class MoPbhSettings {
  const MoPbhSettings({
    this.progressCheat = true,
    this.clientList = true,
    this.behavior = true,
    this.multiDial = true,
    this.rangeBan = true,
    this.idle = false,
    this.banDays = defaultBanDays,
    this.ignorePrivate = true,
    this.subscription = false,
    this.geo = false,
    this.btn = false,
    this.btnAppId = '',
    this.touched = const {},
  });

  /// 谎报进度（progress-cheat-blocker）。
  final bool progressCheat;

  /// 吸血客户端名单（client-name-blacklist + peer-id-blacklist，一个开关管两项）。
  final bool clientList;

  /// 吸血客户端的行为特征（anti-vampire）。
  final bool behavior;

  /// 同一网段多个地址（multi-dialing-blocker）。
  final bool multiDial;

  /// 连带封禁同一网段（auto-range-ban）。
  final bool rangeBan;

  /// 占着连接不传输（idle-connection-dos-protection，它默认关）。
  final bool idle;

  /// 最长封多久：1、7、14、30 天。它的规则各有各的时长，比这个短的照原来的，长的改成这个。
  final int banDays;

  /// 不检查私有种子（下载器的 ignore-private）。默认开：PT 站的种子默认不做反吸血。
  final bool ignorePrivate;

  /// 订阅封禁名单（ip-address-blocker-rules 里的 all-in-one 规则；模块本身一直开着）。
  final bool subscription;

  /// 显示地址的归属地（IP 库）。
  final bool geo;

  /// BTN 情报网络。App Secret 不在这里（凭据存储）。
  final bool btn;
  final String btnAppId;

  /// 用户动过的项（JSON 的键）。以后改默认值时，没动过的跟着新默认，动过的不改。
  final Set<String> touched;

  static const banDayOptions = [1, 7, 14, 30];

  /// 真的吸血客户端再连上来马上又会被认出来，封得短没什么损失；误封的少等。
  static const defaultBanDays = 1;

  /// 「需要联网的功能」开了任意一项：代理换成摩多的网络设置（否则指向一个没人监听的端口，零对外连接）。
  bool get needsNetwork => subscription || geo || btn;

  MoPbhSettings copyWith({
    bool? progressCheat,
    bool? clientList,
    bool? behavior,
    bool? multiDial,
    bool? rangeBan,
    bool? idle,
    int? banDays,
    bool? ignorePrivate,
    bool? subscription,
    bool? geo,
    bool? btn,
    String? btnAppId,
    Set<String>? touched,
  }) =>
      MoPbhSettings(
        progressCheat: progressCheat ?? this.progressCheat,
        clientList: clientList ?? this.clientList,
        behavior: behavior ?? this.behavior,
        multiDial: multiDial ?? this.multiDial,
        rangeBan: rangeBan ?? this.rangeBan,
        idle: idle ?? this.idle,
        banDays: banDays ?? this.banDays,
        ignorePrivate: ignorePrivate ?? this.ignorePrivate,
        subscription: subscription ?? this.subscription,
        geo: geo ?? this.geo,
        btn: btn ?? this.btn,
        btnAppId: btnAppId ?? this.btnAppId,
        touched: touched ?? this.touched,
      );

  factory MoPbhSettings.fromJson(Map<String, Object?> j) {
    final touched = {for (final k in (j['touched'] as List? ?? const [])) '$k'};
    bool b(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    final days = (j['ban_days'] as num?)?.toInt() ?? defaultBanDays;
    return MoPbhSettings(
      progressCheat: b('progress_cheat', true),
      clientList: b('client_list', true),
      behavior: b('behavior', true),
      multiDial: b('multi_dial', true),
      rangeBan: b('range_ban', true),
      idle: b('idle', false),
      // 这两项改过默认值：用户没动过的（包括以前没记「动过哪些」的）跟着新默认。
      banDays: touched.contains('ban_days') && banDayOptions.contains(days) ? days : defaultBanDays,
      ignorePrivate: touched.contains('ignore_private') ? b('ignore_private', true) : true,
      subscription: b('subscription', false),
      geo: b('geo', false),
      btn: b('btn', false),
      btnAppId: (j['btn_app_id'] as String?) ?? '',
      touched: touched,
    );
  }

  Map<String, Object?> toJson() => {
        'progress_cheat': progressCheat,
        'client_list': clientList,
        'behavior': behavior,
        'multi_dial': multiDial,
        'range_ban': rangeBan,
        'idle': idle,
        'ban_days': banDays,
        'ignore_private': ignorePrivate,
        'subscription': subscription,
        'geo': geo,
        'btn': btn,
        'btn_app_id': btnAppId,
        'touched': (touched.toList()..sort()),
      };

  @override
  bool operator ==(Object other) => other is MoPbhSettings && jsonEncode(toJson()) == jsonEncode(other.toJson());

  /// 和 [old] 比，哪些项变了，记进 [touched]。
  MoPbhSettings markTouched(MoPbhSettings old) {
    final a = old.toJson(), b = toJson();
    final changed = {for (final k in b.keys) if (k != 'touched' && jsonEncode(a[k]) != jsonEncode(b[k])) k};
    return changed.isEmpty ? this : copyWith(touched: {...touched, ...old.touched, ...changed});
  }
  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// 它的代理（config.yml 的 `proxy`）。**代码里 1 是 HTTP、2 是 SOCKS**，和模板注释写的不一样；
/// 不支持要密码的代理。
class MoPbhProxy {
  const MoPbhProxy({required this.setting, this.host = '127.0.0.1', this.port = 7890});

  /// 不走代理（直连）。
  const MoPbhProxy.direct() : this(setting: 0);

  /// 指向本机一个没人监听的端口：它所有对外请求都立刻失败，不会回落成直连。
  const MoPbhProxy.blackhole(int port) : this(setting: 1, port: port);

  final int setting;
  final String host;
  final int port;
}

/// 下载器（自带的 nox）一段。只填 API Key，用户名密码留空（错的密码会让下载器把 127.0.0.1 封掉）。
class MoPbhClientConfig {
  const MoPbhClientConfig({required this.endpoint, required this.apiKey, this.ignorePrivate = false});
  static const id = 'moduo-qbit';
  static const name = '下载器';
  final String endpoint;
  final String apiKey;
  final bool ignorePrivate;

  String toYaml() => 'client:\n'
      '  $id:\n'
      '    type: qbittorrent\n'
      '    name: ${moYq(name)}\n'
      '    endpoint: ${moYq(endpoint)}\n'
      '    username: ""\n'
      '    password: ""\n'
      '    api-key: ${moYq(apiKey)}\n'
      '    basic-auth:\n'
      '      user: ""\n'
      '      pass: ""\n'
      '    increment-ban: false\n'
      '    use-shadow-ban: false\n'
      '    verify-ssl: true\n'
      '    ignore-private: $ignorePrivate\n'
      '    paused: false\n';
}

/// 从模板写 config.yml：摩多默认（中文、不发统计、不更新 IP 库、STUN 清空、不反查 DNS、不打「已检查」那行），
/// 代理，BTN，下载器。[installationId] 是它上次写回的 `installation-id`，带上免得每次换一个。
String moPbhMainConfig(
  String template, {
  required MoPbhSettings settings,
  required MoPbhProxy proxy,
  required MoPbhClientConfig? downloader,
  String btnAppSecret = '',
  String? installationId,
}) {
  final edits = <String, String>{
    'language': moYq('zh_cn'),
    'privacy.analytics': 'false',
    'ip-database.auto-update': settings.geo ? 'true' : 'false',
    'btn.enabled': settings.btn ? 'true' : 'false',
    'stun.udp-servers': '[]',
    'stun.tcp-servers': '[]',
    'auto-stun.enabled': 'false',
    'lookup.dns-reverse-lookup': 'false',
    'logger.hide-finish-log': 'true',
    'proxy.setting': '${proxy.setting}',
    'proxy.host': moYq(proxy.host),
    'proxy.port': '${proxy.port}',
    if (settings.btn) ...{
      'btn.app-id': moYq(settings.btnAppId),
      'btn.app-secret': moYq(btnAppSecret),
    },
  };
  var text = template.replaceAll('\r\n', '\n');
  edits.forEach((k, v) => text = moYamlSet(text, k, v));
  text = text.trimRight();
  if (installationId != null && installationId.isNotEmpty && moYamlGet(text, 'installation-id') == null) {
    text += '\ninstallation-id: ${moYq(installationId)}';
  }
  if (downloader != null) text += '\n${downloader.toYaml()}';
  return '$text\n';
}

/// 从模板写 profile.yml：六个开关、最长封多久；订阅规则开关只动 all-in-one（模块一直开着）；不按流量限速；「谎报进度」不做
/// 快速测试、不查进度倒退。
String moPbhProfileConfig(String template, MoPbhSettings s) {
  final edits = <String, String>{
    'module.progress-cheat-blocker.enabled': '${s.progressCheat}',
    // 下面两样会碰到正常下载的人，-1 是关。谎报进度照样查得出：进度差和超量下载都不靠它们。
    // 快速测试：对方下满种子的 10% 就断开它一次、拦 15 秒。
    'module.progress-cheat-blocker.fast-pcb-test-percentage': '-1',
    // 进度倒退：记录按公网地址合并，两个人共用一个地址、同一个人删了重下，都会被当成倒退。
    'module.progress-cheat-blocker.rewind-maximum-difference': '-1',
    'module.client-name-blacklist.enabled': '${s.clientList}',
    'module.peer-id-blacklist.enabled': '${s.clientList}',
    'module.anti-vampire.enabled': '${s.behavior}',
    'module.multi-dialing-blocker.enabled': '${s.multiDial}',
    'module.auto-range-ban.enabled': '${s.rangeBan}',
    'module.idle-connection-dos-protection.enabled': '${s.idle}',
    'module.ip-address-blocker-rules.enabled': 'true',
    'module.ip-address-blocker-rules.rules.all-in-one.enabled': '${s.subscription}',
    'module.active-monitoring.traffic-sliding-capping.enabled': 'false',
  };
  var text = template.replaceAll('\r\n', '\n');
  edits.forEach((k, v) => text = moYamlSet(text, k, v));
  // 最上面的总时长只管写着 `default` 的模块，别的各有各的：都不超过用户选的。
  final most = Duration(days: s.banDays).inMilliseconds;
  return text.replaceAllMapped(_banDuration, (m) => '${m[1]}${min(int.parse(m[2]!), most)}');
}

final _banDuration = RegExp(r'^( *ban-duration: *)(\d+)', multiLine: true);

/// 它写回的 config.yml 里的 `installation-id`（没有时 null）。
String? moPbhInstallationId(String configText) {
  final m = RegExp(r'^installation-id:\s*"?([^"\r\n]+)"?', multiLine: true).firstMatch(configText);
  return m?.group(1)?.trim();
}
