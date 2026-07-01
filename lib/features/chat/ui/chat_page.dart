import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../../contact/providers/contact_notifier.dart';
import '../data/models/message_model.dart';
import '../providers/chat_notifier.dart';
import 'chat_input_bar.dart';
import 'message_bubble.dart';

/// 聊天页面。
class ChatPage extends ConsumerStatefulWidget {
  final String conversationId;
  final String? title;

  const ChatPage({
    super.key,
    required this.conversationId,
    this.title,
  });

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final ScrollController _scrollController = ScrollController();
  String? _previousError;

  @override
  void dispose() {
    _scrollController.dispose();
    // 退出页面时销毁 ChatNotifier，释放内存和订阅
    ref.invalidate(chatNotifierProvider(widget.conversationId));
    super.dispose();
  }

  String _titleForState(ChatState s) {
    if (widget.title != null) return widget.title!;
    // 从 ContactNotifier 获取 peer 显示名（reactive: ref.watch）
    final contact = ref.watch(contactNotifierProvider);
    if (s is ChatLoaded && contact is ContactLoaded) {
      final peer = _peerUid(s.currentUserId);
      if (peer != null) {
        for (final f in contact.friends) {
          if (f.uid == peer) return f.display;
        }
      }
    }
    return widget.conversationId;
  }

  /// 从 conversationId 提取 peer UID（仅单聊有效）。
  int? _peerUid(int currentUserId) {
    final parts = widget.conversationId.split('_');
    if (parts.length != 2) return null;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return null;
    return a == currentUserId ? b : a;
  }

  /// 获取 peer 显示名（用于删除确认）。
  String? _peerDisplay(int currentUserId) {
    final contact = ref.read(contactNotifierProvider);
    if (contact is! ContactLoaded) return null;
    final peer = _peerUid(currentUserId);
    if (peer == null) return null;
    for (final f in contact.friends) {
      if (f.uid == peer) return f.display;
    }
    return null;
  }

  Future<void> _deleteFriend(int currentUserId) async {
    final peer = _peerUid(currentUserId);
    final display = _peerDisplay(currentUserId) ?? '该好友';
    if (peer == null) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除好友「$display」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    try {
      await ref.read(contactNotifierProvider.notifier).deleteFriend(peer);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除好友「$display」')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final convId = widget.conversationId;
    final state = ref.watch(chatNotifierProvider(convId));

    // 副作用：sendError 变化时弹 SnackBar
    ref.listen<ChatState>(chatNotifierProvider(convId), (prev, next) {
      if (next is ChatLoaded && next.sendError != null) {
        if (next.sendError != _previousError) {
          _previousError = next.sendError;
          TopNotification.showErrorCtx(context, next.sendError!);
        }
      }
    });

    if (state is ChatLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(_titleForState(state))),
        body: ShimmerList(
          itemCount: 6,
          builder: (index) => ShimmerMessageBubble(isMe: index.isEven),
        ),
      );
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(_titleForState(state))),
        body: EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: ${state.message}',
          onRetry: () =>
              ref.invalidate(chatNotifierProvider(widget.conversationId)),
        ),
      );
    }

    if (state is ChatLoaded) {
      final chat = state;
      final currentUserId = chat.currentUserId;
      final isSingle = _peerUid(currentUserId) != null;

      return Scaffold(
        appBar: AppBar(
          title: Text(_titleForState(state)),
          actions: [
            if (isSingle)
              PopupMenuButton<String>(
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('删除好友'),
                  ),
                ],
                onSelected: (v) {
                  if (v == 'delete') _deleteFriend(currentUserId);
                },
              ),
          ],
        ),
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

    return Scaffold(
      appBar: AppBar(title: Text(_titleForState(state))),
      body: const SizedBox.shrink(),
    );
  }
}
