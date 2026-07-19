import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../data/smart_reply_service.dart';
import '../providers/smart_reply_provider.dart';
import '../providers/smart_reply_state.dart';
import 'smart_reply_bar.dart';

/// 面板最大宽度（E6/UX3）：桌面/横屏下约束并水平居中，避免内容被拉伸、强化聚焦。
const double kPanelMaxWidth = 560;

/// 打开 AI 建议半屏面板（b3）。
///
/// 收起键盘 → 通知 Notifier 打开（`openPanel` 懒加载 chat 模型 + 以当前输入为锚点生成）
/// → 弹出 `NebulaSheet.draggableHalfPanel`；面板关闭（拖动到底/返回/关闭按钮）经
/// `.then` 统一 `closePanel`（置 `_panelOpen=false`、清在途流与冻结标志）。
void showSmartReplyPanel(BuildContext context,
    {required String conversationId}) {
  final container = ProviderScope.containerOf(context);
  final notifier =
      container.read(smartReplyProvider(conversationId).notifier);
  notifier.openPanel();
  // 打开即收起键盘（面板半屏遮挡输入框，无需键盘）。
  FocusScope.of(context).unfocus();

  NebulaSheet.draggableHalfPanel<void>(
    context: context,
    child: _SmartReplyPanelContent(conversationId: conversationId),
  ).then((_) {
    container
        .read(smartReplyProvider(conversationId).notifier)
        .closePanel();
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
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(smartReplyProvider(widget.conversationId));

    final isIdlePolish =
        state is SmartReplyIdle && state.mode == ReplyMode.inputPolish;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kPanelMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // — 标题区 —
            // AI 徽标 + "AI 建议" + "智能回复 · 一键填入" + _RefreshButton
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  // AI 徽标 (secondaryContainer + auto_awesome)
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.radiusSm),
                      boxShadow: AppElevation.glow(
                        scheme.primary,
                        opacity: 0.3,
                        blur: 12,
                        spread: 0,
                      ),
                    ),
                    child: Icon(
                      Icons.auto_awesome,
                      size: 18,
                      color: scheme.onSecondaryContainer,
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
                  _RefreshButton(conversationId: widget.conversationId),
                ],
              ),
            ),
            // Idle Polish 提示
            if (isIdlePolish)
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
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
                        '请先输入…',
                        style: textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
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

/// 刷新按钮：Loading 期间旋转 360° 且禁用，否则触发 [SmartReplyNotifier.refresh]。
class _RefreshButton extends ConsumerWidget {
  final String conversationId;

  const _RefreshButton({required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(smartReplyProvider(conversationId));
    final isLoading = state is SmartReplyLoading;
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    return IconButton(
      tooltip: '刷新',
      style: IconButton.styleFrom(
        foregroundColor: scheme.onSurfaceVariant,
      ),
      onPressed: isLoading
          ? null
          : () {
              HapticFeedback.lightImpact();
              notifier.refresh();
            },
      icon: isLoading
          ? const _SpinningRefreshIcon()
          : const Icon(Icons.refresh),
    );
  }
}

/// Loading 期间持续旋转的刷新图标（200ms 级缓动，视觉轻反馈）。
class _SpinningRefreshIcon extends StatefulWidget {
  const _SpinningRefreshIcon();

  @override
  State<_SpinningRefreshIcon> createState() => _SpinningRefreshIconState();
}

class _SpinningRefreshIconState extends State<_SpinningRefreshIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
        turns: _controller,
        child: const Icon(Icons.refresh),
      );
}
