import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/ai_smart_reply_log.dart';
import 'llm_capability.dart';
import 'llm_engine_channel.dart';
import 'model_manager.dart';
import '../platform_capability/platform_capability_detector.dart';
import '../../../features/ai/providers/model_setup_notifier.dart';
import '../../../features/model_management/data/repositories/model_storage_repository.dart';

/// 模块级日志器，记录 LLM 引擎/Manager 的 Provider 生命周期。
final _log = const AiSmartReplyLog('LlmProviders');

/// 平台能力检测器 Provider（懒加载，首次 watch 触发检测，CONTEXT D-03）。
///
/// **生命周期（Riverpod 3.x）**：手动声明的普通 `Provider` 默认即 keepAlive
/// （不会自动销毁），因此 [PlatformCapabilityDetector] 内部的 `_cachedFacts`
/// 设备级缓存天然跨 Notifier 重建存活，无需显式 [Ref.keepAlive]。
/// （旧实现曾误以为 R3 默认 autoDispose 而调用 `ref.keepAlive()`，该调用实为
/// no-op，已移除——避免误导后续维护者。）
///
/// 签名冻结：Phase 8 ModelProvider 依赖此 Provider 获取 [PlatformCapabilityDetector]。
final platformCapabilityDetectorProvider =
    Provider<PlatformCapabilityDetector>(
  (ref) => PlatformCapabilityDetector(),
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
/// **生命周期（Riverpod 3.x）**：手动声明的普通 `Provider` 默认即 keepAlive
/// （不会自动销毁），故 [LlmEngineChannel] 作为 App 级单例引擎长期存活；
/// 旧实现中 `ref.keepAlive()` 在此为 no-op，已移除。注册 [Ref.onDispose] 确保在
/// ProviderContainer 销毁（App 退出）或显式 `ref.invalidate` 时释放原生 GPU/内存资源，
/// 与 [LlmEngineChannel.dispose] 的「必须显式释放」语义一致。
///
/// **签名冻结**：`Provider<LlmEngineChannel>`，Phase 8 ModelProvider 依赖此签名。
final llmEngineChannelProvider = Provider<LlmEngineChannel>((ref) {
  _log.info('创建 chat 推理引擎通道 (LlmEngineChannel)');
  final channel = LlmEngineChannel();
  ref.onDispose(channel.dispose);
  return channel;
});

/// 语义向量通道 Provider（09-01 D-02）。
///
/// 与 [llmEngineChannelProvider] 完全同构，独立持有 embedding 槽的
/// [LlamaEngine]；keepAlive 保证 App 级长活，[Ref.onDispose] 释放原生资源。
/// 签名冻结：`Provider<LlmEngineChannel>`，[modelManagerProvider] 依赖此签名。
final embeddingEngineChannelProvider = Provider<LlmEngineChannel>((ref) {
  _log.info('创建 embedding 推理引擎通道 (LlmEngineChannel)');
  final channel = LlmEngineChannel();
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

/// 模型存储仓库 Provider（08-02 产出）。
///
/// 无参构造，目录与 [SharedPreferences] 懒加载解析
/// （详见 [ModelStorageRepository]），Provider 生命周期与 app 同寿。
final modelStorageRepositoryProvider = Provider<ModelStorageRepository>(
  (ref) => ModelStorageRepository(),
);

/// 模型生命周期 Owner Provider（Phase 8 全局单例）。
///
/// 聚合 [LlmEngineChannel] / [PlatformCapabilityDetector] /
/// [ModelStorageRepository]，负责加载门控、引用计数与单推理队列。
/// keepAlive 保证 App 级长活；[Ref.onDispose] 在容器销毁时释放原生资源。
final modelManagerProvider = Provider<ModelManager>((ref) {
  _log.info('创建 ModelManager (全局模型生命周期 Owner)');
  final manager = ModelManager(
    ref.watch(llmEngineChannelProvider),
    ref.watch(embeddingEngineChannelProvider),
    ref.watch(platformCapabilityDetectorProvider),
    ref.watch(modelStorageRepositoryProvider),
  );
  ref.onDispose(manager.dispose);
  return manager;
});

/// embedding 槽就绪状态 Provider（可被 Riverpod watch）。
///
/// [ModelManager.embedStatus] 是普通 [ValueNotifier]，Riverpod 的 `ref.watch`
/// 无法直接监听 `ValueNotifier`；故包成 [StreamProvider]：槽状态变化时发射新的
/// 就绪布尔值，使消费方（如智能回复栏）在 embedding 模型加载完成后**自动重建**、
/// 隐藏「语义增强未启用」提示（09-09 修复：此前读 getter 导致加载完后提示不刷新）。
final embeddingReadyProvider = StreamProvider<bool>((ref) {
  final manager = ref.watch(modelManagerProvider);
  final status = manager.embedStatus;
  final controller = StreamController<bool>();
  void emit() => controller.add(status.value is ModelLoadStatusReady);
  emit();
  status.addListener(emit);
  ref.onDispose(() {
    status.removeListener(emit);
    controller.close();
  });
  return controller.stream;
});
