import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../auth/providers/auth_provider.dart';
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
      body: switch (state) {
        ProfileLoading() => ShimmerList(
            itemCount: 3,
            builder: (_) => const SizedBox(height: 56),
          ),
        ProfileError(:final message) => Center(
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
            children: [
              const SizedBox(height: 32),
              // ── 用户信息卡片 ──
              CircleAvatar(
                radius: 40,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  info != null ? info.display[0].toUpperCase() : '?',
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
    );
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出当前账号吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(authNotifierProvider.notifier).logout();
              if (context.mounted) context.go(RoutePaths.splash);
            },
            child: Text(
              '退出',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
