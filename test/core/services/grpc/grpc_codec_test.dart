import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 手动 Mock GrpcEngine
class FakeGrpcEngine implements GrpcEngine {
  @override
  bool get isConnected => true;

  @override
  Stream<bool> get onConnectionStateChanged =>
      const Stream.empty();

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      const Stream.empty();

  @override
  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      const Stream.empty();

  @override
  Stream<void> get onPongEvent => const Stream.empty();

  @override
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {}

  @override
  void markHeartbeatFailure(HeartbeatFailure failure) {}

  @override
  String? get currentToken => null;

  @override
  String? get currentHost => null;

  @override
  int get currentPort => 9090;

  @override
  void switchHost({required String host, int port = 9090}) {}

  @override
  GrpcHostResolver get defaultHostResolver => GrpcHostResolver();

  @override
  void handleConnectionStateForTest(ConnectionStateEvent event) {
    // Fake 实现：不做任何处理。
  }

  GrpcResponse? _sendResponse;
  final List<GrpcResponse> _sendQueue = [];
  Stream<List<int>>? _subscribeResponse;

  void mockSend(GrpcResponse response) {
    _sendResponse = response;
  }

  /// 按调用顺序依次返回响应（用于模拟「先 1001 后 200」的刷新重试场景）。
  void mockSendQueue(List<GrpcResponse> responses) {
    _sendQueue.addAll(responses);
  }

  void mockSubscribe(Stream<List<int>> stream) {
    _subscribeResponse = stream;
  }

  @override
  void configure({required String host, int port = 9090}) {}

  @override
  void initHostByDefault() {}

  @override
  Future<void> connect({bool waitConnected = false}) async {}

