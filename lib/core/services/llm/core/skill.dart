/// Skill 抽象（SKILL-01 / SKILL-02 / SKILL-03）。
///
/// Agent 可调用的最小能力单元：一个具名、有版本、有风险/成本元数据、有
/// 输入/输出 Schema 的「函数」。Agent 通过 [SkillContext.callSkill] 间接触发
/// 子 Skill，避免直接依赖 [SkillRegistry]（解耦调用方与注册表，符合 §11 分层）。
///
/// 本文件为纯 Dart，**不 import package:flutter**，保证可在无 Flutter 依赖的
/// 测试文件用 [FakeSkill] 独立 mock（SKILL-01 验收）。所有 UI/框架相关类型
/// 一律经 [skill_context_deps.dart] 的最小向前接口声明，不在此引入重依赖。
library;

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';

/// Skill 风险等级（影响 Agent 是否需用户确认 / 是否走护栏）。
enum SkillRiskLevel {
  /// 低风险：纯本地、只读、无副作用（如润色草稿）。
  low,

  /// 中风险：可能触发网络/写操作，但范围有限。
  medium,

  /// 高风险：有不可逆副作用（如发送消息、删除数据）。
  high,
}

/// 成本等级（粗粒度，供 Agent 调度/护栏参考）。
enum SkillCostLevel {
  /// 极轻量（本地毫秒级）。
  trivial,

  /// 轻量（本地推理级）。
  light,

  /// 中等（含一次端侧模型生成）。
  moderate,

  /// 昂贵（多步推理/多次模型调用/网络往返）。
  heavy,
}

/// Skill 成本估算（token + 耗时 + 等级）。
///
/// 由 Skill 作者据自身经验给出静态估值，供 Agent 调度器做预算/护栏判断，
/// 非精确计量。
class SkillCostEstimate {
  /// 预估消耗 token 数（含输入+输出，0 表示无模型调用）。
  final int tokens;

  /// 预估耗时（毫秒，0 表示可忽略）。
  final Duration duration;

  /// 成本等级。
  final SkillCostLevel level;

  const SkillCostEstimate({
    this.tokens = 0,
    this.duration = Duration.zero,
    this.level = SkillCostLevel.trivial,
  });

  /// 零成本常量（无模型调用、无副作用的纯计算 Skill）。
  static const SkillCostEstimate zero = SkillCostEstimate();
}

/// Skill 执行结果（sealed：成功 / 失败两态，强制调用方处理失败）。
sealed class SkillResult {
  const SkillResult();

  /// 是否成功（[SkillSuccess] 为 true，[SkillFailure] 为 false）。
  bool get isSuccess => this is SkillSuccess;

  /// 成功时的结构化输出值（失败抛 [StateError]）。
  Map<String, dynamic> get value {
    final self = this;
    if (self is SkillSuccess) return self.value;
    throw StateError('SkillFailure 无 value');
  }

  /// 失败时的错误描述（成功为 null）。
  String? get error {
    final self = this;
    if (self is SkillFailure) return self.error;
    return null;
  }
}

/// Skill 成功结果：携带结构化输出 [value]。
final class SkillSuccess extends SkillResult {
  @override
  final Map<String, dynamic> value;

  const SkillSuccess(this.value);
}

/// Skill 失败结果：[error] 人类可读错误，[cause] 可选底层异常。
final class SkillFailure extends SkillResult {
  @override
  final String error;

  /// 底层异常（可为 null，纯业务失败无 cause）。
  final Object? cause;

  const SkillFailure(this.error, [this.cause]);
}

/// Skill 流式执行事件（sealed：token chunk / 完成两态）。
///
/// 流式 Skill 通过 [Skill.executeStream] 产出 [SkillEvent] 流：
/// 0 或多个 [SkillTokenEvent]（逐 token 输出） -> 末尾 1 个 [SkillDoneEvent]（最终结果）。
/// 非流式 Skill 不直接使用此类型（[executeStream] 默认实现仅 yield 一个 [SkillDoneEvent]）。
sealed class SkillEvent {
  const SkillEvent();
}

