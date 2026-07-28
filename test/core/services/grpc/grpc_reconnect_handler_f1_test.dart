import 'dart:isolate';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_reconnect_handler.dart';
import 'package:nebula_flutter/core/services/grpc/pending_pool.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_strategy.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// F1 回归测试：`userPokeReconnect()` 不得重置退避预算。
///
/// 旧实现 `send()` 断连分支调 `strategy.reset()` 清零 `consecutiveFailures` /
/// `_timestamps`，使 `isBlocked`（连续 10 次 fatal / 每小时 10 次）熔断保护被绕过
/// --死网络下用户持续操作会反复 reset，永远到不了熔断阈值，重连风暴保护形同虚设。
///
/// 修复后改用 `userPokeReconnect()`：不调 `reset()`，仅 `onAttempt()` +1，
/// 与自动 timer 重连的计数语义一致。
void main() {
  group('GrpcReconnectHandler.userPokeReconnect (F1)', () {
    late ReconnectStrategy strategy;
    late GrpcReconnectHandler handler;
    late RawReceivePort receivePort;

    setUp(() {
      strategy = ReconnectStrategy(random: Random(42));
      receivePort = RawReceivePort((_) {}); // 吞掉 ConnectCommand
      handler = GrpcReconnectHandler(
        log: const NebulaLogger('test'),
        strategy: strategy,
        pool: PendingPool(),
        sendBuffer: <BufferedRequest>[],
        getSnapshot: () => ConnectionSnapshot(
          isolate: Isolate.current,
          isolateSendPort: receivePort.sendPort,
          host: 'localhost',
          port: 9090,
          token: 'token',
        ),
      );
    });

    tearDown(() {
      receivePort.close();
    });

    test('userPokeReconnect 保留退避预算不重置（isBlocked 达阈值）', () {
      // 预设 9 次尝试，未达阈值（10）
      for (var i = 0; i < 9; i++) {
        strategy.onAttempt();
      }
      expect(strategy.isBlocked, isFalse, reason: '9 次未达阈值');

      handler.userPokeReconnect();

      // F1 核心：不调 reset()，onAttempt() 使计数达 10 -> isBlocked = true
      // 旧 bug：若调 reset()，计数清零 -> isBlocked = false
      expect(strategy.isBlocked, isTrue,
          reason: 'userPokeReconnect 应保留计数并 +1 达阈值，不重置');
    });

    test('isolate 未就绪时 userPokeReconnect 不计数', () {
      final noIsolateHandler = GrpcReconnectHandler(
        log: const NebulaLogger('test'),
        strategy: strategy,
        pool: PendingPool(),
        sendBuffer: <BufferedRequest>[],
        getSnapshot: () => const ConnectionSnapshot(
          isolate: null,
          isolateSendPort: null,
          host: 'localhost',
          port: 9090,
          token: 'token',
        ),
      );

      noIsolateHandler.userPokeReconnect();

      expect(strategy.isBlocked, isFalse,
          reason: 'isolate 未就绪应 early return，不调 onAttempt');
    });

    test('对照：strategy.reset() 会清零计数使 isBlocked 失效（旧 bug 根因）', () {
      for (var i = 0; i < 10; i++) {
        strategy.onAttempt();
      }
      expect(strategy.isBlocked, isTrue);

      strategy.reset();

      expect(strategy.isBlocked, isFalse,
          reason: 'reset 清零 consecutiveFailures / _timestamps -- '
              '这正是旧 send() 调 reset() 绕过熔断的根因');
    });
  });
}
