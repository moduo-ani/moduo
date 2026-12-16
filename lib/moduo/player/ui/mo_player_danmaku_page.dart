import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/models/danmaku/style.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/local_danmaku_file.dart';
import 'package:nipaplay/utils/video_player_state.dart' show MoDanmakuFileEmpty;

/// 弹幕「显示」四项的范围（面板和设置 › 弹幕共用）。
abstract final class MoDanmakuRanges {
  /// 不透明度 10%–100%，步进 5%（0 等于关掉，关掉用「显示弹幕」）。
  static const double minOpacity = 0.1;
  static const double maxOpacity = 1.0;
  static const double opacityStep = 0.05;

  static const double minFontSize = DanmakuStyle.minDanmakuFontSize;
  static const double maxFontSize = DanmakuStyle.maxDanmakuFontSize;

  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;

  /// 显示区域的六档（底座的档位），从小到大。
  static const List<double> areas = <double>[0.0, 0.125, 0.25, 0.33, 0.67, 1.0];

  /// 存的值对到最近的一档。
  static double snapArea(double v) {
    var best = areas.last;
    for (final a in areas) {
      if ((a - v).abs() < (best - v).abs()) best = a;
    }
    return best;
  }

  static double snapOpacity(double v) =>
      ((v / opacityStep).round() * opacityStep).clamp(minOpacity, maxOpacity).toDouble();
}

/// 播放设置面板的「弹幕」页（只有本地弹幕）：显示弹幕、轨道（最后一行
/// 「载入弹幕文件…」）、弹幕延迟、显示四项。屏蔽词、类型、合并重复、自动载入只在设置 › 弹幕。
class MoDanmakuPage extends StatefulWidget {
  const MoDanmakuPage({super.key, required this.videoState, this.pickFile});

  final MoPlayerModel videoState;

  /// 测试用：换掉选文件（返回选中的路径，取消时 null）。
  final Future<String?> Function()? pickFile;

  @override
  State<MoDanmakuPage> createState() => _MoDanmakuPageState();
}

class _MoDanmakuPageState extends State<MoDanmakuPage> {
  static const double _step = 0.5;
  bool _loading = false;
  bool _areasOpen = false;

  MoPlayerModel get _vs => widget.videoState;

  Future<String?> _pick() async {
    final custom = widget.pickFile;
    if (custom != null) return custom();
    final file = await openFile(acceptedTypeGroups: localDanmakuFileTypes);
    return file?.path;
  }

  void _tell(String text) {
    if (!mounted) return;
    BlurSnackBar.show(context, text);
  }

