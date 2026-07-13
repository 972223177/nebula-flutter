/// 模型能力枚举。
enum ModelCapability {
  /// 文本生成（智能回复/润色）。
  textGeneration,

  /// 图像理解（多模态，v1 未实现）。
  imageUnderstanding,

  /// 音频理解（多模态，v1 未实现）。
  audioUnderstanding,
}

/// 多模态提示注入预留（占位常量/方法）。
///
/// v1 模型均为纯文本模型，[forCapabilities] 在仅含 [ModelCapability.textGeneration]
/// 时返回约束提示，供 Prompt 构建预留注入点，避免模型误判多模态输入。
class ModalityHints {
  static const String _textOnlyHint =
      '[注意: 当前模型仅支持文本，图片/语音内容将以占位符表示]';

  /// 根据模型能力集返回 Prompt 预留提示文本；非纯文本模型返回空串。
  static String forCapabilities(Set<ModelCapability> caps) {
    if (caps.length == 1 && caps.contains(ModelCapability.textGeneration)) {
      return _textOnlyHint;
    }
    return '';
  }
}

/// MiniCPM5-1B 能力集（纯文本）。
const Set<ModelCapability> kMiniCpmCapabilities = {ModelCapability.textGeneration};

/// Qwen2.5-1.5B-Instruct 能力集（纯文本）。
const Set<ModelCapability> kQwenCapabilities = {ModelCapability.textGeneration};
