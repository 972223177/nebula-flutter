import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/operation_spinner.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/top_notification.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../generated/nebula/friend/friend.pbenum.dart';
import '../providers/add_friend_view_model.dart';

/// 添加好友页（纯 UI）。
///
/// 搜索 → 展示结果 → 后台 batchCheck 查询关系 → 按钮状态更新。
/// 搜索 Loading 使用 CircularProgressIndicator（避免 Shimmer 动画与键盘冲突卡死）。
class AddFriendPage extends ConsumerStatefulWidget {
  const AddFriendPage({super.key});

  @override
  ConsumerState<AddFriendPage> createState() => _AddFriendPageState();
}

class _AddFriendPageState extends ConsumerState<AddFriendPage> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addFriendViewModelProvider);
    final vm = ref.read(addFriendViewModelProvider.notifier);
    final theme = Theme.of(context);

    ref.listen<AddFriendPageState>(addFriendViewModelProvider, (prev, next) {
      if (next is AddFriendPageSearchError &&
          prev is! AddFriendPageSearchError) {
        TopNotification.showErrorCtx(context, next.message);
      }
      if (next is AddFriendPageResults) {
        if (next.errorMessage != null) {
          final prevError = prev is AddFriendPageResults
              ? prev.errorMessage
              : null;
          if (next.errorMessage != prevError) {
            TopNotification.showErrorCtx(context, next.errorMessage!);
            vm.clearError();
          }
        }
        if (next.successMessage != null) {
          final prevSuccess = prev is AddFriendPageResults
              ? prev.successMessage
              : null;
          if (next.successMessage != prevSuccess) {
            TopNotification.showSuccess(next.successMessage!);
            vm.clearSuccess();
          }
        }
      }
    });

    return NebulaScaffold(
      appBar: AppBar(title: const Text('添加好友')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索用户名...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
              ),
              onChanged: vm.onSearchChanged,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
            ),
          ),
          switch (state) {
            AddFriendPageIdle() => const SizedBox.shrink(),
            AddFriendPageSearching() => const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
            ),
            AddFriendPageSearchError() => EmptyState(
              icon: Icons.error_outline,
              message: '搜索失败，请重试',
              onRetry: vm.refresh,
            ),
            AddFriendPageResults(
              :final users,
              :final statuses,
              :final requestIds,
              :final addingUid,
            ) =>
              Expanded(
                child: RefreshableListView(
                  onRefresh: vm.refresh,
                  isEmpty: users.isEmpty,
                  emptyBuilder: (_) => const Text('未找到用户'),
                  // 软分组（plan 极光主题 C）：ListView.builder + 所有 tile 共享
                  // [groupColor] + 圆角归属，去除 [NebulaDivider] 硬分割线。
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final user = users[index];
                      final uid = user.uid.toInt();
                      final status = statuses[uid];
                      final isLast = index == users.length - 1;
                      return _UserTile(
                        user: user,
                        uid: uid,
                        status: status,
                        requestId: requestIds[uid],
                        addingUid: addingUid,
                        theme: theme,
                        isFirstInGroup: index == 0,
                        isLastInGroup: isLast,
                        groupColor: theme.colorScheme.surfaceContainerLow
                            .withValues(alpha: 0.5),
                        vm: vm,
                      );
                    },
                  ),
                ),
              ),
          },
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  final dynamic user;
  final int uid;
  final FriendRelationStatus? status;
  final int? requestId;
  final int? addingUid;
  final ThemeData theme;
  final AddFriendNotifier vm;

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  /// 软分组底色（plan 极光主题 C）。
  final Color? groupColor;

  const _UserTile({
    required this.user,
    required this.uid,
    required this.status,
    required this.requestId,
    required this.addingUid,
    required this.theme,
    required this.vm,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
    this.groupColor,
  });

  @override
  Widget build(BuildContext context) {
    final name =
        (user.displayName.isNotEmpty ? user.displayName : user.username)
            as String;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return NebulaListTile(
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      groupColor: groupColor,
      leading: Container(
        // 暗色极光：添加好友搜索结果头像外裹品牌主色微光，与好友头像统一。
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: AppElevation.glow(
            theme.colorScheme.primary,
            opacity: 0.28,
            blur: 14,
            spread: 0,
          ),
        ),
        child: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Text(initial),
        ),
      ),
      title: Text(name),
      subtitle: _buildSubtitle(),
      trailing: _buildAction(),
    );
  }

  Widget? _buildSubtitle() {
    if (status == FriendRelationStatus.PENDING_RECEIVED) {
      return Text('对方已申请添加你', style: theme.textTheme.labelSmall);
    }
    return null;
  }

  Widget _buildAction() {
    switch (status) {
      case FriendRelationStatus.FRIEND:
        return TextButton(
          onPressed: null,
          child: Text(
            '已是好友',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        );
      case FriendRelationStatus.PENDING_SENT:
        return OperationSpinner(
          isLoading: addingUid == uid,
          size: 16,
          child: TextButton(
            onPressed: null,
            child: Text(
              '等待验证',
              style: TextStyle(color: theme.colorScheme.primary),
            ),
          ),
        );
      case FriendRelationStatus.PENDING_RECEIVED:
        final isOperating = addingUid == uid;
        // isLoading 时**不**把按钮置为 disabled：disabled 暗灰背景 + 深色
        // onPrimary 在暗色极光下几乎不可见（详见 login_page 注释）。保持
        // active 视觉让 loading 用 onPrimary 在 primary 背景上高对比度。
        // 防重入：vm.acceptReceivedRequest / vm.addFriend 首行即设置
        // `addingUid: uid`（同步），第二次点击进入 onPressed 时 addingUid
        // 已更新，UI 层 `isOperating` 再次判定为 true，vm 内部也会通过
        // `state.addingUid` 守卫。
        return FilledButton(
          onPressed: () => vm.acceptReceivedRequest(uid, requestId!),
          style: FilledButton.styleFrom(
            // M3: 文字按钮最小 64×40，shrinkWrap 避免默认 padding 撑大点击区。
            minimumSize: AppSpacing.dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: OperationSpinner(
            isLoading: isOperating,
            size: 16,
            color: theme.colorScheme.onPrimary,
            child: const Text('接受'),
          ),
        );
      default: // NONE or REJECTED or null
        final isOperating = addingUid == uid;
        return FilledButton(
          onPressed: () => vm.addFriend(uid),
          style: FilledButton.styleFrom(
            // M3: 文字按钮最小 64×40，shrinkWrap 避免默认 padding 撑大点击区。
            minimumSize: AppSpacing.dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: OperationSpinner(
            isLoading: isOperating,
            size: 16,
            color: theme.colorScheme.onPrimary,
            child: const Text('添加'),
          ),
        );
    }
  }
}
