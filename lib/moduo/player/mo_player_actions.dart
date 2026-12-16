import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:nipaplay/moduo/player/mo_player_ui_bridge.dart';
import 'package:nipaplay/moduo/player/mo_series_track_prefs.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_paths.dart';
import 'package:nipaplay/moduo/player/mo_track_memory.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/utils/globals.dart' as globals;
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// 摩多在播放器上加的动作：每个视频记住音轨和字幕、字幕开关和轮换、
/// 字幕偏移、静音、原画截图、窗口置顶。快捷键和菜单都走这里，保证「用户自己
/// 选的」都记进 [MoVideoPrefs]，自动加载和恢复时的选择不记。
extension MoPlayerActions on VideoPlayerState {
  bool get _moRemembers =>
      !MoVideoPrefs.isManagedElsewhere(currentVideoPath ?? '');

  // ---------------------------------------------------------------- 音轨

  /// 用户选了一条音轨：切过去并记住。mpv 接管时不马上记：留个记号，等 mpv 的 `aid` 真变了再按 mpv 自己的
  /// `track-list` 记（[MoTrackMemory]、[moRecordConfirmedTrack]）。
  ///
  /// [index]：mpv 接管时是 [moAudioOptions] 里的第几条（mpv `track-list` 里音轨的顺序，菜单就是照它列的），直接设 mpv
  /// 的 `aid`；不是 mpv 接管时是摩多轨道表里的序号。
  void moSelectAudioTrack(int index) {
    if (MoTrackMemory.mpvConfirms) {
      unawaited(_moSelectAudioOnMpv(index));
      return;
    }
    player.activeAudioTracks = <int>[index];
    if (!_moRemembers) return;
    final tracks = player.mediaInfo.audio;
    final info = tracks != null && index >= 0 && index < tracks.length
        ? tracks[index]
        : null;
    unawaited(MoVideoPrefs.instance.saveAudio(
      currentVideoPath,
      MoTrackPref(index: index, title: info?.title, language: info?.language),
    ));
    // 同一部番也记一份（按特征，不按序号），下一集照着选
    final feature = MoTrackFeature(title: info?.title, language: info?.language);
    if (!feature.isEmpty) {
      unawaited(MoSeriesTrackPrefs.instance
          .saveAudio(MoSeriesTrackPrefs.instance.keysFor(currentVideoPath, animeId), feature));
    }
  }

  Future<void> _moSelectAudioOnMpv(int index) async {
    if (_moRemembers) MoTrackMemory.noteIntent('audio', currentVideoPath);
    final list = await moMpvTrackList(player);
    final audio = [for (final t in list ?? const <MoMpvTrack>[]) if (t.type == 'audio') t];
    if (index < 0 || index >= audio.length) {
      if (list == null) player.activeAudioTracks = <int>[index];   // 读不到 mpv 的轨道表：照旧
      return;
    }
    player.setProperty('aid', '${audio[index].id}');
  }

  /// 音轨菜单的列表（控制条的音轨菜单、右栏面板）。mpv 接管时照 mpv 的 `track-list` 列、当前那条看 mpv 的 `aid`
  /// （摩多自己的轨道表开片后一小段时间里会被清空重建，照它列会少、会标错）；序号给 [moSelectAudioTrack] 用。
  Future<List<MoAudioOption>> moAudioOptions() async {
    if (MoTrackMemory.mpvConfirms) {
      final list = await moMpvTrackList(player);
      if (list != null) {
        final aid = await _moMpvId('aid');
        final audio = [for (final t in list) if (t.type == 'audio') t];
        return [
          for (var i = 0; i < audio.length; i++)
            MoAudioOption(
              index: i,
              title: audio[i].title,
              language: audio[i].lang,
              codec: audio[i].codec,
              channels: audio[i].channels,
              external: audio[i].external,
              active: '${audio[i].id}' == aid,
            ),
        ];
      }
    }
    final tracks = player.mediaInfo.audio ?? const [];
    final active = player.activeAudioTracks;
    final current = active.isEmpty ? 0 : active.first;
    return [
      for (var i = 0; i < tracks.length; i++)
        MoAudioOption(
          index: i,
          title: tracks[i].title,
          language: tracks[i].language,
          codec: tracks[i].codec.name ?? tracks[i].metadata['codec'],
          channels: tracks[i].codec.channels,
          external: tracks[i].isExternal,
          active: current == i,
        ),
    ];
  }

