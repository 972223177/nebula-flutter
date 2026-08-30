import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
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
  });
}
