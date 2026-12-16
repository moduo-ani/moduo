import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:nipaplay/moduo/platform/mo_dpapi.dart';

/// 摩多的凭据存储。
///
/// 按键存取字符串（WebDAV / SMB 密码、多端同步的 WebDAV 密码、防剧透 AI 的
/// API Key）。值不进 `shared_preferences.json`，而是放在应用数据目录下单独的
/// `moduo_secrets.json` 里，每条值单独加密：
///
/// - **Windows**：DPAPI（`CryptProtectData`，当前 Windows 用户），附加熵是
///   `moduo-secret:<键名>`，密文只能在本机、本用户、同一个键名下解开。
/// - **其他平台**：这一步不做（[isAvailable] 为 false），调用方按原来的办法
///   把值留在偏好文件里。以后做安卓等平台时接系统钥匙串。
///
/// 存储不可用、写盘失败时 [write] / [update] 抛 [MoSecretStoreException]，
/// 调用方据此决定保留原来的明文（宁可不加密也不丢用户的数据）。读失败
/// （文件坏了、密文是别的用户写的）返回 null，不抛。
///
/// 日志里只出现键名和错误类型，任何时候都不打印值。
class MoSecretStore {
  MoSecretStore({
    required MoSecretCodec codec,
    required Future<File> Function() locateFile,
  })  : _codec = codec,
        _locateFile = locateFile;

  /// 不落盘的存储，给测试用。
  MoSecretStore.memory({MoSecretCodec? codec})
      : _codec = codec ?? const MoReversibleTestCodec(),
        _locateFile = null;

  /// 不可用的存储：读返回 null，写抛异常。非 Windows 平台的默认值。
  MoSecretStore.unavailable()
      : _codec = null,
        _locateFile = null;

  static const String fileName = 'moduo_secrets.json';
  static const String _format = 'moduo-secret-store';
  static const int _version = 1;

  static MoSecretStore? _default;
  static MoSecretStore? _override;

  /// 应用里共用的实例。Windows 上是 DPAPI + `%APPDATA%\moduo\Moduo\moduo_secrets.json`。
  static MoSecretStore get instance =>
      _override ?? (_default ??= MoSecretStore._platformDefault());

  @visibleForTesting
  static set debugOverride(MoSecretStore? store) => _override = store;

  factory MoSecretStore._platformDefault() {
    if (kIsWeb || !MoDpapi.isSupported) {
      return MoSecretStore.unavailable();
    }
    return MoSecretStore(
      codec: const MoDpapiCodec(),
      locateFile: () async {
        final dir = await getApplicationSupportDirectory();
        return File(p.join(dir.path, fileName));
      },
    );
  }

  final MoSecretCodec? _codec;
  final Future<File> Function()? _locateFile;

  /// 键 → 落盘形式（`<方案>:<载荷>`）。
  Map<String, String>? _sealed;

  /// 键 → 明文。只缓存本进程解开过或写入过的值。
  final Map<String, String> _plain = {};
  File? _file;
  Future<void> _queue = Future<void>.value();

  bool get isAvailable => _codec != null;

  /// 值在盘上是否加密（测试用的可逆编码返回 false）。
  bool get encryptsAtRest => _codec?.encrypts ?? false;

  /// 落盘文件的位置；不落盘或还没加载时为 null。
  File? get file => _file;

  Future<String?> read(String key) {
    if (!isAvailable) return Future<String?>.value(null);
    return _locked(() async {
      try {
        await _ensureLoaded();
      } catch (e) {
        _log('读取凭据文件失败（${e.runtimeType}）');
        return null;
      }
      final cached = _plain[key];
      if (cached != null) return cached;
      final sealed = _sealed![key];
      if (sealed == null) return null;
      try {
        final value = _codec!.open(key, sealed);
        _plain[key] = value;
        return value;
      } catch (e) {
        _log('解不开键 $key 的值（${e.runtimeType}），当作没有');
        return null;
      }
    });
  }

  Future<void> write(String key, String value) => update({key: value});

  Future<void> delete(String key) => update({key: null});

  /// 一次写入多个键（值为 null 表示删除），只写一次盘。失败时内存里的状态
  /// 回到调用前，抛 [MoSecretStoreException]。
  Future<void> update(Map<String, String?> changes) {
    if (!isAvailable) {
      return Future<void>.error(
        const MoSecretStoreException('这个平台还没有系统加密存储'),
      );
    }
    if (changes.isEmpty) return Future<void>.value();
    return _locked(() async {
      try {
        await _ensureLoaded();
      } catch (e) {
        throw MoSecretStoreException('读取凭据文件失败（${e.runtimeType}）');
      }
      final sealed = _sealed!;
      final nextSealed = Map<String, String>.from(sealed);
      final nextPlain = <String, String?>{};
      var dirty = false;
      for (final entry in changes.entries) {
        final key = entry.key;
        final value = entry.value;
        if (value == null) {
          if (nextSealed.remove(key) != null) dirty = true;
          nextPlain[key] = null;
          continue;
        }
        if (_plain[key] == value && nextSealed.containsKey(key)) continue;
        try {
          nextSealed[key] = _codec!.seal(key, value);
        } catch (e) {
          throw MoSecretStoreException('加密键 $key 失败（${e.runtimeType}）');
        }
        nextPlain[key] = value;
        dirty = true;
      }
      if (dirty) {
        try {
          await _persist(nextSealed);
        } catch (e) {
          throw MoSecretStoreException('写凭据文件失败（${e.runtimeType}）');
        }
      }
      _sealed = nextSealed;
      nextPlain.forEach((key, value) {
        if (value == null) {
          _plain.remove(key);
        } else {
          _plain[key] = value;
        }
      });
    });
  }

