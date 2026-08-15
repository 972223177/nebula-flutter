import 'dart:async';
import 'dart:convert';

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

  test('testConnection 应返回 TestResult（Fake provider 固定结果）', () async {
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);
    final result = await notifier.testConnection('openai');
    expect(result, isNotNull);
    expect(result!.providerId, 'openai');
    expect(result.result.ok, isTrue);
    expect(result.result.latency.inMilliseconds, greaterThanOrEqualTo(0));
  });

  test('deleteProvider custom 与内置均成功删除（内置可删除）', () async {
    final store = FakeSecureStore();
    final container = await _container(store: store);
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    await notifier.saveProvider(
      const ProviderConfig(providerId: 'custom-x', apiKey: 'sk-x'),
    );
    final customDeleted = await notifier.deleteProvider('custom-x');
    expect(customDeleted, isTrue);
    expect(store.store['provider_custom-x'], isNull);

    // 2026-08-15：内置 Provider（openai/anthropic）也支持删除。
    final builtinDeleted = await notifier.deleteProvider('openai');
    expect(builtinDeleted, isTrue);
    expect(container.read(cloudProviderRegistryProvider).contains('openai'),
        isFalse);
  });

  test('删除当前生效的默认 Provider 应彻底清除云端目标并回落本地（断链C修复）',
      () async {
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

    // 断链 C 修复（2026-08-11）：删除默认 Provider 后必须清 cloudProviderId 并
    // 回落 localOnly，彻底消除悬挂引用（旧实现 setMode(selector.mode) 原地写
    // 不清 id，导致 _buildCloudRuntime 构造占位 cloud）。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.localOnly);
    expect(selector.cloudProviderId, isNull);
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

  test('首次保存 Provider（含 modelName）应自动设为默认（断链B修复）', () async {
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    // 初始 selector 默认 localOnly，无云端目标。
    expect(container.read(defaultModelSelectorProvider).mode,
        ModelSelectionMode.localOnly);

    // 保存一个带 modelName 的 Provider（首次配置云端）。
    await notifier.saveProvider(
      const ProviderConfig(
        providerId: 'custom-vllm',
        apiKey: 'sk-test',
        modelName: 'qwen',
      ),
    );

    // 断链 B 修复：保存后自动切 specificCloud + 设 cloudProviderId，让「配置
    // 云端即生效」（旧实现只注册不联动 selector，导致配置了云端仍走本地）。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.specificCloud);
    expect(selector.cloudProviderId, 'custom-vllm');
    expect(selector.cloudModelName, 'qwen');
  });

  test('已有云端选择时保存 Provider 不应覆盖默认', () async {
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    // 先设一个已有默认（specificCloud + custom-x）。
    await notifier.saveProvider(
      const ProviderConfig(providerId: 'custom-x', apiKey: 'sk-x', modelName: 'm1'),
    );
    expect(container.read(defaultModelSelectorProvider).cloudProviderId, 'custom-x');

    // 再保存另一个 Provider（此时 selector 已是 specificCloud，不应被覆盖）。
    await notifier.saveProvider(
      const ProviderConfig(
        providerId: 'custom-y',
        apiKey: 'sk-y',
        modelName: 'm2',
      ),
    );

    // 默认仍指向第一个（custom-x），不因保存第二个而覆盖。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.specificCloud);
    expect(selector.cloudProviderId, 'custom-x');
  });

  test('保存不带 modelName 的 Provider 不应自动设为默认（避免空 model）', () async {
    final container = await _container();
    final notifier = container.read(cloudProviderNotifierProvider.notifier);

    await notifier.saveProvider(
      const ProviderConfig(providerId: 'custom-no-model', apiKey: 'sk-x'),
    );

    // modelName 为空时跳过自动设默认，selector 保持默认 localOnly。
    final selector = container.read(defaultModelSelectorProvider);
    expect(selector.mode, ModelSelectionMode.localOnly);
    expect(selector.cloudProviderId, isNull);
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

  test('重启恢复后 endpoint 与 modelName 应完整保留（测试连接/运行时同源）', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // 第一次：保存 DeepSeek（custom，OpenAI-compatible）完整配置。
    final c1 = await _container(prefs: prefs);
    await c1.read(cloudProviderNotifierProvider.notifier).saveProvider(
      const ProviderConfig(
        providerId: 'custom',
        apiKey: 'sk-deepseek',
        endpoint: 'https://api.deepseek.com',
        modelName: 'deepseek-chat',
      ),
    );
    // 第二次：新容器模拟重启 → 从同一 prefs 恢复 config 元数据。
    final c2 = await _container(prefs: prefs);
    // 触发 notifier.build()（页面 watch 才会跑 _restoreConfigs）。
    c2.read(cloudProviderNotifierProvider);
    final restored = c2.read(cloudProviderRegistryProvider).configFor('custom');
    // 关键断言：modelName 不能因重启而丢失（丢失则测试连接回退 gpt-3.5-turbo
    // 导致 DeepSeek 400；运行时 generate 也会发空 model）。
    expect(restored, isNotNull);
    expect(restored!.endpoint, 'https://api.deepseek.com');
    expect(restored.modelName, 'deepseek-chat');
  });

  test('build 应同步恢复持久化配置（不依赖恢复 provider 完成时序）', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // 第一次：保存 custom 配置并持久化到 prefs。
    final c1 = await _container(prefs: prefs);
    await c1.read(cloudProviderNotifierProvider.notifier).saveProvider(
      const ProviderConfig(
        providerId: 'custom-restore',
        apiKey: 'sk-r',
        endpoint: 'https://api.example.com/v1',
        modelName: 'm-r',
      ),
    );

    // 第二次：新容器（registry 全新），把恢复 provider 覆写为**永不完成**——
    // 若 build 依赖其完成时序（watch/await），将永远拿不到恢复结果；
    // 同步恢复（restoreCloudProviderRegistryFromPrefs）则首帧即完整。
    final never = Completer<void>();
    final registry = CloudProviderRegistry(builtins: [FakeOpenAiProvider()]);
    AppInit.debugSetPrefs(prefs);
    final c2 = ProviderContainer(
      overrides: [
        secureProviderStorageProvider
            .overrideWithValue(SecureProviderStorage(FakeSecureStore())),
        cloudProviderRegistryProvider.overrideWithValue(registry),
        restoreCloudProviderRegistryProvider.overrideWith((ref) => never.future),
      ],
    );
    addTearDown(c2.dispose);

    final state = c2.read(cloudProviderNotifierProvider);
    final loaded = state as CloudProviderLoaded;
    expect(loaded.providers.map((p) => p.id), contains('custom-restore'));
    expect(registry.configFor('custom-restore')?.endpoint, 'https://api.example.com/v1');
    expect(registry.configFor('custom-restore')?.modelName, 'm-r');
  });

  test('restoreCloudProviderRegistryFromPrefs 应恢复元数据与已删内置，坏条目不拖垮整体', () async {
    SharedPreferences.setMockInitialValues({
      'cloud_provider_configs': jsonEncode({
        'custom-a': {'endpoint': 'https://a.example.com', 'modelName': 'm-a'},
        'corrupt-entry': 'not-a-map',
      }),
      'deleted_builtin_providers': jsonEncode(['openai']),
    });
    final prefs = await SharedPreferences.getInstance();
    final registry = CloudProviderRegistry(builtins: [FakeOpenAiProvider()]);

    restoreCloudProviderRegistryFromPrefs(prefs, registry);

    // 正常条目恢复 + custom 重新注册。
    expect(registry.configFor('custom-a')?.endpoint, 'https://a.example.com');
    expect(registry.configFor('custom-a')?.modelName, 'm-a');
    expect(registry.contains('custom-a'), isTrue);
    // 坏条目（非 Map）被跳过，不拖垮整体恢复。
    expect(registry.configFor('corrupt-entry'), isNull);
    // 已删除内置（openai）重启后不恢复。
    expect(registry.contains('openai'), isFalse);
  });

  test('restoreCloudProviderRegistryFromPrefs 存储顶层损坏应静默忽略', () async {
    SharedPreferences.setMockInitialValues({
      'cloud_provider_configs': '{{{not-json',
      'deleted_builtin_providers': 'not-json-list',
    });
    final prefs = await SharedPreferences.getInstance();
    final registry = CloudProviderRegistry(builtins: [FakeOpenAiProvider()]);

    // 不抛异常；registry 保持内置原样。
    expect(() => restoreCloudProviderRegistryFromPrefs(prefs, registry),
        returnsNormally);
    expect(registry.contains('openai'), isTrue);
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
