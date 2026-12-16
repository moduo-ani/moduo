// minisign 格式的 Ed25519 签名：摩多更新清单 manifest.json 的签名 manifest.json.minisig
// 用它验；发布工具（tool/moduo_release.dart）用它生成密钥、签名。纯 Dart，只用 package:cryptography（Apache-2.0）。
//
// 为什么选 minisign 格式：公钥一行文字就能内置进摩多；签名文件带一行「受信任的注释」（版本、时间），也被签进去；
// 格式公开、简单，以后可以拿官方 minisign 命令行交叉核对。用「先哈希」的写法（算法标记 ED：对 BLAKE2b-512 签名），
// 大文件也不用整个放进内存再签。
//
// 格式（https://jedisct1.github.io/minisign/）：
//   公钥：  untrusted comment: …\n base64("Ed" + 钥匙号 8 字节 + 公钥 32 字节)
//   私钥：  untrusted comment: …\n base64("Ed" + KDF 2 字节 + "B2" + 盐 32 + opslimit 8 + memlimit 8 + 钥匙号 8 + 私钥 64 + 校验 32)
//           这里只写不加密的（KDF = 两个 0 字节）；私钥文件只在发布机上、仓库外。
//   签名：  untrusted comment: …\n base64("ED" + 钥匙号 + 签名 64)\n trusted comment: …\n base64(全局签名 64)
//           签名 = Ed25519(BLAKE2b-512(文件))；全局签名 = Ed25519(签名 64 字节 + 受信任注释的字节)。
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';

final _ed = DartEd25519();

/// 解析、验签出错（格式不对、钥匙号不配、签名不对）。
class MoMinisignException implements Exception {
  const MoMinisignException(this.message);
  final String message;
  @override
  String toString() => 'MoMinisignException: $message';
}

class MoMinisignPublicKey {
  MoMinisignPublicKey(this.keyId, this.publicKey) : assert(keyId.length == 8 && publicKey.length == 32);

  final Uint8List keyId;
  final Uint8List publicKey;

  /// 钥匙号的十六进制（minisign 显示的写法：8 字节按小端读成一个数）。
  String get keyIdHex => _hexLe(keyId);

  /// 公钥那一行（base64），内置进摩多用。
  String get base64Line => base64.encode([..._edTag, ...keyId, ...publicKey]);

  String toFileText() => 'untrusted comment: minisign public key $keyIdHex\n$base64Line\n';

  /// 解析公钥文件的全文，或者只有 base64 那一行。
  static MoMinisignPublicKey parse(String text) {
    final line = _lines(text).firstWhere((l) => !l.startsWith('untrusted comment:'),
        orElse: () => throw const MoMinisignException('公钥里没有 base64 那一行'));
    final bytes = _b64(line);
    if (bytes.length != 42 || bytes[0] != 0x45 || bytes[1] != 0x64) throw const MoMinisignException('不是 minisign 的 Ed25519 公钥');
    return MoMinisignPublicKey(Uint8List.fromList(bytes.sublist(2, 10)), Uint8List.fromList(bytes.sublist(10, 42)));
  }
}

class MoMinisignSecretKey {
  MoMinisignSecretKey(this.keyId, this.seed, this.publicKey);

  final Uint8List keyId;
  final Uint8List seed; // Ed25519 私钥的前 32 字节
  final Uint8List publicKey;

  MoMinisignPublicKey get public => MoMinisignPublicKey(keyId, publicKey);

  /// 新生成一对（随机钥匙号、随机种子）。
  static Future<MoMinisignSecretKey> generate({Random? random}) async {
    final r = random ?? Random.secure();
    final keyId = Uint8List.fromList(List.generate(8, (_) => r.nextInt(256)));
    final seed = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
    final pair = await _ed.newKeyPairFromSeed(seed);
    final pk = (await pair.extractPublicKey()).bytes;
    return MoMinisignSecretKey(keyId, seed, Uint8List.fromList(pk));
  }

  /// 不加密的 minisign 私钥文件。
  Future<String> toFileText() async {
    final sk = [...seed, ...publicKey];
    final checksum = await _blake2b([..._edTag, ...keyId, ...sk], 32);
    final bytes = [
      ..._edTag, 0, 0, ...ascii.encode('B2'), //
      ...List.filled(32, 0), ...List.filled(8, 0), ...List.filled(8, 0),
      ...keyId, ...sk, ...checksum,
    ];
    return 'untrusted comment: minisign secret key (unencrypted, 摩多发布用，不进仓库)\n${base64.encode(bytes)}\n';
  }

