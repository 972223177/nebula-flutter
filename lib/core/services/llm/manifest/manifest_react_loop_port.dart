/// ReAct 循环端口（core 接口，Skill 动态化 §6.3）。
///
/// [ManifestSkill] 的 `reactLoop` mode 委托现有 ReAct 循环执行。ReAct 循环
/// （`AssistantService.processMessageStream`）在 feature 层，core 不得反向依赖
/// feature——故抽象本端口，feature 层实现（包装 [AssistantService]）、组合根注入。
///
/// **签名对齐**：真实 ReAct 循环是 `Stream<String> processMessageStream(...)`
/// （返回流，逐 chunk 产出打字机效果），不得折叠为单 Future。
/// 会话级上下文（sessionId / personaId）由调用方经 [query] 一并透传。
abstract class ManifestReactLoopPort {
  /// 执行 ReAct 循环，产出流式文本 chunk。
  Stream<String> processMessageStream({
    String? sessionId,
    String? personaId,
    required String query,
    Object? cancelToken,
  });
}
