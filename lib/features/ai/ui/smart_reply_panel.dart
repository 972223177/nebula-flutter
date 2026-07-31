import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/widgets/refresh_button.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';

/// 面板最大宽度（E6/UX3）：桌面/横屏下约束并水平居中，避免内容被拉伸、强化聚焦。
const double kPanelMaxWidth = 560;

/// 打开 AI 建议半屏面板（b3）。
///
/// 收起键盘 → 通知 Notifier 打开（`openPanel` 懒加载 chat 模型 + 以当前输入为锚点生成）
/// → 弹出 `NebulaSheet.draggableHalfPanel`；面板关闭（拖动到底/返回/关闭按钮）经
/// `.then` 统一 `closePanel`（置 `_panelOpen=false`、清在途流与冻结标志）。
///
/// 关闭信号：来自「去输入」按钮时携带 `true`，由 `.then` 收尾后把焦点交回
/// 聊天输入框、弹出键盘（方案 A，消除「在面板内输入」的误会）；其余关闭途径
/// pop 无参（null），不抢焦点。
void showSmartReplyPanel(BuildContext context,
    {required String conversationId}) {
  final container = ProviderScope.containerOf(context);
  final notifier =
      container.read(smartReplyProvider(conversationId).notifier);
  notifier.openPanel();
  // 打开即收起键盘（面板半屏遮挡输入框，无需键盘）。
  FocusScope.of(context).unfocus();

  NebulaSheet.draggableHalfPanel<bool>(
    context: context,
    child: _SmartReplyPanelContent(conversationId: conversationId),
  ).then((focusInput) {
    container
        .read(smartReplyProvider(conversationId).notifier)
        .closePanel();
    // 方案 A：关闭面板（来自「去输入」按钮携带 true 信号）后把焦点交回
    // 聊天输入框，弹出键盘，用户直接打字。
    if (focusInput == true) {
      container.read(chatInputFocusProvider(conversationId)).requestFocus();
    }
  });
}

/// 面板内容组件 — 标题区 + 内容区 + AIGC 合规标识。
/// 拖拽、snap、haptic 由 [NebulaSheet.draggableHalfPanel] 内部处理。
class _SmartReplyPanelContent extends ConsumerStatefulWidget {
  final String conversationId;

  const _SmartReplyPanelContent({required this.conversationId});

  @override
  ConsumerState<_SmartReplyPanelContent> createState() =>
      _SmartReplyPanelContentState();
}

class _SmartReplyPanelContentState
    extends ConsumerState<_SmartReplyPanelContent> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final state = ref.watch(smartReplyProvider(widget.conversationId));
    // AI 徽标 / Idle Polish 提示全栈级派生：暗色下走 onDeep@0.12 + onDeep
    // （与 _RecommendedChip / smart_reply_panel AI 徽标同源），
    // light 保持 M3 规范 secondaryContainer / surfaceContainerHighest。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final aiBadgeBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.12)
        : scheme.secondaryContainer;
    final aiBadgeFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onSecondaryContainer;
    final idlePolishBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest;

    final isIdlePolish =
        state is SmartReplyIdle && state.mode == ReplyMode.inputPolish;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kPanelMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // — 标题区 —
            // AI 徽标 + "AI 建议" + "智能回复 · 一键填入" + RefreshButton
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  // AI 徽标 (leading 容器同源：暗色下走 onDeep@0.12 + onDeep，
                  // 光晕保留 scheme.primary @ 0.3 是设计意图 — 极光品牌主色识别符)
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: aiBadgeBg,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.radiusSm),
                      boxShadow: AppElevation.glow(
                        scheme.primary,
                        opacity: 0.3,
                        blur: 12,
                        spread: -6,
                      ),
                    ),
                    child: Icon(
                      Icons.auto_awesome,
                      size: 18,
                      color: aiBadgeFg,
                    ),
                  ),
                  AppSpacing.gapSm,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'AI 建议',
                          style: textTheme.titleMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '智能回复 · 一键填入',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.gapSm,
                  RefreshButton(onRefresh: () async {
                    try {
                      ref.read(smartReplyProvider(widget.conversationId).notifier).refresh();
                      return true;
                    } catch (_) {
                      return false;
                    }
                  }),
                ],
              ),
            ),
            // Idle Polish 提示：输入框为空时，引导用户去下方聊天框输入，
            // 而非误以为要在面板内输入。整行可点 → 关闭面板并把焦点交回
            // 聊天输入框（方案 A）。
            if (isIdlePolish)
              InkWell(
                onTap: () {
                  // 携带「需聚焦输入」信号关闭面板，由 showSmartReplyPanel
                  // 的 .then 统一收尾并把焦点交回聊天输入框。
                  Navigator.of(context).maybePop(true);
                },
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                child: Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    // Idle Polish 提示全栈级派生：暗色下走 onDeep@0.16
                    // （与 _SourceBadge / LinearProgressIndicator bg / AI 徽标
                    // 「已内置」chip 同源），light 保持 M3 规范 surfaceContainerHighest。
                    color: idlePolishBg,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.edit_note,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      AppSpacing.gapSm,
                      Expanded(
                        child: Text(
                          '先在下方聊天框输入内容，AI 才能帮你润色',
                          style: textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                      AppSpacing.gapSm,
                      Text(
                        '去输入 ›',
                        style: textTheme.labelLarge?.copyWith(
                          color: isDark && auroraColors != null
                              ? auroraColors.aurora
                              : scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // 内容区
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                ),
                child: SmartReplyContent(
                    conversationId: widget.conversationId),
              ),
            ),
            // AIGC 合规标识
            const SmartReplyAiTag(),
            SizedBox(height: MediaQuery.of(context).padding.bottom),
          ],
        ),
      ),
    );
  }
}
