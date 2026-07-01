import 'dart:async';

import 'package:protobuf/protobuf.dart';

import '../../error/app_exceptions.dart';
import '../../error/error_mapper.dart';
import '../../utils/nebula_logger.dart';
import 'cancel_token.dart';
import 'grpc_engine.dart';
import 'grpc_error_code.dart';
import 'grpc_response.dart';

/// 编解码层，作为 Repository 访问后端的唯一入口。
///
/// 职责：
/// 1. 序列化 Request Proto → 调用 GrpcEngine → 反序列化 Response
/// 2. Response.code 检查（code≠200 抛出 AppException）
/// 3. 推送事件订阅，返回强类型 Stream
///
/// Uint8List 可见性边界：Repository 只接触强类型 Proto。
class GrpcCodec {
  static final _log = NebulaLogger('GrpcCodec');
  final GrpcEngine _engine;

  GrpcCodec(this._engine);

  /// 发送请求：传入 Proto Request，返回 Proto Response。
  ///
  /// [method] 为 `模块/方法` 格式，如 `user/login`。
  /// [request] 为 Proto Request 对象，将被序列化为 bytes。
  /// [fromBuffer] 为 Response 的反序列化工厂函数。
  /// [metadata] 为 gRPC 元数据，如 {"authorization": "token"}。
  ///
  /// 自动检查 Response.code：
  /// - code==200：反序列化 result 并返回
  /// - code≠200：通过 ErrorMapper 抛出对应 AppException
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
  }) async {
    final requestBytes = request.writeToBuffer();
    final response = await _engine.send(method, requestBytes, metadata: metadata, cancelToken: cancelToken);

    // 检查 Response.code
    if (!response.isSuccess) {
      _log.warning('Request failed: $method code=${response.code} msg=${response.message}');
      throw ErrorMapper.map(response.code, response.message ?? '请求失败');
    }

    // 反序列化 result bytes。服务端可能对空列表返回空 bytes，
    // 此时用空列表反序列化得到默认值 proto（如 ConvListResp(conversations: [])）
    final result = response.resultBytes ?? <int>[];

    try {
      return fromBuffer(result);
    } catch (e) {
      _log.error('Failed to deserialize response for $method: $e', error: e);
      throw ServerException('响应反序列化失败: $e', code: GrpcErrorCode.deserializeFailed);
    }
  }

  /// 发送请求，仅检查 code=200，不反序列化响应体。
  ///
  /// 用于服务端无标准 Proto Response 的 RPC（如 leave/kick/update）。
  Future<GrpcResponse> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
  }) async {
    final requestBytes = request.writeToBuffer();
    final response = await _engine.send(method, requestBytes, metadata: metadata, cancelToken: cancelToken);

    if (!response.isSuccess) {
      _log.warning('Request failed: $method code=${response.code} msg=${response.message}');
      throw ErrorMapper.map(response.code, response.message ?? '请求失败');
    }
    return response;
  }

  /// 订阅推送事件，返回强类型 Stream。
  ///
  /// [eventType] 为推送事件类型 ID。
  /// [fromBuffer] 为消息 payload 的反序列化工厂函数。
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) {
    return _engine.subscribe(eventType).transform(
      StreamTransformer<List<int>, T>.fromHandlers(
        handleData: (bytes, sink) {
          try {
            sink.add(fromBuffer(bytes));
          } catch (e) {
            _log.error('Failed to deserialize push event type=$eventType: $e', error: e);
            // 丢弃无法解析的推送帧，不中断整个 Stream
          }
        },
      ),
    );
  }
}
