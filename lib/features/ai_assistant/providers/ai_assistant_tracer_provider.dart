import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/observability/debug_overlay_provider.dart'
    show debugTracerProvider;

/// AI 助手可观测性 Tracer（T11 接入 Phase 5 [AgentTracer]）。
///
/// 与 [debugTracerProvider] **共享同一 [StreamingTracer]/[InMemoryTracer] 实例**
/// （环形缓冲 100 条），使 AI 助手推理链路（上下文构造 → 工具调用 → 流式生成）
/// 的 trace 事件（含 Phase 10 ReAct 的 `react.turn`/`react.tool_call`/`react.max_turns`）
/// **真正写入内存缓冲并被 DebugOverlay 面板实时订阅展示**——而非 [AgentTracer.noop]
/// 空实现（生产 trace 不落盘，无法观测）。
///
/// 依赖 DebugOverlay 的 tracer 单例（`ref.watch(debugTracerProvider)`），保证注入方
/// （[AIAssistantNotifier] 的 `_tracer`）与 DebugOverlay 订阅同一实例。
/// 测试可 override 为 [AgentTracer.noop] 或自定义 Fake（无副作用）。
final Provider<AgentTracer> aiAssistantTracerProvider =
    Provider<AgentTracer>((ref) => ref.watch(debugTracerProvider));
