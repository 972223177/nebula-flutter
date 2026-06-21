import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/chat/providers/connection_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/splash/ui/splash_page.dart';
import 'package:nebula_flutter/router/app_router.dart';

/// 简单 GoRouter（splash + 目标路由），由 redirect 驱动跳转。
final GoRouter _splashRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
    GoRoute(
      path: '/auth/login',
      builder: (_, _) =>
          const Scaffold(body: Center(child: Text('Login Page'))),
    ),
    GoRoute(
      path: '/conversations',
      builder: (_, _) =>
          const Scaffold(body: Center(child: Text('Conversations'))),
    ),
  ],
);

void main() {
  testWidgets('Splash 页为纯静态 UI，渲染 loading 指示器',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goRouterProvider.overrideWithValue(_splashRouter),
          authStatusProvider.overrideWithValue(AuthStatus.unknown),
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
          grpcEngineProvider.overrideWithValue(GrpcEngine()),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final router = ref.watch(goRouterProvider);
            return MaterialApp.router(
              title: 'Nebula Chat',
              theme: AppTheme.light,
              routerConfig: router,
            );
          },
        ),
      ),
    );

    await tester.pump();

    // 验证是纯静态 UI，无任何业务逻辑
    expect(find.text('Nebula Chat'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
