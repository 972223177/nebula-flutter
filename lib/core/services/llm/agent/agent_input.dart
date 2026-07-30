/// Agent 输入（不可变值对象）。
///
/// 由上层（如 AssistantPage / Notifier）构造后传入 [Agent.run]。仅携带意图名
/// 与原生参数 Map，不依赖任何框架类型，保证纯 Dart 可在无 Flutter 测试下独立构造。
library;

/// Agent 调用输入。
///
/// [intent] 为意图标识（如 `'polish'` / `'reply'`），由 [IntentMapStrategy] 或
/// [LlmPlannerStrategy] 解析为 Skill 计划；[params] 为透传给 Skill 的原始参数；
/// [userMessage] 可选，承载用户原文（供 LLM 规划参考）。
final class AgentInput {
  /// 意图标识（如 `'polish'`）。
  final String intent;

  /// 透传给 Skill 的原始参数。
  final Map<String, dynamic> params;

  /// 可选用户原文（供规划参考）。
  final String? userMessage;

  const AgentInput({
    required this.intent,
    this.params = const {},
    this.userMessage,
  });

  @override
  String toString() =>
      'AgentInput(intent: $intent, params: $params, userMessage: $userMessage)';
}
