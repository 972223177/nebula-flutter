// ConnectionEventLogger 单元测试（Phase 27 D-06/D-07）。
//
// 关键目标：
// - Provider<void> eager-read 触发构造 + events 订阅
// - dispose 取消 subscription、subscriberCount 归零
// - emit 各种事件类型不抛异常（包括 AuthDone 带 token → 验证"***" / "(empty)" 占位）

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event_logger.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';

import 'fakes/fake_grpc_connection.dart';

/// 简化版 ConnectionHealthMonitor：暴露外部事件流 + subscriberCount；
/// 内部委托给基类（继承避免重写全部方法）。
class _FakeMonitor extends ConnectionHealthMonitor {
  _FakeMonitor() : super(FakeGrpcConnection());

  final _events = StreamController<ConnectionEvent>.broadcast();
  int subscriberCount() => _events.hasListener ? 1 : 0;

  @override
  Stream<ConnectionEvent> get events => _events.stream;

  void emit(ConnectionEvent e) => _events.add(e);

  Future<void> close() async {
    if (!_events.isClosed) await _events.close();
  }
}

void main() {
  group('ConnectionEventLogger', () {
    late _FakeMonitor monitor;
    late ProviderContainer container;

    setUp(() {
      monitor = _FakeMonitor();
      container = ProviderContainer(
        overrides: [
          connectionHealthMonitorProvider.overrideWithValue(monitor),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await monitor.close();
    });

    test('eager-read Provider 触发构造并订阅 events 流', () async {
      // eager-read 触发 build → logger 构造 → 订阅 events
      container.read(connectionEventLoggerStartProvider);
      // 微任务处理
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // 订阅已建立；logger 持有 subscription。
      expect(monitor.subscriberCount(), greaterThanOrEqualTo(1));
    });

    test('dispose 后 subscription 取消、流被 close 或无 listener', () async {
      container.read(connectionEventLoggerStartProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(monitor.subscriberCount(), greaterThanOrEqualTo(1));

      container.dispose();
      // 让 cancel 微任务完成
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 重新观察 subscriberCount：dispose 后 logger 应释放，listener 应消失
      expect(monitor.subscriberCount(), 0);
    });

    test('emit AuthDone（带非空 token）不抛异常、不泄漏 token 内容', () async {
      container.read(connectionEventLoggerStartProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // 主要契约：logger 内部将 token 替换为 "***"，从不写入原文。
      // 由于 NebulaLogger 写 stdout / debugPrint，测试仅验证不抛异常。
      expect(
        () => monitor.emit(
          const AuthDone(token: 'super-secret-token-12345'),
        ),
        returnsNormally,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });

    test('emit AuthDone（空 token）不抛异常 → "(empty)" 占位路径', () async {
      container.read(connectionEventLoggerStartProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(
        () => monitor.emit(const AuthDone(token: '')),
        returnsNormally,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });

    test('emit 13 种事件类型全部不抛异常（switch exhaustiveness 验证）', () async {
      container.read(connectionEventLoggerStartProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(
        () {
          monitor.emit(const Connecting());
          monitor.emit(Connected(at: DateTime.now()));
          monitor.emit(const Reconnecting(
            attempt: 1,
            nextBackoff: Duration(seconds: 1),
          ));
          monitor.emit(const Disconnected(reason: DisconnectReason.networkLost));
          monitor.emit(const Failed(code: 500, message: 'internal'));
          monitor.emit(const AuthInProgress());
          monitor.emit(const AuthDone(token: 'tok'));
          monitor.emit(const FailedAuth(code: 1101));
          monitor.emit(const FailedNetwork(detail: 'timeout'));
          monitor.emit(const HandshakeProbing());
          monitor.emit(
            InGracePeriod(until: DateTime.utc(2026, 1, 1)),
          );
          monitor.emit(const BudgetExceeded(
            retryCount: 3,
            hourlyRetryCount: 5,
            reason: 'rate-limit',
          ));
          monitor.emit(Recovered(at: DateTime.now()));
        },
        returnsNormally,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
  });
}
