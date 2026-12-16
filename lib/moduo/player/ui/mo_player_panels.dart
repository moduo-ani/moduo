import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nipaplay/models/watch_history_model.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_controller.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_danmaku_page.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_overlay.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_primitives.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_text.dart';
import 'package:nipaplay/moduo/player/ui/mo_playlist_view.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/themes/nipaplay/widgets/blur_snackbar.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:path/path.dart' as p;

/// 右侧面板的外壳（`.p-side`）：标题、关闭键、可选的页签、可滚动的内容。
class _MoSidePanel extends StatelessWidget {
  const _MoSidePanel({
    required this.title,
    required this.body,
    this.tabs,
    this.panelKey,
  });

  final String title;
  final Widget? tabs;
  final Widget body;
  final Key? panelKey;

  @override
  Widget build(BuildContext context) {
    return MoPPanel(
      key: panelKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                MoSpace.s6, MoSpace.s5, MoSpace.s4, MoSpace.s4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        MoText.titleSm.copyWith(color: MoPlayerColors.text),
                  ),
                ),
                const SizedBox(width: MoSpace.s4),
                MoPButton(
                  icon: Icons.close_rounded,
                  tooltip: '${MoPlayerText.close}  Esc',
                  size: MoPButtonSize.small,
                  onTap: MoPlayerUiScope.read(context).close,
                ),
              ],
            ),
          ),
          if (tabs != null) tabs!,
          Expanded(child: body),
        ],
      ),
    );
  }
}

// ======================================================================
// 选集面板
// ======================================================================

/// 选集面板：标题是番名，一集一行：集数、16:9
/// 缩略图、标题、一行状态加时长；当前集有底色、青色字、缩略图底边进度；打开时
/// 滚到当前集；单击就切集。
///
/// 读剧集和切集都用底座的 `PlaylistMenu`（本机文件夹、WebDAV、SMB、共享媒体库、
/// Jellyfin、Emby 各有各的读法），这里只换外观。底座只有一个列表，所以没有
/// 「剧集 / 播放列表」两个页签；也读不到未放送的集和总集数。
class MoEpisodesPanel extends StatelessWidget {
  const MoEpisodesPanel({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.read(context);
    return videoState.buildPlaylist(
      onClose: ui.close,
      builder: (context, view) {
        // 标题写番名，没识别出来时写文件夹名。
        final title = moEpisodesPanelTitle(
          animeId: videoState.animeId,
          animeTitle: videoState.animeTitle,
          videoPath: videoState.currentVideoPath,
        );
        return _MoSidePanel(
          panelKey: const ValueKey('mo-episodes-panel'),
          title: title,
          body: _MoEpisodeList(view: view, videoState: videoState),
        );
      },
    );
  }
}

class _MoEpisodeList extends StatefulWidget {
  const _MoEpisodeList({required this.view, required this.videoState});

  final MoPlaylistView view;
  final MoPlayerModel videoState;

  @override
  State<_MoEpisodeList> createState() => _MoEpisodeListState();
}

class _MoEpisodeListState extends State<_MoEpisodeList> {
  static const double _rowExtent = 66;
  final ScrollController _scroll = ScrollController();
  final Map<String, WatchHistoryItem?> _history = <String, WatchHistoryItem?>{};
  bool _scrolledToCurrent = false;
  List<String>? _rowsFor;
  List<MoEpisodeRowText> _rows = const <MoEpisodeRowText>[];

