import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/utils/string_utils.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/features/profile/providers/profile_notifier.dart';

/// "我的" Tab 页面——个人中心。
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(profileNotifierProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return NebulaScaffold(
      // 个人中心无 AppBar，需自行 SafeArea 避免状态栏/刘海遮挡顶部内容。
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: switch (state) {
            ProfileLoading() => ShimmerList(
              key: const ValueKey('loading'),
              itemCount: 3,
              builder: (_) => const Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: _ProfileShimmerTile(),
              ),
            ),
            ProfileError(:final message) => Center(
              key: const ValueKey('error'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 48, color: scheme.error),
                  const SizedBox(height: 16),
                  Text(message),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(profileNotifierProvider),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
            ProfileLoaded(:final info) => _ProfileContent(
              key: const ValueKey('loaded'),
              theme: theme,
              info: info,
              onLogout: () => _confirmLogout(context, ref),
            ),
          },
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    await NebulaDialog.confirmAsync(
      context,
      title: '退出登录',
      message: '确定要退出当前账号吗？',
      confirmStyle: NebulaDialogStyle.destructive,
      confirmText: '退出',
      loadingMessage: '正在退出...',
      onConfirm: () async {
        await ref.read(authNotifierProvider.notifier).logout();
        // logout() → revoke() → authFailed() → AuthUnauthenticated
        // → refreshListenable 通知 GoRouter → redirect 自动跳转 /auth/login
        return true;
      },
    );
  }
}

/// Profile 已加载内容。
class _ProfileContent extends StatelessWidget {
  final ThemeData theme;
  final UserInfoModel? info;
  final VoidCallback onLogout;

  const _ProfileContent({
    super.key,
    required this.theme,
    required this.info,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    // 头像全栈级派生：暗色下走 onDeep@0.16 + onDeep（leading 容器同源），
    // light 保持 M3 规范 primaryContainer / onPrimaryContainer。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final avatarBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.primaryContainer;
    final avatarFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onPrimaryContainer;
    final display = info?.display ?? '未登录';

    return ListView(
      children: [
        const SizedBox(height: 40),
        // ── 用户信息卡片 ──
        Center(
          child: Column(
            children: [
              NebulaAvatar(
                radius: 44,
                glowOpacity: 0.35,
                glowBlur: 22,
                initials: _avatarLetter(info),
                backgroundColor: avatarBg,
                textStyle: theme.textTheme.headlineMedium?.copyWith(
                  color: avatarFg,
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppSpacing.gapMd,
              Text(
                display,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isNonEmpty(info?.username)) ...[
                const SizedBox(height: 4),
                Text(
                  '@${info!.username}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 32),
        // ── 设置 ──
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: NebulaListTile(
            leading: Icon(Icons.settings_outlined, color: scheme.primary),
            title: const Text('设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(RoutePaths.profileSettings),
          ),
        ),
        // ── 退出登录 ──
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: NebulaListTile(
            leading: Icon(Icons.logout, color: scheme.error),
            title: Text(
              '退出登录',
              style: theme.textTheme.bodyLarge?.copyWith(color: scheme.error),
            ),
            onTap: onLogout,
          ),
        ),
      ],
    );
  }

  static String _avatarLetter(UserInfoModel? info) {
    final display = info?.display;
    if (display == null || display.isEmpty || display == 'Unknown') return '?';
    return display[0].toUpperCase();
  }
}

/// 骨架屏占位 Tile。
class _ProfileShimmerTile extends StatelessWidget {
  const _ProfileShimmerTile();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme.surfaceContainerHighest;
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        const SizedBox(width: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 100,
              height: 14,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: 60,
              height: 10,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
