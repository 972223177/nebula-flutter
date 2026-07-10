import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../data/smart_reply_service.dart';
import '../providers/chat_input_controller_provider.dart';
import '../providers/smart_reply_provider.dart';
import '../providers/smart_reply_state.dart';

/// 智能回复建议栏（UI-02，Phase 10）。
///
/// 纯展示 [ConsumerWidget]：仅 `ref.watch(smartReplyProvider)`，渲染 sealed
/// 六态；无任何业务逻辑 / Stream 订阅（错误传播铁律 + 组件禁用清单）。
/// SegmentedButton 模式切换、Wrap+ChoiceChip 润色风格、SingleChildScrollView+
/// ActionChip 候选、流式逐字 + 闪烁光标、[AI] 标签固定底部、AnimatedSize 收缩、
/// OrientationBuilder 横屏适配。
class SmartReplyBar extends ConsumerWidget {
  /// 会话标识（与 chatNotifier / smartReplyProvider 同 family key）。
  final String conversationId;

  const SmartReplyBar({super.key, required this.conversationId});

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

/// 六态映射主体（竖屏 Column / 横屏 Row）。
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
    // Idle / Unavailable(reason==null) → 完全隐藏（不占空间，不显 [AI] 标签）。
    if (state is SmartReplyIdle) return const SizedBox.shrink();
    if (state is SmartReplyUnavailable) {
      final reason = (state as SmartReplyUnavailable).reason;
      if (reason == null) return const SizedBox.shrink();
      return _UnavailableRow(reason: reason);
    }

    final mode = _ModeSwitch(state: state, conversationId: conversationId);
    final content = switch (state) {
      SmartReplyLoading() => const _StreamingBody(isLoading: true),
      SmartReplyStreaming(:final candidates) =>
        _StreamingBody(candidates: candidates),
      SmartReplyReady(:final candidates) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _CandidateRow(
              candidates: candidates,
              conversationId: conversationId,
            ),
            const _AiTagRow(),
          ],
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
class _ModeSwitch extends ConsumerWidget {
  final SmartReplyState state;
  final String conversationId;

  const _ModeSwitch({required this.state, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    final embeddingReady = ref.watch(modelManagerProvider).embeddingIsReady;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<ReplyMode>(
          segments: const [
            ButtonSegment(
              value: ReplyMode.contextReply,
              label: Text('上下文回复'),
            ),
            ButtonSegment(
              value: ReplyMode.inputPolish,
              label: Text('输入润色'),
            ),
          ],
          selected: {state.mode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => notifier.setMode(s.first),
        ),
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
        if (!embeddingReady && state is! SmartReplyError) ...[
          AppSpacing.gapXs,
          Text(
            '语义增强未启用：未下载 Embedding 模型',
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

/// 候选水平滚动列表（点击填入输入框，不带 [AI] 前缀）。
class _CandidateRow extends ConsumerWidget {
  final List<SmartReplyCandidate> candidates;
  final String conversationId;

  const _CandidateRow({
    required this.candidates,
    required this.conversationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final c in candidates) ...[
            ActionChip(
              label: Text(c.text),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              onPressed: () =>
                  ref.read(chatInputControllerProvider).text = c.text,
            ),
            AppSpacing.gapSm,
          ],
        ],
      ),
    );
  }
}

/// Loading（spinner + 「AI 推理中...」）/ Streaming（逐字 + 闪烁光标）。
class _StreamingBody extends StatelessWidget {
  final bool isLoading;
  final List<SmartReplyCandidate> candidates;

  const _StreamingBody({
    this.isLoading = false,
    this.candidates = const [],
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (isLoading) {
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
    final text = candidates.map((c) => c.text).join('\n');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: Text(
            text,
            style: textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
          ),
        ),
        const _BlinkingCaret(),
      ],
    );
  }
}

/// 流式末尾闪烁光标（AnimatedOpacity 1↔0，period 600ms）。
class _BlinkingCaret extends StatefulWidget {
  const _BlinkingCaret();

  @override
  State<_BlinkingCaret> createState() => _BlinkingCaretState();
}

class _BlinkingCaretState extends State<_BlinkingCaret> {
  bool _visible = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 300),
      onEnd: () {
        if (mounted) setState(() => _visible = !_visible);
      },
      child: Text('|', style: TextStyle(color: scheme.primary)),
    );
  }
}

/// [AI] 生成标识行（AIGC 合规，固定底部，仅 Ready 态渲染）。
class _AiTagRow extends StatelessWidget {
  const _AiTagRow();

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
