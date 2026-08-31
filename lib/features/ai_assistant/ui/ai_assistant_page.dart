import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/character_create_page.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_input_bar.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker.dart';
import 'package:nebula_flutter/core/widgets/loading_barrier.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/scroll_to_bottom_button.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/streaming_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/user_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/welcome_view.dart';

/// Nebula AI 助手主页面（T7 体系：基于 AssistantPersona / AssistantSessionMessage）。
class AiAssistantPage extends ConsumerStatefulWidget {
  const AiAssistantPage({super.key});

  @override
  ConsumerState<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends ConsumerState<AiAssistantPage> {
  final _scrollController = ScrollController();

  /// 流式跟随阈值：用户距底部 ≤ 此值（reverse 列表 offset 0 = 底部）即视为
  /// 「在底部」，生成内容增长时保持跟随；超出则不抢占用户上滑查看历史的滚动位置。
  static const double _followThreshold = 50.0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    // reverse 列表：offset 0 = 视觉底部（最新消息），animateTo(0) 即滚动到最新。
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// 流式生成期间跟随最新内容。
  void _followStreamingIfNeeded() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.offset <= _followThreshold) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    // PERF-05：父级不再 watch 整个 AiChatState——拆成局部 Consumer 细粒度订阅。
    // 消息追加/状态切换只重建真正依赖它的子树（Body），AppBar / InputSection
    // 仅在其 select 派生值变化时才 rebuild，避免每次消息变化整页重建。
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final auroraColors =
        isDark ? Theme.of(context).extension<AuroraColors>() : null;

    ref.listen(aiAssistantNotifierProvider, (prev, next) {
      if (prev is AiGenerating && next is AiReady) {
        HapticFeedback.lightImpact();
      }
    });

    ref.listen(aiAssistantPartialTextProvider, (_, next) {
      _followStreamingIfNeeded();
    });

