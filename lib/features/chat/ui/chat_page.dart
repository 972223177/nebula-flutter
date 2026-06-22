import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/top_notification.dart';
import '../../../features/conversation/providers/conversation_list_provider.dart';
import '../providers/chat_notifier.dart';
import 'chat_input_bar.dart';
import 'message_bubble.dart';

/// 聊天页。
class ChatPage extends ConsumerStatefulWidget {
  final String conversationId;

  const ChatPage({super.key, required this.conversationId});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String _conversationTitle(String convId) {
    final convState = ref.read(conversationListProvider);
    if (convState is ConvListLoaded) {
      final conv = convState.conversations
          .where((c) => c.conversationId == convId)
          .firstOrNull;
      if (conv != null && conv.displayName.isNotEmpty) return conv.displayName;
    }
    return '聊天';
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final convId = widget.conversationId;
    final state = ref.watch(chatNotifierProvider(convId));
    final title = _conversationTitle(convId);

    ref.listen(chatNotifierProvider(convId), (prev, next) {
      if (next is ChatError && prev is! ChatError) {
        TopNotification.showError(context, next.message);
      }
      // 发送失败通知
      if (next is ChatLoaded &&
          prev is ChatLoaded &&
          next.sendError != null &&
          next.sendError != prev.sendError) {
        TopNotification.showError(context, next.sendError!);
      }
      if (next is ChatLoaded &&
          prev is ChatLoaded &&
          next.loadMoreError != null &&
          next.loadMoreError != prev.loadMoreError) {
        TopNotification.showError(context, next.loadMoreError!);
      }
      // 新消息自动滚底
      if (next is ChatLoaded && prev is ChatLoaded) {
        final prevLen = prev.messages.length;
        final nextLen = next.messages.length;
        if (nextLen > prevLen && next.messages.first.localId != prev.messages.first.localId) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
        }
      }
    });

    if (state is ChatLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(child: Text('加载失败: ${(state as ChatError).message}')),
      );
    }

    if (state is ChatLoaded) {
      final chat = state as ChatLoaded;
      final currentUserId = chat.currentUserId;

      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                reverse: true,
                itemCount: chat.messages.length,
                itemBuilder: (context, index) {
                  final msg = chat.messages[chat.messages.length - 1 - index];
                  final isMine = msg.senderUid == currentUserId;
                  return MessageBubble(message: msg, isMine: isMine);
                },
              ),
            ),
            ChatInputBar(
              onSend: (content) {
                ref
                    .read(chatNotifierProvider(convId).notifier)
                    .sendMessage(content);
              },
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
