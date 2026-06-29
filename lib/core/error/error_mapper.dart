import 'app_exceptions.dart';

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

  /// 将业务响应码映射为对应的 AppException。
  ///
  /// 注意：gRPC 引擎内部错误码（1006+ 段）不应走到这里，
  /// 它们由 GrpcCodec 在反序列化前完成转换；此处仅兜底。
  static AppException map(int code, String message) {
    return switch (code) {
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
