// 「许可证全文」在设置内容栏里再进一层（「全部组件和许可证」下面）：不整窗打开、不盖住摩多的标题栏；
// 「← 全部组件和许可证」返回；页面说明带版本号；摩多自己画的列表和全文，不用 Flutter 自带的许可证页。
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/settings/mo_about_components.dart';
import 'package:nipaplay/utils/app_theme.dart';

Stream<LicenseEntry> _fake() async* {
  yield const LicenseEntryWithLineBreaks(['zlib'], 'zlib license text');
  yield const LicenseEntryWithLineBreaks(['Boost'], 'Boost Software License');
  yield const LicenseEntryWithLineBreaks(['angle', 'SwiftShader'], 'Apache License\n\nVersion 2.0');
}

void main() {
  testWidgets('返回键、列表按名字排、点一项换全文、页面说明带版本号、不推新页面', (t) async {
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var back = 0;
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: AppTheme.darkTheme(),
      home: Scaffold(body: MoLicensesBody(version: '0.1.0', licenses: _fake, onBack: () => back++)),
    ));
    await t.pumpAndSettle();
    expect(find.byType(LicensePage), findsNothing);
    expect(find.text('许可证全文'), findsOneWidget);
    expect(find.text('摩多 0.1.0 用到的全部开源组件'), findsOneWidget);

    // 不分大小写排序；默认选第一项，右边是它的全文
    final names = t
        .widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('mo-about-licenses-list')), matching: find.byType(Text)))
        .map((w) => w.data)
        .toList();
    expect(names, ['angle', 'Boost', 'SwiftShader', 'zlib']);
    expect(find.text('Apache License'), findsOneWidget);
    expect(find.text('Version 2.0'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('mo-about-license-zlib')));
    await t.pumpAndSettle();
    expect(find.text('zlib license text'), findsOneWidget);
    expect(find.text('Apache License'), findsNothing);

    // 没有推新的整窗页面：外层导航只有这一页
    expect(nav.currentState!.canPop(), isFalse);
    await t.tap(find.byKey(const ValueKey('mo-about-licenses-back')));
    expect(back, 1);
    expect(find.text('全部组件和许可证'), findsOneWidget);
  });
}
