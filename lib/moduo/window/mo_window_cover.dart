import 'dart:ffi';
import 'dart:io' show Platform, pid;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// 摩多的窗口现在是不是一点都看不见：最小化了、在别的虚拟桌面上、整个被别的窗口挡住。一直在动的东西据此停下。
///
/// 系统不会告诉 Flutter 窗口被挡住了，所以自己问一次：从摩多往上一个一个窗口看，把它们的范围从摩多的范围里减掉，
/// 减光了就是全挡住。只读窗口的位置和样式，不装钩子。半透明的、鼠标能穿过去的窗口（各种悬浮层）不算挡。
/// 问不到时算看得见。
abstract final class MoWindowCover {
  @visibleForTesting
  static bool Function()? debugCovered;

  static bool covered() {
    final f = debugCovered;
    if (f != null) return f();
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      return (_api ??= _Api()).covered();
    } catch (e) {
      debugPrint('[MoWindowCover] 问不到窗口的位置：${e.runtimeType}');
      return false;
    }
  }

  @visibleForTesting
  static bool Function()? debugAnimationsOff;

  /// 系统设置里关了动画效果（`SPI_GETCLIENTAREAANIMATION`）。Flutter 在 Windows 上不报这个，自己问。
  static bool animationsOff() {
    final f = debugAnimationsOff;
    if (f != null) return f();
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      return (_api ??= _Api()).animationsOff();
    } catch (_) {
      return false;
    }
  }

  static _Api? _api;
}

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

class _Api {
  _Api();

  static const int _gwHwndPrev = 3;
  static const int _gwlExStyle = -20;
  static const int _exTransparent = 0x20, _exLayered = 0x80000, _exNoRedirection = 0x200000;
  static const int _dwmExtendedFrameBounds = 9, _dwmCloaked = 14;
  static const int _rgnDiff = 4, _nullRegion = 1;
  static const int _spiClientAreaAnimation = 0x1042;

  /// 往上最多看这么多个窗口。
  static const int _maxWindows = 400;

  final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
  final DynamicLibrary _gdi32 = DynamicLibrary.open('gdi32.dll');
  final DynamicLibrary _dwm = DynamicLibrary.open('dwmapi.dll');

  late final int Function(int, int, Pointer<Utf16>, Pointer<Utf16>) _findWindowEx = _user32
      .lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>), int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
  late final int Function(int, Pointer<Uint32>) _threadProcessId =
      _user32.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
  late final int Function(int) _isWindow = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');
  late final int Function(int) _isVisible = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindowVisible');
  late final int Function(int) _isIconic = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
  late final int Function(int, int) _getWindow = _user32.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('GetWindow');
  late final int Function(int, int) _getLong = _user32.lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>('GetWindowLongPtrW');
  late final int Function(int, Pointer<_Rect>) _windowRect =
      _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetWindowRect');
  late final int Function(int, int, int, int) _createRgn =
      _gdi32.lookupFunction<IntPtr Function(Int32, Int32, Int32, Int32), int Function(int, int, int, int)>('CreateRectRgn');
  late final int Function(int, int, int, int) _combineRgn =
      _gdi32.lookupFunction<Int32 Function(IntPtr, IntPtr, IntPtr, Int32), int Function(int, int, int, int)>('CombineRgn');
  late final int Function(int) _deleteObject = _gdi32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');
  late final int Function(int, int, Pointer<Void>, int) _dwmGet = _dwm
      .lookupFunction<Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32), int Function(int, int, Pointer<Void>, int)>('DwmGetWindowAttribute');

  late final int Function(int, int, Pointer<Void>, int) _systemParameters = _user32
      .lookupFunction<Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32), int Function(int, int, Pointer<Void>, int)>('SystemParametersInfoW');

  bool animationsOff() {
    final on = calloc<Int32>();
    try {
      return _systemParameters(_spiClientAreaAnimation, 0, on.cast(), 0) != 0 && on.value == 0;
    } finally {
      calloc.free(on);
    }
  }

  int _hwnd = 0;

  int _mine() {
    if (_hwnd != 0 && _isWindow(_hwnd) != 0) return _hwnd;
    final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final owner = calloc<Uint32>();
    try {
      var h = 0;
      for (var i = 0; i < 64; i++) {
        h = _findWindowEx(0, h, cls, nullptr);
        if (h == 0) break;
        _threadProcessId(h, owner);
        if (owner.value == pid) return _hwnd = h;
      }
      return _hwnd = 0;
    } finally {
      calloc.free(cls);
      calloc.free(owner);
    }
  }

  bool _cloaked(int h, Pointer<Uint32> out) => _dwmGet(h, _dwmCloaked, out.cast(), 4) == 0 && out.value != 0;

  bool covered() {
    final me = _mine();
    if (me == 0) return false;
    final rect = calloc<_Rect>();
    final flag = calloc<Uint32>();
    var left = 0;
    try {
      if (_isVisible(me) == 0 || _isIconic(me) != 0 || _cloaked(me, flag)) return true;
      if (_dwmGet(me, _dwmExtendedFrameBounds, rect.cast(), sizeOf<_Rect>()) != 0 && _windowRect(me, rect) == 0) return false;
      left = _createRgn(rect.ref.left, rect.ref.top, rect.ref.right, rect.ref.bottom);
      var h = _getWindow(me, _gwHwndPrev);
      for (var i = 0; h != 0 && i < _maxWindows; i++, h = _getWindow(h, _gwHwndPrev)) {
        if (_isVisible(h) == 0 || _isIconic(h) != 0) continue;
        if (_getLong(h, _gwlExStyle) & (_exTransparent | _exLayered | _exNoRedirection) != 0) continue;
        if (_cloaked(h, flag)) continue;
        if (_dwmGet(h, _dwmExtendedFrameBounds, rect.cast(), sizeOf<_Rect>()) != 0) continue;
        final r = _createRgn(rect.ref.left, rect.ref.top, rect.ref.right, rect.ref.bottom);
        final kind = _combineRgn(left, left, r, _rgnDiff);
        _deleteObject(r);
        if (kind == _nullRegion) return true;
      }
      return false;
    } finally {
      if (left != 0) _deleteObject(left);
      calloc.free(rect);
      calloc.free(flag);
    }
  }
}
