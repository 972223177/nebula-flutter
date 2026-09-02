import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/llm/llm_guidance.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show LlmUnavailableReason;
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_segmented.dart';
import 'package:nebula_flutter/core/widgets/notice_box.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';

/// 智能回复面板内容体（输入框下方内嵌单行紧凑条的核心内容组件）。
///
/// 纯展示 [ConsumerWidget]：仅 `ref.watch(smartReplyProvider)`，渲染 sealed
/// 五态；无任何业务逻辑 / Stream 订阅（错误传播铁律 + 组件禁用清单）。
/// 单行紧凑条：左侧模式切换（含润色风格），右侧横向滚动候选 / 状态反馈。
class SmartReplyContent extends ConsumerWidget {
  /// 会话标识（与 chatNotifier / smartReplyProvider 同 family key）。
  final String conversationId;

  /// 候选点击填入后的回调（外层 ChatPage 据此收起面板 + 焦点回输入框）。
  final VoidCallback? onCandidateApplied;

  const SmartReplyContent({
    super.key,
    required this.conversationId,
    this.onCandidateApplied,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(smartReplyProvider(conversationId));
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: _Body(
        state: state,
        conversationId: conversationId,
        onCandidateApplied: onCandidateApplied,
      ),
    );
  }
}

/// 五态映射主体（单行紧凑条）。
class _Body extends StatelessWidget {
  final SmartReplyState state;
  final String conversationId;
  final VoidCallback? onCandidateApplied;

  const _Body({
    required this.state,
    required this.conversationId,
    this.onCandidateApplied,
  });

  @override
  Widget build(BuildContext context) {
    // Idle / Unavailable(reason==null) 同样渲染模式切换 + 占位提示（不渲染候选），
    // 保证 panel 展开后核心功能「建议/润色 + 润色风格」始终可见，避免出现
    // "仅 AIGC 标签 + AI 就绪提示"丢失核心交互的回归。
    final mode = _CompactModeSwitch(
      state: state,
      conversationId: conversationId,
    );
    final content = switch (state) {
      SmartReplyModelLoading(:final stage) => _ModelLoadingBody(
          stage: stage,
          conversationId: conversationId,
        ),
      SmartReplyReady(:final candidates, :final skipReason) => skipReason != null
          ? _SkipReasonRow(reason: skipReason)
          : _CandidateList(
              candidates: candidates,
              conversationId: conversationId,
              onCandidateApplied: onCandidateApplied,
            ),
      SmartReplyError(:final message) =>
        _ErrorRow(message: message, conversationId: conversationId),
      SmartReplyUnavailable(:final reason, :final cause) =>
        _UnavailableRow(reason: reason ?? 'AI 不可用', cause: cause),
      _ => _ReadyHintInline(),
    };

    // 优化版 C 方案（2026-08-30）：三行结构——
    // 行1：模式切换（全宽可用）+ 推理耗时（右对齐）；
    // 行2：润色风格 chip（独立行，Wrap 窄屏换行，Ready 态切风格立即重润色）；
    // 行3：内容区（候选 / loading / error / 就绪提示，占满全宽）。
    // 彻底解决「润色 tab 文案被耗时/风格 chip 挤压」与「窄屏风格 chip 溢出」。
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              mode,
              const Spacer(),
              _ElapsedChip(elapsed: state.elapsed),
            ],
          ),
          if (state.mode == ReplyMode.inputPolish) ...[
            AppSpacing.gapSm,
            _PolishStyleRow(state: state, conversationId: conversationId),
          ],
          AppSpacing.gapSm,
          content,
        ],
      ),
    );
  }
}

/// Idle/Unavailable-null 时的内联就绪提示（替代候选区位置，不破坏单行紧凑布局）。
/// 与 [SmartReplyPanel] 的 `_ReadyHintRow` 不同：此处嵌入在 Row 内，宽度由
/// Expanded 约束，因此使用单行省略号 + onSurfaceVariant，与 chip 候选区风格一致。
class _ReadyHintInline extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Text(
      '输入内容以获取 AI 建议 / 润色',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    );
  }
}

