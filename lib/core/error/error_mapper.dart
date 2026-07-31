import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';

/// 错误码 → AppException 统一映射。
class ErrorMapper {
  /// 业务响应码
  static const int success = 200;
  static const int badRequest = 1000;
  static const int unauthorized = 1001;
  static const int forbidden = 1002;
  static const int notFound = 1003;
  static const int rateLimited = 1004;
  static const int internalError = 1005;

  /// Token 错误码
  static const int tokenInvalid = 1101;
  static const int tokenExpired = 1102;
  static const int loginDeviceMismatch = 1103;

  /// 将响应码映射为对应的 AppException。
  ///
  /// 引擎内部取消码 [GrpcErrorCode.requestCancelled] 映射为
  /// [CancelledException]，便于 Notifier 按类型区分取消 vs 服务端错误。
  static AppException map(int code, String message, {int? grpcStatusCode}) {
    // #2: 传输层错误优先按 gRPC 状态码区分「网络错误」vs「服务端错误」，
    // 避免把 UNAVAILABLE / UNIMPLEMENTED 误报为「服务端内部错误」。
    if (grpcStatusCode != null) {
      return switch (grpcStatusCode) {
        GrpcStatusCode.unavailable => NetworkException(
            '网络不可用（服务端不可达 / 连接中断）',
            code: grpcStatusCode,
          ),
        GrpcStatusCode.deadlineExceeded => NetworkException(
            '请求超时（gRPC DEADLINE_EXCEEDED）',
            code: grpcStatusCode,
          ),
        GrpcStatusCode.unimplemented => ServerException(
            '服务端未实现该接口（UNIMPLEMENTED）',
            code: grpcStatusCode,
          ),
        _ => ServerException(message, code: grpcStatusCode),
      };
    }
    return switch (code) {
      // ── 引擎内部码：由 PendingPool/GrpcConnection 产生 ──
      GrpcErrorCode.requestCancelled => const CancelledException(),
      GrpcErrorCode.heartbeatTimeout =>
        NetworkException('心跳超时：连接不可用', code: code),
      // ── 业务码 ──
      unauthorized => UnauthorizedException(message, code: code),
      tokenInvalid => UnauthorizedException('Token 无效', code: code),
      tokenExpired => UnauthorizedException('Token 已过期', code: code),
      loginDeviceMismatch => UnauthorizedException('设备不匹配，请重新登录', code: code),
      rateLimited => RateLimitException(message, code: code),
      forbidden => ServerException(message, code: code),
      notFound => ServerException(message, code: code),
      internalError => ServerException(message, code: code),
      badRequest => ServerException(message, code: code),
      _ => ServerException(message, code: code),
    };
  }
}
