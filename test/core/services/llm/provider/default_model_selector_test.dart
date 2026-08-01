import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

void main() {
  final localRuntime = _StubRuntime(isPlanningImplemented: false);
  final cloudRuntime = _StubRuntime(isPlanningImplemented: true);

  group('DefaultModelSelector.resolve', () {
    test('localOnly 应始终返回本地 Runtime', () {
      const selector = DefaultModelSelector(mode: ModelSelectionMode.localOnly);
      expect(selector.resolve(localRuntime, cloudRuntime), same(localRuntime));
    });

    test('specificCloud 应始终返回云端 Runtime', () {
      const selector = DefaultModelSelector(
        mode: ModelSelectionMode.specificCloud,
        cloudProviderId: 'openai',
        cloudModelName: 'gpt-4o',
      );
      expect(selector.resolve(localRuntime, cloudRuntime), same(cloudRuntime));
    });

    test('adaptive 云端支持规划时用云端', () {
      const selector = DefaultModelSelector(mode: ModelSelectionMode.adaptive);
      expect(selector.resolve(localRuntime, cloudRuntime), same(cloudRuntime));
    });

    test('adaptive 云端不支持规划时回落本地', () {
      const selector = DefaultModelSelector(mode: ModelSelectionMode.adaptive);
      final stubCloud = _StubRuntime(isPlanningImplemented: false);
      expect(selector.resolve(localRuntime, stubCloud), same(localRuntime));
    });
  });

  group('DefaultModelSelector 序列化', () {
    test('toJson / fromJson 往返应保持字段', () {
      const selector = DefaultModelSelector(
        mode: ModelSelectionMode.specificCloud,
        cloudProviderId: 'anthropic',
        cloudModelName: 'claude-3-5-sonnet',
      );
      final restored = DefaultModelSelector.fromJson(selector.toJson());
      expect(restored.mode, ModelSelectionMode.specificCloud);
      expect(restored.cloudProviderId, 'anthropic');
      expect(restored.cloudModelName, 'claude-3-5-sonnet');
    });

    test('fromJson 非法值应回退默认 localOnly', () {
      final restored = DefaultModelSelector.fromJson({'mode': 'nope'});
      expect(restored.mode, ModelSelectionMode.localOnly);
      expect(restored.cloudProviderId, isNull);
    });

    test('copyWith 应保持未覆盖字段', () {
      const selector = DefaultModelSelector(
        mode: ModelSelectionMode.specificCloud,
        cloudProviderId: 'openai',
        cloudModelName: 'gpt-4o',
      );
      final updated = selector.copyWith(mode: ModelSelectionMode.adaptive);
      expect(updated.mode, ModelSelectionMode.adaptive);
      expect(updated.cloudProviderId, 'openai');
      expect(updated.cloudModelName, 'gpt-4o');
    });
  });
}

/// 测试桩 Runtime。
class _StubRuntime implements LlmRuntime {
  @override
  final bool isPlanningImplemented;

  _StubRuntime({required this.isPlanningImplemented});

  @override
  bool get supportsPlanning => isPlanningImplemented;

  @override
  bool get supportsStructuredOutput => true;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    return Stream.fromIterable(const ['stub']);
  }

  @override
  void cancel() {}
}
