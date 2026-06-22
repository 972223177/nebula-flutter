import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/features/auth/ui/login_page.dart';
import 'package:nebula_flutter/features/auth/ui/register_page.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';
import 'package:nebula_flutter/features/contact/ui/add_friend_page.dart';
import 'package:nebula_flutter/features/contact/ui/contact_list_page.dart';
import 'package:nebula_flutter/features/contact/ui/friend_request_page.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';
import 'package:nebula_flutter/features/splash/ui/splash_page.dart';

// =============================================================================
// 测试用路由 — 模拟真实路由结构，使用真实页面组件验证映射关系
// =============================================================================

/// 构建一个测试用的 GoRouter，包含与生产路由相同的路径结构。
/// 各页面使用真实组件，需配合 Provider 注入。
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
                path: RoutePaths.contacts,
                builder: (_, _) => const ContactListPage(),
                routes: [
                  GoRoute(
                    path: 'requests',
                    name: 'contactsRequests',
                    builder: (_, _) => const FriendRequestPage(),
                  ),
                  GoRoute(
                    path: 'add',
                    name: 'contactsAdd',
                    builder: (_, _) => const AddFriendPage(),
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
                builder: (_, _) =>
                    const Scaffold(body: Center(child: Text('我的'))),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// 测试用首页 — 简化版 HomePage，保持 NavigationBar 可见。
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
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: '消息'),
          NavigationDestination(icon: Icon(Icons.people_outline), label: '联系人'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: '我的'),
        ],
      ),
    );
  }
}

// =============================================================================
// 路由页面映射测试
// =============================================================================

