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
/// 本文件为纯 Dart，**不 import package:flutter**。
class CloudRuntime implements LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    // 故意抛错：CloudRuntime 为占位骨架，真实云端调用在 Phase 8/9/10 才落地。
    throw UnsupportedError(
      'CloudRuntime.generate() 未实现，Phase 8/9/10 才落地真实云端调用',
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
}
