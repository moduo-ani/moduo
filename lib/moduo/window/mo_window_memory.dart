import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// 记住主窗口的大小、位置和是否最大化。
///
/// 窗口移动、改大小、最大化或还原后半秒保存一次，关窗口时再保存一次；全屏和
/// 最小化时不记。最大化时记的是还原后的位置和大小，再加一个「最大化」标记。
/// 启动时（设置里「启动时窗口状态」是「记住上次」，这是默认值）恢复；保存的
/// 位置已经不在任何显示器范围内（比如拔掉了副屏）就回到默认。
///
/// 存在 `shared_preferences.json` 的 `moduo_window_bounds`：
/// `{"x":..,"y":..,"w":..,"h":..,"maximized":bool}`（window_manager 的逻辑坐标）。
class MoWindowMemory with WindowListener {
  MoWindowMemory._();

  static final MoWindowMemory instance = MoWindowMemory._();

  static const String storageKey = 'moduo_window_bounds';

  /// 没有记录或记录无效时的默认窗口大小。
  static const Size defaultSize = Size(1280, 800);

  bool _installed = false;
  Timer? _debounce;
  Rect? _lastNormalBounds;

  /// 开始跟踪窗口变化。可以重复调用。
  void install() {
    if (_installed) return;
    _installed = true;
    windowManager.addListener(this);
  }

  /// 显示时要不要最大化：上次是最大化的（[restore]），或者设置里「启动时窗口状态」是最大化。窗口藏着的时候不能先最大化
  /// （Windows 的最大化会顺手把窗口显示出来，那时第一帧还没画好），留到 [showMain] 显示的那一刻再做。
  static bool pendingMaximize = false;

  /// 显示主窗口（启动时、托盘的「打开摩多」、再开一次摩多时）：要最大化的这时最大化（最大化本身就会显示窗口），否则照常显示。
  static Future<void> showMain() async {
    if (pendingMaximize) {
      pendingMaximize = false;
      await windowManager.maximize();
    }
    await windowManager.show();
  }

  /// 启动时恢复上次的窗口（窗口还藏着）。成功返回 true；没有记录或位置无效返回 false，由调用方按默认处理。上次是最大化的：
  /// 先放到还原后的位置和大小，最大化留到显示的时候（[pendingMaximize]）。
  static Future<bool> restore({required double devicePixelRatio}) async {
    final saved = await load();
    if (saved == null) return false;
    List<Rect> rects;
    try {
      rects = await displayRects(devicePixelRatio);
    } catch (e) {
      debugPrint('[MoWindowMemory] 读取显示器失败: $e');
      return false;
    }
    if (!moWindowRectIsVisible(saved.bounds, rects)) {
      debugPrint('[MoWindowMemory] 上次的位置不在任何显示器上，用默认位置');
      return false;
    }
    await windowManager.setBounds(saved.bounds);
    instance._lastNormalBounds = saved.bounds;
    if (saved.maximized) pendingMaximize = true;
    return true;
  }

  /// 冷启动：启动时先不问显示器，直接用上次的位置（和别的窗口设置一起发出去，不等回音），记下来；显示以后再用
  /// [onScreen] 查一次，不在任何显示器上时调用方挪到默认位置。上次是最大化的照 [restore] 的规矩留到显示时。
  static void noteRestored(MoSavedWindow saved) {
    instance._lastNormalBounds = saved.bounds;
    if (saved.maximized) pendingMaximize = true;
  }

  /// [bounds] 在不在某个显示器上（读不到显示器时当作在）。
  static Future<bool> onScreen(Rect bounds, double devicePixelRatio) async {
    try {
      return moWindowRectIsVisible(bounds, await displayRects(devicePixelRatio));
    } catch (e) {
      debugPrint('[MoWindowMemory] 读取显示器失败: $e');
      return true;
    }
  }

  static Future<MoSavedWindow?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return MoSavedWindow.decode(prefs.getString(storageKey));
    } catch (_) {
      return null;
    }
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(saveNow());
    });
  }

  /// 立刻保存当前窗口（全屏、最小化时不保存）。
  Future<void> saveNow() async {
    try {
      if (await windowManager.isFullScreen()) return;
      if (await windowManager.isMinimized()) return;
      final maximized = await windowManager.isMaximized();
      if (!maximized) {
        _lastNormalBounds = await windowManager.getBounds();
      }
      final bounds = _lastNormalBounds ??
          (await load())?.bounds ??
          await windowManager.getBounds();
      if (bounds.width < 100 || bounds.height < 100) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        MoSavedWindow(bounds: bounds, maximized: maximized).encode(),
      );
    } catch (e) {
      debugPrint('[MoWindowMemory] 保存窗口失败: $e');
    }
  }

  @override
  void onWindowResized() => _scheduleSave();

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowMove() => _scheduleSave();

  /// 窗口失去焦点时也存一次（切到别的程序、点托盘菜单退出之前）。
  @override
  void onWindowBlur() => _scheduleSave();

  @override
  void onWindowMoved() => _scheduleSave();

  @override
  void onWindowMaximize() => _scheduleSave();

  @override
  void onWindowUnmaximize() => _scheduleSave();

  @override
  void onWindowClose() {
    _debounce?.cancel();
    unawaited(saveNow());
  }

  /// 各显示器的工作区（去掉任务栏，window_manager 的逻辑坐标）。
  static Future<List<Rect>> displayRects(double devicePixelRatio) async {
    const channel = MethodChannel('dev.leanflutter.plugins/screen_retriever');
    final result = await channel.invokeMapMethod<String, dynamic>(
      'getAllDisplays',
      <String, dynamic>{'devicePixelRatio': devicePixelRatio},
    );
    final list = (result?['displays'] as List?) ?? const [];
    return <Rect>[
      for (final value in list)
        () {
          final display =
              Display.fromJson(Map<String, dynamic>.from(value as Map));
          final origin = display.visiblePosition ?? Offset.zero;
          final size = display.visibleSize ?? display.size;
          return origin & size;
        }(),
    ];
  }
}

@immutable
class MoSavedWindow {
  const MoSavedWindow({required this.bounds, required this.maximized});

  final Rect bounds;
  final bool maximized;

  String encode() => jsonEncode(<String, Object>{
        'x': bounds.left,
        'y': bounds.top,
        'w': bounds.width,
        'h': bounds.height,
        'maximized': maximized,
      });

  static MoSavedWindow? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      double? n(Object? v) => v is num ? v.toDouble() : null;
      final x = n(map['x']), y = n(map['y']), w = n(map['w']), h = n(map['h']);
      if (x == null || y == null || w == null || h == null) return null;
      if (w < 100 || h < 100) return null;
      return MoSavedWindow(
        bounds: Rect.fromLTWH(x, y, w, h),
        maximized: map['maximized'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// 保存的窗口还能不能用：窗口顶部标题栏那一条（高 40）和某个显示器的可见
/// 区域重叠至少 120 × 24，用户才拖得到它。
bool moWindowRectIsVisible(Rect window, List<Rect> displays) {
  if (window.width <= 0 || window.height <= 0) return false;
  final titleBar = Rect.fromLTWH(window.left, window.top, window.width, 40);
  for (final display in displays) {
    final overlap = titleBar.intersect(display);
    if (overlap.width >= 120 && overlap.height >= 24) return true;
  }
  return false;
}
