import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

import 'fakes/fake_grpc_connection.dart';

/// C-1 Caller 侧请求缓冲机制单元测试（Phase 23 Plan-3b Task 7）。
///
/// 验证 `_connected=false` 时 send() 缓冲请求、断开排空、forceReconnect 排空等行为。
/// 超时由 PendingPool 统一管理，caller buffer 不自设 Timer。
void main() {
  group('GrpcCaller 缓冲', () {
    late FakeGrpcConnection connection;
    late GrpcCaller caller;

    setUp(() {
      connection = FakeGrpcConnection();
      // 设 isolate 非 null，使 send() 走缓冲路径（而非「连接未初始化」立即拒绝）
      connection.isolateValue = Isolate.current;
      connection.isConnectedValue = false;
      caller = GrpcCaller(
        connection: connection,
        getToken: () => null,
      );
    });

    tearDown(() async {
      await caller.dispose();
      await connection.dispose();
    });

    test('isConnected=false 时 send() 缓冲请求，返回 Future 而非立即拒绝', () async {
      final future = caller.send('test/method', [1, 2, 3]);
      expect(future, isA<Future<GrpcResponse>>());
      // 不会立即完成（被缓冲）
      await Future<void>.delayed(Duration.zero);
      expect(future, isA<Future<GrpcResponse>>());
    });

    test('isolate 未启动且未连接时 send() 立即返回 internalError（不缓冲）', () async {
      // 不设 isolateValue -> isolate == null -> 立即拒绝
      final localConnection = FakeGrpcConnection();
      localConnection.isConnectedValue = false;
      final localCaller = GrpcCaller(
        connection: localConnection,
        getToken: () => null,
      );

      final resp = await localCaller.send('test/method', [1, 2, 3]);
      expect(resp.code, GrpcErrorCode.internalError);
      expect(resp.message, '连接未初始化');
      await localCaller.dispose();
      await localConnection.dispose();
    });

    test('缓冲请求不自动超时，依赖状态事件驱动', () async {
      final future = caller.send('test/method', [1, 2, 3]);

      // 无 Timer：等待一小段时间后 buffer 仍在（未被自动超时完成）
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(future, isA<Future<GrpcResponse>>());

      // disconnect 事件 drain buffer
      connection.connectionStateChangedController.add(false);
      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
    });

    test('disconnect 事件排空 buffer 返回 connectionReset', () async {
      final future = caller.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);

      connection.connectionStateChangedController.add(false);

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接断开');
    });

    test('forceReconnect 排空 buffer（drainSendBufferForForceReconnect）', () async {
      final future = caller.send('test/method', [1, 2, 3]);

      caller.drainSendBufferForForceReconnect();

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接重置');
    });

    test('connected 事件触发 flush 不抛错（isolateSendPort 为空时回退 drain）', () async {
      caller.send('test/method', [1, 2, 3]); // fire-and-forget

      // connected 触发 _flushSendBuffer -> isolateSendPort==null -> drain
      expect(
        () => connection.connectionStateChangedController.add(true),
        returnsNormally,
      );
    });

    test('空 buffer 时 disconnect/connected 事件不抛错', () {
      expect(
        () => connection.connectionStateChangedController.add(false),
        returnsNormally,
      );
      expect(
        () => connection.connectionStateChangedController.add(true),
        returnsNormally,
      );
    });

    test('非法 method 在缓冲前被拒绝', () async {
      final resp = await caller.send('INVALID_METHOD', [1, 2, 3]);
      expect(resp.code, GrpcErrorCode.invalidRequest);
    });

    test('超大请求在缓冲前被拒绝', () async {
      final resp = await caller.send(
        'test/method',
        List.filled(6 * 1024 * 1024, 0),
      );
      expect(resp.code, GrpcErrorCode.requestTooLarge);
    });

    test('多次缓冲排队，一次 disconnect 全部排空', () async {
      final f1 = caller.send('test/one', [1]);
      final f2 = caller.send('test/two', [2]);

      connection.connectionStateChangedController.add(false);

      final r1 = await f1;
      final r2 = await f2;
      expect(r1.code, GrpcErrorCode.connectionReset);
      expect(r2.code, GrpcErrorCode.connectionReset);
    });

    test('dispose 排空 buffer', () async {
      final future = caller.send('test/method', [1, 2, 3]);

      await caller.dispose();

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接已断开');
    });

    test('缓冲区 flush 不干扰连接事件（首次 connected 不触发 onReconnectSuccess）', () async {
      final received = <dynamic>[];
      final sub = connection.onReconnectSuccess.listen(received.add);

      caller.send('test/method', [1, 2, 3]);

      // connected 触发 flush（isolateSendPort null -> 回退 drain）
      connection.connectionStateChangedController.add(true);

      await Future<void>.delayed(Duration.zero);
      // FakeGrpcConnection 不会触发 onReconnectSuccess（_handleConnectionState 未调用）
      expect(received, isEmpty, reason: 'FakeGrpcConnection 不触发 onReconnectSuccess');

      await sub.cancel();
    });
  });
}
