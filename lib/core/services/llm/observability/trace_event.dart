/// 统一 trace 事件模型（Phase 5 / OBS-01）。
///
/// 所有 tracer 输出经单一 [TraceEvent] 流汇入，便于 DebugOverlay / 日志 /
/// 文件持久化统一消费。本文件为纯 Dart，**不 import package:flutter**，可在
/// 无 Flutter 依赖的测试 / CLI 中独立使用。
library;

/// 统一 trace 事件（sealed：穷尽类型由 [SkillTraceEvent] / [AgentTraceEvent] 构成）。
///
/// 反序列化经 [TraceEvent.fromJson]（依据 `kind` 字段分发到子类）。
sealed class TraceEvent {
  /// 事件时间戳。
  final DateTime timestamp;

  const TraceEvent({required this.timestamp});

  /// 反序列化：依据 `kind` 分发到 [SkillTraceEvent] / [AgentTraceEvent]。
  factory TraceEvent.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'] as String? ?? 'skill';
    return switch (kind) {
      'agent' => AgentTraceEvent.fromJson(json),
      _ => SkillTraceEvent.fromJson(json),
    };
  }

  /// 序列化为 JSON（含 `kind` 标识，供 [fromJson] 分发）。
  Map<String, dynamic> toJson();
}

/// Skill 执行轨迹事件（一次 Skill 调用合并为单条）。
///
/// 由 [SkillTracer] 在 [SkillTraceSpan.complete]/[SkillTraceSpan.fail] 时构造，
/// 经 [StreamingTracer.trace] 的 `data['__traceEvent']` 字段透传给各实现还原。
final class SkillTraceEvent extends TraceEvent {
  /// Skill 名（如 `'polish'`）。
  final String skillName;

  /// Skill 版本。
  final String version;

  /// 输入摘要（可为 null）。
  final Map<String, dynamic>? input;

  /// 输出摘要（成功时非空，失败为 null）。
  final Map<String, dynamic>? output;

  /// 耗时（毫秒）。
  final int elapsedMs;

  /// 异常（成功为 null）。
  ///
  /// 统一以「人类可读字符串」存储（[SkillTraceSpan] 在 emit 时已对原始异常取
  /// `toString()`），因此内存实例与文件 JSON 还原路径的运行时类型完全一致，
  /// 下游不应再对 `error` 做 `as Exception` 等类型断言。
  final Object? error;

  const SkillTraceEvent({
    required super.timestamp,
    required this.skillName,
    required this.version,
    this.input,
    this.output,
    required this.elapsedMs,
    this.error,
  });

  factory SkillTraceEvent.fromJson(Map<String, dynamic> json) =>
      SkillTraceEvent(
        timestamp: DateTime.parse(json['timestamp'] as String),
        skillName: json['skillName'] as String,
        version: json['version'] as String,
        input: json['input'] as Map<String, dynamic>?,
        output: json['output'] as Map<String, dynamic>?,
        elapsedMs: json['elapsedMs'] as int,
        error: json['error'] as String?,
      );

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': 'skill',
    'timestamp': timestamp.toIso8601String(),
    'skillName': skillName,
    'version': version,
    if (input != null) 'input': input,
    if (output != null) 'output': output,
    'elapsedMs': elapsedMs,
    if (error != null) 'error': error.toString(),
  };
}

/// Agent 阶段事件（Phase 2/7e 预留；本 phase 仅定义，Agent 层后续接入）。
final class AgentTraceEvent extends TraceEvent {
  /// 阶段名（如 `'plan'` / `'execute'`）。
  final String stage;

  /// 思考摘要（可选）。
  final String? thoughts;

  /// 耗时（毫秒）。
  final int elapsedMs;

  const AgentTraceEvent({
    required super.timestamp,
    required this.stage,
    this.thoughts,
    required this.elapsedMs,
  });

  factory AgentTraceEvent.fromJson(Map<String, dynamic> json) =>
      AgentTraceEvent(
        timestamp: DateTime.parse(json['timestamp'] as String),
        stage: json['stage'] as String,
        thoughts: json['thoughts'] as String?,
        elapsedMs: json['elapsedMs'] as int,
      );

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': 'agent',
    'timestamp': timestamp.toIso8601String(),
    'stage': stage,
    if (thoughts != null) 'thoughts': thoughts,
    'elapsedMs': elapsedMs,
  };
}
