import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refresh_button.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../providers/contact_list_view_model.dart';
import 'contact_select_list.dart';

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
            // ── 我的群组入口 ──
            ListTile(
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  // 群组入口：tertiary 品牌色微光，与好友申请入口呼应。
                  boxShadow: AppElevation.glow(
                    theme.colorScheme.tertiary,
                    opacity: 0.28,
                    blur: 12,
                  ),
                ),
                child: Icon(Icons.group_outlined,
                    size: 20, color: theme.colorScheme.tertiary),
              ),
              title: const Text('我的群组',
                  style: TextStyle(fontWeight: FontWeight.w500)),
              trailing: const Icon(Icons.chevron_right, size: 20),
              onTap: () => context.push(RoutePaths.groupList),
            ),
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
                      :                         ContactSelectList(
                          groupedFriends: groupedFriends,
                          onTap: (friend) {
                            context.push(
                              RoutePaths.friendProfile
                                  .replaceFirst(':uid', friend.uid.toString()),
                              extra: friend.display,
                            );
                          },
                        ),
              },
            ),
            // ── 底部添加按钮 ──
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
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

}

/// 联系人抽屉 Header。
class _ContactsHeader extends StatelessWidget {
  final Future<bool> Function() onRefresh;
  const _ContactsHeader({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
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
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          // 好友申请入口：品牌主色光晕，未读时更突出（呼应会话未读胶囊）。
          boxShadow: AppElevation.glow(
            theme.colorScheme.primary,
            opacity: 0.3,
            blur: 12,
          ),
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
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(AppSpacing.radiusSm)),
      ),
      title: Container(width: 80, height: 12, color: c),
      trailing:
          Icon(Icons.chevron_right,
              size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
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
