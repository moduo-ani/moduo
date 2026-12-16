import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Windows 数据保护 API（DPAPI）的最小封装：`CryptProtectData` /
/// `CryptUnprotectData`，按「当前 Windows 用户」加密。
///
/// 加密结果只有同一台机器上的同一个 Windows 用户能解开（系统用该用户的
/// 登录凭据派生的主密钥加密）；把文件拷到别的机器或别的用户下解不开。
/// [entropy] 是附加的「盐」，解密时必须给同样的值，摩多用它把每条密文
/// 绑定到自己的键名上，防止密文被挪到别的键下使用。
///
/// 只在 Windows 上可用；其他平台调用会抛 [UnsupportedError]。
class MoDpapi {
  MoDpapi._();

  static const int _cryptProtectUiForbidden = 0x1;

  static bool get isSupported => Platform.isWindows;

  static Uint8List protect(Uint8List plain, {Uint8List? entropy}) =>
      _run(plain, entropy, encrypt: true);

  static Uint8List unprotect(Uint8List sealed, {Uint8List? entropy}) =>
      _run(sealed, entropy, encrypt: false);

  static Uint8List _run(
    Uint8List input,
    Uint8List? entropy, {
    required bool encrypt,
  }) {
    if (!isSupported) {
      throw UnsupportedError('DPAPI 只在 Windows 上可用');
    }
    final api = _api;
    final inBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    final entropyBlob = entropy == null ? nullptr : calloc<_DataBlob>();
    Pointer<Uint8> inData = nullptr;
    Pointer<Uint8> entropyData = nullptr;
    try {
      inData = calloc<Uint8>(input.isEmpty ? 1 : input.length);
      inData.asTypedList(input.length).setAll(0, input);
      inBlob.ref
        ..cbData = input.length
        ..pbData = inData;
      if (entropy != null) {
        entropyData = calloc<Uint8>(entropy.isEmpty ? 1 : entropy.length);
        entropyData.asTypedList(entropy.length).setAll(0, entropy);
        entropyBlob.ref
          ..cbData = entropy.length
          ..pbData = entropyData;
      }
      final ok = encrypt
          ? api.protect(inBlob, nullptr, entropyBlob, nullptr, nullptr,
              _cryptProtectUiForbidden, outBlob)
          : api.unprotect(inBlob, nullptr, entropyBlob, nullptr, nullptr,
              _cryptProtectUiForbidden, outBlob);
      if (ok == 0) {
        final error = api.getLastError();
        throw MoDpapiException(
          encrypt ? 'CryptProtectData' : 'CryptUnprotectData',
          error,
        );
      }
      try {
        final length = outBlob.ref.cbData;
        return Uint8List.fromList(outBlob.ref.pbData.asTypedList(length));
      } finally {
        api.localFree(outBlob.ref.pbData.cast());
      }
    } finally {
      // 明文缓冲区先清零再释放，少留一点在进程堆里。
      if (inData != nullptr) {
        inData.asTypedList(input.length).fillRange(0, input.length, 0);
        calloc.free(inData);
      }
      if (entropyData != nullptr) calloc.free(entropyData);
      if (entropyBlob != nullptr) calloc.free(entropyBlob);
      calloc.free(inBlob);
      calloc.free(outBlob);
    }
  }

  static _DpapiApi? _cachedApi;
  static _DpapiApi get _api => _cachedApi ??= _DpapiApi();
}

class MoDpapiException implements Exception {
  MoDpapiException(this.function, this.errorCode);

  final String function;
  final int errorCode;

  @override
  String toString() =>
      'MoDpapiException: $function 失败 (GetLastError=$errorCode)';
}

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptDataNative = Int32 Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Void> description,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  Uint32 flags,
  Pointer<_DataBlob> dataOut,
);
typedef _CryptDataDart = int Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Void> description,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  int flags,
  Pointer<_DataBlob> dataOut,
);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> mem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> mem);
typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

class _DpapiApi {
  _DpapiApi() {
    final crypt32 = DynamicLibrary.open('crypt32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    protect = crypt32
        .lookupFunction<_CryptDataNative, _CryptDataDart>('CryptProtectData');
    unprotect = crypt32.lookupFunction<_CryptDataNative, _CryptDataDart>(
        'CryptUnprotectData');
    localFree =
        kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
    getLastError = kernel32
        .lookupFunction<_GetLastErrorNative, _GetLastErrorDart>('GetLastError');
  }

  late final _CryptDataDart protect;
  late final _CryptDataDart unprotect;
  late final _LocalFreeDart localFree;
  late final _GetLastErrorDart getLastError;
}