/// 流式 token 事件：携带一段文本 chunk（可拼接为完整输出）。
final class SkillTokenEvent extends SkillEvent {
  /// 本次产出的文本片段。
  final String chunk;

  const SkillTokenEvent(this.chunk);
}

/// 流式完成事件：携带最终 [SkillResult]（成功或失败）。
final class SkillDoneEvent extends SkillEvent {
  /// Skill 执行最终结果。
  final SkillResult result;

  const SkillDoneEvent(this.result);
}

/// Skill 输入便捷读取器。
///
/// 由 [Skill.execute] 接收，提供类型安全的取参助手。实现只做读取，
/// 不做校验——校验由 [SchemaParser] 在生成阶段完成（本接口保持轻量）。
class SkillInput {
  final Map<String, dynamic> _raw;

  const SkillInput(this._raw);

  /// 取必填字符串；缺失或类型不符抛 [ArgumentError]。
  String getString(String key) {
    final v = _raw[key];
    if (v is String) return v;
    throw ArgumentError('SkillInput.$key 缺失或非字符串: $v');
  }

  /// 取可选字符串；缺失或类型不符返回 null。
  String? getStringOrNull(String key) {
    final v = _raw[key];
    if (v == null) return null;
    return v is String ? v : null;
  }

  /// 取任意类型原始值（复杂结构透传）。
  T? getOrNull<T>(String key) => _raw[key] as T?;

  /// 底层原始入参 Map（只读透传，供需完整入参的 Skill（如动态外部服务
  /// [NebulaService]）原样转发给后端 callService）。
  Map<String, dynamic> get raw => _raw;
}

/// 当前 Skill 执行上下文（SKILL-02）。
///
/// 提供 Skill 运行期所需的全部协作依赖，且全部为最小向前接口（见
/// [skill_context_deps.dart]），避免核心层反向依赖 feature/UI 层。
class SkillContext {
  /// 本地 LLM 运行时（结构化生成）。
  final LlmRuntime llm;

  /// 工具运行时（Phase 2/5 实现，当前为最小向前接口）。
  final ToolRuntime tools;

  /// 本地模型资源（槽位互斥/闲置超时由 [LocalLlmResourceManager] 管理）。
  final LocalLlmResourceManager resources;

  /// Skill 注册表（用于 [callSkill] 委托）。
  final SkillRegistry skills;

  /// 执行轨迹追踪（Phase 5 实现，当前为最小向前接口）。
  final AgentTracer tracer;

  /// 取消令牌（Phase 2/3 实现，当前为最小向前接口）。
  final CancellationToken cancel;

  /// 当前 chat 槽模型（Phase 1b）。供含 LLM 的 Skill 调
  /// [LocalLlmResourceManager.ensureChatLoaded] 时复用 Notifier 已加载/将要
  /// 加载的同一模型，保证幂等复用、不重复卸载。为 null 表示未配置 chat 模型
  /// （Skill 应据此降级或返回 [SkillFailure]）。
  final ModelInfo? chatModel;

  const SkillContext({
    required this.llm,
    required this.tools,
    required this.resources,
    required this.skills,
    required this.tracer,
    required this.cancel,
    this.chatModel,
  });

  /// 委托注册表调用子 Skill（强类型返回，调用方自定 [T]）。
  Future<T> callSkill<T>(String name, Map<String, dynamic> input) =>
      skills.call<T>(name, input);

