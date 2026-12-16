import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_auto_next.dart';
import 'package:nipaplay/moduo/player/mo_decoder_label.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_media_title.dart';
import 'package:nipaplay/moduo/player/mo_mpv_keys.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_paths.dart';
import 'package:nipaplay/moduo/player/mo_subtitle_priority.dart';
import 'package:nipaplay/moduo/player/mo_video_prefs.dart';
import 'package:nipaplay/moduo/window/mo_window_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 播放缺陷修复里不依赖界面的逻辑。
void main() {
  group('外挂字幕优先级', () {
    List<String> pick(Map<String, int> files) {
      final ranks = files.entries
          .map((e) => MoSubtitleCandidateRank.of(
                fileName: e.key,
                matchScore: e.value,
              ))
          .toList()
        ..sort(moCompareSubtitleCandidates);
      return ranks.map((r) => r.name).toList();
    }

    test('语言后缀识别，大小写不敏感', () {
      const v = '[TestSub] Moduo Ext Test - 01 [1080p]';
      for (final tag in ['chs', 'CHS', 'sc', 'SC', 'zh-Hans', 'zh-CN', 'gb',
          'GB', 'zh-hans', 'chs&jpn', 'JPSC']) {
        expect(moSubtitleLanguageOf('$v.$tag.ass'),
            MoSubtitleLanguage.simplified, reason: tag);
      }
      for (final tag in ['cht', 'CHT', 'tc', 'zh-Hant', 'zh-TW', 'big5',
          'BIG5', 'cht&jpn']) {
        expect(moSubtitleLanguageOf('$v.$tag.ass'),
            MoSubtitleLanguage.traditional, reason: tag);
      }
      expect(moSubtitleLanguageOf('$v.ass'), MoSubtitleLanguage.unspecified);
      expect(moSubtitleLanguageOf('$v.zh.srt'), MoSubtitleLanguage.unspecified);
      expect(moSubtitleLanguageOf('$v.eng.srt'), MoSubtitleLanguage.other);
      // 视频名本身带点也不误判。
      expect(moSubtitleLanguageOf('Show.S01E01.1080p.ass'),
          MoSubtitleLanguage.unspecified);
      // 带目录（Windows 反斜杠）。
      expect(moSubtitleLanguageOf(r'D:\anime\Show - 01.CHS.ass'),
          MoSubtitleLanguage.simplified);
    });

    test('去掉语言后缀再比匹配程度', () {
      expect(moStripSubtitleLanguageSuffix('Show - 01.CHS'), 'Show - 01');
      expect(moStripSubtitleLanguageSuffix('Show - 01.zh-Hans'), 'Show - 01');
      expect(moStripSubtitleLanguageSuffix('Show - 01.chs.forced'),
          'Show - 01.chs.forced');
      expect(moStripSubtitleLanguageSuffix('Show.S01E01'), 'Show.S01E01');
    });

    test('语言高于格式：简体 > 无后缀 > 繁体；同语言 ASS > SRT', () {
      expect(
        pick({
          'v.ass': 100,
          'v.srt': 100,
          'v.CHS.ass': 100,
          'v.sc.ass': 100,
          'v.CHT.ass': 100,
          'v.tc.ass': 100,
          'v.zh-Hans.srt': 100,
        }),
        [
          'v.chs.ass',
          'v.sc.ass',
          'v.zh-hans.srt',
          'v.ass',
          'v.srt',
          'v.cht.ass',
          'v.tc.ass',
        ],
      );
    });

    test('反例：只有 .CHT.ass 和 .zh-Hans.srt 时选简体', () {
      expect(pick({'v.CHT.ass': 100, 'v.zh-Hans.srt': 100}).first,
          'v.zh-hans.srt');
    });

    test('匹配程度更高（是这一集）仍然优先', () {
      expect(pick({'other-02.CHS.ass': 50, 'v-01.CHT.ass': 300}).first,
          'v-01.cht.ass');
    });
  });

  group('外挂字幕路径比较', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('反斜杠、斜杠、file:// 和大小写算同一个文件（Windows）', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
          moSameSubtitlePath(r'D:\a\B.ass', 'd:/a/b.ass'), isTrue);
      expect(moSameSubtitlePath('file:///D:/a/b.ass', r'D:\a\b.ass'), isTrue);
      expect(moSameSubtitlePath(r'D:\a\b.ass', r'D:\a\b.srt'), isFalse);
    });

    test('属于另一个同名视频的字幕不列（底座按文件名加大小取键会撞）', () {
      final files = {
        'D:/e/b_srt/V.mkv',
        'D:/e/b_srt/V.srt',
        'D:/e/g_all/V.mkv',
        'D:/subs/V.chs.ass',
      };
      bool exists(String p) => files.contains(p.replaceAll(r'\', '/'));
      expect(
          moSubtitleBelongsToTwinVideo(
              subtitlePath: r'D:\e\b_srt\V.srt',
              videoPath: r'D:\e\g_all\V.mkv',
              exists: exists),
          isTrue);
      expect(
          moSubtitleBelongsToTwinVideo(
              subtitlePath: r'D:\e\g_all\V.ass',
              videoPath: r'D:\e\g_all\V.mkv',
              exists: exists),
          isFalse);
      // 别处手动加载的字幕（那个目录里没有同名视频）保留。
      expect(
          moSubtitleBelongsToTwinVideo(
              subtitlePath: 'D:/subs/V.chs.ass',
              videoPath: r'D:\e\g_all\V.mkv',
              exists: exists),
          isFalse);
    });

    test('去重保留第一条，激活状态合并', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final entries = <Map<String, dynamic>>[
        {'path': r'D:\a\x.ass', 'isActive': false},
        {'path': r'D:\a\y.srt', 'isActive': false},
        {'path': 'D:/a/x.ass', 'isActive': true},
        {'path': 'D:/a/Y.srt', 'isActive': false},
      ];
      final result = moDedupeSubtitleEntries<Map<String, dynamic>>(
        entries,
        pathOf: (e) => e['path'] as String?,
        mergeActive: (kept, dropped) {
          if (dropped['isActive'] == true) kept['isActive'] = true;
        },
      );
      expect(result.length, 2);
      expect(result.first['path'], r'D:\a\x.ass');
      expect(result.first['isActive'], isTrue);
    });
  });

  group('未识别视频的番名', () {
    test('Windows 反斜杠路径只留文件名', () {
      expect(moTitleFromMediaPath(r'D:\Videos\moduo_test.mkv'),
          'moduo_test');
      expect(
          moTitleFromMediaPath(
              r'D:\Videos\series\[TestSub] Moduo Test - 02 [1080p].mkv'),
          '[TestSub] Moduo Test - 02 [1080p]');
    });

    test('斜杠路径、file:// 和 http 地址', () {
      expect(moTitleFromMediaPath('/home/a/Show - 01.mp4'), 'Show - 01');
      expect(moTitleFromMediaPath('file:///D:/a/Show%20-%2001.mkv'),
          'Show - 01');
      expect(
          moTitleFromMediaPath(
              'http://127.0.0.1:18080/series/%5BTestSub%5D%20Ep%2001.mkv?x=1'),
          '[TestSub] Ep 01');
    });

    test('不是视频扩展名的点不去掉', () {
      expect(moTitleFromMediaPath(r'D:\a\Show Vol.2'), 'Show Vol.2');
    });

    test('发给第三方的番名不能是路径', () {
      expect(moLooksLikePath(r'D:\Videos\moduo test'), isTrue);
      expect(moLooksLikePath('D:/Videos/a'), isTrue);
      expect(moLooksLikePath('http://x/y'), isTrue);
      expect(moLooksLikePath('[TestSub] Moduo Test - 02'), isFalse);
      expect(moSanitizeTitleForThirdParty(r'D:\Videos\moduo test'),
          'moduo test');
      expect(moSanitizeTitleForThirdParty('  '), isNull);
      expect(moSanitizeTitleForThirdParty('進撃の巨人'), '進撃の巨人');
    });
  });

  group('每个视频的偏好', () {
    setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

    MoVideoPrefs store() => MoVideoPrefs(keyOf: (p) => 'k:${p.toLowerCase()}');

    test('音轨、字幕、偏移按视频分开存取', () async {
      final prefs = store();
      await prefs.saveAudio(
          'A.mkv', const MoTrackPref(index: 1, title: 'CHI', language: 'chi'));
      await prefs.saveSubtitle(
          'A.mkv', const MoSubtitlePref.external(r'D:\a\A.CHS.ass'));
      await prefs.saveKernelDelay('A.mkv', 1.5);
      await prefs.saveOverlayDelay('B.mkv', -0.3);

      final a = await prefs.load('a.mkv');
      expect(a!.audio, const MoTrackPref(index: 1, title: 'CHI', language: 'chi'));
      expect(a.subtitle, const MoSubtitlePref.external(r'D:\a\A.CHS.ass'));
      expect(a.kernelDelay, 1.5);
      expect(a.overlayDelay, isNull);
      final b = await prefs.load('B.mkv');
      expect(b!.overlayDelay, -0.3);
      expect(b.audio, isNull);
      expect(await prefs.load('C.mkv'), isNull);
    });

    test('关闭字幕和内封轨也能记', () async {
      final prefs = store();
      await prefs.saveSubtitle('A.mkv', const MoSubtitlePref.off());
      expect((await prefs.load('A.mkv'))!.subtitle!.kind, MoSubtitleKind.off);
      await prefs.saveSubtitle(
          'A.mkv',
          const MoSubtitlePref.embedded(
              MoTrackPref(index: 2, title: 'Signs', language: 'eng')));
      final s = (await prefs.load('A.mkv'))!.subtitle!;
      expect(s.kind, MoSubtitleKind.embedded);
      expect(s.track!.index, 2);
    });

    test('偏移回到 0 且没有别的设置时删掉条目', () async {
      final prefs = store();
      await prefs.saveKernelDelay('A.mkv', 2);
      await prefs.saveKernelDelay('A.mkv', 0);
      final raw = (await SharedPreferences.getInstance())
          .getString(MoVideoPrefs.storageKey)!;
      expect((jsonDecode(raw)['items'] as Map), isEmpty);
    });

    test('Emby / Jellyfin 不记（有自己的偏好存储）', () async {
      final prefs = store();
      await prefs.saveAudio('emby://123', const MoTrackPref(index: 1));
      await prefs.saveAudio('jellyfin://9', const MoTrackPref(index: 1));
      expect(await prefs.load('emby://123'), isNull);
      expect(await prefs.load('jellyfin://9'), isNull);
      expect(
          (await SharedPreferences.getInstance())
              .getString(MoVideoPrefs.storageKey),
          isNull);
    });

    test('找回记住的轨道：序号对不上时按标题和语言找', () {
      const pref = MoTrackPref(index: 1, title: 'CHI', language: 'chi');
      expect(
          moResolveTrackIndex(pref, [
            (title: 'JPN', language: 'jpn'),
            (title: 'CHI', language: 'chi'),
          ]),
          1);
      expect(
          moResolveTrackIndex(pref, [
            (title: 'CHI', language: 'chi'),
            (title: 'JPN', language: 'jpn'),
          ]),
          0);
      expect(
          moResolveTrackIndex(pref, [
            (title: 'ENG', language: 'eng'),
          ]),
          isNull);
      // 没有标题语言可核对时只按序号。
      expect(moResolveTrackIndex(const MoTrackPref(index: 1), [
        (title: null, language: null),
        (title: null, language: null),
      ]), 1);
    });
  });

  group('快捷键默认值', () {
    test('新加的动作都有默认键位，且互不冲突', () {
      final seen = <String, String>{};
      for (final entry in moDefaultShortcuts.entries) {
        final previous = seen[entry.value];
        expect(previous, isNull,
            reason: '${entry.key} 和 $previous 都用 ${entry.value}');
        seen[entry.value] = entry.key;
      }
      for (final action in moHotkeyActions) {
        expect(moDefaultShortcuts[action.id], isNotNull, reason: action.id);
      }
    });

    test('底座原有动作的默认键位不变', () {
      expect(moDefaultShortcuts['play_pause'], '空格');
      expect(moDefaultShortcuts['rewind'], '←');
      expect(moDefaultShortcuts['forward'], '→');
      // 上下集改成 Page Up / Page Down（键位表的完整检查在
      // moduo_player_ui_test.dart）。
      expect(moDefaultShortcuts['previous_episode'], 'PageUp');
      expect(moDefaultShortcuts['next_episode'], 'PageDown');
      expect(moDefaultShortcuts['speed_up'], ']');
    });

    test('具体的新默认值', () {
      expect(moDefaultShortcuts['seek_backward_large'], 'Ctrl+←');
      expect(moDefaultShortcuts['seek_forward_large'], 'Ctrl+→');
      expect(moDefaultShortcuts['toggle_mute'], 'M');
      expect(moDefaultShortcuts['toggle_always_on_top'], 'T');
      expect(moLargeSeekSeconds, 30);
      expect(moSpeedStep, 0.5);
    });
  });

  group('倍速五档', () {
    test('只有 0.5、1、1.5、2、3', () {
      expect(moSpeedPresets, <double>[0.5, 1.0, 1.5, 2.0, 3.0]);
    });

    test('存着的旧值不在五档里按 1.0', () {
      expect(moSpeedFromStored(null), 1.0);
      expect(moSpeedFromStored(1.25), 1.0);
      expect(moSpeedFromStored(0.75), 1.0);
      expect(moSpeedFromStored(2.5), 1.0);
      expect(moSpeedFromStored(1.5), 1.5);
      expect(moSpeedFromStored(3.0), 3.0);
    });

    test('加减一次走一档，到头不动', () {
      expect(moSpeedStepped(1.0, up: true), 1.5);
      expect(moSpeedStepped(2.0, up: true), 3.0);
      expect(moSpeedStepped(3.0, up: true), 3.0);
      expect(moSpeedStepped(1.0, up: false), 0.5);
      expect(moSpeedStepped(0.5, up: false), 0.5);
      expect(moSpeedStepped(1.25, up: true), 1.5);   // 不在五档里先取最近的（一样近取小的 1.0）
    });

    test('其他值取最近的一档', () {
      expect(moNearestSpeed(0.25), 0.5);
      expect(moNearestSpeed(1.4), 1.5);
      expect(moNearestSpeed(2.6), 3.0);
      expect(moNearestSpeed(4.0), 3.0);
    });
  });

  group('按住快进是连续跳', () {
    test('mpv 接管时 → ← 绑 mpv 的 seek（随按键自动重复），不是倍速', () {
      final b = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 5, contextMenu: true)
          .map((e) => MapEntry(e.$1, e.$2)));
      // 后面跟一句让控制条出来 2.5 秒；跳转本身照旧是 mpv 的 seek，按住时整条随按键自动重复
      expect(b['RIGHT'], 'seek 5; script-message-to uosc moduo-seek-flash');
      expect(b['LEFT'], 'seek -5; script-message-to uosc moduo-seek-flash');
      expect(b.values.where((c) => c.contains('boost')), isEmpty);
    });
  });

  group('窗口位置记忆', () {
    const primary = Rect.fromLTWH(0, 0, 2560, 1400);
    const secondary = Rect.fromLTWH(-1920, 0, 1920, 1040);

    test('在某个显示器上就能恢复', () {
      expect(moWindowRectIsVisible(
          const Rect.fromLTWH(100, 100, 1280, 800), [primary]), isTrue);
      expect(moWindowRectIsVisible(
          const Rect.fromLTWH(-1500, 50, 1280, 800), [primary, secondary]),
          isTrue);
    });

    test('副屏拔掉之后回到默认', () {
      expect(moWindowRectIsVisible(
          const Rect.fromLTWH(-1500, 50, 1280, 800), [primary]), isFalse);
    });

    test('标题栏只露出一点点也不算', () {
      expect(moWindowRectIsVisible(
          const Rect.fromLTWH(2500, 100, 1280, 800), [primary]), isFalse);
      expect(moWindowRectIsVisible(
          const Rect.fromLTWH(100, 1390, 1280, 800), [primary]), isFalse);
    });

    test('存取格式', () {
      const saved = MoSavedWindow(
          bounds: Rect.fromLTWH(10, 20, 1300, 820), maximized: true);
      final back = MoSavedWindow.decode(saved.encode())!;
      expect(back.bounds, saved.bounds);
      expect(back.maximized, isTrue);
      expect(MoSavedWindow.decode('{"x":1}'), isNull);
      expect(MoSavedWindow.decode('not json'), isNull);
    });
  });

  test('自动下一集倒计时：落在片尾的跳转不取消', () {
    const d = Duration(seconds: 20);
    expect(moSeekShouldCancelAutoNext(target: d, duration: d), isFalse);
    expect(moSeekShouldCancelAutoNext(
        target: const Duration(seconds: 30), duration: d), isFalse);
    expect(moSeekShouldCancelAutoNext(
        target: const Duration(milliseconds: 19000), duration: d), isFalse);
    expect(moSeekShouldCancelAutoNext(
        target: const Duration(seconds: 15), duration: d), isTrue);
    expect(moSeekShouldCancelAutoNext(
        target: Duration.zero, duration: d), isTrue);
    // 片长未知时照底座原样取消。
    expect(moSeekShouldCancelAutoNext(
        target: d, duration: Duration.zero), isTrue);
  });

  test('解码方式标签', () {
    expect(moMpvDecoderLabel('d3d11va'), '硬解 - d3d11va');
    expect(moMpvDecoderLabel('no'), '软解');
    expect(moMpvDecoderLabel(''), '软解');
    expect(moMpvDecoderLabel(null), '未知');
  });
}
