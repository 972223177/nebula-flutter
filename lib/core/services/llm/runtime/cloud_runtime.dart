import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// ⚪ 骨架，仅接口（RUNTIME-04）。
///
/// 云端 LLM 运行时占位实现，接口严格对齐 [LlamadartRuntime]（同一套方法签名），
/// 确保 Phase 8/9/10 落地真实云端调用时可直接替换实现、不破坏调用方契约。
///
/// **C1 回落护栏（Phase 6 锁定）**：
/// - [supportsPlanning] 标为 `true` —— 仅**意图声明**：云端强模型*意图上*支持规划。
/// - [isPlanningImplemented] 显式 override 为 `false` —— **能力事实**：真实规划能力
///   尚未实现。路由层据此回落 [IntentMapStrategy]，避免误启用规划路径。
///
/// 因此 [generate] 故意抛 [UnsupportedError]（设计意图，非 bug）：云端真实 API 属
/// Phase 8/9/10 范畴，当前仅保留接口。
///
/// [checkStatus] override 为 [LlmUnavailableReason.notImplemented]（取代默认
/// `available()`），诚实声明「占位即不可用」——避免调用方用默认 available 门禁放行
/// 一个必然崩溃 [generate] 的 runtime。对应类名由 `_UnconfiguredCloud` 改为
/// `_PlaceholderCloudRuntime`，消除「未配置」语义误导（占位本质是能力未落地，而非
/// 用户配置缺失）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class _PlaceholderCloudRuntime extends LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    // 故意抛错：占位骨架，真实云端调用在 Phase 8/9/10 才落地。
    throw UnsupportedError(
      '_PlaceholderCloudRuntime.generate() 未实现，Phase 8/9/10 才落地真实云端调用',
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
  Future<LlmEndpointStatus> checkStatus() async =>
      const LlmEndpointStatus.unavailable(LlmUnavailableReason.notImplemented);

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
/// 保留顶层函数而非导出类：调用方不应依赖具体占位类名（[CloudRuntime] 曾在
/// §2.5 改名为 [_PlaceholderCloudRuntime] 以消「未配置」误导），统一经此工厂取得
/// 占位实例。
LlmRuntime createPlaceholderCloudRuntime() => _PlaceholderCloudRuntime();
