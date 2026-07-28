import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';

void main() {
  group('ConnectionConfig', () {
    test('重连/退避/熔断参数应符约定', () {
      expect(ConnectionConfig.graceDuration, const Duration(seconds: 5));
      expect(ConnectionConfig.maxRetriesPerHour, 10);
      expect(ConnectionConfig.fatalThreshold, 10);
      expect(ConnectionConfig.backoffMinSeconds, 1);
      expect(ConnectionConfig.backoffMaxSeconds, 30);
    });

    test('心跳/PONG 参数应符约定', () {
      expect(ConnectionConfig.heartbeatMin, const Duration(seconds: 30));
      expect(ConnectionConfig.heartbeatMax, const Duration(seconds: 60));
      expect(ConnectionConfig.pongTimeout, const Duration(seconds: 8));
    });

    test('发送缓冲参数应符约定', () {
      expect(ConnectionConfig.maxBufferSize, 1000);
      expect(ConnectionConfig.bufferTtl, const Duration(seconds: 60));
    });

    test('PendingPool 超时参数应符约定', () {
      expect(ConnectionConfig.requestTimeout, const Duration(seconds: 30));
      expect(ConnectionConfig.lateResponseWindow, const Duration(seconds: 30));
    });

    test('补偿步骤共享参数应符约定（消除 feature 层重复定义）', () {
      expect(ConnectionConfig.pullConcurrency, 5);
      expect(ConnectionConfig.stepTimeout, const Duration(seconds: 15));
    });
  });
}
