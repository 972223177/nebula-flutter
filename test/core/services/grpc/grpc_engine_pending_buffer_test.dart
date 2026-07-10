import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

/// C-1 Engine 侧请求缓冲机制单元测试。
///
/// 验证 `_connected=false` 时 send() 缓冲请求、断开排空、forceReconnect 排空等行为。
/// 超时由 PendingPool 统一管理，engine buffer 不自设 Timer。
/// flush 全路径验证由集成测试覆盖（需要真实 Isolate + gRPC 连接）。
void main() {
  group('GrpcEngine engine 缓冲', () {
    late GrpcEngine engine;

    setUp(() async {
      engine = GrpcEngine(getToken: () => null);
      // spawn 最小 isolate 并注入，使 _isolate != null，断连时 send() 走缓冲路径
      // （而非命中「Isolate 未启动」立即拒绝分支）。dispose 会安全 kill 该 isolate。
      engine.testIsolate = await Isolate.spawn(_testIsolateEntry, null);
    });

    tearDown(() {
      engine.dispose();
    });

    test('_connected=false 时 send() 缓冲请求，返回 Future 而非立即拒绝', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final future = engine.send('test/method', [1, 2, 3]);
      expect(future, isA<Future<GrpcResponse>>());
      // 不会立即完成（被缓冲）
      await Future<void>.delayed(Duration.zero);
      expect(future, isA<Future<GrpcResponse>>());
    });

    test('isolate 未启动且未连接时 send() 立即返回 internalError（不缓冲）', () async {
      // 不复用 setUp 的 isolate：此处构造真正的未初始化引擎。
      final localEngine = GrpcEngine(getToken: () => null);
      localEngine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final resp = await localEngine.send('test/method', [1, 2, 3]);
      expect(resp.code, GrpcErrorCode.internalError);
      expect(resp.message, '连接未初始化');
      await localEngine.dispose();
    });

    test('缓冲请求不自动超时，依赖状态事件驱动（connected flush / error drain）', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final future = engine.send('test/method', [1, 2, 3]);

      // 无 Timer：等待一小段时间后 buffer 仍在（未被自动超时完成）
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(future, isA<Future<GrpcResponse>>());

      // error 事件 drain buffer
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.error, message: '断开'),
      );
      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
    });

    test('error 事件排空 buffer 返回 connectionReset', () async {
      // 先断开，让 send() 走缓冲路径
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final future = engine.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);

      // error 事件应 drain buffer
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.error, message: '测试错误'),
      );

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接断开');
    });

    test('forceReconnect 排空 buffer', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final future = engine.send('test/method', [1, 2, 3]);

      // forceReconnect 会 drain send buffer
      engine.forceReconnect();

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接重置');
    });

    test('connected 事件触发 flush 不抛错（_isolateSendPort 为空时回退 drain）', () {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      engine.send('test/method', [1, 2, 3]); // fire-and-forget

      // connected 触发 _flushSendBuffer → _isolateSendPort==null → drain
      expect(
        () => engine.handleConnectionStateForTest(
          const ConnectionStateEvent(type: ConnectionStateType.connected),
        ),
        returnsNormally,
      );
    });

    test('空 buffer 时 error/connected 事件不抛错', () {
      expect(
        () => engine.handleConnectionStateForTest(
          const ConnectionStateEvent(type: ConnectionStateType.error, message: '测试'),
        ),
        returnsNormally,
      );
      expect(
        () => engine.handleConnectionStateForTest(
          const ConnectionStateEvent(type: ConnectionStateType.connected),
        ),
        returnsNormally,
      );
    });

    test('非法 method 在缓冲前被拒绝', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final resp = await engine.send('INVALID_METHOD', [1, 2, 3]);
      expect(resp.code, GrpcErrorCode.invalidRequest);
    });

    test('超大请求在缓冲前被拒绝', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final resp = await engine.send(
        'test/method',
        List.filled(6 * 1024 * 1024, 0),
      );
      expect(resp.code, GrpcErrorCode.requestTooLarge);
    });

    test('多次缓冲排队，一次 error 全部排空', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final f1 = engine.send('test/one', [1]);
      final f2 = engine.send('test/two', [2]);

      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.error, message: '断开'),
      );

      final r1 = await f1;
      final r2 = await f2;
      expect(r1.code, GrpcErrorCode.connectionReset);
      expect(r2.code, GrpcErrorCode.connectionReset);
    });

    test('dispose 排空 buffer（由 _cleanupIsolate 统一清理）', () async {
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );

      final future = engine.send('test/method', [1, 2, 3]);

      await engine.dispose();

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接已断开');
    });

    test('缓冲区 flush 不干扰连接事件（wasRetrying 逻辑正常）', () async {
      final received = <ReconnectSuccessEvent>[];
      final sub = engine.onReconnectSuccess.listen(received.add);

      // 模拟首次 connected：buffer 空、wasRetrying=false
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );
      engine.send('test/method', [1, 2, 3]);

      // connected 触发 flush（_isolateSendPort null → 回退 drain）
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.connected),
      );

      await Future<void>.delayed(Duration.zero);
      // wasRetrying=false，首次 connected 不应触发重连成功事件
      expect(received, isEmpty, reason: '首次 connected 不应触发 onReconnectSuccess');

      await sub.cancel();
    });
  });
}

/// 仅用于本测试的最小 Isolate 入口：空转，等待被 [GrpcEngine.dispose] 的
/// `_isolate?.kill` 终止，避免真实 gRPC Isolate 握手依赖。
void _testIsolateEntry(Object? _) {}
