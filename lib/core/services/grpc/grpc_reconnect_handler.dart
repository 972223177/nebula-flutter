import 'dart:async';
import 'dart:isolate';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_command.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_strategy.dart';

/// Connection 状态快照（供 handler 实时读取，消除值拷贝不同步的 F5 问题）。
///
/// 仅承载**连接控制面句柄与地址**（isolate / sendPort / host / port），
/// 不承载连接级 metadata——后者由 [ConnectMetadataFactory]（见
/// grpc_isolate_command.dart）在建连时实时生成。
class ConnectionSnapshot {
  final Isolate? isolate;
  final SendPort? isolateSendPort;
  final String? host;
  final int port;

  /// 最近一次断连原因快照（`error` / `disconnected` / `fatal` 事件的
  /// `type + message`），供重连审计日志串联"断连 → 重连"因果，定位频繁重连根因。
  ///
  /// 仅诊断用途，不参与重连决策；由 [GrpcConnection] 在收到断连事件时更新。
  final String? disconnectReason;
  const ConnectionSnapshot({
    this.isolate,
    this.isolateSendPort,
    this.host,
    required this.port,
    this.disconnectReason,
  });
}

/// gRPC 重连编排器。
///
/// 从 [GrpcConnection] 拆分出的重连策略组，负责退避调度、Isolate 重建。
/// 通过 [ConnectionSnapshot] 函数实时读取 connection 状态，消除值拷贝不同步。
class GrpcReconnectHandler {
  final NebulaLogger _log;
  final ReconnectStrategy _strategy;
  final ConnectionSnapshot Function() _getSnapshot;

  /// 连接级 metadata 工厂（首连 / 重连共用的建连 metadata 来源）。
  ///
  /// 默认 [defaultConnectMetadataFactory]（空 map，符合服务端 per-request 鉴权）。
  /// 注入点集中在构造，使重连与首连生成的 metadata 始终一致。工厂为**同步**
  /// 签名——若 metadata 源需异步初始化（如加密存储读设备 key），应在启动阶段
  /// await 完成、把结果作为普通值注入，而非每次重连都异步重读（避免重连风暴
  /// 时竞态与延迟）。
  final ConnectMetadataFactory metadataFactory;

  Timer? _reconnectTimer;
  Timer? _budgetRecoveryTimer;

  /// 重连审计计数：本次进程生命周期内已发起的重连次数（诊断日志用）。
  int _reconnectCount = 0;

  GrpcReconnectHandler({
    required this._log,
    required this._strategy,
    required this._getSnapshot,
    this.metadataFactory = defaultConnectMetadataFactory,
  }) {
    _strategy.onNetworkRecovered = _onNetworkRecovered;
  }

  // ── 重连入口 ──

  /// 强制重连：reset 退避预算 + 立即重连（供全新会话/host 切换）。
  void forceReconnect() {
    cancelReconnect();
    _strategy.reset();
    _reconnect('forceReconnect');
  }

  /// 按退避策略调度下一次重连。
  void scheduleReconnect() {
    if (_reconnectTimer != null) return;
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) return;

    final delay = _strategy.scheduleDelay();
    if (delay < 0) {
      _startBudgetRecoveryPolling();
      return;
    }

    _reconnectTimer = Timer(Duration(seconds: delay), () {
      _reconnectTimer = null;
      _strategy.onAttempt();
      _reconnect('schedule(backoff)');
    });
  }

  void cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stopBudgetRecoveryPolling();
  }

  /// 用户主动操作触发的重连：立即发起，**不重置退避预算**。
  void userPokeReconnect() {
    cancelReconnect();
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) {
      _log.warning('userPokeReconnect: isolate 未就绪，跳过');
      return;
    }
    _strategy.onAttempt();
    _reconnect('userPoke(业务请求)');
  }

  /// 取消重连并重置策略（供 dispose 路径调用）。
  void cancelAndReset() {
    cancelReconnect();
    _strategy.cancelGrace();
  }

  // ── 预算恢复轮询 ──

  void _startBudgetRecoveryPolling() {
    if (_budgetRecoveryTimer != null) return;
    _log.info('退避预算耗尽，启动 1min 轮询检测窗口重置');
    _budgetRecoveryTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_strategy.isBlocked) {
        _log.info('退避预算已恢复（窗口重置），自动调度重连');
        _stopBudgetRecoveryPolling();
        _strategy.reset();
        _reconnect('budgetRecovery');
      }
    });
  }

  void _stopBudgetRecoveryPolling() {
    _budgetRecoveryTimer?.cancel();
    _budgetRecoveryTimer = null;
  }

  // ── 私有 ──

  void _onNetworkRecovered() {
    _log.info('网络已恢复，取消退避定时器，立即重连');
    cancelReconnect();
    _reconnect('networkRecovered');
  }

  void _reconnect(String source) {
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) {
      _log.warning('_reconnect: isolate 已销毁，跳过（入口=$source）');
      return;
    }
    // 重连审计日志：统一出口串联"断连原因 → 本次重连"，供频繁重连诊断。
    // 断连原因来自 [ConnectionSnapshot.disconnectReason]（GrpcConnection 在
    // 收到 error/disconnected/fatal 事件时更新）；strategy 状态见
    // [ReconnectStrategy.detail]（retry/consecutive/hourly/inGrace/online）。
    _reconnectCount++;
    _log.info(
      '[重连审计] #$_reconnectCount 入口=$source '
      'host=${snap.host}:${snap.port} '
      '断连原因=${snap.disconnectReason ?? '无(主动重连)'} '
      'strategy=${_strategy.detail}',
    );
    // 建连 metadata 由 metadataFactory 同步生成（默认空 map）。服务端声明鉴权
    // 粒度是 per-request 而非 per-connection（建连 metadata 不做、也无计划做
    // token 校验），故默认实现不携带 token；token 仅由各业务请求经
    // Envelope.Request.metadata 携带（见 GrpcCodec._prepareAndSend）。若未来需
    // 连接级固定 metadata（如设备唯一 key），由 metadataFactory 统一注入，
    // 重连与首连共用同一工厂，避免从旧快照搬运过期值。工厂为同步签名，每次建连
    // 都会被调用，取值无需 await；性能约束与闭包捕获写法见 [ConnectMetadataFactory]
    // typedef 文档。本方法仍是 async 仅因从同步触发点（Timer / 网络恢复事件）
    // 发起且需 unawaited 不阻塞调用方，与 metadata 是否异步无关。
    final metadata = metadataFactory();
    _log.info(
      '发送 ConnectCommand: host=${snap.host}, port=${snap.port}, '
      'metadataKeys=${metadata.keys.toList()}',
    );
    snap.isolateSendPort!.send(
      ConnectCommand(host: snap.host!, port: snap.port, metadata: metadata),
    );
  }
}
