import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/utils/danmaku/style.dart';
import 'package:nipaplay/utils/danmaku_ass_converter.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 弹幕样子的设置：默认值、存过的不动、每一项都进到交给排版的那一份里、倍速时跟不跟。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(VideoPlayerState, MoDanmakuStyle)> start([Map<String, Object> saved = const {}]) async {
    SharedPreferences.setMockInitialValues({'player_kernel_name': PlayerKernelType.videoPlayer.name, ...saved});
    await PlayerFactory.initialize();
    final vs = VideoPlayerState();
    addTearDown(vs.dispose);
    await vs.initialDanmakuSettingsReady;
    final style = MoDanmakuStyle();
    await style.load();
    return (vs, style);
  }

  test('没设过的：新的默认', () async {
    final (vs, style) = await start();
    final s = style.settingsOf(vs);
    expect((s.fontSize, s.opacity, s.displayArea, s.scrollDurationSeconds, s.stayingSeconds, s.rowGap), (25, 0.8, 0.25, 10, 4, 0.15));
    expect((s.outlineStyle, s.outlineWidth, s.shadowStyle), (AssOutlineStyle.stroke, 2.0, AssShadowStyle.soft));
    expect((s.bold, s.white, s.maxOnScreen, s.keepSubtitles, s.allowStacking), (false, false, 0, true, false));
    expect((vs.blockBottomDanmaku, vs.blockTopDanmaku, vs.blockScrollDanmaku), (true, false, false));
  });

  test('自己改过的都留着；以前的 1/3、2/3 屏对到最近的一档', () async {
    final (vs, style) = await start({
      'danmaku_font_size': 32.0,
      'danmaku_opacity': 1.0,
      'danmaku_display_area': 0.67,
      'block_bottom_danmaku': false,
      'danmaku_outline_style': DanmakuOutlineStyle.uniform.index,
      'danmaku_shadow_style': DanmakuShadowStyle.strong.index,
      MoDanmakuStyle.boldKey: true,
      MoDanmakuStyle.whiteKey: true,
      MoDanmakuStyle.maxKey: 25,
      MoDanmakuStyle.keepSubtitlesKey: false,
      MoDanmakuStyle.stayKey: 60,
    });
    final s = style.settingsOf(vs);
    expect((s.fontSize, s.opacity, s.displayArea), (32, 1.0, 0.75));
    expect((s.outlineStyle, s.shadowStyle), (AssOutlineStyle.uniform, AssShadowStyle.strong));
    expect((s.bold, s.white, s.maxOnScreen, s.keepSubtitles, s.stayingSeconds), (true, true, 20, false, 10));
    expect(vs.blockBottomDanmaku, isFalse);
  });

  test('每一项改了，交给排版的那一份都跟着变，重开还在', () async {
    final (vs, style) = await start();
    final changes = <String, (Future<void> Function(), Object? Function(AssExportSettings), Object)>{
      '字号': (() => vs.setDanmakuFontSize(40, commit: true), (s) => s.fontSize, 40.0),
      '不透明度': (() => vs.setDanmakuOpacity(0.5), (s) => s.opacity, 0.5),
      '字体': (() => vs.setDanmakuFontFamily('KaiTi'), (s) => s.fontFamily, 'KaiTi'),
      '粗体': (() => style.setBold(true), (s) => s.bold, true),
      '描边': (() => vs.moSetDanmakuOutline(DanmakuOutlineStyle.stroke, 1, DanmakuShadowStyle.none), (s) => (s.outlineWidth, s.shadowStyle), (1.0, AssShadowStyle.none)),
      '颜色': (() => style.setWhite(true), (s) => s.white, true),
      '显示区域': (() => vs.setDanmakuDisplayArea(0.5), (s) => s.displayArea, 0.5),
      '行距': (() => vs.setDanmakuDfmPlusTrackGap(0.5), (s) => s.rowGap, 0.5),
      '同屏最多': (() => style.setMaxOnScreen(40), (s) => s.maxOnScreen, 40),
      '允许重叠': (() => vs.setDanmakuStacking(true), (s) => s.allowStacking, true),
      '不挡字幕': (() => style.setKeepSubtitles(false), (s) => s.keepSubtitles, false),
      '弹幕速度': (() => vs.setDanmakuSpeedMultiplier(2), (s) => s.scrollDurationSeconds, 5.0),
      '停留时间': (() => style.setStaySeconds(7), (s) => s.stayingSeconds, 7.0),
    };
    for (final MapEntry(key: name, value: (change, of, want)) in changes.entries) {
      final before = style.signatureOf(vs);
      await change();
      expect(of(style.settingsOf(vs)), want, reason: name);
      expect(style.signatureOf(vs), isNot(before), reason: '$name：要重新生成');
    }
    final again = MoDanmakuStyle();
    await again.load();
    expect((again.bold, again.white, again.maxOnScreen, again.keepSubtitles, again.staySeconds), (true, true, 40, false, 7));
  });

  test('倍速时跟着变快：开着不动时长；关着滚动和停留都乘上倍速，再换倍速要重新生成', () async {
    final (vs, style) = await start();
    (double, double) lengths() {
      final s = style.settingsOf(vs);
      return (s.scrollDurationSeconds, s.stayingSeconds);
    }

    await vs.setPlaybackRate(2);
    expect(lengths(), (10, 4));
    await style.setFollowRate(false);
    expect(lengths(), (20, 8));
    final before = style.signatureOf(vs);
    await vs.setPlaybackRate(1.5);
    expect(lengths(), (15, 6));
    expect(style.signatureOf(vs), isNot(before));
  });

  test('描边的五档：存着的组合对到最近的一档，再存还是它', () {
    for (final o in MoDanmakuOutline.values) {
      expect(MoDanmakuOutline.of(o.style, o.width ?? 2, o.shadowStyle), o);
    }
    expect(MoDanmakuOutline.of(DanmakuOutlineStyle.uniform, 2, DanmakuShadowStyle.strong), MoDanmakuOutline.thick, reason: '以前的默认');
    expect(MoDanmakuOutline.of(DanmakuOutlineStyle.none, 0, DanmakuShadowStyle.medium), MoDanmakuOutline.shadow);
    expect(MoDanmakuOutline.of(DanmakuOutlineStyle.stroke, 1, DanmakuShadowStyle.none), MoDanmakuOutline.thin);
  });

  test('「不加」「投影」不动存着的粗细', () async {
    final (vs, _) = await start();
    await vs.moSetDanmakuOutline(DanmakuOutlineStyle.stroke, 1, DanmakuShadowStyle.soft);
    await vs.moSetDanmakuOutline(DanmakuOutlineStyle.none, null, DanmakuShadowStyle.strong);
    expect(vs.next2DanmakuOutlineWidth, 1);
  });

  test('各种字体画得一样大：按字体文件里的行高换算', () async {
    // 只有 head、OS/2 两个表的字体，前面多套一层字体集
    Uint8List font(int em, int ascent, int descent, {bool collection = false}) {
      final base = collection ? 16 : 0;
      final b = ByteData(base + 300);
      if (collection) {
        b.setUint32(0, 0x74746366);
        b.setUint32(8, 1);
        b.setUint32(12, base);
      }
      b.setUint16(base + 4, 2);
      for (final (i, tag, at) in [(0, 0x68656164, base + 100), (1, 0x4F532F32, base + 180)]) {
        b.setUint32(base + 12 + i * 16, tag);
        b.setUint32(base + 12 + i * 16 + 8, at);
      }
      b.setUint16(base + 100 + 18, em);
      b.setUint16(base + 180 + 74, ascent);
      b.setUint16(base + 180 + 76, descent);
      return b.buffer.asUint8List();
    }

    final dir = await Directory.systemTemp.createTemp('mo-font-');
    addTearDown(() => dir.delete(recursive: true));
    double? ratio(String name, List<int> bytes) =>
        MoDanmakuFonts.lineRatio((File('${dir.path}${Platform.pathSeparator}$name')..writeAsBytesSync(bytes)).path);
    expect(ratio('a.ttf', font(1000, 880, 120)), 1.0);
    expect(ratio('b.ttc', font(2048, 2167, 536, collection: true)), closeTo(1.32, 0.001));
    expect(ratio('c.ttf', [1, 2, 3]), isNull);
    expect(MoDanmakuFonts.lineRatio('${dir.path}${Platform.pathSeparator}none.ttf'), isNull);
    expect(MoDanmakuFonts.scaleOf(''), 1);
    expect(MoDanmakuFonts.scaleOf('no such font'), 1);
  });

  test('同屏最多对到最近的一档', () {
    expect([-3, 0, 5, 14, 28, 45, 90, 500].map(MoDanmakuStyle.snapMax), [0, 0, 10, 10, 20, 40, 100, 100]);
  });
}
