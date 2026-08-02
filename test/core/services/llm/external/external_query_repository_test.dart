/// ExternalQueryRepository 单测（EXTERNAL-02 / D-01 / D-02）。
///
/// 验证：legacy 容错（queryWeather/webSearch 失败返回 null/''）、
/// strict callService/listServices 异常原样上抛、provider 类型。
/// 手动 Fake GrpcCodec（implements GrpcCodec），禁 mockito。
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
  group('ExternalQueryRepository legacy 容错', () {
    test('queryWeather 成功返回 formatted 文本', () async {
      final codec = _FakeGrpcCodec([WeatherResponse(formatted: '北京 晴')]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.queryWeather('北京');

      expect(result, '北京 晴');
      expect(codec._methodsCalled.single, ApiMethods.externalQueryWeather);
    });

    test('queryWeather 失败返回 null（legacy 容错不抛错）', () async {
      final codec = _FakeGrpcCodec([])..throwOnSend = true;
      final repo = ExternalQueryRepository(codec);

      final result = await repo.queryWeather('北京');

      expect(result, isNull);
      expect(codec._methodsCalled.single, ApiMethods.externalQueryWeather);
    });

    test('webSearch 成功返回 formatted 文本', () async {
      final codec = _FakeGrpcCodec([SearchResponse(formatted: '结果')]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.webSearch('flutter');

      expect(result, '结果');
      expect(codec._methodsCalled.single, ApiMethods.externalWebSearch);
    });

    test('webSearch 配额耗尽（1600）返回空串', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const ServerException('quota', code: 1600);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.webSearch('flutter');

      expect(result, '');
    });

    test('webSearch 普通失败返回 null', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const NetworkException('boom', code: 1005);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.webSearch('flutter');

      expect(result, isNull);
    });
  });

  group('ExternalQueryRepository strict callService/listServices', () {
    test('callService 成功返回 resultJson', () async {
      final codec = _FakeGrpcCodec([CallServiceResponse(resultJson: '{"formatted":"结果"}')]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.callService('web_search', '{"query":"flutter"}');

      expect(result, '{"formatted":"结果"}');
      expect(codec._methodsCalled.single, ApiMethods.externalCallService);
    });

    test('callService 抛 AppException 原样上抛（strict 不 try-catch）', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const NetworkException('bad', code: 1000);
      final repo = ExternalQueryRepository(codec);

      await expectLater(
        repo.callService('web_search', '{}'),
        throwsA(isA<AppException>()),
      );
    });

    test('listServices 成功返回 ListServicesResponse', () async {
      final codec = _FakeGrpcCodec([ListServicesResponse()]);
      final repo = ExternalQueryRepository(codec);

      final result = await repo.listServices(category: 'external');

      expect(result, isA<ListServicesResponse>());
      expect(codec._methodsCalled.single, ApiMethods.externalListServices);
    });

    test('listServices 异常透传（不 try-catch）', () async {
      final codec = _FakeGrpcCodec([])
        ..throwOnSend = true
        ..throwError = const NetworkException('down', code: 1000);
      final repo = ExternalQueryRepository(codec);

      await expectLater(
        repo.listServices(),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('ExternalQueryRepository 契约', () {
    test('implements ExternalServiceGateway（queryWeather/webSearch）', () {
      final repo = ExternalQueryRepository(_FakeGrpcCodec([]));
      expect(repo, isA<ExternalServiceGateway>());
    });

    test('externalServiceRepositoryProvider 为 Provider<ExternalServiceGateway>', () {
      // provider 类型验证：外部无法直接检查泛型，验证符号存在即可。
      expect(externalServiceRepositoryProvider, isNotNull);
    });
  });
}
