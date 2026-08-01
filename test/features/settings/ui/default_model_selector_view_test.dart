import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/default_model_selector_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CLOUD-06 DefaultModelSelectorView 组件测试：三策略渲染 + 切换持久化。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppInit.debugSetPrefs(await SharedPreferences.getInstance());
  });

  testWidgets('应渲染三策略标签', (tester) async {
    await tester.pumpWidget(_wrap(const DefaultModelSelectorView()));
    await tester.pump();

    expect(find.text('默认模型策略'), findsOneWidget);
    expect(find.text('本地'), findsOneWidget);
    expect(find.text('云端'), findsOneWidget);
    expect(find.text('自适应'), findsOneWidget);
  });

  testWidgets('点击「自适应」应切换并持久化', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: DefaultModelSelectorView()),
        ),
      ),
    );
    await tester.pump();

    // 初始 localOnly。
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DefaultModelSelectorView)),
    );
    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.localOnly,
    );

    await tester.tap(find.text('自适应'));
    await tester.pump();

    expect(
      container.read(defaultModelSelectorProvider).mode,
      ModelSelectionMode.adaptive,
    );

    // 落盘验证：SharedPreferences 中应为 adaptive。
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kDefaultModelSelectorKey);
    expect(raw, isNotNull);
    expect(raw, contains('adaptive'));
  });
}

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(home: Scaffold(body: child)),
  );
}
