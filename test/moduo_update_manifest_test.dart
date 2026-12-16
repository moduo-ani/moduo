// 更新清单的签名：签名对的能验过；改一个字节、换一个文件、用别的钥匙签的都验不过。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/update/mo_minisign.dart';
import 'package:nipaplay/moduo/update/mo_update_manifest.dart';

void main() {
  late MoMinisignSecretKey sk;
  late MoMinisignSecretKey other;
  late MoUpdateManifest m;
  late List<int> bytes;
  late String sig;

  setUpAll(() async {
    sk = await MoMinisignSecretKey.generate();
    other = await MoMinisignSecretKey.generate();
  });
  setUp(() async {
    m = MoUpdateManifest(
      version: '0.2.0',
      build: 7,
      publishedAt: DateTime.utc(2026, 12, 6, 8),
      notes: '测试',
      files: const [
        MoUpdateFile(path: 'Moduo.exe', size: 10, sha256: 'aa'),
        MoUpdateFile(path: 'data/app.so', size: 20, sha256: 'bb'),
      ],
    );
    bytes = utf8.encode(m.toJsonText());
    sig = await sk.sign(bytes, trustedComment: m.trustedComment);
  });

  Future<Object?> verify(List<int> b, String s, MoMinisignPublicKey k) async {
    try {
      return await MoUpdateManifest.verifyAndParse(b, s, k);
    } on MoMinisignException catch (e) {
      return e;
    }
  }

  test('签名对的能验过，内容原样读回来', () async {
    final r = await verify(bytes, sig, sk.public);
    expect(r, isA<MoUpdateManifest>());
    final got = r! as MoUpdateManifest;
    expect([got.version, got.build, got.files.length, got.files[1].path], ['0.2.0', 7, 2, 'data/app.so']);
  });

  test('清单改一个字节：验不过', () async {
    for (final i in [0, bytes.length ~/ 2, bytes.length - 2]) {
      final b = List<int>.of(bytes);
      b[i] ^= 0x01;
      expect(await verify(b, sig, sk.public), isA<MoMinisignException>(), reason: '第 $i 个字节');
    }
  });

  test('换一个文件的 sha256（别的内容）：验不过', () async {
    final swapped = MoUpdateManifest(version: m.version, build: m.build, publishedAt: m.publishedAt, notes: m.notes, files: const [
      MoUpdateFile(path: 'Moduo.exe', size: 10, sha256: 'cc'),
      MoUpdateFile(path: 'data/app.so', size: 20, sha256: 'bb'),
    ]);
    expect(await verify(utf8.encode(swapped.toJsonText()), sig, sk.public), isA<MoMinisignException>());
  });

  test('别的钥匙签的：验不过（钥匙号对不上；钥匙号改成一样也验不过）', () async {
    final otherSig = await other.sign(bytes, trustedComment: m.trustedComment);
    expect(((await verify(bytes, otherSig, sk.public))! as MoMinisignException).message, contains('不是这把钥匙'));
    // 把别的钥匙签的签名里的钥匙号改成这把的：照样验不过
    final lines = const LineSplitter().convert(otherSig);
    final raw = base64.decode(lines[1]);
    raw.setRange(2, 10, sk.public.keyId);
    lines[1] = base64.encode(raw);
    expect(((await verify(bytes, lines.join('\n'), sk.public))! as MoMinisignException).message, contains('签名不对'));
  });

  test('受信任注释被改、或者拿别的版本的签名配这份清单：验不过', () async {
    final tampered = sig.replaceFirst('build:7', 'build:8');
    expect(((await verify(bytes, tampered, sk.public))! as MoMinisignException).message, contains('受信任的注释被改过'));
    final wrongComment = await sk.sign(bytes, trustedComment: 'moduo version:0.1.0 build:1');
    expect(((await verify(bytes, wrongComment, sk.public))! as MoMinisignException).message, contains('对不上'));
  });

  test('公钥、私钥文件写出去再读回来一样；私钥校验和不对时读不进', () async {
    final pub = MoMinisignPublicKey.parse(sk.public.toFileText());
    expect(pub.keyId, sk.keyId);
    expect(pub.publicKey, sk.publicKey);
    expect(MoMinisignPublicKey.parse(sk.public.base64Line).keyIdHex, sk.public.keyIdHex, reason: '只给 base64 那一行也行');
    final text = await sk.toFileText();
    final back = await MoMinisignSecretKey.parse(text);
    expect(await verify(bytes, await back.sign(bytes, trustedComment: m.trustedComment), sk.public), isA<MoUpdateManifest>());
    final lines = const LineSplitter().convert(text);
    final raw = base64.decode(lines[1]);
    raw[100] ^= 1;
    await expectLater(MoMinisignSecretKey.parse('${lines[0]}\n${base64.encode(raw)}'), throwsA(isA<MoMinisignException>()));
  });

  test('坏格式：缺行、base64 解不开、算法不认识，都抛 MoMinisignException 不崩', () async {
    final lines = const LineSplitter().convert(sig);
    final raw = base64.decode(lines[1]);
    raw[0] = 0x58; // 算法标记改成 "XD"
    lines[1] = base64.encode(raw);
    final badAlg = lines.join('\n');
    for (final s in ['', 'untrusted comment: x\n', 'untrusted comment: x\n!!!\ntrusted comment: y\nzz', badAlg]) {
      expect(await verify(bytes, s, sk.public), isA<MoMinisignException>(), reason: s);
    }
    expect(() => MoMinisignPublicKey.parse('nothing'), throwsA(isA<MoMinisignException>()));
  });
}
