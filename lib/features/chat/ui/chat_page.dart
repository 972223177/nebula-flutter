import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../../ai/providers/chat_input_controller_provider.dart';
import '../../ai/providers/smart_reply_provider.dart';
import '../../ai/ui/oom_banner.dart';
import '../../ai/ui/smart_reply_panel.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../model_management/data/models/model_info.dart';
import '../../model_management/providers/model_provider.dart';
import '../../conversation/data/conversation_id_utils.dart';
import '../data/models/message_model.dart';
import '../providers/chat_notifier.dart';
import 'chat_input_bar.dart';
import 'message_bubble.dart';

/// 聊天页面 — 纯 UI，不持有业务逻辑。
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

class _ChatPageState extends ConsumerState<ChatPage>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  String? _previousError;
  bool _hasInitialScrolled = false;

  /// 缓存 SmartReply notifier 引用，供 dispose 安全调用。
  ///
  /// Riverpod 规定：State.dispose() 中直接用 `ref` 在 widget 已 unmount 时非法
  /// （BuildContext 已 deactivate）。官方建议：将 provider 状态保存到 State 字段，
  /// 于是在 initState 捕获 notifier，dispose 时直接调用其 cancel()（UI-05 取消链）。
  SmartReplyNotifier? _smartReplyNotifier;

  /// 提升的输入框 controller（与 ChatInputBar 复用同一实例）。
  ///
  /// C-1：用户输入经此 controller 的 listener 驱动 [SmartReplyNotifier.setInput]，
  /// 使智能回复栏在用户键入时显示（否则永远 Idle → Bar 隐藏）。
  TextEditingController? _inputController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _smartReplyNotifier =
        ref.read(smartReplyProvider(widget.conversationId).notifier);
    _inputController = ref.read(chatInputControllerProvider);
    // 注册监听：键入驱动 setInput；发送 clear() 触发空串 → setInput(null) → cancel()。
    _inputController!.addListener(_onInputChanged);
  }

  /// controller 文本变化回调：把当前输入推给 SmartReplyNotifier（C-1 修复）。
  void _onInputChanged() {
    final ctrl = _inputController;
    if (ctrl == null) return;
    ref
        .read(smartReplyProvider(widget.conversationId).notifier)
        .setInput(ctrl.text);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 进后台（paused）不强制取消 AI 流，保留 Ready 候选（10-UI-SPEC 默认决策）；
    // 恢复（resumed）亦无需额外动作。仅做观察者配对，无副作用。
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // 移除输入监听并清空输入（取消 AI 流 + 避免悬挂引用，UI-05 dispose 场景）。
    _inputController?.removeListener(_onInputChanged);
    _inputController = null;
    // ChatPage 销毁：取消在途 AI 流（UI-05，dispose 场景）。
    // 使用 initState 缓存的 notifier 引用，避免在 dispose 中经 ref 访问已 unmount 的 widget。
    _smartReplyNotifier?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// 删除好友（UI 编排：弹框 + API + 反馈）。
  Future<void> _deleteFriend(int currentUserId) async {
    final convId = widget.conversationId;
    final state = ref.read(chatNotifierProvider(convId));
    final display = (state is ChatLoaded) ? state.displayTitle : convId;
    final peer = ConversationIdUtils.extractPeerUid(convId, currentUserId);
    if (peer == null) return;

    await NebulaDialog.confirmAsync(
      context,
      title: '删除好友',
      message: '确定要删除好友「$display」吗？',
      confirmStyle: NebulaDialogStyle.destructive,
      confirmText: '删除',
      loadingMessage: '正在删除...',
      onConfirm: () async {
        final chatToken =
            ref.read(chatNotifierProvider(convId).notifier).cancelToken;
        await ref
            .read(contactNotifierProvider.notifier)
            .deleteFriend(peer, cancelToken: chatToken);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已删除好友「$display」')),
          );
        }
        return true;
      },
    );
    // dialog 内部已处理重试/取消，此处无需额外逻辑
  }

  /// 标题（Notifier 同步计算，立即可用）。
  String _title(ChatState s) => s.displayTitle;

  @override
  Widget build(BuildContext context) {
    final convId = widget.conversationId;
    final state = ref.watch(chatNotifierProvider(convId));

    // 副作用: 首次进入滚底 + sendError 变化弹通知
    ref.listen<ChatState>(chatNotifierProvider(convId), (prev, next) {
      if (next is ChatLoaded && !_hasInitialScrolled) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!_scrollController.hasClients) return;
          _scrollController.jumpTo(_scrollController.position.minScrollExtent);
          _hasInitialScrolled = true;
        });
      }
      if (next is ChatLoaded && next.sendError != null) {
        if (next.sendError != _previousError) {
          _previousError = next.sendError;
          TopNotification.showErrorCtx(context, next.sendError!);
        }
      }
    });

    if (state is ChatLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(_title(state))),
        body: ShimmerList(
          itemCount: 6,
          builder: (index) => ShimmerMessageBubble(isMe: index.isEven),
        ),
      );
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(_title(state))),
        body: EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: ${state.message}',
          onRetry: () => ref.invalidate(chatNotifierProvider(convId)),
        ),
      );
    }

    if (state is ChatLoaded) {
      final chat = state;
      final currentUserId = chat.currentUserId;
      final isSingle = ConversationIdUtils.extractPeerUid(convId, currentUserId) != null;

      // 面板化改造：保留 smartReplyProvider 常驻（provider 生命周期由面板
      // openPanel/closePanel 管理，此处仅维持引用，避免 autoDispose 卸载）。
      ref.watch(smartReplyProvider(convId));
      final aiState = ref.watch(modelProviderProvider);
      final aiEnabled = aiState is ModelProviderReady && aiState.aiEnabled;
      final hasChatModel = aiState is ModelProviderReady &&
          aiState.downloadedIds.any(
            (id) => kModelScopeModels.any((m) => m.id == id && !m.isEmbedding),
          );

      return Scaffold(
        // UI-03：键盘弹起时推挤内容上移，避免输入栏被遮挡。
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          title: Text(_title(state)),
          actions: [
            PopupMenuButton<String>(
              itemBuilder: (_) => [
                if (isSingle)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('删除好友'),
                  )
                else
                  const PopupMenuItem(
                    value: 'info',
                    child: Text('群组信息'),
                  ),
              ],
              onSelected: (v) {
                if (v == 'delete') {
                  _deleteFriend(currentUserId);
                } else if (v == 'info') {
                  context.push(
                    RoutePaths.groupInfo.replaceFirst(':groupId', convId),
                  );
                }
              },
            ),
          ],
        ),
        body: Column(
          children: [
            const OomBanner(),
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                reverse: true,
                itemCount: chat.messages.length,
                itemBuilder: (context, index) {
                  final msg = chat.messages[index];
                  return MessageBubble(
                    message: msg,
                    isMine: msg.senderUid == currentUserId,
                    onRetry: msg.status == MessageStatus.failed
                        ? () => ref
                            .read(chatNotifierProvider(convId).notifier)
                            .retryMessage(msg.localId)
                        : null,
                  );
                },
              ),
            ),
            if (!chat.isDissolved) ...[
              ChatInputBar(
                onSend: (content) {
                  ref
                      .read(chatNotifierProvider(convId).notifier)
                      .sendMessage(content);
                  // 用户发消息 → 取消 AI 流 + 清空候选（UI-05，发消息场景）。
                  ref
                      .read(smartReplyProvider(convId).notifier)
                      .cancel();
                },
                controller: ref.watch(chatInputControllerProvider),
                aiAvailable: aiEnabled && hasChatModel,
                onAiTap: () => showSmartReplyPanel(
                  context,
                  conversationId: convId,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(_title(state))),
      body: const SizedBox.shrink(),
    );
  }
}