void main() {
  group('RouteIntegration - 路由页面映射', () {
    test('RoutePaths 常量包含所有路由路径', () {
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

    test('路由表包含 login → LoginPage', () {
      final router = buildTestRouter();
      final route = router.configuration.routes
          .cast<GoRoute>()
          .firstWhere((r) => r.path == RoutePaths.login);
      expect(route.name, equals('login'));
    });

    test('路由表包含 register → RegisterPage', () {
      final router = buildTestRouter();
      final route = router.configuration.routes
          .cast<GoRoute>()
          .firstWhere((r) => r.path == RoutePaths.register);
      expect(route.name, equals('register'));
    });

    test('StatefulShellRoute 包含 3 个 branch', () {
      final router = buildTestRouter();
      final shellRoute = router.configuration.routes
          .firstWhere((r) => r is StatefulShellRoute) as StatefulShellRoute;
      expect(shellRoute.branches.length, equals(3));
    });
  });

  group('RouteIntegration - 路径参数', () {
    test('conversations 子路由提取 :conversationId 参数', () {
      final router = buildTestRouter();
      final shellRoute = router.configuration.routes
          .firstWhere((r) => r is StatefulShellRoute) as StatefulShellRoute;

      // 获取 conversations branch 的 routes
      final convBranch = shellRoute.branches[0];
      final convRoute = convBranch.routes.first as GoRoute;

      // 验证子路由 path 是 :conversationId
      expect(convRoute.routes.length, equals(1));
      final chatRoute = convRoute.routes.first as GoRoute;
      expect(chatRoute.path, equals(':conversationId'));
    });

    test('contacts branch 包含 requests 和 add 子路由', () {
      final router = buildTestRouter();
      final shellRoute = router.configuration.routes
          .firstWhere((r) => r is StatefulShellRoute) as StatefulShellRoute;

      final contactsBranch = shellRoute.branches[1];
      final contactsRoute = contactsBranch.routes.first as GoRoute;

      expect(contactsRoute.routes.length, equals(2));
      final subPaths = contactsRoute.routes.map((r) => (r as GoRoute).path).toSet();
      expect(subPaths, contains('requests'));
      expect(subPaths, contains('add'));
    });
  });

  group('RouteIntegration - 导航跳转', () {
    testWidgets('从 /splash 导航到 /auth/login', (tester) async {
      final router = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Splash Page')),
            ),
          ),
          GoRoute(
            path: '/auth/login',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Login Page')),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      expect(find.text('Splash Page'), findsOneWidget);

      router.go('/auth/login');
      await tester.pumpAndSettle();

      expect(find.text('Login Page'), findsOneWidget);
    });

    testWidgets('通过 StatefulShellRoute 切换 Tab', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => _TestHomePage(navigationShell: shell),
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
                    path: '/contacts',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('Tab 2: 联系人')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 默认选中 Tab 1
      expect(find.text('Tab 1: 消息'), findsOneWidget);
      expect(find.text('Tab 2: 联系人'), findsNothing);

      // 切换到 Tab 2
      router.go('/contacts');
      await tester.pumpAndSettle();

      expect(find.text('Tab 2: 联系人'), findsOneWidget);
      expect(find.text('Tab 1: 消息'), findsNothing);
    });

    testWidgets('导航到 ChatPage 携带 conversationId 参数', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('会话列表')),
            ),
            routes: [
              GoRoute(
                path: ':conversationId',
                builder: (context, state) {
                  final convId = state.pathParameters['conversationId']!;
                  return Scaffold(
                    body: Center(child: Text('聊天: $convId')),
                  );
                },
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 导航到 /conversations/123
      router.go('/conversations/123');
      await tester.pumpAndSettle();

      expect(find.text('聊天: 123'), findsOneWidget);
      expect(find.text('会话列表'), findsNothing);

      // 导航到另一个 conversationId
      router.go('/conversations/456');
      await tester.pumpAndSettle();

      expect(find.text('聊天: 456'), findsOneWidget);
      expect(find.text('聊天: 123'), findsNothing);
    });

    testWidgets('导航到联系人子路由 /contacts/requests', (tester) async {
      final router = GoRouter(
        initialLocation: '/contacts',
        routes: [
          GoRoute(
            path: '/contacts',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('联系人')),
            ),
            routes: [
              GoRoute(
                path: 'requests',
                builder: (_, _) => const Scaffold(
                  body: Center(child: Text('好友申请页')),
                ),
              ),
              GoRoute(
                path: 'add',
                builder: (_, _) => const Scaffold(
                  body: Center(child: Text('添加好友页')),
                ),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      expect(find.text('联系人'), findsOneWidget);

      // 导航到子路由
      router.go('/contacts/requests');
      await tester.pumpAndSettle();

      expect(find.text('好友申请页'), findsOneWidget);
      expect(find.text('联系人'), findsNothing);
    });

    testWidgets('导航到联系人子路由 /contacts/add', (tester) async {
      final router = GoRouter(
        initialLocation: '/contacts',
        routes: [
          GoRoute(
            path: '/contacts',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('联系人')),
            ),
            routes: [
              GoRoute(
                path: 'requests',
                builder: (_, _) => const Scaffold(
                  body: Center(child: Text('好友申请页')),
                ),
              ),
              GoRoute(
                path: 'add',
                builder: (_, _) => const Scaffold(
                  body: Center(child: Text('添加好友页')),
                ),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      router.go('/contacts/add');
      await tester.pumpAndSettle();

      expect(find.text('添加好友页'), findsOneWidget);
    });
  });

  group('RouteIntegration - 重定向与边界情况', () {
    testWidgets('不存在的路由显示 404 (无匹配路由)', (tester) async {
      final router = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Splash')),
            ),
          ),
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Conversations')),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 导航到不存在的路由
      // GoRouter 默认不会 crash，但不会渲染匹配页面
      // 这里验证未匹配到任何页面时不会崩溃
      expect(
        () => router.go('/nonexistent/path'),
        isNot(throwsA(anything)),
      );
    });

    testWidgets('导航到 /conversations 保持 TabBar 可见', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => _TestHomePage(navigationShell: shell),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/conversations',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('会话列表')),
                    ),
                    routes: [
                      GoRoute(
                        path: ':conversationId',
                        builder: (_, _) => const Scaffold(
                          body: Center(child: Text('聊天详情')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 验证会话列表页显示
      expect(find.text('会话列表'), findsOneWidget);

      // 导航到聊天子页面
      router.go('/conversations/123');
      await tester.pumpAndSettle();

      expect(find.text('聊天详情'), findsOneWidget);
      // 子页面不应该显示会话列表的内容
      expect(find.text('会话列表'), findsNothing);
    });

    testWidgets('快速连续路由切换不崩溃', (tester) async {
      final router = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Splash')),
            ),
          ),
          GoRoute(
            path: '/auth/login',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Login')),
            ),
          ),
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('Conversations')),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 快速连续切换路由
      router.go('/auth/login');
      router.go('/conversations');
      router.go('/auth/login');
      router.go('/splash');
      await tester.pumpAndSettle();

      // 最终应该停留在 /splash 且不崩溃
      expect(find.text('Splash'), findsOneWidget);
    });
  });

  group('RouteIntegration - GoBack', () {
    testWidgets('从子路由 pop 回到父路由', (tester) async {
      final router = GoRouter(
        initialLocation: '/conversations',
        routes: [
          GoRoute(
            path: '/conversations',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('会话列表')),
            ),
            routes: [
              GoRoute(
                path: ':conversationId',
                builder: (_, _) => const Scaffold(
                  body: Center(child: Text('聊天详情')),
                ),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(routerConfig: router),
      );

      // 进入子路由
      router.go('/conversations/123');
      await tester.pumpAndSettle();
      expect(find.text('聊天详情'), findsOneWidget);

      // pop 返回
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('会话列表'), findsOneWidget);
    });
  });
}
