import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';

void main() {
  test('ConversationListPage 应可导入', () {
    expect(const ConversationListPage(), isA<ConversationListPage>());
  });
}
