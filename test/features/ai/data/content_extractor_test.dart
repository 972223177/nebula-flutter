import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';

MessageModel _msg(String content, {ChatContentType type = ChatContentType.TEXT}) => MessageModel(
      localId: '1',
      conversationId: 'c',
      senderUid: 1,
      content: content,
      messageType: type,
      clientTs: 0,
    );

void main() {
  group('ContentExtractor', () {
    test('TextOnlyContentExtractor 直接取 content', () {
      expect(TextOnlyContentExtractor().extractText(_msg('你好')), '你好');
    });

    test('ImageContentExtractor 返回占位文案', () {
      expect(
        ImageContentExtractor().extractText(_msg('x', type: ChatContentType.TEXT)),
        '[图片: 多模态功能即将推出]',
      );
    });

    test('AudioContentExtractor 返回占位文案', () {
      expect(
        AudioContentExtractor().extractText(_msg('x', type: ChatContentType.TEXT)),
        '[语音: 多模态功能即将推出]',
      );
    });
  });
}
