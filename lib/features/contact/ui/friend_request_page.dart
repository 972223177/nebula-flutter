import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/top_notification.dart';
import '../providers/contact_notifier.dart';
import '../providers/friend_request_view_model.dart';

/// 好友申请页。
///
/// 数据来源：ContactNotifier（Drift Stream 推送，SSOT）。
/// 操作语义：FriendRequestNotifier（页面级 ViewModel）。
class FriendRequestPage extends ConsumerWidget {
  const FriendRequestPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 数据：来自全局 ContactNotifier（Drift Stream 推送）
    final state = ref.watch(contactNotifierProvider);

    // 操作态：来自页面 ViewModel（Accepting/Rejecting/Error）
    final viewModel = ref.watch(friendRequestViewModelProvider);
    final vmNotifier = ref.read(friendRequestViewModelProvider.notifier);

    // 进入页面：主动刷新 + 首次加载完成后标记已读
    Future.microtask(vmNotifier.refresh);
    ref.listen(contactNotifierProvider, (prev, next) {
      if (prev is ContactLoading && next is ContactLoaded) {
        vmNotifier.markRead();
      }
    });

    // 监听 ViewModel 错误 → 弹 SnackBar（下次操作自动覆盖）
    ref.listen(friendRequestViewModelProvider, (prev, next) {
      if (next is FriendRequestPageError && prev is! FriendRequestPageError) {
        TopNotification.showErrorCtx(context, next.message);
      }
    });

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('好友申请')),
      body: state is ContactLoaded
          ? (state).incomingRequests.isEmpty
              ? const Center(child: Text('暂无好友申请'))
              : ListView.builder(
                  itemCount:
                      (state).incomingRequests.length,
                  itemBuilder: (context, index) {
                    final req =
                        (state).incomingRequests[index];
                    final isAccepting = viewModel is FriendRequestPageAccepting &&
                        viewModel.requestId == req.requestId;
                    final isRejecting = viewModel is FriendRequestPageRejecting &&
                        viewModel.requestId == req.requestId;
                    final isBusy = isAccepting || isRejecting;

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Text(
                          req.displayName.isNotEmpty
                              ? req.displayName[0].toUpperCase()
                              : '?',
                        ),
                      ),
                      title: Text(req.displayName),
                      subtitle: req.message != null
                          ? Text(req.message!)
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(Icons.check,
                                color: isAccepting
                                    ? theme.colorScheme.outline
                                    : theme.colorScheme.tertiary),
                            onPressed: isBusy
                                ? null
                                : () => vmNotifier.accept(req.requestId),
                          ),
                          IconButton(
                            icon: Icon(Icons.close,
                                color: isRejecting
                                    ? theme.colorScheme.outline
                                    : theme.colorScheme.error),
                            onPressed: isBusy
                                ? null
                                : () => vmNotifier.reject(req.requestId),
                          ),
                        ],
                      ),
                    );
                  },
                )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
