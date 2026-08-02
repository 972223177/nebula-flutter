import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/default_model_selector_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CLOUD-06 DefaultModelSelectorView 组件测试：
/// 主二态（本地/云端）+ 云端次级回落芯片（始终云端/自适应）。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppInit.debugSetPrefs(await SharedPreferences.getInstance());
  });

  testWidgets('默认应渲染本地/云端二态，不显示回落芯片', (tester) async {
    await tester.pumpWidget(_wrap(const DefaultModelSelectorView()));
    await tester.pump();

    expect(find.text('默认模型策略'), findsOneWidget);
    expect(find.text('本地'), findsOneWidget);
    expect(find.text('云端'), findsOneWidget);
    // 未选云端时不渲染次级回落区。
    expect(find.text('云端回落策略'), findsNothing);
    expect(find.text('自适应'), findsNothing);
  });

  testWidgets('点击「云端」应展开回落芯片并持久化 specificCloud', (tester) async {
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: DefaultModelSelectorView())),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('云端'));
    await tester.pump();

    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.specificCloud,
    );
    expect(find.text('云端回落策略'), findsOneWidget);
    expect(find.text('始终云端'), findsOneWidget);
    expect(find.text('自适应'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kDefaultModelSelectorKey), contains('specificCloud'));
  });

  testWidgets('云端下点击「自适应」应切换为 adaptive 并落盘', (tester) async {
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: DefaultModelSelectorView())),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('云端'));
    await tester.pump();
    await tester.tap(find.text('自适应'));
    await tester.pump();

    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.adaptive,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kDefaultModelSelectorKey), contains('adaptive'));
  });

  testWidgets('已存 adaptive 偏好进入页面应高亮云端且展开自适应', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    prefs.setString(
      kDefaultModelSelectorKey,
      '{"mode":"adaptive"}',
    );

    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: DefaultModelSelectorView())),
      ),
    );
    await tester.pump();

    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.adaptive,
    );
    expect(find.text('云端回落策略'), findsOneWidget);
    expect(find.text('自适应'), findsOneWidget);
  });

  testWidgets('从云端切回本地应隐藏回落区并持久化 localOnly', (tester) async {
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: DefaultModelSelectorView())),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('云端'));
    await tester.pump();
    expect(find.text('云端回落策略'), findsOneWidget);

    await tester.tap(find.text('本地'));
    await tester.pump();

    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.localOnly,
    );
    expect(find.text('云端回落策略'), findsNothing);
  });
}

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(home: Scaffold(body: child)),
  );
}
