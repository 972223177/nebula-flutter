import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';

/// CLOUD-01 数据契约测试：ProviderConfig / CloudModelInfo / TestResult /
/// ProviderType / ProviderProtocol 的字段与不可变语义。
void main() {
  group('ProviderConfig', () {
    test('构造默认值应为空串（apiKey/endpoint/modelName 不强制）', () {
      const config = ProviderConfig(providerId: 'openai');
      expect(config.apiKey, '');
      expect(config.endpoint, '');
      expect(config.modelName, '');
    });

    test('copyWith 应覆盖指定字段且保持其余不变', () {
      const config = ProviderConfig(
        providerId: 'openai',
        apiKey: 'sk-a',
        endpoint: 'https://api.openai.com/v1',
        modelName: 'gpt-4o',
      );
      final updated = config.copyWith(apiKey: 'sk-b');
      expect(updated.providerId, 'openai');
      expect(updated.apiKey, 'sk-b');
      expect(updated.endpoint, 'https://api.openai.com/v1');
      expect(updated.modelName, 'gpt-4o');
      // 原对象不可变（值语义）。
      expect(config.apiKey, 'sk-a');
    });

    test('copyWith 传入 null 应保持原值', () {
      const config = ProviderConfig(
        providerId: 'openai',
        apiKey: 'sk-a',
        endpoint: 'https://x',
        modelName: 'gpt-4o',
      );
      final updated = config.copyWith();
      expect(updated.providerId, 'openai');
      expect(updated.apiKey, 'sk-a');
      expect(updated.endpoint, 'https://x');
      expect(updated.modelName, 'gpt-4o');
    });
  });

  group('CloudModelInfo', () {
    test('构造应保留 id/label/contextWindow 且 contextWindow 默认 0', () {
      const info = CloudModelInfo(id: 'gpt-4o', label: 'GPT-4o');
      expect(info.id, 'gpt-4o');
      expect(info.label, 'GPT-4o');
      expect(info.contextWindow, 0);
    });
  });

  group('TestResult', () {
    test('构造应保留 ok/latency/error 且 error 可空', () {
      const ok = TestResult(ok: true, latency: Duration(milliseconds: 10));
      expect(ok.ok, isTrue);
      expect(ok.latency, const Duration(milliseconds: 10));
      expect(ok.error, isNull);

      const fail = TestResult(
        ok: false,
        latency: Duration(milliseconds: 5),
        error: 'boom',
      );
      expect(fail.ok, isFalse);
      expect(fail.error, 'boom');
    });
  });

  group('ProviderType', () {
    test('枚举应仅含 anthropic/custom 两值（openai 已删）', () {
      expect(
        ProviderType.values,
        unorderedEquals([ProviderType.anthropic, ProviderType.custom]),
      );
    });
  });

  group('ProviderProtocol', () {
    test('label 应按协议返回展示名', () {
      expect(ProviderProtocol.responsesApi.label, 'Responses API');
      expect(ProviderProtocol.chatCompletions.label, 'Chat Completions');
      expect(ProviderProtocol.anthropicMessages.label, 'Anthropic Messages');
      expect(ProviderProtocol.custom.label, 'Custom');
    });

    test('providerId 应映射到 registry（openai 内置已删，responsesApi/chatCompletions 均映射 custom）', () {
      expect(ProviderProtocol.responsesApi.providerId, 'custom');
      expect(ProviderProtocol.chatCompletions.providerId, 'custom');
      expect(ProviderProtocol.anthropicMessages.providerId, 'anthropic');
      expect(ProviderProtocol.custom.providerId, 'custom');
    });

    test('description 应非空', () {
      for (final p in ProviderProtocol.values) {
        expect(p.description, isNotEmpty);
      }
    });
  });
}