  /// 切到下一条音轨（快捷键）。返回切到的音轨名；只有一条或没有时返回 null。mpv 接管时「现在是哪条、下一条是哪条」
  /// 都看 mpv 的 `track-list` 和 `aid`，直接设 mpv 的 `aid`：摩多自己的轨道表开片后一小段时间里会被重置，照它算
  /// 下一条会切错。
  Future<String?> moCycleAudioTrack() async {
    if (MoTrackMemory.mpvConfirms) {
      final list = await moMpvTrackList(player);
      if (list != null) {
        final audio = [for (final t in list) if (t.type == 'audio') t];
        if (audio.length < 2) return null;
        final aid = await _moMpvId('aid');
        final at = audio.indexWhere((t) => '${t.id}' == aid);
        final next = audio[(at + 1) % audio.length];
        if (_moRemembers) MoTrackMemory.noteIntent('audio', currentVideoPath);
        player.setProperty('aid', '${next.id}');
        return _moTrackLabel(next.title, next.lang, audio.indexOf(next));
      }
    }
    final tracks = player.mediaInfo.audio;
    if (tracks == null || tracks.length < 2) return null;
    final active = player.activeAudioTracks;
    final current = active.isEmpty ? 0 : active.first;
    final next = (current + 1) % tracks.length;
    moSelectAudioTrack(next);
    final info = tracks[next];
    return _moTrackLabel(info.title, info.language, next);
  }

  // ---------------------------------------------------------------- 字幕

  /// 用户改了字幕之后调用：把当前状态（关、内封第几条、外挂哪个文件）记住。
  /// - mpv 接管、切的是内封轨或关：不马上记，留个记号，等 mpv 的 `sid` 真变了再按 mpv 自己的 `track-list` 记
  ///   （[moRecordConfirmedTrack]）。开片后一小段时间里摩多自己的轨道表被重置，按 J 时照它算出、
  ///   记下的是「第 0 条 · 日文」，mpv 实际切到的是简体，下一集就照着日文去选了。
  /// - 外挂字幕（摩多自己挂的，路径就是摩多给的）、不是 mpv 接管时：马上记。刚切过去的调用方把切到的那个状态传进来
  ///   （[applied]）：播放器的轨道状态要等 mpv 回话才更新，马上读回来还是切之前的。
  void moRememberSubtitleState([MoSubtitlePref? applied]) {
    if (!_moRemembers) return;
    final pref = applied ?? moCurrentSubtitlePref();
    if (MoTrackMemory.mpvConfirms && pref.kind != MoSubtitleKind.external) {
      MoTrackMemory.noteIntent('sub', currentVideoPath);
      return;
    }
    MoTrackMemory.drop('sub');
    MoTrackMemory.noteManual('sub', currentVideoPath);
    _moSaveSubtitle(currentVideoPath, pref);
  }

  void _moSaveSubtitle(String? video, MoSubtitlePref pref) {
    unawaited(MoVideoPrefs.instance.saveSubtitle(video, pref));
    // 同一部番也记一份：关、内封轨的标题和语言、外挂字幕的后缀
    final MoSeriesSubtitle? series = switch (pref.kind) {
      MoSubtitleKind.off => const MoSeriesSubtitle.off(),
      MoSubtitleKind.embedded => () {
          final f = MoTrackFeature(title: pref.track!.title, language: pref.track!.language);
          return f.isEmpty ? null : MoSeriesSubtitle.embedded(f);
        }(),
      MoSubtitleKind.external =>
        video == null ? null : MoSeriesSubtitle.external(moSubtitleSuffix(video, pref.path!)),
    };
    if (series != null) {
      unawaited(MoSeriesTrackPrefs.instance
          .saveSubtitle(MoSeriesTrackPrefs.instance.keysFor(video, animeId), series));
    }
  }

