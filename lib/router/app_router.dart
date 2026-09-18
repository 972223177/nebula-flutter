import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/auth/auth_listenable.dart';
import 'package:nebula_flutter/core/theme/app_input_variant.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/auth/ui/login_page.dart';
import 'package:nebula_flutter/features/auth/ui/register_page.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';
import 'package:nebula_flutter/features/contact/ui/add_friend_page.dart';
import 'package:nebula_flutter/features/contact/ui/friend_profile_page.dart';
import 'package:nebula_flutter/features/contact/ui/friend_request_page.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';
import 'package:nebula_flutter/features/group/ui/create_group_page.dart';
import 'package:nebula_flutter/features/group/ui/group_info_page.dart';
import 'package:nebula_flutter/features/group/ui/group_list_page.dart';
import 'package:nebula_flutter/features/legal/ui/legal_document_page.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/ai_assistant_page.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/character_create_page.dart';
import 'package:nebula_flutter/features/model_management/ui/model_setup_page.dart';
import 'package:nebula_flutter/features/home/ui/home_page.dart';
import 'package:nebula_flutter/features/profile/ui/profile_page.dart';
import 'package:nebula_flutter/features/settings/ui/ip_config_page.dart';
import 'package:nebula_flutter/features/settings/ui/log_viewer_page.dart';
import 'package:nebula_flutter/core/widgets/debug/connection_debug_page.dart';
import 'package:nebula_flutter/features/settings/ui/settings_page.dart';
import 'package:nebula_flutter/features/settings/ui/ai_skills_settings_page.dart';
import 'package:nebula_flutter/features/settings/ui/ai_providers_settings_page.dart';
import 'package:nebula_flutter/router/auth_guard.dart';
import 'package:nebula_flutter/router/route_observer.dart';
import 'package:nebula_flutter/router/route_transitions.dart';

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

