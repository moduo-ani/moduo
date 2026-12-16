import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/providers/appearance_settings_provider.dart';
import 'package:nipaplay/utils/ui_scale_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 设置 › 外观「界面缩放」改成下拉的几档：档位、就近取档、以前存的值迁移到档上。
Future<AppearanceSettingsProvider> _load(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final loaded = Completer<void>();
  final provider = AppearanceSettingsProvider();
  void onLoaded() {
    provider.removeListener(onLoaded);
    loaded.complete();
  }

  provider.addListener(onLoaded);
  addTearDown(provider.dispose);
  await loaded.future;
  return provider;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('档位：80%、90%、100%、110%、125%、150%，上限 150% 在手动缩放的范围里', () {
    expect(UiScalePolicy.desktopLevels, [0.8, 0.9, 1.0, 1.1, 1.25, 1.5]);
    expect(UiScalePolicy.desktopLevels.last, lessThanOrEqualTo(UiScalePolicy.max));
    expect(UiScalePolicy.desktopLevels.first, greaterThanOrEqualTo(UiScalePolicy.min));
  });

  test('不在档上的值就近取一档，一样近取小的', () {
    for (final (v, want) in [
      (0.5, 0.8),
      (0.85, 0.8),
      (0.95, 0.9),
      (1.05, 1.0),
      (1.15, 1.1),
      (1.2, 1.25),
      (1.3, 1.25),
      (1.4, 1.5),
      (2.0, 1.5),
      (1.25, 1.25),
    ]) {
      expect(UiScalePolicy.nearestDesktopLevel(v), want, reason: '$v');
    }
  });

  test('以前滑杆存的 115%：读出来是 110%；存的是档上的值原样', () async {
    expect((await _load({'flutter.ui_scale_factor': 1.15})).uiScale, 1.1);
    expect((await _load({'flutter.ui_scale_factor': 1.3})).uiScale, 1.25);
    expect((await _load({'flutter.ui_scale_factor': 1.25})).uiScale, 1.25);
  });

  test('选一档马上生效并存下来；150% 不再被夹到 130%', () async {
    final p = await _load({});
    await p.setUiScale(1.5);
    expect(p.uiScale, 1.5);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('ui_scale_factor'), 1.5);
  });
}
