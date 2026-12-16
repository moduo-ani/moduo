import 'package:flutter/material.dart';
import 'package:nipaplay/utils/app_accent_color.dart';

/// 底座有几十处直接读 `AppAccentColors.current` 的静态值。深浅主题的青色不同，
/// 这里在主题之下、页面之上，每次构建时把当前亮度同步过去，让这些旧调用点
/// 不用逐个改也能拿到对应主题的青色。
class MoAccentBrightnessSync extends StatelessWidget {
  const MoAccentBrightnessSync({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    AppAccentColors.syncBrightness(Theme.of(context).brightness);
    return child;
  }
}
