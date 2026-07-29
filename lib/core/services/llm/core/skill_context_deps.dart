/// SkillContext 的最小向前接口（收口占位，避免核心层反向依赖 feature/UI）。
///
/// [Skill] 运行期需要 [ToolRuntime] / [AgentTracer] / [CancellationToken] 三类
/// 协作对象，但其在 Phase 2/3/5 才完整实现。此处用**空方法占位的最小抽象类**
/// 声明它们的形态，使 [skill.dart] 可编译、可被无 Flutter 依赖的测试 mock。
///
/// 收口计划（见 LLM_AGENT_REFACTOR.md §11）：
/// - [ToolRuntime] → Phase 2 / Phase 5 完整实现工具调度；
/// - [AgentTracer] → Phase 5 实现执行轨迹追踪；
/// - [CancellationToken] → Phase 2 / Phase 3 实现取消传播。
///
/// **不 import package:flutter**：这些接口是纯契约，UI 概念由具体实现方引入，
/// 核心层只依赖这里的抽象形态。
library;

/// 工具运行时（最小向前接口，Phase 2/5 收口）。
///
/// 当前仅声明形态，方法体为空占位；完整工具调度（注册/查找/调用外部工具）
/// 在对应 Phase 实现后替换。Skill 可通过 [SkillContext.tools] 获取此实例。
abstract class ToolRuntime {
  /// 列出已注册工具名（占位，实现前返回空）。
  List<String> listTools() => const [];

  /// 无副作用空实现（供调用方持有，Phase 2/5 实现前无行为）。
  const factory ToolRuntime.noop() = _NoopToolRuntime;
}

class _NoopToolRuntime implements ToolRuntime {
  const _NoopToolRuntime();
  @override
  List<String> listTools() => const [];
}

/// Agent 执行轨迹追踪（最小向前接口，Phase 5 收口）。
///
/// 用于记录 Skill 调用链、耗时、输入输出，辅助调试与可观测性。占位方法为空。
abstract class AgentTracer {
  /// 记录一次事件（占位，实现前无副作用）。
  void trace(String event, {Map<String, dynamic>? data}) {}

  /// 无副作用空实现。
  const factory AgentTracer.noop() = _NoopAgentTracer;
}

class _NoopAgentTracer implements AgentTracer {
  const _NoopAgentTracer();
  @override
  void trace(String event, {Map<String, dynamic>? data}) {}
}

/// 取消令牌（最小向前接口，Phase 2/3 收口）。
///
/// 用于跨 Skill 调用传播取消信号。占位实现 [isCanceled] 恒为 false，[throwIfCanceled]
/// 恒不抛。完整实现将接入 Riverpod CancelScope / 推理取消链路。
abstract class CancellationToken {
  /// 是否已请求取消（占位恒 false）。
  bool get isCanceled => false;

  /// 若已取消则抛异常（占位恒不抛）。
  void throwIfCanceled() {}

  /// 无副作用空实现。
  const factory CancellationToken.noop() = _NoopCancellationToken;
}

class _NoopCancellationToken implements CancellationToken {
  const _NoopCancellationToken();
  @override
  bool get isCanceled => false;
  @override
  void throwIfCanceled() {}
}
