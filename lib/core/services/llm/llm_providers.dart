import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime_factory.dart';
import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_monitor.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/llm/model_setup_notifier.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/llm/model_integrity_verifier.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';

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
/// v14：惰性注入完整性基线 DAO（**构建不触库**，首次 verifyAndFinalize
/// 锚基线时才解析），避免 LLM 层 Provider 被拉取即初始化 Drift。
final modelStorageRepositoryProvider = Provider<ModelStorageRepository>(
  (ref) => ModelStorageRepository(
    null,
    null,
    null,
    () => ref.read(modelIntegrityBaselinesDaoProvider),
  ),
);

/// 模型完整性校验器 Provider（v14）。
///
/// 装载前基线比对（ModelManager.load 唯一收口点）+ 设置页「设为默认」
/// 前置校验共用实例。DAO 惰性解析（构建不触库）。
final modelIntegrityVerifierProvider = Provider<ModelIntegrityVerifier>((ref) {
  final storage = ref.watch(modelStorageRepositoryProvider);
  return ModelIntegrityVerifier(
    daoProvider: () => ref.read(modelIntegrityBaselinesDaoProvider),
    // seed：v14 前已下载模型无 Drift 基线，优先对齐下载链路持久化的 digest。
    persistedShaLookup: storage.persistedSha256For,
  );
});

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
    integrityVerifier: ref.watch(modelIntegrityVerifierProvider),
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

/// 本地模型资源管理器 Provider（RUNTIME-02，Phase 1b）。
///
/// 封装 [ModelManager] 之上的「槽位互斥 + 幂等复用 + 闲置卸载」策略，供 Skill /
/// Notifier 按需加载 chat/embedding 模型。keepAlive 保证 App 级长活。
///
/// **OOM 监控接线**：构造时创建 [OomMonitor]（经 [PlatformCapabilityDetector]
/// 适配 [PlatformCapability]），订阅 `critical` 级别事件主动释放 embedding 槽，
/// 避免大模型加载后系统内存耗尽 crash（被动等 [ModelLoadException] 体验差）。
/// chat 槽不释放（推理核心），仅释放 embedding（辅助检索）。
final localLlmResourceManagerProvider = Provider<LocalLlmResourceManager>((ref) {
  _log.info('创建 LocalLlmResourceManager (槽位互斥/幂等复用)');
  final manager = LocalLlmResourceManager(ref.watch(modelManagerProvider));

  // OOM 监控：critical 时主动释放 embedding 槽
  final detector = ref.watch(platformCapabilityDetectorProvider);
  final oomMonitor = OomMonitor(_PlatformCapabilityAdapter(detector));
  oomMonitor.start();
  final sub = oomMonitor.onOom.listen((event) {
    if (event.severity == OomSeverity.critical) {
      _log.warning('OOM critical: 释放 embedding 槽 '
          '(${(event.availableBytes / (1024 * 1024)).toStringAsFixed(0)}MB available)');
      manager.releaseEmbedding();
    }
  });

  ref.onDispose(() {
    sub.cancel();
    oomMonitor.dispose();
  });
  return manager;
});

/// [PlatformCapabilityDetector] → [PlatformCapability] 适配器。
///
/// [OomMonitor] 构造需 [PlatformCapability] 接口，[PlatformCapabilityDetector]
/// 持有但未 implements 该接口。本适配器委托 detector 的方法，使 OomMonitor
/// 可经统一接口轮询可用内存。
class _PlatformCapabilityAdapter implements PlatformCapability {
  final PlatformCapabilityDetector _detector;

  _PlatformCapabilityAdapter(this._detector);

  @override
  Future<CapabilityFacts> detect() => _detector.detectFacts();

  @override
  Future<int> getFreeDiskBytes(String path) => _detector.getFreeDiskBytes(path);

  @override
  Future<int> getAvailableMemoryBytes() => _detector.getAvailableMemoryBytes();
}

/// 安全密钥存储 Provider（core 级共享，D-10 安全红线封装底层 Keychain/Keystore）。
///
/// 上移自 `features/settings`（原 `secureProviderStorageProvider`），消除
/// `core/services/llm` 反向依赖 feature 层的架构违规——密钥存储属于跨 feature
/// 共享的 core 能力，不应置于 feature 包。原 feature 定义已删除并改用本导出。
/// keepAlive（默认）保证 App 级长活；底层 [FlutterSecureStorage] 自身管理连接。
final secureProviderStorageProvider = Provider<SecureProviderStorage>((ref) {
  return const SecureProviderStorage();
});

