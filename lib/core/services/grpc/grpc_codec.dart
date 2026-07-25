import 'dart:async';

import 'package:protobuf/protobuf.dart' show GeneratedMessage;

import '../../constants/api_methods.dart';
import '../../error/app_exceptions.dart';
import '../../error/error_mapper.dart';
import '../../utils/nebula_logger.dart';
import 'cancel_token.dart';
import 'grpc_caller.dart';
import 'grpc_error_code.dart';
import 'buffered_request.dart';
import 'grpc_response.dart';
import 'grpc_unauthorized_handler.dart';

/// 编解码层，作为 Repository 访问后端的唯一入口。
///
/// 职责：
/// 1. 序列化 Request Proto → 调用 GrpcConnection → 反序列化 Response
/// 2. Response.code 检查（code≠200 抛出 AppException）
/// 3. 推送事件订阅，返回强类型 Stream
///
/// Uint8List 可见性边界：Repository 只接触强类型 Proto。
class GrpcCodec {
  static final _log = const NebulaLogger('GrpcCodec');
  final GrpcCaller _caller;

  /// 脱敏 Proto 文本中的敏感字段（如 password），避免明文写入日志。
  static String _redact(String text) {
    return text.replaceAllMapped(
      RegExp(r'(password:\s*)\S+'),
      (m) => '${m.group(1)}***',
    );
  }

  /// 授权失效拦截器：集中处理「1001/110x → 刷新 token → 重试一次」。
  /// 认证编排由此委托出去，本类保持纯编解码职责。由 [grpcCodecProvider] 注入。
  final GrpcUnauthorizedHandler _unauthorizedHandler;

  /// 请求序列号，用于日志中关联 request ↔ response（乱序场景可快速匹配）。
  static int _seq = 0;

  GrpcCodec(
    this._caller, {
    required this._unauthorizedHandler,
  });

  /// 序列化 + 注入 token → engine.send → 检查 code。
  /// 返回 (序列号, 成功响应)，序列号用于日志关联。
  Future<(int, GrpcResponse)> _prepareAndSend({
    required String method,
    required GeneratedMessage request,
    required Map<String, String> metadata,
    required bool requiresAuth,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    final seq = ++_seq;
    // 仅非 Release 模式打印 Proto 请求体（debug 级别，写入 LogBuffer 供日志页查看）
    // 脱敏：LoginReq/RegisterReq 含明文 password，避免写入日志页。
    _log.debug('[$seq] → $method request:\n${_redact(request.toString())}');
    final requestBytes = request.writeToBuffer();
    if (requiresAuth) {
      final token = _caller.connection.currentToken;
      if (token != null && token.isNotEmpty) {
        metadata = {
          ...metadata,
          ApiMethods.authorizationHeader: token,
        };
      }
    }
    final response = await _unauthorizedHandler.sendOrRetry(
      method: method,
      requestBytes: requestBytes,
      metadata: metadata,
      requiresAuth: requiresAuth,
      cancelToken: cancelToken,
      priority: priority,
      idempotent: idempotent,
    );
    if (!response.isSuccess) {
      _log.warning(
        '[$seq] Request failed: $method code=${response.code} msg=${response.message}',
      );
      throw ErrorMapper.map(
        response.code,
        response.message ?? '请求失败',
      );
    }
    return (seq, response);
  }

  // ── 上面是公共路径，下面两个是分歧点：要不要反序列化 resultBytes ──

  /// 发送请求：传入 Proto Request，返回 Proto Response。
  ///
  /// [method] 为 `模块/方法` 格式，如 `user/login`。
  /// [request] 为 Proto Request 对象，将被序列化为 bytes。
  /// [fromBuffer] 为 Response 的反序列化工厂函数。
  /// [metadata] 为 gRPC 元数据，如 {"authorization": "token"}。
  /// [requiresAuth] 是否需要登录态，默认 true。为 true 时自动
  ///   从 GrpcCaller.connection 注入当前 token 到 metadata 的 authorization header。
  /// [idempotent] 不门控缓冲 flush（缓冲请求 never-sent，重连一律重发即恰好一次）；
  ///   保留给 PendingPool「已发送但响应丢失」的重试路径（T2）使用。
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    final (seq, response) = await _prepareAndSend(
      method: method,
      request: request,
      metadata: metadata,
      requiresAuth: requiresAuth,
      cancelToken: cancelToken,
      priority: priority,
      idempotent: idempotent,
    );

    final result = response.resultBytes ?? <int>[];
    try {
      final r = fromBuffer(result);
      // 仅非 Release 模式打印 Proto 响应体（debug 级别）
      _log.debug(
        '[$seq] ← $method response (code=${response.code}, msg=${response.message}):'
        '\n${r.toString()}',
      );
      return r;
    } catch (e) {
      _log.error('Failed to deserialize response for $method: $e', error: e);
      throw ServerException(
        '响应反序列化失败: $e',
        code: GrpcErrorCode.deserializeFailed,
      );
    }
  }

  /// 发送请求，仅检查 code=200，不反序列化响应体。
  ///
  /// 用于服务端无标准 Proto Response 的 RPC（如 leave/kick/update）。
  Future<void> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    final (seq, response) = await _prepareAndSend(
      method: method,
      request: request,
      metadata: metadata,
      requiresAuth: requiresAuth,
      cancelToken: cancelToken,
      priority: priority,
      idempotent: idempotent,
    );
    // 无响应体的 RPC，仅打印 code 和 msg
    _log.debug(
      '[$seq] ← $method response (code=${response.code}, msg=${response.message})',
    );
  }

  /// 订阅推送事件，返回强类型 Stream。
  ///
  /// [eventType] 为推送事件类型 ID。
  /// [fromBuffer] 为消息 payload 的反序列化工厂函数。
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) {
    return _caller.subscribe(eventType).transform(
      StreamTransformer<List<int>, T>.fromHandlers(
        handleData: (bytes, sink) {
          try {
            final event = fromBuffer(bytes);
            // 仅非 Release 模式打印 Push 事件体（debug 级别）
            _log.debug('← push eventType=$eventType:\n${event.toString()}');
            sink.add(event);
          } catch (e) {
            _log.error('Failed to deserialize push event type=$eventType: $e', error: e);
            // 丢弃无法解析的推送帧，不中断整个 Stream
          }
        },
      ),
    );
  }
}
