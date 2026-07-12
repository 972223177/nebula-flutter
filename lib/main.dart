import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/services/app_init.dart';
import 'core/services/grpc/app_lifecycle_notifier.dart';
import 'core/services/grpc/connection_guard_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/nebula_logger.dart';
import 'core/widgets/debug_tool_fab.dart';
import 'core/widgets/operation_loading.dart';
import 'core/widgets/top_notification.dart';
import 'features/model_management/providers/model_management_providers.dart'; // ignore: unused_import
import 'router/app_router.dart';

/// Nebula 品牌色（与 AppTheme._seedColor 一致）
const _brandColor = Color(0xFF4A90D9);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final container = ProviderContainer();

  runApp(
    UncontrolledProviderScope(container: container, child: const NebulaApp()),
  );
}

/// 应用根 Widget。
///
/// 启动流程：闪屏 → AppInit → DevHost 弹窗 → GoRouter 主页。
/// 单层 [MaterialApp.router]，不再嵌套。
class NebulaApp extends ConsumerStatefulWidget {
  const NebulaApp({super.key});

  @override
  ConsumerState<NebulaApp> createState() => _NebulaAppState();
}

class _NebulaAppState extends ConsumerState<NebulaApp> {
  static final _log = const NebulaLogger('Bootstrap');

  Object? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      TopNotification.init(container);
      await AppInit.run(container);

      // 注册生命周期观察者 + 启动前台恢复守卫
      ref.read(appLifecycleNotifierProvider);
      ref.read(connectionGuardProvider);

      // 非 Release 模式：连接失败时引导用户点击悬浮按钮修改 IP
      if (!kReleaseMode && !AppInit.isGrpcReady) {
        TopNotification.showError('连接失败，点击边缘悬浮按钮修改服务器地址');
      }

      if (mounted) setState(() {});
    } catch (e, st) {
      _log.error('启动失败', error: e, stackTrace: st);
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 启动失败
    if (_error != null) return _buildErrorPage();

    // 闪屏 / DevHost 弹窗阶段
    if (!AppInit.isReady) return _buildSplashPage();

    // 真正的应用
    final router = ref.watch(goRouterProvider);
    return MaterialApp.router(
      title: 'Nebula Chat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeProvider),
      routerConfig: router,
      builder: (context, child) {
        return Stack(
          children: [
            child!,
            // 仅非 Release 模式显示调试工具悬浮按钮
            if (!kReleaseMode) const DebugToolFab(),
            const LoadingBarrier(),
          ],
        );
      },
    );
  }

  Widget _buildSplashPage() {
    // 跟随系统亮度：直接使用对应主题的背景色（surface），不显示品牌色，
    // 亮/暗模式下均为各自主题的 background 底色。
    final brightness = MediaQuery.platformBrightnessOf(context);
    final scheme = brightness == Brightness.dark
        ? AppTheme.dark.colorScheme
        : AppTheme.light.colorScheme;
    final bgColor = scheme.surface;
    final fgColor = scheme.onSurface;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: bgColor,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline, color: fgColor, size: 64),
              const SizedBox(height: 24),
              Text(
                'Nebula',
                style: TextStyle(
                  color: fgColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(fgColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorPage() => Directionality(
    textDirection: TextDirection.ltr,
    child: Material(
      color: _brandColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 48),
            const SizedBox(height: 16),
            const Text(
              '启动失败',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                setState(() => _error = null);
                Future.microtask(_bootstrap);
              },
              child: const Text('重试', style: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    ),
  );
}