/// 从 [prefs] **同步**恢复 Cloud Provider 注册表（endpoint/model 元数据 +
/// 「已删除内置」id），把 custom Provider 重新注册到 [registry]。
///
/// **同步契约**：本函数必须保持同步完成全部副作用（无真实 await）——
/// [CloudProviderNotifier.build]（页面首帧，无法 await）与
/// [restoreCloudProviderRegistryProvider]（启动期，供推理链 await）双委托它，
/// 任何一方都不依赖「异步恢复完成」的时序（2026-08-15 竞态修复：旧实现
/// fire-and-forget 依赖 body 无 await 的巧合，一旦恢复逻辑引入真实异步，
/// 设置页首帧将返回空列表且永不刷新）。若未来存储层异步化，须先同步改造
/// 消费方（build 无法 await），再引入异步。
///
/// 幂等：与 [CloudProviderRegistry.restoreConfigs] /
/// [CloudProviderRegistry.restoreDeletedBuiltins] 一致，重复调用安全。
void restoreCloudProviderRegistryFromPrefs(
  SharedPreferences prefs,
  CloudProviderRegistry registry,
) {
  // 1. 恢复 endpoint/model 元数据 + 重建 custom Provider。
  final raw = prefs.getString(kCloudProviderConfigsKey);
  if (raw != null) {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final restored = <String, ProviderConfig>{};
      for (final entry in decoded.entries) {
        try {
          final e = (entry.value as Map).cast<String, dynamic>();
          restored[entry.key] = ProviderConfig(
            providerId: entry.key,
            endpoint: (e['endpoint'] as String?) ?? '',
            modelName: (e['modelName'] as String?) ?? '',
          );
        } catch (_) {
          // 单条损坏：跳过该条，不放弃整体恢复。
        }
      }
      registry.restoreConfigs(restored);
    } catch (_) {
      // 存储损坏：静默忽略，走空配置。
    }
  }

  // 2. 恢复「已删除内置」id，使内置删除后重启不再恢复。
  final deletedRaw = prefs.getString(kDeletedBuiltinProvidersKey);
  if (deletedRaw != null) {
    try {
      final ids = (jsonDecode(deletedRaw) as List).cast<String>().toSet();
      registry.restoreDeletedBuiltins(ids);
    } catch (_) {
      // 存储损坏：静默忽略。
    }
  }
}

/// Cloud Provider 注册表持久化恢复 provider（2026-08-15）。
///
/// 启动期从 [SharedPreferences] 恢复已配置 Provider 的 endpoint/model 元数据
/// 及「已删除内置 id」，把 custom Provider 重新注册到 registry（逻辑委托
/// [restoreCloudProviderRegistryFromPrefs]，同步完成副作用）。
///
/// **修复**：之前恢复逻辑仅在 [CloudProviderNotifier.build]（feature 层）里，
/// 而 feature 层 provider 不被 LLM 推理链（[llmRuntimeFactoryProvider] /
/// [activeLlmRuntimeProvider]）watch——直接进 AI 助手页（不先经设置页）时
/// `registry._custom` 为空，`_buildCloudRuntime` 拿不到 CustomEndpointProvider，
/// 返回 [_PlaceholderCloudRuntime] → 报「unsupported operation」（真机实测）。
///
/// 抽到 core 后 [llmRuntimeFactoryProvider] `ref.watch` 它，**启动期必跑**，
/// 不再依赖用户先经设置页。同时 [CloudProviderNotifier.build] 委托同一同步
/// 函数（[restoreCloudProviderRegistryFromPrefs]）保证页面首帧即恢复完成
/// （幂等，双路安全）。
/// 云端 runtime 的「配置缺失」判定（统一入口，AI 助手 / 智能回复共用）。
///
/// 解析当前激活 runtime → [LlmRuntime.checkStatus]（**多态，由各 runtime 真实
/// 实现决定不可用原因**）→ 返回「云端配置缺失」类原因（无则 null）：
/// - [LlmUnavailableReason.noProviderConfigured]：意图云端但无激活 Provider
///   （占位 runtime 由 [_buildCloudRuntime] 注入该原因）；
/// - [LlmUnavailableReason.noApiKey] / [invalidEndpoint]：已配 Provider 但
///   key/endpoint 缺失（Custom/Anthropic 真实判定）。
///
/// 返回非 null → 调用方引导去「设置 → AI 服务」配置；null → 云端可用或非云端
/// （本地就绪由装载流程另判）。runtime 未就绪（`.value == null`）按本地保守
/// 返回 null，与 [isCloudRuntime] 同源语义。
Future<LlmUnavailableReason?> cloudConfigMissingReason(Ref ref) async {
  final runtime = ref.read(activeLlmRuntimeProvider).value;
  if (runtime == null || runtime.isLocal) return null;
  final status = await runtime.checkStatus();
  final reason = status.reason;
  if (reason == LlmUnavailableReason.noProviderConfigured ||
      reason == LlmUnavailableReason.noApiKey ||
      reason == LlmUnavailableReason.invalidEndpoint) {
    return reason;
  }
  return null;
}

