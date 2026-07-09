import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

/// 消息内容抽取抽象接口。
///
/// 仿 [PlatformCapability] 抽象接口：将不同模态消息统一抽取为纯文本，
/// 供 DynamicContextSelector / SmartReplyService 使用。
abstract class ContentExtractor {
  /// 从 [message] 抽取用于 AI 上下文/生成的纯文本。
  String extractText(MessageModel message);
}

/// 纯文本消息抽取（直接取 [MessageModel.content]）。
class TextOnlyContentExtractor implements ContentExtractor {
  @override
  String extractText(MessageModel m) => m.content;
}

/// 图片消息占位抽取（v1 不解析多模态，返回固定占位文案）。
///
/// 预留 `LlamaImageContent` 构造点：后续阶段接入真实图像理解时替换返回值。
class ImageContentExtractor implements ContentExtractor {
  @override
  String extractText(MessageModel m) => '[图片: 多模态功能即将推出]';
}

/// 语音消息占位抽取（v1 不解析多模态，返回固定占位文案）。
///
/// 预留音频理解构造点：后续阶段接入真实音频理解时替换返回值。
class AudioContentExtractor implements ContentExtractor {
  @override
  String extractText(MessageModel m) => '[语音: 多模态功能即将推出]';
}
