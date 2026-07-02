/// 异常类层级定义。
/// 使用 Dart 3 sealed class 定义异常层级。
sealed class AppException implements Exception {
  final String message;
  final int? code;

  const AppException(this.message, {this.code});

  @override
  String toString() => code != null ? '$message (code: $code)' : message;
}

/// 网络不通、超时、DNS 失败
class NetworkException extends AppException {
  const NetworkException(super.message, {super.code});
}

/// Token 无效/过期
class UnauthorizedException extends AppException {
  const UnauthorizedException(super.message, {super.code});
}

/// 服务端错误
class ServerException extends AppException {
  const ServerException(super.message, {required super.code});
}

/// 本地缓存读写失败
class CacheException extends AppException {
  const CacheException(super.message, {super.code});
}

/// 请求频率超限
class RateLimitException extends AppException {
  final Duration retryAfter;

  const RateLimitException(super.message, {this.retryAfter = const Duration(seconds: 30), super.code});
}
