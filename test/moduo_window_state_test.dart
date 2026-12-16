import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/shell/mo_window_state.dart';

void main() {
  test('全屏进出、最大化、还原以后重新问窗口；别的事件不问', () async {
    var asked = 0;
    Future<bool> query() async {
      asked++;
      return false;
    }

    // 最大化时进全屏再退出、然后还原：window_manager 报的是 leave-full-screen 而不是 unmaximize，问了才知道已经不是最大化
    expect(await moRecheckMaximized('leave-full-screen', query), isFalse);
    expect(await moRecheckMaximized('enter-full-screen', query), isFalse);
    expect(await moRecheckMaximized('unmaximize', query), isFalse);
    expect(asked, 3);
    expect(await moRecheckMaximized('move', query), isNull);
    expect(await moRecheckMaximized('focus', query), isNull);
    expect(asked, 3);
  });
}
