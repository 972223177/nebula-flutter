import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/widgets/nebula_chat_banner.dart';
import 'package:nebula_flutter/core/widgets/nebula_refreshable.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/oom_monitor_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_panel.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/chat/ui/chat_input_bar.dart';
import 'package:nebula_flutter/features/chat/ui/message_bubble.dart';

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

  /// 已播放入场动画的消息 localId（PERF-08）：ListView 滚动时 item 滚出
  /// cacheExtent 销毁、滚回重建，[Entrance] 会重新播放 300ms 动画——快速
  /// 滚动聊天记录时连续触发动画是 jank 源。仅**新增**消息首次入场播放，
  /// 滚动重建（id 已在集合内）直接渲染无动画。
  final Set<String> _enteredMessageIds = {};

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

  /// AI 面板是否展开（输入框下方内嵌紧凑条）。
  ///
  /// 用 [ValueNotifier] 管理：ChatPage 是大 Widget（消息列表 + 输入栏），若用
  /// setState 重建整棵子树会重建消息列表，性能代价高。输入框图标与面板分别用
  /// `ValueListenableBuilder` 局部监听，只重建受影响的小子树（大 Widget 禁 setState）。
  final ValueNotifier<bool> _aiPanelOpen = ValueNotifier<bool>(false);

  /// 提升的输入框 FocusNode（键盘互斥：聚焦输入框 → 收起面板 + 唤起键盘）。
  FocusNode? _inputFocusNode;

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
    // 提升的 FocusNode：键盘互斥（聚焦输入框 → 收起 AI 面板 + 唤起键盘）。
    final focusNode = ref.read(
      chatInputFocusProvider(widget.conversationId),
    );
    _inputFocusNode = focusNode;
    focusNode.addListener(_onInputFocusChanged);
    // 注册监听：键入驱动 setInput；发送 clear() 触发空串 → setInput(null) → cancel()。
    _inputController!.addListener(_onInputChanged);
    // 分页：滚动到顶部（更旧消息一侧）自动加载历史。
    _scrollController.addListener(_onScroll);
  }

  /// 输入框聚焦变化：聚焦（键盘弹出）→ 收起 AI 面板（面板与键盘互斥）。
  void _onInputFocusChanged() {
    if (_inputFocusNode?.hasFocus ?? false) {
      _collapseAiPanel(keepFocus: false);
    }
  }

  /// 展开 / 收起 AI 面板（点发送按钮左侧 ✨ 图标 toggle）。
  ///
  /// 键盘互斥：展开面板时收起键盘（`FocusScope.unfocus`），panel 占用键盘位置
  /// 把输入框顶上去；收起面板时焦点回输入框（唤起键盘）。
  ///
  /// 用 `ref.read` 每次取当前活跃 notifier，而非缓存的 `_smartReplyNotifier`：
  /// provider 是 autoDispose，ChatPage 初始 ChatLoading 阶段 line 276 的 watch
  /// 未建立时 provider 可能被 dispose 重建，缓存的旧实例 `ref.mounted=false`，
  /// 导致 `openPanel`/`closePanel` 静默失效（不触发生成、panelOpen 恒 false）。
  void _toggleAiPanel() {
    if (_aiPanelOpen.value) {
      _collapseAiPanel(keepFocus: false);
    } else {
      ref.read(smartReplyProvider(widget.conversationId).notifier).openPanel();
      _aiPanelOpen.value = true;
      FocusScope.of(context).unfocus();
    }
  }

  /// 收起 AI 面板（候选填入 / 输入框聚焦 / 点 ✨ 收起时调用）。
  ///
  /// [keepFocus] 为 true 时焦点回输入框（唤起键盘继续输入）。
  void _collapseAiPanel({bool keepFocus = true}) {
    if (_aiPanelOpen.value) {
      _aiPanelOpen.value = false;
      ref.read(smartReplyProvider(widget.conversationId).notifier).closePanel();
    }
    if (keepFocus) {
      _inputFocusNode?.requestFocus();
    }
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
    // 移除输入框焦点监听，避免悬挂引用。
    _inputFocusNode?.removeListener(_onInputFocusChanged);
    _inputFocusNode = null;
    _aiPanelOpen.dispose();
    // ChatPage 销毁：取消在途 AI 流（UI-05，dispose 场景）。
    // 使用 initState 缓存的 notifier 引用，避免在 dispose 中经 ref 访问已 unmount 的 widget。
    // 传 resetState: false —— dispose 阶段禁止同步修改 provider 状态（Riverpod 在
    // finalizeTree 抛断言），此处仅回收资源，状态重置交由 provider 自身的 onDispose/
    // 重新 build 处理（见 SmartReplyNotifier.cancel）。
    _smartReplyNotifier?.cancel(resetState: false);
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

  /// 安全标题：未加载到会话名时回退为「聊天」，避免向用户暴露原始 conversationId。
  String _safeTitle(ChatState s) =>
      s.displayTitle == s.conversationId ? '聊天' : s.displayTitle;

  @override
  Widget build(BuildContext context) {
    final convId = widget.conversationId;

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

    // B-2 窄化订阅：顶层仅 select「是否已加载」阶段判别符。每条新消息到达
    // （ChatLoaded.copyWith 整列表替换）不再触发 ChatPage 本体重建——AppBar /
    // 输入栏 / AI 面板 / 横幅等子树经下方各 Consumer 以 select 局部订阅窄字段。
    final isLoaded = ref.watch(
      chatNotifierProvider(convId).select((s) => s is ChatLoaded),
    );

    if (!isLoaded) {
      // ChatLoading / ChatError / 兜底：低频瞬态分支，整页 watch 无帧率影响。
      return _buildUnloaded(convId);
    }
    return _buildLoaded(convId);
  }

  /// 未加载分支（ChatLoading / ChatError / 兜底）。
  ///
  /// 这些状态在页面生命周期内只出现一到两次（首屏 / invalidate），整页 watch
  /// 不构成帧率热点，保持简单全量订阅。
  Widget _buildUnloaded(String convId) {
    return Consumer(builder: (context, ref, _) {
      final state = ref.watch(chatNotifierProvider(convId));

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

      return NebulaScaffold(
        appBar: NebulaAppBar(titleText: _safeTitle(state)),
        body: const SizedBox.shrink(),
      );
    });
  }

  /// 已加载分支：按字段变更频率分档局部订阅（B-2）。
  ///
  /// | 子树 | 订阅字段 | 变更频率 |
  /// |------|---------|---------|
  /// | AppBar | displayTitle / currentUserId | 登录、改名时 |
  /// | syncError 横幅 | syncError | 偶发 |
  /// | 消息列表 | 完整 ChatLoaded | **每条消息**（虚拟化 ListView 缓冲） |
  /// | 输入栏可见性 | isDissolved | 极少 |
  Widget _buildLoaded(String convId) {
    return NebulaScaffold(
      // UI-03：键盘弹起时推挤内容上移，避免输入栏被遮挡。
      resizeToAvoidBottomInset: true,
      // B-2：AppBar 局部订阅由 [_ChatAppBar] 承担——仅订阅 displayTitle /
      // currentUserId 等低频字段，消息到达不重建 AppBar。
      appBar: _ChatAppBar(
        conversationId: convId,
        onDeleteFriend: _deleteFriend,
      ),
      body: Column(
        children: [
          // OOM 横幅：独立 Widget 自有 _dismissed 状态，
          // 关闭时仅重建自身子树，不触发 _ChatPageState 全页 setState。
          const _OomBannerSection(),
          // syncError 横幅：仅订阅 syncError 字段（偶发变更）。
          Consumer(builder: (context, ref, _) {
            final syncError = ref.watch(
              chatNotifierProvider(convId)
                  .select((s) => s is ChatLoaded ? s.syncError : null),
            );
            if (syncError == null) return const SizedBox.shrink();
            return NebulaChatBanner.banner(
              type: ChatBannerType.syncError,
              message: syncError,
              onRetry: () => ref
                  .read(chatNotifierProvider(convId).notifier)
                  .retrySync(),
            );
          }),
          Expanded(
            // 仅列表子树订阅完整 ChatLoaded：每条消息到达只重建虚拟化
            // ListView，AppBar / 输入栏 / AI 面板不再随之 rebuild（B-2 核心）。
            child: Consumer(builder: (context, ref, _) {
              final chat = ref.watch(chatNotifierProvider(convId));
              if (chat is! ChatLoaded) return const SizedBox.shrink();
              final currentUserId = chat.currentUserId;

              return NebulaRefreshable(
                // 反向列表(reverse:true)：历史加载位于顶部(更旧消息一侧)，
                // 由手动滚动监听 [_onScroll] 触发 [ChatNotifier.loadMore]；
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
                        return NebulaChatBanner.banner(
                          type: ChatBannerType.error,
                          message: chat.loadMoreError!,
                          onRetry: () => ref
                              .read(chatNotifierProvider(convId).notifier)
                              .loadMore(),
                        );
                      }
                      return const NebulaChatBanner.banner(
                        type: ChatBannerType.loading,
                        message: '',
                      );
                    }
                    final msg = chat.messages[index];
                    final isMine = msg.senderUid == currentUserId;
                    final bubble = MessageBubble(
                      key: ValueKey(msg.localId),
                      message: msg,
                      isMine: isMine,
                      onRetry: msg.status == MessageStatus.failed
                          ? () => ref
                                .read(chatNotifierProvider(convId).notifier)
                                .retryMessage(msg.localId)
                          : null,
                    );
                    // PERF-08：仅新增消息首次入场播放动画；滚动重建直接渲染。
                    if (_enteredMessageIds.add(msg.localId)) {
                      return Entrance(
                        key: ValueKey(msg.localId),
                        scaleBegin: isMine ? 0.8 : 1,
                        slideBegin: isMine ? null : const Offset(0, 1),
                        duration: isMine
                            ? AppMotion.medium
                            : const Duration(milliseconds: 300),
                        child: bubble,
                      );
                    }
                    return bubble;
                  },
                ),
              );
            }),
          ),
          // 输入栏可见性：仅订阅 isDissolved（群解散时隐藏输入区）。
          Consumer(builder: (context, ref, _) {
            final dissolved = ref.watch(
              chatNotifierProvider(convId)
                  .select((s) => s is ChatLoaded && s.isDissolved),
            );
            if (dissolved) return const SizedBox.shrink();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 仅输入栏子树订阅模型状态：[Consumer] 局部 watch [aiChatAvailableProvider]，
                // 模型下载/启用变化只重建输入栏，不再触发整个 ChatPage 顶层 build。
                Consumer(
                  builder: (context, ref, _) => ValueListenableBuilder<bool>(
                    valueListenable: _aiPanelOpen,
                    builder: (context, open, _) => ChatInputBar(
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
                      focusNode: ref.watch(
                        chatInputFocusProvider(widget.conversationId),
                      ),
                      aiAvailable: ref.watch(aiChatAvailableProvider),
                      aiPanelOpen: open,
                      onAiTap: _toggleAiPanel,
                      onAiUnavailableTap: () =>
                          context.push(RoutePaths.modelSetup),
                    ),
                  ),
                ),
                // AI 面板（ChatInputBar 下方的内嵌单行紧凑条）：展开态显示，收起态高度 0。
                // 用 AnimatedSize 平滑展开/收起；panel 占键盘位置（屏幕底部），
                // 展开时把输入框顶到 panel 上方（面板与键盘互斥）。
                ValueListenableBuilder<bool>(
                  valueListenable: _aiPanelOpen,
                  builder: (context, open, _) => AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    alignment: Alignment.topCenter,
                    child: open
                        ? SmartReplyPanel(
                            conversationId: convId,
                            onCandidateApplied: () =>
                                _collapseAiPanel(keepFocus: true),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            );
          }),
          // B-2：smartReplyProvider 保活改为零足迹 Consumer。原页面顶层
          // `ref.watch(smartReplyProvider)` 会在面板生成态切换（Loading→Ready）
          // 时触发整页 rebuild；面板收起时面板自身订阅已卸载，需此处常驻订阅
          // 防 autoDispose 清理 notifier——但只重建本 SizedBox，不波及可见子树。
          _SmartReplyKeepAlive(conversationId: convId),
        ],
      ),
    );
  }
}