  /// 排序和每行文字只在列表变了时重算。
  List<MoEpisodeRowText> _rowsOf(MoPlaylistView view) {
    if (!identical(_rowsFor, view.paths)) {
      _rowsFor = view.paths;
      _rows = moEpisodeRows(view.paths, view.displayNameOf);
    }
    return _rows;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _ensureHistory(String path) {
    if (_history.containsKey(path)) return;
    final remote = widget.view.remoteHistoryOf(path);
    _history[path] = remote;
    if (remote != null) return;
    unawaited(WatchHistoryManager.getHistoryItem(path).then((item) {
      if (!mounted || item == null) return;
      setState(() => _history[path] = item);
    }).catchError((Object e) {
      debugPrint('[MoEpisodesPanel] 读取观看记录失败: $e');
    }));
  }

  void _scrollToCurrentOnce(List<String> paths) {
    if (_scrolledToCurrent || paths.isEmpty) return;
    final index = paths.indexWhere(widget.view.isCurrent);
    if (index < 0) return;
    _scrolledToCurrent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final viewport = _scroll.position.viewportDimension;
      final target = (index * _rowExtent - (viewport - _rowExtent) / 2)
          .clamp(0.0, _scroll.position.maxScrollExtent);
      _scroll.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    if (view.loading) {
      return _MoPanelMessage(text: MoPlayerText.loadingEpisodes);
    }
    if (view.error != null) {
      return _MoPanelMessage(text: MoPlayerText.episodesLoadFailed);
    }
    if (view.paths.isEmpty) {
      return _MoPanelMessage(text: MoPlayerText.noEpisodes);
    }
    // 摩多：按解析出的集数排，序号写真实集数。
    final rows = _rowsOf(view);
    final paths = <String>[for (final row in rows) row.path];
    _scrollToCurrentOnce(paths);
    return ListView.builder(
      key: const ValueKey('mo-episode-list'),
      controller: _scroll,
      padding: const EdgeInsets.all(MoSpace.s3),
      itemExtent: _rowExtent,
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        final path = row.path;
        _ensureHistory(path);
        return _MoEpisodeRow(
          number: row.number,
          name: row.name,
          tooltip: row.tooltip,
          current: view.isCurrent(path),
          history: _history[path],
          videoState: widget.videoState,
          onTap: () => unawaited(view.play(path)),
        );
      },
    );
  }
}

class _MoEpisodeRow extends StatelessWidget {
  const _MoEpisodeRow({
    required this.number,
    required this.name,
    this.tooltip = '',
    required this.current,
    required this.history,
    required this.videoState,
    required this.onTap,
  });

  final String number;
  final String name;