  static Future<MoMinisignSecretKey> parse(String text) async {
    final line = _lines(text).firstWhere((l) => !l.startsWith('untrusted comment:'),
        orElse: () => throw const MoMinisignException('私钥里没有 base64 那一行'));
    final b = _b64(line);
    if (b.length != 158 || b[0] != 0x45 || b[1] != 0x64) throw const MoMinisignException('不是 minisign 的 Ed25519 私钥');
    if (b[2] != 0 || b[3] != 0) throw const MoMinisignException('私钥加了密，这个工具只读不加密的');
    final keyId = Uint8List.fromList(b.sublist(54, 62));
    final sk = b.sublist(62, 126);
    final checksum = b.sublist(126, 158);
    final want = await _blake2b([..._edTag, ...keyId, ...sk], 32);
    if (!_eq(checksum, want)) throw const MoMinisignException('私钥的校验和不对');
    final key = MoMinisignSecretKey(keyId, Uint8List.fromList(sk.sublist(0, 32)), Uint8List.fromList(sk.sublist(32)));
    final pair = await _ed.newKeyPairFromSeed(key.seed);
    if (!_eq((await pair.extractPublicKey()).bytes, key.publicKey)) throw const MoMinisignException('私钥和里面的公钥对不上');
    return key;
  }

  /// 给 [message] 签名，返回签名文件全文。[trustedComment] 会一起被签（别写换行）。
  Future<String> sign(List<int> message, {required String trustedComment, String untrustedComment = 'signature from minisign secret key'}) async {
    if (trustedComment.contains('\n')) throw ArgumentError('trustedComment 不能有换行');
    final pair = await _ed.newKeyPairFromSeed(seed);
    final digest = await _blake2b(message, 64);
    final sig = (await _ed.sign(digest, keyPair: pair)).bytes;
    final global = (await _ed.sign([...sig, ...utf8.encode(trustedComment)], keyPair: pair)).bytes;
    return 'untrusted comment: $untrustedComment\n'
        '${base64.encode([...ascii.encode('ED'), ...keyId, ...sig])}\n'
        'trusted comment: $trustedComment\n'
        '${base64.encode(global)}\n';
  }
}

/// 验 [message] 的签名文件 [signatureText]；过了返回受信任的注释，不过抛 [MoMinisignException]。
Future<String> moMinisignVerify(List<int> message, String signatureText, MoMinisignPublicKey key) async {
  final lines = _lines(signatureText);
  if (lines.length < 4 || !lines[0].startsWith('untrusted comment:') || !lines[2].startsWith('trusted comment: ')) {
    throw const MoMinisignException('签名文件的格式不对');
  }
  final sigBytes = _b64(lines[1]);
  if (sigBytes.length != 74) throw const MoMinisignException('签名的长度不对');
  final alg = ascii.decode(sigBytes.sublist(0, 2), allowInvalid: true);
  if (alg != 'ED' && alg != 'Ed') throw const MoMinisignException('不认识的签名算法');
  if (!_eq(sigBytes.sublist(2, 10), key.keyId)) throw const MoMinisignException('签名用的不是这把钥匙');
  final sig = sigBytes.sublist(10, 74);
  final pk = SimplePublicKey(key.publicKey, type: KeyPairType.ed25519);
  final signed = alg == 'ED' ? await _blake2b(message, 64) : message;
  if (!await _ed.verify(signed, signature: Signature(sig, publicKey: pk))) throw const MoMinisignException('签名不对');
  final trusted = lines[2].substring('trusted comment: '.length);
  final global = _b64(lines[3]);
  if (global.length != 64 ||
      !await _ed.verify([...sig, ...utf8.encode(trusted)], signature: Signature(global, publicKey: pk))) {
    throw const MoMinisignException('受信任的注释被改过');
  }
  return trusted;
}

const _edTag = [0x45, 0x64]; // "Ed"

Future<List<int>> _blake2b(List<int> data, int length) async =>
    (await DartBlake2b(hashLengthInBytes: length).hash(data)).bytes;

List<String> _lines(String text) => [for (final l in const LineSplitter().convert(text)) if (l.trim().isNotEmpty) l.trimRight()];

List<int> _b64(String line) {
  try {
    return base64.decode(line.trim());
  } on FormatException {
    throw const MoMinisignException('base64 解不开');
  }
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

String _hexLe(List<int> b) => [for (final x in b.reversed) x.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
