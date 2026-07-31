import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';

/// AI 助手可观测性 Tracer（T11 接入 Phase 5 [AgentTracer]）。
///
/// 默认 [AgentTracer.noop]（生产无副作用）；测试 / 调试面板可 override 为
/// [StreamingTracer]（如 [debugTracerProvider]）以捕获 AI 助手推理链路
/// （上下文构造 → 工具调用 → 流式生成）。
final Provider<AgentTracer> aiAssistantTracerProvider =
    Provider<AgentTracer>((ref) => const AgentTracer.noop());
