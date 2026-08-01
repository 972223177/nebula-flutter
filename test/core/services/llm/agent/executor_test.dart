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
  @override
  bool get supportsStructuredOutput => true;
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

/// 流式 Skill：isStreaming=true，executeStream yield 两个 token + done；
/// execute 方法不应被调用（若被调则抛 UnimplementedError）。
class _StreamingSkill extends Skill {
  int executeStreamCount = 0;

  @override
  String get name => 'StreamingSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '流式 Skill 测试';

  @override
  bool get involvesLLM => true;

  @override
  bool get isStreaming => true;

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) {
    throw UnimplementedError('流式 Skill 不应走 execute 路径');
  }

  @override
  Stream<SkillEvent> executeStream(SkillInput input, SkillContext ctx) async* {
    executeStreamCount++;
    yield const SkillTokenEvent('hello');
    yield const SkillTokenEvent(' world');
    yield const SkillDoneEvent(SkillSuccess({'reply': 'hello world'}));
  }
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

  group('Executor 流式分支', () {
    test('流式 Skill 审批通过时应产出 SkillStartEvent -> TokenEvent* -> SkillResultEvent',
        () async {
      final skill = _StreamingSkill();
      final executor = Executor(approval: ApprovalManager(trustAll: true));
      final events = <AgentEvent>[];
      await for (final e in executor.execute(
        [SkillCandidate(skill, args: {'q': 'hi'})],
        _noopContext(),
        token: const CancellationToken.noop(),
        inputParams: const {},
      )) {
        events.add(e);
      }

      // executeStream 被调用一次
      expect(skill.executeStreamCount, 1, reason: '流式 Skill 应走 executeStream');

      // 事件序列：SkillStartEvent -> TokenEvent(hello) -> TokenEvent(world) -> SkillResultEvent
      expect(events.length, 4);
      expect(events[0], isA<SkillStartEvent>());
      expect(events[1], isA<TokenEvent>());
      expect((events[1] as TokenEvent).chunk, 'hello');
      expect(events[2], isA<TokenEvent>());
      expect((events[2] as TokenEvent).chunk, ' world');
      expect(events[3], isA<SkillResultEvent>());

      final result = (events[3] as SkillResultEvent).result;
      expect(result, isA<SkillSuccess>());
      expect((result as SkillSuccess).value['reply'], 'hello world');
    });

    test('流式 Skill 审批拒绝时应短路且不调 executeStream', () async {
      final skill = _StreamingSkill();
      final executor = Executor(approval: ApprovalManager());
      final events = <AgentEvent>[];
      await for (final e in executor.execute(
        [SkillCandidate(skill, args: {'q': 'hi'})],
        _noopContext(),
        token: const CancellationToken.noop(),
        inputParams: const {},
      )) {
        events.add(e);
      }

      // 审批拒绝 -> executeStream 不被调用
      expect(skill.executeStreamCount, 0,
          reason: '审批拒绝应短路，不调 executeStream');

      // 7.5c：SkillStartEvent 移到审批通过后；拒绝时不发 SkillStartEvent，
      // 仅发 SkillResultEvent(SkillFailure)。事件序列：SkillResultEvent。
      expect(events.length, 1);
      expect(events[0], isA<SkillResultEvent>());
      final result = (events[0] as SkillResultEvent).result;
      expect(result, isA<SkillFailure>());
      expect((result as SkillFailure).error, '用户拒绝');

      // 不应有 TokenEvent
      expect(events.whereType<TokenEvent>(), isEmpty,
          reason: '审批拒绝不应产出任何 TokenEvent');
    });

    test('非流式 Skill（isStreaming=false）应走 execute 路径不产出 TokenEvent', () async {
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

      // 非流式 Skill 走 execute（executeCount=1），不产出 TokenEvent
      expect(skill.executeCount, 1);
      expect(events.whereType<TokenEvent>(), isEmpty,
          reason: '非流式 Skill 不应产出 TokenEvent');

      // 事件序列：SkillStartEvent -> SkillResultEvent
      expect(events.length, 2);
      expect(events[0], isA<SkillStartEvent>());
      expect(events[1], isA<SkillResultEvent>());
      expect((events[1] as SkillResultEvent).result, isA<SkillSuccess>());
    });
  });
}
