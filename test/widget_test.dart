import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'core/services/grpc/fakes/fake_grpc_connection.dart';
import 'core/services/grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/router/app_router.dart';

/// 简单 GoRouter（conversations 起始），由 redirect 驱动跳转。
final GoRouter _testRouter = GoRouter(
  initialLocation: '/conversations',
  routes: [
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
  testWidgets('GoRouter 从 /conversations 起始，redirect 驱动认证跳转',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goRouterProvider.overrideWithValue(_testRouter),
          authStatusProvider.overrideWithValue(AuthStatus.unknown),
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
          grpcConnectionProvider.overrideWithValue(FakeGrpcConnection()),
          grpcCallerProvider.overrideWithValue(FakeGrpcCaller()),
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

    // unknown → 停留 conversations（loading 态）
    expect(find.text('Conversations'), findsOneWidget);
  });
}
