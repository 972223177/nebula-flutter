import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/refresh_button.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/features/contact/providers/contact_list_view_model.dart';
import 'package:nebula_flutter/features/contact/ui/contact_select_list.dart';

/// 抽屉内跳转子页面：直接在根导航器 push 目标页，**不关闭**抽屉自身的
/// [LocalHistoryEntry]。目标页全屏覆盖在抽屉之上，从目标页返回后抽屉
/// 仍保持原样（展开），符合「抽屉内进入子页 → 返回回到抽屉」的预期。
void _navigate(BuildContext context, String path, {Object? extra}) {
  GoRouter.of(context).push(path, extra: extra);
}

/// 联系人抽屉面板内容（不含 [Drawer] 包裹，宽度/背景由 `DrawerTheme` 控制）。
///
/// 从左侧滑出，展示好友分组列表、好友申请入口、添加按钮。
/// 数据复用 [contactListPageViewModelProvider]。
class ContactsDrawerPanel extends ConsumerWidget {
  const ContactsDrawerPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactListPageViewModelProvider);
    final vm = ref.read(contactListPageViewModelProvider.notifier);

    return SafeArea(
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
                _navigate(context, RoutePaths.contactsRequests);
              },
            )
          else
            const _RequestEntryShimmer(),
          // ── 我的群组入口（plan 后续：Drawer 内 ListTile 也换 NebulaListTile）──
          const _GroupEntry(),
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
                    : ContactSelectList(
                        groupedFriends: groupedFriends,
                        onTap: (friend) => _navigate(
                          context,
                          RoutePaths.friendProfile.replaceFirst(
                            ':uid',
                            friend.uid.toString(),
                          ),
                          extra: friend.display,
                        ),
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
                onPressed: () => _navigate(context, RoutePaths.contactsAdd),
                icon: const Icon(Icons.person_add, size: 18),
                label: const Text('添加好友'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 联系人抽屉页：以 [Drawer] 承载 [ContactsDrawerPanel]。
///
/// **plan 后续修复（drawer 底色一致性）**：删除了硬编码的
/// `backgroundColor` 和 `shape`——这两参数优先级高于 `DrawerThemeData`，
/// 删后让 `app_theme.dart:DrawerThemeData`（`seedDeep @ 95% alpha` +
/// 28dp 右侧圆角）生效，drawer 与弹窗/底部 sheet 视觉同源。
///
/// 由 [Scaffold.drawer] 管理滑入/滑出、半透明遮罩与系统返回键关闭
/// （含 Android 预测返回）；抽屉打开时上一页（如会话列表）始终保留在背后，
/// 透过遮罩可见部分元素，符合 Material 抽屉的预期行为。
class ContactsDrawerPage extends StatelessWidget {
  const ContactsDrawerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Drawer(
      // 不传 backgroundColor / shape ——让 app_theme.dart:DrawerThemeData 生效
      // （dark mode: seedDeep @ 95% alpha + 28dp 右侧圆角 + aurora glow）。
      child: ContactsDrawerPanel(),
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
            child: Text(
              '联系人',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          RefreshButton(onRefresh: onRefresh, size: 20),
        ],
      ),
    );
  }
}

/// 我的群组入口（plan 后续：NebulaListTile 化）。
///
/// 群组入口：暗色极光下 onDeep 派生底 + aurora 极光微光（与好友申请入口呼应）。
class _GroupEntry extends StatelessWidget {
  const _GroupEntry();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // 暗色极光下用 auroraColors（onDeep 底 + aurora 光晕/图标）；
    // light 保持 tertiary 品牌色。auroraColors 强解仅在 isDark 守卫后，
    // 与记忆 89072722 铁律一致（AppTheme 始终注册 AuroraColors 扩展）。
    final auroraColors = theme.extension<AuroraColors>();
    final useAurora = isDark && auroraColors != null;
    return NebulaListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: useAurora
              ? auroraColors.onDeep.withValues(alpha: 0.12)
              : scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          // 群组入口：暗色极光下用 aurora 微光；light 保持 tertiary 品牌色。
          boxShadow: useAurora
              ? context.elevationTokens.glow(
                  auroraColors.aurora,
                  opacity: 0.28,
                  blur: 12,
                )
              : context.elevationTokens.glow(
                  scheme.tertiary,
                  opacity: 0.28,
                  blur: 12,
                ),
        ),
        child: Icon(
          Icons.group_outlined,
          size: AppIconSize.sm,
          color: useAurora ? auroraColors.aurora : scheme.tertiary,
        ),
      ),
      title: const Text('我的群组', style: TextStyle(fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right, size: AppIconSize.sm),
      onTap: () => _navigate(context, RoutePaths.groupList),
    );
  }
}

/// 好友申请入口（plan 后续：NebulaListTile 化）。
///
/// 好友申请入口：暗色极光下 onDeep@0.16 派生底 + aurora 光晕/图标，
/// 未读时更突出（呼应会话未读胶囊）。
class _RequestEntry extends StatelessWidget {
  final bool hasUnread;
  final VoidCallback onTap;

  const _RequestEntry({required this.hasUnread, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // 暗色极光下用 auroraColors（onDeep@0.16 底 + aurora 光晕/图标）；
    // light 保持 primary 品牌色。
    final auroraColors = theme.extension<AuroraColors>();
    final useAurora = isDark && auroraColors != null;
    return NebulaListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: useAurora
              ? auroraColors.onDeep.withValues(alpha: 0.16)
              : scheme.primaryContainer,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          // 好友申请入口：暗色极光下用 aurora 微光；light 保持 primary 品牌色。
          boxShadow: useAurora
              ? context.elevationTokens.glow(
                  auroraColors.aurora,
                  opacity: 0.3,
                  blur: 12,
                )
              : context.elevationTokens.glow(scheme.primary, opacity: 0.3, blur: 12),
        ),
        child: Icon(
          Icons.person_add_outlined,
          size: AppIconSize.sm,
          color: useAurora ? auroraColors.aurora : scheme.primary,
        ),
      ),
      title: Row(
        children: [
          const Text('好友申请', style: TextStyle(fontWeight: FontWeight.w500)),
          if (hasUnread) ...[
            const SizedBox(width: 6),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: scheme.error,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
      trailing: const Icon(Icons.chevron_right, size: AppIconSize.sm),
      onTap: onTap,
    );
  }
}

/// 好友申请入口骨架（plan 后续：NebulaListTile 化）。
class _RequestEntryShimmer extends StatelessWidget {
  const _RequestEntryShimmer();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    return NebulaListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
      ),
      title: Container(width: 80, height: 12, color: c),
      trailing: Icon(
        Icons.chevron_right,
        size: AppIconSize.sm,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 好友列表骨架（plan 后续：NebulaListTile 化）。
class _DrawerFriendShimmer extends StatelessWidget {
  const _DrawerFriendShimmer();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    return NebulaListTile(
      leading: NebulaAvatar(radius: 18, glowOpacity: 0, backgroundColor: c),
      title: Container(width: 100, height: 12, color: c),
    );
  }
}
