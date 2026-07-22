/// 主 Isolate → GrpcIsolate 的命令。
sealed class IsolateCommand {
  final String? requestId;
  const IsolateCommand({this.requestId});
}

/// 连接到 gRPC 服务器
class ConnectCommand extends IsolateCommand {
  final String host;
  final int port;
  final Map<String, String> metadata;
  const ConnectCommand({
    super.requestId,
    required this.host,
    this.port = 9090,
    this.metadata = const {},
  });
}

/// 业务请求描述：GrpcIsolate 内部从 method/paramsBytes/metadata 重建 Envelope。
///
/// CONN-02 重构：主 Isolate 不再 import Envelope，也不再自己拼包。
/// GrpcIsolate 拿到该命令后组装 `Envelope(direction: REQUEST, requestId,
/// request: Request(method, params, metadata))` 并写入双向流。
class SendRequestCommand extends IsolateCommand {
  /// gRPC 方法路径（如 `user/login`、`chat/send`）。
  final String method;

  /// Protobuf 序列化后的请求载荷。
  final List<int> paramsBytes;

  /// 请求 metadata（authorization 等）。
  final Map<String, String> metadata;

  const SendRequestCommand({
    required super.requestId,
    required this.method,
    required this.paramsBytes,
    this.metadata = const {},
  });
}

/// 断开连接
class DisconnectCommand extends IsolateCommand {
  const DisconnectCommand();
}

/// 主动发一次 PING(用于上层探活 / 健康检查)。
///
/// 与定时器驱动的业务 PING 共享底层发送逻辑,但**不**排下一个 PING 间隔 timer。
/// 非 established 态时由 isolate 内部守卫忽略。
class SendPingCommand extends IsolateCommand {
  const SendPingCommand();
}
