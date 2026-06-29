import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/connection_provider.dart';
import '../utils/nebula_logger.dart';
import 'auth/token_manager.dart';
import 'grpc/grpc_codec_provider.dart';
import 'grpc/reconnect_compensation_provider.dart';
import 'local/database_provider.dart';
import 'push/push_event_router.dart';

/// 应用初始化器。
///
/// 负责在 [runApp] 之后、业务 Provider 被读取之前完成所有跨 Feature 的
/// 工具初始化（Drift 本地存储、SharedPreferences 配置、gRPC 连接），
/// 并将初始化后的服务实例以静态字段形式对外暴露。
///
/// **Drift 接入说明**：AppDatabase 单例在 [main.dart] 中创建并通过
/// `appDatabaseProvider.overrideWithValue(db)` 注入到 ProviderContainer,
/// 本类只负责在启动期调用 `db.open()` 触发 lazy 连接 + warm-up。
class AppInit {
  AppInit._();

  static final _log = NebulaLogger('AppInit');

  static SharedPreferences? _prefs;
  static TokenManager? _tokenManager;
  static bool _grpcInitialized = false;

  /// SharedPreferences 实例（调用前必须已初始化）。
  static SharedPreferences get sharedPreferences {
    assert(_prefs != null, 'AppInit 尚未初始化（SharedPreferences 未就绪）');
    return _prefs!;
  }

  /// TokenManager 实例（调用前必须已初始化）。
  static TokenManager get tokenManager {
    assert(_tokenManager != null, 'AppInit 尚未初始化（TokenManager 未就绪）');
    return _tokenManager!;
  }

  /// 是否已完成前置初始化（SharedPreferences / TokenManager）。
  static bool get isReady => _prefs != null;

  /// gRPC 是否已初始化。
  static bool get isGrpcReady => _grpcInitialized;

  /// 执行完整应用初始化：Drift → SharedPreferences → gRPC。
  ///
  /// 必须在 [runApp] 之后、任何业务 Provider 被读取之前调用一次。
  /// [container] 用于读取 gRPC 相关 Provider 以及注入的 AppDatabase。
  static Future<void> run(ProviderContainer container) async {
    _log.info('应用初始化开始');

    // 1. Drift 本地存储（已在 main.dart 通过 appDatabaseProvider 注入实例）
    final db = container.read(appDatabaseProvider);
    await db.open();
    _log.info('Drift AppDatabase 打开完成');

    // 2. SharedPreferences（Token、配置）
    final prefs = await SharedPreferences.getInstance();
    _setServices(prefs);
    _log.info('SharedPreferences 初始化完成');

    // 3. gRPC 连接（建立双向流）
    // host 解析由 grpcEngineProvider.initHostByDefault() 完成。
    container.read(grpcEngineProvider).initHostByDefault();
    _grpcInitialized = await initializeGrpcConnection(container);
    _log.info('gRPC 连接初始化: ${_grpcInitialized ? "成功" : "失败"}');

    // 4. 注册推送事件系统级路由（LOGOUT → AuthNotifier.logout，
    //    DISCONNECT → ConnectionNotifier.onServerDisconnected，
    //    13 类业务事件以日志占位，待 Phase 2 业务 Notifier 接入后切换为路由）。
    container.read(pushEventRouterStartProvider);
    _log.info('推送事件路由已注册');

    // 5. 订阅 grpcEngine.onReconnectSuccess，重连成功后触发 5 步断连补偿。
    container.read(reconnectCompensationStartProvider);
    _log.info('断连补偿服务已注册');

    // 6. 启动鉴权（由 GoRouter redirect 根据结果自动跳转 splash→login/home）
    //
    // 不 await，改用 Future.microtask 推到 microtask 队列末尾，原因有三：
    // (1) checkAuth 会触发 authNotifierProvider state 变更；run() 仍在 ProviderContainer
    //     同步构造期，触发可能踩到 Riverpod 'build 期间禁止改 state' 的不变式。
    // (2) checkAuth 内部可能阻塞 I/O（tokenReconnect 远程调用）。await 会让
    //     run() 等几百毫秒才返回，runApp(SplashPage) 推迟首帧，splash 闪烁。
    // (3) GoRouter refreshListenable 必须在 runApp 之后才能订阅 authStatusProvider；
    //     若 await 同步推进 auth 状态，redirect 不会被触发，跳转逻辑失效。
    Future.microtask(() => container.read(authNotifierProvider.notifier).checkAuth());
    _log.info('启动鉴权已调度');

    _log.info('应用初始化完成');
  }

  /// 设置前置服务（SharedPreferences / TokenManager）。
  static void _setServices(SharedPreferences prefs) {
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
  }

  /// 直接注入 SharedPreferences（仅供测试或特殊场景使用）。
  @visibleForTesting
  static void debugSetPrefs(SharedPreferences prefs) {
    _setServices(prefs);
  }
}