  /// 完整文件名。
  final String tooltip;
  final bool current;
  final WatchHistoryItem? history;
  final MoPlayerModel videoState;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = history;
    final watched = !current && h != null && h.watchProgress >= 0.9;
    final durationMs = current
        ? videoState.duration.inMilliseconds
        : (h?.duration ?? 0);
    final String status;
    if (current) {
      status =
          '${MoPlayerText.playingNow} · ${moFormatClock(videoState.position)}';
    } else if (watched) {
      status = MoPlayerText.watched;
    } else if (h != null && h.lastPosition > 0) {
      status =
          '${MoPlayerText.watchedTo} ${moFormatClock(Duration(milliseconds: h.lastPosition))}';
    } else {
      status = MoPlayerText.unwatched;
    }
    final meta = durationMs > 0
        ? '$status · ${moFormatClock(Duration(milliseconds: durationMs))}'
        : status;
    final progress = current
        ? videoState.progress
        : (h != null && !watched ? h.watchProgress : 0.0);
    final thumbPath = h?.thumbnailPath;
    return MoPressableSurface(
      onTap: current ? null : onTap,
      semanticLabel: name,
      radius: MoRadius.md,
      builder: (hovered) => Container(
        padding: const EdgeInsets.symmetric(
            horizontal: MoSpace.s4, vertical: MoSpace.s3),
        decoration: BoxDecoration(
          color: current
              ? MoPlayerColors.selected
              : hovered
                  ? MoPlayerColors.hover
                  : null,
          borderRadius: BorderRadius.circular(MoRadius.md),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                number,
                textAlign: TextAlign.right,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: MoText.num(MoText.bodySm).copyWith(
                  color: current
                      ? MoPlayerColors.accentText
                      : MoPlayerColors.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: MoSpace.s5),
            ClipRRect(
              borderRadius: BorderRadius.circular(MoRadius.sm),
              child: SizedBox(
                width: 96,
                height: 54,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumbPath != null &&
                        thumbPath.isNotEmpty &&
                        File(thumbPath).existsSync())
                      Image.file(
                        File(thumbPath),
                        fit: BoxFit.cover,
                        cacheWidth: 192,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                            color: Color.fromRGBO(255, 255, 255, 0.06)),
                      )
                    else
                      const ColoredBox(
                          color: Color.fromRGBO(255, 255, 255, 0.06)),
                    if (progress > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 3,
                        child: Stack(children: [
                          const Positioned.fill(
                              child: ColoredBox(color: Color(0x80000000))),
                          FractionallySizedBox(
                            widthFactor: progress.clamp(0.0, 1.0),
                            child: const ColoredBox(
                                color: MoPlayerColors.accent),
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: MoSpace.s5),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 完整文件名放 tooltip。
                  Tooltip(
                    message: tooltip.isEmpty ? name : tooltip,
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoText.bodySm.copyWith(
                        color: current
                            ? MoPlayerColors.accentText
                            : watched
                                ? MoPlayerColors.textSecondary
                                : MoPlayerColors.text,
                      ),
                    ),
                  ),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoText.num(MoText.caption)
                        .copyWith(color: MoPlayerColors.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoPanelMessage extends StatelessWidget {
  const _MoPanelMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(MoSpace.s6),
      child: Text(
        text,
        style: MoText.bodySm.copyWith(color: MoPlayerColors.textTertiary),
      ),
    );
  }
}

// ======================================================================
// 播放设置面板
// ======================================================================

/// 播放设置面板：四个页签，画面、字幕样式、弹幕（见 `mo_player_danmaku_page.dart`）、播放信息。
/// 所有设置即时生效，没有保存按钮。底座没有的设置项不出现。
class MoSettingsPanel extends StatelessWidget {
  const MoSettingsPanel({
    super.key,
    required this.videoState,
    this.compact = false,
    this.trackItems = false,
  });

  final MoPlayerModel videoState;

  /// 窄窗口：控制条上收起的音轨和截图放进「画面」页。
  final bool compact;

  /// 由 mpv 接管时的右栏（没有摩多的控制条）：「画面」页最上面放字幕、音轨两项，打开同一栏里的字幕、音轨菜单。
  final bool trackItems;

  @override
  Widget build(BuildContext context) {
    final ui = MoPlayerUiScope.of(context);
    final tab = ui.settingsTab;
    const tabs = <MoSettingsTab>[
      MoSettingsTab.picture,
      MoSettingsTab.subtitleStyle,
      MoSettingsTab.danmaku,
      MoSettingsTab.info,
    ];
    final Widget body = switch (tab) {
      MoSettingsTab.subtitleStyle => MoSubtitleStylePage(videoState: videoState),
      MoSettingsTab.info => MoPlaybackInfoPage(videoState: videoState),
      MoSettingsTab.danmaku => MoDanmakuPage(videoState: videoState),
      _ => MoPicturePage(videoState: videoState, compact: compact, trackItems: trackItems),
    };
    return _MoSidePanel(
      panelKey: const ValueKey('mo-settings-panel'),
      title: MoPlayerText.settings,
      tabs: MoPTabs(
        labels: <String>[
          MoPlayerText.tabPicture,
          MoPlayerText.tabSubtitleStyle,
          MoPlayerText.tabDanmaku,
          MoPlayerText.tabInfo,
        ],
        selected: tabs.indexOf(tab),
        onSelected: (i) => ui.selectSettingsTab(tabs[i]),
      ),
      body: KeyedSubtree(key: ValueKey(tab), child: body),
    );
  }
}

class _MoPageScroll extends StatelessWidget {
  const _MoPageScroll({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(MoSpace.s3),
      children: children,
    );
  }
}

/// 「画面」页：画面比例、画质（硬件解码）、播放（跳过片头片尾、播完自动下一集、
/// 快进快退步长）。
class MoPicturePage extends StatefulWidget {
  const MoPicturePage({
    super.key,
    required this.videoState,
    this.compact = false,
    this.trackItems = false,
  });

  final MoPlayerModel videoState;
  final bool compact;
  final bool trackItems;

  @override
  State<MoPicturePage> createState() => _MoPicturePageState();
}

class _MoPicturePageState extends State<MoPicturePage> {
  static const List<double> _seekSteps = <double>[1, 5, 10, 15, 30];
  static List<(VideoAspectMode, String)> get _aspects =>
      <(VideoAspectMode, String)>[
        (VideoAspectMode.contain, MoPlayerText.aspectAuto),
        (VideoAspectMode.ratio16x9, '16:9'),
        (VideoAspectMode.ratio4x3, '4:3'),
        (VideoAspectMode.cover, MoPlayerText.aspectCover),
        (VideoAspectMode.fill, MoPlayerText.aspectFill),
      ];

  String? _decoder;
  bool _seekStepOpen = false;

  MoPlayerModel get _vs => widget.videoState;

  @override
  void initState() {
    super.initState();
    unawaited(_readDecoder());
  }

  Future<void> _readDecoder() async {
    final value = await _vs.getLiveProperty('hwdec-current');
    if (!mounted) return;
    setState(() => _decoder = value);
  }

  String _decoderLabel() {
    final v = (_decoder ?? '').trim();
    if (_decoder == null) return '';
    if (v.isEmpty || v == 'no' || v == 'false') {
      return MoPlayerText.decoderSoftwareNow;
    }
    return MoPlayerText.decoderNow(v.toUpperCase());
  }

  String _stepLabel(double s) =>
      MoPlayerText.secondsValue(s == s.roundToDouble() ? '${s.round()}' : '$s');

  @override
  Widget build(BuildContext context) {
    final vs = _vs;
    final ui = MoPlayerUiScope.read(context);
    final aspectSelected = _aspects
        .where((a) => a.$1 == vs.videoAspectMode)
        .map((a) => a.$1)
        .firstOrNull;
    final step = vs.seekStepSeconds;
    return _MoPageScroll(
      children: [
        if (widget.trackItems) ...[
          MoPItem(
            icon: Icons.subtitles_outlined,
            title: MoPlayerText.subtitles,
            chevron: true,
            onTap: () => ui.open(MoPlayerPopup.subtitles),
          ),
          MoPItem(
            icon: Icons.graphic_eq_rounded,
            title: MoPlayerText.audio,
            chevron: true,
            onTap: () => ui.open(MoPlayerPopup.audio),
          ),
        ],
        if (widget.compact) ...[
          MoPLabel(MoPlayerText.more),
          MoPItem(
            icon: Icons.graphic_eq_rounded,
            title: MoPlayerText.audio,
            chevron: true,
            onTap: () => ui.open(MoPlayerPopup.audio),
          ),
          MoPItem(
            icon: Icons.photo_camera_outlined,
            title: MoPlayerText.screenshot,
            value: moShortcutOf('screenshot'),
            onTap: () => moTakeScreenshot(context, vs),
          ),
        ],
        if (vs.supportsVideoAspectModes) ...[
          MoPLabel(MoPlayerText.aspectRatio),
          MoPChoiceGrid<VideoAspectMode>(
            options: _aspects.map((a) => a.$1).toList(),
            selected: aspectSelected,
            columns: 5,
            topPadding: MoSpace.s2,
            labelOf: (m) => _aspects.firstWhere((a) => a.$1 == m).$2,
            onSelected: (m) => unawaited(vs.setVideoAspectMode(m)),
          ),
        ],
        MoPLabel(MoPlayerText.quality),
        MoPItem(
          title: MoPlayerText.hardwareDecoding,
          subtitle: _decoderLabel(),
          trailing: MoPSwitch(
            value: vs.useHardwareDecoder,
            semanticLabel: MoPlayerText.hardwareDecoding,
            onChanged: (v) async {
              await vs.setHardwareDecoderEnabled(v);
              await Future<void>.delayed(const Duration(milliseconds: 600));
              await _readDecoder();
            },
          ),
        ),
        MoPLabel(MoPlayerText.playback),
        MoPItem(
          title: MoPlayerText.skipOpening,
          subtitle: MoPlayerText.skipOpeningSub,
          trailing: MoPSwitch(
            value: vs.introSkipEnabled,
            semanticLabel: MoPlayerText.skipOpening,
            onChanged: (v) => unawaited(vs.setIntroSkipEnabled(v)),
          ),
        ),
        MoPItem(
          title: MoPlayerText.autoNext,
          trailing: MoPSwitch(
            value: vs.playbackEndAction == PlaybackEndAction.autoNext,
            semanticLabel: MoPlayerText.autoNext,
            onChanged: (v) => unawaited(vs.setPlaybackEndAction(
                v ? PlaybackEndAction.autoNext : PlaybackEndAction.pause)),
          ),
        ),
        MoPItem(
          title: MoPlayerText.seekStep,
          value: _stepLabel(step),
          chevron: true,
          onTap: () => setState(() => _seekStepOpen = !_seekStepOpen),
        ),
        if (_seekStepOpen)
          MoPChoiceGrid<double>(
            options: _seekSteps,
            selected: _seekSteps
                .where((s) => (s - step).abs() < 0.001)
                .firstOrNull,
            columns: 5,
            topPadding: MoSpace.s2,
            labelOf: _stepLabel,
            onSelected: (s) => unawaited(vs.setSeekStepSeconds(s)),
          ),
      ],
    );
  }
}

/// 「字幕样式」页：字号、离底边、描边粗细、阴影、字体、特效字幕是否套用，
/// 最下面「恢复默认」只恢复样式。改动直接反映在画面的字幕上。
class MoSubtitleStylePage extends StatefulWidget {
  const MoSubtitleStylePage({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  State<MoSubtitleStylePage> createState() => _MoSubtitleStylePageState();
}

class _MoSubtitleStylePageState extends State<MoSubtitleStylePage> {
  /// 离底边最多 50%，再往上就不是「底边」了。
  static const double _maxFromBottom = 50;
  static const double _maxBorder = 10;
  bool _fontsOpen = false;
  List<String>? _fonts;
  double _lastShadow = 1.0;

  MoPlayerModel get _vs => widget.videoState;

  bool get _fullStyle => _vs.kernelName == 'Media Kit';

  Future<void> _openFonts() async {
    setState(() => _fontsOpen = !_fontsOpen);
    if (_fonts != null || !_fontsOpen) return;
    try {
      final fonts = await _vs.listSubtitleFonts();
      if (mounted) setState(() => _fonts = fonts);
    } catch (e) {
      debugPrint('[MoSubtitleStyle] 读取字体失败: $e');
      if (mounted) setState(() => _fonts = const <String>[]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vs = _vs;
    const minScale = VideoPlayerState.minSubtitleScale;
    const maxScale = VideoPlayerState.maxSubtitleScale;
    final scale = vs.subtitleScale;
    final fromBottom = (100 - vs.subtitlePosition).clamp(0.0, _maxFromBottom);
    final border = vs.subtitleBorderSize.clamp(0.0, _maxBorder);
    final shadow = vs.subtitleShadowOffset;
    if (shadow > 0) _lastShadow = shadow;
    final fontName = vs.subtitleFontName.trim();
    return _MoPageScroll(
      children: [
        MoPLabel(MoPlayerText.sizeAndPosition),
        MoPSliderRow(
          name: MoPlayerText.fontSize,
          value: (scale - minScale) / (maxScale - minScale),
          display: '${(scale * 100).round()}%',
          onChanged: (f) {
            final v = minScale + f * (maxScale - minScale);
            unawaited(vs.setSubtitleScale((v * 20).round() / 20));
          },
        ),
        if (_fullStyle)
          MoPSliderRow(
            name: MoPlayerText.fromBottom,
            value: fromBottom / _maxFromBottom,
            display: '${fromBottom.round()}%',
            onChanged: (f) {
              final v = (f * _maxFromBottom).roundToDouble();
              unawaited(vs.setSubtitlePosition(100 - v));
            },
          ),
        if (_fullStyle) ...[
          MoPLabel(MoPlayerText.outline),
          MoPSliderRow(
            name: MoPlayerText.outlineWidth,
            value: border / _maxBorder,
            display: border.toStringAsFixed(1),
            onChanged: (f) => unawaited(vs.setSubtitleBorderSize(
                (f * _maxBorder * 2).round() / 2)),
          ),
          MoPItem(
            title: MoPlayerText.shadow,
            trailing: MoPSwitch(
              value: shadow > 0,
              semanticLabel: MoPlayerText.shadow,
              onChanged: (v) =>
                  unawaited(vs.setSubtitleShadowOffset(v ? _lastShadow : 0)),
            ),
          ),
          MoPLabel(MoPlayerText.font),
          MoPItem(
            title: MoPlayerText.font,
            value: fontName.isEmpty ? MoPlayerText.followSubtitleFile : fontName,
            chevron: true,
            onTap: () => unawaited(_openFonts()),
          ),
          if (_fontsOpen) ...[
            MoPItem(
              title: MoPlayerText.followSubtitleFile,
              checked: fontName.isEmpty,
              onTap: () => unawaited(vs.setSubtitleFontName('')),
            ),
            for (final font in _fonts ?? const <String>[])
              MoPItem(
                title: font,
                checked: fontName == font,
                onTap: () => unawaited(vs.setSubtitleFontName(font)),
              ),
          ],
          const MoPSep(),
          MoPItem(
            title: MoPlayerText.applyToAss,
            subtitle: MoPlayerText.applyToAssSub,
            trailing: MoPSwitch(
              value: vs.subtitleOverrideMode == SubtitleStyleOverrideMode.force,
              semanticLabel: MoPlayerText.applyToAss,
              onChanged: (v) => unawaited(vs.setSubtitleOverrideMode(v
                  ? SubtitleStyleOverrideMode.force
                  : VideoPlayerState.defaultSubtitleOverrideMode)),
            ),
          ),
        ] else
          const MoPSep(),
        MoPItem(
          key: const ValueKey('mo-reset-subtitle-style'),
          icon: Icons.restart_alt_rounded,
          title: MoPlayerText.resetStyle,
          onTap: () => unawaited(vs.moResetSubtitleStyle()),
        ),
      ],
    );
  }
}

/// 「播放信息」页：文件、视频、音频、现在四组名值表（名字 76 宽），最下面
/// 「复制全部信息」。数据读 libmpv 的实时属性，每秒刷新；读不到的项不显示。
class MoPlaybackInfoPage extends StatefulWidget {
  const MoPlaybackInfoPage({super.key, required this.videoState});

  final MoPlayerModel videoState;

  @override
  State<MoPlaybackInfoPage> createState() => _MoPlaybackInfoPageState();
}

class _MoPlaybackInfoPageState extends State<MoPlaybackInfoPage> {
  static const List<String> _props = <String>[
    'video-codec',
    'current-tracks/video/codec-profile',
    'video-params/pixelformat',
    'video-bitrate',
    'container-fps',
    'video-params/w',
    'video-params/h',
    'video-params/colormatrix',
    'video-params/primaries',
    'video-params/gamma',
    'audio-codec-name',
    'audio-params/samplerate',
    'audio-params/channel-count',
    'audio-bitrate',
    'hwdec-current',
    'estimated-vf-fps',
    'display-fps',
    'frame-drop-count',
    'decoder-frame-drop-count',
    'demuxer-cache-duration',
    'cache-speed',
  ];

  Map<String, String> _values = const <String, String>{};
  Timer? _timer;

  MoPlayerModel get _vs => widget.videoState;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final results = await Future.wait(
        _props.map((name) => _vs.getLiveProperty(name)));
    if (!mounted) return;
    final next = <String, String>{};
    for (var i = 0; i < _props.length; i++) {
      final v = results[i]?.trim();
      if (v != null && v.isNotEmpty) next[_props[i]] = v;
    }
    setState(() => _values = next);
  }

  String? _v(String key) => _values[key];

  double? _num(String key) => double.tryParse(_values[key] ?? '');

  static String _kbps(double bitsPerSecond) {
    final kbps = (bitsPerSecond / 1000).round();
    final s = kbps.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return '$s kbps';
  }

  static String _bytes(num bytes) {
    const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
    var v = bytes.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return i == 0 ? '${v.round()} ${units[i]}' : '${v.toStringAsFixed(1)} ${units[i]}';
  }

  /// 每组是 (名字, 值, 第二行小字)。
  List<(String, List<(String, String, String?)>)> _groups() {
    final vs = _vs;
    final path = vs.currentVideoPath ?? '';
    final isLocal = path.isNotEmpty &&
        !path.contains('://') &&
        !kIsWeb &&
        File(path).existsSync();
    String? size;
    if (isLocal) {
      try {
        size = _bytes(File(path).lengthSync());
      } catch (_) {}
    }
    final duration = moFormatClock(vs.duration);
    final file = <(String, String, String?)>[
      if (path.isNotEmpty) (MoPlayerText.infoFileName, p.basename(path), null),
      if (path.isNotEmpty) (MoPlayerText.infoLocation, p.dirname(path), null),
      (MoPlayerText.infoSize, size == null ? duration : '$size · $duration', null),
    ];

    final videoTracks = vs.mediaInfo.video ?? const [];
    final codec = videoTracks.isEmpty ? null : videoTracks.first.codec;
    final w = _num('video-params/w')?.round() ?? codec?.width;
    final h = _num('video-params/h')?.round() ?? codec?.height;
    final color = moColorLabel(
      matrix: _v('video-params/colormatrix'),
      gamma: _v('video-params/gamma'),
    );
    final video = <(String, String, String?)>[
      if (w != null && h != null && w > 0 && h > 0) (MoPlayerText.infoResolution, '$w × $h', null),
      if ((_v('video-codec') ?? codec?.name) != null)
        (MoPlayerText.infoCodec, moVideoCodecLabel(
          _v('video-codec') ?? codec!.name!,
          profile: _v('current-tracks/video/codec-profile'),
          pixelFormat: _v('video-params/pixelformat'),
        ), null),
      if (_num('video-bitrate') != null && _num('video-bitrate')! > 0)
        (MoPlayerText.infoBitrate, _kbps(_num('video-bitrate')!), null),
      if (_num('container-fps') != null)
        (MoPlayerText.infoFrameRate,
            MoPlayerText.infoFps(_num('container-fps')!.toStringAsFixed(3)), null),
      if (color.isNotEmpty) (MoPlayerText.infoColor, color, null),
    ];

    final sampleRate = _num('audio-params/samplerate');
    final channels = _num('audio-params/channel-count')?.round();
    final audio = <(String, String, String?)>[
      if (_v('audio-codec-name') != null)
        (MoPlayerText.infoCodec, [
          _v('audio-codec-name')!.toUpperCase(),
          if (sampleRate != null) '${(sampleRate / 1000).toStringAsFixed(1)} kHz',
          if (channels != null) MoPlayerText.channelsCount('$channels'),
        ].join(' · '), null),
      if (_num('audio-bitrate') != null && _num('audio-bitrate')! > 0)
        (MoPlayerText.infoBitrate, _kbps(_num('audio-bitrate')!), null),
    ];

    final hw = (_v('hwdec-current') ?? '').trim();
    final outFps = _num('estimated-vf-fps');
    final displayFps = _num('display-fps');
    final drops = _v('frame-drop-count');
    final decDrops = _v('decoder-frame-drop-count');
    final cache = _num('demuxer-cache-duration');
    final speed = _num('cache-speed');
    final now = <(String, String, String?)>[
      if (_values.containsKey('hwdec-current'))
        (MoPlayerText.infoDecoder,
            hw.isEmpty || hw == 'no'
                ? MoPlayerText.infoSoftware
                : MoPlayerText.infoHardware(hw.toUpperCase()),
            null),
      if (outFps != null)
        (MoPlayerText.infoOutputFps, MoPlayerText.infoFps(outFps.toStringAsFixed(2)),
            displayFps == null ? null : MoPlayerText.infoDisplay('${displayFps.round()}')),
      if (drops != null || decDrops != null)
        (MoPlayerText.infoDropped,
            MoPlayerText.infoDrops('${decDrops ?? 0}', '${drops ?? 0}'), null),
      if (cache != null)
        (MoPlayerText.infoBuffer, MoPlayerText.secondsValue(cache.toStringAsFixed(1)), null),
      if (speed != null && speed > 0)
        (MoPlayerText.infoReadSpeed, '${_bytes(speed)}/s', null),
    ];
    return <(String, List<(String, String, String?)>)>[
      (MoPlayerText.groupFile, file),
      if (video.isNotEmpty) (MoPlayerText.groupVideo, video),
      if (audio.isNotEmpty) (MoPlayerText.groupAudio, audio),
      if (now.isNotEmpty) (MoPlayerText.groupNow, now),
    ];
  }

  String _plainText(List<(String, List<(String, String, String?)>)> groups) {
    final b = StringBuffer();
    for (final (name, rows) in groups) {
      b.writeln('[$name]');
      for (final (k, v, sub) in rows) {
        b.writeln(sub == null ? '$k: $v' : '$k: $v（$sub）');
      }
    }
    return b.toString().trimRight();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups();
    return _MoPageScroll(
      children: [
        for (final (name, rows) in groups) ...[
          MoPLabel(name),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                MoSpace.s4, MoSpace.s2, MoSpace.s4, MoSpace.s4),
            child: Column(
              children: [
                for (final (k, v, sub) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: MoSpace.s3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 76,
                          child: Text(
                            k,
                            style: MoText.bodySm.copyWith(
                                color: MoPlayerColors.textTertiary),
                          ),
                        ),
                        const SizedBox(width: MoSpace.s5),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v,
                                style: MoText.num(MoText.bodySm)
                                    .copyWith(color: MoPlayerColors.text),
                              ),
                              if (sub != null)
                                Text(
                                  sub,
                                  style: MoText.caption.copyWith(
                                      color: MoPlayerColors.textTertiary),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const MoPSep(),
        MoPItem(
          icon: Icons.content_copy_rounded,
          title: MoPlayerText.copyAll,
          value: MoPlayerText.copyAllHint,
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: _plainText(groups)));
            if (context.mounted) {
              BlurSnackBar.show(context, MoPlayerText.copied);
            }
          },
        ),
      ],
    );
  }
}
