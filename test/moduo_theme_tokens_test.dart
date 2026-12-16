import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/theme/mo_theme.dart';
import 'package:nipaplay/utils/app_accent_color.dart';
import 'package:nipaplay/utils/app_theme.dart';

/// 守住「Dart 里的值 = design/tokens.json」。tokens.json 是设计 token 的
/// 唯一值来源。改了 token 却没改
/// lib/moduo/theme/ 的话，这里会失败并指出是哪个键。

Map<String, dynamic> _loadTokens() {
  // 在 main() 里直接读，文件缺失时整个测试文件加载失败，错误信息里有路径。
  final file = File('design/tokens.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// 去掉 `$note`、`$meta` 这类说明键。
Map<String, dynamic> _values(Object? node) {
  final map = node! as Map<String, dynamic>;
  return <String, dynamic>{
    for (final entry in map.entries)
      if (!entry.key.startsWith(r'$')) entry.key: entry.value,
  };
}

/// 把 `#RRGGBB` 或 `rgba(r,g,b,a)` 解析成 Color。
Color _parseColor(String raw) {
  final value = raw.trim();
  if (value.startsWith('#')) {
    expect(value.length, 7, reason: '颜色格式只支持 #RRGGBB：$value');
    return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
  }
  final match = RegExp(
    r'^rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([\d.]+)\s*\)$',
  ).firstMatch(value);
  expect(match, isNotNull, reason: '无法解析的颜色：$value');
  return Color.fromRGBO(
    int.parse(match!.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    double.parse(match.group(4)!),
  );
}

void _expectColor(Color actual, String raw, String key) {
  final expected = _parseColor(raw);
  expect(
    actual.toARGB32() & 0x00FFFFFF,
    expected.toARGB32() & 0x00FFFFFF,
    reason: '$key 的 RGB 和 tokens.json（$raw）不一致',
  );
  expect(
    (actual.a - expected.a).abs() < 1e-6,
    isTrue,
    reason: '$key 的不透明度 ${actual.a} 和 tokens.json（$raw）不一致',
  );
}

/// 把两层的颜色组（`surface: {frame: ...}`）拍平成 `surface.frame`。
Map<String, String> _flattenColors(Map<String, dynamic> theme) {
  final out = <String, String>{};
  for (final group in theme.entries) {
    for (final entry in _values(group.value).entries) {
      out['${group.key}.${entry.key}'] = entry.value as String;
    }
  }
  return out;
}

void _expectNumberMap(
  Map<String, double> actual,
  Map<String, dynamic> expected,
  String group,
) {
  expect(
    actual.keys.toSet(),
    expected.keys.toSet(),
    reason: '$group 的键和 tokens.json 不一致',
  );
  for (final entry in expected.entries) {
    expect(
      actual[entry.key],
      (entry.value as num).toDouble(),
      reason: '$group.${entry.key}',
    );
  }
}

void main() {
  final tokens = _loadTokens();
  final color = _values(tokens['color']);
  final density = _values(_values(tokens['density'])['desktop']);

  test('仓库里的 tokens.json 是 JSON 并带版本号', () {
    final meta = tokens[r'$meta'] as Map<String, dynamic>;
    expect(meta['version'], isA<String>());
  });

  for (final themeName in <String>['dark', 'light']) {
    test('MoColors.$themeName 和 color.$themeName 逐键一致', () {
      final expected = _flattenColors(_values(color[themeName]));
      final colors = themeName == 'dark' ? MoColors.dark : MoColors.light;
      final actual = colors.tokens;
      expect(actual.keys.toSet(), expected.keys.toSet());
      for (final entry in expected.entries) {
        _expectColor(actual[entry.key]!, entry.value, entry.key);
      }
    });
  }

  test('MoPlayerColors 和 color.player 逐键一致', () {
    final expected = _values(color['player']);
    expect(MoPlayerColors.tokens.keys.toSet(), expected.keys.toSet());
    for (final entry in expected.entries) {
      _expectColor(
        MoPlayerColors.tokens[entry.key]!,
        entry.value as String,
        'player.${entry.key}',
      );
    }
  });

  test('MoBrandColors 和 color.brand 逐键一致', () {
    final expected = _values(color['brand']);
    expect(MoBrandColors.tokens.keys.toSet(), expected.keys.toSet());
    for (final entry in expected.entries) {
      _expectColor(
        MoBrandColors.tokens[entry.key]!,
        entry.value as String,
        'brand.${entry.key}',
      );
    }
  });

  test('color 下的每一组都有对应的 Dart 对象', () {
    // color 下加了新组时，这里提醒补上对应的常量和测试。
    expect(color.keys.toSet(), {'dark', 'light', 'player', 'brand'});
  });

  test('MoFont 和 font 一致', () {
    final font = _values(tokens['font']);
    final family = _values(font['family']);
    expect(MoFont.uiStack, List<String>.from(family['ui'] as List));
    expect(MoFont.uiJaStack, List<String>.from(family['uiJa'] as List));
    expect(MoFont.monoStack, List<String>.from(family['mono'] as List));
    final weight = _values(font['weight']);
    expect(MoFont.weightTokens, weight.map((k, v) => MapEntry(k, v as int)));
    expect(MoFont.regular.value, weight['regular']);
    expect(MoFont.bold.value, weight['bold']);
    // Flutter 用的主字体和回退都必须出自 tokens 的字族栈（subfont 是仓库自带的兜底）。
    expect(MoFont.uiStack, contains(MoFont.family));
    for (final name in MoFont.fallback) {
      if (name == 'subfont') continue;
      expect(MoFont.uiStack, contains(name));
    }
  });

  test('MoText 和 density.desktop.type 逐键一致', () {
    final type = _values(density['type']);
    final weight = _values(_values(tokens['font'])['weight']);
    expect(MoText.tokens.keys.toSet(), type.keys.toSet());
    for (final entry in type.entries) {
      final spec = entry.value as Map<String, dynamic>;
      final style = MoText.tokens[entry.key]!;
      final size = (spec['size'] as num).toDouble();
      final line = (spec['lineHeight'] as num).toDouble();
      expect(style.fontSize, size, reason: '${entry.key}.size');
      expect(
        (style.height! * size - line).abs() < 1e-9,
        isTrue,
        reason: '${entry.key}.lineHeight',
      );
      expect(
        style.fontWeight!.value,
        weight[spec['weight']],
        reason: '${entry.key}.weight',
      );
      expect(
        style.letterSpacing,
        (spec['tracking'] as num).toDouble(),
        reason: '${entry.key}.tracking',
      );
    }
  });

  test('MoRadius、MoSpace、MoOpacity 和 tokens 一致', () {
    _expectNumberMap(MoRadius.tokens, _values(tokens['radius']), 'radius');
    _expectNumberMap(MoSpace.tokens, _values(tokens['space']), 'space');
    _expectNumberMap(MoOpacity.tokens, _values(tokens['opacity']), 'opacity');
  });

  test('MoSize 和 density.desktop 的 icon / control / layout / player 一致', () {
    _expectNumberMap(MoSize.icon.tokens, _values(density['icon']), 'icon');
    _expectNumberMap(
      MoSize.control.tokens,
      _values(density['control']),
      'control',
    );
    _expectNumberMap(
      MoSize.layout.tokens,
      _values(density['layout']),
      'layout',
    );
    _expectNumberMap(
      MoSize.player.tokens,
      _values(density['player']),
      'player',
    );
  });

  test('MoMotion 和 motion 一致', () {
    final motion = _values(tokens['motion']);
    final durations = _values(motion['duration']);
    expect(MoMotion.durationTokens.keys.toSet(), durations.keys.toSet());
    for (final entry in durations.entries) {
      expect(
        MoMotion.durationTokens[entry.key]!.inMilliseconds,
        entry.value,
        reason: 'motion.duration.${entry.key}',
      );
    }
    final player = _values(motion['player']);
    expect(MoMotion.playerTokens.keys.toSet(), player.keys.toSet());
    for (final entry in player.entries) {
      expect(
        MoMotion.playerTokens[entry.key]!.inMilliseconds,
        entry.value,
        reason: 'motion.player.${entry.key}',
      );
    }
    final easing = _values(motion['easing']);
    expect(MoMotion.easingTokens.keys.toSet(), easing.keys.toSet());
    for (final entry in easing.entries) {
      final cubic = MoMotion.easingTokens[entry.key]!;
      final values = (entry.value as List).map((e) => (e as num).toDouble());
      expect(
        <double>[cubic.a, cubic.b, cubic.c, cubic.d],
        values.toList(),
        reason: 'motion.easing.${entry.key}',
      );
    }
  });

  for (final themeName in <String>['dark', 'light']) {
    test('MoShadows.$themeName 和 elevation.$themeName 一致', () {
      final expected = _values(_values(tokens['elevation'])[themeName]);
      final shadows = themeName == 'dark' ? MoShadows.dark : MoShadows.light;
      expect(shadows.tokens.keys.toSet(), expected.keys.toSet());
      for (final level in expected.entries) {
        final layers = level.value as List;
        final actual = shadows.tokens[level.key]!;
        expect(actual.length, layers.length, reason: level.key);
        for (var i = 0; i < layers.length; i++) {
          final spec = layers[i] as Map<String, dynamic>;
          final shadow = actual[i];
          final where = '$themeName.${level.key}[$i]';
          expect(shadow.offset.dx, (spec['x'] as num).toDouble(),
              reason: where);
          expect(shadow.offset.dy, (spec['y'] as num).toDouble(),
              reason: where);
          expect(shadow.blurRadius, (spec['blur'] as num).toDouble(),
              reason: where);
          expect(shadow.spreadRadius, (spec['spread'] as num).toDouble(),
              reason: where);
          _expectColor(shadow.color, spec['color'] as String, where);
        }
      }
    });
  }

  group('AppTheme 用上主题层', () {
    for (final brightness in Brightness.values) {
      test('$brightness', () {
        final theme = brightness == Brightness.dark
            ? AppTheme.darkTheme()
            : AppTheme.lightTheme();
        final c = MoColors.of(brightness);
        expect(theme.brightness, brightness);
        expect(theme.extension<MoColors>(), same(c));
        expect(theme.colorScheme.primary, c.accentDefault);
        expect(theme.colorScheme.onPrimary, c.textOnAccent);
        expect(theme.colorScheme.surface, c.surfaceCanvas);
        expect(theme.colorScheme.onSurface, c.textPrimary);
        expect(theme.colorScheme.onSurfaceVariant, c.textSecondary);
        expect(theme.colorScheme.outline, c.borderDefault);
        expect(theme.colorScheme.outlineVariant, c.borderSubtle);
        expect(theme.colorScheme.error, c.statusDanger);
        expect(theme.textTheme.bodyMedium!.fontFamily, MoFont.family);
        expect(theme.textTheme.bodyMedium!.fontFamilyFallback, MoFont.fallback);
        expect(theme.textTheme.bodyMedium!.fontSize, MoText.body.fontSize);
        expect(theme.textTheme.bodyMedium!.color, c.textPrimary);
        expect(
            theme.textTheme.headlineMedium!.fontSize, MoText.display.fontSize);
        expect(theme.textTheme.titleLarge!.fontSize, MoText.titleLg.fontSize);
        expect(theme.textTheme.labelLarge!.fontSize, MoText.bodySm.fontSize);
        expect(theme.textTheme.bodySmall!.fontSize, MoText.caption.fontSize);
        expect(theme.textTheme.labelSmall!.fontSize, MoText.micro.fontSize);
        // applyHansLocale 仍然生效。
        expect(
          theme.textTheme.bodyMedium!.locale,
          const Locale('zh-Hans'),
        );
      });
    }
  });

  test('强调色固定为青色，旧的预设不再生效', () {
    for (final preset in AppAccentColorPreset.values) {
      AppAccentColors.setCurrent(preset);
      AppAccentColors.syncBrightness(Brightness.dark);
      expect(AppAccentColors.current, MoColors.dark.accentDefault);
      AppAccentColors.syncBrightness(Brightness.light);
      expect(AppAccentColors.current, MoColors.light.accentDefault);
    }
    // 存储键留着，读到旧值不会出错。
    expect(AppAccentColorPreset.fromStorageKey('green'),
        AppAccentColorPreset.green);
    expect(MoTheme.showAccentColorPicker, isFalse);
    AppAccentColors.syncBrightness(Brightness.dark);
  });
}
