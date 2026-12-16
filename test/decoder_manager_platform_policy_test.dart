import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/utils/decoder_manager.dart';

void main() {
  group('platform decoder defaults', () {
    test('mainline platform defaults remain unchanged', () {
      expect(platformDefaultDecodersForOperatingSystem('android'), [
        'AMediaCodec',
        'MediaCodec',
        'dav1d',
        'FFmpeg',
      ]);
      expect(platformDefaultDecodersForOperatingSystem('ios'), [
        'VT',
        'hap',
        'dav1d',
        'FFmpeg',
      ]);
      expect(platformDefaultDecodersForOperatingSystem('macos'), [
        'VT',
        'hap',
        'dav1d',
        'FFmpeg',
      ]);
      expect(platformDefaultDecodersForOperatingSystem('unsupported'), [
        'FFmpeg',
      ]);
    });

    test('Linux prefers CUDA only when NVIDIA owns the graphics stack', () {
      expect(
        platformDefaultDecodersForOperatingSystem(
          'linux',
          preferNvidia: true,
        ).take(4),
        ['CUDA', 'NVDEC', 'VAAPI', 'VDPAU'],
      );
      expect(platformDefaultDecodersForOperatingSystem('linux').take(4), [
        'VAAPI',
        'VDPAU',
        'CUDA',
        'NVDEC',
      ]);
    });
  });

  group('Linux NVIDIA saved decoder migration', () {
    const legacyDefault = [
      'VAAPI',
      'VDPAU',
      'CUDA',
      'NVDEC',
      'rkmpp',
      'V4L2M2M',
      'hap',
      'dav1d',
      'FFmpeg',
    ];

    test('migrates only the exact legacy default', () {
      expect(
        migrateLegacyLinuxDecoderOrderForNvidia(
          savedDecoders: legacyDefault,
          nvidiaGraphicsStackActive: true,
        ).take(4),
        ['CUDA', 'NVDEC', 'VAAPI', 'VDPAU'],
      );
    });

    test('preserves a user-customized order', () {
      const custom = ['VAAPI', 'FFmpeg', 'CUDA'];
      expect(
        migrateLegacyLinuxDecoderOrderForNvidia(
          savedDecoders: custom,
          nvidiaGraphicsStackActive: true,
        ),
        custom,
      );
    });

    test('does not migrate when NVIDIA is not the active graphics stack', () {
      expect(
        migrateLegacyLinuxDecoderOrderForNvidia(
          savedDecoders: legacyDefault,
          nvidiaGraphicsStackActive: false,
        ),
        legacyDefault,
      );
    });
  });

  group('saved decoder preference', () {
    test('does not add OH on mainline platforms', () {
      for (final operatingSystem in [
        'android',
        'ios',
        'macos',
        'windows',
        'linux',
      ]) {
        expect(
          applyDecoderPreferenceForOperatingSystem(
            operatingSystem: operatingSystem,
            decoders: ['FFmpeg'],
            preferHardware: true,
          ),
          ['FFmpeg'],
          reason: operatingSystem,
        );
      }
    });
  });
}
