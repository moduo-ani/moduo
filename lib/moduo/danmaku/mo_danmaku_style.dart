import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/utils/danmaku/style.dart';
import 'package:nipaplay/utils/danmaku_ass_converter.dart';
import 'package:nipaplay/utils/storage_service.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 弹幕样子的默认值，只写在这里：读设置时没存过就用它，「恢复默认」也用它。
abstract final class MoDanmakuDefaults {
  static const double fontSize = 25;
  static const double opacity = 0.8;
  static const double displayArea = 0.25;
  static const double speed = 1.0;
  static const double rowGap = 0.15;
  static const MoDanmakuOutline outline = MoDanmakuOutline.medium;
  static const bool stacking = false;
  static const bool blockBottom = true;
  static const bool bold = false;
  static const bool white = false;

  /// 0 = 不限。
  static const int maxOnScreen = 0;
  static const bool keepSubtitles = true;
  static const bool followRate = true;
  static const int staySeconds = 4;
}

/// 「描边」一项的五档，每一档是底座的描边样式、粗细、阴影三个设置的一种组合。
enum MoDanmakuOutline {
  none('不加', DanmakuOutlineStyle.none, null, DanmakuShadowStyle.none),
  thin('细', DanmakuOutlineStyle.stroke, 1, DanmakuShadowStyle.soft),
  medium('中', DanmakuOutlineStyle.stroke, 2, DanmakuShadowStyle.soft),
  thick('粗', DanmakuOutlineStyle.uniform, 2, DanmakuShadowStyle.soft),
  shadow('投影', DanmakuOutlineStyle.none, null, DanmakuShadowStyle.strong);

  const MoDanmakuOutline(this.label, this.style, this.width, this.shadowStyle);

  final String label;
  final DanmakuOutlineStyle style;

  /// 空的：不动存着的粗细。
  final double? width;
  final DanmakuShadowStyle shadowStyle;

  /// 存着的组合对到最近的一档：没有描边时看有没有阴影，有描边时看样式和粗细。
  static MoDanmakuOutline of(DanmakuOutlineStyle style, double width, DanmakuShadowStyle shadow) => switch (style) {
        DanmakuOutlineStyle.none => shadow == DanmakuShadowStyle.none ? none : MoDanmakuOutline.shadow,
        DanmakuOutlineStyle.stroke => width < 1.5 ? thin : medium,
        DanmakuOutlineStyle.uniform => width < 1.5 ? medium : thick,
      };
}

/// 底座没有的几项弹幕设置：粗体、白色、同屏最多、不挡字幕、倍速时跟着变快、停留时间。改了马上存，听的人跟着变。
class MoDanmakuStyle extends ChangeNotifier {
  MoDanmakuStyle();

  static final MoDanmakuStyle instance = MoDanmakuStyle();

  static const String boldKey = 'moduo_danmaku_bold';
  static const String whiteKey = 'moduo_danmaku_white';
  static const String maxKey = 'moduo_danmaku_max_on_screen';
  static const String keepSubtitlesKey = 'moduo_danmaku_keep_subtitles';
  static const String followRateKey = 'moduo_danmaku_follow_rate';
  static const String stayKey = 'moduo_danmaku_stay_seconds';

  /// 「同屏最多」的档位（0 = 不限）、「停留时间」的范围、「行距」的三档。
  static const List<int> maxChoices = <int>[0, 100, 60, 40, 20, 10];
  static const int minStay = 2;
  static const int maxStay = 10;
  static const List<(double, String)> rowGaps = <(double, String)>[(0, '紧凑'), (0.15, '标准'), (0.5, '宽松')];

  bool _bold = MoDanmakuDefaults.bold;
  bool _white = MoDanmakuDefaults.white;
  int _maxOnScreen = MoDanmakuDefaults.maxOnScreen;
  bool _keepSubtitles = MoDanmakuDefaults.keepSubtitles;
  bool _followRate = MoDanmakuDefaults.followRate;
  int _staySeconds = MoDanmakuDefaults.staySeconds;
  Future<void>? _loading;

  bool get bold => _bold;
  bool get white => _white;
  int get maxOnScreen => _maxOnScreen;
  bool get keepSubtitles => _keepSubtitles;
  bool get followRate => _followRate;
  int get staySeconds => _staySeconds;

