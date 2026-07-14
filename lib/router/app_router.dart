import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/constants/route_paths.dart';
import '../core/services/auth/auth_listenable.dart';
import '../core/widgets/top_notification.dart';
import '../features/auth/ui/login_page.dart';
import '../features/auth/ui/register_page.dart';
import '../features/chat/ui/chat_page.dart';
import '../features/contact/ui/add_friend_page.dart';
import '../features/contact/ui/friend_profile_page.dart';
import '../features/contact/ui/friend_request_page.dart';
import '../features/conversation/ui/conversation_list_page.dart';
import '../features/group/ui/create_group_page.dart';
import '../features/group/ui/group_info_page.dart';
import '../features/group/ui/group_list_page.dart';
import '../features/legal/ui/legal_document_page.dart';
import '../features/ai_assistant/ui/ai_assistant_page.dart';
import '../features/ai_assistant/ui/character_create_page.dart';
import '../features/model_management/ui/model_setup_page.dart';
import '../features/home/ui/home_page.dart';
import '../features/profile/ui/profile_page.dart';
import '../features/settings/ui/ip_config_page.dart';
import '../features/settings/ui/log_viewer_page.dart';
import '../features/settings/ui/settings_page.dart';
import 'auth_guard.dart';
import 'route_observer.dart';

/// GoRouter 配置。
///
/// Tab: 消息 | 我的。联系人通过左侧 Drawer 访问。
/// ChatPage / SettingsPage 是顶层全屏路由，遮盖底部导航。
final goRouterProvider = Provider<GoRouter>((ref) {
  final authListenable = ref.watch(authListenableProvider);
  return GoRouter(
    navigatorKey: ref.watch(globalNavigatorKeyProvider),
    initialLocation: RoutePaths.conversations,
    refreshListenable: authListenable,
    redirect: (context, state) => AuthGuard.redirect(ref, state),
    observers: <NavigatorObserver>[ref.watch(routeObserverProvider)],
    routes: [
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
      // Shell: 底部 Tab
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            HomePage(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.conversations,
                builder: (context, state) => const ConversationListPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.profile,
                builder: (context, state) => const ProfilePage(),
              ),
            ],
          ),
        ],
      ),
      // ── 顶层全屏路由（遮盖底部 Tab） ──
      GoRoute(
        path: '/conversations/:conversationId',
        builder: (context, state) =>
            ChatPage(conversationId: state.pathParameters['conversationId']!),
      ),
      GoRoute(
        path: RoutePaths.profileSettings,
        name: 'profileSettings',
        builder: (context, state) => const SettingsPage(),
      ),
      // ── IP 配置（开发者工具，无 AuthGuard） ──
      GoRoute(
        path: RoutePaths.ipConfig,
        name: 'ipConfig',
        builder: (context, state) => const IPConfigPage(),
      ),
      // ── 日志查看（开发者工具，无 AuthGuard） ──
      GoRoute(
        path: RoutePaths.logViewer,
        name: 'logViewer',
        builder: (context, state) => const LogViewerPage(),
      ),
      // ── 联系人子页面 ──
      GoRoute(
        path: RoutePaths.contactsRequests,
        name: 'contactsRequests',
        builder: (context, state) => const FriendRequestPage(),
      ),
      GoRoute(
        path: RoutePaths.contactsAdd,
        name: 'contactsAdd',
        builder: (context, state) => const AddFriendPage(),
      ),
      GoRoute(
        path: RoutePaths.friendProfile,
        name: 'friendProfile',
        builder: (context, state) => FriendProfilePage(
          uid: int.parse(state.pathParameters['uid']!),
          display: state.extra as String?,
        ),
      ),
      // ── 群组 ──
      GoRoute(
        path: RoutePaths.groupList,
        name: 'groupList',
        builder: (context, state) => const GroupListPage(),
      ),
      GoRoute(
        path: RoutePaths.createGroup,
        name: 'createGroup',
        builder: (context, state) => const CreateGroupPage(),
      ),
      GoRoute(
        path: RoutePaths.groupInfo,
        name: 'groupInfo',
        builder: (context, state) =>
            GroupInfoPage(groupId: state.pathParameters['groupId']!),
      ),
      // ── 模型设置（平台不支持说明页，路径 B 页面内拦截） ──
      GoRoute(
        path: RoutePaths.modelSetup,
        name: 'modelSetup',
        builder: (context, state) => const ModelSetupPage(),
      ),
      // ── AI 助手 ──
      GoRoute(
        path: RoutePaths.aiAssistant,
        builder: (_, _) => const AiAssistantPage(),
      ),
      GoRoute(
        path: RoutePaths.characterCreate,
        builder: (_, _) => const CharacterCreatePage(),
      ),
      // ── 法律文档（未登录可访问，见 AuthGuard 白名单） ──
      GoRoute(
        path: RoutePaths.userAgreement,
        name: 'userAgreement',
        builder: (context, state) => const LegalDocumentPage(
          title: '用户协议',
          sections: kUserAgreementSections,
        ),
      ),
      GoRoute(
        path: RoutePaths.privacyPolicy,
        name: 'privacyPolicy',
        builder: (context, state) => const LegalDocumentPage(
          title: '隐私政策',
          sections: kPrivacyPolicySections,
        ),
      ),
    ],
  );
});
