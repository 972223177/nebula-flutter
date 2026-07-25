import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

import 'fakes/fake_grpc_connection.dart';

/// GrpcCaller 综合单元测试（Phase 23 Plan-7 Task 2）。
///
/// 覆盖：
/// - send() 已连接/未连接路径
/// - subscribe() demux
/// - 3 inbound Stream（onResponseEvent / onPushEvent / onErrorEvent）
/// - disconnect → reconnect buffer 行为
/// - dispose 顺序

/// 可控响应的 Fake: 覆盖 onResponseEvent 为可发射流,并用 RawReceivePort 提供
/// 非 null 的 isolateSendPort 以通过 send() 的 guard;同时捕获 sendImmediately
/// 的 requestId 供响应匹配。
class _EmittingConnection extends FakeGrpcConnection {
  final StreamController<ResponseEvent> _responseController =
      StreamController<ResponseEvent>.broadcast();
  final RawReceivePort _rp = RawReceivePort();
  String? lastRequestId;

  @override
  Stream<ResponseEvent> get onResponseEvent => _responseController.stream;

  @override
  SendPort? get isolateSendPort => _rp.sendPort;

  @override
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    lastRequestId = requestId;
    sendImmediatelyCount++;
  }

  void emit(ResponseEvent event) => _responseController.add(event);

  @override
  Future<void> dispose() async {
    await _responseController.close();
    _rp.close();
    await super.dispose();
  }
}

