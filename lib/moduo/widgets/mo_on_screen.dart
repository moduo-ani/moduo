import 'package:flutter/widgets.dart';

/// 这个控件现在有没有露出来：在窗口里，一层一层的滚动区里也都看得见一部分。不管窗口被没被别的窗口挡住。
bool moOnScreen(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return false;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  if (!rect.overlaps(Offset.zero & MediaQuery.sizeOf(context))) return false;
  for (var s = Scrollable.maybeOf(context); s != null; s = Scrollable.maybeOf(s.context)) {
    final view = s.context.findRenderObject();
    if (view is RenderBox && view.hasSize && !rect.overlaps(view.localToGlobal(Offset.zero) & view.size)) return false;
  }
  return true;
}
