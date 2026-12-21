import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 摩多：[showInViewDialog] 的弹窗按打开的先后编号。[moTopInViewDialog] 是现在开着的里最后打开的那个，没有时是 0；
/// [moLastInViewDialog] 是打开过的最后一个。先出的提示条照它们让开，见 `BlurSnackBar.show`。
final ValueNotifier<int> moTopInViewDialog = ValueNotifier<int>(0);
int get moLastInViewDialog => _lastDialog;
int _lastDialog = 0;
final Set<int> _openDialogs = {};

/// 测试用：前一条测试里开着没关的弹窗不算。
@visibleForTesting
void debugForgetInViewDialogs() {
  _openDialogs.clear();
  _dialogsChanged();
}

void _dialogsChanged() => moTopInViewDialog.value = _openDialogs.fold(0, (a, b) => a > b ? a : b);

/// Shows a Material dialog without letting Flutter Windowing promote it to a
/// separate native window on Windows.
Future<T?> showInViewDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  bool? requestFocus,
}) {
  // Flutter's experimental desktop windowing promotes showDialog to a
  // separate native view. Keep these dialogs in the current Flutter view so
  // they inherit the existing window metrics and navigator lifecycle.
  final useInViewRoute = defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;
  if (kIsWeb || !useInViewRoute) {
    return showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
      requestFocus: requestFocus,
    );
  }

  final navigator = Navigator.of(
    context,
    rootNavigator: useRootNavigator,
  );
  final themes = InheritedTheme.capture(
    from: context,
    to: navigator.context,
  );
  final textDirection = Directionality.of(context);
  final themeData = Theme.of(context);
  final mediaQueryData = MediaQuery.of(context);
  final resolvedBarrierColor = barrierColor ??
      DialogTheme.of(context).barrierColor ??
      Theme.of(context).dialogTheme.barrierColor ??
      Colors.black54;
  final resolvedBarrierLabel = barrierLabel ??
      MaterialLocalizations.of(context).modalBarrierDismissLabel;

  final done = navigator.push<T>(
    RawDialogRoute<T>(
      settings: routeSettings,
      requestFocus: requestFocus,
      anchorPoint: anchorPoint,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionDuration: const Duration(milliseconds: 150),
      barrierDismissible: barrierDismissible,
      barrierColor: resolvedBarrierColor,
      barrierLabel: resolvedBarrierLabel,
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        // 摩多：大小和四边的留白照整个窗口现在的，不照打开它的那个页面的：页面底下给播放小球让出了一块，弹窗盖在
        // 整个窗口上，不用让；开着时改窗口大小，弹窗也跟着排。
        final window = MediaQuery.of(dialogContext);
        Widget dialog = themes.wrap(Builder(builder: builder));
        if (useSafeArea) {
          dialog = SafeArea(child: dialog);
        }
        return Directionality(
          textDirection: textDirection,
          child: Theme(
            data: themeData,
            child: MediaQuery(
              data: mediaQueryData.copyWith(
                size: window.size,
                padding: window.padding,
                viewPadding: window.viewPadding,
                viewInsets: window.viewInsets,
              ),
              child: dialog,
            ),
          ),
        );
      },
    ),
  );
  final n = ++_lastDialog;
  _openDialogs.add(n);
  _dialogsChanged();
  unawaited(done.whenComplete(() {
    _openDialogs.remove(n);
    _dialogsChanged();
  }));
  return done;
}
