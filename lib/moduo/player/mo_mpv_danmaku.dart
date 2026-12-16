import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/danmaku/danmaku_item.dart';
import 'package:nipaplay/utils/danmaku/style.dart';
import 'package:nipaplay/utils/danmaku_ass_converter.dart';
import 'package:nipaplay/utils/external_player_danmaku_ass.dart';
import 'package:nipaplay/moduo/player/mo_native_video.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 由 mpv 接管播放时的弹幕：摩多 Flutter 画的弹幕被 mpv 的窗口盖着，改成交给 mpv 画——当前的弹幕（屏蔽之后的
/// [VideoPlayerState.danmakuList]）按 DFM+ 排版转成 ASS（[generateExternalPlayerDanmakuAss]，外部 mpv 也用它），
/// 作为外挂字幕加进去、设成副字幕（主字幕照旧）。弹幕或弹幕设置变了就重新生成。
///
/// mpv 画字幕只在换视频帧时动（24 帧的番剧每秒 24 步，240Hz 上看得出一顿一顿），
/// 弹幕显示时加一个 fps 滤镜，把帧率提到片源帧率的整数倍、贴近屏幕刷新率（视频本身还是原来的帧，只是重复）。
/// 弹幕显示时 fps 滤镜的帧率；null = 不加滤镜。
///
/// - 接电：目标是屏幕刷新率 [displayFps]。
/// - 用电池（[onBattery]）：刷新率的约数里最接近 60 的那个（一样近取大的），240Hz 屏取 60、144Hz 屏取 72。
/// - 目标接近片源帧率的整数倍（差 1% 以内）时取那个倍数，视频的节奏不变（24 帧片在 240Hz 上是 239.76）；
///   不是整数倍就直接取目标（60Hz 屏上的 24 帧片取 60，不能取比刷新率还高的 72）。
/// - 目标不到片源帧率的 1.5 倍时不加（多出来的步数太少，不值得多画）。
double? moDanmakuFilterFps({required double displayFps, required double sourceFps, bool onBattery = false}) {
  if (displayFps <= 0 || sourceFps <= 0) return null;
  var target = displayFps;
  if (onBattery) {
    double? best;
    for (var n = 1; n <= 12; n++) {
      final d = displayFps / n;
      if (d < 20) break;
      if (best == null || (d - 60).abs() < (best - 60).abs() - 1e-9) best = d;
    }
    target = best ?? displayFps;
  }
  if (target <= sourceFps * 1.5) return null;
  final ratio = target / sourceFps;
  final k = ratio.round();
  if ((ratio - k).abs() / ratio < 0.01) return sourceFps * k;
  return target;
}

class MoMpvDanmaku {
  MoMpvDanmaku._();

  static VideoPlayerState? _vs;
  static String? _signature;
  static Timer? _debounce;
  static bool _busy = false;
  static bool _again = false;
  static int? _trackId;
  static String? _trackFile;   // 轨道属于哪个视频：换了文件，mpv 的轨道编号从头算，旧编号不能拿去删
  static String? _assPath;
  static String? _fpsFilter;

  /// 还在生成或挂弹幕轨（等着去抖、正在做、做完还要再做一次）：打开时露出 mpv 的窗口之前等它（MoNativeVideo.revealWhenReady）。
  static bool get settling => (_debounce?.isActive ?? false) || _busy || _again;

  static void bind(VideoPlayerState vs) {
    if (identical(_vs, vs)) return;
    _vs?.removeListener(_changed);
    _vs = vs;
    vs.addListener(_changed);
    _changed();
  }

  static String _signatureOf(VideoPlayerState vs) => [
        vs.currentVideoPath,
        vs.hasVideo,
        vs.danmakuListVersion,
        vs.danmakuOpacity,
        vs.actualDanmakuFontSize,
        vs.danmakuDisplayArea,
        vs.danmakuScrollDurationSeconds,
        vs.mergeDanmaku,
        vs.danmakuStacking,
        vs.manualDanmakuOffset + vs.autoDanmakuOffset,
        vs.danmakuFontFamily,
        vs.danmakuOutlineStyle,
        vs.next2DanmakuOutlineWidth,
        vs.danmakuShadowStyle,
        // 屏蔽（按类型、屏蔽词、防剧透）：改了也要重新生成
        vs.blockTopDanmaku,
        vs.blockBottomDanmaku,
        vs.blockScrollDanmaku,
        vs.danmakuBlockWords.join('\u0001'),
        vs.spoilerPreventionEnabled,
      ].join('|');

