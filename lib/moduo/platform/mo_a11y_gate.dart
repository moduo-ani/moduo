import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:nipaplay/moduo/platform/mo_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 无障碍语义树的总闸。
///
/// Flutter 3.44.6 的已知毛病：框架有时把一整棵没有父节点的语义子树发给引擎（我们这里是进出播放层、整页换掉的那一刻），
/// 引擎的 AXTree 收不下以后不复原，读屏、输入法这类客户端再经 UIA / MSAA 来查窗口就读空指针、整个摩多崩掉
/// （flutter/flutter#193588、#192180、#175041；框架修复 #193372、引擎修复 #195448 都不在 3.44.6 里）。
/// 用户机器上平常就有客户端在问摩多的窗口（`logs\semantics.log` 里启动就「变成 开」）。
///
/// 所以平常把整个应用包在 [ExcludeSemantics] 里，引擎那边的树只剩一个根节点，没有能失败的更新。三种情况才交出去：
/// - 测试配置（设了 `MODUO_PROFILE`）：自动化测试靠语义树点名字；
/// - 系统报告开着读屏（`SPI_GETSCREENREADER`；讲述人不设这个标志）；
/// - 设置 › 外观 › 读屏支持（偏好 [prefKey]，默认关），改了马上生效。
///
/// 环境变量 [envVariable]：`1` 一律交出、`0` 一律不交（relcheck 在测试配置下查「默认配置只有根节点」用）。
abstract final class MoA11y {
  static const String prefKey = 'moduo_screen_reader_support';
  static const String envVariable = 'MODUO_A11Y';

  /// 现在交不交出语义树。
  static final ValueNotifier<bool> exposed = ValueNotifier<bool>(false);

  static bool _userOn = false;
  static bool _screenReader = false;

  /// 设置里的开关。
  static bool get userOn => _userOn;

  /// 测试里替换系统读屏的查法。
  @visibleForTesting
  static bool Function()? debugScreenReader;

  /// 测试里替换环境变量（null 是照真的环境变量）。
  @visibleForTesting
  static Map<String, String>? debugEnvironment;

  static Map<String, String> get _env => debugEnvironment ?? (kIsWeb ? const {} : Platform.environment);

  /// 启动时读一次（`runApp` 之前）。
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _userOn = prefs.getBool(prefKey) ?? false;
    } catch (_) {
      _userOn = false;
    }
    _screenReader = _querySystemScreenReader();
    _apply('启动');
  }

  /// 设置里改开关：马上生效，记进偏好。
  static Future<void> setUserOn(bool on) async {
    _userOn = on;
    _apply('设置里改了');
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, on);
    } catch (_) {}
  }

  /// 窗口回到前台时再查一次系统读屏（读屏可能是摩多开着时才打开的）。
  static void recheckScreenReader() {
    final now = _querySystemScreenReader();
    if (now == _screenReader) return;
    _screenReader = now;
    _apply('系统读屏${now ? '打开' : '关闭'}');
  }

  /// 按现在的情况算一遍（纯逻辑，测试直接调）。
  @visibleForTesting
  static ({bool exposed, String why}) decide({required bool testProfile, required bool screenReader, required bool userOn,
      String? env}) {
    if (env == '1') return (exposed: true, why: '$envVariable=1');
    if (env == '0') return (exposed: false, why: '$envVariable=0');
    if (testProfile) return (exposed: true, why: '测试配置');
    if (screenReader) return (exposed: true, why: '系统开着读屏');
    if (userOn) return (exposed: true, why: '设置里开了读屏支持');
    return (exposed: false, why: '默认');
  }

  static void _apply(String when) {
    final d = decide(testProfile: !MoProfile.isDefault, screenReader: _screenReader, userOn: _userOn, env: _env[envVariable]);
    final changed = exposed.value != d.exposed;
    exposed.value = d.exposed;
    if (changed || when == '启动') {
      debugPrint('[MoA11y] $when：语义树${d.exposed ? '交出' : '不交出（只有根节点）'}，因为${d.why}');
    }
  }

  static bool _querySystemScreenReader() {
    final f = debugScreenReader;
    if (f != null) return f();
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final spi = user32.lookupFunction<Int32 Function(Uint32, Uint32, Pointer<Int32>, Uint32),
          int Function(int, int, Pointer<Int32>, int)>('SystemParametersInfoW');
      final out = calloc<Int32>();
      try {
        const spiGetScreenReader = 0x0046;
        if (spi(spiGetScreenReader, 0, out, 0) == 0) return false;
        return out.value != 0;
      } finally {
        calloc.free(out);
      }
    } catch (_) {
      return false;
    }
  }
}

/// 包在应用最外层：[MoA11y.exposed] 为 false 时整个应用不进语义树；窗口回到前台时再查一次系统读屏。
class MoA11yGate extends StatefulWidget {
  const MoA11yGate({super.key, required this.child});

  final Widget child;

  @override
  State<MoA11yGate> createState() => _MoA11yGateState();
}

class _MoA11yGateState extends State<MoA11yGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) MoA11y.recheckScreenReader();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: MoA11y.exposed,
      builder: (context, exposed, child) => ExcludeSemantics(excluding: !exposed, child: child),
      child: widget.child,
    );
  }
}
