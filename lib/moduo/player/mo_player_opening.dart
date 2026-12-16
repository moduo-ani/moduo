import 'package:flutter/foundation.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/moduo/media/mo_media_display_name.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/player/mo_playback_hold.dart';
import 'package:nipaplay/utils/media_source_utils.dart';
import 'package:nipaplay/utils/video_player_state.dart';

/// 打开视频时播放层上的「正在打开」。
///
/// 底座从开始打开到能播之间有一段 `status` 还是 idle（选文件、等页面切过去、
/// 解析远程路径），然后才是 loading / recognizing。外框靠这里记下的「正在打开
/// 哪一个」把这一整段都放进播放层，不再露出旧页面上的加载卡片。
class MoPlayerOpening extends ChangeNotifier {
  MoPlayerOpening();

  static final MoPlayerOpening instance = MoPlayerOpening();

  /// 摩多外框挂着时为 true：打不开的原因写在播放层里，底座不再弹「播放错误」
  /// 对话框。
  static bool showsErrorsInPlace = false;

  PlayableItem? _item;
  DateTime? _startedAt;
  String? _failure;

  /// 正在打开（或刚才没打开）的那一个；`重试` 用它重新打开。
  PlayableItem? get item => _item;

  DateTime? get startedAt => _startedAt;

  /// 还没交给播放器就失败了（比如解析远程路径时出错）的原因。
  String? get failure => _failure;

  bool get pending => _item != null;

  int _serial = 0;

  /// 每次 [begin]、[clear] 都换一个号。打开的那一头记下 [begin] 时的号，解析完远程路径、要交给播放器之前用
  /// [isCurrent] 看一下：取消了（或者又开了别的）就不再加载。以前取消时底座还在解析远程路径，之后仍会把视频
  /// 加载起来。
  int get serial => _serial;

  bool isCurrent(int serial) => serial == _serial && _item != null;

  void begin(PlayableItem item, {DateTime? now}) {
    _serial++;
    // 用户要打开一个视频：放开收起时的「停着」（打开即播放照旧），外框随后进播放层。
    MoPlaybackHold.release('打开视频');
    _item = item;
    _startedAt = now ?? DateTime.now();
    _failure = null;
    notifyListeners();
  }

  void fail(Object error) {
    if (_item == null) return;
    _failure = '$error';
    notifyListeners();
  }

  void clear() {
    _serial++;
    if (_item == null && _failure == null) return;
    _item = null;
    _startedAt = null;
    _failure = null;
    notifyListeners();
  }
}

enum MoOpeningPhase { none, opening, failed }

/// 等了这么久还没开始播，就当作没打开（底座有的提前返回不报错）。
const Duration moOpeningStallTimeout = Duration(seconds: 45);

/// 超过这么久就加一句「在等什么」和「取消」。
const Duration moOpeningSlowThreshold = Duration(seconds: 10);

/// mpv 接管时：打开后这么久之内「正在打开」一个字都不出（快的时候不闪一下），过了就连「在等什么」和「取消」一起出。
const Duration moOwnsOpeningQuiet = Duration(seconds: 1);

/// 播放层现在该不该盖「正在打开」/「打不开」。
MoOpeningPhase moOpeningPhase({
  required PlayerStatus status,
  required bool hasVideo,
  required bool pending,
  required bool pendingFailed,
  required bool hasPath,
  Duration elapsed = Duration.zero,
}) {
  if (hasVideo) return MoOpeningPhase.none;
  if (pendingFailed) return MoOpeningPhase.failed;
  switch (status) {
    case PlayerStatus.loading:
    case PlayerStatus.recognizing:
      return MoOpeningPhase.opening;
    case PlayerStatus.error:
      return pending || hasPath ? MoOpeningPhase.failed : MoOpeningPhase.none;
    case PlayerStatus.idle:
    case PlayerStatus.disposed:
    case PlayerStatus.ready:
    case PlayerStatus.playing:
    case PlayerStatus.paused:
      if (!pending) return MoOpeningPhase.none;
      return elapsed >= moOpeningStallTimeout
          ? MoOpeningPhase.failed
          : MoOpeningPhase.opening;
  }
}

