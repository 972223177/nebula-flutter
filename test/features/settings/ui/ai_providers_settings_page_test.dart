import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/ai_providers_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CLOUD-07 AIProvidersSettingsPage 组件测试：主区块渲染 + 空态。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppInit.debugSetPrefs(await SharedPreferences.getInstance());
  });

  testWidgets('应渲染默认模型策略 + 已配置 Providers + 添加提供商 + 高级设置',
      (tester) async {
    final registry = CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]);
    await tester.pumpWidget(
      _wrap(registry),
    );
    await tester.pump();

    expect(find.text('默认模型策略'), findsOneWidget);
    expect(find.text('已配置 Providers'), findsOneWidget);
    expect(find.text('添加提供商'), findsOneWidget);
    expect(find.text('高级设置'), findsOneWidget);
  });

  testWidgets('未配置任何 Provider 时应显示空 Providers 列表（不显示内置占位）',
      (tester) async {
    final registry = CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]);
    await tester.pumpWidget(
      _wrap(registry),
    );
    await tester.pump();

    // configuredProviders 初始空 → 页面不渲染任何 ProviderCard（不含 OpenAI）。
    expect(find.text('OpenAI'), findsNothing);
  });

  testWidgets('配置 Provider 后应显示其卡片', (tester) async {
    final registry = CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]);
    registry.updateMeta(
      'openai',
      const ProviderConfig(
        providerId: 'openai',
        endpoint: 'https://api.openai.com/v1',
        modelName: 'gpt-4o',
      ),
    );
    await tester.pumpWidget(
      _wrap(registry),
    );
    await tester.pumpAndSettle();

    expect(find.text('OpenAI'), findsOneWidget);
  });
}

/// 构造带 Fake 依赖的 ProviderScope 包裹测试树。
Widget _wrap(CloudProviderRegistry registry) {
  return ProviderScope(
    overrides: [
      cloudProviderRegistryProvider.overrideWithValue(registry),
      secureProviderStorageProvider.overrideWithValue(
        SecureProviderStorage(_FakeStore()),
      ),
    ],
    child: const MaterialApp(
      home: AIProvidersSettingsPage(),
    ),
  );
}

class _NoNetworkOpenAi implements CloudProvider {
  @override
  String get id => 'openai';
  @override
  String get name => 'OpenAI';
  @override
  String get defaultEndpoint => 'https://api.openai.com/v1';
  @override
  Future<TestResult> testConnection(ProviderConfig config) async =>
      const TestResult(ok: true, latency: Duration.zero);
  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) async => const [];
  @override
  LlmRuntime createRuntime(ProviderConfig config) => throw UnimplementedError();
  @override
  bool get supportsStructuredOutput => true;
}

class _FakeStore implements SecureKeyValueStore {
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> delete(String key) async {}
}
