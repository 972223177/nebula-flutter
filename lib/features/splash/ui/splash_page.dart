import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/auth_status.dart';
import '../../auth/providers/auth_provider.dart';

/// 启动页面。
/// 等待基础设施初始化完成后检查登录状态并跳转。
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    // 模拟初始化过程
    await Future.delayed(const Duration(milliseconds: 1500));

    if (!mounted) return;
    // 等待 checkAuth 完成，然后根据状态主动导航
    await ref.read(authNotifierProvider.notifier).checkAuth();
    if (!mounted) return;

    final status = ref.read(authStatusProvider);
    if (status == AuthStatus.authenticated) {
      context.go('/conversations');
    } else {
      context.go('/auth/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 80,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 24),
            Text(
              'Nebula Chat',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 32),
            const CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
