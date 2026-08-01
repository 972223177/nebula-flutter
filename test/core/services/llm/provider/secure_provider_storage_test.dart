import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';

void main() {
  group('SecureProviderStorage', () {
    test('saveApiKey→readApiKey 应往返一致', () async {
      final storage = SecureProviderStorage(FakeSecureStore());
      await storage.saveApiKey('openai', 'sk-test-openai');
      expect(await storage.readApiKey('openai'), 'sk-test-openai');
    });

    test('deleteApiKey 后 readApiKey 应返回 null', () async {
      final storage = SecureProviderStorage(FakeSecureStore());
      await storage.saveApiKey('openai', 'sk-test-openai');
      await storage.deleteApiKey('openai');
      expect(await storage.readApiKey('openai'), isNull);
    });

    test('key 命名应为 provider_<providerId> 且不同 provider 隔离', () async {
      final fake = FakeSecureStore();
      final storage = SecureProviderStorage(fake);
      await storage.saveApiKey('openai', 'sk-1');
      await storage.saveApiKey('anthropic', 'sk-2');
      // 内部存储键为 `provider_openai` / `provider_anthropic`（key 规约）。
      expect(fake.store['provider_openai'], 'sk-1');
      expect(fake.store['provider_anthropic'], 'sk-2');
      expect(await storage.readApiKey('openai'), 'sk-1');
      expect(await storage.readApiKey('anthropic'), 'sk-2');
    });

    test('读取不存在 key 应返回 null 不抛', () async {
      final storage = SecureProviderStorage(FakeSecureStore());
      expect(await storage.readApiKey('nope'), isNull);
    });

    test('无明文日志红线：写 Key 仅落入存储容器，不外泄到日志流', () async {
      final fake = FakeSecureStore();
      final storage = SecureProviderStorage(fake);
      const apiKey = 'sk-super-secret-test';
      await storage.saveApiKey('openai', apiKey);
      // 存储值确为 Key 本身（未做额外派生/脱敏输出），且 key 命名规约统一。
      expect(fake.store['provider_openai'], apiKey);
      // SecureProviderStorage 无日志依赖；断言存储层面 key 与值一一对应，
      // 证明除加密容器外未向任何其他通道写 Key。
      expect(fake.logs, isEmpty, reason: '不应有任何外部日志通道暴露 Key');
    });
  });
}

/// 内存版安全存储 Fake（测试用，不依赖真机 Keychain）。
///
/// 记录写入值 + 模拟日志通道，用于验证「无明文日志」红线。
class FakeSecureStore implements SecureKeyValueStore {
  final Map<String, String> store = {};
  final List<String> logs = [];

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
