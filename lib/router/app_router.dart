import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/constants/route_paths.dart';
import '../core/services/auth/auth_listenable.dart';
import '../core/widgets/top_notification.dart';
import '../features/auth/ui/login_page.dart';
import '../features/auth/ui/register_page.dart';
import '../features/chat/ui/chat_page.dart';
import '../features/contact/ui/add_friend_page.dart';
import '../features/contact/ui/contact_list_page.dart';
import '../features/contact/ui/friend_request_page.dart';
import '../features/conversation/ui/conversation_list_page.dart';
import '../features/group/ui/create_group_page.dart';
import '../features/group/ui/group_info_page.dart';
import '../features/home/ui/home_page.dart';
import '../features/profile/ui/profile_page.dart';
import '../features/settings/ui/settings_page.dart';
import '../features/splash/ui/splash_page.dart';
import 'auth_guard.dart';

/// GoRouter 配置。
final goRouterProvider = Provider<GoRouter>((ref) {
  final authListenable = ref.watch(authListenableProvider);
  return GoRouter(
    navigatorKey: ref.watch(globalNavigatorKeyProvider),
    initialLocation: RoutePaths.splash,
    refreshListenable: authListenable,
    redirect: (context, state) => AuthGuard.redirect(ref, state),
    routes: [
      GoRoute(
        path: RoutePaths.splash,
        name: 'splash',
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: RoutePaths.login,
        name: 'login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: RoutePaths.register,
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
                path: RoutePaths.conversations,
                builder: (context, state) => const ConversationListPage(),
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
                builder: (context, state) => const ContactListPage(),
                routes: [
                  GoRoute(
                    path: 'requests',
                    name: 'contactsRequests',
                    builder: (context, state) =>
                        const FriendRequestPage(),
                  ),
                  GoRoute(
                    path: 'add',
                    name: 'contactsAdd',
                    builder: (context, state) => const AddFriendPage(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.profile,
                builder: (context, state) => const ProfilePage(),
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
        path: RoutePaths.createGroup,
        name: 'createGroup',
        builder: (context, state) => const CreateGroupPage(),
      ),
      GoRoute(
        path: RoutePaths.groupInfo,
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
