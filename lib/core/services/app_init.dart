import 'dart:async';
import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/connection_provider.dart';
import '../utils/nebula_logger.dart';
import 'auth/token_manager.dart';
import 'grpc/grpc_codec_provider.dart';
import 'grpc/grpc_engine.dart';
import 'grpc/grpc_host_resolver.dart';
import 'grpc/reconnect_compensation_provider.dart';
import 'local/database_provider.dart';
import 'push/push_event_router.dart';

// ──────────────────────────────────────────────────────────
// AppStartup — 启动协调器（非静态，可测试）
// ──────────────────────────────────────────────────────────

/// 应用启动协调器。
///
/// 封装启动流程：Drift → 设备检测 → gRPC → 推送 → 鉴权。
/// 暴露 [needsDevHostConfig] 和 [retryWithHost] 供 UI 层处理真机配置。
///
/// 与 [AppInit] 的关系：AppInit 是静态门面，保持向后兼容；
/// AppStartup 承担实际逻辑，可独立测试。
class AppStartup {
  final ProviderContainer _container;
  final SharedPreferences _prefs;
  final NebulaLogger _log;

  bool _grpcConnected = false;
  bool _needsDevHostConfig = false;

  AppStartup({
    required this._container,
    required this._prefs,
    NebulaLogger? logger,
  }) : _log = logger ?? NebulaLogger('AppStartup');

  // ── 公开状态 ──

  bool get needsDevHostConfig => _needsDevHostConfig;
  bool get isGrpcConnected => _grpcConnected;

  // ── 主流程 ──

  /// 执行完整启动流程。
  Future<void> run() async {
    _log.info('应用初始化开始');

    // 1. Drift
    final db = _container.read(appDatabaseProvider);
    await db.open();
    _log.info('Drift 就绪');

    // 2. 设备检测
    final engine = _container.read(grpcEngineProvider);
    final resolver = engine.defaultHostResolver;
    await _detectDevice(resolver);
    _log.info('设备检测完成');

    // 3. gRPC 连接
    final devHost = _prefs.getString(GrpcHostResolver.spKeyDevHost);
    if (devHost != null && devHost.isNotEmpty) {
      resolver.setCustomHost(devHost);
      _log.info('已加载开发机 host: $devHost');
    }

    if (!kReleaseMode && resolver.needsManualConfig) {
      _needsDevHostConfig = true;
      _log.info('真机未配置 IP，跳过 gRPC');
    } else {
      await _connectGrpc(engine);
    }

    // 4. 推送 + 断连补偿
    _container.read(pushEventRouterStartProvider);
    _container.read(reconnectCompensationStartProvider);
    _log.info('推送 & 断连补偿已注册');

    // 5. 鉴权
    if (_grpcConnected) {
      Future.microtask(
        () => _container.read(authNotifierProvider.notifier).checkAuth(),
      );
      _log.info('鉴权已调度');
    }

    _log.info('应用初始化完成');
  }

  // ── 重试 ──

  /// 用户输入开发机 IP 后重连。
  Future<bool> retryWithHost(String ip) async {
    _log.info('用户输入 IP，重连: $ip');

    await _prefs.setString(GrpcHostResolver.spKeyDevHost, ip);

    final engine = _container.read(grpcEngineProvider);
    engine.defaultHostResolver.setCustomHost(ip);
    engine.initHostByDefault();

    final ok = await _connectGrpc(engine);
    if (ok) {
      _needsDevHostConfig = false;
      unawaited(_container.read(authNotifierProvider.notifier).checkAuth());
    }
    return ok;
  }

  // ── 内部 ──

  Future<bool> _connectGrpc(GrpcEngine engine) async {
    try {
      engine.initHostByDefault();
      _grpcConnected = await initializeGrpcConnection(_container);
    } catch (e) {
      _log.error('gRPC 连接失败', error: e);
      _grpcConnected = false;
    }
    _log.info('gRPC 连接: ${_grpcConnected ? "成功" : "失败"}');
    return _grpcConnected;
  }

  Future<void> _detectDevice(GrpcHostResolver resolver) async {
    // 桌面端 / Web：localhost 即可，无需检测
    if (!(Platform.isAndroid || Platform.isIOS)) {
      _log.info('非移动平台，跳过设备检测');
      return;
    }
    resolver.markAsMobile();
    _log.info('移动平台，开始设备检测');

    try {
      final plugin = DeviceInfoPlugin();
      final info = await plugin.deviceInfo.timeout(const Duration(seconds: 3));
      final isPhysical = info.data['isPhysicalDevice'];
      if (isPhysical is bool) {
        resolver.isPhysicalDevice = isPhysical;
        _log.info(
          '设备: ${isPhysical ? "真机" : "模拟器"} (model=${info.data['model']})',
        );
      } else {
        _log.warning('设备检测: 字段类型异常');
      }
    } on TimeoutException {
      _log.warning('设备检测超时，按真机处理');
    } catch (e) {
      _log.warning('设备检测失败，按真机处理: $e');
    }
  }
}

// ──────────────────────────────────────────────────────────
// AppInit — 静态门面（向后兼容）
// ──────────────────────────────────────────────────────────

/// 应用初始化器（静态门面）。
///
/// 实际逻辑由 [AppStartup] 承担。本类保留静态 getter 供跨模块访问。
class AppInit {
  AppInit._();

  static AppStartup? _startup;
  static SharedPreferences? _prefs;
  static TokenManager? _tokenManager;
  static final _log = NebulaLogger('AppInit');

  // ── 公开 ──

  static SharedPreferences get sharedPreferences {
    assert(_prefs != null, 'AppInit 尚未初始化');
    return _prefs!;
  }

  static TokenManager get tokenManager {
    assert(_tokenManager != null, 'AppInit 尚未初始化');
    return _tokenManager!;
  }

  static bool get isReady => _startup != null;
  static bool get isGrpcReady => _startup?.isGrpcConnected ?? false;

  /// 是否需要弹出开发机 IP 配置对话框。
  static bool get needsDevHostConfig => _startup?.needsDevHostConfig ?? false;

  /// 执行启动流程。
  static Future<void> run(ProviderContainer container) async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
    _log.info('SharedPreferences 就绪');

    _startup = AppStartup(container: container, prefs: prefs, logger: _log);
    await _startup!.run();
  }

  /// 用户输入 IP 后重连。
  static Future<bool> retryWithHost(String ip) {
    assert(_startup != null, '请先调用 AppInit.run()');
    return _startup!.retryWithHost(ip);
  }

  @visibleForTesting
  static void debugSetPrefs(SharedPreferences prefs) {
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
  }
}
