import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart'
    show isCloudRuntime;
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show localLlmResourceManagerProvider, modelManagerProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart'
    show ModelLoadException;
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart'
    show ModelInfo;
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart'
    show
        ModelScanDone,
        ModelScanScanning,
        ModelScanState,
        ScannedModel,
        modelScanNotifierProvider;
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart'
    show ModelProviderReady, modelProviderProvider;

/// 推理就绪失败原因（本地装载流程的内部信号，非 UI 状态）。
///
/// 本地推理在真正装载 chat 模型前按原因分级；云端推理天然就绪（不入失败路径）。
/// 由 [AssistantModelLoader] 返回以区分原因，Notifier 侧经
/// [_modelErrorState] 映射为 [AiError] + [AiErrorGuide]；**不暴露给业务层**
/// （业务层只消费 [AiChatState]，用 `state is AiError` 判定就绪成败）。
/// - [success] → 就绪，可继续（进入 chat 态或发送消息）；
/// - [noDefaultModel] / [notDownloaded] → 引导去「设置 → 模型设置」配置/下载；
/// - [insufficientMemory] → 引导清理运存腾出空间；
/// - [scanFailed] / [loadError] → 通用错误（含重试）。
enum LlmReadyResult {
  success,
  noDefaultModel,
  notDownloaded,
  insufficientMemory,
  scanFailed,
  loadError,
}

/// 本地 chat 模型装载器（从 AIAssistantNotifier 拆出，架构优化）。
///
/// 职责：默认 chat 模型的**自动装载决策与执行**——等目录扫描完成 → 匹配默认
/// 模型 → 经 [LocalLlmResourceManager.ensureChatLoaded] 装载。**不持有任何会话
/// 状态**（消息列表/人格/state），仅依赖注入的 [Ref] 读 provider + [ModelManager]，
/// 成功装载后经 [onChatModelLoaded] 回调通知宿主（记录 chatModel + 重建 AgentHub）。
///
/// 拆出收益：AIAssistantNotifier 从 1166 行减负；本类为纯装载逻辑，可独立单测。
class AssistantModelLoader {
  static final _log = const AiSmartReplyLog('AssistantModelLoader');

  final Ref ref;
  final ModelManager modelManager;

  /// 装载成功后回调（宿主记录 `_chatModel` + 重建 [AgentHub]，使
  /// SkillContext.ensureReady 拿到非空 chatModel）。
  final void Function(ModelInfo model) onChatModelLoaded;

  AssistantModelLoader({
    required this.ref,
    required this.modelManager,
    required this.onChatModelLoaded,
  });

  /// 页面进入后异步懒加载默认 chat 模型（fire-and-forget，不阻塞初始化）。
  ///
  /// 云端推理跳过本地装载（[isCloudRuntime] 守卫，见 cloud_semantics.dart）。
  Future<void> ensureChatLoaded() async {
    if (await isCloudRuntime(ref)) return;
    await tryAutoLoadChatModel();
  }

