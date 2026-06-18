import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/ui/login_page.dart';
import '../features/auth/ui/register_page.dart';
import '../features/chat/ui/chat_page.dart';
import '../features/group/ui/create_group_page.dart';
import '../features/group/ui/group_info_page.dart';
import '../features/home/ui/home_page.dart';
import '../features/settings/ui/settings_page.dart';
import '../features/splash/ui/splash_page.dart';
import 'auth_guard.dart';

/// GoRouter 配置。
final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) => AuthGuard.redirect(ref, state),
    routes: [
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: '/auth/login',
        name: 'login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/auth/register',
        name: 'register',
        builder: (context, state) => const RegisterPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            HomePage(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/conversations',
                builder: (context, state) =>
                    const PlaceholderPage(title: '会话列表'),
                routes: [
                  GoRoute(
                    path: ':conversationId',
                    builder: (context, state) => ChatPage(
                      conversationId:
                          state.pathParameters['conversationId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/contacts',
                builder: (context, state) =>
                    const PlaceholderPage(title: '联系人'),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) =>
                    const PlaceholderPage(title: '个人中心'),
                routes: [
                  GoRoute(
                    path: 'settings',
                    builder: (context, state) => const SettingsPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/group/create',
        name: 'createGroup',
        builder: (context, state) => const CreateGroupPage(),
      ),
      GoRoute(
        path: '/group/:groupId',
        name: 'groupInfo',
        builder: (context, state) => GroupInfoPage(
          groupId: state.pathParameters['groupId']!,
        ),
      ),
    ],
  );
});

/// 占位页面组件，用于路由骨架中尚未实现的页面。
class PlaceholderPage extends StatelessWidget {
  final String title;

  const PlaceholderPage({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(child: Text(title)),
    );
  }
}
