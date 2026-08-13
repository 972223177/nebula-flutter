/// 推理来源（本地/云端）语义统一判定（决策 3）。
///
/// 收敛各 feature 手写「解析 [activeLlmRuntimeProvider] + 判 [LlmRuntime.isLocal]」
/// 的重复逻辑（AI 助手 `_isCloudMode` / 智能回复 `_runGenerate` 内联），提供
/// 单一语义入口。**语义**：云端推理（[CustomRuntime]/[AnthropicRuntime]）走网络
/// 请求，不需要本地 chat 模型——调用方据此跳过本地模型装载 / `isReady` 门禁。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show activeLlmRuntimeProvider;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// 纯判定：给定 runtime 是否为云端（[LlmRuntime.isLocal] 为 false）。
///
/// 本地（[LlamadartRuntime]）返回 false；云端（[CustomRuntime]/[AnthropicRuntime]）
/// 返回 true。为 [isCloudRuntime] 的纯逻辑内核，便于单测。
bool isCloudRuntimeOf(LlmRuntime runtime) => !runtime.isLocal;

/// 当前激活推理来源是否为云端（解析 [activeLlmRuntimeProvider] 后判定）。
///
/// 委托 [isCloudRuntimeOf]。**解析失败视为本地**（保守：不跳过加载，避免误以为
/// 云端而缺失本地模型就绪），与决策 2/3 前的行为一致。
///
/// 供 Notifier 层在「进入页面 / sendMessage / 推理前」判断是否需要本地模型装载：
/// 云端返回 true 时跳过 `ModelManager.isReady` 门禁与 `ensureChatLoaded`。
Future<bool> isCloudRuntime(Ref ref) async {
  try {
    final runtime = await ref.read(activeLlmRuntimeProvider.future);
    return isCloudRuntimeOf(runtime);
  } catch (_) {
    // 解析失败视为本地（保守不跳过加载，见类注释）。
    return false;
  }
}
