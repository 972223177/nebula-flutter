/// Phase 2 agent 测试共享 Fake（手动，不用 mockito）。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 可计数的 Fake Skill（execute 记录调用次数，返回预设结果）。
class FakeSkill extends Skill {
  final String _name;
  final SkillResult _result;
  int executeCount = 0;

  FakeSkill(this._name, {SkillResult? result})
      : _result = result ?? const SkillSuccess({'ok': true});

  @override
  String get name => _name;

  @override
  String get version => '1.0.0';

  @override
  String get description => 'Fake skill $_name';

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) {
    executeCount++;
    return Future.value(_result);
  }
}

/// [LocalLlmResourceManager] 空占位（core 无 noop 工厂）。
final class FakeResourceManager implements LocalLlmResourceManager {
  const FakeResourceManager();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 构造最小 [SkillContext]（noop 协作对象）。
SkillContext fakeContext({
  required LlmRuntime llm,
  required SkillRegistry skills,
}) =>
    SkillContext(
      llm: llm,
      tools: const ToolRuntime.noop(),
      resources: const FakeResourceManager(),
      skills: skills,
      tracer: const AgentTracer.noop(),
      cancel: const CancellationToken.noop(),
    );

/// 弱模型 Fake Runtime（supportsPlanning=false）。
final class FakeWeakRuntime implements LlmRuntime {
  const FakeWeakRuntime();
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

/// 强模型且已规划实现 Fake Runtime（supportsPlanning && isPlanningImplemented）。
final class FakeStrongRuntime implements LlmRuntime {
  final String planJson;
  FakeStrongRuntime(this.planJson);

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    yield planJson;
  }

  @override
  void cancel() {}
  @override
  bool get supportsPlanning => true;
  @override
  bool get isPlanningImplemented => true;
  @override
  bool get supportsStructuredOutput => true;
}

/// CloudRuntime 占位态 Fake：supportsPlanning=true 但 isPlanningImplemented=false。
///
/// C1 防误路由断言对象：generate 即便被误调也返回合法 plan，但 AgentHub 不应选
/// LlmPlanner（应回落 IntentMap）。此处 generate 抛错以验证"绝不被调用"。
final class FakeCloudRuntimePlaceholder implements LlmRuntime {
  const FakeCloudRuntimePlaceholder();
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    // 不应被调用：若被误选 LlmPlanner 会触发此错。
    throw UnsupportedError('CloudRuntime 规划未实现');
  }

  @override
  void cancel() {}
  @override
  bool get supportsPlanning => true;
  @override
  bool get isPlanningImplemented => false;
  @override
  bool get supportsStructuredOutput => true;
}

/// 取消令牌 Fake：已取消态，throwIfCanceled 抛 StateError。
final class FakeCancelToken implements CancellationToken {
  @override
  bool get isCanceled => true;
  @override
  void throwIfCanceled() => throw StateError('canceled');
}
