import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/top_notification.dart';
import '../data/models/ai_chat_state.dart';
import '../data/models/ai_message.dart';
import '../data/models/character_role.dart';
import '../providers/ai_assistant_notifier.dart';
import '../providers/ai_assistant_partial_text_provider.dart';
import '../providers/character_role_provider.dart';
import 'character_create_page.dart';
import 'widgets/ai_input_bar.dart';
import 'widgets/ai_message_bubble.dart';
import 'widgets/character_picker.dart';
import 'widgets/model_loading_overlay.dart';
import 'widgets/scroll_to_bottom_button.dart';
import 'widgets/streaming_message_bubble.dart';
import 'widgets/user_message_bubble.dart';
import 'widgets/welcome_view.dart';

/// Nebula AI 助手主页面。
class AiAssistantPage extends ConsumerStatefulWidget {
  const AiAssistantPage({super.key});

  @override
  ConsumerState<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends ConsumerState<AiAssistantPage> {
  final _scrollController = ScrollController();
  bool _showScrollButton = false;

  /// 流式跟随阈值：用户距底部 ≤ 此值（reverse 列表 offset 0 = 底部）即视为
  /// 「在底部」，生成内容增长时保持跟随；超出则不抢占用户上滑查看历史的滚动位置。
  static const double _followThreshold = 50.0;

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
    final show = _scrollController.offset <
        _scrollController.position.maxScrollExtent - 50;
    if (show != _showScrollButton) {
      setState(() => _showScrollButton = show);
    }
  }

