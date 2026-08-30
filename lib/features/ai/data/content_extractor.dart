import 'package:nebula_flutter/core/models/message_model.dart';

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
