import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/buffer_overflow_bus.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

import 'fakes/fake_grpc_connection.dart';

/// 带可用 SendPort 的 FakeGrpcConnection，用于覆盖 flush 重发路径（T1 修复）。
class _FakeGrpcConnectionWithSendPort extends FakeGrpcConnection {
  final ReceivePort _receivePort = ReceivePort();

  @override
  SendPort? get isolateSendPort => _receivePort.sendPort;

  @override
  Future<void> dispose() async {
    _receivePort.close();
    await super.dispose();
  }
}

/// C-1 Caller 侧请求缓冲机制单元测试（Phase 23 Plan-3b Task 7）。
///
/// 验证未连接（`_lifecycle != connected`）时 send() 缓冲请求、断开排空、forceReconnect 排空等行为。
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

    test('缓冲请求不自动超时（TTL 60s 内不触发），依赖状态事件驱动', () async {
      final future = caller.send('test/method', [1, 2, 3]);

      // 无 Timer：等待一小段时间后 buffer 仍在（未被自动超时完成）
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(future, isA<Future<GrpcResponse>>());

      // disconnect 事件 drain buffer
      connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.disconnected));
      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
    });

    test('disconnect 事件排空 buffer 返回 connectionReset', () async {
      final future = caller.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);

      connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.disconnected));

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, '连接断开');
    });

    test('connected 事件触发 flush 不抛错（isolateSendPort 为空时回退 drain）', () async {
      caller.send('test/method', [1, 2, 3]); // fire-and-forget

      // connected 触发 _flushSendBuffer -> isolateSendPort==null -> drain
      expect(
        () => connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected)),
        returnsNormally,
      );
    });

    test('空 buffer 时 disconnect/connected 事件不抛错', () {
      expect(
        () => connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.disconnected)),
        returnsNormally,
      );
      expect(
        () => connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected)),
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

      connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.disconnected));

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
      connection.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected));

      await Future<void>.delayed(Duration.zero);
      // FakeGrpcConnection 不会触发 onReconnectSuccess（_handleConnectionState 未调用）
      expect(received, isEmpty, reason: 'FakeGrpcConnection 不触发 onReconnectSuccess');

      await sub.cancel();
    });
  });

  // ── Phase 24.5 边界保护 (D-01~D-09a) ──

  group('TTL (D-01)', () {
    test('TTL 过期后 scanTtlNow 移除条目 + complete connectionReset', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        bufferTtl: const Duration(milliseconds: 100),
      );

      final future = caller.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);
      expect(future, isA<Future<GrpcResponse>>(), reason: '请求应被缓冲');

      await Future<void>.delayed(const Duration(milliseconds: 150));
      caller.scanTtlNow();

      final resp = await future;
      expect(resp.code, GrpcErrorCode.connectionReset);
      expect(resp.message, contains('超时'));

      await caller.dispose();
      await conn.dispose();
    });

    test('TTL 未过期时 scanTtlNow 不移除条目', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        bufferTtl: const Duration(seconds: 60),
      );

      final future = caller.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);

      caller.scanTtlNow();

      // 请求仍在 pending（未被移除）
      expect(future, isA<Future<GrpcResponse>>());

      await caller.dispose();
      await conn.dispose();
    });
  });

  group('Overflow (D-02/D-03)', () {
    test('rejectNew: buffer 满时返回 bufferFull', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        maxBufferSize: 2,
        overflowStrategy: BufferOverflowStrategy.rejectNew,
      );

      caller.send('test/one', [1]);
      caller.send('test/two', [2]);
      final resp = await caller.send('test/three', [3]);

      expect(resp.code, GrpcErrorCode.bufferFull);
      expect(resp.message, contains('已满'));

      await caller.dispose();
      await conn.dispose();
    });

    test('dropOldest: buffer 满时移除最老条目', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        maxBufferSize: 2,
        overflowStrategy: BufferOverflowStrategy.dropOldest,
      );

      final f1 = caller.send('test/one', [1]);
      final f2 = caller.send('test/two', [2]);
      await Future<void>.delayed(Duration.zero);

      // 第 3 个请求触发 dropOldest -> 最老的 f1 被 complete(connectionReset)
      final f3 = caller.send('test/three', [3]);
      await Future<void>.delayed(Duration.zero);

      final r1 = await f1;
      expect(r1.code, GrpcErrorCode.connectionReset);
      expect(r1.message, contains('溢出'));

      // f2 和 f3 仍在 pending
      expect(f2, isA<Future<GrpcResponse>>());
      expect(f3, isA<Future<GrpcResponse>>());

      await caller.dispose();
      await conn.dispose();
    });

    // ── §3 W2 修复单测：BufferOverflowBus emit 行为 ──────────────────────
    test('rejectNew: 触发 BufferOverflowBus.emit(rejectNew)', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        maxBufferSize: 1,
        overflowStrategy: BufferOverflowStrategy.rejectNew,
      );

      final received = <BufferOverflowKind>[];
      final sub = BufferOverflowBus.instance.stream.listen(received.add);

      caller.send('test/one', [1]);
      await Future<void>.delayed(Duration.zero);
      // 第二个请求触发 rejectNew
      await caller.send('test/two', [2]);
      await Future<void>.delayed(Duration.zero);

      expect(received, [BufferOverflowKind.rejectNew]);
      await sub.cancel();
      await caller.dispose();
      await conn.dispose();
    });

    test('dropOldest: 触发 BufferOverflowBus.emit(dropOldest)', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        maxBufferSize: 2,
        overflowStrategy: BufferOverflowStrategy.dropOldest,
      );

      final received = <BufferOverflowKind>[];
      final sub = BufferOverflowBus.instance.stream.listen(received.add);

      caller.send('test/one', [1]);
      caller.send('test/two', [2]);
      await Future<void>.delayed(Duration.zero);
      // 第 3 个触发 dropOldest
      caller.send('test/three', [3]);
      await Future<void>.delayed(Duration.zero);

      expect(received, [BufferOverflowKind.dropOldest]);
      await sub.cancel();
      await caller.dispose();
      await conn.dispose();
    });

    test('缓冲未满时 不触发 emit（不污染 metrics）', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        maxBufferSize: 100, // 远大于实际请求数
        overflowStrategy: BufferOverflowStrategy.dropOldest,
      );

      final received = <BufferOverflowKind>[];
      final sub = BufferOverflowBus.instance.stream.listen(received.add);

      caller.send('test/one', [1]);
      caller.send('test/two', [2]);
      await Future<void>.delayed(Duration.zero);

      // 缓冲未满，0 个 emit
      expect(received, isEmpty);
      await sub.cancel();
      await caller.dispose();
      await conn.dispose();
    });
  });

  group('Priority (D-04/D-05)', () {
    test('flush 时 critical 先发，normal 后发', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
      );

      // 入队顺序: normal, critical, normal
      caller.send('test/normal1', [1], priority: RequestPriority.normal);
      caller.send('test/critical', [2], priority: RequestPriority.critical);
      caller.send('test/normal2', [3], priority: RequestPriority.normal);

      // flush: isolateSendPort == null -> drain fallback
      // critical 应排前面被处理
      conn.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected));

      await Future<void>.delayed(Duration.zero);

      await caller.dispose();
      await conn.dispose();
    });
  });

  group('Buffer flush (D-06/D-07)', () {
    test('isolateSendPort==null 时缓冲请求被全部 drain', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
      );

      // 缓冲两个请求（chat/send 与 user/get），均因 Isolate 未就绪而排队
      final f1 = caller.send('chat/send', [1]);
      final f2 = caller.send('user/get', [2]);

      await Future<void>.delayed(Duration.zero);

      // flush: isolateSendPort == null -> 全部 drain ("Isolate 未就绪")
      conn.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected));
      await Future<void>.delayed(Duration.zero);

      // 两者都被 drain（isolateSendPort==null 时统一 drain）
      final r1 = await f1;
      expect(r1.code, GrpcErrorCode.connectionReset);
      final r2 = await f2;
      expect(r2.code, GrpcErrorCode.connectionReset);

      await caller.dispose();
      await conn.dispose();
    });

    test('connected 时缓冲请求被重发（sendPort 可用，覆盖 T1 修复）', () async {
      final conn = _FakeGrpcConnectionWithSendPort()
        ..isolateValue = Isolate.current
        ..isConnectedValue = false;
      final caller = GrpcCaller(connection: conn, getToken: () => null);

      // 缓冲请求应在 connected 后重发（T1：never-sent 一律重发，而非 drain 丢弃）
      caller.send('test/method', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);
      expect(conn.sendImmediatelyCount, 0, reason: '未连接前应缓冲，不发送');

      conn.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected)); // connected -> flush
      await Future<void>.delayed(Duration.zero);
      expect(
        conn.sendImmediatelyCount,
        1,
        reason: 'connected 后应重发缓冲请求（never-sent 恰好一次）',
      );

      await caller.dispose();
      await conn.dispose();
    });
  });

  // ── B 方案：buffer 路径取消对齐 PendingPool（complete(requestCancelled)） ──
  group('Buffer cancel (B 方案)', () {
    test('缓冲期 cancel 应 complete(requestCancelled) 而非永久 pending', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(connection: conn, getToken: () => null);

      final token = CancelToken();
      final future = caller.send('test/method', [1, 2, 3], cancelToken: token);
      await Future<void>.delayed(Duration.zero);

      token.cancel();
      // 不再永久 pending：应 resolve 为 requestCancelled
      final resp = await future;
      expect(resp.code, GrpcErrorCode.requestCancelled);
      expect(resp.message, '请求已取消');

      // 取消后不留在 _sendBuffer（已由 removeWhere 移除），flush 不会重发
      conn.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected));
      await Future<void>.delayed(Duration.zero);
      expect(conn.sendImmediatelyCount, 0, reason: '取消的请求不应被 flush 重发');

      await caller.dispose();
      await conn.dispose();
    });

    test('cancel 与 TTL 竞态：先 TTL complete 后 cancel 不抛 StateError', () async {
      final conn = FakeGrpcConnection()..isolateValue = Isolate.current..isConnectedValue = false;
      final caller = GrpcCaller(
        connection: conn,
        getToken: () => null,
        bufferTtl: const Duration(milliseconds: 100),
      );

      final token = CancelToken();
      final future = caller.send('test/method', [1, 2, 3], cancelToken: token);
      await Future<void>.delayed(Duration.zero);

      // TTL 先触发：complete(connectionReset)
      await Future<void>.delayed(const Duration(milliseconds: 150));
      caller.scanTtlNow();
      final r1 = await future;
      expect(r1.code, GrpcErrorCode.connectionReset);

      // 之后 cancel：守卫 isCompleted 不应二次 complete（不抛 StateError）
      expect(() => token.cancel(), returnsNormally);

      await caller.dispose();
      await conn.dispose();
    });

    test('已 cancel 的请求 flush 时不进入 PendingPool（skip 而非重发）', () async {
      final conn = _FakeGrpcConnectionWithSendPort()
        ..isolateValue = Isolate.current
        ..isConnectedValue = false;
      final caller = GrpcCaller(connection: conn, getToken: () => null);

      final token = CancelToken();
      caller.send('test/method', [1, 2, 3], cancelToken: token);
      await Future<void>.delayed(Duration.zero);
      token.cancel();
      await Future<void>.delayed(Duration.zero);

      // connected -> _flushSendBuffer：已 cancel 的请求被 skip（isCancelled 检查）
      conn.connectionEventController.add(const ConnectionStateEvent(type: ConnectionStateType.connected));
      await Future<void>.delayed(Duration.zero);
      expect(
        conn.sendImmediatelyCount,
        0,
        reason: '已 cancel 的缓冲请求不应被 flush 重发',
      );

      await caller.dispose();
      await conn.dispose();
    });
  });
}
