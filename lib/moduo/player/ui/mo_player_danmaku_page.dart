import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/models/danmaku/style.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_source.dart';
import 'package:nipaplay/moduo/danmaku/mo_danmaku_style.dart';
import 'package:nipaplay/moduo/danmaku/mo_online_danmaku_service.dart';
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/settings/mo_danmaku_settings_tab.dart';
import 'package:nipaplay/moduo/settings/mo_settings_page.dart' show MoSettingsPageIds;
import 'package:nipaplay/moduo/settings/mo_settings_router.dart';
import 'package:nipaplay/moduo/shell/mo_primitives.dart';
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

  static double snapOpacity(double v) =>
      ((v / opacityStep).round() * opacityStep).clamp(minOpacity, maxOpacity).toDouble();
}

/// 播放设置面板的「弹幕」页：显示弹幕、轨道（第一行是在线弹幕，最后一行「载入弹幕文件…」）、弹幕延迟、显示几项、类型。
/// 别的样式、位置，屏蔽词、合并重复、自动载入只在设置 › 弹幕。
class MoDanmakuPage extends StatefulWidget {
  const MoDanmakuPage({super.key, required this.videoState, this.pickFile, this.online});

  final MoPlayerModel videoState;

  /// 测试用：换掉选文件（返回选中的路径，取消时 null）。
  final Future<String?> Function()? pickFile;

  /// 测试用：在线弹幕；不给时用 [MoOnlineDanmaku.instance]。
  final MoOnlineDanmaku? online;

  @override
  State<MoDanmakuPage> createState() => _MoDanmakuPageState();
}

class _MoDanmakuPageState extends State<MoDanmakuPage> {
  static const double _step = 0.5;
  bool _loading = false;
  bool _areasOpen = false;
  bool _typesOpen = false;

  MoPlayerModel get _vs => widget.videoState;
  MoOnlineDanmaku get _online => widget.online ?? MoOnlineDanmaku.instance;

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
      listenable: Listenable.merge([_vs, _online.status]),
      builder: (context, _) {
        // 在线弹幕那一行自己画，取到以后它的开关管的就是这条轨道。
        final status = _online.status.value;
        final online = status.state != MoOnlineDanmakuState.idle && status.videoPath == _vs.currentVideoPath ? status : null;
        final onlineTrack = _vs.moDanmakuTracks.where((t) => t.id == 'dandanplay').firstOrNull;
        final tracks = [
          for (final t in _vs.moDanmakuTracks)
            if (online == null || t.id != 'dandanplay') t,
        ];
        final opacity = _vs.danmakuOpacity.clamp(MoDanmakuRanges.minOpacity, MoDanmakuRanges.maxOpacity);
        final font = _vs.danmakuFontSize.clamp(MoDanmakuRanges.minFontSize, MoDanmakuRanges.maxFontSize);
        final speed = _vs.danmakuSpeedMultiplier.clamp(MoDanmakuRanges.minSpeed, MoDanmakuRanges.maxSpeed);
        final area = MoDanmakuAreas.snap(_vs.danmakuDisplayArea);
        final types = <(String, String, bool, Future<void> Function(bool))>[
          ('scroll', MoPlayerText.danmakuScroll, !_vs.blockScrollDanmaku, _vs.setBlockScrollDanmaku),
          ('top', MoPlayerText.danmakuTop, !_vs.blockTopDanmaku, _vs.setBlockTopDanmaku),
          ('bottom', MoPlayerText.danmakuBottom, !_vs.blockBottomDanmaku, _vs.setBlockBottomDanmaku),
        ];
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
            if (online != null)
              _MoOnlineDanmakuRow(
                key: const ValueKey('mo-danmaku-online'),
                status: online,
                track: onlineTrack,
                builtInKey: _online.builtInKey,
                onToggle: (v) => _vs.toggleDanmakuTrack('dandanplay', v),
                onOpen: () => unawaited(_online.setEnabled(true)),
                onRetry: _vs.moRefreshOnlineDanmaku,
              ),
            if (tracks.isEmpty && online == null)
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
              for (final a in MoDanmakuAreas.all)
                MoPItem(
                  key: ValueKey('mo-danmaku-area-$a'),
                  title: MoPlayerText.displayAreaLabel(a),
                  checked: a == area,
                  onTap: () => unawaited(_vs.setDanmakuDisplayArea(a)),
                ),
            MoPItem(
              key: const ValueKey('mo-danmaku-types'),
              title: MoPlayerText.danmakuTypes,
              value: MoPlayerText.danmakuTypesShown([for (final t in types) if (t.$3) t.$2]),
              chevron: true,
              onTap: () => setState(() => _typesOpen = !_typesOpen),
            ),
            if (_typesOpen)
              for (final (id, label, shown, block) in types)
                MoPItem(
                  key: ValueKey('mo-danmaku-type-$id'),
                  title: label,
                  checked: shown,
                  onTap: () => unawaited(block(shown)),
                ),
            MoPItem(
              key: const ValueKey('mo-danmaku-more'),
              icon: Icons.settings_outlined,
              title: MoPlayerText.moreDanmakuSettings,
              onTap: () => MoDanmakuSettingsTab.open(MoDanmakuSettingsTab.style),
            ),
          ],
        );
      },
    );
  }
}