  static bool? _visible;

  static void _changed() {
    final vs = _vs;
    if (vs == null) return;
    final sig = _signatureOf(vs);
    if (sig == _signature) {
      // 只是开关弹幕：不重新生成，切副字幕的显示和 fps 滤镜
      if (vs.danmakuVisible != _visible) {
        _visible = vs.danmakuVisible;
        unawaited(_applyVisibility(vs));
      }
      return;
    }
    _visible = vs.danmakuVisible;
    _signature = sig;
    _debounce?.cancel();
    // 打开时（还没露出 mpv 的窗口）不去抖，马上挂：露出窗口要等它（MoNativeVideo.revealWhenReady）。
    _debounce = Timer(MoNativeVideo.revealPending.value ? Duration.zero : const Duration(milliseconds: 300), () => unawaited(_apply()));
  }

  static AssExportSettings _settings(VideoPlayerState vs) => AssExportSettings(
        fontSize: vs.actualDanmakuFontSize,
        opacity: vs.danmakuOpacity,
        displayArea: vs.danmakuDisplayArea,
        scrollDurationSeconds: vs.danmakuScrollDurationSeconds,
        timeOffsetSeconds: vs.manualDanmakuOffset + vs.autoDanmakuOffset,
        mergeDuplicates: vs.mergeDanmaku,
        allowStacking: vs.danmakuStacking,
        fontFamily: vs.danmakuFontFamily,
        outlineStyle: switch (vs.danmakuOutlineStyle) {
          DanmakuOutlineStyle.none => AssOutlineStyle.none,
          DanmakuOutlineStyle.stroke => AssOutlineStyle.stroke,
          DanmakuOutlineStyle.uniform => AssOutlineStyle.uniform,
        },
        outlineWidth: vs.next2DanmakuOutlineWidth,
        shadowStyle: switch (vs.danmakuShadowStyle) {
          DanmakuShadowStyle.none => AssShadowStyle.none,
          DanmakuShadowStyle.soft => AssShadowStyle.soft,
          DanmakuShadowStyle.medium => AssShadowStyle.medium,
          DanmakuShadowStyle.strong => AssShadowStyle.strong,
        },
      );

