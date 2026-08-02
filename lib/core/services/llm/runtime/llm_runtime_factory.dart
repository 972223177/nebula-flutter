import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';

import 'package:llamadart/llamadart.dart';

/// 无操作推理通道（工厂默认占位用）。
///
/// 仅当工厂以无参构造（未注入真实通道）且实际触发 [LlamadartRuntime.generate]
/// 时才抛错；正常使用路径（[llmRuntimeFactoryProvider]）会注入 [LlmEngineChannel]，
/// 不会触及此通道。保持工厂纯 Dart、可脱离 Riverpod 容器直接构造用于单测。
class _NoopInferenceChannel implements InferenceChannel {
  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    throw UnsupportedError(
      '_NoopInferenceChannel 不可用于真实推理，请为 LlmRuntimeFactory 注入真实 InferenceChannel',
    );
  }
}

/// 运行时偏好（RUNTIME-04 选择入口）。
enum RuntimePreference {
  /// 本地 llamadart 推理（弱模型，走 IntentMap）。
  local,

  /// 云端推理（占位骨架，规划未实现）。
  cloud,
}

/// LLM 运行时工厂（RUNTIME-04）：local vs cloud 注册与选择的单一入口。
///
/// 持有已注册的 runtime 实例，提供 [select]/[resolve] 按偏好返回当前应使用的
/// runtime，并集中决策路由策略（[resolveStrategy]）——即 C1 回落保证的**单一实现点**。
///
/// 构造注入 local/cloud 实例（依赖注入），便于单测以 Fake 替换、无需 Riverpod
/// 容器即可直接构造。默认 local=[LlamadartRuntime]、cloud=[_PlaceholderCloudRuntime] 占位。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class LlmRuntimeFactory {
  /// 本地运行时（弱模型）。
  final LlmRuntime local;

  /// 云端运行时（占位骨架）。
  final LlmRuntime cloud;

  /// 注入式构造（默认 local=[LlamadartRuntime]、cloud=[_PlaceholderCloudRuntime]）。
  LlmRuntimeFactory({
    LlmRuntime? local,
    LlmRuntime? cloud,
  })  : local = local ?? LlamadartRuntime(_NoopInferenceChannel()),
        cloud = cloud ?? createPlaceholderCloudRuntime();

  /// 按布尔偏好选择 runtime（cloud=true 返回云端占位，否则本地）。
  LlmRuntime select({required bool useCloud}) =>
      useCloud ? cloud : local;

  /// 按枚举偏好解析 runtime。
  LlmRuntime resolve(RuntimePreference pref) => switch (pref) {
        RuntimePreference.local => local,
        RuntimePreference.cloud => cloud,
      };

  /// C1 回落决策点（单一实现点）：路由依据 [LlmRuntime.isPlanningImplemented]
  /// （而非 [supportsPlanning] 占位意图）。
  ///
  /// - 规划已真实实现 → [AdaptiveRoutingStrategy]（先 IntentMap 快路径，未命中再 LLM 规划）；
  /// - 规划未实现（弱模型 / 占位 [_PlaceholderCloudRuntime]）→ [IntentMapStrategy]（强模型 + 占位
  ///   supportsPlanning=true 也不误路由到规划路径）。
  RoutingStrategy resolveStrategy(LlmRuntime runtime) =>
      runtime.isPlanningImplemented
          ? AdaptiveRoutingStrategy(IntentMapStrategy(), LlmPlannerStrategy())
          : IntentMapStrategy();
}
