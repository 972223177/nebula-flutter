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

/// 简单的 GoRouter，仅渲染 SplashPage，绕过完整应用的 auth guard 和路由守卫。
final GoRouter _simpleRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
  ],
);

void main() {
  testWidgets('App starts and shows splash page', (WidgetTester tester) async {
    // 初始化 SharedPreferences（空数据），使 tokenManagerProvider / deviceManagerProvider 可用
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    // 使用空的 GrpcEngine，避免实际 gRPC 连接
    final engine = GrpcEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 覆盖路由 provider，使用独立路由表
          goRouterProvider.overrideWithValue(_simpleRouter),
          // 覆盖认证状态，避免触发 auth guard 重定向
          authStatusProvider.overrideWithValue(AuthStatus.unknown),
          // 提供 SharedPreferences 实例，使 DeviceManager 等可用
          sharedPreferencesProvider.overrideWithValue(prefs),
          // 提供 TokenManager，避免 UnimplementedError
          tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
          // 使用空引擎，避免实际的 gRPC Isolate 创建和连接
          grpcEngineProvider.overrideWithValue(engine),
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

    // 验证 splash 页面显示应用名称
    expect(find.text('Nebula Chat'), findsOneWidget);

    // 等待 SplashPage 的初始化延时（1500ms）完成
    await tester.pump(const Duration(milliseconds: 2000));
    await tester.pump();

    // 不再持有 pending timer，测试正常结束
  });
}