  Future<List<String>> keys({String prefix = ''}) {
    if (!isAvailable) return Future<List<String>>.value(const []);
    return _locked(() async {
      try {
        await _ensureLoaded();
      } catch (_) {
        return const <String>[];
      }
      return _sealed!.keys.where((key) => key.startsWith(prefix)).toList();
    });
  }

  /// 丢掉内存里的缓存，下次访问时重新读盘（测试和「重启」模拟用）。
  @visibleForTesting
  void debugForgetCache() {
    _sealed = null;
    _plain.clear();
  }

  Future<T> _locked<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _ensureLoaded() async {
    if (_sealed != null) return;
    final locate = _locateFile;
    if (locate == null) {
      _sealed = {};
      return;
    }
    final file = _file ??= await locate();
    if (!await file.exists()) {
      _sealed = {};
      return;
    }
    final text = await file.readAsString();
    try {
      final decoded = json.decode(text);
      final entries = decoded is Map ? decoded['entries'] : null;
      if (decoded is! Map || decoded['format'] != _format || entries is! Map) {
        throw const FormatException('不是摩多的凭据文件');
      }
      _sealed = entries.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
    } on FormatException catch (e) {
      // 文件坏了：挪到一边留着（也许还能救），从空的开始，不覆盖它。
      final aside = '${file.path}.bad-${DateTime.now().millisecondsSinceEpoch}';
      _log('凭据文件无法解析（${e.message}），已另存为 ${p.basename(aside)}');
      await file.rename(aside);
      _sealed = {};
    }
  }

  Future<void> _persist(Map<String, String> sealed) async {
    final locate = _locateFile;
    if (locate == null) return;
    final file = _file ??= await locate();
    await file.parent.create(recursive: true);
    final payload = const JsonEncoder.withIndent('  ').convert({
      'format': _format,
      'version': _version,
      'note': '摩多保存的凭据。每条值单独加密（${_codec!.scheme}），'
          '只有本机当前 Windows 用户能解开；删掉本文件等于清空已保存的密码。',
      'entries': Map.fromEntries(
        sealed.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
      ),
    });
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(payload, flush: true);
    await temp.rename(file.path);
  }

  static void _log(String message) => debugPrint('[MoSecretStore] $message');
}

class MoSecretStoreException implements Exception {
  const MoSecretStoreException(this.message);

  final String message;

  @override
  String toString() => 'MoSecretStoreException: $message';
}

/// 值的加密方式。落盘形式是 `<scheme>:<载荷>`。
abstract class MoSecretCodec {
  const MoSecretCodec();

  String get scheme;

  bool get encrypts;

  String seal(String key, String plaintext);

  String open(String key, String sealed);

  /// 去掉 `<scheme>:` 前缀；方案不符时抛 [FormatException]。
  @protected
  String payloadOf(String sealed) {
    final prefix = '$scheme:';
    if (!sealed.startsWith(prefix)) {
      throw FormatException('不是 $scheme 方案的值');
    }
    return sealed.substring(prefix.length);
  }
}

/// Windows DPAPI（当前用户）。
class MoDpapiCodec extends MoSecretCodec {
  const MoDpapiCodec();

  @override
  String get scheme => 'dpapi-v1';

  @override
  bool get encrypts => true;

  static Uint8List _entropyFor(String key) =>
      Uint8List.fromList(utf8.encode('moduo-secret:$key'));

  @override
  String seal(String key, String plaintext) {
    final blob = MoDpapi.protect(
      Uint8List.fromList(utf8.encode(plaintext)),
      entropy: _entropyFor(key),
    );
    return '$scheme:${base64Encode(blob)}';
  }

  @override
  String open(String key, String sealed) {
    final blob = base64Decode(payloadOf(sealed));
    final plain = MoDpapi.unprotect(blob, entropy: _entropyFor(key));
    return utf8.decode(plain);
  }
}

/// 测试用的可逆编码（不加密）：把键名拼进去再 base64，键名对不上就解不开，
/// 用来模拟 DPAPI 的「绑定键名」行为。
@visibleForTesting
class MoReversibleTestCodec extends MoSecretCodec {
  const MoReversibleTestCodec();

  @override
  String get scheme => 'test';

  @override
  bool get encrypts => false;

  @override
  String seal(String key, String plaintext) =>
      '$scheme:${base64Encode(utf8.encode('$key\u0000$plaintext'))}';

  @override
  String open(String key, String sealed) {
    final decoded = utf8.decode(base64Decode(payloadOf(sealed)));
    final separator = decoded.indexOf('\u0000');
    if (separator < 0 || decoded.substring(0, separator) != key) {
      throw const FormatException('键名不符');
    }
    return decoded.substring(separator + 1);
  }
}
