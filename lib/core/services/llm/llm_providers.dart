import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'llm_capability.dart';
import 'llm_engine_channel.dart';
import '../platform_capability/platform_capability_detector.dart';
import '../../../features/ai/providers/model_setup_notifier.dart';

/// 平台能力检测器 Provider（懒加载，首次 watch 触发检测，CONTEXT D-03）。
///
/// **生命周期（Riverpod 3.x 修正）**：R3 中 Provider 默认即 autoDispose，
/// 但 [PlatformCapabilityDetector] 内部持有 `_cachedFacts` 设备级缓存，需要跨
/// Notifier 重建存活（避免每次 Notifier 重建都重新探测、缓存形同虚设）。
/// 故此处显式调用 [Ref.keepAlive] 关闭 autoDispose，与 [llmEngineChannelProvider]
/// 的 keepAlive 模式一致。
///
/// 签名冻结：Phase 8 ModelProvider 依赖此 Provider 获取 [PlatformCapabilityDetector]。
final platformCapabilityDetectorProvider =
    Provider<PlatformCapabilityDetector>(
  (ref) {
    ref.keepAlive();
    return PlatformCapabilityDetector();
  },
);

/// 设备 LLM 能力状态 Provider（Phase 8 接口占位符）。
///
/// **状态架构声明**：本计划不读取 Detector 的任何未定义字段
/// （Detector 仅有 `_cachedFacts` + `detect()` + `invalidateCache()`，无 `lastResult`）。
/// 占位实现始终返回 [LlmCapabilityUnknown]，并附文档注释。
///
/// **唯一状态源**：页面的三个状态（Unknown/Unsupported/Supported）以
/// `ModelSetupNotifier`（7-04）为 single source of truth，UI 只
/// `ref.watch(modelSetupNotifierProvider)`。本 Provider 仅作为 Phase 8 契约占位，
/// 不在 Phase 7 驱动 UI。
final llmCapabilityProvider =
    Provider<LlmCapability>((ref) => const LlmCapabilityUnknown());

/// 从 [LlmCapability] 派生轻量三态枚举，供 UI / Phase 8 ModelProvider 消费。
///
/// 签名冻结：`Provider<LlmCapabilityStatus>`。
final llmCapabilityStatusProvider = Provider<LlmCapabilityStatus>((ref) {
  final cap = ref.watch(llmCapabilityProvider);
  return switch (cap) {
    LlmSupported() => LlmCapabilityStatus.supported,
    LlmUnsupported() => LlmCapabilityStatus.unsupported,
    LlmCapabilityUnknown() => LlmCapabilityStatus.unknown,
  };
});

// 注：llmEngineChannelProvider 由 INFRA-03（Plan 7-03）定义，此处不重复。

/// LLM 推理通道 Provider（INFRA-03）。
///
/// **生命周期（Riverpod 3.x 修正）**：R3 中 Provider 默认即 autoDispose，
/// 为避免引擎在无人 watch 时被误释放（dispose 释放原生 GPU/内存资源代价高、
/// 重建有成本），此处显式调用 [Ref.keepAlive] 关闭 autoDispose。
/// 同时注册 [Ref.onDispose] 在 Provider 最终销毁时释放原生资源。
///
/// **签名冻结**：`Provider<LlmEngineChannel>`，Phase 8 ModelProvider 依赖此签名。
final llmEngineChannelProvider = Provider<LlmEngineChannel>((ref) {
  final channel = LlmEngineChannel();
  ref.keepAlive();
  ref.onDispose(channel.dispose);
  return channel;
});

/// 模型设置页 Notifier（INFRA-05）。
///
/// 页面级状态源（autoDispose）：构造即触发设备能力检测与原生运行时 probe，
/// 派生 Unsupported / Supported / Unavailable 三态。UI 仅
/// `ref.watch(modelSetupNotifierProvider)`，不持有 Notifier（B2 合规）。
final modelSetupNotifierProvider =
    NotifierProvider<ModelSetupNotifier, ModelSetupState>(
  ModelSetupNotifier.new,
);
