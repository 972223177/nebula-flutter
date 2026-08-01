import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

import 'test_helpers.dart';

/// CLOUD-08 capability gate 单测（Phase 8）：
/// `supportsStructuredOutput == false`（Custom 弱模型忽略 response_format）时，
/// AgentHub 即便见 `isPlanningImplemented == true` 也强制回落 IntentMap，
/// 不调 [LlmPlannerStrategy]（其用 `outputSchema` 结构化规划，对脏输出会静默
/// 返回空计划）。
void main() {
  group('AgentHub CLOUD-08 结构化输出能力门禁', () {
    test('强模型+已规划+不支持结构化 → 未知意图回落 IntentMap 不调 LlmPlanner',
        () async {
      final registry = InMemorySkillRegistry();
      final hub = AgentHub(
        registry: registry,
        runtime: const _StrongNoStructuredRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
      );

      // 若误选 LlmPlanner，generate 会被调用并抛 UnsupportedError（见
      // _StrongNoStructuredRuntime）；回落 IntentMap 则不调 generate。
      final events = <AgentEvent>[];
      await for (final e in hub.run(
        const AgentInput(intent: 'unknown_intent'),
      )) {
        events.add(e);
      }
      expect(events.first, isA<ThinkingEvent>());
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentEmpty>());
    });

    test('强模型+已规划+不支持结构化 → 已知意图仍走 IntentMap 执行 Skill', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const _StrongNoStructuredRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(
        const AgentInput(intent: 'polish', params: {'t': '1'}),
      )) {
        events.add(e);
      }
      // IntentMap 命中 polish → 执行该 Skill（无 LlmPlanner generate 调用）。
      expect(events.whereType<DoneEvent>().single.result, isA<AgentSuccess>());
    });
  });
}

/// 强模型且已规划实现，但**不支持结构化输出**（模拟 Custom 弱模型忽略
/// response_format）。generate 抛错以验证「绝不被 LlmPlanner 误调」。
class _StrongNoStructuredRuntime implements LlmRuntime {
  const _StrongNoStructuredRuntime();

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    throw UnsupportedError('LlmPlanner 不应被选中（不支持结构化输出）');
  }

  @override
  void cancel() {}

  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;

  @override
  bool get supportsStructuredOutput => false;
}
