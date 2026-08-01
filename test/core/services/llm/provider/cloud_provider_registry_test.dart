import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';

void main() {
  group('CloudProviderRegistry', () {
    test('registerBuiltins 后 list 应仅含 OpenAI + Anthropic 不含 custom', () {
      final registry = CloudProviderRegistry();
      final ids = registry.list().map((p) => p.id).toList();
      expect(ids, containsAll(['openai', 'anthropic']));
      expect(registry.list().every((p) => p.id != 'custom'), isTrue);
      expect(registry.list().length, 2);
    });

    test('addCustom 后 contains 应可见且 list 增加', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-vllm', endpoint: 'http://x'),
      );
      expect(registry.contains('custom-vllm'), isTrue);
      expect(registry.list().length, 3);
      expect(registry.list().any((p) => p.id == 'custom-vllm'), isTrue);
    });

    test('remove custom 后应回到不含该 custom 的默认态', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-vllm', endpoint: 'http://x'),
      );
      final removed = registry.remove('custom-vllm');
      expect(removed, isTrue);
      expect(registry.contains('custom-vllm'), isFalse);
      expect(registry.list().length, 2);
    });

    test('isBuiltin 对 OpenAI/Anthropic 应返回 true 对 custom 返回 false', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-x', endpoint: 'http://x'),
      );
      expect(registry.isBuiltin('openai'), isTrue);
      expect(registry.isBuiltin('anthropic'), isTrue);
      expect(registry.isBuiltin('custom-x'), isFalse);
    });

    test('移除 builtin 应被拒绝返回 false', () {
      final registry = CloudProviderRegistry();
      final removed = registry.remove('openai');
      expect(removed, isFalse);
      expect(registry.contains('openai'), isTrue);
    });

    test('registerBuiltins 应幂等不重复注册', () {
      final registry = CloudProviderRegistry();
      registry.registerBuiltins();
      registry.registerBuiltins();
      expect(registry.list().where((p) => p.id == 'openai').length, 1);
    });

    test('get 应返回指定 id 的 Provider 不存在返回 null', () {
      final registry = CloudProviderRegistry();
      expect(registry.get('openai')?.id, 'openai');
      expect(registry.get('nope'), isNull);
    });

    test('defaultProviders 应返回 builtin 列表', () {
      final registry = CloudProviderRegistry();
      final defaults = registry.defaultProviders();
      expect(defaults.map((p) => p.id), containsAll(['openai', 'anthropic']));
    });

    test('configuredProviders 初始应空（不展示未配置的内置占位）', () {
      final registry = CloudProviderRegistry();
      expect(registry.configuredProviders(), isEmpty);
    });

    test('addCustom 后 configuredProviders 应包含该 custom', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-vllm', endpoint: 'http://x'),
      );
      expect(
        registry.configuredProviders().map((p) => p.id),
        contains('custom-vllm'),
      );
    });

    test('updateMeta 内置后 configuredProviders 应包含该内置', () {
      final registry = CloudProviderRegistry();
      registry.updateMeta(
        'openai',
        const ProviderConfig(providerId: 'openai', endpoint: 'http://openai'),
      );
      expect(registry.configuredProviders().map((p) => p.id), contains('openai'));
    });
  });
}