final restoreCloudProviderRegistryProvider = FutureProvider<void>((ref) async {
  _log.info('从 SharedPreferences 恢复 Cloud Provider 注册表');
  restoreCloudProviderRegistryFromPrefs(
    ref.watch(sharedPreferencesProvider),
    ref.watch(cloudProviderRegistryProvider),
  );
});

/// Cloud Provider 配置元数据持久化 key（存 endpoint/model，不含 API Key）。
///
/// 2026-08-15 从 `features/settings/providers/cloud_provider_notifier.dart`
/// 上移至 core——恢复逻辑被 [restoreCloudProviderRegistryProvider] 共享。
const String kCloudProviderConfigsKey = 'cloud_provider_configs';

/// 「已删除内置 Provider」id 列表持久化 key（内置删除后重启不恢复）。
const String kDeletedBuiltinProvidersKey = 'deleted_builtin_providers';

/// [LlamadartRuntime]（注入 [LocalLlmResourceManager] 以支持切换释放），取代原
/// [CloudRuntime] 占位（阻塞 A 解）。聚合 local vs cloud 供 [activeLlmRuntimeProvider]
/// 按 [DefaultModelSelector] 解析最终 runtime。
///
/// 改为 [FutureProvider] 以承载异步 key 读取；消费方用 `AsyncValue.when` 处理
/// loading，不阻塞主线程。
final llmRuntimeFactoryProvider = FutureProvider<LlmRuntimeFactory>((ref) async {
  _log.info('创建 LlmRuntimeFactory (local/cloud 运行时选择入口)');
  // 等 Cloud Provider 注册表持久化恢复完成——保证 `_buildCloudRuntime` 能从
  // `registry._custom` 找到 custom Provider，避免直接进 AI 助手页时拿到
  // [_PlaceholderCloudRuntime]。
  await ref.watch(restoreCloudProviderRegistryProvider.future);
  final localManager = ref.watch(localLlmResourceManagerProvider);
  final local = LlamadartRuntime(
    ref.watch(llmEngineChannelProvider),
    resourceManager: localManager,
  );

  // §3.1 接通：云端运行时按激活 Provider 注入真实实现（含异步读取的 API Key）。
  final selector = ref.watch(defaultModelSelectorProvider);
  final cloud = await _buildCloudRuntime(ref, selector);
  return LlmRuntimeFactory(local: local, cloud: cloud);
});

/// 依据激活的云端 Provider 构造真实云端运行时（异步读 key，阻塞 B 解）。
///
/// 读取 [DefaultModelSelector.cloudProviderId] 定位激活 Provider，从
/// [CloudProviderRegistry] 取 [CloudProvider]，合并 [SecureProviderStorage]
/// 异步读取的 API Key 注入 [ProviderConfig]，调 [CloudProvider.createRuntime]
/// 产出真实 [CustomRuntime]/[AnthropicRuntime]。无激活云端 Provider（localOnly /
/// 未配置）时回落 [_PlaceholderCloudRuntime]（诚实声明 notImplemented）。
Future<LlmRuntime> _buildCloudRuntime(
  Ref ref,
  DefaultModelSelector selector,
) async {
  final cloudProviderId = selector.cloudProviderId;
  // 用户意图云端（specificCloud）但无激活 Provider → 占位原因标记为
  // 「未配置」（引导去 AI 服务配置），区别于「能力未落地」的默认占位。
  if (cloudProviderId == null) {
    return createPlaceholderCloudRuntime(
      reason: LlmUnavailableReason.noProviderConfigured,
    );
  }

  final registry = ref.watch(cloudProviderRegistryProvider);
  final provider = registry.get(cloudProviderId);
  if (provider == null) {
    return createPlaceholderCloudRuntime(
      reason: LlmUnavailableReason.noProviderConfigured,
    );
  }

  final storage = ref.watch(secureProviderStorageProvider);
  final apiKey = await storage.readApiKey(cloudProviderId);
  final base = registry.configFor(cloudProviderId) ??
      ProviderConfig(providerId: cloudProviderId);
  final config = base.copyWith(apiKey: apiKey ?? '');
  return provider.createRuntime(config);
}

