import 'package:flutter/widgets.dart';
import 'package:nipaplay/l10n/app_localizations.dart';

/// 摩多界面文案用的当前语言（播放层 `MoPlayerText`、首页 `MoHomeText`）。
///
/// 这些文案原来是 `static const` 的简体中文，散在很多 `const` 组件里；改成按
/// 语言取以后不方便每处都传 `context`，所以由外框在每次 build 时把当前的
/// `AppLocalizations` 放到这里（语言一变外框就重建，下面的组件跟着重建）。
/// 外框还没挂上时（测试、大屏幕模式）用简体中文。
abstract final class MoL10n {
  static AppLocalizations current = lookupAppLocalizations(const Locale('zh'));

  /// 外框 build 时调用。
  static void update(BuildContext context) {
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    if (l10n != null) current = l10n;
  }
}
