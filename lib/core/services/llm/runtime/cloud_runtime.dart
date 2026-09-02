import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// ⚪ 占位/不可路由云端 runtime（RUNTIME-04）。
///
/// 两种触发场景，经 [reason] 区分（[checkStatus] 依此返回对应
/// [LlmUnavailableReason]，调用方据此给不同引导）：
/// - [LlmUnavailableReason.noProviderConfigured]：用户意图云端（`specificCloud`）
///   但未配置/无激活 Provider——**配置缺失**，引导去「设置 → AI 服务」配置；
/// - [LlmUnavailableReason.notImplemented]：真实云端能力未接线（能力未落地）——
///   [generate] 抛 [UnsupportedError]（设计意图：云端真实 API 接线前不伪装可用）。
///
/// 对应类名由 `_UnconfiguredCloud` → `_PlaceholderCloudRuntime`，曾统一表达
/// 「占位即不可用」；真实 Custom/Anthropic 落地后，「未配置 provider」与「能力
/// 未落地」须分开引导，故占位实例经工厂携带原因。
///
/// **C1 回落护栏（Phase 6 锁定）**：
/// - [supportsPlanning] 标为 `true` —— 仅**意图声明**：云端强模型*意图上*支持规划。
/// - [isPlanningImplemented] 显式 override 为 `false` —— **能力事实**：真实规划能力
///   尚未实现。路由层据此回落 [IntentMapStrategy]，避免误启用规划路径。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class _PlaceholderCloudRuntime extends LlmRuntime {
  /// 占位原因（默认「能力未落地」，与 factory 默认语义一致）。
  final LlmUnavailableReason _reason;

  const _PlaceholderCloudRuntime([this._reason = LlmUnavailableReason.notImplemented]);

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    // 故意抛错：占位骨架，真实云端调用在 Custom/Anthropic 接线后不再落此路径。
    throw UnsupportedError(
      '_PlaceholderCloudRuntime.generate() 未实现（占位不可路由 runtime）',
    );
  }

  @override
  void cancel() {
    // 占位空实现：当前未持有真实流式资源，无需取消逻辑（Phase 8/9/10 补真实取消）。
  }

  /// 意图声明：云端强模型*意图上*支持规划（占位 true）。
  ///
  /// 真实规划能力是否可用以 [isPlanningImplemented] 为准，二者不等价。
  @override
  bool get supportsPlanning => true;

  /// 能力事实：真实规划能力尚未实现（当前 false，Phase 8/9/10 实现后置 true）。
  ///
  /// 与 [LlmRuntime] 硬化后的默认 `=> false` 对齐，路由层据此回落 [IntentMapStrategy]。
  @override
  bool get isPlanningImplemented => false;

  /// 占位态无法保证结构化输出（真实规划未实现）。
  @override
  bool get supportsStructuredOutput => false;

  @override
  bool get isLocal => false;

  @override
  Future<LlmEndpointStatus> checkStatus() async => LlmEndpointStatus.unavailable(
        _reason,
      );

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 占位态无加载动作，noop（忽略 chatModel 入参，保证覆写签名兼容）。
  }

  @override
  Future<void> releaseResources() async {
    // 占位态未持有真实资源（Dio / 引擎），noop（与 [cancel]/[ensureReady] 一致）。
  }
}

/// 占位云端 runtime 工厂（取代原 [CloudRuntime] 导出符号）。
///
/// 保留顶层函数而非导出类：调用方不应依赖具体占位类名，统一经此工厂取得占位实例。
/// [reason] 区分「未配置 Provider」（引导去 AI 服务配置）与「能力未落地」
/// （[LlmUnavailableReason.notImplemented] 默认）。
LlmRuntime createPlaceholderCloudRuntime({
  LlmUnavailableReason reason = LlmUnavailableReason.notImplemented,
}) =>
    _PlaceholderCloudRuntime(reason);