  Future<void> load() => _loading ??= _read();

  Future<void> _read() async {
    final p = await SharedPreferences.getInstance();
    _bold = p.getBool(boldKey) ?? MoDanmakuDefaults.bold;
    _white = p.getBool(whiteKey) ?? MoDanmakuDefaults.white;
    _maxOnScreen = snapMax(p.getInt(maxKey) ?? MoDanmakuDefaults.maxOnScreen);
    _keepSubtitles = p.getBool(keepSubtitlesKey) ?? MoDanmakuDefaults.keepSubtitles;
    _followRate = p.getBool(followRateKey) ?? MoDanmakuDefaults.followRate;
    _staySeconds = (p.getInt(stayKey) ?? MoDanmakuDefaults.staySeconds).clamp(minStay, maxStay);
    notifyListeners();
  }

  /// 存的值对到最近的一档；0 和负数是不限。
  static int snapMax(int v) =>
      v <= 0 ? 0 : maxChoices.skip(1).reduce((a, b) => (a - v).abs() <= (b - v).abs() ? a : b);

  static double snapGap(double v) => rowGaps.map((g) => g.$1).reduce((a, b) => (a - v).abs() <= (b - v).abs() ? a : b);

  Future<void> _write(void Function() apply, Future<Object?> Function(SharedPreferences p) save) async {
    await load();
    apply();
    notifyListeners();
    await save(await SharedPreferences.getInstance());
  }

  Future<void> setBold(bool v) => _write(() => _bold = v, (p) => p.setBool(boldKey, v));
  Future<void> setWhite(bool v) => _write(() => _white = v, (p) => p.setBool(whiteKey, v));
  Future<void> setMaxOnScreen(int v) => _write(() => _maxOnScreen = v, (p) => p.setInt(maxKey, v));
  Future<void> setKeepSubtitles(bool v) => _write(() => _keepSubtitles = v, (p) => p.setBool(keepSubtitlesKey, v));
  Future<void> setFollowRate(bool v) => _write(() => _followRate = v, (p) => p.setBool(followRateKey, v));
  Future<void> setStaySeconds(int v) =>
      _write(() => _staySeconds = v.clamp(minStay, maxStay), (p) => p.setInt(stayKey, v.clamp(minStay, maxStay)));

  // -------------------------------------------------------------- 交给排版的一份

  /// 选定的倍速对时长的影响：关了「倍速时跟着变快」时，影片按几倍放，弹幕的时长就乘几（影片时间走得快，看着还是原来的快慢）。
  /// 长按临时加速不算。
  double rateFactor(double playbackRate) => _followRate || playbackRate <= 0 ? 1.0 : playbackRate;

  /// 现在的全部样子。
  AssExportSettings settingsOf(VideoPlayerState vs) {
    final rate = rateFactor(vs.playbackRate);
    return AssExportSettings(
      fontSize: vs.actualDanmakuFontSize,
      opacity: vs.danmakuOpacity,
      displayArea: MoDanmakuAreas.snap(vs.danmakuDisplayArea),
      scrollDurationSeconds: vs.danmakuScrollDurationSeconds * rate,
      timeOffsetSeconds: vs.manualDanmakuOffset + vs.autoDanmakuOffset,
      mergeDuplicates: vs.mergeDanmaku,
      allowStacking: vs.danmakuStacking,
      fontFamily: vs.danmakuFontFamily,
      fontScale: MoDanmakuFonts.scaleOf(vs.danmakuFontFamily),
      outlineStyle: AssOutlineStyle.values.byName(vs.danmakuOutlineStyle.name),
      outlineWidth: vs.next2DanmakuOutlineWidth,
      shadowStyle: AssShadowStyle.values.byName(vs.danmakuShadowStyle.name),
      bold: _bold,
      white: _white,
      maxOnScreen: _maxOnScreen,
      keepSubtitles: _keepSubtitles,
      stayingSeconds: _staySeconds * rate,
      rowGap: vs.danmakuDfmPlusTrackGap,
    );
  }

  /// [settingsOf] 里每一项连成一串：变了就要重新生成。
  String signatureOf(VideoPlayerState vs) => settingsOf(vs).toString();
}

