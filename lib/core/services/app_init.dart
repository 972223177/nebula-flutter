import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/connection_provider.dart';
import '../utils/nebula_logger.dart';
import 'auth/token_manager.dart';
import 'grpc/grpc_codec_provider.dart';
import 'grpc/grpc_host_resolver.dart';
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
///
/// ## 真机调试
///
/// 非 Release 模式下检测到移动端真机且未配置开发机 IP 时，跳过 gRPC 连接，
/// 由 [NebulaBootstrap] 弹出输入框收集 IP 后再重连。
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

  /// 执行完整应用初始化：Drift → SharedPreferences → 设备检测 → gRPC。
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

    // 3. 设备检测：真机 vs 模拟器
    final engine = container.read(grpcEngineProvider);
    final resolver = engine.defaultHostResolver;
    await _detectDevice(resolver);
    _log.info('设备检测完成');

    // 4. gRPC 连接（建立双向流）
    final devHost = prefs.getString(GrpcHostResolver.spKeyDevHost);
    if (devHost != null && devHost.isNotEmpty) {
      resolver.setCustomHost(devHost);
      _log.info('已从 SharedPreferences 加载开发机 host: $devHost');
    }

    // 仅 Debug/Profile + 真机 + 无配置时跳过连接，由 NebulaBootstrap 弹窗收集 IP
    if (!kReleaseMode && resolver.needsManualConfig) {
      _log.info('Debug 真机且未配置开发机 IP，跳过 gRPC 连接，等待用户输入');
      _grpcInitialized = false;
    } else {
      engine.initHostByDefault();
      _grpcInitialized = await initializeGrpcConnection(container);
      _log.info('gRPC 连接初始化: ${_grpcInitialized ? "成功" : "失败"}');
    }

    // 5. 注册推送事件系统级路由（LOGOUT → AuthNotifier.logout，
    //    DISCONNECT → ConnectionNotifier.onServerDisconnected，
    //    13 类业务事件以日志占位，待 Phase 2 业务 Notifier 接入后切换为路由）。
    container.read(pushEventRouterStartProvider);
    _log.info('推送事件路由已注册');

    // 6. 订阅 grpcEngine.onReconnectSuccess，重连成功后触发 5 步断连补偿。
    container.read(reconnectCompensationStartProvider);
    _log.info('断连补偿服务已注册');

    // 7. 启动鉴权（由 GoRouter redirect 根据结果自动跳转 splash→login/home）
    //
    // 仅在 gRPC 已连接时调度鉴权；真机未配置场景由 NebulaBootstrap 在
    // 用户输入 IP 并重连成功后自行触发 checkAuth。
    if (_grpcInitialized) {
      Future.microtask(() => container.read(authNotifierProvider.notifier).checkAuth());
      _log.info('启动鉴权已调度');
    } else {
      _log.info('gRPC 未连接，跳过鉴权调度');
    }

    _log.info('应用初始化完成');
  }

  /// 通过 device_info_plus 检测真机/模拟器，写入 [GrpcHostResolver.isPhysicalDevice]。
  ///
  /// 加 3s 超时防止平台通道在 profile 模式阻塞导致整个启动流程挂死。
  static Future<void> _detectDevice(GrpcHostResolver resolver) async {
    try {
      final plugin = DeviceInfoPlugin();
      final deviceInfo = await plugin.deviceInfo.timeout(
        const Duration(seconds: 3),
      );
      final isPhysical = deviceInfo.data['isPhysicalDevice'];
      if (isPhysical is bool) {
        resolver.isPhysicalDevice = isPhysical;
        _log.info(
          '设备检测: ${isPhysical ? "真机" : "模拟器"}'
          ' (model=${deviceInfo.data['model']})',
        );
      } else {
        _log.warning('设备检测: isPhysicalDevice 字段类型异常');
      }
    } on TimeoutException {
      _log.warning('设备检测超时（将按真机保守处理）');
    } catch (e) {
      _log.warning('设备检测失败（将按真机保守处理）: $e');
    }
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
