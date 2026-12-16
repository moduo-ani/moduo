import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_hotkeys.dart';
import 'package:nipaplay/moduo/player/mo_mpv_keys.dart';

void main() {
  group('moMpvKeyName', () {
    test('named keys', () {
      expect(moMpvKeyName('空格'), 'SPACE');
      expect(moMpvKeyName('←'), 'LEFT');
      expect(moMpvKeyName('退格'), 'BS');
      expect(moMpvKeyName('PageDown'), 'PGDWN');
      expect(moMpvKeyName('Enter'), 'ENTER');
    });
    test('letters: lower case unless Shift', () {
      expect(moMpvKeyName('D'), 'd');
      expect(moMpvKeyName('Shift+Z'), 'Z');
      expect(moMpvKeyName('Ctrl+S'), 'Ctrl+s');
      expect(moMpvKeyName('Ctrl+Shift+S'), 'Ctrl+S');
    });
    test('modifiers with named keys', () {
      expect(moMpvKeyName('Ctrl+←'), 'Ctrl+LEFT');
      expect(moMpvKeyName('Shift+←'), 'Shift+LEFT');
      expect(moMpvKeyName(']'), ']');
    });
    test('unknown', () {
      expect(moMpvKeyName('Hyper+X'), isNull);
      expect(moMpvKeyName('Foo'), isNull);
    });
  });

  group('moMpvBindings', () {
    test('the default table', () {
      final b = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['SPACE'], 'cycle pause');
      expect(b['RIGHT'], 'seek 5');
      expect(b['LEFT'], 'seek -5');
      expect(b['Ctrl+RIGHT'], 'seek $moLargeSeekSeconds');
      expect(b['d'], 'set user-data/moduo/cmd danmaku');
      expect(b['i'], 'set user-data/moduo/cmd hk:toggle_playback_stats');   // Moduo's own stats on the OSD, not mpv's page
      expect(b['UP'], 'set user-data/moduo/cmd hk:volume_up');
      expect(b['s'], 'set user-data/moduo/cmd hk:skip');           // Moduo's S is skip, not mpv's screenshot
      expect(b['Ctrl+s'], 'set user-data/moduo/cmd shot-subtitles');
      expect(b['PGDWN'], 'set user-data/moduo/cmd next');
      expect(b['c'], 'ignore');                                    // send danmaku: Moduo doesn't offer it, no toast
      expect(b['p'], 'ignore');                                    // PiP (not offered), not mpv's pause
      expect(b['l'], 'set user-data/moduo/cmd panel-episodes');     // the episode panel in the right column
      expect(b['h'], 'set user-data/moduo/cmd panel-settings');     // the settings panel, also in fullscreen
    });
    test('a key Moduo used and no longer uses does nothing', () {
      final changed = Map<String, String>.from(moDefaultShortcuts)..['skip'] = 'K';
      final b = Map.fromEntries(
          moMpvBindings(changed, seekStep: 5, previouslyBound: {'s', 'z', 'F11', 'ESC'}).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['k'], 'set user-data/moduo/cmd hk:skip');
      expect(b['s'], 'ignore');                                     // not mpv's screenshot
      expect(b['z'], 'set user-data/moduo/cmd hk:subtitle_delay_minus'); // still Moduo's Z
      expect(b['F11'], 'ignore');
      expect(b['ESC'], 'set user-data/moduo/cmd back');             // back stays
    });
    test("keys in Moduo's default table count as used, even on a fresh open", () {
      final changed = Map<String, String>.from(moDefaultShortcuts)
        ..['volume_up'] = 'K'
        ..['toggle_mute'] = 'N';
      final b = Map.fromEntries(moMpvBindings(changed, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['k'], 'set user-data/moduo/cmd hk:volume_up');
      expect(b['UP'], 'ignore');                                    // not mpv's seek 60
      expect(b['m'], 'ignore');                                     // not mute through the yield rule either
      expect(b['HOME'], 'ignore');                                  // never Moduo's: does nothing
    });
    test('mpv defaults: mouse and media keys follow Moduo, every other key does nothing', () {
      final b = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['WHEEL_DOWN'], 'set user-data/moduo/cmd hk:volume_down');
      expect(b['WHEEL_UP'], 'set user-data/moduo/cmd hk:volume_up');
      expect(b['STOP'], 'set user-data/moduo/cmd back');
      expect(b['MBTN_FORWARD'], 'set user-data/moduo/cmd next');
      expect(b['m'], 'set user-data/moduo/cmd hk:toggle_mute');      // Moduo's M
      // keyboard keys the shortcuts page does not list: nothing (mpv's English OSD, going around Moduo, Ctrl+V)
      for (final k in ['0', '9', '}', 'J', 'SHARP', 'Alt+v', 'ctrl+w', 'Alt+s', 'Alt+1', 'HOME', ',', '1', 'G',
          'Ctrl+v', 'DEL', 'I', '?', '`', 'o', 'O', 'F8', 'F9', 'Q', '>', '<', 'S', 'ctrl+h']) {
        expect(b[k], 'ignore', reason: k);
      }
      expect(b['ESC'], 'set user-data/moduo/cmd back');               // Esc: back
      expect(b['f'], 'set user-data/moduo/cmd fullscreen');           // F: the fixed backup key of fullscreen
      expect(b['MBTN_LEFT_DBL'], 'set user-data/moduo/cmd dblclick');   // on the top bar: maximise, else fullscreen
    });
    test('right click, the menu key, Shift+F10: the playback panel instead of mpv\'s English menu', () {
      final b = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      for (final k in moMpvPanelKeys) {
        expect(b[k], 'set user-data/moduo/cmd panel-settings', reason: k);
      }
    });
    test('with uosc: right click opens the menu, a click on the picture goes to uosc (single click pauses)', () {
      final b = Map.fromEntries(
          moMpvBindings(moDefaultShortcuts, seekStep: 5, contextMenu: true).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['MBTN_RIGHT'], 'set user-data/moduo/cmd context-menu');
      expect(b['MBTN_LEFT'], 'script-binding uosc/moduo-click');
      // ←→ 跳转时控制条出来 2.5 秒
      expect(b['LEFT'], 'seek -5; script-message-to uosc moduo-seek-flash');
      expect(b['SPACE'], 'cycle pause');
      expect(b['MBTN_LEFT_DBL'], 'set user-data/moduo/cmd dblclick');
      final plain = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      expect(plain['MBTN_LEFT'], 'ignore');
    });
    test('F stops being the fullscreen backup when an action uses it', () {
      final changed = Map<String, String>.from(moDefaultShortcuts)..['skip'] = 'F';
      final b = Map.fromEntries(moMpvBindings(changed, seekStep: 5).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['f'], 'set user-data/moduo/cmd hk:skip');
    });
    test('the keyboard keys that do something are the ones the shortcuts page lists, plus Esc and F', () {
      final b = moMpvBindings(moDefaultShortcuts, seekStep: 5);
      final listed = {
        for (final v in moDefaultShortcuts.values) if (moMpvKeyName(v) != null) moMpvKeyName(v)!,
        'ESC',
        'f',
      };
      // the menu key and Shift+F10 open the playback panel like the right click
      final active = {
        for (final e in b)
          if (e.$2 != 'ignore' && !moMpvIsDeviceKey(e.$1) && !moMpvPanelKeys.contains(e.$1)) e.$1
      };
      expect(active.difference(listed), isEmpty);
    });
    test('the seek step goes into the bindings', () {
      final b = Map.fromEntries(moMpvBindings(moDefaultShortcuts, seekStep: 10).map((e) => MapEntry(e.$1, e.$2)));
      expect(b['RIGHT'], 'seek 10');
      expect(b['LEFT'], 'seek -10');
    });
  });
}
