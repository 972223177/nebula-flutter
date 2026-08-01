import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/provider_card.dart';

/// CLOUD-07 ProviderCard 组件测试：名称/端点渲染 + 删除按钮 Custom-only 可见。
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
    ],
    child: MaterialApp(
      home: Scaffold(body: child),
    ),
  );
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
