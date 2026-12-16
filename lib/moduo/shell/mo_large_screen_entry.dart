import 'package:flutter/material.dart';
import 'package:nipaplay/l10n/l10n.dart';
import 'package:nipaplay/settings/adaptive_settings_widgets.dart';

/// 「大屏幕模式」的入口。外框（[MoShell]）把切换大屏幕模式的回调登记在这里，
/// 设置的「外观」页从这里取
/// （标题栏不放这个按钮，挪进设置）。没有外框（手机、平板、电视）时为 null，
/// 设置里也就不出现这一行。手柄的 Guide 键照旧由底座处理。
abstract final class MoLargeScreenEntry {
  static final ValueNotifier<VoidCallback?> enter =
      ValueNotifier<VoidCallback?>(null);

  static void register(VoidCallback? callback) {
    enter.value = callback;
  }

  static void unregister(VoidCallback? callback) {
    if (identical(enter.value, callback)) {
      enter.value = null;
    }
  }
}

/// 设置「外观」页里的一行：「大屏幕模式」，说明「用手柄或遥控器操作的全屏界面」，
/// 右边一个次级按钮「进入」。用底座设置页现成的行样式和按钮（`ListTile` +
/// [AdaptiveSettingsActionButton]），设置重做时跟着过去。
class MoLargeScreenSettingTile extends StatelessWidget {
  const MoLargeScreenSettingTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VoidCallback?>(
      valueListenable: MoLargeScreenEntry.enter,
      builder: (context, enter, _) {
        if (enter == null) return const SizedBox.shrink();
        final colorScheme = Theme.of(context).colorScheme;
        final l10n = context.l10n;
        void activate() {
          // 设置是盖在外框上的对话框，先关掉再切换。
          Navigator.of(context).maybePop();
          enter();
        }

        return ListTile(
          leading: Icon(
            Icons.tv_outlined,
            color: colorScheme.onSurface.withValues(alpha: 0.7),
          ),
          title: Text(
            l10n.moduoLargeScreenMode,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Text(
            l10n.moduoLargeScreenModeSubtitle,
            style: TextStyle(
              color: colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          trailing: AdaptiveSettingsActionButton(
            label: l10n.moduoEnter,
            onPressed: activate,
          ),
          onTap: activate,
        );
      },
    );
  }
}
