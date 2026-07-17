import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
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
    backgroundColor: AppColors.transparent,
    barrierColor: AppColors.barrierDark,
    // 直接返回 sheet 本体，不要再用全屏 Stack / Positioned.fill 包装：
    // Positioned.fill 会撑爆 BottomSheet 的尺寸，使其 elevation 投影铺满
    // 全屏并从 sheet 两侧溢出成"只覆盖 dialog 宽度的竖向光晕带"。
    // isDismissible + barrierColor 已天然支持面板外空白区点击 dismiss，
    // 无需自管 GestureDetector。
    builder: (ctx) => _SmartReplySheet(conversationId: conversationId),
  ).whenComplete(() {
    container
        .read(smartReplyProvider(conversationId).notifier)
        .closePanel();
  });
}

/// 半屏面板容器：拖拽手柄 + 标题栏 + 内容区（复用 [SmartReplyContent]）+ AIGC 标识常驻。
///
/// 交互升级：
/// - 吸附式拖拽（`snap` + 缓动落位动画），跨档位 [HapticFeedback] 轻反馈。
/// - 标题栏随内容滚动浮现细分隔线（状态响应）。
/// - 拖动手柄/标题区向下甩动超过阈值即关闭并触发中等触觉反馈。
class _SmartReplySheet extends ConsumerStatefulWidget {
  final String conversationId;

  const _SmartReplySheet({required this.conversationId});

  @override
  ConsumerState<_SmartReplySheet> createState() => _SmartReplySheetState();
}

class _SmartReplySheetState extends ConsumerState<_SmartReplySheet> {
  /// 记录上一帧吸附比例，用于跨档位触觉反馈（去抖）。
  double _lastExtent = 0.5;

  /// 内容已滚动：标题栏浮现细分隔线（状态响应）。
  bool _headerElevated = false;

  /// 手柄/标题区向下拖动累计位移（用于甩动关闭判定）。
  double _dragDelta = 0;

  void _onScrollableNotify(DraggableScrollableNotification n) {
    // 跨档位（0.5 ↔ 0.9）时给出轻触觉反馈，强化吸附“咔哒”感。
    if ((_lastExtent - n.extent).abs() > 0.18) {
      HapticFeedback.selectionClick();
      _lastExtent = n.extent;
    }
  }

  bool _onContentScroll(ScrollNotification n) {
    final elevate = n.metrics.pixels > 4;
    if (elevate != _headerElevated) {
      setState(() => _headerElevated = elevate);
    }
    return false;
  }

  void _onHandleDragStart(DragStartDetails _) => _dragDelta = 0;

  void _onHandleDragUpdate(DragUpdateDetails d) => _dragDelta += d.delta.dy;

  void _onHandleDragEnd(BuildContext ctx, DragEndDetails d) {
    // 向下累计位移或向下甩动速度超过阈值 → 关闭面板。
    if (_dragDelta > 64 || d.velocity.pixelsPerSecond.dy > 320) {
      HapticFeedback.mediumImpact();
      Navigator.of(ctx).maybePop();
    }
    _dragDelta = 0;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(smartReplyProvider(widget.conversationId));

    final isIdlePolish =
        state is SmartReplyIdle && state.mode == ReplyMode.inputPolish;

    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (n) {
        _onScrollableNotify(n);
        return false;
      },
      child: DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        // 吸附式拖拽：松手后缓动落位到大/小档，过渡更顺滑。
        snap: true,
        snapSizes: const [0.5, 0.9],
        snapAnimationDuration: const Duration(milliseconds: 300),
        expand: false,
        builder: (ctx, scrollController) => Container(
          // M3 现代化材质：surfaceContainerHigh + 顶部大圆角 + 柔和投影（状态响应阴影）。
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppSpacing.radiusXl),
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.25),
                blurRadius: 24,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          // 内容区水平约束到 kPanelMaxWidth 并居中（E6/UX3：桌面/横屏下内容
          // 不被拉伸、强化聚焦）；sheet 本体已铺满全宽，boxShadow 两侧不再
          // 形成"只覆盖 dialog 宽度的竖向光晕带"。
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: kPanelMaxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              // 拖拽手柄 + 标题栏合并为可向下甩动关闭的抓取区（chrome 区不滚动，
              // 不影响内容区拖拽改大小）。
              GestureDetector(
                key: const Key('sheet_handle'),
                behavior: HitTestBehavior.translucent,
                onVerticalDragStart: _onHandleDragStart,
                onVerticalDragUpdate: _onHandleDragUpdate,
                onVerticalDragEnd: (d) => _onHandleDragEnd(ctx, d),
                child: Column(
                  children: [
                    // 顶部拖拽手柄（更精致的胶囊，带浅色轨道背景）。
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(
                          top: AppSpacing.sm,
                          bottom: AppSpacing.xs,
                        ),
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                        ),
                      ),
                    ),
                    // 标题栏：AI 徽标 + 标题/副标题 + 刷新 + 关闭；滚动后浮现分隔线。
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        border: _headerElevated
                            ? Border(
                                bottom: BorderSide(
                                  color: scheme.outlineVariant
                                      .withValues(alpha: 0.6),
                                ),
                              )
                            : null,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          // AI 徽标（secondaryContainer 胶囊 + spark 图标），外裹品牌主色微光，
                          // 呼应设置页「AI 智能回复」入口、聊天 AI 按钮的同一品牌语言。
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
                          // 原关闭按钮已移除：isDismissible + barrierColor 天然接管
                          // 面板外点击关闭，DraggableScrollableSheet 拖拽到底/手柄
                          // 甩动关闭（_onHandleDragEnd）提供第二条原生关闭路径。
                          // 释放出的空间由 Expanded(title) 自然吸收，刷新按钮右对齐。
                          AppSpacing.gapSm,
                          _RefreshButton(conversationId: widget.conversationId),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // E2/b9：面板内空草稿润色态提示（不再依赖 bar 的 shrink 隐藏逻辑）。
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
              // 内容区（面板自身负责滚动容器，内容只渲染态）。
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onContentScroll,
                  child: SingleChildScrollView(
                    controller: scrollController,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: SmartReplyContent(
                        conversationId: widget.conversationId),
                  ),
                ),
              ),
              // 合规标识区（Block 4）：底部常驻，不随内容滚动；滚动后浮现顶部分隔线。
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  border: _headerElevated
                      ? Border(
                          top: BorderSide(
                            color: scheme.outlineVariant.withValues(alpha: 0.6),
                          ),
                        )
                      : null,
                ),
                child: const SmartReplyAiTag(),
              ),
              SizedBox(height: MediaQuery.of(context).padding.bottom),
            ],
          ),
        ),
      ),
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
