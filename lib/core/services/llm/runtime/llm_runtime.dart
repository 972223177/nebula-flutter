/// LLM 运行时抽象（RUNTIME-01）。
///
/// 本地/云端推理的上层统一接口：接收对话消息 + 可选 [outputSchema]（结构化
/// 输出契约），返回增量文本流。[LlamadartRuntime] 为本地实现，将
/// [outputSchema] 经 [SchemaToGrammar.toGBNF] 转 GBNF 注入底层通道。弱模型
/// 暂不具规划能力，[supportsPlanning] 恒 false。
///
/// 本文件为纯 Dart，**不 import package:flutter**（[ChatMessage] 为轻量值对象）。
library;

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 一次推理的单条对话消息（本地轻量类型，不依赖 llamadart 的
/// [LlamaChatMessage]，避免核心层耦合推理通道具体类型）。
///
/// [role] 取 'system' / 'user' / 'assistant'；[content] 为文本。由
/// [LlamadartRuntime] 在生成时映射为 [LlamaChatMessage]。
class ChatMessage {
  /// 角色：'system' / 'user' / 'assistant'。
  final String role;

  /// 消息文本。
  final String content;

  const ChatMessage({required this.role, required this.content});

  @override
  String toString() => 'ChatMessage($role: $content)';
}

/// 按 runtime 区分单轮生成 token 上限（本地/云端分层）。
///
/// 云端推理模型（DeepSeek R1 系等）把思考链输出在 `reasoning_content`，思考
/// 过程常消耗数百 token；若 maxTokens 过小，`content` 会被截断为空 → 下游
/// 解析失败（空气泡 / 输出格式无法识别）。本地弱模型预算小、响应快，保持原值。
///
/// [local] 为本地上限（默认 256）；云端统一 1024。各调用方（ReAct / Skill /
/// SmartReply）按自身语义传入 [local] 基准，云端值全局统一。
int llmMaxTokens(LlmRuntime runtime, {int local = 256}) =>
    runtime.isLocal ? local : 1024;

/// 推理端点可用性（本地/云端统一语义）。
///
/// 取代各调用方自行 catch [OomException] / 读 [ModelManager.isReady] /
/// [downloadedIds] 的本地独有维度——云端无对应概念，绝不伪造。UI 只问
/// [LlmRuntime.checkStatus]，按 [LlmUnavailableReason] 维度引导。
sealed class LlmEndpointStatus {
  const LlmEndpointStatus();
  const factory LlmEndpointStatus.available() = _Available;
  const factory LlmEndpointStatus.unavailable(LlmUnavailableReason reason) =
      _Unavailable;

  /// 是否就绪可用。
  bool get isAvailable;

  /// 不可用原因；[isAvailable] 时为 null。
  LlmUnavailableReason? get reason;
}

final class _Available extends LlmEndpointStatus {
  const _Available();
  @override
  bool get isAvailable => true;
  @override
  LlmUnavailableReason? get reason => null;
}

final class _Unavailable extends LlmEndpointStatus {
  final LlmUnavailableReason _reason;
  const _Unavailable(this._reason);
  @override
  bool get isAvailable => false;
  @override
  LlmUnavailableReason? get reason => _reason;
}

/// 端点不可用原因（按「本地维度 / 云端维度」正交分类，互不冒充）。
///
/// 本地维度由 [LlamadartRuntime] 产出，云端维度由 [CustomRuntime] /
/// [AnthropicRuntime] / [_PlaceholderCloudRuntime] 产出，两边永不交叉伪造。
enum LlmUnavailableReason {
  // ── 本地维度（云端永不产出）──
  /// 未选默认 chat 模型。
  noModelSelected,

  /// 已选但未下载。
  notDownloaded,

  /// 加载期 OOM（[OomException] 收敛于此）。
  insufficientMemory,

  /// 引擎加载失败（非 OOM）。
  loadError,

  /// 模型扫描失败。
  scanFailed,

  // ── 云端维度（本地永不产出）──
  /// apiKey 为空 / 未配置。
  noApiKey,

  /// endpoint 为空 / 非法（非 HTTPS）。
  invalidEndpoint,

  /// 配额/余额耗尽（运行时 429 可回填）。
  quotaExceeded,

  /// 网络不可达（运行时异常可回填）。
  networkUnavailable,

  /// 用户选择了云端模式（`specificCloud`）但**未配置/无激活 Provider**
  /// （registry 无该 id，如从未配置或目标被删除）。与 [noApiKey]（已配 Provider
  /// 但 key 为空）区分：本原因是「没有任何可路由的云端 Provider」，应引导去
  /// 「设置 → AI 服务」配置，而非 [notImplemented] 的「能力未落地」占位。
  noProviderConfigured,

  /// 能力未实现（云端转发占位态，Phase 8/9/10 真实落地前）。与 [noApiKey] /
  /// [invalidEndpoint] 等「配置缺失」维度区分——占位态并非用户配置问题，而是
  /// 客户端该 runtime 尚未接线，[generate] 会抛 [UnsupportedError]。
  notImplemented,
}

