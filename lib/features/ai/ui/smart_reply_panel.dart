import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/smart_reply_service.dart';
import '../providers/smart_reply_provider.dart';
import '../providers/smart_reply_state.dart';
import 'smart_reply_bar.dart';

/// 面板最大宽度（E6/UX3）：桌面/横屏下约束并水平居中，避免内容被拉伸、强化聚焦。
const double kPanelMaxWidth = 560;

/// 打开 AI 建议半屏面板（b3）。
///
/// 收起键盘 → 通知 Notifier 打开（`openPanel` 懒加载 chat 模型 + 以当前输入为锚点生成）
/// → 弹出 `DraggableScrollableSheet`；面板关闭（拖动到底/返回/关闭按钮）经
/// `whenComplete` 统一 `closePanel`（置 `_panelOpen=false`、清在途流与冻结标志）。
void showSmartReplyPanel(BuildContext context,
    {required String conversationId}) {
  final container = ProviderScope.containerOf(context);
  final notifier =
      container.read(smartReplyProvider(conversationId).notifier);
  notifier.openPanel();
  // 打开即收起键盘（面板半屏遮挡输入框，无需键盘）。
  FocusScope.of(context).unfocus();

  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (ctx) => Stack(
      children: [
        // 背景遮罩：点击面板外空白区（顶部/两侧）dismiss，
        // 与 DraggableScrollableSheet 的拖拽/滚动互不干扰。
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.of(ctx).maybePop(),
            behavior: HitTestBehavior.opaque,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kPanelMaxWidth),
            child: _SmartReplySheet(conversationId: conversationId),
          ),
        ),
      ],
    ),
  ).whenComplete(() {
    container
        .read(smartReplyProvider(conversationId).notifier)
        .closePanel();
  });
}

/// 半屏面板容器：拖拽手柄 + 标题栏 + 内容区（复用 [SmartReplyContent]）+ AIGC 标识常驻。
class _SmartReplySheet extends ConsumerWidget {
  final String conversationId;

  const _SmartReplySheet({required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(smartReplyProvider(conversationId));

    final isIdlePolish =
        state is SmartReplyIdle && state.mode == ReplyMode.inputPolish;

    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollController) => Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusXl),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        // UX5：标题栏与背景同色，靠间距与轻分隔弱化 chrome，突出候选内容。
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部拖拽手柄（M3 32×4）。
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            // 标题栏：标题 + 刷新（加载时旋转/禁用）+ 关闭。
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: Text(
                      'AI 建议',
                      style: textTheme.titleMedium
                          ?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  const Spacer(),
                  _RefreshButton(conversationId: conversationId),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(ctx).maybePop(),
                  ),
                ],
              ),
            ),
            // E2/b9：面板内空草稿润色态提示（不再依赖 bar 的 shrink 隐藏逻辑）。
            if (isIdlePolish)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Text(
                  '请先输入…',
                  style: textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            // 内容区（面板自身负责滚动容器，内容只渲染态）。
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SmartReplyContent(conversationId: conversationId),
              ),
            ),
            // 合规标识区（Block 4）：底部常驻，不随内容滚动。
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
    final state = ref.watch(smartReplyProvider(conversationId));
    final isLoading = state is SmartReplyLoading;
    final notifier = ref.read(smartReplyProvider(conversationId).notifier);
    return IconButton(
      tooltip: '刷新',
      onPressed: isLoading ? null : notifier.refresh,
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
