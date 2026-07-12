import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/notice_box.dart';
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

    return orientation == Orientation.landscape
        ? _buildLandscape(mode: mode, content: content)
        : _buildPortrait(mode: mode, content: content);
  }

  /// 横屏：模式段与内容左右分栏（mode 必须包 Expanded，否则其内部
  /// `Row(Expanded tab)` 会因无限宽约束报 unbounded 布局错误）。
  Widget _buildLandscape({
    required Widget mode,
    required Widget content,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 1, child: mode),
          AppSpacing.gapXl,
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [content, _ElapsedChip(elapsed: state.elapsed)],
            ),
          ),
        ],
      ),
    );
  }

  /// 竖屏：模式段在上、内容在下。
  Widget _buildPortrait({required Widget mode, required Widget content}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          mode,
          AppSpacing.gapSm,
          content,
          _ElapsedChip(elapsed: state.elapsed),
        ],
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
        _ModeSegmented(
          state: state,
          contextReplyEnabled: contextReplyEnabled,
          onSelect: (m) => notifier.setMode(m),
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

/// 模式分段控件：两个 tab（建议 / 润色）整行等分、弱边框（[ColorScheme.outlineVariant]）、
/// 直角无圆角，替换默认 [SegmentedButton]（内容宽度 + 明显边框 + 圆角，缩在左侧不美观）。
class _ModeSegmented extends StatelessWidget {
  /// 当前状态（派生选中态与可用性）。
  final SmartReplyState state;

  /// 建议（上下文回复）段是否可用。
  final bool contextReplyEnabled;

  /// 选中回调。
  final void Function(ReplyMode) onSelect;

  const _ModeSegmented({
    required this.state,
    required this.contextReplyEnabled,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tabs = [
      _TabDef(
        value: ReplyMode.contextReply,
        label: '建议',
        enabled: contextReplyEnabled,
      ),
      const _TabDef(
        value: ReplyMode.inputPolish,
        label: '润色',
        enabled: true,
      ),
    ];
    return Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.zero,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: scheme.outlineVariant,
              ),
            Expanded(
              child: _ModeTab(
                label: tabs[i].label,
                selected: state.mode == tabs[i].value,
                enabled: tabs[i].enabled,
                onTap: () => onSelect(tabs[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个模式 tab（[Expanded] 等分，选中浅填充 + 中间细分隔）。
class _ModeTab extends StatelessWidget {
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _ModeTab({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fg = enabled
        ? (selected
            ? scheme.onSecondaryContainer
            : scheme.onSurfaceVariant)
        : scheme.onSurfaceVariant.withValues(alpha: 0.38);
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          alignment: Alignment.center,
          child: Text(
            label,
            style: textTheme.labelLarge?.copyWith(
              color: fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}

/// 模式 tab 描述（值 / 文案 / 可用性）。
class _TabDef {
  final ReplyMode value;
  final String label;
  final bool enabled;

  const _TabDef({
    required this.value,
    required this.label,
    required this.enabled,
  });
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
              onTap: () {
                notifier.applyCandidate(c.text);
                Navigator.of(context).maybePop();
              },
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

/// 推理耗时提示（仅在终端态携带 [elapsed] 时显示；取消/切换模式后归零隐藏）。
///
/// <1s 显示毫秒、≥1s 显示一位小数秒，视觉上与候选/错误弱区隔（onSurfaceVariant）。
class _ElapsedChip extends StatelessWidget {
  /// 本次推理耗时（null → 不渲染，满足「取消后归零隐藏」）。
  final Duration? elapsed;

  const _ElapsedChip({required this.elapsed});

  @override
  Widget build(BuildContext context) {
    if (elapsed == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ms = elapsed!.inMilliseconds;
    final label = ms >= 1000
        ? '推理耗时 ${(ms / 1000).toStringAsFixed(1)}s'
        : '推理耗时 ${ms}ms';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.timer_outlined,
            size: 12,
            color: scheme.onSurfaceVariant,
          ),
          AppSpacing.gapXs,
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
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

/// 错误行（图标 + 文案 + 重试按钮），复用 [NoticeBox] 统一 errorContainer 样式。
class _ErrorRow extends ConsumerWidget {
  final String message;
  final String conversationId;

  const _ErrorRow({required this.message, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return NoticeBox(
      type: NoticeType.error,
      icon: Icons.error_outline,
      message: message,
      actions: [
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
    );
  }
}

/// 不可用禁用态行（模型未加载等，显示原因）。
///
/// 任何非 null 原因（未下载 / 文件缺失）均附「去下载」按钮，一键跳转模型设置页，
/// 解决「AI 不可用却不知去哪下载」的死路（断层 A）。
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
          TextButton(
            // 关闭半屏面板后跳转模型下载页（router 内部持有 navigator key，
            // 不依赖当前已弹出的 bottom sheet 上下文）。
            onPressed: () {
              final router = GoRouter.of(context);
              Navigator.of(context).maybePop();
              router.push(RoutePaths.modelSetup);
            },
            child: const Text('去下载'),
          ),
        ],
      ),
    );
  }
}
