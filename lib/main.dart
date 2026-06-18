import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/services/auth/token_manager.dart';
import 'core/services/local/hive_service.dart';
import 'core/theme/app_theme.dart';
import 'core/services/grpc/grpc_codec_provider.dart';
import 'core/utils/providers.dart';
import 'features/auth/providers/auth_provider.dart';
import 'router/app_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 并行初始化 Hive 和 SharedPreferences，减少等待时间
  final results = await Future.wait([
    HiveService().init().then((_) => null), // 只需确保初始化完成
    SharedPreferences.getInstance(),
  ]);
  final prefs = results[1] as SharedPreferences;

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
      ],
      child: const NebulaApp(),
    ),
  );
}

class NebulaApp extends ConsumerStatefulWidget {
  const NebulaApp({super.key});

  @override
  ConsumerState<NebulaApp> createState() => _NebulaAppState();
}

class _NebulaAppState extends ConsumerState<NebulaApp> {
  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    // 初始化 gRPC 连接（Hive 和 SharedPreferences 已在 main 中初始化完成）
    await initializeGrpcConnection(ref);
  }

  @override
  Widget build(BuildContext context) {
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
