import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';

import 'test_helpers.dart';

void main() {
  group('AgentHub 策略选择', () {
    test('run 弱模型 runtime 应 走 IntentMap 并产出完整事件流', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(
        const AgentInput(intent: 'polish', params: {'text': 'hi'}),
      )) {
        events.add(e);
      }

      expect(events.first, isA<ThinkingEvent>());
      final start =
          events.whereType<SkillStartEvent>().single;
      expect(start.skill, 'PolishSkill');
      expect(events.whereType<SkillResultEvent>().single.skill, 'PolishSkill');
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentSuccess>());
      // polish Skill 实际被执行一次。
      expect(polish.executeCount, 1);
    });

    test('run 强模型 runtime 应 走 Adaptive(含 LlmPlanner)', () async {
      final registry = InMemorySkillRegistry();
      final a = FakeSkill('PolishSkill');
      registry.register(a);
      final hub = AgentHub(
        registry: registry,
        runtime: FakeStrongRuntime('{"skill1":"PolishSkill","input1":"{}"}'),
        resources: const FakeResourceManager(),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(const AgentInput(intent: 'compose'))) {
        events.add(e);
      }
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentSuccess>());
      expect(a.executeCount, 1);
    });

    test('C1 Fake(占位态) run 未知意图 应 回落 IntentMap 且不抛 UnsupportedError',
        () async {
      final registry = InMemorySkillRegistry();
      registry.register(FakeSkill('PolishSkill'));
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeCloudRuntimePlaceholder(),
        resources: const FakeResourceManager(),
      );

      // 占位态：supportsPlanning=true 但 isPlanningImplemented=false → 回落 IntentMap
      // → 未知意图 → 空计划 DoneEvent(AgentEmpty)，绝不调 generate（不抛 UnsupportedError）。
      final events = <AgentEvent>[];
      Object? thrown;
      await for (final e in hub.run(const AgentInput(intent: 'unknown_intent'))) {
        events.add(e);
      }
      // 若上面的循环未抛，thrown 保持 null。
      expect(thrown, isNull);

      expect(events.first, isA<ThinkingEvent>());
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentEmpty>());
      // 验证确实没误选 LlmPlanner（没调 generate 抛错即证明）。
    });

    test('C1 Fake(占位态) 已知意图 应 走 IntentMap 执行对应 Skill', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeCloudRuntimePlaceholder(),
        resources: const FakeResourceManager(),
      );

      final events = <AgentEvent>[];
      await for (final e
          in hub.run(const AgentInput(intent: 'polish', params: {'t': '1'}))) {
        events.add(e);
      }
      expect(events.whereType<SkillResultEvent>().single.skill, 'PolishSkill');
      expect(polish.executeCount, 1);
    });
  });

  group('AgentHub 取消', () {
    test('run 已取消令牌 应 在首个 Skill 前抛 StateError 且流以错误结束', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
      );

      final events = <AgentEvent>[];
      Object? error;
      try {
        await for (final e in hub.run(
          const AgentInput(intent: 'polish', params: {'t': '1'}),
          cancel: FakeCancelToken(),
        )) {
          events.add(e);
        }
      } on StateError catch (e) {
        error = e;
      }

      // 取消令牌在首个 Skill 前 throwIfCanceled 抛 StateError；异常传播不吞。
      expect(error, isA<StateError>());
      // 因取消在 SkillStart 之前（DefaultAgent 先 route，Executor 内首个 throwIfCanceled），
      // 已发出的 ThinkingEvent 存在，但 Skill 未执行。
      expect(events.whereType<ThinkingEvent>(), hasLength(1));
      expect(polish.executeCount, 0);
    });
  });
}