/// smartReplyProvider 保活（零足迹 Consumer）。
///
/// 面板化改造依赖页面常驻订阅维持该 autoDispose provider 的生命周期（面板
/// 收起时 [SmartReplyPanel] 自身订阅已卸载）。B-2 将其从页面顶层 watch 下放
/// 到独立 Consumer：state 任何变化只重建本组件的 [SizedBox.shrink]，
/// 不再触发 ChatPage 整页 build。
class _SmartReplyKeepAlive extends ConsumerWidget {
  final String conversationId;

  const _SmartReplyKeepAlive({required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(smartReplyProvider(conversationId));
    return const SizedBox.shrink();
  }
}

/// 聊天页 AppBar（B-2 局部订阅容器）。
///
/// 实现 [PreferredSizeWidget] 以满足 [Scaffold.appBar] 约束；preferredSize
/// 透传 [NebulaAppBar] 默认构造的值（默认 toolbarHeight，无 bottom），高度
/// 事实源仍在 [NebulaAppBar]，此处不硬编码。
///
/// 仅订阅 displayTitle / currentUserId 低频字段——消息到达（messages 整列表
/// 替换）不重建 AppBar（含 [PopupMenuButton]）。
class _ChatAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final String conversationId;

  /// 删除好友（UI 编排回调，由 [_ChatPageState._deleteFriend] 提供）。
  final void Function(int currentUserId) onDeleteFriend;