/// 「正在打开 …」后面的名字：按显示名写「作品名 第 49 集」；
/// 解析不出时用去掉扩展名的文件名。远程路径不露出地址。
String moOpeningDisplayName(String? path) {
  if (path == null || path.trim().isEmpty) return '';
  final name = MoMediaDisplayName.of(videoPath: path).full.trim();
  if (name.isNotEmpty) return name;
  final file = moMediaFileName(path);
  final dot = file.lastIndexOf('.');
  return dot > 0 ? file.substring(0, dot) : file;
}

bool _isRemotePath(String? path) {
  if (path == null) return false;
  final lower = path.toLowerCase();
  return lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('webdav://') ||
      lower.startsWith('smb://') ||
      lower.startsWith('jellyfin://') ||
      lower.startsWith('emby://') ||
      MediaSourceUtils.isNewWebDavPath(path) ||
      MediaSourceUtils.isNewSmbPath(path);
}

/// 超过 10 秒时的那一句「在等什么」。只说真的在等媒体本身的事（连接来源、读取
/// 文件）：识别和弹幕已经不挡播放了，不会出现在这里。
String moOpeningWaitHint({
  required List<String> statusMessages,
  required String? path,
}) {
  if (_isRemotePath(path)) return '正在等待远程来源响应';
  return '正在读取视频文件';
}

/// 打不开时写在播放层里的原因。底座的说法原样用（远程地址里的账号密码由
/// `playbackErrorForDisplay` 去掉）；没有原因时给一句通用的。
String moOpeningErrorText({
  required String? failure,
  required String? playerError,
  required List<String> statusMessages,
  required String? path,
  bool stalled = false,
}) {
  String? raw = failure;
  raw ??= playerError;
  if (raw == null || raw.trim().isEmpty) {
    for (final message in statusMessages.reversed) {
      if (message.contains('失败') ||
          message.contains('找不到') ||
          message.contains('无法')) {
        raw = message;
        break;
      }
    }
  }
  if (raw == null || raw.trim().isEmpty || raw.contains('null')) {
    return stalled ? '长时间未开始播放，可重试' : '无法打开这个视频';
  }
  final cleaned = raw
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .replaceAll(RegExp(r'\[(完成|失败)\]$'), '')
      .trim();
  // 播放器（mpv、ffmpeg）给的是英文原话：界面上换成短的中文，原话照旧在日志里。
  final player = RegExp(r'^播放器打开媒体失败[:：]\s*').firstMatch(cleaned);
  final cjk = RegExp(r'[一-鿿]');
  if (player != null) {
    final detail = cleaned.substring(player.end).trim();
    return cjk.hasMatch(detail) ? detail : moPlayerFailureReason(detail);
  }
  if (!cjk.hasMatch(cleaned)) return moPlayerFailureReason(cleaned);
  return MediaSourceUtils.playbackErrorForDisplay(cleaned, path);
}

/// 播放器的英文报错换成界面上的一句中文；认不出的写「无法打开这个视频」。
String moPlayerFailureReason(String detail) {
  final d = detail.toLowerCase();
  if (d.contains('recognize file format') || d.contains('invalid data') || d.contains('unrecognized')) return '无法识别文件格式';
  if (d.contains('no such file') || d.contains('not found') || d.contains('404')) return '找不到文件';
  if (d.contains('403') || d.contains('401') || d.contains('permission') || d.contains('access denied')) return '没有权限读取这个文件';
  if (d.contains('timed out') || d.contains('timeout') || d.contains('connection refused') || d.contains('failed to connect')) {
    return '连不上视频所在的来源';
  }
  return '无法打开这个视频';
}
