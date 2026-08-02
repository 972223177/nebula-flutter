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

/// CancelToken 主动取消请求（Notifier dispose 或手动调用）。
/// 与 [NetworkException]（网络断开）、[ServerException]（服务端错误）并列，
/// Notifier catch 块可通过类型区分取消 vs 真实错误。
class CancelledException extends AppException {
  const CancelledException([super.message = '请求已取消']);
}

/// LLM 运行时异常（llamadart native 加载/推理失败）。
///
/// 与 gRPC 层「永不 throw」模型不同，llamadart 的 [loadModel]/[create] 会抛异常
/// （如 [LlamaModelException]）。调用方 Notifier（Phase 8 ModelProvider）应 try-catch
/// 捕获并转为 sealed state（如 [LlmUnsupported]），不静默降级（AI-SPEC D2）。
class LlmRuntimeException extends AppException {
  const LlmRuntimeException(super.message, {super.code});
}

/// 外部服务不存在（FC-03 UnknownServiceException 分支）。
///
/// 由 [NebulaToolProvider] 查服务未命中时抛出，供上层区分「服务不存在」与
/// 「调用失败」（后者走 AppException 层级）。携带 [serviceId]，[toString] 含之。
class UnknownServiceException extends AppException {
  /// 未命中的服务 id（`svc_<id>`）。
  final String serviceId;

  const UnknownServiceException(this.serviceId, [String message = '服务不存在'])
      : super(message);

  @override
  String toString() => '服务不存在: $serviceId (code: ${super.code})';
}