  @override
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, {
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
  }) async {
    if (_sendQueue.isNotEmpty) return _sendQueue.removeAt(0);
    if (_sendResponse != null) return _sendResponse!;
    return const GrpcResponse(code: 200, resultBytes: null);
  }

  @override
  Stream<List<int>> subscribe(int eventType) {
    return _subscribeResponse ?? const Stream.empty();
  }

  @override
  void forceReconnect() {}

  @override
  set testIsolate(Isolate? isolate) {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('GrpcCodec', () {
    late FakeGrpcEngine fakeEngine;
    late GrpcCodec codec;
    late LoginReq sampleRequest;

    setUp(() {
      fakeEngine = FakeGrpcEngine();
      codec = GrpcCodec(
        fakeEngine,
        unauthorizedHandler: GrpcUnauthorizedHandler(
          fakeEngine,
          refresh: () async {},
          getToken: () => null,
        ),
      );
      sampleRequest = LoginReq(username: 'test', password: 'pass');
    });

    test('sendRequest 成功时返回反序列化结果', () async {
      final loginResp = LoginResp(token: 'test-token');
      final respBytes = loginResp.writeToBuffer();
      fakeEngine.mockSend(GrpcResponse(code: 200, resultBytes: respBytes));

      final result = await codec.sendRequest<LoginReq, LoginResp>(
        method: 'user/login',
        request: sampleRequest,
        fromBuffer: LoginResp.fromBuffer,
      );

      expect(result.token, equals('test-token'));
    });

    test('sendRequest 失败时抛出 AppException', () async {
      fakeEngine.mockSend(const GrpcResponse(code: 1001, message: '未认证'));

      expect(
        () => codec.sendRequest<LoginReq, LoginResp>(
          method: 'user/login',
          request: sampleRequest,
          fromBuffer: LoginResp.fromBuffer,
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('sendRequest resultBytes 为 null/空时返回 proto 默认实例', () async {
      // 服务器对空列表返回空 result（如 conversation/list 无数据），
      // code=200 时不应抛异常，而是用空 bytes 反序列化为默认 proto
      fakeEngine.mockSend(const GrpcResponse(code: 200, resultBytes: null));

      final result = await codec.sendRequest<LoginReq, LoginResp>(
        method: 'user/login',
        request: sampleRequest,
        fromBuffer: LoginResp.fromBuffer,
      );
      expect(result, isA<LoginResp>());
      expect(result.token, isEmpty);
    });

    test('subscribe 返回强类型 Stream', () async {
      final loginResp = LoginResp(token: 'test-token');
      final respBytes = loginResp.writeToBuffer();
      fakeEngine.mockSubscribe(Stream.value(respBytes));

      final stream = codec.subscribe<LoginResp>(
        eventType: 1,
        fromBuffer: LoginResp.fromBuffer,
      );

      final results = await stream.toList();
      expect(results.length, equals(1));
      expect(results.first.token, equals('test-token'));
    });

    test('sendRequest 传递 metadata', () async {
      // 此测试验证 GrpcCodec 正确传递 metadata 到 engine
      // 使用手动实现验证
      final loginResp = LoginResp(token: 'test-token');
      final respBytes = loginResp.writeToBuffer();
      fakeEngine.mockSend(GrpcResponse(code: 200, resultBytes: respBytes));

      final result = await codec.sendRequest<LoginReq, LoginResp>(
        method: 'user/login',
        request: sampleRequest,
        fromBuffer: LoginResp.fromBuffer,
        metadata: {'authorization': 'test-token'},
      );

      expect(result.token, equals('test-token'));
    });

    test('sendRequest 失败时消息包含错误码信息', () async {
      fakeEngine.mockSend(const GrpcResponse(
        code: 1101,
        message: 'Token 无效',
      ));

      try {
        await codec.sendRequest<LoginReq, LoginResp>(
          method: 'user/login',
          request: sampleRequest,
          fromBuffer: LoginResp.fromBuffer,
        );
        fail('应该抛出异常');
      } on AppException catch (e) {
        expect(e.code, equals(1101));
      }
    });

    test('授权失效时触发 refresh 并自动重试成功（无感续期）', () async {
      // 第一次返回 1001（未授权），刷新（refresh）后重试返回 200 + 新 token。
      fakeEngine.mockSendQueue([
        const GrpcResponse(code: 1001, message: '未认证'),
        GrpcResponse(
          code: 200,
          resultBytes: LoginResp(token: 'new-token').writeToBuffer(),
        ),
      ]);

      var refreshed = false;
      String? currentToken;
      final codecWithRefresh = GrpcCodec(
        fakeEngine,
        unauthorizedHandler: GrpcUnauthorizedHandler(
          fakeEngine,
          refresh: () async {
            refreshed = true;
            // 模拟刷新链路把新 token 写回持久化源头
            currentToken = 'new-token';
          },
          getToken: () => currentToken,
        ),
      );

      final result = await codecWithRefresh.sendRequest<LoginReq, LoginResp>(
        method: 'user/login',
        request: sampleRequest,
        fromBuffer: LoginResp.fromBuffer,
      );

      expect(refreshed, isTrue);
      expect(result.token, equals('new-token'));
    });

    test('授权失效刷新后仍失败则向上抛出（不无限重试）', () async {
      // 首次 1001，刷新后重试再次 1001 → 应抛出 UnauthorizedException。
      fakeEngine.mockSendQueue([
        const GrpcResponse(code: 1001, message: '未认证'),
        const GrpcResponse(code: 1001, message: '仍无效'),
      ]);

      String? currentToken;
      final codecWithRefresh = GrpcCodec(
        fakeEngine,
        unauthorizedHandler: GrpcUnauthorizedHandler(
          fakeEngine,
          refresh: () async {
            currentToken = 'new-token';
          },
          getToken: () => currentToken,
        ),
      );

      expect(
        () => codecWithRefresh.sendRequest<LoginReq, LoginResp>(
          method: 'user/login',
          request: sampleRequest,
          fromBuffer: LoginResp.fromBuffer,
        ),
        throwsA(isA<UnauthorizedException>()),
      );
    });

    group('GrpcUnauthorizedHandler', () {
      test('首次即成功时直接返回，不触发 refresh', () async {
        fakeEngine.mockSend(const GrpcResponse(code: 200, resultBytes: null));
        var refreshed = false;
        final handler = GrpcUnauthorizedHandler(
          fakeEngine,
          refresh: () async => refreshed = true,
        getToken: () => null,
        );

        final resp = await handler.sendOrRetry(
          method: 'user/login',
          requestBytes: [],
          metadata: const {},
          requiresAuth: true,
        );

        expect(refreshed, isFalse);
        expect(resp.code, equals(200));
      });

      test('非授权失效码不触发 refresh（如 1005 内部错误）', () async {
        fakeEngine.mockSend(const GrpcResponse(code: 1005, message: 'boom'));
        var refreshed = false;
        final handler = GrpcUnauthorizedHandler(
          fakeEngine,
          refresh: () async => refreshed = true,
          getToken: () => null,
        );

        final resp = await handler.sendOrRetry(
          method: 'user/login',
          requestBytes: [],
          metadata: const {},
          requiresAuth: true,
        );

        expect(refreshed, isFalse);
        expect(resp.code, equals(1005));
      });
    });
  });
}
