import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/models/user_info_model.dart';
import '../providers/profile_notifier.dart';

/// "我的" Tab 页面——个人中心。
///
/// 展示当前用户头像/昵称，提供设置入口和退出登录。
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(profileNotifierProvider);
    final theme = Theme.of(context);

    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: switch (state) {
          ProfileLoading() => ShimmerList(
              key: const ValueKey('loading'),
              itemCount: 3,
              builder: (_) => const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: _ProfileShimmerTile(),
              ),
            ),
          ProfileError(:final message) => Center(
              key: const ValueKey('error'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () =>
                        ref.invalidate(profileNotifierProvider),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
        ProfileLoaded(:final info) => ListView(
            key: const ValueKey('loaded'),
            children: [
              const SizedBox(height: 32),
              // ── 用户信息卡片 ──
              CircleAvatar(
                radius: 40,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  _avatarLetter(info),
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  info?.display ?? '未登录',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (info?.username != null)
                Center(
                  child: Text(
                    '@${info!.username}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 32),
              const Divider(),
              // ── 设置入口 ──
              ListTile(
                leading: const Icon(Icons.settings),
                title: const Text('设置'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(RoutePaths.profileSettings),
              ),
              const Divider(),
              // ── 退出登录 ──
              ListTile(
                leading: Icon(Icons.logout, color: theme.colorScheme.error),
                title: Text(
                  '退出登录',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () => _confirmLogout(context, ref),
              ),
            ],
          ),
      },
      ),
    );
  }

  /// 从头像文本（display name 或 username 首字母）提取一个字符作为 CircleAvatar 显示。
  static String _avatarLetter(UserInfoModel? info) {
    final display = info?.display;
    if (display == null || display.isEmpty) return '?';
    return display[0].toUpperCase();
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出当前账号吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              '退出',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(authNotifierProvider.notifier).logout();
    if (context.mounted) context.go(RoutePaths.splash);
  }
}

/// 骨架屏占位 Tile，配合 [ShimmerList] 使用。
class _ProfileShimmerTile extends StatelessWidget {
  const _ProfileShimmerTile();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 80,
              height: 12,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: 120,
              height: 10,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