/// 「轨道」第一行：弹弹play开放弹幕网络。取到了写条数和对上的那一集，行尾是显示的开关；没取到写一句原因，
/// 行尾放能做的那个键，没有能做的就空着。不弹窗，不出提示条。
class _MoOnlineDanmakuRow extends StatelessWidget {
  const _MoOnlineDanmakuRow(
      {super.key,
      required this.status,
      required this.track,
      required this.builtInKey,
      required this.onToggle,
      required this.onOpen,
      required this.onRetry});

  final MoOnlineDanmakuStatus status;
  final MoDanmakuTrack? track;
  final bool builtInKey;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final failure = status.failure;
    final down = failure == MoDanmakuFailure.unreachable;
    final text = switch (status.state) {
      MoOnlineDanmakuState.idle => '',
      MoOnlineDanmakuState.off => MoPlayerText.onlineOff,
      MoOnlineDanmakuState.hidden => MoPlayerText.onlineHidden,
      MoOnlineDanmakuState.notConfigured => MoPlayerText.onlineNotConfigured,
      MoOnlineDanmakuState.recognitionOff => MoPlayerText.onlineRecognitionOff,
      MoOnlineDanmakuState.notRecognized => MoPlayerText.onlineNotRecognized,
      MoOnlineDanmakuState.loading => MoPlayerText.onlineLoading,
      MoOnlineDanmakuState.loaded => MoPlayerText.onlineTrack(status.count, status.episode),
      MoOnlineDanmakuState.notMatched => MoPlayerText.onlineNotMatched,
      MoOnlineDanmakuState.failed => MoPlayerText.onlineFailed(
          failure ?? MoDanmakuFailure.server, MoDirectDanmakuSource.defaultBase().host,
          builtInKey: builtInKey),
    };
    final t = track;
    final Widget? end = switch (status.state) {
      MoOnlineDanmakuState.loaded when t != null =>
        MoPSwitch(value: t.enabled, semanticLabel: MoDandanSource.network, onChanged: onToggle),
      MoOnlineDanmakuState.off => _MoPSmallKey(label: MoPlayerText.onlineOpen, tooltip: MoPlayerText.onlineOpenTip, onTap: onOpen),
      MoOnlineDanmakuState.notConfigured =>
        _MoPSmallKey(label: MoPlayerText.goSettings, onTap: () => MoDanmakuSettingsTab.open(MoDanmakuSettingsTab.source)),
      // 联网识别的开关在设置 › 网络。
      MoOnlineDanmakuState.recognitionOff =>
        _MoPSmallKey(label: MoPlayerText.goSettings, onTap: () => MoSettingsRouter.open(MoSettingsPageIds.network)),
      // 密钥不对、次数用完时再点也没有用
      MoOnlineDanmakuState.failed when failure != MoDanmakuFailure.denied && failure != MoDanmakuFailure.quota =>
        _MoPSmallKey(label: MoPlayerText.retry, onTap: onRetry),
      _ => null,
    };
    final warning = MoColors.dark.statusWarning;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4, vertical: MoSpace.s3),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(MoDandanSource.network,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: MoText.bodySm.copyWith(color: MoPlayerColors.text)),
            Row(children: [
              if (status.state == MoOnlineDanmakuState.loading) ...[
                const SizedBox.square(
                  dimension: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: MoPlayerColors.textSecondary),
                ),
                const SizedBox(width: MoSpace.s2),
              ] else if (down) ...[
                Container(width: 6, height: 6, decoration: BoxDecoration(color: warning, shape: BoxShape.circle)),
                const SizedBox(width: MoSpace.s2),
              ],
              Expanded(
                child: Text(
                  text,
                  key: const ValueKey('mo-danmaku-online-text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoText.caption.copyWith(color: down ? warning : MoPlayerColors.textTertiary),
                ),
              ),
            ]),
          ]),
        ),
        if (end != null) ...[const SizedBox(width: MoSpace.s4), end],
      ]),
    );
  }
}

/// 面板行尾的小键：高 28，10% 白底，圆角 6。
class _MoPSmallKey extends StatelessWidget {
  const _MoPSmallKey({required this.label, required this.onTap, this.tooltip});

  final String label;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MoPressable(
        onTap: onTap,
        tooltip: tooltip,
        semanticLabel: label,
        focusRadius: MoRadius.md,
        focusColor: MoPlayerColors.accent,
        builder: (context, state) => Container(
          height: 28,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
          decoration: BoxDecoration(
            color: state.hovered || state.pressed ? MoPlayerColors.pressed : MoPlayerColors.hover,
            borderRadius: BorderRadius.circular(MoRadius.md),
          ),
          child: Text(label, style: MoText.caption.copyWith(color: MoPlayerColors.text)),
        ),
      );
}
