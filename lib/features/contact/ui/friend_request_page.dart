import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_refresh_indicator.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../data/models/friend_model.dart';
import '../providers/friend_request_view_model.dart';

/// 好友申请页（纯 UI）。
///
/// 数据 + 操作态全部走 friendRequestViewModelProvider，Widget 零业务判断：
/// - 不 watch contactNotifierProvider
/// - 不 Future.microtask
/// - 不判 isAccepting / isRejecting
/// - 列表空/非空/loading 由 state.sealed 分支决定
class FriendRequestPage extends ConsumerWidget {
  const FriendRequestPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(friendRequestViewModelProvider);
    final vm = ref.read(friendRequestViewModelProvider.notifier);

    // 副作用：errorMessage 变化时弹 SnackBar + 消费（重复相同值不触发）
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('好友申请'),
        actions: [
          if (AppRefreshIndicator.isDesktop)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '刷新',
              onPressed: vm.refresh,
            ),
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

/// 列表子 Widget（仅在 state = Ready 时构造）。
class _RequestsList extends StatelessWidget {
  final FriendRequestPageReady state;
  final FriendRequestNotifier vm;

  const _RequestsList({required this.state, required this.vm});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshableListView(
      showDesktopButton: false, // AppBar 已有刷新按钮
      onRefresh: vm.refresh,
      isEmpty: state.requests.isEmpty,
      emptyBuilder: (_) => const EmptyState(
        icon: Icons.person_add_outlined,
        message: '暂无好友申请',
      ),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: state.requests.length,
        itemBuilder: (context, index) {
          final req = state.requests[index];
          return _RequestTile(
            req: req,
            theme: theme,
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

/// 单行好友申请。
class _RequestTile extends StatelessWidget {
  final FriendRequestModel req;
  final ThemeData theme;
  final bool isAccepting;
  final bool isRejecting;
  final bool isOperating;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const _RequestTile({
    required this.req,
    required this.theme,
    required this.isAccepting,
    required this.isRejecting,
    required this.isOperating,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Text(
          req.displayName.isNotEmpty ? req.displayName[0].toUpperCase() : '?',
        ),
      ),
      title: Text(req.displayName),
      subtitle: req.message != null ? Text(req.message!) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              Icons.check,
              color: isAccepting
                  ? theme.colorScheme.outline
                  : theme.colorScheme.tertiary,
            ),
            onPressed: isOperating ? null : onAccept,
          ),
          IconButton(
            icon: Icon(
              Icons.close,
              color: isRejecting
                  ? theme.colorScheme.outline
                  : theme.colorScheme.error,
            ),
            onPressed: isOperating ? null : onReject,
          ),
        ],
      ),
    );
  }
}