  /// mpv 的 `aid` / `sid` 变了（MoNativeVideo 每 300 毫秒看一次；[kind] 是 `audio` / `sub`，[mpvId] 是变成的值）：
  /// 这一集刚手动选过才记，标题、语言取 mpv 自己 `track-list` 里那一条的（外挂取文件名），不看摩多的轨道表。
  /// 没有手动选的记号（恢复、自动选）、记号过期、换了集、读不到 mpv 的轨道表：这一次不记。
  Future<void> moRecordConfirmedTrack(String kind, String mpvId) async {
    final video = currentVideoPath;
    if (!_moRemembers || !MoTrackMemory.takeIntent(kind, video)) return;
    final list = await moMpvTrackList(player);
    if (list == null || currentVideoPath != video) return;
    final off = mpvId == 'no' || mpvId == 'false';
    final track = off ? null : list.where((t) => t.type == kind && '${t.id}' == mpvId).firstOrNull;
    if (!off && track == null) return;
    // 这一集自己那份里的序号：同类非外挂轨里第几条（和摩多的内封轨顺序一样）。只是提示，恢复时先按标题和语言对
    int ordinal() {
      final same = [for (final t in list) if (t.type == kind && !t.external) t];
      return same.indexWhere((t) => t.id == track!.id);
    }

    if (kind == 'audio') {
      if (track == null) return;
      debugPrint('[MoPlayerActions] 音轨按 mpv 确认的记：#${track.id} ${track.title ?? ''} ${track.lang ?? ''}');
      unawaited(MoVideoPrefs.instance
          .saveAudio(video, MoTrackPref(index: ordinal(), title: track.title, language: track.lang)));
      final feature = MoTrackFeature(title: track.title, language: track.lang);
      if (!feature.isEmpty) {
        unawaited(MoSeriesTrackPrefs.instance.saveAudio(MoSeriesTrackPrefs.instance.keysFor(video, animeId), feature));
      }
      return;
    }
    // 外挂字幕是摩多自己挂的，挂的时候已经按摩多的路径记了（SRT 画在摩多的叠层里，mpv 那边根本没有）
    if (track != null && track.external) return;
    final MoSubtitlePref pref;
    if (track == null) {
      pref = const MoSubtitlePref.off();
    } else {
      pref = MoSubtitlePref.embedded(MoTrackPref(index: ordinal(), title: track.title, language: track.lang));
    }
    debugPrint('[MoPlayerActions] 字幕按 mpv 确认的记：${pref.kind.name}'
        '${track == null ? '' : ' #${track.id} ${track.title ?? ''} ${track.lang ?? ''}'}');
    _moSaveSubtitle(video, pref);
  }

  Future<String?> _moMpvId(String prop) async =>
      (await player.getLiveProperty(prop))?.replaceAll('"', '').trim();

  /// 当前显示的字幕。
  MoSubtitlePref moCurrentSubtitlePref() {
    final externals = activeExternalSubtitlePaths;
    if (externals.isNotEmpty) {
      return MoSubtitlePref.external(externals.first);
    }
    final active = player.activeSubtitleTracks;
    if (active.isNotEmpty) {
      final index = active.first;
      final tracks = player.mediaInfo.subtitle;
      final info = tracks != null && index >= 0 && index < tracks.length
          ? tracks[index]
          : null;
      return MoSubtitlePref.embedded(
        MoTrackPref(index: index, title: info?.title, language: info?.language),
      );
    }
    return const MoSubtitlePref.off();
  }

  /// 字幕菜单标题行的「显示」开关、快捷键「字幕开关」：要不要显示字幕（mpv 的 sub-visibility），和选哪条轨分开。默认开，
  /// 这个视频没有字幕时也是开（载入外挂就显示）；记住，所有视频一样。以前它等于「选没选轨」，关掉会
  /// 记成这部番关字幕。
  bool get moSubtitlesVisible => _moSubtitlesShown;

  static bool _moSubtitlesShown = true;
  static bool _moSubtitlesShownLoaded = false;
  static const String _moSubtitlesShownKey = 'moduo_subtitles_shown';

  /// 打开文件时调：第一次先读记下的开关，再照它设 mpv 的 sub-visibility（换了 mpv 也照旧）。
  Future<void> moApplySubtitlesShown() async {
    if (!_moSubtitlesShownLoaded) {
      _moSubtitlesShownLoaded = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        _moSubtitlesShown = prefs.getBool(_moSubtitlesShownKey) ?? true;
      } catch (_) {}
    }
    try {
      player.setProperty('sub-visibility', _moSubtitlesShown ? 'yes' : 'no');
    } catch (_) {}
  }

  /// 「关闭字幕」：摘掉所有外挂字幕、不选内封轨，并记住。
  void moTurnSubtitlesOff() {
    selectEmbeddedSubtitleTrack(-1);
    moRememberSubtitleState(const MoSubtitlePref.off());
  }

