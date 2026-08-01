/// dio 内存假适配器（测试用，不依赖 mockito）。
///
/// 返回预设的 JSON 响应，用于验证 [OpenAiProvider] / [AnthropicProvider] /
/// [CustomRuntime] 的请求构造与响应解析，不触真实网络。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// 基于 [HttpClientAdapter] 的内存假适配器。
///
/// [handler] 接收请求 URL 与方法，返回 `(statusCode, jsonBody)`；返回 null
/// 时抛 [DioException.connectionError] 模拟网络失败。
class FakeDioAdapter implements HttpClientAdapter {
  Future<(int, Map<String, dynamic>)?> Function(RequestOptions options)
      handler;

  /// 记录最近一次请求的 body（供断言请求构造）。
  Map<String, dynamic>? lastBody;
  String? lastUri;
  String? lastMethod;

  FakeDioAdapter({required this.handler});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUri = options.uri.toString();
    lastMethod = options.method;
    if (options.data is Map<String, dynamic>) {
      lastBody = options.data as Map<String, dynamic>;
    }
    final result = await handler(options);
    if (result == null) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'network unreachable',
      );
    }
    final (status, body) = result;
    final bytes = Uint8List.fromList(
      const JsonEncoder().convert(body).codeUnits,
    );
    return ResponseBody.fromBytes(
      bytes,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 便捷：构造可注入 runtime/provider 的 `Dio`。
Dio buildTestDio(HttpClientAdapter adapter) {
  final dio = Dio()
    ..httpClientAdapter = adapter
    ..options.connectTimeout = const Duration(seconds: 1)
    ..options.receiveTimeout = const Duration(seconds: 1);
  return dio;
}
