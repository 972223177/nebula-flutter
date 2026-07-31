import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/refresh_button.dart';
import 'package:nebula_flutter/core/widgets/nebula_refreshable.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/friend_request_view_model.dart';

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
          if (NebulaRefreshable.isDesktop)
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

    return NebulaRefreshable(
      showDesktopButton: false,
      onRefresh: vm.refresh,
      emptyBuilder: state.requests.isEmpty
          ? (_) =>
              const EmptyState(icon: Icons.person_add_outlined, message: '暂无好友申请')
          : null,
      // 用 ListView.builder 直接渲染 _RequestTile 而非 NebulaGroup 包裹，
      // 每个 tile 通过 isFirstInGroup/isLastInGroup + backgroundColor 自管
      // 圆角归属和底色。背景仅覆盖 tile 自身高度，短列表时不铺满整屏。
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        itemCount: state.requests.length,
        itemBuilder: (context, index) {
          final req = state.requests[index];
          final isFirst = index == 0;
          final isLast = index == state.requests.length - 1;
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: _RequestTile(
              req: req,
              theme: theme,
              isFirstInGroup: isFirst,
              isLastInGroup: isLast,
              isAccepting: state.isAccepting(req.requestId),
              isRejecting: state.isRejecting(req.requestId),
              isOperating: state.isOperating(req.requestId),
              onAccept: () => vm.accept(req.requestId),
              onReject: () => vm.reject(req.requestId),
            ),
          );
        },
      ),
    );
  }
}

/// 单行好友申请 — 暗色极光下用 [NebulaListTile] 替代原 Card 容器（plan
/// 极光主题 C），圆角归属 + 软分组底色由外层 [_RequestsList] 透传。
///
/// [isFirstInGroup]/[isLastInGroup] + [backgroundColor] 替代 NebulaGroup
/// 容器包裹：每个 tile 自管圆角归属和底色，避免短列表时背景铺满视口。
class _RequestTile extends StatelessWidget {
  final FriendRequestModel req;
  final ThemeData theme;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final bool isAccepting;
  final bool isRejecting;
  final bool isOperating;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const _RequestTile({
    required this.req,
    required this.theme,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.isAccepting,
    required this.isRejecting,
    required this.isOperating,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    // 加载过渡类全栈级派生：暗色下走 auroraColors.aurora
    // （与 LoadingBarrier / OperationSpinner 加载过渡模式一致）。
    final spinnerColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    // 接受 CTA 派生：暗色下走 auroraColors.aurora（CTA/激活语义色同源）。
    final acceptColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    final msg = req.message;
    final hasMsg = msg != null && msg.isNotEmpty;
    final bg = sectionBg(context);

    return NebulaListTile(
      // 头像：暗色极光外裹品牌主色微光，与好友/会话头像统一。
      leading: NebulaAvatar(
        radius: 24,
        glowOpacity: 0.3,
        glowBlur: 16,
        glowSpread: 0,
        initials: req.displayName.isNotEmpty && req.displayName != 'Unknown'
            ? req.displayName[0].toUpperCase()
            : '?',
        textStyle: theme.textTheme.titleMedium?.copyWith(
          color: scheme.onPrimaryContainer,
        ),
      ),
      backgroundColor: bg,
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      // 文字区：displayName + 可选 message
      title: Text(
        req.displayName,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      titleTooltip: req.displayName,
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
                color: spinnerColor,
              ),
            )
          : req.status == FriendRequestStatus.PENDING
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ActionButton(
                      icon: Icons.close,
                      color: auroraColors!.danger,
                      tooltip: '拒绝',
                      onTap: onReject,
                    ),
                    AppSpacing.gapSm,
                    _ActionButton(
                      icon: Icons.check,
                      color: acceptColor,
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
String _statusLabel(FriendRequestStatus status) {
  switch (status) {
    case FriendRequestStatus.ACCEPTED:
      return '已添加好友';
    case FriendRequestStatus.REQUEST_REJECTED:
      return '已拒绝';
    default:
      return '待验证';
  }
}
