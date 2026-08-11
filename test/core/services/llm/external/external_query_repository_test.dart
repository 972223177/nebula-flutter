/// ExternalQueryRepository 单测（EXTERNAL-02 / D-01 / D-02）。
///
/// 验证：strict listTools/callTool 异常原样上抛、provider 类型。
/// **MCP 对齐（2026-08-11）**：legacy queryWeather/webSearch/callService/listServices
/// 已删（决策1），收敛到 listTools/callTool。手动 Fake GrpcCodec（implements
/// GrpcCodec），禁 mockito。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/protobuf.dart' show GeneratedMessage;

import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 手动 Fake GrpcCodec：可配置响应队列或抛异常。
class _FakeGrpcCodec implements GrpcCodec {
  final List<GeneratedMessage> _queued;
  final List<String> _methodsCalled = [];
  bool throwOnSend = false;
  Exception? throwError;

  _FakeGrpcCodec(this._queued);

  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    _methodsCalled.add(method);
    if (throwOnSend) {
      throw throwError ?? const NetworkException('network error', code: 1000);
    }
    final resp = _queued.removeAt(0);
    return resp as R;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ExternalQueryRepository strict callTool', () {
    test('callTool 成功返回 CallToolResult', () async {
      final codec = _FakeGrpcCodec([
        CallToolResult(resultJson: '{"formatted":"结果"}', isError: false),
      ]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.callTool('web_search', '{"query":"flutter"}');

      expect(result.resultJson, '{"formatted":"结果"}');
      expect(result.isError, isFalse);
      expect(codec._methodsCalled.single, ApiMethods.externalCallTool);
    });

    test('callTool 抛 AppException 原样上抛（strict 不 try-catch）', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const ServerException('boom', code: 1005);
      final repo = ExternalQueryRepository(codec);

      await expectLater(
        repo.callTool('web_search', '{}'),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('ExternalQueryRepository strict listTools', () {
    test('listTools 成功返回 ListToolsResult', () async {
      final codec = _FakeGrpcCodec([ListToolsResult()]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.listTools(category: 'external');

      expect(result, isA<ListToolsResult>());
      expect(codec._methodsCalled.single, ApiMethods.externalListTools);
    });

    test('listTools 抛 AppException 原样上抛（strict 不 try-catch）', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const NetworkException('boom', code: 1003);
      final repo = ExternalQueryRepository(codec);

      await expectLater(
        repo.listTools(),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('ExternalQueryRepository 契约', () {
    test('implements ExternalServiceGateway（listTools/callTool）', () {
      final repo = ExternalQueryRepository(_FakeGrpcCodec([]));
      expect(repo, isA<ExternalServiceGateway>());
    });
  });
}
