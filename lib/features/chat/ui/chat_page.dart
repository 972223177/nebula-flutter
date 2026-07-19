import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../../core/widgets/nebula_app_bar.dart';
import '../../../core/widgets/nebula_refreshable.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../../ai/providers/chat_input_controller_provider.dart';
import '../../ai/providers/smart_reply_provider.dart';
import '../../ai/ui/oom_banner.dart';
import '../../ai/ui/smart_reply_panel.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../model_management/providers/model_provider.dart';
import '../../conversation/data/conversation_id_utils.dart';
import '../data/models/message_model.dart';
import '../providers/chat_notifier.dart';
import 'chat_input_bar.dart';
import 'message_bubble.dart';

/// 聊天页面 — 纯 UI，不持有业务逻辑。
class ChatPage extends ConsumerStatefulWidget {
  final String conversationId;

  const ChatPage({super.key, required this.conversationId});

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
    _smartReplyNotifier = ref.read(
      smartReplyProvider(widget.conversationId).notifier,
    );
    _inputController = ref.read(
      chatInputControllerProvider(widget.conversationId),
    );
    // 注册监听：键入驱动 setInput；发送 clear() 触发空串 → setInput(null) → cancel()。
    _inputController!.addListener(_onInputChanged);
    // 分页：滚动到顶部（更旧消息一侧）自动加载历史。
    _scrollController.addListener(_onScroll);
  }

  /// controller 文本变化回调：把当前输入推给 SmartReplyNotifier（C-1 修复）。
  void _onInputChanged() {
    final ctrl = _inputController;
    if (ctrl == null) return;
    ref
        .read(smartReplyProvider(widget.conversationId).notifier)
        .setInput(ctrl.text);
  }

  /// 分页加载触发：滚动到顶部（更旧消息一侧）时自动拉取历史。
  ///
  /// 列表使用 `reverse: true`：最新消息在底部(`minScrollExtent`)，
  /// 更旧消息在顶部(`maxScrollExtent`)。触顶且仍有更多历史时调用
  /// [ChatNotifier.loadMore]（其自带 `hasMore`/`isLoadingMore` 守卫，避免重复请求）。
  ///
  /// 守卫：内容未溢出或仍停留在底部(`pixels<=0`)时不触发，避免打开会话即自动加载；
  /// 需用户向上滚动接近顶部才触发。
  static const double _kLoadMoreTriggerPx = 200;

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0 || pos.pixels <= 0) return;
    if (pos.pixels >= pos.maxScrollExtent - _kLoadMoreTriggerPx) {
      if (!mounted) return;
      final s = ref.read(chatNotifierProvider(widget.conversationId));
      if (s is! ChatLoaded || !s.hasMore || s.isLoadingMore) return;
      ref.read(chatNotifierProvider(widget.conversationId).notifier).loadMore();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 进后台（paused）不强制取消 AI 流，保留 Ready 候选（10-UI-SPEC 默认决策）；
    // 恢复（resumed）亦无需额外动作。仅做观察者配对，无副作用。
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // 移除分页滚动监听，避免悬挂引用。
    _scrollController.removeListener(_onScroll);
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
        final chatToken = ref
            .read(chatNotifierProvider(convId).notifier)
            .cancelToken;
        await ref
            .read(contactNotifierProvider.notifier)
            .deleteFriend(peer, cancelToken: chatToken);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('已删除好友「$display」')));
        }
        return true;
      },
    );
    // dialog 内部已处理重试/取消，此处无需额外逻辑
  }

  /// 标题（Notifier 同步计算，立即可用）。
  String _title(ChatState s) => s.displayTitle;

  /// 安全标题：未加载到会话名时回退为「聊天」，避免向用户暴露原始 conversationId。
  String _safeTitle(ChatState s) =>
      s.displayTitle == s.conversationId ? '聊天' : s.displayTitle;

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
      return NebulaScaffold(
        appBar: NebulaAppBar(titleText: _safeTitle(state)),
        body: ShimmerList(
          itemCount: 6,
          builder: (index) => ShimmerMessageBubble(isMe: index.isEven),
        ),
      );
    }

    if (state is ChatError) {
      return NebulaScaffold(
        appBar: NebulaAppBar(titleText: _safeTitle(state)),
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
      final isSingle =
          ConversationIdUtils.extractPeerUid(convId, currentUserId) != null;

      // 面板化改造：保留 smartReplyProvider 常驻（provider 生命周期由面板
      // openPanel/closePanel 管理，此处仅维持引用，避免 autoDispose 卸载）。
      ref.watch(smartReplyProvider(convId));

      return NebulaScaffold(
        // UI-03：键盘弹起时推挤内容上移，避免输入栏被遮挡。
        resizeToAvoidBottomInset: true,
        appBar: NebulaAppBar(
          titleText: _title(state),
          actions: [
            PopupMenuButton<String>(
              itemBuilder: (_) => [
                if (isSingle)
                  const PopupMenuItem(value: 'delete', child: Text('删除好友'))
                else
                  const PopupMenuItem(value: 'info', child: Text('群组信息')),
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
            if (chat.syncError != null)
              _ChatSyncErrorBanner(
                message: chat.syncError!,
                onRetry: () =>
                    ref.read(chatNotifierProvider(convId).notifier).retrySync(),
              ),
            Expanded(
              child: NebulaRefreshable(
                // 反向列表(reverse:true)：历史加载位于顶部(更旧消息一侧)，
                // 由下方手动滚动监听 [_onScroll] 触发 [ChatNotifier.loadMore]；
                // 不启用 onLoad——footer 在反向列表会落于顶部，且短列表会误触发循环加载。
                child: ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  // 顶部(更旧消息一侧)在加载中 / 加载失败时追加一个占位项。
                  itemCount:
                      chat.messages.length +
                      (chat.isLoadingMore || chat.loadMoreError != null
                          ? 1
                          : 0),
                  itemBuilder: (context, index) {
                    // 顶部占位：加载失败优先显示重试，否则显示加载指示。
                    if (index == chat.messages.length) {
                      if (chat.loadMoreError != null) {
                        return _ChatHistoryLoadError(
                          onRetry: () => ref
                              .read(chatNotifierProvider(convId).notifier)
                              .loadMore(),
                        );
                      }
                      return const _ChatHistoryLoadIndicator();
                    }
                    final msg = chat.messages[index];
                    return MessageBubble(
                      key: ValueKey(msg.localId),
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
            ),
            if (!chat.isDissolved) ...[
              // 仅输入栏子树订阅模型状态：[Consumer] 局部 watch [aiChatAvailableProvider]，
              // 模型下载/启用变化只重建输入栏，不再触发整个 ChatPage 顶层 build。
              Consumer(
                builder: (context, ref, _) => ChatInputBar(
                  onSend: (content) {
                    // 返回 Future 供输入栏展示「发送中」状态（2.4 反馈补全）。
                    final future = ref
                        .read(chatNotifierProvider(convId).notifier)
                        .sendMessage(content);
                    // 用户发消息 → 取消 AI 流 + 清空候选（UI-05，发消息场景）。
                    ref.read(smartReplyProvider(convId).notifier).cancel();
                    return future;
                  },
                  controller: ref.watch(
                    chatInputControllerProvider(widget.conversationId),
                  ),
                  aiAvailable: ref.watch(aiChatAvailableProvider),
                  onAiTap: () =>
                      showSmartReplyPanel(context, conversationId: convId),
                  onAiUnavailableTap: () => context.push(RoutePaths.modelSetup),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return NebulaScaffold(
      appBar: NebulaAppBar(titleText: _safeTitle(state)),
      body: const SizedBox.shrink(),
    );
  }
}

/// 聊天页顶部（更旧消息一侧）历史加载指示。
///
/// 列表 `reverse: true`，该占位渲染在列表最顶端，用户向上翻历史时可见。
class _ChatHistoryLoadIndicator extends StatelessWidget {
  const _ChatHistoryLoadIndicator();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// 首屏服务端同步失败的内联重试横幅（非破坏性）。
///
/// 本地消息已通过 Drift 加载展示，仅因服务端同步超时/失败而无法刷新最新消息，
/// 故不整页降级为错误，而是顶部提示并允许重试（local-first）。
class _ChatSyncErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ChatSyncErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      color: scheme.errorContainer,
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重试'),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}

/// 聊天页顶部历史加载失败，提供重试入口。
class _ChatHistoryLoadError extends StatelessWidget {
  final VoidCallback onRetry;

  const _ChatHistoryLoadError({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Center(
        child: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('加载失败，点击重试'),
          style: TextButton.styleFrom(foregroundColor: scheme.error),
        ),
      ),
    );
  }
}
