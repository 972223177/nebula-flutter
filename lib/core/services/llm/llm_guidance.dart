import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show LlmUnavailableReason;

/// LLM 不可用原因的**引导目标**（纯数据映射，不硬编码路由）。
///
/// 各 feature（AI 助手 / 智能回复 / 未来 Skill 入口）统一经
/// [llmGuidanceFor] 取得引导目标，再把目标映射到自己的 `RoutePaths` 渲染按钮——
/// 避免「本地未配模型 / 云端未配 Provider」的引导判断散落各处、文案与目标错位
/// （如 SmartReply 云端未配置曾误跳模型设置页）。
enum LlmGuidanceTarget {
  /// 本地模型缺失/未下载 → 引导去「模型设置」（下载/设为默认）。
  localModelSetup,

  /// 云端 Provider 未配置 / key / endpoint 缺失 → 引导去「AI 服务」。
  cloudProviderSetup,

  /// 无需导航引导（通用重试 / 隐藏等，由调用方决定 UI）。
  none,
}

/// 按 [reason] 归一到引导目标（本地维度 / 云端维度正交）。
LlmGuidanceTarget llmGuidanceFor(LlmUnavailableReason reason) {
  switch (reason) {
    // 本地维度：模型未选/未下载/加载/扫描失败 → 模型设置。
    case LlmUnavailableReason.noModelSelected:
    case LlmUnavailableReason.notDownloaded:
    case LlmUnavailableReason.loadError:
    case LlmUnavailableReason.scanFailed:
      return LlmGuidanceTarget.localModelSetup;
    // 云端维度：未配 Provider / key / endpoint 缺失 → AI 服务配置。
    case LlmUnavailableReason.noProviderConfigured:
    case LlmUnavailableReason.noApiKey:
    case LlmUnavailableReason.invalidEndpoint:
      return LlmGuidanceTarget.cloudProviderSetup;
    // 其余（内存不足 / 配额 / 网络 / 能力未落地）非「可导航配置」缺口，
    // 由调用方按自身文案/重试处理。
    case LlmUnavailableReason.insufficientMemory:
    case LlmUnavailableReason.quotaExceeded:
    case LlmUnavailableReason.networkUnavailable:
    case LlmUnavailableReason.notImplemented:
      return LlmGuidanceTarget.none;
  }
}