  /// 字幕开关（字幕菜单的「显示」、快捷键）：显示 / 隐藏字幕，不换轨、不动这部番记下的轨道。记住开关，所有视频一样。
  /// 返回 true 表示现在显示。
  Future<bool> moToggleSubtitles() async {
    _moSubtitlesShownLoaded = true;
    _moSubtitlesShown = !_moSubtitlesShown;
    try {
      player.setProperty('sub-visibility', _moSubtitlesShown ? 'yes' : 'no');
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_moSubtitlesShownKey, _moSubtitlesShown);
    } catch (_) {}
    return _moSubtitlesShown;
  }

  /// 轮换字幕（快捷键）：关 → 外挂候选 → 内封各轨 → 关。返回新状态的名字。mpv 接管时内封各轨和「现在是哪条」看
  /// mpv 的 `track-list` 和 `sid`，切内封轨直接设 mpv 的 `sid`（摩多自己的轨道表开片后一小段时间里会被重置）。
  Future<String?> moCycleSubtitleTrack() async {
    if (MoTrackMemory.mpvConfirms) {
      final list = await moMpvTrackList(player);
      if (list != null) return _moCycleSubtitleOnMpv(list);
    }
    final options = await moSubtitleOptions();
    if (options.isEmpty) return null;
    final current = moCurrentSubtitlePref();
    var index = options.indexWhere((o) => _moSamePref(o, current));
    index = (index + 1) % options.length;
    final next = options[index];
    await moApplySubtitlePref(next);
    moRememberSubtitleState(next);
    return moSubtitlePrefLabel(next);
  }

  Future<String?> _moCycleSubtitleOnMpv(List<MoMpvTrack> list) async {
    // 选项：关、外挂候选（摩多管的路径）、mpv 里的内封轨（mpv 里外挂的那几条是摩多挂的候选或弹幕，不算）
    final externals = <String>[];
    final seen = <String>{};
    for (final path in <String>[...activeExternalSubtitlePaths, ...await subtitleManager.moExternalCandidatePaths()]) {
      if (seen.add(moSubtitlePathKey(path))) externals.add(path);
    }
    final embedded = [for (final t in list) if (t.type == 'sub' && !t.external) t];
    final count = 1 + externals.length + embedded.length;
    if (count <= 1) return null;
    final sid = await _moMpvId('sid');
    var current = 0;
    if (activeExternalSubtitlePaths.isNotEmpty) {
      final key = moSubtitlePathKey(activeExternalSubtitlePaths.first);
      current = 1 + externals.indexWhere((p) => moSubtitlePathKey(p) == key);
    } else if (sid != null && sid != 'no' && sid != 'false') {
      final at = embedded.indexWhere((t) => '${t.id}' == sid);
      current = at < 0 ? 0 : 1 + externals.length + at;
    }
    final next = (current + 1) % count;
    if (next == 0) {
      moTurnSubtitlesOff();
      return '';
    }
    if (next <= externals.length) {
      final pref = MoSubtitlePref.external(externals[next - 1]);
      MoTrackMemory.drop('sub');
      await moApplySubtitlePref(pref);
      moRememberSubtitleState(pref);
      return moSubtitlePrefLabel(pref);
    }
    final t = embedded[next - 1 - externals.length];
    if (_moRemembers) MoTrackMemory.noteIntent('sub', currentVideoPath);
    if (activeExternalSubtitlePaths.isNotEmpty) selectEmbeddedSubtitleTrack(-1);   // 先摘掉外挂的
    player.setProperty('sid', '${t.id}');
    return _moTrackLabel(t.title, t.lang, embedded.indexOf(t));
  }

  /// 全部可选的字幕状态：关、外挂候选（去重）、内封各轨。
  Future<List<MoSubtitlePref>> moSubtitleOptions() async {
    final options = <MoSubtitlePref>[const MoSubtitlePref.off()];
    final seen = <String>{};
    final candidates = await subtitleManager.moExternalCandidatePaths();
    for (final path in <String>[
      ...activeExternalSubtitlePaths,
      ...candidates,
    ]) {
      if (seen.add(moSubtitlePathKey(path))) {
        options.add(MoSubtitlePref.external(path));
      }
    }
    // 内封轨：mpv 接管时照 mpv 的 track-list（序号是 mpv 里内封字幕的第几条，切的时候 [moApplySubtitlePref] 也按
    // mpv 的表对）
    final mpv = await _moMpvEmbedded('sub');
    if (mpv != null) {
      for (var i = 0; i < mpv.length; i++) {
        options.add(MoSubtitlePref.embedded(MoTrackPref(index: i, title: mpv[i].title, language: mpv[i].lang)));
      }
      return options;
    }
    final tracks = player.mediaInfo.subtitle ?? const [];
    for (var i = 0; i < tracks.length; i++) {
      options.add(MoSubtitlePref.embedded(MoTrackPref(
        index: i,
        title: tracks[i].title,
        language: tracks[i].language,
      )));
    }
    return options;
  }

  /// 现在实际显示的字幕：mpv 接管时内封轨看 mpv 的 `sid`（序号同 [moSubtitleOptions]），外挂照摩多挂的；不是 mpv
  /// 接管、读不到时同 [moCurrentSubtitlePref]。菜单标「当前」、字幕开关用它。
  Future<MoSubtitlePref> moLiveSubtitlePref() async {
    if (!MoTrackMemory.mpvConfirms || activeExternalSubtitlePaths.isNotEmpty) return moCurrentSubtitlePref();
    final list = await moMpvTrackList(player);
    final sid = await _moMpvId('sid');
    if (list == null || sid == null || sid.isEmpty) return moCurrentSubtitlePref();
    if (sid == 'no' || sid == 'false') return const MoSubtitlePref.off();
    final embedded = [for (final t in list) if (t.type == 'sub' && !t.external) t];
    final i = embedded.indexWhere((t) => '${t.id}' == sid);
    if (i < 0) return moCurrentSubtitlePref();
    return MoSubtitlePref.embedded(MoTrackPref(index: i, title: embedded[i].title, language: embedded[i].lang));
  }

  String moSubtitlePrefLabel(MoSubtitlePref pref) {
    switch (pref.kind) {
      case MoSubtitleKind.off:
        return '';
      case MoSubtitleKind.external:
        return p.basename(pref.path!);
      case MoSubtitleKind.embedded:
        final t = pref.track!;
        return _moTrackLabel(t.title, t.language, t.index);
    }
  }

  /// 切到 [pref] 描述的字幕状态（不记）。
  Future<void> moApplySubtitlePref(MoSubtitlePref pref) async {
    switch (pref.kind) {
      case MoSubtitleKind.off:
        selectEmbeddedSubtitleTrack(-1);
        return;
      case MoSubtitleKind.embedded:
        // mpv 接管：按 mpv 的 track-list 对，直接设 sid（摩多的轨道表开片后一小段时间里会被重置）
        final mpv = await _moMpvEmbedded('sub');
        if (mpv != null) {
          final i = moResolveTrackIndex(pref.track!, _moFeatures(mpv));
          if (i != null) await _moSetOnMpv('sid', mpv[i]);
          return;
        }
        final tracks = player.mediaInfo.subtitle ?? const [];
        final index = moResolveTrackIndex(pref.track!, <({String? title, String? language})>[
          for (final t in tracks) (title: t.title, language: t.language),
        ]);
        if (index != null) selectEmbeddedSubtitleTrack(index);
        return;
      case MoSubtitleKind.external:
        final path = pref.path!;
        if (!_moExternalExists(path)) return;
        final already = activeExternalSubtitlePaths
            .any((other) => moSameSubtitlePath(other, path));
        if (already && activeExternalSubtitlePaths.length == 1) return;
        // 先关掉别的，再挂这一条，保证同一时间只显示一条。
        selectEmbeddedSubtitleTrack(-1);
        setExternalSubtitle(path, isManualSetting: true);
        return;
    }
  }

  /// mpv 接管时 mpv `track-list` 里 [kind]（`audio` / `sub`）类的内封轨（外挂的不算）；不是 mpv 接管、读不到时 null，
  /// 照摩多自己的轨道表。
  Future<List<MoMpvTrack>?> _moMpvEmbedded(String kind) async {
    if (!MoTrackMemory.mpvConfirms) return null;
    final list = await moMpvTrackList(player);
    return list == null ? null : [for (final t in list) if (t.type == kind && !t.external) t];
  }

  List<({String? title, String? language})> _moFeatures(List<MoMpvTrack> tracks) =>
      [for (final t in tracks) (title: t.title, language: t.lang)];

  /// 把 mpv 的 [prop]（`aid` / `sid`）设成 [track]；已经是它就不动，返回 false。
  Future<bool> _moSetOnMpv(String prop, MoMpvTrack track) async {
    final id = '${track.id}';
    if (await _moMpvId(prop) == id && (prop != 'sid' || activeExternalSubtitlePaths.isEmpty)) return false;
    if (prop == 'sid' && activeExternalSubtitlePaths.isNotEmpty) selectEmbeddedSubtitleTrack(-1);   // 先摘掉外挂的
    player.setProperty(prop, id);
    return true;
  }

  bool _moSamePref(MoSubtitlePref a, MoSubtitlePref b) {
    if (a.kind != b.kind) return false;
    switch (a.kind) {
      case MoSubtitleKind.off:
        return true;
      case MoSubtitleKind.external:
        return moSameSubtitlePath(a.path!, b.path!);
      case MoSubtitleKind.embedded:
        return a.track!.index == b.track!.index;
    }
  }

  // ------------------------------------------------------------ 字幕偏移

  /// 当前正在显示的字幕用哪一套偏移：SRT/VTT 外挂字幕是应用叠层自己的偏移，
  /// 其余（ASS 外挂、内封）是内核的 `sub-delay`。
  bool get _moUsesOverlayDelay => currentExternalSubtitleIsSrt;

  double get moCurrentSubtitleDelay =>
      _moUsesOverlayDelay ? srtSubtitleDelaySeconds : subtitleDelaySeconds;

  /// 字幕偏移加减（快捷键），步进 0.1 秒。返回新的偏移。
  Future<double> moAdjustSubtitleDelay(double delta) async {
    final next = ((moCurrentSubtitleDelay + delta) * 10).round() / 10;
    if (_moUsesOverlayDelay) {
      await setSrtSubtitleDelaySeconds(next);
      return srtSubtitleDelaySeconds;
    }
    await setSubtitleDelaySeconds(next);
    return subtitleDelaySeconds;
  }

  /// 字幕偏移回到 0（快捷键和字幕设置菜单的「回到默认」）。两套偏移都清零，
  /// 不动字幕大小和样式。
  Future<void> moResetSubtitleDelays() async {
    await setSubtitleDelaySeconds(0);
    await setSrtSubtitleDelaySeconds(0);
  }

  /// 「字幕样式」页的「恢复默认」：只恢复样式（字号、位置、描边、阴影、颜色、
  /// 字体、特效字幕是否套用），**不动字幕偏移**，也不动导入字体的目录。
  /// 底座的 `resetSubtitleSettings` 会把偏移一起清零，所以这里逐项调用。
  Future<void> moResetSubtitleStyle() async {
    await setSubtitleScale(VideoPlayerState.defaultSubtitleScale);
    await setSubtitlePosition(VideoPlayerState.defaultSubtitlePosition);
    await setSubtitleAlignX(VideoPlayerState.defaultSubtitleAlignX);
    await setSubtitleAlignY(VideoPlayerState.defaultSubtitleAlignY);
    await setSubtitleMarginX(VideoPlayerState.defaultSubtitleMarginX);
    await setSubtitleMarginY(VideoPlayerState.defaultSubtitleMarginY);
    await setSubtitleOpacity(VideoPlayerState.defaultSubtitleOpacity);
    await setSubtitleBorderSize(VideoPlayerState.defaultSubtitleBorderSize);
    await setSubtitleShadowOffset(VideoPlayerState.defaultSubtitleShadowOffset);
    await setSubtitleBold(false);
    await setSubtitleItalic(false);
    await setSubtitleColor(
        const Color(VideoPlayerState.defaultSubtitleColorValue));
    await setSubtitleBorderColor(
        const Color(VideoPlayerState.defaultSubtitleBorderColorValue));
    await setSubtitleShadowColor(
        const Color(VideoPlayerState.defaultSubtitleShadowColorValue));
    await setSubtitleFontName('');
    await setSubtitleOverrideMode(VideoPlayerState.defaultSubtitleOverrideMode);
  }

  // ------------------------------------------------------------ 恢复偏好

  /// 打开视频、字幕自动加载完之后调用：恢复这个视频记住的音轨、字幕和偏移。
  /// 这个视频没记过的音轨、字幕，用同一部番记住的（[MoSeriesTrackPrefs]，按特征对）；都没有、对不上的保持
  /// 自动选择的结果；偏移没有记录就是 0。
  Future<void> moRestoreVideoPrefs(String videoPath) async {
    if (MoVideoPrefs.isManagedElsewhere(videoPath)) return;
    MoVideoPref? pref;
    try {
      pref = await MoVideoPrefs.instance.load(videoPath);
    } catch (e) {
      debugPrint('[MoVideoPrefs] 读取失败: $e');
    }
    if (currentVideoPath != videoPath) return;
    await applyMoSubtitleDelaysWithoutSaving(
      kernel: pref?.kernelDelay ?? 0,
      overlay: pref?.overlayDelay ?? 0,
    );
    if (pref?.audio == null || pref?.subtitle == null) {
      await _moRestoreSeriesTracks(videoPath, audio: pref?.audio == null, subtitle: pref?.subtitle == null);
    }
    if (pref == null) return;
    final audio = _moManuallyPicked('audio', videoPath) ? null : pref.audio;
    final mpvAudio = audio == null ? null : await _moMpvEmbedded('audio');
    if (audio != null && mpvAudio != null) {
      final i = moResolveTrackIndex(audio, _moFeatures(mpvAudio));
      if (i != null && !_moManuallyPicked('audio', videoPath) && await _moSetOnMpv('aid', mpvAudio[i])) {
        debugPrint('[MoVideoPrefs] 恢复音轨 #$i（mpv #${mpvAudio[i].id}）');
      }
    } else if (audio != null) {
      final tracks = player.mediaInfo.audio ?? const [];
      final index = moResolveTrackIndex(audio, <({String? title, String? language})>[
        for (final t in tracks) (title: t.title, language: t.language),
      ]);
      final active = player.activeAudioTracks;
      if (index != null && (active.isEmpty || active.first != index)) {
        player.activeAudioTracks = <int>[index];
        debugPrint('[MoVideoPrefs] 恢复音轨 #$index');
      }
    }
    final subtitle = pref.subtitle;
    if (subtitle != null && currentVideoPath == videoPath && !_moManuallyPicked('sub', videoPath)) {
      // mpv 接管时不按摩多的「当前」判断（它可能和 mpv 对不上），直接切；切到同一条时什么都不变
      if (MoTrackMemory.mpvConfirms || !_moSamePref(moCurrentSubtitlePref(), subtitle)) {
        await moApplySubtitlePref(subtitle);
        debugPrint('[MoVideoPrefs] 恢复字幕 ${subtitle.kind.name}');
      }
    }
  }

  /// 这一集 [kind] 已经手动选过（恢复来得晚时，用户在那之前从菜单、快捷键选了）：不再恢复，以用户选的为准。
  bool _moManuallyPicked(String kind, String videoPath) {
    final picked = MoTrackMemory.pickedManually(kind, videoPath);
    if (picked) debugPrint('[MoVideoPrefs] 这一集已经手动选过${kind == 'sub' ? '字幕' : '音轨'}，不再恢复');
    return picked;
  }

  /// 同一部番记住的音轨、字幕（这一集自己没记过的那几项）。对不上就不动（照默认规则）。
  Future<void> _moRestoreSeriesTracks(String videoPath, {required bool audio, required bool subtitle}) async {
    MoSeriesTrackPref? series;
    try {
      series = await MoSeriesTrackPrefs.instance.load(MoSeriesTrackPrefs.instance.keysFor(videoPath, animeId));
    } catch (e) {
      debugPrint('[MoSeriesTrackPrefs] 读取失败: $e');
    }
    if (series == null || currentVideoPath != videoPath) return;
    final wantAudio = audio && !_moManuallyPicked('audio', videoPath) ? series.audio : null;
    final mpvAudio = wantAudio == null ? null : await _moMpvEmbedded('audio');
    if (wantAudio != null && mpvAudio != null) {
      final i = moMatchTrackFeature(wantAudio, _moFeatures(mpvAudio));
      if (i != null && !_moManuallyPicked('audio', videoPath)) await _moSetOnMpv('aid', mpvAudio[i]);
      debugPrint('[MoSeriesTrackPrefs] 音轨按同一部番：${i == null ? '对不上，照默认' : '#$i（mpv #${mpvAudio[i].id}）'}');
    } else if (wantAudio != null) {
      final tracks = player.mediaInfo.audio ?? const [];
      final index = moMatchTrackFeature(wantAudio, <({String? title, String? language})>[
        for (final t in tracks) (title: t.title, language: t.language),
      ]);
      final active = player.activeAudioTracks;
      if (index != null && (active.isEmpty || active.first != index)) {
        player.activeAudioTracks = <int>[index];
      }
      debugPrint('[MoSeriesTrackPrefs] 音轨按同一部番：${index == null ? '对不上，照默认' : '#$index'}');
    }
    final want = subtitle && !_moManuallyPicked('sub', videoPath) ? series.subtitle : null;
    if (want == null) return;
    MoSubtitlePref? target;
    switch (want.kind) {
      case MoSubtitleKind.off:
        target = const MoSubtitlePref.off();
      case MoSubtitleKind.embedded:
        final mpv = await _moMpvEmbedded('sub');
        if (mpv != null) {
          final i = moMatchTrackFeature(want.track!, _moFeatures(mpv));
          if (i != null) target = MoSubtitlePref.embedded(MoTrackPref(index: i, title: mpv[i].title, language: mpv[i].lang));
          break;
        }
        final tracks = player.mediaInfo.subtitle ?? const [];
        final index = moMatchTrackFeature(want.track!, <({String? title, String? language})>[
          for (final t in tracks) (title: t.title, language: t.language),
        ]);
        if (index != null) {
          final t = tracks[index];
          target = MoSubtitlePref.embedded(MoTrackPref(index: index, title: t.title, language: t.language));
        }
      case MoSubtitleKind.external:
        final candidates = <String>[
          ...activeExternalSubtitlePaths,
          ...await subtitleManager.moExternalCandidatePaths(),
        ];
        final path = moMatchExternalSuffix(videoPath, want.suffix!, candidates);
        if (path != null) target = MoSubtitlePref.external(path);
    }
    debugPrint('[MoSeriesTrackPrefs] 字幕按同一部番：${target == null ? '对不上，照默认' : target.kind.name}');
    if (target == null || currentVideoPath != videoPath || _moManuallyPicked('sub', videoPath)) return;
    if (MoTrackMemory.mpvConfirms || !_moSamePref(moCurrentSubtitlePref(), target)) await moApplySubtitlePref(target);
  }

  // ---------------------------------------------------------------- 静音

  /// 静音开关（快捷键）。用 libmpv 的 `mute` 属性，不改系统音量，也不改应用里
  /// 记住的音量。返回 true 表示现在是静音。
  Future<bool> moToggleMute() async {
    final current = (await player.getLiveProperty('mute')) ??
        player.getProperty('mute');
    final muted = current == 'yes' || current == 'true';
    player.setProperty('mute', muted ? 'no' : 'yes');
    MoPlayerUiBridge.muted.value = !muted;
    return !muted;
  }

  // ------------------------------------------------------------ 原画截图

  /// 原画截图：按视频原始分辨率保存当前帧，不含界面和弹幕；含不含字幕照
  /// 「截图包含字幕」的设置。用 libmpv 自己的 `screenshot-to-file`，文件名和
  /// 目录同普通截图。返回保存的路径，失败返回 null。
  Future<String?> moCaptureOriginalScreenshot() async {
    if (kIsWeb || !hasVideo) return null;
    try {
      final directory = await moScreenshotDirectory();
      final fileName = moScreenshotFileName(suffix: '原画');
      final path = p.join(directory, fileName);
      final ok = await player.runKernelCommand(<String>[
        'screenshot-to-file',
        path,
        screenshotCaptureIncludesSubtitles ? 'subtitles' : 'video',
      ]);
      if (!ok) return null;
      // mpv 异步写文件，等它落盘。
      for (var i = 0; i < 40; i++) {
        if (File(path).existsSync() && File(path).lengthSync() > 0) {
          return path;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return File(path).existsSync() ? path : null;
    } catch (e) {
      debugPrint('[原画截图] 失败: $e');
      return null;
    }
  }

  // ------------------------------------------------------------ 窗口置顶

  /// 主窗口置顶开关（快捷键 + 播放层右上角按钮）。返回 true 表示现在置顶。
  Future<bool> moToggleAlwaysOnTop() async {
    if (!globals.isDesktop) return false;
    final next = !MoWindowPin.pinned.value;
    try {
      await windowManager.setAlwaysOnTop(next);
      MoWindowPin.pinned.value = next;
    } catch (e) {
      debugPrint('[窗口置顶] 切换失败: $e');
    }
    return MoWindowPin.pinned.value;
  }
}

/// 主窗口当前是否置顶（给播放层右上角的按钮显示选中态）。
abstract final class MoWindowPin {
  static final ValueNotifier<bool> pinned = ValueNotifier<bool>(false);
}

String _moTrackLabel(String? title, String? language, int index) {
  final parts = <String>[
    if ((title ?? '').trim().isNotEmpty) title!.trim(),
    if ((language ?? '').trim().isNotEmpty &&
        (language ?? '').trim() != (title ?? '').trim())
      language!.trim(),
  ];
  return parts.isEmpty ? '#${index + 1}' : parts.join(' · ');
}

bool _moExternalExists(String path) {
  if (kIsWeb) return false;
  final lower = path.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) return true;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