  const _ChatAppBar({
    required this.conversationId,
    required this.onDeleteFriend,
  });

  @override
  Size get preferredSize =>
      const NebulaAppBar(titleText: '').preferredSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = ref.watch(
      chatNotifierProvider(conversationId).select((s) => s.displayTitle),
    );
    final currentUserId = ref.watch(
      chatNotifierProvider(conversationId)
          .select((s) => s is ChatLoaded ? s.currentUserId : 0),
    );
    final isSingle =
        ConversationIdUtils.extractPeerUid(conversationId, currentUserId) !=
            null;

    return NebulaAppBar(
      titleText: title,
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
              onDeleteFriend(currentUserId);
            } else if (v == 'info') {
              context.push(
                RoutePaths.groupInfo.replaceFirst(':groupId', conversationId),
                extra: {'fromChat': true},
              );
            }
          },
        ),
      ],
    );
  }
}

/// OOM 横幅自身管理关闭状态，setState 仅重建本组件子树，
/// 避免 _ChatPageState 直接 setState 触发全页重建。
class _OomBannerSection extends ConsumerStatefulWidget {
  const _OomBannerSection();

  @override
  ConsumerState<_OomBannerSection> createState() => _OomBannerSectionState();
}

class _OomBannerSectionState extends ConsumerState<_OomBannerSection> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    final status = ref.watch(oomMonitorProvider).status;
    final s = status.value;
    if (s is OomStatusSafe) return const SizedBox.shrink();
    final isCritical = s is OomStatusCritical;
    return NebulaChatBanner.banner(
      type: ChatBannerType.oom,
      message: isCritical
          ? '内存严重不足：AI 回复已暂停，请释放内存后继续'
          : '内存紧张：AI 推理可能变慢，建议关闭其他应用',
      onDismiss: () => setState(() => _dismissed = true),
      onRecover: isCritical
          ? () => ref.read(modelManagerProvider).forceUnload()
          : null,
    );
  }
}
