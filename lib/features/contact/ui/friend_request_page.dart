import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/contact_notifier.dart';

/// 好友申请页。
class FriendRequestPage extends ConsumerWidget {
  const FriendRequestPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactNotifierProvider);

    // 每次进入页面强制刷新好友申请列表（页面级拉取，与 build() 首次拉取解耦）
    // microtask 推到 build 之后，避免 build 期间触发 IO
    Future.microtask(
      () => ref.read(contactNotifierProvider.notifier).refreshRequests(),
    );

    // 进入页面时标记已读（通过 listen 确保仅执行一次）
    ref.listen(contactNotifierProvider, (prev, next) {
      if (prev is ContactLoading && next is ContactLoaded) {
        ref.read(contactNotifierProvider.notifier).markRequestsRead();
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
                            icon: Icon(Icons.check, color: theme.colorScheme.tertiary),
                            onPressed: () => ref
                                .read(contactNotifierProvider.notifier)
                                .acceptRequest(req.requestId),
                          ),
                          IconButton(
                            icon: Icon(Icons.close, color: theme.colorScheme.error),
                            onPressed: () => ref
                                .read(contactNotifierProvider.notifier)
                                .rejectRequest(req.requestId),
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
