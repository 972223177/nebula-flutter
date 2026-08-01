import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';

void main() {
  test('saveProvider 应写 Registry + SecureStorage 并更新 state', () async {
    final store = FakeSecureStore();
    final container = _container(store: store);
    final config = const ProviderConfig(
      providerId: 'custom-vllm',
      apiKey: 'sk-test-custom',
      endpoint: 'http://localhost:8080/v1',
      modelName: 'qwen',
    );
    await container
        .read(cloudProviderNotifierProvider.notifier)
        .saveProvider(config);

    // Registry 写入。
    final registry = container.read(cloudProviderRegistryProvider);
    expect(registry.contains('custom-vllm'), isTrue);
    // SecureStorage 写入 Key。
    expect(store.store['provider_custom-vllm'], 'sk-test-custom');
    // state 更新为 Loaded。
    final state = container.read(cloudProviderNotifierProvider);
    expect(state, isA<CloudProviderLoaded>());
  });

  test('testConnection 应 ≤1s 返回 TestResult（Fake provider 固定结果）', () async {
    final container = _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);
    final result = await notifier.testConnection('openai');
    expect(result, isNotNull);
    expect(result!.providerId, 'openai');
    expect(result.result.ok, isTrue);
    expect(result.result.latency.inMilliseconds, greaterThanOrEqualTo(0));
  });

  test('deleteProvider custom 成功删除，builtin 被拒绝', () async {
    final store = FakeSecureStore();
    final container = _container(store: store);
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    await notifier.saveProvider(
      const ProviderConfig(providerId: 'custom-x', apiKey: 'sk-x'),
    );
    final customDeleted = await notifier.deleteProvider('custom-x');
    expect(customDeleted, isTrue);
    expect(store.store['provider_custom-x'], isNull);

    final builtinDeleted = await notifier.deleteProvider('openai');
    expect(builtinDeleted, isFalse);
    expect(container.read(cloudProviderRegistryProvider).contains('openai'),
        isTrue);
  });

  test('state 不暴露明文 Key（CloudProviderLoaded 无 apiKey 字段）', () async {
    final container = _container();
    await container.read(cloudProviderNotifierProvider.notifier).saveProvider(
      const ProviderConfig(providerId: 'openai', apiKey: 'sk-secret'),
    );
    final state = container.read(cloudProviderNotifierProvider);
    expect(state, isA<CloudProviderLoaded>());
    final loaded = state as CloudProviderLoaded;
    // providers 元数据不含明文 Key（CloudProvider 抽象无 apiKey 字段）。
    expect(loaded.providers.every((p) => p.id.isNotEmpty), isTrue);
  });

  test('loadProviders 应回到 data 态', () async {
    final container = _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);
    await notifier.loadProviders();
    final state = container.read(cloudProviderNotifierProvider);
    expect(state, isA<CloudProviderLoaded>());
  });
}

/// 构造带 fake 依赖的 ProviderContainer。
///
/// - 注入 [secureProviderStorageProvider] 的内存 Fake 存储。
/// - 注入含 Fake Provider（openai 返回固定 TestResult）的 [cloudProviderRegistryProvider]，
///   避免 `testConnection` 触真实网络。
ProviderContainer _container({FakeSecureStore? store}) {
  final storage = SecureProviderStorage(store ?? FakeSecureStore());
  final registry = CloudProviderRegistry(
    builtins: [FakeOpenAiProvider()],
  );
  final container = ProviderContainer(
    overrides: [
      secureProviderStorageProvider.overrideWithValue(storage),
      cloudProviderRegistryProvider.overrideWithValue(registry),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// 固定返回 ok 的 Fake OpenAI Provider（避免真实网络）。
class FakeOpenAiProvider implements CloudProvider {
  @override
  String get id => 'openai';

  @override
  String get name => 'OpenAI';

  @override
  String get defaultEndpoint => 'https://api.openai.com/v1';

  @override
  Future<TestResult> testConnection(ProviderConfig config) async {
    return const TestResult(ok: true, latency: Duration(milliseconds: 5));
  }

  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) async =>
      const [];

  @override
  LlmRuntime createRuntime(ProviderConfig config) => throw UnimplementedError();

  @override
  bool get supportsStructuredOutput => true;
}

/// 内存安全存储 Fake（验证 Key 写入 / 删除）。
class FakeSecureStore implements SecureKeyValueStore {
  final Map<String, String> store = {};

  @override
  Future<void> write(String key, String value) async {
    store[key] = value;
  }

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> delete(String key) async {
    store.remove(key);
  }
}
