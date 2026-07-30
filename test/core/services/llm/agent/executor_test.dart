/// Executor 审批短路测试（04-06 / APPROVAL-06）。
///
/// 将真实 [ApprovalManager]（自动批准 / 拒绝）接入 [Executor]，验证每步 Skill
/// 调用前的审批决策：批准则正常执行，拒绝则短路（不执行 LLM）并产出拒绝事件。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/executor.dart';
import 'package:nebula_flutter/core/services/llm/agent/skill_candidate.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';

/// 计数式 Skill：记录 [Skill.execute] 被调用次数（不触发真实 LLM）。
class _CountingSkill extends Skill {
  int executeCount = 0;

  @override
  String get name => 'CountSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '审批短路测试 Skill';

  @override
  bool get involvesLLM => true;

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    executeCount++;
    return const SkillSuccess({'ok': true});
  }
}

/// 最小空 [LlmRuntime]（测试不依赖真实生成）。
final class _NoopLlmRuntime implements LlmRuntime {
  const _NoopLlmRuntime();
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream<String>.empty();
  @override
  void cancel() {}
  @override
  bool get supportsPlanning => false;
  @override
  bool get isPlanningImplemented => false;
}

/// 最小空 [LocalLlmResourceManager]。
final class _NoopResourceManager implements LocalLlmResourceManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 构造最小 [SkillContext]（计数 Skill 不依赖其内容）。
SkillContext _noopContext() => SkillContext(
      llm: const _NoopLlmRuntime(),
      tools: const ToolRuntime.noop(),
      resources: _NoopResourceManager(),
      skills: _NoopRegistry(),
      tracer: const AgentTracer.noop(),
      cancel: const CancellationToken.noop(),
    );

/// 最小空 [SkillRegistry]。
final class _NoopRegistry implements SkillRegistry {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Executor 审批短路', () {
    test('自动批准（trustAll）时 Skill 正常执行并产出 Success', () async {
      final skill = _CountingSkill();
      final executor = Executor(approval: ApprovalManager(trustAll: true));
      final events = <AgentEvent>[];
      await for (final e in executor.execute(
        [SkillCandidate(skill, args: {'a': 1})],
        _noopContext(),
        token: const CancellationToken.noop(),
        inputParams: const {},
      )) {
        events.add(e);
      }
      expect(skill.executeCount, 1, reason: '批准后应执行一次 Skill');
      final results = events.whereType<SkillResultEvent>();
      expect(results.length, 1);
      expect(results.single.result, isA<SkillSuccess>());
      expect(events.whereType<SkillFailure>(), isEmpty);
    });

    test('拒绝（无 dialogHandler 涉 LLM）时 Skill 被短路且不执行', () async {
      final skill = _CountingSkill();
      final executor = Executor(approval: ApprovalManager());
      final events = <AgentEvent>[];
      await for (final e in executor.execute(
        [SkillCandidate(skill, args: {'a': 1})],
        _noopContext(),
        token: const CancellationToken.noop(),
        inputParams: const {},
      )) {
        events.add(e);
      }
      expect(skill.executeCount, 0, reason: '被拒绝应短路，不执行 Skill（不触发 LLM）');
      final results = events.whereType<SkillResultEvent>();
      expect(results.length, 1);
      expect(results.single.result, isA<SkillFailure>());
      expect((results.single.result as SkillFailure).error, '用户拒绝');
    });
  });
}
