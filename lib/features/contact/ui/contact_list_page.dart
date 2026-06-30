import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/contact_list_view_model.dart';

/// 联系人列表页（纯 UI）。
///
/// 数据全部走 contactListPageViewModelProvider，
/// 不直接 watch contactNotifierProvider。
class ContactListPage extends ConsumerWidget {
  const ContactListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactListPageViewModelProvider);
    final vm = ref.read(contactListPageViewModelProvider.notifier);
    final theme = Theme.of(context);

    return switch (state) {
      ContactListPageLoading() =>
        ShimmerList(
          itemCount: 8,
          builder: (_) => const ShimmerConversationTile(),
        ),
      ContactListPageError(:final message) =>
        EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: vm.refresh,
        ),
      ContactListPageReady(
        :final groupedFriends,
        :final hasUnreadRequests,
      ) =>
        Scaffold(
          body: RefreshableListView(
            onRefresh: vm.refresh,
            isEmpty: false, // 好友申请入口始终可见
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                // 好友申请入口
                ListTile(
                  leading: Icon(
                    Icons.person_add_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('好友申请'),
                  trailing: hasUnreadRequests
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.error,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null,
                  onTap: () {
                    vm.markRequestsRead();
                    context.push(RoutePaths.contactsRequests);
                  },
                ),
                const Divider(),
                // 好友为空时显示提示
                if (groupedFriends.isEmpty)
                  const SizedBox(
                    height: 300,
                    child: EmptyState(
                      icon: Icons.people_outline,
                      message: '暂无好友',
                    ),
                  )
                else
                  // 拼音分组
                  for (final entry in groupedFriends.entries)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: Text(
                            entry.key,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        for (final friend in entry.value)
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              child: Text(
                                friend.display.isNotEmpty
                                    ? friend.display[0].toUpperCase()
                                    : '?',
                              ),
                            ),
                            title: Text(friend.display),
                          ),
                      ],
                    ),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () => context.push(RoutePaths.contactsAdd),
            child: const Icon(Icons.person_search_outlined),
          ),
        ),
    };
  }
}
