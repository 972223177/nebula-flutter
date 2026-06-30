import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';

void main() {
  test('ChatPage 应可导入', () {
    expect(const ChatPage(conversationId: 'test'), isA<ChatPage>());
  });
}
