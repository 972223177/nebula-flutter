import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/top_notification.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../conversation/providers/conversation_list_provider.dart';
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
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // 反向列表：position.pixels 接近 maxScrollExtent 时表示滚到顶部（历史消息）
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 100) {
      ref.read(chatNotifierProvider(widget.conversationId).notifier).loadMore();
    }
  }

  String _conversationTitle(String convId) {
    final convState = ref.read(conversationListProvider);
    if (convState case ConvListLoaded(conversations: final list)) {
      final c = list.where((c) => c.conversationId == convId).firstOrNull;
      if (c != null && c.displayName.isNotEmpty) return c.displayName;
    }
    return convId;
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
        TopNotification.showError(next.message);
      }
      // 发送失败通知
      if (next is ChatLoaded &&
          prev is ChatLoaded &&
          next.sendError != null &&
          next.sendError != prev.sendError) {
        TopNotification.showError(next.sendError!);
      }
      if (next is ChatLoaded &&
          prev is ChatLoaded &&
          next.loadMoreError != null &&
          next.loadMoreError != prev.loadMoreError) {
        TopNotification.showError(next.loadMoreError!);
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
        body: ShimmerList(
          itemCount: 6,
          builder: (index) => ShimmerMessageBubble(isMe: index.isEven),
        ),
      );
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: ${state.message}',
          onRetry: () => ref
              .invalidate(chatNotifierProvider(widget.conversationId)),
        ),
      );
    }

    if (state is ChatLoaded) {
      final chat = state;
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
                  final msg = chat.messages[index];
                  final isMine = msg.senderUid == currentUserId;
                  return MessageBubble(
                    message: msg,
                    isMine: isMine,
                    onRetry: msg.status == MessageStatus.failed
                        ? () => ref
                            .read(chatNotifierProvider(convId).notifier)
                            .retryMessage(msg.localId)
                        : null,
                  );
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
