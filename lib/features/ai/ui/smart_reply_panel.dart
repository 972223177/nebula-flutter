import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';

/// 内嵌智能回复面板（输入框下方的单行紧凑条，类微信表情包 panel）。
///
/// 纯展示 [ConsumerWidget]：仅消费 [SmartReplyContent]（内含 `ref.watch` 五态）
/// 与 [SmartReplyAiTag]（AIGC 合规）。展开 / 收起、键盘互斥、模型前置判断的
/// 触发（`openPanel` / `closePanel` / `_runGenerate` 懒加载）由外层 ChatPage 驱动
/// 的 [SmartReplyNotifier] 状态机负责，本组件只负责「浮起容器 + 内容」渲染。
///
/// 独立浮起底色（Card 容器派生）：暗色下 `onDeep @ 0.08`，light 保持 M3 规范
/// `surfaceContainer`，与消息区、输入框形成视觉分层。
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
