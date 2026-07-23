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

  const GrpcResponse({
    required this.code,
    this.message,
    this.resultBytes,
  });

  bool get isSuccess => code == 200;
}
