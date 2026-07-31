import 'dart:async';

import 'package:protobuf/protobuf.dart' show GeneratedMessage;

import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/error/error_mapper.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';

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
  /// 实例字段（非 static），避免多 GrpcCodec 实例（测试）串号。
  int _seq = 0;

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
  }) async {
    final seq = ++_seq;
    // 仅非 Release 模式打印 Proto 请求体（debug 级别，写入 LogBuffer 供日志页查看）
    // 脱敏：LoginReq/RegisterReq 含明文 password，避免写入日志页。
    _log.debug('[$seq] → $method request:\n${_redact(request.toString())}');
    final requestBytes = request.writeToBuffer();
    if (requiresAuth) {
      // token 取自 _unauthorizedHandler 注入的权威来源（= TokenManager.getToken 实时值），
      // 与重试路径同源；避免经 _caller.connection 间接暴露连接层内部（D-08 拆分残留）。
      final token = _unauthorizedHandler.getToken();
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
    );
    if (!response.isSuccess) {
      _log.warning(
        '[$seq] Request failed: $method code=${response.code} msg=${response.message}',
      );
      throw ErrorMapper.map(
        response.code,
        response.message ?? '请求失败',
        grpcStatusCode: response.grpcStatusCode,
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
  ///   从 _unauthorizedHandler 注入的权威 token 源注入当前 token 到 metadata 的 authorization header。
  ///
  /// 为何 needAuth 时每条请求都必须携带 token（per-request 而非 per-connection）：
  /// 服务端鉴权粒度是 per-request（建连 metadata 不校验），故 token 只能落在
  /// 每条 Envelope.Request.metadata 上。采用 per-request 的核心理由：
  /// 1. **撤销即时**：token 失效/被吊销后，下一条请求即被拒，无需等连接重建；
  ///    若改为 per-connection（token 随建连一次性携带），吊销只能靠某种 per-request
  ///    巡检才能生效，等于把优点还回去。
  /// 2. **多实例友好**：同账号多端/多实例并发时，各自请求独立鉴权，服务端无需
  ///    维护连接级会话状态，互踢/封禁可对单请求即时生效。
  /// 3. **IM 刚需**：踢人、封禁、互踢（同账号多设备登录策略）是 IM 高频刚需，
  ///    这些动作要求「撤销即时生效」，per-request 是唯一结构性满足的选择。
  /// 代价（每条请求多带一个 token 字节开销）可被服务端身份缓存
  /// （SessionRegistry）压到几乎可忽略，故 per-request 为更稳的选择。
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    final (seq, response) = await _prepareAndSend(
      method: method,
      request: request,
      metadata: metadata,
      requiresAuth: requiresAuth,
      cancelToken: cancelToken,
      priority: priority,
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
  }) async {
    final (seq, response) = await _prepareAndSend(
      method: method,
      request: request,
      metadata: metadata,
      requiresAuth: requiresAuth,
      cancelToken: cancelToken,
      priority: priority,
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
