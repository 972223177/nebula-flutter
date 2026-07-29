import 'package:llamadart/llamadart.dart';

/// 推理通道抽象（可测性接缝，reconciliation #5）。
///
/// [LlamadartRuntime] 不直接依赖具类 [LlmEngineChannel]，而是依赖本抽象，
/// 使测试可用 [FakeInferenceChannel] 记录传入参数并回放伪造流，无需加载真实
/// 模型（无 Flutter 框架依赖的纯接口，便于单测）。
///
/// 签名与 [LlmEngineChannel.streamChat] 对齐（非破坏性），[LlmEngineChannel]
/// 直接 `implements InferenceChannel`。
abstract class InferenceChannel {
  /// 流式推理：基于对话历史 [history] 返回增量文本块流。
  ///
  /// 参数语义见 [LlmEngineChannel.streamChat]：[maxTokens] 长度上限、
  /// [temp] 采样温度、[penalty] 重复惩罚、[enableThinking] 思考链开关、
  /// [grammar] GBNF 受控解码串（null 不启用）。
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  });
}
