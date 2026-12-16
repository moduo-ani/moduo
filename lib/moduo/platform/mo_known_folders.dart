import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'mo_profile.dart';

/// Windows 的「图片」文件夹（用户可能把它挪到别的盘，所以问系统，不拼路径）。
/// 拿不到时退回 `%USERPROFILE%\Pictures`；不是 Windows 返回 null。
String? moWindowsPicturesDirectory() {
  if (kIsWeb || !Platform.isWindows) return null;
  try {
    final path = _knownFolderPath(_picturesFolderId);
    if (path != null && path.isNotEmpty) return path;
  } catch (e) {
    debugPrint('[MoKnownFolders] 读取「图片」文件夹失败: $e');
  }
  final profile = Platform.environment['USERPROFILE'];
  if (profile == null || profile.isEmpty) return null;
  return p.join(profile, 'Pictures');
}

/// 截图默认保存目录：`图片\Moduo`（从「下载」改过来，
/// 截图不再混进下载的文件里）。`MODUO_PROFILE` 下是 `图片\Moduo-<配置名>`。
String? moDefaultScreenshotDirectory() {
  final pictures = moWindowsPicturesDirectory();
  return pictures == null ? null : p.join(pictures, MoProfile.suffixed('Moduo'));
}

// FOLDERID_Pictures = {33E28130-4E1E-4676-835A-98395C3BC3BB}
const List<int> _picturesFolderId = <int>[
  0x30, 0x81, 0xE2, 0x33, // Data1（小端）
  0x1E, 0x4E, // Data2
  0x76, 0x46, // Data3
  0x83, 0x5A, 0x98, 0x39, 0x5C, 0x3B, 0xC3, 0xBB, // Data4
];

typedef _SHGetKnownFolderPathNative = Int32 Function(
  Pointer<Uint8> rfid,
  Uint32 flags,
  IntPtr token,
  Pointer<Pointer<Utf16>> path,
);
typedef _SHGetKnownFolderPathDart = int Function(
  Pointer<Uint8> rfid,
  int flags,
  int token,
  Pointer<Pointer<Utf16>> path,
);
typedef _CoTaskMemFreeNative = Void Function(Pointer<Void> pv);
typedef _CoTaskMemFreeDart = void Function(Pointer<Void> pv);

String? _knownFolderPath(List<int> guidBytes) {
  final shell32 = DynamicLibrary.open('shell32.dll');
  final ole32 = DynamicLibrary.open('ole32.dll');
  final getPath = shell32.lookupFunction<_SHGetKnownFolderPathNative,
      _SHGetKnownFolderPathDart>('SHGetKnownFolderPath');
  final free = ole32
      .lookupFunction<_CoTaskMemFreeNative, _CoTaskMemFreeDart>('CoTaskMemFree');
  final guid = calloc<Uint8>(16);
  final out = calloc<Pointer<Utf16>>();
  try {
    for (var i = 0; i < 16; i++) {
      guid[i] = guidBytes[i];
    }
    final hr = getPath(guid, 0, 0, out);
    if (hr != 0 || out.value == nullptr) return null;
    final path = out.value.toDartString();
    free(out.value.cast());
    return path;
  } finally {
    calloc.free(guid);
    calloc.free(out);
  }
}