  static Future<void> _apply() async {
    final vs = _vs;
    if (vs == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final player = vs.player;
      if (_trackFile != vs.currentVideoPath) {
        _trackId = null;          // 换文件时 mpv 已经把外挂轨道一起卸掉了
        _fpsFilter = '?';         // 滤镜链换文件时保留；不知道现在的样子，下面按需要重设
      }
      // 过滤后的（屏蔽类型、屏蔽词、防剧透），和摩多自己画弹幕时一样
      final list = vs.hasVideo ? vs.getFilteredDanmakuList() : const <Map<String, dynamic>>[];
      final show = vs.danmakuVisible && list.isNotEmpty;
      if (list.isEmpty) {
        await _removeTrack(vs);
        await _setFps(vs, false);
        return;
      }
      final watch = Stopwatch()..start();
      final items = <DanmakuItem>[];
      for (final m in list) {
        try {
          items.add(DanmakuItem.fromMap(m));
        } catch (_) {}
      }
      final ass = await generateExternalPlayerDanmakuAss(items, _settings(vs));
      // 每次写新文件再换轨（同一个文件名 mpv 可能用缓存）；旧文件换完再删
      final dir = Directory.systemTemp;
      final path = '${dir.path}${Platform.pathSeparator}moduo-danmaku-$pid-${DateTime.now().microsecondsSinceEpoch}.ass';
      await File(path).writeAsString(ass);
      // 先加新轨、换过去，再删旧轨：换的那一下弹幕不断档（播放面板里拖滑块时一直在换）
      final oldPath = _assPath;
      final oldId = _trackId;
      await player.runKernelCommand(['sub-add', path, 'auto', '摩多弹幕']);
      final id = await _findTrack(vs, path);
      _assPath = path;
      _trackId = id;
      _trackFile = vs.currentVideoPath;
      if (id != null) {
        player.setProperty('secondary-sub-ass-override', 'no');
        player.setProperty('secondary-sid', '$id');
        player.setProperty('secondary-sub-visibility', show ? 'yes' : 'no');
      }
      if (oldId != null && oldId != id) {
        try {
          await player.runKernelCommand(['sub-remove', '$oldId']);
        } catch (_) {}
      }
      if (oldPath != null) unawaited(File(oldPath).delete().catchError((_) => File(oldPath)));
      await _setFps(vs, show);
      debugPrint('[MoMpvDanmaku] ${items.length} comments -> ASS (${ass.length} chars) track=$id show=$show '
          'in ${watch.elapsedMilliseconds} ms');
    } catch (e) {
      debugPrint('[MoMpvDanmaku] failed: $e');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        unawaited(_apply());
      }
    }
  }

  static Future<void> _applyVisibility(VideoPlayerState vs) async {
    if (_trackId == null) return;
    final show = vs.danmakuVisible;
    vs.player.setProperty('secondary-sub-visibility', show ? 'yes' : 'no');
    await _setFps(vs, show);
  }

  static Future<int?> _findTrack(VideoPlayerState vs, String path) async {
    final p = vs.player;
    final count = int.tryParse((await p.getLiveProperty('track-list/count'))?.replaceAll('"', '') ?? '') ?? 0;
    for (var i = count - 1; i >= 0; i--) {
      final file = (await p.getLiveProperty('track-list/$i/external-filename'))?.replaceAll('"', '') ?? '';
      if (file.isEmpty) continue;
      if (file.replaceAll('\\', '/').toLowerCase() == path.replaceAll('\\', '/').toLowerCase()) {
        return int.tryParse((await p.getLiveProperty('track-list/$i/id'))?.replaceAll('"', '') ?? '');
      }
    }
    return null;
  }

  static Future<void> _removeTrack(VideoPlayerState vs, {bool deleteFile = true}) async {
    final id = _trackId;
    _trackId = null;
    if (id != null) {
      try {
        await vs.player.runKernelCommand(['sub-remove', '$id']);
      } catch (_) {}
    }
    final path = _assPath;
    if (deleteFile && path != null) {
      _assPath = null;
      unawaited(File(path).delete().catchError((_) => File(path)));
    }
  }

  /// 用电池时滤镜降到 60 左右（[moDanmakuFilterFps]）；读不到电源状态按接电处理。
  static Future<bool> _onBattery() async {
    try {
      final state = await Battery().batteryState.timeout(const Duration(milliseconds: 500));
      return state == BatteryState.discharging;
    } catch (_) {
      return false;
    }
  }

  /// 弹幕显示时：`fps` 滤镜把帧率提到片源帧率的整数倍（不超过屏幕刷新率太多），mpv 每个刷新都重画一次弹幕。
  static Future<void> _setFps(VideoPlayerState vs, bool on) async {
    final p = vs.player;
    String? want;
    if (on) {
      final src = double.tryParse((await p.getLiveProperty('container-fps'))?.replaceAll('"', '') ?? '') ?? 0;
      final display = double.tryParse((await p.getLiveProperty('display-fps'))?.replaceAll('"', '') ?? '') ?? 0;
      final fps = moDanmakuFilterFps(displayFps: display, sourceFps: src, onBattery: await _onBattery());
      if (fps != null) want = fps.toStringAsFixed(3);
    }
    // 换了文件、不知道滤镜链的样子：先看一眼。mpv 移除一个没有的滤镜也会重建整条滤镜链、丢一帧（「pin disconnect」），
    // 原来每次开播头一秒都白白来一次（「第一次打开卡」）。
    if (_fpsFilter == '?') {
      final vf = (await p.getLiveProperty('vf')) ?? '';
      _fpsFilter = vf.contains('moduo-danmaku') ? '?' : null;
    }
    if (want == _fpsFilter) return;
    if (_fpsFilter != null) await p.runKernelCommand(['vf', 'remove', '@moduo-danmaku']);
    _fpsFilter = want;
    if (want != null) await p.runKernelCommand(['vf', 'add', '@moduo-danmaku:fps=fps=$want']);
    debugPrint('[MoMpvDanmaku] fps filter ${want ?? 'off'}');
  }
}
