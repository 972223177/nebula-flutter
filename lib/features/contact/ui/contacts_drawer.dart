import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/providers/auth_provider.dart' show tokenManagerProvider;
import '../../conversation/data/conversation_id_utils.dart' show ConversationIdUtils;
import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refresh_button.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/contact_list_view_model.dart';

/// 联系人抽屉。
///
/// 从左侧滑出，展示好友分组列表、好友申请入口、添加按钮。
/// 数据复用 [contactListPageViewModelProvider]。
class ContactsDrawer extends ConsumerWidget {
  const ContactsDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactListPageViewModelProvider);
    final vm = ref.read(contactListPageViewModelProvider.notifier);
    final theme = Theme.of(context);

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.82,
      child: SafeArea(
        child: Column(
          children: [
            // ── Header ──
            _ContactsHeader(onRefresh: vm.refresh),
            const Divider(height: 1),
            // ── 好友申请入口 ──
            if (state is ContactListPageReady)
              _RequestEntry(
                hasUnread: state.hasUnreadRequests,
                onTap: () {
                  vm.markRequestsRead();
                  context.push(RoutePaths.contactsRequests);
                },
              )
            else
              const _RequestEntryShimmer(),
            const Divider(height: 1),
            // ── 好友列表 ──
            Expanded(
              child: switch (state) {
                ContactListPageLoading() => ShimmerList(
                    itemCount: 8,
                    builder: (_) => const _DrawerFriendShimmer(),
                  ),
                ContactListPageError(:final message) => EmptyState(
                    icon: Icons.error_outline,
                    message: message,
                    onRetry: vm.refresh,
                  ),
                ContactListPageReady(:final groupedFriends) =>
                  groupedFriends.isEmpty
                      ? const EmptyState(
                          icon: Icons.people_outline,
                          message: '暂无好友',
                        )
                      : ListView(
                          children: [
                            for (final entry in groupedFriends.entries)
                              Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        20, 12, 16, 4),
                                    child: Text(
                                      entry.key,
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        color: theme
                                            .colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  for (final friend in entry.value)
                                    ListTile(
                                      dense: true,
                                      leading: CircleAvatar(
                                        radius: 18,
                                        backgroundColor: theme
                                            .colorScheme.primaryContainer,
                                        child: Text(
                                          _avatarLetter(friend.display),
                                          style: TextStyle(
                                            color: theme.colorScheme
                                                .onPrimaryContainer,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      title: Text(
                                        friend.display,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                                fontWeight: FontWeight.w500),
                                      ),
                                      onTap: () {
                                        final myId = ref
                                            .read(tokenManagerProvider)
                                            .getCurrentUserId();
                                        if (myId == null) return;
                                        final convId = ConversationIdUtils
                                            .buildPrivateConversationId(myId, friend.uid);
                                        context.push(
                                          '${RoutePaths.conversations}/$convId',
                                          extra: friend.display,
                                        );
                                      },
                                    ),
                                ],
                              ),
                          ],
                        ),
              },
            ),
            // ── 底部添加按钮 ──
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    context.push(RoutePaths.contactsAdd);
                  },
                  icon: const Icon(Icons.person_add, size: 18),
                  label: const Text('添加好友'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _avatarLetter(String text) {
    if (text.isEmpty || text == 'Unknown') return '?';
    return text[0].toUpperCase();
  }
}

/// 联系人抽屉 Header。
class _ContactsHeader extends StatelessWidget {
  final Future<bool> Function() onRefresh;
  const _ContactsHeader({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text('联系人',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
          ),
          RefreshButton(onRefresh: onRefresh, size: 20),
        ],
      ),
    );
  }
}

/// 好友申请入口。
class _RequestEntry extends StatelessWidget {
  final bool hasUnread;
  final VoidCallback onTap;

  const _RequestEntry({required this.hasUnread, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.person_add_outlined,
            size: 20, color: theme.colorScheme.primary),
      ),
      title: Row(
        children: [
          const Text('好友申请',
              style: TextStyle(fontWeight: FontWeight.w500)),
          if (hasUnread) ...[
            const SizedBox(width: 6),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.colorScheme.error,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: onTap,
    );
  }
}

class _RequestEntryShimmer extends StatelessWidget {
  const _RequestEntryShimmer();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
      ),
      title: Container(width: 80, height: 12, color: c),
      trailing:
          const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
    );
  }
}

class _DrawerFriendShimmer extends StatelessWidget {
  const _DrawerFriendShimmer();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListTile(
      dense: true,
      leading: CircleAvatar(radius: 18, backgroundColor: c),
      title: Container(width: 100, height: 12, color: c),
    );
  }
}