/// 显示区域的六档，从小到大。
abstract final class MoDanmakuAreas {
  static const List<double> all = <double>[0.0, 0.125, 0.25, 0.5, 0.75, 1.0];

  /// 存的值对到最近的一档（以前还有过 1/3、2/3）。
  static double snap(double v) {
    var best = all.last;
    for (final a in all) {
      if ((a - v).abs() < (best - v).abs()) best = a;
    }
    return best;
  }
}

/// 「字体」里列哪些：这台电脑上有的几种系统字体。值是写进弹幕轨道的字体名，空的就是微软雅黑（生成时的默认）。
abstract final class MoDanmakuFonts {
  static const List<(String family, String label, String file)> _system = <(String, String, String)>[
    ('', '微软雅黑', 'msyh.ttc'),
    ('DengXian', '等线', 'Deng.ttf'),
    ('SimHei', '黑体', 'simhei.ttf'),
    ('KaiTi', '楷体', 'simkai.ttf'),
    ('SimSun', '宋体', 'simsun.ttc'),
  ];

  /// 测试用：换掉「有没有这个字体文件」。
  @visibleForTesting
  static bool Function(String file)? existsOverride;

  static bool _exists(String file) {
    final custom = existsOverride;
    if (custom != null) return custom(file);
    if (kIsWeb || !Platform.isWindows) return false;
    final dir = '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts';
    return File('$dir\\$file').existsSync();
  }

  /// 数据文件夹里的 `subtitle_fonts`：放在里面的字体按文件名列出来。
  static String? _userFolder;

  static Future<void> findUserFolder() async {
    try {
      _userFolder = '${(await StorageService.getAppStorageDirectory()).path}${Platform.pathSeparator}subtitle_fonts';
    } catch (_) {}
  }

  static final Map<String, double> _scales = <String, double>{};

  /// 轨道里写的字号是「行高」：行高占字的比例各字体自己定（微软雅黑 1.32，楷体、宋体 1.0），同一个字号画出来的字能差三成，
  /// 放得比算的宽，就叠上了。乘上这个数，字和微软雅黑一样大。读不到字体文件时不换算。
  static double scaleOf(String family) {
    if (family.isEmpty || kIsWeb) return 1;
    return _scales.putIfAbsent(family, () {
      final system = _system.where((f) => f.$1 == family).firstOrNull;
      final own = _userFolder;
      final paths = [
        if (system != null) '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts\\${system.$3}',
        if (system == null && own != null)
          for (final ext in const ['ttf', 'otf', 'ttc']) '$own${Platform.pathSeparator}$family.$ext',
      ];
      for (final path in paths) {
        final ratio = lineRatio(path);
        if (ratio != null) return (ratio / _yaheiRatio).clamp(0.5, 2.0);
      }
      return 1;
    });
  }

  static const double _yaheiRatio = 2703 / 2048;

  /// 字体的行高（OS/2 的 winAscent + winDescent，画弹幕的 libass 用的就是它）除以字的大小。只读文件头上那几个表。
  @visibleForTesting
  static double? lineRatio(String path) {
    RandomAccessFile? f;
    try {
      f = File(path).openSync();
      ByteData at(int offset, int length) {
        f!.setPositionSync(offset);
        return ByteData.sublistView(f.readSync(length));
      }

      var start = 0;
      if (at(0, 4).getUint32(0) == 0x74746366) start = at(12, 4).getUint32(0);   // ttcf：里面的第一个
      final count = at(start + 4, 2).getUint16(0);
      int? head, os2;
      final tables = at(start + 12, count * 16);
      for (var i = 0; i < count; i++) {
        final tag = tables.getUint32(i * 16);
        if (tag == 0x68656164) head = tables.getUint32(i * 16 + 8);
        if (tag == 0x4F532F32) os2 = tables.getUint32(i * 16 + 8);
      }
      if (head == null || os2 == null) return null;
      final em = at(head + 18, 2).getUint16(0);
      final win = at(os2 + 74, 4);
      final line = win.getInt16(0) + win.getInt16(2);
      return em > 0 && line > 0 ? line / em : null;
    } catch (_) {
      return null;
    } finally {
      f?.closeSync();
    }
  }

  static List<(String family, String label)> system() => [
        for (final (family, label, file) in _system)
          if (family.isEmpty || _exists(file)) (family, label),
      ];
}
