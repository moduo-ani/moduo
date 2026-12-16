import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_paths.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/shell/mo_player_layer_scope.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/services/file_picker_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/utils/subtitle_file_utils.dart';
import 'package:nipaplay/utils/subtitle_language_utils.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:path/path.dart' as p;

/// 菜单的外壳：`player.panel` 底、圆角 12、内边距 6，内容太高时滚动。
class _MoMenuShell extends StatelessWidget {
  const _MoMenuShell({required this.children, this.menuKey});

  final List<Widget> children;
  final Key? menuKey;

  @override
  Widget build(BuildContext context) {
    return MoPPanel(
      key: menuKey,
      padding: const EdgeInsets.all(MoSpace.s3),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

// ======================================================================
// 字幕菜单
// ======================================================================

/// 这次运行里手动载入过的外挂字幕（按视频记），切到别的字幕后它仍在列表里。
/// 下次打开视频时，用户最后选的字幕由 `MoVideoPrefs` 恢复。
final Map<String, List<String>> _moManualSubtitles = <String, List<String>>{};

/// 挂上一个本机字幕文件（字幕菜单的「加载字幕文件…」、把字幕文件拖进窗口）：只显示这一条、记住选择，字幕菜单里列出来。
/// 格式不支持（或 VobSub 缺另一半）时返回 false，什么都不动。
bool moLoadSubtitleFile(MoPlayerModel vs, String path) {
  final extension = p.extension(path).toLowerCase();
  if (!supportedSubtitleExtensions.contains(extension) || !isVobSubPairComplete(path)) return false;
  final canonical = canonicalSubtitlePath(path);
  vs.forceSetExternalSubtitle(canonical);
  vs.moRememberSubtitleState(MoSubtitlePref.external(canonical));
  final list = _moManualSubtitles.putIfAbsent(vs.currentVideoPath ?? '', () => <String>[]);
  if (!list.any((other) => moSameSubtitlePath(other, canonical))) list.add(canonical);
  return true;
}

/// 字幕菜单：标题行右边是「显示」总开关；轨道列表
/// 单选；分隔线下面是字幕延迟、载入外挂字幕、字幕样式。
class MoSubtitleMenu extends StatefulWidget {
  const MoSubtitleMenu({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  State<MoSubtitleMenu> createState() => _MoSubtitleMenuState();
}

class _MoSubtitleMenuState extends State<MoSubtitleMenu> {
  List<MoSubtitlePref> _options = const <MoSubtitlePref>[];
  // 现在实际显示的（mpv 接管时照 mpv 的 sid，[MoPlayerModel.moLiveSubtitlePref]）；还没读到时用摩多记的
  MoSubtitlePref? _live;
  bool _busy = false;

  MoPlayerModel get _vs => widget.videoState;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    List<MoSubtitlePref> options;
    try {
      options = await _vs.moSubtitleOptions();
    } catch (e) {
      debugPrint('[MoSubtitleMenu] 读取字幕列表失败: $e');
      options = const <MoSubtitlePref>[MoSubtitlePref.off()];
    }
    final manual = _moManualSubtitles[_vs.currentVideoPath ?? ''] ?? const [];
    final merged = <MoSubtitlePref>[...options];
    for (final path in manual) {
      final exists = merged.any((o) =>
          o.kind == MoSubtitleKind.external &&
          moSameSubtitlePath(o.path!, path));
      if (!exists) {
        // 插在内封轨前面，和其他外挂字幕放在一起。
        final firstEmbedded =
            merged.indexWhere((o) => o.kind == MoSubtitleKind.embedded);
        final at = firstEmbedded < 0 ? merged.length : firstEmbedded;
        merged.insert(at, MoSubtitlePref.external(path));
      }
    }
    MoSubtitlePref? live;
    try {
      live = await _vs.moLiveSubtitlePref();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _options = merged;
        _live = live;
      });
    }
  }

  bool _isCurrent(MoSubtitlePref option, MoSubtitlePref current) {
    if (option.kind != current.kind) return false;
    switch (option.kind) {
      case MoSubtitleKind.off:
        return true;
      case MoSubtitleKind.external:
        return moSameSubtitlePath(option.path!, current.path!);
      case MoSubtitleKind.embedded:
        return option.track!.index == current.track!.index;
    }
  }

  Future<void> _select(MoSubtitlePref option) async {
    if (_busy) return;
    _busy = true;
    try {
      await _vs.moApplySubtitlePref(option);
      _vs.moRememberSubtitleState(option);
    } finally {
      _busy = false;
    }
    if (mounted) setState(() => _live = option);
  }

  Future<void> _toggleVisible(bool show) async {
    if (show == _vs.moSubtitlesVisible) return;
    await _vs.moToggleSubtitles();
    if (mounted) setState(() {});
  }

  Future<void> _adjustDelay(double delta) async {
    await _vs.moAdjustSubtitleDelay(delta);
    if (mounted) setState(() {});
  }

  Future<void> _loadFile() async {
    if (kIsWeb) return;
    String? path;
    try {
      path = await FilePickerService().pickSubtitleFile();
    } catch (e) {
      debugPrint('[MoSubtitleMenu] 选择字幕文件失败: $e');
    }
    if (path == null || !mounted) return;
    if (!moLoadSubtitleFile(_vs, path)) {
      BlurSnackBar.show(context, MoPlayerText.subtitleFileUnsupported);
      return;
    }
    await _reload();
  }

  String _embeddedTitle(MoTrackPref track) {
    final language = (track.language ?? '').trim();
    final title = (track.title ?? '').trim();
    if (language.isNotEmpty) {
      // 语言名用它自己的文字写，和外挂一样。
      final name = moLanguageInOwnScript(
          getSubtitleLanguageName(language, unknownLabel: language));
      return name;
    }
    if (title.isNotEmpty) return title;
    return '#${track.index + 1}';
  }

  String _embeddedSubtitle(MoTrackPref track) {
    final parts = <String>[MoPlayerText.embedded];
    final tracks = _vs.mediaInfo.subtitle ?? const [];
    final info = track.index >= 0 && track.index < tracks.length
        ? tracks[track.index]
        : null;
    final codec = (info?.metadata['codec'] ?? info?.metadata['codec_name'] ?? '')
        .trim();
    if (codec.isNotEmpty) parts.add(moSubtitleCodecLabel(codec));
    final title = (track.title ?? '').trim();
    if (title.isNotEmpty && (track.language ?? '').trim().isNotEmpty) {
      parts.add(title);
    }
    return parts.join(' · ');
  }

  String _externalSubtitle(String path, {bool withTag = false}) {
    final parts = <String>[MoPlayerText.external];
    final video = _vs.currentVideoPath;
    if (video != null &&
        !path.toLowerCase().startsWith('http') &&
        p.equals(p.dirname(path), p.dirname(video))) {
      parts.add(MoPlayerText.sameFolder);
    }
    final ext = p.extension(path).replaceFirst('.', '').toUpperCase();
    if (ext.isNotEmpty) parts.add(ext);
    // 主文字相同（比如 .CHS.ass 和 .sc.ass 都是「简体中文」）时，第二行补上
    // 文件名里的标记，看得出是哪一个。
    if (withTag) {
      final tag = moExternalSubtitleTag(path, _vs.currentVideoPath);
      if (tag.isNotEmpty) parts.add(tag);
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final current = _live ?? _vs.moCurrentSubtitlePref();
    final visible = current.kind != MoSubtitleKind.off;
    final tracks = _options
        .where((o) => o.kind != MoSubtitleKind.off)
        .toList(growable: false);
    final video = _vs.currentVideoPath;
    final externalTitles = <String, int>{};
    for (final o in tracks) {
      if (o.kind != MoSubtitleKind.external) continue;
      final t = moExternalSubtitleTitle(o.path!, video);
      externalTitles[t] = (externalTitles[t] ?? 0) + 1;
    }
    return _MoMenuShell(
      menuKey: const ValueKey('mo-subtitle-menu'),
      children: [
        MoPMenuHead(
          title: MoPlayerText.subtitles,
          aux: MoPlayerText.show,
          trailing: MoPSwitch(
            value: visible,
            semanticLabel: MoPlayerText.show,
            onChanged: tracks.isEmpty && !visible
                ? null
                : (v) => unawaited(_toggleVisible(v)),
          ),
        ),
        if (tracks.isEmpty)
          MoPItem(title: MoPlayerText.noSubtitles),
        for (final option in tracks)
          if (option.kind == MoSubtitleKind.external)
            MoPItem(
              title: moExternalSubtitleTitle(option.path!, video),
              subtitle: _externalSubtitle(
                option.path!,
                withTag: (externalTitles[
                            moExternalSubtitleTitle(option.path!, video)] ??
                        0) >
                    1,
              ),
              tooltip: p.basename(option.path!),
              checked: _isCurrent(option, current),
              onTap: () => unawaited(_select(option)),
            )
          else
            MoPItem(
              title: _embeddedTitle(option.track!),
              subtitle: _embeddedSubtitle(option.track!),
              titleLocale: moLocaleForLanguage(option.track!.language),
              checked: _isCurrent(option, current),
              onTap: () => unawaited(_select(option)),
            ),
        const MoPSep(),
        MoPItem(
          icon: Icons.timer_outlined,
          title: MoPlayerText.subtitleDelay,
          trailing: MoPStepper(
            value: moFormatDelay(_vs.moCurrentSubtitleDelay),
            minusTooltip: MoPlayerText.delayEarlier,
            plusTooltip: MoPlayerText.delayLater,
            onMinus: () => unawaited(_adjustDelay(-0.1)),
            onPlus: () => unawaited(_adjustDelay(0.1)),
          ),
        ),
        if (!kIsWeb)
          MoPItem(
            icon: Icons.folder_open_outlined,
            title: MoPlayerText.loadSubtitle,
            onTap: () => unawaited(_loadFile()),
          ),
        MoPItem(
          icon: Icons.text_fields_rounded,
          title: MoPlayerText.subtitleStyle,
          chevron: true,
          onTap: () => MoPlayerUiScope.read(context)
              .openSettings(MoSettingsTab.subtitleStyle),
        ),
      ],
    );
  }
}

/// 字幕编码的常见写法：`ass` → ASS，`hdmv_pgs_subtitle` → PGS。
String moSubtitleCodecLabel(String codec) {
  final lower = codec.toLowerCase();
  if (lower.contains('pgs')) return 'PGS';
  if (lower.contains('dvd_sub') || lower.contains('vobsub')) return 'VobSub';
  if (lower == 'subrip' || lower == 'srt') return 'SRT';
  if (lower == 'webvtt') return 'VTT';
  return codec.toUpperCase();
}

/// 日文的轨道名单独设 `ja`，字体回退先用日文字体。
Locale? moLocaleForLanguage(String? language) {
  final lower = (language ?? '').trim().toLowerCase();
  if (lower == 'ja' || lower == 'jpn' || lower == 'jp') {
    return const Locale('ja');
  }
  return null;
}

// ======================================================================
// 音轨菜单
// ======================================================================

/// 音轨菜单：轨道列表，单选；主文字是语言，下面一行编码和声道。
/// 底座没有音频延迟和响度均衡，所以没有分隔线下面那两项。
class MoAudioMenu extends StatefulWidget {
  const MoAudioMenu({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  State<MoAudioMenu> createState() => _MoAudioMenuState();
}

class _MoAudioMenuState extends State<MoAudioMenu> {
  MoPlayerModel get _vs => widget.videoState;

  // 列表和当前那条：mpv 接管时照 mpv 的 track-list 和 aid（[MoPlayerModel.moAudioOptions]）
  List<MoAudioOption>? _tracks;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    List<MoAudioOption> tracks;
    try {
      tracks = await _vs.moAudioOptions();
    } catch (e) {
      debugPrint('[MoAudioMenu] 读取音轨列表失败: $e');
      tracks = const <MoAudioOption>[];
    }
    if (mounted) setState(() => _tracks = tracks);
  }

  String _channels(int? channels) {
    if (channels == null || channels <= 0) return '';
    return switch (channels) {
      1 => MoPlayerText.channelsMono,
      2 => MoPlayerText.channelsStereo,
      6 => MoPlayerText.channels51,
      8 => MoPlayerText.channels71,
      _ => MoPlayerText.channelsCount('$channels'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tracks = _tracks ?? const <MoAudioOption>[];
    final anyActive = tracks.any((t) => t.active);
    return _MoMenuShell(
      menuKey: const ValueKey('mo-audio-menu'),
      children: [
        MoPMenuHead(title: MoPlayerText.audio),
        if (_tracks != null && tracks.isEmpty) MoPItem(title: MoPlayerText.noAudioTracks),
        for (final t in tracks)
          Builder(builder: (context) {
            final i = t.index;
            final language = (t.language ?? '').trim();
            final title = (t.title ?? '').trim();
            final name = language.isNotEmpty
                ? getSubtitleLanguageName(language, unknownLabel: language)
                : (title.isNotEmpty ? title : '#${i + 1}');
            final heading = language.isNotEmpty && title.isNotEmpty
                ? '$name · $title'
                : name;
            final codec = (t.codec ?? '').trim();
            final sub = <String>[
              if (t.external) MoPlayerText.external,
              if (codec.isNotEmpty) codec.toUpperCase(),
              if (_channels(t.channels).isNotEmpty)
                _channels(t.channels),
            ].join(' · ');
            return MoPItem(
              title: heading,
              subtitle: sub,
              titleLocale: moLocaleForLanguage(language),
              checked: anyActive ? t.active : i == 0,
              onTap: () {
                _vs.moSelectAudioTrack(i);
                setState(() => _tracks = [
                      for (final o in tracks)
                        MoAudioOption(
                            index: o.index,
                            title: o.title,
                            language: o.language,
                            codec: o.codec,
                            channels: o.channels,
                            external: o.external,
                            active: o.index == i),
                    ]);
              },
            );
          }),
      ],
    );
  }
}

// ======================================================================
// 倍速菜单
// ======================================================================

// ======================================================================
// 截图选项菜单
// ======================================================================

/// 截图键旁边小箭头开的菜单：菜单头「截图」，右边灰字
/// 「Ctrl S 用上次选的」；两项单选「带字幕」「不带字幕」。点一项按它截一张并记住。
class MoScreenshotMenu extends StatelessWidget {
  const MoScreenshotMenu({super.key, required this.videoState, required this.onShot});

  final MoPlayerModel videoState;

  /// 点了一项：记住它、关菜单、截一张（由播放层做，提示条要用播放层的 context）。
  final void Function(bool withSubtitles) onShot;

  @override
  Widget build(BuildContext context) {
    final supported = videoState.screenshotSubtitlesSupported;
    // 当前内核截不到字幕时按不带字幕算，存下的选择不动。
    final withSubs = supported && videoState.screenshotIncludesSubtitles;
    final key = moShortcutOf('screenshot');
    return _MoMenuShell(
      menuKey: const ValueKey('mo-screenshot-menu'),
      children: [
        MoPMenuHead(
          title: MoPlayerText.screenshot,
          aux: key == null ? null : MoPlayerText.screenshotUsesLast(key),
        ),
        MoPItem(
          key: const ValueKey('mo-screenshot-with-subs'),
          title: MoPlayerText.screenshotWithSubs,
          checked: withSubs,
          value: supported ? null : MoPlayerText.kernelUnsupported,
          onTap: supported ? () => onShot(true) : null,
        ),
        MoPItem(
          key: const ValueKey('mo-screenshot-no-subs'),
          title: MoPlayerText.screenshotNoSubs,
          checked: !withSubs,
          onTap: () => onShot(false),
        ),
      ],
    );
  }
}

/// 倍速：五档一行（moSpeedPresets），没有自定义滑杆；标题行不再提示「按住 → 临时倍速」
/// （按住快进是连续跳）。
class MoSpeedMenu extends StatelessWidget {
  const MoSpeedMenu({super.key, required this.videoState});

  final MoPlayerModel videoState;

  static const List<double> presets = moSpeedPresets;

  @override
  Widget build(BuildContext context) {
    final rate = videoState.playbackRate;
    final matched = presets.where((v) => (v - rate).abs() < 0.001);
    return _MoMenuShell(
      menuKey: const ValueKey('mo-speed-menu'),
      children: [
        MoPMenuHead(title: MoPlayerText.speed),
        MoPChoiceGrid<double>(
          options: presets,
          columns: presets.length,
          selected: matched.isEmpty ? null : matched.first,
          labelOf: (v) => v == v.roundToDouble()
              ? v.toStringAsFixed(1)
              : v.toString(),
          onSelected: (v) => unawaited(videoState.setPlaybackRate(v)),
        ),
        const SizedBox(height: MoSpace.s2),
      ],
    );
  }
}

// ======================================================================
// 右键菜单
// ======================================================================

/// 画面右键菜单：内容等于控制条右半边那排按钮，最下面加「关闭视频」。
class MoContextMenuPositioned extends StatelessWidget {
  const MoContextMenuPositioned({
    super.key,
    required this.at,
    required this.area,
    required this.videoState,
  });

  final Offset at;
  final Size area;
  final MoPlayerModel videoState;

  static const double width = 240;
  static const double estimatedHeight = 9 * 32 + 1 + 16;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.of(context);
    final vs = videoState;
    final left = math
        .min(at.dx, math.max(8.0, area.width - width - 8))
        .clamp(8.0, math.max(8.0, area.width - 8))
        .toDouble();
    final top = (at.dy + estimatedHeight > area.height - 8)
        ? math.max(8.0, at.dy - estimatedHeight)
        : at.dy;
    void run(VoidCallback action) {
      ui.close();
      action();
    }

    return Positioned(
      left: left,
      top: top,
      width: width,
      child: MoPPanel(
        key: const ValueKey('mo-context-menu'),
        radius: MoRadius.lg,
        padding: const EdgeInsets.all(MoSpace.s2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MoContextItem(
              icon: Icons.subtitles_outlined,
              label: MoPlayerText.subtitles,
              hint: moShortcutOf('cycle_subtitle_track'),
              onTap: () => ui.open(MoPlayerPopup.subtitles),
            ),
            _MoContextItem(
              icon: Icons.graphic_eq_rounded,
              label: MoPlayerText.audio,
              hint: moShortcutOf('cycle_audio_track'),
              onTap: () => ui.open(MoPlayerPopup.audio),
            ),
            _MoContextItem(
              icon: Icons.speed_rounded,
              label: MoPlayerText.speed,
              hint: moFormatRate(vs.playbackRate),
              onTap: () => ui.open(MoPlayerPopup.speed),
            ),
            _MoContextItem(
              icon: Icons.playlist_play_rounded,
              label: MoPlayerText.episodes,
              hint: moShortcutOf('toggle_episode_panel'),
              onTap: moHasEpisodeList(vs)
                  ? () => ui.open(MoPlayerPopup.episodes)
                  : null,
            ),
            _MoContextItem(
              icon: Icons.photo_camera_outlined,
              label: MoPlayerText.screenshot,
              hint: moShortcutOf('screenshot'),
              onTap: () => run(() => moTakeScreenshot(context, vs)),
            ),
            _MoContextItem(
              icon: Icons.tune_rounded,
              label: MoPlayerText.settings,
              onTap: () => ui.openSettings(MoSettingsTab.picture),
            ),
            _MoContextItem(
              icon: vs.isFullscreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              label: vs.isFullscreen
                  ? MoPlayerText.exitFullscreen
                  : MoPlayerText.fullscreen,
              hint: moShortcutOf('fullscreen'),
              onTap: () => run(() => unawaited(vs.toggleFullscreen())),
            ),
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(
                  horizontal: MoSpace.s4, vertical: MoSpace.s2),
              color: MoPlayerColors.panelDivider,
            ),
            _MoContextItem(
              key: const ValueKey('mo-context-close-video'),
              icon: Icons.close_rounded,
              label: MoPlayerText.closeVideo,
              onTap: () => run(() =>
                  MoPlayerLayerScope.maybeOf(context)?.onCloseVideo?.call()),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoContextItem extends StatelessWidget {
  const _MoContextItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final IconData icon;
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return MoPressableSurface(
      onTap: onTap,
      semanticLabel: label,
      radius: MoRadius.sm,
      builder: (hovered) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: MoSpace.s4),
        decoration: BoxDecoration(
          color: hovered && enabled ? MoPlayerColors.hover : null,
          borderRadius: BorderRadius.circular(MoRadius.sm),
        ),
        child: Row(
          children: [
            Icon(icon,
                size: MoSize.icon.sm,
                color: enabled
                    ? MoPlayerColors.textSecondary
                    : MoPlayerColors.textDisabled),
            const SizedBox(width: MoSpace.s4),
            Expanded(
              child: Text(
                label,
                style: MoText.bodySm.copyWith(
                  color: enabled
                      ? MoPlayerColors.text
                      : MoPlayerColors.textDisabled,
                ),
              ),
            ),
            if (hint != null)
              Text(
                hint!,
                style: MoText.num(MoText.caption)
                    .copyWith(color: MoPlayerColors.textTertiary),
              ),
          ],
        ),
      ),
    );
  }
}
