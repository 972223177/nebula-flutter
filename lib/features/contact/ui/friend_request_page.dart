import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_refresh_indicator.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/refresh_button.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../data/models/friend_model.dart';
import '../providers/friend_request_view_model.dart';

/// 好友申请页（纯 UI）。
class FriendRequestPage extends ConsumerWidget {
  const FriendRequestPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(friendRequestViewModelProvider);
    final vm = ref.read(friendRequestViewModelProvider.notifier);

    ref.listen<FriendRequestPageState>(friendRequestViewModelProvider, (
      prev,
      next,
    ) {
      if (next is FriendRequestPageReady && next.errorMessage != null) {
        final prevError = prev is FriendRequestPageReady
            ? prev.errorMessage
            : null;
        if (next.errorMessage != prevError) {
          TopNotification.showErrorCtx(context, next.errorMessage!);
          vm.clearError();
        }
      }
    });

    return NebulaScaffold(
      appBar: AppBar(
        title: const Text('好友申请'),
        actions: [
          if (AppRefreshIndicator.isDesktop)
            RefreshButton(onRefresh: vm.refresh),
        ],
      ),
      body: switch (state) {
        FriendRequestPageLoading() => const ShimmerSearchResults(itemCount: 6),
        FriendRequestPageLoadError(:final message) => EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: vm.refresh,
        ),
        FriendRequestPageReady() => _RequestsList(state: state, vm: vm),
      },
    );
  }
}

/// 好友申请列表（plan 极光主题 C 软分组）。
///
/// 所有 tile 共享 [groupColor] + 圆角归属形成 M3 软分组容器，替代原
/// [ListView.separated] + [NebulaDivider] 硬分割线。`_RequestTile` 也从
/// `Card + Padding + Row` 改造为 [NebulaListTile]，消除 stock `Card`
/// 在暗色极光主场下的视觉割裂。
class _RequestsList extends StatelessWidget {
  final FriendRequestPageReady state;
  final FriendRequestNotifier vm;

  const _RequestsList({required this.state, required this.vm});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

    return RefreshableListView(
      showDesktopButton: false,
      onRefresh: vm.refresh,
      isEmpty: state.requests.isEmpty,
      emptyBuilder: (_) =>
          const EmptyState(icon: Icons.person_add_outlined, message: '暂无好友申请'),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: state.requests.length,
        itemBuilder: (context, index) {
          final req = state.requests[index];
          final isLast = index == state.requests.length - 1;
          return _RequestTile(
            req: req,
            theme: theme,
            isFirstInGroup: index == 0,
            isLastInGroup: isLast,
            groupColor: groupColor,
            isAccepting: state.isAccepting(req.requestId),
            isRejecting: state.isRejecting(req.requestId),
            isOperating: state.isOperating(req.requestId),
            onAccept: () => vm.accept(req.requestId),
            onReject: () => vm.reject(req.requestId),
          );
        },
      ),
    );
  }
}

/// 单行好友申请 — 暗色极光下用 [NebulaListTile] 替代原 Card 容器（plan
/// 极光主题 C），圆角归属 + 软分组底色由外层 [_RequestsList] 透传。
class _RequestTile extends StatelessWidget {
  final FriendRequestModel req;
  final ThemeData theme;
  final bool isAccepting;
  final bool isRejecting;
  final bool isOperating;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  /// 软分组底色（plan 极光主题 C）。
  final Color? groupColor;

  const _RequestTile({
    required this.req,
    required this.theme,
    required this.isAccepting,
    required this.isRejecting,
    required this.isOperating,
    required this.onAccept,
    required this.onReject,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
    this.groupColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final msg = req.message;
    final hasMsg = msg != null && msg.isNotEmpty;

    return NebulaListTile(
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      groupColor: groupColor,
      // 头像：暗色极光外裹品牌主色微光，与好友/会话头像统一。
      leading: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: AppElevation.glow(
            scheme.primary,
            opacity: 0.3,
            blur: 16,
            spread: 0,
          ),
        ),
        child: CircleAvatar(
          radius: 24,
          backgroundColor: scheme.primaryContainer,
          child: Text(
            req.displayName.isNotEmpty && req.displayName != 'Unknown'
                ? req.displayName[0].toUpperCase()
                : '?',
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
      // 文字区：displayName + 可选 message
      title: Text(
        req.displayName,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: hasMsg
          ? Text(
              msg,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          : null,
      // 操作按钮：仅待处理(PENDING)请求可操作；其余按真实状态展示文案。
      trailing: isOperating
          ? SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            )
          : req.status == 'PENDING'
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ActionButton(
                      icon: Icons.close,
                      color: AppColors.danger,
                      tooltip: '拒绝',
                      onTap: onReject,
                    ),
                    AppSpacing.gapSm,
                    _ActionButton(
                      icon: Icons.check,
                      color: scheme.primary,
                      tooltip: '接受',
                      onTap: onAccept,
                    ),
                  ],
                )
              : Text(
                  _statusLabel(req.status),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
    );
  }
}

/// 圆形操作按钮。
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // 视觉圆点固定 36×36，但命中/点击区外扩到 M3 最小触摸目标 48×48，
    // 避免 36 命中区在拇指操作下误触相邻按钮。
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        child: SizedBox(
          width: AppSpacing.touchTarget,
          height: AppSpacing.touchTarget,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// 非待处理请求的展示文案（按服务端真实状态）。
String _statusLabel(String status) {
  switch (status) {
    case 'ACCEPTED':
      return '已添加好友';
    case 'REJECTED':
      return '已拒绝';
    default:
      return '待验证';
  }
}
