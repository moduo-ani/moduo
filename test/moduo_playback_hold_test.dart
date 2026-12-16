import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/models/playable_item.dart';
import 'package:nipaplay/moduo/player/mo_playback_hold.dart';
import 'package:nipaplay/moduo/player/mo_player_opening.dart';
import 'package:nipaplay/player_abstraction/media_kit_player_adapter.dart';
import 'package:nipaplay/player_abstraction/player_abstraction.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/utils/video_player_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 播放层收起来以后视频必须停着，不管收起那一刻它在打开、缓冲还是刚要起播。
/// 这里用真的 VideoPlayerState，底下换成一个只记账的播放器，看「开始播放」有没有真的发到播放器。
class _Recorder extends Fake implements MediaKitPlayerAdapter {
  final List<String> calls = [];
  PlayerPlaybackState _state = PlayerPlaybackState.stopped;

  @override
  void setProperty(String key, String value) => calls.add('$key=$value');

  @override
  PlayerPlaybackState get state => _state;

  @override
  set state(PlayerPlaybackState value) {
    calls.add('state=${value.name}');
    _state = value;
  }

  @override
  Future<void> playDirectly() async => calls.add('playDirectly');

  @override
  Future<void> pauseDirectly() async => calls.add('pauseDirectly');

  @override
  String getPlayerKernelName() => 'Media Kit';

  @override
  String get media => '';

  // VideoPlayerState 初始化时（异步）还会碰到这几样。
  @override
  bool get supportsExternalSubtitles => true;

  @override
  List<int> get activeSubtitleTracks => const [];

  @override
  set activeSubtitleTracks(List<int> value) {}

  @override
  PlayerMediaInfo get mediaInfo => PlayerMediaInfo(duration: 0);

  @override
  void setMedia(String path, PlayerMediaType type) {}

  @override
  double volume = 1;

  @override
  ValueListenable<bool> get buffering => ValueNotifier<bool>(false);

  bool get started => calls.any((c) => c == 'playDirectly' || c == 'state=playing' || c == 'pause=no');
}

Future<(VideoPlayerState, _Recorder)> _build() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'player_kernel_name': PlayerKernelType.videoPlayer.name,
  });
  await PlayerFactory.initialize();
  final videoState = VideoPlayerState();
  final recorder = _Recorder();
  videoState.player = Player.withDelegate(recorder);
  return (videoState, recorder);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(MoPlaybackHold.debugReset);
  tearDown(MoPlaybackHold.debugReset);

  test('视频还在打开时收起：马上把播放器停住；载入完成那一步的 play() 被拦下，播放器收不到任何「开始播放」', () async {
    final (videoState, recorder) = await _build();
    expect(videoState.status, isNot(PlayerStatus.playing));
    MoPlaybackHold.hold('测试：离开播放层');
    videoState.moHoldPause();
    expect(recorder.calls, contains('pauseDirectly'), reason: '不在播放（还在打开）也直接把 mpv 停住（异步，不卡界面线程）');
    expect(recorder.calls, isNot(contains('pause=yes')), reason: '不用同步的 setProperty（mpv 忙时会卡住界面线程，收起会慢半拍）');
    recorder.calls.clear();
    // 打开视频的最后一步、换下一集、恢复播放都调 play()。
    videoState.play();
    videoState.play();
    expect(recorder.started, isFalse, reason: '收着时不起播：${recorder.calls}');
    expect(recorder.calls, contains('pauseDirectly'));
    expect(videoState.status, isNot(PlayerStatus.playing));
  });

  test('放开以后（回到播放层、打开别的视频）play() 照常起播：打开即播放不受影响', () async {
    final (videoState, recorder) = await _build();
    MoPlaybackHold.hold('测试');
    MoPlaybackHold.release('测试：回到播放层');
    videoState.play();
    expect(recorder.calls, contains('pause=no'), reason: '没收着时 play() 照常发「开始播放」');
  });

  test('打开一个视频（MoPlayerOpening.begin）会放开收起时的「停着」', () {
    MoPlaybackHold.hold('测试');
    MoPlayerOpening.instance.begin(PlayableItem(videoPath: r'D:\x.mkv', title: 'x'));
    addTearDown(MoPlayerOpening.instance.clear);
    expect(MoPlaybackHold.held, isFalse);
  });

  test('收起是持续的状态：收着期间 play() 调几次都拦下，直到放开', () async {
    final (videoState, recorder) = await _build();
    MoPlaybackHold.hold('测试');
    for (var i = 0; i < 5; i++) {
      videoState.play();
    }
    expect(recorder.started, isFalse);
    MoPlaybackHold.release('测试');
    videoState.play();
    expect(recorder.started, isTrue);
  });
}
