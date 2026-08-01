import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime_factory.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 弱模型 Fake：规划未实现（isPlanningImplemented=false）。
class _WeakFakeRuntime implements LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();

  @override
  void cancel() {}

  @override
  bool get supportsPlanning => false;

  @override
  bool get isPlanningImplemented => false;
  @override
  bool get supportsStructuredOutput => true;
}

/// 强模型 Fake：规划已真实实现（isPlanningImplemented=true，正向对照）。
class _StrongFakeRuntime implements LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();

  @override
  void cancel() {}

  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;
  @override
  bool get supportsStructuredOutput => true;
}

void main() {
  group('LlmRuntimeFactory.select / resolve 选择', () {
    late LlmRuntimeFactory factory;

    setUp(() => factory = LlmRuntimeFactory());

    test('select(useCloud: false) 返回 LlamadartRuntime 实例', () {
      final rt = factory.select(useCloud: false);
      expect(rt, isA<LlamadartRuntime>());
    });

    test('select(useCloud: true) 返回 CloudRuntime 占位实例', () {
      final rt = factory.select(useCloud: true);
      expect(rt, isA<CloudRuntime>());
    });

    test('resolve(local) 返回 LlamadartRuntime', () {
      expect(factory.resolve(RuntimePreference.local), isA<LlamadartRuntime>());
    });

    test('resolve(cloud) 返回 CloudRuntime', () {
      expect(factory.resolve(RuntimePreference.cloud), isA<CloudRuntime>());
    });
  });

  group('LlmRuntimeFactory.resolveStrategy C1 回落三态', () {
    test('弱模型 Fake (isPlanningImplemented=false) → IntentMapStrategy', () {
      final factory = LlmRuntimeFactory();
      final strategy = factory.resolveStrategy(_WeakFakeRuntime());
      expect(strategy, isA<IntentMapStrategy>());
      expect(strategy.name, 'IntentMap');
    });

    test('CloudRuntime 占位 (supportsPlanning=true && isPlanningImplemented=false) → IntentMapStrategy',
        () {
      // C1 核心断言：占位强模型意图支持规划，但未实现规划，不得误路由 Adaptive。
      final factory = LlmRuntimeFactory();
      final strategy = factory.resolveStrategy(CloudRuntime());
      expect(strategy, isA<IntentMapStrategy>());
      expect(strategy.name, 'IntentMap');
    });

    test('强模型 Fake (isPlanningImplemented=true) → AdaptiveRoutingStrategy', () {
      // 正向对照：规划真实实现后自动升级 Adaptive，无需改 AgentHub 判定代码。
      final factory = LlmRuntimeFactory();
      final strategy = factory.resolveStrategy(_StrongFakeRuntime());
      expect(strategy, isA<AdaptiveRoutingStrategy>());
      expect(strategy.name, 'Adaptive');
    });
  });

  group('CloudRuntime.generate 骨架占位意图', () {
    test('CloudRuntime.generate() 抛 UnsupportedError', () {
      final factory = LlmRuntimeFactory();
      final cloud = factory.cloud;
      expect(
        () => cloud.generate(messages: const []),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
