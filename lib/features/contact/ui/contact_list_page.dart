import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/top_notification.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/contact_notifier.dart';

/// 联系人列表页。
class ContactListPage extends ConsumerWidget {
  const ContactListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactNotifierProvider);
    final theme = Theme.of(context);

    ref.listen(contactNotifierProvider, (prev, next) {
      if (next is ContactError && prev is! ContactError) {
        TopNotification.showError(context, next.message);
      }
    });

    if (state is ContactLoading) {
      return ShimmerList(
        itemCount: 8,
        builder: (_) => const ShimmerConversationTile(),
      );
    }

    if (state is ContactError) {
      return Center(child: Text('加载失败: ${(state as ContactError).message}'));
    }

    if (state is ContactLoaded) {
      final loaded = state as ContactLoaded;

      return Scaffold(
        body: ListView(
          children: [
            // 好友申请入口
            ListTile(
              leading: Icon(
                Icons.person_add_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: const Text('好友申请'),
              trailing: loaded.hasUnreadRequests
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
                ref.read(contactNotifierProvider.notifier).markRequestsRead();
                context.push(RoutePaths.contactsRequests);
              },
            ),
            const Divider(),
            // 拼音分组
            for (final entry in loaded.groupedFriends.entries)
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
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  for (final friend in entry.value)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor:
                            Theme.of(context).colorScheme.primaryContainer,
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
        floatingActionButton: FloatingActionButton(
          onPressed: () {
            context.push(RoutePaths.contactsAdd);
          },
          child: const Icon(Icons.person_search_outlined),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
