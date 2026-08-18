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

/// SSE 版内存假适配器：按 [events] 拼接为 `text/event-stream` 字节流响应，
/// 用于验证 [CustomRuntime] / [AnthropicRuntime] 的流式解析路径。
///
/// [events] 为 SSE `data:` 载荷行序列（框架自动补 `data: ` 与 `\n\n`）；
/// [chunkSizes] 非空时按该尺寸切片字节流，模拟真实 TCP chunk 边界
/// （配合解析器跨 chunk 安全验证）。
class SseDioAdapter implements HttpClientAdapter {
  final List<String> events;
  final List<int>? chunkSizes;

  Map<String, dynamic>? lastBody;
  String? lastUri;
  String? lastMethod;

  SseDioAdapter(this.events, {this.chunkSizes});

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
    final raw = events.map((e) => 'data: $e\n\n').join();
    final bytes = Uint8List.fromList(utf8.encode(raw));
    final body = chunkSizes == null
        ? bytes
        : () {
            final builder = BytesBuilder(copy: false);
            var i = 0;
            for (final size in chunkSizes!) {
              if (i >= bytes.length) break;
              final end = (i + size).clamp(0, bytes.length);
              builder.add(bytes.sublist(i, end));
              i = end;
            }
            if (i < bytes.length) builder.add(bytes.sublist(i));
            return builder.takeBytes();
          }();
    return ResponseBody.fromBytes(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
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
