import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// 盘的种类（Windows `GetDriveTypeW`）。
enum MoDriveKind { unknown, removable, fixed, remote, cdrom, ramdisk }

/// 本机路径所在的盘：卷序列号（换了一块盘就变）和种类（网络映射盘、可移动盘）。只调系统接口问一下，不读文件内容。
/// 不是 Windows、或者问不到时返回 null（[MoDriveKind.unknown]）。
abstract final class MoVolumeInfo {
  static final DynamicLibrary? _k32 = Platform.isWindows ? DynamicLibrary.open('kernel32.dll') : null;

  static final int Function(Pointer<Utf16>, Pointer<Utf16>, int)? _volumePathName = _k32
      ?.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32), int Function(Pointer<Utf16>, Pointer<Utf16>, int)>(
          'GetVolumePathNameW');

  static final int Function(Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>,
          Pointer<Utf16>, int)? _volumeInformation =
      _k32?.lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>,
              Uint32),
          int Function(Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>,
              int)>('GetVolumeInformationW');

  static final int Function(Pointer<Utf16>)? _driveType =
      _k32?.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetDriveTypeW');

  /// 路径所在卷的根（`D:\`、`\\nas\share\`）；问不到时 null。
  static String? volumeRoot(String path) {
    final f = _volumePathName;
    if (f == null) return null;
    final p = path.toNativeUtf16();
    final buf = calloc<Uint16>(1024).cast<Utf16>();
    try {
      return f(p, buf, 1024) == 0 ? null : buf.toDartString();
    } catch (_) {
      return null;
    } finally {
      calloc.free(p);
      calloc.free(buf);
    }
  }

  /// 卷序列号；问不到（盘不在、不是 Windows）时 null。
  static int? serialOf(String path) {
    final f = _volumeInformation;
    final root = volumeRoot(path);
    if (f == null || root == null) return null;
    final r = root.toNativeUtf16();
    final serial = calloc<Uint32>();
    try {
      final ok = f(r, nullptr, 0, serial, nullptr, nullptr, nullptr, 0);
      return ok == 0 ? null : serial.value;
    } catch (_) {
      return null;
    } finally {
      calloc.free(r);
      calloc.free(serial);
    }
  }

  /// 盘的种类。UNC 路径（`\\nas\share`）一律当网络盘。
  static MoDriveKind kindOf(String path) {
    if (path.startsWith(r'\\') || path.startsWith('//')) return MoDriveKind.remote;
    final f = _driveType;
    final root = volumeRoot(path);
    if (f == null || root == null) return MoDriveKind.unknown;
    final r = root.toNativeUtf16();
    try {
      return switch (f(r)) {
        2 => MoDriveKind.removable,
        3 => MoDriveKind.fixed,
        4 => MoDriveKind.remote,
        5 => MoDriveKind.cdrom,
        6 => MoDriveKind.ramdisk,
        _ => MoDriveKind.unknown,
      };
    } catch (_) {
      return MoDriveKind.unknown;
    } finally {
      calloc.free(r);
    }
  }
}