/// 当前激活的 LLM 运行时（§3.1 接通 + 切换治理接入点，**阻塞 C / 切换释放解**）。
///
/// 按 [DefaultModelSelector]（localOnly / specificCloud / adaptive）解析出最终
/// runtime：adaptive 下云端规划未实现则回落本地（C1 护栏，路由判定见 AgentHub
/// structured output gate）。**端点切换时释放上一个本地运行时**——
/// [ref.listen] 监听偏好变更，若「上一个」是本地运行时（[LlmRuntime.isLocal]），
/// 对其调 [LlmRuntime.releaseResources]（引用计数释放原生引擎权重与显存/内存），
/// 避免切到云端后本地模型仍驻留内存（用户治理诉求）。云端运行时切换时
/// [releaseResources] 关闭其 [Dio] 连接池（完全释放方案 A）。
///
/// 返回 [AsyncValue]：消费方需 `.when` 处理 loading；推理前仍应先 [checkStatus]
/// 门禁（[LlmEndpointStatus]）防崩溃。
final activeLlmRuntimeProvider = FutureProvider<LlmRuntime>((ref) async {
  final selector = ref.watch(defaultModelSelectorProvider);
  final factory = await ref.watch(llmRuntimeFactoryProvider.future);

  // 监听偏好变更：切换端点时对上一个运行时释放资源（治理接入点）。
  // 本地与云端均需释放：本地释放原生引擎权重/显存，云端关闭 Dio 连接池
  // （keep-alive 套接字）。此前 `isLocal` 守卫导致云→云切换（换 provider）时
  // 旧云端 runtime 的 Dio 连接池永不 close，资源泄漏（MINOR-01 修复）。
  ref.listen<DefaultModelSelector>(defaultModelSelectorProvider, (prev, next) {
    if (prev == null || prev == next) return;
    final previous = ref.read(_previousRuntimeProvider);
    if (previous != null) {
      // 异步释放不阻塞 provider 重建；释放失败仅记录（异常安全）。
      previous.releaseResources();
    }
  });

  final resolved = selector.resolve(factory.local, factory.cloud);
  ref.read(_previousRuntimeProvider.notifier).setPrevious(resolved);
  // 路由决策埋点：记录本次推理实际走本地还是云端（含模式与激活 Provider）。
  _log.info(
    '推理路由解析: mode=${selector.mode.name} '
    'runtime=${resolved.isLocal ? "local" : "cloud"} '
    'cloudId=${selector.cloudProviderId ?? "none"}',
  );
  return resolved;
});

/// 记忆上一个激活 runtime（供 [activeLlmRuntimeProvider] 在切换时释放）。
final _previousRuntimeProvider =
    NotifierProvider<_PreviousRuntimeNotifier, LlmRuntime?>(
  _PreviousRuntimeNotifier.new,
);

class _PreviousRuntimeNotifier extends Notifier<LlmRuntime?> {
  @override
  LlmRuntime? build() => null;

  /// 记录上一个激活 runtime（供切换时释放）。
  void setPrevious(LlmRuntime? runtime) => state = runtime;
}

/// Cloud Provider 注册表 Provider（core 级共享，CLOUD-04）。
///
/// 上移自 `features/settings`（原 `cloudProviderRegistryProvider`），消除
/// `core/services/llm` 反向依赖 feature 层的架构违规——注册表属跨 feature 共享
/// 的 core 能力。原 feature 定义已删除并改用本导出。keepAlive（默认）保证注册表
/// 进程级单例；builtin Provider 经 `registerBuiltins` 在构造期注册。
final cloudProviderRegistryProvider = Provider<CloudProviderRegistry>((ref) {
  return CloudProviderRegistry();
});
