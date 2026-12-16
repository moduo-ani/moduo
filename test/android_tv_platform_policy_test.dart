import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android TV keeps Android player and danmaku kernel choices', () {
    final playerFactory = File(
      'lib/player_abstraction/player_factory.dart',
    ).readAsStringSync();
    final playerSettings = File(
      'lib/settings/pages/player_settings_content.dart',
    ).readAsStringSync();
    final danmakuSettings = File(
      'lib/settings/pages/danmaku_settings_content.dart',
    ).readAsStringSync();
    final next2Support = File(
      'lib/danmaku_next/next2_platform_support.dart',
    ).readAsStringSync();
    final kernelManager = File(
      'lib/utils/player_kernel_manager.dart',
    ).readAsStringSync();

    expect(
      playerFactory.replaceAll(RegExp(r'\s+'), ' '),
      contains(
        '!kIsWeb && defaultTargetPlatform == '
        'TargetPlatform.linux && ErikaPlayerAdapter.linuxBuildEnabled '
        '? PlayerKernelType.erika : PlayerKernelType.mediaKit',
      ),
    );
    expect(playerSettings, contains('if (!kIsWeb) ...['));
    expect(
      danmakuSettings.replaceAll(RegExp(r'\s+'), ' '),
      contains(
        'final isErikaPlayerKernel = '
        'PlayerFactory.getKernelType() == PlayerKernelType.erika;',
      ),
    );
    expect(next2Support, contains('if (kIsWeb) return false;'));
    expect(next2Support, isNot(contains('kIsWeb || globals.isTelevision')));
    expect(kernelManager, contains('final resolvedKernel = kernel;'));
  });
}
