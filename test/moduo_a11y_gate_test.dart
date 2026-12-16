import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/platform/mo_a11y_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 无障碍语义树的总闸。
void main() {
  group('什么时候交出语义树', () {
    test('默认不交；测试配置、系统读屏、设置里的开关任一个就交；环境变量 MODUO_A11Y 压过别的', () {
      ({bool exposed, String why}) d({bool t = false, bool sr = false, bool u = false, String? env}) =>
          MoA11y.decide(testProfile: t, screenReader: sr, userOn: u, env: env);
      expect(d().exposed, isFalse);
      expect(d().why, '默认');
      expect(d(t: true).exposed, isTrue);
      expect(d(sr: true).exposed, isTrue);
      expect(d(u: true).exposed, isTrue);
      expect(d(t: true, env: '0').exposed, isFalse, reason: 'relcheck 在测试配置下查默认配置');
      expect(d(env: '1').exposed, isTrue);
      expect(d(env: 'x').exposed, isFalse, reason: '别的值不算');
    });
  });

  group('总闸', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      MoA11y.debugScreenReader = () => false;
      MoA11y.debugEnvironment = const {};
    });
    tearDown(() {
      MoA11y.debugScreenReader = null;
      MoA11y.debugEnvironment = null;
      MoA11y.exposed.value = false;
    });

    // 语义树里根下面有几个节点（find.bySemanticsLabel 看的是渲染对象上留着的旧节点，收回以后还找得到，不能用来判「没有」）
    int nodes(WidgetTester tester) {
      var count = 0;
      bool visit(SemanticsNode n) {
        count++;
        n.visitChildren(visit);
        return true;
      }
      tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!.visitChildren(visit);
      return count;
    }

    Widget app() => MoA11yGate(
          child: MaterialApp(
            home: Scaffold(
              body: Column(children: [
                const Text('标题甲'),
                TextField(key: const ValueKey('field'), decoration: const InputDecoration(labelText: '搜索')),
              ]),
            ),
          ),
        );

    testWidgets('默认配置：语义树只有根，文本框照常能输入；打开读屏支持马上交出，关掉又收回；记进偏好', (tester) async {
      final handle = tester.ensureSemantics();
      await MoA11y.init();
      expect(MoA11y.exposed.value, isFalse);
      await tester.pumpWidget(app());
      expect(nodes(tester), 0, reason: '根下面没有节点');

      // 包在 ExcludeSemantics 里，输入不受影响
      await tester.enterText(find.byKey(const ValueKey('field')), '葬送的芙莉莲');
      expect(find.text('葬送的芙莉莲'), findsOneWidget);

      await MoA11y.setUserOn(true);
      await tester.pump();
      expect(find.bySemanticsLabel('标题甲'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool(MoA11y.prefKey), isTrue);
      expect(find.text('葬送的芙莉莲'), findsOneWidget, reason: '切换不重建、输入的字还在');

      expect(nodes(tester), greaterThan(0));
      await MoA11y.setUserOn(false);
      await tester.pump();
      expect(nodes(tester), 0);
      handle.dispose();
    });

    testWidgets('偏好里开着：启动就交出', (tester) async {
      SharedPreferences.setMockInitialValues({MoA11y.prefKey: true});
      final handle = tester.ensureSemantics();
      await MoA11y.init();
      await tester.pumpWidget(app());
      expect(find.bySemanticsLabel('标题甲'), findsOneWidget);
      await MoA11y.setUserOn(false);
      handle.dispose();
    });

    testWidgets('系统开着读屏：启动就交出；窗口回到前台时再查一次', (tester) async {
      var reader = true;
      MoA11y.debugScreenReader = () => reader;
      final handle = tester.ensureSemantics();
      await MoA11y.init();
      await tester.pumpWidget(app());
      expect(find.bySemanticsLabel('标题甲'), findsOneWidget);
      reader = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(nodes(tester), 0);
      handle.dispose();
    });

    testWidgets('MODUO_A11Y=1 一律交出', (tester) async {
      MoA11y.debugEnvironment = const {MoA11y.envVariable: '1'};
      final handle = tester.ensureSemantics();
      await MoA11y.init();
      await tester.pumpWidget(app());
      expect(find.bySemanticsLabel('标题甲'), findsOneWidget);
      handle.dispose();
    });
  });
}