/// 平台感知的路由页工厂：iOS/macOS 走 [CupertinoPage]（自带边缘/触控板滑动返回
/// 手势 + Cupertino 动画），其余平台走 [MaterialPage]（Android 经 pageTransitionsTheme
/// 用 PredictiveSlide + 系统预测返回；Win/Linux 用 FadeThrough）。
///
/// 背景：路由**返回手势**由路由类自身携带（[CupertinoPageRoute] 含
/// `_CupertinoBackGestureDetector`），而 `pageTransitionsTheme` 的
/// [PageTransitionsBuilder] 仅控制动画、不含手势。故 macOS 要拿到触控板返回，必须用
/// CupertinoPage 而非依赖主题动画。Android 预测返回走系统级 API（PopScope /
/// root_back_handler），与路由类无关，故保持 MaterialPage 不影响其预测返回。
///
/// [name] / [arguments] 透传 [GoRouterState.matchedLocation] / [GoRouterState.extra]，
/// 用原语参数避免依赖 [GoRouterState] 私有构造，便于单测。
Page<void> platformPage({
  required LocalKey key,
  required Widget child,
  required String name,
  Object? arguments,
}) {
  if (defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    return CupertinoPage<void>(
      key: key,
      child: child,
      name: name,
      arguments: arguments,
    );
  }
  return MaterialPage<void>(
    key: key,
    child: child,
    name: name,
    arguments: arguments,
  );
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
/// | /ai-assistant | AiAssistantPage（二级页面，底部中间入口 push） | 未登录→/auth/login |
/// | /conversations/:conversationId | ChatPage（顶层全屏） | 未登录→/auth/login |
/// | 其余顶层全屏路由 | Settings / 群组 / 联系人 / 模型设置 / 法律文档 等 | 见各 GoRoute |
/// | /ai-skills | AISkillsSettingsPage（AI Skill 信任管理） | 未登录→/auth/login |
/// | /ai-providers | AIProvidersSettingsPage（云端 AI Provider 配置） | 未登录→/auth/login |
///
/// # AuthGuard 逻辑
/// /splash 不拦截 → unknown 不拦截 → unauthenticated 重定向 → authenticated 在 auth 页重定向。
///
/// Tab: 0 消息 | 2 我的；**槽位 1 为 AI 助手入口**（`AiAssistantCenterTabButton`
/// 中心浮起圆钮，push 二级页面，非 shell 分支；长按弹角色面板）。联系人抽屉由
/// [Scaffold.drawer]（[ContactsDrawerPage]）承载，不在路由表中。AI 助手 /
/// ChatPage / SettingsPage 是顶层全屏路由，遮盖底部导航。
/// 顶层全屏路由统一经 [platformPage] 工厂：iOS/macOS 用 CupertinoPage（边缘/
/// 触控板滑动返回手势），Android/Win/Linux 用 MaterialPage（动画由
/// pageTransitionsTheme 按平台分发，Android 预测返回走系统级 API）。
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
      // Shell: 底部 Tab（0 消息 | 2 我的；槽位 1 为 AI 助手入口，非 shell 分支）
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
      // 顶层全屏路由统一走 [_platformPage]：iOS/macOS 用 CupertinoPage（自带边缘/
      // 触控板滑动返回手势 + Cupertino 动画），Android 保持 MaterialPage（主题
      // PredictiveSlide 动画 + 系统预测返回，由 PopScope/root_back_handler 接线），
      // Win/Linux 走 MaterialPage（主题 FadeThrough，桌面无标准返回手势）。
      GoRoute(
        path: '/conversations/:conversationId',
        // Chat 进入采用 SharedAxis（X 轴水平侧滑）强调「对话空间」的横向延展感，
        // 与 pageTransitionsTheme 的全局 FadeThrough 形成可见的层次：
        // 页面级水平侧滑 + 气泡级 [Entrance] 垂直 slideY(0,1)→0，方向正交，
        // 避免动画互相掩盖（z 轴缩放会让气泡级入场被「吃掉」）。
        // FadeThrough 是淡入 + 微缩放，单层节奏不足以拉开气泡级入场动画的存在感。
        // 注：CustomTransitionPage 不带返回手势，chatPage 暂不接入边缘滑动。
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
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const SettingsPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── IP 配置（开发者工具，无 AuthGuard） ──
      GoRoute(
        path: RoutePaths.ipConfig,
        name: 'ipConfig',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const IPConfigPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── 日志查看（开发者工具，无 AuthGuard） ──
      GoRoute(
        path: RoutePaths.logViewer,
        name: 'logViewer',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const LogViewerPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.connectionDebug,
        name: 'connectionDebug',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const ConnectionDebugPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── 联系人子页面 ──
      GoRoute(
        path: RoutePaths.contactsRequests,
        name: 'contactsRequests',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const FriendRequestPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.contactsAdd,
        name: 'contactsAdd',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const AddFriendPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.friendProfile,
        name: 'friendProfile',
        pageBuilder: (context, state) => platformPage(
          key: state.pageKey,
          child: FriendProfilePage(
            uid: int.parse(state.pathParameters['uid']!),
            display: state.extra as String?,
          ),
          name: state.matchedLocation,
          arguments: state.extra,
        ),
      ),
      // ── 群组 ──
      GoRoute(
        path: RoutePaths.groupList,
        name: 'groupList',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const GroupListPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.createGroup,
        name: 'createGroup',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const CreateGroupPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.groupInfo,
        name: 'groupInfo',
        pageBuilder: (context, state) => platformPage(
          key: state.pageKey,
          child: GroupInfoPage(
            groupId: state.pathParameters['groupId']!,
            fromChat:
                state.extra is Map && (state.extra as Map)['fromChat'] == true,
          ),
          name: state.matchedLocation,
          arguments: state.extra,
        ),
      ),
      // ── 模型设置（平台不支持说明页，路径 B 页面内拦截） ──
      GoRoute(
        path: RoutePaths.modelSetup,
        name: 'modelSetup',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const ModelSetupPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── AI 助手（二级页面） ──
      // 由底部导航中间入口 push（HomePage 中心圆钮）：全屏遮盖底部导航，
      // **每次进入重建页面**——AI 依赖 LLM 设置（runtime/provider/模型），
      // 二级页面形态下无需 shell 常驻即可保证进入时 widget/订阅全新；
      // 设置变更的感知仍由 provider 依赖图承担（activeLlmRuntimeProvider
      // listen 重建 AgentHub 等，见 ai_assistant_notifier）。
      GoRoute(
        path: RoutePaths.aiAssistant,
        name: 'aiAssistant',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const AiAssistantPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      GoRoute(
        path: RoutePaths.characterCreate,
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const CharacterCreatePage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── AI Skill 信任管理（APPROVAL-06，纯 UI，受已登录守卫） ──
      GoRoute(
        path: RoutePaths.aiSkills,
        name: 'aiSkills',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const AISkillsSettingsPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── AI Provider 配置（CLOUD-07，纯 UI，受已登录守卫） ──
      GoRoute(
        path: RoutePaths.aiProviders,
        name: 'aiProviders',
        pageBuilder: (context, state) =>
            platformPage(key: state.pageKey, child: const AIProvidersSettingsPage(), name: state.matchedLocation, arguments: state.extra),
      ),
      // ── 法律文档（未登录可访问，见 AuthGuard 白名单） ──
      GoRoute(
        path: RoutePaths.userAgreement,
        name: 'userAgreement',
        pageBuilder: (context, state) => platformPage(
          key: state.pageKey,
          child: const LegalDocumentPage(
            title: '用户协议',
            sections: kUserAgreementSections,
          ),
          name: state.matchedLocation,
          arguments: state.extra,
        ),
      ),
      GoRoute(
        path: RoutePaths.privacyPolicy,
        name: 'privacyPolicy',
        pageBuilder: (context, state) => platformPage(
          key: state.pageKey,
          child: const LegalDocumentPage(
            title: '隐私政策',
            sections: kPrivacyPolicySections,
          ),
          name: state.matchedLocation,
          arguments: state.extra,
        ),
      ),
    ],
  );
});
