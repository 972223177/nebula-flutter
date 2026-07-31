/// DebugOverlay 配套的 Riverpod 声明（Phase 5 / OBS-03）。
///
/// 暴露 [StreamingTracer] 单例（默认 [InMemoryTracer]，环形缓冲 100 条）。
/// tracer 为无状态单例，[Provider] 已足够，无需 [NotifierProvider]。
///
/// Skill 执行注入的 [SkillContext.tracer] 应与本 provider 共享同一实例，才能在
/// 此页看到真实 trace（注入方持有同一 [InMemoryTracer] 引用）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/in_memory_tracer.dart';

/// 可观测性 tracer 单例（DebugOverlay 与 Skill 执行共享）。
final Provider<StreamingTracer> debugTracerProvider =
    Provider<StreamingTracer>((ref) => inMemoryTracer());