  Future<void> _load() async {
    if (kIsWeb || _loading) return;
    setState(() => _loading = true);
    try {
      String? path;
      try {
        path = await _pick();
      } catch (e) {
        debugPrint('[MoDanmakuPage] 选择弹幕文件失败: $e');
      }
      if (path == null || !mounted) return;
      try {
        final count = await _vs.moLoadDanmakuFile(path);
        if (count > 0) {
          final text = MoPlayerText.danmakuLoaded(count);
          // 状态变了，用 OSD；不在播放层里（测试）时退回提示条。
          if (!MoPlayerUiBridge.showOsd(MoOsdEvent.text(text, icon: MoOsdIcon.danmaku))) _tell(text);
        }
      } on MoDanmakuFileEmpty {
        _tell(MoPlayerText.danmakuFileEmpty);
      } catch (e) {
        debugPrint('[MoDanmakuPage] 弹幕文件载入不了: ${e.runtimeType}');
        _tell(MoPlayerText.danmakuFileUnreadable);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setDelay(double seconds) {
    _vs.moSetDanmakuDelay(((seconds) * 10).round() / 10);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vs,
      builder: (context, _) {
        final tracks = _vs.moDanmakuTracks;
        final opacity = _vs.danmakuOpacity.clamp(MoDanmakuRanges.minOpacity, MoDanmakuRanges.maxOpacity);
        final font = _vs.danmakuFontSize.clamp(MoDanmakuRanges.minFontSize, MoDanmakuRanges.maxFontSize);
        final speed = _vs.danmakuSpeedMultiplier.clamp(MoDanmakuRanges.minSpeed, MoDanmakuRanges.maxSpeed);
        final area = MoDanmakuRanges.snapArea(_vs.danmakuDisplayArea);
        return ListView(
          padding: const EdgeInsets.all(MoSpace.s3),
          children: [
            MoPItem(
              key: const ValueKey('mo-danmaku-visible'),
              title: MoPlayerText.showDanmaku,
              trailing: MoPSwitch(
                value: _vs.danmakuVisible,
                semanticLabel: MoPlayerText.showDanmaku,
                onChanged: (v) => unawaited(_vs.setDanmakuVisible(v)),
              ),
            ),
            MoPLabel(MoPlayerText.danmakuTracks),
            if (tracks.isEmpty)
              Padding(
                key: const ValueKey('mo-danmaku-empty'),
                padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
                child: Text(
                  MoPlayerText.noDanmaku,
                  style: MoText.bodySm.copyWith(color: MoPlayerColors.textTertiary),
                ),
              )
            else
              for (final track in tracks)
                MoPItem(
                  key: ValueKey('mo-danmaku-track-${track.id}'),
                  title: track.name,
                  subtitle: track.auto
                      ? '${MoPlayerText.danmakuCount(track.count)} · ${MoPlayerText.danmakuAutoLoaded}'
                      : MoPlayerText.danmakuCount(track.count),
                  tooltip: track.name,
                  trailing: MoPSwitch(
                    value: track.enabled,
                    semanticLabel: track.name,
                    onChanged: (v) => _vs.toggleDanmakuTrack(track.id, v),
                  ),
                ),
            if (!kIsWeb)
              MoPItem(
                key: const ValueKey('mo-danmaku-load'),
                icon: Icons.folder_open_outlined,
                title: MoPlayerText.loadDanmakuFile,
                onTap: _loading ? null : () => unawaited(_load()),
              ),
            const MoPSep(),
            MoPItem(
              icon: Icons.timer_outlined,
              title: MoPlayerText.danmakuDelay,
              trailing: MoPStepper(
                key: const ValueKey('mo-danmaku-delay'),
                value: moFormatDelay(_vs.moDanmakuDelay),
                minusTooltip: MoPlayerText.danmakuEarlier,
                plusTooltip: MoPlayerText.danmakuLater,
                onMinus: () => _setDelay(_vs.moDanmakuDelay - _step),
                onPlus: () => _setDelay(_vs.moDanmakuDelay + _step),
                onReset: () => _setDelay(0),
              ),
            ),
            MoPLabel(MoPlayerText.danmakuDisplayGroup),
            MoPSliderRow(
              key: const ValueKey('mo-danmaku-opacity'),
              name: MoPlayerText.opacity,
              value: (opacity - MoDanmakuRanges.minOpacity) /
                  (MoDanmakuRanges.maxOpacity - MoDanmakuRanges.minOpacity),
              display: '${(opacity * 100).round()}%',
              onChanged: (f) => unawaited(_vs.setDanmakuOpacity(MoDanmakuRanges.snapOpacity(
                  MoDanmakuRanges.minOpacity + f * (MoDanmakuRanges.maxOpacity - MoDanmakuRanges.minOpacity)))),
            ),
            MoPSliderRow(
              key: const ValueKey('mo-danmaku-font'),
              name: MoPlayerText.fontSize,
              value: (font - MoDanmakuRanges.minFontSize) /
                  (MoDanmakuRanges.maxFontSize - MoDanmakuRanges.minFontSize),
              display: '${font.round()}',
              onChanged: (f) => unawaited(_vs.setDanmakuFontSize((MoDanmakuRanges.minFontSize +
                      f * (MoDanmakuRanges.maxFontSize - MoDanmakuRanges.minFontSize))
                  .roundToDouble())),
            ),
            MoPSliderRow(
              key: const ValueKey('mo-danmaku-speed'),
              name: MoPlayerText.danmakuSpeed,
              value: (speed - MoDanmakuRanges.minSpeed) / (MoDanmakuRanges.maxSpeed - MoDanmakuRanges.minSpeed),
              display: moFormatRate(speed),
              onChanged: (f) => unawaited(_vs.setDanmakuSpeedMultiplier(
                  ((MoDanmakuRanges.minSpeed + f * (MoDanmakuRanges.maxSpeed - MoDanmakuRanges.minSpeed)) * 10)
                          .round() /
                      10)),
            ),
            MoPItem(
              key: const ValueKey('mo-danmaku-area'),
              title: MoPlayerText.displayArea,
              value: MoPlayerText.displayAreaLabel(area),
              chevron: true,
              onTap: () => setState(() => _areasOpen = !_areasOpen),
            ),
            if (_areasOpen)
              for (final a in MoDanmakuRanges.areas)
                MoPItem(
                  key: ValueKey('mo-danmaku-area-$a'),
                  title: MoPlayerText.displayAreaLabel(a),
                  checked: a == area,
                  onTap: () => unawaited(_vs.setDanmakuDisplayArea(a)),
                ),
          ],
        );
      },
    );
  }
}
