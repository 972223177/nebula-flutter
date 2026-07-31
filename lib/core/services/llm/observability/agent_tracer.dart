/// Agent 执行轨迹追踪：[AgentTracer] 扩展（流 + 重置）与便捷包装 [SkillTracer]。
///
/// [AgentTracer] 已在 [skill_context_deps.dart] 定义最小向前接口（[AgentTracer.trace]），
/// 本文件在其实础上新增 [StreamingTracer]（可订阅流 + 重置）子接口，并提供
/// [SkillTracer] 把一次 Skill 调用合并为单条 [SkillTraceEvent]。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

/// 可订阅 + 可重置的 tracer 扩展接口。
///
/// [InMemoryTracer] / [FileTracer] 实现此接口，既满足 [AgentTracer] 契约
/// （[AgentTracer.trace]）又额外提供 [stream] / [reset]。
abstract class StreamingTracer implements AgentTracer {
  /// 实时事件流（广播）。
  Stream<TraceEvent> get stream;

  /// 清空缓冲（流保持开启，已发出事件不撤回）。
  void reset();
}

/// Skill 调用跨度（累积式）：[SkillTracer.start] → [SkillTraceSpan.complete]/[SkillTraceSpan.fail]。
///
/// 一次 Skill 调用合并为单条 [SkillTraceEvent]，[elapsedMs] 由内部时间戳计算，
/// 避免调用方手动持有 [Stopwatch]。
final class SkillTraceSpan {
  final AgentTracer _tracer;
  final String _skillName;
  final String _version;
  final Map<String, dynamic>? _input;
  final DateTime _startedAt;

  SkillTraceSpan._(this._tracer, this._skillName, this._version, this._input)
    : _startedAt = DateTime.now();

  /// 成功完成：附带输出，emit 一条 [SkillTraceEvent]。
  void complete(Map<String, dynamic>? output) =>
      _emit(output: output, error: null);

  /// 失败：附带异常，emit 一条带 error 的 [SkillTraceEvent]。
  void fail(Object error) => _emit(output: null, error: error);

  void _emit({required Map<String, dynamic>? output, required Object? error}) {
    final event = SkillTraceEvent(
      timestamp: _startedAt,
      skillName: _skillName,
      version: _version,
      input: _input,
      output: output,
      elapsedMs: DateTime.now().difference(_startedAt).inMilliseconds,
      // 统一存为人类可读字符串：保证内存实例与文件 JSON 还原路径运行时类型一致
      // （均为 String），避免下游 `error as Exception` 在文件还原路径抛 CastError。
      error: error?.toString(),
    );
    // 经 AgentTracer 最小契约透传：用 `__traceEvent` 键承载已构造的事件 JSON，
    // 各 StreamingTracer 实现据此还原为强类型 TraceEvent（见 in_memory_tracer /
    // file_tracer 的 trace 实现）。
    _tracer.trace(
      'skill.$_skillName',
      data: <String, dynamic>{'__traceEvent': event.toJson()},
    );
  }
}

/// [SkillTracer]：把 [AgentTracer] 包装成「一次 Skill 调用 = 一条事件」的便捷 API。
///
/// 不替换 [SkillContext.tracer] 的 [AgentTracer] 类型；仅提供 [start] 累积式
/// 跨度，自动附带 skill / version / elapsedMs。
final class SkillTracer {
  final AgentTracer _tracer;

  SkillTracer(this._tracer);

  /// 开始一次 Skill 调用跨度。
  ///
  /// [name] 为 Skill 名；[version] 取 [Skill.version]；[input] 为输入摘要（可选）。
  SkillTraceSpan start(
    String name, {
    String version = '1.0.0',
    Map<String, dynamic>? input,
  }) => SkillTraceSpan._(_tracer, name, version, input);
}
