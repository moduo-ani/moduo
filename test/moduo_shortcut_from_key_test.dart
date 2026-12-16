import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_mpv_keys.dart';
import 'package:nipaplay/moduo/settings/mo_settings_shortcuts.dart';

void main() {
  group('moShortcutFromKeyEvent (by USB HID usage: release builds have no debugName)', () {
    test('letters, digits, function keys', () {
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyI), 'I');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyA), 'A');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyZ), 'Z');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.digit1), '1');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.digit9), '9');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.digit0), '0');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.f1), 'F1');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.f12), 'F12');
    });
    test('modifiers and named keys', () {
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyS, ctrl: true), 'Ctrl+S');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.arrowLeft, shift: true), 'Shift+←');
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.space), '空格');
    });
    test('modifier alone, Esc: none (Esc is not recordable)', () {
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.controlLeft), isNull);
      expect(moShortcutFromKeyEvent(PhysicalKeyboardKey.escape), isNull);
    });
    test('to mpv key names (the key forwarding with mpv owning playback)', () {
      expect(moMpvKeyName(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyI)!), 'i');
      expect(moMpvKeyName(moShortcutFromKeyEvent(PhysicalKeyboardKey.keyF, shift: true)!), 'F');
      expect(moMpvKeyName('Esc'), 'ESC');
      expect(moMpvKeyName(moShortcutFromKeyEvent(PhysicalKeyboardKey.space)!), 'SPACE');
    });
  });
}