  /// 推理前确保就绪（Phase A 统一就绪抽象，业务层无感）。
  ///
  /// **本地推理**（[LlmRuntime.isLocal] 为 true）：经 [LocalLlmResourceManager]
  /// 加载当前 [chatModel]（槽位互斥 + 幂等复用 + 闲置卸载）；未配置 chat 模型抛
  /// [StateError]，加载失败（OOM / 模型文件缺失）抛 [OomException] /
  /// [ModelLoadException]，由调用方兜底转 [SkillFailure]。
  ///
  /// **云端推理**（[LlmRuntime.isLocal] 为 false，如 [CustomRuntime] /
  /// [AnthropicRuntime]）：noop——走网络请求，不需要本地 chat 模型，不加载。
  ///
  /// 业务 Skill 只需 `await ctx.ensureReady()` 后直接 `ctx.llm.generate(...)`，
  /// **无需判断 isLocal / 触碰 chatModel / LocalLlmResourceManager**——本地与云端
  /// 差异完全收敛在本方法内（消除「切换云端仍加载本地 GGUF」的泄漏）。
  Future<void> ensureReady() async {
    if (!llm.isLocal) return; // 云端：noop（走网络，无需本地模型）
    final model = chatModel;
    if (model == null) throw StateError('未配置聊天模型');
    // 幂等：LocalLlmResourceManager 内部保证同槽+同模型不重复 load。
    await resources.ensureChatLoaded(model);
  }
}

/// Skill 抽象接口。
///
/// 所有 Agent 可调用能力实现此接口。默认元数据（[involvesLLM] /
/// [riskLevel] / [costEstimate] / [inputSchema] / [outputSchema] /
/// [dependencies]）给出零/低默认值，子类按需覆盖。
abstract class Skill {
  /// Skill 唯一名（如 `'polish'` / `'semantic_search'`）。
  String get name;

  /// Skill 唯一标识（默认等于 [name]；子类可覆盖为更稳定的 id，
  /// 如 [PolishSkill.id] = `'polish'`）。供审批/缓存键使用。
  String get id => name;

  /// 版本（语义化，如 `'1.0.0'`）。
  String get version;

  /// 一句话能力描述（供 Agent 选择/展示）。
  String get description;

  /// 是否触发本地模型推理（默认 false：纯计算 Skill）。
  bool get involvesLLM => false;

  /// 风险等级（默认 [SkillRiskLevel.low]）。
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;

  /// 成本估算（默认 [SkillCostEstimate.zero]）。
  SkillCostEstimate get costEstimate => SkillCostEstimate.zero;

  /// 输入 Schema（结构契约，供 Agent 填参）。
  SchemaSchema get inputSchema;

  /// 输出 Schema（结构契约，供 Agent 解析）。
  SchemaSchema get outputSchema;

  /// 依赖的子 Skill 名列表（默认空）。
  List<String> get dependencies => const [];

  /// 是否需要人工审批（UI 拦截）。默认按风险等级与是否调用 LLM 判定：
  /// [SkillRiskLevel.low] 且 [involvesLLM] == false 的纯计算 Skill 免审；
  /// 中/高风险或触发 LLM 推理的 Skill 需经 [ApprovalManager] 决策。
  bool get requiresApproval => riskLevel != SkillRiskLevel.low || involvesLLM;

  /// 是否流式输出（默认 false：走 [execute] 同步路径）。
  ///
  /// 子类覆盖为 `true` 时，[Executor] 会调 [executeStream] 逐 token 转发。
  /// 非流式 Skill 无需覆盖此 getter 或 [executeStream]。
  bool get isStreaming => false;

  /// 流式执行 Skill：产出 [SkillEvent] 流（token chunks -> 最终结果）。
  ///
  /// 默认实现：调 [execute] 获取结果后 yield 单个 [SkillDoneEvent]。
  /// 流式子类覆盖此方法，逐个 yield [SkillTokenEvent]，末尾 yield [SkillDoneEvent]。
  Stream<SkillEvent> executeStream(SkillInput input, SkillContext ctx) async* {
    final result = await execute(input, ctx);
    yield SkillDoneEvent(result);
  }

  /// 执行 Skill。
  Future<SkillResult> execute(SkillInput input, SkillContext ctx);
}
