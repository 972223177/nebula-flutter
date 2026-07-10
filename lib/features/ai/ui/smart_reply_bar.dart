import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../../chat/providers/chat_notifier.dart';
import '../data/smart_reply_service.dart';
import '../providers/ai_context_pref_provider.dart';
import '../providers/smart_reply_provider.dart';
import '../providers/smart_reply_state.dart';

/// 智能回复面板内容体（原内联建议栏，面板化改造后作为半屏面板的内容组件）。
///
/// 纯展示 [ConsumerWidget]：仅 `ref.watch(smartReplyProvider)`，渲染 sealed
/// 五态；无任何业务逻辑 / Stream 订阅（错误传播铁律 + 组件禁用清单）。
/// 面板负责尺寸与滚动容器，本组件只渲染态（[C1] 职责切分）。
class SmartReplyContent extends ConsumerWidget {
  /// 会话标识（与 chatNotifier / smartReplyProvider 同 family key）。
  final String conversationId;

  const SmartReplyContent({super.key, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(smartReplyProvider(conversationId));
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: OrientationBuilder(
        builder: (context, orientation) => _Body(
          state: state,
          orientation: orientation,
          conversationId: conversationId,
        ),
      ),
    );
  }
}

/// 五态映射主体（竖屏 Column / 横屏 Row）。
class _Body extends StatelessWidget {
  final SmartReplyState state;
  final Orientation orientation;
  final String conversationId;

  const _Body({
    required this.state,
    required this.orientation,
    required this.conversationId,
  });

  @override
  Widget build(BuildContext context) {
    // Idle / Unavailable(reason==null) → 完全隐藏（不占空间）。
    if (state is SmartReplyIdle) return const SizedBox.shrink();
    if (state is SmartReplyUnavailable) {
      final reason = (state as SmartReplyUnavailable).reason;
      if (reason == null) return const SizedBox.shrink();
      return _UnavailableRow(reason: reason);
    }

    final mode = _ModeSwitch(state: state, conversationId: conversationId);
    final content = switch (state) {
      SmartReplyLoading() => const _StreamingBody(),
      SmartReplyReady(:final candidates) => _CandidateList(
          candidates: candidates,
          conversationId: conversationId,
        ),
      SmartReplyError(:final message) =>
        _ErrorRow(message: message, conversationId: conversationId),
      _ => const SizedBox.shrink(),
    };

    if (orientation == Orientation.landscape) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            mode,
            AppSpacing.gapXl,
            Expanded(child: content),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [mode, AppSpacing.gapSm, content],
      ),
    );
  }
}

/// 模式切换 SegmentedButton + inputPolish 润色风格 ChoiceChip + 语义降级提示。
///
/// b1：建议（上下文回复）段在「禁用聊天记录上下文」或「无历史」时**置灰保留可见**
/// （`enabled: false`），不再整段移除。
class _ModeSwitch extends ConsumerWidget {
  final SmartReplyState state;
  final String conversationId;

  const _ModeSwitch({required this.state, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    final embeddingReady = ref.watch(embeddingReadyProvider).value ?? false;
    final chat = ref.watch(chatNotifierProvider(conversationId));
    final hasHistory = chat is ChatLoaded && chat.messages.isNotEmpty;
    // C2：建议可用性单一事实源。
    final disableCtx = ref.watch(aiContextPrefProvider);
    final contextReplyEnabled =
        canUseContextReply(disableChatContext: disableCtx, hasHistory: hasHistory);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<ReplyMode>(
          segments: [
            ButtonSegment(
              value: ReplyMode.contextReply,
              label: const Text('建议'),
              enabled: contextReplyEnabled,
            ),
            const ButtonSegment(
              value: ReplyMode.inputPolish,
              label: Text('润色'),
            ),
          ],
          selected: {state.mode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => notifier.setMode(s.first),
        ),
        if (!contextReplyEnabled) ...[
          AppSpacing.gapXs,
          Text(
            disableCtx ? '已禁用聊天记录上下文' : '暂无聊天记录可供参考',
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (state.mode == ReplyMode.inputPolish) ...[
          AppSpacing.gapSm,
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final style in PolishStyle.values)
                ChoiceChip(
                  label: Text(_polishLabel(style)),
                  selected: state.polishStyle == style,
                  onSelected: (_) => notifier.setPolishStyle(style),
                ),
            ],
          ),
        ],
        if (!embeddingReady &&
            state is! SmartReplyError &&
            state.mode != ReplyMode.inputPolish) ...[
          AppSpacing.gapXs,
          Text(
            '语义增强未启用：内置 Embedding 模型将在首次使用时加载',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  String _polishLabel(PolishStyle style) => switch (style) {
        PolishStyle.formal => '更正式',
        PolishStyle.concise => '更简洁',
        PolishStyle.friendly => '更友好',
      };
}

/// 候选纵向卡片列表（点击填入输入框，b5 冻结重算）。
class _CandidateList extends ConsumerWidget {
  final List<SmartReplyCandidate> candidates;
  final String conversationId;

  const _CandidateList({
    required this.candidates,
    required this.conversationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in candidates) ...[
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              // UX4：整卡可点保证最小触摸目标 48dp。
              onTap: () => notifier.applyCandidate(c.text),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Text(
                    c.text,
                    style: textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                  ),
                ),
              ),
            ),
          ),
          AppSpacing.gapSm,
        ],
      ],
    );
  }
}

/// Loading（spinner + 「AI 推理中...」）。b7 诚实终态：移除伪流式光标。
class _StreamingBody extends StatelessWidget {
  const _StreamingBody();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: scheme.primary,
          ),
        ),
        AppSpacing.gapSm,
        Text(
          'AI 推理中...',
          style: textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// [AI] 生成标识行（AIGC 合规，面板常驻底部）。
///
/// 由面板作为固定 footer 渲染（不随候选区滚动），此处导出为公开组件供面板复用。
class SmartReplyAiTag extends StatelessWidget {
  const SmartReplyAiTag({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.auto_awesome,
            size: 14,
            color: scheme.onSurfaceVariant,
          ),
          AppSpacing.gapXs,
          Text(
            '「AI」由 AI 生成，仅供参考',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 错误行（图标 + 文案 + 重试按钮），使用 Material 3 errorContainer 容器样式。
class _ErrorRow extends ConsumerWidget {
  final String message;
  final String conversationId;

  const _ErrorRow({required this.message, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 20, color: scheme.error),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: scheme.error,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                ref.read(smartReplyProvider(conversationId).notifier).retry(),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

/// 不可用禁用态行（模型未加载等，显示原因）。
class _UnavailableRow extends StatelessWidget {
  final String reason;

  const _UnavailableRow({required this.reason});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: scheme.onSurfaceVariant),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              reason,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
