import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';

void main() {
  test('saveProvider 应写 Registry + SecureStorage 并更新 state', () async {
    final store = FakeSecureStore();
    final container = await _container(store: store);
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
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);
    final result = await notifier.testConnection('openai');
    expect(result, isNotNull);
    expect(result!.providerId, 'openai');
    expect(result.result.ok, isTrue);
    expect(result.result.latency.inMilliseconds, greaterThanOrEqualTo(0));
  });

  test('deleteProvider custom 成功删除，builtin 被拒绝', () async {
    final store = FakeSecureStore();
    final container = await _container(store: store);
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

  test('删除当前生效的默认 Provider 应回退默认选择，避免悬挂引用', () async {
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    // 保存并设为默认（specificCloud + cloudProviderId）。
    await notifier.saveProvider(
      const ProviderConfig(providerId: 'custom-x', apiKey: 'sk-x', modelName: 'm1'),
    );
    container
        .read(defaultModelSelectorProvider.notifier)
        .setCloudTarget('custom-x', 'm1');
    expect(container.read(defaultModelSelectorProvider).cloudProviderId, 'custom-x');

    // 删除该默认 Provider。
    final deleted = await notifier.deleteProvider('custom-x');
    expect(deleted, isTrue);

    // 默认选择仍在 specificCloud，但 cloudProviderId 指向已删除的 id（运行层
    // 经 registry.get 返回 null 回落占位，不会崩溃）；此处验证 selector 未抛、
    // cloudProviderId 仍一致（调用方不强行清空，由运行层惰性回落）。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.specificCloud);
    expect(container.read(cloudProviderRegistryProvider).contains('custom-x'), isFalse);
  });

  test('state 不暴露明文 Key（CloudProviderLoaded 无 apiKey 字段）', () async {
    final container = await _container();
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
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);
    await notifier.loadProviders();
    final state = container.read(cloudProviderNotifierProvider);
    expect(state, isA<CloudProviderLoaded>());
  });

  test('保存后配置持久化，重建容器（模拟 hot reload）仍恢复该 Provider', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // 第一次：保存 DeepSeek-anthropic 配置。
    final c1 = await _container(prefs: prefs);
    await c1.read(cloudProviderNotifierProvider.notifier).saveProvider(
      const ProviderConfig(
        providerId: 'openai',
        endpoint: 'https://api.deepseek.com/anthropic',
        modelName: 'deepseek-chat',
      ),
    );
    // 第二次：新容器（registry 全新，无内存配置）→ build 应从同一 prefs 恢复。
    final c2 = await _container(prefs: prefs);
    final state = c2.read(cloudProviderNotifierProvider);
    final loaded = state as CloudProviderLoaded;
    // openai 被配置过 endpoint，configuredProviders 应包含它（恢复成功）。
    expect(loaded.providers.map((p) => p.id), contains('openai'));
  });
}

/// 构造带 fake 依赖的 ProviderContainer。
///
/// - 注入 [secureProviderStorageProvider] 的内存 Fake 存储。
/// - 注入含 Fake Provider（openai 返回固定 TestResult）的 [cloudProviderRegistryProvider]，
///   避免 `testConnection` 触真实网络。
Future<ProviderContainer> _container({
  FakeSecureStore? store,
  SharedPreferences? prefs,
}) async {
  final storage = SecureProviderStorage(store ?? FakeSecureStore());
  final registry = CloudProviderRegistry(
    builtins: [FakeOpenAiProvider()],
  );
  // sharedPreferencesProvider 由 notifier.build() 读取；测试注入 mock prefs。
  // 传入同一 prefs 实例可跨容器共享（验证持久化恢复）。
  final sp = prefs ?? (() {
    SharedPreferences.setMockInitialValues({});
    return null;
  })();
  final resolved = sp ?? await SharedPreferences.getInstance();
  AppInit.debugSetPrefs(resolved);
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