/// 单行紧凑模式切换：建议/润色 SegmentedButton（固定宽避免无界约束）
/// + inputPolish 润色风格 ChoiceChip（内联）。
///
/// b1：建议（上下文回复）段在「禁用聊天记录上下文」或「无历史」时**置灰保留可见**
/// （`enabled: false`），不再整段移除。
///
/// 紧凑化：相对旧半屏面板，语义降级 / embedding 提示等说明文字不再占据面板空间
/// （禁用段置灰本身已传达「建议不可用」），模式与润色风格横向内联于单行。
class _CompactModeSwitch extends ConsumerWidget {
  final SmartReplyState state;
  final String conversationId;

  /// 模式切换固定宽度（NebulaSegmented 内部 `Expanded` tab 需有界宽，
  /// 放在无界 Row 中若不加宽会报 unbounded 布局错误）。
  static const double _width = 132;

  const _CompactModeSwitch({required this.state, required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    final chat = ref.watch(chatNotifierProvider(conversationId));
    final hasHistory = chat is ChatLoaded && chat.messages.isNotEmpty;
    // C2：建议可用性单一事实源。
    final disableCtx = ref.watch(aiContextPrefProvider);
    final contextReplyEnabled =
        canUseContextReply(disableChatContext: disableCtx, hasHistory: hasHistory);

    // 优化版 C 方案：模式切换独占行1（固定宽，NebulaSegmented 需有界宽），
    // 不再与润色风格 chip 同排——风格 chip 已拆为独立 [_PolishStyleRow]（行2）。
    return SizedBox(
      width: _width,
      height: 32,
      child: NebulaSegmented<ReplyMode>(
        height: 32,
        tabs: [
          (
            value: ReplyMode.contextReply,
            label: '建议',
            enabled: contextReplyEnabled,
          ),
          (
            value: ReplyMode.inputPolish,
            label: '润色',
            enabled: true,
          ),
        ],
        selected: state.mode,
        onChanged: (m) => notifier.setMode(m),
      ),
    );
  }
}

/// 润色风格选择行（优化版 C 方案行2）：三个风格 ChoiceChip 独立一行，
/// `Wrap` 支持窄屏换行。Ready 态切风格经 [SmartReplyNotifier.setPolishStyle]
/// 立即触发重新润色（见 provider 逻辑）。
class _PolishStyleRow extends ConsumerWidget {
  final SmartReplyState state;
  final String conversationId;

  const _PolishStyleRow({
    required this.state,
    required this.conversationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        for (final style in PolishStyle.values)
          ChoiceChip(
            label: Text(_polishLabel(style)),
            selected: state.polishStyle == style,
            onSelected: (_) => notifier.setPolishStyle(style),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      ],
    );
  }

  String _polishLabel(PolishStyle style) => switch (style) {
        PolishStyle.formal => '更正式',
        PolishStyle.concise => '更简洁',
        PolishStyle.friendly => '更友好',
      };
}

/// 候选纵向堆叠卡片列表（点击填入输入框，b5 冻结重算）。
///
/// 2026-08-29 方案 A：由「单行横向滚动 chip」改为「纵向堆叠卡片」——长建议
/// 不再被单行省略号截断，每条候选独立卡片、文本 1~2 行完整显示；候选多时
/// 整块纵向滚动。面板收起（焦点回输入框）由外层 ChatPage 通过
/// [onCandidateApplied] 通知处理。
class _CandidateList extends ConsumerWidget {
  final List<SmartReplyCandidate> candidates;
  final String conversationId;
  final VoidCallback? onCandidateApplied;

  const _CandidateList({
    required this.candidates,
    required this.conversationId,
    this.onCandidateApplied,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in candidates) ...[
            _CandidateChip(
              text: c.text,
              onTap: () {
                notifier.applyCandidate(c.text);
                onCandidateApplied?.call();
              },
            ),
            AppSpacing.gapSm,
          ],
        ],
      ),
    );
  }
}

