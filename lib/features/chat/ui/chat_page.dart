import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../conversation/data/conversation_id_utils.dart';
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
    // CancelScope 在 ChatNotifier 中已处理生命周期：页面离开 → ref.onDispose →
    // cancelToken.cancel() → 所有 gRPC 请求丢弃 + Stream 订阅清理。
    super.dispose();
  }

  String _titleForState(ChatState s, ContactState contact) {
    // 优先从 ContactNotifier 取 peer 显示名（reactive，好友改名可实时更新）
    if (s is ChatLoaded && contact is ContactLoaded) {
      final peer = _peerUid(s.currentUserId);
      if (peer != null) {
        for (final f in contact.friends) {
          if (f.uid == peer) return f.display;
        }
      }
    }
    // 回退：路由传入的 title（会话列表已解析的名称）
    if (widget.title != null && widget.title!.isNotEmpty) return widget.title!;
    return widget.conversationId;
  }

  /// 从 conversationId 提取 peer UID（仅单聊有效）。
  int? _peerUid(int currentUserId) {
    return ConversationIdUtils.extractPeerUid(
      widget.conversationId,
      currentUserId,
    );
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
        title: const Text('删除好友'),
        content: Text('确定要删除好友「$display」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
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
    final contact = ref.watch(contactNotifierProvider);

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
        appBar: AppBar(title: Text(_titleForState(state, contact))),
        body: ShimmerList(
          itemCount: 6,
          builder: (index) => ShimmerMessageBubble(isMe: index.isEven),
        ),
      );
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(_titleForState(state, contact))),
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
          title: Text(_titleForState(state, contact)),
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
              )
            else
              PopupMenuButton<String>(
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'info',
                    child: Text('群组信息'),
                  ),
                ],
                onSelected: (v) {
                  if (v == 'info') {
                    context.push(
                      RoutePaths.groupInfo.replaceFirst(
                        ':groupId',
                        widget.conversationId,
                      ),
                    );
                  }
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
      appBar: AppBar(title: Text(_titleForState(state, contact))),
      body: const SizedBox.shrink(),
    );
  }
}
