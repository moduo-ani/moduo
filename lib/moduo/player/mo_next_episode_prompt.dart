import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nipaplay/moduo/player/ui/mo_player_model.dart';
import 'package:nipaplay/services/auto_next_episode_service.dart';
import 'package:nipaplay/services/intro_skip/skip_segment.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 下一集提前提示。自动切集只发生在
/// 这一集真正结束的时候：
/// - 片尾一直到结束（片尾结束离视频结束不到 5 秒）：片尾开始出卡，倒计时到结束；
/// - 片尾后面还有内容：片尾开始出一张不倒计时的卡（「立即播放」「关闭」），
///   剩 15 秒才变成倒计时，到结束时切；
/// - 没有片尾区间：剩 15 秒出卡，倒计时到结束。
/// 用户按了取消 / 关闭，这一集播完也不切。没有下一集时不出。

/// 没有片尾区间时，剩这么多出卡。
const Duration moNextPromptLead = Duration(seconds: 15);

/// 比这短的视频不提前出卡（照旧播完再倒计时）。
const Duration moNextPromptMinDuration = Duration(seconds: 60);

/// 片尾结束离视频结束不到这么久，算「片尾一直到结束」。
const Duration moNextPromptTailGap = Duration(seconds: 5);

/// 离结束这么近就切（就是视频结束，不等底座播完再倒计时一遍）。
const Duration moNextPromptSwitchMargin = Duration(milliseconds: 300);

/// 出卡的时间：[start] 出卡，[countdownStart] 开始倒计时，[end] 是视频结束，
/// 到这里切到下一集。
@immutable
class MoNextPromptWindow {
  const MoNextPromptWindow(this.start, this.countdownStart, this.end);

  final Duration start;
  final Duration countdownStart;
  final Duration end;

  Duration get countdownLength => end - countdownStart;

  @override
  bool operator ==(Object other) =>
      other is MoNextPromptWindow &&
      other.start == start &&
      other.countdownStart == countdownStart &&
      other.end == end;

  @override
  int get hashCode => Object.hash(start, countdownStart, end);

  @override
  String toString() => 'MoNextPromptWindow($start, $countdownStart, $end)';
}

/// 按片尾区间和时长算出卡时间（规则见文件开头）。时长不知道或太短时返回 null。
MoNextPromptWindow? moNextPromptWindow({
  required Duration duration,
  Iterable<SkipSegment> segments = const <SkipSegment>[],
}) {
  if (duration < moNextPromptMinDuration) return null;
  final lastLead = duration - moNextPromptLead;
  for (final segment in segments) {
    if (segment.kind != SkipSegmentKind.ending) continue;
    final start = Duration(milliseconds: (segment.startSeconds * 1000).round());
    var end = Duration(milliseconds: (segment.endSeconds * 1000).round());
    if (end > duration) end = duration;
    // 区间要像样：起点在片中、终点在起点之后、至少 5 秒。
    if (start <= Duration.zero || end - start < const Duration(seconds: 5)) {
      continue;
    }
    if (duration - end < moNextPromptTailGap) {
      // 片尾一直到结束：片尾开始就倒计时。
      return MoNextPromptWindow(start, start, duration);
    }
    // 片尾后面还有内容：片尾开始出卡不倒计时，剩 15 秒才倒计时。
    final countdown = start > lastLead ? start : lastLead;
    return MoNextPromptWindow(start, countdown, duration);
  }
  return MoNextPromptWindow(lastLead, lastLead, duration);
}

/// 下一集是哪一个（提示卡上写名字用）。
@immutable
class MoNextEpisodePreview {
  const MoNextEpisodePreview({required this.path, this.title, this.animeId});

  final String path;
  final String? title;
  final int? animeId;
}

/// 播放层里跟着播放位置走的下一集提示。浮件层每次时间变化调一次 [tick]。
class MoNextEpisodePrompt extends ChangeNotifier {
  MoNextEpisodePrompt({AutoNextEpisodeService? service})
      : _service = service ?? AutoNextEpisodeService.instance;

  final AutoNextEpisodeService _service;

  String? _path;
  MoNextEpisodePreview? _preview;
  bool _resolving = false;
  bool _resolveFailed = false;
  String? _cancelledPath;
  String? _switchedPath;
  bool _visible = false;
  bool _counting = false;
  int _remainingSeconds = 0;
  int _totalSeconds = 0;

  bool get visible => _visible;

  /// 卡片在倒计时（不倒计时时只写「下一集」，按钮是「立即播放」「关闭」）。
  bool get counting => _counting;
  MoNextEpisodePreview? get preview => _preview;
  int get remainingSeconds => _remainingSeconds;
  int get totalSeconds => _totalSeconds;

  /// 这一集用户按过「取消」。
  bool get cancelled => _path != null && _cancelledPath == _path;

  MoPlayerModel? _model;

  void tick(MoPlayerModel vs) {
    _model = vs;
    final path = vs.currentVideoPath;
    if (path != _path) {
      _path = path;
      _preview = null;
      _resolving = false;
      _resolveFailed = false;
    }
    final window = moNextPromptWindow(
      duration: vs.duration,
      segments: vs.moSkipSegments,
    );
    final position =
        Duration(milliseconds: vs.playbackTimeMs.value.round());
    final eligible = path != null &&
        vs.hasVideo &&
        vs.playbackEndAction == PlaybackEndAction.autoNext &&
        vs.canPlayNextEpisode &&
        !cancelled &&
        _switchedPath != path &&
        window != null &&
        position >= window.start;
    if (!eligible) {
      _set(visible: false);
      return;
    }
    if (_preview == null) {
      if (!_resolving && !_resolveFailed) unawaited(_resolve(vs, path));
      _set(visible: false);
      return;
    }
    final remaining = window.end - position;
    if (remaining <= moNextPromptSwitchMargin) {
      _switchedPath = path;
      _set(visible: false);
      unawaited(vs.playNextEpisode());
      return;
    }
    _set(
      visible: true,
      counting: position >= window.countdownStart,
      remaining: (remaining.inMilliseconds / 1000).ceil(),
      total: (window.countdownLength.inMilliseconds / 1000).ceil(),
    );
  }

  Future<void> _resolve(MoPlayerModel vs, String path) async {
    _resolving = true;
    try {
      final preview = await vs.moPeekNextEpisode();
      if (_path != path) return;
      _preview = preview;
      _resolveFailed = preview == null;
    } catch (e) {
      debugPrint('[MoNextEpisodePrompt] 找下一集失败: $e');
      if (_path == path) _resolveFailed = true;
    } finally {
      if (_path == path) _resolving = false;
    }
    if (_path == path) tick(vs);
  }

  /// 「取消」：这一集不再提示，播完也不自动切。
  void cancel() {
    final path = _path;
    if (path == null) return;
    _cancelledPath = path;
    _service.moSuppressAutoNextFor(path);
    _set(visible: false);
  }

  /// 「立即播放」。
  void playNow() {
    final vs = _model;
    final path = _path;
    if (vs == null || path == null) return;
    _switchedPath = path;
    _set(visible: false);
    unawaited(vs.playNextEpisode());
  }

  void _set({required bool visible, bool? counting, int? remaining, int? total}) {
    final r = remaining ?? _remainingSeconds;
    final t = total ?? _totalSeconds;
    final c = counting ?? _counting;
    if (visible == _visible &&
        c == _counting &&
        r == _remainingSeconds &&
        t == _totalSeconds) {
      return;
    }
    _visible = visible;
    _counting = c;
    _remainingSeconds = r;
    _totalSeconds = t;
    notifyListeners();
  }
}
