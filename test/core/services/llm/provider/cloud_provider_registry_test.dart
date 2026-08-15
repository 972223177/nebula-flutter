import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';

void main() {
  group('CloudProviderRegistry', () {
    test('registerBuiltins 后 list 应仅含 Anthropic 不含 openai/custom', () {
      final registry = CloudProviderRegistry();
      final ids = registry.list().map((p) => p.id).toList();
      expect(ids, containsAll(['anthropic']));
      expect(registry.list().every((p) => p.id != 'openai'), isTrue);
      expect(registry.list().every((p) => p.id != 'custom'), isTrue);
      expect(registry.list().length, 1);
    });

    test('addCustom 后 contains 应可见且 list 增加', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-vllm', endpoint: 'http://x'),
      );
      expect(registry.contains('custom-vllm'), isTrue);
      expect(registry.list().length, 2);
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
      expect(registry.list().length, 1);
    });

    test('isBuiltin 对 Anthropic 应返回 true 对 openai/custom 返回 false', () {
      final registry = CloudProviderRegistry();
      registry.addCustom(
        const ProviderConfig(providerId: 'custom-x', endpoint: 'http://x'),
      );
      expect(registry.isBuiltin('openai'), isFalse);
      expect(registry.isBuiltin('anthropic'), isTrue);
      expect(registry.isBuiltin('custom-x'), isFalse);
    });

    test('移除 builtin(anthropic) 应成功且重启后不恢复（内置可删除）', () {
      final registry = CloudProviderRegistry();
      final removed = registry.remove('anthropic');
      expect(removed, isTrue); // 2026-08-15：内置也支持删除
      expect(registry.contains('anthropic'), isFalse);
      expect(registry.deletedBuiltinIds, contains('anthropic'));

      // 重启（全新 registry 只注册 builtin）后 restoreDeletedBuiltins 不再恢复该内置。
      final fresh = CloudProviderRegistry();
      expect(fresh.contains('anthropic'), isTrue); // 初始仍含内置
      fresh.restoreDeletedBuiltins(registry.deletedBuiltinIds);
      expect(fresh.contains('anthropic'), isFalse); // 恢复已删标记后移除
    });

    test('移除不存在的 openai 应返回 false', () {
      final registry = CloudProviderRegistry();
      final removed = registry.remove('openai');
      expect(removed, isFalse);
      expect(registry.contains('openai'), isFalse);
    });

    test('registerBuiltins 应幂等不重复注册', () {
      final registry = CloudProviderRegistry();
      registry.registerBuiltins();
      registry.registerBuiltins();
      expect(registry.list().where((p) => p.id == 'anthropic').length, 1);
    });

    test('get 应返回指定 id 的 Provider 不存在返回 null', () {
      final registry = CloudProviderRegistry();
      expect(registry.get('anthropic')?.id, 'anthropic');
      expect(registry.get('openai'), isNull);
      expect(registry.get('nope'), isNull);
    });

    test('defaultProviders 应返回 builtin 列表（仅 anthropic）', () {
      final registry = CloudProviderRegistry();
      final defaults = registry.defaultProviders();
      expect(defaults.map((p) => p.id), containsAll(['anthropic']));
      expect(defaults.any((p) => p.id == 'openai'), isFalse);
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

    test('updateMeta 内置(anthropic)后 configuredProviders 应包含该内置', () {
      final registry = CloudProviderRegistry();
      registry.updateMeta(
        'anthropic',
        const ProviderConfig(
          providerId: 'anthropic',
          endpoint: 'http://anthropic',
        ),
      );
      expect(
        registry.configuredProviders().map((p) => p.id),
        contains('anthropic'),
      );
    });

    // 决策修复（2026-08-15）：custom provider 持久化后重启丢失。
    // restoreConfigs 只恢复 _configs、未重新 addCustom 到 _custom，导致
    // configuredProviders 的 get(id) 找不到 custom 而消失。补漏重建 custom。
    test('restoreConfigs 后 custom provider 应重新注册并可见（重启恢复修复）', () {
      final registry = CloudProviderRegistry();
      // 第一次会话：addCustom + 持久化快照。
      registry.addCustom(
        const ProviderConfig(
          providerId: 'deepseek',
          endpoint: 'https://api.deepseek.com',
          modelName: 'deepseek-chat',
        ),
      );
      final snapshot = registry.persistableConfigs();

      // 第二次会话：全新 registry（无内存 custom，registerBuiltins 只注册 builtin）
      // → restoreConfigs 从持久化快照恢复，custom 应重新注册到 _custom。
      final fresh = CloudProviderRegistry();
      expect(fresh.configuredProviders(), isEmpty); // 初始无 custom
      fresh.restoreConfigs(snapshot);
      expect(
        fresh.configuredProviders().map((p) => p.id),
        contains('deepseek'),
      );
      expect(fresh.get('deepseek'), isNotNull);
    });
  });
}
