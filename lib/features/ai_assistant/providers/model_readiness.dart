import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart'
    show AiErrorGuide;

/// 本地 chat 模型就绪状态（独立于 [AiChatState] 会话 UI 状态）。
///
/// **架构解耦（2026-09-01）**：模型就绪不再作为「进入页面」的阻塞前置（旧实现
/// `_loadSession` await `_ensureModelReady`，模型加载失败/挂起会整页卡
/// AiRestoring 或整页 AiError，历史消息被连带挡住）。现改为**独立异步状态**：
/// - 历史加载（_loadSession）不依赖模型，正常推进到 AiReady/AiWelcome；
/// - 模型就绪经 [_ensureModelReady] 后台更新本 provider；
/// - UI（人格选择入口）与 sendMessage 前置检查 watch 本 provider 决定显隐/放行。
sealed class ModelReadyState {
  const ModelReadyState();
}

/// 模型加载中（本地 GGUF 扫描/装载进行中）。
class ModelReadyLoading extends ModelReadyState {
  const ModelReadyLoading();
}

/// 模型已就绪（本地已装载，或云端推理无需本地模型）。
class ModelReadyOk extends ModelReadyState {
  const ModelReadyOk();
}

/// 模型加载失败，携带引导（未配置/未下载/运存不足/加载失败）。
class ModelReadyError extends ModelReadyState {
  final String message;
  final AiErrorGuide guide;
  const ModelReadyError(this.message, this.guide);
}

/// 模型就绪状态 Provider。
final modelReadyProvider =
    NotifierProvider<ModelReadyNotifier, ModelReadyState>(
  ModelReadyNotifier.new,
);

class ModelReadyNotifier extends Notifier<ModelReadyState> {
  @override
  ModelReadyState build() => const ModelReadyLoading();

  void setLoading() => state = const ModelReadyLoading();
  void setOk() => state = const ModelReadyOk();
  void setError(String message, AiErrorGuide guide) =>
      state = ModelReadyError(message, guide);
}
