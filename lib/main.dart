import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/services/auth/token_manager.dart';
import 'core/services/local/hive_service.dart';
import 'core/theme/app_theme.dart';
import 'core/services/grpc/grpc_codec_provider.dart';
import 'core/utils/providers.dart';
import 'core/utils/nebula_logger.dart';
import 'features/auth/providers/auth_provider.dart';
import 'router/app_router.dart';

/// Nebula 品牌色（与 AppTheme._seedColor 一致）
const _brandColor = Color(0xFF4A90D9);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 零阻塞 runApp：Flutter 立即开始渲染骨架屏
  runApp(const ProviderScope(child: NebulaBootstrap()));
}

/// 启动引导器。
///
/// 在后台完成全部初始化（Hive → SharedPreferences → gRPC），
/// 期间显示品牌骨架屏。全部就绪后注入 Provider 并渲染 NebulaApp。
class NebulaBootstrap extends ConsumerStatefulWidget {
  const NebulaBootstrap({super.key});

  @override
  ConsumerState<NebulaBootstrap> createState() => _NebulaBootstrapState();
}

class _NebulaBootstrapState extends ConsumerState<NebulaBootstrap> {
  static final _log = NebulaLogger('Bootstrap');

  SharedPreferences? _prefs;
  Object? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    try {
      _log.info('启动初始化开始');

      // 1. Hive 本地存储（消息/会话缓存）
      await HiveService().init();
      _log.info('Hive 初始化完成');

      // 2. SharedPreferences（Token、配置）
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _log.info('SharedPreferences 初始化完成');

      // 3. gRPC 连接（建立双向流，传递 Token 前只建连不认证）
      await initializeGrpcConnection(ref);
      _log.info('gRPC 连接初始化完成');

      // 全部就绪 → 触发骨架屏到 NebulaApp 的过渡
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
    if (_prefs == null) {
      return _buildSplashScreen();
    }
    // 初始化完成：嵌套 ProviderScope 注入依赖，渲染真实应用
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(_prefs!),
        tokenManagerProvider.overrideWithValue(TokenManager(_prefs!)),
      ],
      child: const NebulaApp(),
    );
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

    return MaterialApp.router(
      title: 'Nebula Chat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: router,
    );
  }
}
