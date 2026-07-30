import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 纯 Dart FakeSkill（不依赖任何 Flutter 类型，验证 SKILL-01 无 flutter 依赖）。
class FakeSkill extends Skill {
  @override
  String get name => 'fake';

  @override
  String get version => '1.0.0';

  @override
  String get description => '用于测试的最小 Skill';

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'q': SchemaField(SchemaEnum(['x'])),
    },
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'r': SchemaField(SchemaEnum(['y'])),
    },
  );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final q = input.getStringOrNull('q');
    if (q == null) {
      return const SkillFailure('缺少 q');
    }
    return SkillSuccess({'r': 'y', 'echo': q});
  }
}

/// [LlmRuntime] 空实现（测试不触发真实生成）。
final class _NoopRuntime extends LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) => const Stream<String>.empty();
  @override
  void cancel() {}
  @override
  bool get supportsPlanning => false;
}

/// [LocalLlmResourceManager] 空实现（noSuchMethod 兜底）。
final class _NoopResources implements LocalLlmResourceManager {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// [Skill] 默认元数据契约断言用的极简子类（仅实现抽象 getter，其余走默认）。
class _MinimalSkill extends Skill {
  @override
  String get name => 'minimal';
  @override
  String get version => '1.0.0';
  @override
  String get description => 'minimal skill default assertions';
  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});
  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

/// 仅回显输入、供 G2 委托测试的子 Skill。
class _EchoSkill extends Skill {
  @override
  String get name => 'echo';
  @override
  String get version => '1.0.0';
  @override
  String get description => 'echo skill';
  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});
  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      SkillSuccess({'x': input.getStringOrNull('x') ?? 0, 'echoed': true});
}

void main() {
  test('FakeSkill 可在无 flutter import 下独立 mock 并运行', () async {
    final skill = FakeSkill();
    final ctx = SkillContext(
      llm: _NoopRuntime(),
      tools: _NoopTools(),
      resources: _NoopResources(),
      skills: _NoopRegistry(),
      tracer: _NoopTracer(),
      cancel: _NoopCancel(),
    );
    final ok = await skill.execute(const SkillInput({'q': 'hello'}), ctx);
    expect(ok.isSuccess, isTrue);
    expect((ok as SkillSuccess).value['echo'], 'hello');
  });

  test('SkillResult sealed：SkillSuccess.isSuccess 与 SkillFailure', () {
    const success = SkillSuccess({'a': 1});
    const failure = SkillFailure('boom');
    expect(success.isSuccess, isTrue);
    expect(failure.isSuccess, isFalse);
    expect(success.value['a'], 1);
    expect(failure.error, 'boom');
    expect(success.error, isNull);
  });

  test('SkillInput.getString 缺失抛 ArgumentError', () {
    final input = const SkillInput({});
    expect(() => input.getString('missing'), throwsArgumentError);
  });

  test('SkillCostEstimate.zero 默认零成本', () {
    const est = SkillCostEstimate.zero;
    expect(est.tokens, 0);
    expect(est.level, SkillCostLevel.trivial);
  });

  group('G1 Skill 抽象默认元数据契约（Phase 1a Nyquist 补测）', () {
    final skill = _MinimalSkill();
    test('involvesLLM 默认 false', () => expect(skill.involvesLLM, isFalse));
    test('riskLevel 默认 low', () => expect(skill.riskLevel, SkillRiskLevel.low));
    test(
      'costEstimate 默认 zero',
      () => expect(skill.costEstimate, SkillCostEstimate.zero),
    );
    test('id 默认等于 name', () => expect(skill.id, 'minimal'));
    test('dependencies 默认空', () => expect(skill.dependencies, isEmpty));
    test(
      'requiresApproval 默认 false（low 且非 LLM）',
      () => expect(skill.requiresApproval, isFalse),
    );
  });

  group('G2 SkillContext.callSkill 委托转发（Phase 1a Nyquist 补测）', () {
    test('ctx.callSkill<T> 转发至 skills.call<T>', () async {
      final registry = InMemorySkillRegistry()..register(_EchoSkill());
      final ctx = SkillContext(
        llm: _NoopRuntime(),
        tools: _NoopTools(),
        resources: _NoopResources(),
        skills: registry,
        tracer: _NoopTracer(),
        cancel: _NoopCancel(),
      );
      final Map<String, dynamic> result = await ctx
          .callSkill<Map<String, dynamic>>('echo', {'x': 'hello'});
      expect(result, {'x': 'hello', 'echoed': true});
    });
  });
}

final class _NoopTools implements ToolRuntime {
  @override
  List<String> listTools() => const [];
}

final class _NoopTracer implements AgentTracer {
  @override
  void trace(String event, {Map<String, dynamic>? data}) {}
}

final class _NoopCancel implements CancellationToken {
  @override
  bool get isCanceled => false;
  @override
  void throwIfCanceled() {}
}

/// 最简注册表桩（仅满足 SkillContext 构造，不真正注册）。
final class _NoopRegistry implements SkillRegistry {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
