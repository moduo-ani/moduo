import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// qBittorrent WebUI 密码哈希（源码 `password.cpp`）：PBKDF2-HMAC-SHA512，
/// 迭代 100000 次，盐 16 字节随机，输出 64 字节；盐和输出分别 Base64，用 `:` 接起来。
/// 写进 ini 时外面包 `@ByteArray(...)`，整体加双引号（`moQbitPasswordIniValue`）。
abstract final class MoQbitPassword {
  static const iterations = 100000;
  static const saltLength = 16;
  static const keyLength = 64;

  /// PBKDF2-HMAC-SHA512（RFC 8018）。输出一个块 64 字节就够，[length] 超过时接着算。
  static Uint8List pbkdf2(List<int> password, List<int> salt, int iterations, int length) {
    final hmac = Hmac(sha512, password);
    final out = BytesBuilder();
    var block = 1;
    while (out.length < length) {
      final first = Uint8List.fromList([...salt, block >> 24 & 0xff, block >> 16 & 0xff, block >> 8 & 0xff, block & 0xff]);
      var u = Uint8List.fromList(hmac.convert(first).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
      block++;
    }
    return Uint8List.sublistView(out.toBytes(), 0, length);
  }

  /// `盐b64:哈希b64`（qBittorrent 存的样子，不带 `@ByteArray`）。
  static String hash(String password, {List<int>? salt}) {
    final s = salt ?? List<int>.generate(saltLength, (_) => Random.secure().nextInt(256));
    final dk = pbkdf2(utf8.encode(password), s, iterations, keyLength);
    return '${base64.encode(s)}:${base64.encode(dk)}';
  }

  /// 在后台算（10 万次迭代，界面上不卡）。
  static Future<String> hashInBackground(String password) => Isolate.run(() => hash(password));

  /// 校验 `盐b64:哈希b64`（测试和假 qBittorrent 用）。
  static bool verify(String password, String stored) {
    var v = stored.trim();
    if (v.startsWith('"') && v.endsWith('"') && v.length >= 2) v = v.substring(1, v.length - 1);
    if (v.startsWith('@ByteArray(') && v.endsWith(')')) v = v.substring(11, v.length - 1);
    final parts = v.split(':');
    if (parts.length != 2) return false;
    try {
      final salt = base64.decode(parts[0]);
      final expected = base64.decode(parts[1]);
      final dk = pbkdf2(utf8.encode(password), salt, iterations, expected.length);
      if (dk.length != expected.length) return false;
      var diff = 0;
      for (var i = 0; i < dk.length; i++) {
        diff |= dk[i] ^ expected[i];
      }
      return diff == 0;
    } on FormatException {
      return false;
    }
  }

  /// 随机密码（字母数字，不写给用户看）。
  static String randomPassword({int length = 24}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// ini 里 `WebUI\Password_PBKDF2` 的值：`"@ByteArray(盐:哈希)"`。带不带双引号没有
/// 定论：Base64 里有 `=`、`/`、`+`，Qt 的 QSettings 自己写的时候会加引号（qBittorrent
/// 生成的配置就是这样），所以这里也加。
String moQbitPasswordIniValue(String saltColonHash) => '"@ByteArray($saltColonHash)"';

/// 一个 qBittorrent 的 `qBittorrent.ini`（QSettings 的 INI 格式）。只改指定的键，其余每一行
/// 原样保留（顺序、注释、空行、没见过的键都不动）。键名里的 `\` 是 QSettings 的子键分隔，
/// 照原样当普通字符。
class MoQbitIni {
  MoQbitIni._(this._lines);

  factory MoQbitIni.parse(String text) => MoQbitIni._(const LineSplitter().convert(text).toList());

  factory MoQbitIni.empty() => MoQbitIni._([]);

  final List<String> _lines;

  static final _section = RegExp(r'^\s*\[(.+)\]\s*$');

  /// 读一个键；没有时 null。值原样返回（不去引号）。
  String? get(String section, String key) {
    var current = '';
    for (final line in _lines) {
      final m = _section.firstMatch(line);
      if (m != null) {
        current = m[1]!;
        continue;
      }
      if (current != section) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      if (line.substring(0, eq).trim() == key) return line.substring(eq + 1);
    }
    return null;
  }

  /// 写一个键：有就原地改那一行，没有就加到那一节末尾（没有这一节就在文件末尾加一节）。
  void set(String section, String key, String value) {
    var current = '';
    var sectionEnd = -1;
    for (var i = 0; i < _lines.length; i++) {
      final m = _section.firstMatch(_lines[i]);
      if (m != null) {
        current = m[1]!;
        continue;
      }
      if (current != section) continue;
      if (_lines[i].trim().isNotEmpty) sectionEnd = i;
      final eq = _lines[i].indexOf('=');
      if (eq > 0 && _lines[i].substring(0, eq).trim() == key) {
        _lines[i] = '$key=$value';
        return;
      }
    }
    if (sectionEnd >= 0) {
      _lines.insert(sectionEnd + 1, '$key=$value');
      return;
    }
    // 这一节存在但是空的：插在节头后面。
    for (var i = 0; i < _lines.length; i++) {
      final m = _section.firstMatch(_lines[i]);
      if (m != null && m[1] == section) {
        _lines.insert(i + 1, '$key=$value');
        return;
      }
    }
    if (_lines.isNotEmpty && _lines.last.trim().isNotEmpty) _lines.add('');
    _lines
      ..add('[$section]')
      ..add('$key=$value');
  }

  @override
  String toString() => '${_lines.join('\r\n')}\r\n';
}

/// WebUI 的几个键。5.3.0 起放在 `[WebUI]` 节（`WebUI/Port`），之前在 `[Preferences]` 节的
/// `WebUI\Port`（`Preferences/WebUI/Port`）。摩多两处都写，不靠 qBittorrent 的迁移代码。
const moQbitWebUiKeys = ['Enabled', 'Address', 'Port', 'Username', 'Password_PBKDF2'];

/// 摩多专用那一份首次启动前写好的 ini（核实过的建议内容，加上 BT 端口和保存位置）。
///
/// 后补的三处（对着 qBittorrent 源码核实过）：
/// - `Session\QueueingSystemEnabled=false`：预写了 ini，qBittorrent 就按老用户处理
///   （`handleChangedDefaults(Legacy)`），没写这个键时把队列默认成开，超出上限的种子排队不做种。
/// - `Win32\NeverCheckFileAssocation=true`（源码就是这个拼法）：4.6.x 启动时不弹文件关联询问框。
/// - WebUI 的键在 `[Preferences]` 和 `[WebUI]` 两处都写（[moQbitWebUiKeys]）。
///
/// 自带 nox 再加：[moQbitNoxDefaults]；有 [blankUiDir] 时 [moQbitBlankWebUi]；
/// [loopbackOnly]（测试配置）时 [moQbitLoopbackOnly]。
String moQbitDedicatedIni({
  required int webUiPort,
  required String username,
  required String passwordHash,
  required int torrentingPort,
  required String savePath,
  String? blankUiDir,
  bool loopbackOnly = false,
}) {
  final webUi = {
    'Enabled': 'true',
    'Address': '127.0.0.1',
    'Port': '$webUiPort',
    'Username': username,
    'Password_PBKDF2': moQbitPasswordIniValue(passwordHash),
  };
  final ini = MoQbitIni.empty()..set('LegalNotice', 'Accepted', 'true');
  for (final e in webUi.entries) {
    ini.set('Preferences', 'WebUI\\${e.key}', e.value);
  }
  ini
    ..set('Preferences', r'General\SystrayEnabled', 'true')
    ..set('Preferences', r'Advanced\updateCheck', 'false')
    ..set('Preferences', r'Win32\NeverCheckFileAssocation', 'true')
    ..set('BitTorrent', r'Session\Port', '$torrentingPort')
    ..set('BitTorrent', r'Session\DefaultSavePath', savePath.replaceAll(r'\', '/'))
    ..set('BitTorrent', r'Session\QueueingSystemEnabled', 'false')
    ..set('GUI', 'StartUpWindowState', 'Hidden');
  for (final e in webUi.entries) {
    ini.set('WebUI', e.key, e.value);
  }
  moQbitNoxDefaults(ini);
  if (blankUiDir != null) moQbitBlankWebUi(ini, blankUiDir);
  if (loopbackOnly) moQbitLoopbackOnly(ini);
  return ini.toString();
}

/// 自带 nox 的两项默认：
/// - 续传数据每 5 分钟存一次（默认 60）：关机、注销时万一没来得及正常退出，少丢一些。
/// - 不查对端国家：预写了 ini，qBittorrent 按老用户把它默认成开（`setResolvePeerCountriesSetting`），
///   开着会定期从 db-ip.com 下载 IP 库，摩多没告知过这个外部请求。
void moQbitNoxDefaults(MoQbitIni ini) {
  ini
    ..set('BitTorrent', r'Session\SaveResumeDataInterval', '5')
    ..set('Preferences', r'Connection\ResolvePeerCountries', 'false');
  moQbitEnglishLog(ini);
}

/// 日志固定写英文：摩多要从里面认「端口有没有打开」（`MoPortLog`），而译文会随系统语言变。
/// 自带的这一份没有界面，用户看不到这里的语言。
void moQbitEnglishLog(MoQbitIni ini) => ini.set('Preferences', r'General\Locale', 'en');

/// 浏览器打开 WebUI 的端口时只看到一页空白：用 qBittorrent 自带的「替代网页界面」，指到摩多带的
/// 空白页目录（目录里只有 `public/index.html`）。WebAPI 不受影响。目录里不能没有 index.html：
/// nox 发现没有会自动关掉替代界面，变回自己的网页（源码证实、实测复现）。
/// 路径加引号：QSettings 把不带引号、含逗号的值读成列表。
void moQbitBlankWebUi(MoQbitIni ini, String dir) {
  ini
    ..set('WebUI', 'AlternativeUIEnabled', 'true')
    ..set('WebUI', 'RootFolder', '"${dir.replaceAll(r'\', '/')}"');
}

/// 测试配置（`MODUO_PROFILE`）：BT 只监听 127.0.0.1，关 DHT、LSD、PeX、端口映射，不产生真实流量，
/// 也不弹防火墙框。每次启动前都写一遍。
void moQbitLoopbackOnly(MoQbitIni ini) {
  ini
    ..set('BitTorrent', r'Session\InterfaceAddress', '127.0.0.1')
    ..set('BitTorrent', r'Session\Interface', '')
    ..set('BitTorrent', r'Session\DHTEnabled', 'false')
    ..set('BitTorrent', r'Session\LSDEnabled', 'false')
    ..set('BitTorrent', r'Session\PeXEnabled', 'false')
    ..set('Network', 'PortForwardingEnabled', 'false');
}

/// 已经写过的专用 ini 补上后加的键（[moQbitDedicatedIni] 的注释）。其余每一行原样保留。
/// - [queueingOff]：把队列关掉（键已经在、是 `true` 也改成 `false`：那多半是 qBittorrent 首次
///   启动时按老用户默认写进去的）。调用方保证只做一次，之后用户自己打开不再覆盖。
/// - [keys]：没有文件关联那个键时补上；WebUI 的键只有一处有时，抄到另一处（两处都有时不动）。
/// - [noxDefaults]：[moQbitNoxDefaults]（只做一次）。
/// - [englishLog]、[blankUiDir]、[loopbackOnly]：每次启动前都写（见 [moQbitEnglishLog]、[moQbitBlankWebUi]、
///   [moQbitLoopbackOnly]）。
String moQbitPatchDedicatedIni(
  String text, {
  bool queueingOff = true,
  bool keys = true,
  bool noxDefaults = false,
  bool englishLog = false,
  String? blankUiDir,
  bool loopbackOnly = false,
}) {
  final ini = MoQbitIni.parse(text);
  if (noxDefaults) moQbitNoxDefaults(ini);
  if (englishLog) moQbitEnglishLog(ini);
  if (blankUiDir != null) moQbitBlankWebUi(ini, blankUiDir);
  if (loopbackOnly) moQbitLoopbackOnly(ini);
  if (queueingOff) ini.set('BitTorrent', r'Session\QueueingSystemEnabled', 'false');
  if (keys) {
    if (ini.get('Preferences', r'Win32\NeverCheckFileAssocation') == null) {
      ini.set('Preferences', r'Win32\NeverCheckFileAssocation', 'true');
    }
    for (final k in moQbitWebUiKeys) {
      final old = ini.get('Preferences', 'WebUI\\$k');
      final now = ini.get('WebUI', k);
      if (now == null && old != null) ini.set('WebUI', k, old);
      if (old == null && now != null) ini.set('Preferences', 'WebUI\\$k', now);
    }
  }
  return ini.toString();
}
