import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/features/auth/ui/login_page.dart';
import 'package:nebula_flutter/features/auth/ui/register_page.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';
import 'package:nebula_flutter/features/contact/ui/add_friend_page.dart';
import 'package:nebula_flutter/features/contact/ui/friend_request_page.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';
import 'package:nebula_flutter/features/splash/ui/splash_page.dart';

/// 构建测试用 GoRouter — 2 tab + 顶层联系人路由。
GoRouter buildTestRouter() {
  return GoRouter(
    initialLocation: RoutePaths.splash,
    routes: [
      GoRoute(
        path: RoutePaths.splash,
        name: 'splash',
        builder: (_, _) => const SplashPage(),
      ),
      GoRoute(
        path: RoutePaths.login,
        name: 'login',
        builder: (_, _) => const LoginPage(),
      ),
      GoRoute(
        path: RoutePaths.register,
        name: 'register',
        builder: (_, _) => const RegisterPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            _TestHomePage(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.conversations,
                builder: (_, _) => const ConversationListPage(),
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
                path: RoutePaths.profile,
                name: 'profile',
                builder: (_, _) => const Scaffold(
                    body: Center(child: Text('我的'))),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.contactsRequests,
        name: 'contactsRequests',
        builder: (_, _) => const FriendRequestPage(),
      ),
      GoRoute(
        path: RoutePaths.contactsAdd,
        name: 'contactsAdd',
        builder: (_, _) => const AddFriendPage(),
      ),
    ],
  );
}

class _TestHomePage extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  const _TestHomePage({required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(index),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline), label: '消息'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: '我的'),
        ],
      ),
    );
  }
}

void main() {
  group('RouteIntegration - 路由页面映射', () {
    test('RoutePaths 常量', () {
      expect(RoutePaths.splash, equals('/splash'));
      expect(RoutePaths.login, equals('/auth/login'));
      expect(RoutePaths.register, equals('/auth/register'));
      expect(RoutePaths.conversations, equals('/conversations'));
      expect(RoutePaths.contacts, equals('/contacts'));
      expect(RoutePaths.profile, equals('/profile'));
      expect(RoutePaths.contactsRequests, equals('/contacts/requests'));
      expect(RoutePaths.contactsAdd, equals('/contacts/add'));
      expect(RoutePaths.createGroup, equals('/group/create'));
      expect(RoutePaths.groupInfo, equals('/group/:groupId'));
    });

    test('路由表包含 splash → SplashPage', () {
      final router = buildTestRouter();
      final route = router.configuration.routes
          .cast<GoRoute>()
          .firstWhere((r) => r.path == RoutePaths.splash);
      expect(route.name, equals('splash'));
    });

    test('StatefulShellRoute 包含 2 个 branch', () {
      final router = buildTestRouter();
      final shellRoute = router.configuration.routes
          .firstWhere((r) => r is StatefulShellRoute) as StatefulShellRoute;
      expect(shellRoute.branches.length, equals(2));
    });
  });

  group('RouteIntegration - 路径参数', () {
    test('conversations 子路由提取 :conversationId 参数', () {
      final router = buildTestRouter();
      final shellRoute = router.configuration.routes
          .firstWhere((r) => r is StatefulShellRoute) as StatefulShellRoute;
      final convBranch = shellRoute.branches[0];
      final convRoute = convBranch.routes.first as GoRoute;
      expect(convRoute.routes.length, equals(1));
      final chatRoute = convRoute.routes.first as GoRoute;
      expect(chatRoute.path, equals(':conversationId'));
    });
  });

  group('RouteIntegration - 导航跳转', () {
    testWidgets('通过 StatefulShellRoute 切换 Tab', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) =>
                _TestHomePage(navigationShell: shell),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/conversations',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('Tab 1: 消息')),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/profile',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('Tab 2: 我的')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      expect(find.text('Tab 1: 消息'), findsOneWidget);

      router.go('/profile');
      await tester.pumpAndSettle();
      expect(find.text('Tab 2: 我的'), findsOneWidget);
    });

    testWidgets('导航到 ChatPage 携带 conversationId 参数', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('会话列表'))),
            routes: [
              GoRoute(
                path: ':conversationId',
                builder: (context, state) {
                  final convId =
                      state.pathParameters['conversationId']!;
                  return Scaffold(
                      body: Center(child: Text('聊天: $convId')));
                },
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.go('/conversations/123');
      await tester.pumpAndSettle();
      expect(find.text('聊天: 123'), findsOneWidget);
    });

    testWidgets('导航到联系人子路由 /contacts/requests', (tester) async {
      final router = GoRouter(
        initialLocation: '/contacts/requests',
        routes: [
          GoRoute(
            path: '/contacts',
            redirect: (_, _) => '/contacts/requests',
          ),
          GoRoute(
            path: '/contacts/requests',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('好友申请页'))),
          ),
          GoRoute(
            path: '/contacts/add',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('添加好友页'))),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.text('好友申请页'), findsOneWidget);
    });
  });

  group('RouteIntegration - 重定向与边界情况', () {
    testWidgets('快速连续路由切换不崩溃', (tester) async {
      final router = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('Splash'))),
          ),
          GoRoute(
            path: '/auth/login',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('Login'))),
          ),
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
                body: Center(child: Text('Conversations'))),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.go('/auth/login');
      router.go('/conversations');
      router.go('/auth/login');
      router.go('/splash');
      await tester.pumpAndSettle();
      expect(find.text('Splash'), findsOneWidget);
    });
  });
}
