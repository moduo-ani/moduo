import 'package:flutter/material.dart';
import 'package:nipaplay/moduo/settings/mo_settings_widgets.dart';
import 'package:nipaplay/services/large_screen_ui_sfx_service.dart';
import 'package:nipaplay/themes/nipaplay/widgets/large_screen_mode_scope.dart';
import 'package:provider/provider.dart';

/// 旧主题的设置开关。设计系统只有一种开关，这里画摩多的 [MoSwitch]（36 × 20）；类名保留，调用方不用改。
/// 大屏幕模式下切换时照旧放开关音效。
class FluentSettingsSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 读屏念的名字（旁边那行字）；调用方没给时为空。
  final String semanticLabel;

  const FluentSettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel = '',
  });

  void _handleChanged(BuildContext context, bool newValue) {
    if (NipaplayLargeScreenModeScope.isActiveOf(context)) {
      final sfx = context.read<LargeScreenUiSfxService>();
      if (newValue) {
        sfx.playSwitchOn();
      } else {
        sfx.playSwitchOff();
      }
    }
    onChanged?.call(newValue);
  }

  @override
  Widget build(BuildContext context) {
    return MoSwitch(
      value: value,
      semanticLabel: semanticLabel,
      onChanged: onChanged != null ? (v) => _handleChanged(context, v) : null,
    );
  }
}