  void _scrollToBottom() {
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// 流式生成期间跟随最新内容。
  ///
  /// reverse 列表的「底部」对应 offset 0。仅当用户已贴近底部（offset ≤
  /// [_followThreshold]）时才 `jumpTo(0)` 钉住最新内容；若用户已上滑查看历史
  /// （offset 超出阈值），则不抢占其滚动位置，让其自行阅读。
  ///
  /// 通过 `ref.listen` 订阅 partialText 触发，不会重建整个 ListView。
  void _followStreamingIfNeeded() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.offset <= _followThreshold) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiAssistantNotifierProvider);
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    // 监听状态切换触觉反馈
    ref.listen(aiAssistantNotifierProvider, (prev, next) {
      if (prev is AiGenerating && next is AiReady) {
        HapticFeedback.lightImpact();
      }
    });

    // 流式跟随：订阅 partialText（不触发 ListView 整体 rebuild，保留 H2 优化）。
    // 每个流式 chunk 到达时，若用户已在底部附近则把视图钉在最新内容处，
    // 避免 AI 生成过程中内容滚动出视野；用户主动上滑时不抢占其位置。
    // 注：partialText 为流式文本持有者（非 ViewModel provider），此处监听仅驱动
    // 本 Widget 持有的 ScrollController（纯视图级滚动副作用），不涉及业务逻辑，
    // 属「Widget 内 ref.listen 监听非 ViewModel provider」禁用项的视图级例外。
    ref.listen(aiAssistantPartialTextProvider, (_, next) {
      _followStreamingIfNeeded();
    });

    // 底部输入栏放在 body Column 底部而非 bottomNavigationBar：
    // bottomNavigationBar 不参与 resizeToAvoidBottomInset 的键盘避让，
    // 手机端键盘弹出时输入栏会被完全盖住。Column + Expanded 确保 body 与
    // 输入栏一起被键盘推到上方。
    final inputSection = _buildInputSection(state, notifier);
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: scheme.surface,
      appBar: _buildAppBar(state, notifier, scheme),
      body: Column(
        children: [
          Expanded(child: _buildBody(state)),
          ?inputSection,
        ],
      ),
    );
  }

  /// 顶部栏：就绪态且有历史消息时展示「清空聊天」入口，始终展示「选择角色」。
  PreferredSizeWidget _buildAppBar(
    AiChatState state,
    AiAssistantNotifier notifier,
    ColorScheme scheme,
  ) =>
      AppBar(
        title: const Text('Nebula 助手'),
        backgroundColor: scheme.surface,
        scrolledUnderElevation: 0,
        shape: Border(
          bottom: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
        actions: [
          if (state is AiReady && state.messages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '清空聊天',
              onPressed: () => _confirmClear(notifier),
            ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: '选择角色',
            onPressed: () => _showCharacterPicker(),
          ),
        ],
      );

  /// 主体：消息/欢迎视图 + 倒到底部按钮 + 模型加载/错误遮罩。
  ///
  /// 提取为私有方法而非新建 Widget 类：本页随 [aiAssistantNotifierProvider]
  /// 变化整体重跑 build，方法提取不改变重建范围，零性能回归；H2 的
  /// partialText 隔离（ListView 不随流式 chunk 重建）保持不变。
  Widget _buildBody(AiChatState state) => Stack(
        children: [
          // 消息内容：恢复态独立渲染，其余五态按是否为欢迎态分流。
          // 合并为同一 || 链，保留 sealed 穷尽检查（避免用 _ 默认分支绕过）。
          switch (state) {
            AiRestoring() => const Center(child: CircularProgressIndicator()),
            AiModelLoading() ||
                AiWelcome() ||
                AiReady() ||
                AiGenerating() ||
                AiError() =>
              state is AiWelcome ? _buildWelcomeView(state) : _buildMessageList(state),
          },

          // 倒到底部按钮
          ScrollToBottomButton(
            visible: _showScrollButton,
            onTap: _scrollToBottom,
          ),

          // 模型加载遮罩
          if (state is AiModelLoading)
            ModelLoadingOverlay(
              message: state.message,
              isError: false,
            ),
          if (state is AiError)
            ModelLoadingOverlay(
              message: state.errorMessage,
              isError: true,
              onRetry: () => ref.invalidate(aiAssistantNotifierProvider),
            ),
        ],
      );

  /// 底部输入栏：模型加载/错误态返回 null（错误遮罩的「重试」是唯一出口），
  /// 避免错误态下渲染可发送输入栏误导用户。
  ///
  /// 通过 `SafeArea(top: false)` 包裹，避免底部安全区（iOS Home Indicator）
  /// 与 ListView 重叠；top: false 是因为上方的 AppBar 已处理顶部安全区。
  Widget? _buildInputSection(AiChatState state, AiAssistantNotifier notifier) {
    if (state is AiModelLoading || state is AiError) return null;
    return SafeArea(
      top: false,
      child: AiInputBar(
        disabled: state is AiGenerating,
        onSend: (text) async {
          try {
            await notifier.sendMessage(text);
            _scrollToBottom();
          } on Object catch (e) {
            // sendMessage 内部已吞掉推理流异常；此处兜底临界区 A/B 中逃逸的
            // 真实 I/O 异常（外部路由/持久化），避免未捕获异常导致崩溃，
            // 给出统一顶部错误反馈。
            TopNotification.showError('发送失败: $e');
          }
        },
        onStop:
            state is AiGenerating ? () => notifier.stopGeneration() : null,
      ),
    );
  }

  /// 欢迎态：角色 emoji + 标题 + 推荐问题 chip 列表。
  Widget _buildWelcomeView(AiChatState state) {
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final character = ref.watch(currentCharacterProvider);
    return WelcomeView(
      emoji: character.icon,
      title: 'Nebula 助手',
      subtitle: '我是你的 AI 聊天伙伴',
      questions: (state as AiWelcome).suggestedQuestions,
      onQuestionTap: (q) async {
        // U4：欢迎页问题点击与输入栏发送对称地给触觉反馈，避免交互割裂。
        HapticFeedback.lightImpact();
        try {
          await notifier.sendMessage(q);
          _scrollToBottom();
        } on Object catch (e) {
          TopNotification.showError('发送失败: $e');
        }
      },
    );
  }

  /// 消息列表：进入 [AiReady] / [AiGenerating] / [AiError] 后的对话列表。
  Widget _buildMessageList(AiChatState state) {
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final character = ref.watch(currentCharacterProvider);

    final rawMessages = switch (state) {
      AiReady(:final messages) => messages,
      AiGenerating(:final messages) => messages,
      AiError(:final messages) => messages,
      _ => <AiMessage>[],
    };

    // system 角色消息（上下文压缩摘要）不可见，渲染前过滤，
    // 避免其占据 list index（SizedBox.shrink 虽零高度，但属无用元素）。
    final messages = rawMessages
        .where((m) => m.role != AiMessageRole.system)
        .toList()
        // 反转：DAO 按 createdAt ASC 存储（旧→新），而以下 reverse: true 的
        // ListView 要求 index 0（视觉底）为最新消息。不反转时最旧消息出现在
        // 视觉底部，整个顺序颠倒。
        .reversed
        .toList();

    if (messages.isEmpty) return const SizedBox.shrink();

    // H2 优化：生成态用独立的 StreamingMessageBubble（只 watch partialText
    // provider），流式 chunk 不触发 ListView 整体 rebuild。
    //
    // reverse: true 时 index 0 = 视觉底部（新内容生成的位置），故流式气泡
    // 也应放在 index 0；普通消息从 index 1 起向后排列。
    final isGenerating = state is AiGenerating;
    final streamingExtra = isGenerating ? 1 : 0;

    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // reverse 列表里 padding.top 实际渲染在 ListView「视觉底」，
      // padding.bottom 渲染在「视觉顶」。给视觉底留出足够间距，
      // 避免最新消息（index 0）紧贴输入框上沿。
      padding: const EdgeInsets.only(
        top: AppSpacing.lg,
        bottom: AppSpacing.sm,
      ),
      itemCount: messages.length + streamingExtra,
      itemBuilder: (context, index) {
        // 流式气泡在视觉底部（index 0 = reverse 列表的底部，新内容生成处）。
        if (isGenerating && index == 0) {
          return StreamingMessageBubble(roleIcon: character.icon);
        }
        // 有流式气泡占 index 0 时，消息索引 = index - 1；
        // 无流式气泡时消息索引 = index。
        final msgIndex = isGenerating ? index - 1 : index;
        final msg = messages[msgIndex];
        // 仅最后一条 assistant 消息显示「复制/重新生成」操作按钮。
        final showActions = state is AiReady && msg.role == AiMessageRole.assistant;

        return _buildMessageTile(
          msg,
          character.icon,
          showActions,
          notifier,
        );
      },
    );
  }

  Widget _buildMessageTile(
    AiMessage msg,
    String roleIcon,
    bool showActions,
    AiAssistantNotifier notifier,
  ) {
    // 入场微交互（plan）：每条气泡 fadeIn + slideY(0,0.25)→0。
    // 基于 Entrance 的 Ticker；key=ValueKey(msg.id) 使列表重建/流式
    // 追加时复用同一元素、仅新消息首次出现播放一次。
    final bubble = switch (msg.role) {
      AiMessageRole.user => UserMessageBubble(content: msg.content),
      AiMessageRole.assistant => AiMessageBubble(
          content: msg.content,
          roleIcon: roleIcon,
          showActions: showActions,
          onRegenerate: showActions
              ? () {
                  // U3：重新生成前先滚到底部，确保新的流式气泡立即可见
                  // （生成态 partialText 监听仅在已贴近底部时跟随，此处主动兜底）。
                  _scrollToBottom();
                  unawaited(notifier.regenerate());
                }
              : null,
        ),
      AiMessageRole.system => const SizedBox.shrink(),
    };
    return Entrance(
      key: ValueKey(msg.id),
      slideBegin: const Offset(0, 0.25),
      child: bubble,
    );
  }

  void _confirmClear(AiAssistantNotifier notifier) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('清空聊天记录'),
        content: const Text('确定清空与 Nebula 助手的所有聊天记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              minimumSize: const Size(64, 40),
            ),
            onPressed: () {
              Navigator.of(context).pop();
              notifier.clearHistory();
            },
            child: const Text('确定清空'),
          ),
        ],
      ),
    );
  }

  /// 角色数据发生增删改后，失效「角色列表 / 当前角色」Provider，
  /// 使欢迎页头像、生成气泡头像、角色选择面板即时刷新（C2 / P4）。
  ///
  /// 这两个 Provider 依赖 [characterRoleRepoProvider] 的内存缓存，repo 实例不变，
  /// 故 CRUD 后必须显式失效重算，否则要重启 App 才能看到更新。
  void _refreshCharacterProviders() {
    ref.invalidate(characterListProvider);
    ref.invalidate(currentCharacterProvider);
  }

  void _showCharacterPicker() {
    final characters = ref.read(characterListProvider);
    final currentId = ref.read(currentCharacterProvider).id;
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final repo = ref.read(characterRoleRepoProvider);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => CharacterPicker(
        characters: characters,
        currentId: currentId,
        onSelect: (role) => notifier.selectCharacter(role),
        // 创建：关闭面板 → 跳创建页 → 成功后切到新角色。
        onCreateTap: () async {
          Navigator.of(context).pop();
          final created = await Navigator.of(context).push<CharacterRole>(
            MaterialPageRoute(builder: (_) => const CharacterCreatePage()),
          );
          if (created != null && mounted) {
            await notifier.selectCharacter(created);
            // C2：新建角色后刷新列表与当前角色（切到新角色）。
            _refreshCharacterProviders();
          }
        },
        // 编辑：关闭面板 → 跳编辑页 → 若编辑的是当前角色则重新选中以应用新 prompt。
        onEditTap: (role) async {
          Navigator.of(context).pop();
          final updated = await Navigator.of(context).push<CharacterRole>(
            MaterialPageRoute(
              builder: (_) => CharacterCreatePage(editRole: role),
            ),
          );
          if (updated != null && mounted) {
            if (ref.read(currentCharacterProvider).id == role.id) {
              await notifier.selectCharacter(updated);
            }
            // C2：编辑角色后刷新列表（名称/图标/prompt 变化需即时可见）。
            _refreshCharacterProviders();
          }
        },
        // 删除：关闭面板 → 确认 → 删除；若删的是当前角色则回退默认（getCurrent 找不到 id 会回退 builtins.first）。
        onDeleteTap: (role) async {
          Navigator.of(context).pop();
          final confirmed = await _confirmDelete(role.name);
          if (confirmed != true || !mounted) return;
          final ok = await repo.delete(role.id);
          if (!mounted) return;
          if (!ok) {
            _showSnack('删除失败：角色不存在或不可删除');
            return;
          }
          if (ref.read(currentCharacterProvider).id == role.id) {
            await notifier.selectCharacter(repo.getCurrent());
          }
          // C2：删除角色后刷新列表与当前角色（失效后重新选中才生效）。
          _refreshCharacterProviders();
        },
      ),
    );
  }

  Future<bool?> _confirmDelete(String name) {
    final scheme = Theme.of(context).colorScheme;
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除角色'),
        content: Text('确定删除角色「$name」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
