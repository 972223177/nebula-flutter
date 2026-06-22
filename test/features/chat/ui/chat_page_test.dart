import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';

// ==========================================================================
// Test Helpers
// ==========================================================================

/// Fake ChatNotifier — 扩展自 ChatNotifier 以兼容类型系统
class FakeChatNotifier extends ChatNotifier {
  final ChatState _fakeState;

  FakeChatNotifier(this._fakeState, {required String convId})
      : super(convId);

  @override
  ChatState build() => _fakeState;
}

/// 使用 ProviderContainer 构建测试 widget
Widget buildChatPageApp(ChatState state) {
  return ProviderScope(
    overrides: [
      chatNotifierProvider.overrideWith(
        () => FakeChatNotifier(state, convId: 'conv-1'),
      ),
      authStatusProvider.overrideWithValue(AuthStatus.authenticated),
    ],
    child: const MaterialApp(
      home: ChatPage(conversationId: 'conv-1'),
    ),
  );
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  testWidgets('ChatPage loading 状态 应显示加载指示器', (tester) async {
    await tester.pumpWidget(
      buildChatPageApp(ChatLoading(conversationId: 'conv-1')),
    );

    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('ChatPage 显示消息列表', (tester) async {
    await tester.pumpWidget(
      buildChatPageApp(
        ChatLoaded(
          conversationId: 'conv-1',
          messages: [
            MessageModel(
              localId: 'msg-1',
              conversationId: 'conv-1',
              senderUid: 100,
              content: '你好',
              status: MessageStatus.sent,
              clientTs: 1000,
              serverTs: 1000,
            ),
            MessageModel(
              localId: 'msg-2',
              conversationId: 'conv-1',
              senderUid: 200,
              content: '最近怎么样？',
              status: MessageStatus.delivered,
              clientTs: 2000,
              serverTs: 2000,
            ),
          ],
          currentUserId: 100,
        ),
      ),
    );

    await tester.pump();

    expect(find.text('你好'), findsOneWidget);
    expect(find.text('最近怎么样？'), findsOneWidget);
  });

  testWidgets('ChatPage 错误状态 应显示错误信息', (tester) async {
    await tester.pumpWidget(
      buildChatPageApp(
        ChatError(conversationId: 'conv-1', message: '网络错误'),
      ),
    );

    await tester.pump();

    expect(find.textContaining('网络错误'), findsOneWidget);
  });
}
