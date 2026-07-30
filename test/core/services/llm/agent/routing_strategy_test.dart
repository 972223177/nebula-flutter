import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';

import 'test_helpers.dart';

void main() {
  group('IntentMapStrategy', () {
    test('route 已知意图 应 返回含对应 Skill 的候选且优先级 1.0', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final strategy = IntentMapStrategy();
      final ctx = fakeContext(llm: const FakeWeakRuntime(), skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'polish', params: {'text': 'hi'}),
        ctx,
      );

      expect(plan, hasLength(1));
      expect(plan.first.skill.name, 'PolishSkill');
      expect(plan.first.priority, 1.0);
      expect(plan.first.args, {'text': 'hi'});
    });

    test('route 未知意图 应 返回空列表', () async {
      final registry = InMemorySkillRegistry();
      final strategy = IntentMapStrategy();
      final ctx = fakeContext(llm: const FakeWeakRuntime(), skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'unknown_intent'),
        ctx,
      );
      expect(plan, isEmpty);
    });

    test('route 意图已知但 Skill 未注册 应 返回空列表', () async {
      final registry = InMemorySkillRegistry();
      final strategy = IntentMapStrategy();
      final ctx = fakeContext(llm: const FakeWeakRuntime(), skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'polish'),
        ctx,
      );
      expect(plan, isEmpty);
    });
  });

  group('LlmPlannerStrategy', () {
    test('route 合法扁平 plan 应 解析出顺序 SkillCandidate', () async {
      final registry = InMemorySkillRegistry();
      final a = FakeSkill('PolishSkill');
      final b = FakeSkill('ReplySkill');
      registry.register(a);
      registry.register(b);
      final runtime = FakeStrongRuntime(
        '{"thought":"do two steps","skill1":"PolishSkill",'
        '"input1":"{\\"text\\":\\"hi\\"}","skill2":"ReplySkill",'
        '"input2":"{\\"ctx\\":\\"x\\"}"}',
      );
      final strategy = LlmPlannerStrategy();
      final ctx = fakeContext(llm: runtime, skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'compose', userMessage: 'write'),
        ctx,
      );

      expect(plan, hasLength(2));
      expect(plan[0].skill.name, 'PolishSkill');
      expect(plan[0].args, {'text': 'hi'});
      expect(plan[1].skill.name, 'ReplySkill');
      expect(plan[1].args, {'ctx': 'x'});
      // 优先级随步序递减。
      expect(plan[0].priority, greaterThan(plan[1].priority));
    });

    test('route 未知 skill 名 应 被忽略返回有效子集', () async {
      final registry = InMemorySkillRegistry();
      final a = FakeSkill('PolishSkill');
      registry.register(a);
      final runtime = FakeStrongRuntime(
        '{"skill1":"PolishSkill","input1":"{}","skill2":"GhostSkill",'
        '"input2":"{}"}',
      );
      final strategy = LlmPlannerStrategy();
      final ctx = fakeContext(llm: runtime, skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'compose'),
        ctx,
      );
      expect(plan, hasLength(1));
      expect(plan.first.skill.name, 'PolishSkill');
    });

    test('route 非法 JSON 应 返回空列表', () async {
      final registry = InMemorySkillRegistry();
      registry.register(FakeSkill('PolishSkill'));
      final runtime = FakeStrongRuntime('not json at all');
      final strategy = LlmPlannerStrategy();
      final ctx = fakeContext(llm: runtime, skills: registry);

      final plan = await strategy.route(
        const AgentInput(intent: 'compose'),
        ctx,
      );
      expect(plan, isEmpty);
    });
  });

  group('AdaptiveRoutingStrategy', () {
    test('route 弱模型 runtime 应 回落 IntentMap', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final weak = const FakeWeakRuntime();
      final intentMap = IntentMapStrategy();
      final planner = LlmPlannerStrategy();
      final adaptive = AdaptiveRoutingStrategy(intentMap, planner);
      final ctx = fakeContext(llm: weak, skills: registry);

      // 弱模型未实现规划 → 必须走 IntentMap（fast 命中）。
      final plan = await adaptive.route(
        const AgentInput(intent: 'polish', params: {'text': 'x'}),
        ctx,
      );
      expect(plan, hasLength(1));
      expect(plan.first.skill.name, 'PolishSkill');
    });

    test('route 强模型 runtime 应 走 LlmPlanner', () async {
      final registry = InMemorySkillRegistry();
      final a = FakeSkill('PolishSkill');
      registry.register(a);
      final strong = FakeStrongRuntime(
        '{"skill1":"PolishSkill","input1":"{}"}',
      );
      final intentMap = IntentMapStrategy();
      final planner = LlmPlannerStrategy();
      final adaptive = AdaptiveRoutingStrategy(intentMap, planner);
      final ctx = fakeContext(llm: strong, skills: registry);

      final plan = await adaptive.route(
        const AgentInput(intent: 'compose'),
        ctx,
      );
      expect(plan, hasLength(1));
      expect(plan.first.skill.name, 'PolishSkill');
    });

    test('route 强模型未知意图 应 回落 LlmPlanner 仍返回空', () async {
      final registry = InMemorySkillRegistry();
      final strong = FakeStrongRuntime('{"thought":"none"}');
      final adaptive = AdaptiveRoutingStrategy(
        IntentMapStrategy(),
        LlmPlannerStrategy(),
      );
      final ctx = fakeContext(llm: strong, skills: registry);

      final plan = await adaptive.route(
        const AgentInput(intent: 'unknown_intent'),
        ctx,
      );
      expect(plan, isEmpty);
    });
  });
}
