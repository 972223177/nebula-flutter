import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/constants/route_paths.dart';
import '../core/services/auth/auth_listenable.dart';
import '../core/theme/app_input_variant.dart';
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
import 'route_transitions.dart';

/// 为 auth 页面包装 Theme（authDark input 变体）+ 默认 FadeTransition 过渡。
///
/// 不引入 ShellRoute/StatefulShellRoute（避免嵌套 Navigator 预测返回问题）。
/// 此 helper 仅用于 login/register 两个 auth 路由。
CustomTransitionPage<void> _authPage(Widget child) {
  return CustomTransitionPage<void>(
    key: ValueKey(child.runtimeType),
    child: _AuthThemePage(child: child),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: animation,
        child: child,
      );
    },
  );
}

/// 在路由层注入 authDark inputDecorationTheme。
///
/// 读取 [AppInputVariant.forBrightness] 决定暗色下注入 authDark 变体
/// （filled:false + 下划线 + focus primary 2dp），light 下返回 null → 不注入。
/// 移除页内 `Theme(data:..., child:)` 双重包装。
class _AuthThemePage extends ConsumerWidget {
  const _AuthThemePage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final variant = AppInputVariant.forBrightness(theme);
    if (variant == null) return child;
    return Theme(
      data: theme.copyWith(inputDecorationTheme: variant),
      child: child,
    );
  }
}

/// GoRouter 配置（路由单一事实源）。
///
/// # 启动流程
/// AppInit.run()
///   └─ Future.microtask: authNotifier.checkAuth()
///        → state 变化 → AuthListenable 通知 GoRouter
///          → redirect 重新评估 → 自动跳转到目标页
/// SplashPage 是纯 StatelessWidget（仅 loading UI，无业务逻辑）。
/// GoRouter 通过 refreshListenable: authListenableProvider 监听 auth 状态，
/// 状态变更时自动重新执行 redirect 完成跳转。
/// 禁止在页面 initState/build 中手动导航或修改 provider。
///
/// # 路由表
/// | 路径 | 页面 | 守卫 |
/// |------|------|------|
/// | /splash | SplashPage（无 Token 直接跳登录） | 无 |
/// | /auth/login | LoginPage | 已登录→/conversations |
/// | /auth/register | RegisterPage | 已登录→/conversations |
/// | /conversations | HomePage (StatefulShellRoute) | 未登录→/auth/login |
/// | /conversations/:conversationId | ChatPage（顶层全屏） | 未登录→/auth/login |
/// | 其余顶层全屏路由 | Settings / 群组 / 联系人 / AI 助手 / 法律文档 等 | 见各 GoRoute |
///
/// # AuthGuard 逻辑
/// /splash 不拦截 → unknown 不拦截 → unauthenticated 重定向 → authenticated 在 auth 页重定向。
///
/// Tab: 消息 | 我的。联系人抽屉由 [Scaffold.drawer]（[ContactsDrawerPage]）
/// 承载，不在路由表中。ChatPage / SettingsPage 是顶层全屏路由，遮盖底部导航。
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
        pageBuilder: (context, state) => _authPage(const LoginPage()),
      ),
      GoRoute(
        path: RoutePaths.register,
        name: 'register',
        pageBuilder: (context, state) => _authPage(const RegisterPage()),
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
        // Chat 进入采用 SharedAxis（X 轴水平侧滑）强调「对话空间」的横向延展感，
        // 与 pageTransitionsTheme 的全局 FadeThrough 形成可见的层次：
        // 页面级水平侧滑 + 气泡级 [Entrance] 垂直 slideY(0,1)→0，方向正交，
        // 避免动画互相掩盖（z 轴缩放会让气泡级入场被「吃掉」）。
        // FadeThrough 是淡入 + 微缩放，单层节奏不足以拉开气泡级入场动画的存在感。
        pageBuilder: (context, state) => AppRouteTransitions.sharedAxisChat(
          key: state.pageKey,
          child: ChatPage(
            conversationId: state.pathParameters['conversationId']!,
          ),
        ),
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
