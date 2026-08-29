/// Skill 注册表接口（SKILL-03）。
///
/// 提供 Skill 的注册、查找、枚举与强类型调用。Agent 通过 [SkillContext.callSkill]
/// 间接使用本接口，不直接持有注册表实例（解耦调用方与注册实现）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';

/// Skill 注册表。
abstract class SkillRegistry {
  /// 注册一个 Skill（同名覆盖，后者优先）。
  void register(Skill skill);

  /// 注销指定名字的 Skill（不存在则 no-op）。
  ///
  /// 供动态注册源（如 [ManifestSkillRegistry]）在下线/禁用某 skill 时移除旧
  /// 条目，避免「注册表保留已下线 skill，Agent 仍可查到并执行」的漂移。
  void unregister(String name);

  /// 按名查找 Skill（未注册返回 null）。
  Skill? get(String name);

  /// 列出全部已注册 Skill。
  List<Skill> list();

  /// 强类型调用子 Skill：查找到 → [execute]（注入 [SkillContext]）→ 返回
  /// 强转型结果；未注册抛 [ArgumentError]。
  ///
  /// [T] 为期望结果类型（通常是 [SkillSuccess.value] 的 Map 或具体值对象）。
  Future<T> call<T>(String name, Map<String, dynamic> input);

  /// 全部 Skill 的元数据快照（name/version/description/riskLevel），供 Agent
  /// 能力发现/展示，避免暴露 [Skill] 实例本身。
  List<Map<String, dynamic>> describeAll();
}

/// 内存版 Skill 注册表（初版，单实例生命周期内有效）。
///
/// 用 [Map] 按名索引；[call] 经 [Skill.execute] 执行，强转返回结果值。
class InMemorySkillRegistry implements SkillRegistry {
  final Map<String, Skill> _skills = {};

  @override
  void register(Skill skill) {
    _skills[skill.name] = skill;
  }

  @override
  void unregister(String name) {
    _skills.remove(name);
  }

  @override
  Skill? get(String name) => _skills[name];

  @override
  List<Skill> list() => _skills.values.toList(growable: false);

  @override
  Future<T> call<T>(String name, Map<String, dynamic> input) async {
    final skill = _skills[name];
    if (skill == null) {
      throw ArgumentError('未注册的 Skill: $name');
    }
    final result = await skill.execute(SkillInput(input), _noopContext(skill));
    if (!result.isSuccess) {
      throw StateError('Skill $name 执行失败: ${result.error}');
    }
    return result.value as T;
  }

  @override
  List<Map<String, dynamic>> describeAll() => _skills.values
      .map((s) => {
            'name': s.name,
            'version': s.version,
            'description': s.description,
            'riskLevel': s.riskLevel.name,
          })
      .toList(growable: false);

  /// 构造一个最小 [SkillContext] 供 [call] 内部 [execute] 使用。
  ///
  /// 注册表单测不依赖真实 LLM/资源/工具，故注入空占位实现；真实 Agent 运行
  /// 时由调用方传入完整上下文（[SkillContext.callSkill] 委托回注册表，
  /// 此处不递归）。占位实现见 [skill_context_deps.dart]。
  SkillContext _noopContext(Skill skill) => SkillContext(
        llm: const _NoopLlmRuntime(),
        tools: _NoopToolRuntime(),
        resources: _NoopResourceManager(),
        skills: this,
        tracer: _NoopTracer(),
        cancel: _NoopCancellationToken(),
      );
}

/// [LlmRuntime] 空占位（注册表单测不需真实生成）。
final class _NoopLlmRuntime extends LlmRuntime {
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
  Future<void> ensureReady({ModelInfo? chatModel}) async {}
  @override
  bool get supportsPlanning => false;
  @override
  bool get isPlanningImplemented => false;
  @override
  bool get supportsStructuredOutput => false;
}

/// [ToolRuntime] 空占位。
final class _NoopToolRuntime implements ToolRuntime {
  @override
  List<String> listTools() => const [];
}

/// [LocalLlmResourceManager] 空占位：真实覆写全部公开方法为 no-op，避免
/// [noSuchMethod] 在将来被调用时抛 [NoSuchMethodError]（F-2-03 修复）。
final class _NoopResourceManager implements LocalLlmResourceManager {
  @override
  bool get isChatLoaded => false;

  @override
  bool get isEmbeddingLoaded => false;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {}

  @override
  Future<void> ensureEmbeddingLoaded(ModelInfo model) async {}

  @override
  void releaseEmbedding() {}

  @override
  Future<void> dispose() async {}
}

/// [AgentTracer] 空占位。
final class _NoopTracer implements AgentTracer {
  @override
  void trace(String event, {Map<String, dynamic>? data}) {}
}

/// [CancellationToken] 空占位。
final class _NoopCancellationToken implements CancellationToken {
  @override
  bool get isCanceled => false;
  @override
  void throwIfCanceled() {}
}
