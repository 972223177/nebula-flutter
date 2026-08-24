import 'dart:async';
import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/ai/providers/sensitive_word_notifier.dart';
import 'package:nebula_flutter/features/ai/providers/manifest_skill_providers.dart'
    show manifestSkillRegistryProvider;
import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event_logger.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';
import 'package:nebula_flutter/core/services/compensation_bootstrap.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_router.dart';

// ──────────────────────────────────────────────────────────
// AppStartup — 启动协调器（非静态，可测试）
// ──────────────────────────────────────────────────────────

/// 应用启动协调器。
///
/// 封装启动流程：Drift → 设备检测 → gRPC → 推送 → 鉴权。
/// IP 配置通过 [DebugToolFab] → [IPConfigPage] → [GrpcConnection.switchHost] 完成，
/// 本类不再持有 dev host 配置逻辑。
///
/// 与 [AppInit] 的关系：AppInit 是静态门面，保持向后兼容；
/// AppStartup 承担实际逻辑，可独立测试。
class AppStartup {
  final ProviderContainer _container;
  final SharedPreferences _prefs;
  final NebulaLogger _log;

  bool _grpcConnected = false;

  AppStartup({
    required this._container,
    required this._prefs,
    NebulaLogger? logger,
  }) : _log = logger ?? const NebulaLogger('AppStartup');

  // ── 公开状态 ──

  bool get isGrpcConnected => _grpcConnected;

  // ── 主流程 ──

  /// 执行完整启动流程。
  Future<void> run() async {
    _log.info('应用初始化开始');

    // 1. Drift
    final db = _container.read(appDatabaseProvider);
    await db.open();
    _log.info('Drift 就绪');

    // 2. 设备检测 + gRPC 双 Provider 构造
    final connection = _container.read(grpcConnectionProvider);
    _container.read(grpcCallerProvider); // 显式触发 Caller 构造（D-17 单向依赖）
    final resolver = connection.defaultHostResolver;
    await _detectDevice(resolver);
    _log.info('设备检测完成');

    // 3. gRPC 连接（始终尝试连接，失败由 UI 层引导用户修改 IP）
    final devHost = _prefs.getString(GrpcHostResolver.spKeyDevHost);
    if (devHost != null && devHost.isNotEmpty) {
      resolver.setCustomHost(devHost);
      _log.info('已加载开发机 host: $devHost');
    }
    await _connectGrpc(connection);

    // 4. 推送 + 断连补偿
    _container.read(pushEventRouterStartProvider);
    _container.read(reconnectCompensationStartProvider);
    _container.read(connectionEventLoggerStartProvider); // D-06: 连接事件结构化日志
    _log.info('推送 & 断连补偿 & 事件日志已注册');

    // 5. 敏感词词库同步（SVC-03）：订阅 SENSITIVE_WORD_UPDATED 推送 + 登录后拉取。
    //    读取即触发 Notifier.build（注册订阅 + 触发初始拉取），词库为空时 OutputFilter
    //    退化为不过滤，保证过滤服务始终可用。
    _container.read(sensitiveWordNotifierProvider);

    // 5.1 Skill Manifest 动态 skill 拉取（Skill 动态化）：读取即触发 provider 构造，
    //    首次 refresh 拉 external/skills/list → 验签 → 注册 polish 等 ManifestSkill
    //    进 skillRegistry（Agent/Executor 零改动调用）。失败静默（有代码版兜底）。
    _container.read(manifestSkillRegistryProvider);

    // 5. 鉴权（无论 gRPC 是否已连接均尝试；
    //    无 token 直接 → AuthUnauthenticated，有 token 则 refresh 会在失败时兜底）
    Future.microtask(
      () => _container.read(authPortProvider).checkAuth(),
    );
    _log.info('鉴权已调度');

    _log.info('应用初始化完成');
  }

  // ── 内部 ──

  Future<bool> _connectGrpc(GrpcConnection connection) async {
    try {
      connection.initHostByDefault();
      _grpcConnected = await initializeGrpcConnection(_container);
    } catch (e) {
      _log.error('gRPC 连接失败', error: e);
      _grpcConnected = false;
    }
    _log.info('gRPC 连接: ${_grpcConnected ? "成功" : "失败"}');
    return _grpcConnected;
  }

  Future<void> _detectDevice(GrpcHostResolver resolver) async {
    // 桌面端：localhost 即可，无需检测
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
  static bool _completed = false;
  static SharedPreferences? _prefs;
  static TokenManager? _tokenManager;
  static final _log = const NebulaLogger('AppInit');

  // ── 公开 ──

  static SharedPreferences get sharedPreferences {
    assert(_prefs != null, 'AppInit 尚未初始化');
    return _prefs!;
  }

  static TokenManager get tokenManager {
    assert(_tokenManager != null, 'AppInit 尚未初始化');
    return _tokenManager!;
  }

  /// run() 是否已完整执行完毕（含 Drift + gRPC + 鉴权）。
  static bool get isReady => _completed;
  static bool get isGrpcReady => _startup?.isGrpcConnected ?? false;

  /// 执行启动流程。
  static Future<void> run(ProviderContainer container) async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
    _log.info('SharedPreferences 就绪');

    _startup = AppStartup(container: container, prefs: prefs, logger: _log);
    await _startup!.run();
    _completed = true;
  }

  @visibleForTesting
  static void debugSetPrefs(SharedPreferences prefs) {
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
  }
}