    return NebulaScaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: isDark
          ? (auroraColors?.seedDeep ?? scheme.surface)
          : scheme.surface,
      appBar: NebulaAppBar(
        title: Text(
          'Nebula 助手',
          style: TextStyle(color: isDark ? auroraColors?.onDeep : null),
        ),
        actions: [
          // 清空按钮：仅当「AiReady 且有消息」时显示——select 派生，消息变化
          // 不触发本按钮 rebuild（除非显隐真变了）。
          Consumer(
            builder: (context, ref, _) {
              final showClear = ref.watch(
                aiAssistantNotifierProvider.select(
                  (s) => s is AiReady && s.messages.isNotEmpty,
                ),
              );
              if (!showClear) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: '清空聊天',
                onPressed: () => _confirmClear(
                  ref.read(aiAssistantNotifierProvider.notifier),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: '选择角色',
            onPressed: () => _showCharacterPicker(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (isDark && auroraColors != null)
            Container(
              height: 1.5,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: auroraColors.auroraGradient,
              ),
            ),
          // Body：唯一全量 watch state 的子树（消息列表 / 状态分支都依赖）。
          Expanded(
            child: Consumer(
              builder: (context, ref, _) {
                final state = ref.watch(aiAssistantNotifierProvider);
                return _buildBody(state);
              },
            ),
          ),
          // 输入区：select 派生（隐藏态 / generating）——AiReady↔AiReady 消息
          // 追加时 select 值不变，本子树不 rebuild。
          Consumer(
            builder: (context, ref, _) {
              final hidden = ref.watch(
                aiAssistantNotifierProvider.select(
                  (s) => s is AiModelLoading || s is AiError,
                ),
              );
              if (hidden) return const SizedBox.shrink();
              final isGenerating = ref.watch(
                aiAssistantNotifierProvider.select(
                  (s) => s is AiGenerating,
                ),
              );
              final notifier =
                  ref.read(aiAssistantNotifierProvider.notifier);
              return SafeArea(
                top: false,
                child: AiInputBar(
                  disabled: isGenerating,
                  onSend: (text) async {
                    try {
                      await notifier.sendMessage(text);
                      _scrollToBottom();
                    } on Object catch (e) {
                      TopNotification.showError('发送失败: $e');
                    }
                  },
                  onStop:
                      isGenerating ? () => notifier.stopGeneration() : null,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBody(AiChatState state) {
    final isLoading = state is AiModelLoading || state is AiRestoring;
    final isError = state is AiError;
    return LoadingBarrier(
      isLoading: isLoading,
      isError: isError,
      message: switch (state) {
        AiModelLoading(:final message) => message,
        AiRestoring() => '正在恢复对话...',
        AiError(:final errorMessage) => errorMessage,
        _ => '',
      },
      onRetry: isError
          ? () => ref.invalidate(aiAssistantNotifierProvider)
          : null,
      actions: isError ? _errorActions(state) : const [],
      child: Stack(
        children: [
          switch (state) {
            AiRestoring() || AiModelLoading() || AiError() =>
              const SizedBox.shrink(),
            AiWelcome() => _buildWelcomeView(state),
            AiReady() || AiGenerating() => _buildMessageList(state),
          },
          ScrollToBottomButton(
            controller: _scrollController,
            onTap: _scrollToBottom,
          ),
        ],
      ),
    );
  }

  /// 根据 [AiError.guide] 构建引导动作按钮（去设置下载 / 清理运存）。
  List<Widget> _errorActions(AiError error) {
    return switch (error.guide) {
      AiErrorGuide.goToModelSetup => [
          TextButton(
            onPressed: () => context.push(RoutePaths.modelSetup),
            child: const Text('去设置下载模型'),
          ),
        ],
      AiErrorGuide.freeUpMemory => [
          // 运存不足无独立路由，用说明性按钮提示用户释放运存后重试。
          TextButton(
            onPressed: () => ref.invalidate(aiAssistantNotifierProvider),
            child: const Text('清理运存后重试'),
          ),
        ],
      AiErrorGuide.none => const [],
    };
  }

  /// 欢迎态：角色 emoji + 标题 + 推荐问题 chip 列表。
  Widget _buildWelcomeView(AiChatState state) {
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final emoji = (state as AiWelcome).characterEmoji;
    return WelcomeView(
      emoji: emoji,
      title: 'Nebula 助手',
      subtitle: '我是你的 AI 聊天伙伴',
      questions: state.suggestedQuestions,
      onQuestionTap: (q) async {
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
    // 角色 emoji 来自当前 state 携带的 character（T7 体系单源）。
    final roleIcon = switch (state) {
      AiReady(:final character) => character.avatarEmoji,
      AiGenerating(:final character) => character.avatarEmoji,
      AiError(:final character) => character.avatarEmoji,
      _ => '',
    };

    final rawMessages = switch (state) {
      AiReady(:final messages) => messages,
      AiGenerating(:final messages) => messages,
      AiError(:final messages) => messages,
      _ => <AssistantSessionMessage>[],
    };

    final messages = rawMessages
        .where((m) => m.role != AssistantMessageRole.system)
        .toList()
        .reversed
        .toList();

    if (messages.isEmpty) return const SizedBox.shrink();

    final isGenerating = state is AiGenerating;
    final streamingExtra = isGenerating ? 1 : 0;

    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
      itemCount: messages.length + streamingExtra,
      itemBuilder: (context, index) {
        if (isGenerating && index == 0) {
          return StreamingMessageBubble(roleIcon: roleIcon);
        }
        final msgIndex = isGenerating ? index - 1 : index;
        final msg = messages[msgIndex];
        final showActions =
            state is AiReady && msg.role == AssistantMessageRole.assistant;

        return _buildMessageTile(msg, roleIcon, showActions, notifier);
      },
    );
  }

  Widget _buildMessageTile(
    AssistantSessionMessage msg,
    String roleIcon,
    bool showActions,
    AIAssistantNotifier notifier,
  ) {
    final bubble = switch (msg.role) {
      AssistantMessageRole.user => UserMessageBubble(content: msg.content),
      AssistantMessageRole.assistant => AiMessageBubble(
        content: msg.content,
        roleIcon: roleIcon,
        showActions: showActions,
        onRegenerate: showActions
            ? () {
                _scrollToBottom();
                unawaited(notifier.regenerate());
              }
            : null,
      ),
      AssistantMessageRole.system => const SizedBox.shrink(),
    };
    return Entrance(
      key: ValueKey(msg.id),
      slideBegin: const Offset(0, 0.25),
      child: bubble,
    );
  }

  Future<void> _confirmClear(AIAssistantNotifier notifier) async {
    final ok = await NebulaDialog.destructive(
      context,
      title: '清空聊天记录',
      message: '确定清空与 Nebula 助手的所有聊天记录吗？',
      confirmText: '确定清空',
    );
    if (ok) notifier.clearHistory();
  }

  /// 角色数据发生增删改后，失效「人格列表 / 当前人格」Provider，
  /// 使欢迎页头像、生成气泡头像、角色选择面板即时刷新（C2 / P4）。
  void _refreshPersonaProviders() {
    ref.invalidate(personaListProvider);
    ref.invalidate(currentPersonaProvider);
  }

  void _showCharacterPicker() {
    final characters = ref.read(personaListProvider).value ?? [];
    final currentId = ref.read(currentPersonaProvider).value?.id;
    final notifier = ref.read(aiAssistantNotifierProvider.notifier);
    final repo = ref.read(assistantSessionRepoProvider);

    NebulaSheet.draggableHalfPanel<void>(
      context: context,
      title: '选择角色',
      isDismissible: true,
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxl,
          AppSpacing.sm,
          AppSpacing.xxl,
          AppSpacing.sm,
        ),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonal(
            onPressed: () async {
              Navigator.of(context).pop();
              final created = await Navigator.of(context)
                  .push<AssistantPersona>(
                MaterialPageRoute(
                  builder: (_) => const CharacterCreatePage(),
                ),
              );
              if (created != null && mounted) {
                await notifier.selectCharacter(created.id);
                _refreshPersonaProviders();
              }
            },
            child: const Text('＋ 自定义角色'),
          ),
        ),
      ),
      child: CharacterPicker(
        characters: characters,
        currentId: currentId,
        onSelect: (persona) {
          notifier.selectCharacter(persona.id);
          Navigator.of(context).pop();
        },
        onEditTap: (persona) async {
          Navigator.of(context).pop();
          final updated = await Navigator.of(context)
              .push<AssistantPersona>(
            MaterialPageRoute(
              builder: (_) => CharacterCreatePage(editPersona: persona),
            ),
          );
          if (updated != null && mounted) {
            if (ref.read(currentPersonaProvider).value?.id == persona.id) {
              await notifier.selectCharacter(updated.id);
            }
            _refreshPersonaProviders();
          }
        },
        onDeleteTap: (persona) async {
          Navigator.of(context).pop();
          if (persona.isBuiltin) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('内置角色不可删除')),
            );
            return;
          }
          final confirmed = await _confirmDelete(persona.name);
          if (confirmed != true || !mounted) return;
          await repo.deletePersona(persona.id);
          if (!mounted) return;
          if (ref.read(currentPersonaProvider).value?.id == persona.id) {
            // WR-04：删除当前人格后，回退目标须从「删除后剩余列表」取，
            // 杜绝回退到已删除对象（orElse: persona）导致 UI 悬空。
            final remaining = await repo.loadPersonas();
            if (remaining.isNotEmpty) {
              final fallback = remaining.firstWhere(
                (p) => p.isBuiltin,
                orElse: () => remaining.first,
              );
              await notifier.selectCharacter(fallback.id);
            }
          }
          _refreshPersonaProviders();
        },
      ),
    );
  }

  Future<bool> _confirmDelete(String name) {
    return NebulaDialog.destructive(
      context,
      title: '删除角色',
      message: '确定删除角色「$name」吗？此操作不可撤销。',
      confirmText: '删除',
    );
  }
}
