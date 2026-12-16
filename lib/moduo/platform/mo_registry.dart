import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 读「Internet 设置」里的代理那几项（HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings），直接调
/// 系统接口，拼成和 `reg query` 一样格式的几行文字，原来解析 `reg query` 输出的代码照用。以前启动时
/// 底座和摩多各起一次 `reg`（还经过 cmd），每次 25～35 毫秒，都在第一帧之前。读不到时返回 null，调用方照原样起 `reg`。
String? moInternetSettingsRegText() {
  if (kIsWeb || !Platform.isWindows) return null;
  try {
    final lines = <String>[];
    final enable = _readDword('ProxyEnable');
    if (enable != null) lines.add('    ProxyEnable    REG_DWORD    0x${enable.toRadixString(16)}');
    for (final name in const ['ProxyServer', 'ProxyOverride', 'AutoConfigURL']) {
      final v = _readString(name);
      if (v != null && v.isNotEmpty) lines.add('    $name    REG_SZ    $v');
    }
    return '${lines.join('\r\n')}\r\n';
  } catch (e) {
    debugPrint('[MoRegistry] 读代理设置失败: ${e.runtimeType}');
    return null;
  }
}

const _subKey = r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
const _hkcu = 0x80000001;
const _rrfRtDword = 0x00000010;
const _rrfRtSz = 0x00000002;
const _errorSuccess = 0;
const _errorMoreData = 234;

typedef _RegGetValueNative = Int32 Function(
    IntPtr hkey, Pointer<Utf16> subKey, Pointer<Utf16> value, Uint32 flags, Pointer<Uint32> type, Pointer<Void> data, Pointer<Uint32> size);
typedef _RegGetValueDart = int Function(
    int hkey, Pointer<Utf16> subKey, Pointer<Utf16> value, int flags, Pointer<Uint32> type, Pointer<Void> data, Pointer<Uint32> size);

_RegGetValueDart? _fn;
_RegGetValueDart get _regGetValue =>
    _fn ??= DynamicLibrary.open('advapi32.dll').lookupFunction<_RegGetValueNative, _RegGetValueDart>('RegGetValueW');

int? _readDword(String name) {
  final sub = _subKey.toNativeUtf16();
  final value = name.toNativeUtf16();
  final data = calloc<Uint32>();
  final size = calloc<Uint32>()..value = 4;
  try {
    final r = _regGetValue(_hkcu, sub, value, _rrfRtDword, nullptr, data.cast(), size);
    return r == _errorSuccess ? data.value : null;
  } finally {
    calloc
      ..free(sub)
      ..free(value)
      ..free(data)
      ..free(size);
  }
}

String? _readString(String name) {
  final sub = _subKey.toNativeUtf16();
  final value = name.toNativeUtf16();
  final size = calloc<Uint32>();
  try {
    var r = _regGetValue(_hkcu, sub, value, _rrfRtSz, nullptr, nullptr, size);
    if (r != _errorSuccess && r != _errorMoreData) return null;
    for (var attempt = 0; attempt < 3; attempt++) {
      final bytes = size.value + 2;
      final buf = calloc<Uint8>(bytes);
      try {
        size.value = bytes;
        r = _regGetValue(_hkcu, sub, value, _rrfRtSz, nullptr, buf.cast(), size);
        if (r == _errorMoreData) continue;
        if (r != _errorSuccess) return null;
        return buf.cast<Utf16>().toDartString();
      } finally {
        calloc.free(buf);
      }
    }
    return null;
  } finally {
    calloc
      ..free(sub)
      ..free(value)
      ..free(size);
  }
}
