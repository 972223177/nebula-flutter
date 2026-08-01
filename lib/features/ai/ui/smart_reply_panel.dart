import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';

/// 内嵌智能回复面板（输入框下方的单行紧凑条，类微信表情包 panel）。
///
/// 纯展示 [ConsumerWidget]：消费 [SmartReplyContent]（内含 `ref.watch` 五态）
/// 与 [SmartReplyAiTag]（AIGC 合规）。展开 / 收起、键盘互斥、模型前置判断的
/// 触发（`openPanel` / `closePanel` / `_runGenerate` 懒加载）由外层 ChatPage 驱动
/// 的 [SmartReplyNotifier] 状态机负责，本组件只负责「浮起容器 + 内容」渲染。
///
/// 独立浮起底色（Card 容器派生）：暗色下 `onDeep @ 0.08`，light 保持 M3 规范
/// `surfaceContainer`，与消息区、输入框形成视觉分层。
///
/// **容器始终渲染**：panel 已展开后容器始终在场，避免 ChatInputBar 因 panel
/// 区域高度跳变被错位顶起（仅"展开态"由外层 AnimatedSize 触发 `_aiPanelOpen`
/// 切换显隐，本组件**不再**根据内容状态决定整体可见性）。
///
/// **占位行**：当 [SmartReplyState] 为 [SmartReplyIdle] /
/// [SmartReplyUnavailable] 且 `reason == null` 时（用户点 ✨ 展开但尚未输入 /
/// 模型未就绪），渲染一个低高度的「激活态」提示行（图标 + 一句提示），让 panel
/// 区域始终有可见内容、ChatInputBar 位置稳定，同时给用户明确的"AI 已就绪"反馈，
/// 不再出现"仅 AIGC 标签的孤儿空面板"或"panel 完全隐藏但 input bar 被顶"两种
/// 旧 bug 形态。
class SmartReplyPanel extends ConsumerWidget {
  /// 会话标识（与 chatNotifier / smartReplyProvider 同 family key）。
  final String conversationId;

  /// 候选点击填入后的回调（外层 ChatPage 据此收起面板 + 焦点回输入框）。
  final VoidCallback? onCandidateApplied;

  const SmartReplyPanel({
    super.key,
    required this.conversationId,
    this.onCandidateApplied,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(smartReplyProvider(conversationId));
    final isEmpty = state is SmartReplyIdle ||
        (state is SmartReplyUnavailable && (state).reason == null);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 面板浮起底色全栈级派生：暗色下走 onDeep@0.08（Card 容器），
    // light 保持 M3 规范 surfaceContainer。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final panelBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.08)
        : scheme.surfaceContainer;

    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isEmpty)
            // 激活态占位行：panel 已展开但尚无内容（未输入 / 模型未就绪）。
            // 保持 panel 区域稳定有内容高度 + 给用户明确"AI 就绪"反馈。
            _ReadyHintRow(state: state)
          else
            // 单行紧凑条内容（模式切换 + 横向候选 / 状态反馈）。
            SmartReplyContent(
              conversationId: conversationId,
              onCandidateApplied: onCandidateApplied,
            ),
          // AIGC 合规标识（AI 生成标识，面板常驻底部）。
          const SmartReplyAiTag(),
        ],
      ),
    );
  }
}

/// 激活态占位行：panel 已展开但内容为空（Idle / Unavailable-null）时渲染。
///
/// 单一可见提示（图标 + 一句话），避免出现"仅 AIGC 标签的孤儿空面板"
/// 或"panel 不可见但 ChatInputBar 被顶"的两种旧 bug 形态。
class _ReadyHintRow extends StatelessWidget {
  /// 当前 state（用于派生提示文案：Idle → "输入内容以获取 AI 建议"，
  /// Unavailable(null) → "AI 尚未启用"，其它隐藏本组件）。
  final SmartReplyState state;

  const _ReadyHintRow({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final (icon, label) = switch (state) {
      SmartReplyIdle() => (Icons.auto_awesome_outlined, 'AI 已就绪，输入内容以获取建议'),
      SmartReplyUnavailable() => (Icons.info_outline, 'AI 尚未启用'),
      _ => (Icons.info_outline, 'AI 已就绪'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          AppSpacing.gapSm,
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
