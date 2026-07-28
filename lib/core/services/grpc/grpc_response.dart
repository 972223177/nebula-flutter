/// gRPC 响应数据。
///
/// 由 GrpcCaller 返回给 GrpcCodec，包含服务端 Response 中的反序列化结果。
/// Envelope/Response 的解析在 GrpcIsolate 内部完成，
/// 主 Isolate 只接触此数据类。
class GrpcResponse {
  /// 状态码（200=成功）
  final int code;

  /// 响应消息
  final String? message;

  /// 响应结果 bytes（Response.result）
  final List<int>? resultBytes;

  /// gRPC 传输层状态码（[GrpcError.code] 的 int 值）。
  ///
  /// 仅当请求因**传输层**错误（如 UNAVAILABLE / UNIMPLEMENTED）失败时非空；
  /// 业务级错误（Response.code != 200 但传输正常）为 null。
  /// 下游 [ErrorMapper] 优先据此区分「网络错误」vs「服务端错误」，
  /// 避免把 UNAVAILABLE 误报为「服务端内部错误」。
  final int? grpcStatusCode;

  const GrpcResponse({
    required this.code,
    this.message,
    this.resultBytes,
    this.grpcStatusCode,
  });

  bool get isSuccess => code == 200;
}