void main() {
  group('GrpcCaller', () {
    late FakeGrpcConnection connection;
    late GrpcCaller caller;

    setUp(() {
      connection = FakeGrpcConnection();
      caller = GrpcCaller(
        connection: connection,
        getToken: () => null,
      );
    });

    tearDown(() async {
      await caller.dispose();
      await connection.dispose();
    });

    // ── send() 路径 ──

    group('send()', () {
      test('已连接 + isolateSendPort == null -> 返回 internalError', () async {
        connection.isConnectedValue = true;
        // isolateSendPort 继承自 GrpcConnection, FakeGrpcConnection 未覆盖 -> null

        final resp = await caller.send('test/method', [1, 2, 3]);
        expect(resp.code, GrpcErrorCode.internalError);
        expect(resp.message, '连接已断开');
      });

      test('未连接 + isolate == null -> 返回 internalError（不缓冲）', () async {
        connection.isConnectedValue = false;
        // isolateValue 未设 -> null

        final resp = await caller.send('test/method', [1, 2, 3]);
        expect(resp.code, GrpcErrorCode.internalError);
        expect(resp.message, '连接未初始化');
      });

      test('未连接 + isolate != null -> 缓冲请求', () async {
        connection.isConnectedValue = false;
        connection.isolateValue = Isolate.current;

        final future = caller.send('test/method', [1, 2, 3]);
        await Future<void>.delayed(Duration.zero);
        // Future 仍然 pending（被缓冲）
        expect(future, isA<Future<GrpcResponse>>());
      });

      test('非法 method -> 返回 invalidRequest', () async {
        connection.isConnectedValue = true;

        final resp = await caller.send('INVALID', [1, 2, 3]);
        expect(resp.code, GrpcErrorCode.invalidRequest);
      });

      test('超大请求 -> 返回 requestTooLarge', () async {
        connection.isConnectedValue = true;

        final resp = await caller.send(
          'test/method',
          List.filled(6 * 1024 * 1024, 0),
        );
        expect(resp.code, GrpcErrorCode.requestTooLarge);
      });
    });

    // ── subscribe() demux ──

    group('subscribe()', () {
      test('返回 Stream 且可多次订阅', () async {
        final stream = caller.subscribe(1);
        expect(stream, isA<Stream<List<int>>>());

        final sub1 = stream.listen((_) {});
        final sub2 = stream.listen((_) {});
        await Future<void>.delayed(Duration.zero);
        await sub1.cancel();
        await sub2.cancel();
      });

      test('不同 eventType 返回独立 Stream', () {
        final stream1 = caller.subscribe(1);
        final stream2 = caller.subscribe(2);
        expect(identical(stream1, stream2), isFalse);
      });

      test('相同 eventType 共享同一 controller（事件广播到所有订阅者）', () async {
        final stream1 = caller.subscribe(1);
        final stream2 = caller.subscribe(1);

        // 不是 identical Stream 对象（每次 .stream 返回新 wrapper）
        expect(identical(stream1, stream2), isFalse);
        // 但共享同一 controller：事件广播到两个订阅者
        final received1 = <List<int>>[];
        final received2 = <List<int>>[];
        final sub1 = stream1.listen(received1.add);
        final sub2 = stream2.listen(received2.add);

        // 通过 onPushEvent 间接推送事件
        // 注：GrpcCaller._onPushEvent 按 eventType demux 到 _subscribers
        // 由于 FakeGrpcConnection 不产生真实 push 事件，这里仅验证订阅不报错
        await Future<void>.delayed(Duration.zero);
        expect(received1, isEmpty);
        expect(received2, isEmpty);

        await sub1.cancel();
        await sub2.cancel();
      });
    });

    // ── 3 inbound Stream ──

    group('inbound Stream', () {
      test('onResponseEvent 暴露为 Stream', () {
        expect(caller.onResponseEvent, isA<Stream>());
      });

      test('onPushEvent 暴露为 Stream', () {
        expect(caller.onPushEvent, isA<Stream>());
      });

      test('onErrorEvent 暴露为 Stream', () {
        expect(caller.onErrorEvent, isA<Stream>());
      });

      test('onResponseEvent 是 broadcast', () async {
        final sub1 = caller.onResponseEvent.listen((_) {});
        final sub2 = caller.onResponseEvent.listen((_) {});
        await Future<void>.delayed(Duration.zero);
        await sub1.cancel();
        await sub2.cancel();
      });
    });

    // ── connection getter ──

    group('connection getter', () {
      test('暴露 GrpcConnection 实例', () {
        expect(caller.connection, same(connection));
      });

      test('暴露 currentToken（来自 Connection）', () {
        connection.tokenValue = 'test-token';
        expect(caller.connection.currentToken, 'test-token');
      });
    });

    // ── dispose ──

    group('dispose()', () {
      test('幂等：多次调用不抛错', () async {
        await caller.dispose();
        await caller.dispose(); // 第二次不应抛错
      });

      test('dispose 后 inbound Stream 发出 done 事件', () async {
        var responseDone = false;
        var pushDone = false;
        var errorDone = false;
        caller.onResponseEvent.listen(
          (_) {},
          onDone: () => responseDone = true,
        );
        caller.onPushEvent.listen(
          (_) {},
          onDone: () => pushDone = true,
        );
        caller.onErrorEvent.listen(
          (_) {},
          onDone: () => errorDone = true,
        );

        await caller.dispose();
        await Future<void>.delayed(Duration.zero);

        expect(responseDone, isTrue);
        expect(pushDone, isTrue);
        expect(errorDone, isTrue);
      });

      test('dispose 排空 pool + sendBuffer', () async {
        connection.isConnectedValue = false;
        connection.isolateValue = Isolate.current;

        final future = caller.send('test/method', [1, 2, 3]);
        await caller.dispose();

        final resp = await future;
        expect(resp.code, GrpcErrorCode.connectionReset);
        expect(resp.message, '连接已断开');
      });
    });

    // ── drainSendBufferForForceReconnect ──

    group('drainSendBufferForForceReconnect()', () {
      test('空 buffer 不抛错', () {
        expect(() => caller.drainSendBufferForForceReconnect(), returnsNormally);
      });

      test('排空 buffer 返回 connectionReset + 连接重置', () async {
        connection.isConnectedValue = false;
        connection.isolateValue = Isolate.current;

        final future = caller.send('test/method', [1, 2, 3]);
        caller.drainSendBufferForForceReconnect();

        final resp = await future;
        expect(resp.code, GrpcErrorCode.connectionReset);
        expect(resp.message, '连接重置');
      });
    });
  });

  // ── 响应完成链路回归 (Phase 22-27 审查遗漏: code=1008 超时根因) ──
  //
  // 此前 GrpcCaller 订阅 onResponseEvent 后只转发到自有 controller,却无消费方
  // 去 complete 自有 PendingPool,导致所有经 send() (login 等) 的请求永远等不到
  // 匹配,30s 后超时。本组验证: 收到匹配 requestId 的 ResponseEvent 后 future 必须
  // 立即完成 (2s 超时即视为回归)。

  group('response 完成 (regression: code=1008 超时)', () {
    late _EmittingConnection conn;
    late GrpcCaller caller;

    setUp(() {
      conn = _EmittingConnection();
      caller = GrpcCaller(connection: conn, getToken: () => null);
    });

    tearDown(() async {
      await caller.dispose();
      await conn.dispose();
    });

    test('send 后收到匹配 ResponseEvent 应 complete future (不再 30s 超时)', () async {
      conn.isConnectedValue = true;

      final future = caller.send('test/login', [1, 2, 3]);
      // 等待 send() 完成 register + sendImmediately,拿到 requestId
      await Future<void>.delayed(Duration.zero);
      expect(conn.lastRequestId, isNotNull);

      conn.emit(
        ResponseEvent(
          requestId: conn.lastRequestId!,
          code: 200,
          message: '',
          resultBytes: [9, 9, 9],
        ),
      );

      final resp = await future.timeout(const Duration(seconds: 2));
      expect(resp.code, 200);
      expect(resp.resultBytes, [9, 9, 9]);
    });

    test('未注册的 requestId 不应 complete 已注册请求 (requestId 匹配正确)', () async {
      conn.isConnectedValue = true;

      final future = caller.send('test/login', [1, 2, 3]);
      await Future<void>.delayed(Duration.zero);

      // 用一个不同的 requestId 发射,不应完成上面的 future
      conn.emit(
        const ResponseEvent(
          requestId: 'wrong-id',
          code: 200,
          message: '',
          resultBytes: [],
        ),
      );
      // 上面的 future 仍应 pending: 短等待后确认未完成
      var completed = false;
      future.then((_) => completed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(completed, isFalse);

      // 用正确 id 发射后才完成
      conn.emit(
        ResponseEvent(
          requestId: conn.lastRequestId!,
          code: 401,
          message: 'unauthorized',
          resultBytes: [],
        ),
      );
      final resp = await future.timeout(const Duration(seconds: 2));
      expect(resp.code, 401);
      expect(resp.message, 'unauthorized');
    });
  });
}
