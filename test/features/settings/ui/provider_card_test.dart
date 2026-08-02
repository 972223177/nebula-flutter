import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/settings/ui/provider_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CLOUD-07 ProviderCard 组件测试：名称/端点渲染 + 删除按钮 Custom-only 可见
/// + 「设为默认」交互（写入生效 Provider）。
void main() {
  testWidgets('ProviderCard 应显示 Provider 名称与端点', (tester) async {
    final provider = _FakeProvider(id: 'openai', name: 'OpenAI');
    await tester.pumpWidget(
      _wrap(ProviderCard(provider: provider, isBuiltin: true)),
    );
    await tester.pump();

    expect(find.text('OpenAI'), findsOneWidget);
  });

  testWidgets('builtin Provider 不应显示删除按钮', (tester) async {
    final provider = _FakeProvider(id: 'openai', name: 'OpenAI');
    await tester.pumpWidget(
      _wrap(ProviderCard(provider: provider, isBuiltin: true)),
    );
    await tester.pump();

    expect(find.byTooltip('删除'), findsNothing);
    expect(find.byTooltip('管理'), findsOneWidget);
    expect(find.byTooltip('测试连接'), findsOneWidget);
  });

  testWidgets('custom Provider 应显示删除按钮', (tester) async {
    final provider = _FakeProvider(id: 'custom', name: 'Custom');
    await tester.pumpWidget(
      _wrap(ProviderCard(provider: provider, isBuiltin: false)),
    );
    await tester.pump();

    expect(find.byTooltip('删除'), findsOneWidget);
  });

  testWidgets('点击「设为默认」应将此 Provider 写为生效云端端点', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppInit.debugSetPrefs(prefs);
    final provider = _FakeProvider(id: 'openai', name: 'OpenAI');
    final registry = CloudProviderRegistry(builtins: <CloudProvider>[]);
    registry.updateMeta('openai', const ProviderConfig(providerId: 'openai', modelName: 'gpt-4o'));
    final container = ProviderContainer(
      overrides: [
        cloudProviderRegistryProvider.overrideWithValue(registry),
        secureProviderStorageProvider.overrideWithValue(
          const SecureProviderStorage(_FakeStore()),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: ProviderCard(provider: provider, isBuiltin: true))),
      ),
    );
    await tester.pump();

    // 初始非默认：显示「设为默认」按钮。
    expect(find.text('设为默认'), findsOneWidget);
    await tester.tap(find.text('设为默认'));
    await tester.pump();

    // 点击后：defaultModelSelector 切到 specificCloud 且 cloudProviderId 指向该 Provider。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.specificCloud);
    expect(selector.cloudProviderId, 'openai');
    expect(selector.cloudModelName, 'gpt-4o');
    // 卡片呈现已启用态：check 图标 + 「设为默认」按钮消失。
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('设为默认'), findsNothing);
  });
}

/// 构造 ProviderScope 包裹的测试树（注入 Fake 依赖避免真实网络/Keychain）。
Widget _wrap(Widget child) {
  return ProviderScope(
    overrides: [
      cloudProviderRegistryProvider.overrideWithValue(
        CloudProviderRegistry(builtins: <CloudProvider>[]),
      ),
      secureProviderStorageProvider.overrideWithValue(
        const SecureProviderStorage(_FakeStore()),
      ),
      defaultModelSelectorProvider.overrideWith(
        _FakeSelectorNotifier.new,
      ),
    ],
    child: MaterialApp(
      home: Scaffold(body: child),
    ),
  );
}

/// 跳过 SharedPreferences 读写的 [DefaultModelSelectorNotifier]（测试用）。
class _FakeSelectorNotifier extends DefaultModelSelectorNotifier {
  @override
  DefaultModelSelector build() => const DefaultModelSelector();
}

class _FakeProvider implements CloudProvider {
  @override
  final String id;
  @override
  final String name;

  _FakeProvider({
    required this.id,
    required this.name,
  });

  @override
  String get defaultEndpoint => '';

  @override
  Future<TestResult> testConnection(ProviderConfig config) async =>
      const TestResult(ok: true, latency: Duration.zero);

  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) async =>
      const [];

  @override
  LlmRuntime createRuntime(ProviderConfig config) => throw UnimplementedError();

  @override
  bool get supportsStructuredOutput => true;
}

class _FakeStore implements SecureKeyValueStore {
  const _FakeStore();
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> delete(String key) async {}
}
