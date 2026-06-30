import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/services/app_init.dart';
import 'core/services/local/database.dart';
import 'core/services/local/database_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/nebula_logger.dart';
import 'core/widgets/top_notification.dart';
import 'router/app_router.dart';

/// Nebula 品牌色（与 AppTheme._seedColor 一致）
const _brandColor = Color(0xFF4A90D9);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 创建 AppDatabase 单例并注入到 ProviderContainer,
  // 让所有 daoProvider 在容器初始化时就拿到 db。
  final db = AppDatabase();
  final container = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
  ]);

  // 零阻塞 runApp：Flutter 立即开始渲染骨架屏
  runApp(UncontrolledProviderScope(
    container: container,
    child: const NebulaBootstrap(),
  ));
}

/// 启动引导器（仅负责 UI：骨架屏 / 错误页 / 切到 NebulaApp）。
///
/// 真正的工具初始化由 [AppInit.run] 承担，本 Widget 不再直接调用
/// `AppDatabase().open()` 或 `initializeGrpcConnection()`。
class NebulaBootstrap extends ConsumerStatefulWidget {
  const NebulaBootstrap({super.key});

  @override
  ConsumerState<NebulaBootstrap> createState() => _NebulaBootstrapState();
}

class _NebulaBootstrapState extends ConsumerState<NebulaBootstrap> {
  static final _log = NebulaLogger('Bootstrap');

  Object? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    try {
      // 工具初始化由 AppInit 全权负责，本 Widget 仅做 UI 切换
      await AppInit.run(ProviderScope.containerOf(context, listen: false));
      if (mounted) setState(() {});
    } catch (e, st) {
      _log.error('启动初始化失败', error: e, stackTrace: st);
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return _buildErrorScreen();
    }
    if (!AppInit.isReady) {
      return _buildSplashScreen();
    }
    // 初始化 TopNotification 全局容器引用
    TopNotification.init(ProviderScope.containerOf(context));

    // 初始化完成：直接渲染真实应用（AppInit 已就绪，无需嵌套 ProviderScope）
    return const NebulaApp();
  }

  /// 品牌骨架屏
  Widget _buildSplashScreen() {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: _brandColor,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.chat_bubble_outline, color: Colors.white, size: 64),
              const SizedBox(height: 24),
              const Text(
                'Nebula Chat',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 32),
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 初始化失败页
  Widget _buildErrorScreen() {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: _brandColor,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 48),
              const SizedBox(height: 16),
              const Text('启动失败', style: TextStyle(color: Colors.white, fontSize: 18)),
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
}

/// 应用根 Widget。
class NebulaApp extends ConsumerWidget {
  const NebulaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      title: 'Nebula Chat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeProvider),
      locale: locale,
      supportedLocales: const [
        Locale('zh'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
