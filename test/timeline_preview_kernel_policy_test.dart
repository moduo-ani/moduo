import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/player_abstraction/player_factory.dart';
import 'package:nipaplay/utils/video_player_state.dart';

void main() {
  test('timeline preview is not enabled for any remaining kernel', () {
    expect(
      supportsTimelinePreviewForKernel(PlayerKernelType.mediaKit),
      isFalse,
      reason: 'The preference must not create a libmpv preview player.',
    );
    expect(
      supportsTimelinePreviewForKernel(PlayerKernelType.videoPlayer),
      isFalse,
    );
    expect(
      supportsTimelinePreviewForKernel(PlayerKernelType.erika),
      isFalse,
    );
  });
}