/// LLM 运行时接口。
abstract class LlmRuntime {
  /// const 构造，允许 `const` 子类（如测试空占位 [LlmRuntime]）使用。
  const LlmRuntime();
  /// 流式生成：基于 [messages] 推理，返回增量文本块流。
  ///
  /// [outputSchema] 结构化输出契约（如 [SchemaObject]）；非空时实现应将其转
  /// 为受控解码约束（GBNF）注入底层通道，从源头保证输出可解析。[maxTokens] /
  /// [temp] / [penalty] 为采样参数。弱模型默认 [temp]=0.3（低温提升确定性）。
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  });

  /// 取消当前进行中的生成（停止底层订阅/关闭流）。
  void cancel();

  /// 设置下一次 [generate] 可用的原生工具定义（Phase 10 原生 fc）。
  ///
  /// 云端 runtime（[CustomRuntime]/[AnthropicRuntime]）覆写以把 [tools] 写入
  /// 请求体 `tools` 字段，使模型输出原生 `tool_calls[]`/`tool_use[]`；本地
  /// runtime（[LlamadartRuntime]）默认 no-op（忽略 tools，走 prompt+GBNF）。
  ///
  /// [tools] 为 provider 原生工具定义（`Map` 列表，如 OpenAI function 定义 /
  /// Anthropic tool 定义）；空列表表示无工具。**状态性**：ReAct 循环串行
  /// 调用（每轮 generate 前设置当前轮选中的工具），非重入场景安全
  /// （见 [LlamadartRuntime.generate] 非重入注释）。
  void setTools(List<Map<String, dynamic>> tools) {}

  /// 是否支持 Agent 规划能力（弱模型恒 false，云端强模型可 override）。
  bool get supportsPlanning => false;

  /// 规划能力是否**已真实实现**。
  ///
  /// C1 收敛判据（Phase 2/6 硬化）：仅 [supportsPlanning] 为 true 不代表规划已可用——
  /// 占位态（如 [CloudRuntime]）会令 [generate] 抛 [UnsupportedError]。默认 `false`：
  /// 任何 runtime 设 [supportsPlanning]=true 却未 override 此 getter 时，从类型层杜绝
  /// C1 误路由（回落 [IntentMapStrategy] 而非启用规划路径），而非依赖每个子类都记得
  /// override。真实实现后 override 为 true 即可令 [AgentHub] 自动升级
  /// [AdaptiveRoutingStrategy]（AgentHub 零改动）。
  bool get isPlanningImplemented => false;

  /// 是否保证结构化输出（capability gate，Phase 8 CLOUD-08）。
  ///
  /// 结构化规划依赖 [outputSchema] 被**从源头受控约束**（本地 GBNF / OpenAI
  /// Structured Outputs / Anthropic tools）——模型不会吐出带标签的脏 JSON。
  /// 对忽略 `response_format` 的第三方/Custom 弱模型，无法保证结构化，故默认
  /// `true`（接口契约假设可约束），无法保证的 runtime（如 [CustomRuntime] 的
  /// 弱模型）override 为 `false`。
  ///
  /// [AgentHub._selectStrategy] 据此在 `supportsStructuredOutput == false` 时
  /// 回落 [IntentMapStrategy]，避免走 [LlmPlannerStrategy]（其用
  /// `outputSchema: planSchema`）时 `SchemaParser.parse` 对脏输出静默返回空计划。
  bool get supportsStructuredOutput => true;

  /// 是否本地推理端点（默认 false = 云端）。用于 [SkillContext.resources] 兜底判定，
  /// 避免调用方用 `is CustomRuntime` 类型判断（新增云端 runtime 时易漏）。
  /// 本地 runtime（[LlamadartRuntime]）override 为 true。
  bool get isLocal => false;

  /// 统一就绪探测：本地→委托 ModelManager 判定；云端→key/endpoint 判定。纯探测不加载。
  ///
  /// 默认实现返回 available（适用于无需显式就绪判定的 runtime）；需精确维度的
  /// runtime（如 [CustomRuntime]/[AnthropicRuntime] 的 key/endpoint 校验、
  /// [LlamadartRuntime] 的本地就绪）override 之。
  Future<LlmEndpointStatus> checkStatus() async =>
      const LlmEndpointStatus.available();

  /// 按需确保就绪（决策 2 方案 Y：薄委托入口，业务层无感）。
  ///
  /// 本地端点（[LlamadartRuntime]）：委托 [LocalLlmResourceManager.ensureChatLoaded]
  /// 加载 [chatModel]（槽位互斥 + 幂等复用 + 闲置卸载）。[chatModel] 由调用方
  /// （[SkillContext.ensureReady]）透传——本地 runtime 为全局共享单例，**不能用
  /// 状态性 setChatModel**（跨 Skill/会话冲突），须以入参传递。
  /// 云端端点（[CustomRuntime]/[AnthropicRuntime]）：noop（走网络，无需本地模型）。
  ///
  /// 默认 noop（无显式就绪判定的 runtime / 占位）。覆写方须保证签名带
  /// `{ModelInfo? chatModel}` 命名参数（Dart 覆写签名兼容要求）。
  Future<void> ensureReady({ModelInfo? chatModel}) async {}

  /// 释放运行时持有的全部资源（对称于 [cancel]，但面向「端点切换 / Provider 销毁」）。
  ///
  /// 与 [cancel]（仅停止在途流）不同，本方法旨在**彻底交还资源**：
  /// - 本地端点（[LlamadartRuntime]）：委托 [LocalLlmResourceManager] 释放原生引擎
  ///   权重与 GPU/CPU 内存（引用计数归零才真正 dispose，兼容 AI 助手与智能回复
  ///   共享本地模型的场景，不会误杀对端）。
  /// - 云端端点（[CustomRuntime]/[AnthropicRuntime]）：取消在途请求 + 关闭 [Dio]
  ///   连接池，释放 HTTP keep-alive 套接字与待处理请求。
  /// - 占位端点（[CloudRuntime]）：noop（未持有真实资源）。
  ///
  /// 幂等：重复调用安全；已释放后调用快速 no-op（与 [cancel] 对称）。
  /// 异常安全：实现内部 try/catch 记录 warning，不向上抛，避免阻断端点切换。
  Future<void> releaseResources() async {}
}
