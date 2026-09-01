/// 推理来源（本地/云端）语义统一判定（决策 3）。
///
/// 收敛各 feature 手写「解析 [activeLlmRuntimeProvider] + 判 [LlmRuntime.isLocal]」
/// 的重复逻辑（AI 助手 `_isCloudMode` / 智能回复 `_runGenerate` 内联），提供
/// 单一语义入口。**语义**：云端推理（[CustomRuntime]/[AnthropicRuntime]）走网络
/// 请求，不需要本地 chat 模型——调用方据此跳过本地模型装载 / `isReady` 门禁。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show
        activeLlmRuntimeProvider,
        llmEngineChannelProvider,
        localLlmResourceManagerProvider;
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// 纯判定：给定 runtime 是否为云端（[LlmRuntime.isLocal] 为 false）。
///
/// 本地（[LlamadartRuntime]）返回 false；云端（[CustomRuntime]/[AnthropicRuntime]）
/// 返回 true。为 [isCloudRuntime] 的纯逻辑内核，便于单测。
bool isCloudRuntimeOf(LlmRuntime runtime) => !runtime.isLocal;

/// 当前激活推理来源是否为云端（解析 [activeLlmRuntimeProvider] 后判定）。
///
/// 委托 [isCloudRuntimeOf]。**解析失败/未就绪视为本地**（保守：不跳过加载，避免
/// 误以为云端而缺失本地模型就绪），与决策 2/3 前的行为一致。
///
/// **防挂起（关键）**：读 [activeLlmRuntimeProvider] 的**当前同步值** `.value`，
/// 不 `await .future`——该 future 依赖 `llmRuntimeFactoryProvider`（经
/// `restoreCloudProviderRegistryProvider` / `readApiKey` 等异步链），任一环
/// 永不 resolve（异常态 / 平台通道无响应）时 `await` 会**永久挂起**（`catch`
/// 只捕获异常、捕获不了挂起），导致 Notifier 初始化链（如
/// [_ensureModelReady] 设 `AiModelLoading` 之前）卡死 `AiRestoring`（"正在
/// 恢复对话..."），UI 无重试入口，只能重启应用。未就绪时 `.value == null` →
/// 视为本地（保守）。
///
/// 供 Notifier 层在「进入页面 / sendMessage / 推理前」判断是否需要本地模型装载：
/// 云端返回 true 时跳过 `ModelManager.isReady` 门禁与 `ensureChatLoaded`。
Future<bool> isCloudRuntime(Ref ref) async {
  final runtime = ref.read(activeLlmRuntimeProvider).value;
  if (runtime == null) return false; // 未就绪/异常态 → 本地（保守不跳过装载）
  return isCloudRuntimeOf(runtime);
}

/// 解析当前激活 runtime，**永不挂起**（本地回落兜底，v14 对齐 aiassistant）。
///
/// 与 [isCloudRuntime] 同源语义：优先读同步值 `.value`；未就绪则**有界等待**
/// [timeout]（默认 3s，超时/异常回落本地 [LlamadartRuntime]——「未就绪视为
/// 本地（保守）」）。
///
/// 根治「裸 `await activeLlmRuntimeProvider.future` 永久挂起」：该 future 依赖
/// `llmRuntimeFactoryProvider`（经 `restoreCloudProviderRegistryProvider` /
/// `readApiKey` 等异步链），任一环永不 resolve（异常态 / 平台通道无响应）时
/// `catch` 只捕获异常、捕获不了挂起。供 SmartReplyService /
/// SmartReplyNotifier._ensureAgentHub 等仍按「runtime 异步解析」构造的消费方
/// 替换裸 await（aiassistant `_buildAgentHub` 用 `.value` 非阻塞降级，本 helper
/// 是「必须拿到具体 runtime」场景的有界版本）。
Future<LlmRuntime> resolveActiveRuntime(
  Ref ref, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final current = ref.read(activeLlmRuntimeProvider).value;
  if (current != null) return current;
  try {
    return await ref
        .read(activeLlmRuntimeProvider.future)
        .timeout(timeout);
  } on Object {
    // 超时 / 解析失败 → 本地回落（不无限阻塞）。
  }
  return LlamadartRuntime(
    ref.read(llmEngineChannelProvider),
    resourceManager: ref.read(localLlmResourceManagerProvider),
  );
}
