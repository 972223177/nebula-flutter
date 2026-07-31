import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';

/// 连接事件结构化日志记录器（Phase 27 D-06/D-07）。
///
/// 纯副作用 [Provider<void>]，订阅 [connectionHealthMonitorProvider.events] 流，
/// 将每个 [ConnectionEvent] 转为结构化日志写入 [NebulaLogger.info]。
///
/// 日志格式：
/// ```
/// [ConnectionEvent] {type: connected, timestamp: 2026-07-24T12:34:56,
///   health: {latency: 45ms, score: 95, reconnect: 0}}
/// ```
///
/// debug 级别额外记录完整 health 快照（10 字段 toString）。
///
/// 在 [app_init.dart] 中 eager-read [connectionEventLoggerStartProvider] 初始化。
class ConnectionEventLogger {
  static final _log = const NebulaLogger('ConnectionEvent');

  final ConnectionHealthMonitor _monitor;
  StreamSubscription<ConnectionEvent>? _eventSub;

  ConnectionEventLogger(this._monitor) {
    _eventSub = _monitor.events.listen(_handleEvent);
    _log.info('ConnectionEventLogger 已启动，订阅 events 流');
  }

  void _handleEvent(ConnectionEvent event) {
    final health = _monitor.currentHealth;
    final timestamp = DateTime.now().toIso8601String();
    final healthSummary =
        '{latency: ${health.latency.inMilliseconds}ms, '
        'score: ${health.healthScore}, '
        'reconnect: ${health.reconnectCount}}';

    final (eventName, extra) = _extractEventInfo(event);

    _log.info(
      '[ConnectionEvent] {type: $eventName, timestamp: $timestamp, '
      'health: $healthSummary$extra}',
    );
    _log.debug('Health snapshot: $health');
  }

  /// 从 ConnectionEvent 提取事件名称 + 关键字段。
  (String, String) _extractEventInfo(ConnectionEvent event) {
    return switch (event) {
      Connecting() => ('connecting', ''),
      Connected(:final at) => ('connected', ', at: $at'),
      Reconnecting(:final attempt, :final nextBackoff) => (
        'reconnecting',
        ', attempt: $attempt, nextBackoff: ${nextBackoff}s',
      ),
      Disconnected(:final reason) => ('disconnected', ', reason: $reason'),
      Failed(:final code, :final message) => (
        'failed',
        ', code: $code, message: $message',
      ),
      AuthInProgress() => ('authInProgress', ''),
      AuthDone(:final token) => (
        'authDone',
        ', token: ${token.isEmpty ? "(empty)" : "***"}',
      ),
      FailedAuth(:final code) => ('failedAuth', ', code: $code'),
      FailedNetwork(:final detail) => ('failedNetwork', ', detail: $detail'),
      HandshakeProbing() => ('handshakeProbing', ''),
      InGracePeriod() => ('inGracePeriod', ''),
      BudgetExceeded(
        :final retryCount,
        :final hourlyRetryCount,
        :final reason,
      ) =>
        (
          'budgetExceeded',
          ', retryCount: $retryCount, hourly: $hourlyRetryCount, reason: $reason',
        ),
      Recovered(:final at) => ('recovered', ', at: $at'),
    };
  }

  Future<void> dispose() async {
    await _eventSub?.cancel();
    _eventSub = null;
    _log.info('ConnectionEventLogger 已释放');
  }
}

// ignore: unintended_html_in_doc_comment
/// 触发 [ConnectionEventLogger] 启动的副作用 Provider（D-07: Provider<void>）。
///
/// 在 `app_init.dart` 中 eager-read：
/// ```dart
/// _container.read(connectionEventLoggerStartProvider);
/// ```
final connectionEventLoggerStartProvider = Provider<void>((ref) {
  final monitor = ref.watch(connectionHealthMonitorProvider);
  final logger = ConnectionEventLogger(monitor);
  ref.onDispose(logger.dispose);
});
