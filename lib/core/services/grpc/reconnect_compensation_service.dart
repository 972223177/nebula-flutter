import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show authStatusProvider, tokenManagerProvider;
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// CONN-06 断连补偿服务（插件式调度）。
///
/// 在 gRPC 重连成功后由 [GrpcConnection.onReconnectSuccess] 触发，
/// 按注册表 [compensationStepsProvider] 的顺序依次执行各 [CompensationStep]。
///
/// Service 只负责调度、错误收集和鉴权守卫，**不关心具体补偿逻辑**--
/// 新增补偿步骤只需实现 [CompensationStep] 并加入注册表。
///
/// ## 并发去重
/// 内部用 [_compensating] Completer 守卫，重连事件触发期间后续事件被丢弃，
/// dispose 时 complete 取消进行中的补偿。
///
/// ## 错误处理
/// 每步独立 try/catch，错误累计到 [CompensationContext.errors]，
/// 不中断后续步骤，保证断连后最大程度恢复 UI 状态。
class ReconnectCompensationService {
  static final _log = const NebulaLogger('ReconnectCompensationService');

  final ProviderContainer _container;
  final Stream<ReconnectSuccessEvent> _onReconnectSuccess;

  /// 补偿步骤列表（由 [compensationStepsProvider] 提供）。
  final List<CompensationStep> _steps;

  /// 守卫：补偿流程进行中再次触发的事件被丢弃。
  Completer<void>? _compensating;

  /// 重连事件订阅。
  StreamSubscription<ReconnectSuccessEvent>? _sub;

  ReconnectCompensationService(
    this._container,
    this._onReconnectSuccess,
    this._steps,
  );

  /// 启动订阅。建议在 `app_init.dart` 中、gRPC 连接建立后调用一次。
  void start() {
    if (_sub != null) {
      _log.warning('start() 已调用过，跳过重复订阅');
      return;
    }
    _log.info('订阅 connection.onReconnectSuccess 启动断连补偿 (${_steps.length} 步)...');
    _sub = _onReconnectSuccess.listen(_onReconnect);
  }

  Future<void> _onReconnect(ReconnectSuccessEvent event) async {
    if (_compensating != null) {
      _log.warning(
        '补偿流程进行中，跳过本次重连事件 (reconnectedAt=${event.reconnectedAt})',
      );
      return;
    }
    _compensating = Completer<void>();
    try {
      await _runCompensation(event);
    } finally {
      _compensating?.complete();
      _compensating = null;
    }
  }

  Future<void> _runCompensation(ReconnectSuccessEvent event) async {
    // dispose() 已取消，早退避免操作已失效的 container
    if (_compensating?.isCompleted ?? false) return;

    // 鉴权守卫：非 authenticated 跳过（如登出后 hardReset 不应触发补偿）
    final authStatus = _container.read(authStatusProvider);
    if (authStatus != AuthStatus.authenticated) {
      _log.info('跳过断连补偿（鉴权状态=$authStatus，非 authenticated）');
      return;
    }

    final userId =
        _container.read(tokenManagerProvider).getCurrentUserId()?.toString();

    _log.info(
      '开始执行断连补偿 ${_steps.length} 步 '
      '(userId=$userId, reconnectedAt=${event.reconnectedAt})',
    );

    final ctx = CompensationContext(
      container: _container,
      event: event,
      startedAt: serverClock.now(),
    );

    for (final step in _steps) {
      try {
        await step.execute(ctx);
      } catch (e) {
        ctx.errors[step.name] = e;
        _log.error('补偿步骤 ${step.name} 失败: $e', error: e);
      }
    }

    if (ctx.errors.isEmpty) {
      _log.info('断连补偿 ${_steps.length} 步流程全部完成');
    } else {
      _log.warning(
        '断连补偿 ${_steps.length} 步流程完成，'
        '存在 ${ctx.errors.length} 个失败步骤: ${ctx.errors.keys.toList()}',
      );
    }
  }

  /// 取消订阅并中止进行中的补偿流程。
  /// Riverpod Provider dispose 时由框架自动调用。
  void dispose() {
    _sub?.cancel();
    _sub = null;
    _compensating?.complete(); // 取消进行中的补偿（_runCompensation 检 isCompleted 早退）
    _compensating = null;
    _log.info('断连补偿服务已释放');
  }
}