/// 单个候选 chip（紧凑胶囊，独立浮起底色）。
class _CandidateChip extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _CandidateChip({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    // 候选 chip 卡片底色全栈级派生：暗色下走 onDeep@0.06（与 sectionBg 派生
    // 模式一致），light 保持 M3 规范 surfaceContainerLow。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final candidateBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.06)
        : scheme.surfaceContainerLow;
    return Material(
      color: candidateBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                text,
                // 方案 A：纵向堆叠卡片允许 1~2 行完整显示长建议
                // （不再单行省略截断；极长文本 2 行后仍省略兜底）。
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 润色跳过/失败原因行（模型判定原文无需润色或润色失败时展示原因 + 引导）。
class _SkipReasonRow extends StatelessWidget {
  final String reason;

  const _SkipReasonRow({required this.reason});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          AppSpacing.gapSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  reason,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                AppSpacing.gapXs,
                Text(
                  '可尝试切换润色风格或修改输入后重试',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Loading（spinner + 「AI 推理中...」）。b7 诚实终态：移除伪流式光标。
/// 两阶段加载体（Task C2）：按 [ModelLoadStage] 差异化文案，spinner 暗色走
/// auroraColors.aurora（与全栈级加载过渡派生一致）。
///
/// OOM 分支（[ModelLoadStage.oomRetry]）附「重试」按钮：文案「内存不足，请
/// 释放内存后重试」+ 点击 [SmartReplyNotifier.retry] 重新触发生成（原实现仅
/// 文字提示且文案暗示自动重试，实则停在 Loading 态死等，见 UAT 01B-5）。
class _ModelLoadingBody extends ConsumerWidget {
  final ModelLoadStage stage;
  final String conversationId;

  const _ModelLoadingBody({
    required this.stage,
    required this.conversationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    // 加载过渡类全栈级派生：暗色下走 auroraColors.aurora
    // （与 LoadingBarrier / OperationSpinner / RefreshButton 加载过渡模式一致），
    // light 保持 M3 规范 primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final spinnerColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    final label = switch (stage) {
      ModelLoadStage.loading => '模型加载中...',
      ModelLoadStage.warming => 'AI 推理中...',
      ModelLoadStage.switching => '切换模型中...',
      ModelLoadStage.oomRetry => '内存不足，请释放内存后重试',
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: spinnerColor,
          ),
        ),
        AppSpacing.gapSm,
        Text(
          label,
          style: textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (stage == ModelLoadStage.oomRetry) ...[
          AppSpacing.gapSm,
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

/// 不可用禁用态行（模型未加载 / 云端未配置等，显示原因）。
///
/// 引导按钮目标按结构化原因 [cause] 经 [llmGuidanceFor] 归一到：
/// - 本地模型（未下载/缺失）→ 模型设置页「去下载」；
/// - 云端 Provider（未配置/key/endpoint 缺失）→ AI 服务页「去配置」；
/// - [cause] 为 null（旧文案兜底）→ 按本地语义跳模型设置（历史行为）。
/// 替代原「任何原因都跳模型下载页」导致云端未配置误跳错的缺口。
class _UnavailableRow extends StatelessWidget {
  final String reason;
  final LlmUnavailableReason? cause;

  const _UnavailableRow({required this.reason, this.cause});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final target = cause == null
        ? LlmGuidanceTarget.localModelSetup // 旧文案兜底：本地模型下载
        : llmGuidanceFor(cause!);
    // 内嵌面板已无 BottomSheet，直接跳转目标配置页（不再 maybePop，
    // 否则会误弹走整个 ChatPage 路由）。
    final (route, label) = switch (target) {
      LlmGuidanceTarget.cloudProviderSetup => (
          RoutePaths.aiProviders,
          '去配置',
        ),
      LlmGuidanceTarget.localModelSetup => (
          RoutePaths.modelSetup,
          '去下载',
        ),
      LlmGuidanceTarget.none => (null, null),
    };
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
          if (route != null)
            TextButton(
              onPressed: () {
                GoRouter.of(context).push(route);
              },
              child: Text(label!),
            ),
        ],
      ),
    );
  }
}