  /// 尝试自动加载默认 chat 模型到 ModelManager。
  ///
  /// 返回 [LlmReadyResult] 区分失败原因，供调用方按场景引导：
  /// - [LlmReadyResult.noDefaultModel]：未配置默认模型 → 引导去设置；
  /// - [LlmReadyResult.notDownloaded]：已配置但未下载 → 引导去下载；
  /// - [LlmReadyResult.insufficientMemory]：运存不足 → 引导清理运存；
  /// - [LlmReadyResult.scanFailed] / [LlmReadyResult.loadError]：通用错误。
  ///
  /// 流程（P1 修 scan 时序 bug — 之前 is ModelScanIdle 触发后不重检，下次 check 时
  /// 还在 ModelScanScanning 导致静默 fail）：
  /// 1. 等 modelScanNotifier 完成：Idle 触发 scan；Scannning await notifier.future；
  ///    Done 直接用。重检保证 await 完后才进行下一步
  /// 2. 取 ModelProviderReady.defaultModelId（用户已设的默认）
  /// 3. 在 ModelScanDone.models 匹配（必须非 embedding）
  /// 4. 构造 ModelInfo(id=scanned.id) 让 storage 解析到 models/{id}.gguf（真实本地文件）
  /// 5. 经 LocalLlmResourceManager.ensureChatLoaded 加载（槽位互斥 + 幂等复用）
  Future<LlmReadyResult> tryAutoLoadChatModel() async {
    final mgr = ref.read(modelManagerProvider);
    if (mgr.isReady) return LlmReadyResult.success;
    try {
      // 1. 等 scan 完成（Idle/Scannning/Done 三态安全处理 — P1 修复时序 bug）
      // 注意：ModelScanNotifier extends Notifier（非 AsyncNotifier），无 .future getter；
      // 用 ref.listenManual + Completer 等 state 变 ModelScanDone
      final scanNotifier = ref.read(modelScanNotifierProvider.notifier);
      final currentScan = ref.read(modelScanNotifierProvider);
      if (currentScan is! ModelScanDone) {
        if (currentScan is ModelScanScanning) {
          // 已有 scan 在跑，等它完成（避免并发 scan 重置 state）。
          // **超时兜底（根治「重试卡 AiRestoring」）**：ref.listen 默认
          // fireImmediately=false，存在竞态——listener 注册前 scan 已完成
          // （状态已变 Done）时，listener 收不到 Done，Completer 永不 complete，
          // await 永久挂起，_seedAndInit 链卡死 AiRestoring。加 5s 超时降级
          // 为 scanFailed（由上层转 AiError 暴露重试入口），杜绝无界等待。
          final c = Completer<void>();
          ref.listen<ModelScanState>(
            modelScanNotifierProvider,
            (_, next) {
              if (next is ModelScanDone && !c.isCompleted) c.complete();
            },
            fireImmediately: false,
          );
          await c.future.timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              _log.warning(
                  'tryAutoLoadChatModel: 等待 scan 完成超时（5s），降级 scanFailed');
            },
          );
        } else {
          // ModelScanIdle（或被并发重置的中间态）→ 触发 scan
          await scanNotifier.scan();
        }
        if (ref.read(modelScanNotifierProvider) is! ModelScanDone) {
          _log.warning('tryAutoLoadChatModel: scan 未达 Done');
          return LlmReadyResult.scanFailed;
        }
      }
      final scanState = ref.read(modelScanNotifierProvider) as ModelScanDone;

      // 2. 取默认模型 id
      final mpState = ref.read(modelProviderProvider);
      if (mpState is! ModelProviderReady || mpState.defaultModelId == null) {
        _log.warning('tryAutoLoadChatModel: ModelProvider 未 Ready 或无默认');
        return LlmReadyResult.noDefaultModel;
      }
      final defaultId = mpState.defaultModelId!;

      // 3. 匹配 ScannedModel（必须非 embedding）
      ScannedModel? match;
      for (final s in scanState.models) {
        if (s.id == defaultId && !s.isEmbedding) {
          match = s;
          break;
        }
      }
      if (match == null) {
        _log.warning(
          'tryAutoLoadChatModel: 默认模型 $defaultId 未在扫描结果中找到'
          '（可能未下载；请到「设置 → 模型设置」下载）',
        );
        return LlmReadyResult.notDownloaded;
      }

      // 4. 构造 ModelInfo（id = scanned.id，让 storage 解析到 models/{id}.gguf）
      final model = ModelInfo(
        id: match.id,
        name: match.fileName.replaceAll('.gguf', ''),
        sizeBytes: match.sizeBytes,
        quant: match.quant ?? 'unknown',
        url: '',
        isEmbedding: false,
      );
      _log.info('懒加载 chat 模型: id=${model.id} file=${match.fileName}');
      await ref.read(localLlmResourceManagerProvider).ensureChatLoaded(model);
      if (mgr.isReady) {
        // 修复「local 模式发消息不推理」：记录 chatModel 并重建 AgentHub，
        // 使 SkillContext.ensureReady 拿到非空 chatModel（懒装载晚于 hub 首建）。
        onChatModelLoaded(model);
        return LlmReadyResult.success;
      }
      return LlmReadyResult.loadError;
    } catch (e, st) {
      // 区分运存不足（ModelManager.load 预检拒绝，抛 ModelLoadException 含"内存不足"）
      // 与其他加载错误，给不同引导。
      if (e is ModelLoadException && e.message.contains('内存不足')) {
        _log.warning('tryAutoLoadChatModel: 运存不足: $e');
        return LlmReadyResult.insufficientMemory;
      }
      _log.warning('tryAutoLoadChatModel failed: $e\n$st');
      return LlmReadyResult.loadError;
    }
  }
}
